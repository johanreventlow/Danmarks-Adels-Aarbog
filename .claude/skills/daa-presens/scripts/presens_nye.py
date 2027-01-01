"""Nye personer i tillægskernens ark. Bånd fra eksporten, oplysninger fra
forslagsplanen og alle dublettræf fra presens_nye.sql. Ingen navnesøgning her."""
from __future__ import annotations

from collections import defaultdict
from copy import deepcopy

from presens_forslag import VIELSE, krav, tvivl
from presens_tillaeg import baand, familienoegle, ikke_barn, kontrolsum, udelukkelse
import build_import_manifest as bim
from tillaeg_pakke import _sum, _virkning

OPRET, NEJ, SAMME = "opret", "opret ikke", "det er denne person"
GRUNDE = {"IKKE_ALMINDELIGT_BARN": "adoptiv-, pleje- eller stedbarn",
          "FORAELDER_UDEN_POST": "forælder kun i en note", "UDEN_NAVN": "uden navneforslag",
          "UDEN_BAAND": "intet bånd til en kendt", "AFVIST": "opret ikke"}
FRIVILLIGE = {"kun_dato", "navn_delvist"}
STOP = {"dato_og_mere", "navn_og_aar", "soeskende", "foraelder_og_aar", "partner"}


class Nye:
    def __init__(self, sag, eksport, opslag, virkning=None):
        self.s = sag
        self.opslag = opslag
        self.virkning = virkning
        self.kort = {}
        self.ude = {}
        self.tekst = defaultdict(list)
        self.personer = {q["noegle"]: q for p in eksport["poster"] for q in p["personer"]}
        krav(len(self.personer) == sum(len(p["personer"]) for p in eksport["poster"]), "NYE_EKSPORT")
        self.sammes = sag.personer.get("samme_nye", {})
        krav(set(self.sammes) <= self.personer.keys() and set(self.sammes.values()) <= self.personer.keys()
             and not set(self.sammes).intersection(self.sammes.values()) and not set(self.sammes).intersection(sag.id_af), "NYE_MODSTRID")
        self.uafgjorte = set()
        self.spoergsmaal = {}
        self.svarvalg = {}
        self.kandidater = {}
        self.vielser = {}
        self.par = {}
        self.elig = {}
        self.poster = {p["record_key"]: p for p in eksport["poster"]}
        self.tekst_af = {p["record_key"]: p for p in sag.plan["poster"]}
        self.efter = {sag.praefiks+n: n for n in self.personer}
        krav(kontrolsum(eksport) == sag.plan["eksport_sha256"], "EKSPORTEN_ER_EN_ANDEN")
        krav(opslag["import_id"] == sag.forslag["import"]["id"], "NYE_IMPORT")
        self.grund = {int(i): p for i, p in opslag["personer"].items()}
        self.familier = {int(i): f for i, f in opslag["familier"].items()}
        krav(set(sag.person) <= self.grund.keys() and set(sag.familie) == self.familier.keys(), "NYE_OPSLAG")
        krav(opslag["foer"] == sag.visning["tilstand"], "VISNING_PASSER_IKKE")
        ids = set(sag.visning["maal"]["personer"])
        for f in self.familier.values():
            ids.update(f["boern"])
        krav(opslag["maal"] == sag.visning["maal"] | {"personer": sorted(ids)} and opslag["tilstand"], "NYE_OPSLAG")
        krav(set(sag.orden) <= self.personer.keys(), "NYE_EKSPORT")
        self.valg = opslag.get("valg", {})
        self.brugt = set()
        personaer = {p["persona_key"]: p for p in sag.forslag["personaer"]}
        krav(len(personaer) == len(sag.forslag["personaer"]), "NYE_PERSONA")
        forslag = defaultdict(list)
        for o in sag.oplysning.values():
            f = o["f"]
            forslag[o["liste"]].append(o)
            persona = personaer.get(f["persona_key"])
            krav(persona and f["persona_id"] == persona["persona_id"] ==
                 bim.import_persona_id(sag.forslag["import"]["source_id"], f["persona_key"]), "NYE_PERSONA")
        for n, q in self.personer.items():
            if n in sag.id_af:
                continue
            grund = udelukkelse(eksport, [n])
            if n in self.sammes:
                grund = "samme person som " + self.sammes[n] + ". Kun den anden post bruges."
            if n in sag.taget_ud:
                grund = "taget ud af personer.json"
            if n not in sag.orden or not any(o["f"]["praedikat"] == "person.name" for o in forslag[n]):
                grund = grund or "UDEN_NAVN"
            if grund:
                self.ude[n] = GRUNDE.get(grund, grund)
                continue
            persona = personaer.get(sag.praefiks+n)
            krav(persona and persona["person_id"] is None, "NYE_PERSONA")
            for o in forslag[n]:
                hvad = o["f"]["praedikat"]
                if hvad in ("person.name", "person.title", "person.occupation") and tvivl(o["f"]["value"], [], navn=hvad == "person.name"):
                    self.tekst[n].append(f"Mulig læsefejl i »{o['f']['value']}«. Kontrollér før oprettelse.")
            koen = q["koen"] or "ukendt"
            krav(koen in ("mand", "kvinde", "ukendt"), "NYE_KOEN")
            self.kort[n] = {"persona_key": sag.praefiks+n, "koen": koen, "foraeldre": None, "familie": None}
        krav(set(self.sammes.values()) <= self.kort.keys(), "NYE_MODSTRID")
        self.aegteskaber(eksport)
        self.boern(eksport)
        krav(self.brugt == set(self.valg), "NYE_FAMILIEVALG")
        self.kort = self.afgraens(set(), set())
        if self.virkning is not None:
            self.kontrol_virkning(self.kort)
        if "nye" in opslag and (opslag["nye"] or not self.kort):
            self.kontroller(opslag, self.kort)
            self.spoerg(opslag)

    def henvis(self, n):
        if n in self.s.id_af:
            return {"person_id": self.s.id_af[n]}
        return {"persona_key": self.kort[n]["persona_key"]}

    def navn(self, n):
        return self.s.bog[n]["navn"] or "uden navn"

    def navn_med_id(self, n):
        if n in self.s.id_af:
            i = self.s.id_af[n]
            return f"{self.navn(n)} (hos os {self.s.person[i]['navn'] or 'uden navn'}, nr. {i})"
        return f"{self.navn(n)} ({n})"

    def aegteskaber(self, eksport):
        s = self.s
        brugt = defaultdict(set)
        par = set()
        for r in eksport["relationer"]:
            if r["type"] != "ægteskab" or not r["til"]:
                continue
            a, b = r["fra"], r["til"]
            if a not in self.kort and b not in self.kort:
                continue
            if any(n not in self.kort and n not in s.id_af for n in (a, b)):
                continue
            # Først den nye, der kun er nævnt som ægtefælle. Et nyt par
            # kan kun have én familie, og hver ny kan kun bære én familie.
            ejer = b if b in self.kort else a
            med = a if ejer == b else b
            nr = r["nr"]
            krav(type(nr) is int and nr > 0, "NYE_ORDINAL")
            if frozenset((a,b)) in par or self.kort[ejer]["familie"] is not None:
                self.ude[ejer] = "flere ægteskaber kan ikke stå på samme kort"
                continue
            par.add(frozenset((a,b)))
            enlige = []
            for n in (a, b):
                if nr in brugt[n]:
                    self.ude[ejer] = "ægteskabets nummer er allerede brugt"
                brugt[n].add(nr)
                if n in s.id_af:
                    pid = s.id_af[n]
                    for fid in s.person[pid]["aegteskaber"]:
                        f = self.familier[fid]
                        if nr in f["ordinaler"]:
                            self.ude[ejer] = "ægteskabets nummer er allerede brugt"
                        if len(f["ordinaler"]) == 1 and f["boern"]:
                            enlige.append(fid)
                            self.tekst[ejer].append(f"Familie {fid} har børn uden anden partner. Kontrollér, om det er samme familie.")
            self.kort[ejer]["familie"] = {"med": self.henvis(med), "ordinal": nr, "enlige": sorted(enlige)}
            self.par[ejer] = med
            self.vielser[a, nr] = ejer
            self.tekst[ejer].append(f"Ægteskab {nr} med {self.navn_med_id(med)}.")
        # En kendts barn i en enlig familie må ikke få en ny medforælder.
        for x in baand(eksport):
            if x["barn"] not in s.id_af:
                continue
            for (a, nr), ejer in self.vielser.items():
                if x["foraelder"] == a and x["kuld"] in (None, nr):
                    enlige = self.kort[ejer]["familie"]["enlige"]
                    if any(s.id_af[x["barn"]] in self.familier[f]["boern"] for f in enlige):
                        self.ude[ejer] = "enlig familie med et kendt barn, som listen knytter til den nye"

    def boern(self, eksport):
        s = self.s
        baand_af = defaultdict(list)
        for x in baand(eksport):
            if x["barn"] in self.kort:
                baand_af[x["barn"]].append(x)
        for n, xs in baand_af.items():
            ps = list(dict.fromkeys(x["foraelder"] for x in xs))
            if len(ps) == 1:
                kuld = {x["kuld"] for x in xs if x["kuld"]}
                vielser = [r for r in eksport["relationer"] if r["type"] == "ægteskab" and r["fra"] == ps[0]
                           and (not kuld or r["nr"] in kuld)]
                if len(vielser) == 1 and vielser[0]["til"]:
                    ps.append(vielser[0]["til"])
            if len(ps) != 2 or any(p not in self.kort and p not in s.id_af for p in ps):
                self.ude[n] = "begge forældre kan ikke fastslås"
                continue
            if any(ikke_barn(self.poster[p.split("/")[0]]["tekst"]) for p in ps):
                self.tekst[n].append("En forælders post nævner adoption, pleje- eller stedbørn. Er dette et almindeligt barn?")
            self.tekst[n].append("Forældre i listen: " + " og ".join(map(self.navn_med_id, ps)))
            fid = None
            if all(p in s.id_af for p in ps):
                ids = {s.id_af[p] for p in ps}
                direkte = [i for i,f in s.familie.items() if {x["id"] for x in f["partnere"]} == ids
                           and len(ids) == 2 and self.familier[i]["type"] not in ("ugift union","partnerskab")]
                if len(direkte) > 1:
                    self.tekst[n].append("Flere ægteskaber. Vælg familie: " + ", ".join(str(i) for i in direkte))
                    for i in direkte:
                        datoer = [h["date_raw"] or h["date_min"] or "uden dato" for h in s.familie[i]["haendelser"] if h["faktatype"] == "vielse"]
                        self.tekst[n].append(f"Familie {i} · vielse {', '.join(datoer) or 'uden dato'}")
                    if n not in self.valg:
                        self.uafgjorte.add(n)
                        self.ude[n] = "familien er ikke valgt"
                        continue
                    fid = self.valg[n]
                    self.brugt.add(n)
                    if fid == NEJ:
                        self.ude[n] = NEJ
                        continue
                    krav(type(fid) is int and fid in direkte, "NYE_FAMILIEVALG")
                elif direkte:
                    fid = direkte[0]
                else:
                    self.ude[n] = "forældrene findes ikke som gift par på egne rækker"
                    continue
                self.tekst[n].append(f"Barn i familie {fid}.")
            elif not any({ejer, med} == set(ps) for ejer, med in self.par.items()):
                self.ude[n] = "forældrenes ægteskab mangler"
                continue
            self.elig[n] = ps
            self.kort[n]["foraeldre"] = {"personer": list(map(self.henvis, ps)), "family_id": fid, "slaegt_id": None, "lineage_id": None}
        for n in self.elig:
            self.slaegt(n, set())

    def slaegt(self, n, vej):
        krav(n not in vej, "NYE_FORAELDRE")
        ps = self.elig[n]
        koen = [self.grund[self.s.id_af[p]]["koen"] if p in self.s.id_af else self.kort[p]["koen"] for p in ps]
        grund = None
        if koen.count("mand") != 1:
            grund = "en forælders køn er ukendt" if any(k not in ("mand","kvinde") for k in koen) else "ingen entydig far"
        else:
            far = ps[koen.index("mand")]
            if far in self.s.id_af:
                data = self.grund[self.s.id_af[far]]
                if data["flere"]:
                    grund = "faderen står i flere slægter"
                elif data["dublet"] and not data["slaegt_id"]:
                    grund = "slægten står kun på en dublet af faderen"
            elif far in self.elig:
                data = self.slaegt(far, vej | {n})
            else:
                data = {}
            f = self.kort[n]["foraeldre"]
            for felt in ("slaegt_id", "lineage_id"):
                f[felt] = data.get(felt)
        f = self.kort[n]["foraeldre"]
        if not f["slaegt_id"]:
            if not grund:
                grund = "båndet går gennem moren" if koen[0] == "kvinde" else "faderen har ingen agnatisk slægt"
            tekst = "Uden slægt: " + grund
        else:
            tekst = f"Slægt {f['slaegt_id']}, linje {f['lineage_id'] or 'ingen'}."
        if tekst not in self.tekst[n]:
            self.tekst[n].append(tekst)
        return f

    def afgraens(self, nej, ude):
        """Et nej bryder hele båndet. Et barn kan aldrig skifte forældre
        som følge af et nej. En ægtefælle kan stadig være barn i en anden familie."""
        kort = deepcopy(self.kort)
        for n in set(self.ude) | nej:
            kort.pop(n, None)
        kendt = set(self.s.id_af) - ude
        while True:
            alle = set(kort) | kendt
            for n, k in kort.items():
                if k["familie"] and self.par[n] not in alle:
                    k["familie"] = None
            par = [{n, self.par[n]} for n,k in kort.items() if k["familie"]]
            for n, k in kort.items():
                if k["foraeldre"]:
                    ps = set(self.elig[n])
                    if not ps <= alle or (k["foraeldre"]["family_id"] is None and ps not in par):
                        k["foraeldre"] = None
                        k["familie"] = None
            grupper = [*par, *[{n,*self.elig[n]} for n,k in kort.items() if k["foraeldre"]]]
            med = set(kendt)
            while flere := [g for g in grupper if g & med and g - med]:
                med.update(*flere)
            tabt = {n for n,k in kort.items() if n not in med or (n in self.elig and not k["foraeldre"])}
            if not tabt:
                return kort
            for n in tabt:
                del kort[n]
                if not nej and not ude:
                    self.ude.setdefault(n, GRUNDE["UDEN_BAAND"])

    def soegning(self, kort):
        return [kort[n] for n in self.s.orden if n in kort]

    def kontrol_virkning(self, kort):
        try:
            _virkning(self.virkning, {k["persona_key"]: k for k in kort.values()})
        except bim.ManifestFejl:
            krav(False, "NYE_VIRKNING")

    def kontroller(self, opslag, kort):
        krav(opslag.get("nye") == self.soegning(kort), "NYE_OPSLAG")
        krav(opslag["import_id"] == self.opslag["import_id"] and all(opslag.get(k) == self.opslag.get(k)
             for k in ("personer","familier","maal","tilstand","foer")), "NYE_OPSLAG")
        summer = opslag["summer"]
        krav(set(summer) == {k["persona_key"] for k in kort.values()} and all(_sum(x) for x in summer.values()), "NYE_OPSLAG")
        for t in opslag["traef"]:
            krav(t["persona_key"] in summer and (t["grund"] in STOP and t["stopper"] is True or t["grund"] in FRIVILLIGE and t["stopper"] is False)
                 and (t["person_id"] is None) != (t["ny_persona_key"] is None)
                 and (t["ny_persona_key"] is None or t["ny_persona_key"] in summer), "NYE_OPSLAG")

    def spoerg(self, opslag):
        for n in self.kort:
            i = "ny:" + n
            self.spoergsmaal[i] = f"Skal {self.navn_med_id(n)} oprettes? " + " ".join(self.tekst[n])
            self.svarvalg[i] = [OPRET, NEJ]
        for t in opslag["traef"]:
            if not t["stopper"]:
                continue
            n = self.efter[t["persona_key"]]
            i = "traef:" + kontrolsum(t)
            krav(i not in self.kandidater, "NYE_OPSLAG")
            self.kandidater[i] = t
            self.spoergsmaal[i] = f"Er {self.navn_med_id(n)} den samme som {self.kandidat(t)}? Grund {t['grund']}."
            self.svarvalg[i] = [SAMME, OPRET, NEJ]

    def kandidat(self, t):
        if t["person_id"] is None:
            return self.navn_med_id(self.efter[t["ny_persona_key"]])
        return f"{t['navn'] or 'uden navn'} (nr. {t['person_id']}, født {t.get('foedt') or 'ukendt'})"

    def besvar(self, svar, ude):
        krav(not self.uafgjorte, "NYE_FAMILIEVALG")
        nej = {n for n in self.kort if svar["ny:"+n] == NEJ}
        kobling = {}
        for i,t in self.kandidater.items():
            n = self.efter[t["persona_key"]]
            if svar[i] == NEJ:
                nej.add(n)
            elif svar[i] == SAMME:
                if n in kobling:
                    krav(all(t[f] == kobling[n][f] for f in ("person_id", "ny_persona_key")), "NYE_MODSTRID")
                krav(n not in nej, "NYE_MODSTRID")
                kobling[n] = t
        krav(not nej.intersection(kobling), "NYE_MODSTRID")
        self.kobling = kobling
        self.endelige = self.afgraens(nej | set(kobling), ude)
        self.fravalg = {n: NEJ if n in nej else "båndet faldt væk" for n in self.kort.keys() - self.endelige.keys()}
        return self.endelige

    def godkend(self, ark, kontrol):
        krav(not self.kobling, "NYE_KOBLING_KRAEVER_NYT_ARK")
        if not self.kort:
            return
        krav(kontrol is not None, "NYE_KONTROL_MANGLER")
        self.kontroller(kontrol, self.endelige)
        if not self.endelige:
            return
        krav(all(t in self.opslag["traef"] for t in kontrol["traef"]), "NYT_TRAEF")
        if self.kort == self.endelige:
            krav(kontrol["summer"] == self.opslag["summer"] and kontrol["traef"] == self.opslag["traef"], "NYT_TRAEF")
        ark["nye"] = [k | {"kandidater_sha256": kontrol["summer"][k["persona_key"]]} for k in self.soegning(self.endelige)]
        ark.update(maal=kontrol["maal"], tilstand=kontrol["tilstand"])
        if self.virkning is not None:
            self.kontrol_virkning(self.endelige)
            ark["virkning"] = self.virkning

    def linjer(self, besvaret=False):
        s = self.s
        ud = ["Nye personer"]
        if self.kort:
            ud += ["En person, der er slettet helt, kan dukke op igen som ny. Vælg opret ikke, hvis personen skal holdes ude.",
                   "Alle nye oprettes som levende og private. Gæster og medlemmer kan ikke se dem."]
        kort = self.endelige if besvaret else self.kort
        for n in kort:
            p = self.tekst_af[n]
            ud += [f"{self.navn_med_id(n)} · side {p['side']} · {p['tekst']}", *self.tekst[n]]
        for n, grund in sorted((self.ude | (self.fravalg if besvaret else {})).items()):
            ud.append(f"Oprettes ikke · {self.navn_med_id(n)} · {grund}")
            ud.extend(self.tekst[n])
        for o in s.oplysning.values():
            if o["f"]["praedikat"] == VIELSE:
                b = o["c"]["partner"]
                ud.append(f"Vielse · {self.navn(o['liste'])} · {o['f']['value']['raw']} · {self.navn(b) if b else 'uden navn'}")
        ud.append("Kandidater")
        for t in self.opslag.get("traef", []):
            ud.append(f"{self.navn_med_id(self.efter[t['persona_key']])} · {self.kandidat(t)} · {t['grund']} · "
                      + ("kræver svar" if t["stopper"] else "kun til orientering"))
        ud.append("Dødsfald til redaktøren")
        for n in kort:
            if s.bog[n]["doed"]:
                ud.append(f"{self.navn_med_id(n)} · registrér døden og ophæv privat efter fristen.")
        ud.append("Familier og kilder")
        lukkede, kilder = set(), set()
        for n, ps in self.elig.items():
            if n not in kort:
                continue
            fid = kort[n]["foraeldre"]["family_id"]
            if fid and fid not in lukkede and self.familier[fid]["offentlig"]:
                ud.append(f"Familie {fid} lukkes for gæster og medlemmer. Familiens kilder og billeder skjules.")
                lukkede.add(fid)
            for p in ps:
                if p in s.id_af:
                    for i in s.person[s.id_af[p]]["aegteskaber"]:
                        for kilde in self.familier[i]["kilder"]:
                            if (i, kilde) not in kilder:
                                ud.append(f"Familie {i} · kilde {kilde} på børneflokken kan falde væk.")
                                kilder.add((i, kilde))
        if self.virkning is not None:
            for r in self.virkning:
                ref = r["familie"]
                navn = str(ref["family_id"]) if "family_id" in ref else self.navn_med_id(self.efter[ref["persona_key"]])
                ud.append(f"Målt virkning for familie {navn}")
                for rolle, tekst in (("anon", "Gæster"), ("medlem", "Medlemmer")):
                    tal = [f"{art} {n:+d}" for gruppe in r[rolle].values() for art, n in gruppe.items() if n]
                    ud.append(f"{tekst} · {', '.join(tal) or 'ingen ændring'}")
        return ud

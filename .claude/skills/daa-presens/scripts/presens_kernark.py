#!/usr/bin/env python3
"""Godkendelsesarket til tillægskernen og det ark, `build_import_manifest.py --tillaeg` tager (#883, opgave 12b).  Ingen database, ingen eksterne filer.

  presens_kernark.py noder    forslagsplan.json --eksport importklar.json --ud noder.json
  presens_kernark.py personer forslagsplan.json --eksport importklar.json --kendte kendte.json --ud personer.json
  presens_kernark.py byg      forslagsplan.json --profiler … --forslag … --visning … --personer … --ud ark.html
  presens_kernark.py ark      forslagsplan.json --profiler … --forslag … --visning … --personer … --svar kernesvar.json --ud ark.json

* `forslag` er svaret fra `tillaeg_forslag.sql`, `visning` fra `presens_visning.sql` (det, siden viser nu, målet og dets sum) og `kendte` fra
  `presens_kendte.sql`.  `personer.json` siger, hvem i basen listens personer er; er en forkert, så ret filen, og lav arket igen.
* Hver oplysning bliver skrevet, valgt fra med en grund eller stillet som et spørgsmål.  Der spørges kun ved reel tvivl: en ny øverste titel, en vielse,
  hvor en af de to har flere ægteskaber, og en dato, der strider mod vores.  Resten står samlet, og det samlede kræver ét ja.
* Svarfilen gælder kun netop det ark, den er hentet fra: `plan_sha256` er summen af alt, arket er lavet af.  Mangler et svar, bliver der intet ark til kernen.
  Filens egen sum er arkets `afgoerelse_sha256`, så pakken er bundet til svarene.
* Alt fra bogen og basen indsættes som tekst.  Arket rummer oplysninger om nulevende: det skrives med rettigheden 0600 og aldrig i en mappe, git følger.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict
from html import escape
from pathlib import Path

from presens_basis import TillaegFejl, write_private_replace
from presens_forslag import PROFILER, STED, VIELSE, krav, laes_plan
from presens_tillaeg import kontrolsum
from presens_tillaeg_ark import _SIDE

import build_import_manifest as bim  # noqa: E402  (stien sættes af presens_eksport)
import tillaeg_pakke  # noqa: E402

VISNING = "daa-presens-visning/1"
PERSONER = "daa-presens-personer/1"
#: Titlerne, siden sætter øverst (private.person_visnings_fakt).
ADEL = {"greve", "grevinde", "komtesse", "comtesse", "lensgreve", "lensgrevinde", "baron", "baronesse", "friherre", "friherreinde", "rigsgreve", "rigsgrevinde"}
SAMLET = "resten"
JA, NEJ = "ja", "nej"
_ORD = {"person.name": "Navn", "person.title": "Titel", "person.occupation": "Stilling", "person.birth": "Født", "person.death": "Død", VIELSE: "Vielse"}
_EN = {"person.birth": "fødslen", "person.death": "dødsfaldet"}
#: Hvorfor noget ikke skrives: basens grund → hverdagsord
_GRUND = {"findes_i_forvejen": "står der allerede", "samme_som_andet_forslag": "står to steder i listen og skrives kun én gang", "bliver_i_biografien": "bliver kun i bogens tekst",
          "person_ukendt": "personen er ikke koblet til nogen, vi har", "ingen_familie_med_begge": "vi har ikke de to som ét par", "ingen_dato_eller_sted": "bogen siger hverken hvornår eller hvor",
          "afvist": "du har sagt nej"}
CSP = '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'; script-src \'unsafe-inline\'">'


def _fold(t) -> str:
    return re.sub(r"[\s°.]+", " ", str(t or "")).strip().casefold()


# ---------------------------------------------------------------- hvem er hvem

def noder(plan: dict, eksport: dict) -> dict[str, str]:
    """Dem med egen post, som `presens_sammenlign.py` har genfundet i stamtavlen → stamtavlens post.  Spørgsmålet til `presens_kendte.sql`."""
    egne = {p["record_key"] for p in plan["poster"]}
    return {q["noegle"]: q["foreslaaet_samme_som"] for p in eksport["poster"] for q in p["personer"] if q["noegle"] == p["record_key"] and q["noegle"] in egne and q["foreslaaet_samme_som"]}


def kobl(plan: dict, eksport: dict, svar: dict) -> dict:
    """Listens personer → rækker i basen.  Den, der har sin egen post, er fundet gennem stamtavlens post (`presens_sammenlign.py`).  En ægtefælle er
    kun fundet, når netop én af personens ægtefæller i basen har samme navn eller samme fødselsdag; ellers står hun som ukendt."""
    poster = {p["record_key"]: p for p in eksport["poster"]}
    kendte, ud, usikre = svar["kendte"], {}, list(svar["ikke_fundet"])
    for noegle, k in sorted(kendte.items()):
        krav(noegle in poster, "KENDT_UDEN_POST")
        ud[noegle] = {"person_id": k["person_id"], "genkendt_paa": []}
    for v in plan["vielser"]:
        hoved, q = kendte.get(v["noegle"]), v["partner"]
        if not hoved or not q:
            continue
        paa = next(x for x in poster[v["noegle"]]["personer"] if x["noegle"] == q)["paastande"]
        navne = {_fold(u["vaerdi"]) for u in paa if u["type"] == "navn"}
        foedt = {(u["date_min"], u["date_max"]) for u in paa if u["type"] == "fødsel" and u.get("date_min")}
        mulige = {m["person_id"] for m in hoved["aegtefaeller"] if _fold(m["navn"]) in navne and navne or (m["date_min"], m["date_max"]) in foedt}
        if len(mulige) == 1:
            ud[q] = {"person_id": mulige.pop(), "genkendt_paa": [hoved["person_id"]]}
        elif hoved["aegtefaeller"]:
            usikre.append(q)
    return {"format": PERSONER, "plan_sha256": plan["plan_sha256"], "personer": ud, "ikke_fundet": sorted(usikre)}


# ---------------------------------------------------------------- hvad sker der med hver oplysning

class Sag:
    """Alt, arket er lavet af, prøvet mod hinanden, og hver oplysnings udfald."""

    def __init__(self, plan: dict, profiler: dict, forslag: dict, visning: dict, personer: dict):
        self.plan, self.forslag, self.visning = laes_plan(plan), forslag, visning
        krav(profiler.get("format") == PROFILER and profiler["plan_sha256"] == plan["plan_sha256"], "FORSLAGSPROFIL_PASSER_IKKE")
        krav(personer.get("format") == PERSONER and personer["plan_sha256"] == plan["plan_sha256"], "PERSONER_PASSER_IKKE")
        krav(visning.get("schema_version") == VISNING and visning["import_id"] == forslag["import"]["id"], "VISNING_PASSER_IKKE")
        self.sum = kontrolsum({"plan": plan["plan_sha256"], "forslag": forslag, "visning": visning, "personer": personer})
        self.profiler = {p["trin"]: p for p in profiler["profiler"]}
        egne = {(p["profile_id"], p["profile_sha256"]) for p in self.profiler.values()}
        krav({(p["profile_id"], p["profile_sha256"]) for p in forslag["import"]["profiler"]} == egne, "FORSLAGSPROFIL_PASSER_IKKE")
        self.praefiks = self.profiler["persona"]["writer_config"]["persona_key_prefix"]
        self.person = {p["id"]: p for p in visning["personer"]}
        self.familie = {f["family_id"]: f for f in visning["familier"]}
        self.id_af = {n: p["person_id"] for n, p in personer["personer"].items()}
        poster = {p["record_key"]: p for p in plan["poster"]}
        krav(set(self.id_af) <= set(poster), "PERSONER_UDEN_POST")
        krav(set(self.id_af.values()) == set(self.person), "VISNING_PASSER_IKKE")
        genkendt = {x for p in personer["personer"].values() for x in p.get("genkendt_paa", [])}
        krav(genkendt | set(self.person) <= set(visning["maal"]["personer"]), "MAALET_MANGLER_EN")
        for p in self.person.values():
            krav(p["dublet_af"] is None, "PERSON_ER_EN_DUBLET")
            krav(p["kladde"] is False, "PERSON_ER_EN_KLADDE")
        # Én persona pr. person: basen tager kun én kobling.  Den egne post går forud for en omtale som ægtefælle.
        self.hoved: dict[int, str] = {}
        for n in sorted(self.id_af, key=lambda n: ("/" in n, list(poster).index(n))):
            self.hoved.setdefault(self.id_af[n], n)
        self._par_forslag(poster)
        self.udfald: dict[str, dict] = {}
        self.kort: dict[str, dict] = {}
        self._fakta()
        self._vielser()
        krav(set(self.udfald) | {k["noegle"] for k in self.kort.values()} == set(self.oplysning), "ARK_DAEKNING")

    def _par_forslag(self, poster: dict) -> None:
        """Hvert forslag i basen skal være netop ét i planen.  Antallet er talt af eksporten, ikke af forslagene."""
        paa = defaultdict(list)
        for p in poster.values():
            for f in p["forslag"]:
                if f["praedikat"] != STED:
                    paa[self.praefiks + p["record_key"], f["praedikat"], bim._kanonisk(f["value"])].append((p, f))
        antal = Counter(f["praedikat"] for f in self.forslag["forslag"])
        krav(antal == Counter({k: n for k, n in self.plan["antal"].items() if k != STED}) and antal[VIELSE] == self.plan["vielser_i_kilden"], "ARK_ANTAL_AFVIGER")
        self.oplysning = {}
        for f in sorted(self.forslag["forslag"], key=lambda f: f["noegle"]):
            ens = paa.get((f["persona_key"], f["praedikat"], bim._kanonisk(f["value"])))
            krav(ens, "ARK_FORSLAG_FREMMED")
            p, c = ens.pop(0)
            krav(bim._sha(f["value"]) == f["value_sha256"], "ARK_FORSLAG_AENDRET")
            self.oplysning[f["noegle"]] = {"f": f, "c": c, "post": p, "person": self.id_af.get(p["record_key"]), "liste": p["record_key"]}

    def _skriv(self, n: str, **felter) -> None:
        self.udfald[n] = {"skrives": True, "note": None} | felter

    def _udelad(self, n: str, grund: str, note: str | None = None) -> None:
        krav(grund in _GRUND, "ARK_GRUND")
        self.udfald[n] = {"skrives": False, "grund": grund, "note": note}

    def _spoerg(self, n: str, slags: str, ja: dict, nej: dict, **mere) -> None:
        self.kort[f"{slags}:{n}"] = {"id": f"{slags}:{n}", "slags": slags, "noegle": n, "valg": {JA: ja, NEJ: nej}} | mere

    # ---- fakta

    def _fakta(self) -> None:
        for n, o in self.oplysning.items():
            if o["f"]["praedikat"] == VIELSE:
                continue
            if o["person"] is None:
                self._udelad(n, "person_ukendt")
            elif self.hoved[o["person"]] != o["liste"]:
                self._anden_omtale(n, o)
            elif self._dobbelt(n, o):
                self._udelad(n, "samme_som_andet_forslag")
            elif o["c"].get("dato"):
                self._dato(n, o)
            else:
                self._tekst(n, o)

    def _dobbelt(self, n: str, o: dict) -> bool:
        """Samme oplysning én gang til i personens egen post, eller et navn eller en dato mere: af dem kan en person kun få ét nyt faktum."""
        flere = self.visning["faktatyper"][o["f"]["praedikat"]] in self.visning["flere_fakta"]
        return any(x["liste"] == o["liste"] and x["f"]["praedikat"] == o["f"]["praedikat"] and (not flere or _fold(x["f"]["value"]) == _fold(o["f"]["value"]))
                   for m, x in self.oplysning.items() if m < n)

    def _anden_omtale(self, n: str, o: dict) -> None:
        """Personen har også sin egen post.  Basen kobler kun én omtale pr. person, så det, der kun står her, bliver i bogens tekst."""
        def noegle(x):
            return x["c"]["dato"]["date_min"], x["c"]["dato"]["date_max"]
        ens = any(x["liste"] == self.hoved[o["person"]] and x["f"]["praedikat"] == o["f"]["praedikat"]
                  and (noegle(x) == noegle(o) if o["c"].get("dato") else _fold(x["f"]["value"]) == _fold(o["f"]["value"])) for x in self.oplysning.values())
        if ens:
            self._udelad(n, "samme_som_andet_forslag")
        else:
            self._udelad(n, "bliver_i_biografien", "står kun, hvor personen er nævnt som ægtefælle")

    def _har(self, o: dict) -> list[dict]:
        return [x for x in self.person[o["person"]]["fakta"] if x["faktatype"] == self.visning["faktatyper"][o["f"]["praedikat"]]]

    def _paa(self, n: str, o: dict, maal: list[dict], note: str) -> None:
        """Bogens ord som ekstra påstand på et faktum, vi har.  Kun på personens egen række og kun, når den er afklaret."""
        egne = [x for x in maal if x["person_id"] == o["person"] and x["afklaret"]]
        if egne:
            self._skriv(n, udfald="paastand", fact_id=egne[0]["fact_id"], visning=False, note=note)
        else:
            self._udelad(n, "findes_i_forvejen", "står på en dublet af personen eller er ikke afgjort af redaktionen")

    def _tekst(self, n: str, o: dict) -> None:
        har, ny = self._har(o), _fold(o["f"]["value"])
        if (ens := [x for x in har if _fold(x["tekst"]) == ny]):
            return self._paa(n, o, ens, "bogen siger det samme og kommer på som ekstra kilde")
        if o["f"]["praedikat"] == "person.name":
            if not har:
                return self._skriv(n, udfald="nyt", fact_id=None, visning=True, note="vi har intet navn i forvejen")
            if (kortere := [x for x in har if x["tekst"] and set(_fold(x["tekst"]).split()) <= set(ny.split())]):
                return self._paa(n, o, kortere, "bogens navn er mere fuldstændigt; siden viser det samme som før")
            if any(set(ny.split()) <= set(_fold(x["tekst"]).split()) for x in har if x["tekst"]):
                return self._udelad(n, "findes_i_forvejen", "vi har navnet mere fuldstændigt")
            return self._udelad(n, "bliver_i_biografien", "vi har navnet i en anden form")
        if o["f"]["praedikat"] == "person.title" and self._bliver_oeverst(o, har):
            return self._spoerg(n, "titel", {"udfald": "nyt", "fact_id": None, "visning": True}, {"grund": "afvist"})
        self._skriv(n, udfald="nyt", fact_id=None, visning=False, note="kommer til ved siden af det, vi har" if har else "vi har den ikke i forvejen")

    def _bliver_oeverst(self, o: dict, har: list[dict]) -> bool:
        """Som private.person_visnings_fakt: en adelstitel går forud, ellers den ældste.  Er der ingen afklaret titel, kan enhver ny blive den øverste."""
        egne = [x for x in har if x["person_id"] == o["person"] and x["afklaret"] and x["tekst"] is not None]
        adel = str(o["f"]["value"]).strip().lower() in ADEL
        return not egne or adel and not any(str(x["tekst"]).strip().lower() in ADEL for x in egne)

    def _dato(self, n: str, o: dict) -> None:
        har, d, hvad = self._har(o), o["c"]["dato"], o["f"]["praedikat"]
        doedsfald = hvad == "person.death" and self.person[o["person"]]["levende"] is not False
        if not har:
            return self._skriv(n, udfald="nyt", fact_id=None, visning=True, doedsfald=doedsfald,
                               note="datoen kommer med, men siden viser stadig personen som nulevende, til en redaktør retter det" if doedsfald else "vi har ingen dato i forvejen")
        ny, passer = (d["date_min"] or "0001-01-01", d["date_max"] or "9999-12-31"), []
        for x in har:
            if x["date_min"] or x["date_max"]:
                gl = (x["date_min"] or "0001-01-01", x["date_max"] or "9999-12-31")
                if gl[0] <= ny[0] <= ny[1] <= gl[1] or ny[0] <= gl[0] <= gl[1] <= ny[1]:
                    passer.append((x, gl))
            elif _fold(x["date_raw"]) == _fold(o["f"]["value"]):
                passer.append((x, ny))
        if passer:
            ens = any(gl == ny for _, gl in passer)
            return self._paa(n, o, [x for x, gl in passer if not ens or gl == ny], "bogen siger det samme og kommer på som ekstra kilde" if ens
                             else "bogens dato passer med vores; den lægges ved siden af, og siden viser det samme som før")
        egne = [x for x in har if x["person_id"] == o["person"] and x["afklaret"]]
        if not egne:
            return self._udelad(n, "bliver_i_biografien", "vores egen dato står på en dublet eller er ikke afgjort af redaktionen")
        self._spoerg(n, "dato", {"udfald": "paastand", "fact_id": egne[0]["fact_id"], "visning": False}, {"grund": "afvist"}, har=egne[0])

    # ---- vielser

    @staticmethod
    def _smallere(d: dict, h: dict) -> bool:
        """Fylder bogens dato mindre end vores?  Har vi slet ingen, gør den også."""
        return None not in (d["date_min"], d["date_max"]) and (not h["date_min"] or not h["date_max"] or h["date_min"] < d["date_min"] or d["date_max"] < h["date_max"])

    def antal_aegteskaber(self, person: int) -> int:
        return len(self.person[person]["aegteskaber"])

    def _vielser(self) -> None:
        taget: dict[int, str] = {}
        # Nævner to poster samme vielse, skrives den med dato; den anden er den samme oplysning én gang til.
        for n, o in sorted(((n, o) for n, o in self.oplysning.items() if o["f"]["praedikat"] == VIELSE), key=lambda x: (x[1]["c"]["dato"] is None, x[0])):
            a, b = o["person"], self.id_af.get(o["c"]["partner"])
            v = next(v for v in self.plan["vielser"] if (v["noegle"], v["nr"]) == (o["liste"], o["c"]["nr"]))
            ider = self.visning["steder"].get(v["sted"] or "", [])
            o["sted_id"], o["sted"] = ider[0] if len(ider) == 1 else None, v["sted"]
            if a is None:
                self._udelad(n, "person_ukendt")
                continue
            if b is None or a == b:
                self._udelad(n, "ingen_familie_med_begge", "ægtefællen er ikke koblet til nogen, vi har")
                continue
            ga, gb = set(self.person[a]["gruppe"]), set(self.person[b]["gruppe"])
            fælles = [f for f in self.familie.values() if any(p["id"] in ga for p in f["partnere"]) and any(p["id"] in gb for p in f["partnere"])]
            direkte = [f for f in fælles if {a, b} <= {p["id"] for p in f["partnere"]}]
            gammel = [h for f in fælles for h in f["haendelser"] if h["faktatype"] == "vielse"]
            if gammel:
                d = o["c"]["dato"]
                strid = d and gammel[0]["date_min"] and gammel[0]["date_max"] and (d["date_max"] < gammel[0]["date_min"] or d["date_min"] > gammel[0]["date_max"])
                self._udelad(n, "findes_i_forvejen", "bogens dato er en anden end vores; ret den i Redaktion, hvis bogen har ret" if strid
                             else "bogens dato er mere præcis end vores; ret den i Redaktion" if d and not strid and self._smallere(d, gammel[0]) else None)
            elif len(direkte) != 1 or len(direkte[0]["partnere"]) != 2:
                self._udelad(n, "ingen_familie_med_begge", "ægteskabet står på en dublet; saml det i Redaktion først" if fælles and not direkte
                             else "vi har de to som par mere end én gang" if len(direkte) > 1 else None)
            elif o["c"]["dato"] is None and o["sted_id"] is None:
                self._udelad(n, "ingen_dato_eller_sted")
            elif direkte[0]["family_id"] in taget:
                self._udelad(n, "samme_som_andet_forslag")
            else:
                fam = taget[direkte[0]["family_id"]] = direkte[0]["family_id"]
                skriv = {"family_id": fam, "partner": b}
                if max(self.antal_aegteskaber(a), self.antal_aegteskaber(b)) > 1:
                    self._spoerg(n, "vielse", skriv, {"grund": "afvist"}, a=a, b=b, family_id=fam)
                else:
                    self._skriv(n, **skriv, a=a, b=b)

    # ---- arket til kernen

    def besvar(self, fil: dict) -> dict[str, dict]:
        krav(isinstance(fil, dict) and set(fil) == {"plan_sha256", "svar"} and isinstance(fil["svar"], dict), "SVAR_FORMAT")
        krav(fil["plan_sha256"] == self.sum, "SVAR_ANDEN_VERSION")
        krav(not set(fil["svar"]) - set(self.kort) - {SAMLET}, "SVAR_RAMMER_IKKE")
        mangler = [k for k in [*self.kort, SAMLET] if not fil["svar"].get(k)]
        krav(not mangler, f"KORT_UBESVARET:{len(mangler)}")
        krav(all(v in (JA, NEJ) for v in fil["svar"].values()), "SVAR_UGYLDIGT")
        krav(fil["svar"][SAMLET] == JA, "ARK_IKKE_GODKENDT")
        ud = dict(self.udfald)
        for k in self.kort.values():
            v = fil["svar"][k["id"]]
            ud[k["noegle"]] = {"skrives": v == JA, "note": None} | k["valg"][v]
        return ud

    def ark(self, svar: bytes) -> dict:
        try:
            fil = json.loads(svar)
        except ValueError:
            raise TillaegFejl("SVAR_FORMAT") from None
        udfald, i = self.besvar(fil), self.forslag["import"]
        krav(self.visning["maal"]["fortolkninger"] == sorted(self.oplysning), "MAALET_PASSER_IKKE")
        krav(self.visning["tilstand"], "INGEN_KENDTE_PERSONER")
        ark = {"schema_version": tillaeg_pakke.ARK_VERSION, "import_id": i["id"], "import_key": i["import_key"], "maal": self.visning["maal"], "tilstand": self.visning["tilstand"],
               "afgoerelse_sha256": hashlib.sha256(svar).hexdigest(), "vielser_i_kilden": self.plan["vielser_i_kilden"] if VIELSE in i["praedikater"] else None,
               "personer": [{"persona_key": self.praefiks + n, "person_id": p} for p, n in sorted(self.hoved.items())], "dispositioner": [], "fakta": [], "vielser": []}
        for n, u in sorted(udfald.items()):
            o = self.oplysning[n]
            if not u["skrives"]:
                ark["dispositioner"].append({"noegle": f"{n}#{o['f']['value_sha256']}", "praedikat": o["f"]["praedikat"], "grund": u["grund"]})
            elif o["f"]["praedikat"] == VIELSE:
                ark["vielser"].append({"noegle": n, "family_id": u["family_id"], "sted_id": o["sted_id"], "dato": o["c"]["dato"],
                                       "bevis": {"art": "persona", "persona_id": bim.import_persona_id(i["source_id"], self.praefiks + self.hoved[u["partner"]])}})
            else:
                ark["fakta"].append({"noegle": n, "person_id": o["person"], "udfald": u["udfald"], "fact_id": u["fact_id"], "maa_aendre_visning": u["visning"], "dato": o["c"].get("dato")})
        return ark


# ---------------------------------------------------------------- arket til mennesket

def _aar(p: dict) -> str:
    return " ".join(x for x in (f"født {p['foedt']}" if p["foedt"] else "", f"død {p['doed']}" if p["doed"] else "") if x)


def _hvem(p: dict) -> str:
    return escape(" · ".join(x for x in (" ".join(y for y in (p["titel"], p["navn"]) if y) or "uden navn", _aar(p)) if x))


class _Html:
    def __init__(self, sag: Sag):
        self.s = sag

    def bog(self, o: dict) -> str:
        """Bogens ord med sidetal: hele den post, oplysningen står i, med stykket fremhævet."""
        p, c = o["post"], o["c"]
        a, b = p["klausuler"][c["klausuler"][0] - 1][0], p["klausuler"][c["klausuler"][-1] - 1][1]
        t = p["tekst"]
        return f"<blockquote>{escape(t[:a])}<mark>{escape(t[a:b])}</mark>{escape(t[b:])}<br><small>Bogen, side {p['side']}</small></blockquote>"

    def _vaerdi(self, o: dict) -> str:
        v = o["f"]["value"]
        return v if isinstance(v, str) else v["raw"]

    def aegteskab(self, f: dict, person: int) -> str:
        gruppe = set(self.s.person[person]["gruppe"])
        andre = [p for p in f["partnere"] if p["id"] not in gruppe]
        gennem = [p for p in f["partnere"] if p["id"] in gruppe and p["id"] != person]
        viet = [" ".join(x for x in (h["date_raw"] or h["tekst"] or "uden dato", f"i {h['sted']}" if h["sted"] else "") if x) for h in f["haendelser"] if h["faktatype"] == "vielse"]
        skilt = [h["date_raw"] or h["tekst"] or "uden dato" for h in f["haendelser"] if h["faktatype"] == "skilsmisse"]
        boern = ", ".join(p["navn"] or "uden navn" for p in f["boern"])
        return (f"Gift med {', '.join(_hvem(p) for p in andre) or 'en, vi ikke har navnet på'}. Vielse: {escape('; '.join(viet) or 'ingen dato hos os')}."
                + (f" Skilt: {escape('; '.join(skilt))}." if skilt else "") + (f" Børn: {escape(boern)}." if boern else "")
                + (" Ægteskabet står på en dublet af personen." if gennem else ""))

    def part(self, person: int, family_id: int) -> str:
        p, n = self.s.person[person], self.s.antal_aegteskaber(person)
        r = [f"<h4>{_hvem(p)}</h4>"]
        if n > 1:
            r.append(f"<p class=\"advarsel\">Gift {n} gange i databasen</p>")
        r.append("<p>Forældre: " + (" og ".join(_hvem(x) for x in p["foraeldre"]) or "kendes ikke hos os") + "</p><ul>")
        r += [f"<li>{'<strong>Dette ægteskab:</strong> ' if f == family_id else 'Et andet ægteskab: '}{self.aegteskab(self.s.familie[f], person)}</li>" for f in p["aegteskaber"]]
        return "<div>" + "".join(r) + "</ul></div>"

    def valg(self, k: dict, ja: str, nej: str) -> str:
        navn = escape(k["id"])
        return "<fieldset>" + "".join(f'<label><input type="radio" name="{navn}" value="{v}"> {escape(t)}</label>' for v, t in ((JA, ja), (NEJ, nej))) + "</fieldset>"

    def kort(self, k: dict) -> str:
        o = self.s.oplysning[k["noegle"]]
        hele, vaerdi = self.bog(o), self._vaerdi(o)
        p = self.s.person[o["person"]]
        if k["slags"] == "titel":
            nu = f"Siden viser nu titlen »{escape(p['titel'])}«." if p["titel"] else "Siden viser ingen titel nu."
            flere = sum(x["slags"] == "titel" and self.s.oplysning[x["noegle"]]["person"] == o["person"] for x in self.s.kort.values()) > 1
            krop = (f"<h3>Skal »{escape(vaerdi)}« stå som titel for {_hvem(p)}?</h3><p>{nu}</p>{hele}"
                    f"<p>Siger du ja, bliver »{escape(vaerdi)}« den titel, læserne ser øverst. De titler, vi har, bliver stående under."
                    + (" Bogen giver flere titler; siger du ja til flere, viser siden kun én af dem øverst." if flere else "") + "</p>"
                    + self.valg(k, f"Ja, vis »{vaerdi}« øverst", "Nej, skriv ikke titlen"))
        elif k["slags"] == "dato":
            hvad = _EN[o["f"]["praedikat"]]
            krop = (f"<h3>Bogen har en anden dato for {hvad} for {_hvem(p)}</h3><p>Siden viser nu: {escape(k['har']['date_raw'] or 'ingen dato')}.</p>{hele}"
                    "<p>Siger du ja, gemmes bogens dato ved siden af vores. Siden viser stadig vores dato; en redaktør kan vælge om bagefter.</p>"
                    + self.valg(k, "Ja, gem bogens dato ved siden af", "Nej, skriv den ikke"))
        else:
            d = f"Datoen »{escape(vaerdi[o['c']['dato']['char_from']:o['c']['dato']['char_to']])}« kommer på" if o["c"]["dato"] else "Stedet kommer på"
            krop = ("<h3>Hører vielsen til netop dette ægteskab?</h3><p class=\"advarsel\">Mindst en af de to har flere ægteskaber. Databasen kan ikke opdage, hvis vielsen "
                    f"kommer på det forkerte.</p>{hele}<div class=\"par\">{self.part(k['a'], k['family_id'])}{self.part(k['b'], k['family_id'])}</div>"
                    f"<p>Siger du ja: {d} det ægteskab, der er mærket »Dette ægteskab«. {self.sted(o)}</p>" + self.valg(k, "Ja, det er dette ægteskab", "Nej, skriv ikke vielsen"))
        return f'<section class="kort" data-kort="{escape(k["id"])}">{krop}</section>'

    def sted(self, o: dict) -> str:
        if not o.get("sted") or o["sted"] == "sst.":
            return ""
        return f"Stedet »{escape(o['sted'])}« kommer med." if o["sted_id"] is not None else f"Stedet »{escape(o['sted'])}« skrives ikke, for vi har det ikke som netop ét sted."

    def linje(self, n: str, u: dict) -> str:
        o = self.s.oplysning[n]
        note = [u["note"] or "", "" if u["skrives"] else _GRUND[u["grund"]]]
        if o["f"]["praedikat"] == VIELSE and u["skrives"]:
            note = [f"vielsen kommer på ægteskabet med {self.s.person[u['partner']]['navn'] or 'ægtefællen'}"]
        extra = self.sted(o) if o["f"]["praedikat"] == VIELSE and u["skrives"] else ""
        steder = [f["value"]["raw"] for f in o["post"]["forslag"] if f["praedikat"] == STED and f.get("om") == o["f"]["praedikat"]]
        if steder:
            extra += " Stedet " + ", ".join(f"»{escape(x)}«" for x in steder) + " skrives ikke; det bliver i bogens tekst."
        return (f"<tr><td>{_ORD[o['f']['praedikat']]}</td><td>{escape(self._vaerdi(o))}</td><td>{escape('; '.join(x for x in note if x))}{'. ' if extra else ''}{extra}</td>"
                f"<td>s. {o['post']['side']}</td></tr>")

    def person(self, liste: str, raekker: list[str], par: str = "") -> str:
        """Det, siden viser nu, ved siden af bogens ord, og hvad der sker."""
        post = next(p for p in self.s.plan["poster"] if p["record_key"] == liste)
        pid = self.s.id_af.get(liste)
        if pid is None:
            nu = "<p>Ikke koblet til nogen, vi har. Intet skrives om personen.</p>"
        else:
            p = self.s.person[pid]
            fakta = "".join(f"<li>{escape(x['faktatype'].capitalize())}: {escape(x['tekst'] or x['date_raw'] or 'uden værdi')}</li>" for x in p["fakta"])
            nu = (f"<p><strong>{_hvem(p)}</strong></p><ul>{fakta}</ul><p>" + ("Gæster kan se personen." if p["gaest_ser"] else "Gæster kan ikke se personen.") + "</p>")
        overskrift = _hvem(self.s.person[pid]) if pid is not None else "Ukendt person"
        tavse = [t for t in self.s.plan["ikke_foreslaaet"] if t["noegle"] == liste]
        note = "<p><small>Bliver kun i bogens tekst: " + escape("; ".join(f"{t['type']} »{t['trykt']}«" for t in tavse)) + "</small></p>" if tavse else ""
        return (f"<details><summary>{overskrift}: {len(raekker)}</summary><div class=\"par\"><div><h4>Siden viser nu</h4>{nu}</div><div><h4>Bogen</h4><blockquote>{escape(post['tekst'])}<br>"
                f"<small>Bogen, side {post['side']}</small></blockquote></div></div><table><tr><th>Hvad</th><th>Bogens ord</th><th>Hvad der sker</th><th>Side</th></tr>{''.join(raekker)}</table>{par}{note}</details>")

    def del_(self, overskrift: str, forklaring: str, valgt: list[tuple[str, dict]]) -> str:
        pr, par = defaultdict(list), defaultdict(str)
        for n, u in valgt:
            liste = self.s.oplysning[n]["liste"]
            pr[liste].append(self.linje(n, u))
            if "a" in u:        # en vielse uden spørgsmål viser også begge ægtefæller
                par[liste] += f'<h4>Vielsen kommer på dette ægteskab</h4><div class="par">{self.part(u["a"], u["family_id"])}{self.part(u["b"], u["family_id"])}</div>'
        orden = [p["record_key"] for p in self.s.plan["poster"]]
        return f"<h2>{overskrift} ({len(valgt)})</h2><p>{forklaring}</p>" + "".join(self.person(k, pr[k], par[k]) for k in sorted(pr, key=orden.index)) if valgt else ""

    def side(self) -> str:
        u = sorted(self.s.udfald.items())
        doede = [x for x in u if x[1]["skrives"] and x[1].get("doedsfald")]
        skrives = [x for x in u if x[1]["skrives"] and not x[1].get("doedsfald")]
        rest = [x for x in u if not x[1]["skrives"]]
        navne = {"titel": "En ny titel øverst på siden", "vielse": "Vielser, hvor en af de to har flere ægteskaber", "dato": "Datoer, der strider mod vores"}
        krop = [f"<h1>Præsenslisten og det, vi har</h1><p>{len(self.s.kort)} spørgsmål. {len(skrives) + len(doede)} oplysninger skrives uden spørgsmål, og {len(rest)} skrives ikke.</p>"]
        for slags, navn in navne.items():
            ks = [self.kort(k) for k in self.s.kort.values() if k["slags"] == slags]
            krop += [f"<h2>{navn} ({len(ks)})</h2>", *ks] if ks else []
        krop.append(self.del_("Dødsfald", "Bogen siger, at personen er død, og det ved vi ikke. Datoen kommer med. En redaktør skal selv registrere personen som død.", doede))
        krop.append(self.del_("Skrives uden spørgsmål", "Her er ingen tvivl. Fold en person ud for at se, hvad siden viser nu, og hvad bogen siger.", skrives))
        krop.append(self.del_("Skrives ikke", "Bogens tekst gemmes, men oplysningen kommer ikke på siden.", rest))
        krop.append(f'<section class="kort" data-kort="{SAMLET}"><h3>Er resten, som den skal være?</h3><p>Gælder alt under »Skrives uden spørgsmål«, »Dødsfald« og »Skrives ikke«.</p>'
                    + self.valg({"id": SAMLET}, "Ja, resten er rigtig", "Nej, stop. Intet skrives, før arket er lavet om") + "</section>")
        krop.append('<div id="bund"><span id="status"></span> <button id="hent" disabled>Hent svarene</button></div>')
        stil = ("<style>.par{display:grid;grid-template-columns:repeat(auto-fit,minmax(18rem,1fr));gap:1rem}.advarsel{background:#fdecea;border-left:4px solid #b3261e;padding:.5rem .75rem;margin:.5rem 0}"
                "h4{margin:.5rem 0}mark{background:#ffe9a8}summary{cursor:pointer;padding:.35rem 0}</style>")
        side = _SIDE.replace("<title>", CSP + "<title>", 1).replace("</head>", stil + "</head>", 1)
        # Kroppen til sidst, så bogens ord aldrig selv bliver udfyldt.
        return side.replace("%SUM%", self.s.sum).replace("%FIL%", "kernesvar.json").replace("%NOEGLE%", "svar").replace("%KROP%", "".join(krop))


# ---------------------------------------------------------------- filerne

def privat_mappe(sti: Path) -> Path:
    """Filen må kun ligge uden for git eller et sted, git ignorerer.  Kan git ikke svare, er svaret nej."""
    mappe = sti.resolve().parent
    krav(mappe.is_dir(), "ARK_MAPPE_FINDES_IKKE")
    if not any((m / ".git").exists() for m in (mappe, *mappe.parents)):
        return sti
    miljoe = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    try:
        r = subprocess.run(["git", "-C", str(mappe), "check-ignore", "-q", str(mappe / sti.name)], env=miljoe, capture_output=True)
    except OSError:
        raise TillaegFejl("ARK_MAPPE_I_GIT") from None
    krav(r.returncode == 0, "ARK_MAPPE_I_GIT")
    return sti


def _laes(sti: Path):
    return json.loads(sti.read_text(encoding="utf-8"))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    under = ap.add_subparsers(dest="hvad", required=True)
    n, p, b, a = (under.add_parser(x) for x in ("noder", "personer", "byg", "ark"))
    n.add_argument("--eksport", type=Path, required=True)
    for x in (n, p, b, a):
        x.add_argument("plan", type=Path)
        x.add_argument("--ud", type=Path, required=True)
    for navn in ("--eksport", "--kendte"):
        p.add_argument(navn, type=Path, required=True)
    for x in (b, a):
        for navn in ("--profiler", "--forslag", "--visning", "--personer"):
            x.add_argument(navn, type=Path, required=True)
    a.add_argument("--svar", type=Path, required=True)
    v = ap.parse_args(argv)
    try:
        privat_mappe(v.ud)
        plan = _laes(v.plan)
        if v.hvad in ("noder", "personer"):
            krav(kontrolsum(_laes(v.eksport)) == plan["eksport_sha256"], "EKSPORTEN_ER_EN_ANDEN")
        if v.hvad == "noder":
            ud = noder(laes_plan(plan), _laes(v.eksport))
            write_private_replace(v.ud, json.dumps(ud, ensure_ascii=False, indent=1) + "\n")
            print(json.dumps({"noder": len(ud)}))
            return 0
        if v.hvad == "personer":
            ud = kobl(laes_plan(plan), _laes(v.eksport), _laes(v.kendte))
            write_private_replace(v.ud, json.dumps(ud, ensure_ascii=False, indent=1) + "\n")
            print(json.dumps({"koblet": len(ud["personer"]), "ikke_fundet": len(ud["ikke_fundet"])}))
            return 0
        sag = Sag(plan, *(_laes(x) for x in (v.profiler, v.forslag, v.visning, v.personer)))
        if v.hvad == "byg":
            write_private_replace(v.ud, _Html(sag).side())
            print(json.dumps({"spoergsmaal": len(sag.kort), "skrives": sum(u["skrives"] for u in sag.udfald.values()), "skrives_ikke": sum(not u["skrives"] for u in sag.udfald.values())}))
        else:
            ark = sag.ark(v.svar.read_bytes())
            write_private_replace(v.ud, json.dumps(ark, ensure_ascii=False, indent=1) + "\n")
            print(json.dumps({k: len(ark[k]) for k in ("personer", "fakta", "vielser", "dispositioner")}))
    except TillaegFejl as e:
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

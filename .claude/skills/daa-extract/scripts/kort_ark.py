#!/usr/bin/env python3
"""Projektejerens klik-ark til L1b's kort (7b L1b): alle kort i én lokal HTML-fil, og svarene tilbage til en afgørelsespakke.

  kort_ark.py byg     --kaede <fase2/kaede.json> --godkendelse-input <fil> --ud <ny mappe> [--lokal-kopi]
                      [--tidligere-ark <mappe> --tidligere-ark-sha256 <sha> --tidligere-svar <fil>]...
  kort_ark.py indlaes (--ark <mappe> --ark-sha256 <sha> --svar <fil>)... --aktuelt <mappe> --ud <pakke.json> [--delvist] [--import-key <tekst>]
                      [--proeve-uden-godkendelse]

`byg` læser kædens frosne filer (gate-A/B, godkendelsens og tillæggets grundlag; mangler grundlaget endnu, spørger den udvælgerne, kun læsning)
og kort_ark_visning.sql, og skriver tre private filer (0600): `ark.html` (det, projektejeren åbner; ingen eksterne kald), `ark.json` (de samme kort;
dens sha256 er arkets hash) og `ark-kilder.json` (grundlaget, som `indlaes` prøver pakken mod). Kortene bygges med en tom pakke og kædens egne
sha-funktioner, så arket viser alle kort, også dem, der er besvaret i en målekørsel. Intet er forvalgt; med --tidligere-svar udfyldes projektejerens egne svar fra et tidligere ark, når kortet er
uændret, og de er mærket som hans. `byg` skriver aldrig oven i et andet ark.

Genbrug fra kopi til prod: `--aktuelt` er et ark, bygget mod den base, pakken skal bruges i (samme mappe som `--ark`, når det er den samme). Et svar
kommer kun med, når kortet findes dér med samme `binding_sha256` (arkets egen: nøglen, kædens `input_sha256`, bogens tekst, svarmulighederne, kandidaternes
oplysninger og det, svarene betyder). Resten stilles igen og tælles. Flere svarrunder flettes, og det nyeste svar, der passer, vinder. Kædens sha for dækning binder kun nøglen, og slægtens kun nøgle og slægter: derfor arkets egen
binding. Ægtefællernes kort findes først efter hovedgodkendelsen; byg og indlæs igen, når kæden stopper ved dem.

Er svarene et forslag fra en anden, står det i svarfilens valgfrie `afsender` {foreslaaet_af, godkendelse: null | {af, dato, svar_sha256}}. Uden en registreret
godkendelse af netop de svar (forslag_sha256; koden nævner den) afvises filen; --proeve-uden-godkendelse tager den alligevel. Så er hele pakken en prøve, uanset
hvor mange svarfiler den bygger på: det står i dens forseglede felt `svarkilde`, og kæden bruger den kun med --lokal-kopi. Uden `afsender` er svarene projektejerens egne.

»Ved ikke« om en person betyder, at personen ikke oprettes; om alt andet, at kortet stilles igen. Hver afgørelse bærer arkets hash i `begrundelse`.
Kandidater, der ikke er registreret som afdøde, vises kun med nummer (maskeret i SQL og igen her) og kan ikke vælges. Rapporten har kun antal og koder.
Kønskort opstår først efter S5: standser kæden ved dem, så byg arket igen (de andre svar gælder stadig), og indlæs begge svarfiler.
Exit 0 = skrevet, 2 = stoppet med en kode (stderr).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import tempfile
from collections import Counter
from datetime import date
from pathlib import Path
from typing import Any

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import bogtekst_vaern as bv  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import kandidatgate as kg  # noqa: E402
import run_import_chain as ric  # noqa: E402
import rygrad_udvaelg as ru  # noqa: E402
from afgoerelsespakke import SCHEMA_VERSION, PakkeFejl, input_sha256, validate_package  # noqa: E402
from private_io import PrivateIOError, write_private_replace  # noqa: E402
from reimport_profile import ProfileError, load_profile  # noqa: E402

ARK_SKEMA, SVAR_SKEMA = "kort-ark-v2", "kort-ark-svar-v2"
SKABELON = HER / "kort_ark.html"
VISNING_SQL = HER / "kort_ark_visning.sql"
ARTER = ("identitet", "doedsgrundlag", "slaegt", "navnepar", "hovedpost", "klausul", "koen")
PERSON_ARTER = ("identitet", "doedsgrundlag")
VED_IKKE = "ved_ikke"
UDE = (kg.OPRET_IKKE, VED_IKKE)      #: svar på identitet, der tager personen ud
NEJ = ("nej", VED_IKKE, kg.OPRET_IKKE)   #: svar på dødskortet, der tager personen ud
KAN_VAERE_NULEVENDE = "Kan være nulevende. Navn og oplysninger vises derfor ikke."
GRUNDE = {"hovedperson_ude": "Ikke nødvendigt: den person, bogen gifter vedkommende med, oprettes ikke.",
          "hovedperson_findes": "Ikke nødvendigt: hovedpersonen findes allerede i databasen, og så kan importen ikke oprette ægtefællen. Tilføj ægteskabet i Redaktionen.",
          "post_optaget": "Ikke nødvendigt: ægtefællen er en post, som importen efter dine svar ikke opretter som sin egen person. Tilføj ægteskabet i Redaktionen.",
          "gruppen_holder": "Ikke nødvendigt: posten bliver i gruppen, så længe den post, siden laves af, også er med.",
          "i_gruppen": "Ikke nødvendigt: posten er samme person som en anden post og får sin slægt derfra.",
          "taget_ud": "Ikke nødvendigt: du har svaret, at personen ikke skal oprettes.",
          "doedskort_nej": "Ikke nødvendigt: personen oprettes ikke, fordi du ikke har bekræftet, at vedkommende er død.",
          "bundet": "Ikke nødvendigt: personen findes allerede i databasen og har sin slægt dér.",
          "navnepar_ude": "Ikke nødvendigt: barnet eller forælderen oprettes ikke.",
          "slaegtstekst": "Ikke nødvendigt: teksten er en beskrivelse af slægten og bliver ikke til en person."}
#: Indgår i hvert korts binding. Hæv den, når et svar kommer til at betyde noget andet; så stilles kortene igen. En ren sproglig rettelse hæver den ikke.
BETYDNING = 2
#: Hvorfor et valg ikke kan bruges sammen med et andet svar (udled: spaerret).
SPAERRET = {"hovedperson_findes": "Kan ikke vælges: den person, bogen gifter vedkommende med, findes allerede i databasen, og så kan importen ikke oprette ægtefællen. "
                                  "Tilføj ægteskabet i Redaktionen.",
            "post_optaget": "Kan ikke vælges: efter dine andre svar opretter importen ikke den anden post som sin egen person."}
#: To svar, der ikke kan gælde samtidig (udled: konflikter).
KONFLIKTER = {"klynge_alene": "Du har svaret, at posten er samme person som andre i gruppen, men ingen af de andre er med. Mindst to skal have det svar; ellers ret dette.",
              "klynge_uden_post": "Gruppen kan kun blive til én person, når netop én af de poster, der er med, har en plads i stamtavlen. Ret svarene i gruppen.",
              "samme_par": "Med dine svar ville importen lave det samme ægteskab to gange mellem de samme to personer. Behold det ene kort, og vælg »Opret ikke personen« på det andet.",
              "gift_med_sig_selv": "Med dine svar ville en person blive gift med sig selv. Ret det ene svar.",
              "barn_er_foraelder": "Bogen siger, at den ene af de to er barn af den anden, men med dine svar bliver de samme person. Ret det ene svar.",
              "barn_som_aegtefaelle": "Med dine svar ville en person blive gift med sit eget barn. Vælg et andet svar for ægtefællen.",
              "barn_to_gange": "Bogen nævner barnet hos to forældre, der begge får deres egen side, og importen kan kun skrive barnet ét sted. Vælg »Opret ikke personen« på en af de tre; er alle "
                               "tre rigtige, så sig det til den, der kører importen: så kan det ene led tages ud i stedet."}
AAR_RE = re.compile(r"\b1[0-9]{3}\b|\b20[0-9]{2}\b")
STILLES_IGEN = "Intet afgøres nu. Spørgsmålet stilles igen, og importen venter på svaret."


class ArkFejl(Exception):
    def __init__(self, kode: str, besked: str = ""):
        self.kode = kode
        super().__init__(f"{kode}: {besked}" if besked else kode)


def _krav(betingelse: Any, kode: str, besked: str = "") -> None:
    if not betingelse:
        raise ArkFejl(kode, besked)


def _kanonisk(x: Any) -> str:
    return json.dumps(x, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def _sha(x: Any) -> str:
    return hashlib.sha256(_kanonisk(x).encode("utf-8")).hexdigest()


def ark_sha256(ark: dict) -> str:
    return _sha(ark)


# --- tekst ---------------------------------------------------------------------------------------------------------------------

def _dele(tekst: str, mark: list) -> list:
    """Teksten delt i [stykke, [mærker]], så browseren kan fremhæve uden at regne på tegnpositioner. `mark` er [(fra, til, mærke)]."""
    graenser = sorted({0, len(tekst), *(g for f, t, _ in mark for g in (f, t))})
    return [[tekst[f:t], sorted({m for mf, mt, m in mark if mf <= f and t <= mt})] for f, t in zip(graenser, graenser[1:]) if f < t]


def _find(tekst: str, soeg: "str | None") -> "tuple[int, int] | None":
    """Første forekomst; linjeskift og flere mellemrum tæller som ét, for navnet er tit renset og teksten er bogens."""
    ord_ = (soeg or "").split()
    m = re.search(r"\s+".join(map(re.escape, ord_)), tekst) if ord_ else None
    return m.span() if m else None


def _tekst(overskrift: str, tekst: str, *, passager=(), navne=(), aar=True) -> dict:
    mark = [(*s, "passage") for p in passager if (s := _find(tekst, p))]
    mark += [(*s, "navn") for n in navne if (s := _find(tekst, n))]
    mark += [(*m.span(), "aar") for m in AAR_RE.finditer(tekst)] if aar else []
    return {"overskrift": overskrift, "dele": _dele(tekst, mark)}


def _rk_vis(rk: str) -> str:
    return "uden nummer" if rk.startswith("record-") else "" if rk.startswith("slaegt-tekst:") else rk


def _naturlig(rk: str) -> list:
    return [int(x) if x.isdigit() else x for x in re.split(r"(\d+)", rk) if x]


# --- kortene ---------------------------------------------------------------------------------------------------------------------

def _valg(valg: str, tekst: str, konsekvens: str, noegleord: "str | None" = None, **ekstra) -> dict:
    return {"valg": valg, "tekst": tekst, "konsekvens": konsekvens, "noegleord": noegleord or valg, **ekstra}


def _spm(art: str, noegle: dict, sha: str, overskrift: str, valg: list, tekster: list, *, hjaelp=(), forslag=None, kandidater=(), poster=(), foelger=None, **ekstra) -> dict:
    """Ét spørgsmål = ét af kædens kort. `binding_sha256` er arkets egen: det, projektejeren så, da han svarede, og det, svaret betyder. `foelger` er
    betydningen som data (nøgler og antal, aldrig navne): hvad et svar udelader eller rammer. Teksterne indgår ikke, så en sproglig rettelse ikke
    stiller alle kort igen; ændres et svars betydning, hæves BETYDNING."""
    _krav(tekster and all(isinstance(t, str) and t.strip() for t in tekster), "ARK_TEKST_MANGLER", f"{art}: bogens tekst mangler, så kortet kan ikke stilles")
    binding = {"art": art, "noegle": noegle, "input_sha256": sha, "tekster": tekster, "kandidater": list(kandidater), "valg": [[v["valg"], bool(v.get("spaerret"))] for v in valg],
               "foelger": foelger, "betydning": BETYDNING}
    return {"id": _sha([art, noegle])[:16], "art": art, "noegle": noegle, "input_sha256": sha, "binding_sha256": _sha(binding), "overskrift": overskrift,
            "hjaelp": [h for h in hjaelp if h], "forslag": forslag, "valg": valg, "kandidater": list(kandidater), "poster": list(poster), **ekstra}


def _ens(a: "str | None", b: "str | None") -> bool:
    return (a or "").casefold().split() == (b or "").casefold().split()


class _Bygger:
    def __init__(self, k: dict):
        self.k, self.v, self.u = k, k["visning"], k["godkendelse"]
        self.valg = k.get("valg") or {}                      # profilens valg af regler (bim.kaedeprofil)
        self.skjulte = frozenset(k.get("udelukkede") or ())   # poster, hvis tekst, navn og årstal ikke vises (bogtekst_vaern)
        self.dg = {d["grundlag"]["persona_key"]: d for d in self.u["doedsgrundlag"]}
        self.rk = {m: d["noegle"]["record_key"] for m, d in self.dg.items()}
        self.gate = {m: (g, kl) for g in (k["gate_a"], k["gate_b"]) if g for m, kl in kg.alle_personer(g)}
        self.aabne: dict = {}
        for g in (k["gate_a"], k["gate_b"]):
            if g:
                tom = {"schema_version": SCHEMA_VERSION, "import_key": "ark", "profiles": [], "runner_output": [], "afgoerelser": []}
                self.aabne.update({c["persona_key"]: c for c in kg.aabne_kort(g, kg.gate_til_pakke(g, tom))})
        self.signaler = {(r["source_persona_id"], r["candidate_person_id"]): r["basis"]["signals"] for g in (k["gate_a"], k["gate_b"]) if g for r in g.get("registrering", [])}
        self.aegtefaeller = {a["persona_key"]: a for a in (k["tillaeg"] or {}).get("aegtefaeller", [])}
        self.persona = {rk: m for m, rk in self.rk.items()}
        delt = [ric._opdel_par(p["noegle"], set(self.persona)) for p in [*self.u["par"], *k["par"]] if p["vaerdi"]["klausuler"]]
        self.par = sorted({p for p in delt if p})   # (barn, forælder): dem, S8 skriver
        self.gaten = {m: kg.gatens_valg(kl, g["led"]) for m, (g, kl) in self.gate.items()}
        self.aliasser = {self.persona[e["record_key"]]: e for e in k.get("erklaeringer") or () if e["praedikat"] == "samme_person"}
        self.gaten.update({m: "ny_person" for m in self.aliasser if self.gaten[m] == "klynge"})   # som bim: posten bliver altid sin egen person
        self.klynger = self.byg_klynger()
        self.klynge = {m: x for x in self.klynger for m in x["medlemmer"]}

    def erklaeringer(self) -> list:
        """Erklæringerne som læsbare linjer: de er afgjort før arket, og svarene gælder sammen med dem."""
        def post(rk: str, maa_skjules: bool = False) -> str:
            _krav(rk in self.persona, "ARK_ERKLAERING_UKENDT", "en erklæring peger på en post, der ikke er en hovedpost i importen")
            if rk in self.skjulte:
                _krav(maa_skjules, "ARK_ERKLAERING_SKJULT", "en erklæring gælder en post, arket ikke må vise")
                return f"en skjult person (post {_rk_vis(rk)})"
            return f"{self.navn(self.persona[rk]) or 'uden navn'} (post {_rk_vis(rk)})"
        vielser, ud = {v["noegle"]: v["poster"] for v in self.u["noegler"]["vielser"]}, []
        for e in self.k["erklaeringer"]:
            if e["praedikat"] in ("vielse_konfidens", "aegteskab"):
                _krav(e["record_key"] in vielser, "ARK_ERKLAERING_UKENDT", "en erklæring peger på en vielse, der ikke er i importen")
                skjult = any(rk in self.skjulte for rk in vielser[e["record_key"]])
                hvad = f"Et ægteskab hos {' og '.join(post(rk, True) for rk in vielser[e['record_key']])} " + (
                    f"vises som »{e['valg']}«" if e["praedikat"] == "vielse_konfidens" else "laves ikke af importen, og ægtefællen oprettes ikke")
            else:
                m = bim.SAMME_PERSON_VALG_RE.fullmatch(e["valg"])
                hvad = f"{post(e['record_key'])} er samme person som " + (post(m.group("post")) if m.group("post") else f"nr. {m.group('person')} i databasen")
            # En begrundelse er fri tekst og kan nævne den skjulte.
            ud.append(f"{hvad}. " + ("Begrundelsen vises ikke." if e["praedikat"] in ("vielse_konfidens", "aegteskab") and skjult else e["begrundelse"]))
        return ud

    def erklaeringer_paa_tvaers(self) -> str:
        """Summen af erklæringerne uden importens eget id: en vielses nøgle er »<id bundet til importen>#<sum af bogens ord>«, så den er en anden i hver base. Posterne og bogens
        ord er de samme. Kan to af importens vielser ikke skelnes uden id'et, beholdes nøglen, og så gælder svaret kun i samme base."""
        faelles = lambda v: [v["poster"], v["noegle"].partition("#")[2]]  # noqa: E731
        alle = self.u["noegler"]["vielser"]
        antal = Counter(_kanonisk(faelles(v)) for v in alle)
        stabil = {v["noegle"]: faelles(v) for v in alle if antal[_kanonisk(faelles(v))] == 1}
        return _sha(sorted(({**e, "record_key": stabil.get(e["record_key"], e["record_key"])} for e in self.k["erklaeringer"]), key=_kanonisk))

    def navn(self, persona: str) -> "str | None":
        if self.er_skjult(persona):
            return bv.NAVN
        return (self.v["personaer"].get(persona) or {}).get("navn") or (self.aegtefaeller.get(persona) or {}).get("navn")

    def er_skjult(self, persona: str) -> bool:
        if not self.skjulte:
            return False
        a, praefiks = self.aegtefaeller.get(persona), self.valg.get("persona_key_prefix", "")
        return bv.post(persona, praefiks) in self.skjulte or a is not None and bv.aegtefaelle_skjult(a, self.skjulte, praefiks)

    def tekster(self, rk: str) -> list:
        t = (self.v["poster"].get(rk) or {}).get("tekster") or []
        _krav(t, "ARK_TEKST_MANGLER", f"post {rk}: bogens tekst mangler i visningen")
        return t

    def side(self, rk: str) -> str:
        p = self.v["poster"].get(rk) or {}
        fra, til = p.get("side_fra"), p.get("side_til")
        return "" if fra is None else f"side {fra}" if fra == til else f"side {fra}-{til}"

    def identitet(self, persona: str) -> dict:
        g, kl = self.gate[persona]
        return {"noegle": kg.persona_noegle(persona), "input_sha256": kg.persona_input_sha256(g, kl)}

    def kandidat(self, persona: str, pid: int) -> dict:
        p = self.v["personer"].get(str(pid)) or {"vises": False}
        if p.get("vises") is not True:
            return {"person_id": pid, "vises": False, "tekst": KAN_VAERE_NULEVENDE}
        egen = self.v["personaer"].get(persona) or {}
        sig = self.signaler.get((egen.get("id"), pid), [])
        navn = self.navn(persona)
        if self.er_skjult(persona):
            return {"person_id": pid, "vises": True, "skjult": bool(p.get("skjult")), "navn": bv.NAVN, "foedt": None, "doed": None, "aegtefaeller": [], "foraeldre": [],
                    "for": ["Programmet har fundet en lighed. Slå personen op i databasen, og sammenlign selv med bogen."], "imod": []}
        for_ = ["Navnet er det samme." if _ens(navn, p.get("navn")) else "Navnet ligner."]
        for_ += [t for s, t in (("birth", "Fødselsåret passer."), ("death", "Dødsåret passer.")) if s in sig]
        imod = [] if _ens(navn, p.get("navn")) else ["Navnet er ikke skrevet ens."]
        imod += [t for s, t in (("birth", "Fødselsåret kan ikke sammenlignes: det mangler i bogen eller i databasen."),
                                ("death", "Dødsåret kan ikke sammenlignes: det mangler i bogen eller i databasen.")) if s not in sig]
        return {"person_id": pid, "vises": True, "skjult": bool(p.get("skjult")), **{f: p.get(f) for f in ("navn", "foedt", "doed")},
                **{f: sorted(p.get(f) or []) for f in ("aegtefaeller", "foraeldre")},   # sorteret her: prods og kopiens sortering er ikke ens
                 "for": for_, "imod": imod}

    def minder_om(self, persona: str) -> list:
        """Grænsepar: gaten siger kun, at posten minder om en anden, ikke hvem. De andre grænsekort i samme led, der deler et ord i navnet."""
        ordene = lambda m: {o for o in re.findall(r"\w{3,}", (self.navn(m) or "").casefold()) if not self.er_skjult(m)}  # noqa: E731
        led = self.gate[persona][0]["led"]
        andre = [m for m, c in self.aabne.items() if m != persona and "graensepar" in c["aarsag"] and self.gate[m][0]["led"] == led]
        return sorted([m for m in andre if ordene(m) & ordene(persona)] or andre)

    def postnoegle(self, persona: str) -> str:
        """Posten, personen står i: hovedpostens egen, eller for en ægtefælle hovedpersonens (nøglen er <post>#<sted i teksten>)."""
        return self.rk.get(persona) or persona.split("#")[0]

    def byg_klynger(self) -> list:
        """Led A's grupper med flere poster. Programmets egen gruppe uden netop én post med plads i stamtavlen kan intet svar her løse: det siges ved bygningen."""
        placerede, ud = set(self.u["stamtavle_personas"]), []
        for kl in self.k["gate_a"]["klynger"]:
            medlemmer = [m for m in kl["medlemmer"] if m not in self.aliasser]
            if len(kl["medlemmer"]) > len(medlemmer) == 1 and self.gaten[medlemmer[0]] == "klynge":
                self.gaten[medlemmer[0]] = "ny_person"
            if len(medlemmer) > 1:
                g = {"medlemmer": sorted(medlemmer), "placerede": sorted(placerede & set(medlemmer)), "af_programmet": self.gaten[medlemmer[0]] == "klynge"}
                _krav(not g["af_programmet"] or len(g["placerede"]) == 1, "ARK_KLYNGE_UDEN_OPRETTELSESPOST", f"gruppen med {kl['medlemmer'][0]} har {len(g['placerede'])} poster "
                      "med plads i stamtavlen; kæden kan ikke vælge, hvilken der skal blive til siden (MANIFEST_OPRETTELSESPOST_MANGLER)")
                ud.append(g)
        return sorted(ud, key=lambda g: g["medlemmer"])

    def egne(self, m: str) -> list:
        return [list(c["persona_keys"]) for c in self.gate[m][1]["egne_kandidater"]] if m in self.aegtefaeller else []

    def hovedpersoner(self, m: str) -> list:
        return sorted(v["hovedperson"] for v in self.aegtefaeller[m]["vielser"])

    def maaske_samme_aegteskab(self, m: str) -> bool:
        """Kan hendes ægteskab også stå på en anden ægtefælles kort (begge parter har egen post, eller to er den samme post)? Kædens regel: _dobbeltpar_kort."""
        parter = lambda n: (set(self.hovedpersoner(n)), {x for c in self.egne(n) for x in c})  # noqa: E731
        h, e = parter(m)
        return any((e & h2 and h & e2) or (h & h2 and e & e2) for h2, e2 in (parter(n) for n in self.aegtefaeller if n != m))

    def kan_ikke_oprettes(self, m: str) -> "str | None":
        """Hvorfor importen ikke kan oprette ægtefællen (kædens regel: bim.uden_opretteligt_navn), ellers None."""
        navn = self.aegtefaeller[m]["navn"]
        return None if not bim.uden_opretteligt_navn(navn) else "Navnet har en titel i sig, og importen opretter ingen med en titel som navn." if (navn or "").strip() else \
            "Personen står uden navn i bogen, og importen opretter ingen uden navn."

    def programmets_valg(self, persona: str, tekster: list) -> "dict | None":
        """Et spørgsmål om noget, programmet selv har afgjort, men som et andet svar kan gøre umuligt: gruppens andre poster, når posten med pladsen tages
        ud; et ægteskab, der står hos begge parter; en ægtefælle med en titel i navnet, som importen ikke kan oprette. Kæden tager svaret i samme form."""
        g, m = self.klynge.get(persona), persona
        ekstra: dict = {}
        ja = None
        if g and g["af_programmet"] and len(g["medlemmer"]) > 2 and persona not in g["placerede"] and not self.dg[g["placerede"][0]]["grundlag"]["regel_opfyldt"]:
            ekstra["kun_hvis"] = g["placerede"][0]
            overskrift, hjaelp = "Hvad skal der ske med posten?", ["Programmet har samlet posten med andre: " + "; ".join(self.navn(x) or "uden navn" for x in g["medlemmer"] if x != m)
                                                                 + ". Den post, siden skulle laves af, kommer ikke med. Kun én af de andre kan blive til en side."]
            ja = _valg("klynge", "Lav siden ud fra denne post", "Posten bliver til personens side. Vælg »Opret ikke personen« på gruppens andre poster.")
        elif m in self.aegtefaeller and self.gaten[m] == "ny_person" and self.kan_ikke_oprettes(m):
            overskrift, hjaelp = "Personen kan ikke oprettes automatisk", [self.kan_ikke_oprettes(m) + " Opret personen i Redaktionen bagefter."]
        elif m in self.aegtefaeller and self.gaten[m] == "klynge" and self.maaske_samme_aegteskab(m):
            post = self.egne(m)[0][0]
            overskrift, hjaelp = "Skal ægteskabet laves herfra?", [f"Programmet har afgjort, at ægtefællen er bogens post {_rk_vis(self.rk.get(post, post))}. Ægteskabet kan også stå på et "
                                                                "andet kort; det må kun laves ét af stederne."]
            ja = _valg("klynge", "Ja, lav ægteskabet herfra", "De to poster bliver gift med hinanden. Står ægteskabet også på et andet kort, så vælg »Opret ikke personen« dér.")
        else:
            return None
        ude = "Bogens tekst bliver liggende som kilde, men " + ("der laves ingen side ud fra denne post." if m not in self.aegtefaeller else "der laves intet ægteskab ud fra dette sted. "
                                                                 "Den anden post får stadig sin egen side." if ja else "der laves ingen side og intet ægteskab ud fra dette sted.")
        return _spm("identitet", kg.persona_noegle(m), self.identitet(m)["input_sha256"], overskrift,
                    [*([ja] if ja else []), _valg(kg.OPRET_IKKE, "Opret ikke personen" if m not in self.aegtefaeller or not ja else "Nej, udelad det her", ude),
                     _valg(VED_IKKE, "Ved ikke", "Det samme som at udelade det. Det kan tilføjes senere i Redaktionen.")],
                    tekster, hjaelp=hjaelp, foelger=self.foelger(m), forbindelser=[], **ekstra)

    def foelger(self, m: str, forbindelser: "dict | None" = None) -> dict:
        """Betydningen af kortets svar som nøgler og antal (_spm): gruppen, hovedpersonerne og de forbindelser, »samme person« udelader."""
        return {"gruppe": self.klynge.get(m), "hovedpersoner": self.hovedpersoner(m) if m in self.aegtefaeller else [], "udelades": forbindelser}

    def forbindelser(self, persona: str) -> tuple:
        """Det, importen udelader, når hovedposten er en person, der findes i forvejen (ric.familie_udfald og aegteskab_opgaver): (nøgler, linjer til kortet)."""
        rk = self.rk[persona]
        boern, foraeldre = [b for b, f in self.par if f == rk], [f for b, f in self.par if b == rk]
        vielser = {v["noegle"] for v in self.u["noegler"]["vielser"] if rk in v["poster"]}
        gift = sorted({self.navn(e) or "en ægtefælle uden læseligt navn" for e, a in self.aegtefaeller.items() if any(v["hovedperson"] == persona for v in a["vielser"])})
        post = lambda x: f"{self.navn(self.persona[x]) or 'uden navn'} (post {_rk_vis(x)})"  # noqa: E731
        linjer = [*(f"Barn: {post(x)}" for x in boern), *(f"Forælder: {post(x)}" for x in foraeldre)]
        linjer += [f"Ægteskab med {n}" for n in gift] or ([f"{len(vielser)} ægteskab" + ("er" if len(vielser) > 1 else "")] if vielser else [])
        # de ægteskaber, der står hos den anden part, og hvor programmet har afgjort, at ægtefællen er denne post
        hos = sorted({h for m in self.aegtefaeller if self.gaten[m] == "klynge" and any(persona in e for e in self.egne(m)) for h in self.hovedpersoner(m)} - {persona})
        linjer += [f"Ægteskab med {post(self.rk[h])}" for h in hos if h in self.rk]
        return {"boern": boern, "foraeldre": foraeldre, "aegteskaber": len(vielser), **({"aegteskaber_hos": hos} if hos else {})}, linjer

    def identitetskort(self, persona: str, tekster: list) -> "dict | None":
        kort = self.aabne.get(persona)
        if kort is None:
            return self.programmets_valg(persona, tekster)
        led = self.gate[persona][0]["led"]
        kand = [self.kandidat(persona, c["person_id"]) for c in kort["prod_kandidater"]]
        egne = kort.get("egne_kandidater", [])
        hovedperson = self.aegtefaeller[persona]["vielser"][0]["hovedperson"] if led == "B" else None
        gift = self.navn(hovedperson) or "hovedpersonen" if hovedperson else ""
        udelades, forbindelser = self.forbindelser(persona) if led == "A" and kand else (None, [])
        uden = self.kan_ikke_oprettes(persona) if led == "B" else None
        i_gruppe = led == "A" and "klynge" in kort["valg"] and persona in self.klynge
        valg = [_valg("ny_person", "Nej, det er en anden person: opret en ny" if kand or egne else "Nej, opret posten som sin egen person" if i_gruppe else "Opret personen",
                      "Personen får sin egen side ud fra bogen" + (f", og ægteskabet med {gift} bliver lavet." if led == "B" else ".") + (" Er det alligevel den samme, får databasen to sider om samme person, som skal slås sammen bagefter."
                                                                    if kand or egne or "graensepar" in kort["aarsag"] else ""),
                      **({"spaerret": "Kan ikke vælges: " + uden[0].lower() + uden[1:] + " Opret personen i Redaktionen."} if uden else {}))]
        for c in kand:
            valg.append(_valg(f"kort_samme:{c['person_id']}", f"Ja, det er samme person som nr. {c['person_id']}" + (f", {c['navn']}" if c["vises"] else ""),
                              "Der oprettes ingen ny side. Bogens post knyttes til den person, der findes, men der føjes intet til siden: nye oplysninger skrives i Redaktionen. "
                              + ("Importen laver heller ikke personens børn, forældre og ægteskaber fra bogen; også de laves i Redaktionen." if led == "A" else
                                 f"Ægteskabet med {gift} kommer på, når importen udgives, hvis importen selv opretter {gift}. Ellers laves det i Redaktionen."), **self.spaerret(c)))
            if led == "A" and self.valg:   # kun en ældre udgaves regler: begge poster kan have deres egen plads i stamtavlen
                valg.append(_valg(f"samme_person:{c['person_id']}", f"Ja, det er samme person som nr. {c['person_id']}, men behold også bogens post", "Posten får sin egen side med bogens tekst, børn, forældre "
                                  "og ægteskaber, og de to forbindes, så læseren møder dem som én person.", **self.spaerret(c)))
        for c in egne:
            post = c["persona_keys"][0]
            valg.append(_valg(f"klynge:{post}", f"Ja, det er samme person som bogens post {_rk_vis(self.rk.get(post, post))}, {self.navn(post) or 'uden navn'}",
                              f"De bliver én person, og ægteskabet med {gift} bliver lavet. Siden laves ud fra den post; det, bogen skriver her om ægtefællen, føjes ikke til."))
        if i_gruppe:
            valg.append(_valg("klynge", "Ja, posterne i gruppen er samme person", "De bliver én person. Siden laves ud fra den post, der har en plads i stamtavlen; det, de andre poster fortæller om "
                              "personen selv, føjes ikke til. Børn og ægteskaber fra alle posterne kommer med, men står forældrene kun i en af de andre, laves den forbindelse i Redaktionen.",
                              **({} if self.klynge[persona]["placerede"] else {"spaerret": "Kan ikke vælges: ingen af posterne har en plads i stamtavlen, så importen ved ikke, hvilken siden "
                                                                                          "skal laves af. Opret den ene, og vælg »Opret ikke personen« på de andre."})))
        ude = "Bogens tekst bliver liggende som kilde, men der kommer ingen ny side om personen. " + ("Forbindelser til børn, forældre og ægtefæller gennem personen udelades." if led == "A" else
                                                                                                   f"Ægteskabet med {gift} oprettes heller ikke.")
        valg += [_valg(kg.OPRET_IKKE, "Opret ikke personen", ude),
                 _valg(VED_IKKE, "Ved ikke", "Som »Opret ikke personen«: der kommer ingen ny side. Du kan tilføje personen senere i Redaktionen.")]
        hjaelp, naer = [], self.minder_om(persona) if "graensepar" in kort["aarsag"] else []
        if persona in self.aliasser:
            valg = [v if v["valg"] == "ny_person" else {**v, "spaerret": "Kan ikke vælges: posten er erklæret samme person som en anden (se øverst i arket) og skal have sin egen side."} for v in valg]
            hjaelp.append("Posten er erklæret samme person som en anden; se øverst i arket. Er det forkert, så svar ikke, og sig til.")
        if "uden_navn" in kort["aarsag"]:
            hjaelp.append("Der spørges, fordi bogen ikke giver et navn, vi kan læse sikkert.")
        if naer:
            hjaelp.append(("Der spørges, fordi personen minder om en anden, bogen nævner: " if len(naer) == 1 else "Der spørges, fordi personen minder om en eller flere af disse, som bogen også nævner: ")
                          + "; ".join(f"{self.navn(m) or 'uden navn'} (post {_rk_vis(self.postnoegle(m))})" for m in naer) + ". Er de samme person, så opret den ene, og vælg "
                          "»Opret ikke personen« på den anden.")
        andre = [self.navn(m) or "uden navn" for m in self.gate[persona][1]["medlemmer"] if m != persona]
        if andre:
            med = self.klynge.get(persona, {}).get("placerede", [])
            hjaelp.append("Gruppen er: " + "; ".join(f"{self.navn(m) or 'uden navn'} (post {_rk_vis(self.postnoegle(m))}" + (", plads i stamtavlen)" if m in med else ")")
                                                     for m in sorted(self.gate[persona][1]["medlemmer"])) + ". Svar på hver post for sig."
                          + (" Højst én af dem, der er med, må have en plads i stamtavlen." if len(med) > 1 else ""))
        return _spm("identitet", kg.persona_noegle(persona), kort["input_sha256"], "Er det samme person?" if kand or egne or i_gruppe else "Skal personen oprettes?", valg,
                    [*tekster, *(t for m in naer for t in self.tekster(self.postnoegle(m)))], hjaelp=hjaelp, kandidater=kand, foelger=self.foelger(persona, udelades), forbindelser=forbindelser,
                    ekstra_tekster=[_tekst(f"Bogens tekst om {self.navn(m) or 'personen uden navn'}, post {_rk_vis(self.postnoegle(m))}", t, navne=[self.navn(m)])
                                    for m in naer for t in self.tekster(self.postnoegle(m))])

    @staticmethod
    def spaerret(c: dict) -> dict:
        """Det, serveren og kæden afviser (KAEDE_MAALPERSON_IKKE_AFDOED og KAEDE_MAALPERSON_SKJULT), kan ikke vælges."""
        if not c["vises"]:
            return {"spaerret": "Kan ikke vælges, før personen er registreret som afdød i Redaktionen. Er det samme person, så vælg »Opret ikke personen«."}
        if c["skjult"]:
            return {"spaerret": "Kan ikke vælges, så længe personen er skjult for læserne: importen må ikke knytte noget til en skjult person. Er det samme person, så skal personen først gøres "
                                "synlig i Redaktionen (og du skal have et nyt ark); ellers vælg »Opret ikke personen«, og skriv resten ind i Redaktionen."}
        return {}

    def doedskort(self, noegle: dict, grundlag: dict, tekster: list, naboer: "str | None" = None, *, delt: bool = False, ident: "dict | None" = None) -> "dict | None":
        """`ident`: spørgsmålet om identiteten på samme kort. Et »nej« her svarer også på det (personen oprettes ikke), så det indgår i bindingen: får personen et nyt
        eller ændret identitetskort, stilles begge igen. `delt`: teksten nævner flere ægtefæller, og ingen spørger om identiteten: så kan bogens »eller« betyde, at det var den anden."""
        if grundlag["regel_opfyldt"]:
            return None
        aar = sorted({int(a) for t in tekster for a in AAR_RE.findall(t)})
        hovedpost = "record_key" in noegle
        skjult = self.er_skjult(grundlag["persona_key"])
        regel2 = grundlag.get("regel") == 2
        over = [a for a in grundlag["foedselsaar" if regel2 else "aarstal"] if a > grundlag["graense"]]
        hvorfor = "Der spørges, fordi personen kan leve i dag. Slå posten op i bogen." if skjult else \
            f"Der spørges, fordi bogen ikke giver et sikkert fødselsår senest {grundlag['graense']} eller en sikker død, eller fordi årstallene ikke passer sammen." if regel2 and not over else \
            f"Der spørges, fordi personen efter bogen er født {over[-1]}, som er efter {grundlag['graense']}, og døden ikke er bekræftet." if regel2 else f"Der spørges, fordi bogen nævner {over[-1]}, som er efter {grundlag['graense']}." if over else "Der spørges, fordi bogen ikke giver personen et årstal, vi kan bruge som bevis."
        forslag = f"Død. Det seneste årstal i teksten er {aar[-1]}, langt før {grundlag['graense']}." if aar and aar[-1] < grundlag["graense"] - 100 and not over and not skjult else None
        ude = ("Personen oprettes ikke. Bogens tekst bliver liggende som kilde, men forbindelser gennem personen (børn, forældre og ægtefæller) udelades." if hovedpost else
               "Personen oprettes ikke ud fra dette sted, og ægteskabet laves ikke. Bogens tekst bliver liggende som kilde.")
        return _spm("doedsgrundlag", noegle, bim.doedskort_sha(grundlag, tekster), "Er personen død?",
                    [_valg("afdoed", "Ja, personen er død", "Personen regnes for afdød. Opretter importen en side om personen, bliver den synlig for læserne, når importen er udgivet, i dag også uden login. Er personen død inden for de seneste ti år, er den skjult for gæster, til de ti år er gået."),
                     *([_valg(bim.KAN_LEVE, "Personen kan leve i dag", "Personen oprettes som levende og er skjult for læserne. Kan kun vælges, når personen oprettes som en ny person.")]
                       if hovedpost and self.valg.get("kan_leve") is True else []),
                     _valg("nej", "Nej, personen kan være i live" if not (hovedpost and self.valg.get("kan_leve") is True) else "Opret ikke personen", ude),
                     *([_valg(kg.OPRET_IKKE, "Opret ikke: bogen mener en anden", "Brug det, når teksten siger »eller«, og det er den anden, der skal oprettes. " + ude)] if delt else []),
                     _valg(VED_IKKE, "Ved ikke", ude + " Du kan tilføje personen senere i Redaktionen.")],
                    tekster, hjaelp=[hvorfor, naboer], forslag=forslag, foelger={"identitet": ident and ident["binding_sha256"]})

    def nabo_aar(self, rk: str) -> "str | None":
        """Årstal hos de andre poster på samme side: et holdepunkt, når posten selv ingen har."""
        p = self.v["poster"].get(rk) or {}
        aar = [a for m, d in self.dg.items() if self.rk[m] != rk and self.rk[m] not in self.skjulte and (q := self.v["poster"].get(self.rk[m])) and p.get("side_fra") is not None
               and q["side_fra"] <= p["side_til"] and p["side_fra"] <= q["side_til"] for a in d["grundlag"]["aarstal"]]
        return f"De andre poster på samme side har årstal mellem {min(aar)} og {max(aar)}." if aar else None

    def slaegtskort(self, s: dict) -> dict:
        slugs, navne, p = sorted(set(s["struktur_noegler"])), self.v["slaegter"], self.v["poster"].get(s["record_key"]) or {}
        paa_siden = sorted({q["slaegt"] for q in self.v["poster"].values() if q["slaegt"] in slugs and q["side_fra"] <= p.get("side_til", -1) and p["side_fra"] <= q["side_til"]})
        grundlag = {"art": "slaegt", "record_key": s["record_key"], "struktur_noegler": slugs}
        return _spm("slaegt", {"record_key": s["record_key"], "klasse": "disposition"}, input_sha256(kg.KORT_ART, grundlag), "Hvilken slægt hører personen til?",
                    [*(_valg(x, navne.get(x, x), f"Personen kommer til at stå under slægten {navne.get(x, x)}.") for x in slugs), _valg(VED_IKKE, "Ved ikke", STILLES_IGEN)],
                    self.tekster(s["record_key"]), hjaelp=["Posten står uden nummer i bogen, så programmet kan ikke selv se slægten."],
                    forslag=f"{navne.get(paa_siden[0], paa_siden[0])}. De andre poster på samme side hører til den slægt." if len(paa_siden) == 1 else None)

    def navneparkort(self, n: dict) -> dict:
        t = {f: self.tekster(n[f]) for f in ("barn", "foraelder")}
        foraelder = self.navn(self.persona.get(n["foraelder"], "")) or "uden navn"
        return _spm("navnepar", ric._navnepar_noegle(n), ric.navnepar_sha(n, {n[f]: t[f] for f in t}), "Må importen udelade forbindelsen til forælderen?",
                    [_valg(ric.NAVNEPAR_VALG, "Ja, importer uden forbindelsen", "Importen laver ikke forbindelsen mellem barnet og den mulige forælder. Den kan laves i Redaktionen bagefter."),
                     _valg(VED_IKKE, "Ved ikke", STILLES_IGEN)],
                    [*t["barn"], *t["foraelder"]], hjaelp=[f"Et navn i teksten tyder på, at forælderen er {foraelder} (post {_rk_vis(n['foraelder'])}), men bogen skriver det ikke "
                                                           "direkte. Importen må derfor ikke selv lave forbindelsen."], poster=[n["barn"], n["foraelder"]],
                    ekstra_tekster=[_tekst(f"Den mulige forælder: post {_rk_vis(n['foraelder'])}", x, navne=[self.navn(self.persona.get(n["barn"], ""))]) for x in t["foraelder"]])

    def koenskort(self, persona: str) -> "dict | None":
        """Kædens kort af arten koen (rygrad_udvaelg.koen_kort): titlerne om personen er uenige om kønnet, eller en af dem kan ikke læses. Kun ét svar lukker det."""
        element = next((e for e in self.k.get("koen", []) if e["noegle"]["persona_key"] == persona), None)
        kort = ru.koen_kort([element]) if element else []
        if not kort:
            return None
        titler = [] if self.er_skjult(persona) else sorted({t for x in element["grundlag"]["kilder"] if x["status"] != "rejected" and isinstance(
            t := x["vaerdi"].get("raw") if isinstance(x["vaerdi"], dict) else x["vaerdi"], str) and t.strip()})
        hvorfor = "Bogens titler om personen peger på hvert sit køn" if kort[0]["grund"] == "uenig" else "Programmet kan ikke læse kønnet ud af bogens titler"
        return _spm("koen", kort[0]["noegle"], kort[0]["input_sha256"], "Må kønnet stå tomt?",
                    [_valg("lad_staa_tom", "Ja, importer uden køn", "Personen får intet køn ved importen. Det kan sættes i Redaktionen bagefter."), _valg(VED_IKKE, "Ved ikke", STILLES_IGEN)],
                    self.tekster(self.postnoegle(persona)), hjaelp=[hvorfor + (": " + "; ".join(titler) if titler else "") + "."], foelger={"titler": titler})

    def klausulkort(self, rk: str, f: dict) -> dict:
        noegle, n = f["occurrence_key"], f["frie"]
        ukendt = any(re.search(r"\bN\.? ?N\b", x) for x in f["klausuler"])
        return _spm("klausul", {"record_key": noegle, "praedikat": "klausul", "klasse": "disposition"}, input_sha256(kg.KORT_ART, {"art": "klausul", "noegle": noegle}),
                    "Er det et ægteskab, hvor ægtefællen ikke er nævnt?",
                    [_valg(f"overset_godkendt-{n}", "Ja, et ægteskab uden en kendt ægtefælle", "Der oprettes ingen ægtefælle; ægteskabet står kun i bogens tekst.", "ja"),
                     _valg(f"ikke_aegteskab-{n}", "Nej, stedet handler ikke om et ægteskab for personen", "Der oprettes intet, og stedet noteres som gennemgået.", "nej"),
                     _valg(VED_IKKE, "Ved ikke", STILLES_IGEN)],
                    [*f["klausuler"], *self.tekster(rk)], poster=[rk], forslag="Ja. Bogen skriver NN om en ægtefælle, den ikke kender." if ukendt else None)

    def post(self, persona: "str | None", rk: str, type_: str, titel: str, spoergsmaal: list, tekster: list, **ekstra) -> dict:
        return {"id": _sha([type_, persona or rk])[:16], "type": type_, "persona_key": persona, "record_key": rk, "titel": titel, "post": _rk_vis(rk), "side": self.side(rk),
                "tekster": tekster, "spoergsmaal": [q for q in spoergsmaal if q], "fakta": self.fakta(persona), "deler": [], **ekstra}

    def fakta(self, persona: "str | None") -> list:
        p = self.v["personaer"].get(persona) or {}
        return [f"{ord_}: {p[f]}" for f, ord_ in (("foedt", "Født"), ("doed", "Død")) if p.get(f)]

    def byg(self) -> tuple:
        slaegt = {s["record_key"]: s for s in self.u["slaegt"] if s["struktur_noegler"]}
        navnepar: dict = {}
        for n in self.k["navnepar"]:
            navnepar.setdefault(n["barn"], []).append(n)
        poster = []
        for m, d in self.dg.items():
            rk, t = self.rk[m], d["tekster"]
            alt = self.tekster(rk)
            par = navnepar.pop(rk, [])
            ident = self.identitetskort(m, alt)
            q = [ident, self.doedskort(d["noegle"], d["grundlag"], t, self.nabo_aar(rk), ident=ident), self.slaegtskort(slaegt[rk]) if rk in slaegt else None,
                 *(self.navneparkort(n) for n in par), self.koenskort(m)]
            if any(q):
                # navnepar: det navn i barnets tekst, som peger på forælderen (fornavnet, for bogen skriver sjældent hele navnet)
                peger = [(self.navn(next((x for x, r in self.rk.items() if r == n["foraelder"]), "")) or "").split(" ")[0] for n in par]
                poster.append(self.post(m, rk, "post", self.navn(m) or "Person uden læseligt navn", q, [_tekst("Bogens tekst", x, navne=[self.navn(m)], passager=peger) for x in alt]))
        _krav(not navnepar, "ARK_NAVNEPAR_UKENDT", f"{len(navnepar)} navnepar har et barn, der ikke er en hovedpost i importen")
        poster.sort(key=lambda k: (not any(q["art"] == "identitet" for q in k["spoergsmaal"]), (self.v["poster"].get(k["record_key"]) or {}).get("side_fra") or 0,
                                   [str(x).zfill(6) for x in _naturlig(k["record_key"])]))
        tekstposter, samlet = [], []
        for h in self.u["huller"]:
            rk, klausuler = h["record_key"], [self.klausulkort(h["record_key"], f) for f in h["forekomster"]]
            if h["uden_person"] or h["uden_klausuler"]:
                n = {"record_key": rk, "praedikat": "hovedpost", "klasse": "disposition"}
                q = _spm("hovedpost", n, input_sha256(kg.KORT_ART, {"art": "hovedpost", "noegle": rk}), "Er det en tekst om slægten og ikke om en person?",
                         [_valg("ikke_oprettet", "Ja, der skal ikke laves en person af den", "Teksten bliver liggende som kilde til slægten, og der oprettes ingen person."), _valg(VED_IKKE, "Ved ikke", STILLES_IGEN)],
                         self.tekster(rk), poster=[rk], hjaelp=["Programmet fandt ingen person at oprette i teksten." if h["uden_person"] else "Teksten kunne ikke deles i sætninger."])
                titel = f"Teksten om slægten {self.v['slaegter'].get(rk.split(':', 1)[-1], '')}".strip() if rk.startswith("slaegt-tekst:") else f"Post {_rk_vis(rk)}"
                tekstposter.append(self.post(None, rk, "slaegtstekst", titel, [q, *klausuler],
                                             [_tekst("Bogens tekst", x, passager=[c for f in h["forekomster"] for c in f["klausuler"]]) for x in self.tekster(rk)]))
            else:
                persona = next((m for m, r in self.rk.items() if r == rk), None)
                for f, q in zip(h["forekomster"], klausuler):
                    q["titel"], q["side"], q["post"] = self.navn(persona) or "Uden navn", self.side(rk), _rk_vis(rk)
                    q["tekster"] = [_tekst("Bogens tekst", x, passager=f["klausuler"]) for x in self.tekster(rk)]
                    samlet.append((_naturlig(rk), q))
        kort = poster + tekstposter
        if samlet:
            kort.append({**self.post(None, "", "samlet", "Ægteskaber, hvor bogen ikke nævner ægtefællen", [q for _, q in sorted(samlet, key=lambda x: [str(y).zfill(6) for y in x[0]])], []),
                         "post": "", "id": "samlet-klausul"})
        delt = ric.delte_klausuler(list(self.aegtefaeller.values()))
        kl_tekst = {m: [v["klausul"] for v in a["vielser"]] for m, a in self.aegtefaeller.items()}   # bekræftelsen gælder netop den tekst, der blev læst
        grupper = [{"art": "delt", "id": _sha(["delt", *([m, kl_tekst[m]] for m in g)])[:16], "personer": list(g), "navne": [self.navn(m) or "uden navn" for m in g]} for g in delt]
        hustruer = []
        for m, a in self.aegtefaeller.items():
            h, klausuler = a["vielser"][0]["hovedperson"], [v["klausul"] for v in a["vielser"]]
            _krav(all(isinstance(x, str) and x.strip() for x in klausuler), "ARK_TEKST_MANGLER", f"{m}: vielsens tekst i bogen mangler, så kortet kan ikke stilles")
            rk = self.rk.get(h) or self.postnoegle(m)
            ident = self.identitetskort(m, klausuler)
            q = [ident, self.doedskort({"persona_key": m, "klasse": "person_from_persona"}, a["doedsgrundlag"], klausuler,
                                                                   self.hovedpersonens_aar(h) or self.nabo_aar(rk),
                                                                   delt=ident is None and any(m in g["personer"] for g in grupper), ident=ident), self.koenskort(m)]
            if not any(q):
                continue
            hele = [_tekst(f"Bogens tekst hos {self.navn(h) or 'hovedpersonen'}", x, passager=klausuler, navne=[self.navn(m)]) for x in self.tekster(rk)]
            hustruer.append(((self.v["poster"].get(rk) or {}).get("side_fra") or 0, [str(x).zfill(6) for x in _naturlig(rk)], m,
                             self.post(m, rk, "aegtefaelle", self.navn(m) or "Ægtefælle uden læseligt navn", q, hele, hovedperson_navn=self.navn(h) or "uden navn", deler=[g["id"] for g in grupper if m in g["personer"]])))
        ukendte = {e["noegle"]["persona_key"] for e in self.k.get("koen", [])} - self.dg.keys() - self.aegtefaeller.keys()
        _krav(not any(ru.koen_kort([e]) for e in self.k.get("koen", []) if e["noegle"]["persona_key"] in ukendte), "ARK_KOEN_UKENDT",
              "et kønskort er om en person, arket ikke kender som hovedpost eller ægtefælle")
        par = [[self.persona[b], self.persona[f]] for b, f in self.par]
        for g in self.samme_person(poster, par):
            grupper.append(g)
            for x in poster:
                x["deler"] += [g["id"]] if x["persona_key"] in g["personer"] else []
        kort += [x[-1] for x in sorted(hustruer, key=lambda x: x[:3])]
        vist = {k["persona_key"] for k in kort}
        personer = {m: {"led": g["led"], "gaten": self.gaten[m], "input_sha256": self.identitet(m)["input_sha256"], "post": self.postnoegle(m),
                        "hovedpersoner": self.hovedpersoner(m) if m in self.aegtefaeller else [], "egne": self.egne(m)} for m, (g, _) in self.gate.items()}
        return kort, [g for g in grupper if vist & set(g["personer"])], personer, self.klynger, par

    def samme_person(self, poster: list, par: list) -> list:
        """Hvert par hovedposter, der har den samme kandidat i databasen: vælger projektejeren »samme person« på dem begge, skal han bekræfte det. Et barn og
        barnets forælder kan ikke bekræftes (udled: barn_er_foraelder). Id'et binder begge kort, så en bekræftelse kun gælder dem, der blev læst."""
        kort = {k["persona_key"]: q for k in poster for q in k["spoergsmaal"] if q["art"] == "identitet"}
        ens = [(c["person_id"], a, b) for a in sorted(kort) for b in sorted(kort) if a < b and [a, b] not in par and [b, a] not in par
               for c in kort[a]["kandidater"] if c["person_id"] in {d["person_id"] for d in kort[b]["kandidater"]}]
        return [{"art": "samme_person", "id": _sha(["samme_person", pid, kort[a]["binding_sha256"], kort[b]["binding_sha256"]])[:16], "person_id": pid, "personer": [a, b],
                 "navne": [f"{self.navn(m) or 'uden navn'} (post {_rk_vis(self.rk[m])})" for m in (a, b)]} for pid, a, b in ens]

    def hovedpersonens_aar(self, h: str) -> "str | None":
        aar = (self.dg.get(h) or {}).get("grundlag", {}).get("aarstal") or []
        return f"Bogen nævner {self.navn(h) or 'hovedpersonen'} med årstal mellem {min(aar)} og {max(aar)}." if aar and not self.er_skjult(h) else None


def byg_ark(kilder: dict, *, opdigtet: bool = False) -> dict:
    """Arket (ren data, deterministisk) af kædens kort og visningen. Kun kendte kortarter: har udvælgeren selv stillet et kort, arket ikke kan vise, stopper det."""
    _krav("par" in kilder and "par" in kilder["godkendelse"], "ARK_KILDER_UGYLDIGE", "kilderne mangler forældreparrene; byg arket igen")
    _krav(not kilder["godkendelse"]["kort"] and not (kilder["tillaeg"] or {}).get("kort"), "ARK_KORT_UKENDT", "udvælgeren har stillet kort, arket ikke kan vise")
    try:
        bygger = _Bygger(kilder)
        kort, grupper, personer, klynger, par = bygger.byg()
        erklaeret = {"erklaeringer": {"linjer": bygger.erklaeringer(), "sha256": _sha(kilder["erklaeringer"]), "paa_tvaers_sha256": bygger.erklaeringer_paa_tvaers()}} if kilder.get("erklaeringer") else {}
    except (kg.GateFejl, bim.ManifestFejl) as fejl:
        raise ArkFejl(fejl.kode, "kædens filer kan ikke læses som kort") from None
    antal = Counter(q["id"] for k in kort for q in k["spoergsmaal"])
    _krav(all(n == 1 for n in antal.values()), "ARK_DUBLET", "samme kort står to gange")
    ark = {"skema": ARK_SKEMA, "opdigtet": opdigtet, "kilde": {k: kilder.get(k) for k in ("import_id", "koersel", "base", "profiler")}, "grunde": GRUNDE,
            "spaerretekster": SPAERRET, "konflikttekster": KONFLIKTER, "grupper": grupper, "klynger": klynger, "personer": personer, "kort": kort,
            "par": par, "tidligere": _forudfyld(kilder.get("tidligere"), kort, grupper), **erklaeret}
    umulige = [g for g, ramt in udled(ark, {}, [])["konflikter"] if not ramt]
    _krav(not umulige, "ARK_FAMILIE_UMULIG", f"{len(umulige)} familieled kan ikke skrives, og intet kort kan løse det (KAEDE_FAMILIE_TO_FORAELDRE eller KAEDE_FAMILIE_SAMME_PERSON); "
          "afgør parret som par_forkert i krydstjekket")
    return ark


# --- reglerne mellem kortene (samme regler i kort_ark.html; test_browserens_regler_er_de_samme_som_indlaesningens) -------------------

def udled(ark: dict, svar: dict, bekraeftelser: list) -> dict:
    """Det, svarene ({spørgsmål: valg}) betyder for hinanden, efter kædens regler (kandidatgate, _identitetsraekker, _oprettelsespost_led_b, _dobbeltpar_kort, familie_fejl):
    {tilstand: {spørgsmål: [aaben|besvaret|overfloedig|umulig, grund]}, ude: personaer, svarene tager ud, afledt_ude: ægtefæller, importen så ikke kan
    oprette, spaerret: {spørgsmål: {valg: grund}} for de valg, et andet svar udelukker, konflikter: [[grund, [kort, ...]]], mangler_bekraeftelse: [gruppe]}."""
    personer, kort = ark["personer"], {k["persona_key"]: k for k in ark["kort"] if k["persona_key"]}
    t: dict = {}
    spaerret: dict = {}
    valgt: dict = {}      # persona -> identitetsvalget (redaktørens eller programmets); None: ikke besvaret
    grundlag: dict = {}   # persona -> den person, valget giver: "person <id>" (findes i forvejen) eller "post <oprettelsespost>"
    ude: set = set()
    afledt: set = set()
    faerdige: set = set()
    konflikter: list = []

    def find(m: str, art: str) -> "dict | None":
        return next((q for q in kort[m]["spoergsmaal"] if q["art"] == art), None) if m in kort else None

    def person(m: str, hindring=lambda valg: None) -> None:
        i, d, iv = find(m, "identitet"), find(m, "doedsgrundlag"), personer[m]["gaten"]
        dv = svar.get(d["id"]) if d else None
        if i and i.get("kun_hvis") and i["kun_hvis"] not in ude:   # programmets egen gruppe holder: der er intet at svare på
            t[i["id"]] = ["overfloedig", "gruppen_holder"]
        elif i:
            nej = {v["valg"]: h for v in i["valg"] if (h := hindring(v["valg"]))}
            if nej:
                spaerret[i["id"]] = nej
            v = next((v for v in i["valg"] if v["valg"] == svar.get(i["id"])), None)
            umulig = v is not None and (bool(v.get("spaerret")) or v["valg"] in nej)
            iv = v["valg"] if v is not None and not umulig else None
            t[i["id"]] = ["umulig", None] if umulig else ["besvaret", None] if v is not None else ["overfloedig", "doedskort_nej"] if dv in NEJ else ["aaben", None]
        if d:
            t[d["id"]] = ["overfloedig", "taget_ud"] if iv in UDE else ["besvaret", None] if dv is not None else ["aaben", None]
        valgt[m] = iv
        if iv in UDE or dv in NEJ:
            ude.add(m)
        if all(t[q["id"]][0] in ("besvaret", "overfloedig") for q in (i, d) if q):
            faerdige.add(m)

    a_led = sorted(m for m, p in personer.items() if p["led"] == "A")
    for foerst in (True, False):   # posten med pladsen først: om de andre i gruppen skal svare, afhænger af den
        for m in a_led:
            if bool((find(m, "identitet") or {}).get("kun_hvis")) != foerst:
                person(m)
    for g in ark["klynger"]:
        inde = [m for m in g["medlemmer"] if m not in ude]
        ja, venter = [m for m in inde if valgt[m] == "klynge"], any(valgt[m] is None for m in inde)
        if not ja or venter:   # først når hele gruppen har svaret, kan den vurderes
            continue
        if g["af_programmet"] and len(inde) == 1:
            valgt[ja[0]] = "ny_person"   # de andre er taget ud: posten er sin egen person
            continue
        placeret = [m for m in inde if m in g["placerede"]]
        if len(ja) == 1:
            konflikter.append(["klynge_alene", [kort[m]["id"] for m in ja if m in kort]])
        elif len(placeret) != 1 or valgt[placeret[0]] != "klynge":
            konflikter.append(["klynge_uden_post", [kort[m]["id"] for m in ja if m in kort]])
        else:
            grundlag.update({m: "post " + placeret[0] for m in ja})
    for m in a_led:
        if m not in ude and (valgt[m] == "ny_person" or (valgt[m] or "").startswith("samme_person:")):
            grundlag[m] = "post " + m
        elif m not in ude and (valgt[m] or "").startswith("kort_samme:"):
            grundlag[m] = "person " + valgt[m].split(":", 1)[1]

    def kortene(ms) -> list:   # de af kortene, hvor et svar kan løse det
        return sorted({kort[m]["id"] for m in ms if find(m, "identitet") or find(m, "doedsgrundlag")})

    led, familier = set(), {}   # familieleddene efter svarene (run_import_chain.familie_fejl og tjek_tillaeg_familier)
    for b, f in ark["par"]:
        if b in grundlag and f in grundlag:
            led.add(_kanonisk(sorted([grundlag[b], grundlag[f]])))
            if grundlag[b] == grundlag[f]:
                konflikter.append(["barn_er_foraelder", kortene([b, f])])
            if grundlag[b] == "post " + b and grundlag[f].startswith("post "):
                familier.setdefault(b, []).append(f)
    konflikter += [["barn_to_gange", kortene([b, *f])] for b, f in sorted(familier.items()) if len(f) > 1]

    def oprettes(post: str) -> "bool | None":
        return False if post in ude else None if post not in grundlag else grundlag[post] == "post " + post

    def mulig_post(poster: list) -> bool:
        ja, maaske = sum(oprettes(x) is True for x in poster), any(oprettes(x) is None for x in poster)
        return ja == 1 or (ja == 0 and maaske)

    par: dict = {}
    for m in sorted(m for m, p in personer.items() if p["led"] == "B"):
        p, spoergsmaal = personer[m], kort[m]["spoergsmaal"] if m in kort else []
        findes = any(grundlag.get(h, "").startswith("person ") for h in p["hovedpersoner"])

        def hindring(valg: str) -> "str | None":
            if valg == "ny_person":
                return "hovedperson_findes" if findes else None
            if valg == "klynge" or valg.startswith("klynge:"):
                poster = [e for e in p["egne"] if valg == "klynge" or valg.split(":", 1)[1] in e]
                return None if len(poster) == 1 and mulig_post(poster[0]) else "post_optaget"
            return None
        grund = "hovedperson_ude" if any(h in ude for h in p["hovedpersoner"]) else hindring(p["gaten"]) if p["gaten"] else None
        if grund:
            t.update({q["id"]: ["overfloedig", grund] for q in spoergsmaal})
            if grund != "hovedperson_ude":
                afledt.add(m)
            continue
        person(m, hindring)
        v = valgt[m]
        if m in ude or v is None:
            continue
        if v == "ny_person":
            grundlag[m] = "post " + m
        elif v.startswith("kort_samme:"):
            grundlag[m] = "person " + v.split(":", 1)[1]
        else:
            post = [x for e in p["egne"] if v == "klynge" or v.split(":", 1)[1] in e for x in e if oprettes(x)]
            if len(post) != 1:
                continue
            grundlag[m] = "post " + post[0]
        for h in p["hovedpersoner"]:
            if h in grundlag:
                n = _kanonisk(sorted([grundlag[h], grundlag[m]]))
                if n in led and grundlag[h] != grundlag[m]:
                    konflikter.append(["barn_som_aegtefaelle", kortene([m])])
                par.setdefault(n, []).append((m, grundlag[h] == grundlag[m]))
    for _, ms in sorted(par.items()):
        if len(ms) > 1 or ms[0][1]:
            konflikter.append(["gift_med_sig_selv" if ms[0][1] else "samme_par", sorted({kort[m]["id"] for m, _ in ms if m in kort})])

    ude_poster = {personer[m]["post"] for m in ude if personer[m]["led"] == "A"}
    tekst = {p for k in ark["kort"] for q in k["spoergsmaal"] if q["art"] == "hovedpost" and svar.get(q["id"]) == "ikke_oprettet" for p in q["poster"]}
    for k in ark["kort"]:
        for q in k["spoergsmaal"]:
            if q["art"] in PERSON_ARTER:
                continue
            grund = None
            if q["art"] == "slaegt":
                m = k["persona_key"]
                grund = "taget_ud" if m in ude else "bundet" if (valgt[m] or "").startswith("kort_samme:") else "i_gruppen" if valgt[m] == "klynge" else None
            elif q["art"] == "navnepar" and any(p in ude_poster for p in q["poster"]):
                grund = "navnepar_ude"
            elif q["art"] == "klausul":
                grund = "taget_ud" if q["poster"][0] in ude_poster else "slaegtstekst" if q["poster"][0] in tekst else None
            t[q["id"]] = ["overfloedig", grund] if grund else ["besvaret", None] if q["id"] in svar else ["aaben", None]
    # delt: teksten nævner flere ægtefæller, og mere end én oprettes. samme_person: begge poster bliver bundet til den samme person i databasen.
    kraeves = lambda g: (sum(m in faerdige and m not in ude for m in g["personer"]) > 1 if g["art"] == "delt" else  # noqa: E731
                         all(grundlag.get(m) == f"person {g['person_id']}" for m in g["personer"]))
    mangler = [g["id"] for g in ark["grupper"] if g["id"] not in bekraeftelser and kraeves(g)]
    return {"tilstand": t, "ude": sorted(ude), "afledt_ude": sorted(afledt), "spaerret": spaerret, "konflikter": konflikter, "mangler_bekraeftelse": mangler}


# --- svar -> pakke ----------------------------------------------------------------------------------------------------------------

def flet(x: dict, y: dict) -> dict:
    """To sæt svar {id: {valg, tid, binding}} til ét: det nyeste pr. id. Et slettet svar er en gravsten (valg null), så det ikke kommer igen fra en ældre fil.
    Samme regel i kort_ark.html; ved samme tid afgør valg og binding, så rækkefølgen er ligegyldig."""
    nyeste = lambda e: (e["tid"], e["valg"] or "", e["binding"])  # noqa: E731
    return {i: max((s[i] for s in (x, y) if i in s), key=nyeste) for i in sorted({*x, *y})}


def forslag_sha256(svar: dict) -> str:
    """Det, en samlet godkendelse af et forslag gælder: svarene, bekræftelserne, arket og hvem der foreslog dem."""
    return _sha({**{f: svar[f] for f in ("ark_sha256", "svar", "bekraeftelser")}, "foreslaaet_af": svar["afsender"]["foreslaaet_af"]})


def _afsender_gyldig(a: Any) -> bool:
    linje = lambda x: isinstance(x, str) and 0 < len(x.strip()) == len(x) <= 80 and x.isprintable()  # noqa: E731
    if not isinstance(a, dict) or set(a) != {"foreslaaet_af", "godkendelse"} or not linje(a["foreslaaet_af"]):
        return False
    g = a["godkendelse"]
    if g is None:
        return True
    if not isinstance(g, dict) or set(g) != {"af", "dato", "svar_sha256"} or not linje(g["af"]) or not isinstance(g["svar_sha256"], str):
        return False
    try:
        return date.fromisoformat(g["dato"]).isoformat() == g["dato"]
    except (TypeError, ValueError):
        return False


def _tjek_godkendt(svar: dict, proeve: bool) -> None:
    """Et forslag bruges kun med projektejerens registrerede godkendelse af netop de svar, eller som prøve på en lokal kopi."""
    if "afsender" not in svar:
        return
    g, sha = svar["afsender"]["godkendelse"], forslag_sha256(svar)
    _krav(g is None or g["svar_sha256"] == sha, "ARK_GODKENDELSE_FORAELDET", f"forslaget er ændret, siden det blev godkendt (det har nu svar_sha256 {sha})")
    _krav(g is not None or proeve, "ARK_FORSLAG_IKKE_GODKENDT", f"svarene er et forslag, som ingen har godkendt; registrér godkendelsen med svar_sha256 {sha}, "
          "eller brug --proeve-uden-godkendelse på en lokal kopi")


def _grund(svar: dict) -> str:
    """Hvem der har svaret, til afgørelsernes begrundelse: kun til at læse. Om pakken er en prøve, står i pakkens eget felt (ric.SVARKILDE)."""
    ark = f"arket {svar['ark_sha256']}"
    if "afsender" not in svar:
        return f"projektejerens svar i {ark}"
    a = svar["afsender"]
    if g := a["godkendelse"]:
        return f"foreslået af {a['foreslaaet_af']}, samlet godkendt af {g['af']} {g['dato']}, i {ark}"
    return f"foreslået af {a['foreslaaet_af']}, ikke godkendt, i {ark}"


def _tjek_svar(ark: dict, svar: Any) -> None:
    ugyldigt = lambda ok, besked: _krav(ok, "ARK_SVAR_UGYLDIGT", besked)  # noqa: E731
    ugyldigt(isinstance(svar, dict) and set(svar) - {"afsender"} == {"skema", "ark_sha256", "opdigtet", "svar", "bekraeftelser"} and svar["skema"] == SVAR_SKEMA
             and isinstance(svar["svar"], dict) and isinstance(svar["bekraeftelser"], dict), f"filen er ikke {SVAR_SKEMA}")
    ugyldigt("afsender" not in svar or _afsender_gyldig(svar["afsender"]), "afsenderen har en anden form")
    _krav(svar["ark_sha256"] == ark_sha256(ark), "ARK_HASH_AFVIGER", "svarene er givet i et andet ark")
    ugyldigt(svar["opdigtet"] is ark["opdigtet"], "arket og svarene er ikke begge ægte eller begge opdigtede")
    ugyldigt(all(isinstance(x, dict) and set(x) == {"valg", "tid", "binding"} and type(x["tid"]) is int and x["tid"] >= 0
                 for x in (*svar["svar"].values(), *svar["bekraeftelser"].values())), "et svar har en anden form")
    kort = {q["id"]: q for k in ark["kort"] for q in k["spoergsmaal"]}
    ukendte = [i for i in svar["svar"] if i not in kort]
    ugyldigt(not ukendte, f"{len(ukendte)} svar hører ikke til et kort i arket")
    forkerte = sorted(i for i, x in svar["svar"].items() if x["binding"] != kort[i]["binding_sha256"]
                      or x["valg"] is not None and x["valg"] not in {v["valg"] for v in kort[i]["valg"] if not v.get("spaerret")})
    ugyldigt(not forkerte, f"{len(forkerte)} svar er ikke blandt kortets mulige svar, første {forkerte[:1]}")
    ugyldigt(set(svar["bekraeftelser"]) <= {g["id"] for g in ark["grupper"]} and all(x["valg"] in ("ja", None) and x["binding"] == i for i, x in svar["bekraeftelser"].items()),
             "en bekræftelse hører ikke til arket")


def _saml(runder: list, kort: list, grupper: list) -> tuple:
    """De svar i runderne [{svar, bekraeftelser, ...}], der passer til kortene (samme id og binding), flettet: (svar, bekræftelser, det der ikke passer
    {id: findes_ikke_i_importen|aendret}). Et svar på et kort, der siden er ændret, slår aldrig et ældre, der stadig passer."""
    nu, svar, bekr = {q["id"]: q["binding_sha256"] for k in kort for q in k["spoergsmaal"]}, {}, {}
    for r in runder:
        svar = flet(svar, {i: x for i, x in r["svar"].items() if nu.get(i) == x["binding"]})
        bekr = flet(bekr, {i: x for i, x in r["bekraeftelser"].items() if i in {g["id"] for g in grupper}})
    igen = {i: "aendret" if i in nu else "findes_ikke_i_importen" for r in runder for i, x in r["svar"].items() if x["valg"] is not None and i not in svar}
    return svar, bekr, igen


def tidligere_svar(runder: list) -> list:
    """Svarene fra tidligere ark [(ark, svarfil)] i den form, et nyt ark gemmer dem (kilder: `tidligere`)."""
    for ark, fil in runder:
        _tjek_svar(ark, fil)
        _krav(not ark["opdigtet"], "ARK_OPDIGTET", "svarene er givet i et ark med opdigtede eksempler")
        _krav("afsender" not in fil, "ARK_FORSLAG_IKKE_HANS", "filen er et forslag; i et nyt ark ville svarene blive mærket som hans egne. Giv den til indlaes som sin egen runde")
    return [{"svar": fil["svar"], "bekraeftelser": fil["bekraeftelser"]} for _, fil in runder]


def _forudfyld(runder: list, kort: list, grupper: list) -> "dict | None":
    """Det nye arks `tidligere`: projektejerens egne svar, der stadig passer, og de kort, han har svaret på, men må svare på igen. »Ved ikke« på et kort,
    importen venter på, tages ikke med: det bad netop om at blive spurgt igen. `fjernet` er gravstenene: de svar og bekræftelser, han har slettet, og de
    »ved ikke«, der stilles igen (ét trin nyere end svaret selv), så en gammel svarfil ikke giver dem tilbage."""
    if not runder:
        return None
    svar, bekr, igen = _saml(runder, kort, grupper)
    arter = {q["id"]: q["art"] for k in kort for q in k["spoergsmaal"]}
    ved_ikke = sorted(i for i, x in svar.items() if x["valg"] == VED_IKKE and arter[i] not in PERSON_ARTER)
    fjernet = {i: {**x, "valg": None, "tid": x["tid"] + (i in ved_ikke)} for i, x in svar.items() if x["valg"] is None or i in ved_ikke}
    return {"svar": {i: x for i, x in svar.items() if i not in fjernet}, "bekraeftelser": {i: x for i, x in bekr.items() if x["valg"]},
            "fjernet": fjernet, "fjernede_bekraeftelser": {i: x for i, x in bekr.items() if not x["valg"]},
            "aendret": sorted(i for i, g in igen.items() if g == "aendret"), "ved_ikke": ved_ikke, "findes_ikke": sum(g != "aendret" for g in igen.values())}


def pakke_af_svar(runder: list, *, aktuelt: dict, delvist: bool = False, import_key: str = "7b-l1b", proeve: bool = False,
                  erklaeringer: "list | None" = None) -> "tuple[dict, dict]":
    """(afgørelsespakke, oversigt i antal) af en eller flere svarrunder [(ark, svarfil)]. `aktuelt` er arket for den base, pakken skal bruges i. Kun svar,
    hvis kort findes dér med samme binding, bruges, og det nyeste vinder; reglerne mellem kortene regnes på det aktuelle ark, så et svar, der ikke kan
    bruges, heller ikke virker gennem et andet. `proeve` tager også et forslag, ingen har godkendt. `erklaeringer` er det aktuelle arks (laes_erklaeringer)."""
    _krav(runder and not aktuelt["opdigtet"] and not any(ark["opdigtet"] for ark, _ in runder), "ARK_OPDIGTET", "arket er lavet af opdigtede eksempler og kan ikke blive til afgørelser")
    profiler = lambda ark: sorted(map(_kanonisk, ark["kilde"]["profiler"]))  # noqa: E731
    for ark, fil in runder:
        _tjek_svar(ark, fil)
        _tjek_godkendt(fil, proeve)
        _krav(profiler(ark) == profiler(aktuelt), "ARK_PROFIL_AFVIGER", "arkene er bygget med forskellige profiler")
    kort = {q["id"]: q for k in aktuelt["kort"] for q in k["spoergsmaal"]}
    samlet, bekr, afvist = _saml([fil for _, fil in runder], aktuelt["kort"], aktuelt["grupper"])
    svar, bekraeftet, igen = {i: x["valg"] for i, x in samlet.items() if x["valg"]}, [i for i, x in bekr.items() if x["valg"]], Counter(afvist.values())
    forslag = any("afsender" in fil for _, fil in runder)

    def grunde(filer: list) -> str:
        """Alle, der står bag svaret, når et forslag er med; ellers som altid den første."""
        return "; ".join(dict.fromkeys(map(_grund, filer if forslag else filer[:1])))
    fra = {i: grunde([fil for _, fil in runder if fil["svar"].get(i) == samlet[i]]) for i in svar}
    nej = {k["persona_key"]: fra[q["id"]] for k in aktuelt["kort"] for q in k["spoergsmaal"] if q["art"] == "doedsgrundlag" and svar.get(q["id"]) in NEJ} if forslag else {}
    alle_filer = grunde([fil for _, fil in (runder if forslag else runder[-1:])])

    def grund_afledt(persona: str) -> str:
        """Den, der svarede nej på personens eget dødskort; ellers alle, for så kan årsagen ligge hos en anden person."""
        return f"{nej.get(persona, alle_filer)}; følger af et andet svar"
    u = udled(aktuelt, svar, bekraeftet)
    # Kun opret_ikke kan følge af et andet svar, og kun når kortet om personen (hvis der er et) er vist: ellers svarede ingen på det.
    vist = {q["binding_sha256"] for ark, _ in runder for k in ark["kort"] for q in k["spoergsmaal"]}
    identitet = {k["persona_key"]: q for k in aktuelt["kort"] for q in k["spoergsmaal"] if q["art"] == "identitet"}
    foelger = [m for m in sorted({*u["ude"], *u["afledt_ude"]}) if m not in identitet or u["tilstand"][identitet[m]["id"]][0] != "besvaret"]
    usete = [m for m in foelger if m in identitet and identitet[m]["binding_sha256"] not in vist]
    tilstande = Counter(t for t, _ in u["tilstand"].values())
    aabne = tilstande["aaben"] + len(usete)
    _krav(not tilstande["umulig"] and not u["konflikter"], "ARK_SVAR_MODSIGES", f"{tilstande['umulig'] + len(u['konflikter'])} svar kan ikke gælde samtidig med et andet svar; "
          "arket viser dem med rødt")
    _krav(not u["mangler_bekraeftelse"], "ARK_BEKRAEFTELSE_MANGLER", f"{len(u['mangler_bekraeftelse'])} steder mangler hakket: to ægteskaber af samme tekst, "
          "eller to poster som samme person")
    _krav(delvist or not aabne, "ARK_SVAR_MANGLER", f"{aabne} kort er ikke besvaret, heraf {sum(v == 'aendret' for v in afvist.values())} fordi kortet er ændret siden svaret "
          "(byg et ark med --tidligere-svar til resten, eller brug --delvist, hvis det er meningen)")
    profil, afg = aktuelt["kilde"]["profiler"][0]["profile_id"], []

    def tilfoej(noegle: dict, valg: str, sha: str, begrundelse: str) -> None:
        afg.append({"noegle": noegle, "art": kg.KORT_ART, "valg": valg, "input_sha256": sha, "profile_id": profil, "begrundelse": begrundelse})

    for k in aktuelt["kort"]:
        for q in k["spoergsmaal"]:
            if u["tilstand"][q["id"]][0] != "besvaret":
                continue
            v, grund = svar[q["id"]], fra[q["id"]]
            if q["art"] not in PERSON_ARTER and v == VED_IKKE:
                igen["ved_ikke"] += 1
            elif q["art"] == "identitet":
                ude = k["persona_key"] in u["ude"]
                tilfoej(q["noegle"], kg.OPRET_IKKE if ude else v, q["input_sha256"], grund_afledt(k["persona_key"]) if forslag and ude and v not in UDE else grund)
            elif q["art"] != "doedsgrundlag":
                tilfoej(q["noegle"], v, q["input_sha256"], grund)
            elif v != kg.OPRET_IKKE:   # »bogen mener en anden«: identiteten tager personen ud, og dødskortet er ikke besvaret
                tilfoej(q["noegle"], "nej" if v in NEJ else v, q["input_sha256"], grund)
    egne = len(afg)
    for m in foelger:   # et nej, eller en ægtefælle, importen ikke kan oprette: kæden har kun »opret ikke«
        if m not in usete:
            tilfoej(kg.persona_noegle(m), kg.OPRET_IKKE, aktuelt["personer"][m]["input_sha256"], grund_afledt(m))
    if erklaeringer or "erklaeringer" in aktuelt:
        # Erklæringerne er ikke svar: den, der svarede, skal have set dem i mindst ét af arkene.
        _krav(erklaeringer and _sha(erklaeringer) == aktuelt.get("erklaeringer", {}).get("sha256"), "ARK_ERKLAERINGER_AFVIGER", "erklæringerne er ikke det aktuelle arks")
        def ens(ark: dict, sum_: str) -> bool:
            # Linjerne står i nøglernes orden, og en vielses nøgle er ny i hver base: samme linjer i en anden orden er set.
            vist, nu = ark.get("erklaeringer") or {}, aktuelt["erklaeringer"]
            return sum_ in nu and vist.get(sum_) == nu[sum_] and sorted(vist.get("linjer") or []) == sorted(nu["linjer"])
        # Samme base, også med et ark fra før summen på tværs fandtes, eller samme erklæringer i en anden base.
        _krav(any(ens(ark, "sha256") or ens(ark, "paa_tvaers_sha256") for ark, _ in runder), "ARK_ERKLAERINGER_IKKE_VIST", "intet af de besvarede ark viser disse erklæringer")
        for e in erklaeringer:
            tilfoej({"record_key": e["record_key"], "praedikat": e["praedikat"], "klasse": "disposition"}, e["valg"],
                    input_sha256(kg.KORT_ART, {"art": e["praedikat"], "noegle": e["record_key"]}), e["begrundelse"])
    pakke = {"schema_version": SCHEMA_VERSION, "import_key": import_key, "runner_output": [], "profiles": sorted(aktuelt["kilde"]["profiler"], key=lambda p: p["profile_id"]),
             "afgoerelser": sorted(afg, key=lambda a: _kanonisk(a["noegle"]))}
    pakke = ric.forsegl_svarpakke(pakke, proeve=any("afsender" in fil and fil["afsender"]["godkendelse"] is None for _, fil in runder), svarfiler=[_sha(fil) for _, fil in runder])
    validate_package(pakke)
    return pakke, {"proeve": pakke[ric.SVARKILDE]["proeve"], "runder": len(runder), "kort_i_arket": len(kort), "besvarede": tilstande["besvaret"], "overfloedige": tilstande["overfloedig"], "ubesvarede": aabne,
                   "svar_ved_ikke": sum(v == VED_IKKE and u["tilstand"][i][0] == "besvaret" for i, v in svar.items()), "personer_oprettes_ikke": len(u["ude"]) + len(u["afledt_ude"]),
                   "afgoerelser": len(afg), "genbrugt": egne, "afledt": len(afg) - egne - len(erklaeringer or ()), **({"erklaeret": len(erklaeringer)} if erklaeringer else {}), "stilles_igen": dict(sorted(igen.items()))}


def proev(kilder: dict, pakke: dict, opgaver: "list | None" = None) -> list:
    """De kort, der stadig er åbne, når kædens egne funktioner bygger godkendelsen og tillægget af pakken (uden database). En pakke, kæden ville afvise,
    stopper her med kædens egen kode. Ægtefællerne er dem, der er tilbage efter svarene om hovedposterne. `opgaver` fyldes med de forbindelser, importen
    udelader, fordi en af personerne findes i forvejen (kædens egen liste; kun postnumre)."""
    opgaver = [] if opgaver is None else opgaver
    kp = {**kilder["profiler"][0], "doedsgraense": kilder["doedsgraense"]}
    besvaret = {(_kanonisk(a["noegle"]), a["input_sha256"]) for a in pakke["afgoerelser"]}
    koen = [c for c in ru.koen_kort(kilder.get("koen", [])) if (_kanonisk(c["noegle"]), c["input_sha256"]) not in besvaret]
    r = object.__new__(ric._Rygrad)
    r.kp, r.ubrugte, r.delte, r.pakke = {**kp, **({"valg": kilder["valg"]} if kilder.get("valg") else {})}, {}, [], pakke
    r.vaern, r.praefiks = bv.Vaern(frozenset(kilder.get("udelukkede") or ())), (kilder.get("valg") or {}).get("persona_key_prefix", "")
    r.gates, r.pakke_a = {"A": kilder["gate_a"]}, kg.gate_til_pakke(kilder["gate_a"], pakke)
    r._navnepar_shaer = lambda par: ({(n["barn"], n["foraelder"]): ric.navnepar_sha(n, tekster) for n in par}, tekster)
    tekster = {rk: p["tekster"] for rk, p in kilder["visning"]["poster"].items()}
    ric.svar_i_pakken(pakke)
    with tempfile.TemporaryDirectory() as mappe:   # tjek_huller og kortfilerne skriver bogens tekst: privat og slettet igen
        r.basis = Path(mappe)
        r.proeve = r.basis / "proeve"
        try:
            data, disposition = kilder["godkendelse"], ric.dispositioner_fra_afgoerelser(pakke, r.kp, None)
            raekker, _ = r._godkendelse_raekker(data, disposition, kilder["par"], kilder["navnepar"])
            r.tjek_familier(raekker, data["doedsgrundlag"])
            r.tjek_poster_findes(data, raekker)
            r.tjek_huller(data, raekker)
            r.tjek_navnepar(kilder["navnepar"], raekker)
            opgaver += r.familie_opgaver
            if not kilder["gate_b"] or not kilder["tillaeg"]:
                return koen
            hovedposter = {d["noegle"]: {**d["vaerdi"], **({"person_id": d["person_id"]} if "person_id" in d else {})} for d in raekker if d["art"] == "identitet"}
            tilbage = [{**a, "hovedperson_egen": all((hovedposter.get(v["hovedperson"]) or {}).get("grundlag") in ("ny_person", "klynge") for v in a["vielser"])}
                       for a in kilder["tillaeg"]["aegtefaeller"] if all(v["hovedperson"] in hovedposter for v in a["vielser"])]
            navne = {a["persona_key"] for a in tilbage}
            r.gates["B"] = {**kilder["gate_b"], "klynger": [k for k in kilder["gate_b"]["klynger"] if set(k["medlemmer"]) <= navne]}
            if tilbage:
                r.pakke = kg.gate_til_pakke(r.gates["B"], r.pakke_a)
                tillaeg = {**kilder["tillaeg"], "aegtefaeller": tilbage, "hovedposter": hovedposter}
                r._tillaeg_raekker(tillaeg)
                opgaver += ric.aegteskab_opgaver(tillaeg, data["doedsgrundlag"], r.gates["B"])
        except ric._Venter as v:
            return v.ekstra["aabne_kort"]
        except bim.ManifestFejl as fejl:
            if fejl.kode != "MANIFEST_KORT_AABENT":
                raise
            return fejl.aabne_kort
    return koen


# --- HTML, filer og kommandolinje ----------------------------------------------------------------------------------------------------

def ark_html(ark: dict) -> str:
    data = json.dumps({"ark": ark, "sha": ark_sha256(ark), "svar_skema": SVAR_SKEMA}, ensure_ascii=False).replace("<", "\\u003c").replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")
    return SKABELON.read_text(encoding="utf-8").replace("__DATA__", data)


#: Et `aegteskab` kan kun erklæres uden ægtefælle (vielser_uden_navn.py): et »familie« er et svar på ægtefællens kort.
ERKLAERING_PRAEDIKATER = ("samme_person", "vielse_konfidens", "aegteskab")


def laes_erklaeringer(sti: "Path | None", valg: dict) -> list:
    """Det, bogen selv giver et klart svar på, og som ingen af kædens kort spørger om: [{praedikat, record_key, valg, begrundelse}]. Arket viser dem øverst,
    og pakken får dem sammen med svarene."""
    if sti is None:
        return []
    e = _laes(sti, "ARK_ERKLAERINGER_UGYLDIGE")
    _krav(bool(valg), "ARK_ERKLAERINGER_UGYLDIGE", "profilen har ikke valgt en ældre udgaves regler")
    _krav(isinstance(e, list) and e and all(isinstance(x, dict) and set(x) == {"praedikat", "record_key", "valg", "begrundelse"} and x["praedikat"] in ERKLAERING_PRAEDIKATER
                                             and all(isinstance(v, str) and v.strip() for v in x.values()) for x in e), "ARK_ERKLAERINGER_UGYLDIGE", "filen har en anden form")
    _krav(len({(x["praedikat"], x["record_key"]) for x in e}) == len(e), "ARK_ERKLAERINGER_UGYLDIGE", "to erklæringer gælder det samme")
    _krav(all(x["praedikat"] != "aegteskab" or x["valg"] != "familie" for x in e), "ARK_ERKLAERINGER_UGYLDIGE", "et ægteskab kan kun erklæres uden ægtefælle")
    for x in e:
        try:
            ric.disposition_element(x["praedikat"], x["record_key"], x["valg"], x["begrundelse"])
        except ValueError as fejl:
            raise ArkFejl("ARK_ERKLAERINGER_UGYLDIGE", str(fejl)) from None
    return sorted(e, key=_kanonisk)


def _laes(sti: Path, kode: str) -> Any:
    try:
        return ric._laes_json(Path(sti), kode)
    except ric.KaedeFejl as fejl:
        raise ArkFejl(fejl.kode, str(sti.name)) from None


def laes_kilder(kaede: Path, godkendelse_input: Path, psql, lokal_kopi: bool = False, *, udelukkede: "Path | None" = None,
                erklaeringer: "Path | None" = None) -> dict:
    basis = Path(kaede).parent
    import_id = _laes(kaede, "ARK_KAEDE_UGYLDIG").get("import_id")
    tilstand = ric._laes_tilstand(psql, import_id)
    frossen = basis / ric.RYGRAD_MAPPE / f"k{tilstand['koersel']}"
    ric._tjek_maal(frossen, {**tilstand["maal"], "lokal_kopi": lokal_kopi})   # de frosne kort og databasens tekster skal være fra samme base
    profiler = [load_profile(basis / p) for p in (ric.RYGRAD_PROFIL, ric.RELATIONSPERSONA_PROFIL)]
    kp = ric._rygrad_profil(basis)
    valg = kp.get("valg") or {}
    erklaeret = laes_erklaeringer(erklaeringer, valg)
    try:
        vaern = ric.laes_udelukkede(kp, udelukkede)
        skjulte = vaern.udelukkede
    except ric.KaedeFejl as fejl:
        raise ArkFejl(fejl.kode) from None
    gate = {led: _laes(sti, "ARK_GATE_UGYLDIG") if (sti := frossen / f"gate-{led}.json").exists() else None for led in "AB"}
    _krav(gate["A"], "ARK_GATE_MANGLER", "gate-A.json er ikke frosset; kør kæden med --apply, til den stopper ved kortene")

    def udvaelg(udvaelger: str) -> dict:
        aktoer = ric.os.environ.get("DAA_REIMPORT_ACTOR_ID")
        _krav(aktoer, "KAEDE_AKTOER_MANGLER", "DAA_REIMPORT_ACTOR_ID mangler")
        return ric._psql_json(psql, HER / udvaelger, {"import_id": import_id, "actor": aktoer, "koersel": str(tilstand["koersel"]), "rygrad_profil": kp["profile_id"]},
                              "KAEDE_UDVAELG_FEJL", udvaelger)

    def grundlag(filnavn: str, manifest: str, udvaelger: str) -> dict:
        # Kun sammen med sit manifest er grundlaget frosset: sletter operatøren manifestet, spørger kæden databasen igen, og filen her er forældet.
        if (frossen / filnavn).exists() and (frossen / manifest).exists():
            return _laes(frossen / filnavn, "ARK_GRUNDLAG_UGYLDIGT")
        return udvaelg(udvaelger)
    g = grundlag(ric.GODKENDELSE_GRUNDLAG, ric._Rygrad._godkendelse_fil(), "udvaelg_godkendelse.sql")
    tillaeg = grundlag(ric.TILLAEG_GRUNDLAG, ric._Rygrad._tillaeg_fil(), "udvaelg_tillaeg.sql") if gate["B"] and gate["B"]["klynger"] else None
    g = g.get("udvaelg", g)
    koen = udvaelg("udvaelg_koen_rule.sql")   # tom, til S5 har oprettet personerne
    try:
        ru.valider_udvaelg("koen_rule", koen)
    except ru.UdvaelgFejl:
        raise ArkFejl("KAEDE_UDVAELG_UGYLDIG", "kønsudvælgeren") from None
    inp = _laes(godkendelse_input, "ARK_GODKENDELSE_INPUT_UGYLDIG")
    _krav((inp.get("grundlag") or {}).get("import_id") == import_id, "ARK_GODKENDELSE_INPUT_UGYLDIG", "filen er ikke skrevet for denne import")
    personer = sorted({c["person_id"] for x in gate.values() if x for k in x["klynger"] for c in k["prod_kandidater"]})
    visning = ric._psql_json(psql, VISNING_SQL, {"import_id": import_id, "personer": json.dumps(personer)}, "ARK_VISNING_FEJL", "visning")
    if vaern.alle:
        try:
            g = bv.godkendelse(g, vaern)
            tillaeg = tillaeg and bv.tillaeg(tillaeg, skjulte, valg["persona_key_prefix"])
            visning = bv.visning(visning, (tillaeg or {}).get("aegtefaeller", []), skjulte, valg["persona_key_prefix"])
        except bv.VaernFejl as fejl:
            raise ArkFejl("ARK_" + fejl.kode) from None
    return {"import_id": import_id, "koersel": tilstand["koersel"], "base": tilstand["maal"]["base"], "gate_a": gate["A"], "gate_b": gate["B"], "tillaeg": tillaeg,
            "koen": koen["elementer"], "godkendelse": g, "par": inp["par"], "navnepar": inp["navnepar"], "visning": visning, "doedsgraense": kp["doedsgraense"],
            "profiler": [{"profile_id": p["profile_id"], "profile_sha256": p["profile_sha256"]} for p in profiler],
            **({"valg": valg} if valg else {}), **({"erklaeringer": erklaeret} if erklaeret else {}), **({"udelukkede": sorted(skjulte)} if skjulte else {})}


def kilde_mappe(mappe: Path, skjuler: bool) -> Path:
    """Grundlaget rummer årstal for hver post. Skjuler arket poster, ligger det i sin egen mappe ved siden af, så arkets mappe kan læses af en model."""
    return mappe.parent / (mappe.name + "-privat") if skjuler else mappe


def skriv_ark(mappe: Path, kilder: dict, *, opdigtet: bool = False) -> dict:
    """Skriver arket i mappen. Ligger der allerede et andet ark, stopper det: dets hash er den eneste vej fra en svarfil tilbage til de kort, der blev vist."""
    ark = byg_ark(kilder, opdigtet=opdigtet)
    privat = kilde_mappe(mappe, bool(kilder.get("udelukkede")))
    _krav(privat == mappe or not (mappe / "ark-kilder.json").exists(), "ARK_MAPPE_HAR_KILDER", "arket skjuler poster, men mappen har en kildefil fra et andet ark; vælg en ny mappe")
    if any(f.exists() for f in (mappe / "ark.json", mappe / "ark.html", mappe / "ark-kilder.json", privat / "ark-kilder.json")):
        try:
            ens = ark_sha256(json.loads((mappe / "ark.json").read_text(encoding="utf-8"))) == ark_sha256(ark)
        except (OSError, ValueError):
            ens = False
        _krav(ens, "ARK_FINDES", "mappen har allerede et andet ark; vælg en ny mappe, så svarene til det gamle stadig kan læses")
    for m in dict.fromkeys((mappe, privat)):
        ric._tjek_privat_mappe(m)
        ric._mappe(m)
    html = ark_html(ark)
    for sti, indhold in ((privat / "ark-kilder.json", _kanonisk(kilder)), (mappe / "ark.json", _kanonisk(ark)), (mappe / "ark.html", html)):
        write_private_replace(sti, indhold + "\n")
    alle = [q for k in ark["kort"] for q in k["spoergsmaal"]]
    kand = [c for q in alle for c in q["kandidater"]]
    return {"status": "skrevet", "ark_sha256": ark_sha256(ark), "html_sha256": hashlib.sha256((html + "\n").encode("utf-8")).hexdigest(), "kort": dict(Counter(k["type"] for k in ark["kort"])),
            "spoergsmaal": dict(Counter(q["art"] for q in alle)), "kandidater": len(kand), "maskerede_kandidater": sum(not c["vises"] for c in kand), "delte_tekster": sum(g["art"] == "delt" for g in ark["grupper"]),
            "par_med_samme_kandidat": sum(g["art"] == "samme_person" for g in ark["grupper"]),
            "med_forslag": sum(q["forslag"] is not None for q in alle), "opdigtet": opdigtet,
            **({"tidligere": {f: len(v) if hasattr(v, "__len__") else v for f, v in ark["tidligere"].items()}} if ark["tidligere"] else {})}


def _laes_ark(mappe: Path, sha: "str | None" = None) -> dict:
    ark = _laes(mappe / "ark.json", "ARK_UGYLDIGT")
    _krav(isinstance(ark, dict) and ark.get("skema") == ARK_SKEMA, "ARK_UGYLDIGT", "ark.json har en anden form")
    _krav(sha is None or ark_sha256(ark) == sha, "ARK_HASH_AFVIGER", "ark.json er ikke det ark, hashen hører til")
    return ark


def _laes_runder(mapper: "list | None", hasher: "list | None", svar: "list | None") -> list:
    mapper, hasher, svar = mapper or [], hasher or [], svar or []
    _krav(len(mapper) == len(hasher) == len(svar), "ARK_RUNDER_UGYLDIGE", "angiv ark, hash og svarfil lige mange gange, i samme rækkefølge")
    return [(_laes_ark(m, h), _laes(f, "ARK_SVAR_UGYLDIGT")) for m, h, f in zip(mapper, hasher, svar)]


def main(argv: "list[str] | None" = None, psql=None) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    under = p.add_subparsers(dest="hvad", required=True)
    b = under.add_parser("byg")
    b.add_argument("--kaede", required=True, type=Path)
    b.add_argument("--godkendelse-input", required=True, type=Path)
    b.add_argument("--ud", required=True, type=Path)
    b.add_argument("--lokal-kopi", action="store_true")
    b.add_argument("--udelukkede", type=Path, help="kildens positivliste; kræves, når profilen har svaret kan_leve (run_import_chain.py)")
    b.add_argument("--erklaeringer", type=Path, help="[{praedikat, record_key, valg, begrundelse}]: samme person i to poster og en vielses konfidens; vises øverst i arket")
    b.add_argument("--tidligere-ark", type=Path, action="append", help="et ark, projektejeren har svaret i; kan gentages sammen med de to næste")
    b.add_argument("--tidligere-ark-sha256", action="append")
    b.add_argument("--tidligere-svar", type=Path, action="append", help="svarfilen til det ark: svar, der stadig passer, udfyldes og mærkes som hans egne")
    i = under.add_parser("indlaes")
    i.add_argument("--ark", required=True, type=Path, action="append", help="kan gentages sammen med --ark-sha256 og --svar: én gang pr. svarrunde")
    i.add_argument("--ark-sha256", required=True, action="append")
    i.add_argument("--svar", required=True, type=Path, action="append")
    i.add_argument("--aktuelt", type=Path, help="arket for den base, pakken skal bruges i")
    i.add_argument("--ud", required=True, type=Path)
    i.add_argument("--import-key", default="7b-l1b")
    i.add_argument("--delvist", action="store_true", help="tag et ark med ubesvarede kort; de stilles igen")
    i.add_argument("--proeve-uden-godkendelse", action="store_true", help="tag et forslag, ingen har godkendt; kæden bruger kun pakken med --lokal-kopi")
    a = p.parse_args(argv)
    try:
        if a.hvad == "byg":
            if psql is None:
                psql = ric.lokal_kopi_kald()[0] if a.lokal_kopi else ric.standard_psql
            tidligere = tidligere_svar(_laes_runder(a.tidligere_ark, a.tidligere_ark_sha256, a.tidligere_svar))
            rapport = skriv_ark(a.ud, {**laes_kilder(a.kaede, a.godkendelse_input, psql, a.lokal_kopi, udelukkede=a.udelukkede, erklaeringer=a.erklaeringer), "tidligere": tidligere})
        else:
            _krav(a.aktuelt, "ARK_AKTUELT_MANGLER", "angiv --aktuelt: arket for den base, pakken skal bruges i (samme mappe som --ark, hvis det er den samme)")
            runder, aktuelt = _laes_runder(a.ark, a.ark_sha256, a.svar), _laes_ark(a.aktuelt)
            privat = kilde_mappe(a.aktuelt, True) / "ark-kilder.json"
            kilder = _laes(privat if privat.is_file() else a.aktuelt / "ark-kilder.json", "ARK_KILDER_UGYLDIGE")
            _krav(ark_sha256(byg_ark(kilder, opdigtet=aktuelt["opdigtet"])) == ark_sha256(aktuelt), "ARK_KILDER_AFVIGER", "det aktuelle ark er ikke bygget af sine kilder")
            pakke, oversigt = pakke_af_svar(runder, aktuelt=aktuelt, delvist=a.delvist, import_key=a.import_key, proeve=a.proeve_uden_godkendelse, erklaeringer=kilder.get("erklaeringer"))
            opgaver: list = []
            aabne = proev(kilder, pakke, opgaver)
            givet = {_kanonisk(x["noegle"]) for x in pakke["afgoerelser"]}
            afvist = [k for k in aabne if "noegle" in k and _kanonisk(k["noegle"]) in givet]
            _krav(not afvist, "ARK_KAEDE_AFVISER", f"kæden ville stille {len(afvist)} besvarede kort igen")
            raa = (_kanonisk(pakke) + "\n").encode("utf-8")
            write_private_replace(a.ud, raa)
            rapport = {"status": "skrevet", "pakke_sha256": hashlib.sha256(raa).hexdigest(), **oversigt, "aabne_i_foerste_stop": len(aabne), "opgaver": opgaver}
    except (ArkFejl, ric.KaedeFejl, bim.ManifestFejl, kg.GateFejl, PakkeFejl, ProfileError, PrivateIOError, OSError) as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return 2
    print(json.dumps(rapport, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())

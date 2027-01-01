#!/usr/bin/env python3
"""Godkendelsesarket til tillægskernen og det ark, `build_import_manifest.py --tillaeg` tager (#883, opgave 12b).  Ingen database, ingen eksterne filer.

  psql … -f presens_visning.sql | presens_kernark.py gem --ud visning.json          basens svar som en privat fil; et tomt eller afbrudt svar afvises
  presens_kernark.py noder       forslagsplan.json --eksport importklar.json --ud noder.json
  presens_kernark.py personer    forslagsplan.json --eksport importklar.json --kendte kendte.json --ud personer.json
  presens_kernark.py byg         forslagsplan.json --profiler … --forslag … --visning … --personer … --ud ark.html
  presens_kernark.py spoergsmaal forslagsplan.json --profiler … --forslag … --visning … --personer … --ud spoergsmaal.txt [--skabelon kernesvar.json]
  presens_kernark.py ark         forslagsplan.json --profiler … --forslag … --visning … --personer … --svar kernesvar.json --ud ark.json [--begrundelser afgoerelser.txt]
  presens_kernark.py efterse     forslagsplan.json --eksport importklar.json --kendte kendte-nu.json --personer … --ark ark.json

* `forslag` er svaret fra `tillaeg_forslag.sql`, `visning` fra `presens_visning.sql` (det, siden viser nu, målet og dets sum) og `kendte` fra
  `presens_kendte.sql`.  `personer.json` siger, hvem i basen listens personer er; er en forkert, så ret den under `personer`, og lav arket igen.
* Hver oplysning bliver skrevet, valgt fra med en grund eller stillet som et spørgsmål.  Der spørges kun ved reel tvivl: om det er samme person, en ny øverste
  titel, en stilling, der ligner en læsefejl, en vielse, hvor en af de to har flere ægteskaber, og en dato, der strider mod vores.  Resten godkendes gruppe for gruppe.
* Listens poster, der ikke er koblet til nogen, står i `personer.json` (`ikke_koblet`) og i arket, så ingen falder ud i stilhed.
* Arket kan besvares i en browser (`byg`) eller i en fil (`spoergsmaal` med `--skabelon`); reglerne og afvisningerne er de samme.  Svarfilen er
  {plan_sha256, svar, spoergsmaal, hvem, begrundelser}: `spoergsmaal` er teksten ved hvert id, så et svar ikke kan havne på et andet spørgsmål, `hvem` er
  en rolle eller initialer og skal være udfyldt, begrundelserne er frivillige.
* Svarfilen gælder kun netop det ark, den er hentet fra: `plan_sha256` er summen af alt, arket er lavet af.  Mangler et svar, bliver der intet ark til kernen.
  Filens egen sum er arkets `afgoerelse_sha256`, så pakken er bundet til svarene.
* `efterse` køres lige før udgivelsen med et nyt svar fra `presens_kendte.sql`: er en af stamtavlens poster siden blevet koblet til en anden person, stopper det.
* Alt fra bogen og basen indsættes som tekst.  Filerne rummer oplysninger om nulevende: de skrives med rettigheden 0600 og aldrig i en mappe, git følger.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter, defaultdict
from html import escape
from itertools import islice, product
from pathlib import Path

from presens_basis import TillaegFejl, write_private_replace
from presens_forslag import FORKERT_INDHOLD, PROFILER, STED, VIELSE, forkert_indhold, json_af, krav, laes_fil, laes_plan, privat_mappe, tvivl
from presens_sammenlign import lydnoegle, navneled
from presens_tillaeg import kontrolsum
from presens_nye import Nye

import build_import_manifest as bim  # noqa: E402  (stien sættes af presens_eksport)
import tillaeg_pakke  # noqa: E402

VISNING = "daa-presens-visning/2"
PERSONER = "daa-presens-personer/2"
#: Titlerne, siden sætter øverst (private.person_visnings_fakt).
ADEL = {"greve", "grevinde", "komtesse", "comtesse", "lensgreve", "lensgrevinde", "baron", "baronesse", "friherre", "friherreinde", "rigsgreve", "rigsgrevinde"}
JA, NEJ = "ja", "nej"
FLORUIT = "Årstal, når fødsel og død mangler"
#: Så mange kombinationer af svar om én person regnes ud på forhånd.  Er der flere, og ender det med noget, intet kort har vist, stopper arket.
MAKS_KOMBINATIONER = 1024
#: Fra så mange ægtefæller, hvor kun navnet passer, står de i listen uden browser i én tabel med bogen og os side om side.
MANGE_KUN_NAVN = 4
#: Det, der ikke er et spørgsmål, godkendt gruppe for gruppe: navn, forklaring, og om tabellen står åben.
GRUPPER = {"doedsfald": ("Dødsfald", "Bogen siger, at personen er død, og det ved vi ikke. Datoen kommer med. En redaktør skal selv registrere personen som død.", True),
           "nye": ("Nye oplysninger", "Skrives, når du godkender gruppen. Se efter, om personen er den rigtige, og om bogens ord er en rigtig oplysning.", True),
           "samme": ("Samme som før", "Bogen siger det, vi har. Den kommer på som ekstra kilde, og siden viser det samme.", False),
           "ude": ("Skrives ikke", "Bogens tekst gemmes, men oplysningen kommer ikke på siden.", False)}
_GRUPPEVALG = {JA: "Ja, gruppen er rigtig", NEJ: "Nej, stop. Intet skrives, før arket er lavet om"}
_ORD = {"person.name": "Navn", "person.title": "Titel", "person.occupation": "Stilling", "person.birth": "Født", "person.death": "Død", VIELSE: "Vielse"}
_EN = {"person.birth": "fødslen", "person.death": "dødsfaldet"}
#: Hvorfor noget ikke skrives: basens grund → hverdagsord
_GRUND = {"findes_i_forvejen": "står der allerede", "samme_som_andet_forslag": "står to steder i listen og skrives kun én gang", "bliver_i_biografien": "bliver kun i bogens tekst",
          "person_ukendt": "personen er ikke koblet til nogen, vi har", "ingen_familie_med_begge": "vi har ikke de to som ét par", "ingen_dato_eller_sted": "bogen siger hverken hvornår eller hvor",
          "afvist": "du har sagt nej"}


def _fold(t) -> str:
    return re.sub(r"[\s°.]+", " ", str(t or "")).strip().casefold()


def _adel(titel) -> bool:
    return str(titel).strip().lower() in ADEL


def _afvist() -> dict:
    return {"skrives": False, "grund": "afvist", "note": None}


def _graenser(d: dict) -> tuple:
    """To datoer er kun den samme, når både grænserne og ordet foran (ca., før, efter) er ens."""
    return d["date_min"], d["date_max"], d.get("date_qualifier") or None


def _fuldt(navn: str, slaegtsnavn: str | None) -> str:
    """Som regen_person_visning: linjens slægtsnavn sættes efter navnet, når det ikke allerede slutter på det."""
    return navn if not slaegtsnavn or f" {_fold(navn)}".endswith(f" {_fold(slaegtsnavn)}") else f"{navn} {slaegtsnavn}"


def _floruit(foedt: str | None, doed: str | None, aar: list[int] | None) -> str | None:
    """Som regen_person_floruit: årstallene vises kun, når hverken fødsel eller død gør det."""
    if (foedt or "").strip() or (doed or "").strip() or not aar:
        return None
    return str(aar[0]) if aar[0] == aar[1] else f"{aar[0]}–{aar[1]}"


# ---------------------------------------------------------------- hvem er hvem

def noder(plan: dict, eksport: dict, tidligere: bool = False, identitet: dict | None = None) -> dict[str, str]:
    """Dem med egen post, som `presens_sammenlign.py` har genfundet i stamtavlen → stamtavlens post.  Spørgsmålet til `presens_kendte.sql`."""
    egne = {p["record_key"] for p in plan["poster"]}
    ud = {q["noegle"]: q["foreslaaet_samme_som"] for p in eksport["poster"] for q in p["personer"]
          if (tidligere or q["noegle"] == p["record_key"]) and q["noegle"] in egne and q["foreslaaet_samme_som"]}
    if tidligere and identitet:
        # Sammenligningen har også poster fra tidligere lister, som eksporten
        # ikke peger på. Kun de udgaver, der har en kilde i opslaget, tæller.
        andre = defaultdict(list)
        for n, i in identitet.items():
            if "#" in n and n.split("#")[0] != eksport["udgave"]:
                andre[i].append(n)
        for n in sorted(egne - ud.keys()):
            if n in identitet and andre[identitet[n]]:
                ud[n] = sorted(andre[identitet[n]])
    return ud


def bogens(plan: dict) -> dict[str, dict]:
    """Hvad listen selv siger om hver person: {nøgle: {navn, kaldenavn, foedenavn, foedt, doed: om bogen skriver, at personen er død, viet: [dato]}}.
    Også det, der ikke blev et forslag: en fødsel, der ikke kan læses som en dato, står med `ulaeselig` og de årstal, der er i den."""
    ud: dict[str, dict] = defaultdict(lambda: {"navn": None, "kaldenavn": None, "foedenavn": None, "foedt": None, "doed": False, "viet": []})
    for p in plan["poster"]:
        for f in p["forslag"]:
            if f["praedikat"] == "person.name" and not ud[f["noegle"]]["navn"]:
                ud[f["noegle"]]["navn"] = f["value"]
            if f["praedikat"] == "person.birth" and not ud[f["noegle"]]["foedt"]:
                ud[f["noegle"]]["foedt"] = f["dato"] | {"trykt": f["value"]}
            if f["praedikat"] == "person.death":
                ud[f["noegle"]]["doed"] = True
            if f["praedikat"] == VIELSE and f["dato"]:
                for n in {f["noegle"], f["partner"]} - {None}:
                    ud[n]["viet"].append(f["dato"])
    for t in plan["ikke_foreslaaet"]:
        if t["type"] == "fødsel" and not ud[t["noegle"]]["foedt"]:
            ud[t["noegle"]]["foedt"] = _ulaeselig(t["trykt"])
        if t["type"] == "død":
            ud[t["noegle"]]["doed"] = True
        if t["type"] in ("navn", "kaldenavn", "foedenavn") and not ud[t["noegle"]][t["type"]]:
            ud[t["noegle"]][t["type"]] = t["trykt"]
    return ud


def _ulaeselig(trykt: str | None) -> dict:
    """En fødsel, vi ikke kan læse som en dato.  Årstallene i den kan stadig stride mod vores, også når et ciffer er læst som et bogstav (»197O«)."""
    t = re.sub(r"(?<=\d)[lI|](?=\d)", "1", re.sub(r"(?<=\d)[OoQ]|[OoQ](?=\d)", "0", trykt or ""))
    aar = sorted(re.findall(r"(?<!\d)(?:1\d|20)\d\d(?!\d)", t))
    return {"trykt": trykt, "ulaeselig": True, "date_min": f"{aar[0]}-01-01" if aar else None, "date_max": f"{aar[-1]}-12-31" if aar else None, "date_qualifier": "ulæselig"}


def _led(navn: str | None) -> list[str]:
    return [lydnoegle(x) for x in navneled(navn) if len(x) > 1]


def _hel_dag(d: dict | None) -> str | None:
    return d["date_min"] if d and d["date_min"] and d["date_min"] == d["date_max"] and not d.get("date_qualifier") else None


def navnet_passer(bog: dict, navne: list[str], foedenavne: list[str], *, egen_post: bool, samme_dag: bool, gift_med: set[str] = frozenset(), streng: bool = True) -> bool:
    """Samme første navn eller kaldenavn OG et fælles efternavn.  Giftenavn og pigenavn tæller begge.  Et mellemnavn alene er ikke nok: brødre deler
    tit et.  Fornavne, der strider (»Carl Otto« og »Carl Frederik«), passer heller ikke, heller ikke for to født på samme dag: det kan være tvillinger.
    `streng=False` er koblingens egen, bredere regel: hellere koble og spørge end tabe en ægtefælle i stilhed.

    I sin egen post trykker listen ikke altid slægtsnavnet (det står i overskriften), og en kvinde kan hos os stå med sin mands navn.  Det kan kun
    bruges, når alle bogens led også står hos os, eller når de to er født på samme hele dag."""
    b, pige = _led(bog["navn"]), {x for n in foedenavne for x in _led(n)}
    bogens_pige = set(_led(bog["foedenavn"]))
    for navn in navne:
        v = _led(navn)
        if not b or not v:
            continue
        fornavne, vores_fornavne = set(b if egen_post or len(b) == 1 else b[:-1]), set(v[:-1] or v)
        faelles = fornavne & vores_fornavne
        foerste = b[0] == v[0] or bool(set(_led(bog["kaldenavn"])) & vores_fornavne)
        # Fornavne, kun den ene side har; et efternavn, den anden har et andet sted i navnet, tæller ikke.
        kun_bogen, kun_vores = fornavne - set(v) - pige - gift_med, vores_fornavne - set(b) - bogens_pige - gift_med
        if not faelles or not (foerste and not (kun_bogen and kun_vores) if streng else samme_dag or foerste or len(faelles) > 1):
            continue
        bag, vores_bag = {*b[1:], *bogens_pige}, {*v[1:], *pige}
        if v[-1] in bag or b[-1] in vores_bag or bogens_pige & vores_bag or pige & bag:
            return True
        if egen_post and (samme_dag or set(b) <= set(v)) or samme_dag and v[-1] in gift_med:
            return True
    return False


def foedsel_strider(bog: dict | None, vores: list[dict]) -> bool:
    """Et andet år, eller to hele datoer, der er forskellige.  Passer blot én af vores, strider de ikke."""
    vores = [x for x in vores if x["date_min"] or x["date_max"]]
    if not bog or not vores:
        return False
    def strider(x: dict) -> bool:
        hele = _hel_dag(bog), _hel_dag(x)
        aar = [(d["date_min"] or "0001")[:4] for d in (bog, x)], [(d["date_max"] or "9999")[:4] for d in (bog, x)]
        return None not in hele and hele[0] != hele[1] or max(aar[0]) > min(aar[1])
    return all(strider(x) for x in vores)


def _smal(d: dict | None) -> bool:
    """Siger datoen, hvilket år det var?  Højst ét år mellem mindste og største.  En åben (»efter 1940«) eller bredere dato (»1950-90«) bekræfter ingenting."""
    return bool(d and d["date_min"] and d["date_max"]) and not d.get("ulaeselig") and int(d["date_max"][:4]) - int(d["date_min"][:4]) <= 1


def foedsel_bekraefter(bog: dict | None, vores: list[dict]) -> bool:
    """Har begge sider en fødsel, der kan læses og er smal nok, og siger de det samme år?"""
    return _smal(bog) and any(_smal(x) and not foedsel_strider(bog, [x]) for x in vores)


def _moedes(a: dict, b: dict) -> bool:
    """Kan de to datoer være det samme år?  En åben grænse mødes med alt på sin side."""
    return max((a["date_min"] or "0001")[:4], (b["date_min"] or "0001")[:4]) <= min((a["date_max"] or "9999")[:4], (b["date_max"] or "9999")[:4])


def _samme_aar(a: dict, b: dict) -> bool:
    return _smal(a) and _smal(b) and _moedes(a, b)


def kobl(plan: dict, eksport: dict, svar: dict) -> dict:
    """Listens personer → rækker i basen.  Den, der har sin egen post, er fundet gennem stamtavlens post (`presens_sammenlign.py`).  En ægtefælle er
    kun fundet, når netop én af personens ægtefæller i basen har samme navn eller er født på samme hele dag; et årstal er aldrig nok.  Om det så også er
    den samme person, prøves igen i arket (`Sag._samme`)."""
    poster = {p["record_key"] for p in plan["poster"]}
    kendte, ud, usikre, bog = svar["kendte"], {}, list(svar["ikke_fundet"]), bogens(plan)
    paa_person: dict[int, list[str]] = defaultdict(list)
    for noegle, k in sorted(kendte.items()):
        krav(noegle in poster, "KENDT_UDEN_POST")
        hoved = kendte.get(noegle.split("/")[0]) if "/" in noegle else None
        ud[noegle] = {"person_id": k["person_id"], "genkendt_paa": [hoved["person_id"]] if hoved else []}
        if "/" not in noegle:
            paa_person[k["person_id"]].append(noegle)
    dobbelt = [n for ns in paa_person.values() if len(ns) > 1 for n in ns]
    krav(not dobbelt, f"TO_POSTER_PAA_SAMME_PERSON:{','.join(dobbelt)}")
    for v in plan["vielser"]:
        hoved, q = kendte.get(v["noegle"]), v["partner"]
        if not hoved or not q or q in ud:
            continue
        dag = _hel_dag(bog[q]["foedt"])
        mulige = set()
        for m in hoved["aegtefaeller"]:
            samme_dag = dag is not None and dag == _hel_dag(m)
            if bog[q]["navn"] and (samme_dag or navnet_passer(bog[q], [x for x in (m["navn"], *m.get("navne", [])) if x], m.get("foedenavne", []), egen_post=False, samme_dag=False, streng=False)):
                mulige.add(m["person_id"])
        if len(mulige) == 1:
            ud[q] = {"person_id": mulige.pop(), "genkendt_paa": [hoved["person_id"]]}
        elif hoved["aegtefaeller"]:
            usikre.append(q)
    # `fundet` er det samme én gang til: `personer` må et menneske rette, og `efterse` skal kunne se, om basen siden har fået et andet svar.
    # `ikke_koblet` er alle, der ikke kom med, også dem, `presens_sammenlign.py` aldrig fandt i stamtavlen: intet bliver skrevet om dem.
    return {"format": PERSONER, "plan_sha256": plan["plan_sha256"], "personer": ud, "fundet": json.loads(json.dumps(ud)), "ikke_fundet": sorted(usikre),
            "ikke_koblet": [p["record_key"] for p in plan["poster"] if p["record_key"] not in ud]}


# ---------------------------------------------------------------- hvad sker der med hver oplysning

class Sag:
    """Alt, arket er lavet af, prøvet mod hinanden, og hver oplysnings udfald."""

    def __init__(self, plan: dict, profiler: dict, forslag: dict, visning: dict, personer: dict,
                 eksport: dict | None = None, opslag: dict | None = None, virkning: list | None = None):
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
        self.orden = list(poster)
        krav(set(self.id_af) <= set(poster), "PERSONER_UDEN_POST")
        self.ikke_koblet = [n for n in self.orden if n not in self.id_af]      # regnet her igen: `personer` må rettes i hånden
        self.taget_ud, self.tvetydig = set(personer["fundet"]) - set(self.id_af), set(personer["ikke_fundet"])
        krav(set(self.id_af.values()) == set(self.person), "VISNING_PASSER_IKKE")
        egne_poster = Counter(i for n, i in self.id_af.items() if "/" not in n)
        dobbelt = sorted(n for n, i in self.id_af.items() if "/" not in n and egne_poster[i] > 1)
        krav(not dobbelt, f"TO_POSTER_PAA_SAMME_PERSON:{','.join(dobbelt)}")
        self.genkendt_paa = {n: set(p.get("genkendt_paa", [])) for n, p in personer["personer"].items()}
        for n, paa in self.genkendt_paa.items():
            # En ægtefælle er fundet gennem hovedpersonen.  Har et menneske siden rettet, hvem han er, ville et nej til ham ikke holde hende ude.
            hoved = self.id_af.get(n.split("/")[0])
            krav(paa == ({hoved} if "/" in n and hoved is not None else set()), f"GENKENDT_PAA_EN_ANDEN:{n}")
        krav(set().union(*self.genkendt_paa.values()) | set(self.person) <= set(visning["maal"]["personer"]), "MAALET_MANGLER_EN")
        for p in self.person.values():
            post = next(n for n, i in self.id_af.items() if i == p["id"])
            krav(p["dublet_af"] is None, f"PERSON_ER_EN_DUBLET:{post}")
            krav(p["kladde"] is False, f"PERSON_ER_EN_KLADDE:{post}")
            # Reglen her og serverens egen cache skal være enige, før vi siger, hvad der ændrer sig.
            krav(_floruit(p["foedt"], p["doed"], p["floruit_aar"]) == p["floruit"], f"FLORUIT_REGLEN_ER_EN_ANDEN:{post}")
        # Én persona pr. person: basen tager kun én kobling.  Den egne post går forud for en omtale som ægtefælle.
        self.hoved: dict[int, str] = {}
        for n in sorted(self.id_af, key=lambda n: ("/" in n, self.orden.index(n))):
            self.hoved.setdefault(self.id_af[n], n)
        self._par_forslag(poster)
        self.udfald: dict[str, dict] = {}
        self.kort: dict[str, dict] = {}
        self.bog = bogens(plan)
        self.nye = None
        if eksport is not None:
            krav(opslag is not None, "NYE_OPSLAG")
            krav(kontrolsum(eksport) == plan["eksport_sha256"], "EKSPORTEN_ER_EN_ANDEN")
            self.personer = personer
            if self.ikke_koblet or any(q["noegle"] not in self.id_af for p in eksport["poster"] for q in p["personer"]):
                self.nye = Nye(self, eksport, opslag, virkning)
                self.sum = kontrolsum({"sag": self.sum, "opslag": opslag, "virkning": virkning})
        for n in sorted(self.id_af, key=self.orden.index):
            if (grunde := self._samme(n)):
                self.kort[f"person:{n}"] = {"id": f"person:{n}", "slags": "person", "noegler": [], "liste": n, "grunde": grunde, "valg": {JA: {}, NEJ: {}}}
        self._fakta()
        self._vielser()
        daekket = [*self.udfald, *(n for k in self.kort.values() for n in k["noegler"])]
        krav(sorted(daekket) == sorted(self.oplysning), "ARK_DAEKNING")
        for k in self.kort.values():
            # Et nej til et af disse personkort får kortet til at falde væk.
            k["bort"] = [p["id"] for p in self.kort.values() if p["slags"] == "person" and p is not k and self.beroert(k) & self.holdt_ude({p["liste"]})[1]]
        self.grupper = {g: ns for g in GRUPPER if (ns := [n for n in sorted(self.udfald, key=self._plads) if self._gruppe(self.udfald[n]) == g])}
        self.ikke_koblet_tekst = ("Se listen over nye og fravalgte. Kun de godkendte personer og bånd kommer med." if self.nye
                                  else "Dem har vi ikke fundet hos os. Bogens tekst gemmes, men intet skrives om dem.")

        self.mulige = self._mulige()

    def soegning(self):
        return self.nye.soegning(self.nye.kort) if self.nye else []

    def soegning_efter(self, svar):
        self.besvar(json_af(svar, "svarene"))
        if not self.nye:
            return []
        krav(not self.nye.kobling, "NYE_KOBLING_KRAEVER_NYT_ARK")
        return self.nye.soegning(self.nye.endelige)

    def kobl_nye(self, svar):
        """Et ja til en kandidat giver en ny personer.json. Den gamle
        fundet-liste bevares, så efterse stadig kan prøve opslaget."""
        self.besvar(json_af(svar, "svarene"))
        krav(self.nye and self.nye.kobling, "NYE_INGEN_KOBLING")
        personer = dict(self.personer["personer"])
        samme = dict(self.personer.get("samme_nye", {}))
        for n, t in self.nye.kobling.items():
            pid = t["person_id"]
            if pid is None:
                anden = self.nye.efter[t["ny_persona_key"]]
                krav(n != anden and anden not in self.nye.kobling, "NYE_MODSTRID")
                samme[n] = anden
                continue
            hoved = self.id_af.get(n.split("/")[0])
            personer[n] = {"person_id": pid, "genkendt_paa": [hoved] if "/" in n and hoved is not None else []}
        return self.personer | {"personer": personer, "ikke_koblet": [n for n in self.orden if n not in personer]} | ({"samme_nye": samme} if samme else {})

    def _plads(self, n: str) -> tuple:
        o = self.oplysning[n]
        return self.orden.index(o["liste"]), list(_ORD).index(o["f"]["praedikat"]), n

    @staticmethod
    def _gruppe(u: dict) -> str:
        return "ude" if not u["skrives"] else "doedsfald" if u.get("doedsfald") else "samme" if u.get("samme") else "nye"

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

    def _spoerg(self, slags: str, valg: dict[str, dict[str, dict]], **mere) -> None:
        """`valg`: hvert svar → {oplysning: udfald}.  Alle svar siger noget om de samme oplysninger."""
        noegler = sorted(next(iter(valg.values())))
        krav(all(sorted(v) == noegler for v in valg.values()), "ARK_DAEKNING")
        i = f"{slags}:{noegler[0]}"
        self.kort[i] = {"id": i, "slags": slags, "noegler": noegler, "valg": valg} | mere

    # ---- er det samme person?

    def vores_navne(self, person: int) -> list[str]:
        p = self.person[person]
        return [x for x in (p["navn"], *(f["tekst"] for f in p["fakta"] if f["faktatype"] == "navn")) if x]

    def _samme(self, liste: str) -> list[str]:
        """Hvorfor det skal spørges, om bogens person er vores.  Tom, når navnet passer, og noget mere end navnet bekræfter det.

        navn: fornavnene eller efternavnet passer ikke · foedsel: fødslerne strider · doed: hos os er personen død, før bogen lader hende leve ·
        foraeldre: bogens forælder er koblet til en anden end en af vores forældre · ubekraeftet: fødslen er ikke bekræftet på begge sider (egen post) ·
        aegteskaber: vi har et andet antal end bogen, og hverken hele fødselsdagen eller hele vielsesdagen er ens · kun_navn: hverken fødsel eller vielse
        bekræfter ægtefællen."""
        person, bog = self.id_af[liste], self.bog[liste]
        fakta = self.person[person]["fakta"]
        foedt = [x for x in fakta if x["faktatype"] == "fødsel"]
        dag = _hel_dag(bog["foedt"])
        egen_post = "/" not in liste
        hoved = None if egen_post else self.id_af.get(liste.split("/")[0])
        gift_med = {x for n in (self.vores_navne(hoved) if hoved is not None else []) for x in _led(n)[1:]} | set(_led(self.person[person]["slaegtsnavn"]))
        passer = navnet_passer(bog, self.vores_navne(person), [x["tekst"] for x in fakta if x["faktatype"] in ("fødenavn", "adelsnavn") and x["tekst"]], egen_post=egen_post,
                               samme_dag=dag is not None and dag in map(_hel_dag, foedt), gift_med=gift_med)
        strider, bekraeftet = foedsel_strider(bog["foedt"], foedt), foedsel_bekraefter(bog["foedt"], foedt)
        antal = self.antal_vielser(liste)
        # Er en hel dag ens, er det hende; så har vi blot et ægteskab mere eller mindre end bogen, og det er der tit.
        vores_dage = {_hel_dag(h) for h in self.vores_vielser(liste)} | {None}
        samme_dag = dag is not None and dag in map(_hel_dag, foedt) or any(_hel_dag(d) not in {None} and _hel_dag(d) in vores_dage for d in bog["viet"])
        return [g for g, ja in (("navn", not passer), ("foedsel", strider), ("doed", self.doed_foer(liste)), ("foraeldre", self.anden_foraelder(liste)), ("ubekraeftet", egen_post and not strider and not bekraeftet),
                                ("aegteskaber", antal[0] != antal[1] and not samme_dag), ("kun_navn", not egen_post and not strider and not bekraeftet and not self._vielsen_bekraefter(liste))) if ja]

    def antal_vielser(self, liste: str) -> tuple[int, int]:
        """(bogens, vores) antal ægteskaber for den, hvis post ægtefællen står i.  For en egen post spørges der ikke, og de to er ens."""
        hoved = self.id_af.get(liste.split("/")[0])
        return (0, 0) if "/" not in liste or hoved is None else (sum(v["noegle"] == liste.split("/")[0] for v in self.plan["vielser"]), self.antal_aegteskaber(hoved))

    def vores_vielser(self, liste: str) -> list[dict]:
        """Vores vielser mellem ægtefællen og den, hvis post hun står i, også når den ene står på en dublet."""
        hoved = self.id_af.get(liste.split("/")[0])
        if "/" not in liste or hoved is None:
            return []
        ga, gb = set(self.person[hoved]["gruppe"]), set(self.person[self.id_af[liste]]["gruppe"])
        return [h for f in self.familie.values() if any(p["id"] in ga for p in f["partnere"]) and any(p["id"] in gb for p in f["partnere"]) for h in f["haendelser"] if h["faktatype"] == "vielse"]

    def _vielsen_bekraefter(self, liste: str) -> bool:
        """Er de to gift samme år i bogen og hos os?"""
        return any(_samme_aar(d, h) for d in self.bog[liste]["viet"] for h in self.vores_vielser(liste))

    def anden_foraelder(self, liste: str) -> list[str]:
        """Bogens forældre, der er koblet til en person hos os, som ikke er en af vores forældre til barnet.  Dubletter tæller som den samme.  Kender vi
        ingen forældre, eller er bogens ikke koblet, er der intet at holde op mod hinanden."""
        vores = {x["id"] for x in self.person[self.id_af[liste]]["foraeldre"]}
        return [n for n in self.plan["foraeldre"].get(liste, []) if vores and n in self.id_af and not vores & set(self.person[self.id_af[n]]["gruppe"])]

    def doed_foer(self, liste: str) -> tuple[str, str] | None:
        """(vores dødsdato, det i bogen, der er senere): bogens fødsel, en vielse eller udgavens år.  Året tæller kun, når bogen ikke selv skriver, at
        personen er død; ældre lister nævner folk, der er døde siden, og det er ingen strid."""
        doede = [x for x in self.person[self.id_af[liste]]["fakta"] if x["faktatype"] == "død" and x["date_max"]]
        if not doede:
            return None
        vores, bog = min(doede, key=lambda x: x["date_max"]), self.bog[liste]
        senere = [(f"at personen er født {bog['foedt']['trykt']}", bog["foedt"]["date_min"])] if bog["foedt"] else []
        senere += [(f"en vielse i {d['date_min'][:4]}", d["date_min"]) for d in bog["viet"] if d["date_min"]]
        if not bog["doed"] and (aar := re.search(r"(?<!\d)(?:1\d|20)\d\d(?!\d)", self.plan["udgave"])):
            senere.append((f"personen som nulevende i {aar[0]}", f"{aar[0]}-01-01"))
        return next(((vores["date_raw"] or vores["date_max"][:4], hvad) for hvad, dag in senere if dag and vores["date_max"] < dag), None)

    def navn_afviger(self, liste: str) -> bool:
        """Bruger bogen et navneled, vi ikke har?  Så markeres navnet i arket."""
        pid = self.id_af.get(liste)
        return pid is None or not set(_led(self.bog[liste]["navn"])) <= {x for n in self.vores_navne(pid) for x in _led(n)}

    def holdt_ude(self, nej: set[str]) -> tuple[set[int], set[str]]:
        """(personer, omtaler), intet må skrives om, når svaret er nej for omtalerne i `nej`.  Den, der kun er genkendt på en af dem, falder også ud."""
        personer, omtaler = set(), set()
        while True:
            nye = {n for n, i in self.id_af.items() if n not in omtaler and (n in nej or i in personer or self.genkendt_paa[n] & personer)}
            if not nye:
                return personer, omtaler
            omtaler |= nye
            # Et nej til en omtale siger intet om den, der har sin egen post; er det den egne post, er personen helt ude.
            personer |= {self.id_af[n] for n in nye if self.hoved[self.id_af[n]] == n}

    def beroert(self, k: dict) -> set[str]:
        """De omtaler, kortet handler om: personens egen og, ved en vielse, den andens."""
        return {k["liste"]} if k["slags"] == "person" else {x for n in k["noegler"] for x in (self.oplysning[n]["liste"], self.oplysning[n]["c"].get("partner")) if x}

    # ---- fakta

    def _fakta(self) -> None:
        for n, o in self.oplysning.items():
            if o["f"]["praedikat"] == VIELSE:
                continue
            if self.nye and o["liste"] in self.nye.kort:
                hvad = o["f"]["praedikat"]
                if self._dobbelt(n, o):
                    self._udelad(n, "samme_som_andet_forslag")
                else:
                    self._skriv(n, udfald="nyt", fact_id=None, visning=hvad != "person.occupation",
                                doedsfald=hvad == "person.death", note="kun hvis personen oprettes")
            elif o["person"] is None:
                self._udelad(n, "person_ukendt", self._ikke_genkendt(o["liste"]))
            elif self.hoved[o["person"]] != o["liste"]:
                self._anden_omtale(n, o)
            elif self._dobbelt(n, o):
                self._udelad(n, "samme_som_andet_forslag")
            elif o["c"].get("dato"):
                self._dato(n, o)
            else:
                self._tekst(n, o)
                if o["f"]["praedikat"] == "person.name":
                    self._navn_i_tvivl(n, o)

    def _ikke_genkendt(self, liste: str) -> str | None:
        """»bogens X passer ikke med vores Y«: de ægtefæller, vi har til personen, som listen ikke er koblet til."""
        hoved = self.id_af.get(liste.split("/")[0])
        if "/" not in liste or hoved is None:
            return None
        gruppe, koblede = set(self.person[hoved]["gruppe"]), {i for x in self.person.values() if x["id"] != hoved for i in x["gruppe"]}
        vores = sorted({p["navn"] or "uden navn" for f in self.person[hoved]["aegteskaber"] for p in self.familie[f]["partnere"] if p["id"] not in gruppe | koblede})
        bog = self.bog[liste]["navn"] or "ægtefælle uden navn"
        return f"bogens »{bog}« passer ikke med vores {' eller '.join(f'»{x}«' for x in vores)}" if vores else f"vi har ingen ægtefælle, der kan være bogens »{bog}«"

    def _dobbelt(self, n: str, o: dict) -> bool:
        """Samme oplysning én gang til i personens egen post, eller et navn eller en dato mere: af dem kan en person kun få ét nyt faktum."""
        flere = self.visning["faktatyper"][o["f"]["praedikat"]] in self.visning["flere_fakta"]
        return any(x["liste"] == o["liste"] and x["f"]["praedikat"] == o["f"]["praedikat"] and (not flere or _fold(x["f"]["value"]) == _fold(o["f"]["value"]))
                   for m, x in self.oplysning.items() if m < n)

    def _anden_omtale(self, n: str, o: dict) -> None:
        """Personen har også sin egen post.  Basen kobler kun én omtale pr. person, så det, der kun står her, bliver i bogens tekst."""
        def noegle(x):
            return _graenser(x["c"]["dato"])
        ens = any(x["liste"] == self.hoved[o["person"]] and x["f"]["praedikat"] == o["f"]["praedikat"]
                  and (noegle(x) == noegle(o) if o["c"].get("dato") else _fold(x["f"]["value"]) == _fold(o["f"]["value"])) for x in self.oplysning.values())
        if ens:
            self._udelad(n, "samme_som_andet_forslag")
        else:
            self._udelad(n, "bliver_i_biografien", "står kun, hvor personen er nævnt som ægtefælle")

    def _har(self, o: dict) -> list[dict]:
        return [x for x in self.person[o["person"]]["fakta"] if x["faktatype"] == self.visning["faktatyper"][o["f"]["praedikat"]]]

    def _paa(self, n: str, o: dict, maal: list[dict], note: str, samme: bool = False) -> None:
        """Bogens ord som ekstra påstand på et faktum, vi har.  Kun på personens egen række og kun, når den er afklaret."""
        egne = [x for x in maal if x["person_id"] == o["person"] and x["afklaret"]]
        if egne:
            self._skriv(n, udfald="paastand", fact_id=egne[0]["fact_id"], visning=False, note=note, samme=samme)
        else:
            self._udelad(n, "findes_i_forvejen", "står på en dublet af personen eller er ikke afgjort af redaktionen")

    def _tekst(self, n: str, o: dict) -> None:
        har, ny = self._har(o), _fold(o["f"]["value"])
        if (ens := [x for x in har if _fold(x["tekst"]) == ny]):
            andre = sorted({x["tekst"] for x in har if x["tekst"] and _fold(x["tekst"]) != ny}) if o["f"]["praedikat"] == "person.name" else []
            return self._paa(n, o, ens, f"bogen siger det samme som ét af vores navne; vi har også {', '.join(f'»{x}«' for x in andre)}" if andre
                             else "bogen siger det samme og kommer på som ekstra kilde", samme=not andre)
        if o["f"]["praedikat"] == "person.name":
            if not har:
                return self._skriv(n, udfald="nyt", fact_id=None, visning=True, note="vi har intet navn i forvejen")
            if (kortere := [x for x in har if x["tekst"] and set(_fold(x["tekst"]).split()) <= set(ny.split())]):
                return self._paa(n, o, kortere, "bogens navn er mere fuldstændigt; siden viser det samme som før")
            if any(set(ny.split()) <= set(_fold(x["tekst"]).split()) for x in har if x["tekst"]):
                return self._udelad(n, "findes_i_forvejen", "vi har navnet mere fuldstændigt")
            return self._udelad(n, "bliver_i_biografien", "vi har navnet i en anden form")
        # En stilling eller titel med et tegn, et tal eller personens navn i er måske en læsefejl.
        bog = self.bog[o["liste"]]
        tvivl_ = tvivl(o["f"]["value"], [bog["navn"], bog["kaldenavn"], bog["foedenavn"], *self.vores_navne(o["person"])])
        ny_, nej = {"skrives": True, "note": None, "udfald": "nyt", "fact_id": None}, _afvist()
        if o["f"]["praedikat"] == "person.title" and self._bliver_oeverst(o, har):
            return self._spoerg("titel", {JA: {n: ny_ | {"visning": True}}, NEJ: {n: nej}}, tvivl=tvivl_)
        if tvivl_:
            return self._spoerg("tekst", {JA: {n: ny_ | {"visning": False}}, NEJ: {n: nej}}, tvivl=tvivl_)
        self._skriv(n, udfald="nyt", fact_id=None, visning=False, note="kommer til ved siden af det, vi har" if har else "vi har den ikke i forvejen")

    def _navn_i_tvivl(self, n: str, o: dict) -> None:
        """Et navn, der ligner en læsefejl, skrives kun efter et ja.  Har vi netop det navn i forvejen, er der intet at spørge om."""
        u, vores = self.udfald[n], {_fold(x["tekst"]) for x in self._har(o)}
        if u["skrives"] and _fold(o["f"]["value"]) not in vores and (tvivl_ := tvivl(o["f"]["value"], [], navn=True)):
            del self.udfald[n]
            self._spoerg("tekst", {JA: {n: u}, NEJ: {n: _afvist()}}, tvivl=tvivl_)

    def _titler(self, person: int) -> list[dict]:
        """De titler, siden kan vise øverst: på personens egen række og afklaret."""
        return [x for x in self.person[person]["fakta"] if x["faktatype"] == "titel" and x["person_id"] == person and x["afklaret"] and x["tekst"] is not None]

    def _bliver_oeverst(self, o: dict, har: list[dict]) -> bool:
        """Som private.person_visnings_fakt: en adelstitel går forud, ellers den ældste.  Er der ingen afklaret titel, kan enhver ny blive den øverste."""
        egne = self._titler(o["person"])
        return not egne or _adel(o["f"]["value"]) and not any(_adel(x["tekst"]) for x in egne)

    def _dato(self, n: str, o: dict) -> None:
        har, d, hvad = self._har(o), o["c"]["dato"], o["f"]["praedikat"]
        doedsfald = hvad == "person.death" and self.person[o["person"]]["levende"] is not False
        if not har:
            return self._skriv(n, udfald="nyt", fact_id=None, visning=True, doedsfald=doedsfald,
                               note="datoen kommer med, men siden viser stadig personen som nulevende, til en redaktør retter det" if doedsfald else "vi har ingen dato i forvejen")
        def forhold(x: dict) -> str:
            if not (x["date_min"] or x["date_max"]):
                return "ens" if _fold(x["date_raw"]) == _fold(o["f"]["value"]) else "uden dato"
            if _graenser(x) == _graenser(d):
                return "ens"
            (a, b), (e, f) = (((y["date_min"] or "0001-01-01"), (y["date_max"] or "9999-12-31")) for y in (d, x))
            return "passer" if e <= a <= b <= f or a <= e <= f <= b else "strider"
        alle = [(x, forhold(x)) for x in har]
        arter = {r for _, r in alle}
        if "strider" not in arter and arter != {"uden dato"}:
            samme = arter == {"ens"}
            return self._paa(n, o, [x for r in ("ens", "passer") for x, y in alle if y == r], "bogen siger det samme og kommer på som ekstra kilde" if samme
                             else "bogens dato passer med vores, men er ikke den samme; den lægges ved siden af, og siden viser det samme som før", samme=samme)
        egne = [x for r in ("ens", "passer", "uden dato", "strider") for x, y in alle if y == r and x["person_id"] == o["person"] and x["afklaret"]]
        if not egne:
            return self._udelad(n, "bliver_i_biografien", "vores egen dato står på en dublet eller er ikke afgjort af redaktionen")
        self._spoerg("dato", {JA: {n: {"skrives": True, "note": None, "udfald": "paastand", "fact_id": egne[0]["fact_id"], "visning": False}}, NEJ: {n: _afvist()}}, strider="strider" in arter)

    # ---- vielser

    @staticmethod
    def _smallere(d: dict, h: dict) -> bool:
        """Fylder bogens dato mindre end vores?  Har vi slet ingen, gør den også."""
        return None not in (d["date_min"], d["date_max"]) and (not h["date_min"] or not h["date_max"] or h["date_min"] < d["date_min"] or d["date_max"] < h["date_max"])

    def antal_aegteskaber(self, person: int) -> int:
        return len(self.person[person]["aegteskaber"])

    def _vielser(self) -> None:
        paa: dict[int, list[tuple[str, dict]]] = defaultdict(list)
        # Nævner to poster samme vielse, skrives den med dato; den anden er den samme oplysning én gang til.
        for n, o in sorted(((n, o) for n, o in self.oplysning.items() if o["f"]["praedikat"] == VIELSE), key=lambda x: (x[1]["c"]["dato"] is None, x[0])):
            a, b = o["person"], self.id_af.get(o["c"]["partner"])
            v = next(v for v in self.plan["vielser"] if (v["noegle"], v["nr"]) == (o["liste"], o["c"]["nr"]))
            ider = self.visning["steder"].get(v["sted"] or "", [])
            o["sted_id"], o["sted"] = ider[0] if len(ider) == 1 else None, v["sted"]
            if self.nye and (o["liste"], v["nr"]) in self.nye.vielser:
                ejer = self.nye.vielser[o["liste"], v["nr"]]
                if ejer not in self.nye.kort:
                    self._udelad(n, "person_ukendt")
                elif not o["c"]["dato"] and o["sted_id"] is None:
                    self._udelad(n, "ingen_dato_eller_sted")
                else:
                    self._skriv(n, familie_ny=ejer, note="kun hvis ægteskabet oprettes")
                continue
            if a is None:
                self._udelad(n, "person_ukendt")
                continue
            if b is None or a == b:
                self._udelad(n, "ingen_familie_med_begge", "bogen nævner ikke ægtefællens navn, så vi kan ikke se, hvem det er" if v["navnloes"] else self._ikke_genkendt(o["c"]["partner"])
                             if b is None else "bogens to ægtefæller er koblet til samme person hos os")
                continue
            ga, gb = set(self.person[a]["gruppe"]), set(self.person[b]["gruppe"])
            faelles = [f for f in self.familie.values() if any(p["id"] in ga for p in f["partnere"]) and any(p["id"] in gb for p in f["partnere"])]
            direkte = [f for f in faelles if {a, b} <= {p["id"] for p in f["partnere"]}]
            gammel = [h for f in faelles for h in f["haendelser"] if h["faktatype"] == "vielse"]
            if gammel:
                d = o["c"]["dato"]
                strid = d and all(h["date_min"] and h["date_max"] and ((d["date_max"] or "9999") < h["date_min"] or (d["date_min"] or "0001") > h["date_max"]) for h in gammel)
                self._udelad(n, "findes_i_forvejen", "bogens dato er en anden end vores; ret den i Redaktion, hvis bogen har ret" if strid
                             else "bogens dato er mere præcis end vores; ret den i Redaktion" if d and self._smallere(d, gammel[0]) else None)
            elif len(direkte) != 1 or len(direkte[0]["partnere"]) != 2:
                self._udelad(n, "ingen_familie_med_begge", "ægteskabet står på en dublet; saml det i Redaktion først" if faelles and not direkte
                             else "vi har de to som par mere end én gang" if len(direkte) > 1 else "ægteskabet hos os har ikke netop to ægtefæller" if direkte else None)
            elif o["c"]["dato"] is None and o["sted_id"] is None:
                self._udelad(n, "ingen_dato_eller_sted")
            else:
                paa[direkte[0]["family_id"]].append((n, {"skrives": True, "note": None, "family_id": direkte[0]["family_id"], "partner": b, "a": a, "b": b}))
        for fam, flere in paa.items():
            (n, u), rest = flere[0], flere[1:]
            datoer = {_graenser(d) for m, _ in flere if (d := self.oplysning[m]["c"]["dato"])}
            if rest and (len(datoer) > 1 or len({self.oplysning[m]["liste"] for m, _ in flere}) < len(flere)):
                # Gift to gange med hinanden, eller den ene er en anden: vi har kun ét ægteskab at skrive på.
                self._spoerg("gentaget", {str(i): {m: x if m == valgt else _afvist() for m, x in flere} for i, (valgt, _) in enumerate(flere, 1)} | {NEJ: {m: _afvist() for m, _ in flere}},
                             family_id=fam, orden=[m for m, _ in flere])
                continue
            for m, _ in rest:
                self._udelad(m, "samme_som_andet_forslag")
            if max(self.antal_aegteskaber(u["a"]), self.antal_aegteskaber(u["b"])) > 1:
                self._spoerg("vielse", {JA: {n: u}, NEJ: {n: _afvist()}}, family_id=fam)
            else:
                self._skriv(n, **u)

    # ---- det, siden ændrer

    def efter(self, udfald: dict[str, dict]) -> dict[tuple[int, str], tuple[str | None, str | None]]:
        """{(person, felt): (det, siden viser nu, det, den viser, når `udfald` er skrevet)}, kun det, der ændrer sig.

        Reglerne er serverens (private.person_visnings_fakt og regen_person_floruit): titlen er en adelstitel eller den ældste, og årstallene vises kun,
        når hverken fødsel eller død er kendt.  Kilderne til årstallene er regnet af basen (`presens_visning.sql`); prøven ende til ende holder svaret
        her op mod det, siden viser bagefter."""
        ud = {}
        nyt: dict[int, dict] = defaultdict(lambda: {"titel": [], "aar": []})
        for n in sorted(udfald):
            u, o = udfald[n], self.oplysning[n]
            if not u["skrives"] or "familie_ny" in u:
                continue
            if o["f"]["praedikat"] == VIELSE:
                for p in self.familie[u["family_id"]]["partnere"]:
                    if p["taeller_med"] and p["id"] in self.person and o["c"]["dato"]:
                        nyt[p["id"]]["aar"] += [int(x[:4]) for x in (o["c"]["dato"]["date_min"], o["c"]["dato"]["date_max"]) if x]
            elif o["person"] is None:
                continue
            elif u["udfald"] == "nyt" and o["f"]["praedikat"] == "person.title":
                nyt[o["person"]]["titel"].append(o["f"]["value"])
            elif u["udfald"] == "nyt" and u["visning"]:
                nyt[o["person"]][o["f"]["praedikat"]] = o["f"]["value"]
        for pid, x in nyt.items():
            p = self.person[pid]
            titler = [t["tekst"] for t in sorted(self._titler(pid), key=lambda t: t["fact_id"])] + x["titel"]
            felter = {"Navn": (p["navn"], _fuldt(x["person.name"], p["slaegtsnavn"]) if "person.name" in x else p["navn"]), "Titel": (p["titel"], next((t for t in titler if _adel(t)), titler[0] if titler else None) if x["titel"] else p["titel"]),
                      "Født": (p["foedt"], x.get("person.birth", p["foedt"])), "Død": (p["doed"], x.get("person.death", p["doed"]))}
            aar = [*(p["floruit_aar"] or []), *x["aar"]]
            felter[FLORUIT] = p["floruit"], _floruit(felter["Født"][1], felter["Død"][1], [min(aar), max(aar)] if aar else None)
            ud |= {(pid, felt): v for felt, v in felter.items() if v[0] != v[1]}
        return ud

    def aendringer(self) -> list[dict]:
        """Hver ændring på siden: først dem, der sker, når arket godkendes, så dem, der følger af et svar på et kort."""
        fast = self.efter(self.udfald)
        # Et nej til, at det er samme person, tager også de ændringer med, der ellers sker af sig selv.
        uden = {}
        for k in self.kort.values():
            if k["slags"] == "person":
                ude = self.holdt_ude({k["liste"]})[1]
                uden[k["id"]] = self.efter({n: _afvist() if {self.oplysning[n]["liste"], self.oplysning[n]["c"].get("partner")} & ude else u for n, u in self.udfald.items()})
        ud = [{"person": p, "felt": felt, "foer": a, "efter": b, "kort": None, "nej": [i for i, x in uden.items() if x.get((p, felt)) != (a, b)]} for (p, felt), (a, b) in fast.items()]
        for k in self.kort.values():
            for svar, felter in k["valg"].items():
                ny = self.efter(self.udfald | felter)
                ud += [{"person": p, "felt": felt, "foer": a, "efter": b, "kort": (k["id"], svar)} for (p, felt), (a, b) in ny.items() if fast.get((p, felt)) != (a, b)]
                # Et ja kan også fjerne en ændring, arket ellers ville lave (et årstal, når fødslen bliver kendt).
                ud += [{"person": p, "felt": felt, "foer": a, "efter": a, "kort": (k["id"], svar)} for (p, felt), (a, _) in fast.items() if (p, felt) not in ny]
        return ud

    def samlet(self, svar: dict[str, str], kun: set[str] | None = None) -> tuple[dict[str, dict], tuple[set[int], set[str]], set[str]]:
        """Alle svar på én gang: (hver oplysnings udfald, dem, der er holdt ude, og de kort, der er faldet væk).  `kun`: regn kun de oplysninger."""
        ude = self.holdt_ude({k["liste"] for k in self.kort.values() if k["slags"] == "person" and svar.get(k["id"]) == NEJ})
        bort = {i for i, k in self.kort.items() if any(svar.get(x) == NEJ for x in k["bort"])}
        ud = dict(self.udfald)
        for i, k in self.kort.items():
            ud |= {n: _afvist() for n in k["noegler"]} if i in bort or not svar.get(i) else k["valg"][svar[i]]
        ud = {n: _afvist() if {self.oplysning[n]["liste"], self.oplysning[n]["c"].get("partner")} & ude[1] else u for n, u in ud.items() if kun is None or n in kun}
        return ud, ude, bort

    def vist_nu(self, person: int, felt: str) -> str | None:
        return self.person[person][{"Navn": "navn", "Titel": "titel", "Født": "foedt", "Død": "doed", FLORUIT: "floruit"}[felt]]

    def viser(self, efter: dict, person: int, felt: str) -> str | None:
        """Det, siden viser, når ændringerne i `efter` er sket."""
        return efter[person, felt][1] if (person, felt) in efter else self.vist_nu(person, felt)

    def _mulige(self) -> dict[tuple[str, str], dict[tuple[int, str], list]]:
        """{(kort, svar): {(person, felt): alt det, siden kan ende med at vise}}, når de andre spørgsmål om personen også bliver besvaret.  To vielser fra
        1965 og 1980 giver hver sit årstal, men sammen »1965–1980«."""
        def personer(n: str) -> set[int]:
            valgte = [self.udfald.get(n), *(v.get(n) for k in self.kort.values() for v in k["valg"].values())]
            return {self.oplysning[n]["person"], *(p["id"] for u in valgte if u and "family_id" in u for p in self.familie[u["family_id"]]["partnere"])} & set(self.person)
        def ord_(k: dict) -> bool:      # kun disse kan ændre det, siden viser øverst
            return k["slags"] in ("person", "titel", "vielse", "gentaget") or k["slags"] == "tekst" and any(u["skrives"] and u["visning"] for u in k["valg"][JA].values())
        ud: dict = defaultdict(lambda: defaultdict(list))
        af = {n: personer(n) for n in self.oplysning}
        for pid in self.person:
            mine = {n for n, ps in af.items() if pid in ps}
            paa = {x for n in mine for x in (self.oplysning[n]["liste"], self.oplysning[n]["c"].get("partner")) if x}
            kort = [k for k in self.kort.values() if ord_(k) and (self.holdt_ude({k["liste"]})[1] & paa if k["slags"] == "person" else set(k["noegler"]) & mine)]
            if all(k["slags"] == "person" for k in kort):
                continue
            set_: dict[tuple, dict] = {}      # {svarene: (det, siden så viser, og de kort, der er faldet væk)}
            for svar in islice(product(*([(k["id"], v) for v in k["valg"]] for k in kort)), MAKS_KOMBINATIONER):
                udfald, _, bort = self.samlet(dict(svar), mine)
                efter = self.efter(udfald)
                set_[svar] = ({(pid, felt): self.viser(efter, pid, felt) for felt in ("Navn", "Titel", "Født", "Død", FLORUIT)}, bort)
            for nr, k in enumerate(kort):
                if k["slags"] == "person":
                    continue
                # Kun de felter, hvor netop dette svar gør en forskel; et kort om titlen lover intet om årstallene.
                roert = {felt for svar, (vist, _) in set_.items() for v in k["valg"] for felt in vist
                         if (anden := set_.get((*svar[:nr], (k["id"], v), *svar[nr + 1:]))) is None or anden[0][felt] != vist[felt]}
                for svar, (vist, bort) in set_.items():
                    if svar[nr][1] != NEJ and k["id"] not in bort:
                        for felt in roert:
                            if vist[felt] not in ud[svar[nr]][felt]:
                                ud[svar[nr]][felt].append(vist[felt])
        return {k: dict(v) for k, v in ud.items()}

    # ---- arket til kernen

    def besvar(self, fil: dict) -> dict[str, dict]:
        krav(isinstance(fil, dict) and {"plan_sha256", "svar", "spoergsmaal"} <= set(fil) <= {"plan_sha256", "svar", "spoergsmaal", "hvem", "begrundelser"}
             and isinstance(fil["svar"], dict) and isinstance(fil["spoergsmaal"], dict), "SVAR_FORMAT")
        krav(fil["plan_sha256"] == self.sum, "SVAR_ANDEN_VERSION")
        krav(isinstance(fil.get("hvem"), str) and fil["hvem"].strip(), "SVAR_UDEN_HVEM")
        svar, grunde = fil["svar"], fil.get("begrundelser", {})
        kendte = {*self.kort, *(f"gruppe:{g}" for g in self.grupper)}
        if self.nye:
            kendte.update(self.nye.spoergsmaal)
        krav(isinstance(grunde, dict) and all(isinstance(x, str) for x in grunde.values()), "SVAR_FORMAT")
        krav(not (set(svar) | set(grunde) | set(fil["spoergsmaal"])) - kendte, "SVAR_RAMMER_IKKE")
        nu = Ord(self).spoergsmaal()
        andre = sorted(i for i in {*fil["spoergsmaal"], *(i for i, v in svar.items() if v)} if fil["spoergsmaal"].get(i) != nu[i])
        krav(not andre, f"SVAR_ANDET_SPOERGSMAAL:{','.join(andre)}")
        # Er personen en anden, er de øvrige spørgsmål om hende faldet væk.
        self.bortfaldet = {i for i, k in self.kort.items() if any(svar.get(x) == NEJ for x in k["bort"])}
        mangler = [i for i in sorted(kendte) if not svar.get(i) and i not in self.bortfaldet]
        krav(not mangler, f"KORT_UBESVARET:{','.join(mangler)}")
        valg = {i: k["valg"] for i,k in self.kort.items()}
        if self.nye:
            valg.update(self.nye.svarvalg)
        krav(all(isinstance(v, str) and v in valg.get(i, (JA, NEJ)) for i, v in svar.items() if v or i not in self.bortfaldet), "SVAR_UGYLDIGT")
        nej = [g for g in self.grupper if svar[f"gruppe:{g}"] != JA]
        krav(not nej, f"ARK_IKKE_GODKENDT:{','.join(nej)}")
        ud, self.ude, _ = self.samlet(svar)
        if self.nye:
            endelige = self.nye.besvar(svar, self.ude[1])
            for n, u in ud.items():
                o = self.oplysning[n]
                if o["liste"] in self.nye.kort and o["liste"] not in endelige:
                    ud[n] = _afvist()
                if "familie_ny" in u and not endelige.get(u["familie_ny"], {}).get("familie"):
                    ud[n] = _afvist()
        # Ender siden med at vise noget, det valgte svar ikke har vist på forhånd, er arket forkert.
        efter = self.efter(ud)
        andet = [i for i in self.kort if i not in self.bortfaldet and any(self.viser(efter, *felt) not in xs for felt, xs in self.mulige.get((i, svar[i]), {}).items())]
        krav(not andet, f"KORT_LOVEDE_ANDET:{','.join(andet)}")
        return ud

    def ark(self, svar: bytes, kontrol: dict | None = None) -> dict:
        fil = json_af(svar, "svarene")
        udfald, i = self.besvar(fil), self.forslag["import"]
        krav(self.visning["maal"]["fortolkninger"] == sorted(self.oplysning), "MAALET_PASSER_IKKE")
        krav(self.visning["tilstand"], "INGEN_KENDTE_PERSONER")
        ark = {"schema_version": tillaeg_pakke.ARK_VERSION, "import_id": i["id"], "import_key": i["import_key"], "maal": self.visning["maal"], "tilstand": self.visning["tilstand"],
               "afgoerelse_sha256": hashlib.sha256(svar).hexdigest(), "vielser_i_kilden": self.plan["vielser_i_kilden"] if VIELSE in i["praedikater"] else None,
               "personer": [{"persona_key": self.praefiks + n, "person_id": p} for p, n in sorted(self.hoved.items()) if p not in self.ude[0]], "dispositioner": [], "fakta": [], "vielser": []}
        if self.nye:
            self.nye.godkend(ark, kontrol)
        for n, u in sorted(udfald.items()):
            o = self.oplysning[n]
            if not u["skrives"]:
                ark["dispositioner"].append({"noegle": f"{n}#{o['f']['value_sha256']}", "praedikat": o["f"]["praedikat"], "grund": u["grund"]})
            elif o["f"]["praedikat"] == VIELSE:
                partner = o["c"]["partner"] if "familie_ny" in u else self.hoved[u["partner"]]
                if partner in self.id_af:
                    partner = self.hoved[self.id_af[partner]]
                ark["vielser"].append({"noegle": n, "family_id": u.get("family_id"), "sted_id": o["sted_id"], "dato": o["c"]["dato"],
                                       "bevis": {"art": "persona", "persona_id": bim.import_persona_id(i["source_id"], self.praefiks + partner)}})
            else:
                ark["fakta"].append({"noegle": n, "person_id": o["person"], "udfald": u["udfald"], "fact_id": u["fact_id"], "maa_aendre_visning": u["visning"], "dato": o["c"].get("dato")})
        return ark


# ---------------------------------------------------------------- arkets ord, både til siden og til listen uden browser

def _hvem(p: dict) -> str:
    aar = " ".join(x for x in (f"født {p['foedt']}" if p["foedt"] else "", f"død {p['doed']}" if p["doed"] else "") if x)
    return " · ".join(x for x in (" ".join(y for y in (p["titel"], p["navn"]) if y) or "uden navn", aar) if x)


def _citat(v: str | None) -> str:
    return f"»{v}«" if v else "ingenting"


class Ord:
    """Det, arket siger, som ren tekst.  Siden og listen bruger de samme ord, så et svar uden browser bygger på det samme."""

    def __init__(self, sag: Sag):
        self.s, self.alle_aendringer = sag, sag.aendringer()

    @staticmethod
    def vaerdi(o: dict) -> str:
        v = o["f"]["value"]
        return v if isinstance(v, str) else v["raw"]

    def hvem(self, liste: str) -> str:
        """»Bogen: X → Hos os: Y«, når bogen og vi ikke bruger netop samme navn."""
        bog, pid = self.s.bog[liste]["navn"] or "uden navn", self.s.id_af.get(liste)
        if pid is None:
            return f"Bogen: {bog} → Hos os: ikke koblet til nogen"
        p = self.s.person[pid]
        return _hvem(p) if _fold(bog) == _fold(p["navn"]) else f"Bogen: {bog} → Hos os: {_hvem(p)}"

    def aegteskab(self, f: dict, person: int) -> str:
        gruppe = set(self.s.person[person]["gruppe"])
        andre = [p for p in f["partnere"] if p["id"] not in gruppe]
        gennem = [p for p in f["partnere"] if p["id"] in gruppe and p["id"] != person]
        viet = [" ".join(x for x in (h["date_raw"] or h["tekst"] or "uden dato", f"i {h['sted']}" if h["sted"] else "") if x) for h in f["haendelser"] if h["faktatype"] == "vielse"]
        skilt = [h["date_raw"] or h["tekst"] or "uden dato" for h in f["haendelser"] if h["faktatype"] == "skilsmisse"]
        boern = ", ".join(p["navn"] or "uden navn" for p in f["boern"])
        return (f"Gift med {', '.join(_hvem(p) for p in andre) or 'en, vi ikke har navnet på'}. Vielse: {'; '.join(viet) or 'ingen dato hos os'}."
                + (f" Skilt: {'; '.join(skilt)}." if skilt else "") + (f" Børn: {boern}." if boern else "") + (" Ægteskabet står på en dublet af personen." if gennem else ""))

    def part(self, liste: str, family_id: int | None) -> dict:
        person = self.s.id_af[liste]
        p, n = self.s.person[person], self.s.antal_aegteskaber(person)
        return {"hvem": self.hvem(liste), "advarsel": f"Gift {n} gange i databasen" if n > 1 else None, "foraeldre": self.foraeldre(liste),
                "aegteskaber": [(f == family_id, self.aegteskab(self.s.familie[f], person)) for f in p["aegteskaber"]]}

    def foraeldre(self, liste: str) -> str:
        """Bogens forældre ved siden af vores, også når en af siderne ikke kender dem."""
        bogens = [f"{self.s.bog[n]['navn'] or 'uden navn'} ({f'koblet til vores {_hvem(self.s.person[self.s.id_af[n]])}' if n in self.s.id_af else 'ikke koblet til nogen hos os'})"
                  for n in self.s.plan["foraeldre"].get(liste, [])]
        return (f"Forældre i bogen: {' og '.join(bogens) or ('kun dem, der måtte stå i bogens post' if '/' in liste else 'nævnes ikke')}. "
                f"Forældre hos os: {' og '.join(_hvem(x) for x in self.s.person[self.s.id_af[liste]]['foraeldre']) or 'kendes ikke'}.")

    def bogens_vielse(self, liste: str) -> tuple[str, str | None]:
        """(bogens ord om vielsen, dens dato), fra den post, ægtefællen står i."""
        f = next(f for p in self.s.plan["poster"] if p["record_key"] == liste.split("/")[0] for f in p["forslag"] if f["praedikat"] == VIELSE and f["partner"] == liste)
        raa, d = f["value"]["raw"], f["dato"]
        return raa, raa[d["char_from"]:d["char_to"]] if d else None

    def sider(self, liste: str) -> dict[str, tuple[str | None, str | None]]:
        """{fødsel, vielse: (bogens, vores)} om en ægtefælle; None, når siden ikke har noget."""
        s = self.s
        def ord_(xs: list[dict]) -> str | None:
            return "; ".join(x["date_raw"] or x["date_min"] or x["date_max"] for x in xs if x["date_raw"] or x["date_min"] or x["date_max"]) or None
        return {"fødsel": ((s.bog[liste]["foedt"] or {}).get("trykt") or None, ord_([x for x in s.person[s.id_af[liste]]["fakta"] if x["faktatype"] == "fødsel"])),
                "vielse": (self.bogens_vielse(liste)[1], ord_(s.vores_vielser(liste)))}

    def kun_navnet(self, liste: str) -> str:
        """Hvorfor fødsel og vielse ikke bekræfter ægtefællen: hvad der mangler på hver side, og kun »ikke den samme«, når begge har noget."""
        s, sider, navne = self.s, self.sider(liste), {"fødsel": "ingen fødsel", "vielse": "ingen vielsesdato"}
        ud = [f"{hvem} har {' og '.join(mangler)}" for i, hvem in ((1, "vi"), (0, "bogen")) if (mangler := [navne[x] for x, y in sider.items() if y[i] is None])]
        for x, (bogens, vores) in sider.items():
            if bogens and vores:
                par = [(a, b) for a in ([s.bog[liste]["foedt"]] if x == "fødsel" else s.bog[liste]["viet"])
                       for b in ([y for y in s.person[s.id_af[liste]]["fakta"] if y["faktatype"] == "fødsel"] if x == "fødsel" else s.vores_vielser(liste))]
                ud.append(f"{'fødslen' if x == 'fødsel' else 'vielsen'} er {'ikke nok til at bekræfte det' if any(_moedes(a, b) for a, b in par) else 'ikke den samme'}: bogen skriver {_citat(bogens)}, og vi har {_citat(vores)}")
        return "; ".join(ud)

    def ikke_koblet(self) -> list[list[str]]:
        """Listens poster, der ikke er koblet til nogen hos os: [nummer, bogens navn, fødsel, side, hvorfor]."""
        s = self.s
        def hvorfor(n: str) -> str:
            if n in s.taget_ud:
                return "taget ud i hånden i personer.json"
            if "/" not in n:
                return "genfundet i stamtavlen, men basen kender ikke posten som netop én person" if n in s.tvetydig else "ikke genfundet i stamtavlen; det kan være en anden stavemåde"
            return s._ikke_genkendt(n) or f"den, posten handler om ({s.bog[n.split('/')[0]]['navn'] or 'uden navn'}), er ikke koblet"
        return [["#" + n.split("#")[-1], s.bog[n]["navn"] or "uden navn", (s.bog[n]["foedt"] or {}).get("trykt") or "", f"s. {next(p['side'] for p in s.plan['poster'] if p['record_key'] == n)}", hvorfor(n)]
                for n in s.ikke_koblet]

    def sted(self, o: dict) -> str:
        if not o.get("sted") or o["sted"] == "sst.":
            return ""
        return f"Stedet »{o['sted']}« kommer med." if o["sted_id"] is not None else f"Stedet »{o['sted']}« skrives ikke, for vi har det ikke som netop ét sted."

    def spoergsmaal(self) -> dict[str, str]:
        """Teksten ved hvert id, som den følger med svarene."""
        ud = {k["id"]: self.kort(k)["spoergsmaal"] for k in self.kort_i_orden()} | {f"gruppe:{g}": f"{GRUPPER[g][0]} ({len(ns)})" for g, ns in self.s.grupper.items()}
        return ud | self.s.nye.spoergsmaal if self.s.nye else ud

    def vores_datoer(self, person: int, faktatype: str) -> str:
        return "; ".join((x["date_raw"] or f"{_citat(x['tekst'])} uden dato") + ("" if x["person_id"] == person else " (på en dublet)")
                         for x in self.s.person[person]["fakta"] if x["faktatype"] == faktatype) or "ingen"

    def virkning(self, k: dict) -> list[str]:
        """Hvad siden ændrer ved hvert svar: »før → efter«."""
        ud = []
        for svar in k["valg"]:
            mine = [a for a in self.alle_aendringer if a["kort"] == (k["id"], svar)]
            ud += [f"Svarer du »{svar}«: {a['felt']} for {self.s.person[a['person']]['navn'] or 'personen'}: " + (f"{_citat(a['foer'])} → {_citat(a['efter'])}." if a["foer"] != a["efter"]
                   else f"siden bliver ved med at vise {_citat(a['foer'])}.") for a in mine]
            vist = {(a["person"], a["felt"]): a["efter"] for a in [*(a for a in self.alle_aendringer if not a["kort"]), *mine]}
            for (pid, felt), alle in self.s.mulige.get((k["id"], svar), {}).items():
                if (andre := [x for x in alle if x != vist.get((pid, felt), self.s.vist_nu(pid, felt))]):
                    ud.append(f"Sammen med svarene på de andre spørgsmål om {self.s.person[pid]['navn'] or 'personen'} kan det også blive {' eller '.join(map(_citat, andre))} ({felt}).")
        return ud if ud or k["slags"] == "person" else ["Siden viser det samme øverst som før, uanset svaret."]

    def kort(self, k: dict) -> dict:
        """{spoergsmaal, advarsler, bogen: [(tekst, side)], parter, tekst: [...], valg: {svar: ord}}"""
        s = self.s
        ud = {"advarsler": [], "parter": [], "tekst": [], "stykker": [s.oplysning[n] for n in k.get("orden", k["noegler"])]}
        if k["slags"] == "person":
            pid, bog = s.id_af[k["liste"]], s.bog[k["liste"]]
            p = s.person[pid]
            foedt, doed, antal = _citat((bog["foedt"] or {}).get("trykt")), s.doed_foer(k["liste"]), s.antal_vielser(k["liste"])
            hvorfor = {"navn": f"Navnene passer ikke: bogen skriver »{bog['navn'] or 'intet navn'}«, og vi har »{p['navn'] or 'intet navn'}«.",
                       "foedsel": f"Fødslen strider: bogen skriver {foedt}, og vi har »{self.vores_datoer(pid, 'fødsel')}«.",
                       "doed": f"Hos os er personen død {doed[0]}, men bogen har {doed[1]}." if doed else "",
                       "ubekraeftet": f"Fødslen er ikke bekræftet: bogen skriver {foedt}, og vi har: {self.vores_datoer(pid, 'fødsel')}. Det kan være en far, en søn eller en bror med samme navn.",
                       "foraeldre": f"Forældrene passer ikke: {self.foraeldre(k['liste'])} Det kan være en fætter eller en anden med samme navn.",
                       "aegteskaber": f"Bogen nævner {antal[0]} ægteskab{'er' if antal[0] != 1 else ''}, og vi har {antal[1]}. Det kan være en anden ægtefælle.",
                       "kun_navn": f"Kun navnet peger på denne ægtefælle: {self.kun_navnet(k['liste'])}." if "kun_navn" in k["grunde"] else ""}
            if "/" in k["liste"]:
                raa, dato = self.bogens_vielse(k["liste"])
                ud["tekst"] = [f"Ægtefællen står i posten om {self.hvem(k['liste'].split('/')[0])}. Bogen om vielsen: »{raa}«; " + (f"vielsesdatoen er »{dato}«." if dato else "bogen har ingen vielsesdato, der kan læses.")]
            return ud | {"spoergsmaal": f"Er det samme person? {self.hvem(k['liste'])}", "advarsler": [hvorfor[g] for g in k["grunde"]], "parter": [self.part(k["liste"], None)],
                         "tekst": [*ud["tekst"], "Siger du nej, bliver intet fra listen skrevet om personen, og de andre spørgsmål om personen falder væk. Det gælder også dem, der kun er genkendt gennem personen."],
                         "valg": {JA: "Ja, det er samme person", NEJ: "Nej, det er en anden"}}
        o = ud["stykker"][0]
        vaerdi, pid = self.vaerdi(o), o["person"]
        hvem = self.hvem(o["liste"])
        if k["slags"] in ("titel", "tekst"):
            ud["advarsler"] = [f"Er »{vaerdi}« en læsefejl? {g[0].upper()}{g[1:]}." for g in k["tvivl"]]
            har = sorted({x["tekst"] for x in s.person[pid]["fakta"] if x["faktatype"] == s.visning["faktatyper"][o["f"]["praedikat"]] and x["tekst"]})
            ud["tekst"] = ["Vi har i forvejen: " + (", ".join(f"»{x}«" for x in har) or "ingen") + "."]
            if o["f"]["praedikat"] == "person.name":
                return ud | {"spoergsmaal": f"Er »{vaerdi}« et rigtigt navn? {hvem}", "valg": {JA: f"Ja, skriv »{vaerdi}«", NEJ: "Nej, skriv det ikke"}}
            if k["slags"] == "titel":
                flere = sum(x["slags"] == "titel" and s.oplysning[x["noegler"][0]]["person"] == pid for x in s.kort.values()) > 1
                ud["tekst"] += [f"Siger du ja, kan »{vaerdi}« blive den titel, læserne ser øverst. De titler, vi har, bliver stående under."
                                + (" Bogen giver flere titler; siger du ja til flere, viser siden kun én af dem øverst." if flere else "")]
                return ud | {"spoergsmaal": f"Skal »{vaerdi}« stå som titel? {hvem}", "valg": {JA: f"Ja, skriv »{vaerdi}«", NEJ: "Nej, skriv ikke titlen"}}
            hvad = _ORD[o["f"]["praedikat"]].lower()
            return ud | {"spoergsmaal": f"Er »{vaerdi}« en rigtig {hvad}? {hvem}", "valg": {JA: f"Ja, skriv »{vaerdi}«", NEJ: "Nej, skriv den ikke"}}
        if k["slags"] == "dato":
            hvad, felt = _EN[o["f"]["praedikat"]], "foedt" if o["f"]["praedikat"] == "person.birth" else "doed"
            vist = s.person[pid][felt]
            ud["tekst"] = [f"Vi har: {self.vores_datoer(pid, s.visning['faktatyper'][o['f']['praedikat']])}. Siden viser nu: {vist or 'ingen dato'}.",
                           "Siger du ja, gemmes bogens dato ved siden af vores. " + (f"Siden viser stadig »{vist}«; en redaktør kan vælge om bagefter." if vist
                           else "Siden viser stadig ingen dato, til en redaktør vælger bogens dato i Redaktion.")]
            return ud | {"spoergsmaal": f"Bogen har {'en anden' if k['strider'] else 'en'} dato for {hvad}: »{vaerdi}«. Skal den gemmes? {hvem}",
                         "valg": {JA: "Ja, gem bogens dato ved siden af", NEJ: "Nej, skriv den ikke"}}
        par = o["liste"], o["c"]["partner"]
        ud["parter"], begge = [self.part(x, k["family_id"]) for x in par], " / gift med: ".join(map(self.hvem, par))
        ud["tekst"] = [x for q in ud["stykker"] if (x := self.sted(q))]
        if k["slags"] == "gentaget":
            ud["advarsler"] = ["Bogen nævner flere vielser mellem de to, men vi har dem kun som ét ægteskab. Kun én vielse kan skrives på det."]
            return ud | {"spoergsmaal": f"Hvilken vielse hører til ægteskabet mellem de to? {begge}",
                         "valg": {str(i): f"Skriv »{self.vaerdi(q)}«, og lad de andre blive i bogens tekst" for i, q in enumerate(ud["stykker"], 1)} | {NEJ: "Skriv ingen af dem"}}
        ud["advarsler"] = ["Mindst en af de to har flere ægteskaber. Databasen kan ikke opdage, hvis vielsen kommer på det forkerte."]
        d = o["c"]["dato"]
        ud["tekst"].insert(0, "Siger du ja: " + (f"Datoen »{vaerdi[d['char_from']:d['char_to']]}«" if d else "Stedet") + " kommer på det ægteskab, der er mærket »Dette ægteskab«.")
        return ud | {"spoergsmaal": f"Hører vielsen »{vaerdi}« til netop dette ægteskab? {begge}", "valg": {JA: "Ja, det er dette ægteskab", NEJ: "Nej, skriv ikke vielsen"}}

    def note(self, n: str, u: dict) -> str:
        o = self.s.oplysning[n]
        note = [u["note"] or "", "" if u["skrives"] else _GRUND[u["grund"]]]
        if o["f"]["praedikat"] == VIELSE and u["skrives"] and "familie_ny" not in u:
            note = [f"vielsen kommer på ægteskabet med {self.s.person[u['partner']]['navn'] or 'ægtefællen'}", self.sted(o).rstrip(".").replace("Stedet", "stedet", 1)]
        steder = [f["value"]["raw"] for f in o["post"]["forslag"] if f["praedikat"] == STED and f.get("om") == o["f"]["praedikat"]]
        if steder:
            note.append("stedet " + ", ".join(f"»{x}«" for x in steder) + " skrives ikke; det bliver i bogens tekst")
        return "; ".join(x for x in note if x)

    def i_forvejen(self, o: dict) -> str:
        """Det, vi har af samme slags.  Et embede kan stå som en forbindelse til et sted eller en institution i stedet for som stilling."""
        if o["person"] is None or o["f"]["praedikat"] == VIELSE:
            return ""
        p = self.s.person[o["person"]]
        ud = [x["tekst"] or x["date_raw"] or "uden værdi" for x in p["fakta"] if x["faktatype"] == self.s.visning["faktatyper"][o["f"]["praedikat"]]]
        if o["f"]["praedikat"] in ("person.occupation", "person.title") and p["embeder"]:
            ud.append("vi har den måske i forvejen som embede: " + ", ".join(" ".join(x for x in (e["rolle"], e["organisation"], f"({e['periode']})" if e["periode"] else "") if x) for e in p["embeder"]))
        return "; ".join(dict.fromkeys(ud))

    def raekke(self, n: str, u: dict | None = None) -> list[str]:
        o, u = self.s.oplysning[n], u or self.s.udfald[n]
        return [self.hvem(o["liste"]), _ORD[o["f"]["praedikat"]], self.vaerdi(o), self.i_forvejen(o), self.note(n, u), f"s. {o['post']['side']}"]

    def aendring(self, a: dict) -> list[str]:
        betinget = f"kun hvis du svarer »{a['kort'][1]}« på: {self.kort(self.s.kort[a['kort'][0]])['spoergsmaal']}" if a["kort"] else "; ".join(
            ["når arket godkendes", *(f"ikke hvis du svarer »nej« på: {self.kort(self.s.kort[i])['spoergsmaal']}" for i in a["nej"])])
        return [self.hvem(self.s.hoved[a["person"]]), a["felt"], a["foer"] or "ingenting", a["efter"] or "ingenting", betinget]

    def liste(self, fil: dict | None = None) -> str:
        """Alle spørgsmål og alt, arket ellers siger, som tekst.  Med svarene i `fil`: hvad der blev spurgt, svaret og begrundelsen, og det, der så bliver
        skrevet og ændret; intet er betinget længere."""
        s = self.s
        ud = s.besvar(fil) if fil else s.udfald
        spurgt = {n for k in s.kort.values() for n in k["noegler"]}
        grupper = {g: ns for g in GRUPPER if (ns := [n for n in sorted(ud, key=s._plads) if s._gruppe(ud[n]) == g]) or g in s.grupper}
        def raekke(n: str) -> list[str]:
            r = self.raekke(n, ud[n])
            return [*r[:4], "; ".join(x for x in (r[4], "efter dit svar" if n in spurgt and ud[n]["skrives"] else "") if x), r[5]]
        r = ["Præsenslisten og det, vi har", f"Arkets sum: {s.sum}", *([f"Svaret af: {fil['hvem']}"] if fil else []), "", "Rummer oplysninger om nulevende. Må ikke lægges i git eller deles.", ""]
        grunde = (fil or {}).get("begrundelser", {})
        def svaret(i: str, valg: dict) -> list[str]:
            if not fil:
                return [f"   Svar på {i}:", *(f"     {v} = {t}" for v, t in valg.items())]
            if i in getattr(s, "bortfaldet", ()):
                return ["   Svar: faldt væk, fordi personen er en anden"]
            return [f"   Svar: {valg[fil['svar'][i]]}", f"   Begrundelse: {grunde.get(i, '').strip() or 'ingen skrevet'}"]
        def tabel(raekker: list[list[str]]) -> list[str]:
            return ["   - " + " | ".join(x or "-" for x in raekke) for raekke in raekker] or ["   ingen"]
        fast = [{"person": p, "felt": felt, "foer": a, "efter": b, "kort": None, "nej": []} for (p, felt), (a, b) in s.efter(ud).items()] if fil else [a for a in self.alle_aendringer if not a["kort"]]
        r += [f"DET, SIDEN ÆNDRER, NÅR ARKET GODKENDES ({len(fast)})", *tabel([self.aendring(a) for a in fast]), "",
              f"IKKE KOBLET ({len(s.ikke_koblet)} af {len(s.orden)})", "   " + s.ikke_koblet_tekst, *tabel(self.ikke_koblet()), "",
              f"SPØRGSMÅL ({len(s.kort) + (len(s.nye.spoergsmaal) if s.nye else 0)})", ""]
        if s.nye:
            r += s.nye.linjer(besvaret=bool(fil))
            for i, sp in s.nye.spoergsmaal.items():
                r += [sp, *svaret(i, {v: v for v in s.nye.svarvalg[i]})]
        samlet = self.kun_navn_kort()
        if samlet:
            r += [f"KUN NAVNET PEGER PÅ ÆGTEFÆLLEN ({len(samlet)})", "   Er det samme person? Hver linje er sit eget spørgsmål og har sit eget svar nedenfor.",
                  "   - " + " | ".join(("Nr.", "Bogens ægtefælle", "født i bogen", "gift i bogen med", "vielse i bogen", "Hos os", "født hos os", "vielse hos os", "forældre", "bemærk"))]
            for nr, k in enumerate(samlet, 1):
                n, sider, part = k["liste"], self.sider(k["liste"]), self.part(k["liste"], None)
                r += tabel([[str(nr), s.bog[n]["navn"] or "uden navn", sider["fødsel"][0] or "ingen fødsel", self.hvem(n.split("/")[0]), sider["vielse"][0] or "ingen vielsesdato",
                             s.person[s.id_af[n]]["navn"] or "uden navn", sider["fødsel"][1] or "ingen fødsel", sider["vielse"][1] or "ingen vielsesdato", part["foraeldre"], part["advarsel"] or ""]])
            r += [f"   Bogen, side {side}: {tekst}" for tekst, side in dict.fromkeys(x for k in samlet for x in self.bogens_tekst(k))]
            for nr, k in enumerate(samlet, 1):
                r += [f"   {nr}. {self.kort(k)['spoergsmaal']}", *(f"     {t}" for _, t in self.part(k["liste"], None)["aegteskaber"]), *([] if fil else [f"   {x}" for x in self.virkning(k)]),
                      *([f"   Falder væk ved et nej på: {', '.join(k['bort'])}"] if k["bort"] and not fil else []), *svaret(k["id"], self.kort(k)["valg"])]
            r += ["   " + self.kort(samlet[0])["tekst"][-1], ""]
        for nr, k in enumerate((k for k in self.kort_i_orden() if k not in samlet), len(samlet) + 1):
            x = self.kort(k)
            r += [f"{nr}. {x['spoergsmaal']}", *(f"   OBS: {t}" for t in x["advarsler"])]
            r += [f"   Bogen, side {side}: {tekst}" for tekst, side in self.bogens_tekst(k)]
            for p in x["parter"]:
                r += [f"   Hos os: {p['hvem']}. {p['foraeldre']}{' ' + p['advarsel'] + '.' if p['advarsel'] else ''}", *(f"     {'Dette ægteskab: ' if dette else ''}{t}" for dette, t in p["aegteskaber"])]
            r += [f"   {t}" for t in [*x["tekst"], *([] if fil else self.virkning(k))]] + ([f"   Falder væk ved et nej på: {', '.join(k['bort'])}"] if k["bort"] and not fil else []) + svaret(k["id"], x["valg"]) + [""]
        for g, noegler in grupper.items():
            r += [f"{GRUPPER[g][0].upper()} ({len(noegler)})", f"   {GRUPPER[g][1]}", *tabel([raekke(n) for n in noegler]), *(svaret(f"gruppe:{g}", _GRUPPEVALG) if g in s.grupper else []), ""]
        if not fil:
            r += [f"PERSONERNE OG BOGENS TEKST ({len(s.plan['poster'])})", ""]
            for p in s.plan["poster"]:
                r += [f"   {self.hvem(p['record_key'])}", f"   Siden viser nu: {'; '.join(self.vores_fakta(p['record_key'])) or 'intet'}", f"   Bogen, side {p['side']}: {p['tekst']}",
                      *([f"   {self.foraeldre(p['record_key'])}"] if p["record_key"] in s.id_af else []),
                      *([f"   Bliver kun i bogens tekst: {x}"] if (x := self.kun_i_teksten(p["record_key"])) else []), ""]
        return "\n".join(r) + "\n"

    def vores_fakta(self, liste: str) -> list[str]:
        pid = self.s.id_af.get(liste)
        return [] if pid is None else [f"{x['faktatype'].capitalize()}: {x['tekst'] or x['date_raw'] or 'uden værdi'}" for x in self.s.person[pid]["fakta"]]

    def kun_i_teksten(self, liste: str) -> str:
        return "; ".join(f"{t['type']} »{t['trykt']}«" for t in self.s.plan["ikke_foreslaaet"] if t["noegle"] == liste)

    def kort_i_orden(self) -> list[dict]:
        """Efter post.  Spørgsmålet, om det er den rigtige person, står før alle kort, der rører personen; derfor tæller den sidste af kortets personer."""
        return sorted(self.s.kort.values(), key=lambda k: (max(self.s.orden.index(x) for x in self.s.beroert(k)), k["slags"] != "person", k["id"]))

    def kun_navn_kort(self) -> list[dict]:
        """De kort, hvor det eneste spørgsmål er, at kun navnet passer.  Er der mange, er de lettere at svare på ved siden af hinanden."""
        ens = [k for k in self.kort_i_orden() if k.get("grunde") == ["kun_navn"]]
        return ens if len(ens) >= MANGE_KUN_NAVN else []

    def bogens_tekst(self, k: dict) -> list[tuple[str, int]]:
        # En ægtefælle vises i hele den post, hun står i: stykket om hende alene siger ikke, hvem hun er gift med eller hvornår.
        poster = [next(p for p in self.s.plan["poster"] if p["record_key"] == k["liste"].split("/")[0])] if k["slags"] == "person" else [self.s.oplysning[n]["post"] for n in k["noegler"]]
        return list(dict.fromkeys((p["tekst"], p["side"]) for p in poster))


# ---------------------------------------------------------------- siden

class _Html:
    def __init__(self, sag: Sag):
        self.s, self.o = sag, Ord(sag)
        self.sp = self.o.spoergsmaal()

    def bog(self, o: dict) -> str:
        """Bogens ord med sidetal: hele den post, oplysningen står i, med stykket fremhævet."""
        p, c = o["post"], o["c"]
        a, b = p["klausuler"][c["klausuler"][0] - 1][0], p["klausuler"][c["klausuler"][-1] - 1][1]
        t = p["tekst"]
        return f"<blockquote>{escape(t[:a])}<mark>{escape(t[a:b])}</mark>{escape(t[b:])}<br><small>Bogen, side {p['side']}</small></blockquote>"

    @staticmethod
    def part(p: dict) -> str:
        return (f"<div><h4>{escape(p['hvem'])}</h4>" + (f'<p class="advarsel">{escape(p["advarsel"])}</p>' if p["advarsel"] else "") + f"<p>{escape(p['foraeldre'])}</p><ul>"
                + "".join(f"<li>{'<strong>Dette ægteskab:</strong>' if dette else 'Ægteskab:'} {escape(t)}</li>" for dette, t in p["aegteskaber"]) + "</ul></div>")

    @staticmethod
    def valg(i: str, valg: dict[str, str]) -> str:
        navn = escape(i)
        return ("<fieldset>" + "".join(f'<label><input type="radio" name="{navn}" value="{escape(v)}"> {escape(t)}</label>' for v, t in valg.items())
                + f'</fieldset><label class="grund">Begrundelse, hvis der er noget at sige <textarea rows="1" data-grund="{navn}"></textarea></label>')

    def kort(self, k: dict) -> str:
        x = self.o.kort(k)
        krop = f"<h3>{escape(x['spoergsmaal'])}</h3>" + "".join(f'<p class="advarsel">{escape(t)}</p>' for t in x["advarsler"])
        krop += "".join(self.bog(o) for o in x["stykker"]) or "".join(f"<blockquote>{escape(t)}<br><small>Bogen, side {side}</small></blockquote>" for t, side in self.o.bogens_tekst(k))
        krop += '<div class="par">' + "".join(self.part(p) for p in x["parter"]) + "</div>" if x["parter"] else ""
        krop += "".join(f"<p>{escape(t)}</p>" for t in [*x["tekst"], *self.o.virkning(k)])
        return f'<section class="kort" data-kort="{escape(k["id"])}" data-bort="{escape(" ".join(k["bort"]))}" data-sp="{escape(x["spoergsmaal"])}">{krop}{self.valg(k["id"], x["valg"])}</section>'

    @staticmethod
    def tabel(hoveder: list[str], raekker: list[tuple[list[str], str]]) -> str:
        """`raekker`: (felterne, klassen på det første felt)."""
        return ('<div class="bred"><table><thead><tr>' + "".join(f"<th>{escape(h)}</th>" for h in hoveder) + "</tr></thead><tbody>"
                + "".join("<tr>" + "".join(f'<td data-hoved="{escape(h)}"{klasse if i == 0 else ""}>{escape(x)}</td>' for i, (h, x) in enumerate(zip(hoveder, r))) + "</tr>" for r, klasse in raekker) + "</tbody></table></div>")

    def gruppe(self, g: str, noegler: list[str]) -> str:
        navn, forklaring, aaben = GRUPPER[g]
        rk = [(self.o.raekke(n), ' class="afviger"' if self.s.navn_afviger(self.s.oplysning[n]["liste"]) else "") for n in noegler]
        t = self.tabel(["Person", "Hvad", "Bogens ord", "Det, vi har", "Hvad der sker", "Side"], rk)
        t = t if aaben else f"<details><summary>Vis alle {len(noegler)}</summary>{t}</details>"
        return f'<h2>{escape(navn)} ({len(noegler)})</h2><p>{escape(forklaring)}</p>{t}<section class="kort" data-kort="gruppe:{g}" data-bort="" data-sp="{escape(self.sp[f"gruppe:{g}"])}">{self.valg(f"gruppe:{g}", _GRUPPEVALG)}</section>'

    def person(self, post: dict) -> str:
        """Det, siden viser nu, ved siden af bogens ord."""
        s, liste = self.s, post["record_key"]
        pid = s.id_af.get(liste)
        if pid is None:
            nu = "<p>Ikke koblet til nogen, vi har. Intet skrives om personen.</p>"
            if s.nye and liste in s.nye.kort:
                nu = "<p>Foreslået som ny. Se spørgsmålet om oprettelse.</p>"
        else:
            p = s.person[pid]
            fakta = "".join(f"<li>{escape(x)}</li>" for x in self.o.vores_fakta(liste))
            nu = f"<p><strong>{escape(_hvem(p))}</strong></p><ul>{fakta}</ul><p>{escape(self.o.foraeldre(liste))}</p><p>Gæster kan {'' if p['gaest_ser'] else 'ikke '}se personen.</p>"
        par = "".join(f'<h4>Vielsen kommer på dette ægteskab</h4><div class="par">{self.part(self.o.part(liste, u["family_id"]))}{self.part(self.o.part(s.oplysning[n]["c"]["partner"], u["family_id"]))}</div>'
                      for n, u in s.udfald.items() if "a" in u and s.oplysning[n]["liste"] == liste)
        note = f"<p><small>Bliver kun i bogens tekst: {escape(tavse)}</small></p>" if (tavse := self.o.kun_i_teksten(liste)) else ""
        afviger = ' class="afviger"' if s.navn_afviger(liste) else ""
        return (f'<details><summary{afviger}>{escape(self.o.hvem(liste))}</summary><div class="par"><div><h4>Siden viser nu</h4>{nu}</div><div><h4>Bogen</h4><blockquote>{escape(post["tekst"])}<br>'
                f"<small>Bogen, side {post['side']}</small></blockquote></div></div>{par}{note}</details>")

    def side(self) -> str:
        s, aendr = self.s, self.o.alle_aendringer
        antal = len(s.kort) + (len(s.nye.spoergsmaal) if s.nye else 0)
        krop = [f"<h1>Præsenslisten og det, vi har</h1><p>{antal} spørgsmål. {sum(u['skrives'] for u in s.udfald.values())} oplysninger skrives uden spørgsmål, og "
                f"{sum(not u['skrives'] for u in s.udfald.values())} skrives ikke. Et navn med gul streg er et, bogen skriver anderledes end vi.</p>"]
        krop.append(f"<h2>Det, siden ændrer ({len(aendr)})</h2>" + (self.tabel(["Person", "Felt", "Før", "Efter", "Hvornår"], [(self.o.aendring(a), "") for a in aendr]) if aendr
                    else "<p>Siden viser det samme øverst på hver person som før.</p>"))
        krop.append(f"<h2>Ikke koblet ({len(s.ikke_koblet)} af {len(s.orden)})</h2><p>{s.ikke_koblet_tekst}</p>"
                    + (self.tabel(["Nr.", "Bogens navn", "Født", "Side", "Hvorfor"], [(r, "") for r in self.o.ikke_koblet()]) if s.ikke_koblet else ""))
        if s.nye:
            krop[0] = f"<h1>Præsenslisten og det, vi har</h1><p>{antal} spørgsmål. Godkend kun de bånd, der står i listen.</p>"
            for t in s.nye.linjer():
                tag = "h2" if t in ("Nye personer", "Kandidater", "Dødsfald til redaktøren", "Familier og kilder") else "p"
                krop.append(f"<{tag}>{escape(t)}</{tag}>")
            for i, sp in s.nye.spoergsmaal.items():
                valg = {v: v for v in s.nye.svarvalg[i]}
                krop.append(f'<section class="kort" data-kort="{escape(i)}" data-bort="" data-sp="{escape(sp)}"><h3>{escape(sp)}</h3>{self.valg(i, valg)}</section>')
        if s.kort:
            krop += [f"<h2>Spørgsmål ({len(s.kort)})</h2>", *(self.kort(k) for k in self.o.kort_i_orden())]
        krop += [self.gruppe(g, ns) for g, ns in s.grupper.items()]
        krop += [f"<h2>Personerne og bogens tekst ({len(s.plan['poster'])})</h2>", *(self.person(p) for p in s.plan["poster"])]
        # Kroppen til sidst, så bogens ord aldrig selv bliver udfyldt.
        side = _SIDE
        if s.nye:
            side = side.replace("try{svar=JSON.parse(localStorage.getItem(gemt))||{}}catch(e){}", "").replace("try{localStorage.setItem(gemt,JSON.stringify(svar))}catch(e){}", "")
            # Browseren kan ikke sikre en privat fil i den valgte mappe. Vis
            # svarene i siden, så de kan gemmes i den private svarskabelon.
            side = side.replace("Hent svarene", "Vis svarene").replace(
                'const l=document.createElement("a");l.href=URL.createObjectURL(new Blob([JSON.stringify(v,null,1)],{type:"application/json"}));l.download="kernesvar.json";l.click()',
                'const t=document.createElement("textarea");t.rows=14;t.readOnly=true;t.value=JSON.stringify(v,null,1);'
                'const p=document.createElement("p");p.textContent="Gem svarene i den private svarfil i arkets mappe.";'
                'const d=document.createElement("dialog");const luk=document.createElement("button");luk.textContent="Luk";'
                'luk.onclick=()=>d.close();d.onclose=()=>d.remove();d.append(p,t,luk);document.body.append(d);d.showModal();t.select()')
        return side.replace("%SUM%", s.sum).replace("%KROP%", "".join(krop))


_SIDE = """<!DOCTYPE html><html lang="da"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
<title>Tillæg fra præsensliste</title><style>
html{scroll-padding-bottom:13rem}body{font:16px/1.5 system-ui,sans-serif;max-width:70rem;margin:auto;padding:1rem 1rem 13rem;color:#222;background:#fbfaf7;overflow-wrap:anywhere}
table{border-collapse:collapse;width:100%;margin:.5rem 0}td,th{text-align:left;vertical-align:top;border-bottom:1px solid #ddd;padding:.35rem .5rem;overflow-wrap:break-word}.bred{overflow-x:auto}
.kort{background:#fff;border:1px solid #ccc;border-radius:.5rem;padding:1rem;margin:1rem 0}.kort.svaret{border-color:#3a7d44}.kort.bort{display:none}h3{margin:0}h4{margin:.5rem 0}
.par{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(18rem,100%),1fr));gap:1rem}.advarsel{background:#fdecea;border-left:4px solid #b3261e;padding:.5rem .75rem;margin:.5rem 0}
.afviger{border-left:4px solid #c98a00;padding-left:.5rem}mark{background:#ffe9a8}summary{cursor:pointer;padding:.35rem .5rem}blockquote{margin:.5rem 0;padding:.5rem 1rem;background:#f3f0e8}
small{color:#555}fieldset{border:0;padding:0;margin:.5rem 0}label{display:block;padding:.35rem 0}textarea{display:block;width:100%;box-sizing:border-box;font:inherit}button,#hvem{font:inherit;padding:.5rem 1rem}
#bund{position:fixed;inset:auto 0 0 0;background:#fff;border-top:1px solid #ccc;padding:.75rem 1rem;display:flex;flex-wrap:wrap;gap:.75rem;align-items:center}#bund label{padding:0}
@media(max-width:40rem){thead{display:none}tr{display:block;border-bottom:2px solid #ccc;padding:.5rem 0}td{display:block;border:0}td:not(:empty)::before{content:attr(data-hoved) ": ";font-weight:600}}</style></head>
<body>%KROP%<div id="bund"><span id="status" role="status"></span><label>Hvem svarer? <input id="hvem" size="12" autocomplete="off"></label><button id="hent" disabled>Hent svarene</button></div><script>
const sum="%SUM%",gemt="tillaeg-"+sum,el=i=>document.getElementById(i);let svar={};try{svar=JSON.parse(localStorage.getItem(gemt))||{}}catch(e){}
const kort=[...document.querySelectorAll(".kort")];
function aabne(){return kort.filter(k=>!k.dataset.bort.split(" ").some(b=>b&&svar[b]==="nej")).map(k=>k.dataset.kort)}
function vis(){const a=aabne(),n=a.filter(x=>svar[x]).length,mangler=!el("hvem").value.trim();
el("status").textContent=n+" af "+a.length+" besvaret"+(n===a.length&&mangler?". Skriv, hvem der svarer":"");el("hent").disabled=n<a.length||mangler;
kort.forEach(k=>{k.classList.toggle("bort",!a.includes(k.dataset.kort));k.classList.toggle("svaret",!!svar[k.dataset.kort])})}
document.querySelectorAll("input[type=radio]").forEach(i=>{i.checked=svar[i.name]===i.value;i.addEventListener("change",()=>{svar[i.name]=i.value;
try{localStorage.setItem(gemt,JSON.stringify(svar))}catch(e){}vis()})});el("hvem").addEventListener("input",vis);
el("hent").addEventListener("click",()=>{const a=aabne(),g={};document.querySelectorAll("textarea").forEach(t=>{if(a.includes(t.dataset.grund)&&t.value.trim())g[t.dataset.grund]=t.value.trim()});
const v={plan_sha256:sum,hvem:el("hvem").value.trim(),svar:Object.fromEntries(a.map(x=>[x,svar[x]])),spoergsmaal:Object.fromEntries(kort.filter(k=>a.includes(k.dataset.kort)).map(k=>[k.dataset.kort,k.dataset.sp])),begrundelser:g};
const l=document.createElement("a");l.href=URL.createObjectURL(new Blob([JSON.stringify(v,null,1)],{type:"application/json"}));l.download="kernesvar.json";l.click()});vis();
</script></body></html>
"""


# ---------------------------------------------------------------- lige før udgivelsen

def efterse(plan: dict, eksport: dict, kendte: dict, personer: dict, ark: dict) -> int:
    """Er listens personer stadig dem, arket blev lavet på?  `kendte` er et nyt svar fra basen.  Kernen ser, når en person ændres, men ikke når
    stamtavlens post bliver koblet til en anden person."""
    krav(personer.get("format") == PERSONER and personer["plan_sha256"] == plan["plan_sha256"], "PERSONER_PASSER_IKKE")
    af_ark = {p["persona_key"]: p["person_id"] for p in ark["personer"]}
    krav(all(any(n.endswith(":" + k) and i == p["person_id"] for k, p in personer["personer"].items()) for n, i in af_ark.items()), "ARKET_HAR_ANDRE_PERSONER")
    nu = kobl(plan, eksport, kendte)["personer"]
    flyttet = sorted(n for n in {*nu, *personer["fundet"]} if nu.get(n) != personer["fundet"].get(n))
    krav(not flyttet, f"KOBLING_FLYTTET:{','.join(flyttet)}")
    return len(af_ark)


# ---------------------------------------------------------------- kommandolinjen

def _json(d) -> str:
    return json.dumps(d, ensure_ascii=False, indent=1) + "\n"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    under = ap.add_subparsers(dest="hvad", required=True)
    g, n, p, b, q, a, e = (under.add_parser(x) for x in ("gem", "noder", "personer", "byg", "spoergsmaal", "ark", "efterse"))
    for x in (n, p, b, q, a, e):
        x.add_argument("plan", type=Path)
    for x in (g, n, p, b, q, a):
        x.add_argument("--ud", type=Path, required=True)
    for x in (n, p, e):
        x.add_argument("--eksport", type=Path, required=True)
    for x in (p, e):
        x.add_argument("--kendte", type=Path, required=True)
    for x in (b, q, a):
        for navn in ("--profiler", "--forslag", "--visning"):
            x.add_argument(navn, type=Path, required=True)
    for x in (b, q, a, e):
        x.add_argument("--personer", type=Path, required=True)
    q.add_argument("--skabelon", type=Path, help="en svarfil uden svar, til den, der svarer uden browser")
    n.add_argument("--tidligere", action="store_true", help="medtag også henvisninger til tidligere listers ægtefæller")
    n.add_argument("--sammenligning", type=Path, help="tidligere lister fra sammenligning.json")
    a.add_argument("--svar", type=Path)
    a.add_argument("--begrundelser", type=Path, help="en læsbar liste: hvad blev spurgt, svaret og begrundelsen")
    for x in (b, q, a):
        x.add_argument("--nye", type=Path, help="importklar.json med bånd og køn")
        x.add_argument("--opslag", type=Path, help="svaret fra presens_nye.sql")
        x.add_argument("--valg", type=Path, help="familie-id pr. barn, når parret er gift flere gange")
        x.add_argument("--virkning", type=Path, help="målt virkning fra --maal-virkning")
    a.add_argument("--kontrol", type=Path, help="nyt opslag med den endelige liste")
    a.add_argument("--til-maaling", action="store_true", help="skriv et foreløbigt ark uden målt virkning")
    a.add_argument("--soeg", action="store_true", help="skriv kort til dubletsøgning i stedet for ark")
    a.add_argument("--kobl", action="store_true", help="skriv ny personer.json i stedet for ark")
    e.add_argument("--ark", type=Path, required=True)
    v = ap.parse_args(argv)
    try:
        for sti in (getattr(v, x, None) for x in ("ud", "skabelon", "begrundelser")):
            if sti:
                privat_mappe(sti)
        if v.hvad == "gem":
            write_private_replace(v.ud, _json(json_af(sys.stdin.buffer.read(), "svaret fra basen")))
            return 0
        plan = laes_plan(laes_fil(v.plan))
        if v.hvad in ("noder", "personer", "efterse"):
            eksport = laes_fil(v.eksport)
            krav(kontrolsum(eksport) == plan["eksport_sha256"], "EKSPORTEN_ER_EN_ANDEN")
        if v.hvad == "noder":
            krav(not v.sammenligning or v.tidligere, "NYE_OPSLAG")
            ud = noder(plan, eksport, v.tidligere, laes_fil(v.sammenligning)["identitet"] if v.sammenligning else None)
            write_private_replace(v.ud, _json(ud))
            print(json.dumps({"noder": len(ud)}))
        elif v.hvad == "personer":
            ud = kobl(plan, eksport, laes_fil(v.kendte))
            write_private_replace(v.ud, _json(ud))
            print(json.dumps({"koblet": len(ud["personer"]), "ikke_fundet": len(ud["ikke_fundet"]), "ikke_koblet": len(ud["ikke_koblet"])}))
        elif v.hvad == "efterse":
            print(json.dumps({"personer_som_foer": efterse(plan, eksport, laes_fil(v.kendte), laes_fil(v.personer), laes_fil(v.ark))}))
        else:
            krav(bool(v.nye) == bool(v.opslag) and (v.nye or not (v.valg or v.virkning)), "NYE_OPSLAG")
            opslag = laes_fil(v.opslag) if v.nye else None
            if v.valg:
                opslag["valg"] = laes_fil(v.valg)
            sag = Sag(plan, *(laes_fil(x) for x in (v.profiler, v.forslag, v.visning, v.personer)),
                      laes_fil(v.nye) if v.nye else None, opslag, laes_fil(v.virkning) if v.virkning else None)
            if v.hvad == "ark" and (v.soeg or v.kobl):
                krav(v.nye and not (v.soeg and v.kobl) and not v.kontrol and not v.begrundelser, "NYE_OPSLAG")
                if v.kobl:
                    krav(v.svar, "KORT_UBESVARET")
                    ud = sag.kobl_nye(v.svar.read_bytes())
                elif v.svar:
                    ud = sag.soegning_efter(v.svar.read_bytes())
                else:
                    ud = sag.soegning()
                write_private_replace(v.ud, _json(ud))
                print(json.dumps({"antal": len(ud)}))
                return 0
            if sag.nye:
                krav("nye" in opslag and (opslag["nye"] or not sag.nye.kort), "NYE_OPSLAG")
            if v.hvad == "ark":
                krav(v.svar, "KORT_UBESVARET")
                svar = v.svar.read_bytes() if v.svar.is_file() else b""
                kontrol = laes_fil(v.kontrol) if v.kontrol else None
                ark = sag.ark(svar, kontrol)
                if ark.get("nye"):
                    krav(v.til_maaling or "virkning" in ark, "NYE_VIRKNING_MANGLER")
                    krav(not v.til_maaling or "virkning" not in ark, "NYE_VIRKNING")
                if v.begrundelser:
                    write_private_replace(v.begrundelser, Ord(sag).liste(fil=json_af(svar, v.svar.name)))
                write_private_replace(v.ud, _json(ark))
                print(json.dumps({k: len(ark[k]) for k in ("personer", "fakta", "vielser", "dispositioner")}))
            else:
                write_private_replace(v.ud, _Html(sag).side() if v.hvad == "byg" else Ord(sag).liste())
                if v.hvad == "spoergsmaal" and v.skabelon:
                    write_private_replace(v.skabelon, _json({"plan_sha256": sag.sum, "hvem": "", "svar": dict.fromkeys(Ord(sag).spoergsmaal(), ""),
                                                             "spoergsmaal": Ord(sag).spoergsmaal(),
                                                             "begrundelser": {}}))
                print(json.dumps({"spoergsmaal": len(sag.kort) + (len(sag.nye.spoergsmaal) if sag.nye else 0),
                                  "skrives": sum(u["skrives"] for u in sag.udfald.values()), "skrives_ikke": sum(not u["skrives"] for u in sag.udfald.values())}))
    except TillaegFejl as x:
        fejl = str(x)
        if getattr(v, "nye", None) or v.hvad == "gem":
            fejl = fejl.split(":")[0]
        print(f"FEJL {fejl}", file=sys.stderr)
        return 2
    except OSError:
        print("FEJL FIL_KAN_IKKE_LAESES_ELLER_SKRIVES", file=sys.stderr)
        return 2
    except FORKERT_INDHOLD:
        print("FEJL FIL_HAR_FORKERT_INDHOLD" if getattr(v, "nye", None) else f"FEJL {forkert_indhold(v)}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

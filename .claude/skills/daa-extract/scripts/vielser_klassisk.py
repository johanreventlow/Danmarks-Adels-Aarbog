#!/usr/bin/env python3
"""Vielser og ægtefæller i DAA's klassiske posttekst (»Gift 1° 4 Maj 1860 m. N N (F.: …), f. … † …; 2° …«).

  vielser_klassisk.py poster.json [--ud vielser.json] [--facit facit.json]

Input er `segment_flok.py --ud`.  Kun tekst uden for parenteser tæller som ægtefællens egen: i parenteserne står
forældre, ægtefællens andre ægteskaber og henvisninger til andre årgange.

Hver ægtefælle får en grund til at være død eller står som `mulig_nulevende` (fail-closed).  Et dødskors kan høre til en
anden, der nævnes i teksten (»Enke efter …«), og er derfor kun en grund, når et årstal peger samme vej; ellers er status
`doedskors_skal_ses`.  Vielserne tælles desuden uafhængigt af opdelingen, og en forskel gør posten ulæst.
En post med børn, men uden et vielsesord (»N N og N N. Søn:«), står i `boern_uden_vielse`: ægteskabet kan stå uden »g. m.«.

`betegnelse` er bogens ord om ægtefællen med titel og gods, ikke et rent navn.  Stdout er kun antal, adresser og
kontrolsummer; `--ud` skrives privat (0600).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

from private_io import write_private_replace
from segment_flok import DOED, FOEDT_GRAENSE, TVIVL_ORD, foedselsaar, sen_foedsel, sikkert_aar, sikkert_doedsaar, uden_parenteser

#: Var personen voksen (mindst 14 år) senest dette år, er fødslen senest FOEDT_GRAENSE.
VOKSEN_GRAENSE = FOEDT_GRAENSE + 14
#: Er hovedpersonen født senest dette år, er ægtefællen født senest FOEDT_GRAENSE, selv med 80 års aldersforskel.
HOVEDPERSON_FOEDT_GRAENSE = FOEDT_GRAENSE - 80

_VIELSE = re.compile(r"(?<!\w)(?:[Gg]ift\b|[Vv]iet\b|[Gg]\.(?=\s|m\.|\d))")
#: Uafhængig tælling: hvert nyt vielsesord og hvert nummer over 1, uanset hvor det står i posten.
_TAEL_ORD = re.compile(r"(?<!\w)(?:gift\b|viet\b|g\.\s*(?=m\.|med\b|sst\b|i\s|\d))", re.I)
_TAEL_NR = re.compile(r"(?<!\w)[2-9]\s*[°º]|(?<!\w)[2-9]\.\s*Gang\b")
_ORDEN = re.compile(r"(?<!\w)([1-9])°\s")
_MED = re.compile(r"(?<!\w)(?:m\.|med|til)\s")
#: Bredere, og kun til kontrollen af børn uden vielse: »Børn (?):«, »Børn af 1. Ægteskab:«, »Barn:«.
_BOERN_LINJE = re.compile(r"(?<!\w)(?:[Bb]ørn|[Ss]ønner|[Dd]øtre|[Ss]øn(?:nen)?|[Dd]atter(?:en)?|[Bb]arn)\b[^;:]{0,40}:")
_BOERN = re.compile(r"(?<!\w)(?:Børn|Sønner|Døtre|Søn|Datter):")
_NAVN_SLUT = re.compile(r"\(F\.:|\(g\.|,?\s+f\.\s|\s*†|\s*\[|;|,\s+levede\b|\s+—|$")


def _aar(m: re.Match | None) -> int | None:
    return int(m.group(1)) if m and m.group(1) else None


def vielser(tekst: str) -> list[dict]:
    """Hovedpersonens vielser i trykt orden."""
    maske, uafsluttet = uden_parenteser(tekst)
    start = _VIELSE.search(maske)
    if not start:
        return []
    boern = _BOERN.search(maske, start.end())
    slut = boern.start() if boern else len(tekst)
    ordener = list(_ORDEN.finditer(maske, start.end(), slut))
    dele = [(int(m.group(1)), m.end(), n.start() if n else slut)
            for m, n in zip(ordener, [*ordener[1:], None])] or [(1, start.end(), slut)]
    if ordener and dele[0][0] == 2:                     # »g. m. N N; 2° m. …«: det første nummer er ikke trykt
        dele.insert(0, (1, start.end(), ordener[0].start()))
    ud = []
    for nr, fra, til in dele:
        med = _MED.search(maske, fra, til)
        if not med:
            ud.append({"nr": nr, "betegnelse": None, "vielsesaar": None, "foedt": None, "doedsaar": None, "doed": False,
                       "uafsluttet_parentes": uafsluttet, "tekst": tekst[fra:til].strip()})
            continue
        vielsesaar = sikkert_aar(maske[fra:med.start()])
        if vielsesaar is None and nr == 1 and not re.search("[0-9]{4}", maske[fra:med.start()]):                        # »1602 g. m. N N«: året står foran markøren
            foran = re.split("[;,]", maske[:start.start()])[-1]
            vielsesaar = None if re.search("[†f]|begr|døbt|død|bisat", foran) or not re.search("[0-9]{4} *$", foran) else sikkert_aar(foran)      # ikke »Ejer af Prøvegaard, 1918. — Gift m.«
        if re.search(TVIVL_ORD, tekst[:med.end()]):
            vielsesaar = None                           # »Vistnok gift 1905 m.«
        navn_slut = _NAVN_SLUT.search(tekst, med.end(), til)
        egen = maske[med.end():til]
        ud.append({"nr": nr, "betegnelse": tekst[med.end():navn_slut.start() if navn_slut else til].strip(" ,.;—"),
                   "vielsesaar": vielsesaar, "foedt": foedselsaar(tekst[med.end():til]), "sen_foedsel": sen_foedsel(tekst[med.end():til]), "doedsaar": _aar(DOED.search(egen)),
                   "doed": bool(DOED.search(egen)), "uafsluttet_parentes": uafsluttet, "tekst": tekst[fra:til].strip(" ;—")})
    return ud


def hovedpersonens_aar(tekst: str) -> tuple[int | None, int | None]:
    """(født, død) for hovedpersonen; kun teksten før vielsen, og kun sikre årstal."""
    maske, _ = uden_parenteser(tekst)
    m = _VIELSE.search(maske)
    egen = maske[:m.start()] if m else maske
    ordret = tekst[:len(egen)]
    return foedselsaar(ordret), sikkert_doedsaar(ordret)


def forventet_antal(tekst: str) -> int:
    """Vielser i posten efter en uafhængig tælling; -1, når formen er flertydig (flere vielsesord)."""
    maske, _ = uden_parenteser(tekst)
    ord_, numre = len(_TAEL_ORD.findall(maske)), len(_TAEL_NR.findall(maske))
    return -1 if ord_ > 1 or (numre and not ord_) else ord_ + numre


def egen_tekst(tekst: str) -> str:
    """Hovedpersonens eget afsnit: alt før vielsesordet, uden parenteser."""
    maske, _ = uden_parenteser(tekst)
    return maske[:m.start()] if (m := _VIELSE.search(maske)) else maske


def _vielsen_modsiger(v: dict, hoved: tuple[int | None, int | None], egen: str) -> bool:
    """Ligger et årstal før »m.«, sikkert eller ej, efter hovedpersonens død eller før det fyldte 14. år?  Så er et af årene en andens eller en trykfejl."""
    foedt, doed = hoved
    med = _MED.search(v["tekst"])
    aar = [int(a) for a in re.findall(r"(?<![0-9])(?:1[0-9]{3}|20[0-9]{2})(?![0-9])", v["tekst"][:med.start()] if med else v["tekst"])]
    # Året kan også stå foran vielsesordet (»† 1900, ca. 1925 g. m. Eva Digt«).  En bisættelse kan falde året efter døden.
    if doed is not None and any(int(a) > doed + 1 for a in re.findall(r"(?<![0-9])(?:1[0-9]{3}|20[0-9]{2})(?![0-9])", egen)):
        return True
    aar += [v["vielsesaar"]] if v["vielsesaar"] is not None else []
    return any((doed is not None and a > doed) or (foedt is not None and a < foedt + 14) for a in aar)


def status(v: dict, hoved: tuple[int | None, int | None], foraelder_doed: int | None, egen: str) -> str:
    """Grunden til, at ægtefællen må være død, eller `mulig_nulevende`."""
    if v["doed"]:
        return "doed_i_bogen" if status({**v, "doed": False}, hoved, foraelder_doed, egen) != "mulig_nulevende" else "doedskors_skal_ses"
    foedt, doed = hoved
    if v["foedt"] is not None:                          # et kendt fødselsår afgør alene
        return "foedt_senest_graense" if v["foedt"] <= FOEDT_GRAENSE else "mulig_nulevende"
    if v.get("sen_foedsel"):                            # »f. 1930 (?)«: hverken vielsen eller hovedpersonens liv må afgøre det
        return "mulig_nulevende"
    if _vielsen_modsiger(v, hoved, egen):
        return "mulig_nulevende"
    if v["vielsesaar"] is not None:
        return "voksen_ved_vielsen" if v["vielsesaar"] <= VOKSEN_GRAENSE else "mulig_nulevende"
    # Kun levetiden er tilbage som bevis.  Et årstal efter grænsen, sikkert eller ej, modsiger den, også når hovedpersonens død er ukendt.
    med = _MED.search(v["tekst"])
    if any(int(a) > VOKSEN_GRAENSE for a in re.findall(r"(?<![0-9])(?:1[0-9]{3}|20[0-9]{2})(?![0-9])", egen + " ¤ " + v["tekst"][:med.start() if med else None])):
        return "mulig_nulevende"
    if (doed is not None and doed <= VOKSEN_GRAENSE) or (foedt is not None and foedt <= HOVEDPERSON_FOEDT_GRAENSE):
        return "hovedpersonens_levetid"
    if foraelder_doed is not None and foraelder_doed < HOVEDPERSON_FOEDT_GRAENSE:
        return "foraelderens_levetid"                   # hovedpersonen er født senest året efter
    return "mulig_nulevende"


def opgoer(poster: list[dict]) -> dict:
    tekst = {p["adresse"]: p["tekst"] for p in poster}
    ud, ulaeste, boern_uden_vielse = [], [], []
    foraeldre = {p.get("foraelder") for p in poster}
    for p in poster:
        hoved = hovedpersonens_aar(p["tekst"])
        far = p.get("foraelder")
        far_doed = hovedpersonens_aar(tekst[far])[1] if far in tekst else None
        fundne = vielser(p["tekst"])
        if [v["nr"] for v in fundne] != list(range(1, len(fundne) + 1)) or any(not v["betegnelse"] for v in fundne) \
                or len(fundne) != forventet_antal(p["tekst"]):
            ulaeste.append(p["adresse"])
        if not fundne and (_BOERN_LINJE.search(p["tekst"]) or p["adresse"] in foraeldre):
            boern_uden_vielse.append(p["adresse"])
        ud += [{"adresse": p["adresse"], **v, "status": status(v, hoved, far_doed, egen_tekst(p["tekst"]))} for v in fundne]
    rapport = {
        "poster_med_vielse": len({v["adresse"] for v in ud}), "vielser": len(ud),
        "flere_vielser": sorted({v["adresse"] for v in ud if v["nr"] > 1}),
        "status": dict(sorted(Counter(v["status"] for v in ud).items())),
        "seneste_foedselsaar": max((v["foedt"] for v in ud if v["foedt"]), default=None),
        "uafsluttede_parenteser": [p["adresse"] for p in poster if uden_parenteser(p["tekst"])[1]], "ulaeste": ulaeste,
        "boern_uden_vielse": boern_uden_vielse,
        "vielser_sha256": hashlib.sha256(json.dumps(ud, ensure_ascii=False, sort_keys=True).encode("utf-8")).hexdigest()}
    return {"vielser": ud, "rapport": rapport}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("poster", type=Path)
    ap.add_argument("--ud", type=Path, help="vielser som JSON (persondata: kun i en gitignoreret mappe)")
    ap.add_argument("--facit", type=Path, help="låste tal; enhver forskel giver exit 1")
    a = ap.parse_args(argv)
    r = opgoer(json.loads(a.poster.read_text(encoding="utf-8")))
    print(json.dumps(r["rapport"], ensure_ascii=False, indent=1))
    if a.ud:
        write_private_replace(a.ud, json.dumps(r["vielser"], ensure_ascii=False, indent=1) + "\n")
    fejl = bool(r["rapport"]["ulaeste"])
    if not a.facit and (r["rapport"]["uafsluttede_parenteser"] or r["rapport"]["boern_uden_vielse"] or r["rapport"]["status"].get("doedskors_skal_ses")):
        print("SKAL_SES_OG_LAASES", file=sys.stderr)
        fejl = True
    if a.facit and json.loads(a.facit.read_text(encoding="utf-8")) != r["rapport"]:
        print("FACIT_AFVIGER", file=sys.stderr)
        fejl = True
    return int(fejl)


if __name__ == "__main__":
    sys.exit(main())

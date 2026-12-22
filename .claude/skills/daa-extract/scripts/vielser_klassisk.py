#!/usr/bin/env python3
"""Vielser og ægtefæller i DAA's klassiske posttekst (»Gift 1° 4 Maj 1860 m. N N (F.: …), f. … † …; 2° …«).

  vielser_klassisk.py poster.json [--ud vielser.json] [--facit facit.json]

Input er `segment_flok.py --ud`.  Kun tekst uden for parenteser tæller som ægtefællens egen: i parenteserne står
forældre, ægtefællens andre ægteskaber og henvisninger til andre årgange.

Hver ægtefælle får en grund til at være død eller står som `mulig_nulevende` (fail-closed).  Stdout er kun antal og
adresser; `--ud` skrives privat (0600).
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

from private_io import write_private_replace
from segment_flok import FOEDT_GRAENSE

#: Var personen voksen (mindst 14 år) senest dette år, er fødslen senest FOEDT_GRAENSE.
VOKSEN_GRAENSE = FOEDT_GRAENSE + 14
#: Er hovedpersonen født senest dette år, er ægtefællen født senest FOEDT_GRAENSE, selv med 80 års aldersforskel.
HOVEDPERSON_FOEDT_GRAENSE = FOEDT_GRAENSE - 80

_VIELSE = re.compile(r"(?<!\w)(?:[Gg]ift\b|[Vv]iet\b|g\.(?=\s|m\.|\d))")
_ORDEN = re.compile(r"(?<!\w)([1-9])°\s")
_MED = re.compile(r"(?<!\w)(?:m\.|med|til)\s")
_BOERN = re.compile(r"(?<!\w)(?:Børn|Sønner|Døtre|Søn|Datter):")
_NAVN_SLUT = re.compile(r"\(F\.:|\(g\.|,?\s+f\.\s|\s*†|\s*\[|;|,\s+levede\b|\s+—|$")
_FOEDT = re.compile(r"(?<!\w)f\.[^†;,]*?\b(1\d{3})\b")
_DOED = re.compile(r"†[^;]*?\b(1\d{3})\b")
_AAR = re.compile(r"\b(1\d{3})\b")


def uden_parenteser(tekst: str) -> tuple[str, bool]:
    """Teksten med parentesers indhold som mellemrum (samme længde), og om en parentes mangler sin slutning."""
    ud, dybde = [], 0
    for tegn in tekst:
        if tegn == "(":
            dybde += 1
        ud.append(" " if dybde else tegn)
        if tegn == ")" and dybde:
            dybde -= 1
    return "".join(ud), dybde > 0


def _aar(m: re.Match | None) -> int | None:
    return int(m.group(1)) if m else None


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
            ud.append({"nr": nr, "navn": None, "vielsesaar": None, "foedt": None, "doedsaar": None, "doed": False,
                       "uafsluttet_parentes": uafsluttet, "tekst": tekst[fra:til].strip()})
            continue
        foer = _AAR.search(maske, fra, med.start())
        if not foer and nr == 1:                        # »1602 g. m. N N«: året står foran markøren
            foer = re.search(r"\b(1\d{3})\s*$", maske[:start.start()])
        navn_slut = _NAVN_SLUT.search(tekst, med.end(), til)
        egen = maske[med.end():til]
        ud.append({"nr": nr, "navn": tekst[med.end():navn_slut.start() if navn_slut else til].strip(" ,.;—"),
                   "vielsesaar": _aar(foer), "foedt": _aar(_FOEDT.search(egen)), "doedsaar": _aar(_DOED.search(egen)),
                   "doed": "†" in egen, "uafsluttet_parentes": uafsluttet, "tekst": tekst[fra:til].strip(" ;—")})
    return ud


def hovedpersonens_aar(tekst: str) -> tuple[int | None, int | None]:
    """(født, død) for hovedpersonen; kun teksten før vielsen."""
    maske, _ = uden_parenteser(tekst)
    m = _VIELSE.search(maske)
    egen = maske[:m.start()] if m else maske
    return _aar(_FOEDT.search(egen)), _aar(_DOED.search(egen))


def status(v: dict, hoved: tuple[int | None, int | None], foraelder_doed: int | None = None) -> str:
    """Grunden til, at ægtefællen må være død, eller `mulig_nulevende`."""
    foedt, doed = hoved
    if v["doed"]:
        return "doed_i_bogen"
    if v["foedt"] is not None:                          # et kendt fødselsår afgør alene
        return "foedt_senest_graense" if v["foedt"] <= FOEDT_GRAENSE else "mulig_nulevende"
    if v["vielsesaar"] is not None:
        return "voksen_ved_vielsen" if v["vielsesaar"] <= VOKSEN_GRAENSE else "mulig_nulevende"
    if (doed is not None and doed <= VOKSEN_GRAENSE) or (foedt is not None and foedt <= HOVEDPERSON_FOEDT_GRAENSE):
        return "hovedpersonens_levetid"
    if foraelder_doed is not None and foraelder_doed < HOVEDPERSON_FOEDT_GRAENSE:
        return "foraelderens_levetid"                   # hovedpersonen er født senest året efter
    return "mulig_nulevende"


def opgoer(poster: list[dict]) -> dict:
    tekst = {p["adresse"]: p["tekst"] for p in poster}
    ud, ulaeste = [], []
    for p in poster:
        hoved = hovedpersonens_aar(p["tekst"])
        far = p.get("foraelder")
        far_doed = hovedpersonens_aar(tekst[far])[1] if far in tekst else None
        fundne = vielser(p["tekst"])
        if [v["nr"] for v in fundne] != list(range(1, len(fundne) + 1)) or any(not v["navn"] for v in fundne):
            ulaeste.append(p["adresse"])
        ud += [{"adresse": p["adresse"], **v, "status": status(v, hoved, far_doed)} for v in fundne]
    rapport = {
        "poster_med_vielse": len({v["adresse"] for v in ud}), "vielser": len(ud),
        "flere_vielser": sorted({v["adresse"] for v in ud if v["nr"] > 1}),
        "status": dict(sorted(Counter(v["status"] for v in ud).items())),
        "seneste_foedselsaar": max((v["foedt"] for v in ud if v["foedt"]), default=None),
        "uafsluttede_parenteser": sorted({v["adresse"] for v in ud if v["uafsluttet_parentes"]}), "ulaeste": ulaeste}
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
    if a.facit and json.loads(a.facit.read_text(encoding="utf-8")) != r["rapport"]:
        print("FACIT_AFVIGER", file=sys.stderr)
        fejl = True
    return int(fejl)


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Vielser, hvor importen ikke kan læse ægtefællens navn: gør dem til erklæringer (`uden_navn`) til kortarket, før hovedgodkendelsen fryses.

Navnereglen parkerer en vielse, når navnet er tvivlsomt (»N. N.«, en titel midt i navnet). Så får vielsen ingen ægtefælle, og dækningen kræver en
disposition, som kun hovedgodkendelsen kan bære; opdages det først ved dækningen, koster det en ny kørsel. Scriptet kører samme regel som
relation_persona_extract_v3.py på samme rækkefil, men før hovedpersonerne har en person. Ægtefællen og ægteskabet oprettes bagefter i Redaktionen.

  psql -XAtq -v actor=… -v source=… -f relation_v3_rows.sql > v3.json          psql -XAtq -v import_id=… -f vielsesnoegler.sql > vielser.json
  vielser_uden_navn.py --v3-input v3.json --vielser vielser.json [--erklaeringer andre.json] --ud erklaeringer.json

Uddata skrives privat (0600). stdout er kun antal pr. grund; --vis skriver desuden postnøgler og grund (ingen navne).
"""
from __future__ import annotations

import argparse
import collections
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from private_io import write_private_replace  # noqa: E402
from relation_persona_extract_v3 import navneregel  # noqa: E402

#: De grunde, der handler om navnet.  Enhver anden grund stopper: den er en fejl i rækkefilen eller posten, ikke et navn, bogen gør tvivlsomt.
BEGRUNDELSER = {"titel_i_navn": "Navnet har en titel i sig, og importen opretter ingen med en titel som navn.",
                "navn_uklart": "Programmet kan ikke afgøre, hvor ægtefællens navn begynder og slutter.",
                "intet_navn": "Bogen giver ikke ægtefællen noget navn.",
                "tvetydigt_vindue": "Ægtefællens navn står flere steder i samme sætning, og programmet kan ikke afgøre, hvilket der gælder."}

#: Navnet står inde i en parentes: som regel er det ægtefællens eget andet ægteskab og ikke personens.  Bogen skal læses, så svaret gives i hånden
#: (--erklaeringer), og scriptet stopper, til det er der.
I_HAANDEN = ("navn_i_parentes",)


def parkerede(v3: dict) -> list:
    """[(interpretation_key, record_key, grund)] for de vielser, relationsudtrækket ikke vil give en ægtefælle."""
    regel, graense, ud = navneregel(v3), int(v3["deceased_cutoff_year"]), []
    for r in v3["rows"]:
        if r["predicate"] != "relation.marriage":
            continue
        # Hovedpersonen får først sin person efter godkendelsen, så rækkefilen siger endnu nej (principal_ok) om alle poster.
        p = regel({**r, "principal_ok": True, "principal_person_id": r.get("principal_person_id") or 0}, graense, text_form="raw")
        if p["tok"] not in ("S", "D", "N"):
            ud.append((r["interpretation_key"], r["record_key"], p["reason"]))
    andre = sorted({f"{rk} ({g})" for _, rk, g in ud if g not in (*BEGRUNDELSER, *I_HAANDEN)})
    if andre:
        raise ValueError(f"{len(andre)} vielser parkeres af en grund, der ikke handler om navnet: {', '.join(andre[:5])}")
    return ud


def erklaeringer(parkeret: list, vielser: dict, andre: "list | tuple" = ()) -> list:
    """Erklæringer for de parkerede, der ikke er svaret på i hånden (`andre`): det svar går forud."""
    mangler = [rk for ik, rk, _ in parkeret if ik not in vielser]
    if mangler:
        raise ValueError(f"{len(mangler)} vielser har ingen nøgle; de to filer er ikke fra samme import: {', '.join(mangler[:3])}")
    kendt = {e["record_key"] for e in andre if e["praedikat"] == "aegteskab"}
    aabne = [(ik, rk, grund) for ik, rk, grund in parkeret if vielser[ik] not in kendt]
    i_haanden = sorted(f"{rk} {vielser[ik]}" for ik, rk, grund in aabne if grund in I_HAANDEN)
    if i_haanden:
        raise ValueError(f"{len(i_haanden)} vielser har ægtefællens navn i en parentes; læs bogen, og svar i --erklaeringer: {', '.join(i_haanden)}")
    return [{"praedikat": "aegteskab", "record_key": vielser[ik], "valg": "uden_navn", "begrundelse": BEGRUNDELSER[grund]} for ik, _, grund in aabne]


def med_vielsesnoegle(andre: list, parkeret: list, vielser: dict) -> list:
    """Et svar i hånden må pege på posten.  Vielsens egen nøgle bærer importens id og er en ny i hver base, så den findes her: postens ene vielse
    med navnet i en parentes.  Har posten ikke netop én, stopper det."""
    steder: dict = {}
    for ik, rk, grund in parkeret:
        if grund in I_HAANDEN:
            steder.setdefault(rk, []).append(vielser.get(ik))
    ud = []
    for e in andre:
        if e["praedikat"] == "aegteskab" and "#" not in e["record_key"]:
            fundet = steder.get(e["record_key"], [])
            if len(fundet) != 1 or fundet[0] is None:
                raise ValueError(f"{e['record_key']} har {len(fundet)} vielser med navnet i en parentes; et svar på posten kræver netop én")
            e = {**e, "record_key": fundet[0]}
        ud.append(e)
    return ud


def main(argv: "list[str] | None" = None) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--v3-input", required=True, type=Path)
    p.add_argument("--vielser", required=True, type=Path)
    p.add_argument("--erklaeringer", type=Path, help="de øvrige erklæringer, som skal med i samme fil")
    p.add_argument("--ud", required=True, type=Path)
    p.add_argument("--vis", action="store_true")
    a = p.parse_args(argv)
    laes = lambda sti: json.loads(sti.read_text(encoding="utf-8"))  # noqa: E731
    try:
        parkeret, andre = parkerede(laes(a.v3_input)), laes(a.erklaeringer) if a.erklaeringer else []
        vielser = laes(a.vielser)
        andre = med_vielsesnoegle(andre, parkeret, vielser)
        nye = erklaeringer(parkeret, vielser, andre)
        write_private_replace(a.ud, (json.dumps([*andre, *nye], ensure_ascii=False, indent=1) + "\n").encode("utf-8"))
    except (OSError, ValueError, KeyError) as fejl:
        print(f"VIELSER_UDEN_NAVN_FEJL {fejl}", file=sys.stderr)
        return 1
    print(json.dumps({"vielser_uden_navn": len(nye), "grunde": dict(collections.Counter(g for *_, g in parkeret)), "andre": len(andre)}, ensure_ascii=False))
    if a.vis:
        print("\n".join(f"{rk} {grund}" for _, rk, grund in sorted(parkeret, key=lambda x: x[1])))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

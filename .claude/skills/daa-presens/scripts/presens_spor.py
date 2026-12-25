#!/usr/bin/env python3
"""Viser, hvilke lokale filer der bærer spor af en slettet person.  Læser kun; sletter og skriver aldrig noget.

  presens_spor.py <arbejdsmappe> [<basisfil> …] --noegle <record_key> [--noegle …] [--slaegtsnavn <navn>]

Én linje pr. fil: sti og `navn`, `noegle` eller `side`.  `side` er alle filer for postens PDF-side: en scannet læsning kan have
stavet navnet anderledes, så navnet alene er ikke nok.  Et navn på kun ét ord kan også ramme en anden med samme fornavn.
Udskriften rummer hverken navne eller tekst.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from presens_basis import SLAEGTSNAVNE
from presens_udelad import _moenster, _norm, _ord_i


class SporFejl(Exception):
    """Fejlkode som streng."""


def _navne(post: dict, noegle: str) -> list[str]:
    """Navnet på den, nøglen peger på: postens egen, en ægtefælle (/vN) eller en forælder (/fN)."""
    _, _, del_ = noegle.partition("/")
    if not del_:
        return [post.get("navn")]
    if del_.startswith("v"):
        return [(a.get("partner") or {}).get("navn") for a in post.get("aegteskaber") or [] if f"v{a['nr']}" == del_]
    return [q.get("navn") for i, q in enumerate(post.get("foraeldre") or []) if f"f{i + 1}" == del_]


def _former(navn: str | None, slaegt: set[str]) -> list[list[str]]:
    led = _ord_i(navn)
    fornavne = [x for x in led if x not in slaegt]
    ud = [led, fornavne] + ([led[:-1]] if len(led) > 2 else [])
    return [x for x in ud if len(x) > 1] or ([led] if led else [])


def spor(mappe: Path, andre: list[Path], noegler: list[str], slaegtsnavne=SLAEGTSNAVNE) -> list[tuple[str, list[str]]]:
    """(sti, fund) for hver fil med spor, sorteret."""
    if not mappe.is_dir() or not all(f.is_file() for f in andre):
        raise SporFejl("SPOR_INGEN_MAPPE")
    slaegt = {x for n in slaegtsnavne for x in _ord_i(n)}
    navne: set[str] = set()
    sider: list[tuple[Path, int]] = []        # (udgavens mappe, side)
    fundet: set[str] = set()
    for f in mappe.rglob("poster.json"):
        for p in json.loads(f.read_text(encoding="utf-8"))["poster"]:
            for k in noegler:
                if k.partition("/")[0] == p["id"]:
                    hvem = _navne(p, k)
                    if hvem:
                        fundet.add(k)
                        sider.append((f.parent, p["pdfside"]))
                        navne.update(_moenster(x) for n in hvem for x in _former(n, slaegt))
    if ukendt := sorted(set(noegler) - fundet):
        raise SporFejl("SPOR_UKENDT:" + ",".join(ukendt))
    navn_re = re.compile("|".join(sorted(navne))) if navne else None
    # postens nøgle tager ægtefællers og forældres (»/v1«) med, men ikke en anden post, der blot begynder ens
    noegle_re = re.compile("|".join(re.escape(_norm(k)) + r"(?!\w)" for k in noegler))
    ud = []
    filer = [(str(f.relative_to(mappe)), f) for f in mappe.rglob("*") if f.is_file()] + [(str(f), f) for f in andre]
    for sti, f in filer:
        tekst = _norm(f.read_bytes().decode("utf-8", errors="ignore"))
        fund = ["navn"] if navn_re and navn_re.search(tekst) else []
        if noegle_re.search(tekst):
            fund.append("noegle")
        if any(rod in f.parents and re.search(rf"(?<![^\W_])s0*{side}(?!\d)", f.name, re.I) for rod, side in sider):
            fund.append("side")
        if fund:
            ud.append((sti, fund))
    return sorted(ud)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("mappe", type=Path)
    ap.add_argument("basis", nargs="*", type=Path)
    ap.add_argument("--noegle", action="append", required=True)
    ap.add_argument("--slaegtsnavn", action="append", default=[])
    a = ap.parse_args(argv)
    try:
        for sti, fund in spor(a.mappe, a.basis, a.noegle, tuple(a.slaegtsnavn) or SLAEGTSNAVNE):
            print(f"{sti}\t{','.join(fund)}")
    except SporFejl as e:
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

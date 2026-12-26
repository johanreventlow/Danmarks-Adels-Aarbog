#!/usr/bin/env python3
"""Viser, hvilke lokale filer der bærer spor af en slettet person.  Læser kun; sletter og skriver aldrig noget.

  presens_spor.py <arbejdsmappe> [<basisfil> …] --noegle <record_key> [--noegle …] [--slaegtsnavn <navn>]

Én linje pr. fil: sti og `navn`, `noegle` eller `side`.  `side` er alle filer for de PDF-sider, posten kan stå på (fra dens egen til
næste posts), og udgavens `verificeret.txt`: en scannet læsning kan have stavet navnet anderledes, så navnet alene er ikke nok.  Navnet
søges både i den rå tekst og med bogens mærker foldet ud og orddelingen samlet, med op til tre ord mellem to navneled.  Et navn på kun ét ord kan også ramme en anden med samme fornavn.
Udskriften rummer hverken navne eller tekst.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from presens_basis import SLAEGTSNAVNE
from presens_udelad import _delt, _norm, _ord_i, flad

#: et kaldenavn eller en titel mellem to navneled; hellere en fil for meget end en for lidt
_MELLEM = r"(?:[\W_]+[^\W_]+){0,3}?[\W_]+"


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
    ud = []
    for led in (_ord_i(navn), _ord_i(re.sub(r"[-‐‑]", "", navn or ""))):       # »Anne-Marie« også som ét ord
        former = [led, [x for x in led if x not in slaegt]] + ([led[:-1]] if len(led) > 2 else [])
        ud += [x for x in former if len(x) > 1] or ([led] if led else [])
    return ud


def _strenge(v):
    if isinstance(v, str):
        yield v
    elif isinstance(v, (list, dict)):
        for x in v.values() if isinstance(v, dict) else v:
            yield from _strenge(x)


def _udgaver(data: bytes) -> str:
    """Filens tekst, rå og foldet ud; i JSON ligger linjeskiftene inde i strengene."""
    raa = data.decode("utf-8", errors="ignore")
    if b"\0" in data:           # et billede
        return _norm(raa)
    try:
        vaerdier = json.loads(raa)
    except ValueError:
        try:
            vaerdier = [json.loads(x) for x in raa.splitlines() if x.strip()]       # JSONL
        except ValueError:
            vaerdier = raa
    dele = [raa, flad("\n".join(_strenge(vaerdier)))]
    return _norm("\n\n".join(dele))


def _er_side(sti: str, side: int) -> bool:
    """Står siden i stien: `s12.png`, `s12-a.png`, `s12/a.txt`, `2099-01-s012-3.png` eller et interval som `s11-13.txt`?"""
    return any(int(m[1]) == side or m[2] and int(m[1]) <= side <= int(m[2])
               for m in re.finditer(r"(?<![^\W_])s(\d+)(?:-s?(\d+))?(?!\d)", sti, re.I))


def spor(mappe: Path, andre: list[Path], noegler: list[str], slaegtsnavne=SLAEGTSNAVNE) -> list[tuple[str, list[str]]]:
    """(sti, fund) for hver fil med spor, sorteret."""
    if not mappe.is_dir() or not all(f.is_file() for f in andre):
        raise SporFejl("SPOR_INGEN_MAPPE")
    slaegt = {x for n in slaegtsnavne for x in _ord_i(n)}
    navne: set[str] = set()
    sider: list[tuple[Path, int]] = []        # (udgavens mappe, side)
    fundet: set[str] = set()
    for f in mappe.rglob("poster.json"):
        poster = json.loads(f.read_text(encoding="utf-8"))["poster"]
        for nr, p in enumerate(poster):
            naeste = poster[nr + 1]["pdfside"] if nr + 1 < len(poster) else p["pdfside"] + 1
            for k in noegler:
                if k.partition("/")[0] == p["id"]:
                    hvem = _navne(p, k)
                    if hvem:
                        fundet.add(k)
                        sider += [(f.parent, s) for s in range(p["pdfside"], max(p["pdfside"], naeste) + 1)]
                        navne.update(r"(?<!\w)" + _MELLEM.join(map(_delt, x)) + r"(?:['’]?s)?(?!\w)" for n in hvem for x in _former(n, slaegt))
    if ukendt := sorted(set(noegler) - fundet):
        raise SporFejl("SPOR_UKENDT:" + ",".join(ukendt))
    navn_re = re.compile("|".join(sorted(navne))) if navne else None
    # postens nøgle tager ægtefællers og forældres (»/v1«) med, men ikke en anden post, der blot begynder ens
    noegle_re = re.compile("|".join(re.escape(_norm(k)) + r"(?!\w)" for k in noegler))
    ud = []
    filer = [(str(f.relative_to(mappe)), f) for f in mappe.rglob("*") if f.is_file()] + [(str(f), f) for f in andre]
    for sti, f in filer:
        tekst = _udgaver(f.read_bytes())
        fund = ["navn"] if navn_re and navn_re.search(tekst) else []
        if noegle_re.search(tekst):
            fund.append("noegle")
        if any(f in (rod / "verificeret.txt", rod / "rettelser.json") or (rod in f.parents or rod.name in sti) and _er_side(sti, side)
               for rod, side in sider):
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

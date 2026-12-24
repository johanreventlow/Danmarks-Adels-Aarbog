#!/usr/bin/env python3
"""Bind gemte modelsvar til kildens endelige id, uden nye modelkald.

  genbind_svar.py --fra-input input-foreloebig.json --til-input input.json --fra-cache MAPPE --til-cache NY-MAPPE

Personens id dannes af kildens id og står i hvert svar.  Kører udtrækket, før kilden er oprettet i databasen, skal svarene derfor bindes om.
De to input skal have præcis samme poster, tekst og klausuler; kun kildens og personernes id må være forskellige.  Svarlagerets nøgle rummer
ikke id'et, så filnavnene er de samme, og kørslen med det endelige manifest finder alle svar i den nye mappe.
Begge mapper bærer et mærke med sha for det input, svarene hører til.  Den gamle mappe ændres ikke.  Stdout er kun antal.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from build_claude_manifest import input_sha256
from evidence_runner import canonical_clause_set
from private_io import write_private_new
from run_evidence_claude import LAGERMAERKE, lager_af_input


class GenbindFejl(ValueError):
    """Beskeden er kun en kode."""


def id_kort(fra: dict, til: dict) -> dict[str, str]:
    a, b = fra["records"], til["records"]
    if a.keys() != b.keys():
        raise GenbindFejl("GENBIND_POSTER_AFVIGER")
    if any(a[k]["post_verbatim_text"] != b[k]["post_verbatim_text"] or canonical_clause_set(a[k]) != canonical_clause_set(b[k]) for k in a):
        raise GenbindFejl("GENBIND_TEKST_AFVIGER")
    kort = {a[k]["persona_id"]: b[k]["persona_id"] for k in a if a[k]["persona_id"]}
    if len(set(kort.values())) != len(kort) or any(bool(a[k]["persona_id"]) != bool(b[k]["persona_id"]) for k in a):
        raise GenbindFejl("GENBIND_PERSONER_AFVIGER")
    return kort


def genbind(svar: dict, kort: dict[str, str]) -> tuple[dict, int]:
    """Kun oplysningernes `source_persona_id` ændres.  Et id, inputtet ikke kender, bliver stående og afvises som før."""
    raa, n = json.loads(svar["raw"]), 0
    for c in raa["claims"]:
        if isinstance(c, dict) and isinstance(c.get("source_persona_id"), str) and c["source_persona_id"] in kort:
            c["source_persona_id"], n = kort[c["source_persona_id"]], n + 1
    return {**svar, "raw": json.dumps(raa, ensure_ascii=False)}, n


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    for navn in ("fra-input", "til-input", "fra-cache", "til-cache"):
        ap.add_argument(f"--{navn}", type=Path, required=True)
    a = ap.parse_args(argv)
    try:
        fra, til = (json.loads(s.read_text(encoding="utf-8")) for s in (a.fra_input, a.til_input))
        kort = id_kort(fra, til)
        if a.til_cache.exists():
            raise GenbindFejl("GENBIND_MAPPE_FINDES")
        filer = sorted(a.fra_cache.rglob("*.json"))
        if not filer:
            raise GenbindFejl("GENBIND_INGEN_SVAR")
        if not lager_af_input(a.fra_cache, input_sha256(fra)):
            raise GenbindFejl("GENBIND_LAGER_ANDET_INPUT")
        nye = [(f.relative_to(a.fra_cache), *genbind(json.loads(f.read_text(encoding="utf-8")), kort)) for f in filer]
    except (ValueError, KeyError, TypeError, OSError) as fejl:
        print(str(fejl) if isinstance(fejl, GenbindFejl) else "GENBIND_INPUT_UGYLDIGT", file=sys.stderr)
        return 1
    a.til_cache.mkdir(mode=0o700)
    write_private_new(a.til_cache / LAGERMAERKE, input_sha256(til).encode("utf-8"))
    for sti, svar, _ in nye:
        (a.til_cache / sti).parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        write_private_new(a.til_cache / sti, json.dumps(svar, ensure_ascii=False, sort_keys=True).encode("utf-8"))
    print(json.dumps({"svar": len(nye), "oplysninger": sum(n for *_, n in nye)}))
    return 0


if __name__ == "__main__":
    sys.exit(main())

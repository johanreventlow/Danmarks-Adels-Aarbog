#!/usr/bin/env python3
"""Gør en tillægspakke klar til at blive skrevet (7b L3): udsteder én tilladelse pr. manifest og skriver klar.json ved siden af pakken.

  python3 tools/tillaeg-l3-ddl/klar.py --pakke <mappe>/pakke.json --forventet-maal <maal.json> --jeg-mener-det [--preview-sha256 <sum>]

Tilladelserne skrives i den base, miljøet (PG* og DAA_REIMPORT_ACTOR_ID) peger på, og autoriser.R stopper, hvis det ikke er den i --forventet-maal. De gælder
i 10 minutter og kun netop denne pakke, og de ændrer ingen oplysninger. --preview-sha256 er fortrydelsens sum (fortryd_preview_sha256) og bruges kun dér.
Skærmen viser kun antal, summen til apply_reimport.R og koder. Runbook: docs/runbooks/2027-01-02-tillaeg-l3-ddl.md, del 2."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / ".claude/skills/daa-extract/scripts"))
import build_import_manifest as bim  # noqa: E402
import tillaeg_pakke  # noqa: E402
from private_io import write_private_replace  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--pakke", required=True, type=Path)
    ap.add_argument("--forventet-maal", required=True, type=Path)
    ap.add_argument("--preview-sha256")
    ap.add_argument("--jeg-mener-det", action="store_true", required=True)
    a = ap.parse_args()
    pakke = json.loads(a.pakke.read_bytes())
    maal = json.dumps(json.loads(a.forventet_maal.read_bytes()))
    ider = []
    for m in pakke["manifester"]:
        fil, preview = a.pakke.parent / m["sti"], m["preview_sha256"] or a.preview_sha256
        raa = fil.read_bytes()
        if hashlib.sha256(raa).hexdigest() != m["sha256"] or not preview:
            print("STOP L3_KLAR_PAKKE: et manifest er ændret, eller fortrydelsens sum mangler", file=sys.stderr)
            return 2
        with tempfile.NamedTemporaryFile(dir=a.pakke.parent, suffix=".json") as ud:
            r = subprocess.run(["Rscript", "--vanilla", str(REPO / "tools/7b-importstart/autoriser.R"), "--manifest", str(fil), "--manifest-sha256", m["sha256"],
                                "--preview-sha256", preview, "--forventet-maal", maal, "--ud", ud.name], capture_output=True, text=True)
            if r.returncode:   # teksten kan citere basen; kun koder vises
                koder = sorted(set(re.findall(r"\b[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+\b", r.stderr)))
                print(f"STOP L3_KLAR_TILLADELSE: {len(ider)} af {len(pakke['manifester'])} er udstedt; intet er udgivet. {' '.join(koder)}", file=sys.stderr)
                return 1
            ider.append(json.loads(Path(ud.name).read_bytes())["id"])
    tekst = bim.artifact_tekst(tillaeg_pakke.med_autorisationer(pakke, ider, a.preview_sha256))
    write_private_replace(a.pakke.with_name("klar.json"), tekst)
    print(f"OK klar: {len(ider)} tilladelser, gælder i 10 minutter. --pakke-sha256 {hashlib.sha256(tekst.encode()).hexdigest()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

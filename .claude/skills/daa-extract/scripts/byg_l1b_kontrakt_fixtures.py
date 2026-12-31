#!/usr/bin/env python3
"""Genererer tværsprogsfixturerne for L1b-manifesterne (slutreview V6): ét Python-bygget manifest pr. L1b-klasse, som R's
`validate_reimport_manifest` prøves mod i tests/testthat/test-l1b-manifest-kontrakt.R.

Alt er opdigtet: elementerne er de samme som byggernes egne tests bruger (test_build_import_manifest._alle_klasser_byg), og
relationspersonaernes manifest bygges af byg_relationspersona_manifest med et opdigtet udtræk. Filerne skrives byte-ens som
bim.artifact_tekst og ligger under tests/testthat/fixtures/l1b-manifest-<klasse>.json. test_l1b_kontrakt_fixtures.py kontrollerer,
at de committede filer er friske. Brug: python3 byg_l1b_kontrakt_fixtures.py [--ud <mappe>] (standard: fixturemappen)."""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import byg_relationspersona_manifest as brm  # noqa: E402

FIXTURER = HER.parents[3] / "tests" / "testthat" / "fixtures"
KLASSER = bim.L1B_KLASSER + bim.L1B_GODKENDELSE + ("relation_persona",) + bim.TILLAEG_KLASSER
KOERSEL = 2


def filnavn(klasse: str) -> str:
    return f"l1b-manifest-{klasse}.json"


def _relationspersona() -> dict:
    import test_byg_relationspersona_manifest as t
    import test_rygrad_kaede as k
    elementer = dict(t._element(n) for n in (1, 2))
    udtraek = {"expected_counts": {"person_creates": 0, "source_evidence": 0, "relation_personas": 2}, "authorized_elements": elementer,
               "v1_input_file_sha256": "c" * 64}
    pakke = {"schema_version": ap.SCHEMA_VERSION, "import_key": "test-l1a", "runner_output": [], "afgoerelser": [], "profiles": []}
    return brm.byg_manifest(udtraek, k.RELATION_PROFIL, pakke, t._preview((1, 2)), t._v1_input(2), import_id=k.IMPORT_ID,
                            udtraek_sha256="e" * 64, v1_input_sha256="c" * 64)


def byg_alle() -> "dict[str, bytes]":
    import test_build_import_manifest as t
    ud = {}
    for klasse in KLASSER:
        m = _relationspersona() if klasse == "relation_persona" else t._alle_klasser_byg(klasse, koersel=KOERSEL)
        ud[filnavn(klasse)] = bim.artifact_tekst(m).encode("utf-8")
    return ud


def main(argv: "list[str] | None" = None) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--ud", type=Path, default=FIXTURER)
    a = p.parse_args(argv)
    a.ud.mkdir(parents=True, exist_ok=True)
    for navn, raa in byg_alle().items():
        (a.ud / navn).write_bytes(raa)
        print(navn)
    return 0


if __name__ == "__main__":
    sys.exit(main())

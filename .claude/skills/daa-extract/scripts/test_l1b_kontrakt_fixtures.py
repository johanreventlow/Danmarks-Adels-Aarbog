"""V6: de committede L1b-tværsprogsfixturer (tests/testthat/fixtures/l1b-manifest-*.json) er friske i forhold til byggerne."""
from __future__ import annotations

import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import byg_l1b_kontrakt_fixtures as fx  # noqa: E402


def test_fixturerne_er_friske():
    bygget = fx.byg_alle()
    assert set(bygget) == {fx.filnavn(k) for k in fx.KLASSER} and len(bygget) == 12
    fundet = {f.name for f in fx.FIXTURER.glob("l1b-manifest-*.json")}
    assert fundet == set(bygget), "en fixture mangler eller er forældet: kør byg_l1b_kontrakt_fixtures.py"
    for navn, raa in bygget.items():
        assert (fx.FIXTURER / navn).read_bytes() == raa, f"{navn} er forældet: kør byg_l1b_kontrakt_fixtures.py"


def test_fixturerne_bygges_deterministisk_og_med_koersel_for_slettes():
    a, b = fx.byg_alle(), fx.byg_alle()
    assert a == b
    import json
    for navn, raa in a.items():
        m = json.loads(raa)
        assert (m["operationsklasse"], "koersel" in m) == (("skelet", False) if "relation_persona" in navn else ("slettes", True)), navn

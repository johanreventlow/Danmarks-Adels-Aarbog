"""Mønstrene for et sikkert årstal skal stå ordret i databasens udkast, så Python og SQL ikke kan skride fra hinanden."""
from pathlib import Path

import pytest

import klassiske_regler as kr
import segment_flok as sf

UDKAST = (Path(__file__).resolve().parents[4] / "docs/evidensbaseret-genimport/ny-udgave/udkast-klassisk.sql").read_text(encoding="utf-8")


@pytest.mark.parametrize("navn, moenster, antal", [
    ("led_aar", sf.MOENSTRE["led_aar"], 1), ("led_uden", sf.MOENSTRE["led_uden"], 1), ("forbehold", sf.MOENSTRE["forbehold"], 3),
    ("god_parentes", sf.MOENSTRE["god_parentes"], 1), ("god_klamme", sf.MOENSTRE["god_klamme"], 1),
    ("forbehold_efter", sf.MOENSTRE["forbehold_efter"], 1), ("tvivl_ord", sf.MOENSTRE["tvivl_ord"], 1),
    ("foedt_foerst", kr.FOEDT_FOERST, 1), ("aar_mere", kr.AAR_MERE, 1)])
def test_moenstret_staar_ordret_i_udkastet(navn, moenster, antal):
    assert UDKAST.count("'" + moenster.replace("'", "''") + "'") == antal, navn

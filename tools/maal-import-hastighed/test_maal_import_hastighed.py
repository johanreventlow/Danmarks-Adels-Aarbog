"""Værnene i maal.py, som ikke kræver en database."""
import copy
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import maal  # noqa: E402


def maaling(ms=200.0):
    x = {"database": {"personer": {"ms": ms, "gzip": 1024}}, "kreds": {"median": 5.0, "max": 40.0},
         "app": {"ms": {"byg modellen": 50.0}, "antal": {"personer": 10}}}
    return {"gaest": x, "medlem": copy.deepcopy(x)}


def fund(foer, efter):
    return {k: f for k, _, _, f in maal.sammenlign(foer, efter) if f}


@pytest.mark.parametrize("efter, ventet", [(400.0, None), (401.0, "fordoblet"), (1500.0, "fordoblet"), (1501.0, "langsom")])
def test_graenserne(efter, ventet):
    assert fund(maaling(200.0), maaling(efter)) == ({f"{r} database personer": ventet for r in ("gaest", "medlem")} if ventet else {})


def test_en_langsom_tid_vises_ogsaa_uden_fordobling():
    assert set(fund(maaling(1600.0), maaling(1600.0)).values()) == {"langsom"}


def test_smaa_tider_er_stoej():
    assert fund(maaling(1.0), maaling(100.0)) == {}


def test_to_forskellige_maalinger_kan_ikke_sammenlignes():
    efter = maaling()
    del efter["medlem"]["app"]["ms"]["byg modellen"]
    with pytest.raises(maal.Fejl):
        maal.sammenlign(maaling(), efter)


def test_pg_variabler_kan_ikke_pege_paa_en_anden_base(monkeypatch):
    for k in ("PGHOST", "PGSERVICE", "PGHOSTADDR", "PGPASSWORD", "PGUSER"):
        monkeypatch.setenv(k, "fremmed.invalid")
    assert {k: v for k, v in maal.miljoe().items() if k.startswith("PG")} == {"PGHOST": maal.SOCKET, "PGCONNECT_TIMEOUT": "5"}


@pytest.mark.parametrize("base", ["postgresql://x/y", "host=x", "A", "a b"])
def test_basen_er_et_navn(base):
    with pytest.raises(SystemExit):
        maal.main(["--base", base, "--ud", "x.json"])

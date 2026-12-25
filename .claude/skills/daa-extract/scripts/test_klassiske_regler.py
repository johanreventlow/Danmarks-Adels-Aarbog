"""Reglerne holdes mod de fælles eksempler, som SQL-siden også læser."""
from __future__ import annotations

import json
from pathlib import Path

import pytest

import klassiske_regler as kr
from build_import_manifest import _sha

FIXTURES = Path(__file__).resolve().parents[4] / "tests" / "fixtures"
REGLER = json.loads((FIXTURES / "klassiske-regler.json").read_text(encoding="utf-8"))
DOED = json.loads((FIXTURES / "doedsregel-v2.json").read_text(encoding="utf-8"))


@pytest.mark.parametrize("regel, ind, ud", [(navn, e["ind"], e["ud"]) for navn, eks in REGLER.items() for e in eks])
def test_faelles_eksempler(regel, ind, ud):
    f = getattr(kr, regel)
    assert (f(*ind) if regel in ("barn_ordinal", "vielse_nummer") else f(ind)) == ud


@pytest.mark.parametrize("r", DOED, ids=lambda r: r["navn"])
def test_doedsregel_2(r):
    aar = r["foedsel"] + r["foedsel_uafklaret"] + r["andre"]
    g = kr.doedsgrundlag_v2("p", aar, r["foedsel"] + r["foedsel_uafklaret"], r["doed"], 1800, aarstal_uafklaret=r["foedsel_uafklaret"],
                            foedselsaar_uafklaret=r["foedsel_uafklaret"])
    assert g["regel_opfyldt"] is r["v2"] and kr.doedsgrundlag("p", aar, r["doed"], 1800, r["foedsel_uafklaret"])["regel_opfyldt"] is r["v1"]
    assert g["sha256"] == _sha({k: v for k, v in g.items() if k not in ("regel_opfyldt", "sha256")})
    assert g["sha256"] != kr.doedsgrundlag("p", aar, r["doed"], 1800, r["foedsel_uafklaret"])["sha256"]


@pytest.mark.parametrize("aar, foedt, vielse, ud", [([], [], 1800, True), ([], [], 1801, False), ([1850], [], 1790, True), ([], [], None, False)])
def test_en_tidlig_vielse_beviser_doeden_uden_foedselsaar(aar, foedt, vielse, ud):
    g = kr.doedsgrundlag_v2("p", aar, foedt, False, 1800, vielse_senest=vielse)
    assert g["regel_opfyldt"] is ud and ("vielse_senest" in g) is (vielse is not None)
    assert g["sha256"] == _sha({k: v for k, v in g.items() if k not in ("regel_opfyldt", "sha256")})


def test_vielsen_bruges_ikke_mod_et_foedselsaar():
    with pytest.raises(Exception, match="MANIFEST_GRUNDLAG_UGYLDIG"):
        kr.doedsgrundlag_v2("p", [1810], [1810], False, 1800, vielse_senest=1790)


def test_eksemplerne_daekker_begge_udfald():
    assert {bool(e["ud"]) for e in REGLER["barneref_flok"]} == {True, False} and all(len(v) >= 5 for v in REGLER.values())

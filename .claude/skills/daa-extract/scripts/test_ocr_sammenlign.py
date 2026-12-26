"""Tests for ocr_sammenlign.py og ocr_forbered.py's udgavevagt — kun opdigtede linjer (repoet er offentligt)."""
from __future__ import annotations

import pytest

import ocr_forbered as of
import ocr_sammenlign as oc


# ---------------------------------------------------------------- normalisering

def test_noegle_fjerner_markeringer_og_mellemrum():
    assert oc.noegle("1. {sp:Hans Peter} {spk:Ole}, f. 2 Maj 1801") == "1.HansPeterOle,f.2Maj1801"
    assert oc.noegle("**Hans Jensens Børn:**") == "HansJensensBørn:"
    assert oc.noegle("f. ⟨?1712⟩ i Kn⟨?u⟩d") == "f.1712iKnud"


def test_noegle_spatiering_moedes():
    """OCR-lagets enkeltbogstaver og modellens {sp:…} får samme nøgle."""
    assert oc.noegle("H a n s J e n s e n til Lund") == oc.noegle("{sp:Hans Jensen} til Lund")


def test_noegle_praefikser_haevet_og_bloedt_bindestreg():
    assert oc.noegle("#hoved Testslægt.") == "Testslægt."
    assert oc.noegle("#side 12") == "12"
    assert oc.noegle("1899 C²") == "1899C2"
    assert oc.noegle("Mar­") == "Mar-"
    assert oc.noegle("Jensens’ Gaard") == oc.noegle("Jensens' Gaard")


def test_laes_vidne_udelader_pdfside_og_tomme():
    assert oc.laes_vidne("#pdfside 9\n\nlinje en\n  linje  to \n", abbyy=True) == ["linje en", "linje to"]


# ---------------------------------------------------------------- justering

def test_juster_tabt_linje():
    pivot = ["Første linje om Hans", "anden linje f. 1801", "tredje linje † 1850"]
    andet = ["Første linje om Hans", "tredje linje t 1850"]
    assert oc.juster(pivot, andet) == [(0, 0), (1, None), (2, 1)]


def test_juster_ekstra_linje():
    pivot = ["alfa beta gamma", "delta epsilon"]
    andet = ["alfa beta gamma", "helt anden tekst 77", "delta epsilon"]
    assert oc.juster(pivot, andet) == [(0, 0), (None, 1), (1, 2)]


def test_raekker_indsaetter_ekstra_foer_naeste_pivotlinje():
    vidner = {"a": ["alfa beta gamma", "delta epsilon"],
              "b": ["alfa beta gamma", "helt anden tekst 77", "delta epsilon"]}
    rk = oc.raekker(vidner, "a")
    assert [r["a"] for r in rk] == ["alfa beta gamma", None, "delta epsilon"]
    assert rk[1]["b"] == "helt anden tekst 77"


# ---------------------------------------------------------------- klassifikation

def test_klasse_modeller_mod_abbyy():
    r = {"m1": "† 3 Maj 1790", "m2": "† 3 Maj 1790", "abbyy": "t 3 Maj 1790"}
    assert oc.klasse(r) == "modeller_mod_abbyy"


def test_klasse_flertal_og_alle_forskellige_og_mangler():
    assert oc.klasse({"m1": "f. 1801", "m2": "f. 1807", "abbyy": "f. 1801"}) == "flertal"
    assert oc.klasse({"m1": "f. 1801", "m2": "f. 1807", "abbyy": "f. 1881"}) == "alle_forskellige"
    assert oc.klasse({"m1": "f. 1801", "m2": None, "abbyy": "f. 1801"}) == "linje_mangler"
    assert oc.klasse({"m1": "{sp:Ole} f.", "m2": "{sp:Ole} f.", "abbyy": "O l e f."}) == "enige"
    # samme tekst, men den ene model har ikke markeret spatieringen → formforskel
    assert oc.klasse({"m1": "{sp:Ole} f.", "m2": "O l e f.", "abbyy": "Ole f."}) == "form"


def test_kategorier_kors_cifre_tegnsaetning():
    assert oc.kategorier("† 3 Maj", "t 3 Maj") == ["kors"]
    assert oc.kategorier("† 3 Maj", "+ 3 Maj") == ["kors"]
    assert oc.kategorier("f. 1801", "f. 1807") == ["cifre"]
    assert oc.kategorier("(F.: Ole)", "(F.; Ole)") == ["tegnsaetning"]
    assert oc.kategorier("Knud", "Kmid") == ["bogstaver"]


def test_afstand():
    assert oc.afstand("kitten", "sitting") == 3
    assert oc.afstand("", "abc") == 3


def test_sammenlign_side_taeller_linjer_og_parvis():
    v = {"m1": ["alfa f. 1801", "beta † 1850"], "abbyy": ["alfa f. 1801", "beta t 1850"]}
    s = oc.sammenlign_side(v, "m1")
    assert s["linjeantal"] == {"m1": 2, "abbyy": 2}
    assert [r["klasse"] for r in s["raekker"]] == ["enige", "modeller_mod_abbyy"]
    assert s["raekker"][1]["kategorier"] == ["kors"]
    assert s["parvis"]["m1~abbyy"]["afstand"] == 1


# ---------------------------------------------------------------- udgavevagt

def test_udgavevagt_fail_closed():
    sha = of.MODEL_TILLADTE_SIDER["daa:1948"]["sha256"]
    of.kontroller_udgave("daa:1948", sha, [516, 542])
    with pytest.raises(of.ForberedError, match="UDGAVE_IKKE_TILLADT"):
        of.kontroller_udgave("daa:9999", sha, [516])
    with pytest.raises(of.ForberedError, match="PDF_SHA_AFVIGER"):
        of.kontroller_udgave("daa:1948", "0" * 64, [516])
    with pytest.raises(of.ForberedError, match="SIDE_IKKE_TILLADT"):
        of.kontroller_udgave("daa:1948", sha, [515])
    with pytest.raises(of.ForberedError, match="SIDE_IKKE_TILLADT"):
        of.kontroller_udgave("daa:1948", sha, [])


def test_siderne_i_1929_er_dem_projektejeren_har_frigivet():
    """Decisions 2026-12-24: stamtavlen og bogens henvisninger og rettelser, intet andet."""
    t = of.MODEL_TILLADTE_SIDER["daa:1929"]
    assert sorted(t["sider"]) == [*range(499, 723), *range(879, 893)]
    of.kontroller_udgave("daa:1929", t["sha256"], [499, 722, 879, 892])
    for side in (498, 723, 878, 893):
        with pytest.raises(of.ForberedError, match="SIDE_IKKE_TILLADT"):
            of.kontroller_udgave("daa:1929", t["sha256"], [499, side])


def test_saml_grundlinjer_samler_delt_linje_og_genskaber_raekkefoelge():
    bokse = [
        {"tekst": "Første linje", "bbox": [100, 500, 600, 528]},
        {"tekst": "H a n s J e n s e n", "bbox": [170, 588, 600, 616]},
        {"tekst": "Søn:", "bbox": [135, 616, 190, 644]},
        {"tekst": "og Karen Olsen.", "bbox": [640, 588, 960, 616]},
    ]
    ud = of.saml_grundlinjer(bokse)
    assert [l["tekst"] for l in ud] == ["Første linje", "H a n s J e n s e n og Karen Olsen.", "Søn:"]
    assert ud[1]["bbox"] == [170, 588, 960, 616]


def test_klasse_form_ved_forskellig_markering():
    r = {"m1": "3. {spk:Ole} {sp:Hans}, f. 1801", "m2": "3. {sp:Ole Hans}, f. 1801",
         "abbyy": "3. O l e H a n s , f. 1801"}
    assert oc.klasse(r) == "form"
    assert oc.klasse({"m1": "{sp:Ole}  f.", "m2": "{sp:Ole} f.", "abbyy": "O l e f."}) == "enige"


def test_romertal():
    assert [oc.romertal(s) for s in ("I", "IV", "IX", "XII", "Q")] == [1, 4, 9, 12, None]


def test_fornuftstjek():
    linjer = ["Andet Slægtled.", "I.", "1. {sp:Ole}, f. 1801 † 1799.", "2. {sp:Bo}", "4. {sp:Ib}",
              "III.", "Tredje Slægtled.", "II.", "1. {sp:Hans}, f. 1820 † 1880.", None,
              "22. Marts 1801 i Lund.", "2. {sp:Kaj}"]
    assert oc.fornuftstjek(linjer) == [[], [], ["doed_foer_foedt"], [], ["nummer_spring"], ["romertal_spring"],
                                       [], [], [], [], [], []]


def test_parse_sider():
    assert of.parse_sider("3-5,9,4") == [3, 4, 5, 9]
    with pytest.raises(of.ForberedError):
        of.parse_sider("5-3")


@pytest.mark.parametrize("udgave,foerste,sidste", [
    ("daa:1997-99", 36, 498), ("daa:2000-02", 32, 342), ("daa:2003-05", 40, 406),
    ("daa:2006-08", 48, 454), ("daa:2009-11", 44, 457), ("daa:2012-14", 51, 481),
    ("daa:1997-99", 502, 515), ("daa:2000-02", 345, 354), ("daa:2003-05", 409, 422),
    ("daa:2006-08", 458, 470), ("daa:2009-11", 461, 469), ("daa:2012-14", 485, 493),
])
def test_kun_praesens_og_doedslister_er_frigivet_i_de_nyere_aarboeger(udgave, foerste, sidste):
    """decisions 2026-12-25 (#630): alle slægters præsenslister og dødslisterne; siderne lige før og efter afvises."""
    sha = of.MODEL_TILLADTE_SIDER[udgave]["sha256"]
    of.kontroller_udgave(udgave, sha, list(range(foerste, sidste + 1)))
    for side in (foerste - 1, sidste + 1):
        with pytest.raises(of.ForberedError, match="SIDE_IKKE_TILLADT"):
            of.kontroller_udgave(udgave, sha, [side])

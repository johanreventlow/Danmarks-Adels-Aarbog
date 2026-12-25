"""Tests for flok_til_clean.py.  Alle personer er opdigtede."""
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import flok_til_clean as fc
import presens_sammenlign as ps


def _p(adresse, tekst, foraelder=None):
    return {"linje": adresse[0], "adresse": adresse, "navn": tekst.split(",")[0], "tekst": tekst, "foraelder": foraelder}


POSTER = [
    _p("A.1.-.U", "Ole, f. 19. Febr. 1850 i Kbhvn. (B) † 3 Marts 1910 paa Prøvegaard; g. 4 Maj 1880 i Testby m. Ida Holm, f. 1 Jan. 1860."),
    _p("B.1.I.1", "Per, f. 2 Juni 1870 sst.", None),
    _p("A.2.I.1", "Bo, f. 5 Juli 1882 sst. † 9 Juli s. A.", "A.1.-.U"),
    _p("A.2.I.2", "Eva, f. 6 Aug. 1884 i Testby", "A.1.-.U"),
]
VIELSER = [{"adresse": "A.1.-.U", "nr": 1, "betegnelse": "Ida Holm",
            "tekst": "4 Maj 1880 i Testby m. Ida Holm, f. 1 Jan. 1860 (g. 2° 1912 m. Ib Lund, f. 7 Juli 1870 † 1930; skilt)."}]


def test_flok_bliver_til_stamtavleform_som_sammenligningen_laeser():
    ud = fc.byg(POSTER, VIELSER)
    assert [(p["linje"], p["nr"], p["nr_label"]) for p in ud] == [
        ("A", 1, "1(A.1.-.U)"), ("B", 1, "1(B.1.I.1)"), ("A", 2, "2(A.2.I.1)"), ("A", 3, "3(A.2.I.2)")]
    assert [p["koen"] for p in ud] == ["mand", "ukendt", "ukendt", "ukendt"]
    ole = {f["faktatype"]: (f["date_min"], f["sted"]) for f in ud[0]["facts"]}
    assert ole == {"fødsel": ("1850-02-19", "Kbhvn"), "død": ("1910-03-03", "Prøvegaard")}
    a = ud[0]["aegteskaber"][0]     # datoerne i parentesen er den næste mands
    assert (a["date_min"], a["sted"], a["skilt"], a["partner_foedsel"]["date_min"], a["partner_doed"]) == (
        "1880-05-04", "Testby", False, "1860-01-01", None)
    assert ud[2]["facts"][1]["date_min"] is None        # »s. A.« gættes ikke
    n = {x["id"]: x for x in ps.noder_af_stamtavle(ud, "x")}
    assert n["x#A-3(A.2.I.2)"]["foraelder"] == n["x#A-2(A.2.I.1)"]["foraelder"] == "x#A-1(A.1.-.U)"
    assert n["x#B-1(B.1.I.1)"]["foraelder"] is None
    assert ps._ens_sted("Kbhvn", "Kbh.")


def test_flok_med_hul_stopper(tmp_path):
    with pytest.raises(ValueError, match="BOERN_IKKE_FORTLOEBENDE"):
        fc.byg([POSTER[0], POSTER[2], _p("A.2.II.1", "Ib"), POSTER[3]], [])
    (tmp_path / "p").write_text(json.dumps(POSTER)), (tmp_path / "v").write_text(json.dumps(VIELSER))
    assert fc.main([str(tmp_path / "p"), str(tmp_path / "v"), "--ud", str(tmp_path / "ud.json")]) == 0

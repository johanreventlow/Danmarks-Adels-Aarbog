"""Stikprøvens sammenligning (tools/stikproeve/sammenlign.py) uden database.  Alle navne og datoer er opdigtede."""
import copy
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(REPO / "tools/stikproeve"))
import sammenlign as s  # noqa: E402

D = lambda a, b=None, raw="": {"min": a, "max": b or a, "raw": raw}
P = lambda navn, foedt=(), doed=(), koen="mand", levende=False: {"navn": navn, "koen": koen, "levende": levende, "foedt": list(foedt), "doed": list(doed)}
FACIT = {"id": "S001", "fornavne": "Prøve Carl", "koen": "m", "foraelder": {"navn": "Finn"}, "anden_foraelder": "Else Fiktiv", "foedt": "1700-01-02", "doed": "o. 1750",
         "vielser": [{"navn": "Anna von Opdigtet", "foedt": "1705", "doed": None, "boern": 2}, {"navn": "Lise Digt", "foedt": None, "doed": None, "boern": 1}],
         "boern": 3, "kan_vaere_nulevende": False}
DB = {"personer": [P("Prøve Carl von Slægt", [D("1700-01-02")], [D("1745-01-01", "1755-12-31", "o. 1750")])],
      "foraeldre": [{"id": 1, "navn": "Finn von Slægt"}, {"id": 2, "navn": "Else Fiktiv"}],
      "aegteskaber": [{"aegtefaelle": P("Anna Opdigtet", [D("1705-01-01", "1705-12-31")]), "boern": 2}, {"aegtefaelle": P("Lise Digt"), "boern": 1}]}


def fund(**db):
    return [(x[0], x[1]) for x in s.sammenlign(FACIT, {**copy.deepcopy(DB), **db}, [1])]


def test_ens_giver_ingen_forskel():
    assert fund() == []


def test_forkert_foraelder_og_moder():
    assert fund(foraeldre=[{"id": 9, "navn": "Finn von Slægt"}, {"id": 2, "navn": "Else Fiktiv"}]) == [("ALVORLIG", "forælder")]
    assert fund(foraeldre=[{"id": 1, "navn": "Finn"}, {"id": 3, "navn": "Karen Anden"}]) == [("ALVORLIG", "anden forælder")]
    assert fund(foraeldre=[]) == [("ALVORLIG", "forælder")]


def test_boern_i_forkert_aegteskab():
    bytte = copy.deepcopy(DB["aegteskaber"])
    bytte[0]["boern"], bytte[1]["boern"] = 1, 2
    assert fund(aegteskaber=bytte) == [("ALVORLIG", "børn i ægteskabet")] * 2


def test_manglende_og_ekstra_aegtefaelle():
    assert fund(aegteskaber=DB["aegteskaber"][:1]) == [("MANGLER", "ægtefælle"), ("ALVORLIG", "børn i alt")]
    assert ("ALVORLIG", "ægtefælle ikke i facit") in fund(aegteskaber=[*DB["aegteskaber"], {"aegtefaelle": P("Ny Person"), "boern": 0}])


def test_manglende_person():
    assert fund(personer=[]) == [("ALVORLIG", "person")]


@pytest.mark.parametrize("facit, db, ventet", [
    ("1700-01-02", [D("1700-01-02")], None), ("1700-01-02", [D("1700-01-03")], "ALVORLIG"), ("1700-01", [D("1700-01-01", "1700-01-31")], None),
    ("1700", [D("1700-01-01", "1701-12-31")], "ALVORLIG"), ("før 1700", [{"min": None, "max": "1699-12-31", "raw": "før 1700"}], None),
    ("1700", [], "MANGLER"), (None, [D("1700-01-01")], "ALVORLIG"), (None, [], None),
    ("før 1700", [{"min": "1700-01-01", "max": None, "raw": "efter 1700"}], "UAFKLARET"), ("før 1700", [D("1650-01-01", raw="1650")], "ALVORLIG"),
    ("1700 foråret", [D("1700-01-01", "1700-12-31", "1700")], "UAFKLARET"), ("1700", [D("1700-01-01", "1700-12-31", "o. 1700")], "UAFKLARET"),
    ("o. 1700", [D("1695-01-01", "1705-12-31", "omkr. 1700")], None), ("o. 1700", [D("1700-01-01", "1700-12-31", None)], "UAFKLARET")])
def test_dato(facit, db, ventet):
    assert s.dato(facit, db) == ventet


def test_en_der_kan_leve_maa_ikke_staa_som_doed():
    assert ("ALVORLIG", "levende") in [(x[0], x[1]) for x in s.sammenlign({**FACIT, "kan_vaere_nulevende": True}, DB, [1])]


def test_kun_forbindelser_ser_bort_fra_datoer_og_levende():
    uden = {**FACIT, "foedt": None, "doed": None, "kan_vaere_nulevende": None}
    assert s.sammenlign(uden, DB, [1], True) == []
    assert [x[1] for x in s.sammenlign(uden, {**DB, "foraeldre": []}, [1], True)] == ["forælder"]


def test_uden_foraelder_i_bogen():
    facit = {**FACIT, "foraelder": None, "anden_foraelder": None}
    assert [x[:2] for x in s.sammenlign(facit, DB, [])] == [("ALVORLIG", "forælder")]
    assert s.sammenlign(facit, {**DB, "foraeldre": []}, []) == []


def test_foraelder_som_adresse_eller_i_dele():
    assert s.foraelder_adresse("B.6.I.4/2") == "B.6.I.4/2"
    assert s.foraelder_adresse({"linje": "IV", "led": 1, "flok": "-", "nr": "-"}) == "IV.1.-.U"


def test_facit_i_det_offentlige_repo_afvises(capsys):
    assert s.main(["kopi", str(REPO / "docs"), "--bog", "x"]) == 1
    assert "STIKPROEVE_MAPPE" in capsys.readouterr().err


def test_ufuldstaendigt_facit_afvises(tmp_path, capsys):
    bog = tmp_path / "bog.json"
    bog.write_text("{}")
    (tmp_path / "facit.jsonl").write_text('{"id": "S001"}\n')
    (tmp_path / "udvalg.json").write_text('{"udvalg": [{"id": "S001"}, {"id": "S002"}]}')
    assert s.main(["kopi", str(tmp_path), "--bog", str(bog)]) == 1
    assert "STIKPROEVE_FACIT" in capsys.readouterr().err

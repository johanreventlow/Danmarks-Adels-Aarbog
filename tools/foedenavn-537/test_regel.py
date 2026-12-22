"""Tests for #537's fødenavn-regel og klik-ark. Alle navne er opdigtede."""
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from klikark import byg, html_ark, main  # noqa: E402
from regel import fornavne_foran, klassificer, slut_for  # noqa: E402

FORNAVNE = frozenset({"anna", "marie", "karl", "peter"})


@pytest.mark.parametrize("navn,gruppe,foedenavn", [
    ("Anna von Hesse", "partikel", "von Hesse"),
    ("Anna Marie de la Cour", "partikel", "de la Cour"),
    ("Anna Hansen", "to_ord", "Hansen"),
    ("Anna Hansen-Berg", "to_ord", "Hansen-Berg"),
    ("Anna Peter", "to_ord_fornavn", None),
    ("Anna Marie Hansen", "flere_ord", None),
    ("Anna von", "flere_ord", None),
    ("Anna Hansen til Egelund", "til_gods", None),
    ("Anna komtesse Hansen", "titelord", None),
    ("Hansen, Anna", "komma", None),
    ("Anna (Annette) Hansen", "tegn", None),
    ("Anna H. Hansen", "tegn", None),
    ("von Hesse", "partikel_foerst", None),
    ("Anna Hansen?", "tegn", None),
    ("Anna Hansen/Berg", "tegn", None),
    ("Anna »Mie«", "tegn", None),
    ("Anna von Hesse?", "tegn", None),
    ("Anna NN", "tegn", None),
    ("Anna O'Neill", "to_ord", "O'Neill"),
    ("Anna von Hesse født Berg", "mellemord", None),
    ("Anna Hansen kaldet Mie", "mellemord", None),
    ("Anna", "et_ord", None),
    ("", "et_ord", None),
])
def test_klassificer(navn, gruppe, foedenavn):
    u = klassificer(navn, FORNAVNE)
    assert (u.gruppe, u.foedenavn) == (gruppe, foedenavn)


def test_foedenavn_er_altid_navnets_hale():
    for navn in ("Anna von Hesse", "Karl Marie zu Altdorf", "Anna Hansen"):
        u = klassificer(navn, FORNAVNE)
        assert u.foedenavn and navn.endswith(" " + u.foedenavn)
        assert " ".join(u.ord[u.start:]) == u.foedenavn


@pytest.mark.parametrize("navn", ["Anna  von Hesse", "Anna von\u00a0Hesse", "Anna\tHansen"])
def test_usaedvanligt_mellemrum_gaar_til_klikarket(navn):
    # personsidens deling (endsWith(' ' + fødenavn)) ville ikke ramme et fødenavn med normaliseret mellemrum
    assert klassificer(navn, FORNAVNE).gruppe == "tegn"


@pytest.mark.parametrize("navn,slut", [
    ("Anna Hansen til Egelund", 2), ("Hansen, Anna", 1), ("Anna Hansen, f. Berg", 2), ("Anna Marie Hansen", 3),
])
def test_slut_for(navn, slut):
    assert slut_for(tuple(navn.split())) == slut


def test_fornavne_foran():
    assert fornavne_foran("Sophie Charlotte Hansen") == {"sophie", "charlotte"}
    assert fornavne_foran("Anna Marie von Hesse") == {"anna", "marie"}
    assert fornavne_foran("Anna Hansen") == {"anna"}


def test_mellemnavn_hos_anden_kandidat_er_fornavn():
    # »Charlotte« står foran efternavnet hos en anden kandidat → »Sophie Charlotte« går til klik-arket
    regel, _ = byg({"kandidater": [{"person_id": 1, "navn": "Sophie Charlotte"},
                                   {"person_id": 2, "navn": "Karen Charlotte Hansen"}]}, stikproeve=0)
    assert "1" not in regel["foedenavne"]


def test_versaler_i_partikel_og_fornavn():
    assert klassificer("Anna Von Hesse", FORNAVNE).foedenavn == "Von Hesse"
    assert klassificer("Anna MARIE", FORNAVNE).gruppe == "to_ord_fornavn"


DATA = {
    "kandidater": [
        {"person_id": 1, "navn": "Anna von Hesse", "levende": False},
        {"person_id": 2, "navn": "Bodil Hansen", "levende": False},
        {"person_id": 3, "navn": "Cecilie Bodil", "levende": True},   # »Bodil« er første ord hos 2 → fornavn
        {"person_id": 4, "navn": "Dorte Marie Jensen", "levende": False},
        {"person_id": 5, "navn": "Else", "levende": False},
    ],
    "fornavne_navne": ["Karl Peter"],
}


def test_byg_regel_og_raekker():
    regel, raekker = byg(DATA, stikproeve=1)
    assert regel["foedenavne"] == {"1": "von Hesse", "2": "Hansen"}
    assert regel["optaelling"] == {"et_ord": 1, "flere_ord": 1, "partikel": 1, "to_ord": 1, "to_ord_fornavn": 1}
    assert [r["stikproeve"] for r in raekker if r.get("stikproeve")] == [True]
    assert raekker[0]["id"] in {"1", "2"}
    assert [r["id"] for r in raekker[1:]] == ["3", "4"]  # klik-grupperne i fast rækkefølge; et_ord udelades
    assert raekker[1]["levende"] is True


def test_html_ark_uden_netvaerk_og_escapet():
    _, raekker = byg({"kandidater": [{"person_id": 9, "navn": "Anna </script> Hansen"}]}, stikproeve=0)
    html = html_ark(raekker)
    assert '"</script>"' not in html and '"<\\/script>"' in html
    assert "http://" not in html and "https://" not in html


def test_main_afviser_ud_i_repo(tmp_path):
    inp = tmp_path / "k.json"
    inp.write_text(json.dumps(DATA), encoding="utf-8")
    assert main(["--input", str(inp), "--ud", str(Path(__file__).resolve().parent)]) == 2
    assert main(["--input", str(Path(__file__).resolve()), "--ud", str(tmp_path / "x")]) == 2
    assert main(["--input", str(inp), "--ud", str(tmp_path / "ud")]) == 0
    assert json.loads((tmp_path / "ud" / "537-regel.json").read_text())["foedenavne"]["2"] == "Hansen"
    assert (tmp_path / "ud" / "537-klikark.html").exists()

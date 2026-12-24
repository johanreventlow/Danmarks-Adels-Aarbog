"""Tests for kildetekst_af_ocr.py — kun opdigtede personer (repoet er offentligt)."""
from __future__ import annotations

import copy
import json

import pytest

import kildetekst_af_ocr as ko
from segment_flok import segmenter
from test_segment_flok import TEKST


@pytest.fixture()
def omformet():
    r = ko.omform(TEKST)
    return r, ko.postspaend(r, segmenter(TEKST)["poster"])


def test_kun_markeringer_forsvinder(omformet):
    r, _ = omformet
    assert "{" not in r["tekst"] and "**" not in r["tekst"] and "#side" not in r["tekst"] and "#hoved" not in r["tekst"]
    assert "2. Per Bo til Testgaard, f. 1640 (fejres\n21. Marts 1641) † 1699." in r["tekst"]
    assert "Børn: Tred-\nje Slægtled II." in r["tekst"]                # orddelingen står, som den er trykt
    assert r["sidekort"] == {10: "1", 11: "2", 12: None, 13: "3", 14: "4"}


def test_planche_beholder_sin_side_men_ikke_billedteksten(omformet):
    r, _ = omformet
    assert "### PAGE 12 ###\n### PAGE 13 ###\n" in r["tekst"] and r["udeladte_linjer"] == 1


def test_hvert_tegn_kan_foeres_tilbage(omformet):
    r, poster = omformet
    assert ko.kontroller(TEKST, r, poster) == []
    fra_kilden = {til + i: fra + i for til, fra, antal in r["loeb"] for i in range(antal)}
    for position, tegn in enumerate(r["tekst"]):
        if position in fra_kilden:
            assert TEKST[fra_kilden[position]] == tegn
    assert sorted(fra_kilden.values()) == list(fra_kilden.values())


def test_post_over_en_planche_findes_paa_de_rigtige_sider():
    tekst = TEKST.replace("Per Prøve\n#pdfside 13\n#hoved Prøveslægten.\nTredje",
                          "Per Prøve\n#pdfside 13\n#hoved Prøveslægten.\nfortsat tekst.\nTredje")
    r = ko.omform(tekst)
    poster = ko.postspaend(r, segmenter(tekst)["poster"])
    per = next(p for p in poster if p["adresse"] == "A.2.-.2")
    assert per["pdfsider"] == [11, 13] and per["raw_text"].endswith("Slægtled II. fortsat tekst.")
    assert ko.kontroller(tekst, r, poster) == []


def test_kontrollen_finder_fejl(omformet):
    r, poster = omformet
    for aendr, kode in [
        (lambda r, p: r["loeb"][3].__setitem__(1, r["loeb"][3][1] + 1), "LOEB"),
        (lambda r, p: r["loeb"].pop(3), "TEGN_UDEN_KILDE"),
        (lambda r, p: p[2].__setitem__("raw_text", "noget andet"), "IKKE_FUNDET"),
        (lambda r, p: p[2].__setitem__("char_from", p[2]["char_from"] + 1), "SPAEND"),
        (lambda r, p: p[2].__setitem__("pdfsider", [12, 12]), "SIDER"),
        (lambda r, p: p.reverse(), "IKKE_FUNDET"),
    ]:
        r2, p2 = copy.deepcopy(r), copy.deepcopy(poster)
        aendr(r2, p2)
        assert any(f.startswith(kode) for f in ko.kontroller(TEKST, r2, p2)), kode


def test_tabte_tegn_opdages(monkeypatch):
    rigtig = ko._tegn
    monkeypatch.setattr(ko, "_tegn", lambda linje: [i for i in rigtig(linje) if not linje[i].isdigit()])
    r = ko.omform(TEKST)
    assert any(f.startswith("TABT_TEGN") for f in ko.kontroller(TEKST, r, []))


def test_tekstside_uden_sidefod_stopper(tmp_path, capsys):
    kilde = tmp_path / "t.txt"
    kilde.write_text(TEKST.replace("#side 2\n", ""), encoding="utf-8")
    assert ko.main([str(kilde), "--ud-mappe", str(tmp_path)]) == 1
    assert "ULAEST" in capsys.readouterr().err and not (tmp_path / "kildetekst.txt").exists()


def test_ekstra_poster_fra_indledningen(tmp_path, capsys):
    kilde, ekstra = tmp_path / "t.txt", tmp_path / "e.json"
    kilde.write_text(TEKST, encoding="utf-8")
    ekstra.write_text(json.dumps({"poster": [{"adresse": "I.1", "linjenumre": [3, 3], "pdfsider": [10]}]}), encoding="utf-8")
    assert ko.main([str(kilde), "--ekstra", str(ekstra), "--ud-mappe", str(tmp_path)]) == 0
    assert json.loads(capsys.readouterr().out)["poster"] == 9
    assert json.loads((tmp_path / "kildetekst.json").read_text(encoding="utf-8"))["poster"][0]["raw_text"] == "Indledning om slægten."


@pytest.mark.parametrize("gammel,ny", [
    ("{sp:Karen}", "{sp:Karen"), ("{sp:Karen}", "Karen}"), ("{sp:Karen}", "{ny:Karen}"),
    ("#side 2\n", "#side 2\n#note Karen\n"), ("#side 2\n", "#side 2\n#side 3\n"),
    ("#pdfside 13", "#pdfside 11"), ("#pdfside 10\n", "tekst\n#pdfside 10\n"), ("#side 1\n", "### PAGE 9 ###\n#side 1\n"),
])
def test_ukendt_format_stopper(gammel, ny):
    assert gammel in TEKST
    with pytest.raises(ko.OmformFejl):
        ko.omform(TEKST.replace(gammel, ny, 1))


def test_cli(tmp_path, capsys):
    kilde, facit = tmp_path / "t.txt", tmp_path / "f.json"
    kilde.write_text(TEKST, encoding="utf-8")
    assert ko.main([str(kilde), "--ud-mappe", str(tmp_path)]) == 0
    out = capsys.readouterr().out
    assert "Karen" not in out and json.loads(out)["poster"] == 8
    assert all((tmp_path / n).stat().st_mode & 0o777 == 0o600 for n in ("kildetekst.txt", "kildetekst.json"))
    facit.write_text(out, encoding="utf-8")
    assert ko.main([str(kilde), "--facit", str(facit)]) == 0
    facit.write_text("{}", encoding="utf-8")
    assert ko.main([str(kilde), "--facit", str(facit)]) == 1


DELT = """#pdfside 1
#side 1
{sp:Per}, gift m. Do-
rothea Prøve, Land- og Hofdame i Kronborg-
Test; Konferens-
og Landraad, holsten-
gottorpsk Kammer-
#pdfside 2
#pdfside 3
#hoved Prøve
#side 3
herre i Test-
gaard-
by; 1612-
13 i Byen.
"""


def test_orddeling_samles_kun_naar_det_vaelges():
    assert "Do-\nrothea" in ko.omform(DELT)["tekst"] and "samlede_orddelinger" not in ko.omform(DELT)
    r = ko.omform(DELT, behold_bindestreg=["holsten-gottorpsk"])
    post = [{"adresse": "X", "linjenumre": [3, 15], "pdfsider": [1, 2, 3]}]
    raw = ko.postspaend(r, post)[0]["raw_text"]
    assert raw == ("Per, gift m. Dorothea Prøve, Land- og Hofdame i Kronborg-Test; Konferens- og Landraad, "
                   "holsten-gottorpsk Kammerherre i Testgaardby; 1612-13 i Byen.")
    assert [DELT[i] for i in r["samlede_orddelinger"]] == ["-"] * 4
    assert "Kammerherre\n### PAGE 2 ###\n### PAGE 3 ###\n i Testgaardby;" in r["tekst"]
    assert ko.kontroller(DELT, r, ko.postspaend(r, post)) == []


def test_en_anden_udeladt_bindestreg_opdages():
    r = ko.omform(DELT, behold_bindestreg=[])
    midt = DELT.index("Land-") + 4
    r["samlede_orddelinger"].append(midt)
    assert any(f.startswith("ORDDELING") for f in ko.kontroller(DELT, r, []))
    r = ko.omform(DELT, behold_bindestreg=[])
    r["samlede_orddelinger"].pop()
    assert any(f.startswith("TABT_TEGN") for f in ko.kontroller(DELT, r, []))


def test_cli_med_orddeling(tmp_path, capsys):
    kilde, ord_ = tmp_path / "t.txt", tmp_path / "o.json"
    kilde.write_text(TEKST, encoding="utf-8")
    ord_.write_text('{"behold_bindestreg": []}', encoding="utf-8")
    assert ko.main([str(kilde), "--saml-orddeling", str(ord_), "--ud-mappe", str(tmp_path)]) == 0
    assert json.loads(capsys.readouterr().out)["samlede_orddelinger"] == 1
    assert "Tredje\n Slægtled II." in (tmp_path / "kildetekst.txt").read_text(encoding="utf-8")


def test_post_der_ender_med_et_delt_ord():
    tekst = "#pdfside 1\n#side 1\nPer, død i Prøve-\nstad.\nEn ny linje.\n"
    r = ko.omform(tekst, behold_bindestreg=[])
    poster = ko.postspaend(r, [{"adresse": "X", "linjenumre": [3, 4], "pdfsider": [1]}])
    assert poster[0]["raw_text"] == "Per, død i Prøvestad." and ko.kontroller(tekst, r, poster) == []

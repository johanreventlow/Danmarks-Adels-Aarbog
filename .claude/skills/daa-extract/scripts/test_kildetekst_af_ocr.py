"""Tests for kildetekst_af_ocr.py — kun opdigtede personer (repoet er offentligt)."""
from __future__ import annotations

import copy
import json

import pytest

import kildetekst_af_ocr as ko
from segment_flok import segmenter
from test_segment_flok import RETTELSER_FORTL, TEKST, TEKST_FORTL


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


DELT_POST = [{"adresse": "X", "linjenumre": [3, 15], "pdfsider": [1, 2, 3]}]


def _delt(linjer, *poster, behold=()):
    tekst = "#pdfside 1\n#side 1\n" + linjer
    poster = [{"adresse": str(n), "linjenumre": list(p), "pdfsider": [1]} for n, p in enumerate(poster)]
    r = ko.omform(tekst, behold_bindestreg=list(behold), poster=poster)
    ud = ko.postspaend(r, poster)
    return tekst, r, ud, ko.kontroller(tekst, r, ud)


def test_cli_med_fortloebende_form_og_rettelser(tmp_path, capsys):
    kilde, ret = tmp_path / "t.txt", tmp_path / "r.json"
    kilde.write_text(TEKST_FORTL, encoding="utf-8")
    ret.write_text(json.dumps(RETTELSER_FORTL), encoding="utf-8")
    assert ko.main([str(kilde), "--form", "fortloebende", "--rettelser", str(ret)]) == 0
    assert json.loads(capsys.readouterr().out)["poster"] == 12
    ret.write_text(json.dumps({"uden_flok": ["I.1.-.U"]}), encoding="utf-8")
    with pytest.raises(ValueError, match="RETTELSE_UDEN_MAAL"):
        ko.main([str(kilde), "--form", "fortloebende", "--rettelser", str(ret)])


def test_orddeling_samles_kun_naar_det_vaelges():
    assert "Do-\nrothea" in ko.omform(DELT)["tekst"] and "samlede_orddelinger" not in ko.omform(DELT)
    r = ko.omform(DELT, behold_bindestreg=["holsten-gottorpsk"], poster=DELT_POST)
    raw = ko.postspaend(r, DELT_POST)[0]["raw_text"]
    assert raw == ("Per, gift m. Dorothea Prøve, Land- og Hofdame i Kronborg-Test; Konferens- og Landraad, "
                   "holsten-gottorpsk Kammerherre i Testgaardby; 1612-13 i Byen.")
    assert [DELT[i] for i in r["samlede_orddelinger"]] == ["-"] * 4
    assert "Kammerherre\n### PAGE 2 ###\n### PAGE 3 ###\n i Testgaardby;" in r["tekst"]
    assert ko.kontroller(DELT, r, ko.postspaend(r, DELT_POST)) == []
    with pytest.raises(ko.OmformFejl, match="ORDDELING_UDEN_POSTER"):
        ko.omform(DELT, behold_bindestreg=[])


@pytest.mark.parametrize("linjer, spaend, tekster", [
    ("Ib, Kaptajn 1672-\naf andet Ægteskab:\n", [(3, 3)], ["Ib, Kaptajn 1672-"]),
    ("Ib, i Prøve-\naf andet Ægteskab:\n", [(3, 3)], ["Ib, i Prøve-"]),
    ("Ib, i Prøve-\nAnden Test.\n", [(3, 3), (4, 4)], ["Ib, i Prøve-", "Anden Test."]),
    ("1. Bo, 1922-\n2. Ib Prøve.\n", [(3, 3), (4, 4)], ["1. Bo, 1922-", "2. Ib Prøve."]),
    ("Ib, i Kronborg-\nTest.\nNy linje.\n", [(3, 4)], ["Ib, i Kronborg-Test."]),
    ("Ib, Kaptajn 1612-\ngift.\n", [(3, 4)], ["Ib, Kaptajn 1612- gift."]),
    ("Ib, Konferens-\nu. Hofraad.\n", [(3, 4)], ["Ib, Konferens- u. Hofraad."]),
    ("Ib, i Do{sp:-}\nrothea.\n", [(3, 4)], ["Ib, i Dorothea."]),
    ("Ib, i Prøve-\n{k:af andet Ægteskab:}\n", [(3, 4)], ["Ib, i Prøve- af andet Ægteskab:"]),
    ("Ib, {sp:Ka-}\n{k:ro-}\n**{sp:line}** Test.\n", [(3, 5)], ["Ib, Karoline Test."]),
])
def test_graenser_og_regel(linjer, spaend, tekster):
    _, _, poster, fejl = _delt(linjer, *spaend)
    assert [p["raw_text"] for p in poster] == tekster and fejl == []


@pytest.mark.parametrize("planche", ["", "#pdfside 2\n"])
def test_sidste_ord_alene_paa_naeste_side(planche):
    side = 3 if planche else 2
    tekst = f"#pdfside 1\n#side 1\nPer, død i Prøve-\n{planche}#pdfside {side}\n#side 2\nstad.\nNy linje.\n"
    poster = [{"adresse": "X", "linjenumre": [3, 6 + bool(planche)], "pdfsider": [1, side]}]
    r = ko.omform(tekst, behold_bindestreg=[], poster=poster)
    ud = ko.postspaend(r, poster)
    assert ud[0]["raw_text"] == "Per, død i Prøvestad." and ud[0]["pdfsider"] == [1, 1]
    assert ko.kontroller(tekst, r, ud) == []


@pytest.mark.parametrize("overskrift", ["**Stamtavle.**", "II.", "Tredje Slægtled.", "{k:af første Ægteskab med N. N.:}"])
def test_en_overskrift_uden_for_posterne_er_uroert(overskrift):
    _, r, _, fejl = _delt(f"Slægten er fra Prøve-\n{overskrift}\n1. Ib.\n", (5, 5))
    ren = overskrift.strip("*").removeprefix("{k:").removesuffix("}")
    assert f"Prøve-\n{ren}\n" in r["tekst"] and fejl == []


@pytest.mark.parametrize("titel", ["**Prøveslægten.**", "{k:Børn af første Ægteskab:}", "{sp:Den uddøde Linje}", "A."])
def test_prosa_samles_ikke_med_en_titel(titel):
    _, r, _, fejl = _delt(f"Slægten er fra Prøve-\n{titel}\n1. Ib.\n", (5, 5))
    assert "fra Prøve-\n" in r["tekst"] and fejl == []


@pytest.mark.parametrize("linjer, ventet", [("Ib. Søn: Tred-\nje Slægtled.\n", "Ib. Søn: Tredje Slægtled."),
                                            ("Ib. Børn: An-\ndet Slægtled\nI.\n", "Ib. Børn: Andet Slægtled I.")])
def test_en_delt_henvisning_til_et_led_samles(linjer, ventet):
    _, _, ud, fejl = _delt(linjer, (3, 2 + linjer.count("\n")))
    assert ud[0]["raw_text"] == ventet and fejl == []


@pytest.mark.parametrize("regel", [lambda *a: False, lambda b, s: True])
def test_kontrollen_ser_forkert_bindestreg(monkeypatch, regel):
    """Stregen bliver altid stående, eller den udelades altid: postens tekst er ikke den, linjerne giver."""
    tekst = "#pdfside 1\n#side 1\nIb, Do-\nrothea og Slesvig-\nHolsten.\n"
    poster = [{"adresse": "X", "linjenumre": [3, 5], "pdfsider": [1]}]
    monkeypatch.setattr(ko, "_er_orddeling", regel)
    r = ko.omform(tekst, behold_bindestreg=[], poster=poster)
    assert "ORDDELING_UVENTET X" in ko.kontroller(tekst, r, ko.postspaend(r, poster))


def test_kontrollen_ser_ord_der_ikke_blev_samlet_og_tabt_ordliste(monkeypatch):
    tekst = "#pdfside 1\n#side 1\nIb, holsten-\ngottorpsk.\n"
    poster = [{"adresse": "X", "linjenumre": [3, 4], "pdfsider": [1]}]
    r = ko.omform(tekst, behold_bindestreg=["holsten-gottorpsk"], poster=poster)
    assert ko.postspaend(r, poster)[0]["raw_text"] == "Ib, holsten-gottorpsk." and ko.kontroller(tekst, r, ko.postspaend(r, poster)) == []
    assert ko.kontroller(tekst, {**r, "behold_bindestreg": []}, ko.postspaend(r, poster)) == ["ORDDELING_UVENTET X"]
    monkeypatch.setattr(ko, "_deling", lambda *a: None)
    r = ko.omform(tekst, behold_bindestreg=[], poster=poster)
    assert ko.kontroller(tekst, r, ko.postspaend(r, poster)) == ["ORDDELING_UVENTET X"]


def test_en_overskrift_over_to_linjer_samles():
    _, r, _, fejl = _delt("{k:af første Ægteskab med Jo-}\n{k:hanne Prøve:}\n**Greve Prøve-**\n**Tests Børn**\n1. Ib.\n", (7, 7))
    assert "med Johanne\n Prøve:\nGreve Prøve-Tests\n Børn\n" in r["tekst"] and fejl == []


def test_tekst_fra_naboen_opdages_uden_reglens_hjaelp():
    """Som om reglen ikke kendte postgrænserne: kontrollen skal selv se, at posten har fået overskriftens ord."""
    tekst = "#pdfside 1\n#side 1\nIb, i Prøve-\naf andet Ægteskab:\n"
    poster = [{"adresse": "X", "linjenumre": [3, 3], "pdfsider": [1]}]
    r = ko.omform(tekst, behold_bindestreg=[], poster=[{"linjenumre": [3, 4]}])
    ud = ko.postspaend(r, poster)
    assert ud[0]["raw_text"] == "Ib, i Prøveaf" and ko.kontroller(tekst, r, ud) == ["ORDDELING_UVENTET X", "FREMMED_TEKST X"]


def _af_kilde(tekst, positioner, udeladt):
    """Et resultat, hvor tegnene står i den givne orden, så kun rækkefølgekontrollen kan se fejlen."""
    ud, loeb = "### PAGE 1 ###\n", []
    for i in positioner:
        loeb.append([len(ud), i, 1])
        ud += tekst[i]
    return {"tekst": ud, "loeb": loeb, "sidekort": {1: "1"}, "linjespan": {3: (0, 0), 4: (0, 0)}, "samlede_orddelinger": udeladt}


@pytest.mark.parametrize("linjer", ["Slesvig-\nHolsten x\n", "1612-\n13 x\n", "Konferens-\nog x\n", "Do-\nrothea x\n"])
@pytest.mark.parametrize("skade", ["udeladt", "ikke_flyttet", "staar_endnu", "ombyttet", "dubleret", "tabt_linjeskift"])
def test_kontrollen_regner_reglen_efter(linjer, skade):
    tekst = "#pdfside 1\n#side 1\n" + linjer
    a = tekst.index(linjer)
    streg, skift, mellemrum, slut = a + linjer.index("-"), a + linjer.index("\n"), a + linjer.index(" "), len(tekst)
    foer, ordet, rest = list(range(a, streg)), list(range(skift + 1, mellemrum)), list(range(mellemrum, slut))
    ok_udeladt = linjer.startswith("Do")
    positioner, udeladt = {
        "udeladt": (foer + ordet + [skift] + rest, [streg]),
        "ikke_flyttet": (foer + [skift] + ordet + rest, [streg]),
        "staar_endnu": (foer + [streg] + ordet + [skift] + rest, [streg]),
        "ombyttet": (foer[1::-1] + foer[2:] + [streg] + ordet + [skift] + rest, []),
        "dubleret": (foer + foer[-1:] + [streg] + ordet + [skift] + rest, []),
        "tabt_linjeskift": (foer + [streg] + ordet + rest, []),
    }[skade]
    fejl = ko.kontroller(tekst, _af_kilde(tekst, positioner, udeladt), [])
    assert (fejl == []) == (skade == "udeladt" and ok_udeladt), fejl


@pytest.mark.parametrize("linjer, flyttet, streg_med, behold", [
    ("Do-\nrothea x\n", 3, False, []),                                  # linjeskiftet midt i ordet
    ("Konferens-\nog x\n", 1, False, []),
    ("Konferens-\nog x\n", 2, True, []),                                # samlet, hvor reglen siger nej
    ("1922-\nAnden x\n", 5, True, []),
    ("holsten-\ngottorpsk x\n", 9, False, ["holsten-gottorpsk"]),       # listens ord mistede bindestregen
])
def test_halvt_flyttet_ord_opdages(linjer, flyttet, streg_med, behold):
    tekst = "#pdfside 1\n#side 1\n" + linjer
    a = tekst.index(linjer)
    streg, skift = a + linjer.index("-"), a + linjer.index("\n")
    positioner = [*range(a, streg), *([streg] if streg_med else []), *range(skift + 1, skift + 1 + flyttet), skift,
                  *range(skift + 1 + flyttet, len(tekst))]
    r = {**_af_kilde(tekst, positioner, [] if streg_med else [streg]), "behold_bindestreg": behold}
    assert ko.kontroller(tekst, r, []) != []


def test_ord_flyttet_uden_bindestreg_opdages():
    tekst = "#pdfside 1\n#side 1\nPer i\nByen x\n"
    a, skift = tekst.index("Per"), tekst.index("i\n") + 1
    positioner = [*range(a, skift), *range(skift + 1, skift + 5), skift, *range(skift + 5, len(tekst))]
    assert ko.kontroller(tekst, _af_kilde(tekst, positioner, []), []) == [f"LINJESKIFT {skift}"]


def test_cli_med_orddeling(tmp_path, capsys):
    kilde, ord_ = tmp_path / "t.txt", tmp_path / "o.json"
    kilde.write_text(TEKST, encoding="utf-8")
    ord_.write_text('{"behold_bindestreg": []}', encoding="utf-8")
    assert ko.main([str(kilde), "--saml-orddeling", str(ord_), "--ud-mappe", str(tmp_path)]) == 0
    assert json.loads(capsys.readouterr().out)["samlede_orddelinger"] == 1
    assert "Tredje\n Slægtled II." in (tmp_path / "kildetekst.txt").read_text(encoding="utf-8")


def test_post_der_ender_med_et_delt_ord():
    _, _, poster, fejl = _delt("Per, død i Prøve-\nstad.\nEn ny linje.\n", (3, 4))
    assert poster[0]["raw_text"] == "Per, død i Prøvestad." and fejl == []

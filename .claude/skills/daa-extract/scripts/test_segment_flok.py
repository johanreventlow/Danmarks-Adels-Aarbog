"""Tests for segment_flok.py — kun opdigtede personer og datoer (repoet er offentligt)."""
from __future__ import annotations

import json

import pytest

import segment_flok as sf

TEKST = """#pdfside 10
**Prøveslægten.**
Indledning om slægten.
#side 1

#pdfside 11
**Stamtavle.**
**A.**
{sp:Den uddøde Linje}
Første Slægtled.
{sp:Ole Prøve} til Testgaard † 1650; g. m. Ane Eksempel (F.:
Bo E.) † 1660. — Børn:
1—2.
Andet Slægtled.
1. {sp:Karen}, g. m. Jens Vidne † 1700.
2. {sp:Per} {spk:Bo} til Testgaard, f. 1640 (fejres
21. Marts 1641) † 1699. Gift 1670 m. Else Fiktiv † 1710. — Børn: Tred-
je Slægtled II.
#side 2

#pdfside 12
Per Prøve
#pdfside 13
#hoved Prøveslægten.
Tredje Slægtled.
II.
**Per Bo Prøves Børn**
{k:af første Ægteskab med Else Fiktiv:}
1. en Datter, g. m. Kaptajn Test.
2. {sp:Ib}, f. 1672 † 1673.
{k:af andet Ægteskab med Ida Opdigtet:}
2. {sp:Bo}, f. 1680 † 1681.
#side 3

#pdfside 14
**Stamrække.**
**B.**
(Se S. 1).
Første Slægtled.
{sp:Ejler Prøve}, f. 1870 i Testby; g. 1900 m. Eva Digt, f. 1875 † 1946.
[Testby.] — Søn:
Andet Slægtled.
{sp:Finn}, f. 3 Maj 1910 i Testby. [Prøvestad.]
#side 4
"""


def test_poster_floks_og_adresser():
    r = sf.segmenter(TEKST)
    assert r["ulaeste"] == []
    assert [p["adresse"] for p in r["poster"]] == [
        "A.1.-.U", "A.2.-.1", "A.2.-.2", "A.3.II.1", "A.3.II.2", "A.3.II.2/2", "B.1.-.U", "B.2.-.U"]
    assert [p["navn"] for p in r["poster"]] == [
        "Ole Prøve", "Karen", "Per Bo", "en Datter", "Ib", "Bo", "Ejler Prøve", "Finn"]
    assert r["rapport"]["dubletter"] == ["A.3.II.2"]
    assert r["rapport"]["planchesider"] == [12]


def test_ordenstal_i_prosa_er_ikke_en_post_og_orddeling_samles():
    per = sf.segmenter(TEKST)["poster"][2]
    assert "21. Marts 1641" in per["tekst"] and "Børn: Tredje Slægtled II." in per["tekst"]
    assert per["pdfsider"] == [11] and per["sider"] == ["2"]


def test_aegteskab_foelger_barnet():
    r = sf.segmenter(TEKST)
    assert [p["aegteskab"] for p in r["poster"][3:6]] == [
        "af første Ægteskab med Else Fiktiv:", "af første Ægteskab med Else Fiktiv:",
        "af andet Ægteskab med Ida Opdigtet:"]


def test_hver_flok_har_en_foraelder():
    r = sf.segmenter(TEKST)
    assert r["rapport"]["floks_uden_foraelder"] == [] and r["rapport"]["henvisninger_uden_flok"] == []
    assert {p["adresse"]: p["foraelder"] for p in r["poster"]} == {
        "A.1.-.U": None, "A.2.-.1": "A.1.-.U", "A.2.-.2": "A.1.-.U", "A.3.II.1": "A.2.-.2",
        "A.3.II.2": "A.2.-.2", "A.3.II.2/2": "A.2.-.2", "B.1.-.U": None, "B.2.-.U": "B.1.-.U"}


def test_brudt_henvisning_opdages():
    r = sf.segmenter(TEKST.replace("je Slægtled II.", "je Slægtled III."))
    assert r["rapport"]["floks_uden_foraelder"] == ["A.3.II"]
    assert r["rapport"]["henvisninger_uden_flok"] == ["A.2.-.2"]


@pytest.mark.parametrize("gammel,ny", [
    ("Andet Slægtled.\n1.", "Andet Slægtled.\nUventet linje\n1."),   # tekst uden post
    ("Tredje Slægtled.", "Trejde Slægtled."),                      # ukendt ordenstal
    ("2. {sp:Per}", "4. {sp:Per}"),                                 # spring i numrene
    ("**B.**", "**Beta.**"),                                          # ukendt overskrift
])
def test_ukendt_form_er_ulaest(gammel, ny):
    assert gammel in TEKST
    assert sf.segmenter(TEKST.replace(gammel, ny))["ulaeste"]


@pytest.mark.parametrize("gammel,ny", [
    ("II.\n**Per", "I.\nII.\n**Per"),                              # flok uden poster
    ("Else Fiktiv † 1710.", "Else Fiktiv † 1710.\n#note Eva † 1950\n"),  # ukendt markering i en post
    ("#side 2\n", ""),                                               # tekstside uden sidefod er ikke en planche
    ("#side 3\n", "#side \n"),
])
def test_skjult_tab_er_ulaest(gammel, ny):
    assert gammel in TEKST
    assert sf.segmenter(TEKST.replace(gammel, ny))["ulaeste"]


@pytest.mark.parametrize("linje", [
    "3. et dødfødt Barn.", "3, {sp:Bo}, f. 1682.", "3—4. to Døtre.", "3.", "3. Bo, f. 1682.",
    "3 {sp:Bo}, f. 1682.", "3) {sp:Bo}, f. 1682.", " 3. {sp:Bo}, f. 1682.", "{sp:Siv}, f. 1682.", "{k:af tredje Ægteskab med Eva}",
])
def test_linje_der_ligner_en_post_meldes(linje):
    foer = sf.segmenter(TEKST)["rapport"]["mulige_poststarter"]
    r = sf.segmenter(TEKST.replace("f. 1680 † 1681.\n", f"f. 1680 † 1681.\n{linje}\n"))
    assert len(r["rapport"]["mulige_poststarter"]) == len(foer) + 1


def test_krydshenvisninger_meldes():
    r = sf.segmenter(TEKST.replace("[Prøvestad.]", "[Prøvestad.] — se videre\nS. 2."))
    assert r["rapport"]["krydshenvisninger"] == ["linje B", "B.2.-.U"]


@pytest.mark.parametrize("tekst,status", [
    ("Per, f. 1640 † 1699. Gift 1670 m. Else † 1710.", "doed_i_bogen"),
    ("Per, dødfødt 1702.", "doed_i_bogen"),
    ("Karen, g. m. Jens † 1700.", "uden_eget_aarstal"),
    ("Karen, g. 1690 m. Jens, f. 1650 † 1700.", "uden_eget_aarstal"),
    ("en Datter, g. m. Kaptajn Test.", "uden_eget_aarstal"),
    ("Ejler, f. 1870 i Testby; g. 1900 m. Eva, f. 1875 † 1946. [Testby.]", "foedt_senest_graense"),
    ("Finn, f. 3 Maj 1910 i Testby. [Prøvestad.]", "mulig_nulevende"),
    ("Ida, f. 1906.", "foedt_senest_graense"),
    ("Ida, f. 1907.", "mulig_nulevende"),
    ("Ida, 1920 Student.", "uden_eget_aarstal"),
    ("Per, f. 1920; gift 1945 m. Eva † 1946.", "mulig_nulevende"),
    ("Per, f. 1920; g.m. Eva † 1946.", "mulig_nulevende"),
    ("Per, f. 1920; viet 1945 til Eva † 1946.", "mulig_nulevende"),
    ("Per, f. 1920 (Forældre: Bo † 1930).", "mulig_nulevende"),
    ("Per, f. i Testby, 1903 Student.", "uden_eget_aarstal"),
    ("Per, f. 1920 (Tvillingbroder † 1921).", "mulig_nulevende"),
    ("Per, f. 1920, 1945 Amtmand—†.", "mulig_nulevende"),
    ("Per, f. efter 1900.", "uden_eget_aarstal"),
    *((f"Per, f. {t}.", "uden_eget_aarstal") for t in ("tidligst 1900", "Tidligst 1900", "1900-10", "1900—10", "1905/06", "1905?", "1905 (?)", 
                                                      "1900 ell. senere", "siden 1900", "ikke før 1900", "i 1900'erne", "1900, rettere 1930", "i By omkr. 1905", "o. 1905", "O. 1905", "omtr. 1905", "circa 1905", "Ca. 1905", "c. 1897", "1905 (formentlig)", 
                                                      "vistnok 1905", "1905 eller senere")),
    # Et usikkert årstal efter grænsen: personen kan leve, og intet andet må afgøre det.
    *((f"Per, f. {t}.", "mulig_nulevende") for t in ("1905 el. 1915", "1900 (rettere 1930)", "1905 (Aar 1908)", "1905 (vist (el. 1908))", "mellem 1900 og 1915", "i det 1900 opførte Hus 1925",
                                                    "1930 i Prøveby (?)", "1905 (F.: Bo Prøve) (rettere 1935)", "1905 i Prøveby (rettere 1935, g. m. Else)", "1905 i Prøveby (rettere 1935")),
    ("Per, f. efter 1900, Broder til Bo, f. 1890.", "uden_eget_aarstal"),        # den næste »f.« er en andens
    ("Per, f. o. 1550.", "foedt_senest_graense"),
    *((f"Per, f. {t}.", "foedt_senest_graense") for t in ("før 1700", "1850 smst", "7. Juni 1850, indskr. 1868 i Prøveby", "1850, 1870 Student")),
    ("Per, f. c. 1896.", "foedt_senest_graense"),
    ("Per, f. 1850 (Tvilling) i Elling.", "foedt_senest_graense"),
    ("Per, f. 4 Maj 1850 i Elling.", "foedt_senest_graense"),
])
def test_livsstatus_laeser_kun_personens_egen_del(tekst, status):
    assert sf.livsstatus(tekst)["status"] == status


@pytest.mark.parametrize("tekst,alene", [
    ("Per, f. 1920, Søn af Bo † 1930.", True),
    ("Per † 1930.", True),
    ("Per † som Barn.", True),
    ("Per, Adoptivsøn af Bo Prøve † 1901.", True),
    ("Per, en Søn af Bo Prøve † 1901.", True),
    ("En Søn † 1901.", False),
    ("Per, f. 1900 ell. senere, Broder til Bo † 1901.", True),
    ("Per, f. 1880 † 1930.", False),
    ("Per † 1699.", False),
    ("Per, f. 1920.", False),
])
def test_doedskors_alene_meldes(tekst, alene):
    assert sf.livsstatus(tekst)["kun_doedskors"] is alene


def test_livsstatus_melder_bolig_og_kors_efter_vielsen():
    s = sf.livsstatus("Ejler, f. 1870; g. 1900 m. Eva † 1946. [Testby.]")
    assert s["bolig_i_bogen"] and s["kors_efter_vielse"] and s["foedt"] == 1870


def test_cli_skriver_kun_antal_og_fejler_ved_afvigelse(tmp_path, capsys):
    kilde, ud, facit = tmp_path / "t.txt", tmp_path / "ud.json", tmp_path / "facit.json"
    kilde.write_text(TEKST, encoding="utf-8")
    assert sf.main([str(kilde), "--ud", str(ud)]) == 1    # linjer, der ligner poster, er endnu ikke set af et menneske
    out = capsys.readouterr().out
    assert "Ejler" not in out and "Testby" not in out
    assert ud.stat().st_mode & 0o777 == 0o600
    tal = json.loads(out)
    facit.write_text(json.dumps(tal), encoding="utf-8")
    assert sf.main([str(kilde), "--facit", str(facit)]) == 0
    facit.write_text(json.dumps({**tal, "poster": 9}), encoding="utf-8")
    assert sf.main([str(kilde), "--facit", str(facit)]) == 1


def test_cli_uden_genkendt_begyndelse_er_en_fejl(tmp_path):
    kilde = tmp_path / "t.txt"
    kilde.write_text(TEKST.replace("**Stamtavle.**", "**X.**").replace("**Stamrække.**", "**X.**"), encoding="utf-8")
    assert sf.main([str(kilde)]) == 1


TEKST_FORTL = """#pdfside 20
**Prøveslægten.**
I. {sp:Ole} til Testgaard, omtalt i indledningen.
#side 1

#pdfside 21
I.
**Hr. Ole Prøve og hans Efterslægt**
**indtil Delingen.**
Første Slægtled.
{sp:Ole Prøve} (I), nævnes 1500. — Børn:
Andet Slægtled.
1. Hr. {sp:Per} til Testgaard, nævnes 1530. — Børn: Tredje
Slægtled I.
2. **Ib til Prøvegaard.** Efterslægt, **II,** S. 3.
3 .{sp:Karen}, levede 1540. — Søn: Tredje Slægtled
II.
#side 2

#pdfside 22
#hoved Prøveslægten.
Tredje Slægtled
I.
**Hr. Per Prøves Børn**
{k:af første Ægteskab med Else Fik-}
{k:tiv:}
1. En Søn, f. 1531.
4. ({sp:Bodil}?), levede 1560; blev **1561, 7 Maj,**
**optaget i Klostret** † 1570.
II.
**Karen Prøves Søn.**
[Anders?] † 1590.
#side 3

#pdfside 23
II.
(S. 2.)
**Linjen Prøvegaard.**
Greve {sp:Ib Prøve} til Prøvegaard, f. 1860 † 1920. — Brøn:
Andet Slægtled.
1. Comtesse {spk:Eva} {sp:Marie}, f. 3 Maj 1890. — Børn:
Tredje Slægtled.
2 Greve {sp:Bo}, f. 1892.
3. Comtesse Tea {spk:Ida} Lone, f. 1910.
Tredje Slægtled.
**Eva Prøves Datter.**
{sp:Lis}, f. 1915.
#side 4
"""
RETTELSER_FORTL = {"foraeldre": {"II.2.-": "II.1.-.U"}}


def test_fortloebende_linjer_poster_og_ombrudte_henvisninger():
    r = sf.segmenter(TEKST_FORTL, "fortloebende", RETTELSER_FORTL)
    assert r["ulaeste"] == []
    assert [(p["adresse"], p["navn"]) for p in r["poster"]] == [
        ("I.1.-.U", "Ole Prøve"), ("I.2.-.1", "Per"), ("I.2.-.2", "Ib til Prøvegaard"), ("I.2.-.3", "Karen"),
        ("I.3.I.1", "En Søn"), ("I.3.I.4", "Bodil"), ("I.3.II.U", "[Anders?]"),
        ("II.1.-.U", "Ib Prøve"), ("II.2.-.1", "Eva Marie"), ("II.2.-.2", "Bo"), ("II.2.-.3", "Tea Ida Lone"),
        ("II.3.-.U", "Lis")]
    assert r["poster"][4]["aegteskab"] == "af første Ægteskab med Else Fiktiv:"
    assert r["poster"][5]["tekst"].endswith("optaget i Klostret † 1570.")


def test_fortloebende_foraeldre_viderefoerte_og_nummerspring():
    r = sf.segmenter(TEKST_FORTL, "fortloebende", RETTELSER_FORTL)
    assert [p["foraelder"] for p in r["poster"]] == [
        None, "I.1.-.U", "I.1.-.U", "I.1.-.U", "I.2.-.1", "I.2.-.1", "I.2.-.3",
        None, "II.1.-.U", "II.1.-.U", "II.1.-.U", "II.2.-.1"]
    assert r["rapport"]["viderefoerte"] == {"I.2.-.2": "II"}
    assert r["rapport"]["nummerspring"] == [TEKST_FORTL.splitlines().index("4. ({sp:Bodil}?), levede 1560; blev **1561, 7 Maj,**") + 1]
    assert r["rapport"]["floks_uden_foraelder"] == r["rapport"]["henvisninger_uden_flok"] == []


def test_fortloebende_trykfejl_i_en_henvisning_meldes_uden_rettelse():
    assert sf.segmenter(TEKST_FORTL, "fortloebende")["rapport"]["floks_uden_foraelder"] == ["II.2.-"]


@pytest.mark.parametrize("rettelser", [{"foraeldre": {"IX.9.-": "II.1.-.U"}}, {"foraeldre": {"II.2.-": "X.1.-.U"}},
                                       {"uden_flok": ["I.1.-.U"]}])
def test_rettelse_uden_maal_er_en_fejl(rettelser):
    with pytest.raises(ValueError, match="RETTELSE_UDEN_MAAL"):
        sf.segmenter(TEKST_FORTL, "fortloebende", rettelser)


def test_fortloebende_kraever_at_nummerspring_laases(tmp_path):
    kilde, ret, facit = tmp_path / "t.txt", tmp_path / "r.json", tmp_path / "f.json"
    kilde.write_text(TEKST_FORTL, encoding="utf-8")
    ret.write_text(json.dumps(RETTELSER_FORTL), encoding="utf-8")
    arg = [str(kilde), "--form", "fortloebende", "--rettelser", str(ret)]
    assert sf.main(arg) == 1
    facit.write_text(json.dumps(sf.segmenter(TEKST_FORTL, "fortloebende", RETTELSER_FORTL)["rapport"]), encoding="utf-8")
    assert sf.main([*arg, "--facit", str(facit)]) == 0


def test_fortloebende_formen_paavirker_ikke_standarden():
    assert sf.segmenter(TEKST) == sf.segmenter(TEKST, "klassisk")
    assert sf.segmenter(TEKST_FORTL)["poster"] == []


@pytest.mark.parametrize("tekst", ["Per (Pi), f. 1905 (?) i By", "1905 (vist (el. 1908)) x (y", "f. 1850 (Kbh.) (o. 1)", "(a) ) (b"])
def test_uden_parenteser_bevarer_laengden(tekst):
    assert len(sf.uden_parenteser(tekst)[0]) == len(tekst)


@pytest.mark.parametrize("tekst, foedt", [
    ("Ib Prøve, f. 1905 i Prøveby (rettere 1935), Landmand.", None), ("Ib Prøve, f. 1905 i Prøveby (?).", None), ("Ib Prøve, f. (vistnok) i Prøveby 1905.", None),
    ("Ib Prøve, f. 1905, formentlig senere.", None), ("Ib Prøve, f. 1905; Kirkebogen har 1935.", None), ("Anna Prøve, Adoptivdatter af Per Prøve, f. 1860.", None),
    ("Ib Prøve, f. 1905. — Børn: Tredje Slægtled. Aaret er formentlig forkert.", None), ("En Søn, f. 1860 i Prøveby (V.P.), cand. phil. [Testby.]", 1860),
    ("Ib Prøve, f. 1905, i Prøveby (rettere 1935).", None), ("Ib Prøve, f. 4 Maj 1905, døbt i Prøveby (Attesten mangler).", None), ("Ib Prøve, f. 1905; (Kirkebogen har 1935).", None),
    ("Ib Prøve, vistnok f. 1905.", None), ("Ib Prøve, ikke f. 1905.", None), ("Else, en Datter af Per Prøve, f. 1860.", None), ("En Datter af Per Prøve, f. 1860.", None), ("2. En dødfødt Søn, f. 1860.", 1860), ("Ib Prøve (ikke) f. 1905.", None), ("Ib Prøve, (formentlig) f. 1905.", None),
    *((f"Ib Prøve, {x}, f. 1860.", None) for x in ("Enke eft. Per Digt", "Datter og Arving efter Per Digt", "Datter (R*) af Per Digt", "adopt. af Per Digt", "Niece af Per Digt",
                                                   "Kusine til Per Digt", "F.: Per Digt", "forlovet med Per Digt")),
    ("Ib Prøve, f. 1840, 1860 Student (Prøveby).", 1840), ("Ib Prøve, f. 1905 (N.B.).", None),
    ("Ib Prøve, f. 1840 (Broder † 1921), 1860 Fændrik.", 1840)])
def test_tvivl_om_foedselsaaret_forsvinder_ikke(tekst, foedt):
    assert sf.livsstatus(tekst)["foedt"] == foedt


@pytest.mark.parametrize("tekst", ["Ib Prøve, f. 1896 i Testby; i Slægtsbogen staar født 1926.", "Ib Prøve, f. 1896 i Testby, andetsteds født 1926.",
                                   "Ib Prøve, f. omkring 1880; andetsteds født 1926.", "Ib Prøve, f. før 1880; andetsteds født 1926."])
def test_et_senere_foedt_slaar_det_tidlige(tekst):
    assert (sf.foedselsaar(tekst), sf.livsstatus(tekst)["status"]) == (None, "mulig_nulevende")


@pytest.mark.parametrize("ord_", ["D. af Læge Bo Digt", "S. af Bo Digt", "Dtr. af Bo Digt", "skilt fra Læge Bo Prøve", "fraskilt Prøve", "Enkefrue efter Bo", "Gemalinde af Bo",
                                  "Moster til Bo", "Svigerinde til Bo", "Søskende til Bo", "Døtre af Bo"])
def test_forkortet_slaegtsord_er_en_anden_person(ord_):
    assert sf.foedselsaar(f"Eva Digt, {ord_}, f. 1875") is None


@pytest.mark.parametrize("ord_", ["Aaret ikke sikkert", "Aaret er forkert", "vist en Fejl"])
def test_forbehold_om_aaret(ord_):
    assert sf.foedselsaar(f"Eva Digt, f. 1896 i Testby; {ord_}") is None

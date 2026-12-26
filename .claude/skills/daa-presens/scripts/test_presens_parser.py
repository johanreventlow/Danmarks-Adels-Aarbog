"""Tests for presens_parser.py. Alle personer og steder er opdigtede (repoet er offentligt)."""
import json
import stat

import pytest

import presens_parser as pp

LISTE = """#pdfside 10
**TESTSLÆGT**
{k:Opdigtet slægt. – Stamtavle, se DAA 1901.}
#tavle Anders 1700-1750
**I LINJE**
**1. GREN**
{sp:Hans} Peter lensgreve Testslægt°, * 1. maj 1950 i Prøveby (Prøve K.) (søn af greve {sp:Ole}, * 2. juni
1920, † 3. juli 1990), skovrider, g. 4. aug. 1975 i Prøveby K. m. {sp:Karen} Holm (F.: smed A. Holm og
Else B.), * 5. sept. 1952. [Prøveby, Fyn]. Børn:
a. Greve {sp:Emil} Hans, * 6. okt. 1977 i Eksempelby (Eks K.), cand.mag., g. 1° 7. nov. 2004 m. Ida Lund, * 8.
dec. 1978, skilt 2010; 2° 9. jan. 2012 i Eksempelby (b.v.) m. {sp:Lise} Vang, * 10. febr. 1980. Børn:
{k:af 1. ægteskab:}
1) Komtesse {sp:Alma}, * 11. marts 2005.
{k:af 2. ægteskab:}
2) Greve {sp:Bo}, * 12. april 2013 i Eksem-
pelby.
b. Komtesse {sp:Nina}, * 13. maj 1980, g. 2001 m. Per Dam, * 14. juni 1979. Søn:
Greve {sp:Otto} Per, * 15. juli 2003.
**SØSTER**
Komtesse {sp:Vera}, * 16. aug. 1953.
**FARFARS FARBROR**
{k:Greve }{spk:Knud}{k: Anton, * 17. sept. 1870, † 18. okt. 1940, g. 19. nov. 1900 m. }{spk:Anna}{k: Berg, * 20. dec. 1875, † 21. jan. 1950.} Søn:
{k:Greve }{spk:Axel}{k:, * 22. febr. 1905, † 23. marts 1980, læge, g. 24. april 1935 m.} {sp:Ruth} Kjær, * 25. maj 1910. [Prøveby]. Døtre:
1. Komtesse {sp:Tove}, * 26. juni 1936.
2. Komtesse {sp:Rie}, * 27. juli 1938 sst.
#side 12
"""


def _parse(tekst=LISTE):
    return pp.parse(tekst, "daa:test", ("TESTSLÆGT",))


def _navne(res):
    return {p["kaldenavn"]: p for p in res["poster"]}


def test_hele_listen_opdeles_uden_afvigelser():
    res = _parse()
    assert res["ulaeste_linjer"] == [] and res["afvigelser"] == []
    k = pp.kontrol(res)
    assert (k["poster"], k["afdoede"], k["overhoveder"], k["vielser"]) == (11, 2, 1, 6)
    assert res["indledning"].startswith("Opdigtet slægt") and res["tavlelinjer"] == 1


def test_foraeldre_kommer_af_boern_og_nummerstil():
    n = _navne(_parse())
    hoved = n["Hans"]["id"]
    assert n["Hans"]["overhoved"] and n["Hans"]["foraelder"] is None
    assert {n["Emil"]["foraelder"], n["Nina"]["foraelder"]} == {hoved}
    assert {n["Alma"]["foraelder"], n["Bo"]["foraelder"]} == {n["Emil"]["id"]}
    assert (n["Alma"]["kuld"], n["Bo"]["kuld"]) == (1, 2)
    assert n["Otto"]["foraelder"] == n["Nina"]["id"]
    assert n["Axel"]["foraelder"] == n["Knud"]["id"]
    assert {n["Tove"]["foraelder"], n["Rie"]["foraelder"]} == {n["Axel"]["id"]}


def test_den_der_staar_boern_under_er_en_mand_hvis_koennet_ikke_er_trykt():
    uden_titel = LISTE.replace("Greve {sp:Emil} Hans,", "{sp:Emil} Hans,").replace("Greve {sp:Bo},", "{sp:Bo},")
    n = _navne(_parse(uden_titel))
    assert (n["Emil"]["koen"], n["Bo"]["koen"]) == ("mand", "ukendt")
    assert n["Nina"]["koen"] == "kvinde"        # titlen går forud
    n = _navne(_parse(uden_titel.replace("{sp:Emil} Hans,", "{sp:Emil} Hans, født Dal,")))
    assert n["Emil"]["koen"] == "ukendt"


def test_overskriften_er_relativ_til_overhovedet():
    n = _navne(_parse())
    assert n["Vera"]["slaegtskab"] == {"led_op": 1, "art": "søskende"}
    assert n["Knud"]["slaegtskab"] == {"led_op": 4, "art": "søskende"}
    assert n["Knud"]["overhoved_id"] == n["Hans"]["id"]
    assert n["Axel"]["slaegtskab"] is None


@pytest.mark.parametrize("o,ventet", [
    ("MOR", (1, "mor")), ("BRØDRE", (1, "søskende")), ("FARS SØSTRE", (2, "søskende")), ("FARBROR", (2, "søskende")),
    ("FARFARS BROR", (3, "søskende")), ("FARFARS FARBROR", (4, "søskende")), ("FARS FARBROR", (3, "søskende")),
    ("FARFARS FARFARS BROR", (5, "søskende")), ("HALVSØSTER", (1, "halvsøskende")),
])
def test_slaegtskabsord(o, ventet):
    assert pp.slaegtskab(o) == dict(zip(("led_op", "art"), ventet))


@pytest.mark.parametrize("o", ["", "BRORS ENKE", "MORS BROR", "TESTSLÆGT"])
def test_ukendt_slaegtskab_gaettes_ikke(o):
    assert pp.slaegtskab(o) is None


def test_felter():
    n = _navne(_parse())
    h = n["Hans"]
    assert (h["navn"], h["titel"], h["koen"]) == ("Hans Peter Testslægt", "lensgreve", "mand")
    assert h["foedsel"] == {"raa": "1. maj 1950", "min": "1950-05-01", "max": "1950-05-01", "sted": "Prøveby",
                            "sogn": "Prøve K."}
    assert h["foraeldre_note"].startswith("søn af greve Ole") and h["oevrigt"] == ["skovrider"]
    assert h["bopael"] == ["Prøveby, Fyn"] and h["boern_ord"] == "Børn"
    g = h["aegteskaber"][0]
    assert (g["nr"], g["vielse"]["min"], g["vielse"]["sted"]) == (1, "1975-08-04", "Prøveby K.")
    assert g["partner"]["navn"] == "Karen Holm" and g["partner"]["kaldenavn"] == "Karen"
    assert g["partner"]["foraeldre_note"].startswith("F.: smed A. Holm")
    e = n["Emil"]["aegteskaber"]
    assert [(x["nr"], x["skilt"], x["borgerlig"]) for x in e] == [(1, True, False), (2, False, True)]
    assert e[0]["skilt_raa"] == "skilt 2010" and e[0]["partner"]["foedsel"]["min"] == "1978-12-08"
    assert n["Bo"]["foedsel"]["sted"] == "Eksempelby"
    assert n["Rie"]["foedsel"]["sted"] == "sst." and n["Rie"]["foedsel"]["sted_udledt"] is None
    assert [(f["kaldenavn"], f["doed"] and f["doed"]["min"], f["stilling_foran"]) for f in h["foraeldre"]] == [
        ("Ole", "1990-07-03", None)]


def test_kursiv_og_doedskors():
    n = _navne(_parse())
    assert n["Axel"]["afdoed"] and not n["Axel"]["aegteskaber"][0]["partner"]["afdoed"]
    res = _parse(LISTE.replace("{sp:Vera}, * 16. aug. 1953.", "{sp:Vera}, * 16. aug. 1953, † 1. jan. 2010."))
    assert [a["kode"] for a in res["afvigelser"]] == ["KURSIV_OG_DOEDSKORS_UENIGE"]


def test_dato_ved_linjestart_er_ikke_et_nummer():
    """»* 8.« / »dec. 1978« og en linje, der begynder med en dag, er fortsættelser."""
    res = _parse(LISTE.replace("* 13. maj 1980, g. 2001", "*\n13. maj 1980, g. 2001"))
    assert res["afvigelser"] == [] and len(res["poster"]) == 11
    assert _navne(res)["Nina"]["foedsel"]["min"] == "1980-05-13"


def test_nummer_uden_plads_og_loes_post_stopper():
    res = _parse(LISTE.replace("b. Komtesse {sp:Nina}", "c. Komtesse {sp:Nina}"))
    assert [a["kode"] for a in res["afvigelser"]] == ["NUMMER_UDEN_PLADS"]
    res = _parse(LISTE.replace("**SØSTER**", "Komtesse {sp:Gerda}, * 1. jan. 1930 i Prøveby.\n**SØSTER**"))
    assert [a["kode"] for a in res["afvigelser"]] == ["LOES_POST"]
    assert _navne(res)["Gerda"]["foraelder"] is None


def test_boern_uden_poster_og_ukendt_overskrift_stopper():
    res = _parse(LISTE.replace("{sp:Vera}, * 16. aug. 1953.", "{sp:Vera}, * 16. aug. 1953. Børn:"))
    assert [a["kode"] for a in res["afvigelser"]] == ["BOERN_MANGLER"]
    res = _parse(LISTE.replace("**SØSTER**", "**NOGET ANDET**"))
    assert len(res["ulaeste_linjer"]) == 1


def test_rettelse_bevarer_den_trykte_placering():
    tekst = LISTE.replace("**SØSTER**", "Komtesse {sp:Gerda}, * 1. jan. 1930 i Prøveby.\n**SØSTER**")
    res = _parse(tekst)
    gerda = _navne(res)["Gerda"]["id"]
    rettelser = {"tekst_sha256": res["tekst_sha256"], "placering": [
        {"post": gerda, "slaegtskab": {"led_op": 2, "art": "søskende"}, "grund": "opdigtet: står rigtigt i næste udgave"}]}
    res = pp.anvend_rettelser(res, rettelser)
    p = _navne(res)["Gerda"]
    assert res["afvigelser"] == [] and p["slaegtskab"]["led_op"] == 2
    assert p["trykt_placering"]["slaegtskab"] is None and p["trykt_placering"]["grund"]
    with pytest.raises(pp.ParserFejl, match="RETTELSER_ANDEN_TEKST"):
        pp.anvend_rettelser(_parse(), rettelser)


@pytest.mark.parametrize("raa,mi,ma", [
    ("12. febr. 1900", "1900-02-12", "1900-02-12"), ("1901", "1901-01-01", "1901-12-31"),
    ("febr. 2000", "2000-02-01", "2000-02-29"), ("...", None, None), ("31. febr. 1901", None, None),
])
def test_dato(raa, mi, ma):
    d = pp.laes_dato(raa)
    assert (d["raa"], d["min"], d["max"]) == (raa, mi, ma)


def test_cli_skriver_privat_og_viser_ingen_navne(tmp_path, capsys):
    ind, ud = tmp_path / "t.txt", tmp_path / "ud.json"
    ind.write_text(LISTE.replace("b. Komtesse", "c. Komtesse"), encoding="utf-8")
    assert pp.main([str(ind), "--udgave", "daa:test", "--slaegtsnavn", "Testslægt", "--ud", str(ud)]) == 1
    skaerm = capsys.readouterr().out
    assert "Nina" not in skaerm and "Testslægt" not in skaerm and "NUMMER_UDEN_PLADS" in skaerm
    assert stat.S_IMODE(ud.stat().st_mode) == 0o600
    assert json.loads(ud.read_text(encoding="utf-8"))["udgave"] == "daa:test"


AELDRE = """**TESTSLÆGT**
{k:Opdigtet slægt.}
**DEN ÆLDRE LINIE (TESTSLÆGT)**
Se »En anden bog«, 1939.
**DEN YNGRE LINIE (TESTSLÆGT)**
{sp:Hans} greve Testslægt, f. 1. maj 1950 i Nyby, New York, U.S.A. (søn af læge, greve {sp:Ole}, f.
2. juni 1920, † 3. juli 1990 og Eva komtesse Prøve, f. 4. aug. 1922), cand. mag., g. 5. sept. 1975 i Prøvekirke,
Holsten m. læge, mag. scient. Birgitte {sp:Karen} Holm, f. 6. okt. 1952 i Prøveby (g. 1° m. Per Dam, †). [Prøveby.].
**FADERS SØSTER**
Komtesse {sp:Vera}, d. 7. nov. 1925, g. 8. dec. 1950 m. Chief Prøve Officer {sp:Bo} Vang, f. ... .
**FARFADERS FARBRODER**
{k:Greve }{spk:Knud}{k:, f. 9. jan. 1870, † 10. febr. 2040.}
"""


def test_aeldre_udgavers_form():
    res = pp.parse(AELDRE, "daa:test", ("TESTSLÆGT",))
    n = _navne(res)
    assert res["henvisninger"] == ["Se »En anden bog«, 1939."] and res["ulaeste_linjer"] == []
    h = n["Hans"]
    assert h["foedsel"]["sted"] == "Nyby, New York, U.S.A." and h["oevrigt"] == ["cand. mag."]
    assert [(f["navn"], f["foedsel"]["min"], f["afdoed"]) for f in h["foraeldre"]] == [
        ("Ole", "1920-06-02", True), ("Eva Prøve", "1922-08-04", False)]
    v = h["aegteskaber"][0]
    assert v["vielse"]["sted"] == "Prøvekirke, Holsten" and v["partner"]["navn"] == "Birgitte Karen Holm"
    assert v["partner"]["stilling_foran"] == "læge, mag. scient." and v["partner"]["tidligere_vielse"].startswith("g. 1°")
    assert v["partner"]["foedsel"]["sted"] == "Prøveby"
    assert (n["Vera"]["slaegtskab"]["led_op"], n["Knud"]["slaegtskab"]["led_op"]) == (2, 4)
    assert {a["kode"] for a in res["afvigelser"]} == {"NAVN_ELLER_FOEDSEL_MANGLER", "PARTNERNAVN_USIKKERT"}


def test_trykfejl_og_feltrettelser_kan_spores():
    sha = pp.hashlib.sha256(AELDRE.encode()).hexdigest()
    ret = {"tekst_sha256": sha, "trykfejl": [
        {"tekstlinje": 10, "trykt": "d. 7. nov.", "rettet": "f. 7. nov.", "grund": "opdigtet"},
        {"tekstlinje": 12, "trykt": "2040", "rettet": "1940", "grund": "opdigtet"}],
        "felter": [{"post": "daa:test#002", "felt": "aegteskaber.0.partner.navn", "vaerdi": "Bo Vang", "grund": "opdigtet"}]}
    res = pp.parse(pp.ret_trykfejl(AELDRE, ret), "daa:test", ("TESTSLÆGT",))
    res["trykt_sha256"] = sha
    n = _navne(pp.anvend_rettelser(res, ret))
    assert res["afvigelser"] == []
    assert n["Vera"]["foedsel"]["min"] == "1925-11-07" and n["Vera"]["trykfejl"][0]["trykt"] == "d. 7. nov."
    assert n["Knud"]["doed"]["min"] == "1940-02-10"
    assert n["Vera"]["feltrettelser"][0]["maskinelt"] == "Chief Prøve Officer Bo Vang"
    with pytest.raises(pp.ParserFejl, match="TRYKFEJL_PASSER_IKKE"):
        pp.ret_trykfejl(AELDRE, {"trykfejl": [{"tekstlinje": 1, "trykt": "x", "rettet": "y", "grund": "z"}]})


def test_tabt_foraelder_meldes():
    t = AELDRE.replace("Eva komtesse Prøve, f. 4. aug. 1922", "Eva komtesse Prøve")
    assert "FORAELDER_TABT" in {a["kode"] for a in pp.parse(t, "daa:test", ("TESTSLÆGT",))["afvigelser"]}


def test_to_godser_er_ikke_to_foraeldre():
    note = "søn af Ole til Prøvegård og Nygård, * 2. juni 1920"
    assert not pp._tabt_foraelder(note, [{}]) and pp._tabt_foraelder("søn af Ole, * 2. juni 1920 og Eva Prøve", [{}])


@pytest.mark.parametrize("vielse,doed,usikker", [
    ("g. 1. maj 1950, enke 2. juni 1990.", "1990-06-02", False),
    ("enke 2. juni 1990, g. 1. maj 1950.", None, True),                                     # noten står ikke ved en vielse
    ("g. 1° 1. maj 1950, enke 2. juni 1960; 2° 3. juli 1970.", "1960-06-02", False),        # anden mand må ikke blive død
    ("g. 1. maj 1950 m. {sp:Bo} Vang, * 3. marts 1925, enke 2. juni 1990.", None, True),    # navngiven mand
    ("g. 1° 1. maj 1950; 2° 3. juli 1970, enke 2. juni 1960.", "1960-06-02", True)])        # død før vielsen
def test_enkenoten_gaelder_kun_den_vielse_den_staar_ved(vielse, doed, usikker):
    t = "**TESTSLÆGT**\n**I LINJE**\nGrevinde {sp:Clara}, * 1. jan. 1930 i Prøveby, " + vielse + "\n"
    res = pp.parse(t, "daa:test", ("TESTSLÆGT",))
    p, = res["poster"]
    q = [x for a in p["aegteskaber"] if (x := pp.navnloes_aegtefaelle(p, a))]
    assert [x["doed"]["min"] for x in q] == ([doed] if doed else [])
    assert ("ENKENOTE_USIKKER" in {a["kode"] for a in res["afvigelser"]}) == usikker


def test_moderen_med_titel_faar_sin_egen_doed():
    note = "søn af greve Ole, * 2. juni 1920 og komtesse Eva, * 4. aug. 1922, † 3. juli 1990"
    far, mor = pp._foraeldre(note, " " * len(note))
    assert (far["navn"], far["afdoed"], mor["navn"], mor["afdoed"]) == ("Ole", False, "Eva", True)
    note = "søn af greve Ole, * 2. juni 1920, † 1985 og Eva, * 4. aug. 1922, g. 2. nov. 1932, † 3. juli 1990"
    far, mor = pp._foraeldre(note, " " * len(note))
    assert (far["doed"]["raa"], mor["doed"]["raa"]) == ("1985", "3. juli 1990")
    for tvetydig in ("søn af Ole, * 2. juni 1920 og komtesse Eva, † 3. juli 1990", "søn af Ole til Prøvegård og Eva, † 3. juli 1990, † 4. juli 1991"):
        assert pp._tabt_foraelder(tvetydig, pp._foraeldre(tvetydig, " " * len(tvetydig)))


_EGET = ["g. 2. nov. 1932, † 1998", "g. 2. nov. 1932 i Prøveby, † 1998", "g. 1932 i Prøveby (Test K.), † 1998", "g. ca. 1932, † 1998",
         "g. nov. 1932 (b.v.), † 1998", "† 1998", "† 1998, g. 2. nov. 1932 m. Bo Vang",
         "g. 1932, † 1998, sygeplejerske, uddannet med udmærkelse", "g. 1932 i Nyby, CA., † 1998"]
_INTET = ["g. 2. nov. 1932", "g. 2. nov. 1932 m. Bo Vang", "g. nov. 1932 med Bo Vang"]
#: korset kan være en andens
_TVIVL = [f"g. 2. nov. 1932{x}, † 1998" for x in (
              " m. Bo Vang", " m.Bo Vang", " med Bo Vang", ", m.{sp:Bo} Vang", " {sp:Bo} Vang", " (m. Bo Vang)", " [m. Bo Vang]", " Bo Vang",
              " M. Bo Vang", " Med Bo Vang", " m Bo Vang", " til Bo Vang", " & Bo Vang", " (Bo Vang)", " i Prøveby, Bo Vang",
              " i Prøveby m. Bo Vang", " i Prøveby {sp:Bo} Vang", " i Prøveby M. Bo Vang", " i Prøveby Med Bo Vang",
              " i Prøveby og Bo Vang", " i Prøveby Dr. Bo Vang", " i Prøveby Greve Bo Vang", " (Bo H.)", " (M. Bo K.)", " og Ida, * 3. maj 1910 og Bo Vang", ", 2° 1950", "; 2° 1950 med Bo Vang", ", g. 3. maj 1950", ", * 1899")] \
    + [f"{x}, † 1998" for x in (
        "g. nov. 1932 m. Bo Vang", "g. ca. 1932 m. Bo Vang", "g. før 1932 m. Bo Vang", "g. ... m. Bo Vang", "g. (b.v.) 2. nov. 1932 m. Bo Vang",
        "g. Prøveby 1932 m. Bo Vang", "g. m. Bo Vang", "g.m. Bo Vang", "gift 1932 m. Bo Vang", "G. 2. nov. 1932 m. Bo Vang", "viet 1932 til Bo Vang",
        "enke efter Bo Vang", "enke")] \
    + ["g. 1932, manden † 1998", "g. 1932, han † 1998", "g. 1932 (Bo Vang † 1998)", "(g. 1932 m. Bo Vang, † 1998)", "g. 1932, † 1998, † 1999",
       "† 1950, g. 1932 m. Bo Vang, † 1998", "g. 1932, † 1998 m. Bo Vang", "g. 1932, † 1998, m. Bo Vang", "† Bo Vang 1998",
       "† hendes mand 1998", "† (manden) 1998", "† 1998 med Bo Vang", "† 1998, med Bo Vang", "g. 1932 i Vig og Eg, † 1998"]


@pytest.mark.parametrize("hale,doed", [(x, "1998") for x in _EGET] + [(x, False) for x in _INTET] + [(x, None) for x in _TVIVL])
@pytest.mark.parametrize("foerst", [False, True])
def test_kun_en_foraelders_eget_kors_goer_den_doed(hale, doed, foerst):
    """doed: datoen, False (intet kors) eller None (tvivl: ingen bliver død, og et menneske ser posten).  foerst: noten står ved
    den første forælder, så den andens oplysninger kommer bagefter."""
    note = f"greve Ole, * 2. juni 1900, {hale} og Eva, * 4. aug. 1902" if foerst else f"greve Ole, * 2. juni 1900 og Eva, * 4. aug. 1902, {hale}"
    t = "**TESTSLÆGT**\n**I LINJE**\nGrev {sp:Hans} (søn af " + note + "), * 1. jan. 1940 i Prøveby.\n"
    res = pp.parse(t, "daa:test", ("TESTSLÆGT",))
    p, = res["poster"]
    assert len(p["foraeldre"]) == 2 and [q["afdoed"] for q in p["foraeldre"]] == [bool(doed) and i != foerst for i in (0, 1)]
    if doed:
        assert p["foraeldre"][not foerst]["doed"]["min"][:4] == doed
    assert ("FORAELDERS_DOEDSKORS_TVIVL" in {a["kode"] for a in res["afvigelser"]}) == (doed is None)
    assert "kors_tvivl" not in str(res["poster"])


def test_tvivl_om_den_ene_foraelder_skjuler_ikke_den_anden():
    note = "søn af Ole, * 2. juni 1900, g. 1932, † 1990 og Eva, * 4. aug. 1902, g. 3. maj 1950 med Bo Vang, † 1998"
    assert [(q["navn"], q["doed"] and q["doed"]["raa"]) for q in pp._foraeldre(note, " " * len(note))] == [("Ole", "1990"), ("Eva", None)]


@pytest.mark.parametrize("note,ventet", [
    ("søn af læge, cand.med. greve Mandrup Lund, * 1900, † 1990 og Eva, * 1902", [("1990", False), (None, False)]),
    # to personer i navnet: korset kan være den andens
    *[(f"søn af {x}, * 1902, † 1998", [(None, True)]) for x in (
        "greve Ole til Prøvegård og Eva", "greve Ole til Prøvegård og grevinde Eva Vang", "læge Ole Lund og sygeplejerske Eva Vang",
        "Ole Lund & Eva Vang", "Ole Lund samt Eva Vang", "Ole Lund, Eva Vang", "Eva, datter af Bo Vang", "Eva, F.: Bo Vang",
        "Eva, søster til Bo Vang", "Eva, ægtefælle Bo Vang", "Ole Lund sygeplejerske Eva Vang")],
    ("søn af greve Ole (Bob) Lund til Prøvegård, * 1900 i Vig (Test K.), † 1998 sst.", [("1998", False)]),
    ("søn af Ole Lund til Prøvegård og Nygård, * 1900, † 1998 g. 2. nov. 1932 og Eva Vang født baronesse von dem Lund-Vang, * 1902, † 1999",
     [("1998", False), ("1999", False)]),
    ("søn af Ole Lund til Prøvegård og Nygård, * 1900, † 1998", [("1998", False)]),
    ("søn af Ole Lund til Prøvegård og Nyby, * 1900, † 1998", [(None, True)]),
    ("søn af Ole, * 1900, † 1998, Eva Vang, * 1902", [(None, True)]), ("søn af enke efter Bo Vang, * 1900, † 1998", [(None, True)]),
    # her ligner »Eg« en person: så er korset tvivl, også selv om opdelingen er forkert
    ("søn af Ole, * 1900, g. 1932 i Vig og Eg, † 1998 og Eva, * 1902", [(None, False), (None, True)]),
    ("søn af Ole, enke efter Bo Vang, * 1900, † 1990", [(None, True)]), ("søn af Ole (Bo Vang † 1990)", [(None, True)]),
    ("søn af Ole (søn af Per, * 1870, † 1930), * 1900, † 1990", [("1990", False)]),
    ("søn af Ole (søn af Per, * 1870, † 1930), * 1900", [(None, False)])])
def test_navn_og_sted_foran_en_foraelders_kors(note, ventet):
    assert [(q["doed"] and q["doed"]["raa"], q["foraeldre_kors_tvivl"]) for q in pp._foraeldre(note, " " * len(note))] == ventet


def test_mange_stillinger_goer_ikke_laesningen_langsom():
    note = "søn af " + "læge, " * 400 + "!, * 1900, † 1998"
    assert [q["afdoed"] for q in pp._foraeldre(note, " " * len(note))] == [False]


def test_skarp_parentes_i_foraeldrenes_note():
    """En bopæl fjernes også dér; den må ikke ende i et felt, der eksporteres."""
    t = "**TESTSLÆGT**\n**I LINJE**\nGrev {sp:Hans} (søn af Ole, * 2. juni 1900 [Prøvevej 7, Andenby] og Eva, * 1902), * 1. jan. 1940 i Prøveby.\n"
    p, = pp.parse(t, "daa:test", ("TESTSLÆGT",))["poster"]
    assert "Prøvevej" not in str(p["foraeldre"]) and p["bopael"] == ["Prøvevej 7, Andenby"]


def test_foraelderens_vielse_bliver_ikke_en_stilling():
    note = "søn af Ole, * 1900 og Eva, * 1902, sygeplejerske, g. nov. 1932 m. Bo Vang"
    assert [q["oevrigt"] for q in pp._foraeldre(note, " " * len(note))] == [[], ["sygeplejerske"]]


def test_tvivl_om_en_aegtefaelles_foraeldre_bliver_meldt():
    t = "**TESTSLÆGT**\n**I LINJE**\nGrev {sp:Hans}, * 1. jan. 1940 i Prøveby, g. 1. maj 1960 m. {sp:Ida} Vang (datter af Ole, * 1900 og Eva, * 1902, g. nov. 1932 m. Bo Lund, † 1998), * 1. jan. 1941.\n"
    res = pp.parse(t, "daa:test", ("TESTSLÆGT",))
    assert not any(q["afdoed"] for q in res["poster"][0]["aegteskaber"][0]["partner"]["foraeldre"])
    assert "FORAELDERS_DOEDSKORS_TVIVL" in {a["kode"] for a in res["afvigelser"]}


def test_delstat_og_sogn_efter_stedet_er_ikke_en_stilling():
    n = _navne(_parse("**TESTSLÆGT**\n{sp:Hans} Testslægt, * 1. maj 1950 i Nyby, CA. (Test K.), smed, g. 2. juni 1980 "
                      "m. {sp:Karen} Holm, * 3. juli 1955 i Fjernby, Wash. [Prøveby].\n"))
    h = n["Hans"]
    assert (h["foedsel"]["sted"], h["foedsel"]["sogn"], h["oevrigt"]) == ("Nyby, CA", "Test K.", ["smed"])
    k = h["aegteskaber"][0]["partner"]
    assert (k["foedsel"]["sted"], k["oevrigt"]) == ("Fjernby, Wash", [])


def test_sst_efter_foraeldrene_er_den_sidst_naevnte_foraelders_foedested():
    n = _navne(_parse("**TESTSLÆGT**\n{sp:Hans} Testslægt, * 1. maj 1950 i Nyby. Børn:\n"
                      "1. {sp:Bo}, * 1. maj 1975 sst., g. 2. juni 2000 m. {sp:Eva} Holm, * 3. juli 1976 i Fjernby. Datter:\n"
                      "a. {sp:Ida}, * 4. aug. 2001 sst.\n"
                      "2. {sp:Per}, * 5. sept. 1978 i Nyby, g. 2. juni 2003 m. {sp:Lis} Holm, * 3. juli 1979 i Fjernby.\n"
                      "3. {sp:Tom}, * 6. okt. 1980 sst.\n"))
    # Bo følger sin far, Ida følger sin mor; Tom kan være født i brorens eller svigerindens fødeby
    assert [n[x]["foedsel"]["sted_udledt"] for x in ("Bo", "Ida", "Tom")] == ["Nyby", "Fjernby", None]


def test_ahlefeldts_opstilling():
    """Femte nummertrin, halvsøskende over flere linjer, enke, uddød gren, SE-henvisning og grene skilt ved navnet alene."""
    res = pp.parse("""**TESTSLÆGT**
**I LINJE**
**TESTSLÆGT-DAL**
{k:Uddød i mandslinjen 1. jan. 1996}
Greve {sp:Bo}, * 1. maj 1950 (søn af smed greve {sp:Ole}, * 2. juni 1920, † 3. juli 1990 og {sp:eva} Vang, † 1991). Børn:
(1 Greve {sp:Emil}, * 6. okt. 1977. Børn:
(a Greve {sp:Finn}, * 7. nov. 2004.
(b Komtesse {sp:Gerda}, * 8. dec. 2006.
(2 Greve {sp:Jens}, * 9. jan. 1979.
**FARS ENKE**
{sp:Clara} grevinde Testslægt, født Holm, * 3. marts 1930.
**SØSKENDE**
1. Komtesse {sp:Rie}, * 4. marts 1952.
{k:af faderens 2. ægteskab m. Ida Lund, * 5. april 1925, g. 1960, †}
{k:4. juli 1989:}
2. Greve {sp:Knud}, * 5. maj 1961.
**FARFARS FARBROR**
{k:Greve }{spk:Axel}{k:, * 1850, † 1909.} Søn:
**SE TESTSLÆGT-DAL**
{k:Greve }{spk:Otto}{k:, * 1880, † 1946.}
**TESTSLÆGT-DAL**
{k:Ved patent af 1905 fik greve Axel tilladelse.}
{sp:Sven} greve Testslægt-Dal, * 6. juni 1953.
""", "daa:test", ("TESTSLÆGT", "TESTSLÆGT-DAL"))
    assert res["ulaeste_linjer"] == [] and res["afvigelser"] == []
    n = _navne(res)
    assert [f["navn"] for f in n["Bo"]["foraeldre"]] == ["Ole", "eva Vang"] and n["Bo"]["foraeldre"][0]["doed"]["min"] == "1990-07-03"
    assert n["Finn"]["foraelder"] == n["Gerda"]["foraelder"] == n["Emil"]["id"]
    assert n["Emil"]["foraelder"] == n["Jens"]["foraelder"] == n["Bo"]["id"]
    assert n["Clara"]["slaegtskab"] == {"led_op": 1, "art": "enke"}
    assert (n["Rie"]["slaegtskab"]["art"], n["Knud"]["slaegtskab"]["art"]) == ("søskende", "halvsøskende")
    assert n["Knud"]["kuld_raa"].endswith("4. juli 1989:") and n["Rie"]["foedsel"]["raa"] == "4. marts 1952"
    assert n["Otto"]["foraelder"] == n["Axel"]["id"]
    assert n["Sven"]["overhoved"] and n["Sven"]["adresse"]["linje"] == "TESTSLÆGT-DAL"
    assert "Uddød" in res["indledning"] and "Ved patent" in res["indledning"]


def test_med_paa_og_stort_maanedsnavn():
    p, = _parse("**TESTSLÆGT**\n{sp:Bo} Testslægt, * 6. Jan. 1950 paa Prøvegaard, g. 2. juni 1980 i Nyby, Texas (Test K.) med "
                "smed baronesse Eva {sp:Ida} Lund, * 3. marts 1955, skilt.\n")["poster"]
    a, = p["aegteskaber"]
    assert (p["foedsel"]["min"], p["foedsel"]["sted"]) == ("1950-01-06", "Prøvegaard")
    assert (a["vielse"]["sted"], a["partner"]["navn"], a["skilt"]) == ("Nyby, Texas", "Eva Ida Lund", True)
    assert (a["vielse"]["sogn"], a["partner"]["stilling_foran"], a["partner"]["titel"]) == ("Test K.", "smed", "baronesse")

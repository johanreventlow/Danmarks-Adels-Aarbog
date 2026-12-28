"""Prøver af `presens_forslag.py` (#883 opgave 12b): fra listens eksport til kernens forslag.  Alle navne og datoer er opdigtede."""
import copy
import json
import re

import pytest

import presens_eksport as pe
import presens_forslag as pf
import presens_parser as pp
from presens_basis import TillaegFejl
from presens_tillaeg import kontrolsum

import build_import_manifest as bim  # noqa: E402  (stien sættes af presens_eksport)

HOVED = "#pdfside 10\n**TESTSLÆGT**\n{k:Opdigtet slægt.}\n**I LINJE**\n**1. GREN**\n"
LISTE = HOVED + """{sp:Hans} Peter Testslægt°, * 1. maj 1950 i Prøveby (Prøve K.), skovrider, g. 4. aug. 1975 i Prøveby m. {sp:Karen} Holm, * 5. sept. 1952, smed. [Hemmelig Allé 3, Fyn]. Børn:
a. Greve {sp:Emil} Hans, * 6. okt. 1977, g. 1° 7. nov. 2004 m. Ida Lund, * 8. dec. 1978, skilt 2010; 2° m. {sp:Lise} Vang, * 10. febr. 1980.
b. {sp:Vera} Ophelia, * 11. nov. 1971, vævermester.
#side 12
"""
ALLE = ["person.name", "person.title", "person.occupation", "person.birth", "person.death", "event.marriage"]


def laes(tekst=LISTE):
    res = pp.parse(tekst, "daa:test", ("TESTSLÆGT",))
    return res, pe.eksport(res)


@pytest.fixture
def filer():
    return laes()


def plan_af(filer):
    return pf.lav_plan(filer[1], filer[0])


def forslag(plan, noegle, praedikat):
    return [f for p in plan["poster"] if p["record_key"] == noegle for f in p["forslag"] if f["praedikat"] == praedikat]


def kode(f, *a, **k):
    with pytest.raises(TillaegFejl) as e:
        f(*a, **k)
    return str(e.value).split(":")[0]


# ---- planen

def test_hver_person_har_sin_egen_post_og_aegtefaellen_kun_sit_eget_stykke(filer):
    p = {x["record_key"]: x for x in plan_af(filer)["poster"]}
    assert list(p) == ["daa:test#001", "daa:test#001/v1", "daa:test#002", "daa:test#002/v1", "daa:test#002/v2", "daa:test#003"]
    assert p["daa:test#001/v1"]["tekst"] == "Karen Holm, * 5. sept. 1952, smed."
    assert p["daa:test#002/v1"]["tekst"].startswith("Ida Lund") and "Lise" not in p["daa:test#002/v1"]["tekst"]


def test_datoen_er_en_hel_vaerdi_og_stedet_en_omtale_for_sig(filer):
    plan = plan_af(filer)
    f, = forslag(plan, "daa:test#001", "person.birth")
    assert f["value"] == "1. maj 1950" and f["dato"] == {"date_min": "1950-05-01", "date_max": "1950-05-01", "date_qualifier": None, "date_certainty": None}
    s, = forslag(plan, "daa:test#001", "mention.place")
    assert s["value"] == {"raw": "Prøveby"} and s["om"] == "person.birth"


def test_hver_vielse_er_ét_forslag_uden_aegtefaellens_navn_ogsaa_uden_dato(filer):
    plan = plan_af(filer)
    v = forslag(plan, "daa:test#002", "event.marriage")
    assert [x["value"]["raw"] for x in v] == ["g. 1° 7. nov. 2004", "2°"] and v[1]["dato"] is None
    d = v[0]["dato"]
    assert v[0]["value"]["raw"][d["char_from"]:d["char_to"]] == "7. nov. 2004" and d["date_min"] == "2004-11-07"
    assert plan["vielser_i_kilden"] == 3 == plan["antal"]["event.marriage"]


def test_bopael_foraeldre_og_tavse_oplysninger_bliver_ikke_forslag(filer):
    plan = plan_af(filer)
    assert "Hemmelig" not in json.dumps(plan, ensure_ascii=False)
    assert {f["praedikat"] for p in plan["poster"] for f in p["forslag"]} <= {*ALLE, "mention.place"}
    for p in plan["poster"]:
        for f in p["forslag"]:
            assert not any(pe.UDELADT in p["tekst"][slice(*p["klausuler"][i - 1])] for i in f["klausuler"])
    assert all(t["grund"] for t in plan["ikke_foreslaaet"])


def test_klausuler_daekker_teksten_og_klammen_staar_for_sig():
    t = "Ida Lund, * 1. maj 1950 (Prøve K., Fyn), smed. [bopæl udeladt]. Børn"
    dele = [t[a:b] for a, b in pf.klausuler(t)]
    assert dele == ["Ida Lund,", "* 1. maj 1950 (Prøve K., Fyn),", "smed.", "[bopæl udeladt].", "Børn"]


def en(tekst):
    """Planen for én hovedperson med den givne tekst."""
    return plan_af(laes(HOVED + tekst + "\n#side 12\n"))


def bevis(plan, noegle, praedikat):
    """[(værdien, det citerede stykke)] for en post."""
    p = next(p for p in plan["poster"] if p["record_key"] == noegle)
    return [(f["value"], " ".join(p["tekst"][slice(*p["klausuler"][i - 1])] for i in f["klausuler"])) for f in p["forslag"] if f["praedikat"] == praedikat]


@pytest.mark.parametrize("note", ["søn af greve Ole Testslægt, * 1950, † 1990, og Eva Lund, * 3. marts 1922", "F.: skovrider Ole Testslægt og Eva Lund", "Forældre: Ole Testslægt, skovrider, * 1950",
                                  "g. 1° 1950 m. Bo Vang, skovrider"])
def test_foraeldrenoten_er_aldrig_bevis_for_barnet(note):
    plan = en(f"{{sp:Hans}} Peter Testslægt ({note}), * 1950 i Prøveby, skovrider.")
    n = "daa:test#001"
    assert bevis(plan, n, "person.birth") == [("1950", "* 1950 i Prøveby,")] and bevis(plan, n, "person.occupation") == [("skovrider", "skovrider.")]
    assert bevis(plan, n, "person.name") == [("Hans Peter Testslægt", "Hans Peter Testslægt")]
    p, = [p for p in plan["poster"] if p["record_key"] == n]
    dele = [p["tekst"][a:b] for a, b in p["klausuler"]]
    assert f"({note})," in dele and "".join(p["tekst"].split()) == "".join("".join(dele).split())


def test_foraeldrenoten_hos_en_aegtefaelle_er_heller_ikke_bevis():
    plan = en("{sp:Hans} Testslægt, * 1950, g. 1975 m. {sp:Karen} Holm (F.: læge Ole Holm, * 1920, og Eva Krat), * 1952, læge.")
    n = "daa:test#001/v1"
    assert bevis(plan, n, "person.occupation") == [("læge", "læge.")] and bevis(plan, n, "person.birth") == [("1952", "* 1952,")] and bevis(plan, n, "person.name") == [("Karen Holm", "Karen Holm")]


def test_en_doed_der_kun_staar_i_noten_bliver_ikke_barnets():
    plan = en("{sp:Hans} Testslægt (søn af Ole Testslægt, † 1990), * 1950, smed.")
    assert "person.death" not in plan["antal"]


def test_beviset_er_ordets_eget_sted():
    plan = en("{sp:Hans} Testslægt, * 1950, fhv. lektor, lektor, g. 1975 m. læge {sp:Karen} Holm, * 1952, fhv. læge.")
    assert bevis(plan, "daa:test#001", "person.occupation") == [("fhv. lektor", "fhv. lektor,"), ("lektor", "lektor,")]
    assert bevis(plan, "daa:test#001/v1", "person.occupation") == [("læge", "læge Karen Holm,"), ("fhv. læge", "fhv. læge.")]


def test_stedets_bevis_er_efter_sin_egen_dato():
    plan = en("{k:}{spk:Hans}{k: Testslægt, * 1. maj 1950 i Prøveby, skovrider, † 3. juni 1990 i Prøveby.}")
    p, = plan["poster"]
    assert {f["om"]: p["tekst"][slice(*p["klausuler"][f["klausuler"][0] - 1])] for f in p["forslag"] if f["praedikat"] == "mention.place"} == {
        "person.birth": "* 1. maj 1950 i Prøveby,", "person.death": "† 3. juni 1990 i Prøveby."}


# ---- en adresse uden klamme

@pytest.mark.parametrize("ekstra", [
    ". Hemmelig Allé 3, 1234 Fjerneby", ". (Hemmelig Allé 3, 1234 Fjerneby)", ". ［Hemmelig Allé 3］", ". ［Fjerneby］", ", bor på Prøvegård", ", bopæl: Fjerneby", ". hemmelig allé 3", ". Lønvej 2 B",
    ". Lønvej nr. 2", ". Skovhuset 12", ". Prøvestr. 5", ". 1234 Fjerneby", ". 1950 Frederiksby", ". DK-9999", ". 9999 fjerneby", ". 12 Main Street", ". 12, rue de la Prøve", ". Lønvej 2, 3. sal",
    ", tlf. 12 34 56 78", ", 12345678", ", +45 12", ", hans@eksempel.test", ", hans (a) eksempel.dk", ", adr. Fjerneby", ", c/o Holm", ". Løn-\nvej 2", ". Løn\u00advej 2", ". ＬønvejＳ 2", ". 123 45 Fjernby"])
def test_det_der_ligner_en_adresse_stopper_med_postens_nummer(ekstra):
    with pytest.raises(TillaegFejl) as e:
        lav(f"{{sp:Hans}} Testslægt, * 1950, skovrider{ekstra}.\nBørn:\na. {{sp:Emil}}, * 1980, smed.")
    assert str(e.value) == "FORSLAG_LIGNER_BOPAEL:daa:test#001"


def lav(tekst, **valg):
    """Som `en`, men også når parseren selv er i tvivl: adressen står, hvor den ikke skal."""
    res, eksport = laes(HOVED + "{sp:Hans} Testslægt, * 1950.\n#side 12\n")
    eksport["poster"][0]["tekst"] = re.sub(r"\{\w+:([^{}]*)\}", r"\1", tekst.split("\nBørn")[0])
    return pf.lav_plan(eksport, res, **valg)


@pytest.mark.parametrize("tekst", [
    "Hans Testslægt, * 1. maj 1950 i Prøveby (Prøve K.), skovrider", "Hans Testslægt, * i Prøveby 3. maj 1950", "Hans Testslægt, * 1950, g. 1° 4. aug. 1975 i Prøveby K. m. Karen Holm, * 1952",
    "Hans Testslægt, * 1950, kaptajn ved Livgarden 1975-80", "Hans Testslægt, * 1950 Prøveby, skovrider paa Testgård 1975", "Hans Testslægt, * 1950, telefondirektør, borgmester", "Hans Testslægt, * 01.05.1950",
    "Hans Testslægt, * 1950, Medaljen 1. kl.", "Hans Testslægt, * 1950, skilt 2010, bibliotekar [bopæl udeladt]"])
def test_datoer_og_almindelige_ord_er_ikke_en_adresse(tekst):
    assert not pf.ligner_bopael(tekst)


#: Byer, der blot begynder som en måned eller en enhed, i de former, bogen kan trykke dem.
BYER = ["Maribo", "Majbølle", "Augustenborg", "Junget", "Julianehåb", "Aprilby", "Decemberby", "Janderup", "Februarby", "Septemberby", "Oktoberby", "Novemberby",
        "Klampenborg", "Græsted", "Grå Mølle", "Gangsted", "Regstrup", "Batum", "Komprup", "Eskebjerg", "Divby", "Afdrup"]


@pytest.mark.parametrize("by", BYER)
@pytest.mark.parametrize("foran", ["Hemmelig allé 3 ", "Hemmelig allé 3. ", "Hemmelig allé 3, ", "Hemmelig allé 3.", "Hemmelig allé 3\n", "Hemmelig allé 3.\n", "Skovhuset 3 ", "Skovhuset 3. ", "Skovhuset 3 B ", "HEMMELIG ALLÉ 3 "])
def test_en_by_der_begynder_som_en_maaned_eller_enhed_skjuler_ikke_adressen(foran, by):
    for navn in (by, by.lower(), by.upper()):
        assert pf.ligner_bopael(f"Hans Testslægt, * 1950, smed, {foran}{navn}."), (foran, navn)


@pytest.mark.parametrize("tekst", ["Lønvej 3.1234 Fjerneby", "Lønvej 3/4", "Lønvej 3. kl", "Julie 1950 Frederiksby", "Marie 1950 Frederiksby", "Augusta 1950 Frederiksby"])
def test_andre_undtagelser_skjuler_heller_ikke_en_adresse(tekst):
    assert pf.ligner_bopael(tekst)


@pytest.mark.parametrize("tekst", ["* i Prøveby 3. marts 1950", "* i Prøveby 3. Maj 1950", "* i Prøveby 3 sept. 1950", "* i Prøveby 3. febr. 1950", "* i Prøveby 3.-5. august 1950", "* i Prøveby 3.5.1950", "* i Prøveby 3/5 1950", "* paa Prøvegård 3. dec. 1950",
                                   "* 3. marts\n1950 Prøveby", "ved Dragonerne 3. reg.", "ved Dragonerne 3. regiment", "Medaljen 1. klasse", "ved Livgarden 2. bataljon", "Prøvemester 2. gang"])
def test_en_rigtig_dato_eller_enhed_er_stadig_ingen_adresse(tekst):
    assert not pf.ligner_bopael(tekst)


def omsum(plan):
    """En plan, nogen har rettet i og regnet sum af igen."""
    return plan | {"plan_sha256": kontrolsum({k: v for k, v in plan.items() if k != "plan_sha256"})}


def test_en_plan_fra_foer_adressekontrollen_afvises(filer):
    plan = plan_af(filer)
    assert pf.laes_plan(plan) is plan
    assert kode(pf.laes_plan, omsum(plan | {"format": "daa-presens-forslag/1"})) == "FORSLAGSPLAN_FORMAT"
    assert kode(pf.laes_plan, omsum({k: v for k, v in plan.items() if k != "ikke_bopael"})) == "FORSLAGSPLAN_FORMAT"


def med_adresse(plan):
    """Planen med en adresse uden klamme i den sidste post, regnet om, som var den lavet uden kontrol."""
    plan = copy.deepcopy(plan)
    p = plan["poster"][-1]
    p["tekst"] += " Lønvej 2"
    p["char_to"] += len(" Lønvej 2")
    plan["kildetekst"] += " Lønvej 2"
    return plan


def test_planen_proeves_for_adresser_igen_naar_den_laeses(filer):
    plan = med_adresse(plan_af(filer))
    for f in (lambda: pf.laes_plan(omsum(plan)), lambda: pf.lav_manifest(omsum(plan), "kilde", {}, source_id=1, import_id="x")):
        with pytest.raises(TillaegFejl) as e:
            f()
        assert str(e.value) == "FORSLAG_LIGNER_BOPAEL:daa:test#003"
    p = plan["poster"][-1]
    ok = omsum(plan | {"ikke_bopael": {"daa:test#003": pf.sha(p["tekst"])}})
    assert pf.laes_plan(ok) is ok
    assert kode(pf.laes_plan, omsum(plan | {"ikke_bopael": {"daa:test#003": pf.sha("en anden tekst")}})) == "FORSLAG_LIGNER_BOPAEL"
    plan["kildetekst"] = plan_af(filer)["kildetekst"] + "\nLønvej 2"      # tekst uden for posterne ville også gå i basen
    plan["poster"] = plan_af(filer)["poster"]
    assert kode(pf.laes_plan, omsum(plan)) == "FORSLAG_KILDETEKST_ER_EN_ANDEN"


def test_en_adresse_ogsaa_naar_naboen_har_klamme():
    res, eksport = laes()
    eksport["poster"][1]["tekst"] += " Lønvej 2."
    assert kode(pf.lav_plan, eksport, res) == "FORSLAG_LIGNER_BOPAEL"


def test_et_falsk_stop_afgoeres_for_netop_den_post_og_den_tekst(tmp_path, capsys):
    res, eksport = laes(LISTE.replace("vævermester", "vævermester, Dragonregiment 3").replace("skovrider,", "skovrider, Livjægerkorps 2,"))
    for navn, d in (("poster", res), ("e", eksport)):
        (tmp_path / f"{navn}.json").write_text(json.dumps(d))
    fil, ud = tmp_path / "ikke.json", tmp_path / "plan.json"
    arg = ["plan", str(tmp_path / "e.json"), "--poster", str(tmp_path / "poster.json"), "--ud", str(ud)]
    assert pf.main(arg) == 2 and "FORSLAG_LIGNER_BOPAEL:daa:test#001,daa:test#003" in (fejl := capsys.readouterr().err) and "Dragon" not in fejl
    assert pf.main(["bopael", str(tmp_path / "e.json"), "--ud", str(fil)]) == 0 and fil.stat().st_mode & 0o777 == 0o600
    d = json.loads(fil.read_text())
    assert [x["record_key"] for x in d["poster"]] == ["daa:test#001", "daa:test#003"] and pf.main([*arg, "--ikke-bopael", str(fil)]) == 2      # intet er svaret på forhånd
    d["poster"][0] |= {"svar": "ikke bopæl", "hvem": "PR"}
    fil.write_text(json.dumps(d))
    assert pf.main([*arg, "--ikke-bopael", str(fil)]) == 2 and "FORSLAG_LIGNER_BOPAEL:daa:test#003" in capsys.readouterr().err
    d["poster"][1] |= {"svar": "ikke bopæl", "hvem": "PR"}
    fil.write_text(json.dumps(d))
    assert pf.main([*arg, "--ikke-bopael", str(fil)]) == 0 and list(json.loads(ud.read_text())["ikke_bopael"]) == ["daa:test#001", "daa:test#003"]
    eksport["poster"][2]["tekst"] += " Lønvej 2."
    assert kode(pf.lav_plan, eksport, res, d) == "FORSLAG_LIGNER_BOPAEL"


@pytest.mark.parametrize("ret, ventet", [
    (lambda d: d["poster"].append(d["poster"][0]), "FORSLAG_IKKE_BOPAEL_FORMAT"), (lambda d: d["poster"][0].update(svar="ja"), "FORSLAG_IKKE_BOPAEL_FORMAT"),
    (lambda d: d["poster"][0].update(hvem=" "), "FORSLAG_IKKE_BOPAEL_UDEN_HVEM"), (lambda d: d.update(udgave="x"), "FORSLAG_IKKE_BOPAEL_FORMAT"),
    (lambda d: d["poster"].append(d["poster"][0] | {"record_key": "daa:test#002"}), "FORSLAG_IKKE_BOPAEL_RAMMER_IKKE")])
def test_en_forkert_afgoerelse_om_bopael_afvises(ret, ventet):
    res, eksport = laes(LISTE.replace("vævermester", "vævermester, Dragonregiment 3"))
    d = pf.bopael_gennemsyn(eksport)
    d["poster"][0] |= {"svar": "ikke bopæl", "hvem": "PR"}
    ret(d)
    assert kode(pf.lav_plan, eksport, res, d) == ventet


# ---- ægteskaber, umulige datoer og ægtefæller uden navn

@pytest.mark.parametrize("tekst", [
    "g. 1° 1975 m. {sp:Karen} Holm, * 1952, 2° 1980 m. {sp:Lise} Vang, * 1955.", "g. 1975 m. {sp:Karen} Holm, * 1952, g. 1980 m. {sp:Lise} Vang.", "g. 1975 m. {sp:Karen} Holm, * 1952, gift 2. gang 1980.",
    "g. 1975 m. {sp:Karen} Holm, * 1952, 1980 m. {sp:Lise} Vang.", "gift 1975 med {sp:Karen} Holm.", "⚭ 1975 {sp:Karen} Holm."])
def test_et_tabt_aegteskab_stopper(tekst):
    with pytest.raises(TillaegFejl) as e:
        en("{sp:Hans} Testslægt, * 1950, smed, " + tekst)
    assert str(e.value) == "FORSLAG_ANTAL_AEGTESKABER:daa:test#001"


@pytest.mark.parametrize("tekst, antal", [
    ("g. 1° 1975 m. A; 2° 1980 m. B", (2, 2)), ("g. 1975 m. A; g. 2° m. B", (2, 2)), ("g. m. A (g. 1° 1970 m. C)", (1, 1)), ("smed", (0, 0)), ("g. 1) 1975 m. A, 2) 1980 m. B", (2, 2)), ("g. 4. aug. 1975 m. A", (1, 1)),
    ("Hans Testslægt°, cand. med., R.D.g. 1", (0, 0)), ("g. 1975 m. A [g. 1 m. B]", (1, 1))])
def test_aegteskabstegn_taelles_i_teksten(tekst, antal):
    assert pf.antal_vielser(tekst) == antal


@pytest.mark.parametrize("vaerdi, ja", [
    ("smed", False), ("cand.mag.", False), ("fhv. lektor", False), ("kaptajn 1975", True), ("smed * i Prøveby", True), ("g. m. Karen", True), ("smed m. Holm", True), ("Hans", True), ("gods Testslægt", True), ("søn af smeden", True),
    ("enke", True), ("generalmajor", False)])
def test_en_stilling_der_ligner_en_laesefejl(vaerdi, ja):
    assert bool(pf.tvivl(vaerdi, ["Hans Peter Testslægt"])) is ja


@pytest.mark.parametrize("tekst", ["* 31. april 1950", "* 32. maj 1950", "* 29. febr. 1951", "* 1950, g. 31. juni 1975 m. {sp:Karen} Holm",
                                   "* 1950, g. 1975 m. {sp:Karen} Holm, * 31. nov. 1952"])
def test_en_umulig_dato_stopper_med_postens_nummer(tekst):
    with pytest.raises(TillaegFejl) as e:
        en(f"{{sp:Hans}} Testslægt, {tekst}.")
    assert str(e.value) == "FORSLAG_UMULIG_DATO:daa:test#001"


def test_en_umulig_doedsdag_stopper():
    assert kode(en, "{k:}{spk:Hans}{k: Testslægt, * 1950, † 30. febr. 1990.}") == "FORSLAG_UMULIG_DATO"


@pytest.mark.parametrize("raa, ja", [("29. febr. 1952", False), ("ca. 1950", False), ("1940-50", False), ("31. dec.", False), (None, False), ("før 1950", False), ("0. maj 1950", True), ("ung", False),
                                     ("31.04.1950", True), ("30.04.1950", False), ("1. jan. 0000", True)])
def test_umulig(raa, ja):
    assert pf.umulig(raa) is ja


@pytest.mark.parametrize("tekst, tavst", [("g. 1975, * 1952, smed.", []), ("g. 1. maj 1975, enke 2. juni 1990.", [("daa:test#001", "ægtefællens død", "2. juni 1990")])])
def test_en_aegtefaelle_uden_navn_spaerrer_ikke_listen(tekst, tavst):
    plan = en("{sp:Hans} Testslægt, * 1950, " + tekst)
    assert [(x["noegle"], x["type"], x["trykt"]) for x in plan["ikke_foreslaaet"] if "ægtefælle" in x["type"]] == tavst
    assert [p["record_key"] for p in plan["poster"]] == ["daa:test#001"]
    v, = plan["vielser"]
    assert (v["partner"], v["navnloes"]) == (None, True) and plan["antal"]["event.marriage"] == 1 == plan["vielser_i_kilden"]


# ---- filerne

def test_alle_filer_er_private_og_aldrig_i_git(tmp_path, capsys):
    res, eksport = laes()
    for navn, d in (("poster", res), ("e", eksport)):
        (tmp_path / f"{navn}.json").write_text(json.dumps(d))
    arg = ["plan", str(tmp_path / "e.json"), "--poster", str(tmp_path / "poster.json"), "--ud"]
    assert pf.main([*arg, str(tmp_path / "plan.json")]) == 0 and (tmp_path / "plan.json").stat().st_mode & 0o777 == 0o600
    (tmp_path / "repo" / ".git").mkdir(parents=True)
    assert pf.main([*arg, str(tmp_path / "repo" / "plan.json")]) == 2 and "ARK_MAPPE_I_GIT" in capsys.readouterr().err and not (tmp_path / "repo" / "plan.json").exists()


@pytest.mark.parametrize("indhold, ventet", [(b"{", "FIL_UGYLDIG:e.json"), (b"[1]", "FIL_HAR_FORKERT_INDHOLD"), (b'{"a": 1, "a": 2}', "FIL_DOBBELT_NOEGLE:e.json"), (None, "FIL_KAN_IKKE_LAESES:e.json"), (b"\xff\xfe", "FIL_UGYLDIG:e.json")])
def test_forkert_filindhold_giver_en_forstaaelig_fejl(tmp_path, capsys, indhold, ventet):
    (tmp_path / "poster.json").write_text("{}")
    if indhold is not None:
        (tmp_path / "e.json").write_bytes(indhold)
    assert pf.main(["plan", str(tmp_path / "e.json"), "--poster", str(tmp_path / "poster.json"), "--ud", str(tmp_path / "ud.json")]) == 2
    assert ventet in capsys.readouterr().err


# ---- bevidste fejl i planen

def test_bopael_i_den_stoettende_klausul_stopper(filer):
    res, eksport = copy.deepcopy(filer)
    p = eksport["poster"][0]
    p["tekst"] = p["tekst"].replace("skovrider,", "skovrider paa Hemmelig,")
    assert kode(pf.lav_plan, eksport, res) == "BOPAEL_I_TILLAEG"


def test_en_udeladt_person_i_planen_stopper(filer):
    res, eksport = copy.deepcopy(filer)
    eksport["udeladt"] = {"poster": ["daa:test#003"], "personer": ["daa:test#003"], "foer_sha256": "0" * 64}
    assert kode(pf.lav_plan, eksport, res) == "FORSLAG_UDELADT_PERSON"


def test_en_udeladt_person_naevnt_i_en_klausul_bliver_ikke_forslag(filer):
    res, eksport = copy.deepcopy(filer)
    p = eksport["poster"][2]
    p["tekst"] = p["tekst"].replace("vævermester", "vævermester (efter [udeladt])")
    plan = pf.lav_plan(eksport, res)
    assert forslag(plan, "daa:test#003", "person.occupation") == []
    assert {"noegle": "daa:test#003", "type": "stilling", "trykt": "vævermester", "grund": "rører noget udeladt"} in plan["ikke_foreslaaet"]


def test_en_udeladt_lige_ved_siden_af_kommer_ikke_med_i_beviset(filer):
    """Klammen er sit eget stykke.  Oplysningen før den foreslås stadig, men dens bevis er kun »vævermester efter«."""
    res, eksport = copy.deepcopy(filer)
    p = eksport["poster"][2]
    p["tekst"] = p["tekst"].replace("vævermester", "vævermester efter [udeladt]")
    plan = pf.lav_plan(eksport, res)
    f, = forslag(plan, "daa:test#003", "person.occupation")
    post = next(p for p in plan["poster"] if p["record_key"] == "daa:test#003")
    assert [post["tekst"][slice(*post["klausuler"][i - 1])] for i in f["klausuler"]] == ["vævermester efter"]


def test_en_vielse_der_roerer_noget_udeladt_stopper(filer):
    res, eksport = copy.deepcopy(filer)
    p = eksport["poster"][0]
    p["tekst"] = p["tekst"].replace("i Prøveby m.", "i [udeladt] m.")
    assert kode(pf.lav_plan, eksport, res).startswith("FORSLAG_VIELSE")


def test_planen_naevner_kun_antallet_af_udeladte(filer):
    res, eksport = copy.deepcopy(filer)
    eksport["poster"].pop()
    eksport["relationer"] = [r for r in eksport["relationer"] if r["fra"] != "daa:test#003"]
    eksport["udeladt"] = {"poster": ["daa:test#003"], "personer": ["daa:test#003"], "foer_sha256": "0" * 64}
    plan = pf.lav_plan(eksport, res)
    assert plan["udeladt"] == 1 and "#003" not in json.dumps(plan)


@pytest.mark.parametrize("ret, ventet", [
    (lambda r, e: e.update(bopael="med"), "EKSPORT_FORMAT"),
    (lambda r, e: r.update(tekst_sha256="0" * 64), "LISTE_OG_EKSPORT_PASSER_IKKE"),
    (lambda r, e: next(x for x in e["relationer"] if x["type"] == "ægteskab").update(nr=3), "FORSLAG_VIELSE_IKKE_FUNDET"),
    (lambda r, e: next(x for x in e["relationer"] if x["type"] == "ægteskab").update(trykt="4. aug. 1976"), "FORSLAG_VIELSE_IKKE_FUNDET"),
    (lambda r, e: next(x for x in e["relationer"] if x["type"] == "ægteskab").update(fra="daa:test#099"), "FORSLAG_VIELSE_UDEN_POST"),
    (lambda r, e: e["poster"][0]["personer"][0].update(noegle="daa:test#098"), "FORSLAG_POST_UDEN_PERSON"),
    (lambda r, e: e["poster"][0].update(tekst=e["poster"][0]["tekst"].replace(" m. ", " og ")), "FORSLAG_AEGTEFAELLE_IKKE_FUNDET"),
    (lambda r, e: e["poster"][1].update(tekst=e["poster"][1]["tekst"].replace("2° m.", "1° m.")), "FORSLAG_VIELSE_TVETYDIG"),
])
def test_en_eksport_der_ikke_passer_stopper(filer, ret, ventet):
    res, eksport = copy.deepcopy(filer)
    ret(res, eksport)
    assert kode(pf.lav_plan, eksport, res) == ventet


@pytest.mark.parametrize("ret, ventet", [
    (lambda p: p["poster"][0]["forslag"].pop(), "FORSLAGSPLAN_AENDRET"),
    (lambda p: p.update(vielser_i_kilden=2), "FORSLAGSPLAN_AENDRET"),
])
def test_en_rettet_plan_afvises(filer, ret, ventet):
    plan = plan_af(filer)
    ret(plan)
    assert kode(pf.laes_plan, plan) == ventet


def _daek(p):
    """Den sidste posts stilling dækket, efter at forslaget blev lavet."""
    for d, k in ((p, "kildetekst"), (p["poster"][-1], "tekst")):
        d[k] = d[k].replace("vævermester", "█" * 11)


def _boejet(p):
    """Et bøjet ord fra adressen i den citerede tekst; det står ikke selv i klammen."""
    for d, k in ((p, "kildetekst"), (p["poster"][0], "tekst")):
        d[k] = d[k].replace("skovrider", "Hemmeligt")
    next(f for f in p["poster"][0]["forslag"] if f["value"] == "skovrider")["value"] = "Hemmeligt"


def _note(p):
    """Den sidste posts stilling står nu i en note om forældrene."""
    for d, k in ((p, "kildetekst"), (p["poster"][-1], "tekst")):
        d[k] = d[k].replace("* 11. nov. 1971, vævermester", "(F.: Bo, * 1920, vævermester")


@pytest.mark.parametrize("ret, ventet", [
    (_daek, "FORSLAG_KLAUSUL_UDELADT"),
    (lambda p: p["antal"].update({"event.marriage": 2}), "FORSLAG_ANTAL_VIELSER"),
    (lambda p: (p["antal"].update({"event.marriage": 2}), p.update(vielser_i_kilden=2)), "FORSLAG_ANTAL_VIELSER"),
    (lambda p: p["poster"][0]["forslag"][0].update(praedikat="relation.parent"), "FORSLAG_PRAEDIKAT"),
    (lambda p: p["poster"][0]["forslag"][0].update(klausuler=[]), "FORSLAG_UDEN_KLAUSUL"),
    (lambda p: p["poster"][0]["forslag"][0].update(value="En anden"), "FORSLAG_IKKE_I_KLAUSULEN"),
    (lambda p: p["poster"][0].update(char_from=1), "FORSLAG_POSITION"),
    (_note, "FORSLAG_ROERER_NOTE_OM_ANDRE"),
    (_boejet, "BOPAEL_I_TILLAEG"),
    (lambda p: p["poster"].append(p["poster"][0]), "FORSLAG_POST_DOBBELT"),
    (lambda p: p.update(kildetekst=p["kildetekst"] + " Lønvej 2"), "FORSLAG_KILDETEKST_ER_EN_ANDEN"),
])
def test_det_sidste_vaern_fanger_en_fejl_i_planen(filer, ret, ventet):
    plan = plan_af(filer)
    ret(plan)
    assert kode(pf.kontrol, plan, filer[1], filer[0]) == ventet


# ---- profiler og manifester

def profiler_af(plan, praedikater=ALLE):
    return pf.lav_profiler(plan, "proeve", "Prøve, s. {page_from}", praedikater)


def test_profilen_skal_have_hver_slags_planen_foreslaar(filer):
    plan = plan_af(filer)
    assert kode(profiler_af, plan, ["person.title"]) == "FORSLAG_PRAEDIKAT_MANGLER_I_PROFILEN"
    assert kode(profiler_af, plan, [*ALLE, "relation.parent"]) == "FORSLAG_PRAEDIKAT"
    assert kode(pf.lav_profiler, plan, "proeve", "uden sidetal", ALLE) == "FORSLAG_PROFIL"
    configs = [p["writer_config"] for p in profiler_af(plan)["profiler"]]
    assert all(c["tillaeg"] == {"grundlag": None, "bogtekst": "ny", "praedikater": sorted(ALLE)} for c in configs)


def test_manifesterne_har_en_operation_pr_post_og_tæller_sig_selv(filer):
    plan, imp = plan_af(filer), "0" * 8 + "-0000-4000-8000-" + "0" * 12
    prof = profiler_af(plan)
    omtaler = {p["record_key"]: f"{i:08d}-0000-4000-8000-000000000000" for i, p in enumerate(plan["poster"])}
    for trin, (klasse, navn) in pf.TRIN.items():
        m = pf.lav_manifest(plan, trin, prof, source_id=7, import_id=imp, omtaler=omtaler)
        assert m["expected_counts"][navn] == len(m["operations"]) == 6 and {o["dependency_class"] for o in m["operations"]} == {klasse}
        assert m["manifest_content_sha256"] == bim._sha({k: v for k, v in m.items() if k != "manifest_content_sha256"})
    claims = [c for o in m["operations"] for c in o["claims"]]
    assert {c["persona_role"] for c in claims if c["predicate"] != "mention.place"} == {"principal"} and all(c["cited_clauses"] for c in claims)


def test_en_post_uden_forslag_faar_intet_tomt_element(filer):
    plan, imp = plan_af(filer), "0" * 8 + "-0000-4000-8000-" + "0" * 12
    tom = next(p for p in plan["poster"] if not any(f["praedikat"] == "event.marriage" for f in p["forslag"]))
    for f in tom["forslag"]:
        plan["antal"][f["praedikat"]] -= 1
    tom["forslag"] = []
    plan["antal"] = {k: n for k, n in plan["antal"].items() if n}
    plan = omsum(plan)
    m = pf.lav_manifest(plan, "forslag", profiler_af(plan), source_id=7, import_id=imp)
    assert len(m["operations"]) == m["expected_counts"]["interpretation_proposals"] == len(plan["poster"]) - 1 and all(o["claims"] for o in m["operations"])


@pytest.mark.parametrize("raa, tegn, fundet", [("1950", "*", "1950"), ("1960", "*", None), ("1990", "†", "1990"), ("1950", "†", None), ("1922", "*", None)])
def test_en_dato_er_kun_fundet_lige_efter_sit_eget_tegn(raa, tegn, fundet):
    tekst = "Hans (søn af Ole, * 1922), * 1950 i Prøveby, lærer 1960, † 1990."
    s = pf._find_dato(tekst, raa, 0, len(tekst), tegn)
    assert (tekst[slice(*s)] if s else None) == fundet


def test_manifestet_afviser_en_fremmed_profil_import_og_omtale(filer):
    plan, imp = plan_af(filer), "0" * 8 + "-0000-4000-8000-" + "0" * 12
    prof = profiler_af(plan)
    andre = copy.deepcopy(prof)
    andre["profiler"][0]["writer_config"]["tillaeg"]["bogtekst"] = "ingen"
    assert kode(pf.lav_manifest, plan, "kilde", andre, source_id=7, import_id=imp) == "FORSLAGSPROFIL_AENDRET"
    assert kode(pf.lav_manifest, plan, "kilde", prof | {"plan_sha256": "0" * 64}, source_id=7, import_id=imp) == "FORSLAGSPROFIL_PASSER_IKKE"
    assert kode(pf.lav_manifest, plan, "kilde", prof, source_id=-7, import_id=imp) == "FORSLAG_IMPORT"
    assert kode(pf.lav_manifest, plan, "persona", prof, source_id=7, import_id=imp, omtaler={}) == "FORSLAG_OMTALER_PASSER_IKKE"


# ---- kommandolinjen

def test_kommandolinjen_skriver_privat_og_kun_antal(filer, tmp_path, capsys):
    (tmp_path / "poster.json").write_text(json.dumps(filer[0]))
    (tmp_path / "e.json").write_text(json.dumps(filer[1]))
    ud = tmp_path / "plan.json"
    assert pf.main(["plan", str(tmp_path / "e.json"), "--poster", str(tmp_path / "poster.json"), "--ud", str(ud)]) == 0
    assert ud.stat().st_mode & 0o777 == 0o600
    vist = capsys.readouterr().out
    assert '"vielser_i_kilden": 3' in vist and not any(x in vist for x in ("Hans", "Karen", "1950"))


def test_en_eksport_med_udeladte_kraever_den_uden(filer, tmp_path, capsys):
    foer = filer[1]
    eksport = copy.deepcopy(foer)
    eksport["poster"].pop()
    eksport["relationer"] = [r for r in eksport["relationer"] if r["fra"] != "daa:test#003"]
    eksport["udeladt"] = {"poster": ["daa:test#003"], "personer": ["daa:test#003"], "valgte": ["daa:test#003"], "foer_sha256": kontrolsum(foer)}
    for navn, d in (("poster", filer[0]), ("e", eksport), ("foer", foer), ("andre", foer | {"udgave": "x"})):
        (tmp_path / f"{navn}.json").write_text(json.dumps(d))
    ud = tmp_path / "plan.json"
    args = ["plan", str(tmp_path / "e.json"), "--poster", str(tmp_path / "poster.json"), "--ud", str(ud), "--slaegtsnavn", "Testslægt"]
    for ekstra in ([], ["--foer", str(tmp_path / "andre.json")]):
        assert pf.main([*args, *ekstra]) == 2 and not ud.exists()
        assert "FORSLAG_UDELAD_IKKE_EFTERPROEVET" in capsys.readouterr().err
    assert pf.main([*args, "--foer", str(tmp_path / "foer.json")]) == 0


def test_en_plan_med_et_spor_af_den_udeladte_bliver_ikke_liggende(filer, tmp_path, monkeypatch, capsys):
    foer = filer[1]
    eksport = copy.deepcopy(foer)
    eksport["poster"].pop()
    eksport["relationer"] = [r for r in eksport["relationer"] if r["fra"] != "daa:test#003"]
    eksport["udeladt"] = {"poster": ["daa:test#003"], "personer": ["daa:test#003"], "valgte": ["daa:test#003"], "foer_sha256": kontrolsum(foer)}
    ægte = pf.lav_plan
    monkeypatch.setattr(pf, "lav_plan", lambda *a: ægte(*a) | {"note": "Vera Ophelia"})
    for navn, d in (("poster", filer[0]), ("e", eksport), ("foer", foer)):
        (tmp_path / f"{navn}.json").write_text(json.dumps(d))
    ud = tmp_path / "plan.json"
    assert pf.main(["plan", str(tmp_path / "e.json"), "--poster", str(tmp_path / "poster.json"), "--ud", str(ud), "--foer", str(tmp_path / "foer.json"), "--slaegtsnavn", "Testslægt"]) == 2
    assert not ud.exists() and "UDELADT_STAAR_STADIG" in capsys.readouterr().err

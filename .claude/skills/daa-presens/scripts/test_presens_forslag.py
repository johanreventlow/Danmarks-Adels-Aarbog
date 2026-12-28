"""Prøver af `presens_forslag.py` (#883 opgave 12b): fra listens eksport til kernens forslag.  Alle navne og datoer er opdigtede."""
import copy
import json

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


# ---- bevidste fejl i planen

def test_bopael_i_den_stoettende_klausul_stopper(filer):
    res, eksport = copy.deepcopy(filer)
    p = eksport["poster"][0]
    p["tekst"] = p["tekst"].replace("skovrider,", "skovrider paa Hemmelig Allé 3,")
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


@pytest.mark.parametrize("ret, ventet", [
    (_daek, "FORSLAG_KLAUSUL_UDELADT"),
    (lambda p: p["antal"].update({"event.marriage": 2}), "FORSLAG_ANTAL_VIELSER"),
    (lambda p: p["poster"][0]["forslag"][0].update(praedikat="relation.parent"), "FORSLAG_PRAEDIKAT"),
    (lambda p: p["poster"][0]["forslag"][0].update(klausuler=[]), "FORSLAG_UDEN_KLAUSUL"),
    (lambda p: p["poster"][0]["forslag"][0].update(value="En anden"), "FORSLAG_IKKE_I_KLAUSULEN"),
    (lambda p: p["poster"][0].update(char_from=1), "FORSLAG_POSITION"),
    (lambda p: p["poster"].append(p["poster"][0]), "FORSLAG_POST_DOBBELT"),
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

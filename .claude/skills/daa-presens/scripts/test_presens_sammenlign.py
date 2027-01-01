"""Alle personer her er opdigtede (repoet er offentligt)."""
import json
import stat
from pathlib import Path

import pytest

import presens_sammenlign as ps
from validate import derive_date_info


def dato(d, sted=None, sogn=None):
    return {"raa": d or "", "min": d, "max": d, "sted": sted, "sogn": sogn}


def node(udg, nr, navn, foedt=None, rolle="post", **kw):
    n = {"id": f"{udg}#{nr}", "udgave": udg, "rolle": rolle, "navn": navn, "kaldenavn": None, "koen": "mand",
         "foedsel": dato(foedt), "doed": dato(None), "titel": None, "foedenavn": None, "stilling": [],
         "foraelder": None, "vielser": []}
    return n | kw


def koer(*udgaver, rettelser=None, prosa=None):
    par = [(ns[0]["udgave"], ns) for ns in udgaver]
    ident, grunde, mulige = ps.kobl([ns for _, ns in par], rettelser, {"prøve"})
    return ident, ps.sammenlign(par, ident, {"prøve"}, prosa), grunde, mulige


def udfald(r, k):
    return [(x["udgave"], x["udfald"], x["nuance"]) for x in r if x["oplysning"] == k]


# --- kobling

@pytest.mark.parametrize("a,b", [("Carl Ludvig", "Karl Ludwig"), ("Christoph", "Kristof"), ("Edvard", "Eduard")])
def test_stavevarianter_med_samme_foedselsdato_er_samme_person(a, b):
    ident, r, *_ = koer([node("A", 1, a, "1950-01-02")], [node("B", 9, b, "1950-01-02")])
    assert ident["A#1"] == ident["B#9"]
    assert udfald(r, "navn") == [("B", "bekraeftet", "anden stavemåde")]


def test_samme_foedselsdato_uden_faelles_navn_kobles_ikke_men_vises():
    ident, _, _, mulige = koer([node("A", 1, "Anton", "1950-01-02")], [node("B", 1, "Børge", "1950-01-02")])
    assert ident["A#1"] != ident["B#1"]
    assert [m["hvorfor"] for m in mulige] == ["SAMME_DAG"]


def test_tvillinger_med_faelles_mellemnavn_holdes_adskilt():
    a = [node("A", 1, "Anton Emil Frederik", "1950-01-02"), node("A", 2, "Børge Emil Frederik", "1950-01-02")]
    b = [node("B", 1, "Børge Emil Frederik", "1950-01-02"), node("B", 2, "Anton Emil Frederik", "1950-01-02")]
    ident, *_ = koer(a, b)
    assert ident["A#1"] == ident["B#2"] != ident["A#2"] == ident["B#1"]


def test_to_lige_gode_koblinger_stopper():
    # to identiteter med samme dag og navn opstår kun, når et menneske har sagt »forskellige«
    with pytest.raises(ps.SammenligningsFejl, match="FLERE_MULIGE:C#1"):
        koer(*([node(u, 1, "Anton Emil", "1950-01-02")] for u in "ABC"),
             rettelser={"forskellige": [{"a": "A#1", "b": "B#1"}]})


def test_menneskets_kobling_gaar_forud():
    ident, _, grunde, _ = koer([node("A", 1, "Anton", "1950-01-02")], [node("B", 1, "Børge", "1960-01-02")],
                               rettelser={"samme": [{"a": "B#1", "b": "A#1"}]})
    assert ident["A#1"] == ident["B#1"] and grunde[-1]["regel"] == "AFGJORT"


def _par(udg, foedt_partner):
    return [node(udg, 1, "Anton Emil", "1950-01-02",
                 vielser=[{"nr": 1, "partner": f"{udg}#1/v1", "dato": dato("1980-05-05"), "skilt": False}]),
            node(udg, "1/v1", "Clara Dagmar", foedt_partner, "partner", koen="kvinde", partner_til=f"{udg}#1")]


def test_aegtefaelle_med_to_foedselsaar_er_samme_person_og_modstrid():
    ident, r, *_ = koer(_par("A", "1951-03-03"), _par("B", "1952-03-03"))
    assert ident["A#1/v1"] == ident["B#1/v1"]
    assert udfald(r, "foedsel_dato") == [("B", "bekraeftet", None), ("B", "modstrid", None)]
    assert [x["udfald"] for x in r if x["oplysning"].startswith("vielse_dato")] == ["bekraeftet"]


# --- udfald

def test_ikke_genfundet_meldes_en_gang_og_siger_aldrig_doed():
    x, y = node("A", 1, "Anton", "1950-01-02"), node("A", 2, "Børge", "1960-01-02")
    _, r, *_ = koer([x, y], [node("B", 1, "Anton", "1950-01-02")], [node("C", 1, "Anton", "1950-01-02")])
    assert udfald(r, "person") == [("B", "ikke_genfundet", "ingen oplysning om hvorfor")]


def test_kendt_doed_naevnes_naar_en_person_falder_ud():
    y = node("A", 2, "Børge", "1960-01-02", doed=dato("1999-01-01"))
    _, r, *_ = koer([node("A", 1, "Anton", "1950-01-02"), y], [node("B", 1, "Anton", "1950-01-02")])
    assert udfald(r, "person") == [("B", "ikke_genfundet", "kendt død")]


def test_ny_stilling_er_aendret_og_ny_foedested_er_modstrid():
    a = node("A", 1, "Anton", stilling=["smed"], foedsel=dato("1950-01-02", "Prøveby"))
    b = node("B", 1, "Anton", stilling=["møller"], foedsel=dato("1950-01-02", "Andenstad"))
    _, r, *_ = koer([a], [b])
    assert udfald(r, "stilling") == [("B", "aendret", None)]
    assert udfald(r, "foedsel_sted") == [("B", "modstrid", None)]


def test_kortere_navn_sletter_ikke_det_fulde():
    _, r, *_ = koer([node("A", 1, "Anton Emil Frederik", "1950-01-02")], [node("B", 1, "Anton Emil", "1950-01-02")],
                    [node("C", 1, "Anton Emil Frederik", "1950-01-02")])
    assert udfald(r, "navn") == [("B", "bekraeftet", "kortere"), ("C", "bekraeftet", None)]


@pytest.mark.parametrize("gl,ny,svar", [
    (("1950-01-01", "1950-12-31"), ("1950-03-03", "1950-03-03"), ("nyt", "mere præcis")),
    (("1950-03-03", "1950-03-03"), ("1950-01-01", "1950-12-31"), ("bekraeftet", "mindre præcis")),
    (("1950-03-03", "1950-03-03"), ("1950-03-04", "1950-03-04"), ("modstrid", None))])
def test_datoer(gl, ny, svar):
    assert ps.bedoem("foedsel_dato", gl, ny) == svar


@pytest.mark.parametrize("gl,ny,svar", [
    ("Anna Maria", "Marie Anna", ("bekraeftet", "anden stavemåde")),
    ("Anton Gert", "Anton Gerd Emil", ("nyt", "mere fuldstændigt")),
    ("Anton René", "Anton Rene", ("bekraeftet", None)),
    ("Clara Smed", "Clara Mølleby", ("modstrid", "navneled"))])
def test_navne(gl, ny, svar):
    assert ps.bedoem("navn", ps.navneled(gl), ps.navneled(ny)) == svar


def test_partnerens_titel_kan_staa_i_stamtavlens_navn():
    a = node("A", 1, "Clara Prøvesen", "1950-01-02", titel="Grevinde")
    b = node("B", 1, "Clara grevinde Prøvesen", "1950-01-02")
    _, r, *_ = koer([a], [b], prosa="B")
    assert udfald(r, "titel") == [("B", "bekraeftet", "i prosaen")]


def test_stilling_slaas_op_i_stamtavlens_prosa():
    a = node("A", 1, "Anton", "1950-01-02", stilling=["smed", "møller"])
    b = node("B", 1, "Anton", "1950-01-02", prosa="Var i mange år smed i Prøveby.")
    _, r, *_ = koer([a], [b], prosa="B")
    assert udfald(r, "stilling") == [("B", "aendret", "delvis i prosaen (1 af 2)")]


@pytest.mark.parametrize("sogn,prosa,svar", [
    ("G.", "døbt i Garnisons Kirke", ("ikke_genfundet", "forkortelsen er for kort til opslag")),
    ("Prøv.", "døbt i Prøvekirken", ("bekraeftet", "i prosaen")),
    ("Prøveby K.", "døbt i Prøveby Kirke", ("bekraeftet", "i prosaen")),
    ("Prøveby K.", "døbt i Andenstad", ("ikke_genfundet", None))])
def test_daabskirke_i_prosaen(sogn, prosa, svar):
    assert ps._i_prosa("foedsel_sogn", {"v": sogn, "raa": sogn}, [{"navn": "Anton", "prosa": prosa}]) == svar


def test_prosaopslag_kraever_hele_ord():
    assert ps._i_prosa("stilling", {"v": ["læge"], "raa": "læge"}, [{"navn": "Anton", "prosa": "Dyrlæge i Prøveby"}])[0] \
        == "ikke_genfundet"


def test_foedenavn_i_den_ene_udgave_er_ikke_modstrid():
    a = node("A", 1, "Clara Smed", "1950-01-02", foedenavn="Mølleby")
    _, r, *_ = koer([a], [node("B", 1, "Clara Mølleby", "1950-01-02")])
    assert udfald(r, "navn") == [("B", "bekraeftet", "fødenavn")]


# --- stamtavlen

def stampost(linje, nr, navn, **kw):
    return {"linje": linje, "nr": nr, "nr_label": str(nr), "navn": navn, "koen": "mand", "facts": [],
            "aegteskaber": [], "narrative": "", "boern": None} | kw


def test_boern_hoerer_til_foraelderens_egen_linje():
    ns = ps.noder_af_stamtavle([
        stampost("I", 1, "Anton", boern={"nr_range": [5, 5], "linje": "II"}),
        stampost("II", 1, "Børge", boern={"nr_range": [5, 5], "linje": None}),
        stampost("II", 5, "Carl")], "S")
    assert next(n for n in ns if n["id"] == "S#II-5")["foraelder"] == "S#II-1"


def test_gammel_stamtavles_trykte_dato_laeses():
    n, = ps.noder_af_stamtavle([stampost("I", 1, "Anton", facts=[
        {"faktatype": "fødsel", "date_raw": "* 28. Febr. 1877", "date_min": None}])], "S")
    assert (n["foedsel"]["min"], n["foedsel"]["max"]) == ("1877-02-28", "1877-02-28")


# --- hele kæden

def _liste(udg, **kw):
    p = {"id": f"{udg}#001", "adresse": {"afsnit": None}, "overhoved": None, "slaegtskab": None, "koen": "mand",
         "foraelder": None, "navn": "Anton Emil", "kaldenavn": None, "titel": None, "foedenavn": None,
         "stilling_foran": None, "oevrigt": [], "foedsel": dato("1950-01-02"), "doed": None, "aegteskaber": [],
         "foraeldre": [], "bopael": "Hemmelig Allé 7"}
    return {"udgave": udg, "ulaeste_linjer": [], "afvigelser": [], "poster": [p]} | kw


def _filer(tmp_path, *res):
    ud = []
    for i, x in enumerate(res):
        (tmp_path / f"{i}.json").write_text(json.dumps(x), encoding="utf-8")
        ud.append(str(tmp_path / f"{i}.json"))
    return ud


def test_cli_viser_kun_antal_skriver_privat_og_udelader_bopael(tmp_path, capsys):
    ud = tmp_path / "ud.json"
    assert ps.main(_filer(tmp_path, _liste("A"), _liste("B")) + ["--ud", str(ud)]) == 0
    ude = capsys.readouterr().out
    assert "Anton" not in ude and "1950" not in ude
    assert stat.S_IMODE(ud.stat().st_mode) == 0o600
    assert "Hemmelig" not in ud.read_text(encoding="utf-8")


def test_uren_liste_afvises(tmp_path, capsys):
    assert ps.main(_filer(tmp_path, _liste("A", ulaeste_linjer=[1]))) == 2
    assert "LISTEN_ER_IKKE_REN" in capsys.readouterr().err


def _stam(tmp_path, navn, foedt):
    p = stampost("I", 1, "Anton Emil", facts=[{"faktatype": "fødsel", "date_raw": foedt}])
    fremmed = stampost("I", 2, "Fremmed Person", facts=[{"faktatype": "fødsel", "date_raw": "4. maj 1800"}])
    (tmp_path / navn).write_text(json.dumps([p, fremmed]), encoding="utf-8")
    return str(tmp_path / navn)


def test_cli_med_to_stamtavler_og_forklaret_forskel(tmp_path, capsys):
    ny, gl, k, ud = _stam(tmp_path, "ny", "2. jan. 1950"), _stam(tmp_path, "gl", "2. jan. 1950"), tmp_path / "k", tmp_path / "u"
    k.write_text(json.dumps({"forklaret": [
        {"node": "S#I-1", "oplysning": "foedsel_dato", "udfald": "bekraeftet", "grund": "set efter"}]}), encoding="utf-8")
    arg = _filer(tmp_path, _liste("A")) + ["--stamtavle", ny, "--stamtavle-udgave", "S", "--gammel-stamtavle", gl,
                                           "--gammel-udgave", "G", "--rettelser", str(k), "--ud", str(ud)]
    assert ps.main(arg) == 0
    res = json.loads(ud.read_text(encoding="utf-8"))
    assert res["udgaver"] == ["G", "A", "S"]
    assert not [x for x in res["udfald"] if x["oplysning"] == "person"]     # den fremmede tælles ikke med
    assert [x["nuance"] for x in res["udfald"] if "foer_afgoerelse" in x] == ["set efter"]
    k.write_text(k.read_text().replace("S#I-1", "S#I-9"), encoding="utf-8")
    capsys.readouterr()
    assert ps.main(arg) == 2 and "AFGOERELSE_RAMMER_IKKE" in capsys.readouterr().err


def test_cli_viser_hvor_mange_koblinger_der_ikke_blev_brugt(tmp_path, capsys):
    k, filer = tmp_path / "k", _filer(tmp_path, _liste("A"), _liste("B"))
    for par, antal in (([], 0), ([("A#001", "B#001"), ("A#001", "C#001"), ("C#001", "C#002")], 2)):
        k.write_text(json.dumps({"samme": [{"a": a, "b": b} for a, b in par], "forskellige": [{"a": "A#001", "b": "C#009"}][:len(par)]}), encoding="utf-8")
        assert ps.main([*filer, "--rettelser", str(k)]) == 0
        ude = capsys.readouterr().out
        assert json.loads(ude.splitlines()[0])["ubrugte_koblinger"] == (antal and antal + 1) and "#" not in ude


# --- fund fra slutreviewet

def _gift(udg, *koner):
    m = node(udg, 1, "Anton Emil", "1950-01-02", vielser=[
        {"nr": i, "partner": f"{udg}#1/v{i}", "dato": dato(viet), "skilt": False} for i, (_, _, viet) in enumerate(koner, 1)])
    return [m] + [node(udg, f"1/v{i}", navn, foedt, "partner", koen="kvinde", partner_til=f"{udg}#1", viet=dato(viet))
                  for i, (navn, foedt, viet) in enumerate(koner, 1)]


def test_to_hustruer_med_samme_kaldenavn_er_to_personer():
    a = ("Clara Holm", "1951-03-03", "1975-05-05")
    ident, *_ = koer(_gift("A", a), _gift("B", a, ("Clara Vang", "1960-04-04", "1990-06-06")))
    assert ident["A#1/v1"] == ident["B#1/v1"] != ident["B#1/v2"]
    ident, *_ = koer(_gift("A", a), _gift("B", ("Clara Vang", "1960-04-04", "1990-06-06")))
    assert ident["A#1/v1"] != ident["B#1/v1"]


def test_ti_aars_forskel_er_samme_hustru_naar_vielsen_er_den_samme():
    ident, r, *_ = koer(_gift("A", ("Clara Holm", "1951-03-03", "1975-05-05")), _gift("B", ("Clara Holm", "1961-03-03", "1975-05-05")))
    assert ident["A#1/v1"] == ident["B#1/v1"] and ("B", "modstrid", None) in udfald(r, "foedsel_dato")


def test_to_boern_med_samme_navn_i_samme_udgave_slaas_ikke_sammen():
    far = [node(u, 1, "Anton Emil", "1950-01-02") for u in "AB"]
    ident, *_ = koer([far[0], node("A", 2, "Ole", "1980-01-01", foraelder="A#1")],
                     [far[1], node("B", 2, "Ole", "1980-01-01", foraelder="B#1"), node("B", 3, "Ole", None, foraelder="B#1")])
    assert ident["A#2"] == ident["B#2"] != ident["B#3"]


def _soeskende(a, b, kald=(None, None), foedt="1980-01-01"):
    return koer([node("A", 1, "Anton Emil", "1950-01-02"), node("A", 2, a, None, foraelder="A#1", kaldenavn=kald[0])],
                [node("B", 1, "Anton Emil", "1950-01-02"), node("B", 2, b, foedt, foraelder="B#1", kaldenavn=kald[1])])


@pytest.mark.parametrize("a, b, kald, ens", [
    ("Carl Frederik Otto", "Hans Frederik Otto", (None, None), False), ("Carl Frederik", "Carl Otto", (None, None), False), ("Carl Otto Prøve", "Carl Frederik", (None, None), False),
    ("Carl Frederik Otto", "Carl Otto", (None, None), True), ("Carl Prøve", "Carl Otto", (None, None), True), ("Hans Otto", "Otto", (None, "Otto"), True), ("Karl Otto", "Carl Otto Prøve", (None, None), True)])
def test_en_bror_kobles_ikke_gennem_foraelderen(a, b, kald, ens):
    """To søskende i hver sin udgave, den ene uden fødselsdag: fælles navneled er ikke nok, når fornavnene strider."""
    ident, _, grunde, mulige = _soeskende(a, b, kald)
    assert (ident["A#2"] == ident["B#2"]) is ens
    assert [m["hvorfor"] for m in mulige] == ([] if ens else ["SAMME_FORAELDER"])
    assert ("FORAELDER_OG_NAVN" in {g["regel"] for g in grunde}) is ens


def test_enkens_mand_uden_navn_kobles_paa_vielsen_og_giver_en_doedsdato():
    enke = node("B", 1, "Clara Holm", "1951-03-03", koen="kvinde")
    mand = node("B", "1/v1", None, None, "partner", partner_til="B#1", viet=dato("1975-05-06"), doed=dato("1999-09-09"),
                vielser=[{"nr": 1, "partner": "B#1", "dato": dato("1975-05-06"), "skilt": False}])
    ident, r, *_ = koer(_gift("A", ("Clara Holm", "1951-03-03", "1975-05-05")), [enke, mand])
    assert ident["B#1/v1"] == ident["A#1"]
    assert udfald(r, "doed_dato") == [("B", "nyt", None)]
    assert [x["udfald"] for x in r if x["oplysning"].startswith("vielse_dato")] == ["modstrid"]
    assert udfald(r, "navn") == [("B", "bekraeftet", None)] and udfald(r, "person") == []


def test_oplysning_fra_en_aeldre_liste_holdes_ogsaa_op_mod_stamtavlen():
    y = node("A", 2, "Børge", "1960-01-02", titel="greve")
    _, r, *_ = koer([node("A", 1, "Anton", "1950-01-02"), y], [node("B", 1, "Anton", "1950-01-02")],
                    [node("C", 1, "Anton", "1950-01-02"), node("C", 2, "Børge", "1960-01-02", prosa="")], prosa="C")
    assert udfald(r, "titel") == [("C", "ikke_genfundet", None)]


def _enke(udg, viet="1975-05-05"):
    return [node(udg, 1, "Clara Holm", "1951-03-03", koen="kvinde"),
            node(udg, "1/v1", None, None, "partner", partner_til=f"{udg}#1", viet=dato(viet), doed=dato("1999-09-09"),
                 vielser=[{"nr": 1, "partner": f"{udg}#1", "dato": dato(viet), "skilt": False}])]


def test_enkens_mand_faar_navn_af_en_senere_kilde():
    kone = ("Clara Holm", "1951-03-03", "1975-05-05")
    ident, r, grunde, _ = koer(_enke("A"), _gift("B", kone))
    assert ident["A#1/v1"] == ident["B#1"] and "ENKENS_MAND" in {g["regel"] for g in grunde}
    assert ("B", "nyt", None) in udfald(r, "navn")
    ident, *_ = koer(_enke("A"), [node("B", "2/f1", "Anton Emil", "1950-01-02", "foraelder")], _gift("C", kone))
    assert ident["A#1/v1"] == ident["B#2/f1"] == ident["C#1"]           # far i en note, før vielsen er kendt
    ident, *_ = koer(_enke("A", "1960-01-01"), _gift("B", kone))        # en anden vielse er en anden mand
    assert ident["A#1/v1"] != ident["B#1"]
    koer(_enke("A"), [node("B", 1, "Børge", "1960-01-02"), node("B", 2, None)])     # en unavngiven post i en stamtavle


def test_enkens_mand_maa_ogsaa_staa_som_far_i_samme_udgave():
    far = node("B", "2/f1", "Anton Emil", "1950-01-02", "foraelder")
    ident, *_ = koer(_gift("A", ("Clara Holm", "1951-03-03", "1975-05-05")), [*_enke("B"), far])
    assert ident["A#1"] == ident["B#1/v1"] == ident["B#2/f1"]


def test_ny_hustru_uden_foedselsdato_er_ikke_den_gamle():
    ident, *_ = koer(_gift("A", ("Clara Holm", "1951-03-03", "1975-05-05")), _gift("B", ("Clara Vang", None, "1990-06-06")))
    assert ident["A#1/v1"] != ident["B#1/v1"]


def test_enkens_vielse_med_et_aars_forskel_vises_som_muligt_traef():
    ident, _, _, mulige = koer(_enke("A", "1976-05-05"), _gift("B", ("Clara Holm", "1951-03-03", "1975-05-05")))
    assert ident["A#1/v1"] != ident["B#1"]
    assert [(m["node"], m["identitet"], m["hvorfor"]) for m in mulige] == [("A#1/v1", ident["B#1"], "ENKENS_VIELSE_NAER")]


def test_sognet_fra_en_aeldre_liste_slaas_op_i_stamtavlens_prosa():
    def y(udg, sogn, **kw):
        n = node(udg, 2, "Børge", "1960-01-02", **kw)
        n["foedsel"] = n["foedsel"] | {"sogn": sogn}
        return n
    _, r, *_ = koer([y("A", "Prøve K.")], [y("B", None)], [y("C", None, prosa="Døbt i Prøve Kirke.")], prosa="C")
    assert [x[0] for x in udfald(r, "foedsel_sogn")] == ["B", "C"]      # meldt væk i B, og alligevel holdt op mod C
    assert udfald(r, "foedsel_sogn")[1][1] == "bekraeftet"


# --- faste koblinger uden fødselsdato (#883)

def test_fast_kobling_i_samme_liste_uden_foedselsdato():
    ident, _, grunde, _ = koer([node("A", 1, "Anton"), node("A", 2, "Anton Emil")],
                               rettelser={"samme": [{"a": "A#1", "b": "A#2"}]})
    assert ident["A#1"] == ident["A#2"] and [g["regel"] for g in grunde] == ["NY", "AFGJORT"]


@pytest.mark.parametrize("a,b", [("B#2", "B#3"), ("B#3", "B#2")])
def test_fast_kobling_foelger_den_af_de_to_der_er_kendt(a, b):
    # B#3 er kendt gennem sin far; B#2 staar foerst og er kun koblet til B#3
    far = [node(u, 1, "Anton Emil", "1950-01-02") for u in "AB"]
    ident, *_ = koer([far[0], node("A", 2, "Ole", foraelder="A#1")],
                     [far[1], node("B", 2, "Ole Prøve"), node("B", 3, "Ole", foraelder="B#1")],
                     rettelser={"samme": [{"a": a, "b": b}]})
    assert ident["A#2"] == ident["B#2"] == ident["B#3"]


def test_flere_faste_koblinger_paa_samme_person_gaelder_alle():
    ident, *_ = koer([node("A", 1, "Anton"), node("A", 2, "Børge"), node("A", 3, "Carl")],
                     rettelser={"samme": [{"a": "A#1", "b": "A#2"}, {"a": "A#1", "b": "A#3"}]})
    assert ident["A#1"] == ident["A#2"] == ident["A#3"]


@pytest.mark.parametrize("par", [[(1, 3), (2, 3)], [(1, 2), (2, 3)], [(3, 2), (1, 3)]])
def test_faste_koblinger_er_en_gruppe_uanset_raekkefoelgen(par):
    def ens(*udg):
        return len(set(koer(*udg, rettelser={"samme": [{"a": f"{x}#{a}", "b": f"{y}#{b}"} for (x, a), (y, b) in kanter]})[0].values()))
    kanter = [(("A", a), ("A", b)) for a, b in par]
    assert ens([node("A", 1, "Anton"), node("A", 2, "Børge"), node("A", 3, "Carl")]) == 1
    # to i den første udgave er kun bundet sammen gennem den i den næste
    kanter = [(("A", 1), ("B", 1)), (("A", 2), ("B", 1))]
    assert ens([node("A", 1, "Anton"), node("A", 2, "Børge")], [node("B", 1, "Carl")]) == 1


@pytest.mark.parametrize("raekke", [(1, 2, 3, 4, 5), (1, 3, 2, 4, 5), (1, 2, 4, 5, 3)])
def test_boern_og_aegtefaeller_venter_paa_en_udsat_post(raekke):
    """B#2 er kun kendt gennem den faste kobling til B#3; hans søn, sønnesøn og kone skal genkendes, når han er sat."""
    gl = [node("A", 1, "Anton Emil", "1950-01-02"), node("A", 2, "Ole", foraelder="A#1"), node("A", 4, "Per", foraelder="A#2"),
          node("A", 5, "Svend", foraelder="A#4")]
    ny = {1: node("B", 1, "Anton Emil", "1950-01-02"), 2: node("B", 2, "Kaldet"), 3: node("B", 3, "Ole", foraelder="B#1"),
          4: node("B", 4, "Per", foraelder="B#2"), 5: node("B", 5, "Svend", foraelder="B#4")}
    for m, n in ((gl[1], "A#2/v1"), (ny[2], "B#2/v1")):
        m["vielser"] = [{"nr": 1, "partner": n, "dato": {}, "skilt": False}]
    def kone(u, til):
        return node(u, 0, "Ida Holm") | {"id": f"{til}/v1", "rolle": "partner", "partner_til": til, "viet": {}}
    ident, *_ = koer([*gl, kone("A", "A#2")], [*(ny[x] for x in raekke), kone("B", "B#2")],
                     rettelser={"samme": [{"a": "B#2", "b": "B#3"}]})
    assert [ident[f"B#{x}"] for x in (2, 4, 5, "2/v1")] == [ident[f"A#{x}"] for x in (2, 4, 5, "2/v1")]


def test_en_kobling_der_strider_mod_forskellige_stopper():
    a, b = [node("A", 1, "Anton"), node("A", 2, "Børge")], {"a": "A#1", "b": "A#2"}
    with pytest.raises(ps.SammenligningsFejl, match="FAST_KOBLING_UDEN_VIRKNING"):
        koer(a, rettelser={"samme": [b], "forskellige": [b]})
    assert len(set(koer(a, rettelser={"samme": [{"a": "A#1", "b": "A#9"}]})[0].values())) == 2      # en node, der ikke er med nu


def test_boern_i_ring_stopper_ikke_programmet():
    ny = [node("B", 1, "Anton", foraelder="B#2"), node("B", 2, "Ole", foraelder="B#1"), node("B", 3, "Per")]
    ident, *_ = koer([node("A", 1, "Finn")], ny, rettelser={"samme": [{"a": "B#1", "b": "B#3"}]})
    assert ident["B#1"] == ident["B#3"]


FAELLES = json.loads((Path(__file__).resolve().parents[4] / "tests" / "fixtures" / "navneled-cases.json").read_text(encoding="utf-8"))


@pytest.mark.parametrize("c", FAELLES["navne"], ids=lambda c: c["navn"])
def test_navneled_ens_med_sql(c):
    """Samme fil læses af gruppen nye_navneled i tests/sql/test-tillaeg-kerne.sql (private.tillaeg_navneled)."""
    assert [ps.lydnoegle(x) for x in ps.navneled(c["navn"])] == c["led"]


@pytest.mark.parametrize("c", [c for c in FAELLES["datoer"] if "kun_sql" not in c], ids=lambda c: c["raa"])
def test_datoer_ens_med_sql(c):
    """private.tillaeg_dato skal give de samme grænser som derive_date_info på de former, filen har."""
    d = derive_date_info(c["raa"])
    assert (d["date_min"], d["date_max"]) == (c["min"], c["max"])

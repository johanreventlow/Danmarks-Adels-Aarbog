"""Tests for 7b L1b Task 20f: udvælgerkontrakterne (rygrad_udvaelg), B35i, B34i, B37r/B37q, B35f og kort_samme:<person_id>.

Alle data er opdigtede. Byggerne er de rigtige (test_koen_regel/test_family_create_manifest-fixtures); driverens fakes kommer fra
test_rygrad_kaede.
"""
from __future__ import annotations

import copy
import json
import re
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import kandidatgate as kg  # noqa: E402
import rygrad_udvaelg as ru  # noqa: E402
import run_import_chain as rc  # noqa: E402
from test_family_create_manifest import _barn, _element as _familie_element  # noqa: E402
from test_godkendelse_manifest import _disp, _kode, _kort_valg, _pakke  # noqa: E402
from test_koen_regel import K1, K2, K3, PROFIL, _kilde  # noqa: E402
from test_rygrad_kaede import (H, IMPORT_ID, Gate, Miljoe, Psql, Runner, _miljoe, element, klasse_ekstra)  # noqa: E402,F401

KOERSEL = 1


def _ramme(**ekstra):
    return {"import_id": IMPORT_ID, "koersel": KOERSEL, "kort": [], **ekstra}


def _koen_element(kilder, persona_key="pk-1", opretter=True, kort_samme=False):
    return {"dependency_class": "koen_rule", "noegle": {"persona_key": persona_key},
            "grundlag": {"persona_key": persona_key, "er_oprettelsespersona": opretter, "kort_samme": kort_samme, "kilder": kilder}}


def _koen_data(elementer, antal=None):
    antal = antal if antal is not None else {e["noegle"]["persona_key"]: sum(1 for k in e["grundlag"]["kilder"] if k["status"] != "rejected")
                                              for e in elementer}
    return _ramme(elementer=elementer, antal_kilder=antal)


def _fejl(klasse, data, **kw):
    with pytest.raises(ru.UdvaelgFejl) as e:
        ru.valider_udvaelg(klasse, data, **kw)
    assert e.value.kode == "KAEDE_UDVAELG_UGYLDIG" and str(e.value).startswith("KAEDE_UDVAELG_UGYLDIG: ")
    return str(e.value)


# --- rammen og elementformen -------------------------------------------------------------------------------------------------

def test_gyldig_udvaelger_giver_kortene():
    kort = {"art": "koen", "noegle": {"persona_key": "pk-1", "klasse": "koen_rule"}, "grund": "uenig", "input_sha256": H("a")}
    data = {**_koen_data([_koen_element([_kilde("titelord", K1, "greve")])]), "kort": [kort]}
    assert ru.valider_udvaelg("koen_rule", data) == [kort]


@pytest.mark.parametrize("aendring", [
    {"ekstra": 1}, {"koersel": 0}, {"koersel": True}, {"koersel": "1"}, {"import_id": "ikke-et-uuid"}, {"kort": {}},
    {"kort": [{"art": "ukendt", "noegle": {"x": 1}, "grund": "g", "input_sha256": "a" * 64}]},
    {"kort": [{"art": "koen", "noegle": {}, "grund": "g", "input_sha256": "a" * 64}]},
    {"kort": [{"art": "koen", "noegle": {"x": 1}, "grund": "g", "input_sha256": "A" * 64}]},
    {"kort": [{"art": "koen", "noegle": {"x": 1}, "grund": "g", "input_sha256": "a" * 64, "ekstra": 1}]},
])
def test_rammen_er_lukket(aendring):
    _fejl("structure_create", {**_ramme(elementer=[]), **aendring})


def test_manglende_nøgle_og_ukendt_klasse_og_form():
    data = _ramme(elementer=[])
    del data["koersel"]
    _fejl("structure_create", data)
    _fejl("ukendt_klasse", _ramme(elementer=[]))
    _fejl("structure_create", _ramme(elementer=[]), form="ukendt")


@pytest.mark.parametrize("aendring,hvor", [
    (lambda e: e.update(ekstra=1), "elementer[1]"),
    (lambda e: e.update(dependency_class="koen_rule"), "elementer[1]"),                     # ikke trinnets klasse
    (lambda e: e["noegle"].update(ekstra="x"), "elementer[1]"),
    (lambda e: e["noegle"].pop("record_key"), "elementer[1]"),
    (lambda e: e["noegle"].update(record_key=""), "elementer[1]"),
    (lambda e: e["noegle"].update(record_key=True), "elementer[1]"),
    (lambda e: e.update(grundlag=[]), "elementer[1]"),
    (lambda e: e.pop("grundlag"), "elementer[1]"),
])
def test_elementformen_er_lukket_og_fejlen_nævner_indekset(aendring, hvor):
    elementer = [element("person_from_persona", 1), element("person_from_persona", 2)]
    aendring(elementer[1])
    assert hvor in _fejl("person_from_persona", _ramme(elementer=elementer, udeladt=0))


@pytest.mark.parametrize("udeladt", [None, -1, True, "3", 1.5])
def test_v4_person_from_persona_kraever_antallet_udeladt(udeladt):
    elementer = [element("person_from_persona", 1)]
    ok = _ramme(elementer=elementer, udeladt=2)
    assert ru.valider_udvaelg("person_from_persona", ok) == []
    data = {**ok, "udeladt": udeladt}
    if udeladt is None:
        del data["udeladt"]
    assert "udeladt" in _fejl("person_from_persona", data) or "forkerte nøgler" in _fejl("person_from_persona", data)


def test_v4_driveren_viser_antallet_udeladt_uden_navne(tmp_path):
    m = Miljoe(tmp_path)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    s5 = next(t for t in res["trin"] if t["navn"] == "s5")
    assert s5["udeladt"] == 3                                      # klasse_ekstra giver 3
    assert all("udeladt" not in t for t in res["trin"] if t["navn"] not in ("s5",)), res["trin"]


def test_dublet_afvises_og_flere_klasser_tillades_i_samme_trin():
    e = element("person_from_persona", 1)
    assert "samme klasse og nøgle" in _fejl("person_from_persona", _ramme(elementer=[e, copy.deepcopy(e)], udeladt=0))
    s8 = ("family_create", "interpretation_accept", "family_marriage")
    elementer = [element(k, 1) for k in s8]
    assert ru.valider_udvaelg(s8, _ramme(elementer=elementer)) == []
    assert "klassen skal være" in _fejl(s8, _ramme(elementer=[element("membership_create", 1)]))


def test_manifestform_og_godkendelsesform():
    assert ru.valider_udvaelg("relation_persona", _ramme(manifest={"operations": []}), form="manifest") == []
    _fejl("relation_persona", _ramme(manifest=[]), form="manifest")
    god = _ramme(doedsgrundlag=[], slaegt=[], disposition=[], par=[], oprettelsesposter={}, s3_manifester=[], stamtavle_personas=[], huller=[], findes=[],
                 noegler={"poster": ["a"], "forekomster": {"o": 0}, "vielser": []})
    assert ru.valider_udvaelg("import_godkendelse", god, form="godkendelse") == []
    for felt, v in (("par", {}), ("oprettelsesposter", []), ("s3_manifester", None)):
        _fejl("import_godkendelse", {**god, felt: v}, form="godkendelse")
    _fejl("import_godkendelse", {k: v for k, v in god.items() if k != "par"}, form="godkendelse")
    f = {"occurrence_key": "o", "frie": 1, "klausuler": ["opdigtet"]}
    h = {"record_key": "a", "uden_person": False, "uden_klausuler": False, "forekomster": [f]}
    assert ru.valider_udvaelg("import_godkendelse", {**god, "huller": [h]}, form="godkendelse") == []
    for ond in ({**h, "uden_person": None}, {**h, "record_key": ""}, {k: v for k, v in h.items() if k != "forekomster"}, {**h, "forekomster": [{**f, "frie": 0}]},
                {**h, "forekomster": [{**f, "klausuler": []}]}, {**h, "forekomster": [{**f, "klausuler": ["opdigtet", " "]}]}):
        assert "opdigtet" not in _fejl("import_godkendelse", {**god, "huller": [ond]}, form="godkendelse")
    v = {"noegle": "11111111-1111-4111-8111-111111111111#" + "7" * 64, "forekomster": ["o"], "poster": ["a"], "aegtefaeller": []}
    n = {**god["noegler"], "vielser": [v]}
    assert ru.valider_udvaelg("import_godkendelse", {**god, "noegler": n}, form="godkendelse") == []
    for ond in (None, {**n, "poster": [""]}, {**n, "forekomster": {"o": -1}}, {**n, "forekomster": ["o"]}, {**n, "vielser": [{**v, "noegle": "k#a"}]},
                {**n, "vielser": [{**v, "poster": []}]}, {**n, "vielser": [{**v, "raw": "opdigtet"}]}):
        assert "opdigtet" not in _fejl("import_godkendelse", {**god, "noegler": ond}, form="godkendelse")
    d = {"noegle": {"record_key": "a", "klasse": "person_from_persona"}, "grundlag": {}, "tekster": ["opdigtet"]}
    assert ru.valider_udvaelg("import_godkendelse", {**god, "doedsgrundlag": [d]}, form="godkendelse") == []
    for ond in ({k: v for k, v in d.items() if k != "tekster"}, {**d, "tekster": "opdigtet"}, {**d, "tekster": [None]}):
        assert "opdigtet" not in _fejl("import_godkendelse", {**god, "doedsgrundlag": [ond]}, form="godkendelse")
    # S3-batchene kommer fra SQL som {batch_id, manifest_text_sha256}; stamtavle_personas er tekster
    batch = {"batch_id": "11111111-1111-4111-8111-111111111111", "manifest_text_sha256": H("a")}
    assert ru.valider_udvaelg("import_godkendelse", {**god, "s3_manifester": [batch], "stamtavle_personas": ["rygrad:a"]}, form="godkendelse") == []
    for ond in ({"s3_manifester": [{"batch_id": batch["batch_id"]}]}, {"s3_manifester": [{**batch, "manifest_text": "{}"}]},
                {"s3_manifester": [{**batch, "batch_id": "x"}]}, {"stamtavle_personas": [1]}, {"stamtavle_personas": [""]}):
        _fejl("import_godkendelse", {**god, **ond}, form="godkendelse")


def test_driveren_bruger_kontrakten(tmp_path):
    # Stubben er erstattet: en udvælger med ekstra nøgle i et element stopper kæden med KAEDE_UDVAELG_UGYLDIG og trinnets navn.
    m = Miljoe(tmp_path)

    def daarlig():
        d = Psql(IMPORT_ID).svar("udvaelg_person_from_persona.sql")
        d["elementer"][0]["ekstra"] = 1
        return d
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **{"udvaelg_person_from_persona.sql": daarlig}))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "s5"
    assert res["fejl"].startswith("KAEDE_UDVAELG_UGYLDIG: s5: elementer[0]")
    # kørslens identitet kontrolleres stadig af kæden
    forkert = {**Psql(IMPORT_ID).svar("udvaelg_person_from_persona.sql"), "koersel": 2}
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **{"udvaelg_person_from_persona.sql": forkert}))
    assert res["status"] == "stoppet" and "ikke kørslens" in res["fejl"]


# --- B35i: køn, en pytest pr. flag -----------------------------------------------------------------------------------------

def _udfald(kilder, **kw):
    return bim.koen_rule_udfald(_koen_element(kilder, **kw))


def test_b35i_status_afvist_er_intet_signal_men_uafgjort_og_ukendt_status_er():
    greve, fru = _kilde("titelord", K1, "greve"), _kilde("titelord", K2, "fru")
    assert _udfald([greve, dict(fru, status="rejected")])[0]["koen"] == "mand"                        # rejected: intet signal
    for status in ("unresolved", "ny_ukendt_status"):                                               # fail-safe: tæller som signal
        assert _udfald([greve, dict(fru, status=status)]) == (None, "uenig")


def test_b35i_praedikat_andet_end_person_title_er_intet_signal():
    greve, fru = _kilde("titelord", K1, "greve"), _kilde("titelord", K2, "fru", praedikat="person.name")
    assert _udfald([greve, fru])[0]["koen"] == "mand"


def test_b35i_vaerdi_form_objekt_med_raw_tæller_uden_raw_giver_kort():
    greve = _kilde("titelord", K1, "greve")
    assert _udfald([greve, _kilde("titelord", K2, {"raw": "Komtesse"}, vaerdi_form="objekt")]) == (None, "uenig")
    # Uden raw-streng er værdien ulæselig: kort i stedet for en lydløs udeladelse (også ved siden af en enig kilde).
    for v in ({}, {"raw": 5}, {"anden": "greve"}, None):
        assert _udfald([greve, _kilde("titelord", K2, v, vaerdi_form="objekt")]) == (None, "ugyldig_kilde")
    assert _udfald([_kilde("titelord", K2, {}, vaerdi_form="objekt")]) == (None, "ugyldig_kilde")
    # En afvist, ulæselig kilde er stadig intet signal.
    assert _udfald([greve, _kilde("titelord", K2, {}, vaerdi_form="objekt", status="rejected")])[0]["koen"] == "mand"


def test_b35i_skrevet_af_importen_falsk_tæller_men_udsendes_ikke():
    greve = _kilde("titelord", K1, "greve")
    assert _udfald([greve, _kilde("titelord", K2, "fru", skrevet_af_importen=False)]) == (None, "uenig")
    p, grund = _udfald([greve, _kilde("titelord", K2, "baron", skrevet_af_importen=False)])
    assert grund is None and p["kilder"] == [{"art": "titelord", "noegle": K1}]


@pytest.mark.parametrize("flag", ["er_oprettelsespersona", "kort_samme"])
def test_b35i_oprettelsespersona_og_kort_samme_giver_hverken_payload_eller_kort(flag):
    uenige = [_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "fru")]
    kw = {"opretter": False} if flag == "er_oprettelsespersona" else {"kort_samme": True}
    assert _udfald(uenige, **kw) == (None, None)
    assert ru.koen_kort([_koen_element(uenige, **kw)]) == []


def test_b35i_kontrakten_afviser_frasorterede_kilder():
    kilder = [_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "fru", skrevet_af_importen=False)]
    elementer = [_koen_element(kilder)]
    assert ru.valider_udvaelg("koen_rule", _koen_data(elementer)) == []
    # Udvælgeren har selv sorteret den ikke-efterprøvelige kilde fra: antal_kilder (databasen) siger 2, grundlaget har 1.
    frasorteret = [_koen_element(kilder[:1])]
    assert "frasortere" in _fejl("koen_rule", _koen_data(frasorteret, {"pk-1": 2}))
    # En afvist kilde i grundlaget tæller ikke med i antallet.
    med_afvist = [_koen_element([*kilder, _kilde("titelord", K3, "baron", status="rejected")])]
    assert ru.valider_udvaelg("koen_rule", _koen_data(med_afvist, {"pk-1": 2})) == []
    for antal in ({}, {"pk-1": -1}, {"pk-1": True}, {"pk-1": 2, "pk-2": 0}, []):
        _fejl("koen_rule", _koen_data(elementer, antal))
    _fejl("koen_rule", _ramme(elementer=elementer))                                                 # antal_kilder mangler


def test_v1_antal_kilder_taeller_kun_ikke_afviste_person_title_titelord():
    greve = _kilde("titelord", K1, "greve")
    andre = [_kilde("boerneklausul", K2, "greve"), _kilde("modpart", K3, "fru"), _kilde("titelord", K3, "fru", praedikat="person.name")]
    elementer = [_koen_element([greve, *andre])]
    # databasen har 1 ikke-afvist person.title; de tre andre signaler er ikke titler og tæller ikke med
    assert ru.valider_udvaelg("koen_rule", _koen_data(elementer, {"pk-1": 1})) == []
    assert "ikke-afviste kilder" in _fejl("koen_rule", _koen_data(elementer, {"pk-1": 4}))
    assert "ikke-afviste kilder" in _fejl("koen_rule", _koen_data(elementer, {"pk-1": 2}))


# --- B35f: køn-kortet --------------------------------------------------------------------------------------------------------

def test_b35f_none_med_grund_bliver_et_koen_kort(monkeypatch):
    monkeypatch.setitem(bim.KORT_BYGGERE, "koen_rule", bim.koen_kort_grund)   # fixturen _miljoe erstatter den med en triviel
    uenig = _koen_element([_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "fru")], persona_key="pk-2")
    ulaeselig = _koen_element([_kilde("titelord", K1, {}, vaerdi_form="objekt")], persona_key="pk-1")
    ingen = _koen_element([], persona_key="pk-3")                                                   # ingen titel: normalt, intet kort
    enig = _koen_element([_kilde("titelord", K1, "greve")], persona_key="pk-4")
    kort = ru.koen_kort([uenig, ulaeselig, ingen, enig])
    assert [(k["art"], k["noegle"], k["grund"]) for k in kort] == [
        ("koen", {"persona_key": "pk-1", "klasse": "koen_rule"}, "ugyldig_kilde"),
        ("koen", {"persona_key": "pk-2", "klasse": "koen_rule"}, "uenig")]
    assert kort[1]["input_sha256"] == ap.input_sha256("kort", uenig["grundlag"])
    # byggeren selv er uændret: stadig None (ingen payload), og ingen payload for en enig, uverificerbar kilde
    assert bim.byg_koen_rule(uenig, None, PROFIL) is None and bim.byg_koen_rule(enig, None, PROFIL) is not None


def _koen_miljoe(tmp_path, monkeypatch, afg=()):
    monkeypatch.setitem(bim.KORT_BYGGERE, "koen_rule", bim.koen_kort_grund)   # den rigtige regel i stedet for fixturens trivielle
    m = Miljoe(tmp_path, afg)
    uenig = _koen_element([_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "fru")], persona_key="rygrad:p-1")
    svar = {**Psql(IMPORT_ID).svar("udvaelg_koen_rule.sql"), "elementer": [uenig], "antal_kilder": {"rygrad:p-1": 2}}
    return m, uenig, Psql(IMPORT_ID, **{"udvaelg_koen_rule.sql": svar})


def test_b35f_driveren_stopper_ved_koen_kortet_og_lukkes_kun_af_lad_staa_tom(tmp_path, monkeypatch):
    m, uenig, psql = _koen_miljoe(tmp_path, monkeypatch)
    res = m.koer("dry-run", Runner(), psql)
    assert res["status"] == "venter_paa_koen" and res["stoppet_ved"] == "koen" and rc.EXIT[res["status"]] == 8
    sha = ru.koen_kort([uenig])[0]["input_sha256"]
    # M2: kortet bærer den input_sha256, afgørelsen skal binde
    assert res["aabne_kort"] == [{"art": "koen", "noegle": {"persona_key": "rygrad:p-1", "klasse": "koen_rule"}, "grund": "uenig",
                                  "input_sha256": sha}]
    noegle = {"persona_key": "rygrad:p-1", "klasse": "koen_rule"}
    for valg, sha_, status in (("ja", sha, "venter_paa_koen"), ("lad_staa_tom", H("6"), "venter_paa_koen"),
                               ("lad_staa_tom", sha, "venter_paa_tillaeg")):
        m.pakke([m.kort_afg(noegle, sha_, valg)], f"{valg}-{sha_[:2]}.json")
        assert m.koer("dry-run", Runner(), psql)["status"] == status, (valg, sha_[:2])


def test_lad_staa_tom_overtrumfes_ikke_af_en_regel_der_siden_er_blevet_entydig(tmp_path, monkeypatch):
    """Er titlerne ændret, siden kortet blev besvaret, stilles det ikke, og kønnet blev skrevet trods svaret (review af 80200407)."""
    m, uenig, psql = _koen_miljoe(tmp_path, monkeypatch)
    svar = m.kort_afg({"persona_key": "rygrad:p-1", "klasse": "koen_rule"}, ru.koen_kort([uenig])[0]["input_sha256"], "lad_staa_tom")
    m.pakke([svar])
    enig = _koen_element([_kilde("titelord", K1, "greve")], persona_key="rygrad:p-1")
    psql.over["udvaelg_koen_rule.sql"] = {**psql.over["udvaelg_koen_rule.sql"], "elementer": [enig], "antal_kilder": {"rygrad:p-1": 1}}
    res = m.koer("dry-run", Runner(), psql)
    assert res["stoppet_ved"] == "koen" and res["fejl"].startswith("KAEDE_SVAR_MODSIGES") and "rygrad:p-1" in res["fejl"], res
    m.pakke([])
    assert m.koer("dry-run", Runner(), psql)["status"] == "venter_paa_tillaeg"


# --- B34i: klyngemedlemmer får intet fact_create-element ---------------------------------------------------------------------

def _fakta(personer):
    elementer = [element("fact_create", 1), element("fact_create", 2)]
    return elementer, _ramme(elementer=elementer, personer=personer)


def _p(e, **kw):
    return {"record_key": e["noegle"]["record_key"], "persona_key": "rygrad:p-1", "oprettelsespost": None, **kw}


def test_b34i_oprettelsespersonaen_og_enkeltpersonen_faar_fact_create():
    e, _ = _fakta([])
    elementer, data = _fakta([_p(e[0]), _p(e[1], oprettelsespost="rygrad:p-1")])    # oprettelsesposten er persona'ens egen nøgle
    assert ru.valider_udvaelg("fact_create", data) == []


def test_b34i_klyngemedlem_afvises():
    e, _ = _fakta([])
    elementer, data = _fakta([_p(e[0]), _p(e[1], oprettelsespost="rygrad:p-0")])    # klyngens oprettelsespost er en anden persona
    assert "elementer[1]" in _fejl("fact_create", data) and "klyngemedlem" in _fejl("fact_create", data)


@pytest.mark.parametrize("personer", [[], "ikke en liste", [{"record_key": "x"}]])
def test_b34i_personer_skal_dække_hvert_element(personer):
    _, data = _fakta(personer)
    _fejl("fact_create", data)


def test_b34i_personer_afviser_dublet_og_manglende_nøgle():
    e, _ = _fakta([])
    _, data = _fakta([_p(e[0]), _p(e[0]), _p(e[1])])
    assert "to rækker" in _fejl("fact_create", data)
    _, data = _fakta([_p(e[0])])                                                         # elementer[1] har ingen række
    assert "elementer[1]" in _fejl("fact_create", data)
    _fejl("fact_create", _ramme(elementer=[]))                                           # personer mangler


# --- B37r/B37q: kun_navnepar og aegteskaber leveres uændret til byg_family_create -------------------------------------------

def test_b37_kontrakten_ændrer_ikke_familiegrundlaget_og_byggeren_ser_signalerne():
    kun_navnepar = _barn(rk="rygrad:b-2/1", pk="rygrad:b-2", par=False, klausuler=[], kun_navnepar=True)
    e = _familie_element(born=[_barn(), kun_navnepar])
    original = copy.deepcopy(e)
    data = _ramme(elementer=[e])
    assert ru.valider_udvaelg("family_create", data) == []
    assert data["elementer"][0] == original                                       # intet er fjernet, tilføjet eller omskrevet
    # B37r: signalet kun_navnepar (før filteret, uafhængigt af par_godkendt) giver kortet for hele familien
    assert bim.byg_family_create(data["elementer"][0], None, PROFIL) == {"kort": "navnepar"}
    # B37q: aegteskaber afgør, om børnene hører til familien: to ægteskaber -> børnene i eneforælderfamilien (ordinal 0)
    to = _familie_element(aegteskaber=[{"ordinal": 1, "valg": "familie"}, {"ordinal": 2, "valg": None}])
    assert ru.valider_udvaelg("family_create", _ramme(elementer=[to])) == []
    assert bim.byg_family_create(to, None, PROFIL)["born"] == []
    en = _familie_element()
    assert [b["record_key"] for b in bim.byg_family_create(en, None, PROFIL)["born"]] == ["rygrad:b-1/1"]


def test_b37_driveren_sender_familieelementerne_uændret_til_manifestbyggeren(tmp_path, monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    fam = _familie_element(born=[_barn(), _barn(rk="rygrad:b-2/1", pk="rygrad:b-2", par=False, klausuler=[], kun_navnepar=True)])
    svar = {**Psql(IMPORT_ID).svar("udvaelg_familie.sql"), "elementer": [copy.deepcopy(fam)]}
    set_ = []
    ægte = bim.build_manifest

    def optag(pkg, profil, preview, **kw):
        set_.append(copy.deepcopy(preview["elementer"]))
        return ægte(pkg, profil, preview, **kw)
    monkeypatch.setattr(bim, "build_manifest", optag)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **{"udvaelg_familie.sql": svar}))
    assert res.get("fejl") is None or "udvaelg_familie" not in res["fejl"]
    familie = [els for els in set_ if any(e["dependency_class"] == "family_create" for e in els)]
    assert familie and familie[0] == [fam]


# --- kort_samme:<person_id> (delplan §8, V2) --------------------------------------------------------------------------------

def test_kort_samme_person_vælger_kandidaten_med_det_id():
    gate, pakke = _pakke()
    for valg, forventet in (("kort_samme:8", 8), ("kort_samme:9", 9)):
        pakke["afgoerelser"][1] = _kort_valg(gate, "rygrad:p-5", valg)
        ved = {(r["art"], r["noegle"]): r for r in _disp(gate, pakke)}
        assert ved[("identitet", "rygrad:p-5")] == {"art": "identitet", "noegle": "rygrad:p-5",
                                                    "vaerdi": {"grundlag": "kort_samme"}, "person_id": forventet}
    # kort_samme uden id er stadig uentydigt, når der er flere kandidater: kortet er ikke lukket (M5), og byggeren afviser det ikke først
    pakke["afgoerelser"][1] = _kort_valg(gate, "rygrad:p-5", "kort_samme")
    assert _kode(lambda: _disp(gate, pakke)).kode == "MANIFEST_KORT_AABENT"


@pytest.mark.parametrize("valg", ["kort_samme:0", "kort_samme:2", "kort_samme:10", "kort_samme:-1", "kort_samme:08", "kort_samme:x",
                                  "kort_samme:", "kort_samme:8 ", "Kort_samme:8"])
def test_kort_samme_person_uden_for_listen_eller_ugyldig_lukker_ikke_kortet(valg):
    gate, pakke = _pakke()
    pakke["afgoerelser"][1] = _kort_valg(gate, "rygrad:p-5", valg)
    e = _kode(lambda: _disp(gate, pakke))
    assert e.kode == "MANIFEST_KORT_AABENT"
    assert [k["persona_key"] for k in kg.aabne_kort(gate, pakke)] == ["rygrad:p-5"]


def test_aabne_kort_viser_input_sha256_og_prod_kandidaterne_med_rang_fra_1():
    gate, pakke = _pakke()
    pakke["afgoerelser"][1] = _kort_valg(gate, "rygrad:p-5", "klynge_findes_ikke")
    kort = kg.aabne_kort(gate, pakke)
    k = next(x for x in gate["klynger"] if "rygrad:p-5" in x["medlemmer"])
    assert [(c["rang"], c["person_id"]) for c in kort[0]["prod_kandidater"]] == [(1, 8), (2, 9)]
    assert all(set(c) == {"rang", "person_id", "score"} for c in kort[0]["prod_kandidater"])
    assert kort[0]["input_sha256"] == kg.persona_input_sha256(gate, k)


def test_m5_kort_samme_uden_id_og_uden_prod_kandidater_lukker_ikke_kortet():
    assert not kg.valg_gyldigt("kort_samme", {"prod_kandidater": []}) and not kg.valg_gyldigt("kort_samme", {"prod_kandidater": [{}, {}]})
    assert kg.valg_gyldigt("kort_samme", {"prod_kandidater": [{"person_id": 4}]}) and kg.valg_gyldigt("kort_samme")
    gate, pakke = _pakke()
    k = next(x for x in gate["klynger"] if "rygrad:p-5" in x["medlemmer"])
    k["prod_kandidater"] = []
    pakke = kg.gate_til_pakke(gate, {**pakke, "runner_output": [], "afgoerelser": []})
    pakke["afgoerelser"] = [_kort_valg(gate, "rygrad:p-5", "kort_samme")]
    assert "rygrad:p-5" in [x["persona_key"] for x in kg.aabne_kort(gate, pakke)]   # p-4 (intet valg i pakken) er også åben


def test_kandidatlisten_indgår_i_kortets_input_sha256():
    gate, pakke = _pakke()
    k = next(k for k in gate["klynger"] if "rygrad:p-5" in k["medlemmer"])
    foer = kg.persona_input_sha256(gate, k)
    for aendring in (lambda c: c.reverse(), lambda c: c.pop(), lambda c: c.append({"person_id": 10, "score": 0.5})):
        ny = copy.deepcopy(gate)
        aendring(next(x for x in ny["klynger"] if "rygrad:p-5" in x["medlemmer"])["prod_kandidater"])
        assert kg.persona_input_sha256(ny, next(x for x in ny["klynger"] if "rygrad:p-5" in x["medlemmer"])) != foer
    # Et valg truffet på den gamle liste er forældet mod en ændret liste.
    pakke["afgoerelser"][1] = _kort_valg(gate, "rygrad:p-5", "kort_samme:9")
    ny = copy.deepcopy(gate)
    next(x for x in ny["klynger"] if "rygrad:p-5" in x["medlemmer"])["prod_kandidater"].reverse()
    assert [x["persona_key"] for x in kg.aabne_kort(ny, kg.gate_til_pakke(ny, {**pakke, "runner_output": []}))] == ["rygrad:p-5"]


def test_identitetskortet_i_driveren_lukkes_af_kort_samme_person():
    # tjek_kort: et identitetskort fra en udvælger lukkes af kort_samme:<person_id>, ikke af en ugyldig værdi
    assert kg.valg_gyldigt("kort_samme:3") and not kg.valg_gyldigt("kort_samme:") and kg.valg_gyldigt("klynge")
    kandidater = {"prod_kandidater": [{"person_id": 7}, {"person_id": 9}]}
    assert not kg.valg_gyldigt("kort_samme:3", kandidater) and kg.valg_gyldigt("kort_samme:9", kandidater)
    assert json.dumps(rc.KORT_VALG["identitet"]) == json.dumps(list(kg.VALG))


# ---------------------------------------------------------------------------------------------------------------------
# Task 20g: SQL-udvælgerne findes og er læse-kun (psql-testen mod fixturen: tests/sql/test-import-udvaelg.py).

# Relationspersona har ingen udvælger: manifestet kommer fra udtrækket som en pinnet fil (--relationspersona-manifest; delplan §8).
def test_hver_udvaelger_findes_og_er_laese_kun():
    filer = [t["udvaelger"] for t in rc.RYGRAD_TRIN if "udvaelger" in t]
    assert len(filer) == 14 and "udvaelg_relationspersona.sql" not in filer
    for f in filer:
        tekst = (HER / f).read_text(encoding="utf-8")
        assert "BEGIN READ ONLY;" in tekst and "ROLLBACK;" in tekst, f"{f}: skal være en læse-kun transaktion"
        assert not re.search(r"^\s*(INSERT|UPDATE|DELETE|CREATE|ALTER|DROP|TRUNCATE)\b", tekst, re.M | re.I), f"{f}: skriver"
        assert set(re.findall(r":'?(\w+)'?::?", tekst.replace("::", " ::"))) <= {"import_id", "actor", "koersel", "rygrad_profil"}, f"{f}: ukendte psql-variabler"


def test_membership_element_maa_bære_database_men_ingen_andre():
    el = {"noegle": {"persona_key": "p"}, "dependency_class": "membership_create", "grundlag": {},
          "database": {"source_record_placements": []}}
    ru._element(0, el, ("membership_create",))
    with pytest.raises(ru.UdvaelgFejl):
        ru._element(0, {**el, "dependency_class": "koen_rule", "noegle": {"persona_key": "p"}}, ("koen_rule",))


# --- tillæggets form (udvaelg_tillaeg.sql) ----------------------------------------------------------------------------------

def _tillaeg_svar(**over):
    d = {"udeladt": 0, "base": {"afgoerelse_sha256": "a" * 64, "s3_pakke_sha256": "b" * 64}, "hovedposter": {"p-1": {"grundlag": "ny_person"}},
         "aegtefaeller": [{"persona_key": "p-1#sp1", "navn": "Opdigtet Navn", "hovedperson_egen": True,
                           "doedsgrundlag": bim.doedsgrundlag("p-1#sp1", [1700], False, 1800),
                           "antal_vielser": 1, "vielser": [{"noegle": "11111111-1111-4111-8111-111111111111#" + "c" * 64, "hovedperson": "rygrad:p-1", "klausul": "hemmelig klausul"}]}]}
    return {"import_id": "11111111-1111-4111-8111-111111111111", "koersel": 1, "kort": [], **d, **over}


def test_tillaeggets_form():
    gyldig = _tillaeg_svar()
    assert ru.valider_udvaelg(("import_godkendelse",), gyldig, form="tillaeg") == []
    assert ru.valider_udvaelg("import_godkendelse", _tillaeg_svar(base=None, aegtefaeller=[]), form="tillaeg") == []
    e = gyldig["aegtefaeller"][0]
    uden_tekst = {**e, "vielser": [{**e["vielser"][0], "klausul": None}]}     # formen er gyldig: byggeren stopper, hvis kortet skal bruge teksten
    ru.valider_udvaelg("import_godkendelse", _tillaeg_svar(aegtefaeller=[uden_tekst]), form="tillaeg")
    for forkert in ({"aegtefaeller": [{**e, "vielser": []}]}, {"aegtefaeller": [e, e]}, {"aegtefaeller": [{**e, "ekstra": 1}]},
                    {"aegtefaeller": [{**e, "vielser": [{"noegle": "klausul:x", "hovedperson": "rygrad:p-1", "klausul": "hemmelig klausul"}]}]},
                    {"base": {"afgoerelse_sha256": "a" * 64}}, {"hovedposter": {"p": {"grundlag": "andet"}}}, {"elementer": []}, {"udeladt": -1}, {"udeladt": None}):
        with pytest.raises(ru.UdvaelgFejl) as f:
            ru.valider_udvaelg("import_godkendelse", _tillaeg_svar(**forkert), form="tillaeg")
        assert f.value.kode == "KAEDE_UDVAELG_UGYLDIG" and "hemmelig" not in str(f.value) and "Opdigtet" not in str(f.value)

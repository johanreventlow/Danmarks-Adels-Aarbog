"""Tests for 7b L2's pakke: værdiformen tekst_dato og stedet på en dåb eller begravelse (tillaeg_pakke). Alle navne, datoer og ord er opdigtede."""
from __future__ import annotations

import copy
import hashlib
import json
from pathlib import Path

import pytest

import build_import_manifest as bim
from test_tillaeg_pakke import _byg, _d, _faktum, _kode, _n, _payload, _saet, _sat

HER = Path(__file__).resolve().parent
L2 = (("person.floruit", "floruit", "floruit"), ("person.baptism", "baptism", "dåb"), ("person.burial", "burial", "begravelse"))


def _summen(ud: tuple) -> str:
    return hashlib.sha256(json.dumps(ud, ensure_ascii=False, sort_keys=True).encode()).hexdigest()


def test_en_pakke_uden_de_nye_former_er_byte_ens_med_foer():
    """Summerne er målt, før pakken kendte tekst_dato og sted_id (commit 98874ef19). Præsenslistens ark har kun de gamle former."""
    ark, data = _saet()
    assert _summen(_byg(copy.deepcopy(ark), copy.deepcopy(data))) == "e52fcb09d0a48483800315afc47e377f4e53c1e648f7c93798e9a96c250cb1f8"
    _sat(ark, data, "publiceret")
    assert _summen(_byg(ark, data, "fortryd")) == "495ba4b70975cc77ec90cc129ab93423a4d5e13306b1be6ff6f9e14d87a0d91c"


def _l2(tekst: str, dato, praedikat: str = "person.baptism", sted=None) -> tuple:
    """Et ark, hvor det ene ekstra forslag (nr. 11) har formen tekst_dato."""
    ark, data = _saet()
    for p, regel, slags in L2:
        data["regler"][p] = {"regel": f"person-{regel}-v1", "dato": False, "faktatype": slags, "flere": False, "tekst_dato": True}
        data["import"]["praedikater"] = sorted([*data["import"]["praedikater"], p])
    f = {**data["forslag"][0], "noegle": _n(11), "praedikat": praedikat, "value": tekst, "value_sha256": bim._sha(tekst)}
    data["forslag"].append(f)
    ark["fakta"].append({**_faktum(11, -1, dato), **({} if sted is None else {"sted_id": sted})})
    ark["maal"]["fortolkninger"] = [_n(i) for i in (*range(1, 10), 11)]
    return ark, data


def _ud(ark, data) -> dict:
    return _payload(_byg(ark, data)[0], f"tillaeg:faktum:{_n(11)}")


@pytest.mark.parametrize("tekst, praedikat, dato", [
    ("døbt 3. maj 1601", "person.baptism", _d("1601-05-03", "1601-05-03")),
    ("Nævnes 1401-1417", "person.floruit", _d("1401-01-01", "1417-12-31")),
    ("1650", "person.floruit", _d("1650-01-01", "1650-12-31")),
])
def test_tekst_dato_regnet_af_teksten(tekst, praedikat, dato):
    p = _ud(*_l2(tekst, dato, praedikat))
    assert p == {"person_id": -1, "rule": "person-" + praedikat.split(".")[1] + "-v1", "udfald": "nyt", "fact_id": None, "maa_aendre_visning": False, **dato,
                 "date_regel": "datolaesning-v1"}


@pytest.mark.parametrize("tekst, praedikat, dato", [
    ("begr. 25. s.m.", "person.burial", _d("1670-06-25", "1670-06-25", None, "uncertain")),
    ("døbt 4. juni s.å.", "person.baptism", _d("1601-06-04", "1601-06-04")),
    ("Nævnes s.å.", "person.floruit", _d("1650-01-01", "1650-12-31", "floruit")),
    ("Nævnes 1401 (30. juni)", "person.floruit", _d(None, "1401-12-31", "before")),
    ("Nævnes da", "person.floruit", _d("1401-01-01", None, "after")),
    ("Nævnes mellem de to", "person.floruit", _d("1401-01-01", "1417-12-31", "between")),
    ("begr. dengang", "person.burial", _d("1670-01-01", "1670-12-31", "about")),
])
def test_tekst_dato_laest_i_sammenhaengen(tekst, praedikat, dato):
    p = _ud(*_l2(tekst, dato, praedikat))
    assert {k: p[k] for k in (*dato, "date_regel")} == {**dato, "date_regel": "datolaesning-sammenhaeng-v1"}


def test_en_tekst_der_selv_er_en_dato_maa_ikke_vaere_uenig_med_arket():
    assert _kode(*_l2("3. maj 1601", _d("1601-05-04", "1601-05-04"))).kode == "TILLAEG_DATO_AFVIGER"
    assert _ud(*_l2("3. maj 1601", _d("1601-05-03", "1601-05-03")))["date_regel"] == "datolaesning-v1"


@pytest.mark.parametrize("dato, kode", [
    (None, "TILLAEG_DATO_UGYLDIG"),
    (_d(None, None), "TILLAEG_DATO_UGYLDIG"),
    (_d("1632-01-01", "1601-01-01"), "TILLAEG_DATO_UGYLDIG"),
    (_d("1601-02-31", None), "TILLAEG_DATO_UGYLDIG"),
    (_d("1601", None), "TILLAEG_DATO_UGYLDIG"),
    (_d(None, 1601), "TILLAEG_DATO_UGYLDIG"),
    (_d("16010503", None), "TILLAEG_DATO_UGYLDIG"),
    (_d("1601-05-03", None, None, "certain"), "TILLAEG_DATO_UGYLDIG"),
    (_d("1601-05-03", None, "exact"), "TILLAEG_DATO_KVALIFIKATOR"),
    (_d("1601-05-03", None, ["before"]), "TILLAEG_DATO_KVALIFIKATOR"),
    (_d("1601-05-03", None, "floruit"), "TILLAEG_DATO_KVALIFIKATOR"),
    (_d("1601-05-03", None, "between"), "TILLAEG_DATO_KVALIFIKATOR"),
    ({"date_min": "1601-05-03"}, "TILLAEG_DATO_UGYLDIG"),
])
def test_en_forkert_laest_dato_stopper(dato, kode):
    fejl = _kode(*_l2("døbt s.å.", dato))
    assert fejl.kode == kode and "døbt" not in str(fejl)


@pytest.mark.parametrize("praedikat", ["person.baptism", "person.burial"])
def test_stedet_paa_en_daab_eller_begravelse_staar_i_payloaden(praedikat):
    dato = _d("1601-05-03", "1601-05-03")
    med = _ud(*_l2("3. maj 1601", dato, praedikat, sted=-21))
    uden = _ud(*_l2("3. maj 1601", dato, praedikat))
    assert med == {**uden, "sted_id": -21} and "sted_id" not in uden


def test_et_sted_uden_for_maalet_stopper():
    assert _kode(*_l2("3. maj 1601", _d("1601-05-03", "1601-05-03"), sted=-22)).kode == "TILLAEG_STED_UKENDT"


def test_kun_daab_og_begravelse_har_et_sted():
    assert _kode(*_l2("1650", _d("1650-01-01", "1650-12-31"), "person.floruit", sted=-21)).kode == "TILLAEG_FAKTUM_PAYLOAD_UGYLDIG"
    ark, data = _saet()
    ark["fakta"][0]["sted_id"] = -21
    assert _kode(ark, data).kode == "TILLAEG_FAKTUM_PAYLOAD_UGYLDIG"


@pytest.mark.parametrize("vaerdi", [None, "-21", 1.5, True, [-21], 2**63])
def test_et_sted_med_forkert_form_stopper(vaerdi):
    ark, data = _l2("3. maj 1601", _d("1601-05-03", "1601-05-03"))
    ark["fakta"][-1]["sted_id"] = vaerdi
    assert _kode(ark, data).kode == "TILLAEG_ARK_UGYLDIGT"


@pytest.mark.parametrize("vaerdi", [False, "ja", 1, None])
def test_reglens_maerke_for_formen_er_sandt_eller_vaek(vaerdi):
    ark, data = _l2("3. maj 1601", _d("1601-05-03", "1601-05-03"))
    data["regler"]["person.baptism"]["tekst_dato"] = vaerdi
    assert _kode(ark, data).kode == "TILLAEG_FORSLAG_UGYLDIGE"


def test_forslagsfilen_maerker_formen_tekst_dato():
    sql = (HER / "tillaeg_forslag.sql").read_text(encoding="utf-8")
    assert """CASE WHEN r.value_kind='tekst_dato' THEN '{"tekst_dato":true}'::jsonb ELSE '{}'::jsonb END""" in sql

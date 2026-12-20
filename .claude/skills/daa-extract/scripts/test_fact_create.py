"""Tests for 7b L1b Task 9: byg_fact_create (S7a). Alle data er opdigtede."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import build_import_manifest as bim  # noqa: E402
import validate  # noqa: E402

PROFIL = {"source_id": -990061}
IKEY = "22222222-2222-4222-8222-222222222222"
#: Delt med SQL-gruppen fakta (tests/sql/test-import-rygrad.sql): samme eksempler, samme grammatik (B34h).
EKSEMPLER = json.loads((HER.parents[3] / "tests" / "sql" / "import-kontrol" / "fact-create-har-sted.json")
                       .read_text(encoding="utf-8"))
#: Delt hash-vektor med SQL (inkl. † og ø): sha256 af den kanoniske JSON af strengen »† 1760 Prøve«.
VAERDI_VEKTOR = "† 1760 Prøve"
VAERDI_VEKTOR_SHA = bim._sha(VAERDI_VEKTOR)

NOEGLER = {"source_id", "record_key", "faktatype", "interpretation_key", "rule_key", "rule_version", "date_raw",
           "date_min", "date_max", "date_qualifier", "date_certainty", "calendar", "date_regel", "vaerdi_sha256"}


def _element(**g):
    grundlag = {"record_key": "r-1", "faktatype": "fødsel", "interpretation_key": IKEY, "vaerdi": "f. 1700"}
    grundlag.update(g)
    return {"dependency_class": "fact_create", "noegle": {"record_key": "r-1"}, "grundlag": grundlag}


def test_lukket_noeglesaet():
    p = bim.byg_fact_create(_element(), None, PROFIL)
    assert set(p) == NOEGLER and len(p) == 14
    assert p["date_regel"] == "datolaesning-v1"
    assert p["vaerdi_sha256"] == bim._sha("f. 1700")
    assert (p["rule_key"], p["rule_version"]) == ("person-birth-v1", 1)


@pytest.mark.parametrize("faktatype,regel", [("navn", "person-name-v1"), ("fødsel", "person-birth-v1"),
                                             ("død", "person-death-v1")])
def test_regelnoegle_efter_faktatype(faktatype, regel):
    p = bim.byg_fact_create(_element(faktatype=faktatype, vaerdi="Testa Prøve" if faktatype == "navn" else "† 1760"),
                            None, PROFIL)
    assert p["rule_key"] == regel and p["rule_version"] == 1


def test_datofelter_fra_derive_date_info():
    for raa in ("f. 1700", "ca. 1484", "† før 1261", "mellem 1700 og 1710"):
        info = validate.derive_date_info(raa)
        p = bim.byg_fact_create(_element(vaerdi=raa), None, PROFIL)
        assert p["date_raw"] == raa
        assert p["date_min"] == info["date_min"] and p["date_max"] == info["date_max"]
        assert p["date_qualifier"] == info["qualifier"]
        assert p["date_certainty"] == info["certainty"]
        assert p["calendar"] == info["calendar"]


def test_navn_har_ingen_datofelter():
    p = bim.byg_fact_create(_element(faktatype="navn", vaerdi="Testa Prøve"), None, PROFIL)
    assert p["date_raw"] is None and p["date_min"] is None and p["date_max"] is None and p["date_regel"] is None
    assert p["vaerdi_sha256"] == bim._sha("Testa Prøve")


def test_doed_med_sted_springes_over():
    assert bim.byg_fact_create(_element(faktatype="død", vaerdi="d. 1760 paa Hollufgaard"), None, PROFIL) is None
    assert bim.byg_fact_create(_element(faktatype="død", vaerdi="d. 1760"), None, PROFIL) is not None


def test_foedsel_med_sted_springes_over():
    assert bim.byg_fact_create(_element(vaerdi="f. 1700 i Altenhof"), None, PROFIL) is None


@pytest.mark.parametrize("tekst", EKSEMPLER["dato_alene"])
def test_har_sted_dato_alene(tekst):
    assert bim.fact_create_har_sted(tekst) is False
    if tekst not in EKSEMPLER["dato_ugyldig"]:
        assert bim.byg_fact_create(_element(vaerdi=tekst), None, PROFIL) is not None


@pytest.mark.parametrize("tekst", EKSEMPLER["dato_ugyldig"])
def test_dato_uden_gyldige_graenser_springes_over(tekst):
    # I1: grammatikken lader formen passe, men datoafledningen giver ingen gyldig grænse; serveren ville vælte batchen.
    assert bim.fact_create_har_sted(tekst) is False
    assert bim.byg_fact_create(_element(vaerdi=tekst), None, PROFIL) is None
    assert bim.byg_fact_create(_element(faktatype="død", vaerdi=tekst), None, PROFIL) is None


def test_markerloese_former_er_dato_alene():
    for tekst in ("12. maj 1801", "1801"):
        assert tekst in EKSEMPLER["dato_alene"]
        p = bim.byg_fact_create(_element(vaerdi=tekst), None, PROFIL)
        assert p is not None and p["date_raw"] == tekst


@pytest.mark.parametrize("tekst", EKSEMPLER["har_sted"])
def test_har_sted_afvises(tekst):
    assert bim.fact_create_har_sted(tekst) is True


def test_navn_springes_ikke_over_paa_grammatikken():
    assert bim.byg_fact_create(_element(faktatype="navn", vaerdi="Testa af Altenhof"), None, PROFIL) is not None


def test_hash_vektor_er_fast():
    # SQL-gruppen fakta har samme vektor; ændres den, skal begge ændres.
    assert VAERDI_VEKTOR_SHA == "81a0329c7462e6fb01ac26f6c61893a82f2f389739cf983702aed54c927d91c6"


@pytest.mark.parametrize("aendring", [
    {"ekstra": 1},
    {"faktatype": "titel"},
    {"interpretation_key": "xyz"},
    {"vaerdi": ""},
    {"vaerdi": {"raw": "f. 1700"}},
    {"har_sted": False},
])
def test_afviser(aendring):
    e = _element()
    e["grundlag"].update(aendring)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_fact_create(e, None, PROFIL)

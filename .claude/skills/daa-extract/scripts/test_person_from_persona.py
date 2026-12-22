"""Tests for 7b L1b Task 7: byg_person_from_persona og doedsgrundlag. Alle data er opdigtede."""
from __future__ import annotations

import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import build_import_manifest as bim  # noqa: E402

#: Delt testvektor: SQL-gruppen `person` asserter den samme sha (kanonisk JSON, sorterede nøgler, ingen blanke).
VEKTOR_GRUNDLAG = {"persona_key": "testpost-0001", "aarstal": [1790, 1840], "doedsfaktum": True, "graense": 1906}
VEKTOR_SHA = bim._sha(VEKTOR_GRUNDLAG)


def test_doedsgrundlag_regel():
    g = bim.doedsgrundlag("testpost-0001", [1840, 1790, 1840], True, 1906)
    assert g["aarstal"] == [1790, 1840] and g["graense"] == 1906
    assert g["regel_opfyldt"] is True
    assert g["sha256"] == VEKTOR_SHA
    # sent aar afviser reglen; intet aar og intet faktum afviser reglen
    assert bim.doedsgrundlag("p", [1790, 1950], True, 1906)["regel_opfyldt"] is False
    assert bim.doedsgrundlag("p", [], False, 1906)["regel_opfyldt"] is False
    # kun dødsfaktum, uden årstal, er nok
    assert bim.doedsgrundlag("p", [], True, 1906)["regel_opfyldt"] is True
    # profilens grænse
    assert bim.doedsgrundlag("p", [1850], False, 1800)["regel_opfyldt"] is False
    assert bim.doedsgrundlag("p", [1800], False, 1800)["regel_opfyldt"] is True


def test_doedsgrundlag_sha_afhaenger_af_alle_felter():
    a = bim.doedsgrundlag("p", [1800], True, 1906)["sha256"]
    assert a != bim.doedsgrundlag("q", [1800], True, 1906)["sha256"]
    assert a != bim.doedsgrundlag("p", [1801], True, 1906)["sha256"]
    assert a != bim.doedsgrundlag("p", [1800], False, 1906)["sha256"]
    assert a != bim.doedsgrundlag("p", [1800], True, 1900)["sha256"]


def test_uafklarede_aar_blokerer_men_beviser_intet():
    """Codex' slutreview, fund 1: et år, der kun står i en uafklaret fortolkning, er ikke dødsbevis. Delt testvektor med SQL-gruppen `person`."""
    g = bim.doedsgrundlag("testpost-0001", [1790, 1840], True, 1906, [1840])
    assert g["aarstal_uafklaret"] == [1840] and g["regel_opfyldt"]
    assert g["sha256"] == "209d0b0b06e26472b9ef553b74c24bb2cf9e917dd3dc12731dcf2b3d4987c264"
    kun = bim.doedsgrundlag("p", [1890], False, 1906, [1890])
    assert not kun["regel_opfyldt"] and kun["sha256"] != bim.doedsgrundlag("p", [1890], False, 1906)["sha256"]
    assert bim.doedsgrundlag("p", [1890], True, 1906, [1890])["regel_opfyldt"]                 # et afklaret dødsfaktum er bevis nok
    assert bim.doedsgrundlag("p", [1790, 1840], False, 1906, [1840])["regel_opfyldt"]
    assert not bim.doedsgrundlag("p", [1790, 1950], True, 1906, [1950])["regel_opfyldt"]       # et sent uafklaret år blokerer stadig
    assert "aarstal_uafklaret" not in bim.doedsgrundlag("p", [1890], False, 1906, [])          # uden uafklarede år: de fire felter som før
    for ond in ([1700], ["1890"], None):
        with pytest.raises(bim.ManifestFejl):
            bim.doedsgrundlag("p", [1890], False, 1906, ond)


def test_aarstal_regex():
    assert bim.aarstal_i_tekst("f. 1790, d. 1840 (12345) 2101 i 1999") == [1790, 1840, 1999]


def test_doedsgrundlag_ugyldigt_input():
    with pytest.raises(bim.ManifestFejl):
        bim.doedsgrundlag("", [1800], True, 1906)
    with pytest.raises(bim.ManifestFejl):
        bim.doedsgrundlag("p", [999], True, 1906)


def _element(**g):
    grundlag = {"record_key": "r-1", "persona_key": "testpost-r-1", "identitet_version": 0,
                "placering": {"art": "stamtavle", "source_record_placement_id": PID},
                "doedsgrundlag": {"basis": "regel"}}
    grundlag.update(g)
    return {"dependency_class": "person_from_persona", "noegle": {"record_key": "r-1"}, "grundlag": grundlag}


PROFIL = {"source_id": -990061}
PID = "11111111-1111-4111-8111-111111111111"


def test_byg_person_from_persona_lukket_payload():
    p = bim.byg_person_from_persona(_element(), None, PROFIL)
    assert set(p) == {"source_id", "record_key", "source_persona_id", "identitet_version", "placering",
                      "doedsgrundlag"}
    assert p["source_persona_id"] == bim.import_persona_id(-990061, "testpost-r-1")
    assert p["placering"] == {"art": "stamtavle", "source_record_placement_id": PID}
    assert p["doedsgrundlag"] == {"basis": "regel"}


def test_byg_person_from_persona_uden_koordinat_og_kort():
    p = bim.byg_person_from_persona(
        _element(placering={"art": "uden_koordinat", "slaegt_id": 7, "noegle": "r-1"},
                 doedsgrundlag={"basis": "kort", "noegle": "r-1", "valg": "afdoed"}), None, PROFIL)
    assert p["placering"] == {"art": "uden_koordinat", "slaegt_id": 7, "noegle": "r-1"}
    assert p["doedsgrundlag"] == {"basis": "kort", "noegle": "r-1", "valg": "afdoed"}


@pytest.mark.parametrize("aendring", [
    {"ekstra": 1},
    {"placering": {"art": "stamtavle"}},
    {"placering": {"art": "stamtavle", "source_record_placement_id": "xyz"}},
    {"placering": {"art": "stamtavle", "source_record_placement_id": PID, "slaegt_id": 1}},
    {"placering": {"art": "uden_koordinat", "slaegt_id": 7, "noegle": "andet"}},
    {"doedsgrundlag": {"basis": "kort"}},
    {"doedsgrundlag": {"basis": "kort", "noegle": "andet", "valg": "afdoed"}},
    {"doedsgrundlag": {"basis": "kort", "noegle": "r-1", "valg": "levende"}},
    {"doedsgrundlag": {"basis": "kort", "noegle": "r-1", "valg": "afdoed", "grundlag_sha256": VEKTOR_SHA}},
    {"doedsgrundlag": {"basis": "regel", "grundlag_sha256": VEKTOR_SHA}},
    {"doedsgrundlag": {"art": "regel"}},
    {"identitet_version": -1},
])
def test_byg_person_from_persona_afviser(aendring):
    e = _element()
    e["grundlag"].update(aendring)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_person_from_persona(e, None, PROFIL)


def test_import_persona_id_er_serverens_content_uuid():
    """Vektorerne er beregnet i SQL: private.content_uuid('source-persona', {source_id, persona_key}). record_persona_create og
    relation_persona opretter personaerne med det id, så byggerens id skal være det samme (ellers PERSON_FROM_PERSONA_PERSONA_UKENDT)."""
    for kilde, noegle, forventet in ((1, "rygrad:va/1", "d8dd85a2-737a-5095-a81c-793da3a7012d"),
                                     (77, "rygrad:p-2#rel-marriage-10-5", "f304b88b-45c3-5484-a841-f7705677378e"),
                                     (4242, 'æøå"\\ \tx', "2fd17ce9-74f8-56fc-baf6-5131559ab627")):
        assert bim.import_persona_id(kilde, noegle) == forventet

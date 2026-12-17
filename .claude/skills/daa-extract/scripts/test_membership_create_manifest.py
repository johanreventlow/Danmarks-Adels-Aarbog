"""Task 13: byg_membership_create (membership_create, B38a-e). Opdigtede nøgler; ingen database."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import build_import_manifest as bim  # noqa: E402

PROFIL = {"source_id": -990061}
PLACERING = "22222222-2222-4222-8222-222222222222"


def _grundlag(**g):
    grundlag = {"record_key": "p-1", "persona_key": "rygrad:p-1", "bundet": True, "egen": True, "er_oprettelsespersona": True,
                "placering": "stamtavle", "har_slaegtskort": False, "placering_rolle": "principal_member"}
    grundlag.update(g)
    return grundlag


def _element(database="standard", **g):
    # I1: placeringens id kommer fra databasen (som byg_person_create), aldrig fra grundlaget: de gældende (accepterede) record-
    # placeringer, læst af selektoren i private.source_record_placement_current før kørslen.
    grundlag = _grundlag(**g)
    if database == "standard":
        database = {"source_record_placements": [PLACERING]}
    e = {"dependency_class": "membership_create", "noegle": {"persona_key": grundlag["persona_key"]}, "grundlag": grundlag}
    if database is not None:
        e["database"] = database
    return e


def test_stamtavle_payload_er_lukket_og_uden_lokale_id():
    p = bim.byg_membership_create(_element(), None, PROFIL)
    assert p == {"persona_key": "rygrad:p-1", "grundlag": {"art": "stamtavle", "source_record_placement_id": PLACERING}}
    assert "person_id" not in json.dumps(p) and "slaegt" not in json.dumps(p) and "lineage" not in json.dumps(p)


def test_uden_koordinat_payload_bærer_kun_record_key():
    p = bim.byg_membership_create(_element(database={"source_record_placements": []}, placering="uden_koordinat",
                                           har_slaegtskort=True), None, PROFIL)
    assert p == {"persona_key": "rygrad:p-1", "grundlag": {"art": "uden_koordinat", "noegle": "p-1"}}


def test_element_id_er_persona_noeglen():
    assert bim.membership_create_element_id("rygrad:p-1") == "membership-create:rygrad:p-1"


def test_springer_over_uden_identitetsbinding():
    assert bim.byg_membership_create(_element(bundet=False), None, PROFIL) is None


def test_springer_over_prod_person():
    # B38a: en prod-person (kort_samme) får intet medlemskab; serveren ville afvise den og vælte batchen.
    assert bim.byg_membership_create(_element(egen=False), None, PROFIL) is None


def test_springer_over_aegtefaelle_og_klyngemedlem():
    # B38a: kun oprettelsespersonaen får medlemskab; ægtefæller og klyngemedlemmer gør ikke.
    assert bim.byg_membership_create(_element(er_oprettelsespersona=False), None, PROFIL) is None


def test_springer_over_stamtavle_uden_eller_med_flere_gaeldende_placeringer():
    assert bim.byg_membership_create(_element(database={"source_record_placements": []}), None, PROFIL) is None
    andet = "33333333-3333-4333-8333-333333333333"
    assert bim.byg_membership_create(_element(database={"source_record_placements": [PLACERING, andet]}), None, PROFIL) is None


def test_springer_over_uden_koordinat_paa_placeret_post():
    # Serveren afviser uden_koordinat, når recorden har en placering (B26); byggeren sender den ikke.
    assert bim.byg_membership_create(_element(placering="uden_koordinat", har_slaegtskort=True), None, PROFIL) is None


def test_placeringens_id_kommer_fra_databasen_ikke_grundlaget():
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(source_record_placement_id=PLACERING), None, PROFIL)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(database=None), None, PROFIL)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(database={"source_record_placements": ["ikke-et-uuid"]}), None, PROFIL)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(database={"source_record_placements": [PLACERING], "ekstra": 1}), None, PROFIL)


def test_record_key_loft_paa_200_tegn():
    assert bim.byg_membership_create(_element(database={"source_record_placements": []}, placering="uden_koordinat",
                                              har_slaegtskort=True, record_key="x" * 200), None, PROFIL) is not None
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(database={"source_record_placements": []}, placering="uden_koordinat",
                                           har_slaegtskort=True, record_key="x" * 201), None, PROFIL)


def test_springer_over_uden_koordinat_uden_slaegtskort():
    assert bim.byg_membership_create(
        _element(database={"source_record_placements": []}, placering="uden_koordinat", har_slaegtskort=False), None, PROFIL) is None


def test_grundlagsfejl():
    for fejl in ({"person_id": 7}, ):
        with pytest.raises(bim.ManifestFejl):
            bim.byg_membership_create(_element(**fejl), None, PROFIL)                          # ukendt felt
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(placering="kort_samme"), None, PROFIL)              # ukendt placering
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(persona_key=""), None, PROFIL)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(bundet="ja"), None, PROFIL)                          # ikke en sandhedsværdi


def test_noegle_afviger_fra_grundlag():
    e = _element()
    e["noegle"] = {"persona_key": "rygrad:andet"}
    with pytest.raises(bim.ManifestFejl) as f:
        bim.byg_membership_create(e, None, PROFIL)
    assert f.value.kode == "MANIFEST_NOEGLE_UGYLDIG"


def test_co_principal_oprettelsespersona_giver_kort_og_ingen_payload():
    # I3: S5 genbruger en co_principal-placering, men membership_create kræver principal_member og ville afvise med MEMBERSHIP_CREATE_PLACERING
    # og vælte batchen; Python sender intet og giver kortet co_principal.
    assert bim.byg_membership_create(_element(placering_rolle="co_principal"), None, PROFIL) == {"kort": "co_principal"}
    assert bim.byg_membership_create(_element(placering_rolle="principal_member"), None, PROFIL)["persona_key"] == "rygrad:p-1"
    # uden_koordinat har ingen persona-placering (rollen er None), og rollen skal være en kendt værdi.
    assert bim.byg_membership_create(_element(database={"source_record_placements": []}, placering="uden_koordinat", har_slaegtskort=True,
                                              placering_rolle=None), None, PROFIL)["grundlag"]["art"] == "uden_koordinat"
    with pytest.raises(bim.ManifestFejl):
        bim.byg_membership_create(_element(placering_rolle="andet"), None, PROFIL)
    # Kortet kommer først efter de andre afvisninger: en ubunden eller ikke-oprettende persona giver stadig None.
    assert bim.byg_membership_create(_element(placering_rolle="co_principal", bundet=False), None, PROFIL) is None
    assert bim.byg_membership_create(_element(placering_rolle="co_principal", er_oprettelsespersona=False), None, PROFIL) is None


def test_ikke_registreret_i_payload_byggere():
    # Task 20 registrerer byggerne; indtil da må ingen klasse kunne bygges af manifestbyggeren.
    assert "membership_create" not in bim.PAYLOAD_BYGGERE

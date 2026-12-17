"""Task 12b: byg_family_marriage (S8 element 3). Opdigtede nøgler; ingen database."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import build_import_manifest as bim  # noqa: E402

PROFIL = {"source_id": -990061}
VIELSE = "11111111-1111-4111-8111-111111111111#" + "a" * 64


def _grundlag(**g):
    grundlag = {"record_key": "rygrad:p-1/1", "ordinal": 1, "foraelder_persona_key": "rygrad:p-1", "foraelder_bundet": True,
                "foraelder_egen": True, "aegtefaelle_persona_key": "rygrad:p-1#sp1", "aegtefaelle_bundet": True,
                "aegtefaelle_fremmed": False, "har_familie_valg": True, "vielse_noegle": VIELSE, "familie_element": True}
    grundlag.update(g)
    return grundlag


def _element(**g):
    grundlag = _grundlag(**g)
    return {"dependency_class": "family_marriage", "noegle": {"record_key": grundlag["record_key"], "ordinal": grundlag["ordinal"]},
            "grundlag": grundlag}


def test_lukket_noeglesaet_uden_lokale_id_og_bogtekst():
    p = bim.byg_family_marriage(_element(), None, PROFIL)
    assert set(p) == {"source_id", "record_key", "ordinal", "foraelder_persona_key", "aegtefaelle_persona_key", "vielse_noegle"}
    assert p["aegtefaelle_persona_key"] == "rygrad:p-1#sp1" and p["vielse_noegle"] == VIELSE and p["source_id"] == -990061
    assert "person_id" not in json.dumps(p) and "family_id" not in json.dumps(p)


def test_element_noegle_deler_hex_med_family_create():
    e = bim.family_marriage_element_id("rygrad:p-1/1", 2)
    assert e == "family_marriage:" + hashlib.sha256("rygrad:p-1/1:2".encode("utf-8")).hexdigest()
    assert e.split(":", 1)[1] == bim.family_create_element_id("rygrad:p-1/1", 2).split(":", 1)[1]


def test_springer_over_uden_binding_eller_familievalg():
    assert bim.byg_family_marriage(_element(foraelder_bundet=False), None, PROFIL) is None
    assert bim.byg_family_marriage(_element(har_familie_valg=False), None, PROFIL) is None


def test_springer_over_uden_bunden_aegtefaelle():
    # Intet at promovere: ægtefællen er ubundet eller findes ikke (element 3 kræver begge partnere).
    assert bim.byg_family_marriage(_element(aegtefaelle_bundet=False), None, PROFIL) is None
    assert bim.byg_family_marriage(_element(aegtefaelle_persona_key=None, aegtefaelle_bundet=False), None, PROFIL) is None


def test_prod_person_giver_kort():
    assert bim.byg_family_marriage(_element(foraelder_egen=False), None, PROFIL) == {"kort": "prod_person"}
    assert bim.byg_family_marriage(_element(aegtefaelle_fremmed=True), None, PROFIL) == {"kort": "prod_person"}


def test_eneforaelderfamilie_har_intet_element_tre():
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_marriage(_element(ordinal=0), None, PROFIL)


def test_grundlagsfejl():
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_marriage(_element(foraelder_person_id=7), None, PROFIL)                 # ukendt felt
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_marriage(_element(vielse_noegle=None), None, PROFIL)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_marriage(_element(aegtefaelle_bundet="ja"), None, PROFIL)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_marriage(_element(aegtefaelle_persona_key=None, aegtefaelle_bundet=True), None, PROFIL)
    e = _element()
    e["noegle"]["ordinal"] = 2
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_marriage(e, None, PROFIL)


def test_ikke_registreret_i_payload_byggere():
    assert "family_marriage" not in bim.PAYLOAD_BYGGERE


def test_springer_over_naar_element_et_ikke_gav_payload():
    # I-1 (B37f): kort (navnepar, flere_klausuler, prod_person) eller intet i stedet for family_create -> ingen familie i skrivelisten.
    assert bim.byg_family_marriage(_element(familie_element=False), None, PROFIL) is None
    # også når et prod-person-kort ellers ville fremkomme: ét kort pr. familie, ikke to
    assert bim.byg_family_marriage(_element(familie_element=False, foraelder_egen=False), None, PROFIL) is None


def test_familie_element_skal_vaere_sandhedsvaerdi():
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_marriage(_element(familie_element="ja"), None, PROFIL)


def test_vielse_noegle_skal_vaere_uuid_hash():
    # M-4: serveren kræver uuid#sha256-hex
    for daarlig in ("abc", "11111111-1111-4111-8111-111111111111", VIELSE.upper(), VIELSE + "0"):
        with pytest.raises(bim.ManifestFejl):
            bim.byg_family_marriage(_element(vielse_noegle=daarlig), None, PROFIL)


def test_ordinal_hoejst_99():
    assert bim.byg_family_marriage(_element(ordinal=99), None, PROFIL)["ordinal"] == 99
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_marriage(_element(ordinal=100), None, PROFIL)

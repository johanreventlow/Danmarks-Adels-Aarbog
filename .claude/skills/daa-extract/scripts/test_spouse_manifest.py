"""Tests for 7b L1b Task 11: byg_spouse_name, byg_spouse_create og byg_disposition (B36). Alle data er opdigtede."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import build_import_manifest as bim  # noqa: E402

PROFIL = {"source_id": -990061}
OBS = "11111111-1111-4111-8111-111111111111"
#: Delt med SQL-gruppen aegtefaelle: samme fixture, samme markørregel (private.aegteskab_markoerer, B36f/B36k).
FORMER = json.loads((HER.parents[3] / "tests" / "fixtures" / "relation-book-ordinal.json").read_text(encoding="utf-8"))


def _create(**g):
    grundlag = {"persona_key": "rygrad:p-1#sp1", "principal_persona_key": "rygrad:p-1", "navn": "Anna Alfa",
                "identitet_grundlag": "ny_person", "har_identitet": False, "hovedperson_egen": True,
                "doedsgrundlag": {"basis": "regel"}}
    grundlag.update(g)
    return {"dependency_class": "spouse_create", "noegle": {"persona_key": grundlag["persona_key"]}, "grundlag": grundlag}


def _name(**g):
    grundlag = {"persona_key": "rygrad:p-1#sp1", "observation_id": OBS, "name_from": 9, "name_to": 18, "navn": "Anna Alfa",
                "disposition_grund": None}
    grundlag.update(g)
    return {"dependency_class": "spouse_name", "noegle": {"persona_key": grundlag["persona_key"]}, "grundlag": grundlag}


def test_create_lukket_noeglesaet_uden_lokale_id():
    p = bim.byg_spouse_create(_create(), None, PROFIL)
    assert set(p) == {"source_id", "source_persona_id", "principal_persona_key", "doedsgrundlag"}
    assert p["source_persona_id"] == bim.source_persona_id(-990061, "rygrad:p-1#sp1")
    assert p["principal_persona_key"] == "rygrad:p-1" and p["doedsgrundlag"] == {"basis": "regel"}
    assert "principal_person_id" not in p and "grundlag" not in p and "identitet_version" not in p


def test_create_kort_doedsgrundlag():
    p = bim.byg_spouse_create(_create(doedsgrundlag={"basis": "kort", "noegle": "rygrad:p-1#sp1", "valg": "afdoed"}), None, PROFIL)
    assert p["doedsgrundlag"] == {"basis": "kort", "noegle": "rygrad:p-1#sp1", "valg": "afdoed"}


@pytest.mark.parametrize("navn", ["Greve Ib Iota", "Anna Baronesse Alfa", "Rigsgrevinde Dis", "komtesse Eva"])
def test_create_springer_titel_i_navn_over(navn):
    assert bim.byg_spouse_create(_create(navn=navn), None, PROFIL) is None


@pytest.mark.parametrize("grundlag", ["klynge", "kort_samme", "ingen", None])
def test_create_springer_over_uden_ny_person_raekke(grundlag):
    # B25: serveren kræver præcis identitetsrækken ny_person; en klynge- eller kort_samme-række (eller ingen) er ikke nok (I3).
    assert bim.byg_spouse_create(_create(identitet_grundlag=grundlag), None, PROFIL) is None


def test_create_springer_over_naar_aegtefaellen_allerede_har_identitet():
    # Led B / tidligere kørsel: serveren afviser med SPOUSE_CREATE_IDENTITET_DRIFT (I3).
    assert bim.byg_spouse_create(_create(har_identitet=True), None, PROFIL) is None


def test_create_springer_over_naar_hovedpersonen_ikke_er_importens_egen():
    assert bim.byg_spouse_create(_create(hovedperson_egen=False), None, PROFIL) is None


@pytest.mark.parametrize("aendring", [
    {"persona_key": ""}, {"principal_persona_key": " "}, {"navn": ""}, {"har_identitet": "ja"}, {"identitet_grundlag": 5},
    {"hovedperson_egen": None}, {"doedsgrundlag": {"basis": "gaet"}}, {"doedsgrundlag": {"basis": "regel", "x": 1}},
    {"doedsgrundlag": {"basis": "kort", "noegle": "andet", "valg": "afdoed"}},
])
def test_create_afviser_ugyldigt_grundlag(aendring):
    with pytest.raises(Exception) as e:
        bim.byg_spouse_create(_create(**aendring), None, PROFIL)
    assert "MANIFEST_GRUNDLAG_UGYLDIG" in str(e.value) or "MANIFEST_NOEGLE_UGYLDIG" in str(e.value)


def test_create_afviser_ekstra_felt():
    e = _create()
    e["grundlag"]["person_id"] = 5
    with pytest.raises(Exception):
        bim.byg_spouse_create(e, None, PROFIL)


def test_name_lukket_noeglesaet_uden_bogtekst():
    p = bim.byg_spouse_name(_name(), None, PROFIL)
    assert p == {"persona_key": "rygrad:p-1#sp1", "observation_id": OBS, "name_from": 9, "name_to": 18}
    assert "Anna" not in json.dumps(p)


@pytest.mark.parametrize("navn", ["Greve Ib Iota", "Hertuginde Dis"])
def test_name_springer_titel_i_navn_over(navn):
    assert bim.byg_spouse_name(_name(navn=navn), None, PROFIL) is None


@pytest.mark.parametrize("grund", ["nn", "uden_navn"])
def test_name_springer_pladsholder_aegteskab_over(grund):
    # Minor 2: et ægteskab med disposition nn/uden_navn har intet navn at acceptere (»NN« er ikke et navn).
    assert bim.byg_spouse_name(_name(disposition_grund=grund), None, PROFIL) is None


@pytest.mark.parametrize("grund", [None, "ikke_oprettet", "prod_person", "hovedpost_ikke_oprettet"])
def test_name_springer_ikke_over_for_andre_dispositioner(grund):
    assert bim.byg_spouse_name(_name(disposition_grund=grund), None, PROFIL) is not None


def test_s6_raekkefoelge_create_foer_name():
    # Minor 4: ægtefællens person oprettes før navnet (så navnehændelsen bærer personen); navn uden person er dog lovligt.
    assert bim.S6_RAEKKEFOELGE == ("spouse_create", "spouse_name")


@pytest.mark.parametrize("aendring", [
    {"observation_id": "ikke-uuid"}, {"disposition_grund": 5}, {"name_from": -1}, {"name_to": 9}, {"name_from": 18, "name_to": 9}, {"name_from": "9"},
    {"persona_key": ""}, {"navn": ""},
])
def test_name_afviser_ugyldigt_grundlag(aendring):
    with pytest.raises(Exception) as e:
        bim.byg_spouse_name(_name(**aendring), None, PROFIL)
    assert "MANIFEST_GRUNDLAG_UGYLDIG" in str(e.value)


def test_titelord_paritet_med_serverens_liste():
    # Python-tvillingen af private.relation_title_words(): samme ord, også rigs-/lens-præfikserne.
    for ord_ in ("baron", "baronesse", "friherre", "friherreinde", "greve", "grevinde", "hertug", "hertuginde",
                 "komtesse", "prins", "prinsesse", "rigsgreve", "lensbaron"):
        assert bim._navn_har_titel(f"Xa {ord_} Yb") is True
    assert bim._navn_har_titel("Anna Alfa") is False and bim._navn_har_titel("Bo Greven") is False


def _disp(**g):
    grundlag = {"art": "aegteskab", "noegle": "k#a", "valg": "disposition", "grund": "nn"}
    grundlag.update(g)
    return {"dependency_class": "disposition", "noegle": {}, "grundlag": grundlag}


def test_disposition_hovedpost_form():
    assert bim.byg_disposition(_disp(art="hovedpost", noegle="r-1", grund="ikke_oprettet", valg=None), None, PROFIL) == {
        "art": "hovedpost", "noegle": "r-1", "vaerdi": {"grund": "ikke_oprettet"}}
    assert bim.byg_disposition(_disp(art="hovedpost", noegle="r-1", grund="prod_person", valg=None), None, PROFIL)["vaerdi"] == {"grund": "prod_person"}


@pytest.mark.parametrize("grund", ["nn", "uden_navn", "ikke_oprettet", "prod_person", "hovedpost_ikke_oprettet"])
def test_disposition_aegteskab_disposition(grund):
    r = bim.byg_disposition(_disp(grund=grund), None, PROFIL)
    assert r == {"art": "aegteskab", "noegle": "k#a", "vaerdi": {"valg": "disposition", "grund": grund}}


def test_disposition_aegteskab_familie():
    r = bim.byg_disposition(_disp(valg="familie", grund=None), None, PROFIL)
    assert r == {"art": "aegteskab", "noegle": "k#a", "vaerdi": {"valg": "familie"}}


@pytest.mark.parametrize("aendring", [
    {"art": "slaegt"}, {"grund": "andet"}, {"valg": "gaet"}, {"valg": "familie", "grund": "nn"}, {"noegle": ""},
    {"noegle": "12345"}, {"noegle": "11111111-1111-4111-8111-111111111111"}, {"valg": "disposition", "grund": None},
])
def test_disposition_afviser_ugyldig_form(aendring):
    with pytest.raises(Exception) as e:
        bim.byg_disposition(_disp(**aendring), None, PROFIL)
    assert "MANIFEST_GRUNDLAG_UGYLDIG" in str(e.value)


def test_disposition_hovedpost_afviser_valg_og_aegteskabsgrunde():
    with pytest.raises(Exception):
        bim.byg_disposition(_disp(art="hovedpost", noegle="r-1", grund="nn", valg=None), None, PROFIL)
    with pytest.raises(Exception):
        bim.byg_disposition(_disp(art="hovedpost", noegle="r-1", grund="ikke_oprettet", valg="disposition"), None, PROFIL)


def test_markoerer_i_den_delte_fixture():
    # Pytest-tvillingen af private.aegteskab_markoerer: samme regel, samme liste (B36f). Antallet er markører ved sætningsgrænser,
    # uden parenteser; alle bogens ordinalformer (expect) tæller mindst én.
    for f in FORMER:
        assert bim.aegteskab_markoerer(f["raw"]) == f["antal"], f["raw"]
        if f["expect"] is not None:
            assert bim.aegteskab_markoerer(f["raw"]) >= 1
    assert len(FORMER) >= 20
    assert bim.aegteskab_markoerer("g.1°m. Eva Epsilon") == 1 and bim.aegteskab_markoerer(None) == 0


def test_markoerer_midt_i_klausulen_og_to_i_en():
    assert bim.aegteskab_markoerer("Orm, f. 1700. – Gift m. Ria Ro.") == 1
    assert bim.aegteskab_markoerer("Orm, f. 1700. – Gift 1° m. A. – Gift 2° m. B.") == 2
    assert bim.aegteskab_markoerer("Orm, f. 1700. Gift 1721 m. A; gift 2. gang 1730 m. B.") == 2
    assert bim.aegteskab_markoerer("Orm (gift 1° m. A)") == 0
    assert bim.aegteskab_markoerer("G. Hr. Orm, f. 1700") == 0    # barnenummer læst som »G.« (OCR) er ikke en markør


def _kdisp(**g):
    grundlag = {"occurrence_key": "occ-1", "grund": "overset_godkendt", "daekker": 1}
    grundlag.update(g)
    return {"dependency_class": "disposition", "noegle": {}, "grundlag": grundlag}


def test_klausul_disposition_form():
    # B36g: den lukkede klausulform med nøglen klausul:<occurrence_key>.
    assert bim.byg_klausul_disposition(_kdisp(), None, PROFIL) == {
        "art": "aegteskab", "noegle": "klausul:occ-1", "vaerdi": {"valg": "klausul", "grund": "overset_godkendt", "daekker": 1}}
    assert bim.byg_klausul_disposition(_kdisp(grund="ikke_aegteskab", daekker=2), None, PROFIL)["vaerdi"]["daekker"] == 2


@pytest.mark.parametrize("aendring", [{"grund": "andet"}, {"daekker": 0}, {"daekker": "1"}, {"occurrence_key": ""}])
def test_klausul_disposition_afviser_ugyldig(aendring):
    with pytest.raises(Exception):
        bim.byg_klausul_disposition(_kdisp(**aendring), None, PROFIL)

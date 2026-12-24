"""Tests for 7b L1b Task 12a: byg_family_create (B37a-f) og B14-eksporten af godkendte forældre-barn-par (B14, B37j). Opdigtede data."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import build_import_manifest as bim  # noqa: E402
import krydstjek_placering as kt  # noqa: E402
import test_krydstjek_placering as tk  # noqa: E402

PROFIL = {"source_id": -990061}
OCC = {"occ-a": "occ-a-nøgle"}


KLAUSUL = {"occurrence_key": "occ-a", "char_from": 40, "char_to": 60}
REF = {"count": 2, "sex": "mand", "uncertain": False, "gen_local": None, "gen_through": None, "section": None, "nr_from": None, "nr_to": None}


def _barn(rk="rygrad:b-1/1", pk="rygrad:b-1", bundet=True, par=True, egen=True, klausuler=None, kun_navnepar=False,
          fra_egen_post=True):
    return {"record_key": rk, "persona_key": pk, "bundet": bundet, "egen": egen, "par_godkendt": par, "kun_navnepar": kun_navnepar,
            "fra_egen_post": fra_egen_post,
            "par_klausuler": [dict(KLAUSUL, ref=REF)] if klausuler is None else klausuler}


def _grundlag(**g):
    grundlag = {"record_key": "rygrad:p-1/1", "ordinal": 1, "foraelder_persona_key": "rygrad:p-1", "foraelder_bundet": True,
                "foraelder_egen": True, "aegtefaelle_persona_key": "rygrad:p-1#sp1", "aegtefaelle_fremmed": False,
                "vielse_aegtefaelle": {"persona_key": "rygrad:p-1#sp1", "bundet": True},
                "vielse_noegle": "11111111-1111-4111-8111-111111111111#" + "a" * 64,
                "har_familie_valg": True, "aegteskaber": [{"ordinal": 1, "valg": "familie"}], "born": [_barn()],
                "boerneklausul": dict(KLAUSUL)}
    grundlag.update(g)
    return grundlag


def _element(**g):
    grundlag = _grundlag(**g)
    return {"dependency_class": "family_create", "noegle": {"record_key": grundlag["record_key"], "ordinal": grundlag["ordinal"]},
            "grundlag": grundlag}


def test_lukket_noeglesaet_uden_lokale_id_og_bogtekst():
    p = bim.byg_family_create(_element(), None, PROFIL)
    assert set(p) == {"source_id", "record_key", "ordinal", "foraelder_persona_key", "aegtefaelle_persona_key", "vielse_noegle",
                      "born", "boerneklausul"}
    assert p["born"] == [{"record_key": "rygrad:b-1/1", "persona_key": "rygrad:b-1"}]
    assert p["boerneklausul"] == {"occurrence_key": "occ-a", "char_from": 40, "char_to": 60}
    assert "person_id" not in json.dumps(p) and "family_id" not in json.dumps(p)


def test_element_noegle_er_sha_af_record_key_og_ordinal():
    import hashlib
    e = bim.family_create_element_id("rygrad:p-1/1", 2)
    assert e == "family_create:" + hashlib.sha256("rygrad:p-1/1:2".encode("utf-8")).hexdigest()
    assert bim.family_create_element_id("rygrad:p-1/1", 0) != e


def test_born_sorteres_efter_record_key():
    p = bim.byg_family_create(_element(born=[_barn("rygrad:b-2/1", "rygrad:b-2"), _barn("rygrad:b-1/1", "rygrad:b-1")]), None, PROFIL)
    assert [b["record_key"] for b in p["born"]] == ["rygrad:b-1/1", "rygrad:b-2/1"]


def test_springer_over_naar_foraelder_ikke_er_bundet():
    assert bim.byg_family_create(_element(foraelder_bundet=False), None, PROFIL) is None


def test_springer_over_naar_vielse_mangler_familievalg():
    assert bim.byg_family_create(_element(har_familie_valg=False), None, PROFIL) is None


def test_klyngebarn_udelades_og_familien_skrives():
    """Et barn, hvis person ikke er oprettet af barnets egen post (identity_rule), afvises af serveren (FAMILY_CREATE_BARN_PERSONA). Før gav det
    kortet `klyngebarn` for hele familien, efter at godkendelsen var låst; koordinatorens afgørelse 23/12 (B37m rettet): barnet udelades og
    står i kædens opgaver, og søskende og familie skrives."""
    born = [_barn(), _barn("rygrad:b-2/1", "rygrad:b-2", fra_egen_post=False)]
    assert [b["record_key"] for b in bim.byg_family_create(_element(born=born), None, PROFIL)["born"]] == ["rygrad:b-1/1"]


def test_barn_uden_binding_eller_godkendt_par_udelades_men_familien_bliver():
    p = bim.byg_family_create(_element(born=[_barn("rygrad:b-1/1", "rygrad:b-1"), _barn("rygrad:b-2/1", "rygrad:b-2", bundet=False),
                                             _barn("rygrad:b-3/1", "rygrad:b-3", par=False)]), None, PROFIL)
    assert [b["record_key"] for b in p["born"]] == ["rygrad:b-1/1"]


def test_vielse_uden_boern_beholdes_uden_klausul():
    p = bim.byg_family_create(_element(born=[], boerneklausul=None), None, PROFIL)
    assert p["born"] == [] and p["boerneklausul"] is None and p["ordinal"] == 1


def _enlig(**g):
    basis = dict(ordinal=0, aegtefaelle_persona_key=None, vielse_aegtefaelle=None, vielse_noegle=None, har_familie_valg=False, aegteskaber=[])
    basis.update(g)
    return _element(**basis)


def test_eneforaelder_uden_tilbageblevne_boern_springes_over():
    assert bim.byg_family_create(_enlig(born=[_barn(bundet=False)]), None, PROFIL) is None


def test_eneforaelder_uden_vielse_kraever_ikke_familievalg():
    e = _enlig()
    p = bim.byg_family_create(e, None, PROFIL)
    assert p["ordinal"] == 0 and p["vielse_noegle"] is None and p["aegtefaelle_persona_key"] is None


def test_ukendte_grundlagsfelter_afvises():
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_create(_element(foraelder_person_id=7), None, PROFIL)


def test_registreret_i_payload_byggere():
    assert "family_create" in bim.PAYLOAD_BYGGERE


# --- B14: eksporten af godkendte par (krydstjek_port -> foraeldre_par-dispositioner) ---------------------------------------

def _eksport(oevrige=()):
    preview = tk._preview(tk.PL3)
    return preview


def _dispositioner(pakke=None, eksport=None):
    preview = tk._preview(tk.PL3)
    pakke = pakke or tk.INGEN
    return kt.foraeldre_par_dispositioner(eksport or tk.EKSPORT, tk._grundlag(preview), pakke,
                                          occurrence_noegler={"occ-a": "occ-a-nøgle"})


def test_eksport_udelader_uafgjort_afvigelse_og_beholder_det_rene_par():
    # b afviger (samme led som forælderen) og er uafgjort; c er ok.
    d = _dispositioner()
    assert [x["noegle"] for x in d] == ["c:a"]
    assert d[0]["art"] == "foraeldre_par"


def test_eksport_form_er_b37j_og_uden_id_noegler():
    d = _dispositioner()[0]
    assert set(d["vaerdi"]) == {"klausuler", "input_sha256", "konfidens", "kuld"}
    k = d["vaerdi"]["klausuler"][0]
    assert set(k) == {"occurrence_key", "char_from", "char_to", "ref"} and k["occurrence_key"] == "occ-a-nøgle"
    assert d["vaerdi"]["konfidens"] == "sikker" and d["vaerdi"]["kuld"] is None
    assert len(d["vaerdi"]["input_sha256"]) == 64
    assert "occurrence_id" not in json.dumps(d)


def test_par_forkert_giver_ingen_familieled():
    pre = tk._preview(tk.PL3)
    stoppet = kt.krydstjek_port(tk.EKSPORT, tk._grundlag(pre), tk.INGEN)
    pakke = tk._afg(stoppet, {"b": "par_forkert"})
    assert [x["noegle"] for x in _dispositioner(pakke)] == ["c:a"]
    assert not any(x["noegle"].startswith("b:") for x in _dispositioner(pakke))


def test_hold_tilbage_giver_ingen_familieled_for_den_record():
    pre = tk._preview(tk.PL3)
    stoppet = kt.krydstjek_port(tk.EKSPORT, tk._grundlag(pre), tk.INGEN)
    pakke = tk._afg(stoppet, {"b": "hold_tilbage"})
    assert [x["noegle"] for x in _dispositioner(pakke)] == ["c:a"]


def test_hold_tilbage_af_barnet_c_fjerner_dets_par():
    pre = tk._preview(tk.PL3)
    eks = {"klausuler": [tk._kl("a", 3)], "s3_navne": []}   # kun c i klausulen (b er ikke barn)
    stoppet = kt.krydstjek_port(eks, tk._grundlag(pre), tk.INGEN)
    assert stoppet["afviger"] == []
    pakke = tk._afg(stoppet, {"c": "hold_tilbage"}, sha="0" * 64)
    d = kt.foraeldre_par_dispositioner(eks, tk._grundlag(pre), pakke, occurrence_noegler={"occ-a": "x"})
    # En hold_tilbage uden en aktuel afvigelse at passe til er forældet og gælder ikke: parret består.
    assert [x["noegle"] for x in d] == ["c:a"]


def test_manglende_occurrence_noegle_er_fejl():
    with pytest.raises(kt.ParEksportFejl):
        kt.foraeldre_par_dispositioner(tk.EKSPORT, tk._grundlag(tk._preview(tk.PL3)), tk.INGEN, occurrence_noegler={})


def test_navnepar_uden_klausul_eksporteres_ikke():
    eks = {"klausuler": [], "s3_navne": []}
    assert kt.foraeldre_par_dispositioner(eks, tk._grundlag(tk._preview(tk.PL3)), tk.INGEN, occurrence_noegler={}) == []


def test_flere_klausuler_giver_een_raekke_med_alle():
    pre = tk._preview([tk._pl("a", 1, 1), tk._pl("c", 3, 2)])
    eks = {"klausuler": [tk._kl("a", 3), {**tk._kl("a", 3), "occurrence_id": "occ-a2", "char_from": 60, "char_to": 90}],
           "s3_navne": []}
    d = kt.foraeldre_par_dispositioner(eks, tk._grundlag(pre), tk.INGEN, occurrence_noegler={"occ-a": "k1", "occ-a2": "k2"})
    assert [x["noegle"] for x in d] == ["c:a"]
    assert sorted(k["occurrence_key"] for k in d[0]["vaerdi"]["klausuler"]) == ["k1", "k2"]


# --- Fix round 1 (B37l-B37o, M6) -----------------------------------------------------------------------------------------------------------

EKSEMPLER = json.loads((HER.parents[3] / "tests" / "sql" / "import-kontrol" / "familie-barn-ordinal.json").read_text(encoding="utf-8"))


@pytest.mark.parametrize("eks", EKSEMPLER, ids=[e["navn"] for e in EKSEMPLER])
def test_barn_familie_ordinal_delt_med_sql(eks):
    assert bim.barn_familie_ordinal(eks["aegteskaber"]) == eks["forventet"]
    assert len(EKSEMPLER) >= 8


def test_boern_foelger_kun_det_ene_familieaegteskab_ikke_kuld():
    # To ægteskaber med familievalg: børnene hører i eneforælderfamilien; ægteskabsfamilierne får ingen børn (ingen gætning på en mor).
    to = [{"ordinal": 1, "valg": "familie"}, {"ordinal": 2, "valg": "familie"}]
    for ordinal in (1, 2):
        p = bim.byg_family_create(_element(ordinal=ordinal, aegteskaber=to, born=[_barn()], boerneklausul=dict(KLAUSUL)), None, PROFIL)
        assert p["born"] == [] and p["boerneklausul"] is None
    p0 = bim.byg_family_create(_enlig(aegteskaber=to, born=[_barn()]), None, PROFIL)
    assert [b["record_key"] for b in p0["born"]] == ["rygrad:b-1/1"]


def test_eneste_aegteskab_uden_familie_giver_boern_i_eneforaelderfamilien():  # B37q: også eneste disponerede ægteskab
    nn = [{"ordinal": 1, "valg": "disposition"}]
    assert bim.byg_family_create(_element(aegteskaber=nn, har_familie_valg=False), None, PROFIL) is None
    p0 = bim.byg_family_create(_enlig(aegteskaber=nn, born=[_barn()]), None, PROFIL)
    assert p0["ordinal"] == 0 and len(p0["born"]) == 1


def test_hovedperson_der_findes_i_forvejen_springer_familien_over():
    """Koordinatorens afgørelse 23/12 (B37m rettet): importen skriver intet på en prod-person, så familien udelades og står i kædens opgaver.
    Et kort ville stoppe S8, efter at godkendelsen er låst, og intet svar kunne lukke det."""
    for e in (_element(foraelder_egen=False), _enlig(foraelder_egen=False, born=[_barn()]), _element(foraelder_egen=False, aegtefaelle_fremmed=True)):
        assert bim.byg_family_create(e, None, PROFIL) is None


def test_barn_der_findes_i_forvejen_udelades_og_soeskende_skrives():
    fremmed = _barn("rygrad:b-2/1", "rygrad:b-2", egen=False, fra_egen_post=False)
    assert [b["record_key"] for b in bim.byg_family_create(_element(born=[_barn(), fremmed]), None, PROFIL)["born"]] == ["rygrad:b-1/1"]
    # det eneste barn: vielsesfamilien skrives uden børn og klausul, og eneforælderfamilien slet ikke
    p = bim.byg_family_create(_element(born=[fremmed]), None, PROFIL)
    assert p["born"] == [] and p["boerneklausul"] is None
    assert bim.byg_family_create(_enlig(born=[fremmed]), None, PROFIL) is None


def test_skjult_aegtefaelle_er_stadig_et_kort():   # fail-closed: kæden afviser svaret, før tillægget fryses (KAEDE_MAALPERSON_SKJULT)
    assert bim.byg_family_create(_element(aegtefaelle_fremmed=True), None, PROFIL) == {"kort": "prod_person"}


def test_navnepar_giver_kort_for_hele_familien():
    # B37r: signalet kommer fra grundlaget (barnet står under forælderen, kun et navnepar), ikke fra par_godkendt; et godkendt barn
    # uden klausuler er en umulig tilstand i kæden, men giver stadig kortet.
    e = _element(born=[_barn(), _barn("rygrad:b-2/1", "rygrad:b-2", par=False, klausuler=[], kun_navnepar=True)])
    assert bim.byg_family_create(e, None, PROFIL) == {"kort": "navnepar"}
    e = _enlig(born=[_barn("rygrad:b-2/1", "rygrad:b-2", par=False, klausuler=[], kun_navnepar=True)])
    assert bim.byg_family_create(e, None, PROFIL) == {"kort": "navnepar"}
    e = _element(born=[_barn(), _barn("rygrad:b-2/1", "rygrad:b-2", klausuler=[])])
    assert bim.byg_family_create(e, None, PROFIL) == {"kort": "navnepar"}


def test_par_forkert_barn_udelukkes_og_blokerer_ikke():
    # B37r: et barn afgjort par_forkert (par_godkendt=False, kun_navnepar=False) udelades som før; familien bliver.
    e = _element(born=[_barn(), _barn("rygrad:b-2/1", "rygrad:b-2", par=False, klausuler=[], kun_navnepar=False)])
    p = bim.byg_family_create(e, None, PROFIL)
    assert [b["record_key"] for b in p["born"]] == ["rygrad:b-1/1"]


def test_navnepar_barn_i_anden_familie_blokerer_ikke():
    # Barnet hører (B37q) i eneforælderfamilien, så vielsesfamilien påvirkes ikke af dets navnepar.
    to = [{"ordinal": 1, "valg": "familie"}, {"ordinal": 2, "valg": "familie"}]
    e = _element(aegteskaber=to, born=[_barn("rygrad:b-2/1", "rygrad:b-2", par=False, klausuler=[], kun_navnepar=True)])
    p = bim.byg_family_create(e, None, PROFIL)
    assert p["born"] == []


def test_foerste_aegteskab_disponeret_giver_ingen_mor():
    # B37q: g. 1° m. N.N. (disposition); g. 2° m. Anna (familie): børnene i eneforælderfamilien, ikke Annas.
    ag = [{"ordinal": 1, "valg": "disposition"}, {"ordinal": 2, "valg": "familie"}]
    anna = bim.byg_family_create(_element(ordinal=2, aegteskaber=ag), None, PROFIL)
    assert anna["born"] == [] and anna["boerneklausul"] is None
    enlig = bim.byg_family_create(_enlig(aegteskaber=ag), None, PROFIL)
    assert [b["record_key"] for b in enlig["born"]] == ["rygrad:b-1/1"]


def test_boern_over_flere_klausuler_eller_refs_giver_kort():
    anden = dict(KLAUSUL, char_from=70, char_to=90, ref=REF)
    e = _element(born=[_barn(), _barn("rygrad:b-2/1", "rygrad:b-2", klausuler=[anden])])
    assert bim.byg_family_create(e, None, PROFIL) == {"kort": "flere_klausuler"}
    andet_ref = dict(KLAUSUL, ref=dict(REF, sex="kvinde"))
    e = _element(born=[_barn(), _barn("rygrad:b-2/1", "rygrad:b-2", klausuler=[andet_ref])])
    assert bim.byg_family_create(e, None, PROFIL) == {"kort": "flere_klausuler"}
    # Et barn med flere klausuler i parret er i orden, når den valgte klausul er blandt dem.
    ok = _element(born=[_barn(), _barn("rygrad:b-2/1", "rygrad:b-2", klausuler=[anden, dict(KLAUSUL, ref=REF)])])
    assert len(bim.byg_family_create(ok, None, PROFIL)["born"]) == 2


def test_dublet_barn_og_forkert_aegtefaelle_er_grundlagsfejl():
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_create(_element(born=[_barn(), _barn()]), None, PROFIL)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_create(_element(aegtefaelle_persona_key="rygrad:andre#sp1"), None, PROFIL)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_create(_element(aegtefaelle_persona_key=None), None, PROFIL)             # M6: den bundne ægtefælle kan ikke udelades
    with pytest.raises(bim.ManifestFejl):
        bim.byg_family_create(_enlig(aegtefaelle_persona_key="rygrad:p-1#sp1", born=[_barn()]), None, PROFIL)
    ok = bim.byg_family_create(_element(aegtefaelle_persona_key=None, vielse_aegtefaelle={"persona_key": "rygrad:p-1#sp1", "bundet": False}),
                               None, PROFIL)
    assert ok["aegtefaelle_persona_key"] is None


def test_navngivet_ubunden_aegtefaelle_giver_ingen_payload():
    # C-I8 (B36e): serveren afviser en navngiven, ubunden ægtefælle med FAMILY_CREATE_PERSONA_UBUNDET og vælter batchen; Python sender derfor intet.
    e = _element(vielse_aegtefaelle={"persona_key": "rygrad:p-1#sp1", "bundet": False})
    assert e["grundlag"]["aegtefaelle_persona_key"] == "rygrad:p-1#sp1"
    assert bim.byg_family_create(e, None, PROFIL) is None

"""Tests for 7b L1b Task 20c: godkendelsen, accepten og identitetsreglen fra pakken. Alle data er opdigtede.

Formerne er writernes (schema.sql: red_apply_reimport_import_godkendelse, _interpretation_accept, _identity_rule).
"""
from __future__ import annotations

import copy
import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import kandidatgate as kg  # noqa: E402

PROFIL = {"source_id": 77}
IK = "22222222-2222-4222-8222-222222222222"
B1, B2 = "33333333-3333-4333-8333-333333333333", "44444444-4444-4444-8444-444444444444"
H = lambda c: c * 64  # noqa: E731
KLYNGE_AB = H("c")
IMPORT_ID = "0b9c7a52-5d1e-4c1a-9f00-000000000011"
FAMILIE_REF = "family_create:" + H("d")


def _kode(fn):
    with pytest.raises(bim.ManifestFejl) as e:
        fn()
    return e.value


# --- byggerne -------------------------------------------------------------------------------------------------------------

def _accept(regel="pakke-accept-v1", predicate="person.birth", **g):
    grundlag = {"interpretation_key": IK, "version": 1, "predicate": predicate, "value_sha256": H("1"), "regel": regel,
                "package_sha256": H("2")}
    if regel == "familie-accept-v1":
        grundlag.update(predicate="relation.marriage", family_ref=FAMILIE_REF)
    grundlag.update(g)
    return {"dependency_class": "interpretation_accept", "noegle": {"interpretation_key": IK}, "grundlag": grundlag}


@pytest.mark.parametrize("regel,praedikat", [("pakke-accept-v1", "person.name"), ("pakke-accept-v1", "person.death"),
                                              ("relationspersona-accept-v1", "person.birth"), ("familie-accept-v1", None)])
def test_accept_payload_er_grundlaget(regel, praedikat):
    e = _accept(regel, **({"predicate": praedikat} if praedikat else {}))
    p = bim.byg_interpretation_accept(e, None, PROFIL)
    assert p == e["grundlag"] and ("family_ref" in p) == (regel == "familie-accept-v1")
    assert set(p) <= {"interpretation_key", "version", "predicate", "value_sha256", "regel", "package_sha256", "family_ref"}


@pytest.mark.parametrize("aendring", [
    {"regel": "ukendt-v1"}, {"predicate": "relation.marriage"}, {"version": 0}, {"version": 1.0}, {"version": True},
    {"value_sha256": "xyz"}, {"package_sha256": H("A")}, {"interpretation_key": "ikke-uuid"}, {"family_ref": FAMILIE_REF},
    {"ekstra": 1},
])
def test_accept_afviser_ugyldig_form(aendring):
    e = _accept()
    e["grundlag"].update(aendring)
    assert _kode(lambda: bim.byg_interpretation_accept(e, None, PROFIL)).kode in ("MANIFEST_GRUNDLAG_UGYLDIG", "MANIFEST_NOEGLE_UGYLDIG")


def test_familie_accept_kraever_family_ref_i_serverens_form():
    for ref in ("family_marriage:" + H("d"), "family_create:" + H("D"), "family_create:abc", 5):
        e = _accept("familie-accept-v1", family_ref=ref)
        assert _kode(lambda: bim.byg_interpretation_accept(e, None, PROFIL)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"
    e = _accept("familie-accept-v1")
    del e["grundlag"]["family_ref"]
    assert _kode(lambda: bim.byg_interpretation_accept(e, None, PROFIL)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


def _regel(art="klynge", persona="rygrad:p-2", **g):
    grundlag = {"persona_key": persona, "grundlag": art, "identitet_version": 1}
    if art == "klynge":
        grundlag["klynge"] = KLYNGE_AB
        grundlag["oprettelsespost"] = "rygrad:p-1"
    if art == "kort_samme":
        grundlag["person_id"] = 7
    grundlag.update(g)
    return {"dependency_class": "identity_rule", "noegle": {"persona_key": persona}, "grundlag": grundlag}


def test_identity_rule_klynge_og_kort_samme():
    pid = bim.source_persona_id(77, "rygrad:p-2")
    assert bim.byg_identity_rule(_regel("klynge"), None, PROFIL) == {
        "grundlag": "klynge", "identitet_version": 1, "klynge": KLYNGE_AB, "rule": "import-klynge-v1", "source_id": 77,
        "source_persona_id": pid}
    assert bim.byg_identity_rule(_regel("kort_samme"), None, PROFIL) == {
        "grundlag": "kort_samme", "identitet_version": 1, "noegle": "rygrad:p-2", "person_id": 7, "rule": "import-klynge-v1",
        "source_id": 77, "source_persona_id": pid}


def test_oprettelsesposten_faar_ingen_klynge_regel():
    # S5 opretter personen til oprettelsesposten; serveren afviser en klynge-regel for den (IDENTITY_RULE_OPRETTELSESPOST).
    assert bim.byg_identity_rule(_regel("klynge", persona="rygrad:p-1"), None, PROFIL) is None
    e = _regel("klynge")
    del e["grundlag"]["oprettelsespost"]
    assert _kode(lambda: bim.byg_identity_rule(e, None, PROFIL)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


def test_ny_person_giver_ingen_operation():
    assert bim.byg_identity_rule(_regel("ny_person"), None, PROFIL) is None


@pytest.mark.parametrize("art,aendring", [
    ("ny_person", {"klynge": KLYNGE_AB}), ("klynge", {"person_id": 7}), ("klynge", {"klynge": "kort"}), ("kort_samme", {"person_id": "7"}),
    ("kort_samme", {"person_id": True}), ("kort_samme", {"person_id": 9_007_199_254_740_992}), ("klynge", {"grundlag": "ukendt"}),
    ("klynge", {"identitet_version": -1}), ("klynge", {"persona_key": "andet"}), ("klynge", {"persona_key": ""}),
])
def test_identity_rule_afviser_ugyldig_form(art, aendring):
    e = _regel(art, **aendring)
    assert _kode(lambda: bim.byg_identity_rule(e, None, PROFIL)).kode in ("MANIFEST_GRUNDLAG_UGYLDIG", "MANIFEST_NOEGLE_UGYLDIG")


# --- dispositionerne ------------------------------------------------------------------------------------------------------

def _klynge(medlemmer, udfald, prod=(), klynge_id=None):
    return {"klynge_id": klynge_id or H("a"), "medlemmer": list(medlemmer), "klynge_udfald": "sikker",
            "prod_kandidater": [{"person_id": p, "score": s} for p, s in prod], "egne_kandidater": [],
            "udfald": udfald, "aarsag": [], "uden_navn": False, "kort_hash": "h-" + "-".join(medlemmer)}


def _gate():
    return {"gate_version": "import-gate-2", "led": "A", "cfg": {"kandidat": 0.5, "sikker": 0.7}, "registrering": [],
            "klynger": [_klynge(["rygrad:p-1"], "ny_person", klynge_id=H("1")),
                        _klynge(["rygrad:p-2", "rygrad:p-3"], "ny_person", klynge_id=KLYNGE_AB),
                        _klynge(["rygrad:p-4"], "kort", prod=[(7, 0.6)], klynge_id=H("4")),
                        _klynge(["rygrad:p-5"], "kort", prod=[(8, 0.6), (9, 0.55)], klynge_id=H("5"))]}


def _basispakke():
    return {"schema_version": ap.SCHEMA_VERSION, "import_key": "opdigtet-import",
            "profiles": [{"profile_id": "profil-a", "profile_sha256": H("a")}], "runner_output": [], "afgoerelser": []}


def _afg(noegle, grundlag_sha, valg):
    return {"noegle": noegle, "art": "kort", "valg": valg, "input_sha256": grundlag_sha, "profile_id": "profil-a",
            "begrundelse": "opdigtet"}


def _kort_valg(gate, persona, valg):
    k = next(k for k in gate["klynger"] if persona in k["medlemmer"])
    return _afg(kg.persona_noegle(persona), kg.persona_input_sha256(gate, k), valg)


DOEDS = bim.doedsgrundlag("rygrad:r-1", [1950, 2001], False, 1906)
SLAEGT = {"record_key": "rygrad:r-9", "struktur_noegler": ["testslaegt-a", "testslaegt-b"]}
DOEDS_NOEGLE = {"record_key": "rygrad:r-1", "klasse": "person_from_persona"}
SLAEGT_NOEGLE = {"record_key": "rygrad:r-9", "klasse": "disposition"}
SLAEGT_GRUNDLAG = {"art": "slaegt", "record_key": "rygrad:r-9", "struktur_noegler": ["testslaegt-a", "testslaegt-b"]}
PAR = {"art": "foraeldre_par", "noegle": "rygrad:b-1:rygrad:f-1",
       "vaerdi": {"klausuler": [{"occurrence_key": "occ-1", "char_from": 1, "char_to": 9,
                                 "ref": {"count": 1, "gen_local": 1, "gen_through": None, "nr_from": 1, "nr_to": None,
                                         "section": None, "sex": "m", "uncertain": False}}],
                  "input_sha256": H("e"), "konfidens": "sikker", "kuld": None}}


def _disp_element(**g):
    return {"dependency_class": "disposition", "noegle": {}, "grundlag": g}


HOVEDPOST = _disp_element(art="hovedpost", noegle="rygrad:r-2", valg=None, grund="ikke_oprettet")
AEGTESKAB = _disp_element(art="aegteskab", noegle="k#a", valg="familie", grund=None)
KLAUSUL = _disp_element(occurrence_key="occ-1", grund="overset_godkendt", daekker=2)


def _pakke():
    gate = _gate()
    pakke = kg.gate_til_pakke(gate, _basispakke())
    pakke["afgoerelser"] = [
        _kort_valg(gate, "rygrad:p-4", "kort_samme"), _kort_valg(gate, "rygrad:p-5", "ny_person"),
        _afg(DOEDS_NOEGLE, ap.input_sha256("kort", DOEDS), "afdoed"),
        _afg(SLAEGT_NOEGLE, ap.input_sha256("kort", SLAEGT_GRUNDLAG), "testslaegt-b")]
    return gate, pakke


def _disp(gate, pakke, **o):
    kw = {"gate": gate, "doedsgraense": 1906, "oprettelsesposter": {KLYNGE_AB: "rygrad:p-2"}, "doedsgrundlag": [{"noegle": DOEDS_NOEGLE, "grundlag": DOEDS}],
          "slaegt": [SLAEGT], "elementer": [HOVEDPOST, AEGTESKAB, KLAUSUL], "par": [PAR]}
    kw.update(o)
    return bim.dispositioner_fra_pakke(pakke, **kw)


def test_dispositioner_alle_arter():
    gate, pakke = _pakke()
    d = _disp(gate, pakke)
    assert [(r["art"], r["noegle"]) for r in d] == sorted((r["art"], r["noegle"]) for r in d)
    ved = {(r["art"], r["noegle"]): r for r in d}
    assert ved[("identitet", "rygrad:p-1")]["vaerdi"] == {"grundlag": "ny_person"}
    for p in ("rygrad:p-2", "rygrad:p-3"):
        assert ved[("identitet", p)]["vaerdi"] == {"grundlag": "klynge", "klynge": KLYNGE_AB, "oprettelsespost": "rygrad:p-2"}
    assert ved[("identitet", "rygrad:p-4")] == {"art": "identitet", "noegle": "rygrad:p-4", "vaerdi": {"grundlag": "kort_samme"}, "person_id": 7}
    assert ved[("identitet", "rygrad:p-5")]["vaerdi"] == {"grundlag": "ny_person"}
    assert ved[("doedsgrundlag", "rygrad:r-1")]["vaerdi"] == {"valg": "afdoed", "grundlag_sha256": DOEDS["sha256"]}
    assert ved[("slaegt", "rygrad:r-9")]["vaerdi"] == {"struktur_noegle": "testslaegt-b"}
    assert ved[("hovedpost", "rygrad:r-2")]["vaerdi"] == {"grund": "ikke_oprettet"}
    assert ved[("aegteskab", "k#a")]["vaerdi"] == {"valg": "familie"}
    assert ved[("aegteskab", "klausul:occ-1")]["vaerdi"] == {"valg": "klausul", "grund": "overset_godkendt", "daekker": 2}
    assert ved[("foraeldre_par", PAR["noegle"])] == PAR
    assert len(d) == 11


def test_doedskort_med_anden_graense_end_profilens_afvises():
    gate, pakke = _pakke()
    assert _kode(lambda: _disp(gate, pakke, doedsgraense=1900)).kode == "MANIFEST_DOEDSGRAENSE_AFVIGER"
    ok = bim.doedsgrundlag("rygrad:r-3", [1800], False, 1900)
    assert _kode(lambda: _disp(gate, pakke, doedsgrundlag=[{"noegle": {"record_key": "rygrad:r-3", "klasse": "person_from_persona"},
                                                           "grundlag": ok}])).kode == "MANIFEST_DOEDSGRAENSE_AFVIGER"
    assert _kode(lambda: bim.doedsgrundlag("p", [1800], True, 1907)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"
    assert _kode(lambda: _disp(gate, pakke, doedsgraense=True)).kode == "MANIFEST_PROFIL_UGYLDIG"


def test_opfyldt_doedsregel_giver_ingen_raekke():
    gate, pakke = _pakke()
    ok = bim.doedsgrundlag("rygrad:r-3", [1800], False, 1906)
    d = _disp(gate, pakke, doedsgrundlag=[{"noegle": {"record_key": "rygrad:r-3", "klasse": "person_from_persona"}, "grundlag": ok}])
    assert not [r for r in d if r["art"] == "doedsgrundlag"]


def test_doedskort_nej_giver_ingen_raekke_og_ukendt_valg_stopper():
    gate, pakke = _pakke()
    pakke["afgoerelser"][2]["valg"] = "nej"
    assert not [r for r in _disp(gate, pakke) if r["art"] == "doedsgrundlag"]
    pakke["afgoerelser"][2]["valg"] = "maaske"
    assert _kode(lambda: _disp(gate, pakke)).kode == "MANIFEST_VALG_UKENDT"


@pytest.mark.parametrize("persona", ["rygrad:p-2", "rygrad:p-3", "rygrad:p-4"])
def test_doedskort_nej_paa_et_bundet_medlem_stopper(persona):
    """Fund 3: et klyngemedlem (også oprettelsesposten) eller en kort_samme-persona med »nej« må ikke bindes til en afdød."""
    gate, pakke = _pakke()
    d = bim.doedsgrundlag(persona, [1950], False, 1906)
    noegle = {"record_key": persona, "klasse": "person_from_persona"}
    pakke["afgoerelser"].append(_afg(noegle, ap.input_sha256("kort", d), "nej"))
    fejl = _kode(lambda: _disp(gate, pakke, doedsgrundlag=[{"noegle": noegle, "grundlag": d}]))
    assert fejl.kode == "MANIFEST_IDENTITET_NEJ" and persona in str(fejl)


def test_doedskort_nej_paa_en_ny_person_stopper_ikke():
    gate, pakke = _pakke()
    d = bim.doedsgrundlag("rygrad:p-1", [1950], False, 1906)
    noegle = {"record_key": "rygrad:p-1", "klasse": "person_from_persona"}
    pakke["afgoerelser"].append(_afg(noegle, ap.input_sha256("kort", d), "nej"))
    assert not [r for r in _disp(gate, pakke, doedsgrundlag=[{"noegle": noegle, "grundlag": d}]) if r["art"] == "doedsgrundlag"]


@pytest.mark.parametrize("raekke", [
    {"art": "identitet", "noegle": "rygrad:p-9", "vaerdi": {"grundlag": "kort_samme"}, "person_id": 7},
    {"art": "doedsgrundlag", "noegle": "rygrad:p-9", "vaerdi": {"valg": "afdoed", "grundlag_sha256": H("9")}},
    {"art": "slaegt", "noegle": "rygrad:p-9", "vaerdi": {"struktur_noegle": "testslaegt-a"}},
])
def test_par_maa_kun_baere_foraeldre_par(raekke):
    """Fund 2: `par` går uden om kortene og må derfor ikke kunne bære andre arter."""
    gate, pakke = _pakke()
    assert _kode(lambda: _disp(gate, pakke, par=[PAR, raekke])).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


def _afg_uden(pakke, i):
    pakke = copy.deepcopy(pakke)
    del pakke["afgoerelser"][i]
    return pakke


def test_aabent_kort_stopper_med_arten():
    gate, pakke = _pakke()
    for i, art in ((0, "identitet"), (2, "doedsgrundlag"), (3, "disposition")):
        e = _kode(lambda: _disp(gate, _afg_uden(pakke, i)))
        assert e.kode == "MANIFEST_KORT_AABENT" and e.args[0].split(": ")[1].startswith(art), art


def test_aabent_identitetskort_har_de_andre_arters_form():
    # MINDRE 4: {art, noegle, grund, input_sha256} som doedsgrundlag og disposition (ikke gatens kort med klynge_id og kandidater).
    gate, pakke = _pakke()
    e = _kode(lambda: _disp(gate, _afg_uden(pakke, 0)))
    assert e.kode == "MANIFEST_KORT_AABENT" and e.art == "identitet"
    assert e.aabne_kort == [{"art": "identitet", "noegle": kg.persona_noegle("rygrad:p-4"), "grund": "identitet: rygrad:p-4",
                             "input_sha256": kg.aabne_kort(gate, _afg_uden(pakke, 0))[0]["input_sha256"]}]


def test_forældet_kort_lukker_ikke():
    gate, pakke = _pakke()
    pakke["afgoerelser"][2]["input_sha256"] = H("9")
    assert _kode(lambda: _disp(gate, pakke)).kode == "MANIFEST_KORT_AABENT"


def test_dublet_stopper():
    gate, pakke = _pakke()
    assert _kode(lambda: _disp(gate, pakke, elementer=[HOVEDPOST, HOVEDPOST])).kode == "MANIFEST_DISPOSITION_DUBLET"
    assert _kode(lambda: _disp(gate, pakke, par=[PAR, PAR])).kode == "MANIFEST_DISPOSITION_DUBLET"
    assert _kode(lambda: bim.byg_import_godkendelse(H("1"), H("2"), [], [PAR, PAR])).kode == "MANIFEST_DISPOSITION_DUBLET"


def test_identitetens_fejlveje():
    gate, pakke = _pakke()
    assert _kode(lambda: _disp(gate, pakke, oprettelsesposter={})).kode == "MANIFEST_OPRETTELSESPOST_MANGLER"
    assert _kode(lambda: _disp(gate, pakke, oprettelsesposter={KLYNGE_AB: "rygrad:p-9"})).kode == "MANIFEST_OPRETTELSESPOST_MANGLER"
    # Flere prod-kandidater: valget bærer intet person-id, så kort_samme er uentydigt og kortet ikke lukket (M5; ellers
    # MANIFEST_KORT_PERSON_UENTYDIG, byggerens egen vagt).
    pakke["afgoerelser"][1]["valg"] = "kort_samme"
    assert _kode(lambda: _disp(gate, pakke)).kode == "MANIFEST_KORT_AABENT"
    # Led B's samme_klynge bygges ikke her (tillægsgodkendelsen).
    gate_b = {**gate, "led": "B", "klynger": [{**_klynge(["rygrad:p-6"], "samme_klynge"), "klynge_id": H("6")}]}
    assert _kode(lambda: _disp(gate_b, kg.gate_til_pakke(gate_b, _basispakke()), oprettelsesposter={})).kode \
        == "MANIFEST_GATE_LED"
    gate_a = {**gate_b, "led": "A"}
    assert _kode(lambda: _disp(gate_a, kg.gate_til_pakke(gate_a, _basispakke()), oprettelsesposter={})).kode \
        == "MANIFEST_IDENTITET_SAMME_KLYNGE"
    # En pakke, der ikke bærer gatens poster, afvises (kandidatgate).
    with pytest.raises(kg.GateFejl):
        _disp(gate, _basispakke())


def test_klyngevalg_paa_kort_kraever_oprettelsespost_i_samme_klynge():
    gate = _gate()
    gate["klynger"][2] = _klynge(["rygrad:p-4", "rygrad:p-6"], "kort", prod=[(7, 0.6)], klynge_id=H("4"))
    pakke = kg.gate_til_pakke(gate, _basispakke())
    pakke["afgoerelser"] = [_kort_valg(gate, "rygrad:p-4", "klynge"), _kort_valg(gate, "rygrad:p-6", "ny_person"),
                            _kort_valg(gate, "rygrad:p-5", "ny_person")]
    # p-6 er oprettelsesposten, men har selv valgt ny_person: serveren ville afvise medlemmet.
    e = _kode(lambda: bim.dispositioner_fra_pakke(pakke, gate=gate, doedsgraense=1906, oprettelsesposter={KLYNGE_AB: "rygrad:p-2", H("4"): "rygrad:p-6"}))
    assert e.kode == "MANIFEST_OPRETTELSESPOST_MANGLER"


# --- godkendelsen ---------------------------------------------------------------------------------------------------------

def test_godkendelse_form_og_sortering():
    gate, pakke = _pakke()
    d = _disp(gate, pakke)
    p = bim.byg_import_godkendelse(H("1"), H("2"), [{"batch_id": B2, "manifest_text": "{}\n"}, {"batch_id": B1, "manifest_text": "[]"}],
                                   list(reversed(d)))
    assert set(p) == {"s3_pakke_sha256", "afgoerelse_sha256", "s3_manifester", "dispositioner"}
    assert [m["batch_id"] for m in p["s3_manifester"]] == [B1, B2]
    assert p["dispositioner"] == d


@pytest.mark.parametrize("raekke", [
    {"art": "ukendt", "noegle": "x", "vaerdi": {}},
    {"art": "hovedpost", "noegle": "12345", "vaerdi": {"grund": "ikke_oprettet"}},
    {"art": "hovedpost", "noegle": "11111111-1111-4111-8111-111111111111", "vaerdi": {"grund": "ikke_oprettet"}},
    {"art": "hovedpost", "noegle": " ", "vaerdi": {"grund": "ikke_oprettet"}},
    {"art": "hovedpost", "noegle": "r", "vaerdi": {"grund": "nn"}},
    {"art": "hovedpost", "noegle": "r", "vaerdi": {"grund": "ikke_oprettet", "person_id": 1}},
    {"art": "hovedpost", "noegle": "r", "vaerdi": {"grund": "ikke_oprettet"}, "person_id": 1},
    {"art": "identitet", "noegle": "r", "vaerdi": {"grundlag": "ny_person"}, "person_id": 1},
    {"art": "identitet", "noegle": "r", "vaerdi": {"grundlag": "kort_samme"}},
    {"art": "identitet", "noegle": "r", "vaerdi": {"grundlag": "kort_samme"}, "person_id": "7"},
    {"art": "identitet", "noegle": "r", "vaerdi": {"grundlag": "kort_samme"}, "person_id": True},
    {"art": "identitet", "noegle": "r", "vaerdi": {"grundlag": "klynge", "klynge": "x", "oprettelsespost": "p"}},
    {"art": "identitet", "noegle": "r", "vaerdi": {"grundlag": "ukendt"}},
    {"art": "aegteskab", "noegle": "k", "vaerdi": {"valg": "disposition", "grund": "nn", "extra": 1}},
    {"art": "aegteskab", "noegle": "klausul:o", "vaerdi": {"valg": "klausul", "grund": "ikke_aegteskab", "daekker": 0}},
    {"art": "slaegt", "noegle": "r", "vaerdi": {"struktur_noegle": "Ikke Slug"}},
    {"art": "slaegt", "noegle": "r", "vaerdi": {"struktur_noegle": "a", "slaegt_id": 1}},
    {"art": "slaegt", "noegle": "r", "vaerdi": {"struktur_noegle": "11111111-1111-4111-8111-111111111111"}},
    {"art": "doedsgrundlag", "noegle": "r", "vaerdi": {"valg": "afdoed", "grundlag_sha256": "x"}},
    {"art": "hovedpost", "noegle": "r"},
])
def test_lukkede_former_afvises(raekke):
    assert _kode(lambda: bim.byg_import_godkendelse(H("1"), H("2"), [], [raekke])).kode == "MANIFEST_DISPOSITION_UGYLDIG"


@pytest.mark.parametrize("args", [
    (H("1"), "kort", [], []), ("kort", H("2"), [], []), (H("1"), H("2"), [{"batch_id": "x", "manifest_text": ""}], []),
    (H("1"), H("2"), [{"batch_id": B1, "manifest_text": 5}], []),
    (H("1"), H("2"), [{"batch_id": B1, "manifest_text": ""}, {"batch_id": B1, "manifest_text": ""}], []),
    (H("1"), H("2"), [{"batch_id": B1}], []), (H("1"), H("2"), {}, []),
])
def test_godkendelse_afviser_ugyldigt_input(args):
    assert _kode(lambda: bim.byg_import_godkendelse(*args)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


def _godkendelse_element(payload=None):
    gate, pakke = _pakke()
    g = payload or bim.byg_import_godkendelse(H("1"), H("2"), [{"batch_id": B1, "manifest_text": "{}"}], _disp(gate, pakke))
    return {"dependency_class": "import_godkendelse", "noegle": {"afgoerelse_sha256": g["afgoerelse_sha256"]}, "grundlag": g}


def test_godkendelse_som_manifestelement():
    e = _godkendelse_element()
    assert bim.PAYLOAD_BYGGERE["import_godkendelse"](e, None, PROFIL) == e["grundlag"]
    e["noegle"]["afgoerelse_sha256"] = H("7")
    assert _kode(lambda: bim.PAYLOAD_BYGGERE["import_godkendelse"](e, None, PROFIL)).kode == "MANIFEST_NOEGLE_UGYLDIG"


# --- byte-stabilitet (serveren hasher p_payload::text; en anden payload i samme kørsel er IMPORT_GODKENDELSE_DRIFT) -----------

def _alt(gate, pakke, vend, valg_p4="kort_samme"):
    """Alle tre payloads og manifestsha'er for en pakke; `vend` vender alle inputlister (pakkens egen bytes og sha står fast)."""
    sha = ap.package_sha256(pakke)
    g, pk = copy.deepcopy(gate), copy.deepcopy(pakke)
    if valg_p4 != "kort_samme":
        pk["afgoerelser"][0]["valg"] = valg_p4
    r = reversed if vend else list
    g["klynger"] = list(r(g["klynger"]))
    pk["afgoerelser"] = list(r(pk["afgoerelser"]))
    d = bim.dispositioner_fra_pakke(
        pk, gate=g, doedsgraense=1906, oprettelsesposter={KLYNGE_AB: "rygrad:p-2"}, doedsgrundlag=[{"noegle": DOEDS_NOEGLE, "grundlag": DOEDS}],
        slaegt=[SLAEGT], elementer=list(r([HOVEDPOST, AEGTESKAB, KLAUSUL])), par=[PAR])
    s3 = list(r([{"batch_id": B1, "manifest_text": "{}"}, {"batch_id": B2, "manifest_text": "[]"}]))
    godk = bim.byg_import_godkendelse(H("1"), sha, s3, list(r(d)))
    ud = {"godkendelse": godk}
    # Accept og identitetsregel gennem manifestbyggeren (koersel er en del af sha'en).
    elementer = {"import_godkendelse": _godkendelse_element(godk), "interpretation_accept": _accept(),
                 "identity_rule": _regel("klynge")}
    for klasse, e in elementer.items():
        profil = {"source_id": 77, "profile_id": f"p-{klasse}", "profile_sha256": H("b"), "klasser": [klasse]}
        pkg = {**_basispakke(), "profiles": [{"profile_id": profil["profile_id"], "profile_sha256": profil["profile_sha256"]}]}
        preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": [e]}
        ud[klasse] = bim.build_manifest(pkg, profil, preview, import_id=IMPORT_ID, koersel=2)
    return ud


def test_pakke_afspilles_to_gange_ens():
    gate, pakke = _pakke()
    a, b = _alt(gate, pakke, vend=False), _alt(gate, pakke, vend=True)
    assert json.dumps(a["godkendelse"], sort_keys=True) == json.dumps(b["godkendelse"], sort_keys=True)
    assert json.dumps(a["godkendelse"]) == json.dumps(b["godkendelse"])   # også nøglerækkefølgen i Pythons dict er ens
    for klasse in ("import_godkendelse", "interpretation_accept", "identity_rule"):
        assert a[klasse]["manifest_content_sha256"] == b[klasse]["manifest_content_sha256"], klasse
        assert json.dumps(a[klasse], sort_keys=True) == json.dumps(b[klasse], sort_keys=True), klasse
    # Modbevis: ét ændret kortvalg ændrer payloadens sha, og dermed godkendelsens manifestsha (serverens DRIFT).
    c = _alt(gate, pakke, vend=False, valg_p4="ny_person")
    assert c["godkendelse"] != a["godkendelse"]
    assert c["import_godkendelse"]["manifest_content_sha256"] != a["import_godkendelse"]["manifest_content_sha256"]


# --- registreringen i manifestbyggeren (Task 20c) -------------------------------------------------------------------------

def test_de_tre_klasser_er_registreret_som_slettes():
    for klasse in ("import_godkendelse", "interpretation_accept", "identity_rule"):
        assert klasse in bim.PAYLOAD_BYGGERE and bim.OPERATIONSKLASSE[klasse] == "slettes"
        assert bim.NOEGLEKONTRAKT[klasse]["kraever_afgoerelse"] is False
        assert bim.element_praefiks(klasse) == klasse.replace("_", "-") + ":"
    # Accepten står mellem family_create og family_marriage (B32, B37h).
    r = bim.KLASSE_RAEKKEFOELGE
    assert r.index("family_create") < r.index("interpretation_accept") < r.index("family_marriage")
    assert r.index("import_godkendelse") < r.index("person_from_persona") < r.index("identity_rule") < r.index("fact_create")


def test_element_id_er_serverens():
    a = _alt(*_pakke(), vend=False)
    (o,) = a["interpretation_accept"]["operations"]
    assert o["element_id"] == "interpretation-accept:" + IK
    (o,) = a["identity_rule"]["operations"]
    assert o["element_id"] == "identity-rule:rygrad:p-2"
    (o,) = a["import_godkendelse"]["operations"]
    assert o["element_id"] == "import-godkendelse:" + a["godkendelse"]["afgoerelse_sha256"]
    assert a["identity_rule"]["expected_counts"]["identity_rule"] == 1 and a["identity_rule"]["koersel"] == 2


def test_accept_og_identity_id_kontrolleres_mod_noeglen():
    e = _accept()
    e["noegle"] = {"interpretation_key": "33333333-3333-4333-8333-333333333333"}
    assert _kode(lambda: bim.byg_interpretation_accept(e, None, PROFIL)).kode == "MANIFEST_NOEGLE_UGYLDIG"


# --- Task 20b-reviewets fund -----------------------------------------------------------------------------------------------

def _l1b_profil(klasser, **o):
    return {"source_id": 77, "profile_id": "testslaegt-a-" + "-".join(klasser) + "-v1", "profile_sha256": H("f"), "klasser": klasser, **o}


def test_taelling_staar_paa_nul_naar_alle_elementer_springes_over():
    # VIGTIG 1: spouse_name -> None (pladsholdernavn) og de to andre klasser giver operationer.
    import test_build_import_manifest as tb
    import test_person_from_persona as t_p
    import test_spouse_manifest as t_s
    elementer = [t_p._element(), t_s._create(), t_s._name(disposition_grund="nn")]
    profil = _l1b_profil(["person_from_persona", "spouse_name", "spouse_create"])
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    m = bim.build_manifest(tb._l1a_pakke(elementer, [profil]), profil, preview, import_id=IMPORT_ID, koersel=1)
    assert m["expected_counts"] == {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0, "person_from_persona": 1,
                                    "spouse_create": 1, "spouse_name": 0}
    assert m["provenance"]["afgoerelser"] == {"skrevet": 2, "sprunget_over": 1}
    # Også når slet intet bygges: identity_rule med kun ny_person.
    profil = _l1b_profil(["identity_rule"])
    e = _regel("ny_person")
    m = bim.build_manifest(tb._l1a_pakke([e], [profil]), profil, {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": [e]},
                           import_id=IMPORT_ID, koersel=1)
    assert m["operations"] == [] and m["expected_counts"]["identity_rule"] == 0


def test_l1a_taelling_er_uaendret_uden_nul_for_klasser_uden_operationer():
    import test_build_import_manifest as tb
    m = tb._l1a_byg("structure_create")
    assert set(m["expected_counts"]) == {"source_evidence", "person_creates", "canonical_delta", "structure_create"}


def _kortafgoerelse(profile_id):
    return {"noegle": {"persona_key": "rygrad:p-1", "klasse": "identity_rule"}, "art": "kort", "valg": "ny_person",
            "input_sha256": H("8"), "profile_id": profile_id, "begrundelse": "opdigtet"}


def test_kortafgoerelser_afspilles_ikke_men_oevrige_forældede_afgoerelser_stopper():
    # VIGTIG 2: en afgørelse på en kortklasse i pakken er ikke »forældet« i manifestbygningen (build_manifest og build_manifests).
    import test_build_import_manifest as tb
    preview = tb._preview()
    pkg = tb._pakke(preview)
    pkg["afgoerelser"].append(_kortafgoerelse(tb.SKRIVER))
    assert tb._byg(pkg, None, preview)["operations"]
    # En forældet L0-afgørelse i samme pakke stopper stadig.
    forældet = copy.deepcopy(pkg)
    forældet["afgoerelser"][0]["input_sha256"] = H("9")
    assert tb._kode(lambda: tb._byg(forældet, None, preview)).kode == "MANIFEST_FORAELDEDE_AFGOERELSER"
    # Samme i kæden: en L1a-profil (structure_create) og et kort i pakken.
    s0 = tb._l1a_elementer("structure_create")
    profil = {**tb._l1a_profil("structure_create"), "expected_counts": {"structure_create": 1}}
    kaede = tb._l1a_pakke(s0, [profil])
    kaede["afgoerelser"].append(_kortafgoerelse(profil["profile_id"]))
    ((_, m),) = bim.build_manifests(kaede, [profil], {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": s0}, import_id=IMPORT_ID)
    assert m["operations"]


def test_build_manifests_giver_kun_koersel_til_slettes_profiler():
    import test_build_import_manifest as tb
    s0, fc = tb._l1a_elementer("structure_create"), tb._l1b_elementer("family_create")
    p0 = {**tb._l1a_profil("structure_create"), "expected_counts": {"structure_create": 1}}
    p1 = {**tb._l1a_profil("family_create"), "expected_counts": {"family_create": 1}}
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": s0 + fc}
    pkg = tb._l1a_pakke(s0 + fc, [p0, p1])
    ud = {p["klasser"][0]: m for p, m in bim.build_manifests(pkg, [p0, p1], preview, import_id=IMPORT_ID, koersel=3)}
    assert "koersel" not in ud["structure_create"] and "operationsklasse" not in ud["structure_create"]
    assert (ud["family_create"]["operationsklasse"], ud["family_create"]["koersel"]) == ("slettes", 3)


def test_uden_kortafgoerelser_fjerner_kun_kortart_paa_kortklasserne():
    kort = {"noegle": {"klasse": "person_from_persona", "record_key": "a"}, "art": "kort", "valg": "afdoed"}
    gennemsyn = {"noegle": {"klasse": "person_from_persona", "record_key": "b"}, "art": "gennemsyn", "valg": "ja"}
    anden = {"noegle": {"klasse": "source_evidence", "record_key": "c"}, "art": "kort", "valg": "ja"}
    ud = bim._uden_kortafgoerelser({"afgoerelser": [kort, gennemsyn, anden]})
    assert ud["afgoerelser"] == [gennemsyn, anden]

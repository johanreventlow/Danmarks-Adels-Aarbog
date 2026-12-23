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
    pid = bim.import_persona_id(77, "rygrad:p-2")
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
TEKST = ["opdigtet postpassage"]   # bogens tekst på hovedpostens dødskort (Codex' slutreview, fund 5: kortets sha binder også den)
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
        _afg(DOEDS_NOEGLE, bim.doedskort_sha(DOEDS, TEKST), "afdoed"),
        _afg(SLAEGT_NOEGLE, ap.input_sha256("kort", SLAEGT_GRUNDLAG), "testslaegt-b")]
    return gate, pakke


def _disp(gate, pakke, **o):
    kw = {"gate": gate, "doedsgraense": 1906, "oprettelsesposter": {KLYNGE_AB: "rygrad:p-2"}, "doedsgrundlag": [{"noegle": DOEDS_NOEGLE, "grundlag": DOEDS, "tekster": TEKST}],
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
                                                           "grundlag": ok, "tekster": []}])).kode == "MANIFEST_DOEDSGRAENSE_AFVIGER"
    assert _kode(lambda: bim.doedsgrundlag("p", [1800], True, 1907)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"
    assert _kode(lambda: _disp(gate, pakke, doedsgraense=True)).kode == "MANIFEST_PROFIL_UGYLDIG"


def test_opfyldt_doedsregel_giver_ingen_raekke():
    gate, pakke = _pakke()
    ok = bim.doedsgrundlag("rygrad:r-3", [1800], False, 1906)
    d = _disp(gate, pakke, doedsgrundlag=[{"noegle": {"record_key": "rygrad:r-3", "klasse": "person_from_persona"}, "grundlag": ok, "tekster": []}])
    assert not [r for r in d if r["art"] == "doedsgrundlag"]


@pytest.mark.parametrize("sha", ["0" * 64, None])   # et ældre svar (forældet sha) og et svar på det aktuelle grundlag
def test_nej_paa_doedskortet_vinder_over_en_opfyldt_doedsregel(sha):
    """Et menneskes »ikke død« må ikke stille blive erstattet af reglen, når grundlaget siden har ændret sig: S5/S6 ville oprette en afdød."""
    gate, pakke = _pakke()
    ok = bim.doedsgrundlag("rygrad:r-3", [1800], False, 1906)
    noegle = {"record_key": "rygrad:r-3", "klasse": "person_from_persona"}
    pakke["afgoerelser"].append(_afg(noegle, sha or bim.doedskort_sha(ok, TEKST), "nej"))
    post = [{"noegle": noegle, "grundlag": ok, "tekster": []}]
    fejl = _kode(lambda: _disp(gate, pakke, doedsgrundlag=post))
    assert fejl.kode == "MANIFEST_DOEDSREGEL_MODSIGER_SVAR" and "rygrad:r-3" in str(fejl)
    pakke["afgoerelser"][-1]["valg"] = "afdoed"   # et ældre »afdød« siger det samme som reglen
    assert not [r for r in _disp(gate, pakke, doedsgrundlag=post) if r["art"] == "doedsgrundlag"]


def test_nej_vinder_over_doedsreglen_ogsaa_i_tillaegget():
    a = _aeg("w-1", 1)
    gate = _gate_b(_klynge(["w-1"], "ny_person"))
    assert a["doedsgrundlag"]["regel_opfyldt"]
    fejl = _kode(lambda: _till(gate, [a], _doedskort(a, "nej")))
    assert fejl.kode == "MANIFEST_DOEDSREGEL_MODSIGER_SVAR" and "w-1" in str(fejl)


def test_doedskort_nej_giver_ingen_raekke_og_ukendt_valg_stopper():
    gate, pakke = _pakke()
    pakke["afgoerelser"][2]["valg"] = "nej"
    assert not [r for r in _disp(gate, pakke) if r["art"] == "doedsgrundlag"]
    pakke["afgoerelser"][2]["valg"] = "maaske"
    assert _kode(lambda: _disp(gate, pakke)).kode == "MANIFEST_VALG_UKENDT"


@pytest.mark.parametrize("persona", ["rygrad:p-4"])   # p-2 og p-3 er i en klynge, gaten har dannet: de får et kort (testene nedenfor)
def test_doedskort_nej_paa_et_bundet_medlem_stopper(persona):
    """Fund 3: en persona, redaktøren selv har valgt en binding for (kort_samme), må ikke bindes til en afdød, når dødskortet er »nej«."""
    gate, pakke = _pakke()
    d = bim.doedsgrundlag(persona, [1950], False, 1906)
    noegle = {"record_key": persona, "klasse": "person_from_persona"}
    pakke["afgoerelser"].append(_afg(noegle, bim.doedskort_sha(d, TEKST), "nej"))
    fejl = _kode(lambda: _disp(gate, pakke, doedsgrundlag=[{"noegle": noegle, "grundlag": d, "tekster": TEKST}]))
    assert fejl.kode == "MANIFEST_IDENTITET_NEJ" and persona in str(fejl)


def _nej_alene(form):
    """En hovedpost, der bliver sin egen person, med »nej« på dødskortet: gatens egen singleton, redaktørens »ny_person« på et kort og det sidste
    medlem af en klynge, hvis andet medlem er taget ud."""
    gate, pakke = _pakke()
    persona = {"singleton": "rygrad:p-1", "kort": "rygrad:p-5", "rest": "rygrad:p-2"}[form]
    doed, nej = _nej("rygrad:r-ud", persona)
    mere = []
    if form == "rest":
        pakke["afgoerelser"].append(_kort_valg(gate, "rygrad:p-3", "opret_ikke"))
        mere = [_nej("rygrad:r-3", "rygrad:p-3")[0]]
    pakke["afgoerelser"].append(nej)
    return gate, pakke, persona, [doed, *mere]


@pytest.mark.parametrize("form", ["singleton", "kort", "rest"])
def test_nej_paa_en_post_der_er_sin_egen_person_skal_afgoeres_foer_frysning(form):
    """Uafhængigt review af e83fb713, fund 1: rækken ny_person uden dødsrække og hovedpostdisposition giver et hul, som først ses ved dækningen
    efter S5-S7. Kortet åbnes i stedet nu, med det ene valg, der lukker hullet uden at gøre personen død."""
    gate, pakke, persona, doed = _nej_alene(form)
    e = _kode(lambda: _disp(gate, pakke, doedsgrundlag=doed))
    assert (e.kode, e.art) == ("MANIFEST_KORT_AABENT", "identitet")
    k = next(k for k in gate["klynger"] if persona in k["medlemmer"])
    assert e.aabne_kort == [{"art": "identitet", "noegle": kg.persona_noegle(persona), "grund": f"identitet: {persona}: dødskortet er »nej«",
                             "input_sha256": kg.persona_input_sha256(gate, k), "valg": ["opret_ikke"]}]
    pakke["afgoerelser"] = [a for a in pakke["afgoerelser"] if a["noegle"] != e.aabne_kort[0]["noegle"]]
    pakke["afgoerelser"].append(_afg(e.aabne_kort[0]["noegle"], e.aabne_kort[0]["input_sha256"], "opret_ikke"))
    d = _disp(gate, pakke, doedsgrundlag=doed)
    assert persona not in _ident(d) and not [r for r in d if r["art"] == "doedsgrundlag"]
    assert {"art": "hovedpost", "noegle": "rygrad:r-ud", "vaerdi": {"grund": "ikke_oprettet"}} in d


def _besvar(pakke, kort, valg):
    """Redaktørens nye svar på et kort: det gamle svar på samme nøgle erstattes."""
    assert valg in kort["valg"]
    pakke["afgoerelser"] = [a for a in pakke["afgoerelser"] if a["noegle"] != kort["noegle"]]
    pakke["afgoerelser"].append(_afg(kort["noegle"], kort["input_sha256"], valg))


@pytest.mark.parametrize("form", ["singleton", "kort", "rest"])
@pytest.mark.parametrize("grund", ["ikke_oprettet", "prod_person"])
def test_nej_paa_en_post_med_redaktoerens_egen_disposition_skal_stadig_tages_ud(grund, form):
    """Review af 80200407, fund F (og B): dispositionen lukker kun hullet i dækningen, og rækken ny_person ville blive stående mellem
    hovedgodkendelsen og S5. Før krævede den intet kort. Svaret på kortet er det samme som uden disposition, og redaktørens grund bliver stående."""
    gate, pakke, persona, doed = _nej_alene(form)
    egen = _disp_element(art="hovedpost", noegle="rygrad:r-ud", valg=None, grund=grund)
    e = _kode(lambda: _disp(gate, pakke, doedsgrundlag=doed, elementer=[egen]))
    kort, = e.aabne_kort
    assert (e.kode, e.art, kort["noegle"], kort["valg"]) == ("MANIFEST_KORT_AABENT", "identitet", kg.persona_noegle(persona), ["opret_ikke"])
    _besvar(pakke, kort, "opret_ikke")
    d = _disp(gate, pakke, doedsgrundlag=doed, elementer=[egen])
    assert persona not in _ident(d) and not [r for r in d if r["art"] == "doedsgrundlag"]
    assert [r["vaerdi"] for r in d if r["art"] == "hovedpost" and r["noegle"] == "rygrad:r-ud"] == [{"grund": grund}]


def _prod_post(persona, valg=None, aar=1800):
    """En post, redaktøren har disponeret `prod_person`: personen findes i databasen i forvejen."""
    gate, pakke = _pakke()
    if valg is not None:
        pakke["afgoerelser"] = [a for a in pakke["afgoerelser"] if a["noegle"] != kg.persona_noegle(persona)]
        pakke["afgoerelser"].append(_kort_valg(gate, persona, valg))
    noegle = {"record_key": "rygrad:r-prod", "klasse": "person_from_persona"}
    post = [{"noegle": noegle, "grundlag": bim.doedsgrundlag(persona, [aar], False, 1906), "tekster": TEKST if aar > 1906 else []}]
    return gate, pakke, post, _disp_element(art="hovedpost", noegle="rygrad:r-prod", valg=None, grund="prod_person")


@pytest.mark.parametrize("persona, valg, gyldige", [
    ("rygrad:p-1", None, ["opret_ikke"]),                                        # gatens egen singleton: der er ingen kandidat at binde til
    ("rygrad:p-2", None, ["opret_ikke"]),                                        # klyngens oprettelsespost
    ("rygrad:p-3", None, ["opret_ikke"]),                                        # et almindeligt klyngemedlem ville blive bundet til den nye person
    ("rygrad:p-4", "ny_person", ["kort_samme", "opret_ikke"]),
    ("rygrad:p-5", "ny_person", ["kort_samme:8", "kort_samme:9", "opret_ikke"]),
])
def test_prod_person_kraever_en_identitet_der_passer(persona, valg, gyldige):
    """Review af 80200407, fund A: S5 læser identiteten og ikke dispositionen, så »prod_person« med ny_person eller klynge gav en dublet af personen, og
    dækningen var grøn. Fund B: hvert af kortets svar fører videre, uden to rækker for hovedposten."""
    for svar in gyldige:
        gate, pakke, post, egen = _prod_post(persona, valg)
        e = _kode(lambda: _disp(gate, pakke, doedsgrundlag=post, elementer=[egen]))
        kort, = e.aabne_kort
        assert (e.kode, e.art, kort["noegle"], kort["valg"]) == ("MANIFEST_KORT_AABENT", "identitet", kg.persona_noegle(persona), gyldige)
        assert "prod_person" in kort["grund"]
        _besvar(pakke, kort, svar)
        d = _disp(gate, pakke, doedsgrundlag=post, elementer=[egen], oprettelsesposter={KLYNGE_AB: "rygrad:p-2"})
        assert _ident(d).get(persona, {"grundlag": None})["grundlag"] == (None if svar == "opret_ikke" else "kort_samme")
        assert [r["vaerdi"] for r in d if r["art"] == "hovedpost"] == [{"grund": "prod_person"}]


def test_prod_person_med_nej_paa_doedskortet_kan_kun_tages_ud():
    """»nej« betyder, at personen ikke må bindes; kortet må derfor ikke tilbyde kort_samme."""
    gate, pakke, post, egen = _prod_post("rygrad:p-4", "ny_person", aar=1950)
    pakke["afgoerelser"].append(_afg(post[0]["noegle"], bim.doedskort_sha(post[0]["grundlag"], TEKST), "nej"))
    kort, = _kode(lambda: _disp(gate, pakke, doedsgrundlag=post, elementer=[egen])).aabne_kort
    assert kort["valg"] == ["opret_ikke"]


@pytest.mark.parametrize("grund", ["ikke_oprettet", "prod_person"])
def test_modsigelsen_meldes_foer_en_klynge_uden_oprettelsespost(grund):
    """Er posten i en klynge uden gyldig oprettelsespost, er kortet vejen ud: at tage den ud af klyngen løser begge dele."""
    gate, pakke, post, _ = _prod_post("rygrad:p-3")
    egen = _disp_element(art="hovedpost", noegle="rygrad:r-prod", valg=None, grund=grund)
    kort, = _kode(lambda: _disp(gate, pakke, doedsgrundlag=post, elementer=[egen], oprettelsesposter={})).aabne_kort
    assert kort["noegle"] == kg.persona_noegle("rygrad:p-3") and kort["valg"] == ["opret_ikke"]


@pytest.mark.parametrize("persona, bindes", [("rygrad:p-4", True), ("rygrad:p-3", True), ("rygrad:p-2", False), ("rygrad:p-1", False)])
def test_slaegtskortet_stilles_kun_for_poster_der_oprettes_selv(persona, bindes):
    """Review af 80200407, fund E: kun S5 og medlemskabet læser slægtsrækken, og kun for den post, personen oprettes af. For et kort_samme og et
    almindeligt klyngemedlem stilles kortet ikke, og et svar, der allerede er givet, vises som ubrugt i stedet for at blive skrevet."""
    gate, pakke = _pakke()
    doed = [{"noegle": {"record_key": "rygrad:r-9", "klasse": "person_from_persona"}, "grundlag": bim.doedsgrundlag(persona, [1800], False, 1906), "tekster": []}]
    d = _disp(gate, pakke, doedsgrundlag=doed)
    ubrugte = bim.ubrugte_svar(pakke, d, gate=gate, doedsgrundlag=doed, slaegt=[SLAEGT])
    assert bool([r for r in d if r["art"] == "slaegt"]) is not bindes
    assert [(u["art"], u["noegle"]) for u in ubrugte] == ([("slaegt", SLAEGT_NOEGLE)] if bindes else [])
    pakke["afgoerelser"] = [a for a in pakke["afgoerelser"] if a["noegle"] != SLAEGT_NOEGLE]
    if bindes:
        assert _disp(gate, pakke, doedsgrundlag=doed) == d
    else:
        assert _kode(lambda: _disp(gate, pakke, doedsgrundlag=doed)).art == "disposition"


def test_svar_om_en_udtaget_post_vises_som_ubrugte():
    gate, pakke = _pakke()
    d9 = bim.doedsgrundlag("rygrad:p-1", [1950], False, 1906)
    doed = [{"noegle": {"record_key": "rygrad:r-9", "klasse": "person_from_persona"}, "grundlag": d9, "tekster": TEKST}]
    pakke["afgoerelser"] += [_afg(doed[0]["noegle"], bim.doedskort_sha(d9, TEKST), "afdoed"), _kort_valg(gate, "rygrad:p-1", "opret_ikke")]
    d = _disp(gate, pakke, doedsgrundlag=doed)
    ubrugte = bim.ubrugte_svar(pakke, d, gate=gate, doedsgrundlag=doed, slaegt=[SLAEGT])
    assert [(u["art"], u["noegle"]["record_key"]) for u in ubrugte] == [("doedsgrundlag", "rygrad:r-9"), ("slaegt", "rygrad:r-9")]
    assert all("taget ud" in u["grund"] for u in ubrugte)
    pakke["afgoerelser"][-2]["valg"] = "nej"   # siger det samme som opret_ikke
    assert [u["art"] for u in bim.ubrugte_svar(pakke, d, gate=gate, doedsgrundlag=doed, slaegt=[SLAEGT])] == ["slaegt"]


@pytest.mark.parametrize("persona", ["rygrad:p-1", "rygrad:p-2"])   # sin egen person og medlem af en klynge
def test_ikke_oprettet_paa_en_post_der_opfylder_doedsreglen_opretter_den_ikke(persona):
    """S5 læser identitetsrækken og ikke hovedpostdispositionen: uden kortet blev posten oprettet trods redaktørens »ikke_oprettet«."""
    gate, pakke = _pakke()
    noegle = {"record_key": "rygrad:r-ud", "klasse": "person_from_persona"}
    post = [{"noegle": noegle, "grundlag": bim.doedsgrundlag(persona, [1800], False, 1906), "tekster": []}]
    egen = _disp_element(art="hovedpost", noegle="rygrad:r-ud", valg=None, grund="ikke_oprettet")
    e = _kode(lambda: _disp(gate, pakke, doedsgrundlag=post, elementer=[egen]))
    kort, = e.aabne_kort
    assert (e.kode, e.art, kort["valg"]) == ("MANIFEST_KORT_AABENT", "identitet", ["opret_ikke"])
    assert kort["noegle"] == kg.persona_noegle(persona)
    pakke["afgoerelser"] = [a for a in pakke["afgoerelser"] if a["noegle"] != kort["noegle"]]
    pakke["afgoerelser"].append(_afg(kort["noegle"], kort["input_sha256"], "opret_ikke"))
    d = _disp(gate, pakke, doedsgrundlag=post, elementer=[egen])
    assert persona not in _ident(d) and [r["vaerdi"] for r in d if r["art"] == "hovedpost"] == [{"grund": "ikke_oprettet"}]


def test_alle_nej_kort_vises_paa_en_gang():
    """Et »nej« i en gate-dannet klynge og et på en singleton står i den samme liste, også når klyngen mangler en gyldig oprettelsespost."""
    gate, pakke = _pakke()
    a, nej_a = _nej("rygrad:r-ud", "rygrad:p-1")
    b, nej_b = _nej("rygrad:r-3", "rygrad:p-3")
    pakke["afgoerelser"] += [nej_a, nej_b]
    for op in ({}, {KLYNGE_AB: "rygrad:p-2"}):
        e = _kode(lambda: _disp(gate, pakke, doedsgrundlag=[a, b], oprettelsesposter=op))
        assert [k["noegle"]["persona_key"] for k in e.aabne_kort] == ["rygrad:p-1", "rygrad:p-3"]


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
                             "input_sha256": kg.aabne_kort(gate, _afg_uden(pakke, 0))[0]["input_sha256"],
                             "valg": ["ny_person", "kort_samme", "opret_ikke"]}]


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
        pk, gate=g, doedsgraense=1906, oprettelsesposter={KLYNGE_AB: "rygrad:p-2"}, doedsgrundlag=[{"noegle": DOEDS_NOEGLE, "grundlag": DOEDS, "tekster": TEKST}],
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


# --- en post tages ud af en klynge, gaten har dannet (opret_ikke) ----------------------------------------------------------

def _nej(record_key, persona, aar=(1950,)):
    """(dødsgrundlag-input, afgørelsen »nej«) for en hovedpost."""
    d = bim.doedsgrundlag(persona, list(aar), False, 1906)
    noegle = {"record_key": record_key, "klasse": "person_from_persona"}
    return {"noegle": noegle, "grundlag": d, "tekster": TEKST}, _afg(noegle, bim.doedskort_sha(d, TEKST), "nej")


def test_hovedpostens_doedskort_binder_bogens_tekst_og_navner_den_ikke():
    """Codex' slutreview, fund 5: som ægtefællens kort."""
    gate, pakke = _pakke()
    post = lambda *t, aar=(1950, 2001): {"noegle": DOEDS_NOEGLE, "grundlag": bim.doedsgrundlag("rygrad:r-1", list(aar), False, 1906), "tekster": list(t)}  # noqa: E731
    assert [r["vaerdi"] for r in _disp(gate, pakke, doedsgrundlag=[post(*TEKST)]) if r["art"] == "doedsgrundlag"] == [
        {"valg": "afdoed", "grundlag_sha256": DOEDS["sha256"]}]                    # rækken bærer serverens sha, ikke kortets
    for ny in (post("hemmelig passage"), post(*TEKST, "hemmelig fortsættelse"), post(*TEKST, aar=(1950,))):
        e = _kode(lambda: _disp(gate, pakke, doedsgrundlag=[ny]))                  # ændret tekst eller grundlag: svaret er forældet
        assert (e.kode, e.art) == ("MANIFEST_KORT_AABENT", "doedsgrundlag") and "hemmelig" not in str(e) + repr(e.aabne_kort)
        assert e.aabne_kort[0]["valg"] == ["afdoed", "nej"]
    for uden in ([], [""], [" \n"], ["tekst", ""]):
        e = _kode(lambda: _disp(gate, pakke, doedsgrundlag=[post(*uden)]))
        assert e.kode == "MANIFEST_KLAUSULTEKST_MANGLER" and "rygrad:r-1" in str(e)
    assert _disp(gate, pakke, doedsgrundlag=[post(aar=(1700,))])                   # dødsreglen er opfyldt: intet kort, ingen tekst


def _ident(d):
    return {r["noegle"]: r["vaerdi"] for r in d if r["art"] == "identitet"}


@pytest.mark.parametrize("persona,anden", [("rygrad:p-2", "rygrad:p-3"), ("rygrad:p-3", "rygrad:p-2")])
def test_nej_i_en_klynge_gaten_har_dannet_giver_et_kort_med_opret_ikke(persona, anden):
    gate, pakke = _pakke()
    doed, nej = _nej("rygrad:r-ud", persona)
    pakke["afgoerelser"].append(nej)
    e = _kode(lambda: _disp(gate, pakke, doedsgrundlag=[doed]))
    assert e.kode == "MANIFEST_KORT_AABENT" and e.art == "identitet"
    k = next(k for k in gate["klynger"] if persona in k["medlemmer"])
    assert e.aabne_kort == [{"art": "identitet", "noegle": kg.persona_noegle(persona), "grund": f"identitet: {persona}: dødskortet er »nej«",
                             "input_sha256": kg.persona_input_sha256(gate, k), "valg": ["opret_ikke"]}]
    # Kortet lukkes af valget: posten er ude, hullet er disponeret, og den anden går videre alene (også når oprettelsesposten er taget ud).
    pakke["afgoerelser"].append(_afg(e.aabne_kort[0]["noegle"], e.aabne_kort[0]["input_sha256"], "opret_ikke"))
    d = _disp(gate, pakke, doedsgrundlag=[doed], oprettelsesposter={})
    assert _ident(d)[anden] == {"grundlag": "ny_person"} and persona not in _ident(d)
    assert {"art": "hovedpost", "noegle": "rygrad:r-ud", "vaerdi": {"grund": "ikke_oprettet"}} in d
    assert not [r for r in d if r["art"] == "doedsgrundlag"]


def test_opret_ikke_lader_resten_af_en_stoerre_klynge_gaa_videre_uden_doeds_og_slaegtskort():
    gate, pakke = _pakke()
    gate["klynger"][1] = _klynge(["rygrad:p-2", "rygrad:p-3", "rygrad:p-6"], "ny_person", klynge_id=KLYNGE_AB)
    pakke = {**kg.gate_til_pakke(gate, pakke), "afgoerelser": [*pakke["afgoerelser"], _kort_valg(gate, "rygrad:p-6", "opret_ikke")]}
    doed, _ = _nej("rygrad:r-6", "rygrad:p-6")   # intet svar på dødskortet: den udtagne post skal ikke have et
    slaegt = {"record_key": "rygrad:r-6", "struktur_noegler": ["testslaegt-a"]}
    egen = _disp_element(art="hovedpost", noegle="rygrad:r-6", valg=None, grund="ikke_oprettet")
    d = _disp(gate, pakke, doedsgrundlag=[doed], slaegt=[slaegt], elementer=[egen])
    ens = {"grundlag": "klynge", "klynge": KLYNGE_AB, "oprettelsespost": "rygrad:p-2"}
    assert _ident(d)["rygrad:p-2"] == ens == _ident(d)["rygrad:p-3"] and "rygrad:p-6" not in _ident(d)
    assert [r for r in d if r["art"] == "hovedpost"] == [{"art": "hovedpost", "noegle": "rygrad:r-6", "vaerdi": {"grund": "ikke_oprettet"}}]
    # oprettelsesposten kan ikke være en post, der er taget ud; og redaktørens egen grund for den udtagne post bliver stående (review af 80200407,
    # fund B: før gav `prod_person` og `opret_ikke` MANIFEST_DISPOSITION_DUBLET, så der intet gyldigt svar var)
    assert _kode(lambda: _disp(gate, pakke, doedsgrundlag=[doed], oprettelsesposter={KLYNGE_AB: "rygrad:p-6"})).kode == "MANIFEST_OPRETTELSESPOST_MANGLER"
    prod = _disp_element(art="hovedpost", noegle="rygrad:r-6", valg=None, grund="prod_person")
    assert [r["vaerdi"] for r in _disp(gate, pakke, doedsgrundlag=[doed], elementer=[prod]) if r["art"] == "hovedpost"] == [{"grund": "prod_person"}]
    # uden hovedpost i udvælgerens dødsgrundlag kan hullet ikke lukkes: aldrig tavst
    assert _kode(lambda: _disp(gate, pakke, doedsgrundlag=[])).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


# --- tillægget (led B) ----------------------------------------------------------------------------------------------------

VIELSE = lambda i: f"{i:08d}-1111-4111-8111-111111111111#" + H("7")  # noqa: E731
HOVEDPOSTER = {"rygrad:p-1": {"grundlag": "ny_person"},
               "rygrad:p-2": {"grundlag": "klynge", "klynge": KLYNGE_AB, "oprettelsespost": "rygrad:p-2"},
               "rygrad:p-3": {"grundlag": "klynge", "klynge": KLYNGE_AB, "oprettelsespost": "rygrad:p-2"}}


def _aeg(persona, nr, aar=(1700,), klausul="opdigtet klausul", egen=True, navn="Opdigtet Navn", hovedperson=None):
    return {"persona_key": persona, "navn": navn, "hovedperson_egen": egen, "antal_vielser": 1,
            "vielser": [{"noegle": VIELSE(nr), "hovedperson": hovedperson or f"rygrad:h-{nr}", "klausul": klausul}],
            "doedsgrundlag": bim.doedsgrundlag(persona, list(aar), False, 1906)}


def _egne(k, *grupper):
    return {**k, "egne_kandidater": [{"person_id": 100 + i, "persona_keys": list(g), "score": 0.9} for i, g in enumerate(grupper)]}


def _gate_b(*klynger):
    return {"gate_version": "import-gate-2", "led": "B", "cfg": {"kandidat": 0.5, "sikker": 0.7}, "registrering": [], "klynger": list(klynger)}


def _till(gate, aegtefaeller, *afg, **o):
    pakke = kg.gate_til_pakke(gate, _basispakke())
    pakke["afgoerelser"] = list(afg)
    return bim.tillaeg_dispositioner(pakke, **{"gate": gate, "doedsgraense": 1906, "aegtefaeller": aegtefaeller, "hovedposter": HOVEDPOSTER, **o})


def _ja(nr):
    return {"art": "aegteskab", "noegle": VIELSE(nr), "vaerdi": {"valg": "familie"}}


def _ikke(nr):
    return {"art": "aegteskab", "noegle": VIELSE(nr), "vaerdi": {"valg": "disposition", "grund": "ikke_oprettet"}}


def _doedskort(a, valg):
    return _afg({"persona_key": a["persona_key"], "klasse": "person_from_persona"},
                bim.doedskort_sha(a["doedsgrundlag"], [v["klausul"] for v in a["vielser"]]), valg)


def test_tillaeggets_raekker_for_hvert_udfald():
    gate = _gate_b(_klynge(["a#1"], "ny_person", klynge_id=H("1")), _klynge(["b#1"], "kort", prod=[(-7, 0.6), (9, 0.6)], klynge_id=H("2")),
                   _egne(_klynge(["c#1"], "samme_klynge", klynge_id=H("3")), ["rygrad:p-1"]),
                   _egne(_klynge(["d#1"], "samme_klynge", klynge_id=H("4")), ["rygrad:p-3", "rygrad:p-2"]),
                   _egne(_klynge(["e#1"], "kort", klynge_id=H("5")), ["rygrad:p-1"], ["rygrad:p-2"]),
                   _egne(_klynge(["f#1"], "samme_klynge", klynge_id=H("6")), ["rygrad:p-1"]))
    aeg = [_aeg(f"{c}#1", i) for i, c in enumerate("abcdef", 1)]
    d = _till(gate, aeg, _kort_valg(gate, "b#1", "kort_samme:-7"), _kort_valg(gate, "e#1", "klynge:rygrad:p-2"), _kort_valg(gate, "f#1", "opret_ikke"))
    ident = [r for r in d if r["art"] == "identitet"]
    klynge = lambda sha, op: {"grundlag": "klynge", "klynge": sha, "oprettelsespost": op}  # noqa: E731
    assert ident == [{"art": "identitet", "noegle": "a#1", "vaerdi": {"grundlag": "ny_person"}},
                     {"art": "identitet", "noegle": "b#1", "vaerdi": {"grundlag": "kort_samme"}, "person_id": -7},
                     {"art": "identitet", "noegle": "c#1", "vaerdi": klynge(H("3"), "rygrad:p-1")},         # ny_person-post: led B-klyngens sha
                     {"art": "identitet", "noegle": "d#1", "vaerdi": klynge(KLYNGE_AB, "rygrad:p-2")},      # klyngepost: basens sha og dens oprettelsespost
                     {"art": "identitet", "noegle": "e#1", "vaerdi": klynge(KLYNGE_AB, "rygrad:p-2")}]
    assert [r for r in d if r["art"] == "aegteskab"] == [_ja(i) for i in range(1, 6)] + [_ikke(6)]
    assert d == sorted(d, key=lambda r: (r["art"], r["noegle"])) and len(d) == 11
    p = bim.byg_import_godkendelse_tillaeg(H("1"), H("2"), H("3"), d)
    assert set(p) == {"tillaeg_til", "s3_pakke_sha256", "afgoerelse_sha256", "dispositioner"} and p["dispositioner"] == d


def test_tillaeggets_doedskort_viser_at_teksten_er_bundet_og_navner_den_ikke():
    gate = _gate_b(_klynge(["a#1"], "ny_person"))
    a = _aeg("a#1", 1, aar=(), klausul="hemmelig klausul")
    e = _kode(lambda: _till(gate, [a]))
    assert e.kode == "MANIFEST_KORT_AABENT" and e.art == "doedsgrundlag" and "hemmelig" not in str(e) + repr(e.aabne_kort)
    assert e.aabne_kort[0]["valg"] == ["afdoed", "nej"]
    svar = _doedskort(a, "afdoed")
    assert svar["input_sha256"] == e.aabne_kort[0]["input_sha256"]
    d = _till(gate, [a], svar)
    assert {"art": "doedsgrundlag", "noegle": "a#1", "vaerdi": {"valg": "afdoed", "grundlag_sha256": a["doedsgrundlag"]["sha256"]}} in d
    # ændret tekst eller ændret grundlag: svaret er forældet
    for ny in (_aeg("a#1", 1, aar=(), klausul="en anden klausul"), _aeg("a#1", 1, aar=(1950,), klausul="hemmelig klausul")):
        assert _kode(lambda: _till(gate, [ny], svar)).kode == "MANIFEST_KORT_AABENT"


@pytest.mark.parametrize("tekst", [None, "", " \n\t"])
def test_uden_bogens_tekst_stilles_doedskortet_ikke(tekst):
    gate = _gate_b(_klynge(["a#1"], "ny_person"))
    a = _aeg("a#1", 1, aar=(), klausul=tekst)
    assert _kode(lambda: _till(gate, [a])).kode == "MANIFEST_KLAUSULTEKST_MANGLER"
    assert _till(gate, [_aeg("a#1", 1, klausul=tekst)])   # dødsreglen er opfyldt: intet kort, teksten bruges ikke


def test_nej_giver_disposition_og_ingen_identitet():
    gate = _gate_b(_klynge(["a#1"], "ny_person"), _klynge(["b#1"], "kort", prod=[(7, 0.6)], klynge_id=H("2")))
    a, b = _aeg("a#1", 1, aar=()), _aeg("b#1", 2, aar=())
    assert _till(gate, [a, b], _kort_valg(gate, "b#1", "kort_samme"), _doedskort(a, "nej"), _doedskort(b, "nej")) == [_ikke(1), _ikke(2)]


def test_nej_i_led_b_klynge_kraever_opret_ikke():
    gate = _gate_b(_egne(_klynge(["a#1"], "samme_klynge"), ["rygrad:p-1"]))
    a = _aeg("a#1", 1, aar=())
    e = _kode(lambda: _till(gate, [a], _doedskort(a, "nej")))
    assert (e.kode, e.art, e.aabne_kort[0]["valg"]) == ("MANIFEST_KORT_AABENT", "identitet", ["opret_ikke"])
    assert _till(gate, [a], _doedskort(a, "nej"), _kort_valg(gate, "a#1", "opret_ikke")) == [_ikke(1)]


@pytest.mark.parametrize("over", [{"egen": False}, {"navn": "Grevinde Opdigtet"}])
def test_en_aegtefaelle_s6_ikke_kan_oprette_bliver_et_kort_foer_raekken_skrives(over):
    gate = _gate_b(_klynge(["a#1"], "ny_person"), _klynge(["b#1"], "kort", prod=[(7, 0.6)], klynge_id=H("2")))
    aeg = [_aeg("a#1", 1, **over), _aeg("b#1", 2, **over)]
    e = _kode(lambda: _till(gate, aeg, _kort_valg(gate, "b#1", "ny_person")))
    assert [(k["noegle"]["persona_key"], k["valg"]) for k in e.aabne_kort] == [("a#1", ["opret_ikke"]), ("b#1", ["kort_samme", "opret_ikke"])]


def test_tillaeggets_population_og_oprettelsespost():
    gate = _gate_b(_egne(_klynge(["a#1"], "samme_klynge"), ["rygrad:p-9"]))
    assert _kode(lambda: _till(gate, [])).kode == "MANIFEST_TILLAEG_POPULATION_AFVIGER"
    assert _kode(lambda: _till(gate, [_aeg("a#1", 1), _aeg("b#1", 2)])).kode == "MANIFEST_TILLAEG_POPULATION_AFVIGER"
    assert _kode(lambda: _till(gate, [_aeg("a#1", 1)])).kode == "MANIFEST_OPRETTELSESPOST_MANGLER"
    assert _till(_gate_b(), []) == []


def test_et_ja_kraever_alle_hendes_vielser():
    """Serveren binder kun en ægtefælle, når hver af hendes gældende vielser har rækken `familie`; et hul stopper, før tillægget skrives."""
    gate = _gate_b(_klynge(["a#1"], "ny_person"))
    a = _aeg("a#1", 1)
    a["vielser"].append({**a["vielser"][0], "noegle": VIELSE(2), "hovedperson": "rygrad:h-2"})
    assert _till(gate, [{**a, "antal_vielser": 2}]) == [_ja(1), _ja(2), {"art": "identitet", "noegle": "a#1", "vaerdi": {"grundlag": "ny_person"}}]
    e = _kode(lambda: _till(gate, [{**a, "antal_vielser": 3}]))
    assert e.kode == "MANIFEST_TILLAEG_VIELSE_MANGLER" and "Opdigtet" not in str(e)


@pytest.mark.parametrize("svar", ["ja", "nej", "opret_ikke"])
def test_alle_hendes_vielser_skal_kunne_afgoeres_uanset_svaret(svar):
    """Codex' slutreview, fund 7: en vielse, tillægget ikke kan nå (unresolved), bliver ellers et dækningshul, som et anvendt tillæg ikke kan
    lukke. Tidligere ventede testen de to rækker, den kunne afgøre, for `opret_ikke`; det var netop fejlen."""
    gate = _gate_b(_klynge(["a#1"], "ny_person"))
    a = _aeg("a#1", 1, aar=())
    a["vielser"].append({**a["vielser"][0], "noegle": VIELSE(2), "hovedperson": "rygrad:h-2"})
    afg = {"ja": _doedskort(a, "afdoed"), "nej": _doedskort(a, "nej"), "opret_ikke": _kort_valg(gate, "a#1", "opret_ikke")}[svar]
    assert len(_till(gate, [{**a, "antal_vielser": 2}], afg)) == (4 if svar == "ja" else 2)
    e = _kode(lambda: _till(gate, [{**a, "antal_vielser": 3}], afg))
    assert e.kode == "MANIFEST_TILLAEG_VIELSE_MANGLER" and "opret_ikke" not in str(e)
    assert _kode(lambda: _till(gate, [{**a, "antal_vielser": 3}])).kode == "MANIFEST_TILLAEG_VIELSE_MANGLER"   # før noget kort stilles


def test_samme_par_i_to_vielser_kraever_at_den_ene_tages_ud():
    """Begge ægtefæller har egen post, og begge vielser siger »samme person«: serveren binder ikke en vielse til et par med to familier."""
    gate = _gate_b(_egne(_klynge(["a#1"], "samme_klynge", klynge_id=H("3")), ["rygrad:p-1"]),
                   _egne(_klynge(["b#1"], "samme_klynge", klynge_id=H("4")), ["rygrad:p-3", "rygrad:p-2"]))
    # p-3's person er oprettet af p-2: parret (p-1, p-2) står i begge vielser. (Et ubesvaret dødskort kommer nu før: kun de rækker, der skrives,
    # tæller med, så a#1 har her et opfyldt dødsgrundlag; rækkefølgen er prøvet i testen nedenfor.)
    aeg = [_aeg("a#1", 1, hovedperson="rygrad:p-3"), _aeg("b#1", 2, hovedperson="rygrad:p-1")]
    e = _kode(lambda: _till(gate, aeg))
    assert (e.kode, e.art) == ("MANIFEST_KORT_AABENT", "identitet") and "samme par" in e.aabne_kort[0]["grund"]
    assert [(k["noegle"]["persona_key"], k["valg"]) for k in e.aabne_kort] == [("a#1", ["opret_ikke"]), ("b#1", ["opret_ikke"])]
    d = _till(gate, aeg, _kort_valg(gate, "a#1", "opret_ikke"))
    assert [r for r in d if r["art"] == "aegteskab"] == [_ikke(1), _ja(2)]
    # samme prod-person i to vielser med samme hovedperson, og en ægtefælle valgt til sin egen hovedperson
    prod = _gate_b(*(_klynge([f"{c}#1"], "kort", prod=[(7, 0.6)], klynge_id=H(n)) for c, n in (("a", "3"), ("b", "4"))))
    svar = [_kort_valg(prod, f"{c}#1", "kort_samme") for c in "ab"]
    assert len(_kode(lambda: _till(prod, [_aeg("a#1", 1, hovedperson="rygrad:p-1"), _aeg("b#1", 2, hovedperson="rygrad:p-1")], *svar)).aabne_kort) == 2
    assert len(_till(prod, [_aeg("a#1", 1, hovedperson="rygrad:p-1"), _aeg("b#1", 2, hovedperson="rygrad:p-2")], *svar)) == 4
    selv = _gate_b(_egne(_klynge(["a#1"], "samme_klynge"), ["rygrad:p-1"]))
    assert _kode(lambda: _till(selv, [_aeg("a#1", 1, hovedperson="rygrad:p-1")])).art == "identitet"


def test_samme_par_regnes_kun_paa_de_raekker_der_skrives():
    """Codex' slutreview, fund 8: den ene vielse har »nej« på dødskortet og skrives ikke, så parret står kun én gang."""
    gate = _gate_b(*(_klynge([f"{c}#1"], "kort", prod=[(7, 0.6)], klynge_id=H(n)) for c, n in (("a", "3"), ("b", "4"))))
    aeg = [_aeg("a#1", 1, aar=(), hovedperson="rygrad:p-1"), _aeg("b#1", 2, aar=(), hovedperson="rygrad:p-1")]
    svar = [_kort_valg(gate, f"{c}#1", "kort_samme") for c in "ab"]
    d = _till(gate, aeg, *svar, _doedskort(aeg[0], "nej"), _doedskort(aeg[1], "afdoed"))
    assert [r for r in d if r["art"] == "aegteskab"] == [_ikke(1), _ja(2)] and _ident(d) == {"b#1": {"grundlag": "kort_samme"}}
    # et ubesvaret dødskort besvares først; er begge afdøde, står parret to gange, og kortet stilles stadig, før noget skrives
    assert _kode(lambda: _till(gate, aeg, *svar, _doedskort(aeg[1], "afdoed"))).art == "doedsgrundlag"
    e = _kode(lambda: _till(gate, aeg, *svar, _doedskort(aeg[0], "afdoed"), _doedskort(aeg[1], "afdoed")))
    assert e.art == "identitet" and [k["noegle"]["persona_key"] for k in e.aabne_kort] == ["a#1", "b#1"] and "samme par" in e.aabne_kort[0]["grund"]


BOGTEKST = "Opdigtet Passage, f. 1950"


def test_fejl_gengiver_aldrig_redaktoerens_frie_vaerdi():
    """Codex' slutreview, fund 9: står en passage i `valg` i stedet for i begrundelsen, må den ikke komme med i kædens rapport."""
    for i, noegle in ((2, "rygrad:r-1"), (3, "rygrad:r-9")):
        gate, pakke = _pakke()
        pakke["afgoerelser"][i]["valg"] = BOGTEKST
        e = _kode(lambda: _disp(gate, pakke))
        assert e.kode == "MANIFEST_VALG_UKENDT" and noegle in str(e) and "Opdigtet" not in str(e)
    gate, pakke = _pakke()
    pakke["afgoerelser"][0]["valg"] = BOGTEKST
    e = _kode(lambda: _disp(gate, pakke))
    assert e.kode == "MANIFEST_KORT_AABENT" and "Opdigtet" not in str(e) + repr(e.aabne_kort)
    b = _gate_b(_klynge(["a#1"], "ny_person"))
    a = _aeg("a#1", 1, aar=())
    e = _kode(lambda: _till(b, [a], _doedskort(a, BOGTEKST)))
    assert e.kode == "MANIFEST_KORT_AABENT" and "Opdigtet" not in str(e) + repr(e.aabne_kort)


def test_tillaeggets_payload_er_lukket():
    for d in ([], [{"art": "hovedpost", "noegle": "r", "vaerdi": {"grund": "ikke_oprettet"}}],
              [{"art": "aegteskab", "noegle": VIELSE(1), "vaerdi": {"valg": "disposition", "grund": "nn"}}],
              [{"art": "aegteskab", "noegle": "k#a", "vaerdi": {"valg": "familie"}}],
              [{"art": "aegteskab", "noegle": "klausul:x", "vaerdi": {"valg": "klausul", "grund": "overset_godkendt", "daekker": 1}}]):
        assert _kode(lambda: bim.byg_import_godkendelse_tillaeg(H("1"), H("2"), H("3"), d)).kode == "MANIFEST_DISPOSITION_UGYLDIG"
    element = {"noegle": {"afgoerelse_sha256": H("3")}, "dependency_class": "import_godkendelse",
               "grundlag": {"tillaeg_til": H("1"), "s3_pakke_sha256": H("2"), "afgoerelse_sha256": H("3"), "dispositioner": [_ja(1)]}}
    assert bim._byg_import_godkendelse_element(element, None, PROFIL) == element["grundlag"]
    element["grundlag"]["s3_manifester"] = []
    assert _kode(lambda: bim._byg_import_godkendelse_element(element, None, PROFIL)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"

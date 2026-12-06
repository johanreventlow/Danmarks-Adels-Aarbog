"""Eligibility-politik exclusion-2018-20-v2 (7b L1a Task 10). GDPR-vagt: alle data er opdigtede.

Python (evidence_runner) og R (export_model_eligibility_policy.R) skal have præcis samme lukkede
sæt, samme årstalsregel og samme afgørelse pr. fixture-sag. R's litteraler læses fra kildefilen
(aldrig en anden håndskreven liste), så en ændring i kun ét sprog gør testen rød.
"""
import json
import re
from pathlib import Path

import pytest

import evidence_runner
from evidence_runner import (EligibilityError, LEDGER_SCHEMA_VERSION, check_eligibility,
                             eligibility_reasons_v2, load_ledger, tekstaar_over_graense)

HERE = Path(__file__).resolve().parent
R_POLICY = HERE / "export_model_eligibility_policy.R"
R_MAIN = HERE / "export_model_eligibility.R"
CASES = json.loads((HERE / "fixtures" / "eligibility-v2-cases.json").read_text(encoding="utf-8"))

V1 = {"principal_living", "relative_living", "spouse_undated_marriage", "birth_year_text_filter"}
V2 = V1 | {"tekstaar_over_doedsgraense"}


# --- fixture-sagerne (delt med R) -------------------------------------------------------------------

@pytest.mark.parametrize("sag", CASES["cases"], ids=lambda s: s["navn"])
def test_fixture_sag(sag):
    graense = sag.get("graense", CASES["default_graense"])
    assert eligibility_reasons_v2(sag["facts"], graense, sag.get("aar_regel_aktiv", True)) == sag["forventet"]


@pytest.mark.parametrize("sag", CASES["regel_cases"], ids=lambda s: s["navn"])
def test_regel_fixture_sag(sag):
    """Profilens tekstaar_regel: samme form-afgørelse i Python og R (R: testthat læser samme fixture)."""
    regel = evidence_runner.REGEL_MANGLER if sag.get("regel_mangler") else sag["regel"]
    if sag.get("fejl"):
        with pytest.raises(ValueError):
            evidence_runner.tekstaar_regel_tilstand(regel)
    else:
        assert evidence_runner.tekstaar_regel_tilstand(regel) == sag["forventet"]


@pytest.mark.parametrize("sag", CASES["gaelder_cases"], ids=lambda s: s["navn"])
def test_gaelder_fixture_sag(sag):
    """Fund 4: aktiv:false gælder kun importens egne records; for alle andre gælder årstalsreglen med 1906."""
    assert list(evidence_runner.tekstaar_gaelder(sag["regel"], sag["import_record"])) == sag["forventet"]


def test_aar_regel_aktiv_skal_vaere_en_bool():
    facts = {"person_status": "none", "record_kind": "person_post", "import_record": True, "text": "d. 1930."}
    for ugyldig in (None, 0, 1, "false", []):
        with pytest.raises(ValueError):
            eligibility_reasons_v2(facts, 1906, ugyldig)


def test_politik_v2_udelukker_aar_over_graense():
    assert evidence_runner.DOEDSGRAENSE_DEFAULT == CASES["default_graense"] == 1906
    assert tekstaar_over_graense("d. 1907.", 1906) is True
    assert tekstaar_over_graense("d. 1906.", 1906) is False
    assert tekstaar_over_graense("d. 1905, nævnt 1623.", 1906) is False
    # Overlappende kandidater: hvert 4-cifrede tal vurderes for sig, også efter bindestreg og bogstav.
    assert tekstaar_over_graense("1801-1931", 1906) is True
    assert tekstaar_over_graense("d.1920", 1906) is True
    # OCR-tolerant: l, I -> 1; O, o -> 0; S -> 5; B -> 8.
    assert tekstaar_over_graense("d. l9l5", 1906) is True
    assert tekstaar_over_graense("d. IS1O", 2000) is False
    # Fail-closed delstrengssøgning (som 1939): et år indlejret i en længere cifferrække eller klistret til
    # et ciffer/bogstav/ikke-ASCII-tegn tæller; kun tal uden et år over grænsen frikendes.
    assert tekstaar_over_graense("19070 og 2500", 1906) is True
    assert tekstaar_over_graense("note31920", 1906) is True
    assert tekstaar_over_graense("æ1920ø", 1906) is True
    assert tekstaar_over_graense("12500 og 2200", 1906) is False
    # OCR-tolerant også for 20xx (første tegn 1, 2, l eller I).
    assert tekstaar_over_graense("d. 2O1O", 1906) is True
    assert tekstaar_over_graense("d. 2O1O", 2100) is False
    with pytest.raises(ValueError):
        tekstaar_over_graense(None, 1906)
    with pytest.raises(ValueError):
        tekstaar_over_graense("d. 1907", 1906.5)
    # Heltal valideres strengt: heller ikke 1906.0, en streng eller en bool er en grænse.
    for ugyldig in (0, 999, 2101, True, "1906", 1906.0, None):
        with pytest.raises(ValueError):
            tekstaar_over_graense("d. 1907", ugyldig)


def test_politik_v2_uden_person_fail_closed():
    """En record uden person frikendes kun på positive vilkår: kendt recordart, ikke-tom tekst og
    intet årstal over grænsen. Alt andet er `principal_living` (fail-closed, ingen standard-TRUE-hit
    og ingen standard-eligible)."""
    ren = "Alfa Bravo, f. 1801, d. 1860."
    for art in ("person_post", "slaegt_tekst"):
        assert eligibility_reasons_v2({"person_status": "none", "record_kind": art, "text": ren,
                                       "import_record": True}) == []
    for facts in (
        {"person_status": "none", "record_kind": "noget_andet", "text": ren, "import_record": True},
        {"person_status": "none", "record_kind": None, "text": ren, "import_record": True},
        {"person_status": "none", "record_kind": "person_post", "text": None, "import_record": True},
        {"person_status": "none", "record_kind": "person_post", "text": "", "import_record": True},
        {"person_status": None, "record_kind": "person_post", "text": ren, "import_record": True},
        {"person_status": "maaske", "record_kind": "person_post", "text": ren, "import_record": True},
        {"record_kind": "person_post", "text": ren},
        {},
    ):
        assert eligibility_reasons_v2(facts) == ["principal_living"], facts
    # Ikke-dict er en programmørfejl, ikke en tavs eligible.
    with pytest.raises(ValueError):
        eligibility_reasons_v2(None)


def test_recordarter_uden_person_er_et_lukket_saet():
    assert evidence_runner.RECORD_KINDER_UDEN_PERSON == frozenset({"person_post", "slaegt_tekst"})


def test_politik_v2_frikender_kun_importens_egne_records_uden_person():
    """I1: en record, hvis person er slettet (GDPR), har også person_status "none". Uden et positivt bevis for,
    at recorden er importens egen (import_record is True), er den udelukket, uanset tekst og recordart."""
    ren = "Alfa Bravo, f. 1801, d. 1860."
    for art in ("person_post", "slaegt_tekst"):
        for bevis in (True,):
            assert eligibility_reasons_v2({"person_status": "none", "record_kind": art, "text": ren,
                                           "import_record": bevis}) == []
        for ikke_bevis in (False, None, "true", 1, "ja", [], {}):
            assert eligibility_reasons_v2({"person_status": "none", "record_kind": art, "text": ren,
                                           "import_record": ikke_bevis}) == ["principal_living"], ikke_bevis
        assert eligibility_reasons_v2({"person_status": "none", "record_kind": art, "text": ren}) \
            == ["principal_living"]
    # En record med person påvirkes ikke af beviset (v1-reglerne afgør).
    assert eligibility_reasons_v2({"person_status": "linked", "record_kind": "person_post", "text": ren,
                                   "principal_living": False, "import_record": False}) == []


def test_import_rendition_noeglen_er_en_navnefri_konstant():
    assert evidence_runner.IMPORT_RENDITION_KEY_V2 == "daa-2018-20-pdftotext-r2-7b"


# --- ledgeren og kørslens vagt -----------------------------------------------------------------------

from reimport_profile import canonical_json_sha256  # noqa: E402

PROFIL_ID = "opdigtet-profil-v1"
R2_PROFIL = HERE.parent / "references" / "reimport-profiles" / "daa-2018-20-r2-source-evidence-v1.json"
R2_SLAEGT_PROFIL = HERE.parent / "references" / "reimport-profiles" / "daa-2018-20-r2-slaegt-tekst-source-evidence-v1.json"


def _profil(regel=evidence_runner.REGEL_MANGLER, profile_id=PROFIL_ID, edition="2018-20"):
    """En writerprofil som load_writer_profile giver den (id, writer_config, sha256 over writer_config)."""
    metadata = {"edition": edition}
    if regel is not evidence_runner.REGEL_MANGLER:
        metadata["tekstaar_regel"] = regel
    config = {"helpost_observation_kind": "person_post", "rendition_metadata": metadata}
    return {"profile_id": profile_id, "writer_config": config, "profile_sha256": canonical_json_sha256(config)}


def _ledger(rows, profil=None, **overrides):
    profil = profil or _profil()
    base = {"schema_version": LEDGER_SCHEMA_VERSION, "policy_version": "exclusion-2018-20-v2",
            "rules_script_sha256": "e" * 64, "source_id": 1, "restore_identity": "daa-test",
            "tekstaar_regel": {"aktiv": True, "doedsgraense": 1906},
            "rules_policy_sha256": "f" * 64, "uden_person_antal": 0,
            "writer_profile_id": profil["profile_id"], "writer_profile_sha256": profil["profile_sha256"],
            "records": rows}
    base.update(overrides)
    return base


def _rows():
    sha = evidence_runner.sha256_text("Alfa Bravo, d. 1860.")
    return {"I-1": {"status": "eligible", "reasons": [], "record_input_sha256": sha, "import_record": True},
            "I-2": {"status": "excluded", "reasons": ["tekstaar_over_doedsgraense"],
                    "record_input_sha256": "c" * 64, "import_record": True}}


def test_reason_sets_per_policy_med_v2():
    assert {k: set(v) for k, v in evidence_runner.EXCLUSION_REASONS.items()}["exclusion-2018-20-v2"] == V2
    assert evidence_runner.POLICY_EDITION["exclusion-2018-20-v2"] == "2018-20"
    # v1 er uændret: den nye årsag findes ikke dér.
    assert set(evidence_runner.EXCLUSION_REASONS["exclusion-2018-20-v1"]) == V1
    assert "tekstaar_over_doedsgraense" not in evidence_runner.EXCLUSION_REASONS["exclusion-1939-v1"]


def test_v2_ledger_loader_og_edition():
    assert load_ledger(_ledger(_rows()))["policy_version"] == "exclusion-2018-20-v2"
    assert evidence_runner.check_ledger_edition(_ledger(_rows()), "2018-20", _profil()) is None
    with pytest.raises(EligibilityError, match="LEDGER_POLICY_EDITION_MISMATCH"):
        evidence_runner.check_ledger_edition(_ledger(_rows()), "1939", _profil())


@pytest.mark.parametrize("regel", [
    None, "", {}, {"aktiv": True}, {"doedsgraense": 1906}, {"aktiv": False, "doedsgraense": 1906},
    {"aktiv": True, "doedsgraense": 1906.0}, {"aktiv": True, "doedsgraense": "1906"},
    {"aktiv": True, "doedsgraense": True}, {"aktiv": True, "doedsgraense": 999},
    {"aktiv": True, "doedsgraense": 2101}, {"aktiv": False, "begrundelse": "b", "afgjort": "x"},
    {"aktiv": True, "doedsgraense": 1906, "andet": 1}, {"aktiv": "false"}])
def test_v2_ledger_kraever_en_gyldig_regeltilstand(regel):
    with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
        load_ledger(_ledger(_rows(), tekstaar_regel=regel))
    uden = _ledger(_rows())
    del uden["tekstaar_regel"]
    with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
        load_ledger(uden)


def test_v2_ledger_accepterer_begge_regeltilstande():
    assert load_ledger(_ledger(_rows(), tekstaar_regel={"aktiv": False}))["tekstaar_regel"] == {"aktiv": False}
    assert load_ledger(_ledger(_rows(), tekstaar_regel={"aktiv": True, "doedsgraense": 1700}))


def test_v2_ledger_kraever_politikfilens_hash_og_antal_uden_person():
    """M8 + I1: en v2-ledger uden politikfilens hash eller uden optællingen af records uden person afvises."""
    for felt in ("rules_policy_sha256", "uden_person_antal"):
        uden = _ledger(_rows())
        del uden[felt]
        with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
            load_ledger(uden)
    for ugyldig in (None, "", "f" * 63, "F" * 64, 5, True):
        with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
            load_ledger(_ledger(_rows(), rules_policy_sha256=ugyldig))
    for ugyldig in (None, "", "1", -1, 1.0, True):
        with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
            load_ledger(_ledger(_rows(), uden_person_antal=ugyldig))
    # v1 og 1939 kræver ingen af dem (uændret).
    v1 = {"schema_version": LEDGER_SCHEMA_VERSION, "policy_version": "exclusion-2018-20-v1",
          "rules_script_sha256": "e" * 64, "source_id": 1, "restore_identity": "daa-test",
          "records": {"I-1": {"status": "eligible", "reasons": [], "record_input_sha256": "a" * 64}}}
    assert load_ledger(v1)["policy_version"] == "exclusion-2018-20-v1"


def test_v2_ledger_binder_writerprofilens_id_og_hash():
    """Fund 2: ledgeren binder den writerprofil, reglen er hentet fra (id + sha256 af writer_config)."""
    for felt in ("writer_profile_id", "writer_profile_sha256"):
        uden = _ledger(_rows())
        del uden[felt]
        with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
            load_ledger(uden)
    for ugyldig in (None, "", "  ", 5):
        with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
            load_ledger(_ledger(_rows(), writer_profile_id=ugyldig))
    for ugyldig in (None, "", "a" * 63, "A" * 64, 5, True):
        with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
            load_ledger(_ledger(_rows(), writer_profile_sha256=ugyldig))


def test_v2_raekke_skal_sige_om_den_er_importens_egen():
    """Fund 4: `import_record` er påkrævet (bool) på hver v2-række; v1 og 1939 kræver det ikke."""
    for ugyldig in (None, "true", 1, 0, [], {}):
        rows = _rows()
        rows["I-1"]["import_record"] = ugyldig
        with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
            load_ledger(_ledger(rows))
    rows = _rows()
    del rows["I-1"]["import_record"]
    with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
        load_ledger(_ledger(rows))


AFSLAAET = {"aktiv": False, "begrundelse": "Opdigtet begrundelse.", "afgjort": "Opdigtet afgørelse"}


def test_ledgerens_regeltilstand_skal_vaere_profilens():
    """M3: ledgerens gemte regeltilstand skal være lig reglen i den bundne profil (manglende objekt = aktiv, 1906)."""
    check = evidence_runner.check_ledger_edition
    assert check(_ledger(_rows()), "2018-20", _profil()) is None                                # profilen mangler: 1906
    med_1940 = _profil({"doedsgraense": 1940, "begrundelse": "b", "afgjort": "x"}, profile_id="p1940")
    assert check(_ledger(_rows(), med_1940, tekstaar_regel={"aktiv": True, "doedsgraense": 1940}),
                 "2018-20", med_1940) is None
    slaaet_fra = _profil(AFSLAAET, profile_id="pfra")
    assert check(_ledger(_rows(), slaaet_fra, tekstaar_regel={"aktiv": False}), "2018-20", slaaet_fra) is None
    for ledger_regel, profil in (
        ({"aktiv": True, "doedsgraense": 1940}, _profil()),                          # ledger løsere end profil
        ({"aktiv": True, "doedsgraense": 1906}, _profil({"doedsgraense": 1700})),
        ({"aktiv": False}, _profil()),                                               # ledger har slået fra, profil ikke
        ({"aktiv": True, "doedsgraense": 1906}, slaaet_fra),                         # profil har slået fra, ledger ikke
    ):
        with pytest.raises(EligibilityError, match="LEDGER_TEKSTAAR_REGEL_MISMATCH"):
            check(_ledger(_rows(), profil, tekstaar_regel=ledger_regel), "2018-20", profil)
    # En ugyldig profilregel afvises, også uden begrundelse, over 1906 uden begrundelse eller grænse + aktiv:false.
    for ugyldig in (None, {}, {"aktiv": False}, {"doedsgraense": 2100},
                    {"doedsgraense": 1906, "aktiv": False, "begrundelse": "b", "afgjort": "x"},
                    {"aktiv": False, "begrundelse": " ", "afgjort": "x"}):
        profil = _profil(ugyldig, profile_id="pugyldig")
        with pytest.raises(EligibilityError, match="LEDGER_TEKSTAAR_REGEL_MISMATCH"):
            check(_ledger(_rows(), profil), "2018-20", profil)
    # En anden politik har ingen årstalsregel: argumentet ignoreres, og v1 afvises ikke.
    v1 = {"schema_version": LEDGER_SCHEMA_VERSION, "policy_version": "exclusion-2018-20-v1",
          "rules_script_sha256": "e" * 64, "source_id": 1, "restore_identity": "daa-test",
          "records": {"I-1": {"status": "eligible", "reasons": [], "record_input_sha256": "a" * 64}}}
    assert evidence_runner.check_ledger_edition(v1, "2018-20") is None
    assert evidence_runner.check_ledger_edition(v1, "2018-20", _profil({"doedsgraense": 1700})) is None


def test_ledgeren_skal_vaere_bygget_efter_netop_den_profil_der_gives():
    """Fund 2: en anden profil (id eller indhold), ingen profil eller en profil med forfalsket hash afvises."""
    check = evidence_runner.check_ledger_edition
    bundet = _profil({"doedsgraense": 1700}, profile_id="pbundet")
    ledger = _ledger(_rows(), bundet, tekstaar_regel={"aktiv": True, "doedsgraense": 1700})
    assert check(ledger, "2018-20", bundet) is None
    andet_id = dict(bundet, profile_id="pandet")
    andet_indhold = _profil({"doedsgraense": 1800}, profile_id="pbundet")        # samme id, anden regel -> anden sha
    forfalsket = dict(andet_indhold, profile_sha256=bundet["profile_sha256"])    # påstår at være den bundne
    for profil in (None, {}, andet_id, andet_indhold, forfalsket,
                   dict(bundet, writer_config={"rendition_metadata": {"edition": "2018-20"}}),
                   dict(bundet, profile_sha256="0" * 64), _profil({"doedsgraense": 1700}, profile_id="pbundet",
                                                                  edition="1939")):
        with pytest.raises(EligibilityError, match="LEDGER_WRITER_PROFIL_MISMATCH"):
            check(ledger, "2018-20", profil)


def test_rigtigt_opslag_fra_profilfilen_uden_at_give_reglen_med():
    """Fund 2: reglen kommer fra netop den profilfil, ledgeren binder (load_writer_profile), ikke fra et argument."""
    profil = evidence_runner.load_writer_profile(R2_PROFIL)
    assert profil["profile_id"] == "daa-2018-20-r2-source-evidence-v1"
    ledger = _ledger(_rows(), profil, tekstaar_regel={"aktiv": False})
    assert evidence_runner.check_ledger_edition(ledger, "2018-20", profil) is None
    # En ledger bygget efter den anden r2-profil (anden id, samme regel) hører ikke til den første.
    anden = evidence_runner.load_writer_profile(R2_SLAEGT_PROFIL)
    assert anden["profile_id"] != profil["profile_id"]
    with pytest.raises(EligibilityError, match="LEDGER_WRITER_PROFIL_MISMATCH"):
        evidence_runner.check_ledger_edition(_ledger(_rows(), anden, tekstaar_regel={"aktiv": False}), "2018-20", profil)
    # Den rigtige ledger med reglen aktiv (som R ville skrive for en profil uden afgørelse) stemmer ikke med filen.
    with pytest.raises(EligibilityError, match="LEDGER_TEKSTAAR_REGEL_MISMATCH"):
        evidence_runner.check_ledger_edition(_ledger(_rows(), profil), "2018-20", profil)


def test_runneren_henter_reglen_fra_writerprofilen():
    """Fund 2: run_evidence_43b.kontroller_ledger er det, main() kalder; uden --writer-profile afvises en v2-ledger."""
    import run_evidence_43b
    profil = evidence_runner.load_writer_profile(R2_PROFIL)
    ledger = _ledger(_rows(), profil, tekstaar_regel={"aktiv": False})
    assert run_evidence_43b.kontroller_ledger(ledger, "2018-20", str(R2_PROFIL)) is None
    for sti in (None, str(R2_SLAEGT_PROFIL), str(HERE / "findes_ikke.json")):
        with pytest.raises(EligibilityError, match="LEDGER_WRITER_PROFIL_MISMATCH"):
            run_evidence_43b.kontroller_ledger(ledger, "2018-20", sti)
    with pytest.raises(EligibilityError, match="LEDGER_TEKSTAAR_REGEL_MISMATCH"):
        run_evidence_43b.kontroller_ledger(_ledger(_rows(), profil), "2018-20", str(R2_PROFIL))
    kilde = (HERE / "run_evidence_43b.py").read_text(encoding="utf-8")
    assert "kontroller_ledger(" in kilde.split("def main()")[1] and '"--writer-profile"' in kilde


def test_ny_aarsag_afvises_i_v1_og_1939_ledgere():
    rows = _rows()
    for politik in ("exclusion-2018-20-v1", "exclusion-1939-v1"):
        with pytest.raises(EligibilityError, match="LEDGER_REASON_UNKNOWN"):
            load_ledger(_ledger(rows, policy_version=politik))


def test_check_eligibility_v2_afviser_aar_over_graense_selv_om_ledgeren_siger_eligible():
    """Forsvar i dybden: ledgeren er skrevet af R; Python kontrollerer teksten, den faktisk sender."""
    tekst = "Alfa Bravo, d. 1860."
    assert check_eligibility(_ledger(_rows()), "I-1", evidence_runner.sha256_text(tekst), text=tekst) == "eligible"
    drift = "Alfa Bravo, d. 1930."
    sha = evidence_runner.sha256_text(drift)
    rows = {"I-1": {"status": "eligible", "reasons": [], "record_input_sha256": sha, "import_record": True}}
    with pytest.raises(EligibilityError, match="RECORD_EXCLUDED.*tekstaar_over_doedsgraense"):
        check_eligibility(_ledger(rows), "I-1", sha, text=drift)
    # Uden tekst kan en v2-record ikke frikendes.
    with pytest.raises(EligibilityError, match="RECORD_TEXT_UNAVAILABLE"):
        check_eligibility(_ledger(_rows()), "I-1", evidence_runner.sha256_text(tekst))
    # Ledgerens egen grænse gælder: 1930 er ok under en grænse på 1940.
    assert check_eligibility(_ledger(rows, tekstaar_regel={"aktiv": True, "doedsgraense": 1940}), "I-1",
                             sha, text=drift) == "eligible"
    # Er reglen bevidst slået fra i profilen (og dermed i ledgeren), tæller årstallet ikke for importens egne
    # records — men teksten kræves stadig.
    assert check_eligibility(_ledger(rows, tekstaar_regel={"aktiv": False}), "I-1", sha, text=drift) == "eligible"
    with pytest.raises(EligibilityError, match="RECORD_TEXT_UNAVAILABLE"):
        check_eligibility(_ledger(rows, tekstaar_regel={"aktiv": False}), "I-1", sha)


def test_slaaet_fra_gaelder_kun_importens_egne_records():
    """Fund 4: med reglen slået fra i profilen tæller et årstal stadig for en record, der ikke er importens egen
    (fx en record med en person, oprettet af en anden kørsel) — selv om ledgeren siger eligible."""
    drift = "Alfa Bravo, d. 1930."
    sha = evidence_runner.sha256_text(drift)
    fra = {"aktiv": False}
    egen = {"I-1": {"status": "eligible", "reasons": [], "record_input_sha256": sha, "import_record": True}}
    andres = {"I-1": {"status": "eligible", "reasons": [], "record_input_sha256": sha, "import_record": False}}
    assert check_eligibility(_ledger(egen, tekstaar_regel=fra), "I-1", sha, text=drift) == "eligible"
    with pytest.raises(EligibilityError, match="RECORD_EXCLUDED.*tekstaar_over_doedsgraense"):
        check_eligibility(_ledger(andres, tekstaar_regel=fra), "I-1", sha, text=drift)
    # Standardgrænsen gælder for den (1906), ikke en anden: et ældre årstal frikendes.
    gammel = "Alfa Bravo, d. 1860."
    andres["I-1"]["record_input_sha256"] = evidence_runner.sha256_text(gammel)
    assert check_eligibility(_ledger(andres, tekstaar_regel=fra), "I-1",
                             evidence_runner.sha256_text(gammel), text=gammel) == "eligible"


def test_alle_kald_af_check_eligibility_sender_teksten():
    """M4: under en v2-ledger er alt uden text= not_eligible; hvert produktionskald skal derfor sende teksten."""
    import ast
    kald = 0
    for sti in sorted(HERE.glob("*.py")):
        if sti.name.startswith("test_"):
            continue
        for node in ast.walk(ast.parse(sti.read_text(encoding="utf-8"))):
            if isinstance(node, ast.Call):
                navn = getattr(node.func, "attr", getattr(node.func, "id", None))
                if navn == "check_eligibility":
                    kald += 1
                    assert any(k.arg == "text" for k in node.keywords), f"{sti.name}:{node.lineno}"
    assert kald >= 4


def test_run_record_guarded_stopper_v2_record_med_aar_over_graense():
    drift = "Alfa Bravo, d. 1930."
    rows = {"I-1": {"status": "eligible", "reasons": [], "import_record": True,
                    "record_input_sha256": evidence_runner.sha256_text(drift)}}
    udfald = evidence_runner.run_record_guarded(
        {"record_key": "I-1", "post_verbatim_text": drift}, ledger=_ledger(rows))
    assert (udfald.status, udfald.error_kind) == ("failed", "not_eligible")


# --- paritet Python <-> R ----------------------------------------------------------------------------

def _r_vector(navn):
    m = re.search(rf"^{navn}\s*<-\s*c\((.*?)\)\s*$", R_POLICY.read_text(encoding="utf-8"), re.S | re.M)
    assert m, f"{navn} findes ikke i R-politikfilen"
    return m.group(1)


def _r_strings(navn):
    return re.findall(r'"([^"]*)"', _r_vector(navn))


def _r_raw_any(navn):
    m = re.search(rf'^{navn}\s*<-\s*"(.*)"\s*$', R_POLICY.read_text(encoding="utf-8"), re.M)
    assert m, f"{navn} findes ikke som streng i R-politikfilen"
    return m.group(1).replace("\\\\", "\\")


def _r_raw(navn):
    m = re.search(rf'^{navn}\s*<-\s*r"-\((.*?)\)-"\s*$', R_POLICY.read_text(encoding="utf-8"), re.M)
    assert m, f"{navn} findes ikke som r\"-(...)-\" i R-politikfilen"
    return m.group(1)


def test_politik_paritet_python_r():
    # Det lukkede årsagssæt (og rækkefølgen), recordarterne og dødsgrænsen.
    assert _r_strings("EXCLUSION_REASONS_V2") == list(evidence_runner.EXCLUSION_REASONS_V2_ORDER)
    assert set(_r_strings("EXCLUSION_REASONS_V2")) == set(evidence_runner.EXCLUSION_REASONS["exclusion-2018-20-v2"])
    assert set(_r_strings("RECORD_KINDER_UDEN_PERSON")) == set(evidence_runner.RECORD_KINDER_UDEN_PERSON)
    assert int(re.search(r"^DOEDSGRAENSE_DEFAULT\s*<-\s*(\d+)L\s*$", R_POLICY.read_text(encoding="utf-8"),
                         re.M).group(1)) == evidence_runner.DOEDSGRAENSE_DEFAULT
    # Politik -> udgave: præcis samme tre par.
    par = dict(re.findall(r'"([^"]+)"\s*=\s*"([^"]+)"', _r_vector("POLICY_EDITION")))
    assert par == evidence_runner.POLICY_EDITION
    # Samme årstalsmønstre, tegn for tegn, og samme grænser for et årstal.
    assert _r_raw("TEKSTAAR_VINDUE_RE") == evidence_runner.TEKSTAAR_VINDUE_PATTERN
    assert re.search(r'^IMPORT_RENDITION_KEY_V2\s*<-\s*"([^"]+)"', R_POLICY.read_text(encoding="utf-8"),
                     re.M).group(1) == evidence_runner.IMPORT_RENDITION_KEY_V2
    assert int(re.search(r"^TEKSTAAR_AAR_MAX\s*<-\s*(\d+)L\s*$", R_POLICY.read_text(encoding="utf-8"),
                         re.M).group(1)) == evidence_runner.TEKSTAAR_AAR_MAX
    # OCR-tabellen er den samme.
    assert re.search(r'^TEKSTAAR_OCR_FRA\s*<-\s*"([^"]+)"', R_POLICY.read_text(encoding="utf-8"), re.M).group(1) \
        == "".join(evidence_runner.TEKSTAAR_OCR_TABEL)
    assert re.search(r'^TEKSTAAR_OCR_TIL\s*<-\s*"([^"]+)"', R_POLICY.read_text(encoding="utf-8"), re.M).group(1) \
        == "".join(evidence_runner.TEKSTAAR_OCR_TABEL.values())


def test_blank_tekst_klasse_er_den_samme_i_python_og_r():
    """Fund 5: samme eksplicitte tegnklasse i begge sprog (ikke .strip() / trimws): sammenlign for hvert kodepunkt."""
    r_pattern = _r_raw_any("BLANK_TEKST_RE").removeprefix("(*UTF)")
    klasse = re.fullmatch(r"\^\[(.*)\]\*\$", r_pattern).group(1)
    r_tegn = set()
    for m in re.finditer(r"\\x\{([0-9a-f]+)\}(?:-\\x\{([0-9a-f]+)\})?", klasse):
        lo = int(m.group(1), 16)
        hi = int(m.group(2), 16) if m.group(2) else lo
        r_tegn.update(range(lo, hi + 1))
    assert re.sub(r"\\x\{[0-9a-f]+\}(-\\x\{[0-9a-f]+\})?", "", klasse) == ""      # intet andet i klassen
    py_tegn = {cp for cp in range(0x110000) if not (0xD800 <= cp <= 0xDFFF)
               and evidence_runner._BLANK_TEKST.match(chr(cp))}
    assert py_tegn == r_tegn
    assert 0xA0 in py_tegn and 0x3000 in py_tegn and 0x200B in py_tegn and 0xFEFF in py_tegn and 0x41 not in py_tegn


def test_r_eksporten_bruger_politikfilen_og_hasher_den():
    hoved = R_MAIN.read_text(encoding="utf-8")
    assert 'source(file.path(script_dir, "export_model_eligibility_policy.R"))' in hoved
    assert "exclusion-2018-20-v2" in R_POLICY.read_text(encoding="utf-8")
    # Reglerne bor i to filer; ledgeren binder derfor også politikfilens hash (v2).
    assert "rules_policy_sha256" in hoved
    # I1: frikendelsen uden person er bundet til importens egne records i SQL'en (oprettet af den kørsel, der
    # forankrede dem i r2-renditionen), og antallet er et påkrævet argument, som ledgeren bærer.
    assert "AS import_record" in hoved and "o.extraction_run_id = sr.created_run_id" in hoved
    assert "rd.rendition_key = $3" in hoved
    assert "import_rendition_key_v2(kinds$rendition_key[[1L]])" in hoved
    assert "list(source_id, helpost_kind, rendition_key)" in hoved
    assert "--forventet-uden-person" in hoved and "uden_person_antal" in hoved
    assert "EXPORT_UDEN_PERSON_ANTAL" in hoved
    # M3: reglen læses fra profilen (rendition_metadata.tekstaar_regel) og dens tilstand skrives i ledgeren.
    assert "rendition_metadata'->'tekstaar_regel'" in hoved and "EXPORT_TEKSTAAR_REGEL_INVALID" in hoved
    assert "ledger$tekstaar_regel" in hoved and "--doedsgraense" not in hoved
    # Fund 2 + 4: ledgeren binder profilens id og sha256 (profile_sha256), og rækkerne bærer import_record.
    assert "writer_profile_id" in hoved and "writer_profile_sha256" in hoved and "profile_sha256" in hoved
    assert "tekstaar_gaelder(" in hoved and "import_record = " in hoved and "UDEN_PERSON_ANTAL" in hoved
    # Politikfilen har ingen sideeffekter: ingen DB, ingen commandArgs.
    politik = R_POLICY.read_text(encoding="utf-8")
    for forbudt in ("dbConnect", "commandArgs", "Sys.getenv", "library("):
        assert forbudt not in politik


@pytest.mark.parametrize(("suffix", "version", "forventet"), [
    ("-r2", "v2", 0), ("-r2-slaegt-tekst", "v2", 0), ("", "v1", 1),
])
def test_tekstaar_i_ledger_bundet_til_forslagsprofil(suffix, version, forventet):
    sti = R2_PROFIL.with_name(f"daa-2018-20{suffix}-interpretation-proposal-{version}.json")
    profil = evidence_runner.load_writer_profile(sti)
    metadata = profil["writer_config"]["rendition_metadata"]
    regel = evidence_runner.tekstaar_regel_tilstand(
        metadata.get("tekstaar_regel", evidence_runner.REGEL_MANGLER))
    if suffix:
        kildeprofil = evidence_runner.load_writer_profile(
            sti.with_name(f"daa-2018-20{suffix}-source-evidence-v1.json"))
        assert metadata["tekstaar_regel"] == kildeprofil["writer_config"]["rendition_metadata"]["tekstaar_regel"]

    tekst = "Syntetisk henvisning fra 1950."
    facts = {"person_status": "linked", "principal_living": False,
             "import_record": True, "text": tekst}
    aktiv, graense = evidence_runner.tekstaar_gaelder(regel, facts["import_record"])
    aarsager = eligibility_reasons_v2(facts, graense, aktiv)
    rows = {"I-1": {"status": "excluded" if aarsager else "eligible",
                    "reasons": aarsager, "import_record": True,
                    "record_input_sha256": evidence_runner.sha256_text(tekst)}}
    ledger = _ledger(rows, profil, tekstaar_regel=regel)
    evidence_runner.check_ledger_edition(ledger, "2018-20", profil)
    assert sum("tekstaar_over_doedsgraense" in row["reasons"]
               for row in ledger["records"].values()) == forventet


@pytest.mark.parametrize("modul", ["build_43b_selection", "build_45_selection", "build_eligible_selection"])
def test_udvalgsbygger_afviser_ledger_fra_forkert_udgave(modul, tmp_path, monkeypatch, capsys):
    import importlib

    profil = evidence_runner.load_writer_profile(R2_PROFIL)
    ledger = tmp_path / "ledger.json"
    ledger.write_text(json.dumps(_ledger(_rows(), profil, tekstaar_regel={"aktiv": False})), encoding="utf-8")
    runner_input = tmp_path / "runner-input.json"
    runner_input.write_text('{"records": {}}', encoding="utf-8")
    out = tmp_path / "udvalg.json"
    args = [modul, "--runner-input", str(runner_input), "--ledger", str(ledger),
            "--out", str(out), "--edition", "1939", "--writer-profile", str(R2_PROFIL)]
    if modul == "build_45_selection":
        args += ["--exclude-selection", str(runner_input)]
    monkeypatch.setattr("sys.argv", args)

    assert importlib.import_module(modul).main() == 1
    assert "LEDGER_POLICY_EDITION_MISMATCH" in capsys.readouterr().out
    assert not out.exists()

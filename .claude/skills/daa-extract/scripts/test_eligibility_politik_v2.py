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
    assert eligibility_reasons_v2(sag["facts"], graense) == sag["forventet"]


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
    # Ingen år: femcifrede tal og tal over 2199 er ikke årstal.
    assert tekstaar_over_graense("19070 og 2500", 1906) is False
    with pytest.raises(ValueError):
        tekstaar_over_graense(None, 1906)
    with pytest.raises(ValueError):
        tekstaar_over_graense("d. 1907", 1906.5)
    for ugyldig in (0, 999, 2101, True, "1906"):
        with pytest.raises(ValueError):
            tekstaar_over_graense("d. 1907", ugyldig)


def test_politik_v2_uden_person_fail_closed():
    """En record uden person frikendes kun på positive vilkår: kendt recordart, ikke-tom tekst og
    intet årstal over grænsen. Alt andet er `principal_living` (fail-closed, ingen standard-TRUE-hit
    og ingen standard-eligible)."""
    ren = "Alfa Bravo, f. 1801, d. 1860."
    for art in ("person_post", "slaegt_tekst"):
        assert eligibility_reasons_v2({"person_status": "none", "record_kind": art, "text": ren}) == []
    for facts in (
        {"person_status": "none", "record_kind": "noget_andet", "text": ren},
        {"person_status": "none", "record_kind": None, "text": ren},
        {"person_status": "none", "record_kind": "person_post", "text": None},
        {"person_status": "none", "record_kind": "person_post", "text": ""},
        {"person_status": None, "record_kind": "person_post", "text": ren},
        {"person_status": "maaske", "record_kind": "person_post", "text": ren},
        {"record_kind": "person_post", "text": ren},
        {},
    ):
        assert eligibility_reasons_v2(facts) == ["principal_living"], facts
    # Ikke-dict er en programmørfejl, ikke en tavs eligible.
    with pytest.raises(ValueError):
        eligibility_reasons_v2(None)


def test_recordarter_uden_person_er_et_lukket_saet():
    assert evidence_runner.RECORD_KINDER_UDEN_PERSON == frozenset({"person_post", "slaegt_tekst"})


# --- ledgeren og kørslens vagt -----------------------------------------------------------------------

def _ledger(rows, **overrides):
    base = {"schema_version": LEDGER_SCHEMA_VERSION, "policy_version": "exclusion-2018-20-v2",
            "rules_script_sha256": "e" * 64, "source_id": 1, "restore_identity": "daa-test",
            "doedsgraense": 1906, "records": rows}
    base.update(overrides)
    return base


def _rows():
    sha = evidence_runner.sha256_text("Alfa Bravo, d. 1860.")
    return {"I-1": {"status": "eligible", "reasons": [], "record_input_sha256": sha},
            "I-2": {"status": "excluded", "reasons": ["tekstaar_over_doedsgraense"],
                    "record_input_sha256": "c" * 64}}


def test_reason_sets_per_policy_med_v2():
    assert {k: set(v) for k, v in evidence_runner.EXCLUSION_REASONS.items()}["exclusion-2018-20-v2"] == V2
    assert evidence_runner.POLICY_EDITION["exclusion-2018-20-v2"] == "2018-20"
    # v1 er uændret: den nye årsag findes ikke dér.
    assert set(evidence_runner.EXCLUSION_REASONS["exclusion-2018-20-v1"]) == V1
    assert "tekstaar_over_doedsgraense" not in evidence_runner.EXCLUSION_REASONS["exclusion-1939-v1"]


def test_v2_ledger_loader_og_edition():
    assert load_ledger(_ledger(_rows()))["policy_version"] == "exclusion-2018-20-v2"
    assert evidence_runner.check_ledger_edition(_ledger(_rows()), "2018-20") is None
    with pytest.raises(EligibilityError, match="LEDGER_POLICY_EDITION_MISMATCH"):
        evidence_runner.check_ledger_edition(_ledger(_rows()), "1939")


@pytest.mark.parametrize("graense", [None, "", "1906", 1906.0, True, 999, 2101])
def test_v2_ledger_kraever_en_gyldig_doedsgraense(graense):
    with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
        load_ledger(_ledger(_rows(), doedsgraense=graense))
    uden = _ledger(_rows())
    del uden["doedsgraense"]
    with pytest.raises(EligibilityError, match="LEDGER_INCOMPLETE"):
        load_ledger(uden)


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
    rows = {"I-1": {"status": "eligible", "reasons": [],
                    "record_input_sha256": evidence_runner.sha256_text(drift)}}
    with pytest.raises(EligibilityError, match="RECORD_EXCLUDED.*tekstaar_over_doedsgraense"):
        check_eligibility(_ledger(rows), "I-1", evidence_runner.sha256_text(drift), text=drift)
    # Uden tekst kan en v2-record ikke frikendes.
    with pytest.raises(EligibilityError, match="RECORD_TEXT_UNAVAILABLE"):
        check_eligibility(_ledger(_rows()), "I-1", evidence_runner.sha256_text(tekst))
    # Ledgerens egen grænse gælder: 1930 er ok under en grænse på 1940.
    assert check_eligibility(_ledger(rows, doedsgraense=1940), "I-1",
                             evidence_runner.sha256_text(drift), text=drift) == "eligible"


def test_run_record_guarded_stopper_v2_record_med_aar_over_graense():
    drift = "Alfa Bravo, d. 1930."
    rows = {"I-1": {"status": "eligible", "reasons": [],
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
    assert _r_raw("TEKSTAAR_STRICT_RE") == evidence_runner.TEKSTAAR_STRICT_PATTERN
    assert _r_raw("TEKSTAAR_TOLERANT_RE") == evidence_runner.TEKSTAAR_TOLERANT_PATTERN
    assert int(re.search(r"^TEKSTAAR_AAR_MAX\s*<-\s*(\d+)L\s*$", R_POLICY.read_text(encoding="utf-8"),
                         re.M).group(1)) == evidence_runner.TEKSTAAR_AAR_MAX
    # OCR-tabellen er den samme.
    assert re.search(r'^TEKSTAAR_OCR_FRA\s*<-\s*"([^"]+)"', R_POLICY.read_text(encoding="utf-8"), re.M).group(1) \
        == "".join(evidence_runner.TEKSTAAR_OCR_TABEL)
    assert re.search(r'^TEKSTAAR_OCR_TIL\s*<-\s*"([^"]+)"', R_POLICY.read_text(encoding="utf-8"), re.M).group(1) \
        == "".join(evidence_runner.TEKSTAAR_OCR_TABEL.values())


def test_r_eksporten_bruger_politikfilen_og_hasher_den():
    hoved = R_MAIN.read_text(encoding="utf-8")
    assert 'source(file.path(script_dir, "export_model_eligibility_policy.R"))' in hoved
    assert "exclusion-2018-20-v2" in R_POLICY.read_text(encoding="utf-8")
    # Reglerne bor i to filer; ledgeren binder derfor også politikfilens hash (v2).
    assert "rules_policy_sha256" in hoved
    # Politikfilen har ingen sideeffekter: ingen DB, ingen commandArgs.
    politik = R_POLICY.read_text(encoding="utf-8")
    for forbudt in ("dbConnect", "commandArgs", "Sys.getenv", "library("):
        assert forbudt not in politik

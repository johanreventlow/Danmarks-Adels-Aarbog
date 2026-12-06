"""Klassifikationsreglerne i 4.4's manifest-builder.

Her — ikke i writeren — afgøres om et claim kommer med. Writeren ser én record
ad gangen, så en exception der ruller hele recorden tilbage; det var den fejl,
projektejeren afgjorde imod efter 4.3b's bundt 1. Derfor skal reglerne have
deres egen dækning.
"""
from __future__ import annotations

import json
from pathlib import Path

import pytest

from build_43b_proposal_manifest import parse_cached_raw_claims, persona_rolle, uden_modpart
from evidence_runner import partition_record_claims, sha256_text

PROFIL = (Path(__file__).resolve().parents[1]
          / "references/reimport-profiles/daa-2018-20-interpretation-proposal-v1.json")


@pytest.fixture(scope="module")
def profil() -> dict:
    return json.loads(PROFIL.read_text(encoding="utf-8"))


# --- persona_role -------------------------------------------------------------

@pytest.mark.parametrize("predicate,forventet", [
    ("person.death", "principal"),
    # Spec §7.2's hul: event.* handler om hovedpersonen uden person.-præfiks.
    ("event.appointment", "principal"),
    ("event.dismissal", "principal"),
    ("event.acquisition", "principal"),
    ("heraldry.blazon", "principal"),
    ("lineage.introduction", "principal"),
    ("mention.person", "other"),
    ("relation.marriage", "other"),
])
def test_rollen_kommer_fra_profilens_kort(profil, predicate, forventet):
    assert persona_rolle(predicate, profil["persona_role_map"]) == forventet


def test_ukendt_praedikat_giver_ingen_rolle(profil):
    """Fail-closed: kalderen afviser claimet frem for at gætte en rolle."""
    assert persona_rolle("ukendt.ting", profil["persona_role_map"]) is None


def test_laengste_praefiks_vinder():
    """Ellers ville listernes rækkefølge afgøre det stiltiende."""
    kort = {"principal": ["event."], "other": ["event.marriage"]}
    assert persona_rolle("event.marriage", kort) == "other"
    assert persona_rolle("event.travel", kort) == "principal"


def test_selvmodsigende_kort_rejser():
    kort = {"principal": ["event."], "other": ["event."]}
    with pytest.raises(ValueError, match="selvmodsigende"):
        persona_rolle("event.x", kort)


# --- H1: relation uden modpart ------------------------------------------------

@pytest.mark.parametrize("raw", ["NN.", "N. N.", "ukendt", "4 sønner", "fire døtre",
                                 "tvillinger", "børn", "  "])
def test_h1_fanger_vaerdier_uden_modpart(profil, raw):
    assert uden_modpart(raw, profil["no_counterpart_denylist"]) is True


@pytest.mark.parametrize("raw", ["Anne Sophie Reventlow", "4 sønner, som døde små",
                                 "Christian Ditlev"])
def test_h1_er_anchored_paa_hele_strengen(profil, raw):
    """Med vilje: H1 er en tidsbesparelse, ikke en korrekthedsgate. 4.5 er gaten."""
    assert uden_modpart(raw, profil["no_counterpart_denylist"]) is False


def test_h1_laeser_baade_streng_og_objektvaerdi(profil):
    deny = profil["no_counterpart_denylist"]
    assert uden_modpart({"raw": "NN."}, deny) is True
    assert uden_modpart({"raw": "Anne"}, deny) is False
    assert uden_modpart({"ingen_raw": "NN."}, deny) is False


def test_numeric_claim_values_are_rejected_before_builder_key_derivation():
    """Mutation caught: accepting a numeric value would let it reach key material."""
    text = "Født 1. jan. 1800 i Fiktivby."
    record = {
        "record_key": "I-42", "persona_id": "persona-1", "clauses": [
            {"ordinal": 1, "verbatim_text": text, "verbatim_sha256": sha256_text(text)},
        ],
    }
    legal = {"clause_ordinals": [1], "predicate": "person.birth", "value": "1. jan. 1800",
             "confidence": 0.9, "source_persona_id": "persona-1"}
    numeric = dict(legal, value={"raw": "1800", "normalized": 1800})
    accepted, rejected = partition_record_claims([legal, numeric], record)
    assert accepted == [legal]
    assert rejected == [{"claim": numeric, "fejl": "RUNNER_CLAIM_VALUE_INVALID"}]


def test_cached_raw_claims_reject_duplicate_json_keys_before_partitioning():
    """Mutation caught: an ordinary json decoder silently retains the last key."""
    with pytest.raises(ValueError, match="CACHE_RAW_JSON_INVALID"):
        parse_cached_raw_claims('{"claims":[],"claims":[]}')


def test_cached_raw_claims_returns_only_a_json_claim_list():
    assert parse_cached_raw_claims('{"claims":[]}') == []


def test_cached_raw_fractional_confidence_survives_the_claim_boundary():
    """Review C1: strict decoding must not turn a legal 0.9 confidence into a Decimal
    that the runner's float check then rejects."""
    text = "Født 1. jan. 1800 i Fiktivby."
    record = {
        "record_key": "I-42", "persona_id": "persona-1", "clauses": [
            {"ordinal": 1, "verbatim_text": text, "verbatim_sha256": sha256_text(text)},
        ],
    }
    raw = ('{"claims":[{"clause_ordinals":[1],"predicate":"person.birth",'
           '"value":"1. jan. 1800","confidence":0.9,"source_persona_id":"persona-1"}]}')
    accepted, rejected = partition_record_claims(parse_cached_raw_claims(raw), record)
    assert rejected == []
    assert len(accepted) == 1 and accepted[0]["confidence"] == 0.9


def test_current_cache_key_finder_filen_med_record_key(tmp_path):
    import build_43b_proposal_manifest as b
    import evidence_runner
    rec = {"record_key": "R-1", "persona_id": "p", "post_verbatim_text": "t",
           "clauses": [{"ordinal": 1, "verbatim_text": "t",
                        "verbatim_sha256": evidence_runner.sha256_text("t")}]}
    ident = {"profile_id": "daa-2018-20-v1", "profile_version": "1.3.0", "model": "m",
             "prompt_sha256": "p", "record_key": "R-1",
             "record_input_sha256": evidence_runner.canonical_record_input(rec),
             "clause_set_sha256": evidence_runner.canonical_clause_set(rec),
             "claims_schema_sha256": "s",
             "runner_contract_version": evidence_runner.RUNNER_CONTRACT_VERSION}
    assert b.cache_path(tmp_path, ident, mode="current").name == \
        f"{evidence_runner.ResponseCache.key(ident)}.json"
    # 4.5's runner-manifest bærer kontrakt 1.0: dens cachefiler blev skrevet uden
    # klausulsæt og skal findes under samme navn som ved kørslen.
    v10 = dict(ident, runner_contract_version="evidence-runner-1.0")
    felter = ("profile_id", "profile_version", "model", "prompt_sha256", "record_key",
              "record_input_sha256", "claims_schema_sha256", "runner_contract_version")
    import hashlib
    ved_koerslen = hashlib.sha256("\x1f".join(str(v10[f]) for f in felter).encode()).hexdigest()
    assert b.cache_path(tmp_path, v10, mode="current").name == f"{ved_koerslen}.json"
    legacy = {k: v for k, v in ident.items() if k != "record_key"}
    assert b.cache_path(tmp_path, legacy, mode="legacy").name == \
        f"{b.legacy_cache_key(legacy)}.json"


def test_records_to_ingest_tager_kun_navngivne_bundter():
    import pytest
    import build_43b_proposal_manifest as b
    m = {"records": ["A", "B", "C"], "bundter": {"bundt_1": ["A", "B"], "reserve": ["C"]}}
    assert b.records_to_ingest(m, None) == ["A", "B", "C"]
    assert b.records_to_ingest(m, ["bundt_1"]) == ["A", "B"]
    with pytest.raises(ValueError, match="BUNDLE_UNKNOWN"):
        b.records_to_ingest(m, ["bundt_9"])


def _runner_manifest(**aendr):
    from build_43b_manifest import manifest_sha256
    m = {"records": ["A", "B", "C"], "bundter": {"bundt_1": ["A", "B"], "reserve": ["C"]}}
    m.update(aendr)
    m["manifest_sha256"] = manifest_sha256(m)
    return m


def test_runner_manifestet_genberegnes_og_bundterne_valideres():
    """4.5-kodereview, fund 5: feltet alene beviser intet; hashen genberegnes, og
    bundterne skal være en disjunkt opdeling af records."""
    import build_43b_proposal_manifest as b
    m = _runner_manifest()
    b.verify_runner_manifest(m, m["manifest_sha256"])
    with pytest.raises(ValueError, match="RUNNER_MANIFEST_DRIFT"):
        b.verify_runner_manifest(m, "0" * 64)
    manipuleret = dict(m, bundter={"bundt_1": ["A", "B", "C"], "reserve": ["C"]})
    with pytest.raises(ValueError, match="RUNNER_MANIFEST_TAMPERED"):
        b.verify_runner_manifest(manipuleret, m["manifest_sha256"])
    for bundter in ({"bundt_1": ["A", "B"], "reserve": ["B", "C"]},    # dublet
                    {"bundt_1": ["A", "B"]},                           # C mangler
                    {"bundt_1": ["A", "B", "C", "D"]}):                 # D uden for records
        m2 = _runner_manifest(bundter=bundter)
        with pytest.raises(ValueError, match="RUNNER_BUNDLES_INVALID"):
            b.verify_runner_manifest(m2, m2["manifest_sha256"])


def test_cli_stopper_paa_manipuleret_bundt_uden_output(tmp_path, monkeypatch, capsys):
    import build_43b_proposal_manifest as b
    m = _runner_manifest()
    m["bundter"]["bundt_1"].append("C")          # efter hashen
    (tmp_path / "m.json").write_text(json.dumps(m), encoding="utf-8")
    monkeypatch.setattr("sys.argv", ["b", "--runner-manifest", str(tmp_path / "m.json"),
                                     "--runner-input", str(tmp_path / "findes-ikke.json"),
                                     "--cache-dir", str(tmp_path), "--profile", str(PROFIL),
                                     "--out", str(tmp_path / "out.json"),
                                     "--expect-runner-manifest-sha256", m["manifest_sha256"]])
    assert b.main() == 1
    assert "RUNNER_MANIFEST_TAMPERED" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


def test_cli_afviser_svar_fra_foer_p1_uden_flag(tmp_path, monkeypatch, capsys):
    """Review 35, P1: et 1.0-1.2-svar kan stamme fra et kald, der kørte en kommando.
    Builderen må kun læse dem, når nogen udtrykkeligt genbygger et historisk manifest."""
    import build_43b_proposal_manifest as b
    m = _runner_manifest()
    (tmp_path / "m.json").write_text(json.dumps(m), encoding="utf-8")
    monkeypatch.setattr("sys.argv", ["b", "--runner-manifest", str(tmp_path / "m.json"),
                                     "--runner-input", str(tmp_path / "findes-ikke.json"),
                                     "--cache-dir", str(tmp_path), "--profile", str(PROFIL),
                                     "--out", str(tmp_path / "out.json"),
                                     "--expect-runner-manifest-sha256", m["manifest_sha256"]])
    assert b.main() == 1
    assert "PRE_P1_CACHE_REFUSED" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


# --- hele bygningen ----------------------------------------------------------

def _rec(key, persona, tekst):
    return {"record_key": key, "persona_id": persona, "post_verbatim_text": tekst,
            "clauses": [{"ordinal": 1, "verbatim_text": tekst, "verbatim_sha256": sha256_text(tekst)}]}


def _byg(tmp_path, monkeypatch, records, svar, mode="current", kontrakt="evidence-runner-1.3",
         **ekstra):
    """Kører CLI'en over et komplet, syntetisk runner-manifest og en cache i den givne tilstand."""
    import build_43b_proposal_manifest as b
    from build_43b_manifest import manifest_sha256
    from evidence_runner import canonical_clause_set, canonical_record_input
    m = {"records": list(records), "bundter": {"bundt_01": list(records)},
         "profile_id": "p", "profile_version": "1", "model": "m", "prompt_sha256": "a" * 64,
         "claims_schema_sha256": "b" * 64, "runner_contract_version": kontrakt,
         "eligibility_ledger_sha256": "c" * 64, **ekstra}
    m["manifest_sha256"] = manifest_sha256(m)
    cache = tmp_path / "cache"
    cache.mkdir()
    for key, rec in records.items():
        ident = {"profile_id": "p", "profile_version": "1", "model": "m", "prompt_sha256": "a" * 64,
                 "record_input_sha256": canonical_record_input(rec),
                 "clause_set_sha256": canonical_clause_set(rec), "claims_schema_sha256": "b" * 64,
                 "runner_contract_version": (b.LEGACY_RUNNER_CONTRACT_VERSION if mode == "legacy"
                                             else kontrakt)}
        if mode == "current":
            ident["record_key"] = key
        b.cache_path(cache, ident, mode=mode).write_text(json.dumps(
            {"raw": json.dumps({"claims": svar[key]}), "usage": {"input_tokens": 1}}), encoding="utf-8")
    (tmp_path / "m.json").write_text(json.dumps(m), encoding="utf-8")
    (tmp_path / "ri.json").write_text(json.dumps({"records": records}), encoding="utf-8")
    monkeypatch.setattr("sys.argv", ["b", "--runner-manifest", str(tmp_path / "m.json"),
                                     "--runner-input", str(tmp_path / "ri.json"),
                                     "--cache-dir", str(cache), "--profile", str(PROFIL),
                                     "--out", str(tmp_path / "out.json"), "--cache-key", mode,
                                     "--expect-runner-manifest-sha256", m["manifest_sha256"]]
                        + (["--historisk-foer-p1"] if mode == "legacy" else []))
    return b.main()


def _claim(predicate, value, persona):
    return {"clause_ordinals": [1], "predicate": predicate, "value": {"raw": value}, "confidence": 0.9,
            "source_persona_id": persona}


def test_principal_claim_paa_post_uden_persona_sorteres_fra_og_taelles(tmp_path, monkeypatch, capsys):
    """2026-10-02, II-35: writeren afviser et principal-forslag på en post uden persona
    (REIMPORT_WRITER_PRINCIPAL_WITHOUT_PERSONA) og ruller hele posten tilbage. Byggeren
    skal afgøre det først — og kun fælde det ene claim."""
    tekst = "Gift i Odense med Anna."
    records = {"A": _rec("A", "p-A", tekst), "B": _rec("B", "", tekst)}
    svar = {"A": [_claim("event.marriage", "Gift i Odense", None),
                  _claim("mention.place", "Odense", None)],
            "B": [_claim("event.marriage", "Gift i Odense", None),
                  _claim("mention.place", "Odense", None)]}
    assert _byg(tmp_path, monkeypatch, records, svar) == 0
    assert "principal uden persona 1" in capsys.readouterr().out
    out = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))
    ops = {o["source_record_key"]: o for o in out["operations"]}
    assert [c["predicate"] for c in ops["A"]["claims"]] == ["event.marriage", "mention.place"]
    assert [(c["predicate"], c["persona_role"]) for c in ops["B"]["claims"]] == [("mention.place", "other")]
    r = out["provenance"]["regnskab"]
    assert r["principal_uden_persona"] == 1 and r["ingestible"] == 3 and r["raa_claims"] == 4
    assert out["provenance"]["principal_uden_persona_claims"] == [
        {"record_key": "B", "predicate": "event.marriage"}]


def test_post_uden_persona_kun_med_principal_claims_giver_intet_element(tmp_path, monkeypatch, capsys):
    tekst = "Gift i Odense med Anna."
    records = {"B": _rec("B", "", tekst)}
    svar = {"B": [_claim("event.marriage", "Gift i Odense", None)]}
    assert _byg(tmp_path, monkeypatch, records, svar) == 0
    out = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))
    assert out["operations"] == [] and out["expected_counts"]["interpretation_proposals"] == 0
    assert out["provenance"]["regnskab"]["principal_uden_persona"] == 1


@pytest.mark.parametrize("persona", [None, "", "MANGLER"])
def test_alle_former_for_manglende_persona_fanges(tmp_path, monkeypatch, persona):
    tekst = "Gift i Odense med Anna."
    rec = _rec("B", persona, tekst)
    if persona == "MANGLER":
        del rec["persona_id"]
    svar = {"B": [_claim("event.marriage", "Gift i Odense", None)]}
    assert _byg(tmp_path, monkeypatch, {"B": rec}, svar) == 0
    out = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))
    assert out["provenance"]["regnskab"]["principal_uden_persona"] == 1


def test_legacy_uden_frasortering_faar_ingen_ny_konto(tmp_path, monkeypatch):
    """Byte-identiteten for 4.3b/4.5: kontoen findes kun i current-tilstand."""
    tekst = "Gift i Odense med Anna."
    svar = {"A": [_claim("event.marriage", "Gift i Odense", None)]}
    assert _byg(tmp_path, monkeypatch, {"A": _rec("A", "p-A", tekst)}, svar, mode="legacy") == 0
    prov = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))["provenance"]
    assert "principal_uden_persona" not in prov["regnskab"]
    assert "principal_uden_persona_claims" not in prov


def test_legacy_med_frasortering_fejler_lukket(tmp_path, monkeypatch, capsys):
    """Legacy-manifestet har ingen konto til frasorterede claims; regnskabet ville ikke gå op."""
    tekst = "Gift i Odense med Anna."
    svar = {"B": [_claim("event.marriage", "Gift i Odense", None)]}
    assert _byg(tmp_path, monkeypatch, {"B": _rec("B", "", tekst)}, svar, mode="legacy") == 1
    assert "PRINCIPAL_UDEN_PERSONA_I_LEGACY 1" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


# --- 1939-profilen (trin 6c-1) -------------------------------------------------

PROFIL_1939 = PROFIL.with_name("daa-1939-interpretation-proposal-v1.json")


@pytest.fixture(scope="module")
def profil_1939() -> dict:
    return json.loads(PROFIL_1939.read_text(encoding="utf-8"))


def test_1939_profilen_er_2018_20s_med_egne_versioner_og_helpost(profil, profil_1939):
    assert profil_1939["source_id"] == 3 and profil_1939["edition"] == "1939"
    assert profil_1939["writer_config"]["helpost_observation_kind"] == "person"
    assert profil_1939["no_counterpart_denylist"]["version"] == "nn-denylist-1939-v1"
    assert profil_1939["persona_role_map"]["version"] == "persona-role-1939-v1"
    for nøgle in ("unknown_person", "quantity_only"):
        assert profil_1939["no_counterpart_denylist"][nøgle] == profil["no_counterpart_denylist"][nøgle]
    for nøgle in ("principal", "other"):
        assert profil_1939["persona_role_map"][nøgle] == profil["persona_role_map"][nøgle]
    assert profil_1939["operation_settings"] == profil["operation_settings"]


def test_1939_profilens_writer_config_hash_er_den_seedede(profil_1939):
    """Fund F8 (final-review): filens writer_config skal give samme kanoniske hash som seedet i databasen
    (tests/sql/test-reimport-profile-seeds.sql og test-interpretation-proposal.sql). Samme definition
    som manifestbyggerens `profile_sha256`."""
    assert sha256_text(json.dumps(profil_1939["writer_config"], ensure_ascii=False,
                                  separators=(",", ":"), sort_keys=True)) \
        == "c6131dcc9655fd74abeb3de787592ee76a7fa17944a9b525b41a38bdd7acd6dc"


@pytest.mark.parametrize("raw", ["4 Sønner", "N. N.", "To Døtre", "Børn", "Ukendt"])
def test_1939_h1_fanger_store_forbogstaver(profil_1939, raw):
    assert uden_modpart(raw, profil_1939["no_counterpart_denylist"]) is True


# --- kontrakt 1.4: kilden følger runner-manifestet (trin 6c-1) -------------------

def _enkel_byg(tmp_path, monkeypatch, **kw):
    tekst = "Gift i Odense med Anna."
    svar = {"A": [_claim("mention.place", "Odense", None)]}
    return _byg(tmp_path, monkeypatch, {"A": _rec("A", "p-A", tekst)}, svar, **kw)


def test_proposal_manifest_requires_source_for_14(tmp_path, monkeypatch, capsys):
    assert _enkel_byg(tmp_path, monkeypatch, kontrakt="evidence-runner-1.4") == 1
    assert "PROPOSAL_MANIFEST_SOURCE_MISSING" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


def test_proposal_manifest_source_mismatch(tmp_path, monkeypatch, capsys):
    # PROFIL er 2018-20's writerprofil (kilde 1); manifestet siger kilde 3.
    assert _enkel_byg(tmp_path, monkeypatch, kontrakt="evidence-runner-1.4", source_id=3) == 1
    assert "PROPOSAL_MANIFEST_SOURCE_MISMATCH" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


def test_proposal_manifest_14_with_matching_source_builds(tmp_path, monkeypatch):
    assert _enkel_byg(tmp_path, monkeypatch, kontrakt="evidence-runner-1.4", source_id=1) == 0
    out = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))
    assert out["source"]["id"] == 1


def test_historical_manifest_without_source_keeps_default_1(tmp_path, monkeypatch):
    """Manifester til og med 1.3 har ingen kilde og får standarden 1 som før."""
    assert _enkel_byg(tmp_path, monkeypatch) == 0
    assert json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))["source"]["id"] == 1


# --- 7b L1a Task 12: r2-profilerne, stop ved afvisning og valgreglen to-terra-sol -------------

PROFIL_R2 = PROFIL.with_name("daa-2018-20-r2-interpretation-proposal-v3.json")
PROFIL_R2_SLAEGT = PROFIL.with_name("daa-2018-20-r2-slaegt-tekst-interpretation-proposal-v3.json")
WRITER_CONFIG_NOEGLER = {"citation_label_template", "extractor_version", "observation_extraction_method",
                         "rendition_key", "rendition_kind", "rendition_metadata", "run_key_prefix",
                         "schema_version", "text_form", "helpost_observation_kind", "persona_key_prefix"}


def _laes(sti):
    return json.loads(sti.read_text(encoding="utf-8"))


def _profil_med_afvisningsregel(tmp_path, tilstand, **regel):
    data = _laes(PROFIL_R2)
    data["afvisningsregel"] = {"tilstand": tilstand, **regel}
    sti = tmp_path / "forslagsprofil.json"
    sti.write_text(json.dumps(data), encoding="utf-8")
    return sti


def test_r2_profilerne_har_egen_helpost_og_stopper_ved_afvisning(profil):
    from build_43b_proposal_manifest import afvisning_stopper
    from reimport_profile import load_profile

    p, s = (load_profile(sti, allow_proposal=True) for sti in (PROFIL_R2, PROFIL_R2_SLAEGT))
    assert p["source_id"] == s["source_id"] == 1
    assert p["writer_config"]["helpost_observation_kind"] == "person_post"
    assert s["writer_config"]["helpost_observation_kind"] == "slaegt_tekst"
    for x in (p, s):
        assert x["operation"] == "interpretation_proposal" and x["requires_human_go_for_change"] is True
        assert set(x["writer_config"]) <= WRITER_CONFIG_NOEGLER
        assert x["writer_config"]["rendition_key"] == "daa-2018-20-pdftotext-r2-7b"
        assert x["profile_id"].endswith("-v3")
        assert x["afvisningsregel"]["version"] == "afvisning-stop-v3"
        assert x["afvisningsregel"]["tilstand"] == "stop-omskriv-stavevarianter"
        assert x["afvisningsregel"]["praedikat_stavevarianter"] == {
            "mention.organization": "mention.organisation",
        }
        assert afvisning_stopper(x) is True
        assert x["operation_settings"] == profil["operation_settings"]
    # De gamle profiler frasorterer som før (ingen afvisningsregel).
    assert "afvisningsregel" not in profil and "afvisningsregel" not in _laes(PROFIL_1939)


def test_slaegt_tekst_profilen_mapper_lineage_til_other():
    s, p = _laes(PROFIL_R2_SLAEGT)["persona_role_map"], _laes(PROFIL_R2)["persona_role_map"]
    assert persona_rolle("lineage.adelsnavn", s) == "other"
    assert persona_rolle("lineage.introduction", s) == "other"
    assert persona_rolle("person.name", s) == "principal"
    assert persona_rolle("event.marriage", s) == "principal"
    assert persona_rolle("lineage.adelsnavn", p) == "principal"
    for predicate in ("mention.place", "relation.marriage", "reference.cross_reference"):
        assert persona_rolle(predicate, s) is None


def _byg_valg(tmp_path, monkeypatch, records, svar, *, profil=PROFIL_R2, bundet=None):
    """CLI'en over et runner-manifest med valgreglen. `svar[key]` = {koersel: claims}; mangler en
    kørsel, findes dens cachefil ikke (den fejlede eller kørte aldrig)."""
    import build_43b_proposal_manifest as b
    import evidence_extract
    import run_evidence_43b as r
    from build_43b_manifest import manifest_sha256, valgregel_binding
    from evidence_runner import canonical_clause_set, canonical_record_input
    ekstraktion = evidence_extract.load_profile("daa-2018-20-r2-v1")
    kontrakt = "evidence-runner-1.4"
    m = {"records": list(records), "bundter": {"bundt_01": list(records)},
         "profile_id": "p", "profile_version": "1", "model": ekstraktion["model_id"], "prompt_sha256": "a" * 64,
         "claims_schema_sha256": "b" * 64, "runner_contract_version": kontrakt,
         "eligibility_ledger_sha256": "c" * 64, "source_id": 1,
         "valgregel": valgregel_binding(r.VALGREGEL, ekstraktion, _laes(bundet or profil))}
    m["manifest_sha256"] = manifest_sha256(m)
    cache = tmp_path / "cache"
    cache.mkdir()
    for key, rec in records.items():
        for koersel, claims in svar[key].items():
            ident = {"profile_id": "p", "profile_version": "1", "model": m["valgregel"]["modeller"][koersel],
                     "prompt_sha256": "a" * 64, "record_key": key,
                     "record_input_sha256": canonical_record_input(rec),
                     "clause_set_sha256": canonical_clause_set(rec), "claims_schema_sha256": "b" * 64,
                     "runner_contract_version": kontrakt}
            (cache / f"{r.valgregel_cache_key(ident, koersel)}.json").write_text(json.dumps(
                {"raw": json.dumps({"claims": claims}), "usage": {"input_tokens": 1}}), encoding="utf-8")
    (tmp_path / "m.json").write_text(json.dumps(m), encoding="utf-8")
    (tmp_path / "ri.json").write_text(json.dumps({"records": records}), encoding="utf-8")
    monkeypatch.setattr("sys.argv", ["b", "--runner-manifest", str(tmp_path / "m.json"),
                                     "--runner-input", str(tmp_path / "ri.json"),
                                     "--cache-dir", str(cache), "--profile", str(profil),
                                     "--out", str(tmp_path / "out.json"), "--cache-key", "current",
                                     "--expect-runner-manifest-sha256", m["manifest_sha256"]])
    return b.main(), m


def _vc(predicate, value, persona="p-A", confidence=0.9):
    return {"clause_ordinals": [1], "predicate": predicate, "value": value, "confidence": confidence,
            "source_persona_id": persona}


TEKST_R2 = "Henrik Prøvesen, f. 3. maj 1390 i Fiktivby, væbner."


def test_valgregel_byggeren_bruger_det_foerste_ved_enighed(tmp_path, monkeypatch):
    svar = {"A": {"terra-1": [_vc("person.birth", "f. 3. maj 1390", confidence=0.9)],
                  "terra-2": [_vc("person.birth", "3. maj 1390", confidence=0.5)]}}
    rc, m = _byg_valg(tmp_path, monkeypatch, {"A": _rec("A", "p-A", TEKST_R2)}, svar)
    assert rc == 0
    out = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))
    [op] = out["operations"]
    assert [c["value"] for c in op["claims"]] == ["f. 3. maj 1390"]
    assert op["model_version"] == m["model"]
    assert out["provenance"]["valg"] == {"A": "foerste"} and out["provenance"]["valgregel"] == "to-terra-sol"


def test_valgregel_byggeren_bruger_sol_ved_uenighed(tmp_path, monkeypatch):
    svar = {"A": {"terra-1": [_vc("person.birth", "f. 3. maj 1390")],
                  "terra-2": [_vc("person.title", "væbner")],
                  "sol": [_vc("person.title", "væbner"), _vc("person.birth", "f. 3. maj 1390")]}}
    rc, m = _byg_valg(tmp_path, monkeypatch, {"A": _rec("A", "p-A", TEKST_R2)}, svar)
    assert rc == 0
    out = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))
    [op] = out["operations"]
    assert sorted(c["predicate"] for c in op["claims"]) == ["person.birth", "person.title"]
    sol = m["valgregel"]["modeller"]["sol"]
    assert op["model_version"] == sol
    assert op["runner_manifest_sha256"] != m["manifest_sha256"]
    sol_run = out["provenance"]["model_runs"][sol]
    assert sol_run["manifest_sha256"] == op["runner_manifest_sha256"]
    assert sol_run["manifest"]["parent_runner_manifest_sha256"] == m["manifest_sha256"]
    assert sol_run["manifest"]["model_version"] == sol
    assert out["provenance"]["valg"] == {"A": "sol"}


def test_valgregel_byggeren_kraever_sol_svaret_ved_uenighed(tmp_path, monkeypatch, capsys):
    # Sol-cachen må ikke forvandle en manglende Terra-2-kørsel til uenighed.
    svar = {"A": {"terra-1": [_vc("person.birth", "f. 3. maj 1390")],
                  "sol": [_vc("person.title", "væbner")]}}
    rc, _ = _byg_valg(tmp_path, monkeypatch, {"A": _rec("A", "p-A", TEKST_R2)}, svar)
    assert rc == 1 and "CACHE_MISS A terra-2" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


def test_valgregel_byggeren_afviser_en_anden_forslagsprofil_end_den_bundne(tmp_path, monkeypatch, capsys):
    svar = {"A": {"terra-1": [], "terra-2": []}}
    rc, _ = _byg_valg(tmp_path, monkeypatch, {"A": _rec("A", "p-A", TEKST_R2)}, svar, bundet=PROFIL_R2_SLAEGT)
    assert rc == 1 and "FORSLAGSPROFIL_DRIFT" in capsys.readouterr().out


@pytest.mark.parametrize("claim", [
    _vc("person.name", "Henrik", persona=None),
    _vc("event.marriage", {"raw": "Gift 1° m. Mette"}, persona=None),
])
def test_slaegt_tekst_principal_afvist_i_byggeren(tmp_path, monkeypatch, capsys, claim):
    """Review focus 5: writeren ville afvise posten (REIMPORT_WRITER_PRINCIPAL_WITHOUT_PERSONA); byggeren
    stopper før, med posten nævnt, i stedet for at frasortere claimet stille."""
    key = "slaegt-tekst:testslaegt-a"
    tekst = "Slægten fører navnet von Prøvesen. Gift 1° m. Mette. Henrik."
    adelsnavn = _vc("lineage.adelsnavn", {"raw": "von Prøvesen"}, persona=None)
    svar = {key: {"terra-1": [adelsnavn, claim], "terra-2": [adelsnavn, claim]}}
    rc, _ = _byg_valg(tmp_path, monkeypatch, {key: _rec(key, None, tekst)}, svar, profil=PROFIL_R2_SLAEGT)
    assert rc == 1
    assert f"PROPOSAL_PRINCIPAL_UDEN_PERSONA record={key}" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


def test_slaegt_tekst_adelsnavn_bliver_other(tmp_path, monkeypatch):
    key = "slaegt-tekst:testslaegt-a"
    tekst = "Slægten fører navnet von Prøvesen."
    adelsnavn = _vc("lineage.adelsnavn", {"raw": "von Prøvesen"}, persona=None)
    svar = {key: {"terra-1": [adelsnavn], "terra-2": [adelsnavn]}}
    rc, _ = _byg_valg(tmp_path, monkeypatch, {key: _rec(key, None, tekst)}, svar, profil=PROFIL_R2_SLAEGT)
    assert rc == 0
    [op] = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))["operations"]
    assert [(c["predicate"], c["persona_role"]) for c in op["claims"]] == [("lineage.adelsnavn", "other")]


def test_slaegt_tekst_relation_stopper_i_byggeren(tmp_path, monkeypatch, capsys):
    key = "slaegt-tekst:testslaegt-a"
    tekst = "Gift med Testdatter."
    relation = _vc("relation.marriage", {"raw": "Testdatter", "normalized": None}, persona=None)
    svar = {key: {"terra-1": [relation], "terra-2": [relation]}}
    rc, _ = _byg_valg(tmp_path, monkeypatch, {key: _rec(key, None, tekst)}, svar,
                      profil=PROFIL_R2_SLAEGT)
    assert rc == 1
    assert f"PROPOSAL_ROLE_UNKNOWN record={key}" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


def test_ukendt_praedikat_stopper_i_byggeren(tmp_path, monkeypatch, capsys):
    svar = {"A": {"terra-1": [_vc("person.opfundet", "x"), _vc("person.title", "væbner")],
                  "terra-2": [_vc("person.title", "væbner")]}}
    profil = _profil_med_afvisningsregel(tmp_path, "stop")
    rc, _ = _byg_valg(tmp_path, monkeypatch, {"A": _rec("A", "p-A", TEKST_R2)}, svar, profil=profil)
    assert rc == 1
    assert "PROPOSAL_PREDICATE_UNKNOWN record=A" in capsys.readouterr().out
    assert not (tmp_path / "out.json").exists()


def test_v2_genberegner_valget_fra_gyldige_claims_i_cachen(tmp_path, monkeypatch):
    profil = _profil_med_afvisningsregel(tmp_path, "stop-frasorter-ukendt-praedikat")
    records = {key: _rec(key, "p-A", "Prøvefigur, arkivar.") for key in ("A", "B")}
    titel = _vc("person.title", "arkivar")
    ukendt = _vc("mention.organization", "Fiktiv prøveværdi")
    svar = {"A": {"terra-1": [titel, ukendt], "terra-2": [titel]},
            "B": {"terra-1": [ukendt], "terra-2": [ukendt, ukendt]}}

    rc, _ = _byg_valg(tmp_path, monkeypatch, records, svar, profil=profil)

    assert rc == 0
    ud = _laes(tmp_path / "out.json")
    assert ud["provenance"]["valg"] == {"A": "foerste", "B": "foerste"}
    [op] = ud["operations"]
    assert [(c["predicate"], c["value"]) for c in op["claims"]] == [("person.title", "arkivar")]


def test_ukendt_afvisningstilstand_rejser():
    from build_43b_proposal_manifest import afvisning_stopper

    with pytest.raises(ValueError, match="AFVISNINGSREGEL_UKENDT"):
        afvisning_stopper({"afvisningsregel": {"tilstand": "opfundet"}})


@pytest.mark.parametrize("tabel", [
    None,
    {"mention.organisation": "mention.place"},
    {"mention.organization": "mention.opfundet"},
    {"mention.organization": "mention.opfundet", "mention.opfundet": "mention.organisation"},
    {"mention.organization": ["mention.organisation"]},
])
def test_v3_profil_afviser_ugyldig_stavevarianttabel(tmp_path, tabel):
    from reimport_profile import load_profile

    profil = _profil_med_afvisningsregel(tmp_path, "stop-omskriv-stavevarianter",
                                        praedikat_stavevarianter=tabel)
    with pytest.raises(ValueError, match="^AFVISNINGSREGEL_STAVEVARIANTER_UGYLDIGE$"):
        load_profile(profil, allow_proposal=True)


def test_v3_byggeren_validerer_og_vaelger_med_omskrevet_praedikat(tmp_path, monkeypatch):
    variant = _vc("mention.organization", {"raw": "Prøveforeningen"}, persona=None)
    gyldig = dict(variant, predicate="mention.organisation")
    svar = {"A": {"terra-1": [variant], "terra-2": [gyldig]}}
    rc, _ = _byg_valg(tmp_path, monkeypatch, {"A": _rec("A", "p-A", "Prøveforeningen.")}, svar)

    assert rc == 0
    ud = _laes(tmp_path / "out.json")
    assert ud["provenance"]["valg"] == {"A": "foerste"}
    [op] = ud["operations"]
    [claim] = op["claims"]
    assert (claim["predicate"], claim["persona_role"]) == ("mention.organisation", "other")


@pytest.mark.parametrize("tilstand", ["stop", "stop-frasorter-ukendt-praedikat", "stop-omskriv-stavevarianter"])
def test_import_bruger_frosset_svar_uden_cache(tmp_path, monkeypatch, tilstand):
    import hashlib
    import re

    import build_import_proposal_manifest as b
    from afgoerelsespakke import SCHEMA_VERSION, input_sha256, package_sha256
    from evidence_runner import canonical_clause_set, canonical_record_input
    from reimport_profile import load_profile

    v3 = tilstand == "stop-omskriv-stavevarianter"
    profil = PROFIL_R2 if v3 else _profil_med_afvisningsregel(tmp_path, tilstand)
    rec = _rec("A", "p-A", "Opdigtet post.")
    result, m = _byg_valg(tmp_path, monkeypatch, {"A": rec}, {
        "A": {"terra-1": [_vc("person.name", "X")], "terra-2": [_vc("person.name", "X")]},
    }, profil=profil)
    assert result == 0
    outpath = tmp_path / "out.json"
    runner_input = tmp_path / "ri.json"
    runner_input.write_text(json.dumps({"source_id": 1, "records": {"A": rec}}), encoding="utf-8")
    profile = load_profile(profil, allow_proposal=True)
    ground = {"record_key": "A", "record_input_sha256": canonical_record_input(rec),
              "clause_set_sha256": canonical_clause_set(rec), "prompt_sha256": m["prompt_sha256"],
              "profile_id": m["profile_id"], "profile_version": m["profile_version"], "valgregel": "to-terra-sol"}
    claim = (_vc("mention.organization", {"raw": "Prøveforeningen"}, persona=None, confidence=1.0e-5)
             if v3 else _vc("person.name", "Y", confidence=1.0e-5))
    frozen = {"noegle": {"record_key": "A"}, "model": m["valgregel"]["modeller"]["terra-1"],
              "valgregel": "to-terra-sol", "valg": "foerste", "forslag": [claim],
              "profile_id": profile["profile_id"], "runner_manifest_sha256": m["manifest_sha256"],
              "svar_sha256": {"terra-1": "a" * 64}, "input_sha256": input_sha256("runner_output", ground)}
    if tilstand != "stop":
        frozen["antal_ukendte_praedikater"] = 2
    if v3:
        frozen["antal_omskrevne_praedikater"] = 1
    package = {"schema_version": SCHEMA_VERSION, "import_key": "fixture",
               "profiles": [{k: profile[k] for k in ("profile_id", "profile_sha256")}],
               "afgoerelser": [], "runner_output": [frozen]}
    package_path = tmp_path / "package.json"
    package_path.write_text(json.dumps(package), encoding="utf-8")
    import_id = "00000000-0000-4000-8000-000000000011"
    argv = ["--import-id", import_id, "--pakke", str(package_path), "--expect-package-sha256", package_sha256(package),
            "--runner-manifest", str(tmp_path / "m.json"), "--runner-input", str(runner_input),
            "--expect-runner-manifest-sha256", m["manifest_sha256"], "--profile", str(profil), "--out", str(outpath)]
    for cache in (tmp_path / "cache").glob("*.json"):
        cache.unlink()
    assert b.main(argv) == 0
    manifest = _laes(outpath)
    assert manifest["import"] == {"id": import_id, "package_sha256": package_sha256(package)}
    op, = manifest["operations"]
    assert re.fullmatch(r"interpretation_proposal:[0-9a-f]{64}", op["element_key"])
    assert op["claims"][0]["predicate"] == ("mention.organisation" if v3 else "person.name")
    assert op["claims"][0]["value"] == claim["value"]
    assert op["claims"][0]["confidence"] == 1.0e-5
    content_sha = manifest.pop("manifest_content_sha256")
    assert hashlib.sha256(json.dumps(manifest, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
                          .encode()).hexdigest() == content_sha
    before = outpath.read_bytes()
    frozen["forslag"][0]["confidence"] = 0.8
    package_path.write_text(json.dumps(package), encoding="utf-8")
    assert b.main(argv) == 1
    assert outpath.read_bytes() == before

"""Syntetiske fixtures uden rigtige navne — profilindlæser og kanonisk hash."""
import json
from pathlib import Path

import pytest

import reimport_profile as rp

FIXTURE_WRITER_CONFIG = {
    "citation_label_template": "Synthetic side {page_from}",
    "extractor_version": "fixture-v1",
    "observation_extraction_method": "fixture_method",
    "rendition_key": "fixture-rendition",
    "rendition_kind": "pdf_text_layer",
    "rendition_metadata": {
        "edition": "fixture",
        "pdf_sha256": "a" * 64,
        "pdftotext_version": "fixture 0.0",
    },
    "run_key_prefix": "fixture:",
    "schema_version": "fixture-manifest-v1",
}
# Verificeret 2026-09-03 mod PostgreSQL 17 med samme kanoniske tekstregel som
# private.reimport_canonical_json_text (schema.sql:2480-2489).
KNOWN_VECTOR = "834feadfd65f4b7cecad2fa3d8b058e1d2cd03fe2a805cf9c6cfa2fa6e789ef7"


def profile_dict(**overrides):
    profile = {
        "profile_schema_version": "reimport-source-evidence-profile-v1",
        "source_id": 4242,
        "profile_id": "fixture-source-evidence-v1",
        "profile_version": "fixture-v1",
        "writer_config": json.loads(json.dumps(FIXTURE_WRITER_CONFIG)),
        "pdf_sha256": "a" * 64,
        "raw_text_sha256": "b" * 64,
        "segment_version": "segment.py@fixture-v1",
        "expected_counts": {"person_creates": 0, "source_evidence": 3},
        "pdftotext_args": {
            "layout": True,
            "first_page": 1,
            "last_page": 2,
            "page_marker": "### PAGE {page} ###",
        },
    }
    profile.update(overrides)
    return profile


def write(tmp_path, profile):
    path = tmp_path / "profile.json"
    path.write_text(json.dumps(profile, ensure_ascii=False, indent=2) + "\n",
                    encoding="utf-8")
    return path


def test_canonical_sha_matches_postgres_known_vector():
    assert rp.canonical_json_sha256(FIXTURE_WRITER_CONFIG) == KNOWN_VECTOR


def test_canonical_text_sorts_keys_and_drops_separators():
    assert rp.canonical_json_text({"b": 1, "a": {"d": [1, 2], "c": "x"}}) == \
        '{"a":{"c":"x","d":[1,2]},"b":1}'


def test_canonical_text_renders_bool_and_null_like_jsonb():
    assert rp.canonical_json_text({"t": True, "f": False, "n": None}) == \
        '{"f":false,"n":null,"t":true}'


def test_canonical_sha_rejects_float():
    with pytest.raises(rp.ProfileError) as error:
        rp.canonical_json_sha256({"a": 1.5})
    assert str(error.value) == "PROFILE_CANONICAL_FLOAT_FORBIDDEN"


def test_load_profile_returns_profile_sha256(tmp_path):
    loaded = rp.load_profile(write(tmp_path, profile_dict()))
    assert loaded["profile_sha256"] == KNOWN_VECTOR


def test_load_profile_rejects_unfilled_placeholder(tmp_path):
    broken = profile_dict(pdf_sha256="<UDFYLDES FRA INVENTERING>")
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, broken))
    assert str(error.value) == "PROFILE_PLACEHOLDER_UNFILLED"


def test_load_profile_rejects_unknown_top_level_key(tmp_path):
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, profile_dict(extra="x")))
    assert str(error.value) == "PROFILE_FIELD_SET_INVALID"


def test_load_profile_rejects_writer_config_field_drift(tmp_path):
    config = json.loads(json.dumps(FIXTURE_WRITER_CONFIG))
    del config["run_key_prefix"]
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, profile_dict(writer_config=config)))
    assert str(error.value) == "PROFILE_WRITER_CONFIG_INVALID"


def test_load_profile_rejects_citation_template_with_two_tokens(tmp_path):
    config = json.loads(json.dumps(FIXTURE_WRITER_CONFIG))
    config["citation_label_template"] = "Synthetic {page_from} {page_to}"
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, profile_dict(writer_config=config)))
    assert str(error.value) == "PROFILE_WRITER_CONFIG_INVALID"


def test_load_profile_rejects_collation_ambiguous_keys(tmp_path):
    config = json.loads(json.dumps(FIXTURE_WRITER_CONFIG))
    config["rendition_metadata"] = {"pdf_a": 1, "pdfa": 2}
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, profile_dict(writer_config=config)))
    assert str(error.value) == "PROFILE_KEY_COLLATION_UNSTABLE"


def test_load_profile_rejects_nested_pdf_sha_mismatch(tmp_path):
    config = json.loads(json.dumps(FIXTURE_WRITER_CONFIG))
    config["rendition_metadata"]["pdf_sha256"] = "c" * 64
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, profile_dict(writer_config=config)))
    assert str(error.value) == "PROFILE_PDF_SHA256_MISMATCH"


def test_load_profile_rejects_nonzero_person_creates(tmp_path):
    broken = profile_dict(expected_counts={"person_creates": 1, "source_evidence": 3})
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, broken))
    assert str(error.value) == "PROFILE_EXPECTED_COUNTS_INVALID"


def test_repository_profile_has_the_locked_identity():
    path = (Path(__file__).resolve().parents[1] /
            "references/reimport-profiles/daa-2018-20-source-evidence-v1.json")
    raw = json.loads(path.read_text(encoding="utf-8"))
    assert raw["source_id"] == 1
    assert raw["profile_id"] == "daa-2018-20-source-evidence-v1"
    assert raw["expected_counts"] == {"person_creates": 0, "source_evidence": 591}
    assert raw["writer_config"]["rendition_key"] == "daa-2018-20-pdftotext-r1"
    assert raw["writer_config"]["rendition_kind"] == "pdf_text_layer"


def legacy_profile_dict(**overrides):
    profile = {
        "profile_schema_version": "reimport-legacy-migration-profile-v1",
        "source_id": 4242,
        "profile_id": "fixture-legacy-migration-v1",
        "profile_version": "fixture-v1",
        "writer_config": json.loads(json.dumps(FIXTURE_WRITER_CONFIG)),
        "raw_text_sha256": "b" * 64,
        "expected_counts": {
            "person_creates": 0,
            "source_evidence": 0,
            "legacy_migrations": 2,
        },
        "expected_dispositions": {
            "bound_published": 1,
            "bound_draft": 1,
            "unresolved_text": 0,
            "unresolved_identity": 0,
        },
        "stop_threshold": {"unresolved_max_share_percent": 10},
    }
    profile.update(overrides)
    return profile


def test_load_legacy_migration_profile_returns_profile_sha256(tmp_path):
    loaded = rp.load_profile(write(tmp_path, legacy_profile_dict()))
    assert loaded["profile_sha256"] == KNOWN_VECTOR


def test_legacy_migration_profile_rejects_extra_key(tmp_path):
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, legacy_profile_dict(extra="x")))
    assert str(error.value) == "PROFILE_KEYS_INVALID"


def test_legacy_migration_profile_rejects_invalid_rendition_pdf_hash(tmp_path):
    config = json.loads(json.dumps(FIXTURE_WRITER_CONFIG))
    config["rendition_metadata"]["pdf_sha256"] = "not-a-hash"
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, legacy_profile_dict(writer_config=config)))
    assert str(error.value) == "PROFILE_MEASURED_HASH_INVALID"


@pytest.mark.parametrize("threshold", [-1, 101, True])
def test_legacy_migration_profile_requires_percentage_threshold(tmp_path, threshold):
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, legacy_profile_dict(
            stop_threshold={"unresolved_max_share_percent": threshold})))
    assert str(error.value) == "PROFILE_STOP_THRESHOLD_INVALID"


@pytest.mark.parametrize("expected_dispositions", [
    {"bound_published": 1, "bound_draft": 1, "unresolved_text": 0},
    {"bound_published": 1, "bound_draft": 1, "unresolved_text": 0,
     "unresolved_identity": -1},
    {"bound_published": 1, "bound_draft": 1, "unresolved_text": 0,
     "unresolved_identity": True},
])
def test_legacy_migration_profile_requires_exact_nonnegative_dispositions(
        tmp_path, expected_dispositions):
    with pytest.raises(rp.ProfileError) as error:
        rp.load_profile(write(tmp_path, legacy_profile_dict(
            expected_dispositions=expected_dispositions)))
    assert str(error.value) == "PROFILE_EXPECTED_DISPOSITIONS_INVALID"


# --- Omsegmentering: revisionsprofilen (spec 2026-09-27) --------------------
CLAUSE_EVIDENCE_PROFILE = Path(__file__).resolve().parents[1] / "references/reimport-profiles/daa-2018-20-clause-evidence-v1.json"


def _revision_profile(**counts):
    profile = json.loads(CLAUSE_EVIDENCE_PROFILE.read_text(encoding="utf-8"))
    profile["profile_schema_version"] = "reimport-clause-revision-profile-v1"
    profile["profile_id"] = "fixture-clause-revision"
    profile["expected_counts"] = counts or {"person_creates": 0, "source_evidence": 0, "clause_revisions": 51}
    return profile


def test_revision_profile_loads_with_clause_revisions_count(tmp_path):
    path = tmp_path / "revision.json"
    path.write_text(json.dumps(_revision_profile()), encoding="utf-8")
    assert rp.load_profile(path)["expected_counts"]["clause_revisions"] == 51


def test_revision_profile_rejects_the_clause_evidence_count(tmp_path):
    path = tmp_path / "revision.json"
    path.write_text(json.dumps(_revision_profile(person_creates=0, source_evidence=0, clause_evidence=51)), encoding="utf-8")
    with pytest.raises(rp.ProfileError, match="PROFILE_EXPECTED_COUNTS_INVALID"):
        rp.load_profile(path)


REPO_ROOT = Path(__file__).resolve().parents[4]
PROFILE_1939 = (Path(__file__).resolve().parents[1] /
                "references/reimport-profiles/daa-1939-clause-evidence-v1.json")
EXPECTED_1939_SHA = "2aa5a358063fdf98f19954a683279cc3cabfd3eb5d5dd9c7fdaf5e42571b66d7"


def _seed_writer_config(sql_file):
    """writer_config-strengen i INSERT-rækken for 1939-klausulprofilen, læst direkte fra SQL-filen."""
    import re
    text = (REPO_ROOT / sql_file).read_text(encoding="utf-8")
    start = text.index("'daa-1939-clause-evidence-v1'")
    match = re.search(r"VALUES \(\s*'(\{.*?\})'::jsonb", text[start:], re.S)
    assert match, sql_file
    return json.loads(match.group(1))


@pytest.mark.parametrize("sql_file", ["schema.sql", "db-migrations.sql"])
def test_1939_profile_hash_matches_db_seed(sql_file):
    profile = rp.load_profile(PROFILE_1939)
    seeded = _seed_writer_config(sql_file)
    assert profile["writer_config"] == seeded
    assert profile["profile_sha256"] == rp.canonical_json_sha256(seeded) == EXPECTED_1939_SHA
    assert profile["expected_counts"]["clause_evidence"] == 584


def test_pdf_metadata_still_required_for_pdf_text_layer(tmp_path):
    raw = json.loads(PROFILE_1939.read_text(encoding="utf-8"))
    raw["writer_config"]["rendition_kind"] = "pdf_text_layer"
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))


def test_unknown_text_form_rejected(tmp_path):
    raw = json.loads(PROFILE_1939.read_text(encoding="utf-8"))
    raw["writer_config"]["text_form"] = "folded"
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))


# --- 7b L1a Task 11: r2-skriverprofilerne og strukturprofilen ------------------------------------------------------------

PROFILER_DIR = Path(__file__).resolve().parents[1] / "references" / "reimport-profiles"
R2_KLAUSUL = ("daa-2018-20-r2-clause-evidence-v1.json", "daa-2018-20-r2-slaegt-tekst-clause-evidence-v1.json")
R2_KLASSE = {
    "daa-2018-20-r2-persona-v1.json": ("reimport-record-persona-profile-v1", "record_persona_create"),
    "daa-2018-20-r2-header-v1.json": ("reimport-header-evidence-profile-v1", "header_evidence"),
    "daa-2018-20-r2-placement-v1.json": ("reimport-record-placement-profile-v1", "record_placement"),
}
STRUKTUR = sorted(PROFILER_DIR.glob("ny-slaegt-struktur-*-v1.json"))


def _r2_kilde():
    return json.loads((PROFILER_DIR / "daa-2018-20-r2-source-evidence-v1.json").read_text(encoding="utf-8"))


def _rå(fil):
    return json.loads((PROFILER_DIR / fil).read_text(encoding="utf-8"))


@pytest.mark.parametrize("fil", list(R2_KLAUSUL) + list(R2_KLASSE))
def test_r2_skriverprofilerne_binder_samme_rendition_som_kildeevidensen(fil):
    kilde = _r2_kilde()
    profil = rp.load_profile(PROFILER_DIR / fil)
    cfg = profil["writer_config"]
    assert profil["source_id"] == kilde["source_id"] and profil["raw_text_sha256"] == kilde["raw_text_sha256"]
    for felt in ("rendition_key", "rendition_kind", "citation_label_template"):
        assert cfg[felt] == kilde["writer_config"][felt]
    # rendition_metadata (sider, pdf, tekstaarsregel) er en uændret kopi, så eksport og værn ser samme regel.
    assert cfg["rendition_metadata"] == kilde["writer_config"]["rendition_metadata"]
    assert profil["profile_sha256"] == rp.canonical_json_sha256(cfg)


@pytest.mark.parametrize("fil,kind,antal", [(R2_KLAUSUL[0], "person_post", 101), (R2_KLAUSUL[1], "slaegt_tekst", 3)])
def test_r2_klausulprofilen_projicerer_med_sidehovedreglen(fil, kind, antal):
    profil = rp.load_profile(PROFILER_DIR / fil)
    # S1's helpost kommer fra den foldede projektion med sidehovedreglen.
    assert profil["writer_config"]["text_form"] == "folded_projection@page_header"
    assert profil["writer_config"]["helpost_observation_kind"] == kind
    assert profil["segment_profile"] == _r2_kilde()["segment_profile"]
    assert profil["expected_counts"] == {"person_creates": 0, "source_evidence": 0, "clause_evidence": antal}
    assert "possible_layout_line_pattern" not in json.dumps(profil)


def test_r2_klausulreglerne_i_ekstraktionsprofilen_er_v2s_uden_slaegtsnavne():
    ep = json.loads((PROFILER_DIR.parent / "extraction-profiles.json").read_text(encoding="utf-8"))["profiles"]
    regler = ep["daa-2018-20-r2-v1"]["clause_rules"]
    v2 = ep["daa-2018-20-v2"]["clause_rules"]
    assert "possible_layout_line_pattern" not in regler
    assert {k: v for k, v in regler.items() if k != "version"} == {k: v for k, v in v2.items() if k != "version"}
    assert regler["version"] != v2["version"]
    for fil in R2_KLAUSUL:
        assert rp.load_profile(PROFILER_DIR / fil)["clause_rules_version"] == regler["version"]


@pytest.mark.parametrize("fil", sorted(R2_KLASSE))
def test_r2_klasseprofilerne_har_deres_egen_taelling_og_ingen_writer_kind(fil):
    schema, klasse = R2_KLASSE[fil]
    profil = rp.load_profile(PROFILER_DIR / fil)
    assert profil["profile_schema_version"] == schema
    assert set(profil["expected_counts"]) == {"person_creates", "source_evidence", klasse}
    assert "writer_kind" not in profil["writer_config"]
    assert ("persona_key_prefix" in profil["writer_config"]) == (klasse == "record_persona_create")


def test_r2_headerprofilen_baerer_headerbyggerens_input_og_koerselsnoegle():
    import build_header_manifest as bh
    profil = rp.load_profile(PROFILER_DIR / "daa-2018-20-r2-header-v1.json")
    h = profil["header_profile"]
    assert h["run_key"] == bh.HEADER_RULE_VERSIONS[h["grammar"]]
    assert profil["expected_counts"]["header_evidence"] == 44


def test_headerprofilen_afviser_ugyldigt_header_profil(tmp_path):
    raw = _rå("daa-2018-20-r2-header-v1.json")
    for aendring in (lambda p: p.pop("header_profile"), lambda p: p["header_profile"].update(ekstra=1),
                     lambda p: p["header_profile"].update(entry_codes=[]),
                     lambda p: p["header_profile"].update(entry_codes=["I", "I"])):
        p = json.loads(json.dumps(raw))
        aendring(p)
        with pytest.raises(rp.ProfileError):
            rp.load_profile(write(tmp_path, p))


def test_persona_profilen_kraever_prefix_og_andre_klasser_afviser_det(tmp_path):
    raw = _rå("daa-2018-20-r2-persona-v1.json")
    uden = json.loads(json.dumps(raw))
    del uden["writer_config"]["persona_key_prefix"]
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, uden))
    tom = json.loads(json.dumps(raw))
    tom["writer_config"]["persona_key_prefix"] = ""
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, tom))
    placement = _rå("daa-2018-20-r2-placement-v1.json")
    placement["writer_config"]["persona_key_prefix"] = "x:"
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, placement))


def test_klasseprofil_afviser_forkert_taelling_og_ekstra_nogle(tmp_path):
    raw = _rå("daa-2018-20-r2-placement-v1.json")
    for aendring in (lambda p: p["expected_counts"].update(record_placement=0),
                     lambda p: p["expected_counts"].update(person_creates=1),
                     lambda p: p.update(ekstra=1), lambda p: p.update(raw_text_sha256="x")):
        p = json.loads(json.dumps(raw))
        aendring(p)
        with pytest.raises(rp.ProfileError):
            rp.load_profile(write(tmp_path, p))


def test_strukturprofilerne_er_data_med_skriverprofil_uden_rendition():
    assert len(STRUKTUR) >= 2
    for fil in STRUKTUR:
        profil = rp.load_profile(fil)
        assert profil["writer_config"] == {"structure_profile_version": profil["profile_version"],
                                           "writer_kind": "structure"}
        assert profil["profile_id"] == fil.stem
        assert fil.name == f"ny-slaegt-struktur-{profil['struktur']['slaegt']['slug']}-v1.json"
        assert profil["profile_sha256"] == rp.canonical_json_sha256(profil["writer_config"])


def test_strukturprofil_afviser_ugyldig_struktur(tmp_path):
    raw = json.loads(STRUKTUR[0].read_text(encoding="utf-8"))
    for aendring in (lambda p: p["struktur"]["slaegt"].update(slug="Ugyldig Slug"),
                     lambda p: p["struktur"].update(linjer=[]),
                     lambda p: p["struktur"]["skema"].update(kind="presensliste"),
                     lambda p: p["struktur"]["linjer"].append(dict(p["struktur"]["linjer"][0])),
                     lambda p: p["struktur"].update(ekstra=1),
                     lambda p: p["writer_config"].update(structure_profile_version="andet"),
                     lambda p: p["writer_config"].update(rendition_key="x"),
                     lambda p: p.update(ekstra=1)):
        p = json.loads(json.dumps(raw))
        aendring(p)
        with pytest.raises(rp.ProfileError):
            rp.load_profile(write(tmp_path, p))


def test_strukturprofilens_manifest_gaar_igennem_byggeren():
    """Profilens data bygger et gyldigt structure_create-manifest uden afgørelse (ingen kode kender slægten)."""
    import build_import_manifest as bim
    for fil in STRUKTUR:
        profil = rp.load_profile(fil)
        element = bim.element_fra_strukturprofil(profil, source_id=profil["source_id"])
        skriver = {"source_id": profil["source_id"], "profile_id": profil["profile_id"],
                   "profile_sha256": profil["profile_sha256"], "klasser": ["structure_create"]}
        pakke = {"schema_version": "creation-import-decision-package-v1", "import_key": "testimport",
                 "profiles": [{"profile_id": skriver["profile_id"], "profile_sha256": skriver["profile_sha256"]}],
                 "runner_output": [], "afgoerelser": []}
        m = bim.build_manifest(pakke, skriver, {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": [element]},
                               import_id="0b9c7a52-5d1e-4c1a-9f00-000000000011")
        assert [o["dependency_class"] for o in m["operations"]] == ["structure_create"]


# --- valg for en ældre udgave ------------------------------------------------------------------------------------------

def _sql_profilregler():
    """Rækkerne (nøgle, værdi, gyldig) fra databaseændringens egen test, så de to sider ikke kan være uenige."""
    import re
    tekst = (REPO_ROOT / "tests/sql/test-ny-udgave-klassisk.sql").read_text(encoding="utf-8")
    blok = tekst[tekst.index("FOR r IN SELECT * FROM (VALUES"):tekst.index(") x(noegle,vaerdi,gyldig) LOOP")]
    return [(n, json.loads(v), g == "true") for n, v, g in re.findall(r"\('([a-z_]+)','([^']*)',(true|false)\)", blok)]


def _rygrad_med(**valg):
    raw = _rå("daa-2018-20-r2-rygrad-v1.json")
    raw["writer_config"].update(valg)
    return raw


def _gyldig(tmp_path, raw):
    try:
        rp.load_profile(write(tmp_path, raw))
    except rp.ProfileError:
        return False
    return True


def test_valgene_har_samme_udfald_som_i_databasen(tmp_path):
    raekker = _sql_profilregler()
    assert len(raekker) >= 19 and {n for n, _, g in raekker if g} == set(rp.WRITER_CONFIG_VALG) - {"doedsregel_version"}
    for noegle, vaerdi, gyldig in raekker:
        assert _gyldig(tmp_path, _rygrad_med(**{noegle: vaerdi})) is gyldig, (noegle, vaerdi)


@pytest.mark.parametrize("valg, gyldig", [
    ({"doedsregel_version": 2}, False), ({"doedsregel_version": 2, "kan_leve": True, "mor_af_overskrift": True}, False),
    ({"doedsregel_version": 2, "uafklarede_forslag": True}, True), ({"doedsregel_version": 2, "forslag_ophav": "menneske"}, True),
    ({"doedsregel_version": 2, "uafklarede_forslag": 1}, False), (dict(rp.WRITER_CONFIG_VALG), True), ({}, True)])
def test_doedsregel_to_kraever_en_kontrol_bag_oplysningerne(tmp_path, valg, gyldig):
    assert _gyldig(tmp_path, _rygrad_med(**valg)) is gyldig


def _ocr_profil(**metadata):
    raw = profile_dict()
    del raw["pdf_sha256"], raw["pdftotext_args"]
    raw["writer_config"].update(rendition_kind="ocr_text",
                                rendition_metadata={"edition": "fixture", "kilde_sha256": "c" * 64, "pages": [3, 4], **metadata})
    return raw


def test_korrekturlaest_tekst_har_kontrolsum_og_sider(tmp_path):
    import build_source_evidence_rendition as rend
    assert rend.profile_pages(rp.load_profile(write(tmp_path, _ocr_profil()))) == [3, 4]
    for felt in ("kilde_sha256", "pages"):
        raw = _ocr_profil()
        del raw["writer_config"]["rendition_metadata"][felt]
        assert not _gyldig(tmp_path, raw), felt
    for metadata in ({"kilde_sha256": "x"}, {"pages": []}, {"pages": [4, 3]}, {"pdf_sha256": "a" * 64}, {"pdftotext_version": "1"}):
        assert not _gyldig(tmp_path, _ocr_profil(**metadata)), metadata
    for felt in ({"pdf_sha256": "a" * 64}, {"pdftotext_args": profile_dict()["pdftotext_args"]}):
        assert not _gyldig(tmp_path, {**_ocr_profil(), **felt}), felt
    pdf = profile_dict()
    pdf["writer_config"]["rendition_metadata"]["kilde_sha256"] = "c" * 64
    assert not _gyldig(tmp_path, pdf)


def test_flokformens_opstilling_staar_kun_ved_en_korrekturlaest_tekst(tmp_path):
    valg = {"flok_form": "fortloebende", "flok_rettelser_sha256": "d" * 64}
    assert _gyldig(tmp_path, _ocr_profil(**valg)) and _gyldig(tmp_path, _ocr_profil(flok_form="fortloebende"))
    for forkert in ({"flok_form": ""}, {"flok_form": 1}, {"flok_rettelser_sha256": "x"}, {"flok_rettelser_sha256": None}):
        assert not _gyldig(tmp_path, _ocr_profil(**forkert)), forkert
    pdf = profile_dict()
    pdf["writer_config"]["rendition_metadata"].update(valg)
    assert not _gyldig(tmp_path, pdf)


def test_slaegtskoden_hoerer_kun_til_flokformen(tmp_path):
    raw = _rå("daa-2018-20-r2-header-v1.json")
    assert not _gyldig(tmp_path, {**raw, "header_profile": {**raw["header_profile"], "slaegtskode": "PX"}})
    flok = {**raw["header_profile"], "grammar": rp.FLOK_FORM}
    assert not _gyldig(tmp_path, {**raw, "header_profile": flok})
    assert _gyldig(tmp_path, {**raw, "header_profile": {**flok, "slaegtskode": "PX"}})

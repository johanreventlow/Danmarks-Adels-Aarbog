#!/usr/bin/env python3
"""Indlæs og validér én udgaveprofil for den generelle source_evidence-writer.

Den kanoniske JSON-regel er en bit-for-bit spejling af
private.reimport_canonical_json_text (schema.sql:2480-2489): objekter serialiseres
med sorterede nøgler, ingen mellemrum, og skalarer som jsonb::text.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path
from typing import Any

HASH_RE = re.compile(r"^[0-9a-f]{64}$")
KEY_RE = re.compile(r"^[a-z][a-z0-9_]*$")
PLACEHOLDER = "<UDFYLDES FRA INVENTERING>"
PROFILE_SCHEMA_VERSION = "reimport-source-evidence-profile-v1"
LEGACY_PROFILE_SCHEMA_VERSION = "reimport-legacy-migration-profile-v1"
CLAUSE_PROFILE_SCHEMA_VERSION = "reimport-clause-evidence-profile-v1"
#: Omsegmentering (spec 2026-09-27): samme felter som klausulprofilen, men writeren
#: er clause_revision, og tællingen er clause_revisions.
CLAUSE_REVISION_PROFILE_SCHEMA_VERSION = "reimport-clause-revision-profile-v1"
#: Kildetekst-revision (trin 6a, spec §4.4): ny tekst for helposten, projiceret med en navngiven
#: tekstform; klausulerne skæres af den nye tekst. Writeren er source_text_revision.
SOURCE_TEXT_REVISION_PROFILE_SCHEMA_VERSION = "reimport-source-text-revision-profile-v1"
#: 7b L1a Task 11: skriverprofilerne for S2b (persona), S4-header og S4-placement og strukturprofilen (S0).
RECORD_PERSONA_PROFILE_SCHEMA_VERSION = "reimport-record-persona-profile-v1"
HEADER_EVIDENCE_PROFILE_SCHEMA_VERSION = "reimport-header-evidence-profile-v1"
RECORD_PLACEMENT_PROFILE_SCHEMA_VERSION = "reimport-record-placement-profile-v1"
STRUCTURE_PROFILE_SCHEMA_VERSION = "ny-slaegt-struktur-profile-v1"
#: 7b L1b Task 20d: batchprofilen for rygradens writere (S5, S7a, S6 m.fl.); bærer dødsgrænsen og `rendition_metadata.rygrad`.
RYGRAD_PROFILE_SCHEMA_VERSION = "reimport-rygrad-profile-v1"
#: 7b L1b Task 20g: batchprofilen for relationspersonaerne (`relation_persona`, skelet). Egen profil, fordi klassen kører i sit
#: eget manifest uden `koersel`; den bærer navnet på relationsprofilrækken (`rendition_metadata.relation_profile`).
RELATION_PERSONA_PROFILE_SCHEMA_VERSION = "reimport-relation-persona-profile-v1"

PROFILE_KEYS = {
    "profile_schema_version", "source_id", "profile_id", "profile_version",
    "writer_config", "pdf_sha256", "raw_text_sha256", "segment_version",
    "expected_counts", "pdftotext_args",
}
#: Kun en profil for et PDF-tekstlag; en korrekturlæst OCR-tekst har `kilde_sha256` og `pages` i rendition_metadata.
PDF_PROFILE_KEYS = {"pdf_sha256", "pdftotext_args"}
#: Valgfri nøgle (7b L1a Task 10): navnet på segmentprofilen (segment.UDGAVE_PROFILER), hvis støjregel
#: manifestbyggeren projicerer renditionen med. Udeladt = v1's regel, så 2018-20 v1 er uændret.
PROFILE_OPTIONAL_KEYS = {"segment_profile"}
LEGACY_PROFILE_KEYS = {
    "profile_schema_version", "source_id", "profile_id", "profile_version",
    "writer_config", "raw_text_sha256", "expected_counts",
    "expected_dispositions", "stop_threshold",
}
CLAUSE_PROFILE_KEYS = {
    "profile_schema_version", "source_id", "profile_id", "profile_version",
    "writer_config", "raw_text_sha256", "clause_rules_version",
    "segmenter_version", "expected_counts",
}
#: Valgfri nøgle på en klausulprofil (7b L1a Task 11): segmentprofilen, hvis støjregel `folded_projection@page_header`
#: projicerer renditionen med (som kildeevidensprofilens `segment_profile`).
CLAUSE_PROFILE_OPTIONAL_KEYS = {"segment_profile"}
CLAUSE_EXPECTED_COUNTS_KEYS = {"person_creates", "source_evidence", "clause_evidence"}
#: S2b, S4-header og S4-placement: skriverprofil uden segmentering; tællingen er klassens egen. `header_profile` er
#: headerbyggerens input (grammatik og indgangskoder) og kun på headerprofilen.
CLASS_PROFILE_KEYS = {
    "profile_schema_version", "source_id", "profile_id", "profile_version",
    "writer_config", "raw_text_sha256", "expected_counts",
}
HEADER_PROFILE_OPTIONAL_KEYS = {"header_profile"}
HEADER_PROFILE_KEYS = {"grammar", "entry_codes", "run_key"}
#: Opdelingens form for de ældre årbøgers stamtavler (flok_s4.py); nøglerne sættes sammen med `slaegtskode`.
FLOK_FORM = "flok"
CLASS_PROFILES = {
    RECORD_PERSONA_PROFILE_SCHEMA_VERSION: "record_persona_create",
    HEADER_EVIDENCE_PROFILE_SCHEMA_VERSION: "header_evidence",
    RECORD_PLACEMENT_PROFILE_SCHEMA_VERSION: "record_placement",
}
STRUCTURE_PROFILE_KEYS = {
    "profile_schema_version", "source_id", "profile_id", "profile_version", "writer_config", "struktur",
}
STRUCTURE_WRITER_CONFIG_KEYS = {"writer_kind", "structure_profile_version"}
#: Segmentprofilerne (segment.UDGAVE_PROFILER) før og efter revisionen er udgavedata og bor i profilen,
#: ikke i byggeren.
SOURCE_TEXT_REVISION_PROFILE_KEYS = CLAUSE_PROFILE_KEYS | {"segment_profile_before", "segment_profile_after"}
SOURCE_TEXT_REVISION_EXPECTED_COUNTS_KEYS = {"source_text_revision"}
WRITER_CONFIG_KEYS = {
    "citation_label_template", "extractor_version", "observation_extraction_method",
    "rendition_key", "rendition_kind", "rendition_metadata", "run_key_prefix",
    "schema_version",
}
#: Valgfri nøgler (trin 6a, B7). Udeladt = default, så 2018-20's profiler og hashes er uændrede.
#: `persona_key_prefix` (7b L1a Task 11): persona-nøglens prefix er udgavedata og bor i S2b-profilen; writeren afviser
#: en profil uden det.
WRITER_CONFIG_OPTIONAL_KEYS = {"text_form", "helpost_observation_kind", "persona_key_prefix", "doedsgraense"}
#: Valg for en ældre udgave. Hver nøgle har én gyldig værdi, og den gamle regel vælges ved at udelade den, som i serverens
#: validate_reimport_writer_config. Dødsregel 2 kræver dødsgrænsen og en kontrol bag oplysningerne (krydstjek eller menneske).
WRITER_CONFIG_VALG = {"doedsregel_version": 2, "kan_leve": True, "forslag_ophav": "menneske", "uafklarede_forslag": True,
                      "mor_af_overskrift": True}
#: Dødsgrænsen (7b L1b Task 20d): som schema.sql validate_reimport_writer_config og person_from_persona_graense, et heltal
#: 1000-1906 (ikke bool, ikke tekst, ikke decimaltal).
DOEDSGRAENSE_MIN, DOEDSGRAENSE_MAX = 1000, 1906
TEXT_FORMS = ("raw", "folded_projection@anywhere", "folded_projection@page_header")
WRITER_CONFIG_TEXT_KEYS = (
    "run_key_prefix", "schema_version", "extractor_version", "rendition_key",
    "rendition_kind", "observation_extraction_method",
)
RENDITION_METADATA_KEYS = {"edition", "pdf_sha256", "pdftotext_version"}
#: Valgfri (7b L1a Task 10): de absolutte PDF-sider, renditionen består af (r2 er ikke sammenhængende).
RENDITION_METADATA_OPTIONAL_KEYS = {"pages", "tekstaar_regel", "rygrad", "relation_profile"}
#: En korrekturlæst OCR-tekst (`ocr_text`): kontrolsummen af den korrekturlæste fil og siderne, i stedet for PDF-felterne.
#: 1939's ældre profiler har kun `edition` og er uændrede.
OCR_METADATA_KEYS = {"edition", "kilde_sha256", "pages"}
#: `flok_form` og `flok_rettelser_sha256`: stamtavlens opstilling og filen med rettelser til opdelingen; uden dem er den klassisk.
FLOK_METADATA_KEYS = {"flok_form", "flok_rettelser_sha256"}
OCR_METADATA_OPTIONAL_KEYS = {"tekstaar_regel", "rygrad", "relation_profile"} | FLOK_METADATA_KEYS
#: `rygrad` (7b L1b Task 20d, kun i rygradsprofilen): klyngetærskler, relationsprofil og regelversioner. Står i
#: rendition_metadata, fordi writer_config er et lukket nøglesæt i SQL; profile_sha256 er hashen af HELE writer_config
#: (også rendition_metadata), så hver værdi er bundet af profil-sha'en. Tærsklerne er decimaltekst, fordi den kanoniske
#: JSON forbyder flydende tal.
RYGRAD_KEYS = {"klynge", "relation_profile", "regler"}
RELATION_PROFILE_RE = re.compile(r"relation-persona-[0-9a-z]+(-[0-9a-z]+)*")
RYGRAD_KLYNGE_KEYS = {"kandidat", "sikker", "gate_version"}
#: Regelnøgle -> grundnavnet på den regel, serveren kræver (schema.sql: red_apply_reimport_interpretation_accept, koen_rule,
#: import-klynge-v1, boerneklausul-v1, datolaesning-v1); versionen er et tal efter `-v`.
RYGRAD_REGLER = {
    "accept": "pakke-accept", "relationspersona_accept": "relationspersona-accept", "familie_accept": "familie-accept",
    "koen": "koen", "dato": "datolaesning", "boerneklausul": "boerneklausul", "klynge": "import-klynge",
}
TAERSKEL_RE = re.compile(r"^(0\.[0-9]{1,4}|1)$")
#: Valgfri `tekstaar_regel` (eligibility v2): {"doedsgraense": n} eller {"aktiv": false, "begrundelse", "afgjort"};
#: udeladt = aktiv med grænsen 1906. Bor i rendition_metadata, fordi writer_config er et lukket nøglesæt i SQL;
#: eksporten læser den derfra. Valideres af evidence_runner.tekstaar_regel_tilstand.
PDFTOTEXT_ARGS_KEYS = {"layout", "first_page", "last_page", "page_marker"}
PDFTOTEXT_ARGS_OPTIONAL_KEYS = {"pages"}
EXPECTED_COUNTS_KEYS = {"person_creates", "source_evidence"}
LEGACY_EXPECTED_COUNTS_KEYS = {
    "person_creates", "source_evidence", "legacy_migrations",
}
LEGACY_EXPECTED_DISPOSITIONS_KEYS = {
    "bound_published", "bound_draft", "unresolved_text",
    "unresolved_identity",
}
LEGACY_STOP_THRESHOLD_KEYS = {"unresolved_max_share_percent"}


class ProfileError(ValueError):
    pass


def _fail(code: str) -> None:
    raise ProfileError(code)


def canonical_json_text(value: Any) -> str:
    if isinstance(value, bool):
        return "true" if value else "false"
    if value is None:
        return "null"
    if isinstance(value, dict):
        parts = []
        for key in sorted(value):
            if not isinstance(key, str):
                _fail("PROFILE_CANONICAL_TYPE_INVALID")
            parts.append(json.dumps(key, ensure_ascii=False) + ":"
                         + canonical_json_text(value[key]))
        return "{" + ",".join(parts) + "}"
    if isinstance(value, list):
        return "[" + ",".join(canonical_json_text(item) for item in value) + "]"
    if isinstance(value, float):
        _fail("PROFILE_CANONICAL_FLOAT_FORBIDDEN")
    if isinstance(value, int):
        return str(value)
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    _fail("PROFILE_CANONICAL_TYPE_INVALID")
    raise AssertionError("unreachable")


def canonical_json_sha256(value: Any) -> str:
    return hashlib.sha256(canonical_json_text(value).encode("utf-8")).hexdigest()


def _assert_collation_stable(value: Any) -> None:
    """PostgreSQLs ORDER BY 1 kan ignorere tegnsætning; kodepunktordenen skal
    give samme resultat, ellers divergerer profile_sha256 fra databasens."""
    if isinstance(value, list):
        for item in value:
            _assert_collation_stable(item)
        return
    if not isinstance(value, dict):
        return
    keys = list(value)
    for key in keys:
        if not isinstance(key, str) or not KEY_RE.match(key):
            _fail("PROFILE_KEY_COLLATION_UNSTABLE")
    normalized_keys = [key.replace("_", "") for key in keys]
    if len(normalized_keys) != len(set(normalized_keys)) \
            or sorted(keys) != sorted(keys, key=lambda k: (k.replace("_", ""), k)):
        _fail("PROFILE_KEY_COLLATION_UNSTABLE")
    for key in keys:
        _assert_collation_stable(value[key])


def _assert_no_placeholder(value: Any) -> None:
    if isinstance(value, str) and PLACEHOLDER in value:
        _fail("PROFILE_PLACEHOLDER_UNFILLED")
    if isinstance(value, dict):
        for item in value.values():
            _assert_no_placeholder(item)
    if isinstance(value, list):
        for item in value:
            _assert_no_placeholder(item)


def _text(value: Any) -> bool:
    return isinstance(value, str) and value.strip() != "" and "\x00" not in value


def _positive_int(value: Any) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and value >= 1


def _nonnegative_int(value: Any) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def _page_list(value: Any) -> bool:
    """En ikke-tom, strengt stigende liste af positive heltal (absolutte PDF-sider)."""
    return isinstance(value, list) and bool(value) \
        and all(_positive_int(page) for page in value) \
        and all(a < b for a, b in zip(value, value[1:]))


def _doedsgraense_ok(value: Any) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and DOEDSGRAENSE_MIN <= value <= DOEDSGRAENSE_MAX


def _validate_rygrad(rygrad: Any) -> None:
    """Lukket form: {klynge: {kandidat, sikker, gate_version}, relation_profile, regler: {…}}; tærskler 0 < kandidat <= sikker <= 1."""
    if not isinstance(rygrad, dict) or set(rygrad) != RYGRAD_KEYS:
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    klynge = rygrad["klynge"]
    if not isinstance(klynge, dict) or set(klynge) != RYGRAD_KLYNGE_KEYS \
            or not all(isinstance(klynge[k], str) and TAERSKEL_RE.match(klynge[k]) for k in ("kandidat", "sikker")) \
            or not 0 < float(klynge["kandidat"]) <= float(klynge["sikker"]) \
            or not isinstance(klynge["gate_version"], str) or not re.fullmatch(r"import-gate-[1-9][0-9]*", klynge["gate_version"]):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    if not isinstance(rygrad["relation_profile"], str) or not RELATION_PROFILE_RE.fullmatch(rygrad["relation_profile"]):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    regler = rygrad["regler"]
    if not isinstance(regler, dict) or set(regler) != set(RYGRAD_REGLER) \
            or not all(isinstance(regler[k], str) and re.fullmatch(re.escape(grund) + r"-v[1-9][0-9]*", regler[k])
                       for k, grund in RYGRAD_REGLER.items()):
        _fail("PROFILE_WRITER_CONFIG_INVALID")


def _validate_writer_config(config: Any, pdf_sha256: str | None, *, proposal: bool = False,
                            rygrad_tilladt: bool = False, relation_profile_tilladt: bool = False) -> None:
    if not isinstance(config, dict) or not WRITER_CONFIG_KEYS <= set(config) \
            or set(config) - WRITER_CONFIG_KEYS - WRITER_CONFIG_OPTIONAL_KEYS - set(WRITER_CONFIG_VALG):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    for key in WRITER_CONFIG_TEXT_KEYS:
        if not _text(config[key]):
            _fail("PROFILE_WRITER_CONFIG_INVALID")
    if "text_form" in config and config["text_form"] not in TEXT_FORMS:
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    if "helpost_observation_kind" in config and not _text(config["helpost_observation_kind"]):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    if "persona_key_prefix" in config and not _text(config["persona_key_prefix"]):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    if "doedsgraense" in config and not _doedsgraense_ok(config["doedsgraense"]):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    for key, vaerdi in WRITER_CONFIG_VALG.items():
        if key in config and (type(config[key]) is not type(vaerdi) or config[key] != vaerdi):
            _fail("PROFILE_WRITER_CONFIG_INVALID")
    if "doedsregel_version" in config and not ("doedsgraense" in config and {"uafklarede_forslag", "forslag_ophav"} & set(config)):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    template = config["citation_label_template"]
    if not isinstance(template, str) or template.count("{page_from}") != 1 \
            or re.search(r"\{[^}]*\}", template.replace("{page_from}", "")):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    metadata = config["rendition_metadata"]
    if not isinstance(metadata, dict) \
            or not set(metadata) <= RENDITION_METADATA_KEYS | RENDITION_METADATA_OPTIONAL_KEYS | OCR_METADATA_KEYS | FLOK_METADATA_KEYS \
            or not _text(metadata.get("edition")):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    if "pages" in metadata and not _page_list(metadata["pages"]):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    if "tekstaar_regel" in metadata:
        from evidence_runner import tekstaar_regel_tilstand  # samme validator som eksporten og værnet
        try:
            tekstaar_regel_tilstand(metadata["tekstaar_regel"])
        except ValueError:
            _fail("PROFILE_WRITER_CONFIG_INVALID")
    if "rygrad" in metadata:
        if not rygrad_tilladt:
            _fail("PROFILE_WRITER_CONFIG_INVALID")
        _validate_rygrad(metadata["rygrad"])
    if "relation_profile" in metadata and not (relation_profile_tilladt and isinstance(metadata["relation_profile"], str)
                                               and RELATION_PROFILE_RE.fullmatch(metadata["relation_profile"])):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    if proposal and set(metadata) - {"tekstaar_regel"} == {"edition"}:
        # Forslagsprofilen bruger en allerede forankret rendition og behøver kun udgaven.
        return
    if config["rendition_kind"] == "pdf_text_layer":
        # pdf_sha256 og pdftotext_version kræves kun for et PDF-tekstlag.
        if set(metadata) - RENDITION_METADATA_OPTIONAL_KEYS != RENDITION_METADATA_KEYS \
                or not _text(metadata["pdftotext_version"]) \
                or not isinstance(metadata["pdf_sha256"], str):
            _fail("PROFILE_WRITER_CONFIG_INVALID")
        if metadata["pdf_sha256"] != pdf_sha256:
            _fail("PROFILE_PDF_SHA256_MISMATCH")
    elif config["rendition_kind"] == "ocr_text" and "kilde_sha256" in metadata:
        if set(metadata) - OCR_METADATA_OPTIONAL_KEYS != OCR_METADATA_KEYS \
                or not isinstance(metadata["kilde_sha256"], str) or not HASH_RE.match(metadata["kilde_sha256"]) \
                or not _text(metadata.get("flok_form", "klassisk")) \
                or not HASH_RE.match(str(metadata.get("flok_rettelser_sha256", "0" * 64))):
            _fail("PROFILE_WRITER_CONFIG_INVALID")
    elif set(metadata) != {"edition"}:
        _fail("PROFILE_WRITER_CONFIG_INVALID")


def _validate_source_evidence_profile(profile: dict[str, Any]) -> None:
    config = profile.get("writer_config")
    ocr = isinstance(config, dict) and config.get("rendition_kind") == "ocr_text"
    keys = PROFILE_KEYS - PDF_PROFILE_KEYS if ocr else PROFILE_KEYS
    if not keys <= set(profile) <= keys | PROFILE_OPTIONAL_KEYS:
        _fail("PROFILE_FIELD_SET_INVALID")
    if not _positive_int(profile["source_id"]) or not _text(profile["profile_id"]) \
            or not _text(profile["profile_version"]) or not _text(profile["segment_version"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    if "segment_profile" in profile and not _text(profile["segment_profile"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    for key in ("raw_text_sha256",) if ocr else ("pdf_sha256", "raw_text_sha256"):
        if not isinstance(profile[key], str) or not HASH_RE.match(profile[key]):
            _fail("PROFILE_MEASURED_HASH_INVALID")
    counts = profile["expected_counts"]
    if not isinstance(counts, dict) or set(counts) != EXPECTED_COUNTS_KEYS \
            or counts["person_creates"] != 0 or not _positive_int(counts["source_evidence"]):
        _fail("PROFILE_EXPECTED_COUNTS_INVALID")
    if ocr:
        _assert_collation_stable(config)
        _validate_writer_config(config, None)
        if "kilde_sha256" not in config["rendition_metadata"]:
            _fail("PROFILE_WRITER_CONFIG_INVALID")
        return
    args = profile["pdftotext_args"]
    if not isinstance(args, dict) \
            or not PDFTOTEXT_ARGS_KEYS <= set(args) <= PDFTOTEXT_ARGS_KEYS | PDFTOTEXT_ARGS_OPTIONAL_KEYS \
            or args["layout"] is not True or not _positive_int(args["first_page"]) \
            or not _positive_int(args["last_page"]) or args["last_page"] < args["first_page"] \
            or args["page_marker"] != "### PAGE {page} ###":
        _fail("PROFILE_PDFTOTEXT_ARGS_INVALID")
    metadata = profile["writer_config"].get("rendition_metadata") \
        if isinstance(profile["writer_config"], dict) else None
    metadata_pages = metadata.get("pages") if isinstance(metadata, dict) else None
    if ("pages" in args) != (metadata_pages is not None):
        _fail("PROFILE_PDFTOTEXT_ARGS_INVALID")
    if "pages" in args and (args["pages"] != metadata_pages or not _page_list(args["pages"])
                            or args["first_page"] != args["pages"][0]
                            or args["last_page"] != args["pages"][-1]):
        _fail("PROFILE_PDFTOTEXT_ARGS_INVALID")
    _assert_collation_stable(profile["writer_config"])
    _validate_writer_config(profile["writer_config"], profile["pdf_sha256"])


def _validate_legacy_migration_profile(profile: dict[str, Any]) -> None:
    if set(profile) != LEGACY_PROFILE_KEYS:
        _fail("PROFILE_KEYS_INVALID")
    if not _positive_int(profile["source_id"]) or not _text(profile["profile_id"]) \
            or not _text(profile["profile_version"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    if not isinstance(profile["raw_text_sha256"], str) \
            or not HASH_RE.match(profile["raw_text_sha256"]):
        _fail("PROFILE_MEASURED_HASH_INVALID")
    counts = profile["expected_counts"]
    if not isinstance(counts, dict) or set(counts) != LEGACY_EXPECTED_COUNTS_KEYS \
            or counts["person_creates"] != 0 or counts["source_evidence"] != 0 \
            or not _positive_int(counts["legacy_migrations"]):
        _fail("PROFILE_EXPECTED_COUNTS_INVALID")
    dispositions = profile["expected_dispositions"]
    if not isinstance(dispositions, dict) \
            or set(dispositions) != LEGACY_EXPECTED_DISPOSITIONS_KEYS \
            or not all(_nonnegative_int(value) for value in dispositions.values()):
        _fail("PROFILE_EXPECTED_DISPOSITIONS_INVALID")
    threshold = profile["stop_threshold"]
    if not isinstance(threshold, dict) \
            or set(threshold) != LEGACY_STOP_THRESHOLD_KEYS \
            or not isinstance(threshold["unresolved_max_share_percent"], int) \
            or isinstance(threshold["unresolved_max_share_percent"], bool) \
            or not 0 <= threshold["unresolved_max_share_percent"] <= 100:
        _fail("PROFILE_STOP_THRESHOLD_INVALID")
    _assert_collation_stable(profile["writer_config"])
    config = profile["writer_config"]
    metadata = config.get("rendition_metadata") if isinstance(config, dict) else None
    if not isinstance(metadata, dict) or not isinstance(metadata.get("pdf_sha256"), str) \
            or not HASH_RE.match(metadata["pdf_sha256"]):
        _fail("PROFILE_MEASURED_HASH_INVALID")
    _validate_writer_config(config, metadata["pdf_sha256"])


def _validate_clause_evidence_profile(profile: dict[str, Any], count_key: str = "clause_evidence") -> None:
    """#148 4.1c: profilen for clause_evidence-writeren.

    raw_text_sha256 er renditionens hash — manifest-builderen nægter at bygge,
    hvis pdftotext-outputtet ikke hasher til netop den, for offset-kortet gælder
    kun for præcis den tekst.
    """
    if not CLAUSE_PROFILE_KEYS <= set(profile) <= CLAUSE_PROFILE_KEYS | CLAUSE_PROFILE_OPTIONAL_KEYS:
        _fail("PROFILE_KEYS_INVALID")
    if not _positive_int(profile["source_id"]) or not _text(profile["profile_id"]) \
            or not _text(profile["profile_version"]) or not _text(profile["clause_rules_version"]) \
            or not _text(profile["segmenter_version"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    if "segment_profile" in profile and not _text(profile["segment_profile"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    if not isinstance(profile["raw_text_sha256"], str) \
            or not HASH_RE.match(profile["raw_text_sha256"]):
        _fail("PROFILE_MEASURED_HASH_INVALID")
    counts = profile["expected_counts"]
    if not isinstance(counts, dict) or set(counts) != {"person_creates", "source_evidence", count_key} \
            or counts["person_creates"] != 0 or counts["source_evidence"] != 0 \
            or not _positive_int(counts[count_key]):
        _fail("PROFILE_EXPECTED_COUNTS_INVALID")
    _assert_collation_stable(profile["writer_config"])
    config = profile["writer_config"]
    metadata = config.get("rendition_metadata") if isinstance(config, dict) else None
    if not isinstance(metadata, dict):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    pdf_hash = None
    if config.get("rendition_kind") == "pdf_text_layer":
        pdf_hash = metadata.get("pdf_sha256")
        if not isinstance(pdf_hash, str) or not HASH_RE.match(pdf_hash):
            _fail("PROFILE_MEASURED_HASH_INVALID")
    _validate_writer_config(config, pdf_hash)


def _validate_source_text_revision_profile(profile: dict[str, Any]) -> None:
    """Trin 6a: profilen for source_text_revision-writeren (spec §4.4).

    Som klausulprofilen (raw_text_sha256 binder renditionen, regler og segmenter-version binder
    klausulerne), men tekstformen SKAL være deklareret og være en foldet projektion, og de to
    segmentprofiler skal navngives. Den eneste tælling er source_text_revision.
    """
    if set(profile) != SOURCE_TEXT_REVISION_PROFILE_KEYS:
        _fail("PROFILE_KEYS_INVALID")
    clause_part = {k: v for k, v in profile.items() if k not in ("segment_profile_before", "segment_profile_after")}
    counts = profile["expected_counts"]
    if not isinstance(counts, dict) or set(counts) != SOURCE_TEXT_REVISION_EXPECTED_COUNTS_KEYS \
            or not _positive_int(counts["source_text_revision"]):
        _fail("PROFILE_EXPECTED_COUNTS_INVALID")
    # Klausuldelen valideres af klausulprofilens regler (med en lånt tællingsform).
    _validate_clause_evidence_profile(dict(clause_part, expected_counts={
        "person_creates": 0, "source_evidence": 0, "source_text_revision": counts["source_text_revision"]}),
        "source_text_revision")
    if not _text(profile["segment_profile_before"]) or not _text(profile["segment_profile_after"]) \
            or profile["segment_profile_before"] == profile["segment_profile_after"]:
        _fail("PROFILE_FIELD_SET_INVALID")
    text_form = profile["writer_config"].get("text_form")
    if not isinstance(text_form, str) or not text_form.startswith("folded_projection@"):
        _fail("PROFILE_WRITER_CONFIG_INVALID")


def _validate_class_profile(profile: dict[str, Any], count_key: str) -> None:
    """7b L1a Task 11: skriverprofil for S2b, S4-header eller S4-placement (rendition-formen uden writer_kind).

    raw_text_sha256 binder renditionen. Tællingen er klassens egen. Persona-profilen skal bære
    `persona_key_prefix` og helpostens observationsart (writeren afviser en profil uden prefix);
    headerprofilen bærer headerbyggerens input og kørselsnøglen (= header_rule_version)."""
    optional = HEADER_PROFILE_OPTIONAL_KEYS if count_key == "header_evidence" else set()
    if not CLASS_PROFILE_KEYS <= set(profile) <= CLASS_PROFILE_KEYS | optional:
        _fail("PROFILE_KEYS_INVALID")
    if not _positive_int(profile["source_id"]) or not _text(profile["profile_id"]) \
            or not _text(profile["profile_version"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    if not isinstance(profile["raw_text_sha256"], str) or not HASH_RE.match(profile["raw_text_sha256"]):
        _fail("PROFILE_MEASURED_HASH_INVALID")
    counts = profile["expected_counts"]
    if not isinstance(counts, dict) or set(counts) != {"person_creates", "source_evidence", count_key} \
            or counts["person_creates"] != 0 or counts["source_evidence"] != 0 or not _positive_int(counts[count_key]):
        _fail("PROFILE_EXPECTED_COUNTS_INVALID")
    config = profile["writer_config"]
    _assert_collation_stable(config)
    metadata = config.get("rendition_metadata") if isinstance(config, dict) else None
    if not isinstance(metadata, dict):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    pdf_hash = None
    if config.get("rendition_kind") == "pdf_text_layer":
        pdf_hash = metadata.get("pdf_sha256")
        if not isinstance(pdf_hash, str) or not HASH_RE.match(pdf_hash):
            _fail("PROFILE_MEASURED_HASH_INVALID")
    _validate_writer_config(config, pdf_hash)
    if count_key == "record_persona_create":
        if not _text(config.get("persona_key_prefix")) or not _text(config.get("helpost_observation_kind")):
            _fail("PROFILE_WRITER_CONFIG_INVALID")
    elif "persona_key_prefix" in config:
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    if count_key == "header_evidence":
        header = profile.get("header_profile")
        keys = HEADER_PROFILE_KEYS | ({"slaegtskode"} if isinstance(header, dict) and header.get("grammar") == FLOK_FORM else set())
        if not isinstance(header, dict) or set(header) != keys or not all(_text(header[k]) for k in keys - {"entry_codes"}) \
                or not isinstance(header["entry_codes"], list) \
                or not header["entry_codes"] or not all(_text(c) for c in header["entry_codes"]) \
                or len(set(header["entry_codes"])) != len(header["entry_codes"]):
            _fail("PROFILE_HEADER_PROFILE_INVALID")


def _validate_rygrad_profile(profile: dict[str, Any]) -> None:
    """7b L1b Task 20d: batchprofilen for rygradens writere. Skriverne læser persona_key_prefix, helpost_observation_kind,
    doedsgraense og citation_label_template fra batchens egen profil; alle fire og `rygrad` er påkrævet her. Tællingerne er
    de to basistællinger (0): klassernes antal kommer af kørslen, ikke af profilen."""
    if set(profile) != CLASS_PROFILE_KEYS:
        _fail("PROFILE_KEYS_INVALID")
    if not _positive_int(profile["source_id"]) or not _text(profile["profile_id"]) \
            or not _text(profile["profile_version"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    if not isinstance(profile["raw_text_sha256"], str) or not HASH_RE.match(profile["raw_text_sha256"]):
        _fail("PROFILE_MEASURED_HASH_INVALID")
    if profile["expected_counts"] != {"person_creates": 0, "source_evidence": 0}:
        _fail("PROFILE_EXPECTED_COUNTS_INVALID")
    config = profile["writer_config"]
    _assert_collation_stable(config)
    metadata = config.get("rendition_metadata") if isinstance(config, dict) else None
    if not isinstance(metadata, dict):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    pdf_hash = None
    if config.get("rendition_kind") == "pdf_text_layer":
        pdf_hash = metadata.get("pdf_sha256")
        if not isinstance(pdf_hash, str) or not HASH_RE.match(pdf_hash):
            _fail("PROFILE_MEASURED_HASH_INVALID")
    _validate_writer_config(config, pdf_hash, rygrad_tilladt=True)
    if not _text(config.get("persona_key_prefix")) or not _text(config.get("helpost_observation_kind")) \
            or "doedsgraense" not in config or "rygrad" not in metadata:
        _fail("PROFILE_WRITER_CONFIG_INVALID")


def _validate_relation_persona_profile(profile: dict[str, Any]) -> None:
    """7b L1b Task 20g: batchprofilen for relation_persona (skelet). Som rygradsprofilen (to basistællinger; antallet
    kommer af kørslen), men uden persona-/dødsgrænsefelter og uden `rygrad`: den bærer kun relationsprofilens navn
    (`rendition_metadata.relation_profile`, bundet i profil-sha'en). Writeren læser profilen fra elementets payload."""
    if set(profile) != CLASS_PROFILE_KEYS:
        _fail("PROFILE_KEYS_INVALID")
    if not _positive_int(profile["source_id"]) or not _text(profile["profile_id"]) \
            or not _text(profile["profile_version"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    if not isinstance(profile["raw_text_sha256"], str) or not HASH_RE.match(profile["raw_text_sha256"]):
        _fail("PROFILE_MEASURED_HASH_INVALID")
    if profile["expected_counts"] != {"person_creates": 0, "source_evidence": 0}:
        _fail("PROFILE_EXPECTED_COUNTS_INVALID")
    config = profile["writer_config"]
    _assert_collation_stable(config)
    metadata = config.get("rendition_metadata") if isinstance(config, dict) else None
    if not isinstance(metadata, dict):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    pdf_hash = None
    if config.get("rendition_kind") == "pdf_text_layer":
        pdf_hash = metadata.get("pdf_sha256")
        if not isinstance(pdf_hash, str) or not HASH_RE.match(pdf_hash):
            _fail("PROFILE_MEASURED_HASH_INVALID")
    _validate_writer_config(config, pdf_hash, relation_profile_tilladt=True)
    if "relation_profile" not in metadata or "persona_key_prefix" in config or "doedsgraense" in config:
        _fail("PROFILE_WRITER_CONFIG_INVALID")


def _validate_structure_profile(profile: dict[str, Any]) -> None:
    """7b L1a Task 11: strukturprofilen (S0) er data: slægt, rod, linjer og skema, plus skriverprofilen
    (`writer_config` = {writer_kind: structure, structure_profile_version}, uden rendition-nøgler).

    Selve strukturen valideres af manifestbyggerens `byg_structure_create`, så profilen og manifestet aldrig
    uenes om, hvad writeren accepterer."""
    if set(profile) != STRUCTURE_PROFILE_KEYS:
        _fail("PROFILE_KEYS_INVALID")
    if not _positive_int(profile["source_id"]) or not _text(profile["profile_id"]) \
            or not _text(profile["profile_version"]):
        _fail("PROFILE_FIELD_SET_INVALID")
    config = profile["writer_config"]
    if not isinstance(config, dict) or set(config) != STRUCTURE_WRITER_CONFIG_KEYS \
            or config["writer_kind"] != "structure" or config["structure_profile_version"] != profile["profile_version"]:
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    _assert_collation_stable(config)
    import build_import_manifest as bim  # lokal import: profilindlæsningen ellers uden manifestbyggeren
    struktur = profile["struktur"]
    if not isinstance(struktur, dict) or not isinstance(struktur.get("slaegt"), dict):
        _fail("PROFILE_STRUCTURE_INVALID")
    slug_sha = hashlib.sha256(str(struktur["slaegt"].get("slug")).encode("utf-8")).hexdigest()
    try:
        bim.byg_structure_create(
            {"noegle": {"source_id": profile["source_id"], "slug_sha256": slug_sha},
             "dependency_class": "structure_create", "grundlag": struktur},
            None, {"source_id": profile["source_id"]})
    except bim.ManifestFejl:
        _fail("PROFILE_STRUCTURE_INVALID")


OMSKRIV_STAVEVARIANTER = "stop-omskriv-stavevarianter"
FRASORTER_UKENDTE_TILSTANDE = ("stop-frasorter-ukendt-praedikat", OMSKRIV_STAVEVARIANTER)


def laes_afvisningsregel(profile: dict) -> tuple[str | None, dict[str, str] | None]:
    """Returnér tilstand og en valideret stavevarianttabel fra forslagsprofilen."""
    regel = profile.get("afvisningsregel")
    if regel is None:
        return None, None
    if not isinstance(regel, dict) or regel.get("tilstand") not in ("stop", *FRASORTER_UKENDTE_TILSTANDE):
        _fail("AFVISNINGSREGEL_UKENDT")
    tilstand = regel["tilstand"]
    if tilstand != OMSKRIV_STAVEVARIANTER:
        return tilstand, None

    from evidence_extract import ExtractionError, predicate_kind

    code = "AFVISNINGSREGEL_STAVEVARIANTER_UGYLDIGE"
    tabel = regel.get("praedikat_stavevarianter")
    if not isinstance(tabel, dict):
        _fail(code)
    for variant, praedikat in tabel.items():
        if not _text(variant) or not _text(praedikat) or praedikat in tabel:
            _fail(code)
        try:
            predicate_kind(variant)
        except ExtractionError:
            pass
        else:
            _fail(code)
        try:
            predicate_kind(praedikat)
        except ExtractionError:
            raise ProfileError(code) from None
    return tilstand, tabel


def _validate_proposal_profile(profile: dict[str, Any]) -> None:
    config = profile.get("writer_config")
    if not isinstance(config, dict) or config.get("schema_version") != "interpretation-proposal-manifest-v1" \
            or not _text(profile.get("profile_id")) or not _text(profile.get("profile_version")) \
            or not _positive_int(profile.get("source_id")):
        _fail("PROFILE_FIELD_SET_INVALID")
    metadata = config.get("rendition_metadata")
    if not isinstance(metadata, dict) or metadata.get("edition") != profile.get("edition"):
        _fail("PROFILE_WRITER_CONFIG_INVALID")
    _assert_collation_stable(config)
    _validate_writer_config(config, metadata.get("pdf_sha256"), proposal=True)
    laes_afvisningsregel(profile)


def load_profile(path: Path, *, allow_proposal: bool = False) -> dict[str, Any]:
    try:
        profile = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        _fail("PROFILE_UNREADABLE")
    _assert_no_placeholder(profile)
    if not isinstance(profile, dict):
        _fail("PROFILE_FIELD_SET_INVALID")
    if profile.get("profile_schema_version") == PROFILE_SCHEMA_VERSION:
        _validate_source_evidence_profile(profile)
    elif profile.get("profile_schema_version") == LEGACY_PROFILE_SCHEMA_VERSION:
        _validate_legacy_migration_profile(profile)
    elif profile.get("profile_schema_version") == CLAUSE_PROFILE_SCHEMA_VERSION:
        _validate_clause_evidence_profile(profile)
    elif profile.get("profile_schema_version") == CLAUSE_REVISION_PROFILE_SCHEMA_VERSION:
        _validate_clause_evidence_profile(profile, "clause_revisions")
    elif profile.get("profile_schema_version") == SOURCE_TEXT_REVISION_PROFILE_SCHEMA_VERSION:
        _validate_source_text_revision_profile(profile)
    elif profile.get("profile_schema_version") in CLASS_PROFILES:
        _validate_class_profile(profile, CLASS_PROFILES[profile["profile_schema_version"]])
    elif profile.get("profile_schema_version") == STRUCTURE_PROFILE_SCHEMA_VERSION:
        _validate_structure_profile(profile)
    elif profile.get("profile_schema_version") == RYGRAD_PROFILE_SCHEMA_VERSION:
        _validate_rygrad_profile(profile)
    elif profile.get("profile_schema_version") == RELATION_PERSONA_PROFILE_SCHEMA_VERSION:
        _validate_relation_persona_profile(profile)
    elif allow_proposal and "profile_schema_version" not in profile \
            and profile.get("operation") == "interpretation_proposal":
        _validate_proposal_profile(profile)
    else:
        _fail("PROFILE_FIELD_SET_INVALID")
    profile["profile_sha256"] = canonical_json_sha256(profile["writer_config"])
    return profile


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--profile", required=True)
    args = parser.parse_args()
    profile = load_profile(Path(args.profile))
    print(json.dumps({
        "source_id": profile["source_id"],
        "profile_id": profile["profile_id"],
        "profile_version": profile["profile_version"],
        "profile_sha256": profile["profile_sha256"],
        "expected_counts": profile["expected_counts"],
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

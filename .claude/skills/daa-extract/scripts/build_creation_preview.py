#!/usr/bin/env python3
"""Byg S4-preview for kildebundne overskrifter og record-placeringer.

Rent Python: ingen database, intet netværk og ingen model. Producenten binder den
generelle segmentering, header-scanningen og kildeevidensens record-nøgler til det
lukkede previewformat, som build_import_manifest.py validerer.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_header_manifest as header_manifest  # noqa: E402
import build_import_manifest as import_manifest  # noqa: E402
import build_source_evidence_manifest as source_evidence  # noqa: E402
import reimport_profile  # noqa: E402
import segment  # noqa: E402


ART = "gennemsyn"
LEVELS = ("linje", "slaegtled", "kuld", "aegteskab")


class PreviewError(ValueError):
    def __init__(self, code: str, detail: str = ""):
        self.code = code
        super().__init__(f"{code}: {detail}" if detail else code)


def _fail(code: str, detail: str = "") -> None:
    raise PreviewError(code, detail)


def _text(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def _line_to_slug(structure_profiles: Any, source_id: int) -> dict[str, str]:
    if not isinstance(structure_profiles, list) or not structure_profiles:
        _fail("CREATION_PREVIEW_STRUCTURE_INVALID")
    result: dict[str, str] = {}
    for index, profile in enumerate(structure_profiles):
        if not isinstance(profile, dict) or profile.get("source_id") != source_id:
            _fail("CREATION_PREVIEW_STRUCTURE_INVALID", f"strukturprofiler[{index}].source_id")
        try:
            structure = profile["struktur"]
            slug = structure["slaegt"]["slug"]
            lines = structure["linjer"]
        except (KeyError, TypeError):
            _fail("CREATION_PREVIEW_STRUCTURE_INVALID", f"strukturprofiler[{index}]")
        if not _text(slug) or not isinstance(lines, list) or not lines:
            _fail("CREATION_PREVIEW_STRUCTURE_INVALID", f"strukturprofiler[{index}]")
        for line in lines:
            code = line.get("kode") if isinstance(line, dict) else None
            if not _text(code):
                _fail("CREATION_PREVIEW_STRUCTURE_INVALID", f"strukturprofiler[{index}].linjer")
            if code in result:
                _fail("CREATION_PREVIEW_STRUCTURE_AMBIGUOUS", code)
            result[code] = slug
    return result


def _source_keys(source_manifest: Any, *, source_id: int, rendition_sha: str) -> list[str]:
    if not isinstance(source_manifest, dict) or not isinstance(source_manifest.get("operations"), list):
        _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_INVALID")
    source = source_manifest.get("source")
    if not isinstance(source, dict) or source.get("id") != source_id:
        _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH", "source_id")
    operations = []
    for index, operation in enumerate(source_manifest["operations"]):
        if not isinstance(operation, dict) or operation.get("dependency_class") != "source_evidence" \
                or not _text(operation.get("source_record_key")):
            _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_INVALID", f"operations[{index}]")
        if operation.get("rendition_content_sha256") != rendition_sha:
            _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH", f"operations[{index}].rendition")
        span = operation.get("source_span")
        if not isinstance(span, dict) or isinstance(span.get("char_from"), bool) \
                or not isinstance(span.get("char_from"), int):
            _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_INVALID", f"operations[{index}].source_span")
        operations.append(operation)
    operations.sort(key=lambda operation: (operation["source_span"]["char_from"],
                                            operation["source_record_key"]))
    keys = [operation["source_record_key"] for operation in operations]
    if len(keys) != len(set(keys)):
        _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_INVALID", "record-nøglen står to gange")
    return keys


def _post_keys(posts: Any, evidence_keys: list[str]) -> list[tuple[dict, str]]:
    if not isinstance(posts, list) or len(posts) != len(evidence_keys):
        _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH")
    result = []
    for index, (post, key) in enumerate(zip(posts, evidence_keys)):
        if not isinstance(post, dict):
            _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH", f"posts[{index}]")
        if post.get("postklasse") == source_evidence.UNUMMERERET_ART:
            if not source_evidence.er_unummereret_record_key(key):
                _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH", f"posts[{index}]")
        else:
            try:
                expected = source_evidence.record_key_of(post)
            except source_evidence.ManifestError:
                _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH", f"posts[{index}]")
            if key != expected:
                _fail("CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH", f"posts[{index}]")
        result.append((post, key))
    return result


def _header_element(header: dict, *, run_key: str, rendition_sha: str) -> dict:
    clean = {key: copy.deepcopy(value) for key, value in header.items() if key != "parsed"}
    return {
        "noegle": {"rule_version": run_key, "char_from": clean["char_from"]},
        "dependency_class": "header_evidence",
        "grundlag": {
            "run_key": run_key,
            "rendition_content_sha256": rendition_sha,
            "header": clean,
        },
    }


def _placement_element(post: dict, key: str, scanned: dict, *, slug: str, run_key: str) -> dict:
    active = scanned["active"]
    line_header = active.get("linje")
    generation_header = active.get("slaegtled")
    if not isinstance(line_header, dict) or not isinstance(generation_header, dict):
        _fail("CREATION_PREVIEW_PLACEMENT_AMBIGUOUS", key)
    line = line_header.get("parsed", {}).get("roman")
    generation_local = generation_header.get("parsed", {}).get("ordinal")
    generation_global = generation_header.get("parsed", {}).get("gennem")
    if not _text(line) or isinstance(generation_local, bool) or not isinstance(generation_local, int) \
            or not _text(post.get("linje")) or not _text(post.get("slaegtled")) \
            or isinstance(post.get("slaegtled_lokal"), bool) or not isinstance(post.get("slaegtled_lokal"), int):
        _fail("CREATION_PREVIEW_PLACEMENT_AMBIGUOUS", key)
    if (post["linje"], post["slaegtled_lokal"], post.get("slaegtled_gennem")) \
            != (line, generation_local, generation_global):
        _fail("CREATION_PREVIEW_PLACEMENT_AMBIGUOUS", key)
    if scanned.get("nr_label") != post.get("nr_label"):
        _fail("CREATION_PREVIEW_PLACEMENT_AMBIGUOUS", key)
    header_ids = {level: active[level]["element_id"] for level in LEVELS if level in active}
    line_id = header_ids.get("linje")
    if not _text(line_id) or not line_id.startswith("header:"):
        _fail("CREATION_PREVIEW_PLACEMENT_AMBIGUOUS", key)
    try:
        header_char_from = int(line_id.split(":", 1)[1])
    except ValueError:
        _fail("CREATION_PREVIEW_PLACEMENT_AMBIGUOUS", key)
    kuld = active.get("kuld", {}).get("parsed", {}).get("kuld")
    ground = {
        "source_record_key": key,
        "slaegt_slug": slug,
        "entry_code": line,
        "printed_number": post["nr_label"],
        "generation_local": generation_local,
        "generation_global": generation_global,
        "generation_label_raw": generation_header["parsed"].get("label_raw"),
        "kuld_label": kuld,
        "section_path": [header_ids[level] for level in LEVELS if level in header_ids],
        "header_run_key": run_key,
        "header_char_from": header_char_from,
    }
    return {
        "noegle": {"record_key": key, "klasse": "record_placement"},
        "art": ART,
        "dependency_class": "record_placement",
        "grundlag": ground,
    }


def build_preview(*, rendition_bytes: bytes, segment_profile: dict[str, Any], posts: Any,
                  source_evidence_manifest: Any, header_profile: dict[str, Any],
                  structure_profiles: Any) -> dict[str, Any]:
    if not isinstance(rendition_bytes, bytes) or not isinstance(segment_profile, dict) \
            or not isinstance(header_profile, dict):
        _fail("CREATION_PREVIEW_INPUT_INVALID")
    try:
        header_spec = header_profile["header_profile"]
        run_key = header_spec["run_key"]
        entry_codes = header_spec["entry_codes"]
    except (KeyError, TypeError):
        _fail("CREATION_PREVIEW_INPUT_INVALID", "header_profile")
    if not _text(run_key) or not isinstance(entry_codes, list) or not entry_codes \
            or not all(_text(code) for code in entry_codes):
        _fail("CREATION_PREVIEW_INPUT_INVALID", "header_profile")
    source_id = header_profile.get("source_id")
    if isinstance(source_id, bool) or not isinstance(source_id, int) or source_id < 1:
        _fail("CREATION_PREVIEW_INPUT_INVALID", "source_id")
    rendition_sha = hashlib.sha256(rendition_bytes).hexdigest()
    if header_profile.get("raw_text_sha256") != rendition_sha:
        _fail("CREATION_PREVIEW_RENDITION_SHA_MISMATCH")

    line_to_slug = _line_to_slug(structure_profiles, source_id)
    if set(entry_codes) != set(line_to_slug):
        _fail("CREATION_PREVIEW_STRUCTURE_AMBIGUOUS", "entry_codes")
    evidence_keys = _source_keys(source_evidence_manifest, source_id=source_id, rendition_sha=rendition_sha)
    keyed_posts = _post_keys(posts, evidence_keys)

    try:
        text = rendition_bytes.decode("utf-8")
    except UnicodeDecodeError:
        _fail("CREATION_PREVIEW_INPUT_INVALID", "renditionen er ikke UTF-8")
    headers, scanned_posts, _ranges = header_manifest.scan_generel(text, segment_profile)
    numbered = [(post, key) for post, key in keyed_posts
                if post.get("postklasse") != source_evidence.UNUMMERERET_ART]
    if len(numbered) != len(scanned_posts):
        _fail("CREATION_PREVIEW_PLACEMENT_AMBIGUOUS", "posttællingen afviger")

    header_elements = [_header_element(header, run_key=run_key, rendition_sha=rendition_sha)
                       for header in sorted(headers, key=lambda item: (item["char_from"], item["kind"]))]
    placement_elements = []
    for (post, key), scanned in zip(numbered, scanned_posts):
        line = post.get("linje")
        if line not in line_to_slug or line not in entry_codes:
            _fail("CREATION_PREVIEW_PLACEMENT_AMBIGUOUS", key)
        placement_elements.append(_placement_element(
            post, key, scanned, slug=line_to_slug[line], run_key=run_key))
    placement_elements.sort(key=lambda item: item["grundlag"]["source_record_key"])

    return {
        "schema_version": import_manifest.PREVIEW_SCHEMA_VERSION,
        "elementer": [*header_elements, *placement_elements],
    }


def preview_bytes(preview: dict[str, Any]) -> bytes:
    return (json.dumps(preview, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode("utf-8")


def _read_json(path: str) -> Any:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--rendition-text", required=True)
    parser.add_argument("--posts", required=True)
    parser.add_argument("--source-evidence-manifest", required=True)
    parser.add_argument("--header-profile", required=True)
    parser.add_argument("--structure-profile", action="append", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    output = Path(args.output)
    if output.exists():
        _fail("CREATION_PREVIEW_OUTPUT_EXISTS")
    header_profile = reimport_profile.load_profile(Path(args.header_profile))
    header_spec = header_profile["header_profile"]
    grammar = header_spec["grammar"]
    segment_profile = segment.UDGAVE_PROFILER.get(grammar)
    if segment_profile is None:
        _fail("CREATION_PREVIEW_SEGMENT_PROFILE_UNKNOWN")
    structure_profiles = [reimport_profile.load_profile(Path(path)) for path in args.structure_profile]
    preview = build_preview(
        rendition_bytes=Path(args.rendition_text).read_bytes(),
        segment_profile=segment_profile,
        posts=_read_json(args.posts),
        source_evidence_manifest=_read_json(args.source_evidence_manifest),
        header_profile=header_profile,
        structure_profiles=structure_profiles,
    )
    output.write_bytes(preview_bytes(preview))
    counts = {
        "header_elements": sum(e["dependency_class"] == "header_evidence" for e in preview["elementer"]),
        "placements": sum(e["dependency_class"] == "record_placement" for e in preview["elementer"]),
        "stops": 0,
    }
    print(json.dumps(counts, sort_keys=True, separators=(",", ":")))


if __name__ == "__main__":
    try:
        main()
    except (PreviewError, reimport_profile.ProfileError) as error:
        print(str(error), file=sys.stderr)
        raise SystemExit(2)

#!/usr/bin/env python3
"""Reproducér renditionen for én udgaveprofil og bevis segmenteringsparitet.

Fail-closed: PDF-SHA, rå-tekst-SHA og mængden af lokal_id skal alle matche
profilen og det eksisterende segmenteringsartefakt, ellers stopper fasen.
Læser aldrig andet end `linje` og `nr_label` fra baseline-artefaktet, så der
aldrig passerer navne gennem dette trin (spec §7).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path
from typing import Any

import build_source_evidence_manifest as manifest_builder
from reimport_profile import load_profile

SCRIPT_DIR = Path(__file__).resolve().parent


class RenditionError(ValueError):
    pass


def _fail(code: str) -> None:
    raise RenditionError(code)


def verify_pdf(pdf_bytes: bytes, profile: dict[str, Any]) -> str:
    digest = hashlib.sha256(pdf_bytes).hexdigest()
    if digest != profile["pdf_sha256"]:
        _fail("SOURCE_EVIDENCE_PDF_SHA_MISMATCH")
    return digest


def verify_rendition(rendition_bytes: bytes, profile: dict[str, Any]) -> str:
    digest = hashlib.sha256(rendition_bytes).hexdigest()
    if digest != profile["raw_text_sha256"]:
        _fail("SOURCE_EVIDENCE_RENDITION_SHA_MISMATCH")
    return digest


def baseline_lokal_ids(directory: Path) -> list[str]:
    ids: list[str] = []
    for path in sorted(Path(directory).glob("*.json")):
        row = json.loads(path.read_text(encoding="utf-8"))
        linje, nr_label = row.get("linje"), row.get("nr_label")
        if not isinstance(linje, str) or not linje \
                or not isinstance(nr_label, str) or not nr_label:
            _fail("SOURCE_EVIDENCE_BASELINE_INVALID")
        ids.append(f"{linje}.{nr_label}")
    if not ids or len(ids) != len(set(ids)):
        _fail("SOURCE_EVIDENCE_BASELINE_INVALID")
    return sorted(ids)


def _structural_ids(posts: Any) -> list[str]:
    if not isinstance(posts, list) or not posts:
        _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
    produced: list[str] = []
    for post in posts:
        if not isinstance(post, dict):
            _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
        linje, nr_label = post.get("linje"), post.get("nr_label")
        if not isinstance(linje, str) or not linje \
                or not isinstance(nr_label, str) or not nr_label:
            _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
        produced.append(f"{linje}.{nr_label}")
    return produced


SIDEMARKOER_RE = re.compile(r"^### PAGE (\d+) ###$", re.M)


def parse_sider(spec: Any) -> list[int]:
    """`"21-23,44,370-384"` → de absolutte sider i stigende, entydig orden (ingen tavse rettelser)."""
    if not isinstance(spec, str) or not spec:
        _fail("SOURCE_EVIDENCE_PAGE_INVALID")
    pages: list[int] = []
    for part in spec.split(","):
        match = re.fullmatch(r"(\d{1,6})(?:-(\d{1,6}))?", part)
        if match is None:
            _fail("SOURCE_EVIDENCE_PAGE_INVALID")
        first = int(match.group(1))
        last = int(match.group(2)) if match.group(2) else first
        if first < 1 or last < first or (pages and first <= pages[-1]):
            _fail("SOURCE_EVIDENCE_PAGE_INVALID")
        pages.extend(range(first, last + 1))
    return pages


def profile_pages(profile: dict[str, Any]) -> list[int]:
    """Profilens sider: `pdftotext_args.pages` (r2, ikke sammenhængende) eller første..sidste (v1); en korrekturlæst OCR-tekst har
    dem i `rendition_metadata.pages`."""
    if "pdftotext_args" not in profile:
        return list(profile["writer_config"]["rendition_metadata"]["pages"])
    args = profile["pdftotext_args"]
    if "pages" in args:
        return list(args["pages"])
    return list(range(args["first_page"], args["last_page"] + 1))


def check_page_markers(rendition_bytes: bytes, pages: list[int]) -> None:
    """Renditionens `### PAGE n ###`-markører skal være præcis profilens sider, i orden."""
    found = [int(n) for n in SIDEMARKOER_RE.findall(rendition_bytes.decode("utf-8"))]
    if found != list(pages):
        _fail("SOURCE_EVIDENCE_PAGES_MISMATCH")


def restrict_to_pages(text: str, pages: list[int]) -> str:
    """De navngivne siders blokke (inkl. markør) i renditionens rækkefølge; en side, der mangler, stopper."""
    blocks: dict[int, str] = {}
    parts = re.split(r"(?m)^(?=### PAGE \d+ ###$)", text)
    for part in parts:
        match = SIDEMARKOER_RE.match(part)
        if match:
            blocks[int(match.group(1))] = part
    if any(page not in blocks for page in pages):
        _fail("SOURCE_EVIDENCE_PAGES_MISMATCH")
    wanted = set(pages)
    return "".join(block for page, block in blocks.items() if page in wanted)


def baseline_ids_from_file(path: Path) -> list[str]:
    """Facit som navnefri JSON-liste af lokal_id'er (`VI.1` …); bruges, hvor der ingen baseline-mappe er."""
    try:
        ids = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        _fail("SOURCE_EVIDENCE_BASELINE_INVALID")
    if not isinstance(ids, list) or not ids or not all(isinstance(i, str) and i for i in ids) \
            or len(ids) != len(set(ids)):
        _fail("SOURCE_EVIDENCE_BASELINE_INVALID")
    return sorted(ids)


def _pages_of_post(post: dict[str, Any]) -> range:
    sider = post.get("sider")
    match = re.fullmatch(r"(\d{1,6})(?:-(\d{1,6}))?", sider) if isinstance(sider, str) else None
    if match is None:
        _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
    first = int(match.group(1))
    last = int(match.group(2)) if match.group(2) else first
    return range(first, last + 1)


def segment_parity(posts: Any, baseline_ids: list[str], expected_count: int, *,
                   udgave: str | None = None, sider: list[int] | None = None) -> list[str]:
    """Segmenteringens poster mod facit.

    Uden `udgave`/`sider` som før (v1). Med `udgave` (generel profil, fx 2018-20-r2) tælles de
    unummererede poster med i `expected_count`, men indgår ikke i id-sammenligningen (de har ingen
    trykt adresse); hver skal have et retningsbestemt nummereret anker og en egen ordinal. Med
    `sider` skal alle posters sider ligge inden for listen."""
    if udgave is None:
        posts_numbered = posts
        unnumbered: list[dict[str, Any]] = []
    else:
        if not isinstance(posts, list):
            _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
        posts_numbered = [p for p in posts if isinstance(p, dict) and p.get("postklasse") != "unummereret"]
        unnumbered = [p for p in posts if isinstance(p, dict) and p.get("postklasse") == "unummereret"]
        if len(posts_numbered) + len(unnumbered) != len(posts):
            _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
    produced = _structural_ids(posts_numbered)
    total = len(produced) + len(unnumbered)
    if len(produced) != len(set(produced)) or total != expected_count \
            or set(produced) != set(baseline_ids):
        _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
    ankre: set[tuple[str, str, int]] = set()
    for post in unnumbered:
        try:
            retning, anker = manifest_builder.unummereret_lokal_anker(post)
        except manifest_builder.ManifestError:
            _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
        ordinal = post.get("unummereret_nr")
        if anker not in produced \
                or isinstance(ordinal, bool) or not isinstance(ordinal, int) or ordinal < 1 \
                or (retning, anker, ordinal) in ankre:
            _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
        ankre.add((retning, anker, ordinal))
    if sider is not None:
        allowed = set(sider)
        if any(not set(_pages_of_post(post)) <= allowed for post in posts_numbered + unnumbered):
            _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
    return sorted(set(produced))


def segment_digest(posts: Any, profile: dict[str, Any]) -> dict[str, Any]:
    rows = []
    for post in posts:
        linje, nr_label = post.get("linje"), post.get("nr_label")
        text = post.get("raw_text")
        if not isinstance(text, str) or not text:
            _fail("SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH")
        if post.get("postklasse") == "unummereret":
            # Unummereret post (r2): den deterministiske nøgle, samme som i manifestet.
            record_key = manifest_builder.record_key_of(
                post, source_id=profile.get("source_id"),
                rendition_key=(profile.get("writer_config") or {}).get("rendition_key"))
        else:
            record_key = f"{linje}-{nr_label}"
        rows.append({
            "record_key": record_key,
            "verbatim_sha256": hashlib.sha256(text.encode("utf-8")).hexdigest(),
        })
    rows.sort(key=lambda row: row["record_key"])
    digest = {
        "digest_schema_version": "source-evidence-segment-digest-v1",
        "segment_version": profile["segment_version"],
        "raw_text_sha256": profile["raw_text_sha256"],
        "posts": rows,
    }
    digest["digest_sha256"] = hashlib.sha256(json.dumps(
        digest, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")).hexdigest()
    return digest


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--profile", required=True)
    parser.add_argument("--pdf", required=True)
    parser.add_argument("--baseline-dir", default="work/extracted-2026-06-18")
    parser.add_argument("--baseline-ids",
                        help="JSON-liste af lokal_id'er som facit i stedet for --baseline-dir (r2: ingen "
                             "baseline-mappe)")
    parser.add_argument("--udgave", help="segmentprofil (fx 2018-20-r2); udeladt = v1's segment.py")
    parser.add_argument("--sider", help="de sider, der segmenteres, fx 370-384 (kræves med --udgave); "
                                        "resten af renditionen er indledning, heraldik, segl og noter")
    parser.add_argument("--output-dir", required=True)
    args = parser.parse_args()
    if args.udgave is not None and (args.sider is None or args.baseline_ids is None):
        parser.error("--udgave kræver --sider og --baseline-ids")

    profile = load_profile(Path(args.profile))
    output_dir = Path(args.output_dir)
    if output_dir.exists():
        _fail("SOURCE_EVIDENCE_OUTPUT_EXISTS")
    verify_pdf(Path(args.pdf).read_bytes(), profile)

    version = subprocess.run(["pdftotext", "-v"], capture_output=True, text=True).stderr
    expected_version = profile["writer_config"]["rendition_metadata"]["pdftotext_version"]
    if expected_version not in version:
        _fail("SOURCE_EVIDENCE_PDFTOTEXT_VERSION_MISMATCH")

    pdftotext_args = profile["pdftotext_args"]
    pdf_path = str(Path(args.pdf).resolve())
    if "pages" in pdftotext_args:
        # r2: ikke-sammenhængende sider; samme side-for-side-udtræk som v1, sat sammen i profilens orden.
        extracted_bytes = b"".join(
            subprocess.run([str(SCRIPT_DIR / "extract_text.sh"), pdf_path, str(page), str(page)],
                           capture_output=True, check=True).stdout
            for page in profile_pages(profile))
        check_page_markers(extracted_bytes, profile_pages(profile))
    else:
        extracted_bytes = subprocess.run(
            [str(SCRIPT_DIR / "extract_text.sh"), pdf_path,
             str(pdftotext_args["first_page"]), str(pdftotext_args["last_page"])],
            capture_output=True, check=True).stdout
    verify_rendition(extracted_bytes, profile)

    output_dir.mkdir(parents=True)
    rendition_path = output_dir / "rendition.txt"
    rendition_path.write_bytes(extracted_bytes)

    if args.udgave is None:
        segmented = subprocess.run(
            ["python3", str(SCRIPT_DIR / "segment.py"), str(rendition_path.resolve())],
            capture_output=True, check=True, cwd=SCRIPT_DIR)
        baseline, sider = baseline_lokal_ids(Path(args.baseline_dir)), None
    else:
        # Kun stamtavlesiderne segmenteres; spændene findes bagefter i hele renditionen (manifestbyggeren).
        sider = parse_sider(args.sider)
        stamtavle_path = output_dir / "stamtavle.txt"
        stamtavle_path.write_text(
            restrict_to_pages(extracted_bytes.decode("utf-8"), sider), encoding="utf-8")
        segmented = subprocess.run(
            ["python3", str(SCRIPT_DIR / "segment.py"), str(stamtavle_path.resolve()),
             "--udgave", args.udgave],
            capture_output=True, check=True, cwd=SCRIPT_DIR)
        baseline = baseline_ids_from_file(Path(args.baseline_ids))
    posts = json.loads(segmented.stdout.decode("utf-8"))
    (output_dir / "posts.json").write_bytes(segmented.stdout)

    ids = segment_parity(posts, baseline, profile["expected_counts"]["source_evidence"],
                         udgave=args.udgave, sider=sider)
    digest = segment_digest(posts, profile)
    (output_dir / "segment-digest.json").write_text(
        json.dumps(digest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(json.dumps({
        "raw_text_sha256": profile["raw_text_sha256"],
        "posts": len(ids),
        "segment_digest_sha256": digest["digest_sha256"],
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

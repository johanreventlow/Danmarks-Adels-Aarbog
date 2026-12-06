#!/usr/bin/env python3
"""Byg ét lukket, ikke-autoriserende source_evidence-manifest for én udgaveprofil.

Manifestets form er #153's lukkede gateway-kontrakt (apply_reimport_helpers.R,
validate_reimport_manifest): præcis manifest_content_sha256, source,
expected_counts og operations. Scriptet rører aldrig en database og
autoriserer aldrig en skrivning.

Ankring: segment.py:147 gemmer raw_text = norm(' '.join(lines)), så en post er
aldrig en litteral delstreng af pdftotext-outputtet. project_rendition bygger
derfor den samme normalisering over hele renditionen med et offset-kort tilbage
til den rå tekst, og posten skal findes som EKSAKT delstreng i den projektion.
Ingen fuzzy-match.
"""
from __future__ import annotations

import argparse
import bisect
import hashlib
import json
import re
import sys
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))

import segment
from reimport_profile import canonical_json_text, load_profile

SIDER_RE = re.compile(r"^(\d{1,6})(?:-(\d{1,6}))?$")
WHITESPACE_RE = re.compile(r"\s")
#: Slægtens slug i `slaegt-tekst:<slug>` (data fra en gitignoreret fil; aldrig en literal i koden).
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,62}$")
#: Helpostart (writer_config.helpost_observation_kind) → hvilken slags records manifestet må indeholde.
KATEGORI_PERSON_POST = "person_post"
KATEGORI_SLAEGT_TEKST = "slaegt_tekst"
UNUMMERERET_ART = "unummereret"


class ManifestError(ValueError):
    pass


def _fail(code: str) -> None:
    raise ManifestError(code)


def deterministic_uuid(text: str) -> str:
    """Python-spejl af `private.deterministic_uuid` (schema.sql): de første 16 bytes af SHA-256 over
    UTF-8-teksten, versionsnibble 5 og RFC 4122-variantbits. IKKE en RFC-konform uuid5 (SHA-1 over et
    namespace); skal give samme uuid som SQL-funktionen (testvektor beregnet i SQL i testen)."""
    raw = bytearray(hashlib.sha256(text.encode("utf-8")).digest()[:16])
    raw[6] = (raw[6] & 15) | 80
    raw[8] = (raw[8] & 63) | 128
    h = raw.hex()
    return f"{h[0:8]}-{h[8:12]}-{h[12:16]}-{h[16:20]}-{h[20:32]}"


def unummereret_noegle_input(*, source_id: Any, rendition_key: Any, ordinal: Any,
                             efter_record_key: Any = None, foer_record_key: Any = None) -> str:
    """Kanonisk JSON af fem navnefrie værdier, herunder ankerets retning."""
    ankerfelt = "foer_record_key" if foer_record_key is not None else "efter_record_key"
    anker = foer_record_key if foer_record_key is not None else efter_record_key
    if isinstance(source_id, bool) or not isinstance(source_id, int) or source_id < 1 \
            or not isinstance(rendition_key, str) or not rendition_key.strip() \
            or not isinstance(anker, str) or not anker.strip() \
            or (efter_record_key is not None and foer_record_key is not None) \
            or isinstance(ordinal, bool) or not isinstance(ordinal, int) or ordinal < 1:
        _fail("SOURCE_EVIDENCE_RECORD_KEY_INVALID")
    return canonical_json_text({
        "source_id": source_id, "rendition_key": rendition_key, "art": UNUMMERERET_ART,
        ankerfelt: anker, "ordinal": ordinal})


#: Nøgleformen for en unummereret post; samme mønster som private.record_key_uden_bognoegle i schema.sql.
UNUMMERERET_RECORD_KEY_RE = re.compile(r"^record-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")


def er_unummereret_record_key(record_key: Any) -> bool:
    """Har nøglen den unummererede posts form? Manifestbyggeren bruger den til at nægte placering af en sådan post
    (projektejeren 4/12: de unummererede poster placeres ikke i L1a, men bliver kort i L2)."""
    return isinstance(record_key, str) and UNUMMERERET_RECORD_KEY_RE.fullmatch(record_key) is not None


def unummereret_record_key(*, source_id: Any, rendition_key: Any, ordinal: Any,
                           efter_record_key: Any = None, foer_record_key: Any = None) -> str:
    """`record-<uuid>`: samme nøgle ved hver kørsel, ingen navne i nøglen. Genkendes af
    `private.record_key_uden_bognoegle`, så den ikke vises som citatetiket."""
    return "record-" + deterministic_uuid(unummereret_noegle_input(
        source_id=source_id, rendition_key=rendition_key, efter_record_key=efter_record_key,
        foer_record_key=foer_record_key,
        ordinal=ordinal))


def unummereret_lokal_anker(post: dict[str, Any]) -> tuple[str, str]:
    felter = [retning for retning in ("efter", "foer") if f"{retning}_lokal_id" in post]
    if len(felter) != 1:
        _fail("SOURCE_EVIDENCE_RECORD_KEY_INVALID")
    retning, = felter
    anker = post[f"{retning}_lokal_id"]
    if not isinstance(anker, str) or not anker.strip():
        _fail("SOURCE_EVIDENCE_RECORD_KEY_INVALID")
    return retning, anker


def _project_line(line: str, base: int) -> tuple[list[str], list[int]]:
    chars: list[str] = []
    offsets: list[int] = []
    pending_space = False
    for index, char in enumerate(line):
        if WHITESPACE_RE.match(char):
            if chars:
                pending_space = True
            continue
        if pending_space:
            chars.append(" ")
            offsets.append(base + index)
            pending_space = False
        chars.append(char)
        offsets.append(base + index)
    return chars, offsets


def project_rendition(text: str, noise_rule: str = "anywhere", noise_re: Any = None,
                      page_header_re: Any = None) -> tuple[str, list[int]]:
    """Samme linjeregler som segment._segment_2018_20: PAGE-, blanke og
    NOISE-linjer springes over, øvrige linjer strippes og samles med ét
    mellemrum. `noise_rule` følger segmentprofilen; default er v1, som de
    eksisterende manifester er bygget med. `noise_re`/`page_header_re` er segmentprofilens egne
    matchere (r2: SIDEHOVED_GENEREL_RE); udeladt = segment.NOISE_RE som i v1."""
    chars: list[str] = []
    offsets: list[int] = []
    cursor = 0
    lines = text.split("\n")
    matcher = noise_re if noise_re is not None else segment.NOISE_RE
    for index, line in enumerate(lines):
        base = cursor
        cursor += len(line) + 1
        if segment.PAGE_RE.match(line) or not line.strip() \
                or segment.is_noise(lines, index, noise_rule, matcher, page_header_re):
            continue
        line_chars, line_offsets = _project_line(line, base)
        if not line_chars:
            continue
        if chars:
            chars.append(" ")
            offsets.append(base)
        chars.extend(line_chars)
        offsets.extend(line_offsets)
    return "".join(chars), offsets


def _page_markers(text: str) -> tuple[list[int], list[int]]:
    """Tegnoffset og sidetal for hver `### PAGE n ###`-linje i renditionen (i tekstrækkefølge)."""
    offsets: list[int] = []
    pages: list[int] = []
    cursor = 0
    for line in text.split("\n"):
        match = segment.PAGE_RE.match(line)
        if match:
            offsets.append(cursor)
            pages.append(int(match.group(1)))
        cursor += len(line) + 1
    return offsets, pages


def _page_at(markers: tuple[list[int], list[int]], position: int) -> int | None:
    """Siden for et tegnoffset: den sidste sidemarkør før det (None hvis der ingen er)."""
    index = bisect.bisect_right(markers[0], position) - 1
    return markers[1][index] if index >= 0 else None


def pages_from_sider(sider: Any) -> tuple[int, int]:
    if not isinstance(sider, str):
        _fail("SOURCE_EVIDENCE_PAGE_INVALID")
    match = SIDER_RE.match(sider)
    if match is None:
        _fail("SOURCE_EVIDENCE_PAGE_INVALID")
    page_from = int(match.group(1))
    page_to = int(match.group(2)) if match.group(2) else page_from
    if page_from < 1 or page_to < page_from:
        _fail("SOURCE_EVIDENCE_PAGE_INVALID")
    return page_from, page_to


def record_key_of(post: dict[str, Any], *, source_id: Any = None,
                  rendition_key: Any = None) -> str:
    """Samme nøgle som load_helpers.R:153 (linje + '-' + nr_label) for nummererede poster.

    En unummereret post (`postklasse == 'unummereret'`) har ingen trykt adresse; dens nøgle er
    `record-<uuid>` af de navnefrie værdier (kilde, rendition, art, retningsbestemt anker, ordinal) og kræver
    derfor `source_id` og `rendition_key`."""
    if post.get("postklasse") == UNUMMERERET_ART:
        retning, anker = unummereret_lokal_anker(post)
        # lokal_id er `linje.nr_label`; record_key er `linje-nr_label` (load_helpers.R:153).
        return unummereret_record_key(
            source_id=source_id, rendition_key=rendition_key,
            ordinal=post.get("unummereret_nr"), **{f"{retning}_record_key": anker.replace(".", "-", 1)})
    linje, nr_label = post.get("linje"), post.get("nr_label")
    if not isinstance(linje, str) or not linje \
            or not isinstance(nr_label, str) or not nr_label:
        _fail("SOURCE_EVIDENCE_RECORD_KEY_INVALID")
    return f"{linje}-{nr_label}"


def projection_args(profile: dict[str, Any]) -> tuple[str, Any, Any]:
    """Støjregel og matchere for projektionen: segmentprofilens (r2) eller v1's default. Offentlig: klausulbyggeren
    (`folded_projection@page_header`) projicerer med samme regel som S1."""
    name = profile.get("segment_profile")
    if name is None:
        return "anywhere", None, None
    spec = segment.UDGAVE_PROFILER.get(name)
    if not isinstance(name, str) or spec is None or "noise_rule" not in spec:
        _fail("SOURCE_EVIDENCE_SEGMENT_PROFILE_UNKNOWN")
    return spec["noise_rule"], spec.get("noise_re"), spec.get("page_header_re")


def _slaegt_units(slaegt_tekster: Any) -> list[dict[str, Any]]:
    if not isinstance(slaegt_tekster, list) or not slaegt_tekster:
        _fail("SOURCE_EVIDENCE_POSTS_INVALID")
    units = []
    for item in slaegt_tekster:
        if not isinstance(item, dict):
            _fail("SOURCE_EVIDENCE_POSTS_INVALID")
        slug = item.get("slaegt_slug")
        if not isinstance(slug, str) or not SLUG_RE.match(slug):
            _fail("SOURCE_EVIDENCE_RECORD_KEY_INVALID")
        units.append({"record_key": f"slaegt-tekst:{slug}", "raw_text": item.get("raw_text"),
                      "sider": item.get("sider"), "category": KATEGORI_SLAEGT_TEKST})
    return units


def _post_units(profile: dict[str, Any], posts: Any) -> list[dict[str, Any]]:
    if not isinstance(posts, list) or not posts:
        _fail("SOURCE_EVIDENCE_POSTS_INVALID")
    rendition_key = (profile.get("writer_config") or {}).get("rendition_key")
    units = []
    numbered_keys: set[str] = set()
    pending_anchor = []
    for index, post in enumerate(posts):
        if not isinstance(post, dict):
            _fail("SOURCE_EVIDENCE_POSTS_INVALID")
        record_key = record_key_of(post, source_id=profile["source_id"], rendition_key=rendition_key)
        if post.get("postklasse") == UNUMMERERET_ART:
            retning, anker = unummereret_lokal_anker(post)
            pending_anchor.append((index, retning, anker.replace(".", "-", 1)))
        else:
            numbered_keys.add(record_key)
        units.append({"record_key": record_key, "raw_text": post.get("raw_text"),
                      "sider": post.get("sider"), "category": KATEGORI_PERSON_POST})
    # En foranstillet post bindes til den umiddelbart følgende nummererede post.
    if any(anker not in numbered_keys or (retning == "foer" and
           (index + 1 == len(units) or units[index + 1]["record_key"] != anker))
           for index, retning, anker in pending_anchor):
        _fail("SOURCE_EVIDENCE_UNNUMBERED_ANCHOR_UNKNOWN")
    return units


def build_manifest(profile: dict[str, Any], rendition_bytes: bytes,
                   posts: Any, *, slaegt_tekster: Any = None) -> dict[str, Any]:
    """Ét lukket manifest pr. writerprofil (designvalg 11): profilens helpostart afgør kategorien.

    `person_post` (default; også v1): `posts` er stamtavleposterne, nummererede og unummererede.
    `slaegt_tekst`: `slaegt_tekster` er `[{slaegt_slug, raw_text, sider}]`, i renditionens rækkefølge;
    posts må ikke gives (og omvendt), så de to kategorier aldrig blandes i ét manifest."""
    rendition_sha = hashlib.sha256(rendition_bytes).hexdigest()
    if rendition_sha != profile["raw_text_sha256"]:
        _fail("SOURCE_EVIDENCE_RENDITION_SHA_MISMATCH")
    text = rendition_bytes.decode("utf-8")
    noise_rule, noise_re, page_header_re = projection_args(profile)
    projection, offsets = project_rendition(text, noise_rule, noise_re, page_header_re)

    kind = (profile.get("writer_config") or {}).get("helpost_observation_kind", KATEGORI_PERSON_POST)
    if kind == KATEGORI_SLAEGT_TEKST:
        if posts:
            _fail("SOURCE_EVIDENCE_CATEGORY_MISMATCH")
        units = _slaegt_units(slaegt_tekster)
    else:
        if slaegt_tekster:
            _fail("SOURCE_EVIDENCE_CATEGORY_MISMATCH")
        units = _post_units(profile, posts)

    operations: list[dict[str, Any]] = []
    seen: set[str] = set()
    cursor = 0
    page_markers = _page_markers(text) if profile.get("segment_profile") is not None else None
    for unit in units:
        record_key = unit["record_key"]
        if record_key in seen:
            _fail("SOURCE_EVIDENCE_RECORD_KEY_DUPLICATE")
        seen.add(record_key)
        verbatim = unit["raw_text"]
        if not isinstance(verbatim, str) or not verbatim:
            _fail("SOURCE_EVIDENCE_VERBATIM_TEXT_INVALID")
        start = projection.find(verbatim, cursor)
        if start < 0:
            _fail("SOURCE_EVIDENCE_SPAN_NOT_FOUND")
        end = start + len(verbatim)
        char_from = offsets[start]
        char_to = offsets[end - 1] + 1
        if char_from < 0 or char_to <= char_from:
            _fail("SOURCE_EVIDENCE_SPAN_OVERLAP")
        if project_rendition(text[char_from:char_to], noise_rule, noise_re,
                             page_header_re)[0] != verbatim:
            _fail("SOURCE_EVIDENCE_SPAN_ROUNDTRIP_MISMATCH")
        cursor = end
        page_from, page_to = pages_from_sider(unit["sider"])
        # r2 (segmentprofil givet): find() fremad kan ramme en tidligere forekomst af samme tekst, så spændets
        # faktiske sider (sidemarkørerne) krydstjekkes mod page_evidence. v1 er uændret (ingen krydstjek).
        if page_markers is not None \
                and (_page_at(page_markers, char_from), _page_at(page_markers, char_to - 1)) != (page_from, page_to):
            _fail("SOURCE_EVIDENCE_PAGE_MISMATCH")
        operations.append({
            "element_id": f"source-evidence:{record_key}",
            "dependency_class": "source_evidence",
            "source_record_key": record_key,
            "source_id": profile["source_id"],
            "category": unit["category"],
            "disposition": "retain_source_only",
            "rendition_content_sha256": rendition_sha,
            "source_span": {"char_from": char_from, "char_to": char_to},
            "page_evidence": {"page_from": page_from, "page_to": page_to},
            "verbatim_text": verbatim,
            "verbatim_sha256": hashlib.sha256(verbatim.encode("utf-8")).hexdigest(),
            "anchor_method": "deterministic-segment",
            "segment_version": profile["segment_version"],
        })

    if len(operations) != profile["expected_counts"]["source_evidence"]:
        _fail("SOURCE_EVIDENCE_COUNT_MISMATCH")

    manifest = {
        "source": {
            "id": profile["source_id"],
            "profile_id": profile["profile_id"],
            "profile_sha256": profile["profile_sha256"],
        },
        "expected_counts": {
            "source_evidence": len(operations),
            "person_creates": profile["expected_counts"]["person_creates"],
            "canonical_delta": 0,
        },
        "operations": sorted(
            operations,
            key=lambda op: (op["source_span"]["char_from"], op["element_id"])),
    }
    manifest["manifest_content_sha256"] = hashlib.sha256(json.dumps(
        manifest, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")).hexdigest()
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--profile", required=True)
    parser.add_argument("--rendition-text", required=True)
    parser.add_argument("--posts")
    parser.add_argument("--slaegt-tekster",
                        help="JSON [{slaegt_slug, raw_text, sider}] (gitignoreret fil); kun for en "
                             "slaegt_tekst-profil")
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    if (args.posts is None) == (args.slaegt_tekster is None):
        parser.error("angiv præcis én af --posts og --slaegt-tekster")
    output = Path(args.output)
    if output.exists():
        _fail("SOURCE_EVIDENCE_OUTPUT_EXISTS")
    profile = load_profile(Path(args.profile))
    manifest = build_manifest(
        profile,
        Path(args.rendition_text).read_bytes(),
        json.loads(Path(args.posts).read_text(encoding="utf-8")) if args.posts else [],
        slaegt_tekster=(json.loads(Path(args.slaegt_tekster).read_text(encoding="utf-8"))
                        if args.slaegt_tekster else None))
    output.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
                      encoding="utf-8")
    print(json.dumps({
        "manifest_content_sha256": manifest["manifest_content_sha256"],
        "manifest_bytes_sha256": hashlib.sha256(output.read_bytes()).hexdigest(),
        "source_evidence": len(manifest["operations"]),
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

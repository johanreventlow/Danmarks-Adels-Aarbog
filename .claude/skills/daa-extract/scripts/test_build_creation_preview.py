from __future__ import annotations

import copy
import hashlib
import importlib
import json
from pathlib import Path

import pytest

import build_import_manifest as bim
import segment
from afgoerelsespakke import SCHEMA_VERSION, input_sha256


SCRIPTS = Path(__file__).resolve().parent
PROFILES = SCRIPTS.parent / "references" / "reimport-profiles"
IMPORT_ID = "00000000-0000-4000-8000-000000000011"
RUN_KEY = "header-test-v1"
SLUG = "testslaegt-a"


def _modul():
    return importlib.import_module("build_creation_preview")


def _sha(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _fixture(*, med_unummereret: bool = True):
    text = "\n".join([
        "### PAGE 1 ###",
        "I",
        "Den opdigtede linje",
        "første slægtled",
        "1.  Testperson Alfa, opdigtet tekst.",
        "2.  Testperson Beta, opdigtet tekst.",
        "",
    ])
    rendition = text.encode("utf-8")
    profile = copy.copy(next(
        value for value in segment.UDGAVE_PROFILER.values()
        if value.get("segmenter") is segment._segment_stamtavle_generel
    ))
    profile["strukturklassifikationer"] = {}
    posts, report = segment.segmenter_stamtavle_generel(text.split("\n"), profile)
    assert report["poster"] == 2
    if med_unummereret:
        posts.append({
            "linje": "I", "nr": None, "nr_label": None, "kuld": None,
            "slaegtled": None, "slaegtled_lokal": None, "slaegtled_gennem": None,
            "postklasse": "unummereret", "efter_lokal_id": "I.2", "unummereret_nr": 1,
        })

    keys = ["I-1", "I-2"]
    if med_unummereret:
        keys.append("record-00000000-0000-5000-8000-000000000011")
    rendition_sha = hashlib.sha256(rendition).hexdigest()
    source_manifest = {
        "source": {"id": 77},
        "operations": [
            {"dependency_class": "source_evidence", "source_record_key": key,
             "rendition_content_sha256": rendition_sha,
             "source_span": {"char_from": index * 100, "char_to": index * 100 + 50}}
            for index, key in enumerate(keys)
        ]
    }
    header_profile = {
        "source_id": 77,
        "raw_text_sha256": rendition_sha,
        "header_profile": {
            "grammar": "syntetisk-r2",
            "entry_codes": ["I"],
            "run_key": RUN_KEY,
        },
    }
    structure_profiles = [{
        "source_id": 77,
        "struktur": {
            "slaegt": {"slug": SLUG},
            "linjer": [{"kode": "I"}],
        },
    }]
    return rendition, profile, posts, source_manifest, header_profile, structure_profiles


def _build_preview(**changes):
    values = list(_fixture())
    names = ("rendition_bytes", "segment_profile", "posts", "source_evidence_manifest",
             "header_profile", "structure_profiles")
    arguments = dict(zip(names, values))
    arguments.update(changes)
    return _modul().build_preview(**arguments)


def _profile(klasse: str, count: int) -> dict:
    profile_id = f"test-{klasse}-v1"
    return {
        "source_id": 77,
        "profile_id": profile_id,
        "profile_sha256": _sha(profile_id),
        "klasser": [klasse],
        "expected_counts": {
            "person_creates": 0,
            "source_evidence": 0,
            bim.TAELLING[klasse]: count,
        },
    }


def _package(elements: list[dict], profile: dict) -> dict:
    decisions = []
    for element in elements:
        if "art" in element:
            decisions.append({
                "noegle": element["noegle"],
                "art": element["art"],
                "valg": "ok",
                "input_sha256": input_sha256(element["art"], element["grundlag"]),
                "profile_id": profile["profile_id"],
                "begrundelse": "opdigtet begrundelse",
            })
    return {
        "schema_version": SCHEMA_VERSION,
        "import_key": "testimport-a",
        "profiles": [{"profile_id": profile["profile_id"],
                      "profile_sha256": profile["profile_sha256"]}],
        "runner_output": [],
        "afgoerelser": decisions,
    }


def test_preview_form_passer_til_byggeren():
    preview = _build_preview()
    by_class = {
        klasse: [e for e in preview["elementer"] if e["dependency_class"] == klasse]
        for klasse in ("header_evidence", "record_placement")
    }
    assert len(by_class["header_evidence"]) == 2
    assert len(by_class["record_placement"]) == 2

    for klasse, elements in by_class.items():
        profile = _profile(klasse, len(elements))
        subset = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elements}
        manifest = bim.build_manifest(
            _package(elements, profile), profile, subset, import_id=IMPORT_ID)
        assert len(manifest["operations"]) == len(elements)
        assert {operation["dependency_class"] for operation in manifest["operations"]} == {klasse}


def test_unummererede_faar_ingen_placering():
    preview = _build_preview()
    placements = [e for e in preview["elementer"] if e["dependency_class"] == "record_placement"]
    assert [e["grundlag"]["source_record_key"] for e in placements] == ["I-1", "I-2"]
    assert all(not e["grundlag"]["source_record_key"].startswith("record-") for e in placements)


def test_uklar_overskrift_stopper():
    rendition, profile, posts, source, header, structures = _fixture()
    posts[0]["slaegtled"] = None
    posts[0]["slaegtled_lokal"] = None
    with pytest.raises(_modul().PreviewError) as error:
        _modul().build_preview(
            rendition_bytes=rendition,
            segment_profile=profile,
            posts=posts,
            source_evidence_manifest=source,
            header_profile=header,
            structure_profiles=structures,
        )
    assert error.value.code == "CREATION_PREVIEW_PLACEMENT_AMBIGUOUS"


def test_kildens_source_id_skal_passe():
    rendition, profile, posts, source, header, structures = _fixture()
    source["source"]["id"] = 78
    with pytest.raises(_modul().PreviewError) as error:
        _modul().build_preview(
            rendition_bytes=rendition,
            segment_profile=profile,
            posts=posts,
            source_evidence_manifest=source,
            header_profile=header,
            structure_profiles=structures,
        )
    assert error.value.code == "CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH"


def test_kildeevidensens_rendition_skal_passe():
    rendition, profile, posts, source, header, structures = _fixture()
    source["operations"][0]["rendition_content_sha256"] = "0" * 64
    with pytest.raises(_modul().PreviewError) as error:
        _modul().build_preview(
            rendition_bytes=rendition,
            segment_profile=profile,
            posts=posts,
            source_evidence_manifest=source,
            header_profile=header,
            structure_profiles=structures,
        )
    assert error.value.code == "CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH"


def test_deterministisk():
    first = _build_preview()
    rendition, profile, posts, source, header, structures = _fixture()
    source["operations"].reverse()
    second = _modul().build_preview(
        rendition_bytes=rendition,
        segment_profile=profile,
        posts=posts,
        source_evidence_manifest=source,
        header_profile=header,
        structure_profiles=list(reversed(structures)),
    )
    assert _modul().preview_bytes(first) == _modul().preview_bytes(second)


def test_ingen_literaler():
    source = Path(_modul().__file__).read_text(encoding="utf-8").casefold()
    forbidden = set()
    for path in PROFILES.glob("ny-slaegt-struktur-*-v1.json"):
        profile = json.loads(path.read_text(encoding="utf-8"))
        forbidden.add(profile["struktur"]["slaegt"]["navn"].casefold())
        forbidden.add(profile["struktur"]["slaegt"]["slug"].casefold())
    for path in PROFILES.glob("*header-v1.json"):
        profile = json.loads(path.read_text(encoding="utf-8"))
        if profile.get("profile_schema_version") == "reimport-header-evidence-profile-v1":
            forbidden.add(profile["writer_config"]["rendition_metadata"]["edition"].casefold())
    assert forbidden
    assert all(value not in source for value in forbidden)

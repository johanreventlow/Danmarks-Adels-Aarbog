from __future__ import annotations

import hashlib
import importlib
import json
import subprocess
import sys
from pathlib import Path

import pytest

import build_header_manifest as bhm
import build_import_manifest as bim
import build_source_evidence_manifest as sem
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


def _source_manifest(rendition, grammar, posts):
    return sem.build_manifest({
        "source_id": 77,
        "profile_id": "test-source-v1",
        "profile_sha256": _sha("test-source-v1"),
        "raw_text_sha256": hashlib.sha256(rendition).hexdigest(),
        "segment_profile": grammar,
        "segment_version": "test-segment-v1",
        "writer_config": {"rendition_key": "test-rendition"},
        "expected_counts": {"source_evidence": len(posts), "person_creates": 0},
    }, rendition, posts)


def _fixture(*, antal_unummererede=1, slaegtled="første slægtled", mellemoverskrift=None, to_sider=False,
             klassifikationer=None, entry_codes=("I",), identisk_unummereret=False, fortsaettelse=()):
    foerste_post = "Testperson Alfa – opdigtet tekst."
    lines = [
        "### PAGE 1 ###",
        "I",
        "Den opdigtede linje",
        slaegtled,
        f"1.  {foerste_post}",
        *fortsaettelse,
    ]
    efterskrift = "Endvidere forekommer følgende:"
    if antal_unummererede:
        lines.append(efterskrift)
        lines.extend(foerste_post if identisk_unummereret and i == 0
                     else f"Testperson Udennummer {i} – opdigtet tekst." for i in range(antal_unummererede))
    if mellemoverskrift:
        lines.extend(mellemoverskrift.splitlines())
    if to_sider:
        lines.append("### PAGE 2 ###")
    lines.extend(["2.  Testperson Beta, opdigtet tekst.", ""])
    text = "\n".join(lines)
    rendition = text.encode("utf-8")
    grammar, profile = next(
        (name, value) for name, value in segment.UDGAVE_PROFILER.items()
        if value.get("segmenter") is segment._segment_stamtavle_generel
    )
    profile = dict(profile, strukturklassifikationer={
        _sha(tekst): art for tekst, art in {efterskrift: "efterskrift", **(klassifikationer or {})}.items()
    })
    posts, report = segment.segmenter_stamtavle_generel(lines, profile)
    assert report["poster"] == 2
    assert report["unummererede"] == antal_unummererede
    rendition_sha = hashlib.sha256(rendition).hexdigest()
    header_profile = {
        "source_id": 77,
        "raw_text_sha256": rendition_sha,
        "header_profile": {
            "grammar": grammar,
            "entry_codes": list(entry_codes),
            "run_key": RUN_KEY,
        },
    }
    structure_profiles = [{
        "profile_schema_version": "ny-slaegt-struktur-profile-v1",
        "source_id": 77,
        "profile_id": "test-struktur-v1",
        "profile_version": "test-v1",
        "writer_config": {"writer_kind": "structure", "structure_profile_version": "test-v1"},
        "struktur": {
            "slaegt": {"slug": SLUG, "navn": "Prøveslægt", "sorteringsnavn": "Prøveslægt"},
            "rod": {"navn": "Testperson", "slaegtsnavn": "Prøveslægt"},
            "skema": {"kind": "stamtavle", "label": "Prøveskema"},
            "linjer": [{"kode": kode, "canonical_label": f"Linje {kode}", "navn": f"Prøvelinje {kode}",
                        "sort_order": nr} for nr, kode in enumerate(entry_codes, 1)],
        },
    }]
    return rendition, profile, posts, _source_manifest(rendition, grammar, posts), header_profile, structure_profiles


def _build_preview(fixture=None, **changes):
    values = _fixture() if fixture is None else fixture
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
    fixture = _fixture(antal_unummererede=5)
    assert sum(op["source_record_key"].startswith("record-") for op in fixture[3]["operations"]) == 5
    preview = _build_preview(fixture)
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


@pytest.mark.parametrize("efter_ulaest", ["", "\nII", "\nandet slægtled"])
def test_ulaest_linje_maa_ikke_arve_placering(efter_ulaest):
    fixture = _fixture(mellemoverskrift="Den anden linje" + efter_ulaest,
                       klassifikationer={"andet slægtled": "slaegtled"})
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_PLACEMENT_AMBIGUOUS"):
        _build_preview(fixture)


@pytest.mark.parametrize("ulaest", ["Den anden linje", "Den anden linje:"])
def test_entydig_linje_nulstiller_tvivl(ulaest):
    fixture = _fixture(mellemoverskrift=ulaest + "\nII\nDen nye linje\nandet slægtled",
                       klassifikationer={"andet slægtled": "slaegtled"}, entry_codes=("I", "II"))
    preview = _build_preview(fixture)
    placements = [e["grundlag"] for e in preview["elementer"] if e["dependency_class"] == "record_placement"]
    assert [(p["source_record_key"], p["entry_code"], p["generation_local"]) for p in placements] == [
        ("I-1", "I", 1), ("II-2", "II", 2),
    ]


@pytest.mark.parametrize("overskrift", ["andet slægtled", "andet (ukendt) slægtled", "andet slægtled:"])
def test_kuld_nulstiller_ikke_slaegtledstvivl(overskrift):
    fixture = _fixture(mellemoverskrift=overskrift + "\nII")
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_PLACEMENT_AMBIGUOUS"):
        _build_preview(fixture)


@pytest.mark.parametrize(("mellemoverskrift", "laest"), [
    ("andet slægtled\ntredje slægtled", "tredje slægtled"),
    ("II\nDen anden linje:\nandet slægtled", "andet slægtled"),
])
def test_entydigt_slaegtled_nulstiller_kun_slaegtledstvivl(mellemoverskrift, laest):
    fixture = _fixture(mellemoverskrift=mellemoverskrift,
                       klassifikationer={laest: "slaegtled"}, entry_codes=("I", "II"))
    rendition, profile, *_ = fixture
    _, scanned, _ = bhm.scan_generel(rendition.decode("utf-8"), profile)
    assert not scanned[-1]["slaegtled_ulaest"]
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_PLACEMENT_AMBIGUOUS"):
        _build_preview(fixture)


def test_ukendt_gennemgaaende_ordinal_stopper():
    fixture = _fixture(slaegtled="første (ukendt) slægtled")
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_PLACEMENT_AMBIGUOUS"):
        _build_preview(fixture)


def test_nummereret_post_uden_linje_stopper_med_placeringsfejl():
    fixture = _fixture()
    del fixture[2][0]["linje"]
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_PLACEMENT_AMBIGUOUS"):
        _build_preview(fixture)


def test_scannerens_afvigende_kuld_stopper_med_placeringsfejl(monkeypatch):
    scan_generel = bhm.scan_generel

    def scan_med_afvigelse(*args, **kwargs):
        headers, scanned, counts = scan_generel(*args, **kwargs)
        scanned[0]["active"]["kuld"] = {"element_id": "header:0", "parsed": {"kuld": "IV"}}
        return headers, scanned, counts

    monkeypatch.setattr(bhm, "scan_generel", scan_med_afvigelse)
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_PLACEMENT_AMBIGUOUS"):
        _build_preview()


def test_ommaerket_unummereret_post_kan_ikke_overtage_nummereret_placering():
    fixture = _fixture()
    rendition, _, posts, _, header, _ = fixture
    later = posts.pop()
    posts[-1].update({k: later[k] for k in (
        "postklasse", "nr", "nr_label", "slaegtled", "slaegtled_lokal", "slaegtled_gennem",
    )})
    source = _source_manifest(rendition, header["header_profile"]["grammar"], posts)
    assert [op["source_record_key"] for op in source["operations"]] == ["I-1", "I-2"]
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH"):
        _build_preview(fixture, source_evidence_manifest=source)


@pytest.mark.parametrize("aendring", ["afkortet", "overlapper_unummereret"])
def test_nummereret_post_kraever_segmenteringens_slutgraense(aendring):
    fixture = _fixture()
    rendition, profile, posts, _, header, _ = fixture
    if aendring == "afkortet":
        posts[0]["raw_text"] = posts[0]["raw_text"].removesuffix(" tekst.")
    else:
        text = rendition.decode("utf-8")
        start = text.index(posts[0]["raw_text"])
        stop = text.index(posts[1]["raw_text"]) + len("Testperson")
        posts[0]["raw_text"] = sem.project_rendition(text[start:stop], profile["noise_rule"])[0]
        posts[1]["raw_text"] = posts[1]["raw_text"].removeprefix("Testperson ")
    source = _source_manifest(rendition, header["header_profile"]["grammar"], posts)
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH"):
        _build_preview(fixture, source_evidence_manifest=source)


def test_identisk_unummereret_tekst_kan_ikke_staa_i_nummereret_postraekke():
    fixture = _fixture(identisk_unummereret=True)
    rendition, _, posts, original_source, header, _ = fixture
    senere = posts.pop(1)
    assert posts[0]["raw_text"] == senere["raw_text"]
    posts[0]["linjer"] = senere["linjer"]
    source = _source_manifest(rendition, header["header_profile"]["grammar"], posts)
    numbered, unnumbered = original_source["operations"][:2]
    assert numbered["verbatim_text"] == unnumbered["verbatim_text"]
    assert numbered["source_span"]["char_from"] < unnumbered["source_span"]["char_from"]
    source["operations"][0]["source_span"] = unnumbered["source_span"]
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH"):
        _build_preview(fixture, source_evidence_manifest=source)


def test_placering_accepterer_postfilens_anden_linietaelling():
    fixture = _fixture(antal_unummererede=0, to_sider=True)
    for post, offset in zip(fixture[2], (40, 39)):
        post["linjer"] = {kant: linje + offset for kant, linje in post["linjer"].items()}
    preview = _build_preview(fixture)
    placements = [e for e in preview["elementer"] if e["dependency_class"] == "record_placement"]
    assert [e["grundlag"]["source_record_key"] for e in placements] == ["I-1", "I-2"]


def test_placering_accepterer_slutgraense_paa_naeste_side():
    sidste_tekstlinje = "Her fortsætter den opdigtede post."
    fixture = _fixture(antal_unummererede=0, fortsaettelse=(
        "### PAGE 2 ###", "Prøvesidens I linje", sidste_tekstlinje + "  ", "",
    ))
    rendition, _, posts, source, _, _ = fixture
    text = rendition.decode("utf-8")
    char_to = text.index(sidste_tekstlinje) + len(sidste_tekstlinje)
    assert posts[0]["sider"] == "1-2"
    assert source["operations"][0]["source_span"]["char_to"] == char_to
    preview = _build_preview(fixture)
    placements = [e["grundlag"]["source_record_key"] for e in preview["elementer"]
                  if e["dependency_class"] == "record_placement"]
    assert placements == ["I-1", "I-2"]


@pytest.mark.parametrize("inputfelt", ["manifestets_tegnstart", "postens_tekst"])
def test_placering_kraever_samme_fysiske_post(inputfelt):
    fixture = _fixture(antal_unummererede=0, to_sider=True)
    _, _, posts, source, _, _ = fixture
    if inputfelt == "manifestets_tegnstart":
        source["operations"][1]["source_span"]["char_from"] += 1
    else:
        posts[1]["raw_text"] = "En anden opdigtet tekst."
    with pytest.raises(_modul().PreviewError, match="^CREATION_PREVIEW_SOURCE_EVIDENCE_MISMATCH"):
        _build_preview(fixture)


@pytest.mark.parametrize(("grammar", "code"), [
    (None, "CREATION_PREVIEW_HEADER_PROFILE_INVALID"),
    ("2018-20", "CREATION_PREVIEW_SEGMENT_PROFILE_INCOMPATIBLE"),
])
def test_cli_afviser_forkert_profil_eller_inkompatibel_grammatik(tmp_path, grammar, code):
    rendition, _, posts, source, header, structures = _fixture(antal_unummererede=0)
    klasse = "record_placement" if grammar is None else "header_evidence"
    profile = dict(header,
                   profile_schema_version=f"reimport-{klasse.replace('_', '-')}-profile-v1",
                   profile_id="test-profil-v1", profile_version="test-v1",
                   expected_counts={"person_creates": 0, "source_evidence": 0, klasse: 2},
                   writer_config={
                       "citation_label_template": "Prøveside {page_from}",
                       "extractor_version": "test-v1", "observation_extraction_method": "test",
                       "rendition_key": "test-rendition", "rendition_kind": "test",
                       "rendition_metadata": {"edition": "test"}, "run_key_prefix": "test:",
                       "schema_version": "test-v1",
                   })
    if grammar is None:
        del profile["header_profile"]
    else:
        profile["header_profile"]["grammar"] = grammar
    command = [sys.executable, str(SCRIPTS / "build_creation_preview.py")]
    for arg, data in [("rendition-text", rendition), ("posts", posts), ("source-evidence-manifest", source),
                      ("header-profile", profile), ("structure-profile", structures[0])]:
        path = tmp_path / arg
        path.write_bytes(data if isinstance(data, bytes) else json.dumps(data).encode("utf-8"))
        command.extend([f"--{arg}", str(path)])
    output = tmp_path / "preview.json"
    result = subprocess.run([*command, "--output", str(output)], capture_output=True, text=True)
    assert result.returncode == 2, result.stderr
    assert result.stderr.strip() == code
    assert not output.exists()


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

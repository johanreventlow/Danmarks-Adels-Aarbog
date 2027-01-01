"""7b L1a-forberedelse med opdigtede records og en runner uden DB."""
from collections import Counter
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import uuid

import pytest

import build_clause_ledger
import reimport_profile as rp
import run_import_chain as ric
import segment

IMPORT_ID = "00000000-0000-4000-8000-000000000011"
TEXT = """### PAGE 1 ###
Afsnit A med indhold.
Afsnit B med indhold.
### PAGE 2 ###
I
Den første linje
første slægtled
1.  Post A med indhold.
II
Den anden linje
første slægtled
1.  Post B med indhold.
Endvidere forekommer følgende:
Post C – opdigtet indhold.
"""
KINDS = {"person_post": 3, "slaegt_tekst": 2}
EXTRA = """### PAGE 3 ###
Kapitel C
Afsnit C med indhold.
### PAGE 4 ###
Oprindelig post med indhold.
En fortsættelse til posten.

Første slægtled
1.  Post D med indhold.
Andet slægtled
2.  Post E med indhold.
Et appendiks:

Post F med indhold.
En fortsættelse til efterskriftsposten.
En mellemrubrik:
Post G med indhold.
"""


def ekstra_afsnit():
    def sha(text):
        return hashlib.sha256(text.encode()).hexdigest()

    return {"kode": "S3", "side_fra": 3, "side_til": 4, "postsider": range(4, 5),
            "titel_sha256": sha("Kapitel C"), "stamfar_sha256": sha("Oprindelig post med indhold."),
            "slut_sha256": sha("Et appendiks:"),
            "efterskrift": [[sha(line), art] for line, art in (
                ("Post F med indhold.", "unummereret"),
                ("En fortsættelse til efterskriftsposten.", "tekst"),
                ("En mellemrubrik:", "afsnit_slut"),
                ("Post G med indhold.", "unummereret"),
            )]}


def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    return path


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


@pytest.fixture
def inputs(tmp_path, monkeypatch, request):
    three = getattr(request, "param", False)
    klassifikationer = {hashlib.sha256(text.encode()).hexdigest(): art for text, art in (
        ("første slægtled", "slaegtled"), ("Endvidere forekommer følgende:", "efterskrift"),
    )}
    grammar = segment.UDGAVE_PROFILER["2018-20-r2"]
    monkeypatch.setitem(grammar, "strukturklassifikationer", klassifikationer)
    if three:
        monkeypatch.setitem(grammar, "stamtavleafsnit", ekstra_afsnit())
        for heading in ("Første slægtled", "Andet slægtled"):
            klassifikationer[hashlib.sha256(heading.encode()).hexdigest()] = "slaegtled"
    rendition = tmp_path / "rendition.txt"
    data = (TEXT + (EXTRA if three else "")).encode()
    rendition.write_bytes(data)
    sha = hashlib.sha256(data).hexdigest()
    text_units = [
        {"slaegt_slug": key, "raw_text": f"Afsnit {key.upper()} med indhold.", "sider": "1"}
        for key in ("a", "b")
    ]
    if three:
        text_units.append({"slaegt_slug": "c", "raw_text": "Afsnit C med indhold.", "sider": "3"})
    texts = write(tmp_path / "tekster.json", text_units)
    base = {"source_id": 77, "profile_version": "test-v1"}
    files = {}

    def add(option, name, schema, **fields):
        tagged = {"profile_schema_version": schema} if schema is not None else {}
        files.setdefault(option, []).append(write(tmp_path / f"{name}.json", {
            **base, "profile_id": name, **tagged, **fields,
        }))

    lines = ["I", "II"] + (["S3"] if three else [])
    for slug, line in zip(("a", "b", "c"), lines):
        add("struktur", f"struktur-{slug}", rp.STRUCTURE_PROFILE_SCHEMA_VERSION,
            writer_config={"writer_kind": "structure", "structure_profile_version": "test-v1"},
            struktur={
                "slaegt": {"slug": slug, "navn": "-", "sorteringsnavn": "-"},
                "rod": {"navn": "-", "slaegtsnavn": "-"},
                "skema": {"kind": "stamtavle", "label": "-"},
                "linjer": [{"kode": line, "canonical_label": line, "navn": "-", "sort_order": 1}],
            })

    pdf = "a" * 64
    pages = [1, 2, 3, 4] if three else [1, 2]
    meta = {"edition": "test", "pdf_sha256": pdf, "pdftotext_version": "test", "pages": pages}
    cfg = {"citation_label_template": "{page_from}", "extractor_version": "test",
           "observation_extraction_method": "test", "rendition_key": "test", "rendition_kind": "pdf_text_layer",
           "rendition_metadata": meta, "run_key_prefix": "test:", "schema_version": "test"}
    seg = {"segment_profile": "2018-20-r2", "raw_text_sha256": sha}
    kinds = {"person_post": 8, "slaegt_tekst": 3} if three else KINDS
    for kind, count in kinds.items():
        writer = dict(cfg, helpost_observation_kind=kind)
        add("kilde", f"kilde-{kind}", rp.PROFILE_SCHEMA_VERSION, **seg, pdf_sha256=pdf,
            segment_version="test", writer_config=writer,
            pdftotext_args={"first_page": 1, "last_page": pages[-1], "pages": pages, "layout": True, "page_marker": "### PAGE {page} ###"},
            expected_counts={"source_evidence": count, "person_creates": 0})
        add("klausul", f"klausul-{kind}", rp.CLAUSE_PROFILE_SCHEMA_VERSION, **seg,
            clause_rules_version="clause-rules-2018-20-r2-v1", segmenter_version=build_clause_ledger.segmenter_version(),
            writer_config=dict(writer, text_form="folded_projection@page_header"),
            expected_counts={"clause_evidence": count, "source_evidence": 0, "person_creates": 0})
        add("forslag", f"forslag-{kind}", None,
            edition="test", operation="interpretation_proposal",
            writer_config=dict(writer, schema_version="interpretation-proposal-manifest-v1"))

    for option, cls, count, writer, extra in (
        ("persona", "record_persona_create", kinds["person_post"],
         dict(cfg, helpost_observation_kind="person_post", persona_key_prefix="t:"), {}),
        ("header", "header_evidence", 7 if three else 4, cfg,
         {"header_profile": {"grammar": "2018-20-r2", "entry_codes": lines, "run_key": "header-test"}}),
        ("placering", "record_placement", 4 if three else 2, cfg, {}),
    ):
        schema = next(s for s, k in ric.bim.PROFILSKEMA_KLASSE.items() if k == cls)
        add(option, option, schema, raw_text_sha256=sha, writer_config=writer,
            expected_counts={cls: count, "source_evidence": 0, "person_creates": 0}, **extra)
    return rendition, texts, files


def prepare(inputs, out, *, import_key="test-import"):
    from prepare_import_chain import main

    rendition, texts, files = inputs
    pages = "2-4" if len(files["struktur"]) == 3 else "2"
    args = ["--rendition", str(rendition), "--slaegt-tekster", str(texts), "--stamtavle-sider", pages,
            "--import-id", IMPORT_ID, "--import-key", import_key, "--ud-mappe", str(out)]
    for slot, paths in files.items():
        for path in paths:
            args.extend((f"--{slot}-profil", str(path)))
    return main(args)


def basis_sha(path, filename=ric.FASE1_GRUNDLAG):
    return hashlib.sha256((path / filename).read_bytes()).hexdigest()


def resume(first, mentions, out, *, approved=None):
    from prepare_import_chain import main

    return main(["--fra", str(first), "--fase1-sha256", approved or basis_sha(first),
                 "--mentions", str(mentions), "--ud-mappe", str(out)])


def run_chain(path, **kwargs):
    return ric.koer_kaede(path, fase1_sha=basis_sha(path.parent), **kwargs)


def mention_export(preview):
    return {"import_id": IMPORT_ID, "source_id": 77, "mentions": [
        {"record_key": e["noegle"]["record_key"], "mention_id": str(uuid.UUID(int=i))}
        for i, e in enumerate(preview["elementer"], 1) if e["dependency_class"] == "record_persona_create"
    ]}


def _records(preview):
    """Krydstjekeksportens records: én pr. source_evidence-record i previewet (opdigtede occurrence-id'er)."""
    return [{"record_key": e["noegle"]["record_key"], "occurrence_id": str(uuid.UUID(int=0x0C00 + i))}
            for i, e in enumerate(preview["elementer"]) if e["dependency_class"] == "source_evidence"]


def files_under(path):
    return {f.relative_to(path): f.read_bytes() for f in path.rglob("*.json")}


@pytest.mark.parametrize("inputs", [True], indirect=True)
def test_tredje_struktur_i_pakke_og_kaede(inputs, tmp_path):
    first, second = tmp_path / "first", tmp_path / "second"
    assert prepare(inputs, first) == 0
    preview = read(first / "preview.json")
    elements = preview["elementer"]
    assert Counter(e["dependency_class"] for e in elements) == {
        "structure_create": 3, "source_evidence": 11, "clause_evidence": 11,
        "record_persona_create": 8, "header_evidence": 7, "record_placement": 4,
    }
    placements = [e["grundlag"] for e in elements if e["dependency_class"] == "record_placement"]
    assert {(p["printed_number"], p["generation_local"]) for p in placements if p["slaegt_slug"] == "c"} == {
        ("1", 1), ("2", 2),
    }
    anchors = {p["header_char_from"] for p in placements if p["slaegt_slug"] == "c"}
    headers = [e["grundlag"]["header"] for e in elements if e["dependency_class"] == "header_evidence"]
    assert [(h["kind"], h["page_from"]) for h in headers if h["char_from"] in anchors] == [("header_linje", 3)]
    package = read(first / "pakke.json")
    assert {p["profile_id"] for p in package["profiles"] if p["profile_id"].startswith("struktur-")} == {
        "struktur-a", "struktur-b", "struktur-c",
    }
    mentions = write(tmp_path / "mentions.json", mention_export(preview))
    assert resume(first, mentions, second) == 0
    chain = read(second / "kaede.json")
    assert len(chain["steps"]) == 10
    assert [s["klasse"] for s in chain["steps"][:3]] == ["structure_create"] * 3
    eligible = set(read(second / "s3-person_post-records.json"))
    without_number = {key for key in eligible if key.startswith("record-")}
    assert len(eligible) == 8 and len(without_number) == 4
    assert without_number.isdisjoint(p["source_record_key"] for p in placements)


def test_stamtavle_uden_trykt_linje_og_ulaest_slaegtled():
    grammar = {**segment.UDGAVE_PROFILER["2018-20-r2"], "stamtavleafsnit": ekstra_afsnit(),
               "strukturklassifikationer": {}}
    posts, summary = segment.segmenter_stamtavle_generel(EXTRA.splitlines(), grammar)
    assert [(p["postklasse"], p["nr"], p["slaegtled_lokal"]) for p in posts] == [
        ("unummereret", None, None), ("nummereret", 1, None), ("nummereret", 2, None),
        ("unummereret", None, None), ("unummereret", None, None),
    ]
    assert len(summary["ulaeste_overskrifter"]) == 2
    assert posts[0]["foer_lokal_id"] == "S3.1"
    assert [(p["efter_lokal_id"], p["unummereret_nr"]) for p in posts[3:]] == [("S3.2", 1), ("S3.2", 2)]
    assert posts[3]["raw_text"] == "Post F med indhold. En fortsættelse til efterskriftsposten."
    assert posts[4]["raw_text"] == "Post G med indhold."


@pytest.mark.parametrize(("old", "new"), [
    ("Et appendiks:\n", ""),
    ("Post G med indhold.\n", ""),
    ("En mellemrubrik:", "En ulæst mellemrubrik:"),
    ("Post G med indhold.", "Post G med indhold.\n3.  En ulæst listepost."),
    ("Kapitel C\n", ""),
])
def test_afsnittets_graenser_og_efterskrift_er_fail_closed(old, new):
    grammar = {**segment.UDGAVE_PROFILER["2018-20-r2"], "stamtavleafsnit": ekstra_afsnit(),
               "strukturklassifikationer": {hashlib.sha256(text.encode()).hexdigest(): "slaegtled"
                                            for text in ("Første slægtled", "Andet slægtled")}}
    _, summary = segment.segmenter_stamtavle_generel(EXTRA.replace(old, new).splitlines(), grammar)
    assert summary["ulaeste_overskrifter"]


@pytest.mark.parametrize(("old", "new"), [
    ("Et appendiks:\n", ""),
    ("En mellemrubrik:", "En ulæst mellemrubrik:"),
])
@pytest.mark.parametrize("inputs", [True], indirect=True)
def test_segment_cli_afviser_ulaest_uden_at_skrive_poster(inputs, old, new, capsys):
    rendition = inputs[0]
    rendition.write_text(rendition.read_text().replace(old, new))
    with pytest.raises(SystemExit, match="SEGMENT_STRUKTUR_ULAEST"):
        segment.main(rendition, udgave="2018-20-r2")
    assert capsys.readouterr().out == ""


def test_hele_kaeden_med_og_uden_mentions(inputs, tmp_path):
    first, second, repeat, reordered = (tmp_path / d for d in ("first", "second", "repeat", "reordered"))
    assert prepare(inputs, first) == 0
    preview = read(first / "preview.json")
    counts = Counter(e["dependency_class"] for e in preview["elementer"])
    assert counts == {"structure_create": 2, "source_evidence": 5, "clause_evidence": 5,
                      "record_persona_create": 3, "header_evidence": 4, "record_placement": 2}
    assert sorted(e["grundlag"]["category"] for e in preview["elementer"] if e["dependency_class"] == "source_evidence") \
        == ["person_post"] * 3 + ["slaegt_tekst"] * 2
    assert {e["dependency_class"] for e in preview["elementer"]
            if e["noegle"].get("record_key", "").startswith("record-")} == {
        "source_evidence", "clause_evidence", "record_persona_create",
    }

    def runner(args):
        assert "--dry-run" in args
        return 0, '{"status":"finalized"}', ""

    report = run_chain(first / "kaede.json", modus="dry-run", runner=runner)
    assert report["status"] == "venter_paa_manifest"
    assert [t["klasse"] for t in report["trin"]] == ["structure_create"] * 2 + ["source_evidence"] * 2 + ["clause_evidence"] * 2

    export = mention_export(preview)
    mention_path = write(tmp_path / "mentions.json", export)
    assert resume(first, mention_path, second) == 0
    export["mentions"].reverse()
    write(mention_path, export)
    for paths in inputs[2].values():
        paths.reverse()
    assert prepare(inputs, reordered) == 0
    assert files_under(first) == files_under(reordered)
    assert resume(reordered, mention_path, repeat) == 0
    assert files_under(second) == files_under(repeat)
    assert (first / "pakke.json").read_bytes() == (second / "pakke.json").read_bytes()
    for path in (first / "manifester").glob("*.json"):
        assert path.read_bytes() == (second / "manifester" / path.name).read_bytes()
    new_preview = read(second / "preview.json")
    ids = {m["record_key"]: m["mention_id"] for m in export["mentions"]}
    for e in new_preview["elementer"]:
        if e["dependency_class"] == "record_persona_create":
            assert e["database"] == {"mention_id": ids[e["noegle"]["record_key"]]}
    report = run_chain(second / "kaede.json", modus="dry-run", runner=runner,
                       fase2_sha=basis_sha(second, ric.FASE2_GRUNDLAG))
    assert report["status"] == "faerdig"
    assert len(report["trin"]) == 9


@pytest.mark.parametrize(("mutation", "code"), [
    ("missing_profile", "FORBEREDELSE_PROFIL_MANGLER"),
    ("absent_profile_file", "FORBEREDELSE_PROFIL_MANGLER"),
    ("wrong_class", "FORBEREDELSE_PROFIL_KLASSE_AFVIGER"),
    ("wrong_count", "MANIFEST_TAELLING_AFVIGER"),
    ("wrong_person_count", "MANIFEST_TAELLING_AFVIGER"),
    ("wrong_source_count", "SOURCE_EVIDENCE_COUNT_MISMATCH"),
    ("unknown_record", "FORBEREDELSE_RECORD_UKENDT"),
    ("no_owner", "MANIFEST_ELEMENT_UDEN_PROFIL"),
    ("two_owners", "MANIFEST_ELEMENT_FLERE_PROFILER"),
])
def test_forberedelse_afviser_uden_output(inputs, tmp_path, capsys, mutation, code):
    _, texts, files = inputs
    if mutation == "missing_profile":
        files["header"].clear()
    elif mutation == "absent_profile_file":
        files["header"][0].unlink()
    elif mutation == "wrong_class":
        files["header"] = files["persona"]
    elif mutation in ("wrong_count", "wrong_person_count", "wrong_source_count"):
        slot, cls = {"wrong_count": ("header", "header_evidence"),
                     "wrong_person_count": ("persona", "record_persona_create"),
                     "wrong_source_count": ("kilde", "source_evidence")}[mutation]
        path = files[slot][0]
        profile = read(path)
        profile["expected_counts"][cls] += 1
        write(path, profile)
    elif mutation == "unknown_record":
        data = read(texts)
        data[0]["slaegt_slug"] = "ukendt"
        write(texts, data)
    elif mutation == "no_owner":
        path = files["persona"][0]
        profile = read(path)
        profile["writer_config"]["helpost_observation_kind"] = "andet"
        write(path, profile)
    else:
        path = files["klausul"][1]
        profile = read(path)
        profile["writer_config"]["helpost_observation_kind"] = "person_post"
        write(path, profile)
    out = tmp_path / "out"
    assert prepare(inputs, out) == 2
    assert capsys.readouterr().err.strip() == code
    assert not out.exists()


@pytest.mark.parametrize(("mutation", "code"), [
    ("missing", "FORBEREDELSE_MENTION_MANGLER"),
    ("duplicate_key", "FORBEREDELSE_MENTION_DUBLET"),
    ("duplicate_id", "FORBEREDELSE_MENTION_DUBLET"),
    ("unknown", "FORBEREDELSE_MENTION_UKENDT"),
    ("invalid_id", "FORBEREDELSE_MENTION_UGYLDIG"),
    ("wrong_import", "FORBEREDELSE_MENTION_GRUNDLAG_AFVIGER"),
])
def test_mention_afvises_uden_output(inputs, tmp_path, capsys, mutation, code):
    first, out = tmp_path / "first", tmp_path / "out"
    assert prepare(inputs, first) == 0
    export = mention_export(read(first / "preview.json"))
    mentions = export["mentions"]
    if mutation == "missing":
        mentions.pop()
    elif mutation == "duplicate_key":
        mentions.append(mentions[0])
    elif mutation == "duplicate_id":
        mentions[0]["mention_id"] = mentions[1]["mention_id"]
    elif mutation == "unknown":
        mentions[0]["record_key"] = "ukendt"
    elif mutation == "invalid_id":
        mentions[0]["mention_id"] = "ugyldig"
    else:
        export["import_id"] = str(uuid.UUID(int=0))
    assert resume(first, write(tmp_path / "mentions.json", export), out) == 2
    assert capsys.readouterr().err.strip() == code
    assert not out.exists()


def test_fase_to_afviser_aendret_manifest(inputs, tmp_path, capsys):
    first, out = tmp_path / "first", tmp_path / "out"
    assert prepare(inputs, first) == 0
    export = mention_export(read(first / "preview.json"))
    manifest = first / "manifester" / "01.json"
    manifest.write_bytes(manifest.read_bytes() + b" ")
    assert resume(first, write(tmp_path / "mentions.json", export), out) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_FASE1_AFVIGER"
    assert not out.exists()


def test_fase_to_bruger_originalen_efter_autorisation_i_koerselskopi(inputs, tmp_path):
    first, out = tmp_path / "first", tmp_path / "out"
    assert prepare(inputs, first) == 0
    chain = read(first / "kaede.json")
    for step in chain["steps"]:
        if step["klasse"] == "record_persona_create":
            break
        step["authorization"] = {"id": IMPORT_ID}
    path = write(first / "kaede-koersel.json", chain)

    def runner(argv):
        if "--apply" in argv:
            assert json.loads(argv[argv.index("--authorization") + 1]) == {"id": IMPORT_ID}
        return 0, '{"status":"finalized"}', ""

    report = run_chain(path, modus="apply", stop_foer_s4=True, runner=runner)
    assert report["status"] == "venter_paa_manifest"
    assert all(t["status"] == "finalized" for t in report["trin"])
    export = mention_export(read(first / "preview.json"))
    mentions = write(tmp_path / "mentions.json", export)
    assert resume(first, mentions, out) == 0
    assert all("authorization" not in step for step in read(out / "kaede.json")["steps"])
    assert read(out / "pakke.json")["afgoerelser"][0]["begrundelse"].startswith("Maskinelt ja")
    write(first / "kaede.json", chain)
    assert resume(first, mentions, tmp_path / "invalid") == 2
    assert not (tmp_path / "invalid").exists()


def test_driver_afviser_aendret_trinorden_i_koerselskopi(inputs, tmp_path):
    first = tmp_path / "first"
    assert prepare(inputs, first) == 0
    chain = read(first / "kaede.json")
    chain["steps"][0], chain["steps"][1] = chain["steps"][1], chain["steps"][0]
    copy = write(first / "kaede-koersel.json", chain)
    calls = []

    def runner(argv):
        calls.append(argv)
        return 0, '{"status":"already_applied"}', ""

    with pytest.raises(ric.KaedeFejl, match="KAEDE_KOERSELSKOPI_AFVIGER"):
        run_chain(copy, modus="apply", stop_foer_s4=True, runner=runner)
    assert not calls


def test_fase_to_afviser_andet_konsistent_fase_et_grundlag(inputs, tmp_path, capsys):
    first, other, out = (tmp_path / d for d in ("first", "other", "out"))
    assert prepare(inputs, first) == 0
    assert prepare(inputs, other, import_key="andet-grundlag") == 0
    mentions = write(tmp_path / "mentions.json", mention_export(read(first / "preview.json")))
    assert resume(other, mentions, out, approved=basis_sha(first)) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_FASE1_AFVIGER"
    assert not out.exists()
    assert resume(other, mentions, out) == 0
    with pytest.raises(ric.KaedeFejl, match="KAEDE_FASE1_AFVIGER"):
        ric.koer_kaede(out / "kaede.json", modus="apply", fase1_sha=basis_sha(first),
                       fase2_sha=basis_sha(out, ric.FASE2_GRUNDLAG),
                       runner=lambda _: pytest.fail("kald med forkert fase 1"))


def test_driver_afviser_flyttet_profilregistrering(inputs, tmp_path):
    first, second = tmp_path / "first", tmp_path / "second"
    assert prepare(inputs, first) == 0
    mentions = write(tmp_path / "mentions.json", mention_export(read(first / "preview.json")))
    assert resume(first, mentions, second) == 0
    registration = second / "import-profiler.json"
    registration.rename(tmp_path / registration.name)
    chain = read(second / "kaede.json")
    del chain["s3_profiler"]
    copy = write(second / "kaede-koersel.json", chain)
    calls = []

    def runner(argv):
        calls.append(argv)
        return 0, '{"status":"already_applied"}', ""

    with pytest.raises(ric.KaedeFejl, match="KAEDE_PROFILREGISTRERING_AFVIGER"):
        run_chain(copy, modus="apply", runner=runner, fase2_sha=basis_sha(second, ric.FASE2_GRUNDLAG))
    assert not calls


def l1b_profiler(tmp_path):
    """L1b-profilerne (kopier af de rigtige med den opdigtede kilde 77) som kommandolinjeflag."""
    ud = []
    for slot, navn in (("rygrad", "rygrad"), ("relationspersona", "relation-persona")):
        profil = read(ric.HER.parent / "references" / "reimport-profiles" / f"daa-2018-20-r2-{navn}-v1.json")
        ud += [f"--{slot}-profil", str(write(tmp_path / f"l1b-{slot}.json", {**profil, "source_id": 77}))]
    return ud


def test_v1_l1b_profilerne_kommer_med_i_importens_profilsaet(inputs, tmp_path, capsys):
    from prepare_import_chain import main
    rendition, texts, files = inputs
    flag = l1b_profiler(tmp_path)
    args = ["--rendition", str(rendition), "--slaegt-tekster", str(texts), "--stamtavle-sider", "2",
            "--import-id", IMPORT_ID, "--import-key", "test-import",
            *[a for slot, paths in files.items() for path in paths for a in (f"--{slot}-profil", str(path))]]
    # kun den ene af de to: afvist
    assert main([*args, *flag[:2], "--ud-mappe", str(tmp_path / "en")]) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_L1B_PROFIL_AFVIGER" and not (tmp_path / "en").exists()
    first, second = tmp_path / "first", tmp_path / "second"
    assert main([*args, *flag, "--ud-mappe", str(first)]) == 0
    ider = {p["profile_id"] for p in read(first / "import-profiler.json")}
    assert len(ider) == 13 and {"daa-2018-20-r2-rygrad-v1", "daa-2018-20-r2-relation-persona-v1"} <= ider
    assert (first / ric.RYGRAD_PROFIL).is_file() and (first / ric.RELATIONSPERSONA_PROFIL).is_file()
    assert ric.RYGRAD_PROFIL in read(first / ric.FASE1_GRUNDLAG)   # pinnet i fase 1
    # fase 2 bærer dem videre uændret, og driveren (L1a-kæden) tillader de ekstra profiler
    mentions = write(tmp_path / "mentions.json", mention_export(read(first / "preview.json")))
    assert resume(first, mentions, second) == 0
    assert (first / "import-profiler.json").read_bytes() == (second / "import-profiler.json").read_bytes()
    assert (second / ric.RYGRAD_PROFIL).read_bytes() == (first / ric.RYGRAD_PROFIL).read_bytes()
    report = run_chain(second / "kaede.json", modus="apply", stop_foer_s4=True, fase2_sha=basis_sha(second, ric.FASE2_GRUNDLAG),
                       runner=lambda _: (0, '{"status":"already_applied"}', ""))
    assert report["status"] == "klar_til_s3"
    # --kun-profiler giver samme registrering
    profile_args = [a for slot, paths in files.items() for path in paths for a in (f"--{slot}-profil", str(path))]
    assert main(["--kun-profiler", *profile_args, *flag, "--ud-mappe", str(tmp_path / "reg")]) == 0
    assert (tmp_path / "reg" / "import-profiler.json").read_bytes() == (first / "import-profiler.json").read_bytes()
    # en rygradsprofil til en anden kilde afvises
    anden = read(Path(flag[1])); anden["source_id"] = 78
    write(Path(flag[1]), anden)
    assert main([*args, *flag, "--ud-mappe", str(tmp_path / "anden")]) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_L1B_PROFIL_AFVIGER"


def test_v1_uden_l1b_flag_er_profilsaettet_uaendret(inputs, tmp_path):
    first = tmp_path / "first"
    assert prepare(inputs, first) == 0
    assert len(read(first / "import-profiler.json")) == 11 and not (first / "profiler" / "rygrad.json").exists()


@pytest.mark.parametrize("count", [0, 1])
def test_fase_et_kraever_begge_s3_profiler(inputs, tmp_path, capsys, count):
    inputs[2]["forslag"] = inputs[2]["forslag"][:count]
    out = tmp_path / "out"
    assert prepare(inputs, out) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_S3_PROFIL_AFVIGER"
    assert not out.exists()


def test_forberedelse_afviser_tvetydig_json_og_fejlformet_input(inputs, tmp_path, capsys, monkeypatch):
    import prepare_import_chain as preparation

    _, texts, _ = inputs
    out = tmp_path / "out"
    original = texts.read_text()
    texts.write_text(original.replace('"slaegt_slug": "a"', '"slaegt_slug": "b", "slaegt_slug": "a"'))
    assert prepare(inputs, out) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_TEKSTER_UGYLDIGE"
    texts.write_text(original)

    def malformed_profile(*_):
        raise KeyError("opdigtet indhold")

    monkeypatch.setattr(preparation, "build_preview", malformed_profile)
    assert prepare(inputs, out) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_INPUT_UGYLDIG"
    assert not out.exists()


@pytest.mark.parametrize("v3", [False, True])
def test_s3_forberedelse_pinner_profiler_og_stopper_foer_s4(inputs, tmp_path, capsys, monkeypatch, v3):
    files = inputs[2]
    if v3:
        for path in files["forslag"]:
            profile = read(path)
            profile["afvisningsregel"] = {
                "version": "afvisning-stop-v3", "tilstand": "stop-omskriv-stavevarianter",
                "praedikat_stavevarianter": {"mention.organization": "mention.organisation"},
            }
            write(path, profile)
    first, second = tmp_path / "first", tmp_path / "second"
    assert prepare(inputs, first) == 0
    preview = read(first / "preview.json")
    mentions = write(tmp_path / "mentions.json", mention_export(preview))
    assert resume(first, mentions, second) == 0
    profiles = read(second / "import-profiler.json")
    assert len(profiles) == 11
    assert {p["profile_id"] for p in profiles if p["profile_id"].startswith("forslag-")} == {
        "forslag-person_post", "forslag-slaegt_tekst",
    }
    assert (first / "import-profiler.json").read_bytes() == (second / "import-profiler.json").read_bytes()
    phase2 = {"fase2_sha": basis_sha(second, ric.FASE2_GRUNDLAG)}
    report = run_chain(second / "kaede.json", modus="apply", stop_foer_s4=True,
                       runner=lambda _: (0, '{"status":"already_applied"}', ""), **phase2)
    assert report["status"] == "klar_til_s3"
    assert len(report["trin"]) == 7
    assert report["trin"][-1]["klasse"] == "record_persona_create"

    from prepare_import_chain import main
    registry = tmp_path / "registry"
    profile_args = [arg for slot, paths in files.items() for path in paths
                    for arg in (f"--{slot}-profil", str(path))]
    assert main(["--kun-profiler", *profile_args, "--ud-mappe", str(registry)]) == 0
    assert (registry / "import-profiler.json").read_bytes() == (second / "import-profiler.json").read_bytes()
    path = files["forslag"][0]
    drift = read(path)
    drift["writer_config"]["rendition_key"] = "anden-rendition"
    write(path, drift)
    invalid = tmp_path / "registry-invalid"
    assert main(["--kun-profiler", *profile_args, "--ud-mappe", str(invalid)]) == 2
    assert not invalid.exists()

    rows = [{"noegle": {"record_key": e["noegle"]["record_key"]}, "model": "fixture",
             "input_sha256": "a" * 64, "forslag": []}
            for e in preview["elementer"] if e["dependency_class"] == "source_evidence"]
    assert len(rows) == 5
    for row, n in zip(rows, [0, 1, 0, 3, 0]):
        row["antal_ukendte_praedikater"] = n
    result = {"manifest_sha256": "b" * 64, "valgregel": "to-terra-sol", "runner_output": rows}
    out = write(tmp_path / "svar.json", result)
    frozen = tmp_path / "frozen"
    argv = ["--fra", str(second), "--s3-output", str(out), "--ud-mappe"]
    capsys.readouterr()
    assert main([*argv, str(frozen), "--fase2-sha256", "0" * 64]) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_FASE2_AFVIGER"
    assert not frozen.exists()
    argv = ["--fase2-sha256", phase2["fase2_sha"], *argv]
    if v3:
        capsys.readouterr()
        assert main([*argv, str(frozen)]) == 2
        assert capsys.readouterr().err.strip() == "FORBEREDELSE_S3_OMSKRIVNINGSTAELLING_UGYLDIG"
        assert not frozen.exists()
        for row, n in zip(rows, [1, 0, 3, 0, 2]):
            row["antal_omskrevne_praedikater"] = n
        write(out, result)
    assert main([*argv, str(frozen)]) == 0
    package = read(frozen / "s3-pakke.json")
    assert package["profiles"] == profiles
    assert package["antal_ukendte_praedikater"] == 4
    assert {row["noegle"]["record_key"]: row["antal_ukendte_praedikater"] for row in package["runner_output"]} == {
        row["noegle"]["record_key"]: row["antal_ukendte_praedikater"] for row in rows
    }
    if v3:
        assert package["antal_omskrevne_praedikater"] == 6
        assert {row["noegle"]["record_key"]: row["antal_omskrevne_praedikater"]
                for row in package["runner_output"]} == {
            row["noegle"]["record_key"]: row["antal_omskrevne_praedikater"] for row in rows
        }
    else:
        assert "antal_omskrevne_praedikater" not in package
    assert Counter(row["profile_id"] for row in package["runner_output"]) == {
        "forslag-person_post": 3, "forslag-slaegt_tekst": 2,
    }
    assert {row["runner_manifest_sha256"] for row in package["runner_output"]} == {"b" * 64}
    assert not read(second / "pakke.json")["runner_output"]

    from afgoerelsespakke import package_sha256
    frozen_sha = package_sha256(package)
    manifests = []
    for p in profiles[-2:]:
        pid = p["profile_id"]
        keys = [row["noegle"]["record_key"] for row in package["runner_output"] if row["profile_id"] == pid]
        manifests.append(write(tmp_path / f"{pid}-manifest.json", {
            "import": {"id": IMPORT_ID, "package_sha256": frozen_sha},
            "source": {"id": 77, **p},
            "operations": [{"dependency_class": "interpretation_proposal", "source_record_key": k} for k in keys],
            "provenance": {"database_preview_sha256": "c" * 64},
        }))

    calls = []

    def replay(argv):
        assert "--dry-run" in argv
        path = argv[argv.index("--manifest") + 1]
        calls.append(path)
        if path not in [str(p) for p in manifests]:
            return 0, '{"status":"already_applied"}', ""
        index = [str(p) for p in manifests].index(path)
        status = "already_applied" if index == 0 else second_status
        return 0, json.dumps({"status": status, "batch_id": str(uuid.UUID(int=index + 1))}), ""

    chain_path = second / "kaede.json"
    without_s3 = read(chain_path)
    del without_s3["s3_profiler"]
    with pytest.raises(ric.KaedeFejl, match="KAEDE_KOERSELSKOPI_AFVIGER"):
        run_chain(write(second / "kaede-koersel.json", without_s3), modus="apply", runner=replay, **phase2)
    assert run_chain(chain_path, modus="apply", runner=replay, **phase2)["fejl"].startswith("KAEDE_S3_MANGLER")
    assert not any(path.endswith("/08.json") for path in calls)
    calls.clear()
    second_status = "finalized"
    keys = sorted(e["noegle"]["record_key"] for e in preview["elementer"] if e["dependency_class"] == "record_placement")
    navn = {"predicate": "person.name", "interpretation_key": "i-1", "record_key": keys[0], "fornavn": "Testa"}
    records = _records(preview)
    gyldig = {"import_id": IMPORT_ID, "records": records, "klausuler": [], "s3_navne": [navn], "placerede": []}
    options = {**phase2, "s3_manifester": manifests, "s3_pakke_sha": frozen_sha, "psql": FakePsql(gyldig)}
    assert run_chain(chain_path, modus="apply", runner=replay, **options)["status"] == "stoppet"
    assert not any(path.endswith("/08.json") for path in calls)
    calls.clear()
    second_status = "already_applied"
    done = run_chain(chain_path, modus="apply", runner=replay, **options)
    assert done["status"] == "faerdig"
    assert done["s3_batch_ids"] == {"person_post": str(uuid.UUID(int=1)), "slaegt_tekst": str(uuid.UUID(int=2))}
    assert calls[-4:-2] == [str(path) for path in manifests]
    assert done["krydstjek"]["afviger"] == [] and done["krydstjek"]["ok"] == 0

    # Eksportens grundlag: tom eksport, anden import, fremmed record og manglende placerede afvises.
    calls.clear()

    def eksport_fejl(indhold):
        return run_chain(chain_path, modus="apply", runner=replay, **{**options, "psql": FakePsql(indhold)})["fejl"]

    assert "tom eksport" in eksport_fejl({**gyldig, "s3_navne": []})
    assert "import_id" in eksport_fejl({**gyldig, "import_id": "andet"})
    assert "s3_navne[1]: record_key uden for eksportens records" in eksport_fejl(
        {**gyldig, "s3_navne": [navn, {**navn, "record_key": "fremmed"}]})
    assert "placerede mangler" in eksport_fejl({k: v for k, v in gyldig.items() if k != "placerede"})
    assert not any(path.endswith("/08.json") for path in calls)
    wrong = read(manifests[1])
    wrong["operations"][0]["source_record_key"] = "ukendt"
    write(manifests[1], wrong)
    mismatch = run_chain(chain_path, modus="apply", runner=replay, **options)
    assert mismatch["fejl"] == "KAEDE_S3_GRUNDLAG_AFVIGER"

    write(out, {**result, "runner_output": rows[:-1]})
    assert main([*argv, str(tmp_path / "incomplete")]) == 2
    assert not (tmp_path / "incomplete").exists()


def test_s3_frysning_med_l1b_profiler_i_importen(inputs, tmp_path, capsys):
    """Målekørslen 23/12: importens profilsæt er pakkens + S3's + de registrerede L1b-profiler. S3-pakken får ikke L1b-profilerne, og intet andet
    end dem må stå der ud over."""
    from prepare_import_chain import main
    rendition, texts, files = inputs
    first, second = tmp_path / "first", tmp_path / "second"
    assert main(["--rendition", str(rendition), "--slaegt-tekster", str(texts), "--stamtavle-sider", "2", "--import-id", IMPORT_ID,
                 "--import-key", "test-import", *[a for slot, paths in files.items() for path in paths for a in (f"--{slot}-profil", str(path))],
                 *l1b_profiler(tmp_path), "--ud-mappe", str(first)]) == 0
    preview = read(first / "preview.json")
    assert resume(first, write(tmp_path / "mentions.json", mention_export(preview)), second) == 0
    rows = [{"noegle": {"record_key": e["noegle"]["record_key"]}, "model": "fixture", "input_sha256": "a" * 64, "forslag": [],
             "antal_ukendte_praedikater": 0} for e in preview["elementer"] if e["dependency_class"] == "source_evidence"]
    out = write(tmp_path / "svar.json", {"manifest_sha256": "b" * 64, "valgregel": "to-terra-sol", "runner_output": rows})

    def frys(navn):
        capsys.readouterr()
        sha = basis_sha(second, ric.FASE2_GRUNDLAG)
        kode = main(["--fase2-sha256", sha, "--fra", str(second), "--s3-output", str(out), "--ud-mappe", str(tmp_path / navn)])
        return kode, capsys.readouterr().err.strip()

    assert frys("frosset") == (0, "")
    registreret = read(second / "import-profiler.json")
    assert len(registreret) == 13
    # S3-pakken har L1a's og S3's profiler: L1b's afgøres i deres egen pakke
    assert read(tmp_path / "frosset" / "s3-pakke.json")["profiles"] == registreret[:11]
    # en ekstra registrering, en manglende eller en byttet sha afvises
    for i, forkert in enumerate(([*registreret, {"profile_id": "fremmed", "profile_sha256": "d" * 64}], registreret[:-1],
                                 [*registreret[:-1], {**registreret[-1], "profile_sha256": "d" * 64}])):
        write(second / "import-profiler.json", forkert)
        assert frys(f"forkert-{i}") == (2, "FORBEREDELSE_S3_OUTPUT_UGYLDIG") and not (tmp_path / f"forkert-{i}").exists()


@pytest.mark.parametrize("felt, vaerdi", [
    ("tilstand", "stop-frasorter-ukendt-praedikat"),
    ("praedikat_stavevarianter", {"mention.organizaton": "mention.organisation"}),
])
def test_s3_frysning_afviser_aendret_afvisningsregel(inputs, tmp_path, capsys, felt, vaerdi):
    from prepare_import_chain import main

    for path in inputs[2]["forslag"]:
        profile = read(path)
        profile["afvisningsregel"] = {
            "version": "afvisning-stop-v3", "tilstand": "stop-omskriv-stavevarianter",
            "praedikat_stavevarianter": {"mention.organization": "mention.organisation"},
        }
        write(path, profile)
    first, second = tmp_path / "first", tmp_path / "second"
    assert prepare(inputs, first) == 0
    preview = read(first / "preview.json")
    mentions = write(tmp_path / "mentions.json", mention_export(preview))
    assert resume(first, mentions, second) == 0
    approved = basis_sha(second, ric.FASE2_GRUNDLAG)

    path = second / ric.S3_PROFILER["person_post"]
    profile = read(path)
    profile["afvisningsregel"][felt] = vaerdi
    write(path, profile)
    rows = [{"noegle": {"record_key": e["noegle"]["record_key"]}, "model": "fixture",
             "input_sha256": "a" * 64, "forslag": [], "antal_ukendte_praedikater": 0,
             "antal_omskrevne_praedikater": 0}
            for e in preview["elementer"] if e["dependency_class"] == "source_evidence"]
    svar = write(tmp_path / "svar.json", {"manifest_sha256": "b" * 64, "valgregel": "to-terra-sol",
                                         "runner_output": rows})
    frozen = tmp_path / "frozen"
    assert main(["--fra", str(second), "--fase2-sha256", approved,
                 "--s3-output", str(svar), "--ud-mappe", str(frozen)]) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_S3_FORSLAGSPROFIL_AFVIGER"
    assert not frozen.exists()


@pytest.mark.parametrize("count", [None, -1, 1.0, True, "1"])
def test_s3_frysning_afviser_ugyldig_praedikattaelling(inputs, tmp_path, capsys, count):
    from prepare_import_chain import main

    first, second = tmp_path / "first", tmp_path / "second"
    assert prepare(inputs, first) == 0
    preview = read(first / "preview.json")
    mentions = write(tmp_path / "mentions.json", mention_export(preview))
    assert resume(first, mentions, second) == 0
    rows = [{"noegle": {"record_key": e["noegle"]["record_key"]}, "model": "fixture",
             "input_sha256": "a" * 64, "forslag": [], "antal_ukendte_praedikater": 0}
            for e in preview["elementer"] if e["dependency_class"] == "source_evidence"]
    if count is None:
        del rows[0]["antal_ukendte_praedikater"]
    else:
        rows[0]["antal_ukendte_praedikater"] = count
    out = write(tmp_path / "svar.json", {"manifest_sha256": "b" * 64, "valgregel": "to-terra-sol",
                                        "runner_output": rows})
    frozen = tmp_path / "frozen"
    assert main(["--fra", str(second), "--fase2-sha256", basis_sha(second, ric.FASE2_GRUNDLAG),
                 "--s3-output", str(out), "--ud-mappe", str(frozen)]) == 2
    assert capsys.readouterr().err.strip() == "FORBEREDELSE_S3_PRAEDIKATTAELLING_UGYLDIG"
    assert not frozen.exists()


# --- krydstjekkets port mellem S3 og S4 (7b L1b) med den rigtige kæde og opdigtede records -----------------------------

class S3Runner:
    """Runneren uden DB: S3-manifesterne er finaliserede batches; alt andet er already_applied, undtagen stierne i
    `finalized`, hvis prøve og anvendelse svarer finalized."""

    def __init__(self, s3, finalized=(), forbudt=()):
        self.s3 = [str(p) for p in s3]
        self.finalized = {str(p) for p in finalized}
        self.forbudt = {str(p) for p in forbudt}
        self.argv = []

    def __call__(self, argv):
        self.argv.append(list(argv))
        path = argv[argv.index("--manifest") + 1]
        # `forbudt`: et manifest, kæden ikke må røre (fx en prøve af originalen til et trin med tilbageholdte).
        assert path not in self.forbudt, f"kæden rørte et forbudt manifest: {argv}"
        if path in self.s3:
            return 0, json.dumps({"status": "already_applied", "batch_id": str(uuid.UUID(int=self.s3.index(path) + 1))}), ""
        return 0, json.dumps({"status": "finalized" if path in self.finalized else "already_applied"}), ""

    def stier(self):
        return [a[a.index("--manifest") + 1] for a in self.argv]


def _s3_kaede(inputs, tmp_path):
    """Fase 2 med frosset S3-pakke og to S3-manifester; returnerer (fase 2-mappen, kædeflag)."""
    from prepare_import_chain import main
    from afgoerelsespakke import package_sha256

    first, second = tmp_path / "first", tmp_path / "second"
    assert prepare(inputs, first) == 0
    preview = read(first / "preview.json")
    assert resume(first, write(tmp_path / "mentions.json", mention_export(preview)), second) == 0
    phase2 = {"fase2_sha": basis_sha(second, ric.FASE2_GRUNDLAG)}
    rows = [{"noegle": {"record_key": e["noegle"]["record_key"]}, "model": "fixture", "input_sha256": "a" * 64,
             "forslag": [], "antal_ukendte_praedikater": 0}
            for e in preview["elementer"] if e["dependency_class"] == "source_evidence"]
    out = write(tmp_path / "svar.json", {"manifest_sha256": "b" * 64, "valgregel": "to-terra-sol", "runner_output": rows})
    frozen = tmp_path / "frozen"
    assert main(["--fra", str(second), "--fase2-sha256", phase2["fase2_sha"], "--s3-output", str(out),
                 "--ud-mappe", str(frozen)]) == 0
    package = read(frozen / "s3-pakke.json")
    frozen_sha = package_sha256(package)
    manifests = []
    for p in read(second / "import-profiler.json")[-2:]:
        pid = p["profile_id"]
        keys = [row["noegle"]["record_key"] for row in package["runner_output"] if row["profile_id"] == pid]
        manifests.append(write(tmp_path / f"{pid}-manifest.json", {
            "import": {"id": IMPORT_ID, "package_sha256": frozen_sha},
            "source": {"id": 77, **p},
            "operations": [{"dependency_class": "interpretation_proposal", "source_record_key": k} for k in keys],
            "provenance": {"database_preview_sha256": "c" * 64},
        }))
    return second, {**phase2, "s3_manifester": manifests, "s3_pakke_sha": frozen_sha}


def _pin_igen(mappe):
    """Pin en ændret kopi igen: fase 1 (originalens og previewets hash fra fase 1 bevares) og fase 2."""
    f1 = read(mappe / ric.FASE1_GRUNDLAG)
    (mappe / ric.FASE1_GRUNDLAG).write_bytes(ric.preview_bytes({
        n: sha if n in (ric.ORIGINAL, ric.PREVIEW_FIL) else hashlib.sha256((mappe / n).read_bytes()).hexdigest()
        for n, sha in f1.items()}))
    f2 = read(mappe / ric.FASE2_GRUNDLAG)
    (mappe / ric.FASE2_GRUNDLAG).write_bytes(ric.grundlag_bytes({n: (mappe / n).read_bytes() for n in f2}))


def _placeringstrin(mappe):
    return next(s for s in read(mappe / ric.ORIGINAL)["steps"] if s["klasse"] == "record_placement")


def _kopi(second, tmp_path, *, preview_gen=0, manifest_gen=0):
    """Kopi af fase 2, hvor barnet b står i forælderen f's linje med nummer 2. Barnets slægtled er forælderens +
    preview_gen i previewet og + manifest_gen i S4-manifestet (0 = samme slægtled = en afviger)."""
    kopi = tmp_path / "kopi"
    shutil.copytree(second, kopi)
    prev = read(kopi / ric.PREVIEW_FIL)
    f_el, b_el = sorted((e for e in prev["elementer"] if e["dependency_class"] == "record_placement"),
                        key=lambda e: e["noegle"]["record_key"])
    g = f_el["grundlag"]
    flyt = {"slaegt_slug": g["slaegt_slug"], "entry_code": g["entry_code"], "printed_number": "2"}
    b_el["grundlag"].update(flyt, generation_local=g["generation_local"] + preview_gen)
    write(kopi / ric.PREVIEW_FIL, prev)
    m_sti = kopi / _placeringstrin(kopi)["manifest"]
    manifest = read(m_sti)
    for op in manifest["operations"]:
        if op["source_record_key"] == b_el["noegle"]["record_key"]:
            op.update(flyt, generation_local=g["generation_local"] + manifest_gen)
    write(m_sti, manifest)
    _pin_igen(kopi)
    return kopi, f_el["noegle"]["record_key"], b_el["noegle"]["record_key"]


def _ref(nr):
    return {"count": 1, "sex": None, "uncertain": False, "gen_local": None, "gen_through": None, "section": None,
            "nr_from": nr, "nr_to": nr}


class FakePsql:
    """Fake psql-kalder (``PsqlKalder``): svarer med databasens aktuelle tilstand (eksportens JSON) og registrerer kald."""

    def __init__(self, indhold=None, *, kode=0, stdout=None, stderr=""):
        self.svar = (kode, json.dumps(indhold) if stdout is None else stdout, stderr)
        self.kald: list = []

    def __call__(self, fil, variabler):
        self.kald.append((fil, variabler))
        return self.svar


def _eksport(tmp_path, kopi, f_key, *, klausuler=None, placerede=(), aendr=None):
    klausuler = klausuler if klausuler is not None else [(f_key, 2)]
    navn = {"predicate": "person.name", "interpretation_key": "i-1", "record_key": f_key, "fornavn": "Testa"}
    indhold = {
        "import_id": IMPORT_ID, "records": _records(read(kopi / ric.PREVIEW_FIL)), "placerede": list(placerede),
        "s3_navne": [navn],
        "klausuler": [{"record_key": k, "occurrence_id": "o-" + k, "char_from": 0, "char_to": 20, "ref": _ref(nr)}
                      for k, nr in klausuler]}
    if aendr:
        aendr(indhold)
    return {"psql": FakePsql(indhold)}


def _afgoerelses_sha(kopi, stoppet, record_key):
    """Afgørelsens input_sha256 for recordens aktuelle afvigelse (står i den stoppede kørsels rapport)."""
    return next(a["input_sha256"] for a in stoppet["krydstjek"]["afviger"] if a["record_key"] == record_key)


def _afgoerelsesfil(tmp_path, kopi, stoppet, navn_, valg):
    """valg: {record_key: valg}. Skrives i en egen mappe (den afledte fil skrives ved siden af)."""
    from afgoerelsespakke import SCHEMA_VERSION
    pakke = read(kopi / "pakke.json")
    pid = next(a["profile_id"] for a in pakke["afgoerelser"] if a["noegle"].get("klasse") == "record_placement")
    mappe = tmp_path / navn_
    mappe.mkdir()
    fil = write(mappe / "afgoerelser.json", {
        "schema_version": SCHEMA_VERSION, "import_key": "krydstjek-test", "runner_output": [],
        "profiles": [p for p in pakke["profiles"] if p["profile_id"] == pid],
        "afgoerelser": [{"noegle": {"record_key": rk, "klasse": "record_placement"}, "art": "gennemsyn", "valg": v,
                         "input_sha256": _afgoerelses_sha(kopi, stoppet, rk), "profile_id": pid,
                         "begrundelse": "opdigtet"} for rk, v in sorted(valg.items())]})
    return mappe, {"krydstjek_afgoerelser": fil, "krydstjek_afgoerelser_sha": hashlib.sha256(fil.read_bytes()).hexdigest()}


def _koer(kopi, runner, *, kaede=ric.ORIGINAL, **options):
    return ric.koer_kaede(kopi / kaede, modus="apply", runner=runner, fase1_sha=basis_sha(kopi), **options)


def _gate(inputs, tmp_path, **kopi_kw):
    second, options = _s3_kaede(inputs, tmp_path)
    kopi, f_key, b_key = _kopi(second, tmp_path, **kopi_kw)
    options = {**options, "fase2_sha": basis_sha(kopi, ric.FASE2_GRUNDLAG)}
    return kopi, f_key, b_key, options


def test_kaede_venter_og_fortsaetter_med_afgoerelser(inputs, tmp_path):
    """hold_tilbage: S4 får et afledt manifest uden barnet; kun trinnets tælling justeres (hold_tilbage_justerer_expected_count)."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    trin = _placeringstrin(kopi)
    db = S3Runner(options["s3_manifester"])
    stoppet = _koer(kopi, db, **options)
    assert stoppet["status"] == "venter_paa_krydstjek" and ric.EXIT[stoppet["status"]] == 5
    assert [(a["record_key"], a["foraelder"], a["forskel"]) for a in stoppet["krydstjek"]["afviger"]] == [(b_key, f_key, "0")]
    assert not any(p.endswith("/08.json") or p.endswith(trin["manifest"]) for p in db.stier())   # S4 ikke påbegyndt

    mappe, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg-hold", {b_key: "hold_tilbage"})
    # Ingen prøve af originalen: runneren fejler, hvis kæden rører den.
    db = S3Runner(options["s3_manifester"], forbudt=[kopi / trin["manifest"]])
    fortsat = _koer(kopi, db, **options, **afg)
    assert fortsat["status"] == "faerdig", fortsat.get("fejl")
    rapport = fortsat["krydstjek"]
    assert rapport["afviger"] == [] and rapport["uafklaret"] == [b_key] and rapport["hold_tilbage"] == [b_key]
    assert rapport["afgoerelser_sha256"] == afg["krydstjek_afgoerelser_sha"]
    afledt = mappe / f"afledt-{Path(trin['manifest']).stem}.json"
    info = rapport["afledte_manifester"][trin["navn"]]
    manifest = read(afledt)
    assert info["afledt_manifest_sha256"] == hashlib.sha256(afledt.read_bytes()).hexdigest() != info["original_manifest_sha256"]
    assert info["manifest_content_sha256"] == manifest["manifest_content_sha256"] and info["holdt"] == [b_key]
    assert info["original_manifest_sha256"] == read(kopi / ric.FASE2_GRUNDLAG)[trin["manifest"]]
    assert (afledt.stat().st_mode & 0o777) == 0o600
    assert manifest["expected_counts"]["record_placement"] == 1 and len(manifest["operations"]) == 1
    assert manifest["operations"][0]["source_record_key"] == f_key
    assert {k: v for k, v in manifest["expected_counts"].items() if k != "record_placement"} == {
        k: v for k, v in read(kopi / trin["manifest"])["expected_counts"].items() if k != "record_placement"}
    assert str(afledt) in db.stier()
    assert read(kopi / trin["manifest"])["expected_counts"]["record_placement"] == 2   # originalen er urørt


def test_kaede_afviser_forkert_afgoerelses_sha(inputs, tmp_path):
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "hold_tilbage"})
    afg["krydstjek_afgoerelser_sha"] = "0" * 64
    res = _koer(kopi, S3Runner(options["s3_manifester"]), **options, **afg)
    assert res["fejl"].startswith("KAEDE_KRYDSTJEK_AFGOERELSER_UGYLDIG")


@pytest.mark.parametrize("proeve, brud, kode", [(True, False, "KAEDE_FORSLAG_IKKE_GODKENDT"), (False, True, "KAEDE_SVARKILDE_BRUDT"), (False, False, None)])
def test_krydstjekkets_svarkilde_proeves_som_l1bs(inputs, tmp_path, proeve, brud, kode):
    """Siger afgørelsesfilen selv, at svarene er en prøve, bruges den kun på en lokal kopi; en fil uden feltet tages som før."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "hold_tilbage"})
    fil = afg["krydstjek_afgoerelser"]
    pakke = ric.forsegl_svarpakke(read(fil), proeve=proeve, svarfiler=["5" * 64])
    if brud:
        pakke["afgoerelser"][0]["begrundelse"] = "ændret bagefter"
    write(fil, pakke)
    afg["krydstjek_afgoerelser_sha"] = hashlib.sha256(fil.read_bytes()).hexdigest()
    if kode is None:
        assert _koer(kopi, S3Runner(options["s3_manifester"]), **options, **afg)["status"] == "faerdig"
        return
    db = S3Runner(options["s3_manifester"])
    res = _koer(kopi, db, **options, **afg)
    assert res["status"] == "stoppet" and res["fejl"].startswith(kode), res
    assert not any(p.endswith("/08.json") for p in db.stier())   # S4 er ikke påbegyndt
    if proeve:
        assert _koer(kopi, S3Runner(options["s3_manifester"]), **options, **afg, lokal_kopi=True)["status"] == "faerdig"


def test_l1a_pakkens_svarkilde_proeves_foer_noget_koeres(inputs, tmp_path):
    kopi, _, _, options = _gate(inputs, tmp_path)
    sti = kopi / read(kopi / ric.ORIGINAL)["pakke"]
    write(sti, ric.forsegl_svarpakke(read(sti), proeve=True, svarfiler=["5" * 64]))
    _pin_igen(kopi)
    options["fase2_sha"] = basis_sha(kopi, ric.FASE2_GRUNDLAG)
    db = S3Runner(options["s3_manifester"])
    with pytest.raises(ric.KaedeFejl, match="KAEDE_FORSLAG_IKKE_GODKENDT"):
        _koer(kopi, db, **options)
    assert db.stier() == []


def test_dobbelt_afgoerelse_afvises(inputs, tmp_path):
    """To afgørelser for samme record (her med forskellig art) afvises: ellers afgjorde rækkefølgen udfaldet."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "hold_tilbage"})
    fil = afg["krydstjek_afgoerelser"]
    indhold = read(fil)
    indhold["afgoerelser"].append({**indhold["afgoerelser"][0], "art": "kort", "valg": "par_forkert"})
    write(fil, indhold)
    afg["krydstjek_afgoerelser_sha"] = hashlib.sha256(fil.read_bytes()).hexdigest()
    res = _koer(kopi, S3Runner(options["s3_manifester"]), **options, **afg)
    assert res["fejl"].startswith("KAEDE_KRYDSTJEK_AFGOERELSER_UGYLDIG") and "samme record" in res["fejl"]


def test_afgoerelse_bindes_til_afvigelsen_i_kaeden(inputs, tmp_path):
    """Afvigerens input_sha256 i rapporten er afvigelse_input_sha256 over S4-operationens grundlag; en afgørelse om
    afvigelsen fra en anden forælder er forældet, står i rapporten, og kæden venter stadig."""
    import krydstjek_placering as kt

    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    trin = _placeringstrin(kopi)
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    afviger = stoppet["krydstjek"]["afviger"][0]
    op = next(o for o in read(kopi / trin["manifest"])["operations"] if o["source_record_key"] == b_key)
    grundlag = {k: op[k] for k in ric.bim.PLACERING_NOEGLER}
    assert afviger["par_kilde"] == "klausul"
    assert afviger["input_sha256"] == kt.afvigelse_input_sha256(afviger, grundlag)
    anden = {**afviger, "foraelder": "test:en-anden-forælder"}
    stoppet["krydstjek"]["afviger"][0] = {**afviger, "input_sha256": kt.afvigelse_input_sha256(anden, grundlag)}
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg-forkert-par", {b_key: "par_forkert"})
    res = _koer(kopi, S3Runner(options["s3_manifester"]), **options, **afg)
    assert res["status"] == "venter_paa_krydstjek"
    assert res["krydstjek"]["forældede_afgoerelser"] == [b_key] and res["krydstjek"]["par_forkert"] == []
    assert [a["record_key"] for a in res["krydstjek"]["afviger"]] == [b_key]


@pytest.mark.parametrize("valg", ["hold_tilbage", "par_forkert"])
def test_et_krydstjeksvar_uden_aktuel_afvigelse_stopper_foer_s4(inputs, tmp_path, valg):
    """Review af 80200407: er den sidste afvigelse lukket, men et andet svar er forældet, gik S4 videre og placerede en post, redaktøren ville holde tilbage."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "par_forkert"})
    fil = afg["krydstjek_afgoerelser"]
    indhold = read(fil)
    egen = indhold["afgoerelser"][0]
    indhold["afgoerelser"].append({**egen, "valg": valg, "noegle": {**egen["noegle"], "record_key": f_key}})
    write(fil, indhold)
    afg["krydstjek_afgoerelser_sha"] = hashlib.sha256(fil.read_bytes()).hexdigest()
    db = S3Runner(options["s3_manifester"])
    res = _koer(kopi, db, **options, **afg)
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KRYDSTJEK_SVAR_FORAELDET") and f_key in res["fejl"], res
    assert not any(p.endswith(_placeringstrin(kopi)["manifest"]) for p in db.stier()) and not (kopi / ric.KRYDSTJEK_BUNDET).exists()


@pytest.mark.parametrize("valg", ["hold_tilbage", "par_forkert"])
def test_et_krydstjeksvar_bliver_ikke_foraeldet_af_at_s4_er_skrevet(inputs, tmp_path, valg):
    """Afgørelsesfilen er bundet, når porten er passeret, og må ikke ændres: en genkørsel med S4's placeringer i databasen skal stadig nå igennem."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: valg})
    assert _koer(kopi, S3Runner(options["s3_manifester"]), **options, **afg)["status"] == "faerdig"
    assert (kopi / ric.KRYDSTJEK_BUNDET).exists()
    nu = {**json.loads(options["psql"].svar[1]), "placerede": [f_key] if valg == "hold_tilbage" else [f_key, b_key]}
    res = _koer(kopi, S3Runner(options["s3_manifester"]), **{**options, "psql": FakePsql(nu)}, **afg)
    assert res["status"] == "faerdig" and res["krydstjek"]["forældede_afgoerelser"] == [], res


@pytest.mark.parametrize("valg", ["hold_tilbage", "par_forkert"])
def test_et_foraeldet_krydstjeksvar_i_den_bundne_fil(inputs, tmp_path, valg):
    """Filen er bundet, og afvigelsen er siden forsvundet: filen kan ikke rettes, så et forældet `par_forkert` vises kun. Et forældet `hold_tilbage` stopper stadig."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: valg})
    assert _koer(kopi, S3Runner(options["s3_manifester"]), **options, **afg)["status"] == "faerdig"
    nu = {**json.loads(options["psql"].svar[1]), "klausuler": [], "placerede": []}
    res = _koer(kopi, S3Runner(options["s3_manifester"]), **{**options, "psql": FakePsql(nu)}, **afg)
    assert res["krydstjek"]["forældede_afgoerelser"] == [b_key]
    if valg == "par_forkert":
        assert res["status"] == "faerdig", res
    else:
        assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KRYDSTJEK_SVAR_FORAELDET"), res


def test_par_forkert_beholder_placering(inputs, tmp_path):
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    mappe, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "par_forkert"})
    db = S3Runner(options["s3_manifester"])
    fortsat = _koer(kopi, db, **options, **afg)
    assert fortsat["status"] == "faerdig", fortsat.get("fejl")
    assert fortsat["krydstjek"]["par_forkert"] == [b_key] and fortsat["krydstjek"]["uafklaret"] == []
    assert b_key in fortsat["krydstjek"]["utestet"] and "afledte_manifester" not in fortsat["krydstjek"]
    assert not any("afledt" in p for p in db.stier()) and not list(mappe.glob("afledt-*"))


def test_preview_og_manifest_uenige_stopper(inputs, tmp_path):
    """Previewet siger barnets slægtled = forælderens + 1 (2), men S4-manifestet skriver samme slægtled som forælderen
    (1): porten tester det, S4 skriver, og kræver enighed; kæden stopper, før S4 påbegyndes."""
    kopi, f_key, _, options = _gate(inputs, tmp_path, preview_gen=1, manifest_gen=0)
    options.update(_eksport(tmp_path, kopi, f_key))
    db = S3Runner(options["s3_manifester"])
    res = _koer(kopi, db, **options)
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KRYDSTJEK_GRUNDLAG_AFVIGER")
    assert "generation_local" in res["fejl"]
    assert not any(p.endswith("/08.json") or p.endswith(_placeringstrin(kopi)["manifest"]) for p in db.stier())


def test_hold_tilbage_paa_placeret_stopper(inputs, tmp_path):
    """En genkørsel, hvor barnet allerede har en placering: hold_tilbage kan ikke fjerne den, så kæden stopper."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key, placerede=[b_key]))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    assert stoppet["status"] == "venter_paa_krydstjek"
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "hold_tilbage"})
    db = S3Runner(options["s3_manifester"])
    res = _koer(kopi, db, **options, **afg)
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KRYDSTJEK_ALLEREDE_PLACERET")
    assert b_key in res["fejl"]
    assert not any(p.endswith("/08.json") or "afledt" in p for p in db.stier())


def test_alle_holdt_trin_springes(inputs, tmp_path):
    """Begge placeringer afviger og holdes tilbage: trinnet har ingen operation tilbage og springes eksplicit over
    (ikke KAEDE_KLASSE_AFVIGER), og kæden er færdig."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key, klausuler=[(f_key, 2), (b_key, 1)]))
    trin = _placeringstrin(kopi)
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    assert sorted(a["record_key"] for a in stoppet["krydstjek"]["afviger"]) == sorted([f_key, b_key])
    mappe, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {f_key: "hold_tilbage", b_key: "hold_tilbage"})
    db = S3Runner(options["s3_manifester"], forbudt=[kopi / trin["manifest"]])
    res = _koer(kopi, db, **options, **afg)
    assert res["status"] == "faerdig", res.get("fejl")
    assert res["krydstjek"]["trin_sprunget_alle_holdt"] == [trin["navn"]]
    assert res["krydstjek"]["uafklaret"] == sorted([f_key, b_key])
    assert res["trin"][-1] == {"navn": trin["navn"], "klasse": "record_placement", "proeve": None, "exit": None,
                               "status": "trin_sprunget_alle_holdt"}
    assert not any(p.endswith(trin["manifest"]) or "afledt" in p for p in db.stier())
    assert not list(mappe.glob("afledt-*"))


def test_afledt_manifest_autoriseres(inputs, tmp_path):
    """Autorisationsbenet: runneren får det afledte manifests sti og sha (prøve og anvendelse), aldrig originalens."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    trin = _placeringstrin(kopi)
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    mappe, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "hold_tilbage"})
    koersel = read(kopi / ric.ORIGINAL)
    for s in koersel["steps"]:
        if s["navn"] == trin["navn"]:
            s["authorization"] = {"id": str(uuid.UUID(int=0x4242))}
    write(kopi / "kaede-koersel.json", koersel)
    afledt = mappe / f"afledt-{Path(trin['manifest']).stem}.json"
    db = S3Runner(options["s3_manifester"], finalized=[afledt], forbudt=[kopi / trin["manifest"]])
    res = _koer(kopi, db, kaede="kaede-koersel.json", **options, **afg)
    assert res["status"] == "faerdig", res.get("fejl")
    sha = res["krydstjek"]["afledte_manifester"][trin["navn"]]["afledt_manifest_sha256"]
    original_sha = res["krydstjek"]["afledte_manifester"][trin["navn"]]["original_manifest_sha256"]
    kald = [a for a in db.argv if a[a.index("--manifest") + 1] == str(afledt)]
    assert [("--dry-run" in a, "--apply" in a) for a in kald] == [(True, False), (False, True)]
    assert all(a[a.index("--manifest-sha256") + 1] == sha for a in kald)
    assert json.loads(kald[1][kald[1].index("--authorization") + 1]) == {"id": str(uuid.UUID(int=0x4242))}
    assert res["trin"][-1]["status"] == "finalized"
    assert not any(str(kopi / trin["manifest"]) in a or original_sha in a for a in db.argv)


def test_hold_tilbage_paa_frisk_kaede_virker(inputs, tmp_path):
    """En frisk kæde (intet placeret): hold_tilbage virker uden nogen prøve af originalen (runneren
    fejler, hvis kæden rører den), og kæden er færdig."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    trin = _placeringstrin(kopi)
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "hold_tilbage"})
    db = S3Runner(options["s3_manifester"], forbudt=[kopi / trin["manifest"]])
    res = _koer(kopi, db, **options, **afg)
    assert res["status"] == "faerdig", res.get("fejl")
    assert res["krydstjek"]["hold_tilbage"] == [b_key] and res["krydstjek"]["uafklaret"] == [b_key]


def test_krydstjek_eksport_koeres_efter_s3_og_foer_s4(inputs, tmp_path):
    """Task 20a (review): eksporten er kun frisk, hvis porten kører den efter S3-replayet og før første S4-runnerkald."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    _, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg", {b_key: "par_forkert"})
    forloeb = []
    db, psql = S3Runner(options["s3_manifester"]), options["psql"]

    def runner(argv):
        forloeb.append(("runner", argv[argv.index("--manifest") + 1]))
        return db(argv)

    def psql_kald(fil, variabler):
        forloeb.append(("psql", fil.name))
        return psql(fil, variabler)

    res = _koer(kopi, runner, **{**options, "psql": psql_kald}, **afg)
    assert res["status"] == "faerdig", res.get("fejl")
    s3 = {str(p) for p in options["s3_manifester"]}
    s4 = {str(kopi / s["manifest"]) for s in read(kopi / ric.ORIGINAL)["steps"]
          if s["klasse"] in ("header_evidence", "record_placement")}
    i_psql = forloeb.index(("psql", "foraeldre_par_eksport.sql"))
    assert [k for k, _ in forloeb].count("psql") == 1
    assert max(i for i, (k, sti) in enumerate(forloeb) if k == "runner" and sti in s3) < i_psql
    assert i_psql < min(i for i, (k, sti) in enumerate(forloeb) if k == "runner" and sti in s4)


def test_krydstjek_eksport_frisk_ved_porten(inputs, tmp_path):
    """Task 20: porten kører selv eksporten mod databasen. Kørsel 1 anvender S4 (D1 placerer forælderen F); kørsel 2 uden
    noget lokalt spor og med en ældre, ugyldig eksportfil i mappen får databasens aktuelle tilstand (F placeret), og en
    afgørelse hold_tilbage på F stopper med ALLEREDE_PLACERET i stedet for at melde F uafklaret."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path)
    options.update(_eksport(tmp_path, kopi, f_key))
    trin = _placeringstrin(kopi)
    stoppet = _koer(kopi, S3Runner(options["s3_manifester"]), **options)
    mappe, afg = _afgoerelsesfil(tmp_path, kopi, stoppet, "afg-1", {b_key: "hold_tilbage"})
    koersel = read(kopi / ric.ORIGINAL)
    for s in koersel["steps"]:
        if s["navn"] == trin["navn"]:
            s["authorization"] = {"id": str(uuid.UUID(int=0x4243))}
    write(kopi / "kaede-koersel.json", koersel)
    d1 = mappe / f"afledt-{Path(trin['manifest']).stem}.json"
    foerste = _koer(kopi, S3Runner(options["s3_manifester"], finalized=[d1]), kaede="kaede-koersel.json",
                    **options, **afg)
    assert foerste["status"] == "faerdig", foerste.get("fejl")
    assert [p.name for p in kopi.glob("*kvittering*")] == []   # kæden skriver ingen lokale spor af anvendelsen
    (kopi / "kopi-eksport.json").write_text("ikke json")   # en ældre eksportfil læses aldrig
    nu = {**json.loads(options["psql"].svar[1]), "placerede": [f_key], "klausuler": [
        {"record_key": k, "occurrence_id": "o-" + k, "char_from": 0, "char_to": 20, "ref": _ref(nr)}
        for k, nr in ((f_key, 2), (b_key, 1))]}
    # Afgørelsernes input_sha256 hentes fra en venteprøve (egen fake), så den kontrollerede kørsel kalder psql én gang.
    venter = _koer(kopi, S3Runner(options["s3_manifester"]), kaede="kaede-koersel.json",
                   **{**options, "psql": FakePsql(nu)})
    assert venter["status"] == "venter_paa_krydstjek", venter
    _, afg2 = _afgoerelsesfil(tmp_path, kopi, venter, "afg-2", {f_key: "hold_tilbage", b_key: "hold_tilbage"})
    psql = FakePsql(nu)
    res = _koer(kopi, S3Runner(options["s3_manifester"], forbudt=[kopi / trin["manifest"]]),
                kaede="kaede-koersel.json", **{**options, "psql": psql}, **afg2)
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KRYDSTJEK_ALLEREDE_PLACERET"), res
    assert "uafklaret" not in res.get("krydstjek", {})
    assert psql.kald == [(ric.HER / "foraeldre_par_eksport.sql", {"import_id": IMPORT_ID})]


def test_krydstjek_eksport_psql_fejl_stopper_foer_s4(inputs, tmp_path):
    """psql med returkode 1: KAEDE_KRYDSTJEK_EKSPORT_FEJL uden stderr-teksten (den kan citere en værdi og står i den private fejlfil); ingen runnerkald for S4."""
    kopi, f_key, _, options = _gate(inputs, tmp_path)
    psql = FakePsql(kode=1, stdout="hemmeligt-fornavn", stderr="psql: forbindelsen afvist\nmere\n")
    db = S3Runner(options["s3_manifester"])
    res = _koer(kopi, db, **{**options, "psql": psql})
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KRYDSTJEK_EKSPORT_FEJL"), res
    assert "forbindelsen afvist" not in str(res) and "hemmeligt-fornavn" not in str(res) and ric.FEJLFIL in res["fejl"]
    assert "forbindelsen afvist" in (kopi / ric.FEJLFIL).read_text(encoding="utf-8")
    assert len(psql.kald) == 1 and not any(p.endswith("/08.json") or p.endswith(_placeringstrin(kopi)["manifest"])
                                           for p in db.stier())


def test_krydstjek_eksport_ikke_json_stopper_foer_s4(inputs, tmp_path):
    """psql-uddata, der ikke er streng JSON, giver samme fejlkode; uddata (fornavne) optræder ikke i fejlen."""
    kopi, f_key, _, options = _gate(inputs, tmp_path)
    db = S3Runner(options["s3_manifester"])
    res = _koer(kopi, db, **{**options, "psql": FakePsql(kode=0, stdout="Fornavnet Testa {")})
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KRYDSTJEK_EKSPORT_FEJL"), res
    assert "Testa" not in str(res)
    assert not any(p.endswith(_placeringstrin(kopi)["manifest"]) for p in db.stier())


def test_standard_psql_argv(monkeypatch, tmp_path):
    set_ = {}

    def fake_run(argv, **kw):
        set_["argv"], set_["kw"] = argv, kw
        return subprocess.CompletedProcess(argv, 3, "ud", "fejl")

    monkeypatch.setattr(ric.subprocess, "run", fake_run)
    fil = tmp_path / "x.sql"
    assert ric.standard_psql(fil, {"b": "2", "a": "1"}) == (3, "ud", "fejl")
    assert set_["argv"] == ["psql", "-d", "keepalives_idle=30 keepalives_interval=10 keepalives_count=3", "-q", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose",
                            "-v", "a=1", "-v", "b=2",
                            "-c", "SET statement_timeout = '15min'", "-f", str(fil)]
    assert set_["kw"] == {"capture_output": True, "text": True, "encoding": "utf-8"}


@pytest.mark.parametrize("lokal", [None, {"PGHOST": "/tmp/x"}])
def test_standard_runner_faar_samme_tidsgraense(monkeypatch, lokal):
    set_ = {}
    monkeypatch.setattr(ric.subprocess, "run", lambda argv, **kw: set_.update(argv=argv) or subprocess.CompletedProcess(argv, 0, "", ""))
    ric.standard_runner(["--manifest", "m.json", "--dry-run"], lokal=lokal)
    assert set_["argv"][-5:] == ["--manifest", "m.json", "--dry-run", "--tidsgraense-min", "15"]


@pytest.mark.parametrize("fejl", [FileNotFoundError("psql"), UnicodeDecodeError("utf-8", b"\xff", 0, 1, "x")])
def test_krydstjek_eksport_psql_kan_ikke_koere_er_kaedefejl(fejl):
    """psql mangler, eller uddata er ikke UTF-8: KAEDE_KRYDSTJEK_EKSPORT_FEJL, ikke en traceback (review af 20a)."""
    def psql(fil, variabler):
        raise fejl

    with pytest.raises(ric.KaedeFejl) as e:
        ric._frisk_eksport(psql, {"import_id": IMPORT_ID})
    assert e.value.kode == "KAEDE_KRYDSTJEK_EKSPORT_FEJL"


def test_hold_tilbage_kun_eget_trin():
    """To placeringstrin: en tilbageholdt record trækkes kun fra trinnet, der ejer dens operation, og kun dét trins
    tælling justeres; et trin, hvor alt holdes tilbage, giver None (springes over)."""
    def manifest(keys):
        ops = [{"element_id": "record-placement:" + k, "dependency_class": "record_placement", "source_record_key": k}
               for k in keys]
        return {"operations": ops, "expected_counts": {"record_placement": len(keys), "source_evidence": 0},
                "provenance": {"afgoerelser": {"skrevet": len(keys), "sprunget_over": 0}}}

    trin = {"S4-a": ("a" * 64, manifest(["p:1", "p:2"])), "S4-b": ("b" * 64, manifest(["q:1", "q:2"]))}
    fordeling = ric.fordel_tilbageholdte(trin, ["q:2"])
    assert fordeling == {"S4-b": ["q:2"]}
    ny = ric.afled_placeringsmanifest(trin["S4-b"][1], fordeling["S4-b"], "record_placement")
    assert [o["source_record_key"] for o in ny["operations"]] == ["q:1"]
    assert ny["expected_counts"] == {"record_placement": 1, "source_evidence": 0}
    assert ny["provenance"]["afgoerelser"] == {"skrevet": 1, "sprunget_over": 1}
    assert ny["manifest_content_sha256"] == ric.bim._sha({k: v for k, v in ny.items() if k != "manifest_content_sha256"})
    assert ric.fordel_tilbageholdte(trin, ["p:1", "p:2", "q:1"]) == {"S4-a": ["p:1", "p:2"], "S4-b": ["q:1"]}
    assert ric.afled_placeringsmanifest(trin["S4-a"][1], ["p:1", "p:2"], "record_placement") is None
    with pytest.raises(ric.KaedeFejl, match="KAEDE_KRYDSTJEK_AFGOERELSE_UKENDT"):
        ric.fordel_tilbageholdte(trin, ["r:1"])


def test_afledning_skrivefejl_er_kaedefejl(tmp_path):
    """Den afledte fil skrives privat: et symlink på målet og en skrivefejl giver KAEDE_KRYDSTJEK_AFLEDNING_FEJL."""
    maal = tmp_path / "andet.json"
    maal.write_text("{}")
    link = tmp_path / "afledt-09.json"
    link.symlink_to(maal)
    with pytest.raises(ric.KaedeFejl, match="KAEDE_KRYDSTJEK_AFLEDNING_FEJL"):
        ric._skriv_afledt(link, b"{}")
    assert maal.read_text() == "{}"
    with pytest.raises(ric.KaedeFejl, match="KAEDE_KRYDSTJEK_AFLEDNING_FEJL"):
        ric._skriv_afledt(tmp_path / "findes-ikke" / "afledt.json", b"{}")


def _eksportfejl(inputs, tmp_path, *aendringer):
    """Kør porten med hver ændrede eksport; returnerer fejlene (kæden stopper før S4, ingen undtagelse)."""
    kopi, f_key, _, options = _gate(inputs, tmp_path)
    fejl = []
    for i, aendr in enumerate(aendringer):
        db = S3Runner(options["s3_manifester"])
        res = _koer(kopi, db, **options, **_eksport(tmp_path, kopi, f_key, aendr=aendr))
        assert res["status"] == "stoppet", res
        assert not any(p.endswith("/08.json") for p in db.stier())
        fejl.append(res["fejl"])
    assert all(f.startswith("KAEDE_KRYDSTJEK_EKSPORT_UGYLDIG") for f in fejl), fejl
    return fejl


def test_afkortet_eksport_afvises(inputs, tmp_path):
    """En eksport, der mangler en af importens records (afkortet), eller har en fremmed, afvises."""
    def mangler(e):
        e["records"].pop()

    def fremmed(e):
        e["records"].append({"record_key": "test:fremmed", "occurrence_id": str(uuid.UUID(int=0x0DDD))})

    fejl = _eksportfejl(inputs, tmp_path, mangler, fremmed, lambda e: e.pop("records"))
    assert "1 mangler, 0 fremmede" in fejl[0] and "0 mangler, 1 fremmede" in fejl[1]
    assert "records, klausuler og s3_navne skal være lister" in fejl[2]


def test_navn_uden_vaerdi_afvises(inputs, tmp_path):
    """Codex' prøve: ingen klausuler og én person.name-række uden navneværdi åbner ikke porten."""
    def tom(e):
        e["klausuler"] = []
        e["s3_navne"] = [{**e["s3_navne"][0], "fornavn": ""}]

    def uden(e):
        e["klausuler"] = []
        e["s3_navne"] = [{k: v for k, v in e["s3_navne"][0].items() if k != "fornavn"}]

    def forkert_praedikat(e):
        e["s3_navne"].append({**e["s3_navne"][0], "predicate": "person.navn"})

    def relation_uden_usikker(e):
        e["s3_navne"].append({**e["s3_navne"][0], "predicate": "relation.child"})

    fejl = _eksportfejl(inputs, tmp_path, tom, uden, forkert_praedikat, relation_uden_usikker)
    assert "s3_navne[0]: fornavn skal være en ikke-tom tekst" in fejl[0] and "s3_navne[0]: fornavn" in fejl[1]
    assert "s3_navne[1]: predicate" in fejl[2] and "s3_navne[1]: usikker skal være bool" in fejl[3]


def test_ref_med_tekst_nr_afvises(inputs, tmp_path):
    """Et fejlformet ref (nr_from = "x") giver kædens fejlkode med rækkens indeks, ikke en ValueError."""
    def tekst_nr(e):
        e["klausuler"][0]["ref"]["nr_from"] = "x"

    def bool_antal(e):
        e["klausuler"][0]["ref"]["count"] = True

    def ref_liste(e):
        e["klausuler"][0]["ref"] = [2]

    def uncertain_tekst(e):
        e["klausuler"][0]["ref"]["uncertain"] = "nej"

    fejl = _eksportfejl(inputs, tmp_path, tekst_nr, bool_antal, ref_liste, uncertain_tekst)
    assert all("klausuler[0]: ref er fejlformet" in f for f in fejl), fejl


def test_klausul_spaend_ugyldigt_afvises(inputs, tmp_path):
    def spaend(cf, ct):
        def aendr(e):
            e["klausuler"][0].update(char_from=cf, char_to=ct)
        return aendr

    def occurrence_tal(e):
        e["klausuler"][0]["occurrence_id"] = 7

    fejl = _eksportfejl(inputs, tmp_path, spaend(5, 5), spaend(-1, 4), spaend(0, True), spaend("0", 4), spaend(9, 3),
                        occurrence_tal)
    assert all("klausuler[0]: char_from/char_to" in f for f in fejl[:5]), fejl
    assert "klausuler[0]: record_key og occurrence_id skal være tekst" in fejl[5]

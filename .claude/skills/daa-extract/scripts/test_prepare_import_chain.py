"""7b L1a-forberedelse med opdigtede records og en runner uden DB."""
from collections import Counter
import hashlib
import json
import shutil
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
    eksport = write(tmp_path / "krydstjek-eksport.json", {"import_id": IMPORT_ID, "klausuler": [], "s3_navne": [navn]})
    eksport_sha = hashlib.sha256(eksport.read_bytes()).hexdigest()
    options = {**phase2, "s3_manifester": manifests, "s3_pakke_sha": frozen_sha, "krydstjek_eksport": eksport,
               "krydstjek_eksport_sha": eksport_sha}
    assert run_chain(chain_path, modus="apply", runner=replay, **options)["status"] == "stoppet"
    assert not any(path.endswith("/08.json") for path in calls)
    calls.clear()
    second_status = "already_applied"
    done = run_chain(chain_path, modus="apply", runner=replay, **options)
    assert done["status"] == "faerdig"
    assert done["s3_batch_ids"] == {"person_post": str(uuid.UUID(int=1)), "slaegt_tekst": str(uuid.UUID(int=2))}
    assert calls[-4:-2] == [str(path) for path in manifests]
    assert done["krydstjek"]["afviger"] == [] and done["krydstjek"]["ok"] == 0

    # Krydstjekket er en port: uden eksport stopper kæden, og en afviger giver venter_paa_krydstjek før S4.
    calls.clear()
    manglende = {k: v for k, v in options.items() if k != "krydstjek_eksport"}
    assert run_chain(chain_path, modus="apply", runner=replay, **manglende)["fejl"].startswith("KAEDE_KRYDSTJEK_MANGLER")
    # Eksportens grundlag: forkert sha, tom eksport, anden import og fremmed record afvises.
    def eksport_fejl(indhold, sha=None):
        fil = write(tmp_path / "eksport-fejl.json", indhold)
        res = run_chain(chain_path, modus="apply", runner=replay, **{
            **options, "krydstjek_eksport": fil, "krydstjek_eksport_sha": sha or hashlib.sha256(fil.read_bytes()).hexdigest()})
        return res["fejl"]

    assert eksport_fejl({"import_id": IMPORT_ID, "klausuler": [], "s3_navne": [navn]}, "0" * 64).startswith(
        "KAEDE_KRYDSTJEK_EKSPORT_UGYLDIG")   # forkert_eksport_sha_afvises
    assert "tom eksport" in eksport_fejl({"import_id": IMPORT_ID, "klausuler": [], "s3_navne": []})
    assert "import_id" in eksport_fejl({"import_id": "andet", "klausuler": [], "s3_navne": [navn]})
    assert "uden for previewet" in eksport_fejl({"import_id": IMPORT_ID, "klausuler": [],
                                                "s3_navne": [navn, {**navn, "record_key": "fremmed"}]})
    assert not any(path.endswith("/08.json") for path in calls)

    # Krydstjekket med den rigtige port (ingen stub): to placeringer i samme linje og samme slægtled = en afviger.
    kopi = tmp_path / "kopi"
    shutil.copytree(second, kopi)
    prev = read(kopi / "preview.json")
    foraelder, barn = sorted((e for e in prev["elementer"] if e["dependency_class"] == "record_placement"),
                             key=lambda e: e["noegle"]["record_key"])
    barn["grundlag"].update(slaegt_slug=foraelder["grundlag"]["slaegt_slug"], entry_code=foraelder["grundlag"]["entry_code"],
                            printed_number="2", generation_local=foraelder["grundlag"]["generation_local"])
    write(kopi / "preview.json", prev)
    grundlag = read(kopi / ric.FASE2_GRUNDLAG)
    (kopi / ric.FASE2_GRUNDLAG).write_bytes(ric.grundlag_bytes({n: (kopi / n).read_bytes() for n in grundlag}))
    kopi_kaede = kopi / "kaede.json"
    f_key, b_key = foraelder["noegle"]["record_key"], barn["noegle"]["record_key"]
    ref = {"count": 1, "sex": None, "uncertain": False, "gen_local": None, "gen_through": None, "section": None,
           "nr_from": 2, "nr_to": 2}
    klausul = {"record_key": f_key, "occurrence_id": "o-1", "char_from": 0, "char_to": 20, "ref": ref}
    kopi_eksport = write(tmp_path / "kopi-eksport.json", {
        "import_id": IMPORT_ID, "klausuler": [klausul], "s3_navne": [{**navn, "record_key": f_key}]})
    kopi_options = {**options, "fase2_sha": basis_sha(kopi, ric.FASE2_GRUNDLAG), "krydstjek_eksport": kopi_eksport,
                    "krydstjek_eksport_sha": hashlib.sha256(kopi_eksport.read_bytes()).hexdigest()}
    calls.clear()
    stoppet = run_chain(kopi_kaede, modus="apply", runner=replay, **kopi_options)
    assert stoppet["status"] == "venter_paa_krydstjek" and ric.EXIT[stoppet["status"]] == 5
    assert stoppet["krydstjek"]["afviger"] == [{"record_key": b_key, "foraelder": f_key, "forskel": "0"}]
    assert not any(path.endswith("/08.json") for path in calls)   # S4 er ikke påbegyndt

    from afgoerelsespakke import SCHEMA_VERSION, input_sha256
    kopi_pakke = read(kopi / "pakke.json")
    pid = next(a["profile_id"] for a in kopi_pakke["afgoerelser"] if a["noegle"].get("klasse") == "record_placement")

    def afgoerelsesfil(navn_, valg):
        mappe = tmp_path / navn_
        mappe.mkdir()
        fil = write(mappe / "afgoerelser.json", {
            "schema_version": SCHEMA_VERSION, "import_key": "krydstjek-test", "runner_output": [],
            "profiles": [p for p in kopi_pakke["profiles"] if p["profile_id"] == pid],
            "afgoerelser": [{"noegle": {"record_key": b_key, "klasse": "record_placement"}, "art": barn["art"],
                             "valg": valg, "input_sha256": input_sha256(barn["art"], barn["grundlag"]),
                             "profile_id": pid, "begrundelse": "opdigtet"}]})
        return mappe, {**kopi_options, "krydstjek_afgoerelser": fil,
                       "krydstjek_afgoerelser_sha": hashlib.sha256(fil.read_bytes()).hexdigest()}

    # kaede_afviser_forkert_afgoerelses_sha
    _, med = afgoerelsesfil("afg-forkert-sha", "hold_tilbage")
    med["krydstjek_afgoerelser_sha"] = "0" * 64
    assert run_chain(kopi_kaede, modus="apply", runner=replay, **med)["fejl"].startswith(
        "KAEDE_KRYDSTJEK_AFGOERELSER_UGYLDIG")

    # kaede_venter_og_fortsaetter_med_afgoerelser + hold_tilbage_justerer_expected_count
    mappe, med = afgoerelsesfil("afg-hold", "hold_tilbage")
    calls.clear()
    fortsat = run_chain(kopi_kaede, modus="apply", runner=replay, **med)
    assert fortsat["status"] == "faerdig", fortsat.get("fejl")
    rapport = fortsat["krydstjek"]
    assert rapport["afviger"] == [] and rapport["uafklaret"] == [b_key] and rapport["hold_tilbage"] == [b_key]
    afledt = mappe / "afledt-09.json"
    manifest = read(afledt)
    assert hashlib.sha256(afledt.read_bytes()).hexdigest() == rapport["afledt_manifest_sha256"]
    assert rapport["original_manifest_sha256"] != rapport["afledt_manifest_sha256"]
    assert manifest["expected_counts"]["record_placement"] == 1 and len(manifest["operations"]) == 1
    assert manifest["operations"][0]["source_record_key"] == f_key
    assert str(afledt) in calls and rapport["afgoerelser_sha256"] == med["krydstjek_afgoerelser_sha"]
    assert read(kopi / "manifester" / "09.json")["expected_counts"]["record_placement"] == 2   # originalen er urørt

    # par_forkert_beholder_placering: parret afvises, placeringen står i S4 (utestet), intet afledt manifest.
    mappe, med = afgoerelsesfil("afg-forkert", "par_forkert")
    calls.clear()
    fortsat = run_chain(kopi_kaede, modus="apply", runner=replay, **med)
    assert fortsat["status"] == "faerdig", fortsat.get("fejl")
    assert fortsat["krydstjek"]["par_forkert"] == [b_key] and fortsat["krydstjek"]["uafklaret"] == []
    assert b_key in fortsat["krydstjek"]["utestet"] and not (mappe / "afledt-09.json").exists()
    assert not any("afledt" in path for path in calls)
    wrong = read(manifests[1])
    wrong["operations"][0]["source_record_key"] = "ukendt"
    write(manifests[1], wrong)
    mismatch = run_chain(chain_path, modus="apply", runner=replay, **options)
    assert mismatch["fejl"] == "KAEDE_S3_GRUNDLAG_AFVIGER"

    write(out, {**result, "runner_output": rows[:-1]})
    assert main([*argv, str(tmp_path / "incomplete")]) == 2
    assert not (tmp_path / "incomplete").exists()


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

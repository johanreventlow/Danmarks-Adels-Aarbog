"""En opdigtet flok-stamtavle gennem importkædens forberedelse — kun opdigtede personer (repoet er offentligt)."""
from __future__ import annotations

from collections import Counter
import hashlib
import re

import pytest

import build_clause_ledger
import claude_profil
import flok_s1
import kildetekst_af_ocr as ko
import reimport_profile as rp
import run_import_chain as ric
import segment_flok
from flok_s4 import overskrifter
from test_flok_s4 import AELDRE, LED, RETTELSER_FORTL, TEKST_FORTL
from test_prepare_import_chain import IMPORT_ID, basis_sha, l1b_profiler, mention_export, read, resume, run_chain, write

KLASSISK = "daa-1948-klassisk-v1"
KLASSER = [("persona", "record_persona_create"), ("header", "header_evidence"), ("placering", "record_placement")]


def flok_filer(m, *, tekst=AELDRE, indledning=LED, behold=(), form="klassisk", rettelser=None, claude=KLASSISK):
    """Inputfiler og profiler for en flok-stamtavle.  Returnerer (argumenter uden --ud-mappe, filer pr. slot)."""
    r = flok_s1.s1_poster(tekst, list(indledning), slaegtskode="PX", behold_bindestreg=list(behold), form=form, rettelser=rettelser)
    kildetekst, sha = r["kildetekst"], r["kildetekst_sha256"]
    (m / "verificeret.txt").write_text(tekst, encoding="utf-8")
    (m / "rendition.txt").write_text(kildetekst, encoding="utf-8")
    write(m / "indledning.json", {"poster": list(indledning)})
    write(m / "samlede.json", {"behold_bindestreg": list(behold)})
    n, koder = len(r["poster"]), sorted({p["linjekode"] for p in r["poster"]})
    sider = [int(x) for x in re.findall(r"(?m)^### PAGE (\d+) ###$", kildetekst)]
    cfg = {"citation_label_template": "side {page_from}", "extractor_version": "px", "observation_extraction_method": "px",
           "rendition_key": "px-tekst", "rendition_kind": "ocr_text", "run_key_prefix": "px:", "schema_version": "px",
           "rendition_metadata": {"edition": "px", "kilde_sha256": hashlib.sha256(tekst.encode()).hexdigest(), "pages": sider}}
    if form != "klassisk":
        cfg["rendition_metadata"]["flok_form"] = form
    if rettelser:
        cfg["rendition_metadata"]["flok_rettelser_sha256"] = hashlib.sha256(write(m / "rettelser.json", rettelser).read_bytes()).hexdigest()
    base = {"source_id": 77, "profile_version": "px-v1"}
    regler = claude_profil.klausulregler(claude_profil.load_profile(claude))["version"]
    filer = {}

    def add(slot, navn, **felter):
        filer.setdefault(slot, []).append(write(m / f"{navn}.json", {**base, "profile_id": navn, **felter}))

    add("struktur", "struktur", profile_schema_version=rp.STRUCTURE_PROFILE_SCHEMA_VERSION,
        writer_config={"writer_kind": "structure", "structure_profile_version": "px-v1"},
        struktur={"slaegt": {"slug": "px", "navn": "-", "sorteringsnavn": "-"}, "rod": {"navn": "-", "slaegtsnavn": "-"},
                  "skema": {"kind": "stamtavle", "label": "-"},
                  "linjer": [{"kode": k, "canonical_label": k, "navn": "-", "sort_order": i} for i, k in enumerate(koder, 1)]})
    for kind, antal in (("person_post", n), ("slaegt_tekst", 1)):
        w = {**cfg, "helpost_observation_kind": kind}
        add("kilde", f"kilde-{kind}", profile_schema_version=rp.PROFILE_SCHEMA_VERSION, raw_text_sha256=sha, segment_version="px",
            writer_config=w, expected_counts={"source_evidence": antal, "person_creates": 0})
        add("klausul", f"klausul-{kind}", profile_schema_version=rp.CLAUSE_PROFILE_SCHEMA_VERSION, raw_text_sha256=sha,
            clause_rules_version=regler, segmenter_version=build_clause_ledger.segmenter_version(),
            writer_config={**w, "text_form": "folded_projection@anywhere"},
            expected_counts={"clause_evidence": antal, "source_evidence": 0, "person_creates": 0})
        add("forslag", f"forslag-{kind}", edition="px", operation="interpretation_proposal",
            writer_config={**w, "schema_version": "interpretation-proposal-manifest-v1"})
    antal = {"record_persona_create": n, "header_evidence": None, "record_placement": n}
    alle = sorted([*indledning, *segment_flok.segmenter(tekst, form, rettelser)["poster"]], key=lambda p: p["linjenumre"])
    antal["header_evidence"] = len(overskrifter(tekst, ko.omform(tekst, behold_bindestreg=list(behold), poster=alle), form)) + bool(indledning)
    for slot, cls in KLASSER:
        ekstra = {"header_profile": {"grammar": "flok", "entry_codes": koder, "run_key": "px-h", "slaegtskode": "PX"}} if slot == "header" else {}
        w = {**cfg, "helpost_observation_kind": "person_post", "persona_key_prefix": "px:"} if slot == "persona" else cfg
        add(slot, slot, profile_schema_version=next(s for s, k in ric.bim.PROFILSKEMA_KLASSE.items() if k == cls), raw_text_sha256=sha,
            writer_config=w, expected_counts={cls: antal[cls], "source_evidence": 0, "person_creates": 0}, **ekstra)
    args = ["--rendition", str(m / "rendition.txt"), "--verificeret", str(m / "verificeret.txt"), "--indledning", str(m / "indledning.json"),
            "--saml-orddeling", str(m / "samlede.json"), "--fortolkningsprofil", claude, "--import-id", IMPORT_ID, "--import-key", "px",
            *(["--flok-form", form] if form != "klassisk" else []),
            *(["--flok-rettelser", str(m / "rettelser.json")] if rettelser else []),
            *[a for slot, stier in filer.items() for sti in stier for a in (f"--{slot}-profil", str(sti))]]
    return args, filer


def koer(args, ud):
    from prepare_import_chain import main
    return main([*args, "--ud-mappe", str(ud)])


def test_hele_forberedelsen(tmp_path, capsys):
    args, _ = flok_filer(tmp_path)
    first, second = tmp_path / "first", tmp_path / "second"
    assert koer([*args, *l1b_profiler(tmp_path)], first) == 0, capsys.readouterr().err
    preview = read(first / "preview.json")
    antal = Counter(e["dependency_class"] for e in preview["elementer"])
    assert antal["record_placement"] == antal["record_persona_create"] == 10 and antal["source_evidence"] == antal["clause_evidence"] == 11
    assert antal["structure_create"] == 1
    placering = {e["noegle"]["record_key"]: e["grundlag"] for e in preview["elementer"] if e["dependency_class"] == "record_placement"}
    assert (placering["PX-A.3.II-2b"]["entry_code"], placering["PX-A.3.II-2b"]["generation_local"], placering["PX-A.3.II-2b"]["kuld_label"]) == ("A", 3, "II")
    assert "slaegt-tekst:px" in {e["noegle"].get("record_key") for e in preview["elementer"]}
    assert resume(first, write(tmp_path / "mentions.json", mention_export(preview)), second) == 0, capsys.readouterr().err
    rapport = run_chain(second / "kaede.json", modus="dry-run", runner=lambda _: (0, '{"status":"finalized"}', ""),
                        fase2_sha=basis_sha(second, ric.FASE2_GRUNDLAG))
    assert rapport["status"] == "faerdig" and len(rapport["trin"]) == 8


def test_fortloebende_form_med_udgavens_egne_regler(tmp_path, capsys):
    fortl = {"tekst": TEKST_FORTL, "indledning": (), "form": "fortloebende", "rettelser": RETTELSER_FORTL, "claude": "daa-1929-klassisk-v1"}
    args, _ = flok_filer(tmp_path, **fortl)
    assert koer(args, tmp_path / "ud") == 0, capsys.readouterr().err
    preview = read(tmp_path / "ud" / "preview.json")
    antal = Counter(e["dependency_class"] for e in preview["elementer"])
    assert antal["record_placement"] == antal["record_persona_create"] == 12 and antal["source_evidence"] == antal["clause_evidence"] == 13
    for flag in ("--flok-form", "--flok-rettelser"):
        i = args.index(flag)
        capsys.readouterr()
        assert koer(args[:i] + args[i + 2:], tmp_path / "ud2") == 2
        assert capsys.readouterr().err.strip() == "FORBEREDELSE_OPSTILLING_AFVIGER" and not (tmp_path / "ud2").exists()


def test_udgavens_regler_skal_passe_til_klausulprofilen(tmp_path, capsys):
    args, _ = flok_filer(tmp_path)
    args[args.index(KLASSISK)] = "daa-1929-klassisk-v1"
    assert koer(args, tmp_path / "ud") == 2 and capsys.readouterr().err.strip() and not (tmp_path / "ud").exists()


def aendr(sti, f):
    x = read(sti)
    f(x)
    write(sti, x)


@pytest.mark.parametrize("fejl, kode", [
    ("anden_kilde", "FORBEREDELSE_KILDETEKST_AFVIGER"), ("anden_rendition", "FORBEREDELSE_RENDITION_AFVIGER"),
    ("uden_ordvalg", "FORBEREDELSE_KILDETEKST_AFVIGER"), ("anden_slaegtskode", "FLOK_SLAEGTSKODE"),
    ("manglende_linje", "FLOK_S4_LINJER_AFVIGER"), ("segmentprofil", "FORBEREDELSE_SEGMENTPROFIL_AFVIGER"),
    ("uden_verificeret", "FORBEREDELSE_ARGUMENT_UGYLDIG"), ("begge_former", "FORBEREDELSE_ARGUMENT_UGYLDIG"),
    ("ukendt_regelsaet", "EXTRACTION_PROFILE_INVALID")])
def test_forberedelsen_stopper_uden_output(tmp_path, capsys, fejl, kode):
    args, filer = flok_filer(tmp_path)
    if fejl == "anden_kilde":
        with open(tmp_path / "verificeret.txt", "a", encoding="utf-8") as f:
            f.write("\n")
    elif fejl == "anden_rendition":
        with open(tmp_path / "rendition.txt", "a", encoding="utf-8") as f:
            f.write("\n")
    elif fejl == "uden_ordvalg":
        i = args.index("--saml-orddeling")
        del args[i:i + 2]
    elif fejl == "anden_slaegtskode":
        aendr(filer["header"][0], lambda p: p["header_profile"].update(slaegtskode="px"))
    elif fejl == "manglende_linje":
        aendr(filer["struktur"][0], lambda p: p["struktur"]["linjer"].pop())
        aendr(filer["header"][0], lambda p: p["header_profile"]["entry_codes"].pop())
    elif fejl == "segmentprofil":
        aendr(filer["kilde"][0], lambda p: p.update(segment_profile="2018-20-r2"))
    elif fejl == "uden_verificeret":
        i = args.index("--verificeret")
        del args[i:i + 2]
    elif fejl == "begge_former":
        args += ["--stamtavle-sider", "10"]
    else:
        args[args.index(KLASSISK)] = "daa-1939-stamtavle-v1"
    assert koer(args, tmp_path / "ud") == 2
    assert capsys.readouterr().err.strip() == kode and not (tmp_path / "ud").exists()

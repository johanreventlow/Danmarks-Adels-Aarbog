"""Forslag fra to profiler i samme import: modellens svar og et menneskes læsning af de poster, ingen model må se. Opdigtede data."""
from __future__ import annotations

import json
import uuid
from collections import Counter
from pathlib import Path

import pytest

import build_import_proposal_manifest as s3
import haandark
import run_import_chain as ric
from afgoerelsespakke import package_sha256
from prepare_import_chain import main
from test_build_claude_manifest import FORSLAG
from test_prepare_import_chain import (IMPORT_ID, FakePsql, _records, basis_sha, inputs, l1b_profiler, mention_export, prepare, read,  # noqa: F401
                                       resume, run_chain, write)

HAAND = "forslag-haand"


def _tilfoej_haand(files, tmp_path, **config):
    p = read(files["forslag"][0])
    assert p["writer_config"]["helpost_observation_kind"] == "person_post"
    files["forslag"].append(write(tmp_path / "forslag-haand.json", {
        **p, "profile_id": HAAND, "writer_config": {**p["writer_config"], "forslag_ophav": "menneske", **config}}))


@pytest.fixture
def frosset(inputs, tmp_path):  # noqa: F811
    """Fase 2 med håndens profil og de to svarfiler: én personpost er tastet ind, resten er modellens."""
    _tilfoej_haand(inputs[2], tmp_path)
    first, second = tmp_path / "first", tmp_path / "second"
    assert prepare(inputs, first) == 0
    preview = read(first / "preview.json")
    assert resume(first, write(tmp_path / "mentions.json", mention_export(preview)), second) == 0
    poster = {e["noegle"]["record_key"]: e["grundlag"]["category"] for e in preview["elementer"] if e["dependency_class"] == "source_evidence"}
    egen = min(k for k, art in poster.items() if art == "person_post")

    def fil(navn, noegler, model, sha):
        return write(tmp_path / navn, {"manifest_sha256": sha * 64, "valgregel": "to-terra-sol", "runner_output": [
            {"noegle": {"record_key": k}, "model": model, "input_sha256": "a" * 64, "forslag": [], "antal_ukendte_praedikater": 0} for k in noegler]})
    return {"first": first, "second": second, "preview": preview, "poster": poster, "egen": egen, "fil": fil,
            "model": fil("model.json", sorted(poster.keys() - {egen}), "fixture", "b"), "haand": fil("haand.json", [egen], haandark.MODEL, "c")}


def _frys(f, ud, *filer):
    return main(["--fra", str(f["second"]), "--fase2-sha256", basis_sha(f["second"], ric.FASE2_GRUNDLAG),
                 *[a for x in filer for a in ("--s3-output", str(x))], "--ud-mappe", str(ud)])


def test_haandens_profil_er_en_tredje_plads(frosset):
    for mappe in (frosset["first"], frosset["second"]):
        assert read(mappe / "kaede.json")["s3_profiler"] == {**ric.S3_PROFILER, ric.S3_HAAND: ric.S3_HAAND_FIL}
        assert [p["profile_id"] for p in read(mappe / "import-profiler.json")][-3:] == ["forslag-person_post", "forslag-slaegt_tekst", HAAND]
        assert (mappe / ric.S3_HAAND_FIL).is_file()


def test_uden_haandens_profil_er_kaeden_som_foer(inputs, tmp_path):  # noqa: F811
    assert prepare(inputs, tmp_path / "ud") == 0
    assert read(tmp_path / "ud" / "kaede.json")["s3_profiler"] == ric.S3_PROFILER and not (tmp_path / "ud" / ric.S3_HAAND_FIL).exists()


def test_hver_post_fryses_i_sin_egen_profil(frosset, tmp_path):
    assert _frys(frosset, tmp_path / "frossen", frosset["model"], frosset["haand"]) == 0
    rows = read(tmp_path / "frossen" / "s3-pakke.json")["runner_output"]
    assert Counter(r["profile_id"] for r in rows) == {"forslag-person_post": 2, "forslag-slaegt_tekst": 2, HAAND: 1}
    haand, = (r for r in rows if r["profile_id"] == HAAND)
    assert haand["noegle"]["record_key"] == frosset["egen"] and haand["runner_manifest_sha256"] == "c" * 64


def test_en_post_hoerer_til_praecis_een_af_de_to(frosset, tmp_path, capsys):
    alle, egen = sorted(frosset["poster"]), frosset["egen"]
    slaegt = next(k for k, art in frosset["poster"].items() if art == "slaegt_tekst")
    capsys.readouterr()
    for filer, kode in (
            ((frosset["model"],), "FORBEREDELSE_S3_OUTPUT_DAEKNING_AFVIGER"),                                                  # hånden mangler
            ((frosset["fil"]("m1.json", alle, "fixture", "b"), frosset["haand"]), "FORBEREDELSE_S3_OUTPUT_UGYLDIG"),          # posten står begge steder
            ((frosset["fil"]("m2.json", alle, "fixture", "b"),), "FORBEREDELSE_S3_OUTPUT_DAEKNING_AFVIGER"),                   # modellen har læst dem alle
            ((frosset["fil"]("m3.json", [k for k in alle if k != slaegt], "fixture", "b"),
              frosset["fil"]("h3.json", [slaegt], haandark.MODEL, "c")), "FORBEREDELSE_S3_OUTPUT_UGYLDIG")):                 # slægtsteksten tastes aldrig ind
        assert _frys(frosset, tmp_path / "ud", *filer) == 2 and not (tmp_path / "ud").exists()
        fejl = capsys.readouterr().err
        assert fejl.strip() == kode and egen not in fejl


def test_haandens_svar_kraever_haandens_profil(inputs, tmp_path, capsys):  # noqa: F811
    first, second = tmp_path / "first", tmp_path / "second"
    assert prepare(inputs, first) == 0
    preview = read(first / "preview.json")
    assert resume(first, write(tmp_path / "m.json", mention_export(preview)), second) == 0
    rows = [{"noegle": {"record_key": e["noegle"]["record_key"]}, "model": haandark.MODEL, "input_sha256": "a" * 64, "forslag": [], "antal_ukendte_praedikater": 0}
            for e in preview["elementer"] if e["dependency_class"] == "source_evidence"]
    fil = write(tmp_path / "svar.json", {"manifest_sha256": "b" * 64, "valgregel": "to-terra-sol", "runner_output": rows})
    capsys.readouterr()
    assert _frys({"second": second}, tmp_path / "ud", fil) == 2 and capsys.readouterr().err.strip() == "FORBEREDELSE_S3_OUTPUT_UGYLDIG"


def test_driveren_kraever_alle_tre_manifester_og_en_ren_deling(frosset, tmp_path):
    assert _frys(frosset, tmp_path / "frossen", frosset["model"], frosset["haand"]) == 0
    pakke, second = read(tmp_path / "frossen" / "s3-pakke.json"), frosset["second"]
    sha = package_sha256(pakke)

    def manifest(p, noegler, navn):
        return write(tmp_path / navn, {"import": {"id": IMPORT_ID, "package_sha256": sha}, "source": {"id": 77, **p},
                                       "operations": [{"dependency_class": "interpretation_proposal", "source_record_key": k} for k in noegler],
                                       "provenance": {"database_preview_sha256": "c" * 64}})
    profiler = pakke["profiles"][-3:]
    noegler = {p["profile_id"]: [r["noegle"]["record_key"] for r in pakke["runner_output"] if r["profile_id"] == p["profile_id"]] for p in profiler}
    filer = [manifest(p, noegler[p["profile_id"]], f"{p['profile_id']}-m.json") for p in profiler]
    stier = [str(f) for f in filer]

    def db(argv):
        sti = argv[argv.index("--manifest") + 1]
        return 0, json.dumps({"status": "already_applied", **({"batch_id": str(uuid.UUID(int=stier.index(sti) + 1))} if sti in stier else {})}), ""
    placeret = min(e["noegle"]["record_key"] for e in frosset["preview"]["elementer"] if e["dependency_class"] == "record_placement")
    eksport = {"import_id": IMPORT_ID, "records": _records(frosset["preview"]), "klausuler": [], "placerede": [],
               "s3_navne": [{"predicate": "person.name", "interpretation_key": "i-1", "record_key": placeret, "fornavn": "Testa"}]}
    koer = lambda f: run_chain(second / "kaede.json", modus="apply", runner=db, fase2_sha=basis_sha(second, ric.FASE2_GRUNDLAG),  # noqa: E731
                               s3_manifester=f, s3_pakke_sha=sha, psql=FakePsql(eksport))
    ok = koer(filer)
    assert ok["status"] == "faerdig" and set(ok["s3_batch_ids"]) == {"person_post", "slaegt_tekst", ric.S3_HAAND}
    assert koer(filer[:2])["fejl"].startswith("KAEDE_S3_MANGLER: angiv alle")
    # Modellens manifest rummer også håndens post, eller en post mangler begge steder.
    for nye in (sorted(noegler["forslag-person_post"] + noegler[HAAND]), noegler["forslag-person_post"][:1]):
        manifest(profiler[0], nye, filer[0].name)
        assert koer(filer)["fejl"] == "KAEDE_S3_GRUNDLAG_AFVIGER"


@pytest.mark.parametrize("rygrad, model, haand, ok", [
    ({}, {}, False, True), ({"doedsregel_version": 2, "uafklarede_forslag": True}, {"uafklarede_forslag": True}, False, True),
    ({"doedsregel_version": 2, "uafklarede_forslag": True}, {"uafklarede_forslag": True}, True, True),
    ({"doedsregel_version": 2, "uafklarede_forslag": True}, {}, False, False), ({}, {"uafklarede_forslag": True}, False, False), ({}, {}, True, False)])
def test_profilernes_valg_haenger_sammen(inputs, tmp_path, capsys, rygrad, model, haand, ok):  # noqa: F811
    if haand:
        _tilfoej_haand(inputs[2], tmp_path)
    flag = l1b_profiler(tmp_path)
    for sti, valg in ((Path(flag[1]), rygrad), (Path(inputs[2]["forslag"][0]), model)):
        p = read(sti)
        p["writer_config"].update(valg)
        write(sti, p)
    capsys.readouterr()
    kode = main(["--kun-profiler", *[a for slot, stier in inputs[2].items() for sti in stier for a in (f"--{slot}-profil", str(sti))], *flag,
                 "--ud-mappe", str(tmp_path / "ud")])
    assert (kode, capsys.readouterr().err.strip()) == ((0, "") if ok else (2, "FORBEREDELSE_S3_PROFILVALG_AFVIGER"))


def _forslag(claims, *, valg=True, tekst="Ole Prøve, f. 1640; g. 1670 m. Else Fiktiv, f. 1650 † 1710."):
    """Byggerens rækker for én post, med runnerens manifest skrevet efter posten."""
    rec = {"record_key": "p/1", "persona_id": "p", "post_verbatim_text": tekst, "clauses": [
        {"ordinal": 1, "verbatim_text": tekst, "verbatim_sha256": s3.sha256_text(tekst)}]}
    profil = {**FORSLAG, "writer_config": {**FORSLAG["writer_config"], **({"uafklarede_forslag": True} if valg else {})}}
    runner = {"valgregel": {"regel": "to-terra-sol", "modeller": {"terra-1": "m"}}, "prompt_sha256": "0" * 64, "profile_id": "x", "profile_version": "1", "manifest_sha256": "1" * 64}
    grund = {"record_key": "p/1", "record_input_sha256": s3.canonical_record_input(rec), "clause_set_sha256": s3.canonical_clause_set(rec),
             "prompt_sha256": "0" * 64, "profile_id": "x", "profile_version": "1", "valgregel": "to-terra-sol"}
    row = {"valg": "foerste", "valgregel": "to-terra-sol", "model": "m", "runner_manifest_sha256": "1" * 64, "svar_sha256": {"terra-1": "2" * 64}, "forslag": claims,
           "input_sha256": s3.input_sha256("runner_output", grund)}
    op = s3.operation("p/1", row, rec, profil, runner, "3" * 64, stavevarianter={})
    return op, {"p/1": rec}


def _c(praedikat, vaerdi):
    return {"clause_ordinals": [1], "predicate": praedikat, "value": vaerdi, "confidence": 1.0, "source_persona_id": "p"}


CLAIMS = [_c("person.name", "Ole Prøve"), _c("person.birth", "f. 1640"), _c("person.death", "† 1710")]


def test_krydstjekkets_svar_staar_paa_hver_livsoplysning():
    op, records = _forslag(CLAIMS)
    assert {c["predicate"]: c.get("uafklaret") for c in op["claims"]} == {"person.name": None, "person.birth": False, "person.death": True}
    assert s3.krydstjek_tal({"operations": [op]}, records) == {"bekraeftet": 1, "uafklaret": 1}
    op, records = _forslag(CLAIMS[:1], tekst="Ole Prøve, f. 1640 † 1699.")
    assert s3.krydstjek_tal({"operations": [op]}, records) == {"bekraeftet": 0, "uafklaret": 0, "mangler_doed": 1, "mangler_foedsel": 1}


def test_uden_profilvalget_er_forslaget_som_foer():
    op, _ = _forslag(CLAIMS, valg=False)
    assert len(op["claims"]) == 3 and all("uafklaret" not in c for c in op["claims"])

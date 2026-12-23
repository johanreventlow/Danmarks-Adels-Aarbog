"""V3: byg_relationspersona_manifest.py (opdigtede data). Manifestet skal passere driverens kontrol og have den form, R kræver."""
from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import byg_relationspersona_manifest as brm  # noqa: E402
import prepare_import_chain as pic  # noqa: E402
from test_rygrad_kaede import (IMPORT_ID, KP, RELATION_FIL, RELATION_PROFIL, Miljoe, Psql, Runner, _miljoe, read, write)  # noqa: E402,F401

H = lambda c: c * 64  # noqa: E731


def _element(n):
    ik = f"opdigtet-fortolkning-{n}"
    return f"relation-persona:{ik}", {
        "birth_raw": None, "clause_observation_id": n, "clause_set_seq": 1, "clause_set_sha256": H("a"), "death_raw": None,
        "interpretation_key": ik, "interpretation_version": 1, "marriage_ordinal": 1, "name_basis": "tekst", "name_from": 0, "name_to": 5,
        "post_offset": 10, "predicate": "relation.marriage", "profile": "relation-persona-2018-20-v3", "sheet_line": n,
        "sheet_sha256": H("b"), "span_from": 0, "span_to": 5}


def _v1_input(antal, fremmede=()):
    """v1-inputtet (relation_persona_input.sql): record_key pr. interpretation_key. `fremmede` numre står på poster, importen ikke har skrevet."""
    return {"input": [{"interpretation_key": f"opdigtet-fortolkning-{n}", "record_key": f"{'fremmed' if n in fremmede else 'egen'}-{n}"}
                      for n in range(1, antal + 1)]}


def _preview(egne):
    """L1a's fase 2-preview, reduceret til record_persona_create-elementerne: importens egne poster."""
    return {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": sorted(
        (pic.review_element("record_persona_create", {"source_record_key": f"egen-{n}", "mention_text_sha256": H("e")}) for n in egne),
        key=bim._element_key)}


def _filer(tmp_path, antal=2, fremmede=(), egne=None):
    """(udtræk, profil, pakke, preview, v1-input)-filer som kommandolinjen får dem."""
    v1 = write(tmp_path / "v1.json", _v1_input(antal, fremmede))
    udtraek = {"expected_counts": {"person_creates": 0, "source_evidence": 0, "relation_personas": antal},
               "authorized_elements": dict(_element(n) for n in range(1, antal + 1)),
               "v1_input_file_sha256": hashlib.sha256(v1.read_bytes()).hexdigest(), "v3_input_file_sha256": H("b")}
    pakke = {"schema_version": ap.SCHEMA_VERSION, "import_key": "test-l1a", "runner_output": [], "afgoerelser": [], "profiles": []}
    preview = _preview([n for n in range(1, antal + 1) if n not in fremmede] if egne is None else egne)
    return (write(tmp_path / "udtraek.json", udtraek), RELATION_FIL, write(tmp_path / "pakke.json", pakke),
            write(tmp_path / "preview.json", preview), v1)


def _argv(filer, ud, import_id=IMPORT_ID):
    u, p, pk, pv, v1 = filer
    return ["--udtraek", str(u), "--profil", str(p), "--pakke", str(pk), "--preview", str(pv), "--v1-input", str(v1),
            "--import-id", import_id, "--ud", str(ud)]


def _byg(tmp_path, antal=2, **ekstra):
    filer = _filer(tmp_path, antal, **ekstra)
    ud = tmp_path / "ud" / "relationspersona.json"
    ud.parent.mkdir(exist_ok=True)
    return brm.main(_argv(filer, ud)), ud


def test_manifestet_har_den_form_driver_og_r_kraever(tmp_path, capsys):
    kode, ud = _byg(tmp_path)
    assert kode == 0
    m = json.loads(ud.read_text(encoding="utf-8"))
    assert set(m) == {"source", "expected_counts", "operations", "import", "operationsklasse", "provenance", "manifest_content_sha256"}
    assert m["operationsklasse"] == "skelet" and "koersel" not in m
    assert m["source"] == {"id": RELATION_PROFIL["source_id"], "profile_id": RELATION_PROFIL["profile_id"],
                           "profile_sha256": RELATION_PROFIL["profile_sha256"]}
    assert frozenset(m["expected_counts"]) == bim.BASIS_TAELLINGER | {bim.RELATION_PERSONA_TAELLING}   # K1: også canonical_delta
    assert m["expected_counts"]["canonical_delta"] == 0 and m["expected_counts"]["relation_personas"] == 2
    assert m["import"]["id"] == IMPORT_ID and re.fullmatch(r"[0-9a-f]{64}", m["import"]["package_sha256"])
    assert re.fullmatch(r"[0-9a-f]{64}", m["provenance"]["database_preview_sha256"])
    assert m["provenance"]["database_preview_sha256"] == bim.preview_sha256(read(tmp_path / "preview.json"))
    ops = m["operations"]
    assert [o["element_key"] for o in ops] == sorted(o["element_key"] for o in ops)
    for o in ops:
        assert o["dependency_class"] == "relation_persona" and re.fullmatch(r"relation_persona:[0-9a-f]{64}", o["element_key"])
        assert o["element_id"] == "relation-persona:" + o["interpretation_key"]
        assert o["element_key"] == ap.deterministisk_noegle_tekst("relation_persona", {"interpretation_key": o["interpretation_key"]})
    body = {k: v for k, v in m.items() if k != "manifest_content_sha256"}
    assert m["manifest_content_sha256"] == bim._sha(body)
    assert json.loads(capsys.readouterr().out)["antal"] == 2
    assert oct(ud.stat().st_mode & 0o777) == "0o600"
    # deterministisk
    før = ud.read_bytes()
    assert brm.main(_argv([tmp_path / "udtraek.json", RELATION_FIL, tmp_path / "pakke.json", tmp_path / "preview.json",
                           tmp_path / "v1.json"], ud)) == 0
    assert ud.read_bytes() == før


def test_driveren_tager_manifestet_til_trinnet(tmp_path):
    """Manifestet fra værktøjet passerer kædens kontrol (form, kilde, profil, tællinger) og bliver et trin."""
    m = Miljoe(tmp_path)
    kode, ud = _byg(tmp_path)
    assert kode == 0
    m.relationspersona = (ud, hashlib.sha256(ud.read_bytes()).hexdigest())
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "venter_paa_tillaeg", res
    assert any(t["navn"] == "relationspersona" and "manifest_sha256" in t for t in res["trin"]), res["trin"]


@pytest.mark.parametrize("aendring,kode", [
    (lambda u: u["expected_counts"].update(relation_personas=3), "RELPERS_TAELLING_AFVIGER"),
    (lambda u: next(iter(u["authorized_elements"].values())).update(profile="anden-profil"), "RELPERS_PROFIL_AFVIGER"),
    (lambda u: next(iter(u["authorized_elements"].values())).update(interpretation_key="andet"), "RELPERS_ELEMENT_UGYLDIG"),
    (lambda u: next(iter(u["authorized_elements"].values())).update(element_id="x"), "RELPERS_PROFIL_AFVIGER"),
    (lambda u: u.pop("authorized_elements"), "RELPERS_UDTRAEK_UGYLDIG"),
])
def test_afviser_et_uigyldigt_udtraek(tmp_path, capsys, aendring, kode):
    filer = _filer(tmp_path)
    d = read(filer[0])
    aendring(d)
    write(filer[0], d)
    ud = tmp_path / "ud.json"
    assert brm.main(_argv(filer, ud)) == 2
    assert kode in capsys.readouterr().err and not ud.exists()


def test_afviser_forkert_profilklasse_og_import_id(tmp_path, capsys):
    u, _, pk, pv, v1 = _filer(tmp_path)
    ud = tmp_path / "ud.json"
    rygrad = HER.parent / "references" / "reimport-profiles" / "daa-2018-20-r2-rygrad-v1.json"
    assert brm.main(_argv([u, rygrad, pk, pv, v1], ud)) == 2
    assert "RELPERS_PROFIL_UGYLDIG" in capsys.readouterr().err
    assert brm.main(_argv([u, RELATION_FIL, pk, pv, v1], ud, import_id="x")) == 2
    assert "RELPERS_IMPORT_ID_UGYLDIG" in capsys.readouterr().err
    assert not ud.exists()


def test_fund7_kun_importens_egne_poster_kommer_med(tmp_path, capsys):
    """Udtrækket dækker hele kilden; en relationspersona på en post, importen ikke har skrevet, må ikke komme i manifestet."""
    kode, ud = _byg(tmp_path, antal=3, fremmede=(2,))
    assert kode == 0
    m = json.loads(ud.read_text(encoding="utf-8"))
    assert [o["interpretation_key"] for o in sorted(m["operations"], key=lambda o: o["interpretation_key"])] == [
        "opdigtet-fortolkning-1", "opdigtet-fortolkning-3"]
    assert m["expected_counts"]["relation_personas"] == 2 and all("record_key" not in o for o in m["operations"])
    res = json.loads(capsys.readouterr().out)
    assert res["antal"] == 2 and res["udeladt_fremmede"] == 1


@pytest.mark.parametrize("opsaetning,kode", [
    (dict(egne=()), "RELPERS_EGNE_POSTER_MANGLER"),             # previewet har ingen record_persona_create
    (dict(egne=(9,)), "RELPERS_INGEN_EGNE_ELEMENTER"),           # udtrækket har ingen relationer på importens poster
])
def test_fund7_tom_egenmaengde_stopper(tmp_path, capsys, opsaetning, kode):
    status, ud = _byg(tmp_path, **opsaetning)
    assert status == 2 and kode in capsys.readouterr().err and not ud.exists()


@pytest.mark.parametrize("aendring", [lambda v: v["input"].pop(), lambda v: v["input"][0].update(record_key="egen-9")])
def test_fund7_v1_inputtet_skal_vaere_udtraekkets(tmp_path, capsys, aendring):
    """record_key pr. fortolkning læses af v1-inputtet; filen skal være den, udtrækket blev lavet af (sha i udtrækket)."""
    filer = _filer(tmp_path)
    d = read(filer[4])
    aendring(d)
    write(filer[4], d)
    ud = tmp_path / "ud.json"
    assert brm.main(_argv(filer, ud)) == 2 and "RELPERS_V1_INPUT_AFVIGER" in capsys.readouterr().err and not ud.exists()

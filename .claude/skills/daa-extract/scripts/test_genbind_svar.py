"""Tests for genbind_svar.py: et udtræk med foreløbigt kilde-id bruges igen med det endelige, uden modelkald.  Opdigtede poster."""
from __future__ import annotations

import copy
import json
import stat

import pytest

import genbind_svar
import test_run_evidence_claude
from build_import_manifest import import_persona_id
from test_build_claude_manifest import FORSLAG, PREFIX, SOURCE, lav_manifest
from test_run_evidence_claude import Klient, Koersel, claim, svar

NY = SOURCE + 1000


def med_kilde(k: Koersel, source_id: int) -> None:
    k.input = copy.deepcopy(k.input) | {"source_id": source_id}
    for noegle, rec in k.input["records"].items():
        rec["persona_id"] = rec["persona_id"] and import_persona_id(source_id, PREFIX + noegle)


@pytest.fixture
def par(tmp_path, monkeypatch):
    (tmp_path / "a").mkdir()
    (tmp_path / "b").mkdir()
    a, b = Koersel(tmp_path / "a"), Koersel(tmp_path / "b")
    # Uenighed på hver post, så også svarene fra den tredje kørsel bindes om.
    assert a(Klient(lambda rec, model, nr: svar(claim(rec, rec["clauses"][0]["verbatim_text"][:3 + nr])))) == 0
    med_kilde(b, NY)
    monkeypatch.setattr(test_run_evidence_claude, "FORSLAG", {**FORSLAG, "source_id": NY})
    b.manifest = lav_manifest(b.input, b.liste, {**FORSLAG, "source_id": NY})
    b.godkend()
    return a, b


def koer(a, b):
    return genbind_svar.main(["--fra-input", str(a.mappe / "runner-input"), "--til-input", str(b.mappe / "runner-input"),
                              "--fra-cache", str(a.mappe / "lager"), "--til-cache", str(b.mappe / "lager")])


def test_endelig_koersel_uden_modelkald(par):
    a, b = par
    foer = {f.name: f.read_bytes() for f in (a.mappe / "lager").iterdir()}
    assert koer(a, b) == 0
    klient = Klient()
    assert b(klient) == 0 and klient.kald == []
    gamle, nye = a.ud["runner_output"], b.ud["runner_output"]
    uden = lambda r: [{k: v for k, v in c.items() if k != "source_persona_id"} for c in r["forslag"]]  # noqa: E731
    assert [uden(r) for r in gamle] == [uden(r) for r in nye] and all(uden(r) for r in nye)
    ventet = {n: r["persona_id"] for n, r in b.input["records"].items()}
    assert all(c["source_persona_id"] == ventet[r["noegle"]["record_key"]] for r in nye for c in r["forslag"])
    assert b.ud["manifest_sha256"] != a.ud["manifest_sha256"]
    assert {f.name: f.read_bytes() for f in (a.mappe / "lager").iterdir()} == foer
    assert all(stat.S_IMODE(f.stat().st_mode) == 0o600 for f in (b.mappe / "lager").iterdir())


def test_uden_ombinding_kan_svarene_ikke_bruges(par, capsys):
    a, b = par
    (a.mappe / "lager").rename(b.mappe / "lager")
    klient = Klient()
    assert b(klient) == 1 and klient.kald == [] and capsys.readouterr().err.startswith("CLAUDE_LAGER_ANDET_INPUT")


def test_lager_fra_et_andet_input_ombindes_ikke(par, capsys):
    a, b = par
    (a.mappe / "lager" / genbind_svar.LAGERMAERKE).write_text("0" * 64, encoding="utf-8")
    assert koer(a, b) == 1 and capsys.readouterr().err.strip() == "GENBIND_LAGER_ANDET_INPUT" and not (b.mappe / "lager").exists()


@pytest.mark.parametrize("aendring, kode", [
    (lambda r: r.pop(next(iter(r))), "GENBIND_POSTER_AFVIGER"),
    (lambda r: next(iter(r.values())).update(post_verbatim_text="En anden tekst"), "GENBIND_TEKST_AFVIGER"),
    (lambda r: next(iter(r.values())).update(persona_id=list(r.values())[1]["persona_id"]), "GENBIND_PERSONER_AFVIGER")])
def test_andet_end_id_afvises(par, aendring, kode, capsys):
    a, b = par
    aendring(b.input["records"])
    b.skriv()
    assert koer(a, b) == 1 and capsys.readouterr().err.strip() == kode and not (b.mappe / "lager").exists()


def test_eksisterende_mappe_overskrives_ikke(par, capsys):
    a, b = par
    (b.mappe / "lager").mkdir()
    assert koer(a, b) == 1 and capsys.readouterr().err.strip() == "GENBIND_MAPPE_FINDES"


def test_svar_kan_laeses_som_json(par):
    a, b = par
    assert koer(a, b) == 0
    for f in b.svarfiler:
        assert "claims" in json.loads(json.loads(f.read_text(encoding="utf-8"))["raw"])

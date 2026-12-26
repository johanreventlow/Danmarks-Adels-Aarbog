"""Tests for flok_profiler.py — kun opdigtede personer og datoer (repoet er offentligt)."""
from __future__ import annotations

import json
import stat

import pytest

import flok_profiler as fp
import prepare_import_chain as pic
from test_flok_s4 import AELDRE, LED

BOGFIL = {"noegle": "px:1900", "navn": "px", "version": "px-v1", "profilversion": "v1", "udgave": "1900", "titel": "Prøvebogen", "aar": 1900, "citat": "Prøvebogen side {page_from}",
          "slaegtskode": "PX", "personpraefiks": "1900:", "relationsprofil": "relation-persona-px-v3", "klausulprofil": "daa-1948-klassisk-v1",
          "slaegt": {"slug": "px", "navn": "Prøve", "sorteringsnavn": "Prøve"}, "skema": "Stamtavle, Prøvebogen", "linjer": [], "doedsgraense": 1906, "poster_i_haanden": True}


def bog(**over):
    koder = sorted({p["linjekode"] for p in fp.flok_s1.s1_poster(AELDRE, LED, slaegtskode="PX", behold_bindestreg=[])["poster"]})
    return {**BOGFIL, "linjer": [[k, f"Linje {k}"] for k in koder], **over}


def filer(m, data):
    for navn, x in (("bog", data), ("led", {"poster": LED}), ("ord", {"behold_bindestreg": []})):
        (m / navn).write_text(json.dumps(x), encoding="utf-8")
    (m / "tekst").write_text(AELDRE, encoding="utf-8")
    return ["--bog", str(m / "bog"), "--kilde", "4711", "--verificeret", str(m / "tekst"), "--indledning", str(m / "led"), "--saml-orddeling", str(m / "ord"), "--ud-mappe", str(m / "ud")]


def test_mappen_gaar_gennem_forberedelsen(tmp_path, capsys):
    tmp_path = tmp_path.resolve()
    assert fp.main(filer(tmp_path, bog())) == 0
    ud = tmp_path / "ud"
    assert stat.S_IMODE(ud.stat().st_mode) == 0o700 and {stat.S_IMODE(f.stat().st_mode) for f in ud.iterdir()} == {0o600}
    arg = json.loads((ud / "argumenter.json").read_text(encoding="utf-8"))
    assert pic.main([*arg, "--import-id", "00000000-0000-4000-8000-000000000001", "--ud-mappe", str(tmp_path / "fase1")]) == 0, capsys.readouterr().err
    assert capsys.readouterr().out.startswith('{"poster": ')


def test_profilerne_har_bogens_valg_og_kilden():
    ud = {navn: p for _, navn, p in fp.byg(bog(), AELDRE, LED, [], 4711)["profiler"]}
    assert {p["source_id"] for p in ud.values()} == {4711} and set(ud) == {p["profile_id"] for p in ud.values()}
    r = ud["px-rygrad"]["writer_config"]
    assert (r["doedsgraense"], r["doedsregel_version"], r["kan_leve"], r["mor_af_overskrift"], r["rendition_metadata"]["rygrad"]["klynge"]["sikker"]) == (1906, 2, True, True, "1")
    assert r["rendition_metadata"]["rygrad"]["relation_profile"] == ud["px-relationspersona"]["writer_config"]["rendition_metadata"]["relation_profile"] == BOGFIL["relationsprofil"]
    assert ud["px-forslag-haand"]["writer_config"]["forslag_ophav"] == "menneske"
    assert "2018" not in json.dumps([p["writer_config"] for p in ud.values()])


def test_uden_poster_i_haanden_er_der_ingen_haandprofil():
    assert "px-forslag-haand" not in {navn for _, navn, _ in fp.byg(bog(poster_i_haanden=False), AELDRE, LED, [], 1)["profiler"]}


@pytest.mark.parametrize("over, kode", [({"linjer": [["Z", "Linje Z"]]}, "FLOK_PROFIL_LINJER_AFVIGER"), ({"linjer": []}, "FLOK_PROFIL_BOG_LINJER"),
                                        ({"citat": "side"}, "FLOK_PROFIL_BOG_UGYLDIG"), ({"ekstra": 1}, "FLOK_PROFIL_BOG_FELTER")])
def test_en_forkert_datafil_stopper_uden_output(tmp_path, capsys, over, kode):
    assert fp.main(filer(tmp_path, bog(**over))) == 1
    assert capsys.readouterr().err.strip() == kode and not (tmp_path / "ud").exists()


def test_en_mappe_der_findes_overskrives_ikke(tmp_path, capsys):
    arg = filer(tmp_path, bog())
    assert fp.main(arg) == 0 and fp.main(arg) == 1
    assert capsys.readouterr().err.strip() == "FLOK_PROFIL_MAPPE_FINDES"

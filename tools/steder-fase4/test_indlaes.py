"""Tests af indlaes.py. Kun opdigtede data og tmp_path."""
import importlib.util
import json
import os
import stat
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("steder_fase4_indlaes", HER / "indlaes.py")
ind = importlib.util.module_from_spec(_spec)
sys.modules["steder_fase4_indlaes"] = ind
_spec.loader.exec_module(ind)

UID = "0000000a-0000-4000-8000-00000000000b"


@pytest.fixture
def rod(tmp_path, monkeypatch):
    r = tmp_path / "privat"
    r.mkdir()
    monkeypatch.setenv("STEDER_FASE4_PRIVAT_ROD", str(r))
    return r


def test_sti_uden_for_rod_afvises(rod, tmp_path):
    with pytest.raises(SystemExit, match="STEDER_FASE4_STI"):
        ind.sti_privat(tmp_path / "andet" / "x.sql")
    assert ind.sti_privat(rod / "a" / "x.sql") == (rod / "a" / "x.sql").resolve()


@pytest.mark.parametrize("som_fil", [False, True])
def test_sti_i_git_checkout_afvises(rod, som_fil):
    co = rod / "checkout"
    co.mkdir()
    if som_fil:
        (co / ".git").write_text("gitdir: /dev/null\n")
    else:
        (co / ".git").mkdir()
    with pytest.raises(SystemExit, match="STEDER_FASE4_STI"):
        ind.sti_privat(co / "ud" / "x.sql")


def test_skriv_privat_tilstande(rod):
    p = rod / "ny" / "dyb" / "x.sql"
    sha = ind.skriv_privat(p, b"abc")
    assert sha == ind.sha256_fil(p)
    assert stat.S_IMODE(p.stat().st_mode) == 0o600
    assert stat.S_IMODE(p.parent.stat().st_mode) == 0o700
    assert stat.S_IMODE((rod / "ny").stat().st_mode) == 0o700
    with pytest.raises(SystemExit, match="STEDER_FASE4_STI"):
        ind.skriv_privat(p, b"andet")
    assert p.read_bytes() == b"abc"
    assert [f.name for f in p.parent.iterdir()] == ["x.sql"]


# Forventninger ud fra SQL-kroppen: lower, fjern U+00AD, fjern bindestreg+linjeskift, \s+ -> ' ', btrim.
@pytest.mark.parametrize(
    "inp,forv",
    [
        ("Testrup Kirke", "testrup kirke"),
        ("TESTRUP  KIRKE", "testrup kirke"),
        ("  Testrup\tKirke  ", "testrup kirke"),
        ("Testrup Kirke", "testrup kirke"),  # Pythons \s; databasen afhænger af locale (regel 9)
        ("Test­rup Kirke", "testrup kirke"),
        ("Test-\nrup Kirke", "testrup kirke"),
        ("Test-\r\nrup Kirke", "testrup kirke"),
        ("Testrup Kirke s.st.", "testrup kirke s.st."),
        ("Testrup, (Kirke);", "testrup, (kirke);"),
        ("Test-rup", "test-rup"),
        ("Testrup\nKirke", "testrup kirke"),
    ],
)
def test_stedform_norm(inp, forv):
    assert ind.stedform_norm(inp) == forv


def test_er_relativ_ordlyd():
    assert ind.er_relativ_ordlyd("s.st.")
    assert ind.er_relativ_ordlyd("smst.")
    assert ind.er_relativ_ordlyd("Testrup Kirke s.st.")
    assert ind.er_relativ_ordlyd("Testrup Kirke (S. M.)")
    assert ind.er_relativ_ordlyd("Testrup Kirke, s.å.")
    assert not ind.er_relativ_ordlyd("Testrup Kirke")
    assert not ind.er_relativ_ordlyd("Testrups.st.x")
    assert not ind.er_relativ_ordlyd(None)


def _skriv(p, obj):
    p.write_text(json.dumps(obj), encoding="utf-8")
    return p


def _filer(tmp_path, norm="testrup kirke"):
    afg = _skriv(tmp_path / "afg.json", {"afgoerelser": [{"place_id": -10, "navn": "Testrup Kirke"}]})
    saml = _skriv(tmp_path / "saml.json", [{"place_id": -10, "navn": "Testrup Kirke", "detaljer": []}])
    afv = _skriv(tmp_path / "afv.json", {"detalje_ret": {}})
    foer = _skriv(
        tmp_path / "foer.json",
        {
            "steder": [{"id": -10, "navn": "Testrup Kirke", "norm": norm}],
            "fakta": [],
            "godser": [],
            "navneformer": [{"id": -20, "place_id": -10, "navneform": "Testrup  Kirke", "norm": norm}],
            "koblinger": [],
        },
    )
    return afg, saml, afv, foer


def test_laes_input_sha_og_uid(tmp_path):
    afg, saml, afv, foer = _filer(tmp_path)
    inp = ind.laes_input(afg, saml, afv, foer, UID)
    assert set(inp.sha) == {"afgoerelser", "samlet", "afvigelser", "foer"}
    assert inp.sha["foer"] == ind.sha256_fil(foer)
    assert inp.samlet[-10]["navn"] == "Testrup Kirke"
    assert inp.afgoerelser[0]["place_id"] == -10
    assert inp.redaktoer_uid == UID
    for dårlig in ("ikke-en-uuid", "", "1234", UID.upper(), UID.replace("-", "")):
        with pytest.raises(SystemExit, match="STEDER_FASE4_INPUT"):
            ind.laes_input(afg, saml, afv, foer, dårlig)


def test_norm_afvigelse_mod_foer_afvises(tmp_path):
    afg, saml, afv, foer = _filer(tmp_path, norm="Testrup Kirke")
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 9"):
        ind.laes_input(afg, saml, afv, foer, UID)


def test_norm_afvigelse_kun_i_navneformer(tmp_path):
    afg, saml, afv, foer = _filer(tmp_path)
    d = json.loads(foer.read_text(encoding="utf-8"))
    d["navneformer"][0]["norm"] = "forkert"
    foer.write_text(json.dumps(d), encoding="utf-8")
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 9"):
        ind.laes_input(afg, saml, afv, foer, UID)


def test_symlink_ud_af_roden_afvises(rod, tmp_path):
    uden = tmp_path / "uden"
    uden.mkdir()
    (rod / "link").symlink_to(uden)
    with pytest.raises(SystemExit, match="STEDER_FASE4_STI"):
        ind.sti_privat(rod / "link" / "x.sql")


def test_rod_under_git_checkout_afvises(tmp_path, monkeypatch):
    (tmp_path / "co").mkdir()
    (tmp_path / "co" / ".git").mkdir()
    r = tmp_path / "co" / "privat"
    r.mkdir()
    monkeypatch.setenv("STEDER_FASE4_PRIVAT_ROD", str(r))
    with pytest.raises(SystemExit, match="STEDER_FASE4_STI"):
        ind.sti_privat(r / "x.sql")

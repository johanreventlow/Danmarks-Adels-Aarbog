"""Prøveimportens kontrol af databaseudkastet: før det lægges i, og når ændringen allerede er i kopien.  Basen er en attrap."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools/ny-udgave"))
import proeveimport as pi

A, B = "a" * 32, "b" * 32
SQL = "CREATE FUNCTION pg_temp.x() RETURNS void AS $$ $$;\nCREATE FUNCTION private.ny(p integer)\nRETURNS integer LANGUAGE sql AS $$ SELECT 1 $$;\n"
NY = hashlib.md5(b" SELECT 1 ").hexdigest()
FOER, EFTER = {"private.gammel(uuid)": A}, {"private.gammel(uuid)": B, "private.ny(integer)": NY}


class Attrap(pi.Proeve):
    def __init__(self, rod: Path, basen: dict, bliver: dict = EFTER):
        self.rod, self.basen, self.bliver, self.lagt = rod, basen, bliver, 0

    def psql(self, navn, _fil, **_):
        if navn == "udkast":
            self.basen, self.lagt = self.bliver, self.lagt + 1
        return json.dumps(self.basen)


@pytest.fixture(autouse=True)
def udkastet(tmp_path, monkeypatch):
    mappe = tmp_path / "udkast"
    mappe.mkdir()
    (mappe / "README.md").write_text(f"| `private.gammel(uuid)` | `{A}` | `{B}` |\n")
    (mappe / "udkast-klassisk.sql").write_text(SQL)
    monkeypatch.setattr(pi, "UDKAST", mappe)


def _kode(p):
    with pytest.raises(pi.Stop) as fejl:
        p.udkast()
    return fejl.value.kode


def test_udkastet_laegges_i_een_gang(tmp_path):
    p = Attrap(tmp_path, FOER)
    p.udkast()
    p.udkast()
    assert p.lagt == 1


def test_er_aendringen_allerede_i_kopien_laegges_intet_i(tmp_path):
    p = Attrap(tmp_path, EFTER)
    p.udkast()
    assert p.lagt == 0


@pytest.mark.parametrize("basen, kode", [
    ({"private.gammel(uuid)": "c" * 32}, "PROEVE_FUNKTION_AFVIGER"),
    ({**EFTER, "private.ny(integer)": A}, "PROEVE_ANDET_UDKAST"),
    ({**EFTER, "private.gammel(uuid)": A}, "PROEVE_ANDET_UDKAST"),
    ({**EFTER, "private.ny(text)": NY}, "PROEVE_ANDET_UDKAST"),
    ({"private.gammel(uuid)": B}, "PROEVE_FUNKTION_AFVIGER"),
])
def test_noget_andet_i_kopien_stopper_foer_noget_er_aendret(tmp_path, basen, kode):
    p = Attrap(tmp_path, basen)
    assert _kode(p) == kode and p.lagt == 0


def test_et_andet_udkast_end_det_programmet_selv_lagde_i_stopper(tmp_path):
    p = Attrap(tmp_path, EFTER)
    (tmp_path / "udkast-sha.txt").write_text("x")
    assert _kode(p) == "PROEVE_ANDET_UDKAST"


def _afbryd(p, efter: bool):
    """Programmet dør i psql: før eller efter at basen har gemt."""
    rigtig = p.psql

    def psql(navn, fil, **kw):
        if navn == "udkast":
            if efter:
                rigtig(navn, fil)
            raise KeyboardInterrupt
        return rigtig(navn, fil, **kw)
    p.psql = psql
    with pytest.raises(KeyboardInterrupt):
        p.udkast()
    p.psql = rigtig


@pytest.mark.parametrize("efter", [True, False])
def test_en_afbrydelse_kan_genoptages(tmp_path, efter):
    p = Attrap(tmp_path, FOER)
    _afbryd(p, efter)
    p.udkast()
    assert p.lagt == 1


def test_et_udkast_rettet_efter_en_afbrydelse_bliver_set(tmp_path):
    p, fil = Attrap(tmp_path, FOER), tmp_path / "udkast/udkast-klassisk.sql"
    _afbryd(p, True)
    fil.write_text(SQL + "ALTER TABLE x ADD CHECK (true);\n")
    assert _kode(p) == "PROEVE_ANDET_UDKAST"
    p.basen = FOER   # var intet gemt, kan det rettede udkast lægges i
    p.udkast()
    assert p.basen == EFTER


def test_et_udkast_der_ikke_virkede_som_ventet_stopper(tmp_path):
    assert _kode(Attrap(tmp_path, FOER, FOER)) == "PROEVE_UDKAST_AFVIGER"


def test_repoets_udkast_kan_laeses_entydigt(monkeypatch):
    monkeypatch.undo()
    nye = pi.Proeve.nye_funktioner((pi.UDKAST / "udkast-klassisk.sql").read_text(encoding="utf-8"))
    assert "private.doedsgrundlag_for_persona" in nye and "public.red_apply_reimport_samme_som" in nye

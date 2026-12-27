"""Prøveimportens kontrol af databaseændringen (blokken klassisk-import): før den lægges i, og når den allerede er i kopien.  Basen er en attrap."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools/ny-udgave"))
import proeveimport as pi

A = "a" * 32
def _blok(mere=""):
    return ("CREATE OR REPLACE FUNCTION private.udenfor() RETURNS void AS $$ $$;\n-- BEGIN klassisk-import\nCREATE OR REPLACE FUNCTION private.ny(p integer)\n"
            "RETURNS integer LANGUAGE sql AS $$ SELECT 1 $$;\nCREATE OR REPLACE FUNCTION private.gammel(p uuid) RETURNS integer LANGUAGE sql AS $$ SELECT 2 $$;\n"
            f"{mere}-- END klassisk-import\n")


NY, B = (hashlib.md5(x).hexdigest() for x in (b" SELECT 1 ", b" SELECT 2 "))
FOER, EFTER = {"private.gammel(uuid)": A}, {"private.gammel(uuid)": B, "private.ny(integer)": NY}


class Attrap(pi.Proeve):
    def __init__(self, rod: Path, basen: dict, bliver: dict = EFTER):
        self.rod, self.basen, self.bliver, self.lagt = rod, basen, bliver, 0

    def psql(self, navn, _fil, **_):
        if navn == "blok":
            self.basen, self.lagt = self.bliver, self.lagt + 1
        return json.dumps(self.basen)


@pytest.fixture(autouse=True)
def blokken(tmp_path, monkeypatch):
    (tmp_path / "foer-kontrol.sql").write_text(f"    ('private.gammel(uuid)','{A}','search_path=pg_catalog',true,false)\n")
    (tmp_path / "migrationer.sql").write_text(_blok())
    monkeypatch.setattr(pi, "BLOKFIL", tmp_path / "migrationer.sql")
    monkeypatch.setattr(pi, "FOER", tmp_path / "foer-kontrol.sql")


def _kode(p):
    with pytest.raises(pi.Stop) as fejl:
        p.databaseaendring()
    return fejl.value.kode


def test_blokken_laegges_i_een_gang(tmp_path):
    p = Attrap(tmp_path, FOER)
    p.databaseaendring()
    p.databaseaendring()
    assert p.lagt == 1


def test_er_aendringen_allerede_i_kopien_laegges_intet_i(tmp_path):
    p = Attrap(tmp_path, EFTER)
    p.databaseaendring()
    assert p.lagt == 0


@pytest.mark.parametrize("basen, kode", [
    ({"private.gammel(uuid)": "c" * 32}, "PROEVE_FUNKTION_AFVIGER"),
    ({**EFTER, "private.ny(integer)": A}, "PROEVE_ANDEN_BLOK"),
    ({**EFTER, "private.gammel(uuid)": A}, "PROEVE_ANDEN_BLOK"),
    ({**EFTER, "private.ny(text)": NY}, "PROEVE_ANDEN_BLOK"),
    ({"private.gammel(uuid)": B}, "PROEVE_FUNKTION_AFVIGER"),
])
def test_noget_andet_i_kopien_stopper_foer_noget_er_aendret(tmp_path, basen, kode):
    p = Attrap(tmp_path, basen)
    assert _kode(p) == kode and p.lagt == 0


SENERE = "-- BEGIN senere\nCREATE OR REPLACE FUNCTION private.gammel(p uuid) RETURNS integer LANGUAGE sql AS $$ SELECT 3 $$;\n-- END senere\n"
NYERE = {**EFTER, "private.gammel(uuid)": hashlib.md5(b" SELECT 3 ").hexdigest()}


def test_en_senere_blok_i_prod_har_erstattet_en_af_funktionerne(tmp_path):
    (tmp_path / "migrationer.sql").write_text(_blok() + SENERE)
    p = Attrap(tmp_path, NYERE)
    p.databaseaendring()
    assert p.lagt == 0
    assert _kode(Attrap(tmp_path, EFTER)) == "PROEVE_ANDEN_BLOK"   # kopien er ældre end den senere blok


@pytest.mark.parametrize("fra, til", [("CREATE OR REPLACE FUNCTION private.gammel", "create or replace function private.gammel"), ("CREATE OR REPLACE FUNCTION private.gammel", "  CREATE OR REPLACE FUNCTION private.gammel")])
def test_en_senere_funktion_i_en_form_der_ikke_kan_laeses_stopper(tmp_path, fra, til):
    (tmp_path / "migrationer.sql").write_text(_blok() + SENERE.replace(fra, til))
    assert _kode(Attrap(tmp_path, EFTER)) == "PROEVE_BLOK_ULAESELIG"


def test_blokken_programmet_selv_lagde_i_maales_mod_sine_egne_kroppe(tmp_path):
    (tmp_path / "migrationer.sql").write_text(_blok() + SENERE)
    p = Attrap(tmp_path, FOER)
    p.databaseaendring()
    p.databaseaendring()
    assert p.lagt == 1 and p.basen == EFTER


def test_en_anden_blok_end_den_programmet_selv_lagde_i_stopper(tmp_path):
    p = Attrap(tmp_path, EFTER)
    (tmp_path / "blok-sha.txt").write_text("x")
    assert _kode(p) == "PROEVE_ANDEN_BLOK"


def _afbryd(p, efter: bool):
    """Programmet dør i psql: før eller efter at basen har gemt."""
    rigtig = p.psql

    def psql(navn, fil, **kw):
        if navn == "blok":
            if efter:
                rigtig(navn, fil)
            raise KeyboardInterrupt
        return rigtig(navn, fil, **kw)
    p.psql = psql
    with pytest.raises(KeyboardInterrupt):
        p.databaseaendring()
    p.psql = rigtig


@pytest.mark.parametrize("efter", [True, False])
def test_en_afbrydelse_kan_genoptages(tmp_path, efter):
    p = Attrap(tmp_path, FOER)
    _afbryd(p, efter)
    p.databaseaendring()
    assert p.lagt == 1


def test_en_blok_rettet_efter_en_afbrydelse_bliver_set(tmp_path):
    p, fil = Attrap(tmp_path, FOER), tmp_path / "migrationer.sql"
    _afbryd(p, True)
    fil.write_text(_blok("ALTER TABLE x ADD CHECK (true);\n"))
    assert _kode(p) == "PROEVE_ANDEN_BLOK"
    p.basen = FOER   # var intet gemt, kan den rettede blok lægges i
    p.databaseaendring()
    assert p.basen == EFTER


def test_en_blok_der_ikke_virkede_som_ventet_stopper(tmp_path):
    assert _kode(Attrap(tmp_path, FOER, FOER)) == "PROEVE_BLOK_AFVIGER"


def test_repoets_blok_kan_laeses_entydigt(monkeypatch):
    monkeypatch.undo()
    sql = pi.BLOKFIL.read_text(encoding="utf-8")
    _, ventet, gamle = pi.Proeve.blokken(sql, pi.FOER.read_text(encoding="utf-8"))
    assert (len(ventet), len(gamle)) == (56, 23)
    assert "private.doedsgrundlag_for_persona" in ventet and "public.red_apply_reimport_samme_som" in ventet
    assert pi.Proeve.nyeste(sql, ventet).keys() == ventet.keys()

"""Tests for miljoe.py. Alle tests giver deres eget environ og en opdigtet HOME; intet netværk."""
import json
import os
import signal
import stat
import subprocess
import sys
from pathlib import Path

import pytest

MAPPE = Path(__file__).resolve().parent
sys.path.insert(0, str(MAPPE))
import miljoe  # noqa: E402
from miljoe import PROD_ID, Fejl, laas, laes  # noqa: E402


def miljoe_i_test(tmp_path, **aendringer):
    """Et fuldt testmiljø; en værdi på None fjerner navnet."""
    e = {
        "HOME": str(tmp_path / "hjem"), "SIKKERHEDSKOPI_TEST": "1", "SIKKERHEDSKOPI_ROD": str(tmp_path / "rod"),
        "PGHOST": str(tmp_path / "socket"), "PGDATABASE": "proevebase", "PGUSER": "proevebruger",
        "PGPASSWORD": "opdigtet-kode", "SUPABASE_URL": "http://127.0.0.1:54999",
        "SUPABASE_SERVICE_ROLE": "opdigtet-noegle", "SFTP_HOST": "opdigtet.example",
        "SFTP_USER": "opdigtet-sftpbruger", "SFTP_DIR": "backup", "SFTP_KEY": str(tmp_path / "ssh-noegle"),
        "SIKKERHEDSKOPI_AGE_NOEGLE": str(tmp_path / "age.key"),
    }
    e.update(aendringer)
    return {k: v for k, v in e.items() if v is not None}


def prod_hjem(tmp_path, renviron=None, sftp=None):
    """En opdigtet HOME med de to filer, prod læser."""
    hjem = tmp_path / "hjem"
    (hjem / ".private").mkdir(parents=True)
    (hjem / ".Renviron").write_text(renviron if renviron is not None else (
        "# kommentar\n"
        f"SUPABASE_HOST=db.{PROD_ID}.supabase.co\n"
        "SUPABASE_PORT=5432\n"
        "SUPABASE_USER='postgres'\n"
        'SUPABASE_PASSWORD="opdigtet-prodkode"\n'
        "SUPABASE_SSLMODE=disable\n"
        "SUPABASE_SERVICE_ROLE=opdigtet-prodnoegle\n"
        "ANDET_TOKEN=maa-ikke-med\n"
    ))
    (hjem / ".private" / "sftp-dump.env").write_text(sftp if sftp is not None else (
        "export SFTP_HOST='server.example'\n"
        'export SFTP_USER="kopibruger"\n'
        "SFTP_DIR=kopier\n"
        "SFTP_KEY=~/.ssh/opdigtet\n"
    ))
    return {"HOME": str(hjem)}


def kode(environ):
    with pytest.raises(Fejl) as fanget:
        laes(environ)
    return fanget.value.kode


# --- testtilstand ------------------------------------------------------------------------------------------------------
def test_laeser_testmiljoet(tmp_path):
    m = laes(miljoe_i_test(tmp_path, SFTP_PORT="2222", SFTP_KEY="~/n"))
    assert m.test and m.rod == tmp_path / "rod"
    assert m.pg["PGHOST"] == str(tmp_path / "socket") and m.pg["PGDATABASE"] == "proevebase"
    assert m.storage_url == "http://127.0.0.1:54999" and m.storage_noegle == "opdigtet-noegle"
    assert m.sftp == miljoe.Sftp("opdigtet.example", "opdigtet-sftpbruger", 2222, "backup",
                                 tmp_path / "hjem" / "n")
    assert m.age_noeglefil == tmp_path / "age.key"


def test_testflag_alene_afvises(tmp_path):
    assert kode(miljoe_i_test(tmp_path, SIKKERHEDSKOPI_ROD=None)) == "TESTFLAG"
    assert kode(miljoe_i_test(tmp_path, SIKKERHEDSKOPI_TEST=None)) == "TESTFLAG"
    assert kode(miljoe_i_test(tmp_path, SIKKERHEDSKOPI_TEST="ja")) == "TESTFLAG"


@pytest.mark.parametrize("navn", ["PGUSER", "PGHOST", "PGDATABASE", "SUPABASE_URL", "SUPABASE_SERVICE_ROLE",
                                  "SFTP_HOST", "SFTP_DIR", "SIKKERHEDSKOPI_ROD", "PGAPPNAME", "PGHOSTADDR"])
def test_prod_id_afvises_i_test(tmp_path, navn):
    assert kode(miljoe_i_test(tmp_path, **{navn: f"/x/{PROD_ID}"})) == "IKKE_LOKAL"


@pytest.mark.parametrize("aendring", [
    {"PGHOST": "localhost"}, {"PGHOST": "/a,db.example"}, {"PGHOSTADDR": "10.0.0.1"},
    {"PGSERVICE": "x"}, {"PGSERVICEFILE": "/x"}, {"PGDATABASE": None}, {"PGDATABASE": "host=db.example"},
    {"PGDATABASE": "postgresql://db.example/x"},
    {"SUPABASE_URL": None}, {"SUPABASE_URL": "https://127.0.0.1"}, {"SUPABASE_URL": "http://localhost:1"},
    {"SUPABASE_URL": "http://127.0.0.1.example:1"}, {"SUPABASE_URL": "http://127.0.0.1@example:1"},
    {"SUPABASE_URL": "http://127.0.0.1:x"},
])
def test_kun_lokalt_i_test(tmp_path, aendring):
    assert kode(miljoe_i_test(tmp_path, **aendring)) == "IKKE_LOKAL"


def test_tom_pghost_er_standardsocket(tmp_path):
    assert "PGHOST" not in laes(miljoe_i_test(tmp_path, PGHOST=None)).pg


def test_test_laeser_ikke_filer_i_hjemmet(tmp_path):
    e = miljoe_i_test(tmp_path, SUPABASE_SERVICE_ROLE=None)
    prod_hjem(tmp_path)  # filerne findes, men må ikke læses
    assert kode(e) == "STORAGE_OPSAETNING"


def test_uden_home_stoppes_der(tmp_path):
    assert kode(miljoe_i_test(tmp_path, HOME=None)) == "HOME"
    assert kode({}) == "HOME"


# --- prod (kun opdigtede filer; laes forbinder aldrig) -----------------------------------------------------------------
def test_laeser_prodfilerne(tmp_path):
    e = prod_hjem(tmp_path)
    m = laes(e)
    hjem = Path(e["HOME"])
    assert not m.test and m.rod == hjem / ".private" / "sikkerhedskopi"
    assert m.age_noeglefil == hjem / ".private" / "age" / "daa-dump.key"
    assert m.pg == {"PGHOST": f"db.{PROD_ID}.supabase.co", "PGPORT": "5432", "PGUSER": "postgres",
                    "PGPASSWORD": "opdigtet-prodkode", "PGDATABASE": "postgres", "PGSSLMODE": "verify-full",
                    "PGSSLROOTCERT": str(MAPPE / "supabase-ca.crt")}
    assert m.storage_url == f"https://{PROD_ID}.supabase.co" and m.storage_noegle == "opdigtet-prodnoegle"
    assert m.sftp == miljoe.Sftp("server.example", "kopibruger", 22, "kopier", hjem / ".ssh" / "opdigtet")


@pytest.mark.parametrize("sslmode", ["disable", "require", "verify-ca"])
def test_verify_full_kan_ikke_svaekkes(tmp_path, sslmode):
    e = prod_hjem(tmp_path, renviron(SSLMODE=sslmode))
    e.update(PGSSLMODE=sslmode, SUPABASE_SSLMODE=sslmode)
    assert laes(e).barnemiljoe()["PGSSLMODE"] == "verify-full"


def test_arvet_rodcertifikat_ignoreres(tmp_path):
    e = prod_hjem(tmp_path, renviron(SSLROOTCERT="/tmp/andet.crt"))
    e.update(PGSSLROOTCERT="/tmp/andet.crt", PGSSLCERT="/x", PGSSLKEY="/x")
    barn = laes(e).barnemiljoe()
    assert barn["PGSSLROOTCERT"] == str(MAPPE / "supabase-ca.crt")
    assert "PGSSLCERT" not in barn and "PGSSLKEY" not in barn


@pytest.mark.parametrize("indhold", [None, b"", b"et andet certifikat"])
def test_manglende_eller_aendret_certifikat_stopper(tmp_path, monkeypatch, indhold):
    fil = tmp_path / "supabase-ca.crt"
    if indhold is not None:
        fil.write_bytes(indhold)
    monkeypatch.setattr(miljoe, "CA_FIL", fil)
    with pytest.raises(Fejl) as fanget:
        laes(prod_hjem(tmp_path))
    assert fanget.value.kode == "CERTIFIKAT" and str(tmp_path) not in str(fanget.value)
    assert laes(miljoe_i_test(tmp_path)).test  # testtilstand bruger en lokal socket og intet certifikat


def test_arvede_pg_variabler_ryddes(tmp_path):
    e = prod_hjem(tmp_path)
    e.update(PGHOST="localhost", PGPORT="6543", PGOPTIONS="-c x=1", PGSERVICE="x", PGHOSTADDR="10.0.0.1",
             PGSSLROOTCERT="/x", PATH="/usr/bin", SUPABASE_HOST="andet.example")
    m = laes(e)
    barn = m.barnemiljoe()
    assert m.pg["PGHOST"] == f"db.{PROD_ID}.supabase.co"
    assert {k: v for k, v in barn.items() if k.startswith("PG")} == m.pg
    assert barn["PATH"] == "/usr/bin" and barn["HOME"] == e["HOME"]
    assert not [k for k in barn if k.startswith("SUPABASE_")]  # Storage-nøglen må ikke arves


def test_barnemiljoe_i_test(tmp_path):
    m = laes(miljoe_i_test(tmp_path, PGOPTIONS="-c x=1", PGPORT="5433", PATH="/usr/bin"))
    barn = m.barnemiljoe()
    assert {k: v for k, v in barn.items() if k.startswith("PG")} == m.pg
    assert "PGOPTIONS" not in barn and barn["PGPORT"] == "5433"
    assert not [k for k in barn if k.startswith(("SUPABASE_", "SFTP_"))]


def renviron(**v):
    felter = {"HOST": "aws-0.pooler.example", "PORT": "5432", "USER": f"postgres.{PROD_ID}",
              "PASSWORD": "k", "SERVICE_ROLE": "n"}
    felter.update(v)
    return "".join(f"SUPABASE_{k}={x}\n" for k, x in felter.items() if x is not None)


def test_brugeren_maa_naevne_projektet(tmp_path):
    assert laes(prod_hjem(tmp_path, renviron())).pg["PGUSER"] == f"postgres.{PROD_ID}"


@pytest.mark.parametrize("felter, forventet", [
    ({"USER": "postgres.andetprojekt"}, "FORKERT_PROJEKT"),
    ({"URL": "https://andetprojekt.supabase.co"}, "FORKERT_PROJEKT"),
    ({"URL": f"http://{PROD_ID}.supabase.co"}, "FORKERT_PROJEKT"),
    ({"URL": f"https://{PROD_ID}.supabase.co.example"}, "FORKERT_PROJEKT"),
    ({"PASSWORD": None}, "FORBINDELSE"),
    ({"HOST": None}, "FORBINDELSE"),
    ({"SERVICE_ROLE": None}, "STORAGE_OPSAETNING"),
])
def test_forkert_projekt_afvises(tmp_path, felter, forventet):
    assert kode(prod_hjem(tmp_path, renviron(**felter))) == forventet


def test_manglende_port_bliver_5432(tmp_path):
    assert laes(prod_hjem(tmp_path, renviron(PORT=None))).pg["PGPORT"] == "5432"


@pytest.mark.parametrize("port", ["6543", "5433"])
def test_port_6543_afvises(tmp_path, port):
    assert kode(prod_hjem(tmp_path, renviron(PORT=port))) == "PORT"


@pytest.mark.parametrize("navn", ["SFTP_HOST", "SFTP_USER", "SFTP_DIR", "SFTP_KEY"])
def test_sftp_mangler_naevner_kun_navnet(tmp_path, navn):
    linjer = {"SFTP_HOST": "server.example", "SFTP_USER": "kopibruger", "SFTP_DIR": "kopier",
              "SFTP_KEY": "~/n"}
    del linjer[navn]
    with pytest.raises(Fejl) as fanget:
        laes(prod_hjem(tmp_path, sftp="".join(f"{k}={v}\n" for k, v in linjer.items())))
    assert fanget.value.kode == "SFTP_OPSAETNING" and navn in str(fanget.value)
    assert not any(v in str(fanget.value) for v in linjer.values())


def test_sftpfilen_koeres_aldrig(tmp_path):
    spor = tmp_path / "koert"
    m = laes(prod_hjem(tmp_path, sftp=f"touch {spor}\nSFTP_HOST=$(touch {spor})\nSFTP_USER=u\n"
                                      "SFTP_DIR=d\nSFTP_KEY=/n\n"))
    assert m.sftp.host == f"$(touch {spor})" and not spor.exists()


def test_sftp_port_skal_vaere_et_tal(tmp_path):
    assert kode(miljoe_i_test(tmp_path, SFTP_PORT="hemmelig")) == "SFTP_OPSAETNING"


@pytest.mark.parametrize("fil", [".Renviron", ".private/sftp-dump.env"])
def test_manglende_fil_giver_fejl_uden_sti(tmp_path, fil):
    e = prod_hjem(tmp_path)
    (Path(e["HOME"]) / fil).unlink()
    with pytest.raises(Fejl) as fanget:
        laes(e)
    assert str(tmp_path) not in str(fanget.value)


def test_repr_uden_hemmeligheder(tmp_path):
    m = laes(prod_hjem(tmp_path))
    tekst = repr(m) + str(m) + repr(m.sftp) + str(m.sftp)
    for hemmelig in ("opdigtet-prodkode", "opdigtet-prodnoegle", "server.example", "kopibruger",
                     f"db.{PROD_ID}", "postgres'"):
        assert hemmelig not in tekst


# --- lås ---------------------------------------------------------------------------------------------------------------
def test_laas_opretter_rod_og_fil(tmp_path):
    m = laes(miljoe_i_test(tmp_path))
    gammel = os.umask(0o022)
    try:
        with laas(m):
            assert stat.S_IMODE(m.rod.stat().st_mode) == 0o700
            assert stat.S_IMODE((m.rod / "laas").stat().st_mode) == 0o600
    finally:
        os.umask(gammel)
    assert (m.rod / "laas").exists()  # slettes aldrig
    with laas(m):  # kan tages igen
        pass


BARN = """
import json, sys, time
sys.path.insert(0, sys.argv[1])
import miljoe
with miljoe.laas(miljoe.laes(json.loads(sys.argv[2]))):
    print("taget", flush=True)
    time.sleep(60)
"""


def test_laas_slipper_ved_kill_9(tmp_path):
    e = miljoe_i_test(tmp_path)
    m = laes(e)
    barn = subprocess.Popen([sys.executable, "-c", BARN, str(MAPPE), json.dumps(e)], stdout=subprocess.PIPE, text=True)
    try:
        assert barn.stdout.readline().strip() == "taget"
        with pytest.raises(Fejl) as fanget:
            with laas(m):
                pass
        assert fanget.value.kode == "LAAST"
        barn.send_signal(signal.SIGKILL)
        barn.wait(timeout=10)
        with laas(m):
            pass
    finally:
        barn.kill()
        barn.wait()
        barn.stdout.close()

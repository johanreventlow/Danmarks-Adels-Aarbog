"""Tests for miljoe.py. Alle tests giver deres eget environ og en opdigtet HOME; intet netværk."""
import json
import os
import pwd
import signal
import stat
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

MAPPE = Path(__file__).resolve().parent
sys.path.insert(0, str(MAPPE))
import miljoe  # noqa: E402
from miljoe import PROD_ID, Fejl, laas, laes  # noqa: E402


@pytest.fixture(autouse=True)
def rigtigt_hjem(tmp_path, monkeypatch):
    """Et opdigtet »rigtigt hjem«, så testene aldrig rører brugerens."""
    hjem = tmp_path / "rigtigt-hjem"
    monkeypatch.setattr(pwd, "getpwuid", lambda uid: SimpleNamespace(pw_dir=str(hjem)))
    return hjem


def miljoe_i_test(tmp_path, **aendringer):
    """Et fuldt testmiljø; en værdi på None fjerner navnet."""
    e = {
        "HOME": str(tmp_path / "hjem"), "SIKKERHEDSKOPI_TEST": "1", "SIKKERHEDSKOPI_ROD": str(tmp_path / "rod"),
        "PGHOST": str(tmp_path / "socket"), "PGDATABASE": "proevebase", "PGUSER": "proevebruger",
        "PGPASSWORD": "opdigtet-kode", "SUPABASE_URL": "http://127.0.0.1:54999",
        "SUPABASE_SERVICE_ROLE": "opdigtet-noegle", "SFTP_HOST": "127.0.0.1",
        "SFTP_USER": "opdigtet-sftpbruger", "SFTP_DIR": str(tmp_path / "backup"), "SFTP_KEY": str(tmp_path / "ssh-noegle"),
        "SIKKERHEDSKOPI_AGE_NOEGLE": str(tmp_path / "age.key"), "SIKKERHEDSKOPI_AGE_MODTAGER": "age1opdigtet",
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
    assert m.sftp == miljoe.Sftp("127.0.0.1", "opdigtet-sftpbruger", 2222, str(tmp_path / "backup"),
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


def test_age_modtager_kraeves_kun_i_test(tmp_path):
    assert laes(miljoe_i_test(tmp_path)).age_modtager == "age1opdigtet"
    for tom in (None, ""):
        assert kode(miljoe_i_test(tmp_path, SIKKERHEDSKOPI_AGE_MODTAGER=tom)) == "AGE_OPSAETNING"
    prod = prod_hjem(tmp_path)
    prod["SIKKERHEDSKOPI_AGE_MODTAGER"] = "age1enanden"  # må aldrig styre modtageren i prod
    assert laes(prod).age_modtager is None


def test_tom_pghost_er_standardsocket(tmp_path):
    assert "PGHOST" not in laes(miljoe_i_test(tmp_path, PGHOST=None)).pg


def test_test_laeser_ikke_filer_i_hjemmet(tmp_path):
    e = miljoe_i_test(tmp_path, SUPABASE_SERVICE_ROLE=None)
    prod_hjem(tmp_path)  # filerne findes, men må ikke læses
    assert kode(e) == "STORAGE_OPSAETNING"


def test_uden_home_stoppes_der(tmp_path):
    assert kode(miljoe_i_test(tmp_path, HOME=None)) == "HOME"
    assert kode({}) == "HOME"


STIER = ["SIKKERHEDSKOPI_ROD", "SIKKERHEDSKOPI_AGE_NOEGLE", "SFTP_KEY", "SFTP_DIR"]


@pytest.mark.parametrize("navn", STIER)
@pytest.mark.parametrize("hjem", ["hjem", "rigtigt-hjem"])  # HOME og brugerens rigtige hjem
def test_private_stier_afvises_i_test(tmp_path, navn, hjem):
    for sti in (tmp_path / hjem / ".private", tmp_path / hjem / ".private" / "x",
                tmp_path / hjem / "andet" / ".." / ".Private" / "x"):  # macOS skelner ikke store og små
        assert kode(miljoe_i_test(tmp_path, **{navn: str(sti)})) == "IKKE_LOKAL"


@pytest.mark.parametrize("navn", STIER)
@pytest.mark.parametrize("sti", ["relativ/sti", "~bruger/n", "%d/n", "/tmp/%d/n", "/tmp/100%"])
def test_kun_absolutte_stier_uden_procent_i_test(tmp_path, navn, sti):
    assert kode(miljoe_i_test(tmp_path, **{navn: sti})) == "IKKE_LOKAL"  # ssh folder selv ~bruger og %d ud


@pytest.mark.parametrize("navn", STIER)
@pytest.mark.parametrize("hjem", ["hjem", "rigtigt-hjem"])
def test_symlink_ind_i_private_afvises_i_test(tmp_path, navn, hjem):
    (tmp_path / hjem / ".private").mkdir(parents=True)
    (tmp_path / "genvej").symlink_to(tmp_path / hjem / ".private")
    assert kode(miljoe_i_test(tmp_path, **{navn: str(tmp_path / "genvej" / "x")})) == "IKKE_LOKAL"


def test_private_som_selv_er_et_symlink_afvises(tmp_path):
    (tmp_path / "hjem").mkdir()
    (tmp_path / "andetsteds").mkdir()
    (tmp_path / "hjem" / ".private").symlink_to(tmp_path / "andetsteds")
    assert kode(miljoe_i_test(tmp_path, SIKKERHEDSKOPI_ROD=str(tmp_path / "andetsteds" / "r"))) == "IKKE_LOKAL"


@pytest.mark.parametrize("host", ["server.example", "localhost", "127.0.0.2", "127.0.0.1.example", "::1"])
def test_kun_lokal_sftp_i_test(tmp_path, host):
    assert kode(miljoe_i_test(tmp_path, SFTP_HOST=host)) == "IKKE_LOKAL"


@pytest.mark.parametrize("flag, rod", [("", ""), ("", None), (None, ""), ("1", "")])
def test_tomme_testflag_giver_aldrig_prod(tmp_path, flag, rod):
    e = prod_hjem(tmp_path)
    for navn, v in (("SIKKERHEDSKOPI_TEST", flag), ("SIKKERHEDSKOPI_ROD", rod)):
        if v is not None:
            e[navn] = v
    assert kode(e) == "TESTFLAG"


SFTPFELTER = {"SFTP_HOST": "server.example", "SFTP_USER": "kopibruger", "SFTP_PORT": "22",
              "SFTP_DIR": "kopier", "SFTP_KEY": "/n"}


def sftpfil(**v):
    return "".join(f"{k}={x}\n" for k, x in {**SFTPFELTER, **v}.items())


@pytest.mark.parametrize("start", ["~/", "$HOME/", "${HOME}/"])
def test_sftp_noegle_foldes_ud(tmp_path, start):
    e = prod_hjem(tmp_path, sftp=sftpfil(SFTP_KEY=f'"{start}.ssh/n"'))
    assert laes(e).sftp.noegle == tmp_path / "hjem" / ".ssh" / "n"
    t = miljoe_i_test(tmp_path, SFTP_KEY=f"{start}n")
    assert laes(t).sftp.noegle == tmp_path / "hjem" / "n"


@pytest.mark.parametrize("navn", list(SFTPFELTER))
@pytest.mark.parametrize("vaerdi", ["$ANDET/hemmelig", "hemmelig # note", '"hemmelig" # note', "hemmelig\t#n",
                                    " # hemmelig"])
def test_sftp_variabler_og_kommentarer_afvises(tmp_path, navn, vaerdi):
    with pytest.raises(Fejl) as fanget:
        laes(prod_hjem(tmp_path, sftp=sftpfil(**{navn: vaerdi})))
    assert fanget.value.kode == "SFTP_OPSAETNING" and navn in str(fanget.value)
    assert "hemmelig" not in str(fanget.value)


@pytest.mark.parametrize("vaerdi", ["$HOME", "~/$x", "/a/$HOME/n"])
def test_sftp_dollar_andre_steder_afvises(tmp_path, vaerdi):
    assert kode(miljoe_i_test(tmp_path, SFTP_KEY=vaerdi)) == "SFTP_OPSAETNING"


# --- prod (kun opdigtede filer; laes forbinder aldrig) -----------------------------------------------------------------
def test_laeser_prodfilerne(tmp_path):
    e = prod_hjem(tmp_path)
    m = laes(e)
    hjem = Path(e["HOME"])
    assert not m.test and m.rod == hjem / ".private" / "sikkerhedskopi"
    assert m.age_noeglefil == hjem / ".private" / "age" / "daa-dump.key"
    assert m.pg == {"PGHOST": f"db.{PROD_ID}.supabase.co", "PGPORT": "5432", "PGUSER": "postgres",
                    "PGPASSWORD": "opdigtet-prodkode", "PGDATABASE": "postgres", "PGSSLMODE": "verify-full",
                    "PGSSLROOTCERT": str(MAPPE / "supabase-ca.crt"),
                    "PGCONNECT_TIMEOUT": "20", "PGGSSENCMODE": "disable"}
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


@pytest.mark.parametrize("felt", ["HOST", "PORT", "USER", "DB"])
@pytest.mark.parametrize("tegn", [",", " ", "\t", "/", "\\", "="])
def test_kun_en_vaert_og_ingen_forbindelsesstreng(tmp_path, felt, tegn):
    """libpq læser en værtsliste og en forbindelsesstreng; begge kunne pege på et andet projekt."""
    vaerdi = f"db.andet.example{tegn}db.{PROD_ID}.supabase.co"
    with pytest.raises(Fejl) as fanget:
        laes(prod_hjem(tmp_path, renviron(**{felt: vaerdi})))
    assert fanget.value.kode == "FORBINDELSE" and f"SUPABASE_{felt}" in str(fanget.value)
    assert "andet" not in str(fanget.value)


def test_kun_kendte_navne_arves(tmp_path):
    e = prod_hjem(tmp_path)
    kendte = {"PATH": "/usr/bin", "USER": "u", "LOGNAME": "u", "TMPDIR": "/t", "SSH_AUTH_SOCK": "/s", "LANG": "x",
              "LC_ALL": "C", "LC_CTYPE": "UTF-8"}
    e |= kendte | {"DATABASE_URL": "hemmelig", "GITHUB_TOKEN": "hemmelig", "DYLD_INSERT_LIBRARIES": "/x", "path": "/y"}
    assert laes(e).arv == {"HOME": e["HOME"], **kendte}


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
    m = laes(prod_hjem(tmp_path, sftp=f"touch {spor}\nSFTP_HOST=`touch {spor}`\nSFTP_USER=u\n"
                                      "SFTP_DIR=d\nSFTP_KEY=/n\n"))
    assert m.sftp.host == f"`touch {spor}`" and not spor.exists()


def test_sftp_port_skal_vaere_et_tal(tmp_path):
    assert kode(miljoe_i_test(tmp_path, SFTP_PORT="hemmelig")) == "SFTP_OPSAETNING"


@pytest.mark.parametrize("fil", [".Renviron", ".private/sftp-dump.env"])
def test_manglende_fil_giver_fejl_uden_sti(tmp_path, fil):
    e = prod_hjem(tmp_path)
    (Path(e["HOME"]) / fil).unlink()
    with pytest.raises(Fejl) as fanget:
        laes(e)
    assert str(tmp_path) not in str(fanget.value)


# --- udpak (kun kopierne) ----------------------------------------------------------------------------------------------
@pytest.mark.parametrize("renviron", [None, "ANDET=1\n", "SUPABASE_HOST=db.andet.supabase.co\nSUPABASE_USER=x\n"],
                         ids=["ingen-fil", "uden-supabase", "andet-projekt"])
def test_kun_kopier_kraever_ikke_database_eller_storage(tmp_path, renviron):
    e = prod_hjem(tmp_path, renviron=renviron or "")
    if renviron is None:
        (tmp_path / "hjem" / ".Renviron").unlink()
    m = laes(e, kun_kopier=True)
    assert not m.test and m.pg == {} and m.storage_noegle == ""
    assert m.sftp.host == "server.example" and m.age_noeglefil == tmp_path / "hjem" / ".private" / "age" / "daa-dump.key"
    assert kode(e) in ("OPSAETNING", "FORBINDELSE")  # alle andre kommandoer kræver stadig det hele


def test_kun_kopier_kraever_stadig_sftp(tmp_path):
    with pytest.raises(Fejl) as fanget:
        laes(prod_hjem(tmp_path, sftp="SFTP_HOST=server.example\n"), kun_kopier=True)
    assert fanget.value.kode == "SFTP_OPSAETNING"


def test_kun_kopier_i_test(tmp_path):
    uden = miljoe_i_test(tmp_path, SUPABASE_URL=None, SUPABASE_SERVICE_ROLE=None)
    assert laes(uden, kun_kopier=True).storage_noegle == ""
    assert kode(uden) == "IKKE_LOKAL"
    for aendring in ({"SUPABASE_URL": "http://localhost:1"}, {"SUPABASE_URL": ""}, {"PGHOST": "localhost"},
                     {"SFTP_HOST": "server.example"}, {"PGDATABASE": None}, {"SIKKERHEDSKOPI_ROD": f"/x/{PROD_ID}"}):
        with pytest.raises(Fejl) as fanget:
            laes(miljoe_i_test(tmp_path, **aendring), kun_kopier=True)
        assert fanget.value.kode == "IKKE_LOKAL", aendring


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
import json, pwd, sys, time, types
sys.path.insert(0, sys.argv[1])
import miljoe
pwd.getpwuid = lambda uid: types.SimpleNamespace(pw_dir=sys.argv[3])
with miljoe.laas(miljoe.laes(json.loads(sys.argv[2]))):
    print("taget", flush=True)
    time.sleep(60)
"""


def test_laas_slipper_ved_kill_9(tmp_path):
    e = miljoe_i_test(tmp_path)
    m = laes(e)
    barn = subprocess.Popen([sys.executable, "-c", BARN, str(MAPPE), json.dumps(e), str(tmp_path / "rigtigt-hjem")], stdout=subprocess.PIPE, text=True)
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

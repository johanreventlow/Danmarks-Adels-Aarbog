"""Tests for kædens flag --lokal-kopi (lokal_kopi.py): vagterne for prod åbnes kun mod en lokal unix-socket, og ingen miljøvariabel kommer uden om det.

Her er psql og Rscript faket; mod en rigtig server (også en socket-tunnel og ~/.Renviron) prøves det i tests/sql/test-lokal-kopi.py."""
from __future__ import annotations

import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile

import pytest

import lokal_kopi as lk
import run_import_chain as rc
from test_rygrad_kaede import (IMPORT_ID, KP, MAAL, Gate, H, Miljoe, Psql, RYGRAD_FILFLAG, Runner, _frossen, _miljoe, read,
                               write)  # noqa: F401  (_miljoe er autouse)

KOERSEL = subprocess.run


@pytest.fixture
def kopi(monkeypatch):
    """Et miljø, der peger på en lokal socket. Giver socketmappen."""
    mappe = tempfile.mkdtemp(prefix="lk-", dir="/tmp")   # macOS: en socketsti er højst 104 tegn
    s = socket.socket(socket.AF_UNIX)
    s.bind(f"{mappe}/.s.PGSQL.5432")
    for navn in [k for k in os.environ if k.startswith("PG") or k == "DATABASE_URL"]:
        monkeypatch.delenv(navn)
    monkeypatch.setenv("PGHOST", mappe)
    monkeypatch.setenv("PGDATABASE", "opdigtet_kopi")
    yield mappe
    s.close()
    shutil.rmtree(mappe)


@pytest.fixture
def kald(monkeypatch):
    """Alle underprocesser fanges: [(argv, miljø)]. `svar` er (exit, stderr) for psql."""
    ud = type("Kald", (list,), {})()
    ud.svar = (0, "")

    def falsk(argv, **kw):
        ud.append((argv, kw.get("env")))
        return subprocess.CompletedProcess(argv, ud.svar[0], "", ud.svar[1])
    monkeypatch.setattr(rc.subprocess, "run", falsk)
    return ud


OMVEJE = [
    ({"PGHOST": "localhost"}, "PGHOST"), ({"PGHOST": "127.0.0.1"}, "PGHOST"), ({"PGHOST": ""}, "PGHOST"), ({"PGHOST": "db.opdigtet.example"}, "PGHOST"),
    ({"PGHOST": "/tmp,db.opdigtet.example"}, "PGHOST"), ({"PGHOST": "aws-0-eu.pooler.SUPABASE.com"}, "PGHOST peger på Supabase"),
    ({"PGHOSTADDR": "203.0.113.7"}, "PGHOSTADDR er sat"), ({"PGSERVICE": "prod"}, "PGSERVICE er sat"), ({"PGSERVICEFILE": "/opdigtet"}, "PGSERVICEFILE er sat"),
    ({"PGUSER": "postgres.xjnvdhajfyrcytatnzos"}, "PGUSER peger på Supabase"),
    ({"PGOPTIONS": "-c opdigtet.vaert=db.supabase.co"}, "PGOPTIONS peger på Supabase"),
    ({"DATABASE_URL": "postgresql://postgres@db.xjnvdhajfyrcytatnzos.supabase.co/postgres"}, "DATABASE_URL peger på Supabase"),
    ({"PGDATABASE": "postgresql://db.opdigtet.example/x"}, "PGDATABASE"), ({"PGDATABASE": "host=203.0.113.7 dbname=x"}, "PGDATABASE"),
    ({"PGDATABASE": ""}, "PGDATABASE"), ({"PGPORT": "5432,6543"}, "PGPORT"), ({"PGPORT": "5999"}, "ingen PostgreSQL-socket"),
    ({"PGHOST": "/opdigtet/mappe"}, "ingen PostgreSQL-socket"),
]


@pytest.mark.parametrize("over,besked", OMVEJE)
def test_et_miljoe_der_kan_pege_vaek_afvises_foer_noget_koeres(kopi, kald, monkeypatch, over, besked):
    for k, v in over.items():
        monkeypatch.setenv(k, v)
    with pytest.raises(rc.KaedeFejl, match="KAEDE_LOKAL_KOPI_AFVIST") as e:
        rc.lokal_kopi_kald()
    assert besked in str(e.value) and kald == []
    for k, v in over.items():
        assert not v or v not in str(e.value)   # aldrig værdien: den kan være en adgangskode


def test_alle_forbindelser_faar_det_kontrollerede_miljoe_og_vagten(kopi, kald, monkeypatch, tmp_path):
    farlige = {"PGOPTIONS": "-c a=b", "PGSSLMODE": "disable", "PGSYSCONFDIR": "/x", "PGPASSFILE": "/x", "SUPABASE_HOST": "x.supabase.co",
               "R_ENVIRON_USER": "/x", "R_PROFILE_USER": "/x", "R_ENVIRON": "/x", "R_PROFILE": "/x", "DATABASE_URL": "postgresql:///x"}
    for k, v in farlige.items():
        monkeypatch.setenv(k, v)
    psql, runner = rc.lokal_kopi_kald()
    # Miljøet er frosset: en ændring bagefter når ikke en forbindelse.
    monkeypatch.setenv("PGHOST", "db.opdigtet.example")
    psql(tmp_path / "x.sql", {"a": "1"})
    runner(["--manifest", "m"])
    assert len(kald) == 3
    for argv, env in kald:
        assert env["PGHOST"] == kopi and env["PGPORT"] == "5432" and env["PGDATABASE"] == "opdigtet_kopi" and "PATH" in env
        assert not set(farlige) & set(env)
    for argv, _ in kald[:2]:
        assert argv[0] == "psql" and "-X" in argv and "ON_ERROR_STOP=1" in argv and argv[argv.index("-f") + 1] == str(lk.VAGT)
    assert kald[1][0][-1] == str(tmp_path / "x.sql")
    assert kald[2][0] == ["Rscript", "--vanilla", str(rc.RUNNER), "--lokal-kopi", "--manifest", "m", "--tidsgraense-min", "15"]


def test_serverens_eget_nej_stopper_og_libpqs_fejl_vises_ikke(kopi, kald):
    kald.svar = (3, "psql:vagt.sql:9: ERROR:  KAEDE_LOKAL_KOPI_AFVIST: serveren svarer ikke over en lokal unix-socket\nCONTEXT: x")
    with pytest.raises(rc.KaedeFejl, match="serveren svarer ikke over en lokal unix-socket$"):
        rc.lokal_kopi_kald()
    kald.svar = (2, 'psql: error: connection failed: FATAL: password authentication failed for user "hemmelig"')
    with pytest.raises(rc.KaedeFejl) as e:
        rc.lokal_kopi_kald()
    assert "hemmelig" not in str(e.value) and "svarer ikke" in str(e.value)


def _vagter_fra(monkeypatch):
    monkeypatch.setattr(rc, "GATE_REGISTRERING_UNDERSTOETTET", False)
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", False)


def test_vagterne_er_fra_i_koden_og_kan_ikke_slaas_til_med_miljoevariabler():
    kode = ("import sys; sys.path.insert(0, sys.argv[1]); import run_import_chain as rc; "
            "print(rc.GATE_REGISTRERING_UNDERSTOETTET, rc.TILLAEG_UNDERSTOETTET)")
    env = {**os.environ, "GATE_REGISTRERING_UNDERSTOETTET": "True", "TILLAEG_UNDERSTOETTET": "1", "LOKAL_KOPI": "1"}
    r = KOERSEL([sys.executable, "-c", kode, str(rc.HER)], capture_output=True, text=True, env=env)
    assert r.stdout.split() == ["False", "False"], r.stderr


def test_koer_rygrad_med_flaget_aabner_vagterne_kun_med_de_kontrollerede_kald(tmp_path, monkeypatch):
    """Kalderens egne psql og runner bruges aldrig sammen med flaget."""
    _vagter_fra(monkeypatch)
    m, log = Miljoe(tmp_path), []
    lokal_psql, lokal_runner = Psql(IMPORT_ID, log=log), Runner(log=log)
    monkeypatch.setattr(rc, "lokal_kopi_kald", lambda: (lokal_psql, lokal_runner))

    def fremmed(*a, **kw):
        raise AssertionError("kalderens forbindelse er brugt")
    res = m.koer("dry-run", fremmed, fremmed, lokal_kopi=True)
    assert res["status"] == "faerdig" and [t for t in res["trin"] if t["navn"] == "tillaeg"], res
    res = m.koer("apply", fremmed, fremmed, lokal_kopi=True)
    assert res["status"] == "venter_paa_autorisation" and "write-candidates.sql" in [e[0] for e in log], res


def test_uden_flaget_stopper_kaeden_som_foer(tmp_path, monkeypatch):
    _vagter_fra(monkeypatch)
    monkeypatch.setattr(rc, "lokal_kopi_kald", lambda: pytest.fail("flaget er ikke givet"))
    m = Miljoe(tmp_path)
    res = m.koer("apply", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "venter_paa_ddl" and "8.4" in res["fejl"] and "--lokal-kopi" in res["fejl"]
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "venter_paa_tillaeg" and "8.4" in res["fejl"]


@pytest.mark.parametrize("flag", [[], ["--lokal-kopi"]])
def test_main_giver_flaget_videre_og_l1a_koerer_ogsaa_mod_kopien(tmp_path, monkeypatch, capsys, flag):
    from test_run_import_chain import _basis_sha
    _vagter_fra(monkeypatch)
    m = Miljoe(tmp_path)
    monkeypatch.setattr(rc, "standard_gate", Gate())
    write(tmp_path / rc.L1A_MAAL, {**MAAL, "lokal_kopi": bool(flag)})   # mappen hører til den samme kørselsform
    kalderens, lokale = (Psql(IMPORT_ID), Runner()), (Psql(IMPORT_ID), Runner())
    monkeypatch.setattr(rc, "lokal_kopi_kald", lambda: lokale)
    kode = rc.main(["--kaede", str(m.kaede), "--fase1-sha256", _basis_sha(m.kaede), "--dry-run", "--rygrad", "--afgoerelser", str(m.afg),
                    "--afgoerelser-sha256", m.sha, "--s3-pakke-sha256", H("8"), *RYGRAD_FILFLAG(m), *flag], psql=kalderens[0], runner=kalderens[1])
    ud = json.loads(capsys.readouterr().out)
    brugt, ubrugt = (lokale, kalderens) if flag else (kalderens, lokale)
    assert brugt[0].kald and brugt[1].kald and not ubrugt[0].kald and not ubrugt[1].kald
    assert (kode, ud["status"]) == ((0, "faerdig") if flag else (11, "venter_paa_tillaeg")), ud


# --- den frosne tilstand er bundet til databasen og kørselsformen ---------------------------------------------------------

def _oevelse(tmp_path, monkeypatch):
    """En anvendt lokal kørsel: gate A er registreret på kopien, og kæden er standset ved en senere autorisation."""
    _vagter_fra(monkeypatch)
    m, lokal = Miljoe(tmp_path), (Psql(IMPORT_ID), Runner())
    monkeypatch.setattr(rc, "lokal_kopi_kald", lambda: lokal)
    res = m.koer("apply", None, None, lokal_kopi=True)
    assert res["status"] == "venter_paa_autorisation" and read(_frossen(tmp_path) / rc.INDEKS)["gate-A.json"]["registreret"] is True, res
    return m, lokal


def _kun_tilstand(p, r, g):
    """Kun tilstanden (og i main databasens identitet) er læst: ingen udvælger, registrering, runner eller gate."""
    return [k[0] for k in p.kald if k[0] != rc.MAAL_SQL] == ["rygrad_tilstand.sql"] and r.kald == [] and g.kald == []


@pytest.mark.parametrize("vagter", [False, True])   # også efter projektejerens ja må øvelsens tilstand ikke bruges
@pytest.mark.parametrize("modus", ["apply", "dry-run"])
def test_a_oevelsens_mappe_uden_flaget_stopper_foer_noget_koeres(tmp_path, monkeypatch, vagter, modus):
    m, _ = _oevelse(tmp_path, monkeypatch)
    monkeypatch.setattr(rc, "GATE_REGISTRERING_UNDERSTOETTET", vagter)
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", vagter)
    foer = {f.name: f.read_bytes() for f in _frossen(tmp_path).iterdir()}
    p, r, g = Psql(IMPORT_ID), Runner(), Gate()
    with pytest.raises(rc.KaedeFejl, match="KAEDE_FROSSEN_AFVIGER.*lokal_kopi"):
        m.koer(modus, r, p, g)
    assert _kun_tilstand(p, r, g) and {f.name: f.read_bytes() for f in _frossen(tmp_path).iterdir()} == foer


def test_a_main_stopper_foer_l1a(tmp_path, monkeypatch, capsys):
    """L1a kører før rygraden, så kontrollen skal ligge før den: ellers skriver L1a først."""
    from test_run_import_chain import _basis_sha
    m, _ = _oevelse(tmp_path, monkeypatch)
    p, r, g = Psql(IMPORT_ID), Runner(), Gate()
    monkeypatch.setattr(rc, "standard_gate", g)
    kode = rc.main(["--kaede", str(m.kaede), "--fase1-sha256", _basis_sha(m.kaede), "--apply", "--rygrad", "--afgoerelser", str(m.afg),
                    "--afgoerelser-sha256", m.sha, "--s3-pakke-sha256", H("8"), *RYGRAD_FILFLAG(m)], psql=p, runner=r)
    ud = capsys.readouterr()
    assert kode == 2 and ud.out == "" and json.loads(ud.err)["fejl"].startswith("KAEDE_FROSSEN_AFVIGER")
    assert _kun_tilstand(p, r, g)


@pytest.mark.parametrize("andet", [
    {"base": "opdigtet_b", "base_oid": "16999"},   # en kopi gendannet i samme klynge: samme system_identifier
    {"base_oid": "16999"},                         # droppet og gendannet under samme navn
    {"system_identifier": "7000000000000000002"},  # en anden server
])
def test_b_samme_mappe_mod_en_anden_database_stopper(tmp_path, monkeypatch, andet):
    m, _ = _oevelse(tmp_path, monkeypatch)
    p = Psql(IMPORT_ID, **{"rygrad_tilstand.sql": {"import_id": IMPORT_ID, "koersel": 1, "status": "forberedt", "maal": {**MAAL, **andet}}})
    r, g = Runner(), Gate()
    monkeypatch.setattr(rc, "lokal_kopi_kald", lambda: (p, r))
    with pytest.raises(rc.KaedeFejl, match="KAEDE_FROSSEN_AFVIGER") as e:
        m.koer("apply", None, None, g, lokal_kopi=True)
    assert all(k in str(e.value) for k in andet) and _kun_tilstand(p, r, g)


def test_c_haandrettet_registreret_kommer_aldrig_forbi_vagten(tmp_path, monkeypatch):
    """Tilstanden er lavet uden flaget mod samme database, så bindingen passer; index.json er rettet til registreret: true."""
    _vagter_fra(monkeypatch)
    m = Miljoe(tmp_path)
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_ddl"
    sti = _frossen(tmp_path) / rc.INDEKS
    indeks = read(sti)
    assert indeks["gate-A.json"]["registreret"] is False
    indeks["gate-A.json"]["registreret"] = True
    write(sti, indeks)
    p, r, g = Psql(IMPORT_ID), Runner(), Gate()
    res = m.koer("apply", r, p, g)
    assert res["status"] == "venter_paa_ddl" and res["stoppet_ved"] == "klynge-a", res
    assert _kun_tilstand(p, r, g)


@pytest.mark.parametrize("skade", ["mangler", "ugyldig", "ekstra"])
def test_en_mappe_uden_gyldig_binding_opgraderes_ikke(tmp_path, monkeypatch, skade):
    m, lokal = _oevelse(tmp_path, monkeypatch)
    sti = _frossen(tmp_path) / rc.MAAL
    if skade == "mangler":
        sti.unlink()
    else:
        sti.write_text("{" if skade == "ugyldig" else json.dumps({**read(sti), "x": 1}), encoding="utf-8")
    with pytest.raises(rc.KaedeFejl, match="KAEDE_FROSSEN_AFVIGER"):
        m.koer("apply", None, None, lokal_kopi=True)
    assert sti.exists() is (skade != "mangler")


def test_d_genkoersel_mod_samme_kopi_virker_og_genbruger_det_frosne(tmp_path, monkeypatch):
    m, (p, r) = _oevelse(tmp_path, monkeypatch)
    assert read(_frossen(tmp_path) / rc.MAAL) == {**MAAL, "lokal_kopi": True}
    g = Gate()
    res = m.koer("apply", None, None, g, lokal_kopi=True)
    assert res["status"] == "venter_paa_autorisation" and [k[0] for k in p.kald].count("write-candidates.sql") == 1, res


def test_maalet_kontrolleres_igen_lige_foer_en_autorisation_bruges(tmp_path):
    m = Miljoe(tmp_path)
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))
    maal = iter([MAAL])
    p = Psql(IMPORT_ID, **{"rygrad_tilstand.sql": lambda: {"import_id": IMPORT_ID, "koersel": 1, "status": "forberedt",
                                                           "maal": next(maal, {**MAAL, "base_oid": "16999"})}})
    r = Runner()
    res = m.koer("apply", r, p)
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KOERSEL_AENDRET") and r.anvendte() == [], res


def test_main_afviser_flaget_i_et_fjernt_miljoe_foer_noget_koeres(tmp_path, monkeypatch, capsys, kald):
    m = Miljoe(tmp_path)
    monkeypatch.setenv("PGHOST", "aws-0-eu.pooler.supabase.com")
    kode = rc.main(["--kaede", str(m.kaede), "--apply", "--rygrad", "--afgoerelser", str(m.afg), "--afgoerelser-sha256", m.sha,
                    "--s3-pakke-sha256", H("8"), *RYGRAD_FILFLAG(m), "--lokal-kopi"])
    ud = capsys.readouterr()
    assert kode == 2 and json.loads(ud.err)["fejl"].startswith("KAEDE_LOKAL_KOPI_AFVIST") and "pooler" not in ud.err and kald == []


def test_gaten_faar_ingen_forbindelse(monkeypatch):
    for k in ("PGHOST", "DATABASE_URL", "SUPABASE_HOST"):
        monkeypatch.setenv(k, "x")
    set_ = {}

    def falsk(argv, **kw):
        set_.update(kw["env"])
        return subprocess.CompletedProcess(argv, 1, "", "opdigtet")
    monkeypatch.setattr(rc.subprocess, "run", falsk)
    with pytest.raises(rc.KaedeFejl):
        rc.standard_gate({"x": 1}, "A", KP["gate"])
    assert set_ and not {"PGHOST", "DATABASE_URL", "SUPABASE_HOST"} & set(set_)

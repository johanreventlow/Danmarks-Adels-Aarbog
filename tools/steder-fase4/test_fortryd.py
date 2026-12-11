"""Tests af fortryd.py (Task 4). Opdigtede data: bruger test_generer.lille_verden (negative id'er, »Testrup Kirke«).

Fortrydelsens opførsel mod en rigtig base testes af tests/sql/test-steder-fase4.sh (A-fortryd og G); her testes filens
form, kvitteringsafstemningen og CLI'en."""
import hashlib
import importlib.util
import json
import os
import re
import stat
import subprocess
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent


def _laes(navn, fil):
    if navn in sys.modules:
        return sys.modules[navn]
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


tg = _laes("steder_fase4_test_generer", "test_generer.py")
blok = _laes("steder_fase4_sqlblok", "sqlblok.py")
fd = _laes("steder_fase4_fortryd", "fortryd.py")

UID = tg.UID
FORTRYD = HER / "fortryd.py"
OPRETTET = "2026-01-01T00:00:00.123456Z"


@pytest.fixture
def rod(tmp_path, monkeypatch):
    r = tmp_path / "priv"
    r.mkdir()
    monkeypatch.setenv("STEDER_FASE4_PRIVAT_ROD", str(r))
    return r


@pytest.fixture
def verden(tmp_path, rod):
    """(plan, foer, kvitteringer) for den lille verden; sæt-id'erne er opdigtede (101, 102 …) i kørselsrækkefølge."""
    stier = tg.lille_verden(tmp_path / "in")
    r = tg._cli([*stier, rod / "ud", UID], rod)
    assert r.returncode == 0, r.stderr
    plan = json.loads((rod / "ud" / "plan.json").read_text())
    foer = json.loads(stier[3].read_text())
    kvit = []
    for k in plan["kald"]:
        if plan["forventet"]["saet"][str(k["nr"])]:
            kvit.append({"kald": k["nr"], "afgoerelse": str(k["afgoerelse"]), "saet": 100 + k["nr"], "actor": UID,
                         "oprettet": OPRETTET, "digest": f"{k['nr']:032x}"})
    return plan, foer, kvit, rod / "ud" / "plan.json", stier[3]


def _udskrift(kvit: list, plan_sti, **bevis) -> str:
    felt = {"plan": hashlib.sha256(Path(plan_sti).read_bytes()).hexdigest(), "saet": str(len(kvit)),
            "foerste": str(min(k["saet"] for k in kvit)), "sidste": str(max(k["saet"] for k in kvit)), **bevis}
    return "SET\n" + "".join(
        f"STEDER_FASE4_KVITTERING {k['kald']} {k['afgoerelse']} {k['saet']} {k['actor']} {k['oprettet']} {k['digest']}\n"
        for k in kvit) + (f"STEDER_FASE4_BEVIS tilstand=skriv input=x plan={felt['plan']} kald=5 saet={felt['saet']} "
                          f"foerste={felt['foerste']} sidste={felt['sidste']}\n")


def _cli(args, rod_):
    env = dict(os.environ)
    env["STEDER_FASE4_PRIVAT_ROD"] = str(rod_)
    return subprocess.run([sys.executable, "-I", str(FORTRYD), *map(str, args)], env=env, capture_output=True, text=True)


def _kald_ider(sql: str) -> list:
    return [int(m) for m in re.findall(r"^SELECT public\.red_fortryd_change_set\((\d+), false\);$", sql, re.M)]


def test_omvendt_raekkefoelge(verden):
    plan, foer, kvit, *_ = verden
    assert len(kvit) >= 3
    sql = fd.byg_fortryd(plan, foer, kvit)
    assert _kald_ider(sql) == [k["saet"] for k in reversed(kvit)]
    assert _kald_ider(sql) == sorted(_kald_ider(sql), reverse=True)
    # Kvitteringskontrollen står før det første fortryd-kald og dækker alle sæt.
    kontrol = sql[sql.index("STEDER_FASE4_FORTRYD_KVITTERING"):sql.index("SELECT public.red_fortryd_change_set(")]
    assert blok.HAENDELSE_DIGEST_SQL in sql and kontrol
    assert sql.count(blok.HAENDELSE_DIGEST_SQL) == 1
    for k in kvit:
        assert f"({k['kald']}, " in sql or f"({k['kald']})::int" in sql
        assert blok._lit(k["digest"]) in sql
    assert sql.rstrip().endswith(f"SELECT 'STEDER_FASE4_FORTRYDT saet={len(kvit)}' AS fortrydt;")


def test_eet_kald_pr_saetning(verden):
    plan, foer, kvit, *_ = verden
    sql = fd.byg_fortryd(plan, foer, kvit)
    linjer = [l for l in sql.splitlines() if "red_fortryd_change_set" in l and not l.startswith("--")]
    assert len(linjer) == len(kvit)
    for l in linjer:
        assert re.fullmatch(r"SELECT public\.red_fortryd_change_set\(\d+, false\);", l), l
    # Ingen BEGIN/COMMIT eller metakommandoer, og ingen sæt fortrydes to gange.
    for l in sql.splitlines():
        assert not re.match(r"^\s*\\", l)
        assert not re.match(r"^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)\s*;", l, re.IGNORECASE)
    assert len(set(_kald_ider(sql))) == len(kvit)
    assert sql.count(f"DO {blok.DO_TAG}") == sql.count(f"END {blok.DO_TAG};")


def test_laase_raekkefoelge_fortryd(verden):
    plan, foer, kvit, *_ = verden
    sql = fd.byg_fortryd(plan, foer, kvit)
    kode = [l for l in sql.splitlines() if l.strip() and not l.startswith("--")]
    assert kode[0] == ("SELECT set_config('steder_fase4.transaktion', pg_current_xact_id()::text, true) "
                       "IS NOT NULL AS transaktion;")
    assert "STEDER_FASE4_IKKE_EN_TRANSAKTION" in sql and "STEDER_FASE4_STANDARD_STRINGS" in sql
    i = [sql.index(s) for s in (
        "STEDER_FASE4_IKKE_EN_TRANSAKTION",
        "SET LOCAL statement_timeout = '110s';",
        f"set_config('request.jwt.claim.sub', {blok._lit(UID)}, true)",
        "STEDER_FASE4_AKTOER",
        "pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0))",
        "pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet',0))",
        "PERFORM private.steder_struktur_laas();",
        "STEDER_FASE4_FORTRYD_KVITTERING",
        "SELECT public.red_fortryd_change_set(",
        "SET CONSTRAINTS ALL IMMEDIATE;",
        "STEDER_FASE4_EFTER: fortryd ",
        "STEDER_FASE4_FORTRYDT",
    )]
    assert i == sorted(i)
    # Kontraktlåsen er delt, fortryd/slet-låsen eksklusiv (ikke _shared).
    assert "pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet'" not in sql
    assert "STEDER_FASE4_FOERBILLEDE" not in sql


def test_manglende_kvittering_afvises(verden, rod):
    plan, foer, kvit, plan_sti, foer_sti = verden
    for i in range(len(kvit)):
        with pytest.raises(SystemExit, match=r"^STEDER_FASE4_FORTRYD_KVITTERING"):
            fd.byg_fortryd(plan, foer, kvit[:i] + kvit[i + 1:])
    with pytest.raises(SystemExit, match=r"^STEDER_FASE4_FORTRYD_KVITTERING"):
        fd.byg_fortryd(plan, foer, [])
    # CLI: intet skrives, når en linje mangler eller har et forkert format.
    ud = rod / "f" / "fortryd.sql"
    udskr = rod / "k.txt"
    udskr.write_text(_udskrift(kvit[:-1], plan_sti))
    r = _cli([udskr, plan_sti, foer_sti, ud], rod)
    assert r.returncode != 0 and "STEDER_FASE4_FORTRYD_KVITTERING" in r.stderr and not ud.exists()
    with pytest.raises(SystemExit, match=r"^STEDER_FASE4_FORTRYD_KVITTERING"):
        fd.laes_kvitteringer("STEDER_FASE4_KVITTERING 1 -4 101 " + UID + " i-gaar " + "0" * 32 + "\n")


def test_kvittering_med_ukendt_saet_afvises(verden):
    plan, foer, kvit, *_ = verden
    ekstra = {"kald": 99, "afgoerelse": kvit[0]["afgoerelse"], "saet": 999, "actor": UID, "oprettet": OPRETTET,
              "digest": "a" * 32}
    ond = [
        kvit + [ekstra],                                              # et sæt, planen ikke kender
        kvit + [{**kvit[0], "saet": 999}],                            # samme kald to gange
        kvit + [{**kvit[0], "kald": 98}],                             # samme sæt to gange
        [{**kvit[0], "afgoerelse": "andet"}] + kvit[1:],              # forkert afgørelse
        [{**kvit[0], "actor": "0000000a-0000-4000-8000-0000000000ff"}] + kvit[1:],  # forkert aktør
        [kvit[1]] + [kvit[0]] + kvit[2:],                             # sæt-id'er uden for kørselsrækkefølge
    ]
    # Rækkefølgen af kald i listen er ligegyldig; sæt-id'erne skal følge kald-numrene.
    ond[-1] = [{**kvit[0], "saet": kvit[1]["saet"]}, {**kvit[1], "saet": kvit[0]["saet"]}] + kvit[2:]
    for k in ond:
        with pytest.raises(SystemExit, match=r"^STEDER_FASE4_FORTRYD_KVITTERING"):
            fd.byg_fortryd(plan, foer, k)
    # Kvitteringslinjer i vilkårlig rækkefølge giver samme fil.
    assert fd.byg_fortryd(plan, foer, list(reversed(kvit))) == fd.byg_fortryd(plan, foer, kvit)


def test_enkelt_afgoerelse(verden):
    plan, foer, kvit, *_ = verden
    afg = {k["afgoerelse"] for k in kvit}
    assert len(afg) >= 2
    hel = fd.byg_fortryd(plan, foer, kvit)
    for a in sorted(afg):
        mine = [k for k in kvit if k["afgoerelse"] == a]
        sql = fd.byg_fortryd(plan, foer, kvit, a)
        assert _kald_ider(sql) == [k["saet"] for k in reversed(mine)]
        assert f"saet={len(mine)}'" in sql
        # Kun den afgørelses sæt kontrolleres; sammenligningen er smallere end hele kørslens.
        for k in kvit:
            assert (blok._lit(k["digest"]) in sql) == (k["afgoerelse"] == a)
        assert len(sql) < len(hel)
    with pytest.raises(SystemExit, match=r"^STEDER_FASE4_FORTRYD_KVITTERING"):
        fd.byg_fortryd(plan, foer, kvit, "findes-ikke")


def test_cli_skriver_privat_med_sha_og_overskriver_ikke(verden, rod):
    plan, foer, kvit, plan_sti, foer_sti = verden
    udskr = rod / "k.txt"
    udskr.write_text(_udskrift(kvit, plan_sti))
    ud = rod / "f" / "fortryd.sql"
    r = _cli([udskr, plan_sti, foer_sti, ud], rod)
    assert r.returncode == 0, r.stderr
    sha = r.stdout.strip()
    assert re.fullmatch(r"[0-9a-f]{64}", sha)
    assert (rod / "f" / "fortryd.sql.sha256").read_text() == f"{sha}  fortryd.sql\n"
    assert ud.read_text() == fd.byg_fortryd(plan, foer, kvit)
    for p in (ud, rod / "f" / "fortryd.sql.sha256"):
        assert stat.S_IMODE(p.stat().st_mode) == 0o600
    r2 = _cli([udskr, plan_sti, foer_sti, ud], rod)
    assert r2.returncode != 0 and "STEDER_FASE4_STI" in r2.stderr
    r3 = _cli([udskr, plan_sti, foer_sti, rod.parent / "udenfor.sql"], rod)
    assert r3.returncode != 0 and "STEDER_FASE4_STI" in r3.stderr
    # --afgoerelse via CLI
    ud2 = rod / "f" / "en.sql"
    r4 = _cli([udskr, plan_sti, foer_sti, ud2, "--afgoerelse", kvit[0]["afgoerelse"]], rod)
    assert r4.returncode == 0, r4.stderr
    assert ud2.read_text() == fd.byg_fortryd(plan, foer, kvit, kvit[0]["afgoerelse"])


def test_foer_json_skal_vaere_den_planen_er_bygget_paa(verden, rod):
    plan, foer, kvit, plan_sti, foer_sti = verden
    andet = rod / "andet-foer.json"
    andet.write_text(foer_sti.read_text() + "\n")
    udskr = rod / "k.txt"
    udskr.write_text(_udskrift(kvit, plan_sti))
    ud = rod / "f" / "fortryd.sql"
    r = _cli([udskr, plan_sti, andet, ud], rod)
    assert r.returncode != 0 and "STEDER_FASE4_FORTRYD_KVITTERING foer" in r.stderr and not ud.exists()
    assert _cli([udskr, plan_sti, foer_sti, ud], rod).returncode == 0


def test_forskellig_oprettet_afvises(verden):
    plan, foer, kvit, *_ = verden
    ond = [{**kvit[0], "oprettet": "2026-01-01T00:00:00.123457Z"}] + kvit[1:]
    with pytest.raises(SystemExit, match=r"^STEDER_FASE4_FORTRYD_KVITTERING oprettet$"):
        fd.byg_fortryd(plan, foer, ond)


def test_bevis_skal_passe_til_plan_og_kvitteringer(verden, rod):
    plan, foer, kvit, plan_sti, foer_sti = verden
    ud = rod / "f" / "fortryd.sql"
    udskr = rod / "k.txt"
    for aendring in ({"plan": "0" * 64}, {"saet": "999"}, {"foerste": "1"}, {"sidste": "1"}):
        udskr.write_text(_udskrift(kvit, plan_sti, **aendring))
        r = _cli([udskr, plan_sti, foer_sti, ud], rod)
        assert r.returncode != 0 and "STEDER_FASE4_FORTRYD_KVITTERING bevis" in r.stderr and not ud.exists(), aendring
    # Intet bevis, eller to, afvises.
    ren = "".join(l for l in _udskrift(kvit, plan_sti).splitlines(True) if "BEVIS" not in l)
    for tekst in (ren, _udskrift(kvit, plan_sti) + _udskrift(kvit, plan_sti).splitlines()[-1] + "\n"):
        udskr.write_text(tekst)
        r = _cli([udskr, plan_sti, foer_sti, ud], rod)
        assert r.returncode != 0 and "STEDER_FASE4_FORTRYD_KVITTERING bevis" in r.stderr
    # Forskellig oprettet via CLI.
    udskr.write_text(_udskrift(kvit, plan_sti).replace(OPRETTET, "2026-01-01T00:00:00.999999Z", 1))
    r = _cli([udskr, plan_sti, foer_sti, ud], rod)
    assert r.returncode != 0 and "STEDER_FASE4_FORTRYD_KVITTERING oprettet" in r.stderr
    udskr.write_text(_udskrift(kvit, plan_sti))
    assert _cli([udskr, plan_sti, foer_sti, ud], rod).returncode == 0

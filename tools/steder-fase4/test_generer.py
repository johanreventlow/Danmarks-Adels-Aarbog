"""Tests af sqlblok.py og generer.py (Task 3). Kun opdigtede data: negative id'er og navne som »Testrup Kirke«.

Blokkens opførsel mod en rigtig base testes af tests/sql/test-steder-fase4.sh; her testes filens form, CLI'en,
stivagten, determinismen og facit-værktøjerne."""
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


ind = _laes("steder_fase4_indlaes", "indlaes.py")
opl = _laes("steder_fase4_oploes", "oploes.py")
sim = _laes("steder_fase4_simuler", "simuler.py")
blok = _laes("steder_fase4_sqlblok", "sqlblok.py")
gen = _laes("steder_fase4_generer", "generer.py")

UID = "0000000a-0000-4000-8000-00000000000b"
GENERER = HER / "generer.py"


def _sted(i, navn, typ, parent):
    return {"id": i, "navn": navn, "type": typ, "parent_id": parent, "lat": None, "lon": None,
            "wikidata_qid": None, "norm": ind.stedform_norm(navn)}


def _afg(pid, navn, handling, **forslag):
    fs = {"handling": handling, "rent_navn": None, "sammenlaeg_med": None, "type": None,
          "foraelder": {"id": None, "navn": None}, "nye_steder": [], "fakta": [], "opgaver": []}
    fs.update(forslag)
    return {"place_id": pid, "navn": navn, "forslag": fs, "afgoerelse": {"valg": "godkend", "tid": "x"}}


def lille_verden(d: Path) -> list:
    """Skriver de fire inputfiler i d og returnerer stierne (afgørelser, samlet, afvigelser, foer)."""
    foer = {
        "taget": "2026-01-01T00:00:00Z",
        "steder": [_sted(-1, "Testland", "land", None), _sted(-2, "Testby", "by", -1),
                   _sted(-3, "Testrup Kirke", "kirke", -2), _sted(-4, "koret i Testrup Kirke", "kirke", -2),
                   _sted(-5, "Testrup Kirke s.st.", "relativ_henvisning", None),
                   _sted(-6, "Gl. Testby", "by", -1)],
        "fakta": [{"id": -101, "sted_id": -3, "subjekt_type": "person", "subjekt_id": -301, "offentlig": True},
                  {"id": -102, "sted_id": -4, "subjekt_type": "person", "subjekt_id": -301, "offentlig": True},
                  {"id": -103, "sted_id": -4, "subjekt_type": "person", "subjekt_id": -302, "offentlig": False},
                  {"id": -104, "sted_id": -5, "subjekt_type": "person", "subjekt_id": -301, "offentlig": True},
                  {"id": -105, "sted_id": -6, "subjekt_type": "person", "subjekt_id": -301, "offentlig": True}],
        "godser": [{"id": -201, "sted_id": -4, "godssted_id": None}],
        "navneformer": [{"id": -501, "place_id": -3, "navneform": "Testrupkirke", "detalje": None, "opslag": True,
                         "norm": "testrupkirke"}],
        "koblinger": [],
    }
    afg = {"sha256": "opdigtet", "antal": 3, "afgoerelser": [
        _afg(-4, "koret i Testrup Kirke", "sammenlaeg", sammenlaeg_med=-3),
        _afg(-5, "Testrup Kirke s.st.", "pr_faktum", type="relativ_henvisning",
             fakta=[{"fact_id": -104, "til_id": -3, "til_navn": "Testrup Kirke", "status": "afklaret"}]),
        _afg(-6, "Gl. Testby", "behold", rent_navn="Gammel Testby", foraelder={"id": None, "navn": "Testshire"}),
    ]}
    samlet = [{"place_id": -4, "navn": "koret i Testrup Kirke",
               "detaljer": [{"fact_id": -102, "detalje": "koret"}, {"fact_id": -103, "detalje": "koret"}]}]
    afv = {"detalje_ret": {}, "sammenlaeg": {}, "opslag_false": [],
           "nye_foraeldre": [{"navn": "Testshire", "type": "region", "foraelder_id": -1, "foraelder_navn": "Testland"}]}
    d.mkdir(parents=True, exist_ok=True)
    stier = []
    for navn, data in (("afgoerelser.json", afg), ("samlet.json", samlet), ("afvigelser.json", afv),
                       ("foer.json", foer)):
        (d / navn).write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        stier.append(d / navn)
    return stier


@pytest.fixture
def rod(tmp_path, monkeypatch):
    r = tmp_path / "priv"
    r.mkdir()
    monkeypatch.setenv("STEDER_FASE4_PRIVAT_ROD", str(r))
    return r


@pytest.fixture
def blokken(tmp_path):
    stier = lille_verden(tmp_path / "in")
    inp = ind.laes_input(*stier, UID)
    kald, _ = opl.oploes(inp)
    forv = sim.simuler(inp, kald)
    return blok.byg_blok(inp, kald, forv, "a" * 64)


def _cli(args, rod_):
    env = dict(os.environ)
    env["STEDER_FASE4_PRIVAT_ROD"] = str(rod_)
    return subprocess.run([sys.executable, "-I", str(GENERER), *map(str, args)], env=env, capture_output=True,
                          text=True)


def _udsagn(sql: str) -> list:
    """De øverste sætninger (DO-kroppe og literaler slået sammen), uden kommentarlinjer."""
    linjer = [l for l in sql.splitlines() if not l.startswith("--")]
    return [s.strip() for s in "\n".join(linjer).split(f"END {blok.DO_TAG};")]


# ---------- blokkens form ----------

def test_blok_har_ingen_begin_commit_eller_metakommandoer(blokken):
    for l in blokken.splitlines():
        assert not re.match(r"^\s*\\", l), l
        assert not re.match(r"^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)\s*;", l, re.IGNORECASE), l
        assert not re.match(r"^\s*(BEGIN\s+TRANSACTION|BEGIN\s+WORK)", l, re.IGNORECASE), l
    # Hver DO-krop åbnes og lukkes med samme tag.
    assert blokken.count(f"DO {blok.DO_TAG}") == blokken.count(f"END {blok.DO_TAG};")


def test_blok_starter_med_transaktionsvagt(blokken):
    kode = [l for l in blokken.splitlines() if l.strip() and not l.startswith("--")]
    assert kode[0] == ("SELECT set_config('steder_fase4.transaktion', pg_current_xact_id()::text, true) "
                       "IS NOT NULL AS transaktion;")
    assert kode[1] == f"DO {blok.DO_TAG}"
    vagt = blokken[blokken.index(kode[1]):blokken.index(f"END {blok.DO_TAG};")]
    assert "STEDER_FASE4_IKKE_EN_TRANSAKTION" in vagt and "STEDER_FASE4_STANDARD_STRINGS" in vagt
    efter = blokken[blokken.index(f"END {blok.DO_TAG};"):]
    i_lock, i_stmt, i_aktoer = (efter.index("SET LOCAL lock_timeout = '10s';"),
                                efter.index("SET LOCAL statement_timeout = '110s';"),
                                efter.index("STEDER_FASE4_AKTOER"))
    assert i_lock < i_aktoer and i_stmt < i_aktoer
    # Sessionsindstillingerne låses før første writer (#699).
    assert efter.index("SET LOCAL extra_float_digits = 1;") < i_aktoer
    assert efter.index("SET LOCAL TimeZone = 'UTC';") < i_aktoer
    assert f"set_config('request.jwt.claim.sub', {blok._lit(UID)}, true)" in efter[:i_aktoer]
    # Intet skrives før vagten, aktøren og tilstanden: første writer-kald kommer efter alle tre.
    assert blokken.index("STEDER_FASE4_TILSTAND") < blokken.index("public.red_")


def test_laase_raekkefoelge(blokken):
    i = [blokken.index(s) for s in (
        "pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))",
        "PERFORM private.steder_struktur_laas();",
        "FROM public.estate e WHERE e.id = ANY (",
        "FROM public.place p WHERE p.id = ANY (",
        "FROM public.fact f WHERE f.id = ANY (",
        "STEDER_FASE4_FOERBILLEDE",
        "-- KALD 1/",
    )]
    assert i == sorted(i)
    laase = blokken[i[0]:i[5]]
    assert re.search(r"public\.estate e WHERE e\.id = ANY \([^)]*\]::bigint\[\]\) ORDER BY e\.id FOR NO KEY UPDATE;", laase)
    assert re.search(r"public\.place p WHERE p\.id = ANY \([^)]*\]::bigint\[\]\) ORDER BY p\.id FOR UPDATE;", laase)
    assert re.search(r"public\.fact f WHERE f\.id = ANY \([^)]*\]::bigint\[\]\) ORDER BY f\.id FOR NO KEY UPDATE;", laase)
    # Id-listerne står i stigende orden.
    for arr in re.findall(r"ARRAY\[([-0-9,]*)\]::bigint\[\]", laase):
        tal = [int(x) for x in arr.split(",") if x]
        assert tal == sorted(tal)


def test_hvert_kald_nulstiller_saet(blokken):
    dele = blokken.split("-- KALD ")[1:]
    assert len(dele) == 5  # opret Testshire, ret -6, sammenlæg -4 -> -3, ret -5 (no-op) og flyt -104
    for d in dele:
        kald = d.index("v_r := public.red_")
        nulstil = d.index("PERFORM set_config('app.change_set_id', '', true);")
        bevis = d.index("IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN")
        assert nulstil < bevis < kald
        assert "STEDER_FASE4_EFTER" in d[bevis:kald]
        assert f"cs.operation = '{blok.OPERATION}'" in d and f"cs.actor_id = {blok._lit(UID)}::uuid" in d


def test_bevis_linje_format(blokken):
    # Beviset er den sidste sætning; intet SELECT eller DO efter det.
    sidste = blokken[blokken.rindex("\nSELECT ") + 1:]
    assert sidste.startswith("SELECT format('STEDER_FASE4_BEVIS tilstand=%s input=")
    assert sidste.rstrip().endswith("AS bevis;") and sidste.count(";") == 1
    tekst = re.search(r"'(STEDER_FASE4_BEVIS [^']*)'", sidste).group(1)
    assert re.fullmatch(
        r"STEDER_FASE4_BEVIS tilstand=%s input=[0-9a-f]{64},[0-9a-f]{64},[0-9a-f]{64},[0-9a-f]{64} plan=a{64} "
        r"kald=5 saet=%s foerste=%s sidste=%s detaljer=2 offentlige=1", tekst), tekst


def test_tekster_dollar_citeres_og_tags_afvises():
    assert blok._lit("Testrup Kirke's kor") == "$sf4t$Testrup Kirke's kor$sf4t$"
    assert blok._lit(None) == "NULL::text"
    for ond in ("a$sf4t$b", "slut$sf4t", "x$sf4$y", "slut$sf4", "nul\x00"):
        with pytest.raises(SystemExit, match="dollar-tag"):
            blok._lit(ond)


# ---------- CLI ----------

def test_cli_skriver_sha_filer_og_overskriver_ikke(tmp_path, rod):
    stier = lille_verden(tmp_path / "in")
    ud = rod / "steder-fase4" / "ud"
    r = _cli([*stier, ud, UID], rod)
    assert r.returncode == 0, r.stderr
    shaer = r.stdout.split()
    assert len(shaer) == 2 and all(re.fullmatch(r"[0-9a-f]{64}", s) for s in shaer)
    assert r.stdout == f"{shaer[0]}\n{shaer[1]}\n"
    for navn, sha in (("plan.json", shaer[0]), ("datablok.sql", shaer[1])):
        assert hashlib.sha256((ud / navn).read_bytes()).hexdigest() == sha
        assert (ud / f"{navn}.sha256").read_text() == f"{sha}  {navn}\n"
        for p in (ud / navn, ud / f"{navn}.sha256"):
            assert stat.S_IMODE(p.stat().st_mode) == 0o600
    assert stat.S_IMODE(ud.stat().st_mode) == 0o700
    plan = json.loads((ud / "plan.json").read_text())
    assert set(plan) == {"input_sha", "redaktoer_uid", "afgoerelser", "kald", "forventet"}
    assert plan["redaktoer_uid"] == UID and set(plan["afgoerelser"]) == {"-4", "-5", "-6", "afvigelse:nye_foraeldre"}
    assert f"plan.json sha256 {shaer[0]}" in (ud / "datablok.sql").read_text()
    foer = {p: p.read_bytes() for p in ud.iterdir()}
    r2 = _cli([*stier, ud, UID], rod)
    assert r2.returncode != 0 and "STEDER_FASE4_STI" in r2.stderr
    assert {p: p.read_bytes() for p in ud.iterdir()} == foer


def test_cli_afviser_ud_uden_for_rod(tmp_path, rod):
    stier = lille_verden(tmp_path / "in")
    r = _cli([*stier, tmp_path / "udenfor", UID], rod)
    assert r.returncode != 0 and "STEDER_FASE4_STI" in r.stderr
    assert not (tmp_path / "udenfor").exists()
    git = rod / "checkout"
    (git / ".git").mkdir(parents=True)
    r = _cli([*stier, git / "ud", UID], rod)
    assert r.returncode != 0 and "STEDER_FASE4_STI" in r.stderr
    assert not (git / "ud").exists()


def test_sha_deterministisk(tmp_path, rod):
    stier = lille_verden(tmp_path / "in")
    a = _cli([*stier, rod / "a", UID], rod)
    b = _cli([*stier, rod / "b", UID], rod)
    assert a.returncode == 0 and b.returncode == 0, (a.stderr, b.stderr)
    assert a.stdout == b.stdout
    assert (rod / "a" / "datablok.sql").read_bytes() == (rod / "b" / "datablok.sql").read_bytes()
    # En anden uid giver en anden plan og blok.
    c = _cli([*stier, rod / "c", "0000000a-0000-4000-8000-00000000000c"], rod)
    assert c.returncode == 0 and c.stdout.split() != a.stdout.split()


# ---------- facit ----------

UDSKRIFT = """SET
t
STEDER_FASE4_KVITTERING 1 afvigelse:nye_foraeldre 11 {uid} 2026-01-01T00:00:00.000000Z 0123456789abcdef0123456789abcdef
STEDER_FASE4_FACIT 1 place INSERT ny:testshire|region|-1 {d1}
STEDER_FASE4_FACIT 3 place_navneform INSERT nf:-3|koret i testrup kirke {d2}
STEDER_FASE4_FACIT 3 fact UPDATE -102 {d3}
STEDER_FASE4_BEVIS tilstand=skriv input={s},{s},{s},{s} plan={p} kald=4 saet=3 foerste=11 sidste=13 detaljer=2 offentlige=1
""".format(uid=UID, d1="1" * 32, d2="2" * 32, d3="3" * 32, s="e" * 64, p="f" * 64)


def test_facit_fra_udskrift_og_facit_sql(tmp_path, rod):
    udskrift = rod / "generalproeve.out"
    udskrift.write_text(UDSKRIFT)
    fj, fs = rod / "ud" / "facit.json", rod / "ud" / "facit.sql"
    r = _cli(["--facit", udskrift, fj], rod)
    assert r.returncode == 0, r.stderr
    facit = json.loads(fj.read_text())
    assert facit["plan"] == "f" * 64 and facit["kald"] == 4
    assert facit["haendelser"] == [
        {"kald": 1, "tabel": "place", "op": "INSERT", "noegle": "ny:testshire|region|-1", "digest": "1" * 32},
        {"kald": 3, "tabel": "place_navneform", "op": "INSERT", "noegle": "nf:-3|koret i testrup kirke",
         "digest": "2" * 32},
        {"kald": 3, "tabel": "fact", "op": "UPDATE", "noegle": "-102", "digest": "3" * 32}]
    assert r.stdout.strip() == hashlib.sha256(fj.read_bytes()).hexdigest()
    r = _cli(["--facit-sql", fj, fs], rod)
    assert r.returncode == 0, r.stderr
    sql = fs.read_text()
    assert "CREATE TEMP TABLE pg_temp.steder_fase4_facit (kald int NOT NULL, tabel text NOT NULL" in sql
    assert "INSERT INTO pg_temp.steder_fase4_facit (kald, tabel, op, noegle, digest) VALUES" in sql
    assert "(3, 'place_navneform', 'INSERT', $sf4t$nf:-3|koret i testrup kirke$sf4t$, '" + "2" * 32 + "')" in sql
    assert "STEDER_FASE4_IKKE_EN_TRANSAKTION" in sql and "STEDER_FASE4_STANDARD_STRINGS" in sql
    for l in sql.splitlines():
        assert not re.match(r"^\s*\\", l)
        assert not re.match(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", l, re.IGNORECASE)
    for p in (fj, fs):
        assert stat.S_IMODE(p.stat().st_mode) == 0o600
    # Overskrives ikke, og ud-stien skal være privat.
    for args in (["--facit", udskrift, fj], ["--facit-sql", fj, fs], ["--facit", udskrift, tmp_path / "f.json"]):
        r = _cli(args, rod)
        assert r.returncode != 0 and "STEDER_FASE4_STI" in r.stderr


def test_facit_afviser_udskrift_uden_skrive_bevis():
    with pytest.raises(SystemExit, match="STEDER_FASE4_FACIT"):
        gen.facit_fra_udskrift(UDSKRIFT.replace("tilstand=skriv", "tilstand=sammenlign"))
    with pytest.raises(SystemExit, match="STEDER_FASE4_FACIT"):
        gen.facit_fra_udskrift(UDSKRIFT + "efterslæb\n")
    with pytest.raises(SystemExit, match="STEDER_FASE4_FACIT"):
        gen.facit_fra_udskrift("\n".join(l for l in UDSKRIFT.splitlines() if "FACIT" not in l))
    # facit.sql skriver kun validerede felter (også planens sha i kommentaren).
    facit = gen.facit_fra_udskrift(UDSKRIFT)
    for ond in ({"plan": "f" * 64 + "\nDROP TABLE x;"}, {"plan": None}):
        with pytest.raises(SystemExit, match="STEDER_FASE4_FACIT"):
            gen.facit_sql({**facit, **ond})
    for ond in ({"tabel": "place; DROP"}, {"op": "TRUNCATE"}, {"digest": "z" * 32}, {"kald": 0},
                {"noegle": "x$sf4t$y"}):
        h = [{**facit["haendelser"][0], **ond}]
        with pytest.raises(SystemExit, match="STEDER_FASE4"):
            gen.facit_sql({**facit, "haendelser": h})


def test_digests_holdes_adskilt(blokken):
    # Kvitteringen bruger HAENDELSE_DIGEST_SQL (rå row_pk og id'er); facit bruger FACIT_DIGEST (naturlig nøgle).
    i = blokken.index("SELECT format('STEDER_FASE4_KVITTERING")
    kvit = blokken[i:blokken.index(";\n", i)]
    assert blok.HAENDELSE_DIGEST_SQL in kvit and blok.FACIT_DIGEST not in kvit
    assert blokken.count(blok.HAENDELSE_DIGEST_SQL) == 1
    for d in blokken.split("-- KALD ")[1:]:
        d = d[:d.index(f"END {blok.DO_TAG};")]
        assert blok.FACIT_DIGEST in d and blok.HAENDELSE_DIGEST_SQL not in d
    assert "row_pk::text" in blok.HAENDELSE_DIGEST_SQL and "row_pk" not in blok.FACIT_DIGEST

    # Id-udskiftningen (samme FACIT_SUBST som SQL'en): to sæt, der kun adskiller sig ved de nye id'er, giver samme facit.
    def saet(sted, form, cs_navn="Testshire"):
        return [
            {"tabel": "place", "op": "INSERT", "row_pk": {"id": sted}, "foer": None,
             "efter": {"id": sted, "navn": cs_navn, "type": "region", "parent_id": -1}},
            {"tabel": "place_navneform", "op": "INSERT", "row_pk": {"id": form}, "foer": None,
             "efter": {"id": form, "place_id": sted, "navneform": "Testshire Amt", "detalje": None}},
            {"tabel": "place", "op": "UPDATE", "row_pk": {"id": -6},
             "foer": {"id": -6, "navn": "Gl. Testby", "parent_id": -1},
             "efter": {"id": -6, "navn": "Gammel Testby", "parent_id": sted}},
            {"tabel": "fact_stedform", "op": "INSERT", "row_pk": {"fact_id": -105}, "foer": None,
             "efter": {"fact_id": -105, "navneform_id": form}},
        ]
    ider = lambda s, f: {("sted", s): "ny:testshire|region|-1", ("form", f): "nf:ny:testshire|region|-1|testshire amt"}
    a = blok.facit_model(saet(7, 3), ider(7, 3))
    b = blok.facit_model(saet(1007, 2003), ider(1007, 2003))
    assert a == b
    assert blok.facit_model(saet(7, 3, "Testshyre"), ider(7, 3)) != a

    # Et eksisterende id udskiftes ikke: et andet eksisterende forælder-id giver et andet facit.
    c = saet(7, 3)
    c[2]["efter"]["parent_id"] = -2
    assert blok.facit_model(c, ider(7, 3)) != a
    # Kolonner uden for FACIT_SUBST (fx subjekt_id) udskiftes aldrig.
    assert all(k in ("id", "parent_id", "sted_id", "godssted_id", "place_id", "navneform_id")
               for _, k, _ in blok.FACIT_SUBST)


# ---------- review-rettelser efter Task 3 ----------

def test_bool_kraever_en_ren_bool():
    assert blok._bool(True) == "true" and blok._bool(False) == "false" and blok._bool(None) == "NULL::boolean"
    for ond in (1, 0, "true", "", [], 1.0):
        with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 0"):
            blok._bool(ond)


def test_facit_afviser_ukendt_facit_linje_og_noegle_med_linjeskift():
    # En linje, der nævner FACIT men ikke har formatet (også med præfiks eller ukendt op), afvises.
    for ond in ("xSTEDER_FASE4_FACIT 1 place INSERT k " + "1" * 32, "STEDER_FASE4_FACIT",
                "STEDER_FASE4_FACIT 1 place MERGE k " + "1" * 32, "# STEDER_FASE4_FACIT 1 place INSERT k " + "1" * 32):
        tekst = UDSKRIFT.replace("STEDER_FASE4_BEVIS", ond + "\nSTEDER_FASE4_BEVIS", 1)
        with pytest.raises(SystemExit, match="STEDER_FASE4_FACIT"):
            gen.facit_fra_udskrift(tekst)
    # En nøgle med linjeskift (fra en hånd-redigeret facit.json) afvises, før facit.sql skrives.
    facit = gen.facit_fra_udskrift(UDSKRIFT)
    for ond in ("a\nb", "a\rb"):
        h = [{**facit["haendelser"][0], "noegle": ond}]
        with pytest.raises(SystemExit, match="STEDER_FASE4_FACIT"):
            gen.facit_sql({**facit, "haendelser": h})

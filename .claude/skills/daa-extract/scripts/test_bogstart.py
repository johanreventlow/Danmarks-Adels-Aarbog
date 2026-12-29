"""Værnene i importprogrammet til nye bøger (tools/ny-udgave/bogstart.py).  Uden database: psql, R og kæden er attrapper, og prods forbindelse er
opdigtet.  Hele forløbet på en rigtig base er tests/sql/test-ny-udgave-bogstart.py.  Hvert værn har en prøve, der viser, at det stopper."""
import json
import os
import re
import shutil
import sys
import types
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(REPO / "tools/ny-udgave"))
import bogimport as bi
import bogstart as bs

ims = bi.ims
IMP, AKT = "11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"
MAAL = {"base": "postgres", "base_oid": "1", "system_identifier": "7"}
BOG = {"noegle": "daa:1900:proeve", "navn": "daa-1900-proeve", "personpraefiks": "px:"}
LEVER = "PX-B.3.0-U"
FUNKTIONER = {"private.f()": "a"}
RENVIRON = f"SUPABASE_HOST=aws.pooler.supabase.com\nSUPABASE_USER=postgres.{ims.PROD_ID}\nSUPABASE_PASSWORD=opdigtet\nSUPABASE_SSLMODE=require\n"
KOPI_OK = "OK kopi_frisk: /x/kopi.age\nOK kopi_sha256: " + "a" * 64 + "\n"


def tilstand(**over):
    return {"import": {"id": IMP, "status": "delvist skrevet", "koersel": 1}, "andre_aabne_importer": 0, "aabne_batches": 0, "kandidatkoersler": 0, "skriv": {"INSERT person": 3},
            "importens_levende": 1, "levende_poster": [LEVER], "levende_ikke_lukket": 0, "levendes_biografier": 1, "importens_synlige": 0, "importens_udgivne_biografier": 0,
            "importens_aktive_slaegter": 0, "overgang_nr": 0, "rygrad_profil": {"id": 7, "profile_id": "rygrad", "profile_sha256": "c" * 64}, "importens_fremmede_medlemskaber": 0,
            "basen": {"person": 100, "change_set": 5, "change_event": 9}, "redaktoerer": [AKT], "mangler_rettighed": 0, "roller_mangler": [], **over}


class Verden:
    """Alle underprogrammer: noterer kald og miljø og svarer som en rask base, medmindre prøven siger andet."""

    def __init__(self):
        self.kald, self.t, self.svar, self.kode = [], tilstand(), {}, {}

    def run(self, argv, env=None, **_kw):
        navn = next((Path(a).name for a in reversed(argv) if re.search(r"\.(sql|R|py|zsh)$", a) and Path(a).name != "lokal_kopi_vagt.sql"), argv[-1] if argv[0] != "git" else argv[2])
        self.kald.append((navn, argv, dict(env or {})))
        ud = {"maal.sql": json.dumps(MAAL), "tilstand.sql": json.dumps(self.t), "funktioner.sql": json.dumps(FUNKTIONER), "doedsliste.sql": json.dumps([{"persona_key": "px:A", "sha256": "d" * 64}]),
              "sikkerhedskopi.zsh": KOPI_OK, "apply_reimport.R": '{"status": "finalized"}', **self.svar}.get(navn, "")
        if "--proev-forbindelse" in argv:
            ud = json.dumps({"status": "forbindelse_ok", "tidsgraense": "15min", "maa_skrive": True})
        if "--ud" in argv:
            Path(argv[argv.index("--ud") + 1]).write_text(json.dumps({"id": IMP}))
        return ims.subprocess.CompletedProcess(argv, self.kode.get(navn, 0), ud, "")

    def navne(self):
        return [n for n, *_ in self.kald]


@pytest.fixture(autouse=True)
def _samme_umask():
    """`main` sætter umask 077 for hele processen; uden dette arver de næste testfiler den."""
    foer = os.umask(0o022)
    os.umask(foer)
    yield
    os.umask(foer)


@pytest.fixture
def verden(tmp_path, monkeypatch):
    """Et tomt hjem med en opdigtet ~/.Renviron, en bog med facit og en klargjort privat mappe til prod."""
    v = Verden()
    (tmp_path / ".Renviron").write_text(RENVIRON)
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.delenv("BOGSTART_PRIVAT_ROD", raising=False)
    monkeypatch.setattr(ims.subprocess, "run", v.run)
    monkeypatch.setattr(bi.flok_profiler, "tjek_bog", lambda b: b)
    monkeypatch.setattr(bi.tempfile, "tempdir", None)
    for n in ("NOEGLE", "GRUPPER", "RUNBOOK"):
        monkeypatch.setattr(ims, n, getattr(ims, n))
    kode = bi.kode_sha
    monkeypatch.setattr(bi, "kode_sha", lambda _f: "k" * 64)   # den rigtige sum er dyr; den har sine egne prøver
    v.kode_sha = kode
    v.bogfil = tmp_path / "bog.json"
    v.bogfil.write_text(json.dumps(BOG))
    v.kilder = tmp_path / ".private/bogstart" / BOG["navn"] / "prod/kilder"
    for n, x in {"opsaetning.json": json.dumps({"bog": "x", "medlem": AKT, "ikke_par": []}), "verificeret": "Opdigtet tekst.", "positivliste": "[]", "model/person_post/lager/a.json": "{}",
                 "kort/ark-01/ark.json": "{}", "kort/ark-01/svar.json": "{}", bi.SALT: "salt", bi.KAN_LEVE: json.dumps(bi.kan_leve_fil("salt", [LEVER]))}.items():
        (v.kilder / n).parent.mkdir(parents=True, exist_ok=True)
        (v.kilder / n).write_text(x)
    trin = {"foer": bi.talsummer("salt", {"INSERT person": 3}), "levende": True}
    facit = {"skema": bi.FACIT_SKEMA, "noegle": BOG["noegle"], "kode_sha256": "k" * 64, "funktioner_sha256": bi.sha(json.dumps(FUNKTIONER, sort_keys=True).encode()), "kan_leve": bi.kan_leve_fil("salt", [LEVER])["sum"],
             "filer": bi.fil_summer("salt", {f.relative_to(v.kilder).as_posix(): f for f in v.kilder.rglob("*") if f.is_file() and f.name not in (bi.SALT, bi.KAN_LEVE)}),
             "aftalt_tid": {}, "sprunget": {}, "ikke_par": bi.listesum("salt", [["B", "A", "x", "b" * 64]]), "kontrol": {}, "navnetraef": [], "uden_navn": bi.listesum("salt", []),
             "doedsliste": {n: bi.linjesum("salt", [f"{n}\tpx:A\t{'d' * 64}"]) for n in ("s5", "s6")},
             "trin": {n: {**trin, "operationer": bi.talsummer("salt", {"person_create": 1}), "sekunder": 10} for n in ("s5", "s6", "s7a", "udgiv")} | {"efter familier": trin, "efter opret": {"foer": {}, "levende": False}}}
    v.facit = lambda **over: ims.skriv_json(bi.facit_sti(v.bogfil), {**facit, **over})
    v.facit()
    v.start = lambda maal="prod", **over: _start(v, tmp_path, maal, over)
    v.manifest = tmp_path / "m.json"
    v.manifest.write_text(json.dumps({"operations": [{"dependency_class": "person_create"}]}))
    v.koer = lambda trin, *a: bs.main(["prod", trin, "--bog", str(v.bogfil), *a])
    return v


def _start(v, tmp, maal, over):
    b = bs.Bogstart(maal, v.bogfil, {**ims.laes(bi.facit_sti(v.bogfil)), **over}, tmp / ".private/bogstart" / BOG["navn"])
    b.kilder = v.kilder
    b.log.mkdir(parents=True, exist_ok=True)
    b.env, b.maal = {"PATH": "/usr/bin"}, MAAL
    return b


@pytest.fixture
def aaben(verden, monkeypatch):
    """Som efter projektejerens ja til prod, og med et menneske, der svarer ja."""
    monkeypatch.setattr(bs, "PROD_SKRIVNING_TILLADT", True)
    for x in ims.VAGTER:
        monkeypatch.setattr(ims.ric, x, True)
    verden.spurgt = []
    monkeypatch.setattr(ims, "tjek_terminal", lambda: None)
    monkeypatch.setattr(ims, "spoerg_ja", verden.spurgt.append)
    return verden


def stop(kode, f, *a):
    with pytest.raises(bs.Stop) as e:
        f(*a)
    assert e.value.kode == kode, str(e.value)
    return str(e.value)


# --- prod er lukket ------------------------------------------------------------------------------------------------------------------
def test_prod_vagten_er_lukket_i_repoet():
    linjer = re.findall(rf"(?m)^{bi.PROD_VAGT}\b.*$", (REPO / "tools/ny-udgave/bogstart.py").read_text(encoding="utf-8"))
    assert linjer == [f"{bi.PROD_VAGT} = False"] and bs.PROD_SKRIVNING_TILLADT is False


FREM = [t for t in bs.SKRIVER if t not in ("skjul", "fortryd")]


@pytest.mark.parametrize("trin", FREM)
def test_hvert_skrivetrin_i_prod_er_spaerret(verden, monkeypatch, capsys, trin):
    for x in ims.VAGTER:
        monkeypatch.setattr(ims.ric, x, True)
    monkeypatch.setattr(ims, "tjek_terminal", lambda: None)
    assert verden.koer(trin, "--jeg-mener-det") == 1 and verden.koer(trin) == 2
    assert "BOG_PROD_LUKKET" in capsys.readouterr().err and verden.kald == []


def test_spaerringen_gaelder_ogsaa_uden_om_main(verden, capsys):
    b = verden.start()
    for f, *a in ((b.udsted, "s5", verden.manifest, "p"), (b.udsted, "udgiv", verden.manifest, "p"), (b.kaede, "l1b", verden.manifest), (b.tjek_foer_skrivning,)):
        stop("BOG_PROD_LUKKET", f, *a)
    assert verden.kald == []


def test_skriver_er_alle_trin_undtagen_dem_der_kun_laeser():
    assert set(bs.SKRIVER) == {"opret", "kilder", "laesning", "placering", "kandidater", "personer", "aegtefaeller", "familier", "importer", "udgiv", "skjul", "fortryd"}


@pytest.mark.parametrize("trin, aaben_vagt", [*((t, True) for t in bs.SKRIVER), ("skjul", False), ("fortryd", False)])
def test_uden_en_terminal_kan_intet_skrives_i_prod(verden, monkeypatch, capsys, trin, aaben_vagt):
    """Selv når alt andet er åbnet."""
    monkeypatch.setattr(bs, "PROD_SKRIVNING_TILLADT", aaben_vagt)
    for x in ims.VAGTER:
        monkeypatch.setattr(ims.ric, x, True)
    if trin in bi.GRUPPER:
        ims.skriv_json(verden.kilder.parent / "faerdige-trin.json", list(bi.GRUPPER)[:list(bi.GRUPPER).index(trin)])
    assert verden.koer(trin, "--jeg-mener-det") == 1
    assert "IMPSTART_INGEN_TERMINAL" in capsys.readouterr().err and verden.kald == []


def test_testindstillingen_gaelder_ikke_prod(verden, monkeypatch, tmp_path):
    monkeypatch.setenv("BOGSTART_PRIVAT_ROD", str(tmp_path))
    assert bs.main(["prod", "--foer", "--bog", str(verden.bogfil)]) == 2 and verden.kald == []


# --- forbindelsen -----------------------------------------------------------------------------------------------------------------------
def test_alle_kald_i_prod_kontrollerer_certifikatet(aaben):
    """SUPABASE_SSLMODE er `require` i attrappen; hverken psql, R eller Python må nøjes med det."""
    assert bs.main(["prod", "--foer", "--bog", str(aaben.bogfil)]) == 1   # arbejdsmappen er ikke et checkout i attrappen
    b = aaben.start()
    b.forbind()
    b.skriv_trin("s7a", aaben.manifest, "p")
    assert {"maal.sql", "tilstand.sql", "funktioner.sql", "autoriser.R", "apply_reimport.R"} <= set(aaben.navne())
    for navn, _, env in aaben.kald:
        assert (env.get("PGSSLMODE"), env.get("PGSSLROOTCERT")) == ("verify-full", str(REPO / "tools/sikkerhedskopi/supabase-ca.crt")), navn
        assert env["R_ENVIRON_USER"] == "/dev/null" or navn == "maal.sql"
    assert bi.CA.is_file() and aaben.spurgt == ["PROD: skriv s7a (person_create 1)?"]


def test_hver_skrivning_har_15_minutter(aaben, monkeypatch):
    b = aaben.start()
    monkeypatch.setattr(b, "checkout", lambda: "")
    b.skriv_trin("s7a", aaben.manifest, "p")
    aaben.t = tilstand(**{"import": {"id": IMP, "status": "publiceret", "koersel": 1}})
    b.udsted("skjul", aaben.manifest, "p")
    r = [a for n, a, _ in aaben.kald if n == "apply_reimport.R"]
    assert r and all(a[a.index("--tidsgraense-min") + 1] == "15" for a in r)
    assert all("SET statement_timeout = '15min'" in a for n, a, _ in aaben.kald if a[0] == "psql")
    egne = [a for n, a, _ in aaben.kald if n == "autoriser.R"]
    assert egne and all(str(bi.HER / "autoriser.R") in a for a in egne)
    syvb = (REPO / "tools/7b-importstart/autoriser.R").read_text(encoding="utf-8")
    assert syvb.count("DBI::dbGetQuery(con, maal_sql") == 1   # dér sætter bogens autoriser.R grænsen ind


def test_daekningen_kaldes_kun_uden_nestloop():
    kaldere = [t for m in (bi.HER, ims.HER, bi.S) for f in m.glob("*.sql") if re.search(r"\bred_import_(daekning|skrevet)\(", t := re.sub(r"--.*", "", f.read_text(encoding="utf-8")))]
    assert len(kaldere) == 2 and all(0 <= t.find("SET LOCAL enable_nestloop = off") < t.find("red_import_") for t in kaldere)


# --- kode, filer og funktioner -----------------------------------------------------------------------------------------------------------
def test_forkert_kode_stopper(verden):
    stop("IMPSTART_KODE", verden.start("lokal:x", kode_sha256="x").tjek_foer_skrivning)


@pytest.mark.parametrize("fil", ["verificeret", "opsaetning.json", "positivliste", "kort/ark-01/svar.json", "model/person_post/lager/a.json", "en-ny-fil"])
def test_en_aendret_kilde_eller_et_aendret_svar_stopper(verden, fil):
    b = verden.start("lokal:x")
    b.tjek_foer_skrivning()
    (verden.kilder / fil).write_text('{"x": 1}')
    assert fil.removesuffix("/a.json") in stop("IMPSTART_KILDER", b.tjek_foer_skrivning)


def test_et_manglende_og_et_ekstra_modelsvar_stopper_uden_at_navnet_vises(verden):
    b, lager = verden.start("lokal:x"), verden.kilder / "model/person_post/lager"
    (lager / "b.json").write_text("{}")
    ekstra = stop("IMPSTART_KILDER", b.tjek_foer_skrivning)
    (lager / "b.json").unlink()
    b.tjek_foer_skrivning()
    (lager / "a.json").rename(lager / "c.json")
    stop("IMPSTART_KILDER", b.tjek_foer_skrivning)
    (lager / "c.json").unlink()
    stop("IMPSTART_KILDER", b.tjek_foer_skrivning)
    assert "b.json" not in ekstra


# --- hvad facit må sige -------------------------------------------------------------------------------------------------------------------
def test_facit_roeber_ingen_private_filer_og_ikke_hvem_der_kan_leve(verden, monkeypatch, tmp_path, capsys):
    """Programmets egen lav_facit på en opdigtet bog, hvor den, der kan leve, også står i de to lister med postnøgler."""
    h = tmp_path / "udtraek"
    lager = h / "lager"
    lager.mkdir(parents=True)
    navne = [bi.sha(x.encode()) for x in ("en opdigtet post", "en anden")]
    for n in navne:
        (lager / f"{n}.json").write_text(json.dumps({"svar": n}))
    o = {"bog": str(verden.bogfil), "verificeret": "bog.txt", "saml_orddeling": "s.json", "positivliste": "p.json", "medlem": AKT, "aftalt_tid": {"s7a": 400, LEVER: 1},
         "model": {"person_post": {"input": "i.json", "manifest": "m.json", "lager": "lager"}}}
    for n in ("bog.txt", "s.json", "p.json", "i.json", "m.json"):
        (h / n).write_text(f"opdigtet {n}")
    ims.skriv_json(h / "opsaetning.json", o)
    p = bs.Proeve("x", h / "opsaetning.json")
    p.rod.mkdir(parents=True)
    trin = [("01-source_evidence", 0), ("s3-0", 0), ("09-header_evidence", 0), ("s5", 0), ("s7a", 73), ("s6", 73), ("s8-familie", 73), ("udgiv", 73)]   # et antal, der er let at finde
    ims.skriv(p.rod / "maaling.json", json.dumps({n: {"grundlag": p.grundlag(), "foer": {"INSERT x": 100 + 73 * (i > 1)}, "levende": x, "operationer": {"x": 73 if n == "s3-0" else 1}, "sekunder": 1} for i, (n, x) in enumerate(trin)}))
    ims.skriv_json(p.rod / "sprunget.json", {"s3-0": {"sprunget_over": {"x": {"y": 73}}}})
    fund, ikke = [{"post": LEVER, "art": "n", "tekst_sha256": "9" * 64}], [[LEVER, "PX-1", "x", "8" * 64], ["PX-2", "PX-1", "x", "7" * 64]]
    ims.skriv_json(h / bi.NAVNETRAEF, fund)
    ims.skriv_json(p.rod / "ikke-par.json", ikke)
    for n in ("s5", "s6"):
        (p.rod / f"doedsliste-{n}.txt").write_text(f"{n}\tpx:PX-1\t{'6' * 64}\n")
    (h / bi.DOEDSLISTE).write_text("".join((p.rod / f"doedsliste-{n}.txt").read_text() for n in ("s5", "s6")))
    monkeypatch.setattr(p, "tilstand", lambda: tilstand(**{"import": {"id": IMP, "status": "publiceret", "koersel": 1}}, importens_levende=73))
    monkeypatch.setattr(p, "navnetraef", lambda _n: fund)
    monkeypatch.setattr(p, "synlighed", lambda _n: None)
    monkeypatch.setattr(p, "funktioner_sha", lambda: "f" * 64)
    monkeypatch.setattr(p, "uden_navn", lambda: [[LEVER, "uden_navn"], ["PX-3", "uden_navn"]])
    p.bog = {**p.bog, "poster_i_haanden": []}
    for n in ("opdeling", "s3", "par", "erklaeringer"):
        p.uaendret(n, p.rod / "findes-ikke", p.grunddata(n), False, n)
    # Opsætningen er rettet, efter at importen blev skrevet: trinnene køres ikke igen, så det skal ses her.
    for n, v in (("opdeling", {"form": "fortloebende"}), ("par", [["PX-2", "PX-1", 1.0, "opdigtet"]]), ("ikke_par", [["PX-2", "x"]]), ("erklaeringer", "s2.json")):
        ims.skriv_json(h / "s2.json", [1])
        p.o[n] = v
        assert ("par" if n == "ikke_par" else n) in stop("PROEVE_OPSAETNING_AENDRET", p.lav_facit, {"poster": 3})
        del p.o[n]
    (h / "s2.json").unlink()
    tekst = p.lav_facit({"poster": 3}).read_text(encoding="utf-8")
    f = json.loads(tekst)
    private = [x for x in h.rglob("*") if x.is_file()]
    forbudt = [LEVER, "PX-1", "PX-2", "PX-3", str(h), IMP, *navne, *(d * 64 for d in "6789"), *(bi.sha(x) for x in private)]
    assert len(private) > 10 and [x for x in forbudt if x in tekst] == []
    assert sorted(n for n in f["filer"] if "lager" in n) == ["model/person_post/lager"]
    assert f["ikke_par"]["antal"] == f["uden_navn"]["antal"] == 2 and f["aftalt_tid"] == {"s7a": 400}
    assert f["kan_leve"] == ims.laes(h / bi.KAN_LEVE)["sum"] and not re.search(r"\b(73|100|173)\b", tekst + capsys.readouterr().out)
    assert {n: x["levende"] for n, x in f["trin"].items() if n in ("s5", "s7a", "efter placering", "efter familier")} == {"s5": False, "s7a": True, "efter placering": False, "efter familier": True}
    # tallene og listerne er stadig bundet
    assert f["trin"]["s3-0"]["operationer"] == bi.talsummer((h / bi.SALT).read_text(), {"x": 73}) != bi.talsummer("andet", {"x": 73}) and list(f["sprunget"]) == ["s3-0"]
    aendret = [[LEVER, "PX-1", "x", "5" * 64], ikke[1]]
    salt = (h / bi.SALT).read_text()
    assert bi.listesum(salt, ikke) == f["ikke_par"] != bi.listesum(salt, aendret)


@pytest.mark.parametrize("sted, ok", [("work_opdigtet", True), ("aaben", False), ("work_opdigtet/sporet", False), (None, True)])
def test_saltet_skrives_kun_hvor_git_ikke_kan_tage_det_med(verden, monkeypatch, tmp_path, sted, ok):
    """Med rigtig git: en ignoreret mappe, en mappe, der ikke er det, en fil, der er sporet alligevel, og en mappe uden for ethvert repo."""
    monkeypatch.undo()
    rod = tmp_path / "repo"
    h = rod / sted if sted else tmp_path / "uden-for"
    h.mkdir(parents=True)
    git = lambda *a: ims.subprocess.run(["git", "-C", rod, *a], check=True, capture_output=True)  # noqa: E731
    if sted:
        git("init", "-q")
        (rod / ".gitignore").write_text("work_*/\n")
        if sted.endswith("sporet"):
            (h / bi.SALT).write_text("x")
            git("add", "-f", h / bi.SALT)
    ims.skriv_json(h / "opsaetning.json", {"bog": str(verden.bogfil)})
    monkeypatch.setattr(bi.flok_profiler, "tjek_bog", lambda b: b)
    for n in ("NOEGLE", "GRUPPER", "RUNBOOK"):
        monkeypatch.setattr(ims, n, getattr(ims, n))
    p = bs.Proeve("x", h / "opsaetning.json")
    p.log.mkdir(parents=True)
    p.env = {"PATH": bi.os.environ["PATH"]}
    if ok:
        p.tjek_ignoreret()
        monkeypatch.setattr(p, "tilstand", lambda: stop_her())
        with pytest.raises(ZeroDivisionError):   # først efter kontrollen spørges basen
            p.lav_facit({})
    else:
        assert "salt.txt" in stop("BOG_MAPPE_IKKE_PRIVAT", p.lav_facit, {})
        assert not (h / bi.KAN_LEVE).exists() and (sted.endswith("sporet") or not (h / bi.SALT).exists())


def stop_her():
    raise ZeroDivisionError


@pytest.mark.parametrize("ny", [bi.kan_leve_fil("salt", []), bi.kan_leve_fil("salt", ["PX-X"]), bi.kan_leve_fil("andet salt", [LEVER]), bi.kan_leve_fil("salt", [LEVER]) | {"poster": ["PX-Y"]}])
def test_en_aendret_liste_over_dem_der_kan_leve_stopper(verden, ny):
    ims.skriv_json(verden.kilder / bi.KAN_LEVE, ny)
    stop("IMPSTART_KILDER", verden.start("lokal:x").tjek_foer_skrivning)


def test_en_aendret_databasefunktion_stopper_foer_hvert_trin(verden):
    b = verden.start("lokal:x")
    verden.svar["funktioner.sql"] = json.dumps({**FUNKTIONER, "private.f()": "b"})
    for f, *a in ((b.udsted, "s7a", verden.manifest, "p"), (b.udsted, "udgiv", verden.manifest, "p"), (b.kaede, "l1a", verden.manifest), (b.foer,), (b.opret,)):
        stop("BOG_FUNKTIONER", f, *a)
    assert not {"autoriser.R", "run_import_chain.py", "opret-kilde.sql"} & set(verden.navne())


def test_foer_stopper_naar_basen_ikke_kan_ses_som_gaest_og_medlem(verden):
    """Ellers blev det først opdaget efter udgivelsen, hvor synligheden prøves."""
    b = verden.start("lokal:x")
    verden.t = tilstand(**{"import": None})
    b.foer()
    verden.t = tilstand(**{"import": None}, roller_mangler=["anon"])
    assert "anon" in stop("BOG_ROLLER", b.foer)
    sql = (bi.HER / "tilstand.sql").read_text(encoding="utf-8")
    assert "pg_has_role(x.oid, 'SET')" in sql and re.findall(r"ARRAY\['anon', 'authenticated'\]", sql)
    assert re.search(r"ARRAY\['anon','authenticated'\] LOOP", (bi.HER / "udelukkede-synlighed.sql").read_text(encoding="utf-8"))


def test_facit_til_en_anden_bog_stopper(verden):
    stop("BOG_FACIT", verden.start("lokal:x", noegle="daa:1901:en-anden").tjek_filer)


@pytest.mark.parametrize("status, aaben_vagt, ok", [("", False, True), (" M README.md\n", False, False), (" M tools/ny-udgave/bogstart.py\n", True, True), (" M tools/ny-udgave/bogstart.py\n", False, False)])
def test_arbejdsmappen_skal_vaere_ren_bortset_fra_vagterne(verden, status, aaben_vagt, ok, monkeypatch):
    nu = (bi.HER / "bogstart.py").read_text(encoding="utf-8")
    # HEAD er filen med en lukket vagt; med en åben vagt i arbejdsmappen må netop den linje være forskellen
    b = verden.start("prod")
    verden.svar.update({"--untracked-files=no": status})
    monkeypatch.setattr(b, "koer", lambda navn, argv: ims.subprocess.CompletedProcess(argv, 0, status if navn == "git-status" else nu if aaben_vagt else nu + "#", ""))
    monkeypatch.setattr(bs, "HER", _mappe(verden, nu.replace(f"{bi.PROD_VAGT} = False", f"{bi.PROD_VAGT} = True") if aaben_vagt else nu))
    monkeypatch.setattr(bs, "REPO", verden.bogfil.parent)
    monkeypatch.setattr(bs, "S", verden.bogfil.parent / "scripts")
    assert (b.checkout() == "") is ok


def _mappe(v, tekst):
    m = v.bogfil.parent / "tools/ny-udgave"
    m.mkdir(parents=True)
    (m / "bogstart.py").write_text(tekst, encoding="utf-8")
    return m


def test_kodesummen_rummer_begge_mapper_og_taaler_kun_vagterne(verden, monkeypatch):
    bogfil = next(f for f in (bi.S.parent / "references/udgaver").glob("*.json") if not f.name.endswith("-facit.json"))
    filer = {f.relative_to(REPO).as_posix() for f in bi.kodefiler(bogfil)}
    assert {bogfil.relative_to(REPO).as_posix(), *(f"tools/ny-udgave/{n}" for n in ("bogstart.py", "bogimport.py", "proeveimport.py", "tilstand.sql", "autoriser.R", "udelukkede-navne.sql")),
            "tools/7b-importstart/importstart.py", "tools/7b-importstart/autoriser.R", "tools/7b-importstart/fortryd_preview.sql", "tools/afgoerelsespakke/afgoerelsespakke.py",
            ".claude/skills/daa-extract/scripts/run_import_chain.py", ".claude/skills/daa-extract/scripts/apply_reimport.R"} <= filer
    assert not any(f.endswith(("-facit.json", "model-leverandoerer.json")) for f in filer)
    foer, laes, ramt = verden.kode_sha(bogfil), Path.read_bytes, {}
    monkeypatch.setattr(Path, "read_bytes", lambda f: ramt.get(f.name, lambda x: x)(laes(f)))
    ramt["bogstart.py"] = lambda x: x.replace(f"\n{bi.PROD_VAGT} = False".encode(), f"\n{bi.PROD_VAGT} = True".encode())
    ramt["run_import_chain.py"] = lambda x: re.sub(rb"(?m)^(\w+_UNDERSTOETTET) = False$", rb"\1 = True", x)
    assert verden.kode_sha(bogfil) == foer
    for navn in ("bogstart.py", "tilstand.sql", bogfil.name, "foer.sql"):
        ramt.clear()
        ramt[navn] = lambda x: x + b"\n"
        assert verden.kode_sha(bogfil) != foer, navn


# --- sikkerhedskopien --------------------------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("kode, svar", [(1, KOPI_OK), (0, ""), (0, "OK kopi_frisk: /x\n"), (0, KOPI_OK.replace("a" * 64, "a"))])
def test_en_gammel_sikkerhedskopi_stopper_foer_opret_og_udgiv(aaben, monkeypatch, kode, svar):
    b = aaben.start()
    monkeypatch.setattr(b, "checkout", lambda: "")
    assert b.backup({}) == ""
    aaben.svar["sikkerhedskopi.zsh"], aaben.kode["sikkerhedskopi.zsh"] = svar, kode
    assert b.backup({}) != ""
    b.env["R_ENVIRON_USER"] = "/dev/null"
    stop("IMPSTART_FOER", b.opret)
    ims.skriv_json(b.rod / "faerdige-trin.json", list(bi.GRUPPER))
    aaben.t = tilstand(**{"import": {"id": IMP, "status": "skrevet", "koersel": 1}})
    monkeypatch.setattr(b, "kontrol", lambda: None)
    stop("IMPSTART_FOER", b.overgang, "udgiv")
    assert not {"opret-kilde.sql", "apply_reimport.R", "autoriser.R"} & {n for n, a, _ in aaben.kald if "--proev-forbindelse" not in a} and aaben.spurgt == []


# --- antal, tid og dem, der kan leve ------------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("over, kode", [
    ({"skriv": {"INSERT person": 4}}, "IMPSTART_ANTAL_AFVIGER"), ({"skriv": {}}, "IMPSTART_ANTAL_AFVIGER"), ({"skriv": {"INSERT person": 3, "INSERT fact": 1}}, "IMPSTART_ANTAL_AFVIGER"),
    ({"levende_poster": [LEVER, "PX-X"]}, "BOG_LEVENDE_AFVIGER"), ({"levende_poster": []}, "BOG_LEVENDE_AFVIGER"), ({"levende_poster": ["PX-X"]}, "BOG_LEVENDE_AFVIGER"),
    ({"levende_poster": [LEVER, None]}, "BOG_LEVENDE_AFVIGER"), ({"levende_ikke_lukket": 1}, "BOG_LEVENDE_AFVIGER"), ({"aabne_batches": 1}, "IMPSTART_AABEN_SKRIVNING"),
    *(({f: 1}, "IMPSTART_IMPORTEN_BRYDER_REGEL") for f in ("importens_synlige", "importens_udgivne_biografier", "importens_aktive_slaegter", "importens_fremmede_medlemskaber"))])
def test_en_afvigelse_stopper_foer_trinnet(verden, capsys, over, kode):
    b = verden.start("lokal:x")
    b.tjek_antal("s7a")
    verden.t = tilstand(**over)
    besked = stop(kode, b.skriv_trin, "s7a", verden.manifest, "p")
    assert "autoriser.R" not in verden.navne() and LEVER not in besked + capsys.readouterr().err


def test_foer_personerne_er_skrevet_maa_ingen_vaere_levende(verden):
    b = verden.start("lokal:x")
    verden.t = tilstand(skriv={})
    stop("BOG_LEVENDE_AFVIGER", b.tjek_antal, "efter opret")
    verden.t = tilstand(skriv={}, levende_poster=[])
    b.tjek_antal("efter opret")


def test_andre_operationer_end_i_proeven_stopper(verden):
    verden.manifest.write_text(json.dumps({"operations": [{"dependency_class": "person_create"}] * 2}))
    stop("IMPSTART_ANTAL_AFVIGER", verden.start("lokal:x").skriv_trin, "s7a", verden.manifest, "p")
    assert "autoriser.R" not in verden.navne()


@pytest.mark.parametrize("aftalt, ok", [({}, False), ({"s5": 900}, False), ({"s7a": 899}, False), ({"s7a": 900}, True)])
def test_et_langt_trin_kraever_en_aftalt_tid(verden, aftalt, ok):
    f = ims.laes(bi.facit_sti(verden.bogfil))["trin"]
    b = verden.start("lokal:x", trin={**f, "s7a": {**f["s7a"], "sekunder": 900}}, aftalt_tid=aftalt)
    b.tjek_antal("s7a") if ok else stop("BOG_LANGT_TRIN", b.tjek_antal, "s7a")


@pytest.mark.parametrize("mangler", ["s5", "s6"])
def test_et_facit_uden_en_af_doedslistens_summer_stopper(verden, mangler):
    summer = ims.laes(bi.facit_sti(verden.bogfil))["doedsliste"]
    for d in ({k: v for k, v in summer.items() if k != mangler}, {}):
        b = verden.start("lokal:x", doedsliste=d)
        assert "dødslistens" in stop("BOG_FACIT", b.tjek_filer) and "dødslistens" in stop("BOG_FACIT", b.skriv_trin, mangler, verden.manifest, "p")
    assert not {"autoriser.R", "apply_reimport.R"} & set(verden.navne())


@pytest.mark.parametrize("trin", ["s5", "s6"])
def test_en_aendret_doedsliste_stopper_lige_foer_trinnet(verden, trin):
    b = verden.start("lokal:x")
    assert b.skriv_trin(trin, verden.manifest, "p")
    assert verden.navne().index("doedsliste.sql") < verden.navne().index("autoriser.R")
    verden.kald.clear()
    for svar in ([], [{"persona_key": "px:A", "sha256": "e" * 64}], [{"persona_key": n, "sha256": "d" * 64} for n in ("px:A", "px:B")]):
        verden.svar["doedsliste.sql"] = json.dumps(svar)
        stop("BOG_DOEDSLISTE", b.skriv_trin, trin, verden.manifest, "p")
    assert not {"autoriser.R", "apply_reimport.R"} & set(verden.navne())


def test_en_sprunget_post_stopper(verden):
    b = verden.start("lokal:x")
    ims.skriv_json(b.rod / "sprunget.json", {"s7a": {"sprunget_over": {"x": {"y": 1}}}})
    stop("BOG_POST_SPRUNGET", b.skriv_trin, "s7a", verden.manifest, "p")
    assert "autoriser.R" not in verden.navne()


def test_andre_afvigelser_i_krydstjekket_stopper(verden):
    b = verden.start("lokal:x")
    b.ikke_par([["B", "A", "x", "b" * 64]])
    for svar in ([], [["B", "A", "x", "c" * 64]], [["B", "C", "x", "b" * 64]]):
        stop("BOG_IKKE_PAR", b.ikke_par, svar)


def test_en_afvigelse_fra_et_tekststykke_er_ens_i_proeven_og_i_prod():
    """occurrence_id er tilfældigt i hver base; forælder, forskel, tegn og henvisning er bundet."""
    stykke = {"occurrence_id": "1" * 8, "char_from": 3, "char_to": 9, "ref": {"nr": 2}}
    a = {"record_key": "B", "foraelder": "A", "forskel": "x", "par_kilde": "klausul", "klausul": [stykke], "input_sha256": "a" * 64}
    ens = bi.afvigelse_paa_tvaers({**a, "klausul": [{**stykke, "occurrence_id": "2" * 8}], "input_sha256": "b" * 64})
    assert bi.afvigelse_paa_tvaers(a) == ens and ens[:3] == ["B", "A", "x"]
    for andet in ({"klausul": [{**stykke, "char_to": 10}]}, {"klausul": [{**stykke, "ref": {"nr": 3}}]}, {"foraelder": "C"}, {"forskel": "y"}, {"par_kilde": "navn"}):
        assert bi.afvigelse_paa_tvaers({**a, **andet}) != ens
    navnepar = {**a, "klausul": None}
    assert bi.afvigelse_paa_tvaers(navnepar)[3] == "a" * 64


# --- kortsvar og udgivelsen -----------------------------------------------------------------------------------------------------------------
def test_et_svar_der_peger_paa_en_fortrydelig_import_stopper(verden, monkeypatch):
    b = verden.start("lokal:x")
    ny = b.rod / "svarpakke.ny.json"
    ims.skriv_json(b.pakke, {"afgoerelser": []})
    ims.skriv_json(ny, {"afgoerelser": [{"valg": "kort_samme:12"}, {"valg": "samme_person:7"}, {"valg": "person:12"}, {"valg": "post:PX-1.2"}, {"valg": "ny_person"}, {"valg": {"x": 1}}]})
    monkeypatch.setattr(b, "erklaeringer", lambda: None)
    monkeypatch.setattr(b, "uden_navn", lambda: [])
    monkeypatch.setattr(b, "godkendelse_input", lambda: None)
    monkeypatch.setattr(bs.kort_ark, "ark_sha256", lambda _a: "x")
    monkeypatch.setattr(ims.ric, "tjek_svarpakke", lambda p, lokal: None if lokal is False else pytest.fail("svarene skal prøves som i prod"))
    svar = json.dumps({"spoergsmaal": {}, "besvarede": 6, "ubesvarede": 0, "stilles_igen": {}})
    monkeypatch.setattr(b, "py", lambda *a, **k: ims.subprocess.CompletedProcess([], 0, svar, ""))
    verden.svar["fremmede-svar.sql"] = "1\n"
    stop("BOG_SVAR_FORTRYDELIG", b.indlaes_svar)
    assert ims.laes(b.pakke) == {"afgoerelser": []} and any('ider=["12", "7"]' in x for x in verden.kald[-1][1])
    verden.svar["fremmede-svar.sql"] = "0\n"
    assert b.indlaes_svar() is True


@pytest.mark.parametrize("fra_kort_ark, kode", [("ARK_SVAR_MANGLER: 1 kort er ikke besvaret, heraf 1 fordi kortet er ændret siden svaret", "BOG_KORT_AENDRET"), ("ARK_SVAR_MODSIGES: 1", "IMPSTART_DELTRIN")])
def test_et_kort_der_er_aendret_siden_proeven_siger_hvilket_ark_der_skal_besvares(verden, monkeypatch, fra_kort_ark, kode):
    b = verden.start("lokal:x")
    ims.skriv_json(b.pakke, {"afgoerelser": []})
    for n in ("erklaeringer", "godkendelse_input"):
        monkeypatch.setattr(b, n, lambda: None)
    monkeypatch.setattr(b, "uden_navn", lambda: [])
    monkeypatch.setattr(bs.kort_ark, "ark_sha256", lambda _a: "x")
    (b.rod / "ark-01").mkdir()   # et tidligere forsøg

    def run(argv, **k):
        if "indlaes" in argv:
            return ims.subprocess.CompletedProcess(argv, 2, "", json.dumps({"status": "afvist", "fejl": fra_kort_ark}))
        return ims.subprocess.CompletedProcess(argv, 0, json.dumps({"spoergsmaal": {}}), "")
    monkeypatch.setattr(ims.subprocess, "run", run)
    besked = stop(kode, b.indlaes_svar)
    assert ims.laes(b.pakke) == {"afgoerelser": []}
    if kode == "BOG_KORT_AENDRET":
        assert str(b.rod / "ark-02") in besked and "gentag prøveimporten" in besked and "ARK_SVAR_MANGLER" not in besked


def test_vielser_uden_navn_skal_vaere_proevens(verden, monkeypatch):
    b = verden.start("lokal:x")
    monkeypatch.setattr(b, "erklaeringer", lambda: None)
    monkeypatch.setattr(b, "uden_navn", lambda: [["PX-1", "uden_navn"]])
    stop("BOG_UDEN_NAVN", b.indlaes_svar)


@pytest.fixture
def kontrol(verden, monkeypatch):
    verden.t = tilstand(**{"import": {"id": IMP, "status": "skrevet", "koersel": 1}})
    tal = {"poster": 1, "vielser": 0}
    b = verden.start("lokal:x", kontrol={**tal, "boern": 1}, navnetraef=bi.traefsummer("salt", [{"post": "PX-1", "art": "n", "tekst_sha256": "a"}]))
    verden.fund = [{"post": "PX-1", "art": "n", "tekst_sha256": "a"}]
    monkeypatch.setattr(b, "optaelling", lambda: dict(tal))
    monkeypatch.setattr(b, "tjek_optaelling", lambda _t: None)
    monkeypatch.setattr(b, "forbindelser", lambda: {"boern": 1})
    verden.svar["udelukkede-navne.sql"] = json.dumps({"fund": verden.fund})
    b.kontrol()
    return verden, b, tal


@pytest.mark.parametrize("nyt", [[], [{"post": "PX-2", "art": "n", "tekst_sha256": "a"}], [{"post": "PX-1", "art": "n", "tekst_sha256": "b"}],
                                 [{"post": "PX-1", "art": "n", "tekst_sha256": "a"}, {"post": "PX-2", "art": "f", "tekst_sha256": "c"}]])
def test_et_andet_navnetraef_stopper_udgivelsen(kontrol, nyt):
    v, b, _ = kontrol
    v.svar["udelukkede-navne.sql"] = json.dumps({"fund": nyt})
    stop("BOG_NAVNETRAEF", b.overgang, "udgiv")
    assert "autoriser.R" not in v.navne()


def test_en_roed_kontrol_stopper_udgivelsen(kontrol):
    v, b, tal = kontrol
    tal["vielser"] = 1
    assert "vielser" in stop("BOG_KONTROL", b.overgang, "udgiv")
    tal["vielser"] = 0
    v.t = tilstand(**{"import": {"id": IMP, "status": "publiceret", "koersel": 1}})
    stop("IMPSTART_STATUS", b.kontrol)
    assert "autoriser.R" not in v.navne()


def test_udgivelsen_venter_ikke_de_levendes_biografier_og_siger_skjul_ved_et_hul(kontrol, monkeypatch):
    v, b, _ = kontrol
    ims.skriv_json(b.rod / "faerdige-trin.json", list(bi.GRUPPER))
    skriv = {"INSERT person": 3, "INSERT narrative": 3}
    b.f["trin"]["efter familier"]["foer"] = bi.talsummer("salt", skriv)
    v.t = tilstand(skriv=skriv, **{"import": {"id": IMP, "status": "skrevet", "koersel": 1}})
    r = b.r

    def udgivet(navn, *a, **k):
        if navn == "udgiv-skriv":
            v.t = tilstand(skriv=skriv, importens_synlige=3, importens_udgivne_biografier=2, **{"import": {"id": IMP, "status": "publiceret", "koersel": 1}})
        return r(navn, *a, **k)

    monkeypatch.setattr(b, "r", udgivet)
    b.overgang("udgiv")
    v.kode["udelukkede-synlighed.sql"] = 3
    assert "Kør skjul" in stop("BOG_SYNLIGHED", b.overgang, "udgiv")
    v.t["levende_poster"] = []
    stop("BOG_LEVENDE_AFVIGER", b.overgang, "udgiv")


def _imp(status, **over):
    return tilstand(**{"import": {"id": IMP, "status": status, "koersel": 1}, "skriv": {"INSERT person": 3, "INSERT narrative": 3}, **over})


TILBAGE = {"skjul": (_imp("publiceret", importens_synlige=3, importens_udgivne_biografier=2), _imp("skjult igen")),
           "fortryd": (_imp("delvist skrevet"), _imp("fortrudt", skriv={}, levende_poster=[], importens_levende=0))}


@pytest.fixture
def tilbage(verden, monkeypatch):
    """Alt, vejen tilbage ikke må behøve, er væk: facit, kilder/ og hver åbning.  `skrevet` er basen efter en rigtig skrivning."""
    bi.facit_sti(verden.bogfil).unlink()
    for f in sorted(verden.kilder.rglob("*"), reverse=True):
        f.unlink() if f.is_file() else f.rmdir()
    verden.kilder.rmdir()
    assert not bs.PROD_SKRIVNING_TILLADT and not any(getattr(ims.ric, x) for x in ims.VAGTER)
    verden.spurgt, verden.skrevet = [], None
    monkeypatch.setattr(ims, "tjek_terminal", lambda: None)
    monkeypatch.setattr(ims, "spoerg_ja", verden.spurgt.append)
    verden.svar.update({"analyse.sql": "null", "fortryd_preview.sql": json.dumps({"preview_sha256": "e" * 64, "afvigelser": 0, "grunde": None, "payload": {}})})
    run = verden.run

    def skriver(argv, **k):
        r = run(argv, **k)
        if verden.navne()[-1] == "apply_reimport.R" and "--apply" in argv:
            verden.t = verden.skrevet
        return r
    monkeypatch.setattr(ims.subprocess, "run", skriver)
    return verden


@pytest.mark.parametrize("navn", TILBAGE)
def test_vejen_tilbage_i_prod_gaar_hele_vejen_uden_facit_kilder_og_aabninger(tilbage, capsys, navn):
    tilbage.t, tilbage.skrevet = TILBAGE[navn]
    assert tilbage.koer(navn, "--jeg-mener-det") == 0, capsys.readouterr().err
    ud = capsys.readouterr()
    assert f"OK {navn}: import" in ud.out and "§" not in ud.out + ud.err and len(tilbage.spurgt) == 1 and tilbage.spurgt[0].startswith("PROD: ")
    proeve = [("apply_reimport.R", "--dry-run")] if navn == "skjul" else []   # fortryd prøves af sit preview
    skridt = [(n, next((x for x in ("--dry-run", "--apply") if x in a), "")) for n, a, _ in tilbage.kald if n in ("autoriser.R", "apply_reimport.R")]
    assert skridt == [*proeve, ("autoriser.R", ""), ("apply_reimport.R", "--apply")]
    skriv = next(a for n, a, _ in tilbage.kald if "--apply" in a)
    assert json.loads(skriv[skriv.index("--authorization") + 1]) == {"id": IMP} and json.loads(skriv[skriv.index("--forventet-maal") + 1]) == MAAL
    assert "sikkerhedskopi.zsh" not in tilbage.navne() and all(e.get("PGSSLMODE") == "verify-full" for *_, e in tilbage.kald)
    # anden gang skrives der ikke igen
    tilbage.kald.clear()
    assert tilbage.koer(navn, "--jeg-mener-det") == 0 and "er allerede sket" in capsys.readouterr().out and "apply_reimport.R" not in tilbage.navne()


@pytest.mark.parametrize("navn", TILBAGE)
def test_vejen_tilbage_i_prod_beholder_sine_andre_vaern(tilbage, monkeypatch, capsys, navn):
    def nej(_spoergsmaal):
        raise bs.Stop("IMPSTART_NEJ", "nej")
    tilbage.t, tilbage.skrevet = TILBAGE[navn]
    assert tilbage.koer(navn) == 2 and tilbage.kald == []
    tilbage.t = {**tilbage.t, "import": None}
    assert tilbage.koer(navn, "--jeg-mener-det") == 1 and "importen har status None" in capsys.readouterr().err and tilbage.spurgt == []
    tilbage.t = TILBAGE[navn][0]
    monkeypatch.setattr(ims, "spoerg_ja", nej)
    assert tilbage.koer(navn, "--jeg-mener-det") == 1 and "IMPSTART_NEJ" in capsys.readouterr().err
    assert not any("--apply" in a for _, a, _ in tilbage.kald) and "autoriser.R" not in tilbage.navne()


# --- ét samlet ja ------------------------------------------------------------------------------------------------------------------------
@pytest.fixture
def samlet(aaben, monkeypatch):
    """importer i prod, hvor hvert trin er erstattet af én rigtig skrivning, så spørgsmål og kontroller er de ægte."""
    aaben.udfoert = []

    def udfoer(self, g):
        self.forbind()
        if g == "opret":
            self.spoerg("PROD: opret?")
        if g == "personer":
            assert self.skriv_trin("s7a", aaben.manifest, "p")
        aaben.udfoert.append(g)
        ims.skriv_json(self.rod / "faerdige-trin.json", [*self.faerdige(), g])
    monkeypatch.setattr(bs.Bogstart, "udfoer", udfoer)
    monkeypatch.setattr(bs.Bogstart, "checkout", lambda self: "")
    return aaben


def test_et_samlet_ja_daekker_alle_trin_men_ikke_udgivelsen(samlet, capsys):
    assert samlet.koer("importer", "--jeg-mener-det") == 0, capsys.readouterr().err
    assert samlet.udfoert == list(bi.GRUPPER) and len(samlet.spurgt) == 1 and "udgiv" not in samlet.udfoert
    for x in (*bi.GRUPPER, BOG["noegle"], "IKKE rulles tilbage", "enhver afvigelse i importens egne tal", "Ctrl-C", "Udgivelsen spørger for sig"):
        assert x in samlet.spurgt[0], x
    assert samlet.navne().count("apply_reimport.R") == 1 and "dækket af det samlede ja" in capsys.readouterr().out
    # er alt færdigt, spørges der ikke, og intet køres
    assert samlet.koer("importer", "--jeg-mener-det") == 0 and len(samlet.spurgt) == 1 and samlet.udfoert == list(bi.GRUPPER)
    # et enkelt trin og udgivelsen har ikke arvet svaret
    b = samlet.start()
    b.forbind()
    b.skriv_trin("s7a", samlet.manifest, "p")
    assert samlet.spurgt[1:] == ["PROD: skriv s7a (person_create 1)?"]


@pytest.mark.parametrize("samlet_ja", [False, True])
def test_kandidater_og_opret_spoerger_kun_uden_det_samlede_ja(aaben, monkeypatch, samlet_ja):
    """De ægte trin: et spørgsmål, der ikke kender det samlede ja, ville lade en uovervåget import stå og vente."""
    b = aaben.start()
    b.forbind()
    b.samlet_ja = samlet_ja
    for n in ("tom_pakke", "godkendelse_input", "foer", "tjek_foer_skrivning", "registrer"):
        monkeypatch.setattr(b, n, lambda: None)
    monkeypatch.setattr(b, "rygrad", lambda _g: None)
    monkeypatch.setattr(b, "importid", lambda: IMP)
    monkeypatch.setattr(bs, "laes", lambda _f: {"afgoerelser": [1]})
    b.kandidater()
    aaben.t = tilstand(**{"import": {"id": IMP, "status": "forberedt", "koersel": 1}})
    b.opret()
    assert len(aaben.spurgt) == (0 if samlet_ja else 2)


def test_efter_et_stop_er_svaret_glemt_paa_samme_instans(samlet):
    b = samlet.start()
    samlet.t = tilstand(skriv={"INSERT person": 4})
    stop("IMPSTART_ANTAL_AFVIGER", b.importer)
    assert b.samlet_ja is False and b.ja is None


def test_uden_et_ja_koeres_intet_trin(samlet, monkeypatch, capsys):
    def nej(_spoergsmaal):
        raise bs.Stop("IMPSTART_NEJ", "nej")
    monkeypatch.setattr(ims, "spoerg_ja", nej)
    assert samlet.koer("importer", "--jeg-mener-det") == 1 and "IMPSTART_NEJ" in capsys.readouterr().err and samlet.udfoert == []


def test_et_stop_afslutter_det_samlede_ja_og_resten_kraever_et_nyt(samlet, capsys):
    samlet.t = tilstand(skriv={"INSERT person": 4})
    assert samlet.koer("importer", "--jeg-mener-det") == 1 and "IMPSTART_ANTAL_AFVIGER" in capsys.readouterr().err
    assert samlet.udfoert == ["opret", "kilder", "laesning", "placering", "kandidater"] and "autoriser.R" not in samlet.navne()
    samlet.t = tilstand()
    assert samlet.koer("importer", "--jeg-mener-det") == 0 and samlet.udfoert == list(bi.GRUPPER) and len(samlet.spurgt) == 2
    assert "kør personer, aegtefaeller, familier for" in samlet.spurgt[1] and "rulles tilbage" not in samlet.spurgt[1]


@pytest.mark.parametrize("aendring, kode", [
    (lambda v, b: v.t.update(levende_poster=[LEVER, "PX-X"]), "BOG_LEVENDE_AFVIGER"), (lambda v, b: v.t.update(aabne_batches=1), "IMPSTART_AABEN_SKRIVNING"),
    (lambda v, b: v.t.update(importens_synlige=1), "IMPSTART_IMPORTEN_BRYDER_REGEL"), (lambda v, b: v.svar.update({"funktioner.sql": '{"private.f()": "b"}'}), "BOG_FUNKTIONER"),
    (lambda v, b: v.svar.update({"doedsliste.sql": "[]"}), "BOG_DOEDSLISTE"), (lambda v, b: v.manifest.write_text('{"operations": []}'), "IMPSTART_ANTAL_AFVIGER"),
    (lambda v, b: ims.skriv_json(b.rod / "sprunget.json", {"s5": {"sprunget_over": {"x": {"y": 1}}}}), "BOG_POST_SPRUNGET"),
    (lambda v, b: (v.kilder / "verificeret").write_text("Ændret."), "IMPSTART_KILDER"), (lambda v, b: b.f.update(kode_sha256="x"), "IMPSTART_KODE"),
    (lambda v, b: setattr(b, "checkout", lambda: "en fil er ændret"), "IMPSTART_FOER"),
    (lambda v, b: b.f["trin"]["s5"].update(sekunder=900), "BOG_LANGT_TRIN"),
    (lambda v, b: setattr(b, "tjek_antal", lambda _t: {**v.t, "import": {"id": IMP, "status": "skrevet", "koersel": 1}}), "IMPSTART_STATUS")])
def test_hver_kontrol_stopper_ogsaa_under_et_samlet_ja(samlet, aendring, kode):
    b = samlet.start()
    b.forbind()
    b.samlet_ja = True
    assert b.skriv_trin("s5", samlet.manifest, "p") and samlet.spurgt == []
    samlet.kald.clear()
    aendring(samlet, b)
    stop(kode, b.skriv_trin, "s5", samlet.manifest, "p")
    assert not {"autoriser.R", "apply_reimport.R"} & set(samlet.navne())


def test_vejledningen_findes_hvor_meddelelserne_siger():
    assert "**Når skjul bliver afvist.**" in (REPO / bi.RUNBOOK).read_text(encoding="utf-8")


@pytest.mark.parametrize("klasse", ["bogstart", "proeve"])
def test_identitetstrinnet_faar_aegtefaellens_navn_naar_det_kommer_igen(verden, monkeypatch, tmp_path, klasse):
    """Efter tillægget tager kædens første identitetstrin ægtefællerne.  Under samme navn ville deres tal i facit erstatte hovedposternes, og trinnet hørte til en forkert gruppe.
    Filen relationspersona.json er intet tegn: den dannes, før gruppen `personer` er noteret som færdig."""
    if klasse == "bogstart":
        b = verden.start("lokal:x")
        faerdig = lambda *g: ims.skriv_json(b.rod / "faerdige-trin.json", list(g))  # noqa: E731
        foerst, bagefter = ("opret", "kandidater"), ("opret", "kandidater", "personer")
    else:
        ims.skriv_json(tmp_path / "opsaetning.json", {"bog": str(verden.bogfil)})
        b = bs.Proeve("x", tmp_path / "opsaetning.json")
        faerdig = lambda *g: ims.skriv_json(b.rod / "maaling.json", dict.fromkeys(g, {}))  # noqa: E731
        foerst, bagefter = ("godkendelse", "accept", "s5", "identitetsregel"), ("godkendelse", "accept", "s5", "identitetsregel", "relationspersona")
    for n, x in {"k9": "gammel", "k10": "ny", "k10-proeve": "ny"}.items():
        (b.k2 / "rygrad" / n).mkdir(parents=True)
        (b.k2 / "rygrad" / n / "05-identitetsregel.json").write_text(x)
    (b.rod / "relationspersona.json").write_text("{}")
    monkeypatch.setattr(ims.Importstart, "kaede", lambda *_a: {"status": "venter_paa_autorisation", "stoppet_ved": "identitetsregel", "trin": [{"navn": "identitetsregel"}]})
    monkeypatch.setattr(b, "tjek_foer_skrivning", lambda: None, raising=False)
    monkeypatch.setattr(b, "par_arg", lambda: [])
    faerdig(*foerst)
    foer = b.kaede("l1a", b.k2)["stoppet_ved"]
    faerdig(*bagefter)
    res = b.kaede("l1a", b.k2)
    assert (foer, res["stoppet_ved"], res["trin"][-1]["navn"]) == ("identitetsregel", *["identitetsregel-aegtefaelle"] * 2)
    assert (bi.gruppe(foer), bi.gruppe(res["stoppet_ved"])) == ("personer", "aegtefaeller")
    assert b.nyeste_koersel().name == "k10" and {(b.k2 / "rygrad" / n / "05-identitetsregel-aegtefaelle.json").read_text() for n in ("k10", "k10-proeve")} == {"ny"}


def test_en_begyndt_import_kan_faa_nye_svar_men_ikke_andre_kilder(verden, monkeypatch, tmp_path, capsys):
    """En rettelse i koden kræver en ny prøve, og dens ark bærer den nye kopis navn.  Alt det, de skrevne trin har læst, skal være det samme."""
    ny, opsaetning = tmp_path / "ny", tmp_path / "opsaetning.json"
    shutil.copytree(verden.kilder, ny)
    (ny / "kort/ark-01/ark.json").write_text('{"kilde": "en ny kopi"}')
    opsaetning.write_text("{}")
    stier = lambda: {f.relative_to(ny).as_posix(): f for f in ny.rglob("*") if f.is_file() and f.name not in (bi.SALT, bi.KAN_LEVE)}  # noqa: E731
    monkeypatch.setattr(bs, "Proeve", lambda *_a: types.SimpleNamespace(bog=ims.laes(verden.bogfil), hjem=ny, kildestier=stier))
    klargoer = lambda: verden.koer("klargoer", "--opsaetning", str(opsaetning), "--kopi", "x")  # noqa: E731
    facit = lambda: verden.facit(filer=bi.fil_summer("salt", stier()))  # noqa: E731
    rod, ark = verden.kilder.parent, verden.kilder / "kort/ark-01/ark.json"
    ims.skriv_json(rod / "faerdige-trin.json", ["opret"])
    facit()
    assert klargoer() == 0 and "ny kopi" in ark.read_text()
    (ny / "verificeret").write_text("En anden opdigtet tekst.")
    facit()
    assert klargoer() == 1 and "kun svarene" in capsys.readouterr().err and (verden.kilder / "verificeret").read_text() == "Opdigtet tekst."
    (ny / "verificeret").write_text("Opdigtet tekst.")
    facit()
    ims.skriv_json(rod / "svarpakke.json", {})
    assert klargoer() == 1 and "nået til kandidater" in capsys.readouterr().err

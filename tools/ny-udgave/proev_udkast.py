#!/usr/bin/env python3
"""Prøv databaseudkastet til ældre udgaver i en engangsklynge.  Rører aldrig prod eller port 5432.

  proev_udkast.py                       byg basen, læg udkastet på, kør alle nye testgrupper
  proev_udkast.py --gruppe NAVN …       kun de nævnte grupper
  proev_udkast.py --fuld                desuden: CI's databasetests for importen og db-verify, både uden og med udkastet,
                                        og at pinlisten i udkastets README er præcis de funktioner, udkastet ændrer
  proev_udkast.py --pinliste            udskriv pinlisten, som den er nu

Udkastet ændrer funktioner, som `db-verify.sql` og nogle tests pinner med md5.  I kørslen med udkastet bruges derfor en
midlertidig kopi af repoet, hvor de gamle md5'er er skiftet ud efter pinlisten, og hvor rettelserne i
`foelger-med.json` er lagt på.  Alt skal være grønt i begge kørsler.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROD / "tools" / "ci-lokalt"))
import ci_lokalt  # noqa: E402

UDKAST = Path("docs/evidensbaseret-genimport/ny-udgave/udkast-klassisk.sql")
README = UDKAST.with_name("README.md")
FOELGER_MED = Path("tools/ny-udgave/foelger-med.json")
#: db-rls.sql køres efter udkastet ved hver indførelse og fjerner adgangen til alt, der ikke står på dens lister.
RETTIGHEDER = """DO $$ BEGIN
  IF NOT has_function_privilege('authenticated','public.red_apply_reimport_samme_som(uuid,text,jsonb)','EXECUTE')
     OR has_function_privilege('anon','public.red_apply_reimport_samme_som(uuid,text,jsonb)','EXECUTE')
     OR has_function_privilege('service_role','public.red_apply_reimport_samme_som(uuid,text,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'RETTIGHEDER_EFTER_DB_RLS';
  END IF;
END $$"""
TEST = Path("tests/sql/test-ny-udgave-klassisk.sql")
OPBYGNING = ("tests/sql/evidence-promotion-bootstrap.sql", "schema.sql", "db-rls.sql", "db-migrations.sql", "db-migrations.sql", "db-rls.sql")
#: CI's `writer_1939` bygger videre på en ren base.
WRITER = [["-f", "tests/sql/1939-v50-writer-bootstrap.sql"], ["-c", "BEGIN", "-f", "tests/sql/reimport-writer-v2-bootstrap.sql", "-c", "COMMIT"],
          ["-f", "db-rls.sql"]]
_LINJE = re.compile(r"psql .*-d (?P<base>reimport_legacy_empty_153|writer_1939) -v ON_ERROR_STOP=1 (?:-v gruppe=(?P<gruppe>\S+) )?-f (?P<fil>tests/sql/test-\S+\.sql)")
_IMPORT = re.compile(r"tests/sql/test-(import|creation-import)")
# Bygger på rækker, som kun CI's egen base har; røde her også uden udkastet.  Den rigtige CI dækker dem ved indførelsen.
_KUN_CI = {"tests/sql/test-reimport-profile-seeds.sql", "tests/sql/test-1939-v50-name-completion.sql"}
_PIN = re.compile(r"^\| `(?P<sig>[^`]+)` \| `(?P<gammel>[0-9a-f]{32})` \| `(?P<ny>[0-9a-f]{32})` \|", re.M)


class ProeveFejl(Exception):
    pass


class Base:
    def __init__(self, klynge):
        # Kun klyngens egne forbindelsesværdier; en arvet PG*-variabel kunne pege på prod.
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("PG") and k != "DATABASE_URL"}
        self.env.update(klynge.klientenv())
        self.sokkel = str(klynge.sokkel)
        if self.env["PGPORT"] == "5432" or self.env["PGHOST"] != "localhost":
            raise ProeveFejl("PROEVE_FORKERT_KLYNGE")

    def koer(self, *argv, cwd=ROD, ind=None) -> subprocess.CompletedProcess:
        return subprocess.run([str(a) for a in argv], cwd=cwd, env=self.env, input=ind, capture_output=True, text=True)

    def psql(self, base, *arg, cwd=ROD) -> str:
        r = self.koer("psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", base, *arg, cwd=cwd)
        if r.returncode:
            raise ProeveFejl(f"{base}: {' '.join(map(str, arg))[:120]}\n{r.stderr.strip()[-3000:]}")
        return r.stdout

    def kopi(self, fra, til):
        r = self.koer("createdb", "-T", fra, til)
        if r.returncode:
            raise ProeveFejl(r.stderr.strip())


def kroppe(b: Base, base: str) -> dict[str, str]:
    ud = b.psql(base, "-c", "SELECT format('%I.%s',n.nspname,regexp_replace(p.oid::regprocedure::text,'^.*?([^.(]+\\()','\\1'))||chr(9)||md5(p.prosrc) "
                            "FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','private')")
    return dict(linje.split("\t") for linje in ud.splitlines())


def pinliste(b: Base) -> dict[str, tuple[str, str]]:
    foer, efter = kroppe(b, "foer"), kroppe(b, "efter")
    if foer.keys() - efter.keys():
        raise ProeveFejl("PROEVE_FUNKTION_FJERNET")
    return {s: (foer[s], efter[s]) for s in sorted(foer) if foer[s] != efter[s]}


def ci_job() -> list[tuple[str, str | None, str]]:
    """(base, gruppe, fil) for CI's egne linjer, så listen ikke kan blive forældet."""
    ci = (ROD / ".github/workflows/ci.yml").read_text(encoding="utf-8")
    # Fra den opgraderede base kun importens tests; dens øvrige bygger videre på gamle rækker, som kun CI's egen kæde har.
    ud = [(m["base"], m["gruppe"], m["fil"]) for m in map(_LINJE.search, ci.splitlines())
          if m and m["fil"] not in _KUN_CI and (m["base"] == "writer_1939" or _IMPORT.search(m["fil"]))]
    for navne in re.findall(r"for t in ((?:test-relation|test-marriage|test-content)[^;]+);", ci):
        ud += [("writer_1939", None, f"tests/sql/{n}.sql") for n in navne.split()]
    if sum(bool(_IMPORT.search(f)) for _, _, f in ud) < 100:
        raise ProeveFejl("PROEVE_CI_LINJER_IKKE_FUNDET")
    return ud


def repo_kopi(dest: Path) -> Path:
    filer = subprocess.run(["git", "ls-files", "-z"], cwd=ROD, capture_output=True, text=True, check=True).stdout.split("\0")
    for f in filter(None, filer):
        if not f.startswith(("web/", "mobile/")) or f.endswith("package.json"):
            if (ROD / f).is_file():
                (dest / f).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROD / f, dest / f)
    return dest


def ret_kopi(rod: Path, pins: dict[str, tuple[str, str]]) -> list[str]:
    """Skift pins, og læg de rettelser på, der skal følge med udkastet.  Returnerer de rettelser, der ikke passer længere."""
    fejl = []
    for f in [rod / "db-verify.sql", *(rod / "tests/sql").rglob("*.sql"), *(rod / "tests/sql").rglob("*.py")]:
        t = ny = f.read_text(encoding="utf-8")
        for gammel, efter in pins.values():
            ny = ny.replace(gammel, efter)
        if ny != t:
            f.write_text(ny, encoding="utf-8")
    for r in json.loads((ROD / FOELGER_MED).read_text(encoding="utf-8")):
        f = rod / r["fil"]
        t = f.read_text(encoding="utf-8")
        if t.count(r["gammel"]) != r.get("antal", 1):
            fejl.append(f"{r['fil']}: {r['hvorfor']}")
        f.write_text(t.replace(r["gammel"], r["ny"]), encoding="utf-8")
    return fejl


def koer_alle(b: Base, job: list[tuple[str, list[list[str]], str, Path]], samtidige: int) -> list[str]:
    """Hvert job i sin egen kopi af basen: (navn, kommandoer, skabelon, mappe).  Returnerer de røde."""
    def et(nr_job):
        nr, (navn, kommandoer, skabelon, mappe) = nr_job
        base = f"j{os.getpid()}_{nr}_{abs(hash(navn)) % 10**6}"
        b.kopi(skabelon, base)
        try:
            for k in kommandoer:
                r = b.koer(*[a.replace("{base}", base) for a in k], cwd=mappe)
                if r.returncode:
                    return navn, (r.stderr + r.stdout[-1500:]).strip()[-3000:]
            return navn, None
        finally:
            b.koer("dropdb", "--force", base)     # kun kopien, jobbet selv lavede i engangsklyngen

    roede = []
    with concurrent.futures.ThreadPoolExecutor(samtidige) as p:
        for navn, fejl in p.map(et, enumerate(job)):
            if fejl:
                roede.append(navn)
                print(f"RØD  {navn}\n     " + fejl.replace("\n", "\n     "), flush=True)
    return roede


def psql_kald(fil, *v):
    return ["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", "{base}", *v, "-f", str(fil)]


def fuldt_saet(tilstand: str, mappe: Path) -> list[tuple]:
    ud = []
    for base, gruppe, fil in ci_job():
        skabelon = tilstand if base == "reimport_legacy_empty_153" else f"{tilstand}_1939"
        ud.append((f"{tilstand} {fil} {gruppe or ''}".strip(), [psql_kald(fil, *(["-v", f"gruppe={gruppe}"] if gruppe else []))], skabelon, mappe))
    if tilstand == "efter":
        ud.append(("efter rettigheder efter db-rls", [psql_kald("db-rls.sql"), ["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", "{base}", "-c", RETTIGHEDER]],
                   tilstand, mappe))
    ud.append((f"{tilstand} db-verify", [psql_kald("tests/sql/run-db-verify-disposable.sql")], tilstand, mappe))
    ud.append((f"{tilstand} udvælgere", [psql_kald("tests/sql/import-kontrol/udvaelg-opsaet.sql"),
                                       ["env", "PGDATABASE={base}", sys.executable, "tests/sql/test-import-udvaelg.py"]], tilstand, mappe))
    if tilstand == "efter":   # de ældre regler findes kun med udkastet
        ud.append(("efter klassiske udvælgere", [psql_kald("tests/sql/import-kontrol/klassisk-udvaelg-opsaet.sql"),
                                                ["env", "PGDATABASE={base}", sys.executable, "tests/sql/test-ny-udgave-udvaelg.py"]], tilstand, mappe))
    return ud


def tillaeg(b: Base, tilstand: str, mappe: Path) -> list[str]:
    """Hele rygradskæden gennem den rigtige driver.  Kræver npm og R; den laver selv sine kopier af skabelonen."""
    if not (mappe / "node_modules").exists():
        r = b.koer("npm", "ci", "-w", "@daa/identity-candidates", "--ignore-scripts", cwd=mappe)
        if r.returncode:
            return [f"{tilstand} tillæg: npm ci"]
    roede = []
    # Den ældre bogs kæde findes kun med udkastet.
    for navn, fil in (("tillæg", "test-import-tillaeg.py"), *([("ældre bog", "test-ny-udgave-kaede.py"), ("1929-bog", "test-ny-udgave-kaede-1929.py")] if tilstand == "efter" else [])):
        r = b.koer(sys.executable, f"tests/sql/{fil}", tilstand, f"{ {'tillæg': 't', 'ældre bog': 'k'}.get(navn, 'n')}_{tilstand}", cwd=mappe)
        if r.returncode:
            print(f"RØD  {tilstand} {navn}\n     " + (r.stdout[-1500:] + r.stderr[-2500:]).replace("\n", "\n     "), flush=True)
            roede.append(f"{tilstand} {navn}")
    if tilstand == "efter":   # programmet til prøveimporten lægger selv udkastet i en base uden og virker kun over en lokal socket
        r = b.koer("env", f"PGHOST={b.sokkel}", sys.executable, "tests/sql/test-ny-udgave-proeveimport.py", "foer", "p_efter", cwd=mappe)
        if r.returncode:
            print("RØD  prøveimport\n     " + (r.stdout[-1500:] + r.stderr[-2500:]).replace("\n", "\n     "), flush=True)
            roede.append("prøveimport")
    return roede


def grupper() -> list[str]:
    return re.findall(r"^\\if :g_(\w+)$", (ROD / TEST).read_text(encoding="utf-8"), re.M)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--gruppe", action="append")
    ap.add_argument("--fuld", action="store_true")
    ap.add_argument("--pinliste", action="store_true")
    ap.add_argument("--uden-tillaeg", action="store_true", help="med --fuld: spring driverens kæde over (kræver npm og R)")
    ap.add_argument("--kun", metavar="REGEX", help="med --fuld: kun de tests, hvis navn passer")
    ap.add_argument("--samtidige", type=int, default=6)
    a = ap.parse_args(argv)
    if (a.kun or a.uden_tillaeg) and not a.fuld:     # ellers bliver filteret stiltiende overset
        ap.error("--kun og --uden-tillaeg kræver --fuld")
    valgte = a.gruppe or grupper()
    if not valgte:
        ap.error(f"{TEST} har ingen grupper")
    if ukendte := set(valgte) - set(grupper()):
        print(f"ukendt gruppe: {sorted(ukendte)}", file=sys.stderr)
        return 2
    t0, mappe = time.time(), Path(tempfile.mkdtemp(prefix="nyudg-", dir="/tmp"))
    klynge = ci_lokalt.Klynge(mappe, ci_lokalt.fri_port(), mappe / "s", "postgres", "scram-sha-256", None)
    try:
        klynge.start()
        b = Base(klynge)
        b.koer("createdb", "foer")
        for f in OPBYGNING:
            b.psql("foer", "-f", f)
        b.kopi("foer", "efter")
        b.psql("efter", "-f", UDKAST)
        print(f"basen er bygget ({time.time() - t0:.0f} s)", file=sys.stderr, flush=True)
        pins = pinliste(b)
        if a.pinliste:
            for s, (gammel, ny) in pins.items():
                print(f"| `{s}` | `{gammel}` | `{ny}` |")
            return 0
        roede = koer_alle(b, [(f"gruppe {g}", [psql_kald(TEST, "-v", f"gruppe={g}")], "efter", ROD) for g in valgte], a.samtidige)
        print(f"nye grupper: {len(valgte) - len(roede)} af {len(valgte)} grønne ({time.time() - t0:.0f} s)", flush=True)
        if a.fuld:
            skrevet = {m["sig"]: (m["gammel"], m["ny"]) for m in _PIN.finditer((ROD / README).read_text(encoding="utf-8"))}
            if skrevet != pins:
                roede.append("pinlisten")
                print("RØD  pinlisten i README afviger for: " + ", ".join(sorted(s for s in skrevet.keys() | pins.keys() if skrevet.get(s) != pins.get(s))))
            kopier = {}
            for tilstand in ("foer", "efter"):
                kopier[tilstand] = repo_kopi(mappe / f"repo-{tilstand}")
                b.koer("createdb", f"{tilstand}_1939")
                for f in OPBYGNING[:3]:
                    b.psql(f"{tilstand}_1939", "-f", f)
                if tilstand == "efter":
                    b.psql("efter_1939", "-f", UDKAST)
                for arg in WRITER:
                    b.psql(f"{tilstand}_1939", *arg)
            roede += [f"følger med passer ikke: {x}" for x in ret_kopi(kopier["efter"], pins)]
            job = [j for t in ("foer", "efter") for j in fuldt_saet(t, kopier[t]) if re.search(a.kun or "", j[0])]
            if not job:     # ellers ligner et forkert filter en grøn prøve
                roede.append("filteret")
                print(f"RØD  --kun {a.kun!r} rammer ingen tests", flush=True)
            print(f"kører {len(job)} tests", flush=True)
            roede += koer_alle(b, job, a.samtidige)
            if not a.uden_tillaeg:
                with concurrent.futures.ThreadPoolExecutor(2) as p:
                    for r in p.map(lambda t: tillaeg(b, t, kopier[t]), ("foer", "efter")):
                        roede += r
        for r in roede:
            print("RØD ", r)
        print(f"{'RØD' if roede else 'GRØN'}: {len(roede)} fejl ({time.time() - t0:.0f} s)")
        return 1 if roede else 0
    except (ProeveFejl, ci_lokalt.Opsaetningsfejl) as fejl:
        print(f"PRØVEN STOPPEDE: {fejl}", file=sys.stderr)
        return 1
    finally:
        klynge.stop()
        shutil.rmtree(mappe, ignore_errors=True)   # egen midlertidig mappe


if __name__ == "__main__":
    sys.exit(main())

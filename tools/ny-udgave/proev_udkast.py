#!/usr/bin/env python3
"""Prøv databaseændringen for ældre udgaver (blokken klassisk-import) i en engangsklynge.  Rører aldrig prod eller port 5432.

  proev_udkast.py                       byg basen af schema.sql, og kør alle testgrupper for de ældre udgaver
  proev_udkast.py --gruppe NAVN …       kun de nævnte grupper
  proev_udkast.py --fuld                desuden: CI's databasetests for importen, db-verify, udvælgerne, begge kæder gennem driveren og
                                        prøveimporten, både i en base med blokken og i prods base uden den

Selve opgraderingen af prods base blev prøvet af tests/sql/test-klassisk-import-upgrade.sh, der er pensioneret (blokken er i prod, §128). PROD_SQL
læses stadig derfra: det er SQL'en fra før blokken.
"""
from __future__ import annotations

import argparse
import concurrent.futures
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

#: Her står, hvilket commits SQL der er i prod; basen uden blokken bygges af det.
OPGRADERING = Path("tests/sql/test-klassisk-import-upgrade.sh")
#: db-rls.sql fjerner adgangen til alt, der ikke står på dens lister.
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
# Bygger på rækker, som kun CI's egen base har; røde her.  Den rigtige CI dækker dem.
_KUN_CI = {"tests/sql/test-reimport-profile-seeds.sql", "tests/sql/test-1939-v50-name-completion.sql"}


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


def byg(b: Base, base: str, filer, commit: str | None = None):
    """Basen af repoets filer eller, med et commit, af de tre SQL-filer, som de stod dér."""
    b.koer("createdb", base)
    for f in filer:
        if commit and "/" not in f:
            sql = subprocess.run(["git", "show", f"{commit}:{f}"], cwd=ROD, capture_output=True, text=True, check=True).stdout
            r = b.koer("psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", base, ind=sql)
            if r.returncode:
                raise ProeveFejl(f"{base}: {f} fra {commit}\n{r.stderr.strip()[-3000:]}")
        else:
            b.psql(base, "-f", f)


def prod_commit() -> str:
    m = re.search(r"^PROD_SQL=([0-9a-f]{40})\b", (ROD / OPGRADERING).read_text(encoding="utf-8"), re.M)
    if not m:
        raise ProeveFejl("PROEVE_PROD_SQL_MANGLER")
    return m[1]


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


def fuldt_saet(mappe: Path) -> list[tuple]:
    ud = []
    for base, gruppe, fil in ci_job():
        skabelon = "med" if base == "reimport_legacy_empty_153" else "med_1939"
        ud.append((f"{fil} {gruppe or ''}".strip(), [psql_kald(fil, *(["-v", f"gruppe={gruppe}"] if gruppe else []))], skabelon, mappe))
    ud += [("rettigheder efter db-rls", [psql_kald("db-rls.sql"), ["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", "{base}", "-c", RETTIGHEDER]], "med", mappe),
           ("db-verify", [psql_kald("tests/sql/run-db-verify-disposable.sql")], "med", mappe)]
    for navn, opsaet, test in (("udvælgere", "udvaelg-opsaet.sql", "test-import-udvaelg.py"), ("klassiske udvælgere", "klassisk-udvaelg-opsaet.sql", "test-ny-udgave-udvaelg.py")):
        ud.append((navn, [psql_kald(f"tests/sql/import-kontrol/{opsaet}"), ["env", "PGDATABASE={base}", sys.executable, f"tests/sql/{test}"]], "med", mappe))
    return ud


def kaeder(b: Base, mappe: Path) -> list[str]:
    """Hele rygradskæden gennem den rigtige driver, for 7b's form og for en ældre bog, prøveimporten i en base med og en uden blokken, og en bog hele vejen med bogstart.py.
    Kræver npm og R; testene laver selv deres kopier af skabelonen."""
    if not (mappe / "node_modules").exists():
        r = b.koer("npm", "ci", "-w", "@daa/identity-candidates", "--ignore-scripts", cwd=mappe)
        if r.returncode:
            return ["kæder: npm ci"]

    def et(prove):
        navn, fil, skabelon, praefiks = prove
        # Prøveimporten virker kun over en lokal socket.
        r = b.koer("env", *([f"PGHOST={b.sokkel}"] if fil.endswith(("proeveimport.py", "bogstart.py")) else []), sys.executable, f"tests/sql/{fil}", skabelon, praefiks, cwd=mappe)
        return navn, None if r.returncode == 0 else r.stdout[-1500:] + r.stderr[-2500:]

    roede = []
    with concurrent.futures.ThreadPoolExecutor(2) as p:
        for navn, fejl in p.map(et, (("tillæg", "test-import-tillaeg.py", "med", "t"), ("ældre bog", "test-ny-udgave-kaede.py", "med", "k"),
                                     ("1929-bog", "test-ny-udgave-kaede-1929.py", "med", "n"),
                                     ("prøveimport uden blokken", "test-ny-udgave-proeveimport.py", "uden", "pu"),
                                     ("prøveimport med blokken", "test-ny-udgave-proeveimport.py", "med", "pm"), ("prøve, facit og bogstart", "test-ny-udgave-bogstart.py", "med", "pb"))):
            if fejl is not None:
                roede.append(navn)
                print(f"RØD  {navn}\n     " + fejl.replace("\n", "\n     "), flush=True)
    return roede


def grupper() -> list[str]:
    return re.findall(r"^\\if :g_(\w+)$", (ROD / TEST).read_text(encoding="utf-8"), re.M)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--gruppe", action="append")
    ap.add_argument("--fuld", action="store_true")
    ap.add_argument("--uden-tillaeg", action="store_true", help="med --fuld: spring kæderne og prøveimporten over (kræver npm og R)")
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
        byg(b, "med", OPBYGNING)
        print(f"basen er bygget ({time.time() - t0:.0f} s)", file=sys.stderr, flush=True)
        roede = koer_alle(b, [(f"gruppe {g}", [psql_kald(TEST, "-v", f"gruppe={g}")], "med", ROD) for g in valgte], a.samtidige)
        print(f"grupper: {len(valgte) - len(roede)} af {len(valgte)} grønne ({time.time() - t0:.0f} s)", flush=True)
        if a.fuld:
            kopi = repo_kopi(mappe / "repo")
            byg(b, "med_1939", OPBYGNING[:3])
            for arg in WRITER:
                b.psql("med_1939", *arg)
            job = [j for j in fuldt_saet(kopi) if re.search(a.kun or "", j[0])]
            if not job:     # ellers ligner et forkert filter en grøn prøve
                roede.append("filteret")
                print(f"RØD  --kun {a.kun!r} rammer ingen tests", flush=True)
            print(f"kører {len(job)} tests", flush=True)
            roede += koer_alle(b, job, a.samtidige)
            if not a.uden_tillaeg:
                byg(b, "uden", OPBYGNING, prod_commit())
                roede += kaeder(b, kopi)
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

"""7b L1b: kædens flag --lokal-kopi mod en RIGTIG server (run_import_chain.lokal_kopi_kald: psql og apply_reimport.R; miljøreglerne prøves uden
server i test_lokal_kopi.py). Scriptet starter sin egen, tomme PostgreSQL i en midlertidig mappe (unix-socket + TCP på 127.0.0.1), rører ingen anden server og
sletter den igen. Serverens egen log viser, hvor hver forbindelse faktisk gik hen.

Brug (fra repo-roden): python3 tests/sql/test-lokal-kopi.py
Kræver initdb/pg_ctl (PATH eller /usr/lib/postgresql/*/bin) og Rscript med DBI, RPostgres, jsonlite og digest. Må ikke køres som root."""
import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROD / ".claude" / "skills" / "daa-extract" / "scripts"), str(ROD / "tools" / "afgoerelsespakke")]
import run_import_chain as rc  # noqa: E402

MANIFEST = ROD / "tests" / "testthat" / "fixtures" / "l1b-manifest-person_from_persona.json"
AFVIST = "KAEDE_LOKAL_KOPI_AFVIST"


def krav(ok, hvad):
    if not ok:
        raise SystemExit(f"LOKAL_KOPI_TEST_FEJL: {hvad}")


def ok(hvad):
    print(f"  ok: {hvad}", flush=True)


def koer(*argv, **kw):
    r = subprocess.run([str(a) for a in argv], capture_output=True, text=True, **kw)
    krav(r.returncode == 0, f"{Path(str(argv[0])).name}: {(r.stderr or r.stdout).strip()[-600:]}")
    return r.stdout


def pg_bin():
    if shutil.which("initdb"):
        return Path(shutil.which("initdb")).parent
    fundet = sorted(Path("/usr/lib/postgresql").glob("*/bin/initdb"), key=lambda p: int(p.parts[-3]))
    krav(fundet, "initdb findes ikke")
    return fundet[-1].parent


def tunnel(mappe, port):
    """En unix-socket, der fører videre til serverens TCP-port, som `ssh -L` til en fjern server ville."""
    s = socket.socket(socket.AF_UNIX)
    s.bind(f"{mappe}/.s.PGSQL.{port}")
    s.listen(8)

    def ror(fra, til):
        try:
            while data := fra.recv(65536):
                til.sendall(data)
        except OSError:
            pass
        finally:
            for x in (fra, til):
                try:
                    x.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass

    def modtag():
        while True:
            k, _ = s.accept()
            f = socket.create_connection(("127.0.0.1", port))
            for a, b in ((k, f), (f, k)):
                threading.Thread(target=ror, args=(a, b), daemon=True).start()
    threading.Thread(target=modtag, daemon=True).start()


def main():
    for k in [k for k in os.environ if k.startswith(("PG", "SUPABASE_", "R_ENVIRON", "R_PROFILE")) or k == "DATABASE_URL"]:
        del os.environ[k]
    binaer = pg_bin()
    os.environ["PATH"] = f"{os.environ['PATH']}:{binaer}"
    os.environ["DAA_REIMPORT_ACTOR_ID"] = "11000000-0000-0000-0000-00000000ca03"
    # R-pakkerne findes stadig, når HOME skiftes nedenfor.
    os.environ["R_LIBS"] = koer("Rscript", "--no-environ", "-e", "cat(.libPaths(), sep = ':')")
    tmp = Path(tempfile.mkdtemp(prefix="lk-", dir="/tmp"))   # en socketsti er højst 104 tegn på macOS
    log = tmp / "log"
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    for d in ("s", "t", "hjem"):
        (tmp / d).mkdir()
    koer(binaer / "initdb", "-D", tmp / "data", "-U", "ejer", "-A", "trust", "--no-sync", "-E", "UTF8", "--locale=C")
    koer(binaer / "pg_ctl", "-D", tmp / "data", "-w", "-l", log, "-o",
         f"-p {port} -c listen_addresses=127.0.0.1 -c unix_socket_directories={tmp}/s -c log_connections=on -c lc_messages=C -c fsync=off", "start")
    try:
        os.environ.update(PGHOST=f"{tmp}/s", PGPORT=str(port), PGUSER="ejer", PGDATABASE="opdigtet_kopi")
        koer("createdb", "opdigtet_kopi")
        koer("psql", "-Xqc", "CREATE ROLE almindelig LOGIN")
        sql = tmp / "hvor.sql"
        sql.write_text("SELECT to_json(current_database()||'|'||coalesce(host(inet_server_addr()),'socket'));", encoding="utf-8")
        m = json.loads(MANIFEST.read_text(encoding="utf-8"))
        argv = ["--manifest", str(MANIFEST), "--manifest-sha256", hashlib.sha256(MANIFEST.read_bytes()).hexdigest(),
                "--preview-sha256", m["provenance"]["database_preview_sha256"], "--dry-run"]

        def forbindelser(fn):
            """Hvad `fn` svarer, og de forbindelser, serveren har logget imens: {(vej, base)}."""
            fra = len(log.read_text(encoding="utf-8"))
            svar = fn()
            nyt = log.read_text(encoding="utf-8")[fra:]
            veje = re.findall(r"connection received: host=(\S+)", nyt)
            baser = re.findall(r"connection authorized: user=\S+ database=(\S+)", nyt)
            return svar, {"socket" if v == "[local]" else "tcp" for v in veje}, set(baser)

        # 1. den rigtige vej
        psql, runner = rc.lokal_kopi_kald()
        (kode, ud, fejl), veje, baser = forbindelser(lambda: psql(sql, {}))
        krav(kode == 0 and json.loads(ud) == "opdigtet_kopi|socket" and veje == {"socket"}, f"psql: {kode} {ud} {fejl}")
        (kode, ud, fejl), veje, baser = forbindelser(lambda: runner(argv))
        # Basen er tom, så runneren stopper senere, men på serverens manglende funktioner og ikke på vagten.
        krav(kode != 0 and AFVIST not in fejl and "does not exist" in fejl and veje == {"socket"} and baser == {"opdigtet_kopi"},
             f"runneren: {kode} {veje} {baser} {fejl[-400:]}")
        ok("psql og runneren når kopien over dens socket")

        # 2. ~/.Renviron og ~/.Rprofile overskriver miljøet for Rscript
        (tmp / "hjem" / ".Renviron").write_text(f"PGHOST=127.0.0.1\nPGDATABASE=postgres\nPGPORT={port}\n", encoding="utf-8")
        (tmp / "hjem" / ".Rprofile").write_text("Sys.setenv(PGHOST = '127.0.0.1', PGDATABASE = 'postgres')\n", encoding="utf-8")
        os.environ["HOME"] = str(tmp / "hjem")
        _, veje, baser = forbindelser(lambda: rc.standard_runner(argv))
        krav(veje == {"tcp"} and baser == {"postgres"}, f"kontrolprøven: uden flaget skulle ~/.Renviron vinde, fik {veje} {baser}")
        psql, runner = rc.lokal_kopi_kald()
        (_, _, fejl), veje, baser = forbindelser(lambda: runner(argv))
        krav(veje == {"socket"} and baser == {"opdigtet_kopi"}, f"~/.Renviron flyttede runneren: {veje} {baser} {fejl[-300:]}")
        ok("~/.Renviron og ~/.Rprofile kan ikke flytte runnerens forbindelse (de gør det uden flaget)")

        # 2b. uden flaget (vejen til prod) bærer hvert runnerkald den database, psql svarede for: ~/.Renviron må gerne give runneren sin forbindelse,
        # men ikke til en anden base. R_ENVIRON_USER står for ~/.Renviron, så ingen rigtig fil læses.
        (tmp / "hjem" / ".Rprofile").unlink()   # ellers bestemmer den stadig basen
        renviron = tmp / "renviron"
        os.environ["R_ENVIRON_USER"] = str(renviron)
        maal = rc._laes_maal(rc.standard_psql)
        bundet = rc._bundet_runner(rc.standard_runner, maal)
        renviron.write_text("PGDATABASE=opdigtet_kopi\n", encoding="utf-8")
        kode, _, fejl = bundet(argv)
        krav(kode != 0 and "KAEDE_MAAL_AFVIGER" not in fejl and "does not exist" in fejl, f"den samme base blev afvist: {kode} {fejl[-300:]}")
        koer("createdb", "-T", "opdigtet_kopi", "lokke")
        renviron.write_text(f"PGHOST=127.0.0.1\nPGDATABASE=lokke\nPGPORT={port}\n", encoding="utf-8")
        for modus in (argv, [*argv[:-1], "--apply", "--authorization", json.dumps({"id": "11000000-0000-4000-8000-00000000ca03"})]):
            kode, _, fejl = bundet(modus)
            krav(kode != 0 and "KAEDE_MAAL_AFVIGER" in fejl and "base_oid" in fejl and "does not exist" not in fejl and "lokke" not in fejl,
                 f"~/.Renviron flyttede runneren til en anden base: {kode} {fejl[-300:]}")
        del os.environ["R_ENVIRON_USER"]
        ok("uden flaget: runneren stopper før prøve og skrivning, når ~/.Renviron peger på en anden base end psql (KAEDE_MAAL_AFVIGER)")

        # 3. serveren selv siger nej: psql-vejen gennem lokal_kopi_kald, og runneren for sig med et miljø, der er sluppet forbi miljøreglerne
        tunnel(tmp / "t", port)
        godt = dict(rc.lk.lokalt_miljoe(os.environ))
        for over, besked in (({"PGHOST": f"{tmp}/t"}, "svarer ikke over en lokal unix-socket"), ({"PGUSER": "almindelig"}, "ikke superbruger"),
                             ({"PGDATABASE": "postgres"}, "sit eget navn")):
            foer = {k: os.environ[k] for k in over}
            os.environ.update(over)
            try:
                rc.lokal_kopi_kald()
                krav(False, f"{over} blev godtaget")
            except rc.KaedeFejl as f:
                krav(str(f).startswith(AFVIST) and besked in str(f), f"{over}: {f}")
            finally:
                os.environ.update(foer)
            kode, _, fejl = rc.standard_runner(argv, lokal={**godt, **over})
            krav(kode != 0 and AFVIST in fejl and besked in " ".join(fejl.split()), f"runneren med {over}: {kode} {fejl[-400:]}")
            sql.write_text("SELECT 'KOERT';", encoding="utf-8")
            kode, ud, _ = rc.standard_psql(sql, {}, lokal={**godt, **over})
            krav(kode != 0 and "KOERT" not in ud, f"psql med {over} kørte filen efter vagten")
            ok(f"afvist af serveren selv ({besked}): psql, runneren og før kæden starter")
    finally:
        subprocess.run([str(binaer / "pg_ctl"), "-D", str(tmp / "data"), "-m", "immediate", "stop"], capture_output=True)
        shutil.rmtree(tmp, ignore_errors=True)
    print("LOKAL_KOPI_TEST_OK")


if __name__ == "__main__":
    main()

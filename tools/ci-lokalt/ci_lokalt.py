#!/usr/bin/env python3
"""Kør GitHub-CI'en (.github/workflows/ci.yml) lokalt — alle jobs, trin for trin.

Scriptet har ingen egen kopi af CI-kommandoerne: det læser ci.yml ved hver kørsel (ruby's YAML -> JSON) og udfører
hvert `run:`-trin. Derfor kan det ikke glide fra CI. Det, der ikke kan køres som på en GitHub-runner, erstattes af en
lokal ækvivalent, og erstatningen står i `--liste` som »lokalt: …«.

  python3 tools/ci-lokalt/ci_lokalt.py --liste          alle jobs og trin, CI kører (+ lokale erstatninger)
  python3 tools/ci-lokalt/ci_lokalt.py                  de jobs, CI ville køre på grenen (changes-jobbets regel)
  python3 tools/ci-lokalt/ci_lokalt.py --jobs alle      alle jobs (som manuel workflow_dispatch)
  python3 tools/ci-lokalt/ci_lokalt.py --jobs node,r    udvalgte jobs
  python3 tools/ci-lokalt/ci_lokalt.py --typecheck      kun typetjekkene, på stedet (bruges af pre-push-hooken)
  python3 tools/ci-lokalt/ci_lokalt.py --tørløb         vis de omskrevne kommandoer uden at køre noget

Exitkode: 0 = alle valgte jobs grønne · 1 = mindst ét rødt trin · 2 = opsætnings- eller brugsfejl.

Sådan svarer en lokal kørsel til CI:
- Øjebliksbillede: hvert job får sin egen friske kopi af grenen. Kopien er `git stash create` (arbejdstræets sporede
  ændringer; uden ændringer HEAD) eller `--ref`, tjekket ud med `git clone --shared` i en midlertidig mappe. Usporede
  filer kommer ikke med; det gør de heller ikke i CI. Arbejdstræet røres ikke, og jobbenes udskriftsfiler havner i
  kopien. Git-historikken er med (writer-jobbet laver `git show <gammel sha>:schema.sql`).
- PostgreSQL: hvert job med `services: postgres` får sin egen engangsklynge: initdb med PG fra PATH; template0 er
  libc som i CI, template1 og postgres har ICU-sortering `en-US-u-ka-shifted` (som CI's glibc en_US); UTC og en
  egen port, aldrig 5432. Klienter taler TCP med adgangskode
  som mod CI's docker-image. Serveren selv (dblink) bruger socket og trust, også som i CI. Før første trin bekræftes,
  at `data_directory` er scriptets egen klynge. Jobs uden services får en død port, så et utilsigtet psql-kald fejler
  som i CI i stedet for at ramme den lokale hovedklynge.
- Miljø: kun en tilladt liste af variabler arves (PATH, HOME …). PG*-, SUPABASE_*-, GIT_*-, NODE_OPTIONS- og DAA_*-
  variabler kommer ikke med. CI=true og TZ=UTC som på runneren, PSQLRC=/dev/null. R indlæser ~/.Renviron og
  OVERSKRIVER arvede variabler (se tests/testthat/test-load-daa.R). Derfor er R_ENVIRON_USER og R_PROFILE_USER
  /dev/null, og R-bibliotekerne gives via R_LIBS.
- Trin køres med `bash --noprofile --norc -e`, GitHubs standard for `run:` uden `shell:`. `if:` på trin og job
  fortolkes for de udtryk, ci.yml bruger. Et ukendt udtryk stopper scriptet i stedet for at gætte.
- Én fuld kørsel ad gangen pr. bruger (lås i /tmp/claude-<uid>/ci-lokalt.lock); en kørsel mere venter. Load måles
  undervejs, og et rødt job under load over antallet af kerner mærkes OVERBELASTET.
- Scriptet sletter ingen databaser i andre klynger end sine egne og rører aldrig port 5432. Klyngerne stoppes
  altid, også ved Ctrl-C, SIGTERM og SIGHUP (men ikke ved SIGKILL). Ved et grønt job fjernes jobbets kopi, venv og klynge, men kun når kørselsmappen ligger under
  /tmp/claude-<uid>/ eller $CLAUDE_JOB_DIR/tmp (egne midlertidige mapper). Logfilerne bliver. Røde jobs beholdes
  til fejlsøgning, og stien udskrives. `--behold` beholder alt.
"""
import argparse
import concurrent.futures as cf
import datetime as dt
import fcntl
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

WORKFLOW = ".github/workflows/ci.yml"
STYREJOBS = ("changes", "samlet")  # vælger jobs og samler resultatet på GitHub; køres ikke lokalt
FORBUDT_PORT = 5432
FOERSTE_PORT = 55431
ARVET_ENV = ("PATH", "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "TERM",
             # Claude Codes cloud-container henter pakker gennem en proxy med eget certifikat; usat på Mac'en.
             "HTTPS_PROXY", "NO_PROXY", "SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS", "PIP_CERT")
# GitHub-runneren har C.UTF-8. GNU's `comm` fejler under en_US på linjer, der er sorteret med LC_ALL=C; macOS' gør ikke.
TRIN_LANG = "C.UTF-8" if sys.platform == "linux" else "en_US.UTF-8"
TYPECHECK_TRIN = re.compile(r"typecheck|\btsc\b", re.I)
# web · build er `tsc -b && vite build`; hookens typetjek tager tsc-delen med (produktionskoden + vite.config.ts).
TYPECHECK_EKSTRA = [("web · tsc -b (typetjekdelen af web · build)", "npm --workspace web exec -- tsc -b")]

_udskrift = threading.Lock()
_stop = threading.Event()
_processer = set()
_processer_laas = threading.Lock()


def sig(*a):
    with _udskrift:
        print(*a, flush=True)


def git_env():
    """Brugerens miljø uden GIT_*: en hook sætter GIT_DIR, og GIT_DIR fra en worktree har før sat core.bare=true."""
    return {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}


def kør(cmd, cwd=None, env=None, check=True, inp=None):
    r = subprocess.run(cmd, cwd=cwd, env=env if env is not None else git_env(), text=True, capture_output=True,
                       input=inp)
    if check and r.returncode != 0:
        raise Opsaetningsfejl(f"{' '.join(map(str, cmd))} gav {r.returncode}:\n{r.stderr.strip()}")
    return r.stdout


class Opsaetningsfejl(Exception):
    pass


# ---------------------------------------------------------------- workflow


def indlaes_workflow(tekst):
    ruby = "require 'yaml'; require 'json'; puts JSON.generate(YAML.safe_load(STDIN.read, aliases: true))"
    if not shutil.which("ruby"):
        raise Opsaetningsfejl("ruby mangler (bruges til at læse ci.yml; python har ikke yaml)")
    return json.loads(kør(["ruby", "-e", ruby], inp=tekst))


def udloesere(wf):
    # YAML 1.1 læser nøglen `on:` som sand; JSON gør den til "true".
    return wf.get("on") or wf.get("true") or {}


def tjek_understoettet(wf):
    """Stop hellere end at køre noget andet end CI. Udvid scriptet, når ci.yml får nye konstruktioner."""
    fejl = []
    if wf.get("defaults"):
        fejl.append("workflow-niveau `defaults`")
    glemt = set(wf["jobs"]) - {"samlet"} - set(wf["jobs"].get("samlet", {}).get("needs", []))
    if glemt:
        fejl.append(f"samlet: mangler {', '.join(sorted(glemt))} i `needs`")
    for navn, job in wf["jobs"].items():
        if navn in STYREJOBS:
            continue
        for noegle in ("strategy", "container", "defaults"):
            if job.get(noegle):
                fejl.append(f"{navn}: `{noegle}`")
        for st in job.get("steps", []):
            if st.get("shell") is not None:
                fejl.append(f"{navn}: shell {st.get('shell')!r} (scriptet kører altid bash -e)")
            if st.get("working-directory") or st.get("continue-on-error"):
                fejl.append(f"{navn}: working-directory/continue-on-error i »{trin_navn(st)}«")
            if "${{" in str(st.get("run", "")):
                fejl.append(f"{navn}: udtryk i run-tekst ({trin_navn(st)})")
            for k, v in (st.get("env") or {}).items():
                if "${{" in str(v):
                    fejl.append(f"{navn}: udtryk i env {k}")
        for k, v in (job.get("env") or {}).items():
            if "${{" in str(v):
                fejl.append(f"{navn}: udtryk i job-env {k}")
    if fejl:
        raise Opsaetningsfejl("ci.yml bruger noget, ci_lokalt.py ikke kan efterligne:\n  " + "\n  ".join(fejl))


def trin_navn(st):
    if st.get("name"):
        return st["name"]
    if st.get("uses"):
        return st["uses"].split("@")[0]
    return st.get("run", "").strip().splitlines()[0][:70]


# ---------------------------------------------------------------- changes-jobbet


def glob_re(moenster):
    ud, i = "", 0
    while i < len(moenster):
        if moenster.startswith("**", i):
            ud, i = ud + ".*", i + 2
        elif moenster[i] == "*":
            ud, i = ud + "[^/]*", i + 1
        elif moenster[i] == "?":
            ud, i = ud + "[^/]", i + 1
        else:
            ud, i = ud + re.escape(moenster[i]), i + 1
    return re.compile("^" + ud + "$")


def aendrede_filer(rod, sha, base):
    ud = kør(["git", "diff", "--name-status", "-M", f"{base}...{sha}"], cwd=rod)
    filer = []
    for linje in ud.splitlines():
        dele = linje.split("\t")
        filer.extend(dele[1:])  # ved omdøbning: både gammelt og nyt navn, som changes-jobbet
    return filer


def changes_afgoerelse(wf, filer):
    """Genberegner `changes`-jobbet (det kalder GitHub-API'et i CI) ud fra den lokale diff mod origin/main."""
    push = udloesere(wf).get("push") or {}  # samme liste som neutral_re, der styrer PR'er
    ignorer = [glob_re(p) for p in push.get("paths-ignore", [])]
    ci_koerer = any(not any(r.match(f) for r in ignorer) for f in filer)
    tekst = "\n".join(st.get("run", "") for st in wf["jobs"].get("changes", {}).get("steps", []))
    app = re.search(r"app_re='([^']+)'", tekst)
    neutral = re.search(r"neutral_re='([^']+)'", tekst)
    if not (app and neutral):
        return ci_koerer, True, "kunne ikke læse app_re/neutral_re i changes-jobbet → db=true"
    if len(filer) >= 3000:
        return ci_koerer, True, "≥3000 filer → db=true (som CI)"
    andre = [f for f in filer if not re.search(app.group(1), f) and not re.search(neutral.group(1), f)]
    return ci_koerer, bool(andre), (f"db=true pga. fx {andre[0]}" if andre else "kun app-/docs-filer → db=false")


def job_betingelse(job, db):
    c = (job.get("if") or "").strip()
    if not c:
        return True
    if re.fullmatch(r"needs\.changes\.outputs\.db\s*==\s*'true'", c):
        return db
    if re.fullmatch(r"needs\.changes\.outputs\.kode\s*==\s*'true'", c):
        return True  # rene docs-ændringer er sorteret fra før (ci_koerer)
    raise Opsaetningsfejl(f"ukendt job-if {c!r} — udvid job_betingelse")


def trin_skal_koere(betingelse, fejlet, udfald):
    if not betingelse:
        return not fejlet
    c = betingelse.strip()
    if c.startswith("${{") and c.endswith("}}"):
        c = c[3:-2].strip()
    if c == "failure()":
        return fejlet
    statusfunktion, ok = False, True
    for del_ in (d.strip() for d in c.split("&&")):
        m = re.fullmatch(r"steps\.([\w-]+)\.outcome\s*==\s*'(\w+)'", del_)
        if del_ in ("!cancelled()", "always()"):
            statusfunktion = True
        elif del_ == "success()":
            statusfunktion, ok = True, ok and not fejlet
        elif m:
            ok = ok and udfald.get(m.group(1)) == m.group(2)
        else:
            raise Opsaetningsfejl(f"ukendt if-udtryk {betingelse!r} — udvid trin_skal_koere")
    return ok and (statusfunktion or not fejlet)


# ---------------------------------------------------------------- lokale erstatninger


def uses_note(uses, st):
    navn = uses.split("@")[0]
    noter = {
        "actions/checkout": "frisk kopi af grenen (git clone --shared + checkout af øjebliksbilledet)",
        "actions/setup-node": "node fra PATH",
        "actions/setup-python": f"venv med python {(st.get('with') or {}).get('python-version', '?')} (uv)",
        "r-lib/actions/setup-r": "R fra PATH",
        "actions/cache": "ingen cache-handling (lokale pakker bruges)",
        "actions/upload-artifact": "ingen upload; logfilerne ligger i kørselsmappen",
    }
    return noter.get(navn, "springes over (ukendt action)")


def lokalt_script(st, port, tmp):
    """Run-teksten med de lokale erstatninger. Returnerer (script, [noter])."""
    run, noter = st["run"], []
    linjer = []
    for linje in run.split("\n"):
        m = re.match(r"^(\s*)sudo apt-get (?:update\b.*&&\s*sudo apt-get )?install -y (.+?)\s*$", linje)
        if m:
            pk = m.group(2).split()
            linjer.append(f"{m.group(1)}for p in {' '.join(pk)}; do command -v \"$p\" >/dev/null || "
                          f"{{ echo \"lokalt: programmet $p mangler\" >&2; exit 1; }}; done")
            noter.append(f"apt-get install {' '.join(pk)} → tjek at programmet findes")
        else:
            linjer.append(linje)
    run = "\n".join(linjer)

    def pakketjek(m):
        return ("Rscript -e 'p <- " + m.group(1) + "; m <- setdiff(p, rownames(installed.packages())); "
                "if (length(m)) stop(\"lokalt mangler R-pakker: \", paste(m, collapse = \", \"))'")
    run, n = re.subn(r"Rscript -e '\s*install\.packages\((c\([^)]*\))\)\s*'", pakketjek, run)
    if n:
        noter.append("install.packages → tjek at pakkerne findes")
    run, n = re.subn(r"(?<![\w./-])/tmp/", tmp.rstrip("/") + "/", run)
    if n:
        noter.append("/tmp/ → jobbets egen tmp-mappe")
    run, n = re.subn(r"\bport=5432\b", f"port={port}", run)
    if n:
        noter.append("port=5432 → klyngens port")
    if re.search(rf"\b{FORBUDT_PORT}\b", run):
        raise Opsaetningsfejl(f"trinnet »{trin_navn(st)}« nævner stadig port {FORBUDT_PORT} efter omskrivning")
    return run, noter


# ---------------------------------------------------------------- miljø, porte, klynger


def grundmiljoe(r_libs):
    env = {k: os.environ[k] for k in ARVET_ENV if k in os.environ}
    env.update(CI="true", CI_LOKALT="1", TZ="UTC", LANG=TRIN_LANG, PSQLRC="/dev/null",
               R_ENVIRON_USER="/dev/null", R_PROFILE_USER="/dev/null")
    if r_libs:
        env["R_LIBS"] = r_libs
    return env


def r_biblioteker():
    if not shutil.which("Rscript"):
        return ""
    # Kun stierne udskrives; brugerens normale R-opstart kender evt. et R_LIBS_USER fra ~/.Renviron.
    return ":".join(kør(["Rscript", "-e", "cat(.libPaths(), sep='\\n')"], check=False).split())


_porte = set()
_porte_laas = threading.Lock()


def fri_port():
    with _porte_laas:
        p = FOERSTE_PORT
        while True:
            if p != FORBUDT_PORT and p not in _porte:
                with socket.socket() as s:
                    try:
                        s.bind(("127.0.0.1", p))
                        _porte.add(p)
                        return p
                    except OSError:
                        pass
            p += 1


class Klynge:
    def __init__(self, jobmappe, port, sokkelmappe, adgangskode, vaertsadgang, basenavn):
        self.data = jobmappe / "pg"
        self.log = jobmappe / "pg.log"
        self.port, self.sokkel, self.pw, self.vaert, self.base = port, sokkelmappe, adgangskode, vaertsadgang, basenavn
        self.startet = False

    def serverenv(self):
        env = {k: os.environ[k] for k in ARVET_ENV if k in os.environ}
        # dblink uden host/user bruger serverens libpq-miljø: socket + postgres, som i CI's container.
        env.update(TZ="UTC", LANG="en_US.UTF-8", PGUSER="postgres", PGPASSWORD=self.pw, PGHOST=str(self.sokkel),
                   PGPORT=str(self.port))
        return env

    def klientenv(self):
        return {"PGHOST": "localhost", "PGPORT": str(self.port), "PGUSER": "postgres", "PGPASSWORD": self.pw}

    def start(self):
        self.sokkel.mkdir(parents=True, exist_ok=True)
        pwfil = self.data.parent / "pg.pw"
        pwfil.write_text(self.pw + "\n")
        os.chmod(pwfil, 0o600)
        env = self.serverenv()
        # template0 får libc som i CI's container, så `createdb --locale=C -T template0` giver provider c (en test
        # kræver det). template1 og postgres genskabes nedenfor med ICU, så almindelige baser sorterer som glibc.
        kør(["initdb", "-D", str(self.data), "-U", "postgres", f"--pwfile={pwfil}", "--auth-local=trust",
             f"--auth-host={self.vaert}", "--encoding=UTF8", "--locale=en_US.UTF-8", "--locale-provider=libc"],
            env=env)
        opts = (f"-p {self.port} -k {self.sokkel} -c listen_addresses=localhost "
                "-c fsync=off -c synchronous_commit=off -c full_page_writes=off")
        kør(["pg_ctl", "-D", str(self.data), "-l", str(self.log), "-w", "-t", "60", "-o", opts, "start"], env=env)
        self.startet = True
        menv = {**self.serverenv(), **self.klientenv()}
        dd = kør(["psql", "-X", "-At", "-d", "postgres", "-c", "SHOW data_directory"], env=menv).strip()
        if os.path.realpath(dd) != os.path.realpath(self.data):
            raise Opsaetningsfejl(f"port {self.port} svarer fra {dd}, ikke fra scriptets klynge {self.data}")
        # macOS' libc-sortering for en_US.UTF-8 er reelt byterækkefølge; glibc's (CI) ignorerer tegnsætning og store
        # bogstaver på første niveau. ICU en-US-u-ka-shifted gør det samme, så template1 og postgres bruger den.
        icu = "LOCALE_PROVIDER icu ICU_LOCALE 'en-US-u-ka-shifted' LOCALE 'en_US.UTF-8'"
        for base, sql in (("postgres", "ALTER DATABASE template1 IS_TEMPLATE false"),
                          ("postgres", "DROP DATABASE template1"),
                          ("postgres", f"CREATE DATABASE template1 TEMPLATE template0 {icu} IS_TEMPLATE true"),
                          ("template1", "DROP DATABASE postgres"),
                          ("template1", "CREATE DATABASE postgres")):
            kør(["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", base, "-c", sql], env=menv)
        if self.base:
            kør(["createdb", self.base], env=menv)

    def stop(self):
        if self.startet:
            kør(["pg_ctl", "-D", str(self.data), "-m", "fast", "-w", "stop"], env=self.serverenv(), check=False)
            self.startet = False
        try:
            self.sokkel.rmdir()
        except OSError:
            pass


def lav_venv(mappe, version):
    uv = shutil.which("uv") or str(Path.home() / ".local/bin/uv")
    if os.path.exists(uv):
        kør([uv, "venv", "--quiet", "--seed", "--python", version, str(mappe)])
    elif shutil.which(f"python{version}"):
        kør([f"python{version}", "-m", "venv", str(mappe)])
    else:
        raise Opsaetningsfejl(f"hverken uv eller python{version} findes (CI bruger python {version})")
    return mappe / "bin"


def lav_kopi(rod, sha, origin_main, dest):
    # Klon fra den fælles .git-mappe (en linket worktree er ikke et selvstændigt repo). --shared: ingen objekter
    # kopieres; klonen læser dem via alternates, også øjebliksbilledets ureferencerede `git stash create`-commit.
    faelles = kør(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], cwd=rod).strip()
    kør(["git", "clone", "--quiet", "--shared", "--no-checkout", faelles, str(dest)])
    kør(["git", "checkout", "--quiet", "--detach", sha], cwd=dest)
    if origin_main:  # klonen kalder rodens LOKALE main for origin/main; peg den på den rigtige
        kør(["git", "update-ref", "refs/remotes/origin/main", origin_main], cwd=dest)


# ---------------------------------------------------------------- kørsel


def koer_trin(script_fil, cwd, env, log, timeout, strøm=False):
    bash = shutil.which("bash") or "/bin/bash"
    with open(log, "w") as lf:
        p = subprocess.Popen([bash, "--noprofile", "--norc", "-e", str(script_fil)], cwd=cwd, env=env,
                             stdout=None if strøm else lf, stderr=subprocess.STDOUT if not strøm else None,
                             start_new_session=True)
        with _processer_laas:
            _processer.add(p)
        try:
            return p.wait(timeout=max(1, timeout))
        except subprocess.TimeoutExpired:
            lf.write(f"\n[ci_lokalt] TIMEOUT efter {timeout:.0f} s — trinnet dræbt\n")
            dræb(p)
            return 124
        finally:
            with _processer_laas:
                _processer.discard(p)


def dræb(p):
    for s in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(p.pid, s)
        except ProcessLookupError:
            return
        try:
            p.wait(timeout=10)
            return
        except subprocess.TimeoutExpired:
            pass


class Belastningsmaaler:
    """Måler maskinens load hvert 15. sekund. Andre sessioners testkørsler kan presse load langt over antallet af
    kerner; så vælter tests med tidsfrister (vitest 5 s, findBy 1 s), og et rødt job er miljø, ikke kode."""

    def __init__(self):
        self.kerner = os.cpu_count() or 1
        self.maalinger = [(time.time(), os.getloadavg()[0])]
        self._faerdig = threading.Event()
        threading.Thread(target=self._loop, daemon=True).start()

    def _loop(self):
        while not self._faerdig.wait(15):
            self.maalinger.append((time.time(), os.getloadavg()[0]))

    def stop(self):
        self._faerdig.set()
        self.maalinger.append((time.time(), os.getloadavg()[0]))

    def maks(self, fra, til):
        return max((l for t, l in self.maalinger if fra - 15 <= t <= til + 15), default=self.maalinger[-1][1])


def mappe_mb(sti):
    if not sti.exists():
        return 0
    return int(kør(["du", "-sk", str(sti)], check=False).split()[0] or 0) // 1024


def koer_job(navn, job, ctx):
    jobmappe = ctx["koersel"] / navn
    logs = jobmappe / "logs"
    tmp = jobmappe / "tmp"
    for m in (logs, tmp):
        m.mkdir(parents=True, exist_ok=True)
    t0 = time.time()
    res = {"job": navn, "trin": [], "status": "grøn", "sekunder": 0, "start": t0, "mappe": str(jobmappe)}
    frist = t0 + 60 * 2 * int(job.get("timeout-minutes", 30))  # dobbelt CI's loft: lokalt er langsommere
    klynge = None
    try:
        her = ctx["her"]
        cwd = ctx["rod"] if her else jobmappe / "tree"
        if not her:
            lav_kopi(ctx["rod"], ctx["sha"], ctx["origin_main"], cwd)
        env = dict(ctx["grundmiljoe"])
        pg = {}
        tjenester = job.get("services") or {}
        if tjenester:
            senv = (tjenester.get("postgres") or {}).get("env") or {}
            port = fri_port()
            # Kort sti: en Unix-sokkel må højst være ~100 tegn, og kørselsmappen kan være lang.
            klynge = Klynge(jobmappe, port, ctx["sokkelrod"] / f"cil-{os.getpid()}-{port}",
                            str(senv.get("POSTGRES_PASSWORD", "postgres")),
                            "trust" if senv.get("POSTGRES_HOST_AUTH_METHOD") == "trust" else "scram-sha-256",
                            senv.get("POSTGRES_DB"))
            klynge.start()
            pg = klynge.klientenv()
        else:
            pg = {"PGHOST": "127.0.0.1", "PGPORT": str(fri_port())}  # død port: psql fejler som i CI
        for k, v in (job.get("env") or {}).items():
            env[k] = str(v)
        venv_bin = None
        udfald, fejlet = {}, False
        for i, st in enumerate(job.get("steps", []), 1):
            tn = trin_navn(st)
            if _stop.is_set():
                res["trin"].append((i, tn, "afbrudt", 0))
                fejlet = True
                break
            if "uses" in st:
                if st["uses"].startswith("actions/setup-python") and not her:
                    venv_bin = lav_venv(jobmappe / "venv", str((st.get("with") or {}).get("python-version", "3")))
                res["trin"].append((i, tn, "lokalt", 0))
                continue
            if ctx["trinfilter"] and not ctx["trinfilter"].search(tn):
                if st.get("id"):
                    udfald[st["id"]] = "success"  # opsætning (npm ci) er gjort på forhånd i --typecheck
                continue
            if not trin_skal_koere(st.get("if"), fejlet, udfald):
                if st.get("id"):
                    udfald[st["id"]] = "skipped"
                res["trin"].append((i, tn, "sprunget over", 0))
                continue
            script, _ = lokalt_script(st, pg.get("PGPORT"), str(tmp))
            if her and ".env.local" in script:
                raise Opsaetningsfejl(f"trinnet »{tn}« skriver en .env-fil og må ikke køre på stedet")
            senv = dict(env)
            for k, v in (st.get("env") or {}).items():
                senv[k] = str(v)
            senv = {k: v for k, v in senv.items() if not (k.startswith("PG") and k != "PGDATABASE")}
            senv.update(pg)
            if venv_bin:
                senv["PATH"] = f"{venv_bin}:{senv.get('PATH', '')}"
            sf = logs / f"{i:02d}.sh"
            sf.write_text(script + "\n")
            ts = time.time()
            rc = koer_trin(sf, cwd, senv, logs / f"{i:02d}.log", frist - ts, strøm=ctx["strøm"])
            sek = time.time() - ts
            udfald[st.get("id", f"_{i}")] = "success" if rc == 0 else "failure"
            if rc:
                fejlet = True
            res["trin"].append((i, tn, "OK" if rc == 0 else f"FEJL {rc}", sek))
            sig(f"[{navn}] {i:02d} {'OK  ' if rc == 0 else 'FEJL'} {tn} ({sek:.0f} s)")
        res["status"] = "rød" if fejlet else "grøn"
    except Exception as e:  # noqa: BLE001 — et job må ikke vælte de andre; fejlen står i resultatet
        res["status"] = "rød"
        res["trin"].append((0, "opsætning", f"FEJL: {type(e).__name__}: {e}", 0))
        sig(f"[{navn}] OPSÆTNING FEJLEDE: {type(e).__name__}: {e}")
    finally:
        if klynge:
            klynge.stop()
    res["sekunder"] = time.time() - t0
    if res["status"] == "grøn" and ctx["ryd"] and not ctx["her"]:
        ryddet = []
        for del_ in ("tree", "venv", "pg"):
            sti = jobmappe / del_
            if sti.exists():
                ryddet.append(f"{del_} {mappe_mb(sti)} MB")
                shutil.rmtree(sti)
        res["ryddet"] = ", ".join(ryddet)
    return res


# ---------------------------------------------------------------- visning


def vis_liste(wf, valgte, afg, fuld):
    ci_koerer, db, grund = afg
    print(f"CI-jobs i {WORKFLOW} — på denne gren: {'CI kører' if ci_koerer else 'CI KØRER IKKE (kun docs/.md)'}; {grund}")
    print("  changes · hvilke jobs        lokalt: genberegnes af git diff origin/main...grenen (kalder GitHub-API i CI)")
    for navn, job in wf["jobs"].items():
        if navn in STYREJOBS:
            continue
        mark = "kører" if navn in valgte else "springes over"
        tj = " · services: " + ", ".join(f"{k} ({(v or {}).get('image', '?')})" for k, v in
                                          (job.get("services") or {}).items()) if job.get("services") else ""
        print(f"\n{navn} — {job.get('name', navn)}  [{mark}{tj}]")
        if job.get("services"):
            print("      lokalt: egen engangsklynge (initdb, ICU, UTC, egen port ≠ 5432); PG*-env tvinges dertil")
        for i, st in enumerate(job.get("steps", []), 1):
            tn = trin_navn(st)
            if "uses" in st:
                print(f"  {i:02d}  [{st['uses'].split('@')[0]}]  lokalt: {uses_note(st['uses'], st)}")
                continue
            script, noter = lokalt_script(st, "<PORT>", "<JOBTMP>")
            mærke = "  ← typetjek" if TYPECHECK_TRIN.search(tn) else ""
            linjer = [l for l in st["run"].strip().splitlines() if l.strip()]
            print(f"  {i:02d}  {tn}{mærke}")
            if fuld:
                for l in linjer:
                    print(f"        {l}")
            else:
                print(f"        {linjer[0].strip()[:110]}" + (f"  (+{len(linjer) - 1} linjer)" if len(linjer) > 1 else ""))
            for n in noter:
                print(f"        lokalt: {n}")


def vis_toerloeb(wf, valgte):
    for navn in valgte:
        job = wf["jobs"][navn]
        print(f"\n===== {navn} =====")
        for i, st in enumerate(job.get("steps", []), 1):
            if "uses" in st:
                print(f"--- {i:02d} [{st['uses']}] lokalt: {uses_note(st['uses'], st)}")
                continue
            script, noter = lokalt_script(st, "<PORT>", "<JOBTMP>")
            print(f"--- {i:02d} {trin_navn(st)}  if={st.get('if', '-')}  env={sorted((st.get('env') or {}).keys())}")
            print(script.rstrip())


def opsummer(resultater, koersel, maaler):
    print("\n================ RESULTAT ================")
    alle_groenne, overbelastet = True, []
    for r in resultater:
        alle_groenne &= r["status"] == "grøn"
        maks = maaler.maks(r["start"], r["start"] + r["sekunder"])
        r["belastning"] = {"maks": round(maks, 1), "kerner": maaler.kerner}
        print(f"{'GRØN' if r['status'] == 'grøn' else 'RØD '}  {r['job']}  ({r['sekunder'] / 60:.1f} min)"
              + (f"  ryddet: {r['ryddet']}" if r.get("ryddet") else ""))
        for (i, tn, st, _) in r["trin"]:
            if st.startswith("FEJL") or st == "afbrudt":
                print(f"      {i:02d} {st}  {tn}")
                log = Path(r["mappe"]) / "logs" / f"{i:02d}.log"
                if log.exists():
                    hale = log.read_text(errors="replace").splitlines()[-25:]
                    print("        │ " + "\n        │ ".join(hale))
                    print(f"        log: {log}")
        if r["status"] != "grøn":
            print(f"      bevaret til fejlsøgning: {r['mappe']}")
            print(f"      belastning under jobbet: maks {maks:.0f} på {maaler.kerner} kerner")
            if maks > maaler.kerner:
                overbelastet.append(r["job"])
                print("      → OVERBELASTET: timeouts og findBy-fejl i dette job er sandsynligvis miljø, ikke kode. "
                      f"Kør det igen alene (--jobs {r['job']}), når `uptime` viser under {maaler.kerner}, før du "
                      "retter noget — og hæv aldrig en testfrist for at få det grønt.")
    (koersel / "resultat.json").write_text(json.dumps(resultater, ensure_ascii=False, indent=1, default=str))
    print(f"\nKørselsmappe: {koersel}")
    print("ALLE GRØNNE" if alle_groenne else "MINDST ÉT JOB ER RØDT"
          + (f" (overbelastet maskine under {', '.join(overbelastet)})" if overbelastet else ""))
    return 0 if alle_groenne else 1


# ---------------------------------------------------------------- main


def tag_maskinlaas(mappe):
    """Én fuld kørsel ad gangen på maskinen: flere sessioner, der kører hele CI samtidig, overbelaster den og giver
    falske røde timeouts. Låsen slippes af kernen, når processen slutter, også ved SIGKILL."""
    mappe.mkdir(parents=True, exist_ok=True)
    fd = os.open(mappe / "ci-lokalt.lock", os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        hvem = os.pread(fd, 300, 0).decode(errors="replace").strip() or "ukendt"
        sig(f"Venter på en anden ci_lokalt-kørsel ({hvem}). Én ad gangen, så testenes tidsfrister holder …")
        fcntl.flock(fd, fcntl.LOCK_EX)
        sig("Låsen er fri — starter.")
    os.ftruncate(fd, 0)
    os.pwrite(fd, f"pid {os.getpid()} i {Path.cwd()}".encode(), 0)
    return fd


def koerselsrod():
    if os.environ.get("CI_LOKALT_DIR"):
        return Path(os.environ["CI_LOKALT_DIR"]), False
    if os.environ.get("CLAUDE_JOB_DIR"):
        return Path(os.environ["CLAUDE_JOB_DIR"]) / "tmp" / "ci-lokalt", True
    return Path(f"/tmp/claude-{os.getuid()}") / "ci-lokalt", True


def advarsler(wf, valgte):
    ud = []
    bash = shutil.which("bash") or "/bin/bash"
    v = kør([bash, "-c", "echo ${BASH_VERSINFO[0]}"], check=False).strip()
    if v and int(v) < 5:
        ud.append(f"bash {v} (CI: 5.x)")
    for navn in valgte:
        for st in wf["jobs"][navn].get("steps", []):
            w = st.get("with") or {}
            if st.get("uses", "").startswith("actions/setup-node") and shutil.which("node"):
                lok = kør(["node", "--version"]).strip().lstrip("v").split(".")[0]
                if lok != str(w.get("node-version")):
                    ud.append(f"node {lok} (CI: {w.get('node-version')})")
        for t in (wf["jobs"][navn].get("services") or {}).values():
            img = str((t or {}).get("image", ""))
            if img.startswith("postgres:") and shutil.which("postgres"):
                lok = re.search(r"(\d+)", kør(["postgres", "--version"])).group(1)
                if lok != img.split(":")[1].split(".")[0]:
                    ud.append(f"postgres {lok} (CI: {img})")
    return sorted(set(ud))


def typetjek(rod, wf):
    """Pre-push: kun typetjektrinene fra node-jobbet, på stedet, uden kopi og uden npm ci."""
    if not (rod / "node_modules").is_dir():
        print("ci_lokalt --typecheck: node_modules mangler — kør `npm ci` i roden først", file=sys.stderr)
        return 2
    # En worktree under .claude/worktrees/ ligger inde i hovedcheckoutet: mangler et workspace-link her, finder Node
    # stille hovedcheckoutets node_modules (en anden grens kode) og giver et falsk svar. Kræv alle links fra låsefilen.
    laas = json.loads((rod / "package-lock.json").read_text()).get("packages", {})
    mangler = [sti for sti, info in laas.items() if sti.startswith("node_modules/") and info.get("link")
               and not (rod / sti).exists()]
    if mangler:
        print("ci_lokalt --typecheck: node_modules passer ikke til package-lock.json (mangler "
              + ", ".join(m.split("node_modules/", 1)[1] for m in mangler) + ") — kør `npm ci` i roden først",
              file=sys.stderr)
        return 2
    job = wf["jobs"]["node"]
    trin = [(trin_navn(st), st["run"]) for st in job["steps"] if "run" in st and TYPECHECK_TRIN.search(trin_navn(st))]
    trin += TYPECHECK_EKSTRA
    env = grundmiljoe("")
    env.update({"PGHOST": "127.0.0.1", "PGPORT": str(fri_port())})
    fejl = []
    for tn, run in trin:
        if ".env" in run:
            raise Opsaetningsfejl(f"typetjektrinnet »{tn}« rører en .env-fil")
        print(f"── {tn}", flush=True)
        r = subprocess.run(["bash", "--noprofile", "--norc", "-e", "-c", run], cwd=rod, env=env)
        if r.returncode:
            fejl.append(tn)
    print(("TYPETJEK GRØNT: " if not fejl else "TYPETJEK RØDT: ") + (", ".join(fejl) or f"{len(trin)} trin"))
    return 1 if fejl else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0],
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--jobs", default="auto", help="auto (som CI på grenen) · alle · navn,navn")
    ap.add_argument("--ref", help="commit at teste (standard: arbejdstræets sporede ændringer, ellers HEAD)")
    ap.add_argument("--base", default="origin/main", help="sammenligningsgrundlag for changes-reglen")
    ap.add_argument("--liste", action="store_true", help="vis alle CI-trin og de lokale erstatninger")
    ap.add_argument("--fuld", action="store_true", help="med --liste: hver kommandolinje")
    ap.add_argument("--tørløb", "--dry-run", dest="toerloeb", action="store_true",
                    help="vis de omskrevne scripts for de valgte jobs uden at køre noget")
    ap.add_argument("--typecheck", action="store_true", help="kun typetjektrin, på stedet (pre-push)")
    ap.add_argument("--parallel", type=int, default=3, help="antal jobs ad gangen (standard 3)")
    ap.add_argument("--behold", action="store_true", help="ryd ikke grønne jobs' kopier og klynger")
    ap.add_argument("--strøm", dest="stroem", action="store_true", help="vis trinenes output direkte (kun ét job)")
    a = ap.parse_args()

    # En baggrundskørsel stoppes med SIGTERM/SIGHUP, ikke Ctrl-C: samme vej, så trin dræbes og klynger stoppes.
    def _som_afbrud(_signum, _frame):
        raise KeyboardInterrupt
    for s in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(s, _som_afbrud)

    try:
        rod = Path(kør(["git", "rev-parse", "--show-toplevel"]).strip())
        if a.typecheck:
            wf = indlaes_workflow((rod / WORKFLOW).read_text())
            return typetjek(rod, wf)
        sha = kør(["git", "rev-parse", "--verify", f"{a.ref}^{{commit}}"], cwd=rod).strip() if a.ref else (
            kør(["git", "stash", "create"], cwd=rod).strip() or kør(["git", "rev-parse", "HEAD"], cwd=rod).strip())
        origin_main = kør(["git", "rev-parse", "--verify", "--quiet", a.base], cwd=rod, check=False).strip()
        if not origin_main:
            raise Opsaetningsfejl(f"{a.base} findes ikke — kør `git fetch origin` først")
        wf = indlaes_workflow(kør(["git", "show", f"{sha}:{WORKFLOW}"], cwd=rod))
        tjek_understoettet(wf)
        afg = changes_afgoerelse(wf, aendrede_filer(rod, sha, a.base))
        ci_koerer, db, grund = afg
        alle = [n for n in wf["jobs"] if n not in STYREJOBS]
        if a.jobs == "alle":
            valgte = alle
        elif a.jobs == "auto":
            valgte = [n for n in alle if job_betingelse(wf["jobs"][n], db)] if ci_koerer else []
        else:
            valgte = [n.strip() for n in a.jobs.split(",") if n.strip()]
            ukendte = [n for n in valgte if n not in alle]
            if ukendte:
                raise Opsaetningsfejl(f"ukendte jobs {ukendte}; findes: {', '.join(alle)}")
        if a.liste:
            vis_liste(wf, valgte, afg, a.fuld)
            return 0
        if a.toerloeb:
            vis_toerloeb(wf, valgte)
            return 0
        if not valgte:
            print(f"CI ville ikke køre noget på denne gren ({grund}). Brug --jobs alle for at køre alligevel.")
            return 0

        usporede = kør(["git", "ls-files", "--others", "--exclude-standard"], cwd=rod).split("\n")
        usporede = [u for u in usporede if u]
        rodmappe, maa_rydde = koerselsrod()
        kid = dt.datetime.now().strftime("%Y%m%d-%H%M%S") + "-" + sha[:8]
        koersel = rodmappe / kid
        koersel.mkdir(parents=True)
        sokkelrod = Path(f"/tmp/claude-{os.getuid()}")
        print(f"ci_lokalt: {len(valgte)} jobs ({', '.join(valgte)}) på {sha[:12]}"
              f"{' (arbejdstræets ændringer)' if not a.ref else ''}; base {a.base}={origin_main[:12]}; {grund}")
        print(f"Kørselsmappe: {koersel}")
        for adv in advarsler(wf, valgte):
            print(f"ADVARSEL: lokal afvigelse fra CI: {adv}")
        try:
            laas = tag_maskinlaas(sokkelrod)  # noqa: F841 — holdes åben, til processen slutter
        except KeyboardInterrupt:
            print(f"AFBRUDT mens der blev ventet på låsen. Kørselsmappe: {koersel}")
            return 130
        maaler = Belastningsmaaler()
        if maaler.maalinger[0][1] > maaler.kerner:
            print(f"ADVARSEL: maskinen er allerede belastet (load {maaler.maalinger[0][1]:.0f} på {maaler.kerner} "
                  "kerner): tests med tidsfrister kan fejle af den grund alene. Vent evt., til `uptime` er lavere.")
        if usporede:
            print(f"ADVARSEL: {len(usporede)} usporede filer kommer IKKE med (heller ikke i CI) — `git add` dem først:")
            for u in usporede[:15]:
                print(f"    {u}")
        if not maa_rydde and not a.behold:
            print(f"(CI_LOKALT_DIR er sat: intet ryddes automatisk i {rodmappe})")
        ctx = {"rod": rod, "sha": sha, "origin_main": origin_main, "koersel": koersel, "id": kid,
               "sokkelrod": sokkelrod, "grundmiljoe": grundmiljoe(r_biblioteker()), "her": False,
               "trinfilter": None, "ryd": maa_rydde and not a.behold, "strøm": a.stroem and len(valgte) == 1}
        resultater, afbrudt = [], False
        with cf.ThreadPoolExecutor(max_workers=max(1, a.parallel)) as pool:
            fremtid = {pool.submit(koer_job, n, wf["jobs"][n], ctx): n for n in valgte}
            try:
                for f in cf.as_completed(fremtid):
                    r = f.result()
                    resultater.append(r)
                    sig(f"== {r['job']}: {r['status'].upper()} ({r['sekunder'] / 60:.1f} min)")
            except KeyboardInterrupt:
                afbrudt = True
                _stop.set()
                for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):  # et andet signal må ikke afbryde oprydningen
                    signal.signal(s, signal.SIG_IGN)
                for f in fremtid:
                    f.cancel()
                with _processer_laas:
                    for p in list(_processer):
                        dræb(p)
                sig("Afbrudt — venter på at jobbene stopper deres klynger …")
        maaler.stop()
        if afbrudt:
            print(f"AFBRUDT. Kørselsmappe: {koersel}")
            return 130
        resultater.sort(key=lambda r: valgte.index(r["job"]))
        return opsummer(resultater, koersel, maaler)
    except Opsaetningsfejl as e:
        print(f"ci_lokalt: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())

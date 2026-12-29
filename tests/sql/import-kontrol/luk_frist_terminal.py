#!/usr/bin/env python3
"""apply_reimport.R --luk-frist i en pseudoterminal mod en rigtig base (#883). Køres af tests/sql/test-luk-frist-terminal.sh: luk_frist_terminal.py <base>.

Basen har netop én udgivet import med åben frist. Alt, programmet læser og skriver, er det rigtige SQL i luk_frist.R; prøven holder det op mod sine egne opslag."""
import json
import os
import pty
import re
import select
import subprocess
import sys
import time
from pathlib import Path

ROD = Path(__file__).resolve().parents[3]
S = ROD / ".claude/skills/daa-extract/scripts"
BASE = sys.argv[1]
AKTOER = "11000000-0000-0000-0000-00000000ca03"
VAERT = os.environ["PGHOST"]
BRUGER = os.environ.get("PGUSER") or "postgres"
KODEORD = os.environ.get("PGPASSWORD") or "hemmeligt-kodeord-883"
MILJOE = os.environ | {"PGDATABASE": BASE, "PGUSER": BRUGER, "PGPASSWORD": KODEORD, "DAA_REIMPORT_ACTOR_ID": AKTOER}
SPOERGSMAAL = re.compile(r'Skriv "(\S+) (\d{4})" for at lukke fristen: ')


def kraev(ok, tekst):
    if not ok:
        raise AssertionError(tekst)


def psql(sql):
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", BASE, "-c", sql], capture_output=True, text=True)
    kraev(r.returncode == 0, f"psql: {r.stderr[-400:]}")
    return r.stdout.strip()


def koer(flag, svar=None, foer_spoergsmaal=None, frist=90):
    """Programmet i en pseudoterminal. `svar` får (nøgle, kode) fra spørgsmålet og giver det, der tastes; `foer_spoergsmaal` tastes med det samme."""
    pid, fd = pty.fork()
    if pid == 0:
        os.execvpe("Rscript", ["Rscript", "--no-environ", str(S / "apply_reimport.R"), *flag], MILJOE)
    if foer_spoergsmaal is not None:
        os.write(fd, foer_spoergsmaal.encode())
    ud, svaret, slut = b"", False, time.time() + frist
    while True:
        if time.time() > slut:
            os.kill(pid, 9)
            os.waitpid(pid, 0)
            raise AssertionError(f"programmet hænger: {ud.decode(errors='replace')}")
        if not select.select([fd], [], [], 0.2)[0]:
            continue
        try:
            stykke = os.read(fd, 4096)
        except OSError:
            break
        if not stykke:
            break
        ud += stykke
        fundet = SPOERGSMAAL.search(ud.decode(errors="replace"))
        if fundet and svar and not svaret:
            os.write(fd, svar(*fundet.groups()).encode())
            svaret = True
    status = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
    return status, ud.decode(errors="replace").replace("\r", "")


noegle = psql("SELECT import_key FROM private.creation_import WHERE status='publiceret' AND vindue_lukket_at IS NULL")
kraev(noegle and "\n" not in noegle, f"basen skal have netop én udgivet import med åben frist, ikke: {noegle!r}")
raekke = f"SELECT to_jsonb(i)::text FROM private.creation_import i WHERE import_key='{noegle}'"
foer = psql(raekke)
navn = psql(f"SELECT concat_ws(', ',nullif(s.titel,''),nullif(s.udgave,''),i.import_key) FROM private.creation_import i JOIN public.source s ON s.id=i.source_id WHERE i.import_key='{noegle}'")
personer = psql(f"""SELECT count(DISTINCT w.pk->>'id') FROM private.creation_import i JOIN private.creation_import_write w ON w.import_id=i.id
  WHERE i.import_key='{noegle}' AND w.tabel='person' AND w.op='INSERT'""")
kraev(int(personer) > 0, "importen har ingen oprettede personer, så antallet prøver intet")
maal = json.loads(subprocess.run(["psql", "-X", "-At", "-d", BASE, "-f", str(S / "maal.sql")], capture_output=True, text=True, check=True).stdout)
flag = ["--luk-frist", noegle, "--forventet-maal", json.dumps(maal)]


def vist(ud):
    """Det, redaktøren skal se før spørgsmålet, og det, der aldrig må stå der."""
    for linje in (f"Database:           {BASE} på {VAERT}", f"Import:             {navn}", f"Oprettede personer: {personer}", "kan derefter aldrig fortrydes"):
        kraev(linje in ud, f"mangler »{linje}« i udskriften:\n{ud}")
    kraev(re.search(r"Udgivet: +\d\d\.\d\d\.\d{4}", ud), f"ingen udgivelsesdag:\n{ud}")
    kraev(KODEORD not in ud and BRUGER not in ud, "bruger eller adgangskode står i udskriften")


def uaendret(navn_paa_proeve, status, ud):
    kraev(status == 1, f"{navn_paa_proeve}: exit {status}\n{ud}")
    kraev(psql(raekke) == foer, f"{navn_paa_proeve}: importen er ændret\n{ud}")
    print(f"OK {navn_paa_proeve}")


status, ud = koer(flag, svar=lambda n, k: "\n")
vist(ud)
uaendret("tomt svar", status, ud)

status, ud = koer(flag, svar=lambda n, k: f"{n} {(int(k) + 1) % 10000:04d}\n")
kraev("Svaret er ikke importnøglen og koden" in ud, ud)
uaendret("forkert kode", status, ud)

status, ud = koer(flag, foer_spoergsmaal=f"{noegle}\n")
kraev(SPOERGSMAAL.search(ud) and "Svaret er ikke importnøglen og koden" in ud, ud)
uaendret("svar tastet før spørgsmålet", status, ud)

status, ud = koer(["--luk-frist", noegle, "--forventet-maal", json.dumps(maal | {"base_oid": "1"})], foer_spoergsmaal=f"{noegle}\n")
kraev("KAEDE_MAAL_AFVIGER: Intet er forsøgt" in ud and not SPOERGSMAAL.search(ud), ud)
uaendret("forkert base", status, ud)

if VAERT.startswith("/"):
    status, ud = koer(["--luk-frist", noegle, "--lokal-kopi"], svar=lambda n, k: "\n")
    vist(ud)
    uaendret("lokal kopi", status, ud)
else:
    print("SPRUNGET lokal kopi: --lokal-kopi kræver en unix-socket")

status, ud = koer(flag, svar=lambda n, k: f"{n} {k}\n")
vist(ud)
kraev(status == 0 and "Fristen er lukket (redaktoer_valg)." in ud, f"rigtigt svar: exit {status}\n{ud}")
kraev(psql(f"SELECT status||' '||vindue_lukket_grund FROM private.creation_import WHERE import_key='{noegle}'") == "publiceret redaktoer_valg", "fristen er ikke lukket")
print("OK rigtigt svar")

status, ud = koer(flag)
kraev(status == 0 and "allerede lukket (redaktoer_valg)" in ud and not SPOERGSMAAL.search(ud), f"allerede lukket: exit {status}\n{ud}")
print("OK allerede lukket")

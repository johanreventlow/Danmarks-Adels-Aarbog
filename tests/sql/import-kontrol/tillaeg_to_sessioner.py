#!/usr/bin/env python3
"""Prøverne til tests/sql/test-tillaeg-to-sessioner.sh (#883 opgave 11b): importprogrammet og en redaktør på samme tid, i hver sin rigtige forbindelse.

Hver celle får sin egen kopi af en base med et opdigtet tillæg. En tredje forbindelse, styringen, holder portene (tillaeg-to-sessioner-stop.sql) og måler i
pg_locks og pg_stat_activity, hvem der venter på hvilken lås. Ingen celle bruger en fast pause som bevis: den venter på det, den skal se, og er RØD, når det
ikke kommer inden fristen. Programmet og redaktøren kører som rollen authenticated; superbrugeren bygger baserne, udsteder autorisationer og måler."""
from __future__ import annotations

import concurrent.futures
import hashlib
import json
import os
import queue
import re
import subprocess
import sys
import tempfile
import threading
import time
import traceback
from pathlib import Path

ROD = Path(__file__).resolve().parents[3]
S = ROD / ".claude/skills/daa-extract/scripts"
sys.path[:0] = [str(S), str(Path(__file__).resolve().parent)]
import build_import_manifest as bim  # noqa: E402
import tillaeg_pakke  # noqa: E402
import tillaeg_proxy  # noqa: E402

AKTOER = "11000000-0000-0000-0000-00000000ca03"
FAKTOR = float(os.environ.get("TILLAEG_TID_FAKTOR", "1"))
FRIST = 60 * FAKTOR   # hvor længe en celle højst venter på det, den skal se
STRAKS = 1.0 * FAKTOR  # »optaget« skal komme inden for et sekund
VENT = 1.2            # en målt ventetid; over deadlock_timeout (1 s), så serveren har ledt efter en ring
KILDE = 990061
E = dict(os.environ)
if E.get("TILLAEG_FEJLFORM"):   # serverens fejl i RPostgres 1.5.0's form, se filen
    E["R_PROFILE_USER"] = str(ROD / "tests/sql/import-kontrol/rpostgres-150.R")


class Roed(AssertionError):
    pass


def kraev(ok, tekst):
    if not ok:
        raise Roed(tekst)


def stopkode(ud):
    """Den kode, programmet selv stoppede med. Hvad der står bagefter, må ingen prøve hænge på: det er programmets forklaring og skifter med R-pakken."""
    m = re.search(r"^STOP (\w+)", ud, re.M)
    return m[1] if m else None


def psql(base, sql, **valg):
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", base, "-c", sql], env=E | {"PGOPTIONS": "-c lock_timeout=30s"}, capture_output=True, text=True, **valg)
    kraev(r.returncode == 0, f"psql: {r.stderr[-400:]}")
    return r.stdout.strip()


class Session:
    """En psql, der holdes åben. `send` venter ikke på svaret; `svar` gør, og giver (SQLSTATE, linjer, fejlens tekst)."""

    def __init__(self, base, navn, stop="", redaktoer=True):
        self.navn, self.nr, self.linjer, self.klar = navn, 0, queue.Queue(), {}
        self.fejl = tempfile.TemporaryFile("w+")
        self.p = subprocess.Popen(["psql", "-X", "-q", "-At", "-d", base], env=E | {"PGAPPNAME": navn}, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=self.fejl, text=True, bufsize=1)
        threading.Thread(target=self._laes, daemon=True).start()
        if redaktoer:
            kode, linjer, tekst = self.koer(f"SET ROLE authenticated; SET request.jwt.claim.sub='{AKTOER}'; SET app.test_stop='{stop}';\n"
                                            "SELECT current_user||' '||rolsuper||' '||public.current_rolle() FROM pg_roles WHERE rolname=current_user;")
            kraev(linjer[-1:] == ["authenticated false redaktion"], f"{navn}: forkert rolle {linjer} {tekst}")

    def _laes(self):
        for l in self.p.stdout:
            self.linjer.put(l.rstrip("\n"))
        self.linjer.put(None)

    def send(self, sql):
        self.nr += 1
        self.p.stdin.write(f"{sql}\n\\echo §{self.nr}§ :SQLSTATE :ERROR :LAST_ERROR_MESSAGE\n")
        self.p.stdin.flush()
        return self.nr

    def _hent(self, frist):
        while True:
            try:
                l = self.linjer.get(timeout=max(0.0, frist - time.monotonic()) or 0.001)
            except queue.Empty:
                return False
            kraev(l is not None, f"{self.navn}: forbindelsen lukkede")
            m = re.match(r"§(\d+)§ (\w{5}) (true|false) ?(.*)", l)
            if m:
                self.klar[int(m[1])] = (m[2], self.klar.pop("løs", []), m[4] if m[3] == "true" else "")
                return True
            self.klar.setdefault("løs", []).append(l)

    def faerdig(self, nr):
        while nr not in self.klar and self._hent(0):
            pass
        return nr in self.klar

    def svar(self, nr, sek=None):
        frist = time.monotonic() + (sek or FRIST)
        while nr not in self.klar:
            kraev(self._hent(frist) or time.monotonic() < frist, f"{self.navn} svarede ikke inden fristen")
        return self.klar[nr]

    def koer(self, sql, sek=None):
        return self.svar(self.send(sql), sek)

    def luk(self):
        if self.p.poll() is None:
            try:
                self.p.stdin.close()
                self.p.wait(10)
            except (OSError, subprocess.TimeoutExpired):
                self.p.kill()
                self.p.wait()


class Styring(Session):
    def __init__(self, base):
        super().__init__(base, "styring", redaktoer=False)

    def sql(self, sql):
        kode, linjer, tekst = self.koer(sql + ";")
        kraev(kode == "00000", f"styring: {tekst}")
        return linjer

    def luk_port(self, *navne):
        for n in navne:
            self.sql(f"SELECT pg_advisory_lock(883011,nr) FROM daa_teststop.punkt WHERE navn='{n}'")

    def aabn(self, *navne):
        for n in navne:
            kraev(self.sql(f"SELECT pg_advisory_unlock(883011,nr) FROM daa_teststop.punkt WHERE navn='{n}'") == ["t"], f"porten {n} var ikke lukket")

    def venter(self, hvem=None):
        """{hvem: (lås, sekunder, [på hvem])} lige nu."""
        ud = {}
        for l in self.sql("SELECT hvem||'|'||laas||'|'||coalesce(sek,0)||'|'||array_to_string(paa,',') FROM daa_teststop.venter"):
            h, laas, sek, paa = l.split("|")
            ud[h] = (laas, float(sek), [x for x in paa.split(",") if x])
        return ud.get(hvem) if hvem else ud

    def se(self, hvem, laas, paa, sek=0.0, stop=None):
        """Venter, til `hvem` har ventet mindst `sek` på låsen `laas`, som `paa` holder. Giver den målte ventetid."""
        frist, set_ = time.monotonic() + FRIST, None
        while time.monotonic() < frist:
            v = self.venter(hvem)
            if v and v[0] == laas and v[1] >= sek:
                kraev(paa in v[2], f"{hvem} venter på {laas}, men {v[2]} holder den, ikke {paa}")
                return v[1]
            set_ = v or set_
            kraev(not (stop and stop()), f"{hvem} blev færdig uden at vente på {laas} (sidst set: {set_})")
            time.sleep(0.02)
        raise Roed(f"{hvem} ventede ikke {sek} s på {laas} hos {paa}; sidst set: {set_}")

    def holder(self, hvem):
        return set(self.sql(f"SELECT DISTINCT laas FROM daa_teststop.holder WHERE hvem='{hvem}'"))


class Proxy(tillaeg_proxy.Proxy):
    """Også regler, der gælder den første sætning efter et lykket låsekald (`efter_laas`)."""

    def find_regel(self, sql):
        with self.laas:
            efter = len(self.log) > 1 and "red_tillaeg_laas" in self.log[-2]["sql"] and sql != "ROLLBACK"
            for r in self.regler:
                if r.get("efter_laas") and efter and not r.get("brugt"):
                    r["brugt"] = True
                    return r
        return super().find_regel(sql)


ROLLEPROEVE = ("SET jit=off; DO $r$ BEGIN IF current_user<>'authenticated' OR (SELECT rolsuper FROM pg_roles WHERE rolname=current_user) THEN "
               "RAISE EXCEPTION 'PROEVE_FORKERT_ROLLE'; END IF; END $r$")
BYG = threading.Lock()


class Celle:
    """En base, et tillæg, programmet bag en proxy, redaktøren og styringen."""

    def __init__(self, navn, skabelon, laas=None):
        self.navn, self.base, self.note = navn, f"{PRAEFIKS}_c_{navn}", []
        with BYG:
            subprocess.run(["createdb", "-T", f"{PRAEFIKS}_{skabelon}", self.base], env=E, check=True, capture_output=True)
        self.mappe = Path(tempfile.mkdtemp(prefix="c", dir=TMP))
        self.imp, ark = psql(self.base, "SELECT import_id||' '||ark::text FROM public.program_proeve").split(" ", 1)
        self.ark = json.loads(ark)
        (self.mappe / "ark.json").write_text(ark)
        self.kald = {l.split("|", 1)[0]: json.loads(l.split("|", 1)[1]) for l in psql(self.base, "SELECT celle||'|'||to_jsonb(k) FROM public.to_sessioner_kald k").splitlines()}
        (self.mappe / "maal.json").write_text(subprocess.run(["psql", "-X", "-At", "-d", self.base, "-f", str(S / "maal.sql")], env=E, capture_output=True, text=True, check=True).stdout)
        # Den udgivne skabelon er en kopi af en base, der allerede har den bevidste fejl.
        for fra, til in ([] if skabelon.endswith("_udgivet") else MUTATION) + (laas or []):
            self.ret_laas(fra, til)
        self.styring, self.sessioner, self.prog, self.proxy, self.ud, self.nr = Styring(self.base), [], None, None, [], 0

    def ret_laas(self, fra, til):
        if fra == ALLE:
            psql(self.base, f"DO $x$ BEGIN EXECUTE replace(pg_get_functiondef('public.red_tillaeg_laas'::regproc),'{ALLE}','{til}'); END $x$")
            return
        psql(self.base, f"SELECT daa_teststop.ret('public.red_tillaeg_laas',$fra${fra}$fra$,$til${til}$til$)")

    def redaktoer(self, celle, stop="", navn="redaktoer"):
        """Redaktørens forbindelse, efter at hun har hentet den sum, kaldet kræver, i sin egen forbindelse."""
        s = Session(self.base, navn, stop)
        self.sessioner.append(s)
        if self.kald.get(celle, {}).get("foer"):
            kode, _, tekst = s.koer(self.kald[celle]["foer"] + " \\gset")
            kraev(kode == "00000", f"{navn}: {tekst}")
        if celle == "K4":
            # En ny forbindelse åbner change_set, allerede når funktionens variabel af den type oprettes, og ville vente på P7 før P1a. API'ets forbindelser
            # genbruges, så funktionen er kaldt før; et kald med et ukendt sæt gør forbindelsen til en af dem.
            kode, _, tekst = s.koer("BEGIN; SELECT public.red_fortryd_change_set(-1);")
            kraev("findes ikke" in tekst and s.koer("ROLLBACK;")[0] == "00000", tekst)
        return s

    # --- programmet ---
    def pakke(self, formaal):
        self.nr += 1
        forslag = self.mappe / f"forslag-{self.nr}.json"
        r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-v", f"import_id={self.imp}", "-v", "maal=" + json.dumps(self.ark["maal"]), "-d", self.base,
                            "-f", str(S / "tillaeg_forslag.sql")], env=E, capture_output=True, text=True)
        kraev(r.returncode == 0, r.stderr[-400:])
        forslag.write_text(r.stdout)
        ud = self.mappe / f"pakke-{self.nr}"
        r = subprocess.run([sys.executable, str(S / "build_import_manifest.py"), "--tillaeg", str(self.mappe / "ark.json"), "--forslag", str(forslag), "--ud-mappe", str(ud),
                            *(["--fortryd"] if formaal == "fortryd" else [])], capture_output=True, text=True)
        kraev(r.returncode == 0, f"build_import_manifest.py: {r.stdout}{r.stderr}")
        return ud / "pakke.json"

    def autoriser(self, sti, preview=None):
        pakke = json.loads(sti.read_text())
        args = [x for m in pakke["manifester"] for x in (str(sti.parent / m["sti"]), m["preview_sha256"] or preview)]
        r = subprocess.run(["Rscript", "--no-environ", str(ROD / "tests/sql/import-kontrol/tillaeg_autoriser.R"), *args], capture_output=True, text=True,
                           env=E | {"PGDATABASE": self.base, "DAA_REIMPORT_ACTOR_ID": AKTOER})
        kraev(r.returncode == 0, f"tillaeg_autoriser.R: {r.stderr[-400:]}")
        klar = sti.with_name("klar.json")
        klar.write_text(bim.artifact_tekst(tillaeg_pakke.med_autorisationer(pakke, json.loads(r.stdout), preview)))
        return klar

    def _start(self, sti, *flag, vaert=None, miljoe=None):
        return subprocess.Popen(["Rscript", "--no-environ", str(S / "apply_reimport.R"), "--tillaeg", str(sti), "--pakke-sha256", hashlib.sha256(sti.read_bytes()).hexdigest(),
                                 "--forventet-maal", str(self.mappe / "maal.json"), *flag], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                env=E | {"PGDATABASE": self.base, "PGHOST": vaert or VAERT, "DAA_REIMPORT_ACTOR_ID": AKTOER, "PGAPPNAME": "program"} | (miljoe or {}))

    def klargoer(self, formaal="udgiv"):
        """Den endelige pakke. Kun basens ejer kan udstede autorisationer; fortrydelsens sum kommer fra dens egen prøvekørsel."""
        self.formaal, preview = formaal, None
        if formaal == "fortryd":
            p = self._start(self.pakke("fortryd"), "--dry-run", "--fortryd")
            ud = p.communicate(timeout=FRIST)[0]
            kraev(p.returncode == 0, f"fortrydelsens prøvekørsel: {ud}")
            preview = json.loads(ud[ud.index("{"):])["fortryd_preview_sha256"]
        self.klar = self.autoriser(self.pakke(formaal), preview)

    def start(self, regler=(), stop=""):
        """Programmet som authenticated bag proxyen. Rollen prøves i hver forbindelse, før programmet begynder."""
        rolle = [{"naar": "SET jit=off", "handling": "ret", "fra": "SET jit=off", "til": ROLLEPROEVE} for _ in range(3)]
        self.proxy = Proxy(Path(tempfile.mkdtemp(prefix="s", dir=os.environ.get("TILLAEG_SOCKET_MAPPE", "/tmp"))), VAERT, PORT, self.base, regler=list(regler) + rolle)
        self.prog = self._start(self.klar, "--apply", *(["--fortryd"] if self.formaal == "fortryd" else []), vaert=str(self.proxy.mappe),
                                miljoe={"PGOPTIONS": f"-c role=authenticated -c app.test_stop={stop}"})
        threading.Thread(target=lambda: self.ud.extend(iter(self.prog.stdout.readline, "")), daemon=True).start()

    def tekst(self):
        return "".join(self.ud)

    def slut(self):
        """Programmets udfald: exit-koden og teksten."""
        try:
            self.prog.wait(FRIST)
        except subprocess.TimeoutExpired:
            raise Roed(f"programmet blev ikke færdigt; venter: {self.styring.venter()}; {self.tekst()[-300:]}")
        frist = time.monotonic() + 5
        while self.prog.stdout and time.monotonic() < frist and not re.search(r"STOP |\n}\s*$", self.tekst()):
            time.sleep(0.02)
        kraev(any(r.get("brugt") for r in self.proxy.regler if r["handling"] == "ret"), "programmets rolle blev ikke prøvet")
        kraev(not self.proxy.fejl, f"en port svigtede: {self.proxy.fejl}")
        return self.prog.returncode, self.tekst()

    def laasekald(self, nr=0):
        return [l for l in self.proxy.log if "red_tillaeg_laas" in l["sql"]][nr]

    # --- basen ---
    def aftryk(self, uden=()):
        """Alle rækker i alle tabeller som ét tal pr. tabel; autorisationerne udstedes i deres egne transaktioner og holdes for sig."""
        t = psql(self.base, "SELECT n.nspname||'.'||quote_ident(c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private') AND c.relkind='r' ORDER BY 1").splitlines()
        return dict(l.split("|", 1) for l in psql(self.base, " UNION ALL ".join(f"SELECT '{x}|'||count(*)||'|'||coalesce(sum(hashtextextended(x::text,0)),0) FROM {x} x" for x in t if "reimport_authorization" not in x and x not in uden)).splitlines())

    def uroert(self, foer, hvad, uden=()):
        nu = self.aftryk(uden)
        foer = {k: v for k, v in foer.items() if k not in uden}
        kraev(foer == nu, f"{hvad}: rækker ændret i {sorted(k for k in foer if foer[k] != nu.get(k))}")

    def gemt(self, celle, ventet="t"):
        kraev(psql(self.base, self.kald[celle]["efter"]) == ventet, f"redaktørens værdi ({celle}) står ikke i basen" if ventet == "t" else f"redaktørens kald ({celle}) har skrevet")

    def status(self):
        return psql(self.base, f"SELECT status FROM private.creation_import WHERE id='{self.imp}'")

    def skrevet(self):
        """Tillæggets egne rækker, talt pr. tabel."""
        return psql(self.base, f"SELECT string_agg(tabel||op||n,' ' ORDER BY tabel,op) FROM (SELECT tabel,op,count(*) n FROM private.creation_import_write WHERE import_id='{self.imp}' GROUP BY 1,2) x")

    def hel(self):
        """Den gemte udgivelse eller fortrydelse er hel: status, og de samme rækker som en uforstyrret."""
        kraev(self.status() == ("publiceret" if self.formaal == "udgiv" else "fortrudt"), f"status er {self.status()}")
        kraev(self.skrevet() == HEL[self.skabelon_navn(), self.formaal], f"udgivelsen er ikke hel: {self.skrevet()}")

    def skabelon_navn(self):
        return "ingen" if self.ark["import_key"] == "to-ingen" else "to"

    def laasninger(self):
        """Antal gange serveren har brudt en ring (40P01) i basen. Tælleren er serverens egen: red_tillaeg_laas oversætter 40P01 til OPTAGET.
        En session melder sit tal, når den lukker, så alle andre skal være væk først."""
        for s in self.sessioner:
            s.luk()
        frist = time.monotonic() + 20
        while self.styring.sql("SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid() AND backend_type='client backend'") != ["0"]:
            kraev(time.monotonic() < frist, "en forbindelse blev ikke lukket")
            time.sleep(0.05)
        self.styring.sql("SELECT pg_stat_clear_snapshot()")
        return int(self.styring.sql("SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()")[0])

    def luk(self):
        if self.prog and self.prog.poll() is None:
            self.prog.kill()
            self.prog.wait()
        for s in [*self.sessioner, self.styring]:
            s.luk()
        if self.proxy:
            self.proxy.__exit__()

    def drop(self):
        subprocess.run(["dropdb", "--if-exists", "--force", self.base], env=E, check=True, capture_output=True)


# --- cellerne ---------------------------------------------------------------------------------------------------------
# Låsekaldets værn på 300 ms ville skjule en glemt NOWAIT: programmet ville vente kort og alligevel svare OPTAGET. I cellerne, hvor redaktøren er først,
# er værnet derfor hævet i testkopien, så enhver ventetid efter P0 ses. I »under«-cellerne, tabellaase og fortrydelse er låsekaldet uændret.
UDEN_VAERN = [("PERFORM set_config('lock_timeout','300ms',true);", "PERFORM set_config('lock_timeout','20s',true);")]
PORT2 = {"naar": "red_tillaeg_laas", "nr": 2, "handling": "sql", "sql": "SELECT daa_teststop.port('port_forsoeg2')"}
EFTER = {"efter_laas": True, "naar": "^$", "handling": "sql", "sql": "SELECT daa_teststop.port('port_laas')"}
COMMIT = {"naar": "^COMMIT$", "handling": "sql", "sql": "SELECT daa_teststop.port('port_commit')"}

# navn: (redaktørens kald, det sted hun standser (tomt: hun er færdig og har ikke gemt), låsen programmet stopper på, det næste forsøg)
# Sletningen af en person afvises (PURGE_BLOKERET), når der er en udstedt autorisation på en kilde, personen er knyttet til. `slet_foerst` sletter derfor
# en målperson, som endnu ikke er knyttet til kilden. En sletning, der tager P4 (`slet_vindue`), er altid af en knyttet person: hun får P4, ser
# autorisationen og stopper selv, og udgivelsen går igennem.
FOERST = {
    "k1_foerst": ("K1", "", "P7", "TILLAEG_GRUNDLAG_AENDRET"),
    "k2_foerst": ("K2", "", "P1a", "TILLAEG_GRUNDLAG_AENDRET"),
    "k3_foerst": ("K3", "", "P7", "TILLAEG_GRUNDLAG_AENDRET"),
    "k4_foerst": ("K4", "", "P1a", "TILLAEG_GRUNDLAG_AENDRET"),
    "k5_foerst": ("K5", "", "P2", "TILLAEG_GRUNDLAG_AENDRET"),
    "slet_foerst": ("slet", "", "P1a", "TILLAEG_MAAL_UGYLDIG"),
    "k2_vindue": ("K2", "change_set_foer", "P1a", "TILLAEG_GRUNDLAG_AENDRET"),
    "k3_vindue": ("K3", "ret_raekker", "P9", "TILLAEG_GRUNDLAG_AENDRET"),
    "sen_p1a": ("flyt", "change_set_efter", "P7", "TILLAEG_GRUNDLAG_AENDRET"),
    "biografi": ("biografi", "narrativ", "P6", "publiceret"),
    "slet_vindue": ("slet", "slet_p1a", "P1a", "publiceret"),
}
# navn: (kald, låsen hun venter på, hendes egne tilladte udfald, når programmet slipper)
UNDER = {
    "k1_under": ("K1", "P7", {""}), "k2_under": ("K2", "P1a", {""}), "k3_under": ("K3", "række", {"", "PAASTAND_DRIFT"}),
    "k4_under": ("K4", "P1a", {""}), "k5_under": ("K5", "P2", {""}),
    "slet_under": ("slet", "P1a", {"PURGE_LOCKSET_DRIFT", "PURGE_PREVIEW_AENDRET"}),
    "kildetekst_under": ("kildetekst", "P0", {"BOGTEKST_PREVIEW_AENDRET"}),
}


def optaget(c, slip, trin, foer, aabnet=None, uden=()):
    """Programmets første forsøg svarer straks OPTAGET <trin> og har intet skrevet. Venter det i stedet på en lås, slippes redaktøren, så ringen kan ses."""
    frist = time.monotonic() + FRIST
    while not (m := re.search(r"OPTAGET (\w+)", c.tekst())):
        v = c.styring.venter("program")
        if v and v[0] not in ("laas_p7",) and v[1] > 0.4:
            slip()
            # Er det en ring, bryder serveren den efter deadlock_timeout, og så ses den i tælleren.
            while c.styring.venter("program") and time.monotonic() < frist:
                time.sleep(0.1)
            raise Roed(f"programmet venter på {v[0]} hos {v[2]} i stedet for at svare optaget")
        kraev(c.prog.poll() is None, "programmet blev færdigt uden OPTAGET: " + (re.findall(r"STOP .*", c.tekst()) or ["udgivelsen blev gemt"])[0][:200])
        kraev(time.monotonic() < frist, "intet svar fra låsekaldet")
        time.sleep(0.01)
    l = c.laasekald()
    sek = l["svar"] - (aabnet or l["tid"])
    kraev(m[1] == trin, f"programmet stoppede på {m[1]}, ikke {trin}")
    kraev(sek < STRAKS, f"OPTAGET kom efter {sek:.2f} s")
    c.uroert(foer, "efter det optagne forsøg", uden)
    c.note.append(f"OPTAGET {trin} på {sek:.2f} s")


def naeste(c, ventet, foer):
    """Andet forsøg, efter at redaktøren har gemt."""
    c.styring.aabn("port_forsoeg2")
    kode, ud = c.slut()
    if ventet == "publiceret":
        kraev(kode == 0 and "FORSØG 2 af 3" in ud, ud[-500:])
        c.hel()
    else:
        kraev(kode == 1 and stopkode(ud) == ventet and "FORSØG 2 af 3" in ud and "FORSØG 3" not in ud, f"ventede {ventet}: {ud[-500:]}")
        c.uroert(foer, "efter andet forsøg")
    c.note.append(f"næste forsøg: {ventet}")


def celle_foerst(navn, laas=UDEN_VAERN):
    kald, stop, trin, slutning = FOERST[navn]
    c = Celle(navn, "to", laas)
    yield c
    if navn == "slet_foerst":
        psql(c.base, "SET session_replication_role=replica; DELETE FROM public.person_external_id WHERE person_id=-98001")
    c.klargoer()
    c.styring.luk_port("port_forsoeg2", *([stop] if stop else []))
    r = c.redaktoer(kald, stop)
    foer = c.aftryk()
    nr = r.send(f"BEGIN; {c.kald[kald]['sql']};")
    if stop:
        c.styring.se("redaktoer", stop, "styring")
        c.note.append(f"hun står i {stop}")
    else:
        kode, _, tekst = r.svar(nr)
        kraev(kode == "00000", f"redaktøren: {tekst}")
    kraev(("P7" in c.styring.holder("redaktoer")) == (not stop or stop == "change_set_efter"), "P7 er ikke fri i vinduet eller ikke holdt udenfor")
    c.start([PORT2])
    aaben = []

    def slip():
        if not aaben:
            aaben.append(1)
            if stop:
                c.styring.aabn(stop)
            aaben.append(r.send("COMMIT;"))
    optaget(c, slip, trin, foer)
    slip()
    kode, _, tekst = r.svar(nr)
    if navn == "slet_vindue":
        kraev(tekst.startswith("PURGE_BLOKERET: aaben_batch"), f"redaktøren: {kode} {tekst}")
        c.note.append("hun gik videre, så autorisationen og fik PURGE_BLOKERET")
    else:
        kraev(kode == "00000", f"redaktøren: {kode} {tekst}")
    kraev(r.svar(aaben[1])[0] == "00000", "COMMIT svigtede")
    c.gemt(kald, "f" if navn == "slet_vindue" else "t")
    naeste(c, slutning, c.aftryk())


def celle_k3_ventet():
    """Hun holder rækken og har ventet 0,8 s på P7, som udgivelsen lige har fået, når udgivelsen når til rækken."""
    c = Celle("k3_ventet", "to", UDEN_VAERN)
    yield c
    c.klargoer()
    c.styring.luk_port("port_forsoeg2", "ret_raekker", "laas_p7")
    r = c.redaktoer("K3", "ret_raekker")
    foer = c.aftryk()
    nr = r.send(f"BEGIN; {c.kald['K3']['sql']};")
    c.styring.se("redaktoer", "ret_raekker", "styring")
    c.start([PORT2], stop="laas_p7")
    c.styring.se("program", "laas_p7", "styring")
    c.styring.aabn("ret_raekker")
    sek = c.styring.se("redaktoer", "P7", "program", 0.8)
    aabnet, slutter = time.monotonic(), []
    c.styring.aabn("laas_p7")
    optaget(c, lambda: slutter or slutter.append(1), "P9", foer, aabnet)
    c.note.append(f"hun havde ventet {sek:.2f} s på P7")
    for n in (nr, r.send("COMMIT;")):
        kode, _, tekst = r.svar(n)
        kraev(kode == "00000", f"redaktøren: {kode} {tekst}")
    c.gemt("K3")
    naeste(c, "TILLAEG_GRUNDLAG_AENDRET", c.aftryk())


def celle_tre_parter():
    c = Celle("tre_parter", "to", UDEN_VAERN)
    yield c
    c.klargoer()
    c.styring.luk_port("port_forsoeg2", "change_set_efter", "tre_parter")
    r, i = c.redaktoer("flyt", "change_set_efter"), c.redaktoer("", "tre_parter", "anden import")
    foer = c.aftryk()
    ni = i.send(f"BEGIN; SELECT daa_teststop.anden_import({KILDE},'ar-uden');")
    c.styring.se("anden import", "tre_parter", "styring")
    nr = r.send(f"BEGIN; {c.kald['flyt']['sql']};")
    c.styring.se("redaktoer", "change_set_efter", "styring")
    c.styring.aabn("tre_parter")
    c.styring.se("anden import", "P7", "redaktoer")
    c.note.append("importen holder P2 og venter på P7 hos redaktøren")
    c.start([PORT2])
    slut = []

    def slip():
        if not slut:
            c.styring.aabn("change_set_efter")
            slut.extend((r.send("COMMIT;"), i.send("COMMIT;")))
    optaget(c, slip, "P2", foer, uden=("public.change_set",))  # importen står i kø til change_set, og en læser ville stille sig bag den
    slip()
    for s, numre in ((r, (nr, slut[0])), (i, (ni, slut[1]))):
        for n in numre:
            kode, _, tekst = s.svar(n)
            kraev(kode == "00000", f"{s.navn}: {kode} {tekst}")
    c.gemt("flyt")
    naeste(c, "TILLAEG_GRUNDLAG_AENDRET", c.aftryk())


def celle_kildetekst_foerst():
    """Udgivelsen venter på P0, til sletningen er gemt, og går så videre på det, der står i basen. Sletningen har dækket både forslaget og summen af det i
    den udstedte autorisation, så udgivelsen stopper ved autorisationen, før accept prøver værdiens sum."""
    c = Celle("kildetekst_foerst", "ingen", UDEN_VAERN)
    yield c
    c.klargoer()
    r = c.redaktoer("kildetekst")
    kode, _, tekst = r.koer(f"BEGIN; {c.kald['kildetekst']['sql']};")
    kraev(kode == "00000", f"redaktøren: {tekst}")
    c.start()
    sek = c.styring.se("program", "P0", "redaktoer", VENT, lambda: c.prog.poll() is not None)
    kraev(r.koer("COMMIT;")[0] == "00000", "sletningen blev ikke gemt")
    c.gemt("kildetekst")
    efter = c.aftryk()
    kode, ud = c.slut()
    kraev(kode == 1 and "OPTAGET" not in ud and stopkode(ud) == "REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED", ud[-500:])
    c.uroert(efter, "efter den stoppede udgivelse")
    kraev(c.status() != "publiceret" and psql(c.base, "SELECT count(*) FROM private.reimport_authorization a, jsonb_each(a.authorized_elements) e "
          "WHERE a.status='issued' AND e.key LIKE 'tillaeg:accept:%' AND e.value->>'value_sha256' ~ '^█+$'") == "1", "summen i den udstedte autorisation er ikke dækket")
    c.note.append(f"udgivelsen ventede {sek:.2f} s på P0; {stopkode(ud)}")


def celle_under(navn, formaal="udgiv", lang=False):
    """Udgivelsen eller fortrydelsen holdes lige efter låsekaldet. Redaktøren venter målt på dens lås; så gør programmet sit arbejde færdigt, mens hun
    venter. En sletning får enten låsen inden sine 5 s, eller (`lang`) holdes programmet før COMMIT, til hendes egen grænse stopper hende."""
    kald, laas, udfald = UNDER[navn]
    skab = "ingen" if kald == "kildetekst" else "to"
    if formaal == "fortryd" and kald == "slet":
        laas = "P0"  # efter udgivelsen er målpersonen koblet til en kildeperson i den mærkede kilde
    c = Celle(navn + ("_f" if formaal == "fortryd" else "") + ("_lang" if lang else ""), skab + ("_udgivet" if formaal == "fortryd" else ""))
    yield c
    c.klargoer(formaal)
    r = c.redaktoer(kald)
    slet = kald in ("slet", "kildetekst")
    kort = slet and not lang
    c.styring.luk_port("port_commit" if kort else "port_laas", *(["port_commit"] if lang else []))
    c.start([COMMIT, *([] if kort else [EFTER])])
    port = "port_commit" if kort else "port_laas"
    c.styring.se("psql", port, "styring", stop=lambda: c.prog.poll() is not None)
    mangler = {"P0", "P1a", "P1b", "P2", "P3", "P4", "P7", "P8"} - c.styring.holder("program")
    kraev(not mangler, f"programmet holder ikke {sorted(mangler)}")
    nr = r.send(f"BEGIN; {c.kald[kald]['sql']};")
    slut = r.send("COMMIT;")
    sek = c.styring.se("redaktoer", laas, "program", VENT, lambda: r.faerdig(nr))
    if not lang:
        c.styring.aabn(port)
        ventet = udfald
    else:
        c.styring.aabn("port_laas")
        c.styring.se("psql", "port_commit", "styring", stop=lambda: c.prog.poll() is not None)
        kode, _, tekst = r.svar(nr)
        kraev(kode == "55P03", f"sletningen gav {kode} {tekst}, ikke 55P03, mens programmet holdt låsen")
        c.styring.aabn("port_commit")
        ventet = {"55P03"}
    kode, _, tekst = r.svar(nr)
    faktisk = "" if kode == "00000" else kode if kode != "P0001" else re.match(r"\w+", tekst)[0]
    kraev(faktisk in ventet, f"redaktøren fik {kode} {tekst}")
    r.svar(slut)
    pkode, ud = c.slut()
    kraev(pkode == 0 and "OPTAGET" not in ud, ud[-500:])
    c.hel()
    c.gemt(kald, "f" if faktisk else "t")
    c.note.append(f"hun ventede {sek:.2f} s på {laas} og {'fik ' + faktisk if faktisk else 'lykkedes'}")


def celle_ude():
    """En redaktør uden for målet, midt i sin rettelse og med låste rækker, standser ikke udgivelsen."""
    c = Celle("uden_for_maalet", "to", UDEN_VAERN)
    yield c
    c.klargoer()
    c.styring.luk_port("ret_raekker")
    r = c.redaktoer("ude", "ret_raekker")
    nr = r.send(f"BEGIN; {c.kald['ude']['sql']};")
    c.styring.se("redaktoer", "ret_raekker", "styring")
    c.start()
    kode, ud = c.slut()
    kraev(kode == 0 and "FORSØG 2" not in ud and c.styring.venter("redaktoer")[0] == "ret_raekker", ud[-500:])
    c.hel()
    c.styring.aabn("ret_raekker")
    for n in (nr, r.send("COMMIT;")):
        kraev(r.svar(n)[0] == "00000", r.svar(n)[2])
    c.gemt("ude")
    c.note.append("hun holdt sine rækker, mens udgivelsen blev gemt i første forsøg")


def celle_glemt_laas():
    """En testkopi af accept-trinnet skriver i en række uden for målet, som ingen har låst for den. Redaktøren holder rækken og har ventet 0,8 s på P7.
    Kravet er, at programmet siger, at et trin blev afbrudt, og at samme pakke kan køres igen, at udgivelsen er helt væk, og at hun lykkes eller får en fejl,
    hun kan se. 40P01 er tilladt og skrives ud."""
    c = Celle("glemt_laas", "to")
    yield c
    psql(c.base, "SELECT daa_teststop.ret('private.tillaeg_trin_accept',$a$\nBEGIN\n$a$,$b$\nBEGIN\n  UPDATE public.assertion SET vaerdi_tekst='Glemt' WHERE id=-98053;\n$b$)")
    c.klargoer()
    c.styring.luk_port("ret_raekker", "port_laas")
    r = c.redaktoer("ude", "ret_raekker")
    foer = c.aftryk()
    nr = r.send(f"BEGIN; {c.kald['ude']['sql']};")
    slut = r.send("COMMIT;")
    c.styring.se("redaktoer", "ret_raekker", "styring")
    c.start([EFTER])
    c.styring.se("psql", "port_laas", "styring", stop=lambda: c.prog.poll() is not None)
    c.styring.aabn("ret_raekker")
    sek = c.styring.se("redaktoer", "P7", "program", 0.8)
    c.styring.aabn("port_laas")
    kode, ud = c.slut()
    kraev(kode == 1 and stopkode(ud) == "TILLAEG_TRIN_AFBRUDT", f"programmet svarede {kode} {stopkode(ud)}: {ud[-300:]}")
    rk, _, rt = r.svar(nr)
    r.svar(slut)
    kraev(rk == "00000" or rt, "redaktøren fik en tom fejl")
    kraev(psql(c.base, "SELECT count(*) FROM private.creation_import_godkendelse WHERE import_id='" + c.imp + "'") == "0" and c.status() == "delvist skrevet", "udgivelsen er ikke helt væk")
    if rk == "00000":
        c.gemt("ude")
    else:
        c.uroert(foer, "udgivelsen er ikke helt væk")
    c.tilladt_40p01 = True
    c.note.append(f"hun havde ventet {sek:.2f} s; programmet: {stopkode(ud)}; redaktøren: {'lykkedes' if rk == '00000' else rk + ' ' + rt[:60]}")


# --- tabellåsene ------------------------------------------------------------------------------------------------------
LAESE, SKRIVE = "ACCESS EXCLUSIVE", "SHARE"
TABELLER = {
    "private.source_persona_mention": (LAESE, "P9"), "private.source_mention": (LAESE, "P9"), "private.source_record_anchor_event": (LAESE, "P9"),
    "private.interpretation_promotion": (SKRIVE, "P9"), "private.source_persona_identity": (SKRIVE, "P9"), "private.source_persona_identity_event": (SKRIVE, "P9"),
    "private.koordinat_foraeldet": (SKRIVE, "P9"), "public.person": (SKRIVE, "P11"), "public.fact": (SKRIVE, "MAAL"), "public.assertion": (SKRIVE, "MAAL"),
    "public.conclusion": (SKRIVE, "MAAL"), "public.citation": (SKRIVE, "MAAL"), "public.slaegtsnavn_karantaene": (SKRIVE, "MAAL")}
LAASESAETNING = re.compile(r"LOCK TABLE\s+([\w.,\s]+?)\s+IN\s+([\w ]+?)\s+MODE(\s+NOWAIT)?;")


# Én lås af hver slags i låseformens orden; felterne fyldes ud fra tillægget.
ORDEN = {
    "P1": "PERFORM 1 FROM private.creation_import WHERE id='{imp}' FOR SHARE",
    "P1a": "PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))",
    "P1b": "PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-steder-struktur',0))",
    "P2": "PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'))",
    "P3": "PERFORM pg_advisory_xact_lock(hashtextextended('daa-narrative-record-contract',0))",
    "P4": "PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport-writer:{kilde}:pp-lille-b',0))",
    "P6": "PERFORM 1 FROM private.source_record WHERE source_id={kilde} ORDER BY id DESC LIMIT 1 FOR UPDATE",
    "P7": "LOCK TABLE public.change_set IN ACCESS SHARE MODE",
    "P8": "PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:{kilde}',0))",
    "P9": "PERFORM 1 FROM private.source_persona_identity i WHERE i.source_persona_id IN (SELECT id FROM private.source_persona WHERE source_id={kilde}) FOR SHARE",
    "P11": "PERFORM 1 FROM public.person WHERE id IN ({person}) FOR SHARE",
    "P12": "PERFORM 1 FROM public.family WHERE id IN ({familie}) FOR SHARE",
    "MAAL": "PERFORM 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id IN ({person}) FOR SHARE"}


def laaseorden(c, formaal, h, svar_af):
    """Den anden forbindelse tager låsene bagfra, én mere ad gangen. Låsekaldet skal hver gang stoppe på den nyeste, altså den første i ordenen: en lås,
    der mangler eller er flyttet bag en senere, giver et andet trin. Værnet er hævet, så en glemt NOWAIT viser sig som ventetid."""
    if not any("300ms" in til or "20s" in til for _, til in MUTATION):
        c.ret_laas("set_config('lock_timeout','300ms',true)", "set_config('lock_timeout','5s',true)")
    maal = f"$j${json.dumps(c.ark['maal'])}$j$::jsonb" if formaal == "udgiv" else f"private.tillaeg_fortryd_maal('{c.imp}')"
    person, familie = psql(c.base, f"SELECT array_to_string(personer,',')||' '||array_to_string(familier,',') FROM private.tillaeg_maalraekker({maal},'{{}}')").split(" ")
    # Persontrinnet har både en tabellås og rækker; den ene prøves i udgivelsen, den anden i fortrydelsen. Kroppen er den samme.
    laase = ORDEN | ({"P11": "LOCK TABLE public.person IN SHARE MODE"} if formaal == "udgiv" else {})
    ud = []
    h.koer("BEGIN;")
    for trin in reversed(ORDEN):
        sql = laase[trin].format(imp=c.imp, kilde=KILDE, person=person, familie=familie)
        kode, _, tekst = h.koer(f"DO $x$ BEGIN {sql}; {'IF NOT FOUND THEN RAISE no_data_found; END IF;' if 'FROM' in sql else ''} END $x$;")
        kraev(kode == "00000", f"{trin}: {tekst}")
        svar, sek = svar_af()
        d = re.search(r"DETAIL:\s+(\w+)", svar)
        ud.append((trin, None if "TILLAEG_LAAS_OPTAGET" in svar and d and d[1] == trin and sek < STRAKS else f"stoppede på {d and d[1]} efter {sek:.2f} s {'' if d else svar[:100]}"))
    h.koer("ROLLBACK;")
    return ud


def tabellaase():
    """Hver tabellås i red_tillaeg_laas mod en forbindelse, der KUN holder den tabel, i begge formål. Listen læses af funktionens krop. Bagefter fjernes
    tabellerne én ad gangen af en testkopi: så skal cellen blive rød, ellers prøver den ikke tabellåsen."""
    ok, orden, mangler, fejl = 0, 0, [], []
    for formaal, skabelon in (("udgiv", "to"), ("fortryd", "to_udgivet")):
        c = Celle(f"tabeller_{formaal}", skabelon)
        try:
            krop = psql(c.base, "SELECT pg_get_functiondef('public.red_tillaeg_laas'::regproc)")
            fundet = {t.strip(): (m[2], bool(m[3])) for m in LAASESAETNING.finditer(krop) for t in m[1].split(",")}
            kraev(all(nowait for _, nowait in fundet.values()), f"en tabellås mangler NOWAIT: {fundet}")
            fundet = {t: v for t, (v, _) in fundet.items() if t not in ("private.creation_import", "public.change_set")}
            kraev(set(fundet) == set(TABELLER), f"tabellåse uden egen celle eller celle uden lås: {sorted(set(fundet) ^ set(TABELLER))}")
            kraev(all((v == "ACCESS SHARE") == (TABELLER[t][0] == LAESE) for t, v in fundet.items()), f"en lås har skiftet art: {fundet}")
            arg = [f"'{c.imp}'", f"'{formaal}'", f"(SELECT jsonb_agg(jsonb_build_object('source_id',{KILDE},'profile_id',x)) FROM unnest(ARRAY['pp-lille-a','pp-lille-b']) x)"]
            arg += [f"$j${json.dumps(c.ark['maal'])}$j$", f"'{'a' * 64}'", f"$j${json.dumps(c.ark['tilstand'])}$j$"] if formaal == "udgiv" else ["NULL"] * 3
            r, h = c.redaktoer("", navn="program"), Session(c.base, "holder", redaktoer=False)
            c.sessioner.append(h)
            foer = c.aftryk()
            kald = f"\\set VERBOSITY verbose\nBEGIN; SELECT public.red_tillaeg_laas({','.join(arg)}) \\g /dev/null\nROLLBACK;"

            def svar_af(sql):
                r.fejl.seek(0, 2)
                sted, t = r.fejl.tell(), time.monotonic()
                r.koer(sql)
                sek = time.monotonic() - t
                r.fejl.seek(sted)
                return r.fejl.read(), sek

            def proev(tabel):
                """None, når cellen er grøn; ellers grunden."""
                art, trin = TABELLER[tabel]
                kraev(h.koer(f"BEGIN; LOCK TABLE {tabel} IN {art} MODE;")[0] == "00000", tabel)
                kraev({x for x in c.styring.holder("holder") if x.startswith("tabel ")} == {"tabel " + re.sub(r"^public\.", "", tabel)}, "holderen holder mere end sin tabel")
                svar, sek = svar_af(kald)
                h.koer("ROLLBACK;")
                if not re.search(r"55P03: TILLAEG_LAAS_OPTAGET", svar):
                    return "låsekaldet lykkedes" if not svar.strip() else svar.strip().splitlines()[0][:150]
                d = re.search(r"DETAIL:\s+(\w+)", svar)[1]
                return None if d == trin and sek < STRAKS else f"DETAIL {d} efter {sek:.2f} s"

            kraev("ERROR" not in (r.koer(kald) and (r.fejl.seek(0) or r.fejl.read())), "låsekaldet lykkes ikke uden en anden forbindelse")
            for t in TABELLER:
                grund = proev(t)
                ok += grund is None
                if grund:
                    fejl.append(f"{formaal} {t}: {grund}")
            for t in TABELLER:
                saetning = next(m for m in LAASESAETNING.finditer(krop) if t in [x.strip() for x in m[1].split(",")])
                rest = [x.strip() for x in saetning[1].split(",") if x.strip() != t]
                ny = f"LOCK TABLE {', '.join(rest)} IN {saetning[2]} MODE NOWAIT;" if rest else "NULL;"
                psql(c.base, krop.replace(saetning[0], ny))
                grund = proev(t)
                if grund is None:
                    mangler.append(f"{formaal} {t}")
                elif os.environ.get("TILLAEG_VIS"):
                    print(f"  uden tabellåsen på {t} ({formaal}): {grund}", flush=True)
            psql(c.base, krop)
            trin = laaseorden(c, formaal, h, lambda: svar_af(kald))
            orden += sum(g is None for _, g in trin)
            fejl += [f"{formaal} låseorden {t}: {g}" for t, g in trin if g]
            c.uroert(foer, formaal)
            kraev(c.laasninger() == 0, "40P01")
        finally:
            c.luk()
        c.drop()
    print(f"tabellaase uden hver sin tabel: {26 - len(mangler)}/26 blev røde{'; IKKE røde: ' + ', '.join(mangler) if mangler else ''}")
    kraev(not fejl and not mangler, "; ".join(fejl + mangler))
    print(f"OK tabellaase: {ok}/26")
    print(f"OK laaseorden: {orden}/{2 * len(ORDEN)}")


# --- bevidste fejl ----------------------------------------------------------------------------------------------------
# TILLAEG_MUTATION=<navn> lægger en fejl i red_tillaeg_laas i alle prøvens baser. Prøven skal blive rød. Tre pr. klasse af lås: låsen udeladt, ventende i
# stedet for straks, og flyttet i ordenen.
P0 = "    PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport:'||r.source_id||':'||r.profile_id,0));"
P1A = "  IF NOT pg_try_advisory_xact_lock(hashtextextended('daa-fortryd-slet',0)) THEN RAISE lock_not_available; END IF;"
P2 = "  IF NOT pg_try_advisory_xact_lock(hashtext('samme_som_mutation')) THEN RAISE lock_not_available; END IF;"
P4 = """    IF NOT pg_try_advisory_xact_lock(hashtextextended('daa-reimport-writer:'||r.source_id||':'||r.profile_id,0)) THEN
      RAISE lock_not_available;
    END IF;"""
P6 = """  PERFORM 1 FROM private.source_record s WHERE s.source_id=v_import.source_id
     OR s.id IN (SELECT record_id FROM private.import_narrativer(p_import_id,false)) ORDER BY s.id FOR UPDATE NOWAIT;"""
P7 = "  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE NOWAIT;"
IDENTITET = "  PERFORM 1 FROM private.source_persona_identity i WHERE i.source_persona_id=ANY(v_personaer) ORDER BY i.source_persona_id FOR UPDATE NOWAIT;"
PERSON = "  PERFORM 1 FROM public.person p WHERE p.id=ANY(v_maalraekker.personer) ORDER BY p.id FOR UPDATE NOWAIT;"
TABEL = "  LOCK TABLE public.person IN ROW EXCLUSIVE MODE NOWAIT;"


def _vent(t):
    return t.replace(" NOWAIT", "").replace("IF NOT pg_try_advisory", "PERFORM pg_advisory").replace(" THEN RAISE lock_not_available; END IF", "").replace(" THEN\n      RAISE lock_not_available;\n    END IF", "")


def _loekke(t, profiler):
    return (f"  FOR r IN SELECT * FROM jsonb_to_recordset({profiler}) p(source_id bigint,profile_id text) ORDER BY source_id, profile_id COLLATE \"C\" LOOP\n{t}\n  END LOOP;\n")


def _flyt(t, trin, foran, ny=None):
    """Låsen væk fra sit sted og ind foran trinnet `foran`, stadig med sit eget navn i DETAIL."""
    return [(t, "    NULL;"), (f"  v_trin:='{foran}';", f"  v_trin:='{trin}';\n{ny or t}\n  v_trin:='{foran}';")]


ALLE = " NOWAIT;"
MUTATIONER = {
    "p0_udeladt": [(P0, "    NULL;")], "p0_straks": [(P0, "    IF NOT pg_try_advisory_xact_lock(hashtextextended('daa-reimport:'||r.source_id||':'||r.profile_id,0)) THEN RAISE lock_not_available; END IF;")],
    "p0_flyttet": _flyt(P0, "P0", "P2", _loekke(P0, "v_alle_profiler")),
    "p1a_udeladt": [(P1A, "")], "p1a_vent": [(P1A, _vent(P1A))], "p1a_flyttet": _flyt(P1A, "P1a", "P8"),
    "p2_udeladt": [(P2, "")], "p2_vent": [(P2, _vent(P2))], "p2_flyttet": _flyt(P2, "P2", "P8"),
    "p4_udeladt": [(P4, "    NULL;")], "p4_vent": [(P4, _vent(P4))], "p4_flyttet": _flyt(P4, "P4", "P1a", _loekke(P4, "v_profiler")),
    "p6_udeladt": [(P6, "")], "p6_vent": [(P6, _vent(P6))], "p6_flyttet": _flyt(P6, "P6", "P8"),
    "p7_udeladt": [(P7, "")], "p7_vent": [(P7, _vent(P7))], "p7_flyttet": _flyt(P7, "P7", "P11"),
    "identitet_udeladt": [(IDENTITET, "")], "identitet_vent": [(IDENTITET, _vent(IDENTITET))], "identitet_flyttet": _flyt(IDENTITET, "P9", "P12"),
    "person_udeladt": [(PERSON, "")], "person_vent": [(PERSON, _vent(PERSON))], "person_flyttet": _flyt(PERSON, "P11", "MAAL"),
    "tabel_udeladt": [(TABEL, "")], "tabel_vent": [(TABEL, _vent(TABEL))], "tabel_flyttet": _flyt(TABEL, "P11", "MAAL"),
    # Engangsforsøgene, der viser, at vinduerne er farlige: de skal give 40P01. Se hovedet i test-tillaeg-to-sessioner.sh.
    "ring_raekker": [(P1A, P1A.replace("pg_try_advisory_xact_lock(", "pg_try_advisory_xact_lock_shared(")), (ALLE, ";")],
    "ring_sen_p1a": [(P7, _vent(P7))],
    "ring_biografi": _flyt(P6, "P6", "P8", _vent(P6)),
    "ring_sletning": [(P4, "    NULL;"), ("  v_trin:='P1a';", "  v_trin:='P4';\n" + _loekke(P4, "v_profiler") + "  v_trin:='P1a';"), (P1A, _vent(P1A))],
    "ring_tre_parter": [(P1A, _vent(P1A)), (P2, _vent(P2))],
}


# --- kørslen ----------------------------------------------------------------------------------------------------------
CELLER = {n: (lambda n=n: celle_foerst(n)) for n in FOERST}
CELLER |= {"kildetekst_foerst": celle_kildetekst_foerst, "k3_ventet": celle_k3_ventet, "tre_parter": celle_tre_parter}
CELLER |= {n: (lambda n=n: celle_under(n)) for n in UNDER}
LANGE = {n + "_lang": (lambda n=n: celle_under(n, lang=True)) for n in ("slet_under", "kildetekst_under")}
FORTRYD = {n + "_f": (lambda n=n: celle_under(n, "fortryd")) for n in UNDER} | {n + "_f_lang": (lambda n=n: celle_under(n, "fortryd", True)) for n in ("slet_under", "kildetekst_under")}
EKSTRA = {"uden_for_maalet": celle_ude, "glemt_laas": celle_glemt_laas}


def koer_celle(navn, lav):
    """(grøn, 40P01, tekst). En celle er en generator: den giver først sin Celle, så den kan ryddes op, hvad der end sker."""
    c, t = None, time.monotonic()
    try:
        g = lav()
        c = next(g)
        fejl = None
        try:
            next(g, None)
        except Exception as e:  # noqa: BLE001
            fejl = f"{e}" if isinstance(e, Roed) else traceback.format_exc()[-1200:]
            if c.prog and c.prog.poll() is None:
                c.styring.sql("SELECT pg_advisory_unlock_all()")
                try:
                    c.prog.wait(30)
                except subprocess.TimeoutExpired:
                    c.prog.kill()
                    c.prog.wait()
        try:
            n = c.laasninger()
        except Roed as e:
            n, fejl = 0, f"{fejl or ''}; {e}: {c.styring.sql('SELECT application_name,state,left(query,80) FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid()')}"
        if n and not getattr(c, "tilladt_40p01", False):
            fejl = f"{fejl + '; ' if fejl else ''}{n} x 40P01"
        c.luk()
        if not fejl:
            c.drop()
        return not fejl, n, f"{'OK ' if not fejl else 'RØD'} {navn} ({time.monotonic() - t:.0f} s, {n} x 40P01): {fejl or '; '.join(c.note)}"
    except Exception:  # noqa: BLE001
        if c:
            c.luk()
        return False, 0, f"RØD {navn}: {traceback.format_exc()[-1200:]}"


def taelleren_virker():
    """Serverens tæller af 40P01 skal kunne ses, ellers beviser et nul intet: to forbindelser låser hinanden fast med vilje."""
    c = Celle("kontrol", "to")
    try:
        a, b = c.redaktoer("", navn="a"), c.redaktoer("", navn="b")
        for s, n in ((a, 1), (b, 2)):
            s.koer(f"BEGIN; SELECT pg_advisory_xact_lock(7,{n});")
        na = a.send("SELECT pg_advisory_xact_lock(7,2);")
        c.styring.se("a", "advisory", "b")
        nb = b.send("SELECT pg_advisory_xact_lock(7,1);")
        frist = time.monotonic() + FRIST
        while not (a.faerdig(na) or b.faerdig(nb)):
            kraev(time.monotonic() < frist, "ringen blev ikke brudt")
            time.sleep(0.02)
        offer, vinder = (a, b) if a.faerdig(na) else (b, a)
        kraev(offer.svar(na if offer is a else nb)[0] == "40P01", "ingen fik 40P01")
        offer.koer("ROLLBACK;")
        kraev(vinder.svar(nb if offer is a else na)[0] == "00000" and c.laasninger() == 1, "serverens tæller viser ikke ringen")
    finally:
        c.luk()
    c.drop()


def reference():
    """En uforstyrret udgivelse og fortrydelse i hver skabelon: hvor mange rækker de skriver. Den udgivne base er skabelon for fortrydelserne."""
    def en(skab):
        c = Celle(f"ref_{skab}", skab)
        try:
            for f in ("udgiv", "fortryd"):
                c.klargoer(f)
                c.ud = []
                c.start()
                kode, ud = c.slut()
                kraev(kode == 0 and "FORSØG 2" not in ud, f"{skab} {f}: {ud[-500:]}")
                c.proxy.__exit__()
                HEL[skab, f] = c.skrevet()
                s = Session(c.base, "redaktoer")
                kode, linjer, tekst = s.koer(f"SELECT public.red_tillaeg_status('{c.imp}')->>'status';")
                s.luk()
                kraev(kode == "00000" and linjer == [c.status()], f"red_tillaeg_status som authenticated: {kode} {linjer} {tekst}")
                if f == "udgiv":
                    c.styring.luk()
                    with BYG:
                        subprocess.run(["createdb", "-T", c.base, f"{PRAEFIKS}_{skab}_udgivet"], env=E, check=True, capture_output=True)
                    c.styring = Styring(c.base)
            kraev(c.status() == "fortrudt", c.status())
        finally:
            c.luk()
        c.drop()
    with concurrent.futures.ThreadPoolExecutor(2) as p:
        list(p.map(en, ("to", "ingen")))


def main():
    valgt = sys.argv[3:]
    antal = int(os.environ.get("TILLAEG_SAMTIDIGE", "4"))
    alle = CELLER | LANGE | FORTRYD | EKSTRA
    kraev(set(valgt) <= set(alle) | {"tabellaase"}, f"ukendte celler: {sorted(set(valgt) - set(alle))}")
    t = time.monotonic()
    if MUTATION:
        print(f"BEVIDST FEJL: {os.environ['TILLAEG_MUTATION']}")
    taelleren_virker()
    reference()
    svar = {}
    with concurrent.futures.ThreadPoolExecutor(antal) as p:
        opgaver = {p.submit(koer_celle, n, f): n for n, f in alle.items() if not valgt or n in valgt}
        for o in concurrent.futures.as_completed(opgaver):
            svar[opgaver[o]] = o.result()
            print(o.result()[2], flush=True)
    tabel_ok = True
    if not valgt or "tabellaase" in valgt:
        try:
            tabellaase()
        except Exception as e:  # noqa: BLE001
            tabel_ok = False
            print(f"RØD tabellaase: {e if isinstance(e, Roed) else traceback.format_exc()}")

    def linje(navn, gruppe, tekst, lange=()):
        """En celle tæller kun som grøn, når også dens lange udgave er grøn."""
        koert = [n for n in gruppe if n in svar]
        groenne = sum(all(svar[m][0] for m in (n, *(x for x in lange if x.startswith(n) and x in svar))) for n in koert)
        if koert:
            print(f"{'OK' if groenne == len(koert) else 'RØD'} {navn}: {groenne}/{len(koert)}{tekst}")
    laas = sum(svar[n][1] for n in svar if n != "glemt_laas")
    linje("to_forbindelser", CELLER, f", {laas} x 40P01 i målet", LANGE)
    linje("fortrydelse", [n + "_f" for n in UNDER], "", [n for n in FORTRYD if n.endswith("_lang")])
    linje("uden for målet og glemt lås", EKSTRA, "")
    print(f"VARIGHED: {time.monotonic() - t:.0f} s, {antal} celler ad gangen")
    sys.exit(0 if tabel_ok and all(s[0] for s in svar.values()) else 1)


if __name__ == "__main__":
    PRAEFIKS, TMP = sys.argv[1], Path(sys.argv[2])
    VAERT, PORT = os.environ.get("PGHOST", ""), os.environ.get("PGPORT", "") or "5432"
    if not VAERT:
        VAERT = subprocess.run(["psql", "-X", "-At", "-d", "postgres", "-c", "SELECT split_part(current_setting('unix_socket_directories'),',',1)"], capture_output=True, text=True, check=True).stdout.strip()
    E |= {"PGHOST": VAERT, "PGPORT": PORT}
    MUTATION, HEL = MUTATIONER[os.environ["TILLAEG_MUTATION"]] if os.environ.get("TILLAEG_MUTATION") else [], {}
    main()

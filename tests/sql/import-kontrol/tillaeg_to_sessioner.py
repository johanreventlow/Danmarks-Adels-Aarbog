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
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import traceback
from collections import Counter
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
KLAR = {}   # (skabelon, formål): mappen med den pakke, der er autoriseret i skabelonen <skabelon>_<formål>


class Celle:
    """En base, et tillæg, programmet bag en proxy, redaktøren og styringen.

    Med `formaal` er basen en kopi af skabelonen, hvor pakken er bygget, autoriseret og for en fortrydelse også prøvekørt én gang for alle. En autorisation
    gælder én base ved navn og i 10 minutter fra udstedelsen. Kopien får derfor sit eget navn skrevet ind og en ny frist på en time, så en langsom maskine
    aldrig prøver en udløbet. Resten af autorisationen er, som den blev udstedt. Uden `formaal` skal cellen selv kalde klargoer()."""

    def __init__(self, navn, skabelon, laas=None, formaal=None):
        self.navn, self.base, self.note, noegle = navn, f"{PRAEFIKS}_c_{navn}", [], (skabelon, formaal)
        if formaal:
            skabelon += "_" + formaal
        with BYG:
            subprocess.run(["createdb", "-T", f"{PRAEFIKS}_{skabelon}", self.base], env=E, check=True, capture_output=True)
        self.mappe = Path(tempfile.mkdtemp(prefix="c", dir=TMP))
        self.imp, ark = psql(self.base, "SELECT import_id||' '||ark::text FROM public.program_proeve").split(" ", 1)
        self.ark = json.loads(ark)
        (self.mappe / "ark.json").write_text(ark)
        self.kald = {l.split("|", 1)[0]: json.loads(l.split("|", 1)[1]) for l in psql(self.base, "SELECT celle||'|'||to_jsonb(k) FROM public.to_sessioner_kald k").splitlines()}
        (self.mappe / "maal.json").write_text(subprocess.run(["psql", "-X", "-At", "-d", self.base, "-f", str(S / "maal.sql")], env=E, capture_output=True, text=True, check=True).stdout)
        # De klargjorte skabeloner er kopier af en base, der allerede har den bevidste fejl.
        for fra, til in ([] if formaal else MUTATION) + (laas or []):
            self.ret_laas(fra, til)
        self.styring, self.sessioner, self.prog, self.proxy, self.ud, self.nr = Styring(self.base), [], None, None, [], 0
        if formaal:
            self.formaal = formaal
            self.klar = Path(shutil.copytree(KLAR[noegle], self.mappe / "klar")) / "klar.json"
            psql(self.base, "UPDATE private.reimport_authorization SET expires_at=clock_timestamp()+interval '1 hour',database_identity="
                 "(database_identity::jsonb||jsonb_build_object('database_name',current_database()))::text WHERE status='issued'")

    def ret_laas(self, fra, til):
        if fra == ALLE:
            psql(self.base, f"DO $x$ BEGIN EXECUTE replace(pg_get_functiondef('public.red_tillaeg_laas'::regproc),'{ALLE}','{til}'); END $x$")
            return
        psql(self.base, f"SELECT daa_teststop.ret('public.red_tillaeg_laas',$fra${fra}$fra$,$til${til}$til$)")

    def redaktoer(self, celle, stop="", navn="redaktoer", kold=False):
        """Redaktørens forbindelse, efter at hun har hentet den sum, kaldet kræver, i sin egen forbindelse. `kold`: kaldet bliver forbindelsens første."""
        s = Session(self.base, navn, stop)
        self.sessioner.append(s)
        if self.kald.get(celle, {}).get("foer"):
            kode, _, tekst = s.koer(self.kald[celle]["foer"] + " \\gset")
            kraev(kode == "00000", f"{navn}: {tekst}")
        if celle == "K4" and not kold:
            # En ny forbindelse åbner change_set, allerede når funktionens variabel af den type oprettes, og venter på P7 før P1a (cellen k4_kold_under).
            # API'ets forbindelser genbruges, så funktionen er som regel kaldt før; et kald med et ukendt sæt gør forbindelsen til en af dem.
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
        """Den endelige pakke, bygget i cellens egen base. Kun basens ejer kan udstede autorisationer; fortrydelsens sum kommer fra dens egen prøvekørsel."""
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
        """Den gemte udgivelse eller fortrydelse er hel: status, og de samme rækker som en uforstyrret. En fortrydelse skriver kun en person, hvis visning den
        ændrer. Har et redaktørkald selv fjernet vielsens årstal hos en ægtefælle, er der derfor én personopdatering færre, og det er rigtigt; ingen celle
        bruger et sådant kald (red_set_familie_konfidens og red_slet_familie_link gør det)."""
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
# er værnet derfor hævet i testkopien, så enhver ventetid efter P0 ses. I »under«-cellerne og fortrydelserne er låsekaldet uændret.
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
    "k4_under": ("K4", "P1a", {""}), "k4_kold_under": ("K4", "P7", {""}), "k5_under": ("K5", "P2", {""}),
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
    c = Celle(navn, "to", laas, None if navn == "slet_foerst" else "udgiv")
    yield c
    if navn == "slet_foerst":   # cellen ændrer selv grundlaget og skal have sin egen pakke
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
    c = Celle("k3_ventet", "to", UDEN_VAERN, "udgiv")
    yield c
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
    c = Celle("tre_parter", "to", UDEN_VAERN, "udgiv")
    yield c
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
    c = Celle("kildetekst_foerst", "ingen", UDEN_VAERN, "udgiv")
    yield c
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


def celle_grundlag_raekke():
    """En anden forbindelse er ved at ændre den import, tillægget bygger på. Udgivelsen svarer straks OPTAGET P1 og går igennem, når den er færdig."""
    c = Celle("grundlag_raekke", "ingen", UDEN_VAERN, "udgiv")
    yield c
    c.styring.luk_port("port_forsoeg2")
    h = Session(c.base, "holder", redaktoer=False)
    c.sessioner.append(h)
    foer = c.aftryk()
    kode, linjer, tekst = h.koer("BEGIN; SELECT import_key FROM private.creation_import g WHERE g.import_key=(SELECT private.import_tillaeg_config(import_id)->>'grundlag' "
                                 "FROM public.program_proeve) FOR NO KEY UPDATE;")
    kraev(kode == "00000" and linjer == ["person-970"], f"grundlagets række: {kode} {linjer} {tekst}")
    c.start([PORT2])
    optaget(c, lambda: h.send("COMMIT;"), "P1", foer)
    h.koer("COMMIT;")
    naeste(c, "publiceret", foer)


def celle_grundlag_p0():
    """En anden import arbejder med grundlagets profil. Udgivelsen venter på P0 og går igennem i samme forsøg, når låsen slippes."""
    c = Celle("grundlag_p0", "ingen", UDEN_VAERN, "udgiv")
    yield c
    h = Session(c.base, "holder", redaktoer=False)
    c.sessioner.append(h)
    kode, linjer, tekst = h.koer(f"BEGIN; SELECT p->>'profile_id'||pg_advisory_xact_lock(hashtextextended('daa-reimport:{KILDE}:'||(p->>'profile_id'),0)) "
                                 "FROM private.creation_import, jsonb_array_elements(profiles) p WHERE import_key='person-970';")
    kraev(kode == "00000" and linjer and linjer[0] not in json.dumps(json.loads(c.klar.read_text())), f"grundlagets profil er også pakkens: {kode} {linjer} {tekst}")
    c.start()
    sek = c.styring.se("program", "P0", "holder", VENT, lambda: c.prog.poll() is not None)
    h.koer("COMMIT;")
    kode, ud = c.slut()
    kraev(kode == 0 and "FORSØG 2" not in ud, ud[-500:])
    c.hel()
    c.note.append(f"udgivelsen ventede {sek:.2f} s på P0 for {linjer[0]} og blev gemt i første forsøg")


def celle_under(navn, formaal="udgiv", lang=False):
    """Udgivelsen eller fortrydelsen holdes lige efter låsekaldet. Redaktøren venter målt på dens lås; så gør programmet sit arbejde færdigt, mens hun
    venter. En sletning får enten låsen inden sine 5 s, eller (`lang`) holdes programmet før COMMIT, til hendes egen grænse stopper hende."""
    kald, laas, udfald = UNDER[navn]
    skab = "ingen" if kald == "kildetekst" else "to"
    if formaal == "fortryd" and kald == "slet":
        laas = "P0"  # efter udgivelsen er målpersonen koblet til en kildeperson i den mærkede kilde
    c = Celle(navn + ("_f" if formaal == "fortryd" else "") + ("_lang" if lang else ""), skab, formaal=formaal)
    yield c
    r = c.redaktoer(kald, kold="kold" in navn)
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
    c = Celle("uden_for_maalet", "to", UDEN_VAERN, "udgiv")
    yield c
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
    """En testkopi af accept-trinnet skriver i en række uden for målet, som ingen har låst for den. Redaktøren holder rækken og har ventet 1,2 s på P7.
    Kravet er, at programmet siger, at et trin blev afbrudt, og at samme pakke kan køres igen, at udgivelsen er helt væk, og at hun lykkes eller får en fejl,
    hun kan se. 40P01 er tilladt og skrives ud."""
    c = Celle("glemt_laas", "to", formaal="udgiv")
    yield c
    psql(c.base, "SELECT daa_teststop.ret('private.tillaeg_trin_accept',$a$\nBEGIN\n$a$,$b$\nBEGIN\n  UPDATE public.assertion SET vaerdi_tekst='Glemt' WHERE id=-98053;\n$b$)")
    c.styring.luk_port("ret_raekker", "port_laas")
    r = c.redaktoer("ude", "ret_raekker")
    foer = c.aftryk()
    nr = r.send(f"BEGIN; {c.kald['ude']['sql']};")
    slut = r.send("COMMIT;")
    c.styring.se("redaktoer", "ret_raekker", "styring")
    c.start([EFTER])
    c.styring.se("psql", "port_laas", "styring", stop=lambda: c.prog.poll() is not None)
    c.styring.aabn("ret_raekker")
    sek = c.styring.se("redaktoer", "P7", "program", 1.2)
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


# --- låsekaldet, lås for lås ------------------------------------------------------------------------------------------
# Redaktørernes kald når kun nogle af låsene i red_tillaeg_laas. Her kaldes funktionen direkte, mens en anden forbindelse holder én lås ad gangen: hver
# tabel, hver række, hver advisory-lås og til sidst ordenen. Listerne nedenfor skal svare til de låse, der står i funktionens krop. En ny lås uden en linje
# her gør prøven rød, og en linje uden en række at holde gør den også rød, for så lykkes kaldet.
LAESE, SKRIVE = "ACCESS EXCLUSIVE", "SHARE"
TABELLER = {
    "private.source_persona_mention": (LAESE, "P9"), "private.source_mention": (LAESE, "P9"), "private.source_record_anchor_event": (LAESE, "P9"),
    "private.interpretation_promotion": (SKRIVE, "P9"), "private.source_persona_identity": (SKRIVE, "P9"), "private.source_persona_identity_event": (SKRIVE, "P9"),
    "private.koordinat_foraeldet": (SKRIVE, "P9"), "public.person": (SKRIVE, "P11"), "public.fact": (SKRIVE, "MAAL"), "public.assertion": (SKRIVE, "MAAL"),
    "public.conclusion": (SKRIVE, "MAAL"), "public.citation": (SKRIVE, "MAAL"), "public.slaegtsnavn_karantaene": (SKRIVE, "MAAL")}
LAASESAETNING = re.compile(r"LOCK TABLE\s+([\w.,\s]+?)\s+IN\s+([\w ]+?)\s+MODE(\s+NOWAIT)?;")

# Rækkelåsene pr. trin og styrke. Grundlagets række og dets profil findes kun i skabelonen `ingen`; `to` har intet grundlag.
RAEKKER = {
    ("P6", "UPDATE"): "private.source_record",
    ("P9", "UPDATE"): "private.source_persona private.source_persona_identity private.source_persona_identity_event private.source_record_placement "
                      "private.source_record_placement_decision private.source_persona_placement private.source_persona_placement_decision private.interpretation "
                      "private.interpretation_observation private.interpretation_party private.interpretation_promotion private.interpretation_promotion_rule_line "
                      "private.interpretation_promotion_rule",
    ("P9", "KEY SHARE"): "private.interpretation_predicate",
    ("P11", "UPDATE"): "public.person", ("P12", "UPDATE"): "public.family public.family_member", ("P13", "UPDATE"): "private.creation_import_udskudt",
    ("MAAL", "UPDATE"): "public.fact public.assertion public.conclusion public.citation public.relation public.estate public.organisation public.place public.source "
                        "public.slaegtsnavn_karantaene public.person_external_id public.person_lineage_membership public.person_slaegt_membership public.fact_stedform "
                        "public.place_navneform private.reimport_authorization private.reimport_batch",
    ("MAAL", "KEY SHARE"): "private.source_observation private.source_record_occurrence private.extraction_run private.creation_import_godkendelse "
                           "private.reimport_writer_profile"}
RAEKKER = [(trin, t, styrke, "true") for (trin, styrke), tabeller in RAEKKER.items() for t in tabeller.split()]
EGEN, GRUNDLAG = ("P1", "private.creation_import", "UPDATE", "id='{imp}'"), ("P1", "private.creation_import", "SHARE", "import_key='person-970'")
# Kun fortrydelsen låser hændelserne, og før den første udgivelse har tillægget ingen godkendelse; der er det grundlagets, der låses.
KUN_FORTRYD = {"private.source_persona_identity_event", "private.creation_import_godkendelse"}
RAEKKELAAS = re.compile(r"(?:PERFORM 1|SELECT \* INTO \w+) FROM ([\w.]+)\s[^;]*?(\sFOR (NO KEY UPDATE|UPDATE|KEY SHARE|SHARE)( NOWAIT)?);")
# Den svageste lås, der stadig strider mod funktionens: er funktionens lås blevet svagere, går kaldet forbi.
SVAGEST = {"UPDATE": "KEY SHARE", "SHARE": "NO KEY UPDATE", "KEY SHARE": "UPDATE"}

ADVISORY = {  # trin: [(funktionen i kroppen, nøglens begyndelse)]
    "P0": [("pg_advisory_xact_lock", "daa-reimport:")], "P1a": [("pg_try_advisory_xact_lock", "daa-fortryd-slet")],
    "P1b": [("pg_try_advisory_xact_lock", "daa-steder-struktur")], "P2": [("pg_try_advisory_xact_lock", "samme_som_mutation")],
    "P3": [("pg_try_advisory_xact_lock_shared", "daa-narrative-record-contract")], "P4": [("pg_try_advisory_xact_lock", "daa-reimport-writer:")],
    "P8": [("pg_try_advisory_xact_lock", "daa-identity-candidates:"), ("pg_try_advisory_xact_lock_shared", "daa-identity-candidates:")]}
VAERN = "  END LOOP;\n  PERFORM set_config('lock_timeout','300ms',true);\n\n  v_trin:='P1';"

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
    "P13": "PERFORM 1 FROM private.creation_import_udskudt WHERE import_id='{imp}' FOR SHARE",
    "MAAL": "PERFORM 1 FROM public.fact WHERE subjekt_type='person' AND subjekt_id IN ({person}) FOR SHARE"}


def laase_i_kroppen(krop):
    """Funktionens egne låse: (tabellåse, rækkelåse, advisory-låse), hver med sit trin. Et låseord, som ingen af de tre genkender, er en fejl."""
    krop = re.sub(r"--[^\n]*", "", krop)
    trin = [(m.start(), m[1]) for m in re.finditer(r"v_trin:='(\w+)'", krop)]

    def i(m):
        return [t for sted, t in trin if sted < m.start()][-1]
    tabeller = [(i(m), t.strip(), m[2], bool(m[3])) for m in LAASESAETNING.finditer(krop) for t in m[1].split(",")]
    raekker = [(i(m), m[1], m[3], bool(m[4])) for m in RAEKKELAAS.finditer(krop)]
    advisory = [(i(m), m[1], m[2]) for m in re.finditer(r"(pg_\w*advisory\w*)\(\s*hash\w+\('([^']+)'", krop)]
    for ord_, fundet in ((r"\bLOCK TABLE\b", len(LAASESAETNING.findall(krop))), (r"\bFOR (?:NO KEY UPDATE|UPDATE|KEY SHARE|SHARE)\b", len(raekker)),
                         (r"\bpg_\w*advisory\w*\(", len(advisory))):
        kraev(len(re.findall(ord_, krop)) == fundet, f"red_tillaeg_laas har en lås, prøven ikke kan læse ({ord_})")
    return tabeller, raekker, advisory


def forskel(hvad, fundet, ventet):
    f, v = Counter(fundet), Counter(ventet)
    return [f"{hvad} uden egen prøve: {x}" for x in (f - v).elements()] + [f"{hvad} mangler i red_tillaeg_laas: {x}" for x in (v - f).elements()]


class Laasekald:
    """red_tillaeg_laas kaldt direkte som authenticated, mens `holder` har den ene lås, der prøves."""

    def __init__(self, formaal, skabelon):
        self.formaal, self.hvor = formaal, f"{formaal}{'' if skabelon == 'to' else ', tillæg med grundlag'}"
        self.c = c = Celle(f"laase_{skabelon}_{formaal}", skabelon, formaal=formaal)
        self.fejl, self.taelling = [], Counter()
        if skabelon == "to":
            r = subprocess.run(["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-v", f"imp={c.imp}", "-v", f"formaal={formaal}", "-d", c.base, "-f",
                                str(ROD / "tests/sql/import-kontrol/tillaeg-to-sessioner-laase.sql")], env=E, capture_output=True, text=True)
            kraev(r.returncode == 0, f"låseprøvens rækker: {r.stderr[-400:]}")
            c.ark = json.loads(psql(c.base, "SELECT ark FROM public.program_proeve"))
        self.krop = psql(c.base, "SELECT pg_get_functiondef('public.red_tillaeg_laas'::regproc)")
        self.profiler = psql(c.base, f"SELECT p->>'profile_id' FROM private.creation_import, jsonb_array_elements(profiles) p WHERE id='{c.imp}' ORDER BY 1").splitlines()
        arg = [f"'{c.imp}'", f"'{formaal}'", f"$j${json.dumps([{'source_id': KILDE, 'profile_id': p} for p in self.profiler])}$j$"]
        arg += [f"$j${json.dumps(c.ark['maal'])}$j$", f"'{'a' * 64}'", f"$j${json.dumps(c.ark['tilstand'])}$j$"] if formaal == "udgiv" else ["NULL"] * 3
        self.r, self.h = c.redaktoer("", navn="program"), Session(c.base, "holder", redaktoer=False)
        c.sessioner.append(self.h)
        self.kald = f"\\set VERBOSITY verbose\nBEGIN; SELECT public.red_tillaeg_laas({','.join(arg)}) \\g /dev/null\nROLLBACK;"

    def svar(self, mens=None):
        """(låsekaldets fejltekst, sekunder). `mens` køres, mens kaldet er i gang."""
        self.r.fejl.seek(0, 2)
        sted, t = self.r.fejl.tell(), time.monotonic()
        nr = self.r.send(self.kald)
        if mens:
            mens(nr)
        self.r.svar(nr)
        sek = time.monotonic() - t
        self.r.fejl.seek(sted)
        return self.r.fejl.read(), sek

    def hold(self, sql):
        kode, _, tekst = self.h.koer(f"BEGIN; DO $x$ BEGIN {sql}; {'IF NOT FOUND THEN RAISE no_data_found; END IF;' if ' FROM ' in sql else ''} END $x$;")
        if kode != "00000":
            self.h.koer("ROLLBACK;")
        kraev(kode == "00000", f"{sql[:90]}: ingen række at holde: {kode} {tekst}" if kode == "P0002" else f"{sql[:90]}: {tekst}")

    def optaget(self, sql, trin):
        """None, når kaldet straks svarer OPTAGET <trin>, mens den anden forbindelse holder låsen; ellers grunden."""
        self.hold(sql)
        svar, sek = self.svar()
        self.h.koer("ROLLBACK;")
        if not re.search(r"55P03: TILLAEG_LAAS_OPTAGET", svar):
            return "låsekaldet lykkedes" if not svar.strip() else svar.strip().splitlines()[0][:150]
        d = re.search(r"DETAIL:\s+(\w+)", svar)
        return None if d and d[1] == trin and sek < STRAKS else f"DETAIL {d and d[1]} efter {sek:.2f} s"

    def forbi(self, sql):
        """None, når kaldet lykkes, mens den anden forbindelse holder en lås, det kan leve sammen med."""
        self.hold(sql)
        svar, sek = self.svar()
        self.h.koer("ROLLBACK;")
        return None if not svar.strip() and sek < STRAKS else f"skulle være gået forbi: {' '.join(svar.split())[:150]} efter {sek:.2f} s"

    def venter(self, sql, trin):
        """None, når kaldet venter på låsen uden at holde andet, som en anden kan stå og vente på, og lykkes, så snart den slippes."""
        grund = []

        def mens(nr):
            try:
                self.c.styring.se("program", trin, "holder", stop=lambda: self.r.faerdig(nr))
                andre = self.c.styring.sql(f"SELECT DISTINCT laas||' '||mode FROM daa_teststop.holder WHERE hvem='program' AND laas NOT IN ('{trin}','virtualxid') "
                                           "AND mode<>'AccessShareLock'")
                kraev(not andre, f"kaldet venter på {trin} og holder imens {andre}")
            except Roed as e:
                grund.append(str(e))
            self.h.koer("ROLLBACK;")
        self.hold(sql)
        svar, _ = self.svar(mens)
        return grund[0] if grund else " ".join(svar.split())[:150] or None

    def noter(self, slags, hvad, grund):
        self.taelling[slags, grund is None] += 1
        if grund:
            self.fejl.append(f"{self.hvor}, {slags} {hvad}: {grund}")

    # --- de fire prøver ---
    def lister(self):
        tabeller, raekker, advisory = laase_i_kroppen(self.krop)
        ventet = [(trin, t, "ACCESS SHARE" if art == LAESE else "ROW EXCLUSIVE", True) for t, (art, trin) in TABELLER.items()]
        self.fejl += forskel("tabellås", tabeller, [*ventet, ("P1", "private.creation_import", "ROW SHARE", True), ("P7", "public.change_set", "ACCESS EXCLUSIVE", True)])
        self.fejl += forskel("rækkelås", raekker, [(trin, t, styrke, True) for trin, t, styrke, _ in [*RAEKKER, EGEN, GRUNDLAG]])
        self.fejl += forskel("advisory-lås", advisory, [(trin, *x) for trin, l in ADVISORY.items() for x in l])
        if self.krop.count(VAERN) != 1:
            self.fejl.append("værnet på 300 ms står ikke lige efter P0")

    def uden(self, slags, hvad, saetning, ny, proev):
        """Uden låsen skal den samme prøve blive rød; ellers er det en anden lås, der svarer."""
        psql(self.c.base, self.krop.replace(saetning, ny))
        grund = proev()
        self.noter(slags + " taget ud", hvad, None if grund else "prøven blev ikke rød")
        if os.environ.get("TILLAEG_VIS"):
            print(f"  uden låsen på {hvad} ({self.hvor}): {grund}", flush=True)
        psql(self.c.base, self.krop)

    def tabeller(self):
        for tabel, (art, trin) in TABELLER.items():
            def proev():
                return self.optaget(f"LOCK TABLE {tabel} IN {art} MODE", trin)
            self.noter("tabellaase", tabel, proev())
            s = next((m for m in LAASESAETNING.finditer(self.krop) if tabel in [x.strip() for x in m[1].split(",")]), None)
            if s:
                rest = [x.strip() for x in s[1].split(",") if x.strip() != tabel]
                self.uden("tabellaase", tabel, s[0], f"LOCK TABLE {', '.join(rest)} IN {s[2]} MODE NOWAIT;" if rest else "NULL;", proev)

    def raekker(self, liste):
        for trin, tabel, styrke, hvilke in liste:
            def proev():
                try:
                    return self.optaget(f"PERFORM 1 FROM {tabel} WHERE {hvilke.format(imp=self.c.imp)} FOR {SVAGEST[styrke]}", trin)
                except Roed as e:
                    return str(e)
            self.noter("raekkelaase", tabel, proev())
            s = next((m for m in RAEKKELAAS.finditer(self.krop) if m[1] == tabel and m[3] == styrke), None)
            if s:
                self.uden("raekkelaase", tabel, s[0], s[0].replace(s[2], ""), proev)

    def advisory(self):
        """Funktionens eksklusive låse prøves mod en delt, den delte mod en eksklusiv, og hvor to delte skal kunne leve sammen, prøves det også."""
        def tag(noegle, delt=True):
            return f"PERFORM pg_advisory_xact_lock{'_shared' if delt else ''}({noegle if 'hash' in noegle else f'hashtextextended({noegle!r},0)'})"
        for trin, noegle in (("P1a", "daa-fortryd-slet"), ("P1b", "daa-steder-struktur"), ("P2", "hashtext('samme_som_mutation')")):
            self.noter("advisory", trin, self.optaget(tag(noegle), trin))
        self.noter("advisory", "P3", self.optaget(tag("daa-narrative-record-contract", False), "P3"))
        self.noter("advisory", "P3 delt", self.forbi(tag("daa-narrative-record-contract")))
        kandidater = f"daa-identity-candidates:{KILDE}"
        if self.formaal == "fortryd":
            self.noter("advisory", "P8 mod en delt", self.optaget(tag(kandidater), "P8"))
        else:
            self.noter("advisory", "P8 mod en eksklusiv", self.optaget(tag(kandidater, False), "P8"))
            self.noter("advisory", "P8 delt", self.forbi(tag(kandidater)))
        self.profillaase()

    def profillaase(self):
        """Alle kildens profiler: P0 ventes der på for tillæggets og grundlagets, P4 tages kun for tillæggets, og andres rører kaldet ikke."""
        c = self.c
        grundlag = psql(c.base, "SELECT p->>'profile_id' FROM private.creation_import g, jsonb_array_elements(g.profiles) p "
                        f"WHERE g.import_key=private.import_tillaeg_config('{c.imp}')->>'grundlag'").splitlines()
        alle = psql(c.base, f"SELECT DISTINCT profile_id FROM private.reimport_writer_profile WHERE source_id={KILDE} ORDER BY 1").splitlines()
        kraev(set(self.profiler) | set(grundlag) < set(alle), "kilden har ingen profil uden for tillægget og dets grundlag")
        for p in alle:
            p0, p4 = (f"PERFORM pg_advisory_xact_lock_shared(hashtextextended('{x}:{KILDE}:{p}',0))" for x in ("daa-reimport", "daa-reimport-writer"))
            self.noter("advisory", f"P0 {p}", self.venter(p0, "P0") if p in self.profiler or p in grundlag else self.forbi(p0))
            self.noter("advisory", f"P4 {p}", self.optaget(p4, "P4") if p in self.profiler else self.forbi(p4))

    def orden(self):
        """Den anden forbindelse tager låsene bagfra, én mere ad gangen. Låsekaldet skal hver gang stoppe på den nyeste, altså den første i ordenen: en lås,
        der mangler eller er flyttet bag en senere, giver et andet trin."""
        c = self.c
        maal = f"$j${json.dumps(c.ark['maal'])}$j$::jsonb" if self.formaal == "udgiv" else f"private.tillaeg_fortryd_maal('{c.imp}')"
        person, familie = psql(c.base, f"SELECT array_to_string(personer,',')||' '||array_to_string(familier,',') FROM private.tillaeg_maalraekker({maal},'{{}}')").split(" ")
        # Persontrinnet har både en tabellås og rækker; den ene prøves i udgivelsen, den anden i fortrydelsen. Kroppen er den samme.
        laase = {**ORDEN, **({"P11": "LOCK TABLE public.person IN SHARE MODE"} if self.formaal == "udgiv" else {})}
        self.h.koer("BEGIN;")
        for trin in reversed(ORDEN):
            sql = laase[trin].format(imp=c.imp, kilde=KILDE, person=person, familie=familie)
            kode, _, tekst = self.h.koer(f"DO $x$ BEGIN {sql}; {'IF NOT FOUND THEN RAISE no_data_found; END IF;' if 'FROM' in sql else ''} END $x$;")
            kraev(kode == "00000", f"{trin}: {tekst}")
            svar, sek = self.svar()
            d = re.search(r"DETAIL:\s+(\w+)", svar)
            self.noter("laaseorden", trin, None if "TILLAEG_LAAS_OPTAGET" in svar and d and d[1] == trin and sek < STRAKS
                       else f"stoppede på {d and d[1]} efter {sek:.2f} s {'' if d else svar[:100]}")
        self.h.koer("ROLLBACK;")


def laaseproeve(formaal, skabelon):
    k = Laasekald(formaal, skabelon)
    c = k.c
    try:
        k.lister()
        foer = c.aftryk()
        kraev(not (svar := k.svar()[0].strip()), f"låsekaldet lykkes ikke uden en anden forbindelse: {svar[:300]}")
        # Værnet på 300 ms ville skjule en glemt NOWAIT. Det er hævet i resten, så enhver ventetid ses.
        hoej = k.krop.replace("set_config('lock_timeout','300ms',true)", "set_config('lock_timeout','5s',true)")
        psql(c.base, hoej)
        k.krop = hoej
        if skabelon == "to":
            k.tabeller()
            k.raekker([x for x in [EGEN, *RAEKKER] if formaal == "fortryd" or x[1] not in KUN_FORTRYD])
            k.advisory()
            k.orden()
        else:
            k.raekker([GRUNDLAG, *(x for x in RAEKKER if x[1] == "private.creation_import_godkendelse")])
            k.profillaase()
        c.uroert(foer, formaal)
        kraev(c.laasninger() == 0, "40P01")
    except Exception as e:  # noqa: BLE001
        k.fejl.append(f"{k.hvor}: {e if isinstance(e, Roed) else traceback.format_exc()[-1200:]}")
    finally:
        c.luk()
    if not k.fejl:
        c.drop()
    return k


def laaseproever():
    with concurrent.futures.ThreadPoolExecutor(4) as p:
        svar = list(p.map(lambda x: laaseproeve(*x), [(f, s) for f in ("udgiv", "fortryd") for s in ("to", "ingen")]))
    sum_, fejl = sum((k.taelling for k in svar), Counter()), [f for k in svar for f in k.fejl]
    for slags in dict.fromkeys(s for s, _ in sum_):
        g, r = sum_[slags, True], sum_[slags, False]
        print(f"{'RØD' if r else 'OK'} {slags}: {g}/{g + r}")
    kraev(not fejl, "\n  ".join(dict.fromkeys(fejl)))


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
CELLER |= {"kildetekst_foerst": celle_kildetekst_foerst, "k3_ventet": celle_k3_ventet, "tre_parter": celle_tre_parter,
           "grundlag_raekke": celle_grundlag_raekke, "grundlag_p0": celle_grundlag_p0}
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
        # Vinderen får sin lås i samme øjeblik, som offeret afbrydes, og kan nå at svare først. Offeret kendes derfor på sin fejl.
        while not (ofre := [(s, v) for s, n, v in ((a, na, b), (b, nb, a)) if s.faerdig(n) and s.svar(n)[0] == "40P01"]):
            kraev(time.monotonic() < frist, "ringen blev ikke brudt, eller ingen fik 40P01")
            time.sleep(0.02)
        offer, vinder = ofre[0]
        offer.koer("ROLLBACK;")
        kraev(vinder.svar(nb if offer is a else na)[0] == "00000" and c.laasninger() == 1, "serverens tæller viser ikke ringen")
    finally:
        c.luk()
    c.drop()


def reference():
    """En uforstyrret udgivelse og fortrydelse i hver skabelon: hvor mange rækker de skriver. Undervejs gemmes basen, hver gang en pakke er autoriseret, som
    skabelon for cellerne. Intet i en pakke afhænger af basens navn, så hver celle kan bruge sin kopi af den samme."""
    def en(skab):
        c = Celle(f"ref_{skab}", skab)
        try:
            for f in ("udgiv", "fortryd"):
                c.klargoer(f)
                KLAR[skab, f] = c.klar.parent
                c.styring.luk()
                with BYG:
                    subprocess.run(["createdb", "-T", c.base, f"{PRAEFIKS}_{skab}_{f}"], env=E, check=True, capture_output=True)
                c.styring, c.ud = Styring(c.base), []
                c.start()
                kode, ud = c.slut()
                kraev(kode == 0 and "FORSØG 2" not in ud, f"{skab} {f}: {ud[-500:]}")
                c.proxy.__exit__()
                HEL[skab, f] = c.skrevet()
                s = Session(c.base, "redaktoer")
                kode, linjer, tekst = s.koer(f"SELECT public.red_tillaeg_status('{c.imp}')->>'status';")
                s.luk()
                kraev(kode == "00000" and linjer == [c.status()], f"red_tillaeg_status som authenticated: {kode} {linjer} {tekst}")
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
    kraev(set(valgt) <= set(alle) | {"laaseproeven"}, f"ukendte celler: {sorted(set(valgt) - set(alle) - {'laaseproeven'})}")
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
    if not valgt or "laaseproeven" in valgt:
        try:
            laaseproever()
        except Exception as e:  # noqa: BLE001
            tabel_ok = False
            print(f"RØD laaseproeven:\n  {e if isinstance(e, Roed) else traceback.format_exc()}")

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

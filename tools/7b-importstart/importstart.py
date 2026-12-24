#!/usr/bin/env python3
"""Importstart for trin 7b (DAA 2018-20: de tre nye slægter): operatørens ene indgang til hele importen, på en lokal kopi og i prod.

    python3 tools/7b-importstart/importstart.py <prod | lokal:<base>> <trin> [--jeg-mener-det]

<maal> skal skrives hver gang og har ingen standardværdi. Trinnene i rækkefølge (runbook docs/runbooks/2026-12-20-7b-l1b-import-ddl.md §8.7):
  klargoer      kopierer kilder, cache og svar til den private mappe og kontrollerer dem mod forventet.json (ingen databaseforbindelse)
  --foer        før-kontrol; læser kun
  opret         profiler og importens egen række
  kilder        S0-S2b: slægterne, bogens poster og klausuler, personaer
  laesning      S3: maskinlæsningen fra cachen (aldrig et modelkald)
  placering     S4: overskrifter og placeringer
  kandidater    kandidatkørslen registreres, og svarene bindes. HEREFTER KAN DATABASEÆNDRINGEN (blokken) IKKE RULLES TILBAGE
  personer      hovedgodkendelsen, personerne, deres oplysninger og køn
  aegtefaeller  ægtefællerne og deres oplysninger
  familier      dækning, familier og medlemskaber; slutter med importens status `skrevet`
Så er importen skrevet, men skjult for læserne. Udgivelsen er en særskilt beslutning med sit eget ja:
  udgiv         personerne, biografierne og slægterne bliver synlige for læserne
Uden for rækkefølgen: --status (læser kun), skjul (tager en udgivet import tilbage) og fortryd (fortryder hele importen; en udgivet skal skjules først).

Et tyndt lag: alt arbejde gøres af prepare_import_chain.py, run_import_chain.py, kort_ark.py, apply_reimport.R m.fl. Laget holder rækkefølgen,
sammenligner antal med forventet.json (lavet af kopiprøven) før og efter hvert kædetrin og spørger operatøren før hver autorisation. Det
sammenligner importens egen skriveliste, ikke basens totaler, så flere personer i prod betyder intet.

Et ja læses kun fra en terminal (/dev/tty), aldrig fra et rør, et argument eller en variabel. På en lokal kopi spørges der ikke; serveren skal da
selv svare, at den er en kopi (lokal_kopi_vagt.sql). Vagterne i run_import_chain.py læses, men ændres aldrig herfra: er de False, stopper hvert
skrivende prod-trin. Udskrift: kun koder og antal; alt andet ligger i 0600-filer i den private mappe og må ikke sendes videre."""
from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import termios
import time
import traceback
from collections import Counter
from pathlib import Path
from typing import Any

HER = Path(__file__).resolve().parent
REPO = HER.parents[1]
S = REPO / ".claude/skills/daa-extract/scripts"
PROFILER = S.parent / "references/reimport-profiles"
sys.path[:0] = [str(S), str(REPO / "tools/afgoerelsespakke")]

import build_import_manifest as bim  # noqa: E402
import kort_ark  # noqa: E402
import lokal_kopi as lk  # noqa: E402
import run_import_chain as ric  # noqa: E402
from afgoerelsespakke import SCHEMA_VERSION, validate_package  # noqa: E402
from reimport_profile import load_profile  # noqa: E402

PROD_ID = "xjnvdhajfyrcytatnzos"
RUNBOOK = "docs/runbooks/2026-12-20-7b-l1b-import-ddl.md §8.4 og §8.7"
NOEGLE = "daa-2018-20-7b-l1a"
SIDER = "370-384,404-412"
UDEN_PERSON = "104"
ARTER = ("person_post", "slaegt_tekst")
CODEX = "codex-cli 0.173.0"   #: den version, cachen er lavet med; stubben svarer kun det
PROFIL_ARG = [("--struktur-profil", "ny-slaegt-struktur-muggele-v1"), ("--struktur-profil", "ny-slaegt-struktur-revenfeld-v1"),
              ("--struktur-profil", "ny-slaegt-struktur-walstorp-v1"), ("--kilde-profil", "daa-2018-20-r2-slaegt-tekst-source-evidence-v1"),
              ("--kilde-profil", "daa-2018-20-r2-source-evidence-v1"), ("--klausul-profil", "daa-2018-20-r2-clause-evidence-v1"),
              ("--klausul-profil", "daa-2018-20-r2-slaegt-tekst-clause-evidence-v1"), ("--persona-profil", "daa-2018-20-r2-persona-v1"),
              ("--header-profil", "daa-2018-20-r2-header-v1"), ("--placering-profil", "daa-2018-20-r2-placement-v1"),
              ("--forslag-profil", "daa-2018-20-r2-interpretation-proposal-v3"),
              ("--forslag-profil", "daa-2018-20-r2-slaegt-tekst-interpretation-proposal-v3"),
              ("--rygrad-profil", "daa-2018-20-r2-rygrad-v1"), ("--relationspersona-profil", "daa-2018-20-r2-relation-persona-v1")]
#: Skrivende trin i den faste rækkefølge og de kædetrin, hvert af dem må autorisere.
GRUPPER = {
    "opret": (), "kilder": ("01-structure_create", "02-structure_create", "03-structure_create", "04-source_evidence", "05-source_evidence",
                            "06-clause_evidence", "07-clause_evidence", "08-record_persona_create"),
    "laesning": ("s3-person_post", "s3-slaegt_tekst"), "placering": ("09-header_evidence", "10-record_placement"), "kandidater": (),
    "personer": ("godkendelse", "accept", "s5", "identitetsregel", "s7a", "koen"),
    "aegtefaeller": ("relationspersona", "aegtefaelle-navn", "aegtefaelle-accept", "tillaeg", "identitetsregel-aegtefaelle", "s6", "s7a-aegtefaelle"),
    "familier": ("s8-familie", "s8-medlemskab"),
}
VAGTER = ("GATE_REGISTRERING_UNDERSTOETTET", "TILLAEG_UNDERSTOETTET")
#: Udgivelsens to retninger: importens status før, status efter og runnerens klasse.
OVERGANGE = {"udgiv": (("skrevet", "skjult igen"), "publiceret", "import_activate"), "skjul": (("publiceret",), "skjult igen", "import_hide")}
#: Vejen tilbage. Den skal virke, netop når noget er galt, så den kræver kun rigtig base, rigtig import, flaget og operatørens ja. Alt andet
#: (kodesum, vagter, backup, antal, synlighed, den private mappe, forventet.json) giver højst en advarsel. Serverens egne kontroller gælder.
TILBAGE = ("skjul", "fortryd")
#: Fortrydelsen er ét stort kald (18-70 sekunder på kopien). Prods grænse på 2 minutter må ikke spærre den, når serveren har travlt. Også i fortryd_preview.sql.
TIDSGRAENSE_MIN = "15"
SVARTID_SEK = 120   #: et ja, der kommer senere, udløser en ny kontrol før skrivningen
KODER = re.compile(r"\b[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+\b")


class Stop(Exception):
    def __init__(self, kode: str, besked: str):
        self.kode, self.besked = kode, besked
        super().__init__(f"{kode}: {besked}")


def krav(ok: object, kode: str, besked: str) -> None:
    if not ok:
        raise Stop(kode, besked)


def sha(data: "bytes | Path") -> str:
    return hashlib.sha256(data.read_bytes() if isinstance(data, Path) else data).hexdigest()


def laes(sti: Path) -> Any:
    return json.loads(Path(sti).read_text(encoding="utf-8"))


def skriv(sti: Path, data: "str | bytes") -> None:
    """Hel fil eller ingen: en afbrydelse må aldrig efterlade en halv."""
    tmp = sti.with_name(sti.name + ".tmp")
    tmp.write_bytes(data if isinstance(data, bytes) else data.encode("utf-8"))
    os.replace(tmp, sti)


def skriv_json(sti: Path, data: Any) -> None:
    skriv(sti, json.dumps(data, ensure_ascii=False, sort_keys=True, indent=1) + "\n")


def kodefiler() -> list:
    """De filer, importen kan nå ved navn, begyndt her (modulnavn for .py, filnavn for resten). Resten af mappen er andre udgavers værktøj, som main
    gerne må ændre uden en ny kopiprøve; øvelsen kørte uden de filer."""
    alle = {f for m in (S, HER, REPO / "tools/afgoerelsespakke") for f in m.rglob("*")
            if f.is_file() and f.suffix in (".py", ".R", ".sql", ".html", ".mjs", ".js", ".ts", ".md") and not f.name.startswith("test_")
            and not any(d.startswith((".", "__")) for d in f.relative_to(m).parts[:-1])}   # .pytest_cache og __pycache__ hører ikke til koden
    ud = ny = {HER / "importstart.py"}
    while ny:
        ord_ = {o for f in ny for o in re.findall(r"[\w.-]+", f.read_text(encoding="utf-8"))}
        ny = {f for f in alle - ud if f.name in ord_ or (f.suffix == ".py" and f.stem in ord_)}
        ud = ud | ny
    return sorted(ud)


def kode_sha() -> str:
    """Summen af al kode og alle profiler, importen bruger. De to vagtlinjer regnes som False: projektejerens ja (§8.4) ændrer dem og intet andet."""
    filer = kodefiler()
    # kandidatgaten og dens scoring; de 14 profiler (andre udgavers profiler må gerne komme til); de faste opslag, S3 og S4 læser
    filer += [f for f in (REPO / "packages/identity-candidates/src").rglob("*.ts") if "__tests__" not in f.parts] + [ric.KANDIDAT_SKRIVER]
    filer += [REPO / f"packages/core/src/{n}.ts" for n in ("matchUdgaver", "navnevarianter", "fields")]
    filer += [f for f in PROFILER.glob("*.json") if laes(f).get("profile_id") in {v for _, v in PROFIL_ARG}]
    filer += [PROFILER.parent / f for f in ("interpretation-predicates.json", "evidence-claims-1.0.json", "header-profiles/header-2018-20-v1.json")]
    filer += [REPO / "docs/runbooks/export-import-mentions.sql"]
    linjer = []
    for f in sorted(filer):
        data = f.read_bytes()
        if f.name == "run_import_chain.py":
            data = re.sub(rb"(?m)^(%s) = True$" % "|".join(VAGTER).encode(), rb"\1 = False", data)
        linjer.append(f"{f.name} {sha(data)}")
    return sha("\n".join(linjer).encode())


def mappe_sha(mappe: Path) -> str:
    return sha("\n".join(f"{f.name} {sha(f)}" for f in sorted(mappe.glob("*.json"))).encode())


def kilde_shaer(k: Path) -> dict:
    return {"rendition": sha(k / "rendition.txt"), "slaegt_tekster": sha(k / "slaegt_tekster.json"), "ark": kort_ark.ark_sha256(laes(k / "ark/ark.json")),
            "svar": sorted(sha(f) for f in (k / "svar").glob("*.json")), **{f"cache_{a}": mappe_sha(k / f"cache-{a}") for a in ARTER}}


def tjek_terminal() -> None:
    krav(sys.stdin.isatty() and sys.stdout.isatty(), "IMPSTART_INGEN_TERMINAL", "et ja kan kun gives af et menneske i et terminalvindue; intet er ændret")


def spoerg_ja(spoergsmaal: str) -> None:
    """Et menneske ved terminalen skriver ja. Uden terminal på både ind- og uddata er svaret altid nej."""
    tjek_terminal()
    try:
        with open("/dev/tty", "r+b", buffering=0) as tty:
            termios.tcflush(tty, termios.TCIFLUSH)   # det, der er tastet før spørgsmålet, er ikke et svar på det
            tty.write(f"{spoergsmaal}\nSkriv ja for at fortsætte: ".encode())
            svar = tty.readline().decode("utf-8", "replace").strip()
    except (OSError, termios.error):
        raise Stop("IMPSTART_INGEN_TERMINAL", "der er ingen terminal at spørge i; intet er ændret") from None
    krav(svar == "ja", "IMPSTART_NEJ", "der blev ikke svaret ja; intet er ændret i dette trin")


def supabase_miljoe(renviron: Path) -> dict:
    """Prods forbindelse fra ~/.Renviron. Ingen fejl nævner en værdi."""
    v = {}
    try:
        for linje in renviron.read_text(encoding="utf-8").splitlines():
            m = re.match(r"^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=(.*)$", linje)
            if m:
                v[m[1]] = m[2].strip().strip("\"'")
    except OSError:
        raise Stop("IMPSTART_FORBINDELSE", "~/.Renviron kan ikke læses") from None
    krav(all(v.get(k) for k in ("HOST", "USER", "PASSWORD")), "IMPSTART_FORBINDELSE", "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron")
    krav(re.search(r"\.supabase\.(com|co)$", v["HOST"]), "IMPSTART_FORBINDELSE", "værten er ikke en Supabase-vært")
    krav(PROD_ID in v["USER"] or PROD_ID in v["HOST"], "IMPSTART_FORBINDELSE", "forbindelsen nævner ikke prods projekt-id")
    ssl = v.get("SSLMODE") or "require"
    krav(ssl in ("require", "verify-ca", "verify-full"), "IMPSTART_FORBINDELSE", "forbindelsen kræver ikke TLS")
    krav((v.get("PORT") or "5432") == "5432", "IMPSTART_FORBINDELSE", "brug Supabases session pooler (port 5432)")
    return {"PGHOST": v["HOST"], "PGPORT": "5432", "PGUSER": v["USER"], "PGPASSWORD": v["PASSWORD"], "PGDATABASE": v.get("DB") or "postgres", "PGSSLMODE": ssl}


class Importstart:
    def __init__(self, maal: str, forventet: "dict | None", privat: Path, maaling: "Path | None" = None):
        self.prod, self.base = maal == "prod", None if maal == "prod" else maal.split(":", 1)[1]
        self.f, self.maaling = forventet, maaling
        self.brug_rod(privat / ("prod" if self.prod else f"lokal-{self.base}"))
        self.lokalflag = [] if self.prod else ["--lokal-kopi"]
        self.env: dict = {}
        self.maal: dict = {}
        self.ja: "tuple | None" = None   # et ja, der venter på en ny kontrol (skriv_trin)
        self.maalt: dict = {}

    def brug_rod(self, rod: Path) -> None:
        self.rod, self.kilder, self.log, self.k1, self.k2 = rod, rod / "kilder", rod / "log", rod / "fase1", rod / "fase2"

    def aabn_rod(self, tilbage: bool) -> Any:
        """Låsefilen i den private mappe. Kan mappen ikke skrives, kører vejen tilbage videre i en ny midlertidig mappe; alt andet stopper."""
        for sidste in (False, True):
            try:
                self.log.mkdir(parents=True, exist_ok=True, mode=0o700)
                for m in (self.rod, self.log):
                    with tempfile.TemporaryFile(dir=m) as f:
                        f.write(b"x")
                return open(self.rod / "laas", "w")
            except OSError as fejl:
                krav(tilbage and not sidste, "IMPSTART_PRIVAT_MAPPE", f"den private mappe kan ikke skrives ({type(fejl).__name__}); intet er ændret")
                self.brug_rod(Path(tempfile.mkdtemp(prefix="7b-importstart-")))
                self.advar(f"den private mappe kan ikke skrives; der fortsættes, og logge og filer ligger i {self.rod}")

    # --- underprocesser -------------------------------------------------------------------------------------------------
    def koer(self, navn: str, argv: list, *, ok: tuple = (0,), env: "dict | None" = None) -> subprocess.CompletedProcess:
        r = subprocess.run([str(a) for a in argv], capture_output=True, text=True, encoding="utf-8", env={**self.env, **(env or {})}, cwd=REPO)
        t = f"{time.time_ns() // 1_000_000}-{navn}"
        skriv(self.log / f"{t}.out", r.stdout)
        skriv(self.log / f"{t}.err", r.stderr)
        if r.returncode not in ok:
            raise Stop("IMPSTART_DELTRIN", f"{navn}: exit {r.returncode} {' '.join(sorted(set(KODER.findall(r.stderr + r.stdout)))[:12])} (se {t}.err i den private mappes log)")
        return r

    def py(self, navn: str, script: str, *arg: Any, **kw: Any) -> subprocess.CompletedProcess:
        return self.koer(navn, [sys.executable, S / script, *arg], **kw)

    def r(self, navn: str, script: Path, *arg: Any, **kw: Any) -> subprocess.CompletedProcess:
        return self.koer(navn, ["Rscript", "--vanilla", script, *arg], **kw)

    def psql(self, navn: str, fil: Path, **var: str) -> str:
        argv = ["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose"]
        for k, v in var.items():
            argv += ["-v", f"{k}={v}"]
        if not self.prod:
            argv += ["-f", lk.VAGT]
        return self.koer(navn, [*argv, "-f", fil]).stdout

    # --- forbindelse og tilstand ------------------------------------------------------------------------------------------
    def advar(self, besked: str) -> None:
        print(f"BEMÆRK {besked}", file=sys.stderr)

    def forbind(self, tilbage: bool = False) -> None:
        ren = {k: v for k, v in os.environ.items() if not lk.FREMMEDE.match(k) and k != "DAA_REIMPORT_ACTOR_ID"}
        if self.prod:
            # R må ikke læse ~/.Renviron igen: miljøet her er det eneste, underprocesserne ser
            self.env = {**ren, **supabase_miljoe(Path.home() / ".Renviron"), "PGCONNECT_TIMEOUT": "20", "R_ENVIRON_USER": os.devnull, "R_PROFILE_USER": os.devnull}
        else:
            try:
                self.env = lk.lokalt_miljoe({**os.environ, "PGHOST": os.environ.get("PGHOST") or "/tmp", "PGDATABASE": self.base})
            except lk.LokalKopiFejl as fejl:
                raise Stop(lk.KODE, str(fejl)) from None
            self.env.pop("DAA_REIMPORT_ACTOR_ID", None)
        self.env["PGCLIENTENCODING"] = "UTF8"
        self.maal = json.loads(self.psql("maal", S / ric.MAAL_SQL))
        gemt = self.rod / "maal.json"
        if gemt.exists():
            if tilbage and laes(gemt) != self.maal:   # prod er allerede vist ved projekt-id'et; en gendannelse eller opgradering kan have givet nye tal
                self.advar("den private mappe hører til en anden database, end du er forbundet til")
            krav(tilbage or laes(gemt) == self.maal, "IMPSTART_FORKERT_BASE", "den private mappe hører til en anden database; intet er ændret")
        else:
            skriv_json(gemt, self.maal)
        t = self.tilstand()
        if tilbage and len(t["redaktoerer"]) > 1:
            self.advar(f"der er {len(t['redaktoerer'])} redaktører; den første bruges")
        krav(t["redaktoerer"] and (tilbage or len(t["redaktoerer"]) == 1), "IMPSTART_REDAKTOER", f"der skal være præcis én redaktør; der er {len(t['redaktoerer'])}")
        self.env["DAA_REIMPORT_ACTOR_ID"] = t["redaktoerer"][0]
        print(f"OK forbindelse: {'prod' if self.prod else 'lokal kopi ' + self.base}")

    def tilstand(self) -> dict:
        return json.loads(self.psql("tilstand", HER / "tilstand.sql", noegle=NOEGLE))

    def analyser(self, tilbage: bool = False) -> None:
        """Frisk statistik før kædens tunge opslag; ellers kan de ramme prods tidsgrænse. En stoppet kørsel retter sig derfor selv, når trinnet køres igen."""
        try:
            self.psql("analyse", HER / "analyse.sql")
        except Stop as fejl:
            if not tilbage:
                raise
            self.advar(f"statistikken blev ikke opdateret ({fejl.kode}); der fortsættes")

    def tjek_antal(self, trin: str) -> dict:
        """Importens egen skriveliste, som den skal se ud lige før `trin` (eller efter det sidste: `skrevet`)."""
        t = self.tilstand()
        for felt in ("importens_levende", "importens_synlige", "importens_udgivne_biografier", "importens_aktive_slaegter", "importens_fremmede_medlemskaber"):
            krav(t[felt] == 0, "IMPSTART_IMPORTEN_BRYDER_REGEL", f"{felt} er {t[felt]}, skal være 0. Kør intet mere; se {RUNBOOK}")
        krav(t["aabne_batches"] == 0, "IMPSTART_AABEN_SKRIVNING", "et skrivetrin er ikke afsluttet")
        if self.maaling:
            self.maalt.setdefault(trin, {})["foer"] = t["skriv"]
            return t
        ventet = self.f["trin"].get(trin)
        krav(ventet, "IMPSTART_UKENDT_TRIN", f"kopiprøven har ikke trinnet {trin}")
        afv = {k: (ventet["foer"].get(k, 0), t["skriv"].get(k, 0)) for k in sorted({*ventet["foer"], *t["skriv"]}) if ventet["foer"].get(k, 0) != t["skriv"].get(k, 0)}
        for k, (v, faktisk) in afv.items():
            print(f"AFVIGER {k}: ventet {v}, fundet {faktisk}", file=sys.stderr)
        krav(not afv, "IMPSTART_ANTAL_AFVIGER", f"før {trin} har importen skrevet noget andet end i kopiprøven. Kør intet mere; se {RUNBOOK}")
        return t

    def tjek_operationer(self, trin: str, manifest: Path) -> str:
        antal = dict(sorted(Counter(o["dependency_class"] for o in laes(manifest)["operations"]).items()))
        if self.maaling:
            self.maalt.setdefault(trin, {})["operationer"] = antal
        else:
            ventet = self.f["trin"].get(trin, {}).get("operationer")
            krav(antal == ventet, "IMPSTART_ANTAL_AFVIGER", f"{trin} vil skrive {antal}; kopiprøven skrev {ventet}. Trinnet er ikke kørt")
        return ", ".join(f"{k} {v}" for k, v in antal.items())

    def skriv_trin(self, trin: str, manifest: Path, preview: str) -> bool:
        """Kontrollér antal, spørg operatøren, udsted autorisationen, og brug den med det samme: den lever kun i 10 minutter, og en gentaget kæde
        imellem tog op til 6 af dem. Kom svaret sent, er kædens kontroller blevet gamle: False betyder kør dem igen; derefter skrives der uden
        et nyt spørgsmål, hvis manifest og prøve er de samme."""
        t, noegle, t0 = self.tjek_antal(trin), (trin, sha(manifest), preview), time.monotonic()
        hvad = self.tjek_operationer(trin, manifest)
        if self.ja != noegle:
            print(f"NÆSTE {trin}: {hvad}; manifest {noegle[1][:12]}")
            if self.prod:
                spoerg_ja(f"PROD: skriv {trin} ({hvad})?")
            if time.monotonic() - t0 > SVARTID_SEK:
                self.ja = noegle
                print(f"BEMÆRK svaret er noteret; {trin} kontrolleres igen, før der skrives, for der er gået mere end {SVARTID_SEK // 60} minutter")
                return False
        self.ja = None
        krav(self.tilstand()["import"] == t["import"], "IMPSTART_STATUS", "importens status er ændret, mens der blev spurgt; intet er skrevet i dette kædetrin")
        r = self.r(f"{trin}-skriv", *self.apply_arg(manifest, preview), "--apply", "--authorization", json.dumps(self.udsted(trin, manifest, preview)))
        krav(any(f'"{s}"' in r.stdout for s in ric.OK_STATUS), "IMPSTART_DELTRIN", f"{trin} blev ikke afsluttet")
        return True

    def apply_arg(self, manifest: Path, preview: str, tilbage: bool = False) -> list:
        return [S / "apply_reimport.R", "--manifest", manifest, "--manifest-sha256", sha(manifest), "--preview-sha256", preview, *self.lokalflag,
                "--forventet-maal", self.maal_json(),
                *(("--tidsgraense-min", TIDSGRAENSE_MIN) if tilbage else ())]

    def udsted(self, trin: str, manifest: Path, preview: str) -> dict:
        ud = self.log / f"autorisation-{trin}.json"
        self.r(f"autoriser-{trin}", HER / "autoriser.R", "--manifest", manifest, "--manifest-sha256", sha(manifest), "--preview-sha256", preview,
               "--forventet-maal", json.dumps(self.maal), "--ud", ud)
        return laes(ud)

    # --- kontroller før alt --------------------------------------------------------------------------------------------------
    def tjek_filer(self) -> None:
        krav(self.kilder.is_dir(), "IMPSTART_IKKE_KLARGJORT", "kør først trinnet klargoer")
        if self.maaling:
            return
        krav(kode_sha() == self.f["kode_sha256"], "IMPSTART_KODE", "koden er ikke den, kopiprøven kørte med; øv igen, eller find det rigtige commit")
        krav(kilde_shaer(self.kilder) == self.f["kilder"], "IMPSTART_KILDER", "kilder, cache eller svar er ikke kopiprøvens")

    def tjek_vagter(self) -> None:
        lukket = [v for v in VAGTER if not getattr(ric, v)]
        krav(not self.prod or not lukket, "IMPSTART_VAGT_LUKKET", f"{', '.join(lukket)} er False i run_import_chain.py. De åbnes først efter projektejerens "
             f"udtrykkelige ja: {RUNBOOK}. Intet er kørt")

    def faerdige(self) -> list:
        sti = self.rod / "faerdige-trin.json"
        return laes(sti) if sti.exists() else []

    def tjek_raekkefoelge(self, trin: str) -> bool:
        """True, når trinnet skal køres; False, når det allerede er færdigt."""
        faerdige, alle = self.faerdige(), list(GRUPPER)
        krav(faerdige == alle[:len(faerdige)], "IMPSTART_RAEKKEFOELGE", "faerdige-trin.json er ikke i rækkefølge")
        if trin in faerdige:
            return False
        krav(alle.index(trin) == len(faerdige), "IMPSTART_RAEKKEFOELGE", f"næste trin er {alle[len(faerdige)]}, ikke {trin}; intet er kørt")
        return True

    def backup(self, t: dict) -> str:
        praefiks = "daa-prod" if self.prod else f"daa-lokal-{self.base}"
        filer = sorted((self.rod.parent.parent / "7b-maaling").glob(f"{praefiks}-*-foer-import-maaling.dump.antal"), key=lambda f: f.stat().st_mtime)
        if not filer or not filer[-1].with_suffix("").is_file():
            return "der er ingen backup; tag en (runbookens trin 3)"
        tal = dict(l.split()[1:3] for l in filer[-1].read_text().splitlines() if l.startswith("ANTAL "))
        ens = all(tal.get(k) == str(t["basen"][k]) for k in ("change_set", "change_event"))
        return "" if ens else "der er gemt noget siden sidste backup; tag en ny (runbookens trin 3)"

    def checkout(self) -> str:
        """Arbejdsmappen skal være HEAD, bortset fra netop de to vagter sat til True (§8.7): den ændring er lokal og committes aldrig. Nye filer,
        importen bruger, fanges af kodesummen."""
        kaede = (S / "run_import_chain.py").relative_to(REPO).as_posix()
        try:
            aendret = [linje[3:] for linje in self.koer("git-status", ["git", "--no-optional-locks", "status", "--porcelain", "--untracked-files=no"]).stdout.splitlines()]
            head = self.koer("git-head", ["git", "show", f"HEAD:{kaede}"]).stdout
        except Stop:
            return "arbejdsmappen er ikke et git-checkout"
        if andre := [f for f in aendret if f != kaede]:
            return f"{len(andre)} filer er ændret i arbejdsmappen; den skal være ren"
        aaben = re.sub(rf"(?m)^({'|'.join(VAGTER)}) = False$", r"\1 = True", head)
        nu = (REPO / kaede).read_text(encoding="utf-8")
        return "" if nu in (head, aaben) else "run_import_chain.py er ændret i andet end de to vagter, eller kun den ene er sat til True"

    def r_forbindelse(self) -> str:
        """Skrivningerne går gennem R, ikke psql: prøv runnerens egen forbindelse med en ren læsning, før noget er skrevet. Også at den lange
        tidsgrænse til skjul og fortryd slår igennem dér."""
        try:
            r = self.r("proev-forbindelse", S / "apply_reimport.R", "--proev-forbindelse", *self.lokalflag, "--forventet-maal", self.maal_json(), "--tidsgraense-min", TIDSGRAENSE_MIN)
            svar = json.loads(r.stdout)
        except (Stop, ValueError) as fejl:
            print(f"STOP R-forbindelsen virker ikke: {fejl if isinstance(fejl, Stop) else 'uventet svar'}", file=sys.stderr)
            return "R-forbindelsen"
        ok = svar == {"status": "forbindelse_ok", "tidsgraense": f"{TIDSGRAENSE_MIN}min", "maa_skrive": True}
        print(f"{'OK' if ok else 'STOP'} R-forbindelsen: tidsgrænse {svar.get('tidsgraense')}, ret til at skrive {svar.get('maa_skrive')}")
        return "" if ok else "R-forbindelsen"

    def maal_json(self) -> str:
        return json.dumps({k: self.maal[k] for k in sorted(ric.MAAL_FELTER)}, separators=(",", ":"))

    def foer(self) -> dict:
        t, fejl = self.tilstand(), []
        for ok, tekst in ((t["andre_aabne_importer"] == 0, f"{t['andre_aabne_importer']} andre åbne importer"),
                          (t["import"] is None or self.faerdige() or t["import"]["status"] == "forberedt" and not t["skriv"], "importen findes allerede i basen, men ikke i den private mappe"),
                          (t["import"] is not None or t["kandidatkoersler"] == 0, "der ligger en kandidatkørsel fra en anden import"),
                          (t["mangler_rettighed"] == 0, f"rollen mangler {t['mangler_rettighed']} rettigheder")):
            if not ok:
                print(f"STOP {tekst}", file=sys.stderr)
                fejl.append(tekst)
        print("ANTAL " + ", ".join(f"{k} {v}" for k, v in t["basen"].items()))
        b = self.backup(t)
        print("OK backup: den passer med antallet af ændringssæt" if not b else f"{'STOP' if self.prod else 'BEMÆRK'} backup: {b}")
        c = self.checkout()
        print("OK checkout: arbejdsmappen er det commit, du står på, bortset fra højst de to vagter" if not c else f"{'STOP' if self.prod else 'BEMÆRK'} checkout: {c}")
        fejl += [x for x in (b, c) if x and self.prod]
        fejl += [x for x in (self.r_forbindelse(),) if x]
        print("VAGTER " + ", ".join(f"{v}={getattr(ric, v)}" for v in VAGTER) + ("" if self.prod else " (lokal kopi: --lokal-kopi åbner dem)"))
        krav(not fejl, "IMPSTART_FOER", f"{len(fejl)} ting er ikke på plads; intet er ændret")
        print("OK før-kontrol: kode, kilder, svar, cache, importer og rettigheder")
        return t

    # --- trinnene ----------------------------------------------------------------------------------------------------------
    def klargoer(self, a: argparse.Namespace) -> None:
        krav(not self.faerdige(), "IMPSTART_RAEKKEFOELGE", "importen er begyndt; kilderne må ikke skiftes")
        ny = self.rod / "kilder.ny"
        shutil.rmtree(ny, ignore_errors=True)
        (ny / "svar").mkdir(parents=True)
        shutil.copyfile(a.rendition, ny / "rendition.txt")
        shutil.copyfile(a.slaegt_tekster, ny / "slaegt_tekster.json")
        shutil.copytree(a.ark, ny / "ark")
        for i, f in enumerate(a.svar, 1):
            shutil.copyfile(f, ny / "svar" / f"{i:02d}.json")
        for art in ARTER:
            (ny / f"cache-{art}").mkdir()
            for f in sorted((Path(a.s3) / f"s3-{art}" / "cache").glob("*.json")):
                shutil.copyfile(f, ny / f"cache-{art}" / f.name)
        if not self.maaling:
            nu, ventet = kilde_shaer(ny), self.f["kilder"]
            krav(nu == ventet, "IMPSTART_KILDER", "er ikke kopiprøvens: " + ", ".join(k for k in ventet if nu[k] != ventet[k]))
        shutil.rmtree(self.kilder, ignore_errors=True)
        os.replace(ny, self.kilder)
        print("OK klargoer: kilder, cache, ark og svar er kopiprøvens")

    def ny_mappe(self, m: Path) -> Path:
        """En halv mappe fra en afbrudt kørsel flyttes til side; den slettes aldrig."""
        if m.exists():
            os.replace(m, m.with_name(f"{m.name}.afbrudt-{time.time_ns()}"))
        return m

    def profil_arg(self) -> list:
        return [x for flag, navn in PROFIL_ARG for x in (flag, PROFILER / f"{navn}.json")]

    def importid(self) -> str:
        return (self.rod / "import-id.txt").read_text().strip()

    def opret(self) -> None:
        self.foer()
        m = self.ny_mappe(self.rod / "profilsaet")
        self.py("profiler", "prepare_import_chain.py", "--kun-profiler", *self.profil_arg(), "--ud-mappe", m)
        liste = laes(m / "import-profiler.json")
        dok = {}
        # forslagsprofilerne registreres, som prepare_import_chain har gjort dem færdige (s3-*.json); resten som de står i repoet
        for f in [PROFILER / f"{n}.json" for flag, n in PROFIL_ARG if flag != "--forslag-profil"] + sorted((m / "profiler").glob("s3-*.json")):
            d = laes(f)
            dok[d["profile_id"]] = {k: d[k] for k in ("source_id", "profile_id", "profile_version", "writer_config")}
        krav(sorted(dok) == sorted(p["profile_id"] for p in liste), "IMPSTART_PROFILER", "profillisten og profilfilerne passer ikke sammen")
        if self.prod:
            spoerg_ja(f"PROD: registrér {len(liste)} profiler, og opret importen {NOEGLE}?")
        imp = self.psql("opret", HER / "opret.sql", noegle=NOEGLE, liste=json.dumps(liste), profiler=json.dumps(list(dok.values()), ensure_ascii=False),
                        aktoer=self.env["DAA_REIMPORT_ACTOR_ID"]).strip()
        krav(ric.UUID_RE.fullmatch(imp), "IMPSTART_OPRET", "basen svarede ikke med et import-id")
        skriv(self.rod / "import-id.txt", imp + "\n")
        t = self.tilstand()
        krav(t["import"] == {"id": imp, "status": "forberedt", "koersel": 1}, "IMPSTART_OPRET", "importen er ikke i sin første, tomme tilstand")
        print(f"OK importen er oprettet med {len(liste)} profiler")

    def forbered(self, navn: str, mappe: Path, *arg: Any) -> dict:
        """prepare_import_chain.py præcis én gang pr. mappe; kvitteringen skrives først, når mappen er hel."""
        kvit = self.rod / f"{navn}.json"
        if not kvit.exists():
            self.ny_mappe(mappe)
            skriv(kvit, self.py(navn, "prepare_import_chain.py", *arg, "--ud-mappe", mappe).stdout)
        return laes(kvit)

    def l1a(self, mappe: Path, gruppe: str, slut: tuple, *arg: Any) -> dict:
        """L1a-kæden, til den når en af slut-tilstandene. Kæden prøver hvert trin og venter; skriv_trin skriver det."""
        kaede = mappe / "kaede-koersel.json"
        if not kaede.exists():
            skriv(kaede, (mappe / "kaede.json").read_bytes())
        while True:
            res = self.kaede("l1a", kaede, *arg)
            ved = res.get("stoppet_ved")
            if res["status"] in slut:
                return res
            step = next((s for s in laes(kaede)["steps"] if s["navn"] == ved), None)
            krav(res["status"] == "venter_paa_autorisation" and step, "IMPSTART_KAEDEN_STOPPET", self.kaedefejl(res))
            krav(ved in GRUPPER[gruppe], "IMPSTART_RAEKKEFOELGE", f"kæden venter ved {ved}, som ikke hører til {gruppe}")
            self.skriv_trin(ved, mappe / step["manifest"], step["preview_sha256"])

    def kaede(self, navn: str, kaede: Path, *arg: Any) -> dict:
        self.analyser()
        r = self.py(f"kaede-{navn}", "run_import_chain.py", "--kaede", kaede, *self.lokalflag, "--apply", *arg, ok=tuple(ric.EXIT.values()))
        krav(r.stdout.strip(), "IMPSTART_KAEDEN_STOPPET", "kæden afviste kørslen: " + " ".join(sorted(set(KODER.findall(r.stderr)))))
        return json.loads(r.stdout)

    @staticmethod
    def kaedefejl(res: dict) -> str:
        return f"{res['status']} ved {res.get('stoppet_ved')}: {' '.join(sorted(set(KODER.findall(str(res.get('fejl') or '')))))}"

    def fsha(self) -> tuple:
        return laes(self.rod / "fase1.json")["sha256"]["fase1-grundlag.json"], laes(self.rod / "fase2.json")["sha256"]["fase2-grundlag.json"]

    def kildetrin(self) -> None:
        f1 = self.forbered("fase1", self.k1, "--rendition", self.kilder / "rendition.txt", "--slaegt-tekster", self.kilder / "slaegt_tekster.json",
                           "--stamtavle-sider", SIDER, "--import-key", NOEGLE, "--import-id", self.importid(), *self.profil_arg())["sha256"]["fase1-grundlag.json"]
        if not (self.rod / "fase2.json").exists():
            self.l1a(self.k1, "kilder", ("venter_paa_manifest",), "--fase1-sha256", f1, "--stop-foer-s4")
            skriv(self.rod / "mentions.json", self.psql("mentions", REPO / "docs/runbooks/export-import-mentions.sql", import_id=self.importid()))
        self.forbered("fase2", self.k2, "--fra", self.k1, "--mentions", self.rod / "mentions.json", "--fase1-sha256", f1)
        _, f2 = self.fsha()
        self.l1a(self.k2, "kilder", ("klar_til_s3",), "--fase1-sha256", f1, "--fase2-sha256", f2, "--stop-foer-s4")

    def laesning(self) -> None:
        stub = self.rod / "stub"
        stub.mkdir(exist_ok=True)
        afvist = stub / "afviste-kald.txt"
        skriv(stub / "codex", f'#!/bin/sh\n# Intet modelkald: kun versionen besvares.\n[ "$#" = 1 ] && [ "$1" = "--version" ] && {{ echo "{CODEX}"; exit 0; }}\necho kald >> "{afvist}"\nexit 99\n')
        (stub / "codex").chmod(0o700)
        sti = {"PATH": f"{stub}:{self.env['PATH']}"}
        ident = f"{self.maal['base']}@{kode_sha()[:8]}"
        svar = []
        for art in ARTER:
            o, profil = self.rod / f"s3-{art}", self.k2 / f"profiler/s3-{art}.json"
            if not (self.rod / "s3-frosset.json").exists():
                self.ny_mappe(o)
                for d in ("input", "ledger", "udvalg", "manifest", "svar", "ark"):
                    (o / d).mkdir(parents=True)
                shutil.copytree(self.kilder / f"cache-{art}", o / "cache")
                pid, inp, led = laes(profil)["profile_id"], o / "input/runner-input-v1.json", o / "ledger/eligibility-ledger-v1.json"
                self.r(f"s3-input-{art}", S / "export_43b_runner_input.R", "--source-id", 1, "--output-dir", o / "input", "--writer-profile", pid)
                self.r(f"s3-ledger-{art}", S / "export_model_eligibility.R", "--source-id", 1, "--output-dir", o / "ledger", "--restore-identity", ident,
                       "--policy", "exclusion-2018-20-v2", "--writer-profile", pid, "--forventet-uden-person", UDEN_PERSON)
                self.py(f"s3-udvalg-{art}", "build_eligible_selection.py", "--runner-input", inp, "--ledger", led, "--edition", "2018-20", "--writer-profile", profil,
                        "--records", self.k2 / f"s3-{art}-records.json", "--out", o / "udvalg/selection.json")
                self.py(f"s3-manifest-{art}", "build_43b_manifest.py", "--selection", o / "udvalg/selection.json", "--ledger", led, "--runner-input", inp,
                        "--restore-identity", ident, "--profile-id", "daa-2018-20-r2-v1", "--valgregel", "to-terra-sol", "--forslagsprofil", profil,
                        "--out", o / "manifest/manifest.json", env=sti)
                m = laes(o / "manifest/manifest.json")
                rec = sha(json.dumps(m["record_input_sha256"], sort_keys=True).encode())
                if self.maaling:
                    self.maalt.setdefault("s3_input", {})[art] = rec
                else:   # ellers kunne cachen mangle et svar, og så ville kørslen kræve et modelkald
                    krav(rec == self.f["s3_input"][art], "IMPSTART_S3_INPUT", f"{art}: teksterne er ikke dem, cachen svarer på; intet er læst")
                for b in sorted(m["bundter"]):
                    self.py(f"s3-{art}-{b}", "run_evidence_43b.py", "--manifest", o / "manifest/manifest.json", "--approved-sha256", m["manifest_sha256"], "--runner-input", inp,
                            "--ledger", led, "--bundle", b, "--cache-dir", o / "cache", "--out", o / f"svar/{b}.json", "--judgement-sheet", o / f"ark/{b}.md",
                            "--valgregel", "to-terra-sol", "--forslagsprofil", profil, "--writer-profile", profil, env=sti)
            svar += [x for f in sorted((o / "svar").glob("bundt_*.json")) for x in ("--s3-output", f)]
        krav(not afvist.exists(), "IMPSTART_MODELKALD", "cachen manglede et svar; kaldet blev afvist, og intet er sendt")
        pakke = self.forbered("s3-frosset", self.rod / "s3-frossen", "--fra", self.k2, "--fase2-sha256", self.fsha()[1], *svar)["package_sha256"]
        for art in ARTER:
            self.s3_manifest(art, pakke)

    def s3_manifest(self, art: str, pakke: str) -> None:
        o, m = self.rod / f"s3-{art}", self.rod / f"s3-manifest-{art}.json"
        if not m.exists():
            tmp = self.ny_mappe(m.with_suffix(".halv"))
            r = self.py(f"s3-byg-{art}", "build_import_proposal_manifest.py", "--runner-manifest", o / "manifest/manifest.json", "--runner-input", o / "input/runner-input-v1.json",
                        "--profile", self.k2 / f"profiler/s3-{art}.json", "--pakke", self.rod / "s3-frossen/s3-pakke.json", "--out", tmp, "--import-id", self.importid(),
                        "--expect-package-sha256", pakke, "--expect-runner-manifest-sha256", laes(o / "manifest/manifest.json")["manifest_sha256"])
            skriv(self.rod / f"s3-preview-{art}.txt", json.loads(r.stdout)["preview_sha256"])
            os.replace(tmp, m)
        self.anvend(f"s3-{art}", m, (self.rod / f"s3-preview-{art}.txt").read_text().strip())

    def anvend(self, trin: str, manifest: Path, preview: str) -> None:
        """Ét manifest uden for kæden: prøve, ja, skrivning. Et manifest, der allerede er skrevet, røres ikke."""
        while True:
            if '"already_applied"' in self.r(f"{trin}-proeve", *self.apply_arg(manifest, preview), "--dry-run").stdout:
                print(f"OK {trin}: er allerede skrevet")
                return
            if self.skriv_trin(trin, manifest, preview):
                return

    def s3_arg(self) -> list:
        return [x for a in ARTER for x in ("--s3-manifest", self.rod / f"s3-manifest-{a}.json")] + ["--s3-pakke-sha256", laes(self.rod / "s3-frosset.json")["package_sha256"]]

    def placering(self) -> None:
        f1, f2 = self.fsha()
        self.l1a(self.k2, "placering", ("faerdig",), "--fase1-sha256", f1, "--fase2-sha256", f2, *self.s3_arg())

    # L1b -----------------------------------------------------------------------------------------------------------------
    def godkendelse_input(self) -> None:
        self.analyser()
        f1, f2 = self.fsha()
        self.py("godkendelse-input", "byg_godkendelse_input.py", "--kaede", self.k2 / "kaede-koersel.json", "--fase1-sha256", f1, "--fase2-sha256", f2, "--afgoerelser", self.pakke,
                "--afgoerelser-sha256", sha(self.pakke), "--ud", self.rod / "godkendelse-input.json", *self.lokalflag)

    @property
    def pakke(self) -> Path:
        return self.rod / "svarpakke.json"

    def indlaes_svar(self) -> bool:
        """Byg arket for denne base, og bind de godkendte svar. False, når svarene ikke ændrede noget (kortene er stadig åbne)."""
        ud, ny = self.rod / f"ark-{time.time_ns()}", self.rod / "svarpakke.ny.json"
        self.analyser()
        b = json.loads(self.py("ark-byg", "kort_ark.py", "byg", "--kaede", self.k2 / "kaede-koersel.json", "--godkendelse-input", self.rod / "godkendelse-input.json",
                               "--ud", ud, *self.lokalflag).stdout)
        a = [x for f in sorted((self.kilder / "svar").glob("*.json")) for x in ("--ark", self.kilder / "ark", "--ark-sha256", kort_ark.ark_sha256(laes(self.kilder / "ark/ark.json")), "--svar", f)]
        o = json.loads(self.py("ark-indlaes", "kort_ark.py", "indlaes", *a, "--aktuelt", ud, "--ud", ny).stdout)
        senere = o["stilles_igen"].pop("findes_ikke_i_importen", 0)   # ægtefællerne findes først, når de er skrevet
        print(f"ANTAL spørgsmål {sum(b['spoergsmaal'].values())}, besvaret {o['besvarede']}, overflødige {o['overfloedige']}, ubesvarede {o['ubesvarede']}, "
              f"stilles igen {sum(o['stilles_igen'].values())}, svar til poster, der endnu ikke findes {senere}")
        p = laes(ny)
        try:   # samme regel på kopien som i prod: et forslag, ingen har godkendt, må aldrig føre til en prøve, der ligner prod
            ric.tjek_svarpakke(p, False)
        except ric.KaedeFejl as fejl:
            raise Stop(fejl.kode, "svarene er ikke godkendt til prod; intet er skrevet med dem") from None
        aendret = p["afgoerelser"] != laes(self.pakke)["afgoerelser"]
        os.replace(ny, self.pakke)
        self.godkendelse_input()
        return aendret

    def relationspersona(self) -> None:
        akt, d = self.env["DAA_REIMPORT_ACTOR_ID"], self.rod
        skriv(d / "rel-v1.json", self.psql("rel-v1", S / "relation_persona_input.sql", actor=akt, source_id="1"))
        skriv(d / "rel-v3.json", self.psql("rel-v3", S / "relation_v3_rows.sql", actor=akt, source="1"))
        self.py("rel-udtraek", "relation_persona_extract_v3.py", "--input", d / "rel-v1.json", "--v3-input", d / "rel-v3.json", "--out", d / "rel-udtraek.json")
        self.py("rel-manifest", "byg_relationspersona_manifest.py", "--udtraek", d / "rel-udtraek.json", "--profil", self.k2 / "profiler/relationspersona.json",
                "--pakke", self.k2 / "pakke.json", "--preview", self.k2 / "preview.json", "--v1-input", d / "rel-v1.json", "--import-id", self.importid(), "--ud", d / "relationspersona.json")

    def rygrad(self, gruppe: str) -> None:
        """L1b-kæden, til den venter på et trin, der hører til en senere gruppe (eller er færdig)."""
        alle = [t for g in GRUPPER.values() for t in g]
        senere = set(alle[max((alle.index(t) for t in GRUPPER[gruppe]), default=alle.index("godkendelse") - 1) + 1:])
        f1, f2 = self.fsha()
        while True:
            inp, rel = self.rod / "godkendelse-input.json", self.rod / "relationspersona.json"
            res = self.kaede("l1b", self.k2 / "kaede-koersel.json", "--fase1-sha256", f1, "--fase2-sha256", f2, *self.s3_arg(), "--rygrad", "--afgoerelser", self.pakke,
                             "--afgoerelser-sha256", sha(self.pakke), "--godkendelse-input", inp, "--godkendelse-input-sha256", sha(inp),
                             *(["--relationspersona-manifest", rel, "--relationspersona-manifest-sha256", sha(rel)] if rel.exists() else []))
            ved, st = res.get("stoppet_ved"), res["status"]
            if st == "faerdig":
                krav(gruppe == "familier", "IMPSTART_RAEKKEFOELGE", "importen er allerede skrevet")
                return
            if st == "venter_paa_autorisation" and ved in senere:
                return
            if st == "venter_paa_autorisation":
                krav(ved in GRUPPER[gruppe], "IMPSTART_RAEKKEFOELGE", f"kæden venter ved {ved}, som ikke hører til {gruppe}")
                nr = sorted(self.k2.glob("rygrad/k[0-9]*"))[-1]
                m = next(nr.glob(f"[0-9][0-9]-{ved}.json"))
                krav(sha(m) == res["trin"][-1]["manifest_sha256"], "IMPSTART_KAEDEN_STOPPET", f"{ved}: manifestet er ikke det, kæden lige har prøvet")
                self.skriv_trin(ved, m, laes(m)["provenance"]["database_preview_sha256"])
            elif st.startswith("venter_paa_") and res.get("aabne_kort"):
                krav(self.indlaes_svar(), "IMPSTART_KORT_AABNE", f"{len(res['aabne_kort'])} kort ved {ved} har ikke et gyldigt svar i denne base. Personer er ikke gættet; "
                     f"projektejeren skal svare i det nye ark (seneste ark-mappe i den private mappe), og kopiprøven gentages; se {RUNBOOK}")
            elif ved == "relationspersona" and not rel.exists():
                self.relationspersona()
            else:
                raise Stop("IMPSTART_KAEDEN_STOPPET", self.kaedefejl(res))

    def kandidater(self) -> None:
        if not self.pakke.exists():   # en tom pakke uden svar, til kæden har stillet de første kort
            prof = [load_profile(str(self.k2 / "profiler" / n)) for n in ("rygrad.json", "relationspersona.json")]
            p = {"schema_version": SCHEMA_VERSION, "import_key": NOEGLE, "runner_output": [], "afgoerelser": [],
                 "profiles": sorted(({"profile_id": x["profile_id"], "profile_sha256": x["profile_sha256"]} for x in prof), key=lambda x: x["profile_id"])}
            validate_package(p)
            skriv_json(self.pakke, p)
        self.godkendelse_input()
        if self.prod and self.tilstand()["kandidatkoersler"] == 0:
            spoerg_ja("PROD: registrér kandidatkørslen? Herefter kan databaseændringen import-l1b-rester IKKE rulles tilbage. Selve importen kan stadig fortrydes.")
        self.rygrad("kandidater")

    def familier(self) -> None:
        self.rygrad("familier")
        t = self.tilstand()
        krav(t["import"]["status"] == "skrevet", "IMPSTART_IKKE_SKREVET", f"importens status er {t['import']['status']}")

    # fortryd og status -------------------------------------------------------------------------------------------------------
    def preview(self) -> dict:
        return json.loads(self.psql("fortryd-preview", HER / "fortryd_preview.sql", import_id=self.tilstand()["import"]["id"], aktoer=self.env["DAA_REIMPORT_ACTOR_ID"]))

    def status(self) -> None:
        t, f = self.tilstand(), self.faerdige()
        naeste = next((g for g in GRUPPER if g not in f), None)
        print(f"STATUS import {t['import'] and t['import']['status'] or 'findes ikke'}; færdige trin: {', '.join(f) or 'ingen'}; næste: {naeste or 'ingen'}")
        print("ANTAL basen: " + ", ".join(f"{k} {v}" for k, v in t["basen"].items()))
        print("ANTAL importen: " + (", ".join(f"{k} {v}" for k, v in sorted(t["skriv"].items()) if not k.split()[1].startswith("private.")) or "intet"))
        print(f"ANTAL kandidatkørsler {t['kandidatkoersler']}, åbne skrivninger {t['aabne_batches']}, importens levende {t['importens_levende']}, "
              f"synlige {t['importens_synlige']}, udgivne biografier {t['importens_udgivne_biografier']}, medlemskaber i andre slægter {t['importens_fremmede_medlemskaber']}")
        if t["import"] and t["import"]["status"] in ("delvist skrevet", "skrevet", "skjult igen"):
            p = self.preview()
            print(f"FORTRYD preview {p['preview_sha256']}, afvigelser {p['afvigelser']} {p['grunde'] or ''}")

    def fortryd(self) -> None:
        t = self.tilstand()
        st, intet = t["import"] and t["import"]["status"], {"personer": 0, "biografier": 0, "slægter": 0}
        if st == "fortrudt":   # fx en forbindelse, der røg, efter at databasen havde skrevet
            self.efterkontrol("fortryd", t, intet)
            print("OK fortryd: er allerede sket; importen er fortrudt, og der er ikke skrevet noget igen")
            return
        krav(st in ("delvist skrevet", "skrevet", "skjult igen"), "IMPSTART_FORTRYD_STATUS", f"importen har status {st}; "
             + ("den er oprettet, men har ikke skrevet noget, så der er intet at fortryde" if st == "forberedt" else "en publiceret import skal først skjules") + ". Intet er ændret")
        self.analyser(tilbage=True)
        p = self.preview()
        krav(p["afvigelser"] == 0, "IMPSTART_FORTRYD_AFVIGELSE", f"{p['afvigelser']} rækker er ændret eller brugt af andre siden importen ({p['grunde']}); intet er fortrudt")
        fil = self.overgangsmanifest("fortryd", "import_reverse", p["payload"])
        if self.prod:
            spoerg_ja(f"PROD: fortryd hele importen {NOEGLE} (preview {p['preview_sha256'][:12]})?")
        self.r("fortryd", *self.apply_arg(fil, p["preview_sha256"], tilbage=True), "--apply", "--authorization", json.dumps(self.udsted("fortryd", fil, p["preview_sha256"])))
        t = self.tilstand()
        krav(t["import"]["status"] == "fortrudt", "IMPSTART_FORTRYD_STATUS", "importen er ikke fortrudt")
        self.efterkontrol("fortryd", t, intet)
        print("OK fortryd: importen er fortrudt. Det, der bliver tilbage, står i runbookens §8.7")
        self.vis_basen(t)

    def overgangsmanifest(self, navn: str, klasse: str, payload: dict) -> Path:
        """Bygges af basens egne oplysninger om importen, ikke af den private mappe, som kan være væk, når importen skal tages tilbage."""
        t, el = self.tilstand(), f"{klasse.replace('_', '-')}:{NOEGLE}"
        m = {"source": t["rygrad_profil"],
             "expected_counts": {"person_creates": 0, "source_evidence": 0, "canonical_delta": 0, klasse: 1},
             "operations": [{"element_id": el, "dependency_class": klasse, "element_key": f"{klasse}:" + sha(el.encode()), **payload}],
             "import": {"id": t["import"]["id"], "package_sha256": sha(el.encode())}, "operationsklasse": "skelet"}   # en overgang har ingen pakke
        m["manifest_content_sha256"] = bim._sha(m)
        fil = self.rod / f"{navn}-{time.time_ns()}.json"
        skriv_json(fil, m)
        return fil

    @staticmethod
    def synlige(t: dict) -> dict:
        return {"personer": t["importens_synlige"], "biografier": t["importens_udgivne_biografier"], "slægter": t["importens_aktive_slaegter"]}

    def afvigelser(self, t: dict, ventet: dict) -> list:
        """(kode, tekst) for hver ting, der ikke er, som den skal være: kun antal."""
        ud = [("IMPSTART_SYNLIGHED", f"synlige er {self.synlige(t)}, skulle være {ventet}")] if self.synlige(t) != ventet else []
        return ud + [("IMPSTART_IMPORTEN_BRYDER_REGEL", f"{f} er {t[f]}, skulle være 0") for f in ("importens_levende", "importens_fremmede_medlemskaber") if t[f]]

    def overgang(self, navn: str) -> None:
        """udgiv eller skjul: prøves først (rulles tilbage), så ja, så skrivning og kontrol af, hvad læserne kan se. Kun udgiv har forudsætninger."""
        foer, efter, klasse = OVERGANGE[navn]
        udgiv, t = navn == "udgiv", self.tilstand()
        st = t["import"] and t["import"]["status"]
        krav(st in (*foer, efter), "IMPSTART_STATUS", f"importen har status {st}; {navn} kræver {' eller '.join(foer)}. Intet er ændret")
        n = {"personer": t["skriv"].get("INSERT person", 0), "biografier": t["skriv"].get("INSERT narrative", 0), "slægter": t["skriv"].get("INSERT slaegt", 0)}
        intet = dict.fromkeys(n, 0)
        if st == efter:   # fx en forbindelse, der røg, efter at databasen havde skrevet: kontrollér, og skriv ikke igen
            self.efterkontrol(navn, t, n if udgiv else intet)
            print(f"OK {navn}: er allerede sket; importens status er {st}, og der er ikke skrevet noget igen")
            return
        if udgiv:
            krav(self.faerdige() == list(GRUPPER), "IMPSTART_RAEKKEFOELGE", "importens trin er ikke alle færdige; intet er udgivet")
            if st == "skrevet":
                self.tjek_antal("efter familier")
            if b := self.backup(t):
                print(f"{'STOP' if self.prod else 'BEMÆRK'} backup: {b}", file=sys.stderr)
                krav(not self.prod, "IMPSTART_FOER", "der skal være en frisk backup før udgivelsen; intet er ændret")
        for kode, tekst in self.afvigelser(t, intet if udgiv else n):
            krav(not udgiv, kode, f"{tekst}. Intet er ændret; se {RUNBOOK}")
            self.advar(f"{kode}: {tekst}; der fortsættes, for skjul er netop vejen tilbage")
        self.analyser(tilbage=not udgiv)
        payload = {"status_foer": st, "overgang_nr": t["overgang_nr"]}
        fil, preview = self.overgangsmanifest(navn, klasse, payload), bim._sha({**payload, "antal": n})   # jaet bindes til de viste antal
        try:
            self.r(f"{navn}-proeve", *self.apply_arg(fil, preview, tilbage=not udgiv), "--dry-run")
        except Stop as fejl:
            if any(k in str(fejl) for k in ("IMPORT_SKJUL_NARRATIV_AENDRET", "NARRATIVE_PUBLICATION_EVENT_STATE_DRIFT")):
                self.roerte_biografier()
            raise
        hvad = ", ".join(f"{v} {k}" for k, v in n.items())
        print(f"NÆSTE {navn}: {hvad}; prøven lykkedes og er rullet tilbage")
        if self.prod:
            spoerg_ja(f"PROD: {'gør' if udgiv else 'skjul'} {hvad}{' synlige for alle læsere' if udgiv else ' for læserne igen'}?")
        self.r(f"{navn}-skriv", *self.apply_arg(fil, preview, tilbage=not udgiv), "--apply", "--authorization", json.dumps(self.udsted(navn, fil, preview)))
        t = self.tilstand()
        krav(t["import"]["status"] == efter, "IMPSTART_STATUS", f"importen har status {t['import']['status']}, ventede {efter}")
        self.efterkontrol(navn, t, n if udgiv else intet)
        print(f"OK {navn}: importens status er {efter}; {hvad}")
        self.vis_basen(t)

    def efterkontrol(self, navn: str, t: dict, ventet: dict) -> None:
        """Hvad kan læserne se nu? Efter udgiv standser enhver afvigelse; efter skjul og fortryd kun, at noget stadig er synligt."""
        for kode, tekst in self.afvigelser(t, ventet):
            krav(navn != "udgiv" and kode != "IMPSTART_SYNLIGHED", kode, f"{tekst}. {'Kør skjul' if navn == 'udgiv' else 'Noget er stadig synligt'}; se {RUNBOOK}")
            self.advar(f"{kode}: {tekst}. Importen er {t['import']['status']}")

    def roerte_biografier(self) -> None:
        """Serveren skjuler ikke, når en af importens biografier er udgivet på ny, eller personen er ændret (fx til levende). Personerne skrives i den private mappe."""
        ider = json.loads(self.psql("roerte-biografier", HER / "roerte_biografier.sql", noegle=NOEGLE))
        fil = self.rod / "roerte-biografier.txt"
        skriv(fil, "".join(f"/person/{i}\n" for i in ider))
        print(f"STOP {len(ider)} biografier er udgivet på ny, eller personen er ændret af en redaktør. Personerne står i {fil}. Gør, som der står i {RUNBOOK} under »Når skjul bliver afvist«", file=sys.stderr)

    @staticmethod
    def vis_basen(t: dict) -> None:
        print("ANTAL basen: " + ", ".join(f"{k} {v}" for k, v in t["basen"].items()))

    def udfoer(self, trin: str) -> None:
        """Ét skrivende trin: kontroller, kør, kontrollér antal, og notér først da trinnet som færdigt. Alt, der kan afvises uden databasen, kommer før forbind."""
        self.tjek_vagter()
        self.tjek_filer()
        if not self.tjek_raekkefoelge(trin):
            print(f"OK {trin}: er allerede færdigt; intet er kørt")
            return
        if self.prod:
            tjek_terminal()
        self.forbind()
        foer = self.tilstand()
        st = foer["import"] and foer["import"]["status"]
        krav(trin == "opret" or st == "delvist skrevet" or (trin == "kilder" and st == "forberedt") or (trin == "familier" and st == "skrevet"), "IMPSTART_STATUS",
             f"importens status er {st}; trinnet kan ikke køres" + (". En fortrudt import skal genåbnes, og det er en ny aftale" if st == "fortrudt" else ""))
        t0 = time.time()
        {"opret": self.opret, "kilder": self.kildetrin, "laesning": self.laesning, "placering": self.placering, "kandidater": self.kandidater,
         "personer": lambda: self.rygrad("personer"), "aegtefaeller": lambda: self.rygrad("aegtefaeller"), "familier": self.familier}[trin]()
        t = self.tjek_antal(f"efter {trin}")
        skriv_json(self.rod / "faerdige-trin.json", [*self.faerdige(), trin])
        for k, v in t["basen"].items():
            if k.startswith("change_"):
                continue
            egen = t["skriv"].get(f"INSERT {k}", 0) - foer["skriv"].get(f"INSERT {k}", 0) if k != "levende" else 0
            aendring = v - foer["basen"][k]
            if aendring or egen:
                print(f"ANTAL {k}: {foer['basen'][k]} -> {v} (importen {egen})" + ("" if aendring == egen else "  BEMÆRK: en anden har også ændret basen"))
        naeste = next((g for g in GRUPPER if g not in self.faerdige()), None)
        print(f"OK {trin} er færdigt ({time.time() - t0:.0f} s). Næste: {naeste or 'gennemsynet i Redaktionen; importen er skjult for læserne, til den udgives'}")


def main(argv: "list[str] | None" = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("maal", help="prod eller lokal:<base>")
    ap.add_argument("trin", nargs="?", choices=["klargoer", *GRUPPER, *OVERGANGE, "fortryd"])
    ap.add_argument("--foer", action="store_true", help="før-kontrol; læser kun")
    ap.add_argument("--status", action="store_true", help="hvor er vi; læser kun")
    ap.add_argument("--jeg-mener-det", action="store_true", help="kræves af hvert trin, der skriver i databasen")
    ap.add_argument("--rendition"), ap.add_argument("--slaegt-tekster"), ap.add_argument("--ark")
    ap.add_argument("--s3", help="mappen med s3-person_post/cache og s3-slaegt_tekst/cache")
    ap.add_argument("--svar", action="append", default=[])
    ap.add_argument("--skriv-maaling", type=Path, help="kun lokal kopi: skriv antal til en ny forventet.json i stedet for at sammenligne")
    a = ap.parse_args(argv)
    if not re.fullmatch(r"prod|lokal:[a-z][a-z0-9_]*", a.maal) or sum((bool(a.trin), a.foer, a.status)) != 1:
        ap.error("skriv målet (prod eller lokal:<base>) og præcis ét trin")
    if a.trin == "klargoer" and not (a.rendition and a.slaegt_tekster and a.ark and a.s3 and a.svar):
        ap.error("klargoer kræver --rendition, --slaegt-tekster, --ark, --s3 og mindst ét --svar")
    prod, skriver = a.maal == "prod", a.trin in (*GRUPPER, *OVERGANGE, "fortryd")
    if skriver and not a.jeg_mener_det:
        print("STOP IMPSTART_FLAG_MANGLER: trinnet skriver i databasen og kræver --jeg-mener-det; intet er kørt", file=sys.stderr)
        return 2
    rod = os.environ.get("IMPSTART_PRIVAT_ROD")
    if prod and (rod is not None or a.skriv_maaling):
        print("STOP IMPSTART_TESTFLAG: IMPSTART_PRIVAT_ROD og --skriv-maaling er kun tilladt med lokal:; intet er kørt", file=sys.stderr)
        return 2
    os.umask(0o077)
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(line_buffering=True)
    i, laas = None, None
    try:
        privat = Path(rod or Path.home() / ".private") / "7b-importstart"
        f = None if a.skriv_maaling or a.trin in TILBAGE else laes(HER / "forventet.json")
        i = Importstart(a.maal, f, privat, a.skriv_maaling)
        if skriver and a.trin not in TILBAGE:
            i.tjek_vagter()
        if a.skriv_maaling and a.skriv_maaling.exists():
            i.maalt = laes(a.skriv_maaling)["trin"]
        laas = i.aabn_rod(a.trin in TILBAGE)
        try:
            fcntl.flock(laas, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            krav(a.trin == "skjul", "IMPSTART_KOERER_ALLEREDE", "et andet vindue kører importstart mod samme mål")
            i.advar("et andet vindue kører importstart mod samme mål; der fortsættes, og databasens egne låse gælder")
        if a.trin == "klargoer":
            i.klargoer(a)
        elif a.trin in GRUPPER:
            i.udfoer(a.trin)
        else:
            if skriver and prod:
                tjek_terminal()
            if a.foer or a.trin == "udgiv":
                i.tjek_filer()
            i.forbind(a.trin in TILBAGE)
            {"fortryd": i.fortryd, **{o: (lambda o=o: i.overgang(o)) for o in OVERGANGE}, None: i.foer if a.foer else i.status}[a.trin]()
        return 0
    except Stop as fejl:
        print(f"STOP {fejl}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("STOP IMPSTART_AFBRUDT: kør --status og derefter samme trin igen; det, der er skrevet, skrives ikke to gange", file=sys.stderr)
        return 1
    except Exception as fejl:   # kun fejlens art og stedet i koden: beskeden kan rumme data
        sted = next((f"{Path(r.filename).name}:{r.lineno}" for r in reversed(traceback.extract_tb(fejl.__traceback__)) if Path(r.filename).parent in (HER, S)), "ukendt sted")
        print(f"STOP IMPSTART_UVENTET: {type(fejl).__name__} i {sted}. Kør --status, og derefter samme trin igen; sker det igen, så stop, og vis linjen", file=sys.stderr)
        return 1
    finally:
        if a.skriv_maaling and i is not None and i.kilder.is_dir():
            s3 = i.maalt.pop("s3_input", None) or (laes(a.skriv_maaling).get("s3_input") if a.skriv_maaling.exists() else None)
            skriv_json(a.skriv_maaling, {"kode_sha256": kode_sha(), "kilder": kilde_shaer(i.kilder), "s3_input": s3, "trin": i.maalt})


if __name__ == "__main__":
    sys.exit(main())

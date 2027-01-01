#!/usr/bin/env python3
"""Fører ÉN trykt præsensliste fra plan.json til et udgivet tillæg, trin for trin (#883). Vejledning: docs/runbooks/praesensliste-import.md.

    python3 tools/praesensliste-import/liste.py <trin> --mappe <listens private mappe> (--kopi <lokal base> | --prod) [--skriv] [--jeg-mener-det]

Trinnene i rækkefølge; hvert af dem kan køres igen:
  kilde      listens kilderække og dens mærke som sletbar bogtekst (mærket kan ikke fjernes)
  opret      profilerne og importen
  forbered   bogens tekst, klausuler, personaer og forslag; private rækker, som ingen læser ser
  ark        arket, spoergsmaal.txt og den tomme svarfil kernesvar.json
  synlighed  hvem ville skifte synlighed, hvis arket blev udgivet? (rulles altid tilbage)
  proev      frisk statistik, eftersyn, pakke og prøvekørsel, der rulles tilbage
  udgiv      som proev, og så skrivningen
  efter      status, antal rækker og hvem læserne ser, holdt op mod før (læser kun)
  fortryd    hele tillægget tilbage, med prøvekørsel først
Uden for rækkefølgen: status (læser kun) viser, hvad basen selv siger. Brug den efter en tabt forbindelse.

Uden --skriv er alt en prøve, der rulles tilbage. Mod prod kræver en skrivning også --jeg-mener-det og en frisk sikkerhedskopi.
Mappen rummer plan.json, importklar.json og liste.json:
  {"noegle": "…", "kilde": {"titel": "…", "udgave": "…", "aar": 1901}, "maerke": "…", "citat": "…, s. {page_from}", "stamtavle": {"id": 1, "udgave": "…"},
   "plan_udgave": "<udgave i plan.json>"}
Alt, der er lavet af en base, ligger i mappens undermappe for den base; dens tilstand.json siger, hvad der er gjort. Basen selv er altid den, der afgør det.

Udskriften bærer kun antal, id'er, summer og koder. Alt andet står i private filer (0600) i undermappens log.
Exitkode: 0 færdig, 1 stoppet, 3 udfaldet af en skrivning er ukendt."""
from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from collections import Counter
from pathlib import Path

HER = Path(__file__).resolve().parent
REPO = HER.parents[1]
S = REPO / ".claude/skills/daa-extract/scripts"
L = REPO / ".claude/skills/daa-presens/scripts"
sys.path[:0] = [str(S), str(L)]
import build_import_manifest as bim  # noqa: E402
import lokal_kopi as lk  # noqa: E402
import presens_forslag as pf  # noqa: E402
import tillaeg_pakke  # noqa: E402
from presens_tillaeg import TillaegFejl  # noqa: E402
from private_io import write_private_new, write_private_replace  # noqa: E402

TRIN = ("kilde", "opret", "forbered", "ark", "synlighed", "proev", "udgiv", "efter", "fortryd", "status")
SKRIVENDE = ("kilde", "opret", "forbered", "udgiv", "fortryd")
FORBERED = ("kilde", "klausul", "persona", "forslag")
#: Navnet i pg_stat_activity. Er det i gang fra en tidligere kørsel, er dens udfald ikke afgjort.
APP = "praesensliste-import"
#: Serveren stopper transaktionen efter 360 sekunder (tidsgraense_ms i apply_tillaeg.R). Halvdelen: prods server svinger, og skrivningen må ikke ramme grænsen, når prøven ikke gjorde.
#: Målt i prod 2026-12-31 med 81 personer: 143 og 155 sekunder mod 25-50 på en lokal kopi. Næsten hele tiden går til at tælle, hvad gæst og medlem kan se.
GRAENSE_SEK = 180.0
KOPI = REPO / "tools/sikkerhedskopi/sikkerhedskopi.zsh"
CERTIFIKAT = REPO / "tools/sikkerhedskopi/supabase-ca.crt"
AUTORISER = REPO / "tools/7b-importstart/autoriser.R"
#: De eneste variabler, en underproces får med fra operatørens miljø. Forbindelsen sættes altid her.
MILJOE = ("PATH", "HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "R_LIBS_USER", "R_LIBS")
AABNE = ("forberedt", "delvist skrevet")
FORM = {"noegle": str, "maerke": str, "citat": str, "plan_udgave": str, "kilde": dict, "stamtavle": dict}
KODE = re.compile(r"\b[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+\b")
#: psql's og libpq's ord for en forbindelse, der røg, eller som serveren selv lukkede.
TABT = re.compile(r"FATAL|connection to server|server closed the connection|could not (receive|send) data|SSL SYSCALL|SSL connection|Lost connection|connection not open|terminating connection", re.I)

FORKLARING = {
    "LISTE_LAAS": "en anden kørsel er i gang i samme mappe",
    "LISTE_KILDE_UDEN_NOEGLE": "basen har allerede en præsensliste med samme udgave og uden nogen nøgle; det kan være den samme liste, så se på den, før der laves en kilde til",
    "LISTE_KILDE_ANDET_INDHOLD": "kilden med listens nøgle har en anden titel, udgave eller et andet år end liste.json",
    "LISTE_PLAN_UDGAVE": "plan_udgave i liste.json er ikke udgaven i plan.json; en af filerne hører til en anden liste",
    "LISTE_PROFIL_DRIFT": "basen har en profil med samme navn og et andet indhold",
    "IMPORT_NOEGLE_KONFLIKT": "importen findes med samme nøgle, men en anden kilde eller andre profiler",
    "EKSPORTEN_ER_EN_ANDEN": "importklar.json er ikke den eksport, planen er lavet af",
    "FORSLAGSPROFIL_PASSER_IKKE": "profilerne er lavet af en anden plan",
    "KORT_UBESVARET": "et spørgsmål i kernesvar.json mangler svar",
    "SVAR_UDEN_HVEM": "feltet hvem i kernesvar.json er tomt",
    "SVAR_ANDEN_VERSION": "kernesvar.json hører til en anden plan",
    "SVAR_ANDET_SPOERGSMAAL": "et spørgsmål er ændret, siden der blev svaret; kør trinnet ark igen",
    "ARK_IKKE_GODKENDT": "en gruppe i arket er ikke godkendt",
    "KOBLING_FLYTTET": "en af stamtavlens poster er koblet til en anden person, siden arket blev lavet; lav arket igen",
    "ARK_MAPPE_I_GIT": "listens mappe ligger i git og er ikke ignoreret; flyt den",
    "TILLAEG_ARK_FREMMED": "arket er ikke det, tillægget er udgivet med",
    "TILLAEG_VISNING_AENDRET": "en persons gemte navn, titel eller leveår ville ændre sig på en måde, arket ikke viste; lav arket igen",
    "TILLAEG_GRUNDLAG_AENDRET": "noget om personerne er ændret, siden arket blev lavet; lav arket igen",
    "TILLAEG_TIDSGRAENSE": "serveren stoppede kørslen ved tidsgrænsen. Er basens statistik gammel, tager den meget længere: kør trinnet igen med frisk statistik (i prod med --jeg-mener-det)",
    "TILLAEG_STATUS": "importens status passer ikke til trinnet",
}


class Stop(Exception):
    def __init__(self, kode: str, besked: str = "", ukendt: bool = False):
        self.kode, self.besked, self.ukendt = kode, besked or forklar(kode), ukendt
        super().__init__(f"{kode}: {self.besked}")


def krav(ok: object, kode: str, besked: str = "") -> None:
    if not ok:
        raise Stop(kode, besked)


def forklar(kode: str) -> str:
    """Kodens ene linje: vores egen eller programmets (tillaeg_forklaring i apply_tillaeg.R)."""
    if kode in FORKLARING:
        return FORKLARING[kode]
    m = re.search(rf'^  {re.escape(kode)} = "([^"]+)"', (S / "apply_tillaeg.R").read_text(encoding="utf-8"), re.M)
    return m[1] if m else "se den private fil"


_KENDTE: "set | None" = None


def koder(tekst: str) -> list:
    """De koder i en udskrift, der står i programmernes egen kode. Et navn med store bogstaver og understreg er ikke nok til at blive vist."""
    global _KENDTE
    if _KENDTE is None:
        filer = [*S.glob("*.R"), *S.glob("*.py"), *S.glob("*.sql"), *L.glob("*.py"), *HER.glob("*.sql"), HER / "liste.py", AUTORISER]
        _KENDTE = {k for f in filer if not f.name.startswith("test_") for k in KODE.findall(f.read_text(encoding="utf-8"))}
    return list(dict.fromkeys(k for k in KODE.findall(tekst) if k in _KENDTE))


def sha(data: "bytes | Path") -> str:
    return hashlib.sha256(data.read_bytes() if isinstance(data, Path) else data).hexdigest()


def laes(sti: Path):
    return json.loads(sti.read_text(encoding="utf-8"))


def skriv(sti: Path, data) -> None:
    write_private_replace(sti, data if isinstance(data, (str, bytes)) else json.dumps(data, ensure_ascii=False, sort_keys=True, indent=1) + "\n")


def psql_tekst(v: object) -> str:
    """En værdi til psql's \\set, i enkelte anførselstegn på én linje. Dér læses kun '' og omvendt skråstreg særligt; :navn og `kommando` er almindelig tekst."""
    for fra, til in (("\\", "\\\\"), ("'", "\\'"), ("\n", "\\n"), ("\r", "\\r")):
        v = str(v).replace(fra, til)
    return f"'{v}'"


def tabt(kode: int, fejl: str) -> bool:
    """Røg forbindelsen, eller blev programmet slået ihjel? psql slutter med 2, når forbindelsen er væk, og med 3, når serveren sagde nej."""
    return kode == 2 or kode < 0 or kode > 128 or TABT.search(fejl) is not None


def synlighedsskift(udskrift: str) -> dict:
    """{læser: {art: (antal, id'er)}} af programmets TILLAEG_VAEKST-svar. Programmet nævner højst 20 id'er og skriver, hvor mange der er flere."""
    ud: dict = {}
    for laeser, art, ider, flere in re.findall(r"\b(anon|medlem) person (bliver synlig|bliver skjult): (-?\d+(?:, -?\d+)*)(?: og (\d+) til)?", udskrift):
        liste = [int(i) for i in ider.split(", ")]
        ud.setdefault("gæst" if laeser == "anon" else "medlem", {})[art] = (len(liste) + int(flere or 0), liste)
    return ud


def maalestok(ark: dict, forslag: dict) -> dict:
    """Det i arket, der kan sammenlignes på tværs af to baser: antal af hver slags. Id'er og summer over dem kan ikke."""
    slags = {f["noegle"]: f["praedikat"] for f in forslag["forslag"]}
    n = Counter({"personer": len(ark["personer"])})
    n.update(f"{f['udfald']} {slags[f['noegle']]}" for f in ark["fakta"])
    n.update(f"familie {slags[v['noegle']]}" for v in ark["vielser"])
    n.update(f"udeladt {d['praedikat']} {d['grund']}" for d in ark["dispositioner"])
    return dict(sorted(n.items()))


def forventet_i_public(ark: dict) -> dict:
    """Nye rækker i public, regnet af arket alene."""
    nye, alle = sum(f["udfald"] == "nyt" for f in ark["fakta"]) + len(ark["vielser"]), len(ark["fakta"]) + len(ark["vielser"])
    return {k: v for k, v in {"public.fact": nye, "public.conclusion": nye, "public.assertion": alle, "public.citation": alle}.items() if v}


def tjek_kopiproeve(mappe: Path, plan: str, liste: str, stok: dict) -> str:
    """Navnet på en kopi, hvor den samme plan og liste.json er prøvet grønt med de samme antal. Ellers stop."""
    fundet, afviger = [], []
    for f in sorted(mappe.glob("kopi-*/tilstand.json")):
        p = laes(f).get("trin", {}).get("proev") or {}
        if p.get("tilstand") == "faerdig" and p.get("plan_sha256") == plan:
            if p.get("liste_sha256") != liste:
                print(f"AFVIGER liste.json: {f.parent.name} er prøvet med en anden udgave af filen")
                continue
            (fundet if p["maalestok"] == stok else afviger).append((f.parent.name, p["maalestok"]))
    for navn, andet in [] if fundet else afviger:
        for k in sorted({*andet, *stok}):
            if andet.get(k, 0) != stok.get(k, 0):
                print(f"AFVIGER {k}: {navn} {andet.get(k, 0)}, prod {stok.get(k, 0)}")
    krav(fundet, "LISTE_IKKE_PROEVET_PAA_KOPI", "den samme plan og liste.json er ikke prøvet grønt på en kopi med de samme antal; kør proev --kopi først")
    return fundet[-1][0]


# --- forbindelsen ------------------------------------------------------------------------------------------------------------------------------

def rent_miljoe() -> dict:
    return {k: os.environ[k] for k in MILJOE if os.environ.get(k)}


def kopi_miljoe(base: str) -> dict:
    """En lokal base over en unix-socket. PGHOST og PGPORT må vælge soklen; alt, der kan pege et andet sted hen, stopper."""
    egne = {k: v for k, v in os.environ.items() if k.startswith("PG") or k == "DATABASE_URL"}
    try:
        return lk.lokalt_miljoe({**rent_miljoe(), **egne, "PGHOST": os.environ.get("PGHOST") or "/tmp", "PGDATABASE": base})
    except lk.LokalKopiFejl as fejl:
        raise Stop(lk.KODE, str(fejl)) from None


def prod_miljoe(renviron: "Path | None" = None) -> dict:
    """Prod fra ~/.Renviron alene: ingen PG*-variabel fra operatørens skal er med. Projekt-id'et skal stå i forbindelsen, og certifikatet kontrolleres."""
    sys.path.insert(0, str(REPO / "tools/7b-importstart"))
    import importstart
    try:
        v = importstart.supabase_miljoe(renviron or Path.home() / ".Renviron")
    except importstart.Stop as fejl:
        raise Stop("LISTE_FORBINDELSE", fejl.besked) from None
    krav(CERTIFIKAT.is_file(), "LISTE_FORBINDELSE", "certifikatet tools/sikkerhedskopi/supabase-ca.crt mangler")
    return {**rent_miljoe(), **v, "PGSSLMODE": "verify-full", "PGSSLROOTCERT": str(CERTIFIKAT), "PGCONNECT_TIMEOUT": "20"}


class Liste:
    def __init__(self, mappe: Path, kopi: "str | None", skriver: bool, mener_det: bool):
        self.mappe, self.kopi, self.prod, self.skriver, self.mener_det = mappe, kopi, kopi is None, skriver, mener_det
        krav(mappe.is_dir(), "LISTE_MAPPE", "mappen findes ikke")
        krav(not mappe.stat().st_mode & 0o077, "LISTE_MAPPE", "mappen kan læses af andre; kør chmod 700 på den")
        for f in ("liste.json", "plan.json", "importklar.json"):
            krav((mappe / f).is_file(), "LISTE_MAPPE", f"{f} mangler i mappen")
        try:
            pf.privat_mappe(mappe / "plan.json")
            self.plan = pf.laes_plan(pf.laes_fil(mappe / "plan.json"))
        except TillaegFejl as fejl:
            raise Stop((koder(str(fejl)) or ["LISTE_PLAN"])[0]) from None
        try:
            self.k = laes(mappe / "liste.json")
            ok = set(self.k) == set(FORM) and all(isinstance(self.k[f], t) for f, t in FORM.items()) and all(self.k[f].strip() for f in ("maerke", "citat"))
            ok = ok and set(self.k["kilde"]) == {"titel", "udgave", "aar"} and type(self.k["kilde"]["aar"]) is int and set(self.k["stamtavle"]) == {"id", "udgave"}
            ok = ok and all(isinstance(self.k[a][b], str) and self.k[a][b].strip() for a, b in (("kilde", "titel"), ("kilde", "udgave"), ("stamtavle", "udgave")))
            ok = ok and type(self.k["stamtavle"]["id"]) is int and re.fullmatch(r"[a-z0-9][a-z0-9-]*", self.k["noegle"])
        except (ValueError, KeyError, TypeError):
            ok = False
        krav(ok, "LISTE_JSON", "liste.json har ikke de rigtige felter; se øverst i liste.py")
        # Kildens titel og mærke kan ikke tages tilbage, så en fil fra en anden liste skal stoppe, før noget skrives.
        krav(self.k["plan_udgave"] == self.plan["udgave"], "LISTE_PLAN_UDGAVE")
        self.liste_sha = sha(mappe / "liste.json")
        self.rod = mappe / ("prod" if self.prod else f"kopi-{kopi}")
        krav(self.prod or re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", kopi), lk.KODE, "--kopi skal være navnet på en lokal base")
        for m in (self.rod, self.rod / "log"):
            m.mkdir(mode=0o700, exist_ok=True)
        self.env: dict = {}
        self.nr = 0
        #: Den seneste skrivning, der er sat i gang. Fra da af siger en afbrydelse intet om, hvad basen har.
        self.skrivning: "str | None" = None

    def fil(self, navn: str) -> Path:
        return self.rod / navn

    # --- tilstandsfilen: et løfte, som basen altid efterprøver --------------------------------------------------------------------------------
    @property
    def tilstand(self) -> dict:
        return laes(self.fil("tilstand.json")) if self.fil("tilstand.json").exists() else {"trin": {}}

    def noter(self, trin: "str | None" = None, vaerdi: "dict | None" = None, **felter) -> None:
        t = self.tilstand | felter
        if trin:
            t["trin"] = {k: v for k, v in t["trin"].items() if k != trin} | ({trin: vaerdi} if vaerdi else {})
        skriv(self.fil("tilstand.json"), t)

    # --- underprocesser ----------------------------------------------------------------------------------------------------------------------
    def log(self, navn: str, ud: str, fejl: str) -> Path:
        self.nr += 1
        sti = self.rod / "log" / f"{time.time_ns() // 1_000_000}-{self.nr:02d}-{navn}.txt"
        write_private_new(sti, f"--- ud\n{ud}\n--- fejl\n{fejl}\n")
        return sti

    def koer(self, navn: str, argv: list, *, ind: "str | None" = None, skriver: bool = False, ok: tuple = (0,)) -> subprocess.CompletedProcess:
        """Et program i kæden. Alt, det skriver, går i en privat fil. `skriver`: kan det have ændret basen, så siger en tabt forbindelse intet om udfaldet."""
        if skriver:
            self.skrivning = navn
        r = subprocess.run([str(a) for a in argv], input=ind, capture_output=True, text=True, encoding="utf-8", errors="replace", env=self.env, cwd=REPO)
        sti = self.log(navn, r.stdout, r.stderr)
        if r.returncode in ok:
            return r
        fundet = koder(r.stderr) or koder(r.stdout)
        # Exit 3 er psql's egen: databasen svarede med en fejl, og transaktionen er rullet tilbage. Ellers ved vi kun noget, hvis der er en kendt kode.
        if skriver and (tabt(r.returncode, r.stderr) or not fundet and r.returncode != 3):
            raise self.ukendt(navn, sti)
        raise Stop(fundet[0] if fundet else "LISTE_DELTRIN", f"{navn} stoppede: {forklar(fundet[0]) if fundet else 'uden en kendt kode'} (udskrift {sti})")

    def ukendt(self, navn: str, sti: "Path | None") -> Stop:
        return Stop("LISTE_UDFALD_UKENDT", f"udfaldet af {navn} er ukendt: forbindelsen eller programmet blev afbrudt under eller lige efter en skrivning. Vent et minut, og kør status; "
                    f"den siger, hvad basen selv har. Kør derefter samme trin igen{f' (udskrift {sti})' if sti else ''}", ukendt=True)

    def psql(self, navn: str, fil: Path, skriver: bool = False, **var) -> str:
        """Variablerne går ind som \\set på stdin: en kommandolinje kan alle på maskinen læse, og den har en højeste længde."""
        ind = "".join(f"\\set {k} {psql_tekst(v)}\n" for k, v in var.items())
        return self.koer(navn, ["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", *(() if self.prod else ("-f", lk.VAGT)), "-f", "-", "-f", fil], ind=ind, skriver=skriver).stdout

    def hent(self, navn: str, fil: Path, ud: str, **var) -> dict:
        """Et opslag, hvis svar rummer navne: gennem `presens_kernark.py gem` til en privat fil."""
        self.koer(f"gem-{navn}", [sys.executable, L / "presens_kernark.py", "gem", "--ud", self.fil(ud)], ind=self.psql(navn, fil, **var))
        return laes(self.fil(ud))

    def py(self, script: str, *arg, sti: Path = L) -> str:
        return self.koer(f"{Path(script).stem}-{arg[0] if arg and not str(arg[0]).startswith(('-', '/')) else 'koer'}", [sys.executable, sti / script, *arg]).stdout

    def r(self, navn: str, script: Path, *arg, **valg) -> subprocess.CompletedProcess:
        return self.koer(navn, ["Rscript", "--vanilla", script, *arg], **valg)

    # --- basen -------------------------------------------------------------------------------------------------------------------------------
    def forbind(self) -> None:
        self.env = prod_miljoe() if self.prod else kopi_miljoe(self.kopi)
        self.env |= {"PGAPPNAME": APP, "PGCLIENTENCODING": "UTF8", "R_ENVIRON_USER": os.devnull, "R_PROFILE_USER": os.devnull, "PYTHONDONTWRITEBYTECODE": "1"}
        self.maal = json.loads(self.psql("maal", S / "maal.sql"))
        gemt = self.tilstand.get("maal")
        krav(gemt in (None, self.maal), "LISTE_FORKERT_BASE", f"{self.rod.name} hører til en anden database med samme navn, end du er forbundet til; brug en ny mappe til listen")
        if gemt is None:
            self.noter(maal=self.maal)
        skriv(self.fil("maal.json"), self.maal)
        self.nu = self.basen()
        krav(len(self.nu["redaktoerer"]) == 1, "LISTE_REDAKTOER", f"der skal være præcis én redaktør i basen; der er {len(self.nu['redaktoerer'])}")
        self.env["DAA_REIMPORT_ACTOR_ID"] = self.nu["redaktoerer"][0]
        krav(self.nu["stamtavle"], "LISTE_STAMTAVLE", "stamtavlens id og udgave i liste.json passer ikke til en kilde i basen")
        print(f"OK forbindelse: {'prod' if self.prod else 'kopien ' + self.kopi}")

    def basen(self) -> dict:
        return json.loads(self.psql("tilstand", HER / "tilstand.sql", noegle=self.k["noegle"], stamtavle=self.k["stamtavle"]["id"], stamtavle_udgave=self.k["stamtavle"]["udgave"], app=APP))

    def kraev_ledig(self) -> None:
        """En tidligere kørsel, der stadig arbejder i basen, skal være færdig først."""
        for _ in range(6):
            if not self.nu["i_gang"]:
                break
            time.sleep(1)
            self.nu = self.basen()
        krav(not self.nu["i_gang"], "LISTE_STADIG_I_GANG", "en tidligere kørsel arbejder stadig i basen, så dens udfald er ikke afgjort; vent et par minutter")

    def statistik(self) -> None:
        """Frisk statistik før enhver kørsel af hele tillægget; uden den kan den ramme serverens tidsgrænse. I prod kun med --jeg-mener-det."""
        if self.prod and not self.mener_det:
            print("BEMÆRK statistikken i prod er ikke opdateret; det kræver --jeg-mener-det. Kørslen kan være langsommere end ellers og ramme tidsgrænsen")
            return
        self.kraev_ledig()
        self.psql("analyse", HER / "analyse.sql")

    def kraev_skrivning(self) -> None:
        """Alt, der skal være på plads, før noget skrives. Kaldes, før trinnet begynder."""
        self.kraev_ledig()
        if not self.prod:
            return
        krav(self.mener_det, "LISTE_FLAG_MANGLER", "en skrivning i prod kræver --jeg-mener-det")
        ud = self.sikkerhedskopi()
        krav(re.search(r"^OK kopi_frisk: .", ud, re.M) and re.search(r"^OK kopi_sha256: [0-9a-f]{64}$", ud, re.M), "LISTE_SIKKERHEDSKOPI",
             "der er ingen frisk sikkerhedskopi; tag en (docs/runbooks/sikkerhedskopi.md)")
        print("OK sikkerhedskopi: frisk")

    def sikkerhedskopi(self) -> str:
        # Scriptet finder selv sin forbindelse; det skal ikke have vores.
        r = subprocess.run([str(KOPI), "kraev-frisk"], capture_output=True, text=True, env=rent_miljoe())
        self.log("kraev-frisk", r.stdout, r.stderr)
        return r.stdout if r.returncode == 0 else ""

    def importen(self) -> dict:
        krav(self.nu["import"], "LISTE_RAEKKEFOELGE", "importen findes ikke i basen; kør kilde og opret med --skriv først")
        return self.nu["import"]

    def kraev_plan(self) -> None:
        """Bogens tekst og forslag i basen er planens. En anden plan kan ikke bruges til det, der allerede står der."""
        gemt = self.tilstand.get("plan_sha256")
        krav(gemt in (None, self.plan["plan_sha256"]), "LISTE_PLAN_AENDRET", "plan.json er en anden end den, importen er lavet med; læg den gamle tilbage, eller følg vejledningens afsnit »Planen er ændret«")
        krav(self.tilstand.get("liste_sha256") in (None, self.liste_sha), "LISTE_JSON_AENDRET", "liste.json er ændret, siden importen blev oprettet; læg den gamle tilbage")

    def aaben(self, trin: str) -> bool:
        """Kan der stadig skrives på arket? Er tillægget udgivet, er der intet at gøre i trinnet; er det skjult eller fortrudt, kan trinnet ikke bruges."""
        status = self.importen()["status"]
        krav(status not in ("skjult igen", "fortrudt"), "TILLAEG_STATUS", f"importens status er »{status}«, så {trin} kan ikke bruges")
        if status not in AABNE:
            print(f"OK {trin}: intet at gøre; importens status er »{status}«")
        return status in AABNE

    def kraev_forberedt(self) -> None:
        krav(self.manglende() == [], "LISTE_RAEKKEFOELGE", "forbered er ikke færdig i basen; kør den med --skriv først")

    # --- trinnene ----------------------------------------------------------------------------------------------------------------------------
    def begynd(self, trin: str) -> None:
        if self.skriver:
            self.noter(trin, {"tilstand": "begyndt"})

    def slut(self, trin: str, tekst: str, **felter) -> None:
        if self.skriver:
            self.noter(trin, {"tilstand": "faerdig", **felter})
            print(f"OK {trin}: {tekst}")
        else:
            print(f"OK {trin}, prøve: {tekst}. Rullet tilbage; kør igen med --skriv{' --jeg-mener-det' if self.prod else ''} for at gemme")

    def kilde(self) -> None:
        if (self.nu["kilde"] or {}).get("maerket"):
            print("BEMÆRK kilden og dens mærke findes allerede; indholdet kontrolleres, og intet ændres")
        self.begynd("kilde")
        k = self.k["kilde"]
        svar = json.loads(self.psql("kilde", HER / "kilde.sql", skriver=self.skriver, noegle=self.k["noegle"], titel=k["titel"], udgave=k["udgave"], aar=k["aar"], grund=self.k["maerke"], skriv=int(self.skriver)))
        krav(svar["maerket"] is True, "LISTE_DELTRIN", "kilden er ikke mærket")
        self.slut("kilde", f"kilde {svar['kilde_id']} er mærket som sletbar bogtekst", kilde_id=svar["kilde_id"])

    def profiler(self) -> Path:
        """Profilerne af planen og liste.json. Den fil, importen er lavet med (profiler.json), skiftes først ud, når basen har taget imod."""
        ud = self.fil("profiler-ny.json")
        self.py("presens_forslag.py", "profiler", self.mappe / "plan.json", "--navn", self.k["noegle"], "--citat", self.k["citat"], "--praedikater", ",".join(pf.KAN_FORESLAAS), "--ud", ud)
        return ud

    def opret(self) -> None:
        krav((self.nu["kilde"] or {}).get("maerket"), "LISTE_RAEKKEFOELGE", "kilden findes ikke, eller den er ikke mærket; kør kilde --skriv først")
        self.kraev_plan()
        if self.skriver:
            self.noter(plan_sha256=self.plan["plan_sha256"], liste_sha256=self.liste_sha)
        self.begynd("opret")
        svar = json.loads(self.psql("opret", HER / "opret.sql", skriver=self.skriver, noegle=self.k["noegle"], kilde=self.nu["kilde"]["id"], aktoer=self.nu["redaktoerer"][0],
                                    profiler=json.dumps(laes(self.profiler())["profiler"]), skriv=int(self.skriver)))
        if self.skriver:
            os.replace(self.fil("profiler-ny.json"), self.fil("profiler.json"))
        self.slut("opret", f"import {svar['import_id']} på kilde {self.nu['kilde']['id']}", import_id=svar["import_id"])

    def manglende(self) -> list:
        """De forberedende manifester, basen ikke har. Uden filen kan summen ikke kendes, så antallet af skrevne afgør det."""
        ud = []
        for trin in FORBERED:
            m = self.fil(f"{trin}.json")
            if not m.exists() or laes(m)["manifest_content_sha256"] not in self.nu["manifester"]:
                ud.append(trin)
        return ud

    def forbered(self) -> None:
        imp = self.importen()
        if not self.aaben("forbered"):
            return
        self.kraev_plan()
        mangler = self.manglende()
        krav(len(FORBERED) - len(mangler) == len(self.nu["manifester"]), "LISTE_MANIFEST_FREMMED",
             "basen har et manifest på importen, som ikke er lavet af filerne i mappen; brug den mappe, importen er begyndt i")
        if not mangler:
            print("OK forbered: alle fire er allerede i basen")
            return
        self.begynd("forbered")
        for trin in mangler:
            ekstra = []
            if trin == "persona":
                self.hent("omtaler", L / "presens_omtaler.sql", "omtaler.json", import_id=imp["id"])
                ekstra = ["--omtaler", self.fil("omtaler.json")]
            m = self.fil(f"{trin}.json")
            self.py("presens_forslag.py", "manifest", self.mappe / "plan.json", "--trin", trin, "--profiler", self.profilfil(), "--source-id", imp["source_id"], "--import-id", imp["id"], *ekstra, "--ud", m)
            antal = ", ".join(f"{k} {v}" for k, v in laes(m)["expected_counts"].items() if v)
            preview = bim._sha(laes(m)["operations"])
            self.manifest(trin, m, preview, "--dry-run")
            print(f"OK {trin}, prøve: {antal}")
            if not self.skriver:
                print(f"BEMÆRK resten kan først prøves, når {trin} er skrevet: hvert manifest bygger på det forrige")
                break
            aut = self.autoriser(trin, m, preview)
            self.manifest(trin, m, preview, "--apply", "--authorization", json.dumps(aut), skriver=True)
            print(f"OK {trin}: skrevet")
        if self.skriver:
            self.slaa_op("forbered")
            krav(self.manglende() == [], "LISTE_DELTRIN", "basen har ikke alle fire manifester bagefter; kør status")
        self.slut("forbered", "alle fire er i basen; ingen læser kan se dem" if self.skriver else f"{mangler[0]} kan skrives")

    def profilfil(self) -> Path:
        krav(self.fil("profiler.json").exists(), "LISTE_RAEKKEFOELGE", "profilernes fil mangler i mappen; kør opret med --skriv igen, den ændrer intet i basen")
        return self.fil("profiler.json")

    def manifest(self, trin: str, m: Path, preview: str, *flag, skriver: bool = False) -> None:
        self.r(f"{trin}-{'skriv' if skriver else 'proev'}", S / "apply_reimport.R", "--manifest", m, "--manifest-sha256", sha(m), "--preview-sha256", preview, "--forventet-maal", json.dumps(self.maal),
               *(() if self.prod else ("--lokal-kopi",)), *flag, skriver=skriver)

    def autoriser(self, navn: str, m: Path, preview: str) -> dict:
        ud = self.rod / "log" / f"autorisation-{navn}.json"
        self.r(f"autoriser-{navn}", AUTORISER, "--manifest", m, "--manifest-sha256", sha(m), "--preview-sha256", preview, "--forventet-maal", json.dumps(self.maal), "--ud", ud, skriver=True)
        return laes(ud)

    def arkfiler(self) -> list:
        return [self.mappe / "plan.json", "--profiler", self.fil("profiler.json"), "--forslag", self.fil("forslag-ark.json"), "--visning", self.fil("visning.json"), "--personer", self.fil("personer.json")]

    def ark(self) -> None:
        imp = self.importen()
        if not self.aaben("ark"):
            return
        self.kraev_plan()
        self.kraev_forberedt()
        plan, eksport = self.mappe / "plan.json", self.mappe / "importklar.json"
        self.profilfil()
        # En ny udgave af arket gør den gamle prøve og det gamle svar til fortid; prøven slettes, svaret afgøres nedenfor.
        self.noter("proev")
        self.py("presens_kernark.py", "noder", plan, "--eksport", eksport, "--ud", self.fil("noder.json"))
        self.hent("kendte", L / "presens_kendte.sql", "kendte.json", stamtavle=self.k["stamtavle"]["id"], noder=self.fil("noder.json").read_text(encoding="utf-8"))
        n = json.loads(self.py("presens_kernark.py", "personer", plan, "--eksport", eksport, "--kendte", self.fil("kendte.json"), "--ud", self.fil("personer.json")))
        print("ANTAL personer: " + ", ".join(f"{k} {v}" for k, v in n.items()))
        personer = sorted({p["person_id"] for p in laes(self.fil("personer.json"))["personer"].values()})
        steder = sorted({v["sted"] for v in self.plan["vielser"] if v["sted"]})
        visning = self.hent("visning", L / "presens_visning.sql", "visning.json", import_id=imp["id"], personer=json.dumps(personer), steder=json.dumps(steder, ensure_ascii=False))
        self.hent("forslag", S / "tillaeg_forslag.sql", "forslag-ark.json", import_id=imp["id"], maal=json.dumps(visning["maal"]))
        self.py("presens_kernark.py", "byg", *self.arkfiler(), "--ud", self.fil("ark.html"))
        n = json.loads(self.py("presens_kernark.py", "spoergsmaal", *self.arkfiler(), "--ud", self.fil("spoergsmaal.txt"), "--skabelon", self.fil("skabelon.json")))
        print("ANTAL ark: " + ", ".join(f"{k} {v}" for k, v in n.items()))
        self.svarfil()
        self.noter("ark", {"tilstand": "faerdig", "plan_sha256": self.plan["plan_sha256"]})
        print(f"OK ark: læs {self.fil('spoergsmaal.txt')}, og svar i {self.fil('kernesvar.json')}")

    def svarfil(self) -> None:
        """Et svar må aldrig forsvinde: spørger arket om det samme, bliver det stående; ellers får det gamle et nyt navn."""
        ny, svar = laes(self.fil("skabelon.json")), self.fil("kernesvar.json")
        if svar.exists():
            try:
                gammel = laes(svar)
                samme = gammel["spoergsmaal"] == ny["spoergsmaal"] and set(gammel["svar"]) == set(ny["svar"]) and gammel["plan_sha256"] == ny["plan_sha256"]
                besvaret = any(gammel["svar"].values()) or bool(gammel["hvem"])
            except (ValueError, KeyError, TypeError, AttributeError):
                samme, besvaret = False, True
            if samme:
                if besvaret:
                    print("BEMÆRK spørgsmålene er de samme, så dine svar er beholdt")
                return
            if besvaret:
                gemt = next(p for i in range(1, 10_000) for p in [self.fil(f"kernesvar-gammel-{i}.json")] if not p.exists())
                svar.rename(gemt)
                print(f"BEMÆRK spørgsmålene er ændret; dine gamle svar ligger i {gemt.name}, og kernesvar.json er tom")
        skriv(svar, ny)

    def besvaret_ark(self) -> dict:
        """Svarene → arket til kernen, lavet igen hver gang, så det altid er de svar, der står i filen nu."""
        self.kraev_plan()
        krav(self.fil("kernesvar.json").exists() and self.fil("personer.json").exists(), "LISTE_RAEKKEFOELGE", "der er intet ark; kør trinnet ark først")
        self.py("presens_kernark.py", "ark", *self.arkfiler(), "--svar", self.fil("kernesvar.json"), "--begrundelser", self.fil("afgoerelser.txt"), "--ud", self.fil("ark.json"))
        return laes(self.fil("ark.json"))

    def pakke(self, ark_sti: Path, fortryd: bool = False) -> Path:
        """En ny pakke af arket og basens forslag nu. Samme ark og samme base giver samme bytes."""
        self.hent("forslag", S / "tillaeg_forslag.sql", "forslag-pakke.json", import_id=self.importen()["id"], maal=json.dumps(laes(ark_sti)["maal"]))
        ud = self.rod / f"pakke-{time.time_ns() // 1_000_000}"
        self.py("build_import_manifest.py", "--tillaeg", ark_sti, "--forslag", self.fil("forslag-pakke.json"), "--ud-mappe", ud, *(("--fortryd",) if fortryd else ()), sti=S)
        return ud / "pakke.json"

    def tillaeg(self, navn: str, pakke: Path, *flag, skriver: bool = False, ok: tuple = (0,)) -> subprocess.CompletedProcess:
        r = self.r(navn, S / "apply_reimport.R", "--tillaeg", pakke, "--pakke-sha256", sha(pakke), "--forventet-maal", self.fil("maal.json"), *(() if self.prod else ("--lokal-kopi",)),
                   "--apply" if skriver else "--dry-run", *flag, skriver=skriver, ok=(0, 1, 3, 4))
        fundet = koder(r.stderr)
        if skriver and r.returncode == 1 and (not fundet or fundet[0] == "TILLAEG_STATUS_UKENDT"):
            raise self.ukendt(navn, None)
        if r.returncode == 3:       # basen har gemt; kun svaret mangler, og basen kan spørges
            print("BEMÆRK basen har gemt, men programmets svar kom ikke ud")
        elif r.returncode not in ok:
            krav(False, fundet[0] if fundet else "LISTE_DELTRIN")
        return r

    @staticmethod
    def svar(r: subprocess.CompletedProcess) -> dict:
        try:
            return json.loads(r.stdout[r.stdout.index("{"):])
        except ValueError:
            raise Stop("LISTE_DELTRIN", "programmets svar kunne ikke læses") from None

    def synlighed(self) -> None:
        if not self.aaben("synlighed"):
            return
        self.kraev_forberedt()
        self.besvaret_ark()
        self.statistik()
        r = self.tillaeg("synlighed", self.pakke(self.fil("ark.json")), ok=(0, 1))
        if r.returncode == 0:
            print("OK synlighed: 0 personer skifter synlighed, for gæst og for medlem")
            return
        kode = (koder(r.stderr) or ["LISTE_DELTRIN"])[0]
        skift = synlighedsskift(r.stderr) if kode == "TILLAEG_VAEKST" else {}
        # Ethvert andet stop siger intet om synligheden.
        krav(skift, kode)
        for laeser, arter in skift.items():
            for art, (antal, ider) in arter.items():
                print(f"SKIFT {laeser} {art}: {antal} personer: {', '.join(map(str, ider))}{' (kun de første nævnes)' if antal > len(ider) else ''}")
        raise Stop("LISTE_SYNLIGHED", "tillægget må ikke ændre, hvem der kan ses. Skriv fødsels- eller dødsdatoen for dem i Redaktionen først, og lav arket igen")

    def proev(self) -> "tuple | None":
        """Hele udgivelsen, rullet tilbage. Svaret er pakken og dens note."""
        if not self.aaben("proev"):
            return None
        self.kraev_forberedt()
        self.noter("proev")     # en rød prøve må ikke efterlade en grøn fra før
        ark = self.besvaret_ark()
        self.statistik()
        self.hent("kendte-nu", L / "presens_kendte.sql", "kendte-nu.json", stamtavle=self.k["stamtavle"]["id"], noder=self.fil("noder.json").read_text(encoding="utf-8"))
        self.py("presens_kernark.py", "efterse", self.mappe / "plan.json", "--eksport", self.mappe / "importklar.json", "--kendte", self.fil("kendte-nu.json"), "--personer", self.fil("personer.json"),
                "--ark", self.fil("ark.json"))
        pakke = self.pakke(self.fil("ark.json"))
        svar = self.svar(self.tillaeg("proev", pakke))
        krav(svar.get("status") == "prøvet", "LISTE_DELTRIN", "prøven svarede ikke »prøvet«")
        stok = maalestok(ark, laes(self.fil("forslag-pakke.json")))
        note = {"tilstand": "faerdig", "pakke_sha256": sha(pakke), "ark_sha256": sha(self.fil("ark.json")), "plan_sha256": self.plan["plan_sha256"], "liste_sha256": self.liste_sha,
                "sekunder": float(svar["sekunder"]), "maalestok": stok}
        self.noter("proev", note)
        for k, v in stok.items():
            print(f"ANTAL {k} {v}")
        print(f"MAAL proev {note['sekunder']} s")
        print(f"OK proev: pakke {note['pakke_sha256']} er prøvet og rullet tilbage")
        return pakke, note

    def udgiv(self) -> None:
        imp = self.importen()
        if imp["status"] == "publiceret":
            ark = self.fil("udgivet-ark.json")
            krav(ark.exists() and sha(ark) == imp["ark_sha256"], "TILLAEG_ARK_FREMMED")
            print("OK udgiv: tillægget er allerede udgivet med dette ark; intet er kørt")
            self.noter("udgiv", {"tilstand": "faerdig", "ark_sha256": imp["ark_sha256"]})
            return
        krav(imp["status"] in AABNE, "TILLAEG_STATUS", f"importens status er »{imp['status']}«")
        self.kraev_plan()
        foer = self.tilstand["trin"].get("proev") or {}
        krav(foer.get("tilstand") == "faerdig", "LISTE_RAEKKEFOELGE", "der er ingen grøn prøve mod denne base; kør proev først")
        pakke, note = self.proev()
        krav(note["pakke_sha256"] == foer["pakke_sha256"], "LISTE_PAKKE_AENDRET", "pakken er ikke den, der var grøn i proev: svar, ark eller base er ændret siden. Den nye er nu prøvet; se tallene, og kør udgiv igen")
        krav(note["sekunder"] <= GRAENSE_SEK, "LISTE_FOR_LANGSOM", f"prøven tog {note['sekunder']} s, og grænsen er {GRAENSE_SEK:.0f} s; vent, til serveren er hurtigere, eller del listen")
        if self.prod:
            navn = tjek_kopiproeve(self.mappe, note["plan_sha256"], note["liste_sha256"], note["maalestok"])
            print(f"OK kopiprøve: {navn} er grøn med samme plan, samme liste.json og samme antal af hver slags. Person-, familie- og faktum-id'er, arkets sum og pakkens sum hører til hver sin base og er ikke sammenlignet")
        if not self.skriver:
            print(f"OK udgiv, prøve: alt er klar. Rullet tilbage; kør igen med --skriv{' --jeg-mener-det' if self.prod else ''} for at udgive")
            return
        self.udstedt_og_skrevet("udgiv", pakke, None, lambda: (skriv(self.fil("udgivet-ark.json"), self.fil("ark.json").read_bytes()), skriv(self.fil("synlige-foer.json"), self.synlige())))
        krav(self.nu["import"]["status"] == "publiceret" and self.nu["import"]["ark_sha256"] == note["ark_sha256"], "LISTE_DELTRIN", "basen siger ikke, at arket er udgivet; kør status")
        self.slut("udgiv", "tillægget er udgivet. Kør efter", ark_sha256=note["ark_sha256"])

    def udstedt_og_skrevet(self, trin: str, pakke: Path, preview: "str | None", lige_foer) -> None:
        """Autorisationerne (de lever i 10 minutter), og så den ene transaktion."""
        p = laes(pakke)
        ider = [self.autoriser(f"{trin}-{i}", pakke.parent / m["sti"], m["preview_sha256"] or preview)["id"] for i, m in enumerate(p["manifester"], 1)]
        klar = pakke.with_name("klar.json")
        skriv(klar, bim.artifact_tekst(tillaeg_pakke.med_autorisationer(p, ider, preview)))
        lige_foer()
        self.begynd(trin)
        self.tillaeg(trin, klar, *(("--fortryd",) if trin == "fortryd" else ()), skriver=True, ok=(0, 3))
        self.slaa_op(trin)

    def slaa_op(self, trin: str) -> None:
        """Basens eget svar efter en skrivning. Kan den ikke spørges, er udfaldet ukendt."""
        try:
            self.nu = self.basen()
        except Stop:
            raise self.ukendt(trin, None) from None

    def synlige(self) -> dict:
        svar = json.loads(self.psql("synlige", HER / "synlige.sql"))
        krav(svar.pop("rolle") == "medlem", "LISTE_DELTRIN", "opslaget læste ikke som et medlem")
        return svar

    def efter(self) -> None:
        imp = self.importen()
        print(f"STATUS importen er »{imp['status']}«")
        krav(imp["status"] == "publiceret", "TILLAEG_STATUS", f"tillægget er ikke udgivet; importens status er »{imp['status']}«")
        ark = self.fil("udgivet-ark.json")
        krav(ark.exists() and sha(ark) == imp["ark_sha256"], "TILLAEG_ARK_FREMMED")
        # Både det, importen har bogført, og de rækker, der stadig står i tabellerne: en slettet række ses ikke i bogføringen.
        ventet, bogfoert = forventet_i_public(laes(ark)), {k: v for k, v in self.nu["bogfoert"].items() if k.startswith("public.") and v}
        findes = {k: v for k, v in self.nu["findes"].items() if v}
        for k in sorted({*ventet, *bogfoert}):
            v, b, f = ventet.get(k, 0), bogfoert.get(k, 0), findes.get(k, 0)
            print(f"ANTAL {k}: {f}, arket siger {v}" if v == b == f else f"AFVIGER {k}: {f} står i basen, {b} er bogført, arket siger {v}")
        foer, nu, skift = laes(self.fil("synlige-foer.json")), self.synlige(), 0
        for hvem, navn in (("gaest", "gæst"), ("medlem", "medlem")):
            for art, ider in (("ny", sorted(set(nu[hvem]) - set(foer[hvem]))), ("væk", sorted(set(foer[hvem]) - set(nu[hvem])))):
                skift += len(ider)
                if ider:
                    print(f"AFVIGER {navn}, {art}: {len(ider)} personer: {', '.join(map(str, ider[:20]))}")
            print(f"ANTAL {navn} ser {len(nu[hvem])} personer")
        krav(ventet == bogfoert == findes, "LISTE_ANTAL_AFVIGER", "basen har et andet antal af tillæggets rækker, end arket siger; det kan også være en redaktørs sletning siden")
        krav(not skift, "LISTE_SYNLIGHED", "læserne ser ikke de samme personer som lige før udgivelsen; det kan også være en redaktørs rettelse siden")
        print("OK efter: rækkerne er arkets, og gæst og medlem ser de samme personer som før")
        print("Næste: tools/vielse-tekst-ddl/koer-blok.zsh --optael")

    def fortryd(self) -> None:
        imp = self.importen()
        if imp["status"] == "fortrudt":
            print("OK fortryd: tillægget er allerede fortrudt; intet er kørt")
            self.noter("fortryd", {"tilstand": "faerdig"})
            return
        krav(imp["status"] in tillaeg_pakke.FORTRYD_FRA, "TILLAEG_STATUS", f"importens status er »{imp['status']}«, så der er intet at fortryde")
        # Er tillægget aldrig godkendt i basen, er der kun de private rækker, og så kan det seneste ark bruges.
        ark = self.fil("udgivet-ark.json" if imp["ark_sha256"] else "ark.json")
        krav(ark.exists() or imp["ark_sha256"], "LISTE_RAEKKEFOELGE", "tillægget er kun forberedt: ingen læser kan se det, så det kan blive liggende. Skal det tages tilbage alligevel, kræver "
             "kernen et besvaret ark: kør ark, svar i kernesvar.json, kør synlighed, og kør så fortryd igen")
        krav(ark.exists() and imp["ark_sha256"] in (None, sha(ark)), "TILLAEG_ARK_FREMMED", "arket, tillægget er udgivet med, mangler i mappen eller er ændret; find det i kopien af listens mappe")
        self.statistik()
        svar = self.svar(self.tillaeg("fortryd-proev", self.pakke(ark, fortryd=True), "--fortryd"))
        print(f"MAAL fortryd-proev {svar['sekunder']} s")
        if self.skriver:
            krav(svar["sekunder"] <= GRAENSE_SEK, "LISTE_FOR_LANGSOM", f"prøven tog {svar['sekunder']} s, og grænsen er {GRAENSE_SEK:.0f} s; vent, til serveren er hurtigere")
            self.udstedt_og_skrevet("fortryd", self.pakke(ark, fortryd=True), svar["fortryd_preview_sha256"], lambda: None)
            krav(self.nu["import"]["status"] == "fortrudt", "LISTE_DELTRIN", "basen siger ikke, at tillægget er fortrudt; kør status")
        self.slut("fortryd", "tillæggets oplysninger er væk fra det, læserne kan se. Kilden, mærket og profilerne bliver, og det gør listens tekst og forslag også, som private rækker" if self.skriver else "tillægget kan fortrydes")

    def status(self) -> None:
        k, imp = self.nu["kilde"], self.nu["import"]
        print(f"STATUS kilde: {'mangler' if not k else str(k['id']) + (', mærket' if k['maerket'] else ', IKKE mærket')}")
        print(f"STATUS import: {'mangler' if not imp else imp['id'] + ' »' + imp['status'] + '«'}")
        print(f"STATUS forberedende manifester i basen: {len(FORBERED) - len(self.manglende())} af {len(FORBERED)}")
        for navn, v in sorted(self.tilstand["trin"].items(), key=lambda x: TRIN.index(x[0])):
            print(f"STATUS noteret i mappen: {navn} {v['tilstand']}")
        if self.nu["i_gang"]:
            print("BEMÆRK en tidligere kørsel arbejder stadig i basen; vent, og kør status igen")


def main(argv: "list | None" = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0], allow_abbrev=False)
    ap.add_argument("trin", choices=TRIN)
    ap.add_argument("--mappe", type=Path, required=True)
    hvor = ap.add_mutually_exclusive_group(required=True)
    hvor.add_argument("--kopi", metavar="BASE")
    hvor.add_argument("--prod", action="store_true")
    ap.add_argument("--skriv", action="store_true", help="gem ændringen; uden er alt en prøve, der rulles tilbage")
    ap.add_argument("--jeg-mener-det", action="store_true", help="kræves sammen med --skriv i prod, og for at opdatere statistikken dér")
    a = ap.parse_args(argv)
    os.umask(0o077)
    x = None
    try:
        krav(not a.skriv or a.trin in SKRIVENDE, "LISTE_FLAG", f"{a.trin} skriver ikke noget, så --skriv hører ikke til her")
        # Før forbindelsen: uden flaget skal prod slet ikke spørges.
        krav(not (a.prod and a.skriv) or a.jeg_mener_det, "LISTE_FLAG_MANGLER", "en skrivning i prod kræver --jeg-mener-det")
        x = Liste(a.mappe.resolve(), None if a.prod else a.kopi, a.skriv, a.jeg_mener_det)
        with open(x.rod / "laas", "w") as laas:
            try:
                fcntl.flock(laas, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                raise Stop("LISTE_LAAS") from None
            x.forbind()
            if a.skriv:
                x.kraev_skrivning()
            getattr(x, a.trin)()
        return 0
    except Stop as fejl:
        print(f"STOP {fejl.kode}: {fejl.besked}", file=sys.stderr)
        return 3 if fejl.ukendt else 1
    except KeyboardInterrupt:
        if x is not None and x.skrivning:
            fejl = x.ukendt(x.skrivning, None)
            print(f"STOP {fejl.kode}: {fejl.besked}", file=sys.stderr)
            return 3
        print("STOP LISTE_AFBRUDT: afbrudt fra tastaturet, mens der ikke blev skrevet; kør status, hvis du er i tvivl", file=sys.stderr)
        return 1
    except Exception as fejl:  # noqa: BLE001 — teksten kan rumme et navn; kun typen og stedet vises
        spor = fejl.__traceback__
        while spor.tb_next:
            spor = spor.tb_next
        skrev = x is not None and x.skriver
        print(f"STOP LISTE_UVENTET: {type(fejl).__name__} i linje {spor.tb_lineno}{'; kør status, før du går videre' if skrev else ''}", file=sys.stderr)
        return 3 if skrev else 1


if __name__ == "__main__":
    sys.exit(main())

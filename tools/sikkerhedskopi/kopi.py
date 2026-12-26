"""Tager én komplet kopi: dump, billeder, kryptering, server, kontrol, kvittering og oprydning.

Rækkefølgen er vigtig. Intet får sit rigtige navn, før pakken er hentet tilbage fra serveren og kontrolleret, og intet
gammelt slettes, før den nye kopi er god begge steder. Udskriften rummer kun koder og antal.
"""
from __future__ import annotations

import fcntl
import hashlib
import hmac
import io
import json
import os
import re
import shutil
import tarfile
import tempfile
import time
import traceback
from contextlib import suppress
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import BinaryIO, Callable, TypeVar

import dumplaeser
import programmer
import regler
import storage
from fjernlager import Fjernlager, kopi_navn, midlertidigt, tolk
from miljoe import Fejl, Miljoe, laas
from programmer import PROGRAMMER  # noqa: F401  (testene erstatter programmerne her)

T = TypeVar("T")
MIN_LEDIG = 2 * 10**9
NET_PAUSE, NET_TID = 30, 300  # sekunder mellem forsøg, og hvor længe der begyndes nye
MAKS_KVITTERING = 65536
SEGL_FORMAAL = b"daa-sikkerhedskopi kvittering v1"  # ændres den, kan de gamle kopier ikke pakkes ud med værktøjet
SKAEVT_UR = timedelta(minutes=5)  # så meget må Mac'ens ur afvige
MAKS_FEJL = 10  # så mange filer må fejle, før et forsøg opgives
STYK = 1 << 20
VERSION = Path(__file__).resolve().parent / "VERSION"  # skrives af installer; findes ikke i repoet
BOETTE = r"[A-Za-z0-9_][A-Za-z0-9_. -]*"  # bøttens navn bliver en mappe i pakken
TABELLER = {
    "public.person": "person", "public.fact": "fact", "public.media": "media", "auth.users": "konti",
    "public.change_set": "change_set", "public.change_event": "change_event", "public.media_variant": None,
    "storage.objects": None}
TAELLERE = (*filter(None, TABELLER.values()), "filer")
# Et dødt net opdages på et par minutter. Adgangskoden og resten af forbindelsen kommer fra miljøet.
PG_FORBINDELSE = "keepalives_idle=30 keepalives_interval=10 keepalives_count=6"


class _Bem:
    """BEMÆRK-linjer: koden og et antal, aldrig andet."""

    def __init__(self):
        self.koder: list[str] = []

    def __call__(self, kode: str, antal: int = 1) -> None:
        print(f"BEMÆRK {kode}: {antal}", flush=True)
        self.koder.append(kode)


class Sum:
    """Regner sha256 af det, der løber igennem."""

    def __init__(self, fil: BinaryIO):
        self._fil, self._sha = fil, hashlib.sha256()

    def write(self, b) -> int:
        self._sha.update(b)
        self._fil.write(b)
        return len(b)

    def read(self, n: int = -1) -> bytes:
        b = self._fil.read(n)
        self._sha.update(b)
        return b

    def hex(self) -> str:
        return self._sha.hexdigest()


def _sha(fil: BinaryIO) -> tuple[str, int]:
    sha, antal = hashlib.sha256(), 0
    while b := fil.read(STYK):
        sha.update(b)
        antal += len(b)
    return sha.hexdigest(), antal


def sha_fil(sti: Path) -> tuple[str, int]:
    with sti.open("rb") as f:
        return _sha(f)


# --- kvitteringer ------------------------------------------------------------------------------------------------------
def _kvittering(m: Miljoe, raa: bytes, navn: str, tid: datetime, ugyldige: dict[str, bool]) -> dict | None:
    """Kvitteringen til kopien `navn`. Er den ugyldig, None, og `ugyldige[navn]` siger, om det kun er seglet.

    Det eneste sted, seglet kontrolleres: en kvittering uden rigtigt segl kommer aldrig videre i programmet.
    """
    kun_seglet = False
    try:
        k = json.loads(raa)
        kopi = regler.fra_kvittering(k, None)
        if kopi.navn == navn and kopi.tid == tid:
            fundet = k.get("segl")
            if isinstance(fundet, str) and hmac.compare_digest(fundet.encode("utf-8", "replace"),
                                                               segl(m.age_noeglefil, k).encode()):
                return k
            kun_seglet = True
    except (ValueError, RecursionError):
        pass
    ugyldige[navn] = ugyldige.get(navn, False) or kun_seglet  # samme navn kan være ugyldigt begge steder
    return None


def lokale(m: Miljoe, ugyldige: dict[str, bool] | None = None) -> list[dict]:
    """De gyldige kvitteringer på maskinen. `bytes_fundet` (None, hvis kopien mangler) gives til regler.fra_kvittering.

    `ugyldige` fyldes med navnene på de kopier, hvis kvittering ikke kan bruges, se _kvittering.
    """
    ugyldige = {} if ugyldige is None else ugyldige
    gyldige = []
    mappe = m.rod / "kopier"
    for fil in sorted(mappe.iterdir()) if mappe.is_dir() else []:
        t = tolk(fil.name)
        if not t or t[1] != "kvittering" or fil.is_symlink() or not fil.is_file():
            continue
        raa = fil.read_bytes() if fil.stat().st_size <= MAKS_KVITTERING else b""
        if (k := _kvittering(m, raa, t[0], t[2], ugyldige)) is None:
            continue
        kopien = mappe / t[0]
        fundet = kopien.stat().st_size if kopien.is_file() and not kopien.is_symlink() else None
        gyldige.append({**k, "bytes_fundet": fundet})
    return gyldige


def fjerne(m: Miljoe, ugyldige: dict[str, bool] | None = None, fjern: Fjernlager | None = None,
           liste: dict[str, int] | None = None) -> list[dict]:
    """Som lokale(), men på serveren. `liste` er fjern.liste(), når den lige er hentet."""
    ugyldige = {} if ugyldige is None else ugyldige
    fjern = fjern or Fjernlager(m)
    gyldige = []
    liste = fjern.liste() if liste is None else liste
    kvitteringer = sorted(n for n in liste if tolk(n)[1] == "kvittering")
    with tempfile.TemporaryDirectory() as mappe:
        hentes = [n for n in kvitteringer if liste[n] <= MAKS_KVITTERING]
        fjern.hent_flere(hentes, Path(mappe))  # kan en ikke hentes, stoppes der: det er ikke en ugyldig kvittering
        for navn in kvitteringer:
            kopien, _, tid = tolk(navn)
            raa = (Path(mappe) / navn).read_bytes() if navn in hentes else b""
            if k := _kvittering(m, raa, kopien, tid, ugyldige):
                gyldige.append({**k, "bytes_fundet": liste.get(kopien)})
    return gyldige


def kvittering_tekst(k: dict) -> bytes:
    """Kvitteringen, som den skrives begge steder."""
    return (json.dumps(k, ensure_ascii=False, indent=1) + "\n").encode("utf-8")


def segl(noeglefil: Path, k: dict) -> str:
    """Seglet på en kvittering. Kun den, der har age-nøglen, kan lave det, så serveren kan ikke bytte en kopi ud.

    Det dækker alle felter undtagen seglet selv, også antal, rimelig og godkendt. Nøglen udledes af linjen
    AGE-SECRET-KEY-… alene, så kommentarer og linjeskift er uden betydning.
    """
    try:
        linjer = [x.strip() for x in noeglefil.read_text(encoding="utf-8", errors="replace").splitlines()]
    except OSError:
        raise Fejl("NOEGLE", "nøglefilen kan ikke læses") from None
    noegler = [x for x in linjer if x.startswith("AGE-SECRET-KEY-")]
    if len(noegler) != 1:
        raise Fejl("NOEGLE", "nøglefilen skal rumme præcis én nøgle")
    noegle = hmac.digest(noegler[0].encode(), SEGL_FORMAAL, "sha256")
    indhold = json.dumps({n: x for n, x in k.items() if n != "segl"}, sort_keys=True, separators=(",", ":"))
    return hmac.new(noegle, indhold.encode(), "sha256").hexdigest()


def svarfil(m: Miljoe) -> Path:
    return m.rod / "log" / "sidste-svar.json"


def gem_svar(m: Miljoe, nu: datetime, nyeste: str | None) -> None:
    """Hvad serveren sidst svarede: den nyeste kopi, der er god begge steder. Kaldes kun med låsen holdt."""
    fil = svarfil(m)
    fil.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    ny = fil.with_suffix(".ny")
    ny.write_text(json.dumps({"tid": nu.isoformat(), "nyeste": nyeste}))
    os.replace(ny, fil)


def _kopier(kvitteringer: list[dict]) -> list[regler.Kopi]:
    return [regler.fra_kvittering(k, k["bytes_fundet"]) for k in kvitteringer]


def _vis_antal(k: dict, forstavelse: str = "") -> None:
    """Kun de kendte tællere: en kvittering fra serveren kan rumme hvad som helst."""
    antal = k.get("antal")
    for navn in TAELLERE if isinstance(antal, dict) else ():
        if type(antal.get(navn)) is int:
            print(f"ANTAL {forstavelse}{navn} {antal[navn]}", flush=True)


def vis_tal(k: dict, forrige: dict | None = None) -> None:
    """Kopiens tal og, når der er en, den forrige godes til sammenligning."""
    _vis_antal(k)
    if forrige:
        print(f"BEMÆRK FORRIGE: {forrige['navn']}", flush=True)
        _vis_antal(forrige, "forrige_")


# --- klar-tjek ---------------------------------------------------------------------------------------------------------
def ryd_arbejde(m: Miljoe) -> None:
    """Fjerner alle kørslers mapper i arbejde/. Kaldes kun med låsen holdt."""
    arbejde = m.rod / "arbejde"
    if arbejde.is_symlink():
        raise Fejl("RESTER", "arbejde/ er en genvej")
    if not arbejde.exists():
        return
    for _ in range(3):  # et program fra en dræbt kørsel kan stadig skrive
        rester = [p for p in arbejde.iterdir() if p.is_dir() and not p.is_symlink()]
        for p in rester:
            shutil.rmtree(p, ignore_errors=True)
        if not any(p.exists() for p in rester):
            return
        time.sleep(0.2)
    raise Fejl("RESTER", "ukrypterede filer i arbejde/ kunne ikke slettes")


def ryd_midlertidige(fjern: Fjernlager, liste: dict[str, int], nu: datetime) -> None:
    """Fjerner vores egne halve filer på serveren, når de er over 2 dage. Kaldes kun med låsen holdt."""
    for rest in liste:
        _, art, tid = tolk(rest)
        if art == "del" and nu - tid > timedelta(days=2):
            fjern.slet(rest)


def _ny_arbejdsmappe(m: Miljoe, nu: datetime) -> Path:
    """Kørslens egen mappe, undtaget fra Time Machine, før der skrives noget i den.

    tmutil kan være mange sekunder om det (målt 23/12: 11 s).
    """
    a = m.rod / "arbejde" / f"{nu:%Y%m%dT%H%M%SZ}-{os.getpid()}"
    a.parent.mkdir(mode=0o700, exist_ok=True)
    a.mkdir(mode=0o700)
    undtag_fra_time_machine(m, a)
    return a


def undtag_fra_time_machine(m: Miljoe, mappe: Path) -> None:
    """Skal kaldes, før der skrives ukrypterede data i mappen."""
    programmer.kald("TIME_MACHINE", "tmutil", "addexclusion", str(mappe), env=m.arv, tid=180)
    _, svar = programmer.kald("TIME_MACHINE", "tmutil", "isexcluded", str(mappe), env=m.arv, tid=180)
    if not svar.startswith("[Excluded]"):
        raise Fejl("TIME_MACHINE", "mappen med ukrypterede data er ikke undtaget fra Time Machine")


def _passer(m: Miljoe, modtager: str) -> bool:
    if m.test:
        return bool(modtager) and modtager == m.age_modtager
    return re.fullmatch(r"age17f59[0-9a-z]{50}q0e7", modtager) is not None


def _modtager(m: Miljoe, a: Path) -> str:
    _, svar = programmer.kald("NOEGLE", "age-keygen", "-y", str(m.age_noeglefil), env=m.arv, mappe=a, tid=60)
    if not _passer(m, svar.strip()):
        raise Fejl("NOEGLE", "nøglefilen hører ikke til den aftalte offentlige nøgle")
    return svar.strip()


class _Net:
    """Nettet kan mangle lidt efter vågeblus: der prøves igen i samlet NET_TID, men ikke ved en varig fejl."""

    def __init__(self):
        self._slut, self._meldt = time.monotonic() + NET_TID, False

    def __call__(self, handling: Callable[[], T]) -> T:
        while True:
            try:
                return handling()
            except Fejl as e:
                if e.varig or time.monotonic() + NET_PAUSE > self._slut:
                    raise
            if not self._meldt:
                self._meldt = True
                print(f"BEMÆRK VENTER_PAA_NETTET: prøver igen i højst {NET_TID // 60} minutter", flush=True)
            time.sleep(NET_PAUSE)


def forloeb() -> float:
    """Sekunder, der går videre, når Mac'en sover, og som ikke flytter sig, når uret stilles."""
    return time.clock_gettime(time.CLOCK_MONOTONIC)


def kontroller_ur(m: Miljoe, nu: datetime, begyndt: float, mappe: Path | None = None) -> None:
    """Databasen svarer, og dens ur passer med `nu` plus tiden siden da. `begyndt` er forloeb(), aflæst sammen med `nu`.

    Kopiens navn og sletningen af gamle kopier hviler på `nu`. Det er derfor `nu`, der kontrolleres, ikke Mac'ens ur på dette
    tidspunkt: uret kan være rettet undervejs, fx lige efter vågeblus.
    """
    _, svar = programmer.kald("DATABASE", "psql", "-X", "-w", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-c",
                              "SELECT extract(epoch FROM clock_timestamp())::bigint", "-d", PG_FORBINDELSE,
                              env=m.barnemiljoe(), mappe=mappe, tid=60)
    if not re.fullmatch(r"[0-9]+\n?", svar):
        raise Fejl("DATABASE", "databasens ur kan ikke læses")
    foran = nu.timestamp() + forloeb() - begyndt - int(svar)
    if abs(foran) > SKAEVT_UR.total_seconds():
        retning = "foran" if foran > 0 else "bagud"
        raise Fejl("UR", f"Mac'ens ur er {abs(foran) / 60:.0f} minutter {retning}; stil det, og kør igen", varig=True)


# --- database ----------------------------------------------------------------------------------------------------------
def antal_nu(m: Miljoe) -> dict[str, int]:
    """Antallet af change_set og change_event i databasen lige nu."""
    # READ ONLY står i selve SQL'en: pooleren ignorerer PGOPTIONS.
    sql = ("BEGIN TRANSACTION READ ONLY; SELECT (SELECT count(*) FROM public.change_set), "
           "(SELECT count(*) FROM public.change_event); COMMIT;")
    _, svar = programmer.kald("DATABASE", "psql", "-X", "-w", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-c", sql,
                              "-d", PG_FORBINDELSE, env=m.barnemiljoe(), tid=60)
    if not (tal := re.fullmatch(r"([0-9]+)\|([0-9]+)\n?", svar)):
        raise Fejl("DATABASE", "antallet af ændringer kan ikke læses")
    return {"change_set": int(tal[1]), "change_event": int(tal[2])}


def _dump(m: Miljoe, a: Path) -> Path:
    fil = a / "db.dump"
    programmer.kald("DUMP", "pg_dump", "-Fc", "--no-password", "--lock-wait-timeout=60s", "-f", str(fil),
                    "-d", PG_FORBINDELSE, env=m.barnemiljoe(), mappe=a)
    return fil


def _laes_dump(m: Miljoe, a: Path, dump: Path) -> tuple[dict[str, int], list[dict], list[dict], set]:
    """Antal rækker, de felter, afstemningen bruger, fra media og media_variant, og filerne i storage.objects."""
    # En tom tabel giver ingen rækker, så om tabellen er med, læses af indholdsfortegnelsen.
    _, toc = programmer.kald("DUMP", "pg_restore", "-l", str(dump), env=m.arv, mappe=a)
    med = {f"{s}.{t}" for s, t in re.findall(r"^[0-9]+; [0-9]+ [0-9]+ TABLE DATA (\S+) (\S+) ", toc, re.M)}
    if mangler := TABELLER.keys() - med:
        raise Fejl("DUMP", f"{len(mangler)} af de nødvendige tabeller er ikke med i dumpet")

    antal = {n: 0 for n in TABELLER.values() if n}
    medier: list[dict] = []
    varianter: list[dict] = []
    objekter: set[tuple[str, str]] = set()

    def laes(ud: BinaryIO) -> None:
        # newline="\n": U+2028 og \r i teksten må ikke dele en linje.
        for tabel, r in dumplaeser.raekker(io.TextIOWrapper(ud, encoding="utf-8", newline="\n")):
            if navn := TABELLER.get(tabel):
                antal[navn] += 1
            if tabel == "public.media":
                medier.append({n: r[n] for n in ("id", "bucket", "storage_path", "byte_size", "sha256", "upload_status")})
            elif tabel == "public.media_variant":
                varianter.append({n: r[n] for n in ("media_id", "storage_path", "byte_size")})
            elif tabel == "storage.objects":
                objekter.add((r["bucket_id"], r["name"]))

    try:
        programmer.laes_fra("DUMP", "pg_restore", "-a", "-f", "-", str(dump), env=m.arv, mappe=a, laeser=laes)
    except (ValueError, KeyError):  # også ugyldig UTF-8; teksten kan rumme data og gives ikke videre
        raise Fejl("DUMP", "dumpets rækker kan ikke læses") from None
    programmer.kald("DUMP", "pg_restore", "-f", "/dev/null", str(dump), env=m.arv, mappe=a)
    return antal, medier, varianter, objekter


def _krav(medier: list[dict], varianter: list[dict]) -> tuple[list[tuple[str, str, str | None]], dict, dict]:
    """De filer, klare medier skal have, deres byte_size, og filerne for hvert klart medie (None: det har ingen sti)."""
    klare = {r["id"]: r for r in medier if r["upload_status"] == "klar"}
    krav, stoerrelser = [], {}
    pr_medie = {i: {(r["bucket"], r["storage_path"]) if r["storage_path"] else None} for i, r in klare.items()}
    for r in klare.values():
        if r["storage_path"]:
            krav.append((r["bucket"], r["storage_path"], r["sha256"]))
            stoerrelser[r["bucket"], r["storage_path"]] = r["byte_size"]
    for r in varianter:
        if r["media_id"] in klare:  # en variant ligger i sit medies bøtte
            noegle = (klare[r["media_id"]]["bucket"], r["storage_path"])
            krav.append((*noegle, None))
            pr_medie[r["media_id"]].add(noegle)
            stoerrelser[noegle] = r["byte_size"]
    return krav, stoerrelser, pr_medie


# --- billeder ----------------------------------------------------------------------------------------------------------
def _hent_alle(m: Miljoe, mappe: Path) -> tuple[set, dict, set]:
    """Alle filer i alle bøtter til filer/<bøtte>/<løbenummer>.

    Giver listen, {(bøtte, sti): (navn, sha256, bytes)} og de filer, der er listet, men ikke findes (404).
    """
    listet: set[tuple[str, str]] = set()
    hentet: dict[tuple[str, str], tuple[str, str, int]] = {}
    borte: set[tuple[str, str]] = set()
    fejl = 0
    mappe.mkdir()
    for boette in storage.boetter(m):
        if not re.fullmatch(BOETTE, boette):
            raise Fejl("FILER", "en bøtte har et navn, der ikke kan bruges som mappe")
        (mappe / boette).mkdir(exist_ok=True)
        listet |= {(boette, sti) for sti in storage.list_filer(m, boette)}
    # Bagest i køen står de filer, der gav 404: en kortvarig 404 prøves igen efter de andre, før den tælles.
    koe = [(nr, *fil) for nr, fil in enumerate(sorted(listet), 1)]
    for nr, boette, sti in koe:
        maal = mappe / boette / str(nr)
        try:
            sha = storage.hent(m, boette, sti, maal)
        except storage.FindesIkke:
            if (boette, sti) not in borte:
                borte.add((boette, sti))
                koe.append((nr, boette, sti))
        except Fejl:
            borte.discard((boette, sti))  # kun det sidste svar tæller
            fejl += 1
            if fejl >= MAKS_FEJL:
                break
        else:
            borte.discard((boette, sti))
            hentet[boette, sti] = (f"filer/{boette}/{nr}", sha, maal.stat().st_size)
    return listet, hentet, borte


def _filer(m: Miljoe, a: Path, bem: _Bem, krav: list, objekter: set) -> tuple[dict, regler.Afstemning]:
    """Ét nyt forsøg med en ny liste: en fil kan være kommet til eller slettet undervejs.

    Er en fil stadig 404 i andet forsøg, findes den ikke i Storage, selv om den er listet. Ellers ville én ødelagt
    post stoppe alle kopier. Men står en fil i dumpets storage.objects og slet ikke på listen, er listen afkortet.
    """
    mappe = a / "filer"
    for sidste in (False, True):
        if mappe.exists():
            shutil.rmtree(mappe)
        try:
            listet, hentet, borte = _hent_alle(m, mappe)
        except Fejl:
            if sidste:
                raise
            continue
        udeladt = len(objekter - listet)
        if sidste:
            listet -= borte
        afst = regler.afstem(krav, listet, {n: sha for n, (_, sha, _) in hentet.items()})
        tom = bool(krav) and not hentet
        if afst.godkendt and not tom and not udeladt:
            if uden_medie := borte - {(boette, sti) for boette, sti, _ in krav}:
                bem("LISTET_UDEN_FIL", len(uden_medie))
            return hentet, afst
    if udeladt:
        raise Fejl("FILER", f"listen fra Storage mangler {udeladt} af de filer, databasen kender")
    if not afst.godkendt:
        raise Fejl("FILER", f"ikke hentet: {afst.ikke_hentet}, forkert kontrolsum: {afst.forkert_sum}")
    raise Fejl("FILER", "ingen filer i Storage, men databasen har klare medier")


# --- pakken ------------------------------------------------------------------------------------------------------------
def _pak(m: Miljoe, a: Path, modtager: str, filer: dict[str, Path], indhold: bytes, nu: datetime) -> tuple[Path, str]:
    """Samler og krypterer uden at skrive pakken ukrypteret. Giver filen og sha256 af den ukrypterede pakke."""
    ud = a / "pakke.age"

    def skriv(ind: BinaryIO) -> str:
        stroem = Sum(ind)
        with tarfile.open(fileobj=stroem, mode="w|") as tar:
            def tilfoej(navn: str, fil: BinaryIO, stoerrelse: int) -> None:
                post = tarfile.TarInfo(navn)
                post.size, post.mode, post.mtime = stoerrelse, 0o600, int(nu.timestamp())
                tar.addfile(post, fil)
            for navn, sti in filer.items():
                with sti.open("rb") as f:
                    tilfoej(navn, f, os.fstat(f.fileno()).st_size)
            tilfoej("indhold.json", io.BytesIO(indhold), len(indhold))
        return stroem.hex()

    sha = programmer.skriv_til("KRYPTERING", "age", "-r", modtager, "-o", str(ud), env=m.arv, mappe=a, skriver=skriv)
    return ud, sha


def _ens(a: Path, b: Path) -> bool:
    with a.open("rb") as fa, b.open("rb") as fb:
        while True:
            x, y = fa.read(STYK), fb.read(STYK)
            if x != y:
                return False
            if not x:
                return True


def ventede_filer(indhold: dict) -> dict[str, tuple[str, int] | None]:
    """Pakkens filer efter dens egen indholdsliste: navn og (sha256, bytes). Listen selv har ingen."""
    ventet = {f"filer/{f['boette']}/{nr}": (f["sha256"], f["bytes"]) for nr, f in indhold["filer"].items()}
    return ventet | {"db.dump": (indhold["db"]["sha256"], indhold["db"]["bytes"]), "indhold.json": None}


def _kontroller_pakke(m: Miljoe, a: Path, krypteret: Path, sha_pakke: str, indhold: bytes) -> None:
    """Låser den hentede fil op og holder hver fil op mod pakkens egen indholdsliste."""
    def laes(ud: BinaryIO) -> tuple[str, dict, bytes]:
        stroem, fundet, liste = Sum(ud), {}, b""
        with tarfile.open(fileobj=stroem, mode="r|") as tar:
            for post in tar:
                fil = tar.extractfile(post) if post.isreg() else None
                if fil is None or post.name in fundet:
                    raise ValueError
                if post.name == "indhold.json":
                    liste = fil.read()
                    fundet[post.name] = None
                else:
                    fundet[post.name] = _sha(fil)
        while stroem.read(STYK):
            pass
        return stroem.hex(), fundet, liste

    try:
        sha, fundet, liste = programmer.laes_fra("RUNDTUR", "age", "-d", "-i", str(m.age_noeglefil), str(krypteret),
                                                 env=m.arv, mappe=a, laeser=laes)
        ventet = ventede_filer(json.loads(liste))
    except (ValueError, KeyError, TypeError, AttributeError, tarfile.TarError, EOFError):
        raise Fejl("RUNDTUR", "pakken fra serveren kan ikke læses") from None
    if sha != sha_pakke or liste != indhold or fundet != ventet:
        raise Fejl("RUNDTUR", "pakken fra serveren rummer ikke det, der blev lagt i den")


def _commit(m: Miljoe) -> str:
    """main, som repoet kender den; i den installerede udgave den, der blev installeret. Ellers "ukendt"; det stopper aldrig en kopi."""
    try:
        if VERSION.exists():
            return json.loads(VERSION.read_bytes())["commit"]
    except (OSError, ValueError, KeyError, TypeError):
        return "ukendt"
    try:
        _, svar = programmer.kald("GIT", "git", "-C", str(Path(__file__).resolve().parent), "rev-parse", "origin/main",
                                  env=m.arv, tid=20)
    except Fejl:
        return "ukendt"
    return svar.strip() if re.fullmatch(r"[0-9a-f]{40}", svar.strip()) else "ukendt"


# --- færdiggørelse -----------------------------------------------------------------------------------------------------
def paa_disken(sti: Path) -> None:
    """Først når data ligger fast på disken, må noget andet slettes."""
    fd = os.open(sti, os.O_RDONLY)
    try:
        os.fsync(fd)
        if hasattr(fcntl, "F_FULLFSYNC") and sti.is_file():
            fcntl.fcntl(fd, fcntl.F_FULLFSYNC)
    finally:
        os.close(fd)


def _send_og_kontroller(m: Miljoe, a: Path, fjern: Fjernlager, navn: str, pakke: Path, sha_pakke: str,
                        indhold: bytes, kvittering: dict) -> None:
    """Giver først filerne deres rigtige navne, når rundturen er kontrolleret. Kvitteringen altid før kopien."""
    kvit = navn + ".json"
    kvit_fil = a / "kvittering.json"
    kvit_fil.write_bytes(kvittering_tekst(kvittering))
    retur = a / "retur.age"
    try:
        fjern.send(pakke, midlertidigt(navn))
        fjern.hent(midlertidigt(navn), retur)
        if not _ens(pakke, retur):
            raise Fejl("RUNDTUR", "filen på serveren er ikke den, der blev sendt")
        _kontroller_pakke(m, a, retur, sha_pakke, indhold)
        fjern.send(kvit_fil, midlertidigt(kvit))
        fjern.omdoeb(midlertidigt(kvit), kvit)
        fjern.omdoeb(midlertidigt(navn), navn)
    except Fejl:
        for rest in (navn, kvit):  # en halv fil må ikke fylde på serveren; lykkes det ikke, ryddes den efter 2 dage
            try:
                fjern.slet(midlertidigt(rest))
            except Fejl:
                pass
        raise
    kopier = m.rod / "kopier"
    for fra, til in ((kvit_fil, kvit), (pakke, navn)):
        fra.chmod(0o600)
        paa_disken(fra)
        os.replace(fra, kopier / til)
        paa_disken(kopier)


def _rimelig(bem: _Bem, antal: dict[str, int], kopier: list[tuple[regler.Kopi, dict]], nu: datetime,
             ugyldige: int) -> tuple[bool, list[str], dict | None]:
    """(rimelig, det, der er faldet for meget, forrige gode kvittering)."""
    if not any(k.god for k, _ in kopier):
        if ugyldige:  # der har været en kopi, men dens tal kan ikke læses
            bem("GRUNDLAG_MANGLER")
            return False, [], None
        if kopier:
            bem("INGEN_GOD_FORRIGE", len({k.navn for k, _ in kopier}))
        return True, [], None  # første kopi; projektejeren sammenligner selv tallene
    gode = [(k, r) for k, r in kopier if k.god and k.tid <= nu]
    forrige = max(gode, key=lambda x: x[0].tid)[1] if gode else None
    foer = forrige.get("antal") if forrige else None
    if not isinstance(foer, dict) or not all(type(foer.get(n)) is int and foer[n] >= 0 for n in regler.TALLES_FALD):
        bem("GRUNDLAG_MANGLER")
        return False, [], forrige
    faldet = regler.for_stort_fald(foer, antal)
    return not faldet, faldet, forrige


def _ryd_op(m: Miljoe, bem: _Bem, fjern: Fjernlager, navn: str, nu: datetime) -> None:
    """Genfinder den nye kopi begge steder og sletter derefter de gamle, hvert sted for sig."""
    try:
        steder = {"lokalt": _kopier(lokale(m)), "server": _kopier(fjerne(m, fjern=fjern))}
    except (Fejl, OSError):  # kopien er på plads og kontrolleret; kun oprydningen må vente
        bem("OPRYDNING")
        return
    if not all(any(k.navn == navn and k.god for k in kopier) for kopier in steder.values()):
        raise Fejl("RUNDTUR", "den nye kopi kan ikke genfindes begge steder; intet er slettet")
    valgt = {sted: regler.vaelg_sletning(kopier, nu) for sted, kopier in steder.items()}
    for sted, kopier in steder.items():  # begge steder kontrolleres, før der slettes noget
        if navn in valgt[sted] or not any(k.god and k.navn not in valgt[sted] for k in kopier):
            raise Fejl("SLETTEREGEL", f"oprydningen ville slette den nyeste kopi; {navn} er gemt, og intet er slettet")
    mappe = m.rod / "kopier"
    for sted in steder:
        slettet = 0
        try:
            paa_serveren = fjern.liste() if sted == "server" else {}
            for gammel in sorted(valgt[sted]):
                for fil in (gammel, gammel + ".json"):  # kopien før kvitteringen
                    if sted == "lokalt":
                        (mappe / fil).unlink(missing_ok=True)
                    elif fil in paa_serveren:
                        fjern.slet(fil)
                slettet += 1
        except (Fejl, OSError):
            bem("OPRYDNING")  # den nye kopi er god; resten slettes næste gang
        if slettet:
            print(f"SLETTET {sted}: {slettet}", flush=True)


# --- hele forløbet -----------------------------------------------------------------------------------------------------
def _klar(m: Miljoe, nu: datetime, begyndt: float, bem: _Bem,
          med_net: Callable[[Callable[[], T]], T]) -> tuple[Path, str, Fjernlager]:
    """Alt, der skal være i orden, før en kopi begynder. Giver arbejdsmappen, modtageren og serveren."""
    programmer.start("CAFFEINATE", "caffeinate", "-i", "-w", str(os.getpid()), env=m.arv)
    ryd_arbejde(m)
    if shutil.disk_usage(m.rod).free < MIN_LEDIG:
        raise Fejl("PLADS", "der er mindre end 2 GB fri disk")
    (m.rod / "kopier").mkdir(mode=0o700, exist_ok=True)
    a = _ny_arbejdsmappe(m, nu)
    modtager = _modtager(m, a)
    fjern = Fjernlager(m, a)
    med_net(lambda: kontroller_ur(m, nu, begyndt, a))  # før noget skrives på serveren
    med_net(lambda: storage.boetter(m))
    if not med_net(fjern.klar):
        bem("MAPPE_RETTIGHEDER")
    return a, modtager, fjern


def _kontroller_programmer(m: Miljoe, a: Path) -> None:
    """De programmer, en prøve ellers ikke når. En ældre pg_dump end databasen nægter at tage kopien."""
    _, server = programmer.kald("DATABASE", "psql", "-X", "-w", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-c",
                                "SELECT current_setting('server_version_num')", "-d", PG_FORBINDELSE,
                                env=m.barnemiljoe(), mappe=a, tid=60)
    svar = {n: programmer.kald("PROGRAMMER", n, "--version", env=m.arv, mappe=a, tid=60)[1] for n in ("pg_dump", "pg_restore", "age")}
    klient = re.search(r"\(PostgreSQL\) ([0-9]+)", svar["pg_dump"])
    if not klient or not re.fullmatch(r"[0-9]{5,}\n?", server) or int(klient[1]) < int(server) // 10000:
        raise Fejl("PROGRAMMER", "pg_dump er ældre end databasen, eller versionerne kan ikke læses; opdatér PostgreSQL med brew")


def _proev(m: Miljoe, nu: datetime, begyndt: float, bem: _Bem) -> None:
    a, _, fjern = _klar(m, nu, begyndt, bem, lambda handling: handling())  # venter ikke på nettet
    _kontroller_programmer(m, a)
    navn = midlertidigt(kopi_navn(nu))  # bliver den liggende, ryddes den efter 2 dage
    (a / "tom").touch()
    fjern.send(a / "tom", navn)
    if navn not in fjern.liste():
        raise Fejl("SFTP", "en fil, der blev lagt på serveren, kan ikke ses bagefter")
    fjern.slet(navn)


def _koer(m: Miljoe, nu: datetime, begyndt: float, bem: _Bem) -> dict:
    a, modtager, fjern = _klar(m, nu, begyndt, bem, _Net())
    navn = kopi_navn(nu)
    paa_serveren = fjern.liste()
    ryd_midlertidige(fjern, paa_serveren, nu)
    egne = {navn, navn + ".json"}
    if egne & paa_serveren.keys() or any((m.rod / "kopier" / n).exists() for n in egne):
        raise Fejl("NAVN", "der findes allerede en kopi med dette tidspunkt")
    ugyldige_her, ugyldige_der = {}, {}
    her, der = lokale(m, ugyldige_her), fjerne(m, ugyldige_der, fjern, paa_serveren)
    ugyldige = len(ugyldige_her) + len(ugyldige_der)
    if ugyldige:
        bem("KVITTERING_UGYLDIG", ugyldige)
    tidligere = list(zip(_kopier(her + der), her + der))

    dump = _dump(m, a)
    antal, medier, varianter, objekter = _laes_dump(m, a, dump)
    krav, stoerrelser, pr_medie = _krav(medier, varianter)
    hentet, afst = _filer(m, a, bem, krav, objekter)
    antal["filer"] = len(hentet)
    afviger = sum(b is not None and n in hentet and b != str(hentet[n][2]) for n, b in stoerrelser.items())
    if afviger:
        bem("BYTE_SIZE", afviger)
    rimelig, faldet, forrige = _rimelig(bem, antal, tidligere, nu, ugyldige)
    aarsager = [f"{', '.join(faldet)} er faldet mere end 10 %"] if faldet else []
    mangler = afst.mangler_i_storage + sum(None in filer for filer in pr_medie.values())
    uden_fil = sum(any(f not in hentet for f in filer) for filer in pr_medie.values())
    if regler.for_mange_uden_fil(uden_fil, len(pr_medie), forrige):  # også ved den første kopi
        rimelig = False
        aarsager.append(f"{uden_fil} af {len(pr_medie)} klare medier mangler en fil")
    if mangler:
        bem("MANGLER_I_STORAGE", mangler)
        foer = forrige.get("mangler_i_storage") if forrige else None
        if forrige and mangler > (foer if type(foer) is int else 0):
            bem("MANGLER_STEGET", mangler)

    sha_dump, bytes_dump = sha_fil(dump)
    commit = _commit(m)
    indhold = json.dumps({
        "format": 1, "navn": navn, "tid": nu.isoformat(), "commit": commit, "antal": antal,
        "mangler_i_storage": mangler, "uden_medie": afst.uden_medie,
        "ufaerdige": sum(r["upload_status"] != "klar" for r in medier),
        "db": {"sha256": sha_dump, "bytes": bytes_dump},
        "filer": {pakkenavn.rsplit("/", 1)[1]: {"boette": boette, "sti": sti, "sha256": sha, "bytes": stoerrelse}
                  for (boette, sti), (pakkenavn, sha, stoerrelse) in hentet.items()},
    }, ensure_ascii=False).encode()
    filer = {"db.dump": dump, **{pakkenavn: a / pakkenavn for pakkenavn, _, _ in hentet.values()}}
    pakke, sha_pakke = _pak(m, a, modtager, filer, indhold, nu)
    sha, stoerrelse = sha_fil(pakke)
    kvittering = {
        "navn": navn, "tid": nu.isoformat(), "bytes": stoerrelse, "sha256": sha, "antal": antal,
        "mangler_i_storage": mangler, "klare_medier": len(pr_medie), "medier_uden_fil": uden_fil, "rimelig": rimelig,
        "godkendt": False,  # kun projektejeren kan godkende en kopi, der ikke er rimelig
        "commit": commit, "format": 1}
    kvittering["segl"] = segl(m.age_noeglefil, kvittering)
    _send_og_kontroller(m, a, fjern, navn, pakke, sha_pakke, indhold, kvittering)
    if not rimelig:
        vis_tal(kvittering, forrige)  # før STOP, så de kan sammenlignes, før kopien godkendes
    if aarsager:
        raise Fejl("FALD", f"{' og '.join(aarsager)}; {navn} er gemt, og intet er slettet")
    if rimelig:
        _ryd_op(m, bem, fjern, navn, nu)
        with suppress(OSError):  # kopien er god, også selv om det ikke kan noteres til tjek
            gem_svar(m, nu, navn)
    return {**kvittering, "advarsler": bem.koder}


def _afslut(m: Miljoe) -> None:
    try:
        programmer.afslut()
    finally:
        ryd_arbejde(m)


def koer(m: Miljoe, nu: datetime, begyndt: float | None = None, graense: float | None = None) -> dict:
    """Tager én kopi. Giver kvitteringen med advarslernes koder i `advarsler`, eller en Fejl uden persondata.

    `begyndt` er forloeb(), aflæst sammen med `nu`. `graense` er sekunder til hele kørslen; så ender den som Fejl TID.
    `rimelig` er False uden Fejl, når den forrige kopis tal ikke kan bruges (GRUNDLAG_MANGLER).
    """
    return _med_oprydning(m, nu, begyndt, _koer, graense)


def proev(m: Miljoe, nu: datetime, begyndt: float | None = None) -> None:
    """Klar-tjekket alene: database, Storage, nøgle og server, og at en tom fil kan lægges på serveren og slettes igen."""
    _med_oprydning(m, nu, begyndt, _proev)


def _med_oprydning(m: Miljoe, nu: datetime, begyndt: float | None,
                   handling: Callable[[Miljoe, datetime, float, _Bem], T], graense: float | None = None) -> T:
    """Én kørsel med låsen holdt. Alt, den har startet og skrevet i arbejde/, er væk bagefter."""
    if nu.utcoffset() is None:
        raise ValueError("nu skal have en tidszone")
    begyndt = forloeb() if begyndt is None else begyndt
    nu = nu.astimezone(timezone.utc).replace(microsecond=0)
    umask = os.umask(0o077)
    try:
        with laas(m), programmer.afbrydelser(graense):
            try:
                try:
                    return handling(m, nu, begyndt, _Bem())
                finally:
                    _afslut(m)
            except BaseException:  # et signal kan ramme, lige før afslut() lukker for dem; det kan kun ske én gang
                _afslut(m)
                raise
    except programmer.Afbrudt:
        raise Fejl("AFBRUDT", "kørslen blev stoppet") from None
    except Fejl:
        raise
    except OSError as e:
        raise Fejl("DISK", os.strerror(e.errno) if e.errno else type(e).__name__) from None
    except Exception as e:  # teksten kan rumme data; typen og stedet er nok til at finde fejlen
        sted = traceback.extract_tb(e.__traceback__)[-1]
        raise Fejl("UVENTET", f"{type(e).__name__} i {Path(sted.filename).name} linje {sted.lineno}") from None
    finally:
        os.umask(umask)

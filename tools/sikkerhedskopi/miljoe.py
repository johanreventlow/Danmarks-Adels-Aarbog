"""Miljøet for sikkerhedskopien: forbindelser, rod og lås.

I prod læses ~/.Renviron og ~/.private/sftp-dump.env som tekst (køres aldrig). I testtilstand
(SIKKERHEDSKOPI_TEST=1 og SIKKERHEDSKOPI_ROD) kommer alt fra det environ, laes får.
"""
from __future__ import annotations

import fcntl
import hashlib
import os
import pwd
import re
import time
from contextlib import contextmanager
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterator, Mapping
from urllib.parse import urlsplit

PROD_ID = "xjnvdhajfyrcytatnzos"  # samme som i tools/person-kreds-622-ddl/koer-blok.zsh
PROD_URL = f"https://{PROD_ID}.supabase.co"
# Supabases offentlige rodcertifikat (prod-ca-2021, udløber 26/4 2031); ingen hemmelighed.
CA_FIL = Path(__file__).resolve().parent / "supabase-ca.crt"
CA_SHA256 = "700723581420dd1ac98fd7e9ac529f0ef210eadcaf87fc868a3ad7d114c2f3b7"
# Det eneste, programmerne arver. PG-værdierne kommer kun med til psql og pg_dump, se barnemiljoe().
ARVES = ("HOME", "PATH", "USER", "LOGNAME", "TMPDIR", "SSH_AUTH_SOCK", "LANG")
PG_NAVNE = ("PGHOST", "PGPORT", "PGUSER", "PGPASSWORD", "PGDATABASE")


class Fejl(Exception):
    """Et stop med en kode. Teksten må aldrig rumme hemmeligheder, Storage-stier eller URL'er.

    `varig`: et nyt forsøg om lidt hjælper ikke (login, certifikat, ukendt vært, forkert ur).
    `slutkode`: programmets, når det er et program, der har fejlet.
    """

    def __init__(self, kode: str, tekst: str, varig: bool = False):
        super().__init__(f"{kode}: {tekst}")
        self.kode = kode
        self.tekst = tekst
        self.varig = varig
        self.slutkode: int | None = None


@dataclass(frozen=True)
class Sftp:
    host: str
    bruger: str
    port: int
    mappe: str
    noegle: Path

    def __repr__(self) -> str:
        return "Sftp(skjult)"


@dataclass(frozen=True)
class Miljoe:
    rod: Path
    test: bool
    pg: dict[str, str]
    storage_url: str
    storage_noegle: str
    sftp: Sftp
    age_noeglefil: Path
    arv: dict[str, str] = field(default_factory=dict)  # det, programmerne arver: ARVES og LC_*
    age_modtager: str | None = None  # kun i testtilstand: den offentlige nøgle, der skal bruges

    def __repr__(self) -> str:
        return f"Miljoe(test={self.test})"

    def barnemiljoe(self) -> dict[str, str]:
        """Miljøet til underprocesser (pg_dump m.fl.): kun vores egne PG-værdier."""
        return {**self.arv, **self.pg}


def _linjer(fil: Path, navn: str, moenster: str) -> dict[str, str]:
    """Navngivne NAVN=værdi-linjer fra en fil; den sidste vinder."""
    try:
        tekst = fil.read_text(encoding="utf-8", errors="surrogateescape")
    except OSError:
        raise Fejl("OPSAETNING", f"kan ikke læse {navn}") from None
    ud = {}
    for linje in tekst.splitlines():
        fundet = re.match(moenster, linje)
        if fundet:
            v = fundet.group(2).strip()
            if len(v) > 1 and v[0] == v[-1] and v[0] in "\"'":
                v = v[1:-1]
            ud[fundet.group(1)] = v
    return ud


def _sftp(v: Mapping[str, str], hjem: str) -> Sftp:
    for navn in ("SFTP_HOST", "SFTP_USER", "SFTP_DIR", "SFTP_KEY"):
        if not v.get(navn):
            raise Fejl("SFTP_OPSAETNING", f"{navn} mangler")
    noegle, forstavelse = v["SFTP_KEY"], ""
    for start in ("~/", "$HOME/", "${HOME}/"):
        if noegle.startswith(start):
            noegle, forstavelse = noegle[len(start):], f"{hjem}/"
            break
    # Filen køres ikke, så variabler og kommentarer ville blive en del af værdien.
    for navn in ("SFTP_HOST", "SFTP_USER", "SFTP_PORT", "SFTP_DIR", "SFTP_KEY"):
        vaerdi = v.get(navn, "")
        if "$" in (noegle if navn == "SFTP_KEY" else vaerdi) or re.search(r"^#|\s#", vaerdi):
            raise Fejl("SFTP_OPSAETNING", f"{navn} rummer en variabel eller en kommentar")
    noegle = hjem if noegle == "~" else forstavelse + noegle
    port = v.get("SFTP_PORT") or "22"
    if not re.fullmatch(r"[0-9]{1,5}", port):
        raise Fejl("SFTP_OPSAETNING", "SFTP_PORT er ikke et portnummer")
    return Sftp(v["SFTP_HOST"], v["SFTP_USER"], int(port), v["SFTP_DIR"], Path(noegle))


def _noegle(vaerdi: str | None) -> str:
    if not vaerdi:
        raise Fejl("STORAGE_OPSAETNING", "SUPABASE_SERVICE_ROLE mangler")
    return vaerdi


def _certifikat() -> str:
    try:
        indhold = CA_FIL.read_bytes()
    except OSError:
        raise Fejl("CERTIFIKAT", "rodcertifikatet kan ikke læses") from None
    if hashlib.sha256(indhold).hexdigest() != CA_SHA256:
        raise Fejl("CERTIFIKAT", "rodcertifikatet har en uventet sha256")
    return str(CA_FIL)


def _lokal_url(url: str) -> bool:
    try:
        u = urlsplit(url)
        u.port  # ValueError ved en ugyldig port
    except ValueError:
        return False
    return (u.scheme == "http" and u.hostname == "127.0.0.1" and u.username is None
            and u.password is None and u.path in ("", "/") and not u.query and not u.fragment)


def _uden_for_private(stier: dict[str, Path], hjem: str) -> None:
    """Testtilstand må aldrig ramme den rigtige mappe, nøgle eller opsætning. Kun stier sammenlignes."""
    def dele(sti: Path) -> tuple[str, ...]:
        return tuple(d.casefold() for d in sti.resolve().parts)  # macOS skelner ikke store og små

    for navn, sti in stier.items():  # ssh folder selv ~bruger og %d ud, så kontrollen nedenfor så en anden sti
        if not sti.is_absolute() or "%" in str(sti):
            raise Fejl("IKKE_LOKAL", f"{navn} skal være en absolut sti uden %")
    # Brugerens rigtige hjem med, så en opdigtet HOME ikke omgår kontrollen.
    forbudte = [dele(Path(h) / ".private") for h in (hjem, pwd.getpwuid(os.getuid()).pw_dir)]
    for navn, sti in stier.items():
        if any(dele(sti)[:len(f)] == f for f in forbudte):
            raise Fejl("IKKE_LOKAL", f"{navn} ligger i .private")


def _test(e: Mapping[str, str], arv: dict[str, str], kun_kopier: bool) -> Miljoe:
    for navn, vaerdi in e.items():
        if PROD_ID in vaerdi:
            raise Fejl("IKKE_LOKAL", f"{navn} nævner prods projekt-id")
    for navn in ("PGSERVICE", "PGSERVICEFILE", "PGHOSTADDR"):
        if e.get(navn):
            raise Fejl("IKKE_LOKAL", f"{navn} er sat; kun en lokal socket er tilladt")
    host = e.get("PGHOST", "")
    if host and (not host.startswith("/") or "," in host):
        raise Fejl("IKKE_LOKAL", "PGHOST skal være tom eller en socket-mappe")
    if not e.get("PGDATABASE") or "=" in e["PGDATABASE"] or "://" in e["PGDATABASE"]:
        raise Fejl("IKKE_LOKAL", "PGDATABASE skal være et databasenavn")
    url = e.get("SUPABASE_URL", "")
    if not _lokal_url(url) and not (kun_kopier and "SUPABASE_URL" not in e):
        raise Fejl("IKKE_LOKAL", "SUPABASE_URL skal være http://127.0.0.1")
    if not e.get("SIKKERHEDSKOPI_AGE_NOEGLE"):
        raise Fejl("AGE_OPSAETNING", "SIKKERHEDSKOPI_AGE_NOEGLE mangler")
    if not e.get("SIKKERHEDSKOPI_AGE_MODTAGER"):
        raise Fejl("AGE_OPSAETNING", "SIKKERHEDSKOPI_AGE_MODTAGER mangler")
    sftp = _sftp(e, e["HOME"])
    if sftp.host != "127.0.0.1":
        raise Fejl("IKKE_LOKAL", "SFTP_HOST skal være 127.0.0.1")
    rod, age = Path(e["SIKKERHEDSKOPI_ROD"]), Path(e["SIKKERHEDSKOPI_AGE_NOEGLE"])
    _uden_for_private(
        {"SIKKERHEDSKOPI_ROD": rod, "SIKKERHEDSKOPI_AGE_NOEGLE": age, "SFTP_KEY": sftp.noegle,
         "SFTP_DIR": Path(sftp.mappe)}, e["HOME"])  # testens sftp-server arbejder direkte på Mac'ens filer
    return Miljoe(
        rod=rod, test=True, pg={n: e[n] for n in PG_NAVNE if e.get(n)},
        storage_url=url.rstrip("/"), storage_noegle="" if kun_kopier else _noegle(e.get("SUPABASE_SERVICE_ROLE")),
        sftp=sftp, age_noeglefil=age, arv=arv, age_modtager=e["SIKKERHEDSKOPI_AGE_MODTAGER"],
    )


def _database_og_storage(hjem: str) -> tuple[dict[str, str], str]:
    """Forbindelsen til prods database og Storage-nøglen fra ~/.Renviron."""
    r = _linjer(Path(hjem) / ".Renviron", ".Renviron",
                r"(SUPABASE_(?:HOST|PORT|USER|PASSWORD|DB|SSLMODE|URL|SERVICE_ROLE))=(.*)$")
    for navn in ("SUPABASE_HOST", "SUPABASE_USER", "SUPABASE_PASSWORD"):
        if not r.get(navn):
            raise Fejl("FORBINDELSE", f"{navn} mangler i .Renviron")
    # libpq læser en værtsliste (a,b), en socket-mappe og en forbindelsesstreng; de kunne pege et andet sted hen.
    for navn in ("SUPABASE_HOST", "SUPABASE_PORT", "SUPABASE_USER", "SUPABASE_DB"):
        if re.search(r"[,\s/\\=]", r.get(navn, "")):
            raise Fejl("FORBINDELSE", f"{navn} i .Renviron rummer et tegn, der ikke må være der")
    if PROD_ID not in r["SUPABASE_USER"] and PROD_ID not in r["SUPABASE_HOST"]:
        raise Fejl("FORKERT_PROJEKT", "forbindelsen nævner ikke prods projekt-id")
    if (r.get("SUPABASE_PORT") or "5432") != "5432":
        raise Fejl("PORT", "porten skal være 5432 (session-pooleren)")
    if (r.get("SUPABASE_URL") or PROD_URL).rstrip("/") != PROD_URL:
        raise Fejl("FORKERT_PROJEKT", "SUPABASE_URL er ikke prods adresse")
    pg = {
        "PGHOST": r["SUPABASE_HOST"], "PGPORT": "5432", "PGUSER": r["SUPABASE_USER"],
        "PGPASSWORD": r["SUPABASE_PASSWORD"], "PGDATABASE": r.get("SUPABASE_DB") or "postgres",
        # Uanset SUPABASE_SSLMODE: serverens certifikat og navn kontrolleres (jobbet kører uden opsyn).
        "PGSSLMODE": "verify-full", "PGSSLROOTCERT": _certifikat(),
        "PGCONNECT_TIMEOUT": "20", "PGGSSENCMODE": "disable",
    }
    return pg, _noegle(r.get("SUPABASE_SERVICE_ROLE"))


def _prod(hjem: str, arv: dict[str, str], kun_kopier: bool) -> Miljoe:
    pg, noegle = ({}, "") if kun_kopier else _database_og_storage(hjem)
    privat = Path(hjem) / ".private"
    sftp = _linjer(privat / "sftp-dump.env", "sftp-dump.env",
                   r"\s*(?:export\s+)?(SFTP_(?:HOST|USER|PORT|DIR|KEY))=(.*)$")
    return Miljoe(
        rod=privat / "sikkerhedskopi", test=False, pg=pg, storage_url=PROD_URL,
        storage_noegle=noegle, sftp=_sftp(sftp, hjem),
        age_noeglefil=privat / "age" / "daa-dump.key", arv=arv,
    )


def _kun_rod(rod: Path, test: bool, arv: dict[str, str]) -> Miljoe:
    return Miljoe(rod=rod, test=test, pg={}, storage_url="", storage_noegle="", sftp=Sftp("", "", 22, "", Path()),
                  age_noeglefil=Path(), arv=arv)


def laes(environ: Mapping[str, str], kun_kopier: bool = False, kun_rod: bool = False) -> Miljoe:
    """`kun_kopier` (udpak): kun nøglen og SFTP. Database og Storage læses ikke, så en ny Mac kan klare sig uden.

    `kun_rod` (oprydning og afinstaller): ingen opsætning læses, så de også virker, når den mangler.
    """
    hjem = environ.get("HOME")
    if not hjem:
        raise Fejl("HOME", "HOME er ikke sat")
    arv = {k: v for k, v in environ.items() if k in ARVES or k.startswith("LC_")}
    flag, rod = environ.get("SIKKERHEDSKOPI_TEST"), environ.get("SIKKERHEDSKOPI_ROD")
    if flag is not None or rod is not None:  # et sat, men tomt flag må aldrig give prod
        if flag != "1" or not rod:
            raise Fejl("TESTFLAG", "testtilstand kræver både SIKKERHEDSKOPI_TEST=1 og SIKKERHEDSKOPI_ROD")
        if kun_rod:
            _uden_for_private({"SIKKERHEDSKOPI_ROD": Path(rod)}, hjem)
            return _kun_rod(Path(rod), True, arv)
        return _test(environ, arv, kun_kopier)
    if kun_rod:
        return _kun_rod(Path(hjem) / ".private" / "sikkerhedskopi", False, arv)
    return _prod(hjem, arv, kun_kopier)


@contextmanager
def laas(m: Miljoe, navn: str = "laas", vent: float = 0) -> Iterator[None]:
    """Én kørsel ad gangen. flock slipper af sig selv ved kill -9; filen slettes aldrig. `vent` er sekunder til at få den."""
    m.rod.mkdir(mode=0o700, parents=True, exist_ok=True)
    m.rod.chmod(0o700)
    fd = os.open(m.rod / navn, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        os.fchmod(fd, 0o600)
        slut = time.monotonic() + vent
        while True:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= slut:
                    raise Fejl("LAAST", f"en anden {'kørsel' if navn == 'laas' else navn} er i gang") from None
            time.sleep(0.2)
        yield
    finally:
        os.close(fd)

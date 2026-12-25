"""Starter de eksterne programmer og stopper dem igen.

Hvert program får sin egen session: det kan ikke spørge om en adgangskode i terminalen, og det kan stoppes sammen med
sine egne børn. Programmernes stderr kan rumme persondata og skrives kun til en 0600-fil i kørslens mappe eller en
unavngiven midlertidig fil; fejltekster nævner kun program, slutkode og en årsag fra den faste liste AARSAGER.
"""
from __future__ import annotations

import os
import signal
import subprocess
import tempfile
import threading
from contextlib import contextmanager, suppress
from pathlib import Path
from typing import BinaryIO, Callable, Iterator, Mapping, TypeVar

from miljoe import Fejl

T = TypeVar("T")
BREW = "/opt/homebrew/bin"
PROGRAMMER: dict[str, list[str]] = {
    **{n: [f"{BREW}/{n}"] for n in ("pg_dump", "pg_restore", "psql", "age", "age-keygen")},
    **{n: [f"/usr/bin/{n}"] for n in ("sftp", "caffeinate", "tmutil", "osascript", "git")},
    "launchctl": ["/bin/launchctl"],
}
LANG = 3600  # sekunder; et program, der hænger, må ikke holde kørslen i live for evigt

# (stump i stderr, årsag, varig). Den første, der passer, gælder; de varige først. Stderr selv gives aldrig videre.
AARSAGER = (
    ("certificate verify failed", "certifikatet kunne ikke godkendes", True),
    ("password authentication failed", "login blev afvist", True),
    ("Host key verification failed", "serveren er ukendt eller har et andet fingeraftryk", True),
    ("Permission denied (", "login blev afvist", True),
    ("server version mismatch", "PostgreSQL-programmerne er ældre end databasen", False),
    ("permission denied for", "databasen giver ikke adgang til alt, der skal kopieres", False),
    ("No space left", "disken er fuld", False),
    ("could not translate host name", "serverens navn kan ikke slås op", False),
    ("Could not resolve", "serverens navn kan ikke slås op", False),
    ("Connection refused", "forbindelsen blev afvist", False),
    ("timed out", "serveren svarede ikke i tide", False),
    ("timeout expired", "serveren svarede ikke i tide", False),  # libpq's egen tidsgrænse
)

_koerende: set[subprocess.Popen] = set()


class Afbrudt(BaseException):
    """Ctrl-C, SIGTERM eller SIGHUP. BaseException, så ingen `except Fejl` eller nyt forsøg sluger den."""


class _Signal:
    modtaget = False
    tid = False  # det var den samlede grænse, der udløb
    udskudt = False  # sand, mens et program startes: det skal være noteret, før vi kan afbryde
    uafbrudt = False


def _modtag(signum, ramme) -> None:
    if _Signal.modtaget:
        return  # oprydningen er i gang og må ikke afbrydes
    _Signal.modtaget, _Signal.tid = True, signum == signal.SIGALRM
    if not _Signal.udskudt and not _Signal.uafbrudt:
        raise Afbrudt


@contextmanager
def afbrydelser(graense: float | None = None) -> Iterator[None]:
    """Gør de tre signaler til Afbrudt, så oprydningen når at køre.

    `graense` er sekunder til det hele. Den går samme vej, så intet undervejs kan sluge den, og ender som Fejl TID.
    """
    _Signal.modtaget = _Signal.tid = False
    foer = {}
    if threading.current_thread() is threading.main_thread():
        signaler = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP, *((signal.SIGALRM,) if graense else ()))
        foer = {s: signal.signal(s, _modtag) for s in signaler}
        if graense:
            signal.setitimer(signal.ITIMER_REAL, graense)
    try:
        yield
    except Afbrudt:
        if not _Signal.tid:
            raise
        raise Fejl("TID", f"stoppet; det tog over {f'{graense / 3600:g} timer' if graense >= 3600 else f'{graense / 60:g} minutter'}") from None
    finally:
        if graense and foer:
            signal.setitimer(signal.ITIMER_REAL, 0)
        for s, h in foer.items():
            signal.signal(s, h)
        _Signal.modtaget = _Signal.tid = False


@contextmanager
def uafbrudt() -> Iterator[None]:
    """Et signal venter, til blokken er færdig. Kun til korte skridt, der skal ske helt eller slet ikke."""
    _Signal.uafbrudt = True
    try:
        yield
    finally:
        _Signal.uafbrudt = False
    if _Signal.modtaget:
        raise Afbrudt


def afslut() -> None:
    """Fra nu af ignoreres signalerne, og alt, vi har startet, stoppes."""
    _Signal.modtaget = True
    for p in list(_koerende):
        _stop(p)


def _stop(p: subprocess.Popen) -> None:
    if p.returncode != 0:  # også efter en fejl: programmets egne børn kan leve videre
        for sig in (signal.SIGTERM, signal.SIGKILL):
            with suppress(ProcessLookupError, PermissionError):
                os.killpg(p.pid, sig)
            with suppress(subprocess.TimeoutExpired):
                p.wait(5)
    _koerende.discard(p)
    p.fejlfil.close()


def _fejl(kode: str, tekst: str, p: subprocess.Popen) -> Fejl:
    """En Fejl med årsagen, når det sidste, programmet skrev til stderr, rummer en kendt stump."""
    try:
        fd = p.fejlfil.fileno()
        fra = max(p.fejlstart, os.fstat(fd).st_size - 65536)
        stderr = os.pread(fd, 65536, fra).decode("utf-8", "replace")
    except (OSError, ValueError):
        stderr = ""
    for stump, aarsag, varig in AARSAGER:
        if stump in stderr:
            return Fejl(kode, f"{tekst}: {aarsag}", varig)
    return Fejl(kode, tekst)


def start(kode: str, navn: str, *arg: str, env: Mapping[str, str], mappe: Path | None = None, **kw) -> subprocess.Popen:
    if mappe:
        fejlfil = os.fdopen(os.open(mappe / f"{navn}.stderr", os.O_CREAT | os.O_RDWR | os.O_APPEND, 0o600), "rb", 0)
    else:
        fejlfil = tempfile.TemporaryFile(buffering=0)  # 0600 og uden navn; forsvinder med programmet
    fejlstart = os.fstat(fejlfil.fileno()).st_size  # programmer med samme navn deler fil
    _Signal.udskudt = True
    try:
        p = subprocess.Popen([*PROGRAMMER[navn], *arg], env=dict(env), stderr=fejlfil, start_new_session=True,
                             **{"stdin": subprocess.DEVNULL, "stdout": subprocess.DEVNULL, **kw})
        p.fejlfil, p.fejlstart = fejlfil, fejlstart
        _koerende.add(p)
    except OSError:
        fejlfil.close()
        raise Fejl(kode, f"{navn} kan ikke startes") from None
    finally:
        _Signal.udskudt = False
    if _Signal.modtaget and not _Signal.uafbrudt:
        raise Afbrudt
    return p


def _slut(kode: str, navn: str, p: subprocess.Popen, tilladt: tuple[int, ...] = (0,)) -> int:
    try:
        rc = p.wait(LANG)
    except subprocess.TimeoutExpired:
        raise Fejl(kode, f"{navn} svarede ikke i tide") from None
    if rc not in tilladt:
        fejl = _fejl(kode, f"{navn} sluttede med kode {rc}", p)
        fejl.slutkode = rc
        raise fejl
    return rc


@contextmanager
def _tidsgraense(kode: str, navn: str, p: subprocess.Popen) -> Iterator[None]:
    """Stopper programmet efter LANG, også midt i en strøm, vi selv venter på.

    Vi ser det som en afkortet strøm eller et lukket rør. Tidsgrænsen går derfor forud for den fejl, det giver. Er programmet
    allerede slut, gælder dets egen slutkode, og kun de børn, der holder røret åbent, stoppes.
    """
    udloebet = threading.Event()

    def stop() -> None:
        if p.returncode is not None:  # nummeret er givet fri og kan være en andens
            return
        if p.poll() is None:
            udloebet.set()
        with suppress(ProcessLookupError, PermissionError):
            os.killpg(p.pid, signal.SIGKILL)

    ur = threading.Timer(LANG, stop)
    ur.daemon = True
    ur.start()
    try:
        yield
    except Exception:
        if not udloebet.is_set():
            raise
    finally:
        ur.cancel()
    if udloebet.is_set():
        raise Fejl(kode, f"{navn} svarede ikke i tide")


def kald(kode: str, navn: str, *arg: str, env: Mapping[str, str], mappe: Path | None = None, ind: str | None = None,
         tid: float = LANG, tilladt: tuple[int, ...] = (0,), cwd: Path | None = None) -> tuple[int, str]:
    """Kører et program til ende og giver slutkode og stdout."""
    p = start(kode, navn, *arg, env=env, mappe=mappe, cwd=cwd, stdout=subprocess.PIPE,
              stdin=subprocess.DEVNULL if ind is None else subprocess.PIPE)
    try:
        ud, _ = p.communicate(None if ind is None else ind.encode(), timeout=tid)
        return _slut(kode, navn, p, tilladt), ud.decode("utf-8", "replace")
    except subprocess.TimeoutExpired:
        raise Fejl(kode, f"{navn} svarede ikke i tide") from None
    finally:
        _stop(p)


def laes_fra(kode: str, navn: str, *arg: str, env: Mapping[str, str], mappe: Path | None = None,
             laeser: Callable[[BinaryIO], T]) -> T:
    """Fører programmets stdout til `laeser`, som skal læse til ende. Slutkoden kontrolleres altid."""
    p = start(kode, navn, *arg, env=env, mappe=mappe, stdout=subprocess.PIPE)
    try:
        with _tidsgraense(kode, navn, p):
            resultat = laeser(p.stdout)
            p.stdout.close()  # er der noget ulæst, fejler programmet, og slutkoden afslører det
            _slut(kode, navn, p)
        return resultat
    finally:
        _stop(p)
        p.stdout.close()


def skriv_til(kode: str, navn: str, *arg: str, env: Mapping[str, str], mappe: Path,
              skriver: Callable[[BinaryIO], T]) -> T:
    """Fører det, `skriver` skriver, til programmets stdin. Slutkoden kontrolleres altid."""
    p = start(kode, navn, *arg, env=env, mappe=mappe, stdin=subprocess.PIPE)
    try:
        with _tidsgraense(kode, navn, p):
            resultat = skriver(p.stdin)
            p.stdin.close()
            _slut(kode, navn, p)
        return resultat
    except BrokenPipeError:
        with suppress(subprocess.TimeoutExpired):
            p.wait(5)
        raise _fejl(kode, f"{navn} stoppede for tidligt", p) from None
    finally:
        _stop(p)
        with suppress(BrokenPipeError):
            p.stdin.close()

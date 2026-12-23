"""Starter de eksterne programmer og stopper dem igen.

Hvert program får sin egen session: det kan ikke spørge om en adgangskode i terminalen, og det kan stoppes sammen med
sine egne børn. Programmernes stderr kan rumme persondata og skrives kun til en 0600-fil i kørslens mappe; fejltekster
nævner kun program og slutkode.
"""
from __future__ import annotations

import os
import signal
import subprocess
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

_koerende: set[subprocess.Popen] = set()


class Afbrudt(BaseException):
    """Ctrl-C, SIGTERM eller SIGHUP. BaseException, så ingen `except Fejl` eller nyt forsøg sluger den."""


class _Signal:
    modtaget = False
    udskudt = False  # sand, mens et program startes: det skal være noteret, før vi kan afbryde


def _modtag(signum, ramme) -> None:
    if _Signal.modtaget:
        return  # oprydningen er i gang og må ikke afbrydes
    _Signal.modtaget = True
    if not _Signal.udskudt:
        raise Afbrudt


@contextmanager
def afbrydelser() -> Iterator[None]:
    """Gør de tre signaler til Afbrudt, så oprydningen når at køre."""
    _Signal.modtaget = False
    foer = {}
    if threading.current_thread() is threading.main_thread():
        foer = {s: signal.signal(s, _modtag) for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)}
    try:
        yield
    finally:
        for s, h in foer.items():
            signal.signal(s, h)
        _Signal.modtaget = False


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


def start(kode: str, navn: str, *arg: str, env: Mapping[str, str], mappe: Path | None = None, **kw) -> subprocess.Popen:
    fejlfil = subprocess.DEVNULL
    if mappe:
        fejlfil = os.open(mappe / f"{navn}.stderr", os.O_CREAT | os.O_WRONLY | os.O_APPEND, 0o600)
    _Signal.udskudt = True
    try:
        p = subprocess.Popen([*PROGRAMMER[navn], *arg], env=dict(env), stderr=fejlfil, start_new_session=True,
                             **{"stdin": subprocess.DEVNULL, "stdout": subprocess.DEVNULL, **kw})
        _koerende.add(p)
    except OSError:
        raise Fejl(kode, f"{navn} kan ikke startes") from None
    finally:
        _Signal.udskudt = False
        if mappe:
            os.close(fejlfil)
    if _Signal.modtaget:
        raise Afbrudt
    return p


def _slut(kode: str, navn: str, p: subprocess.Popen, tilladt: tuple[int, ...] = (0,)) -> int:
    try:
        rc = p.wait(LANG)
    except subprocess.TimeoutExpired:
        raise Fejl(kode, f"{navn} svarede ikke i tide") from None
    if rc not in tilladt:
        raise Fejl(kode, f"{navn} sluttede med kode {rc}")
    return rc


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


def laes_fra(kode: str, navn: str, *arg: str, env: Mapping[str, str], mappe: Path,
             laeser: Callable[[BinaryIO], T]) -> T:
    """Fører programmets stdout til `laeser`, som skal læse til ende. Slutkoden kontrolleres altid."""
    p = start(kode, navn, *arg, env=env, mappe=mappe, stdout=subprocess.PIPE)
    try:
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
        resultat = skriver(p.stdin)
        p.stdin.close()
        _slut(kode, navn, p)
        return resultat
    except BrokenPipeError:
        raise Fejl(kode, f"{navn} stoppede for tidligt") from None
    finally:
        _stop(p)
        with suppress(BrokenPipeError):
            p.stdin.close()

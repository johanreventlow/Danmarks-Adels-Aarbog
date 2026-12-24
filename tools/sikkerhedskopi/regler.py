"""Reglerne for sikkerhedskopien: hvad der er en god kopi, hvad der må slettes, og hvad der blokerer.

Ren logik uden filer, netværk og database. Alle tider er i UTC.
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

MAKS_ALDER = timedelta(days=183)
ALLE_I = timedelta(days=30)  # så en kopi fra lige før en prod-ændring ikke fjernes af den næste
UGER = 8
MAANEDER = 6
TALLES_FALD = ("person", "fact", "media", "filer")


@dataclass(frozen=True)
class Kopi:
    navn: str
    tid: datetime  # med tidszone
    god: bool


@dataclass(frozen=True)
class Afstemning:
    mangler_i_storage: int
    ikke_hentet: int
    forkert_sum: int
    uden_medie: int

    @property
    def godkendt(self) -> bool:
        return self.ikke_hentet == 0 and self.forkert_sum == 0


def _felt(k: dict, navn: str, type_: type):
    vaerdi = k.get(navn)
    if type(vaerdi) is not type_:  # type() frem for isinstance: True er ikke et tal
        raise ValueError(f"ugyldig kvittering: feltet {navn}")
    return vaerdi


def fra_kvittering(k: dict, bytes_fundet: int | None) -> Kopi:
    """Det eneste sted, der afgør »god«. En ugyldig kvittering giver ValueError, aldrig en kopi."""
    if not isinstance(k, dict):
        raise ValueError("ugyldig kvittering: ikke et objekt")
    navn = _felt(k, "navn", str)
    if not navn or _felt(k, "format", int) != 1:
        raise ValueError("ugyldig kvittering: navn eller format")
    try:
        tid = datetime.fromisoformat(_felt(k, "tid", str))
    except ValueError:
        raise ValueError("ugyldig kvittering: feltet tid") from None
    if tid.utcoffset() != timedelta(0):
        raise ValueError("ugyldig kvittering: tid skal være i UTC")
    stoerrelse = _felt(k, "bytes", int)
    if stoerrelse <= 0 or not re.fullmatch(r"[0-9a-f]{64}", _felt(k, "sha256", str)):
        raise ValueError("ugyldig kvittering: bytes eller sha256")
    rimelig = _felt(k, "rimelig", bool)
    godkendt = _felt(k, "godkendt", bool)
    return Kopi(navn, tid, bytes_fundet == stoerrelse and (rimelig or godkendt))


def _uge(tid: datetime) -> tuple[int, int]:
    return tuple(tid.astimezone(timezone.utc).isocalendar()[:2])


def _maaned(tid: datetime) -> int:
    t = tid.astimezone(timezone.utc)
    return t.year * 12 + t.month - 1


def vaelg_sletning(kopier: list[Kopi], nu: datetime) -> set[str]:
    """Navnene på de kopier, der må slettes.

    Beholdes: alle gode i 30 dage, den nyeste gode, den nyeste gode i hver af de 8 seneste uger og den første gode i hver af de
    6 seneste måneder (den igangværende tæller med). Intet over 183 dage beholdes ud over den nyeste gode.
    Kopier, der ikke er gode, røres først efter 183 dage. Uden en god kopi under 183 dage slettes intet.
    Kopier dateret efter `nu` (skævt ur) tæller ikke med og slettes aldrig.
    """
    gode = sorted((k for k in kopier if k.god and k.tid <= nu), key=lambda k: k.tid)
    unge = [k for k in gode if nu - k.tid <= MAKS_ALDER]
    if not unge:
        return set()

    uger = {_uge(nu - timedelta(weeks=i)) for i in range(UGER)}
    pr_uge: dict[tuple[int, int], str] = {}
    pr_maaned: dict[int, str] = {}
    for k in unge:  # ældste først
        if _uge(k.tid) in uger:
            pr_uge[_uge(k.tid)] = k.navn  # den nyeste vinder
        if _maaned(nu) - _maaned(k.tid) < MAANEDER:
            pr_maaned.setdefault(_maaned(k.tid), k.navn)  # den første vinder
    behold = {gode[-1].navn, *pr_uge.values(), *pr_maaned.values(), *(k.navn for k in unge if nu - k.tid <= ALLE_I)}

    return {
        k.navn for k in kopier
        if k.tid <= nu and k.navn not in behold and (k.god or nu - k.tid > MAKS_ALDER)
    }


def afstem(
    krav: list[tuple[str, str, str | None]],
    listet: set[tuple[str, str]],
    hentet: dict[tuple[str, str], str],
) -> Afstemning:
    """Holder databasens filer (bøtte, sti, sha256) op mod dem, Storage har, og dem, der er hentet."""
    kraevet = {(boette, sti) for boette, sti, _ in krav}
    forkerte = {
        (boette, sti)
        for boette, sti, sha in krav
        if sha is not None and (boette, sti) in hentet and hentet[(boette, sti)].lower() != sha.lower()
    }
    return Afstemning(
        mangler_i_storage=len(kraevet - listet),
        ikke_hentet=len(listet - hentet.keys()),
        forkert_sum=len(forkerte),
        uden_medie=len(listet - kraevet),
    )


def for_mange_uden_fil(uden_fil: int, klare: int, foer: dict | None) -> bool:
    """Over 10 % af de klare medier er uden fil, og både antal og andel er steget siden den forrige gode kopi (`foer`)."""
    if uden_fil * 10 <= klare:
        return False
    uden_foer, klare_foer = (foer or {}).get("medier_uden_fil"), (foer or {}).get("klare_medier")
    kendt = type(uden_foer) is int and type(klare_foer) is int and klare_foer > 0
    return not kendt or (uden_fil > uden_foer and uden_fil * klare_foer > uden_foer * klare)


def for_stort_fald(foer: dict[str, int], nu: dict[str, int]) -> list[str]:
    """De af person, fact, media og filer, der er faldet mere end 10 %."""
    return [n for n in TALLES_FALD if n in foer and nu[n] * 10 < foer[n] * 9]

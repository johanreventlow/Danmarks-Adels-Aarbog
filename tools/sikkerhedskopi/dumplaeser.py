"""Læser rækkerne i COPY-blokkene i en SQL-udskrift fra pg_restore.

Fejlteksterne nævner kun tabel og linjenummer, aldrig indholdet.
"""
from __future__ import annotations

import re
from collections.abc import Iterable, Iterator

_NAVN = r'(?:"(?:[^"]|"")*"|[^\s.,()"]+)'
_COPY = re.compile(rf"^COPY ({_NAVN}(?:\.{_NAVN})?) \((.*)\) FROM stdin;$")
_TEGN = {"b": "\b", "f": "\f", "n": "\n", "r": "\r", "t": "\t", "v": "\v"}


def _uden_anfoerselstegn(tekst: str) -> list[str]:
    return [n[1:-1].replace('""', '"') if n.startswith('"') else n for n in re.findall(_NAVN, tekst)]


def _vaerdi(raa: str) -> str | None:
    if raa == r"\N":
        return None
    return re.sub(r"\\(.)", lambda m: _TEGN.get(m[1], m[1]), raa)


def raekker(linjer: Iterable[str]) -> Iterator[tuple[str, dict[str, str | None]]]:
    """(tabel, række) for hver datalinje. `linjer` skal komme fra en strøm, ikke fra splitlines()."""
    tabel = None
    kolonner: list[str] = []
    for nr, linje in enumerate(linjer, 1):
        linje = linje.removesuffix("\n")  # ikke strip(): tomme felter og U+2028 er data
        if tabel is None:
            if m := _COPY.match(linje):
                tabel = ".".join(_uden_anfoerselstegn(m[1]))
                kolonner = _uden_anfoerselstegn(m[2])
        elif linje == r"\.":
            tabel = None
        else:
            felter = linje.split("\t")
            if len(felter) != len(kolonner):
                raise ValueError(f"forkert antal felter i {tabel}, linje {nr}")
            yield tabel, dict(zip(kolonner, map(_vaerdi, felter)))
    if tabel is not None:
        raise ValueError(f"udskriften slutter midt i {tabel}")

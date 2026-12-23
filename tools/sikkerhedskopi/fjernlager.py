"""Kopierne på SFTP-serveren, i undermappen sikkerhedskopi/. Kun filer med vores egne navne ses og røres."""
from __future__ import annotations

import re
from datetime import datetime, timezone
from pathlib import Path

import programmer
from miljoe import Fejl, Miljoe

KORT = 300  # sekunder til et kald uden filoverførsel
_NAVN = re.compile(r"(?P<del>\.)?(?P<kopi>daa-kopi-(?P<tid>[0-9]{8}T[0-9]{6}Z)\.tar\.age)(?P<kvit>\.json)?(?(del)\.del)")
# `ls -n` får sftp selv til at skrive linjen, så formen er ens for alle servere.
_LINJE = re.compile(r"-\S*\s+\S+\s+\S+\s+\S+\s+([0-9]+)\s+\S+\s+\S+\s+\S+\s+(.+)")


def kopi_navn(tid: datetime) -> str:
    return f"daa-kopi-{tid.astimezone(timezone.utc):%Y%m%dT%H%M%SZ}.tar.age"


def midlertidigt(navn: str) -> str:
    return f".{navn}.del"


def tolk(navn: str) -> tuple[str, str, datetime] | None:
    """(kopiens navn, art, tid) med arten "kopi", "kvittering" eller "del"; None for alt fremmed."""
    if not (m := _NAVN.fullmatch(navn)):
        return None
    try:
        tid = datetime.strptime(m["tid"], "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc)
    except ValueError:
        return None
    return m["kopi"], "del" if m["del"] else "kvittering" if m["kvit"] else "kopi", tid


def _citer(sti: str) -> str:
    """Til sftp's kommandolinje. I dobbelte anførselstegn er * ? [ almindelige tegn."""
    return '"' + sti.replace('"', '\\"') + '"'


class Fjernlager:
    def __init__(self, m: Miljoe, arbejde: Path | None = None):
        s = m.sftp
        if re.search(r"[\x00-\x1f\x7f\\]", s.mappe) or not s.noegle.is_absolute():
            raise Fejl("SFTP_OPSAETNING", "SFTP_DIR eller SFTP_KEY kan ikke bruges som sti")
        self._mappe = f"{s.mappe.rstrip('/')}/sikkerhedskopi"
        self._arbejde, self._miljoe = arbejde, m.arv
        self._arg = ["-b", "-"]
        for valg in ("BatchMode=yes", "StrictHostKeyChecking=yes", "ConnectTimeout=20", "ServerAliveInterval=15",
                     "IdentitiesOnly=yes"):
            self._arg += ["-o", valg]
        self._arg += ["-i", str(s.noegle).replace("%", "%%")]  # ssh folder selv %d m.fl. ud
        if m.test:
            self._arg += ["-D", "/usr/libexec/sftp-server"]
        else:
            self._arg += ["-P", str(s.port), "--", f"{s.bruger}@{s.host}"]

    def _koer(self, *linjer: str, tid: float | None = None, tilladt: tuple[int, ...] = (0,)) -> tuple[int, str]:
        # Udskriften gentager kommandoerne med stier og gives aldrig videre.
        return programmer.kald("SFTP", "sftp", *self._arg, env=self._miljoe, mappe=self._arbejde, cwd=Path("/"),
                               ind="".join(x + "\n" for x in linjer), tid=tid or KORT, tilladt=tilladt)

    def _sti(self, navn: str) -> str:
        if tolk(navn) is None:
            raise ValueError("ikke et af kopiens egne navne")
        return _citer(f"{self._mappe}/{navn}")

    def findes(self) -> bool:
        """Falsk, når serveren svarer, men mappen ikke kan listes. Ingen forbindelse er en Fejl."""
        rc, _ = self._koer(f"ls -lan {_citer(self._mappe)}", tilladt=(0, 1))  # 1: kommandoen fejlede; 255: intet svar
        return rc == 0

    def klar(self) -> None:
        """Serveren svarer, og mappen findes."""
        mappe = _citer(self._mappe)
        if not self.findes():
            self._koer(f"mkdir {mappe}", f"chmod 700 {mappe}", f"ls -lan {mappe}")

    def send(self, lokal: Path, navn: str) -> None:
        self._koer(f"put {_citer(str(lokal))} {self._sti(navn)}", tid=programmer.LANG)

    def hent(self, navn: str, lokal: Path) -> None:
        self._koer(f"get {self._sti(navn)} {_citer(str(lokal))}", tid=programmer.LANG)

    def omdoeb(self, fra: str, til: str) -> None:
        self._koer(f"rename {self._sti(fra)} {self._sti(til)}")

    def slet(self, navn: str) -> None:
        self._koer(f"rm {self._sti(navn)}")

    def liste(self) -> dict[str, int]:
        """Navn og størrelse på vores egne filer. En liste, der ikke kan hentes, er en Fejl, aldrig en tom liste."""
        _, ud = self._koer(f"ls -lan {_citer(self._mappe)}")
        fundet = {}
        for linje in ud.split("\n"):
            if m := _LINJE.fullmatch(linje.rstrip("\r")):
                navn = m[2].rsplit("/", 1)[-1]
                if tolk(navn):
                    fundet[navn] = int(m[1])
        return fundet

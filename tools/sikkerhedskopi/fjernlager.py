"""Kopierne på SFTP-serveren, i undermappen sikkerhedskopi/. Kun filer med vores egne navne ses og røres."""
from __future__ import annotations

import re
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Callable, Iterable

import programmer
from miljoe import Fejl, Miljoe

KORT = 300  # sekunder til et kald uden filoverførsel
PAUSER = (2, 8)  # sekunder før 2. og 3. forsøg: nogle servere afviser mange forbindelser tæt på hinanden
BRUDT = 255  # sftp's slutkode, når forbindelsen fejler; 1 er et nej fra serveren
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

    def _koer(self, *linjer: str, tid: float | None = None, tilladt: tuple[int, ...] = (0,),
              gentag: bool = False) -> tuple[int, str]:
        """`gentag`: kaldet gør ingen skade, hvis det køres igen, så en brudt forbindelse prøves op til tre gange."""
        for pause in (*PAUSER, None):
            try:
                # Udskriften gentager kommandoerne med stier og gives aldrig videre.
                return programmer.kald("SFTP", "sftp", *self._arg, env=self._miljoe, mappe=self._arbejde, cwd=Path("/"),
                                       ind="".join(x + "\n" for x in linjer), tid=tid or KORT, tilladt=tilladt)
            except Fejl as e:
                if not gentag or pause is None or e.slutkode != BRUDT or e.varig:
                    raise
            time.sleep(pause)

    def _aendr(self, linje: str, sket: Callable[[dict[str, int]], bool], tilladt: tuple[int, ...] = (0,)) -> int:
        """En omdøbning eller sletning. Er forbindelsen brudt, kan den være sket, så listen afgør, om den gentages."""
        for pause in (*PAUSER, None):
            try:
                return self._koer(linje, tilladt=tilladt)[0]
            except Fejl as e:
                if e.slutkode != BRUDT or e.varig:
                    raise
                time.sleep(pause or 0)
                if sket(self.liste()):
                    return 0
                if pause is None:
                    raise

    def _omdoeb(self, fra: str, til: str, tilladt: tuple[int, ...] = (0,)) -> int:
        def sket(liste: dict[str, int]) -> bool:
            if fra not in liste and til not in liste:
                raise Fejl("SFTP", "en fil, der skulle omdøbes, er væk fra serveren")
            return fra not in liste
        return self._aendr(f"rename {self._sti(fra)} {self._sti(til)}", sket, tilladt)

    def _sti(self, navn: str) -> str:
        if tolk(navn) is None:
            raise ValueError("ikke et af kopiens egne navne")
        return _citer(f"{self._mappe}/{navn}")

    def findes(self) -> bool:
        """Falsk, når serveren svarer, men mappen ikke kan listes. Ingen forbindelse er en Fejl."""
        rc, _ = self._koer(f"ls -lan {_citer(self._mappe)}", tilladt=(0, 1), gentag=True)  # 1: kommandoen fejlede; 255: intet svar
        return rc == 0

    def klar(self) -> bool:
        """Serveren svarer, og mappen findes. Falsk, når den lige er oprettet, men ikke kunne få rettigheden 700."""
        if self.findes():
            return True
        mappe = _citer(self._mappe)
        self._koer(f"mkdir {mappe}")
        rc, _ = self._koer(f"chmod 700 {mappe}", tilladt=(0, 1, 255))  # svarer serveren ikke, fejler det næste kald
        self.liste()
        return rc == 0

    def send(self, lokal: Path, navn: str) -> None:
        linje = f"put {_citer(str(lokal))} {self._sti(navn)}"
        self._koer(linje, tid=programmer.LANG, gentag=tolk(navn)[1] == "del")  # kun en midlertidig fil må overskrives

    def hent(self, navn: str, lokal: Path) -> None:
        self._koer(f"get {self._sti(navn)} {_citer(str(lokal))}", tid=programmer.LANG, gentag=True)

    def hent_flere(self, navne: Iterable[str], mappe: Path) -> None:
        """Alle filerne til `mappe` under deres egne navne i én forbindelse."""
        if linjer := [f"get {self._sti(navn)} {_citer(str(mappe / navn))}" for navn in navne]:
            self._koer(*linjer, tid=programmer.LANG, gentag=True)

    def omdoeb(self, fra: str, til: str) -> None:
        self._omdoeb(fra, til)

    def erstat_kvittering(self, kopi: str, stoerrelse: int) -> None:
        """Den nye kvittering, sendt under sit midlertidige navn, afløser den gamle.

        Ikke alle servere vil omdøbe oven i en fil. Den gamle slettes kun, når serveren har svaret nej, og den nye ligger
        der hel. Er forbindelsen væk, afgør listen, om omdøbningen er sket; kan den ikke hentes, røres intet. Pakken røres aldrig.
        """
        kvit = f"{kopi}.json"
        ny = midlertidigt(kvit)
        if self._omdoeb(ny, kvit, tilladt=(0, 1)) == 0:
            return
        liste = self.liste()
        if liste.get(ny) != stoerrelse:
            raise Fejl("SFTP", "den nye kvittering ligger ikke på serveren; den gamle er ikke rørt")
        if kvit in liste:
            self.slet(kvit)
        self.omdoeb(ny, kvit)

    def slet(self, navn: str) -> None:
        self._aendr(f"rm {self._sti(navn)}", lambda liste: navn not in liste)

    def liste(self) -> dict[str, int]:
        """Navn og størrelse på vores egne filer. En liste, der ikke kan hentes, er en Fejl, aldrig en tom liste."""
        _, ud = self._koer(f"ls -lan {_citer(self._mappe)}", gentag=True)
        fundet = {}
        for linje in ud.split("\n"):
            if m := _LINJE.fullmatch(linje.rstrip("\r")):
                navn = m[2].rsplit("/", 1)[-1]
                if tolk(navn):
                    fundet[navn] = int(m[1])
        return fundet

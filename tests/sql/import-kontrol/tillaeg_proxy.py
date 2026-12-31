#!/usr/bin/env python3
"""Mellemmand mellem importprogrammet og en lokal testserver (#883 opgave 11a). Kun til prøver.

Programmet får PGHOST=<mappe>; mellemmanden lytter på <mappe>/.s.PGSQL.<port> og sender videre til den rigtige testserver (socket eller localhost).
Den forsinker hver tur, tæller ture, skriver hver sætning i en log og griber ind ved udvalgte sætninger. Programmet ved intet om den, så hverken
forsinkelsen eller de afbrudte forbindelser ligger i programmets egen kode.

En tur er det, klienten sender, efter at serveren sidst har svaret: det er ventetiden på netværket, uanset hvor mange beskeder der er i den.

Regler (JSON-liste): {"naar": <regex mod sætningen>, "nr": <hvilken forekomst, standard 1>, "handling": ..., "sek": ..., "sql": ...}
  draeb_foer    serverens proces afbrydes, før sætningen sendes
  tab_svar      sætningen udføres, men svaret når aldrig klienten: begge forbindelser lukkes
  sov           sætningen venter `sek` sekunder, og klienten hører heller intet fra serveren imens
  sql           `sql` køres i en anden forbindelse, før sætningen sendes; {pid} er programmets forbindelse. Svaret står i `svar`, fejl i `fejl`
  ret           `fra` skiftes ud med `til` i sætningen (fx en kortere tidsgrænse, end programmet beder om)
  sent          klienten mister forbindelsen med det samme, men serveren får først sætningen efter `sek` sekunder og udfører den så
  luk_doeren    som tab_svar, og nye forbindelser afvises derefter
"""
from __future__ import annotations

import json
import os
import re
import socket
import struct
import subprocess
import threading
import time
from pathlib import Path


class Proxy:
    """Kontekst: `ture`, `log` (tid, svar, forbindelse, sql; tider fra time.monotonic()) og `fejl` kan læses undervejs."""

    def __init__(self, mappe: Path, vaert: str, port: str, base: str, *, forsinkelse: float = 0.0, regler: "list | None" = None):
        self.mappe, self.vaert, self.port, self.base = Path(mappe), vaert, str(port), base
        self.forsinkelse, self.regler, self.log, self.ture, self.forbindelser = forsinkelse, [dict(r) for r in regler or []], [], 0, 0
        self.laas, self.aaben = threading.Lock(), True
        self.fejl, self.svar = [], []
        self.sti = self.mappe / f".s.PGSQL.{self.port}"
        if self.sti.exists():
            self.sti.unlink()
        self.dor = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.dor.bind(str(self.sti))
        self.dor.listen(8)
        threading.Thread(target=self._modtag, daemon=True).start()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.aaben = False
        self.dor.close()
        self.sti.unlink(missing_ok=True)

    def saetninger(self) -> list:
        return [l["sql"] for l in self.log]

    def psql(self, sql: str) -> subprocess.CompletedProcess:
        miljoe = {**os.environ, "PGHOST": self.vaert, "PGPORT": self.port, "PGDATABASE": self.base}
        return subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-c", sql], env=miljoe, capture_output=True, text=True, timeout=60)

    def _server(self) -> socket.socket:
        if self.vaert.startswith("/"):
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(f"{self.vaert}/.s.PGSQL.{self.port}")
            return s
        return socket.create_connection((self.vaert or "localhost", int(self.port)))

    def _modtag(self):
        while self.aaben:
            try:
                klient, _ = self.dor.accept()
            except OSError:
                return
            with self.laas:
                self.forbindelser += 1
                nr = self.forbindelser
            threading.Thread(target=Forbindelse(self, klient, self._server(), nr).koer, daemon=True).start()

    def find_regel(self, sql: str) -> "dict | None":
        with self.laas:
            for r in self.regler:
                if not r.get("brugt") and re.search(r["naar"], sql, re.S):
                    r["set"] = r.get("set", 0) + 1
                    if r["set"] == r.get("nr", 1):
                        r["brugt"] = True
                        return r
        return None


class Forbindelse:
    def __init__(self, proxy: Proxy, klient: socket.socket, server: socket.socket, nr: int):
        self.p, self.klient, self.server, self.nr = proxy, klient, server, nr
        self.pid, self.svaret, self.hold, self.klar, self.sidste = None, True, False, threading.Event(), None
        self.vaagen, self.traad = threading.Lock(), None

    def koer(self):
        self.traad = threading.Thread(target=self._fra_server, daemon=True)
        self.traad.start()
        try:
            self._fra_klient()
        except OSError:
            pass
        self._luk()

    def _luk(self):
        for s in (self.klient, self.server):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            s.close()

    @staticmethod
    def _praecis(s: socket.socket, n: int) -> bytes:
        ud = b""
        while len(ud) < n:
            stump = s.recv(n - len(ud))
            if not stump:
                raise OSError("lukket")
            ud += stump
        return ud

    def _fra_klient(self):
        start = self._praecis(self.klient, 4)
        self.server.sendall(start + self._praecis(self.klient, struct.unpack("!I", start)[0] - 4))
        tab = None
        while True:
            hoved = self._praecis(self.klient, 5)
            krop = self._praecis(self.klient, struct.unpack("!I", hoved[1:])[0] - 4)
            if self.svaret and hoved[:1] != b"X":
                self.svaret = False
                with self.p.laas:
                    self.p.ture += 1
                time.sleep(self.p.forsinkelse)
            sql = {b"Q": lambda: krop[:-1], b"P": lambda: krop.split(b"\0")[1]}.get(hoved[:1], lambda: None)()
            regel = None
            if sql is not None:
                tekst = sql.decode("utf-8", "replace")
                with self.p.laas:
                    self.sidste = {"tid": time.monotonic(), "svar": None, "forbindelse": self.nr, "sql": tekst}
                    self.p.log.append(self.sidste)
                regel = self.p.find_regel(tekst)
            handling = regel and regel["handling"]
            if handling == "sov":
                # Klienten sover: heller ikke serverens farvel når frem imens. Har serveren lukket, får klienten beskeden bagefter, og kaldet sendes ikke.
                with self.vaagen:
                    time.sleep(regel["sek"])
                self.traad.join(1)
                if not self.traad.is_alive():
                    return
            elif handling == "sql":
                r = self.p.psql(regel["sql"].replace("{pid}", str(self.pid)))
                (self.p.fejl if r.returncode else self.p.svar).append(r.stderr if r.returncode else r.stdout.strip())
            elif handling == "ret":
                if regel["fra"] not in tekst:
                    raise RuntimeError("ret kræver en sætning med teksten")
                # En enkel sætning er hele beskeden; en forberedt står mellem sit navn og parametrenes typer.
                krop = krop.replace(regel["fra"].encode(), regel["til"].encode(), 1)
                hoved = hoved[:1] + struct.pack("!I", len(krop) + 4)
            elif handling == "draeb_foer":
                self.p.psql(f"SELECT pg_terminate_backend({self.pid},5000)")
            elif handling == "sent":
                tab = handling
                self.klient.shutdown(socket.SHUT_RDWR)
                time.sleep(regel["sek"])
                # Klienten forbereder også COMMIT først; resten af dens beskeder kommer aldrig, så sætningen sendes her som en enkel.
                hoved, krop = b"Q" + struct.pack("!I", len(sql) + 5), sql + b"\0"
            elif handling in ("tab_svar", "luk_doeren"):
                tab = handling
            # Et forberedt kald udføres først ved Execute, og svaret kommer efter Sync; en enkel sætning er sin egen Execute og Sync.
            if tab and hoved[:1] in b"QE":
                self.hold = True
                self.klar.clear()
            self.server.sendall(hoved + krop)
            if self.hold and hoved[:1] in b"QS":
                self.klar.wait(30)
                if tab == "luk_doeren":
                    self.p.aaben = False
                    self.p.dor.close()
                    self.p.sti.unlink(missing_ok=True)
                return

    def _fra_server(self):
        try:
            while True:
                hoved = self._praecis(self.server, 5)
                krop = self._praecis(self.server, struct.unpack("!I", hoved[1:])[0] - 4)
                if hoved[:1] == b"K":
                    self.pid = struct.unpack("!I", krop[:4])[0]
                self.svaret = True
                if hoved[:1] == b"Z" and self.sidste:
                    self.sidste["svar"] = time.monotonic()
                if self.hold:
                    if hoved[:1] == b"Z":
                        self.klar.set()
                    continue
                with self.vaagen:
                    self.klient.sendall(hoved + krop)
        except OSError:
            self.klar.set()
            with self.vaagen:
                self._luk()


if __name__ == "__main__":
    import argparse
    a = argparse.ArgumentParser(description="Mellemmand til prøver; skriver ture og sætninger ved Ctrl-C")
    a.add_argument("--mappe", required=True)
    a.add_argument("--forsinkelse-ms", type=float, default=0)
    a.add_argument("--regler", default="[]")
    a = a.parse_args()
    with Proxy(Path(a.mappe), os.environ.get("PGHOST", ""), os.environ.get("PGPORT", "5432"), os.environ.get("PGDATABASE", "postgres"),
               forsinkelse=a.forsinkelse_ms / 1000, regler=json.loads(a.regler)) as p:
        try:
            while True:
                time.sleep(1)
        except KeyboardInterrupt:
            print(json.dumps({"ture": p.ture, "saetninger": p.log}, ensure_ascii=False))

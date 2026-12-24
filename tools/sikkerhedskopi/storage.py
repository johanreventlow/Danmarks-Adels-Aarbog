"""Læser billedfilerne i Supabase Storage. Kun GET og POST object/list-v2; intet skrives eller slettes.

Fejltekster rummer aldrig sti, URL eller svarets krop.
"""
from __future__ import annotations

import hashlib
import http.client
import json
import os
import ssl
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import quote

from miljoe import Fejl, Miljoe

TIMEOUT = 60
PAUSER = (2, 8)  # sekunder før 2. og 3. forsøg
FIL_TID = 1800  # sekunder til én fil i alt; TIMEOUT gælder kun ventetiden på den næste bid
SIDE = 1000


class FindesIkke(Exception):
    """Filen findes ikke i Storage."""


class _IngenOmdirigering(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **kw):
        return None  # nøglen må ikke følge med til en anden adresse


# ProxyHandler({}): ingen proxy fra miljøet, så nøglen går direkte til Storage.
_AABNER = urllib.request.build_opener(urllib.request.ProxyHandler({}), _IngenOmdirigering)


def _findes_ikke(e: urllib.error.HTTPError) -> bool:
    if e.code == 404:
        return True
    if e.code != 400:
        return False
    try:
        return str(json.loads(e.read(4096)).get("statusCode")) == "404"
    except (OSError, ValueError, AttributeError, http.client.HTTPException):
        return False


def _kald(m: Miljoe, kode: str, ende: str, laes, body: dict | None = None):
    """Ét kald med op til tre forsøg. `laes` får svaret og læser det færdigt."""
    hoveder = {"apikey": m.storage_noegle, "Authorization": f"Bearer {m.storage_noegle}",
               "User-Agent": "sikkerhedskopi/1"}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        hoveder["Content-Type"] = "application/json"
    varig = False
    for forsoeg in range(len(PAUSER) + 1):
        if forsoeg:
            time.sleep(PAUSER[forsoeg - 1])
        try:
            anmodning = urllib.request.Request(f"{m.storage_url}/storage/v1/{ende}", data=data, headers=hoveder)
            with _AABNER.open(anmodning, timeout=TIMEOUT) as svar:
                if svar.status != 200:
                    raise Fejl(kode, f"HTTP {svar.status}")
                return laes(svar)
        except urllib.error.HTTPError as e:
            with e:
                if kode == "STORAGE_HENT" and _findes_ikke(e):
                    raise FindesIkke("filen findes ikke i Storage") from None
                aarsag = f"HTTP {e.code}"
                if e.code < 500 and e.code not in (408, 429):
                    varig = e.code in (401, 403)  # nøglen bliver afvist
                    break
        except urllib.error.URLError as e:
            if isinstance(e.reason, ssl.SSLCertVerificationError):
                aarsag, varig = "certifikatet kunne ikke godkendes", True
                break
            aarsag = "forbindelsen fejlede"
        except (OSError, http.client.HTTPException):
            aarsag = "forbindelsen, svaret eller skrivningen fejlede"
        except ValueError:
            aarsag = "ugyldigt svar"
    raise Fejl(kode, aarsag, varig) from None


def _json(svar):
    return json.loads(svar.read())


def _navn(post, felt: str) -> str:
    navn = post.get(felt) if isinstance(post, dict) else None
    if not isinstance(navn, str) or not navn:
        raise Fejl("STORAGE_LISTE", "uventet svar")
    return navn


def boetter(m: Miljoe) -> list[str]:
    svar = _kald(m, "STORAGE_LISTE", "bucket", _json)
    if not isinstance(svar, list):
        raise Fejl("STORAGE_LISTE", "uventet svar")
    return [_navn(b, "id") for b in svar]


def list_filer(m: Miljoe, boette: str) -> list[str]:
    body = {"prefix": "", "limit": SIDE, "with_delimiter": False, "sortBy": {"column": "name", "order": "asc"}}
    filer: list[str] = []
    set_foer: set[str] = set()
    while True:
        side = _kald(m, "STORAGE_LISTE", f"object/list-v2/{quote(boette, safe='')}", _json, body)
        # Et uventet svar må aldrig ligne en tom eller færdig liste.
        if (not isinstance(side, dict) or not isinstance(side.get("objects"), list)
                or not isinstance(side.get("hasNext"), bool)):
            raise Fejl("STORAGE_LISTE", "uventet svar")
        filer += [_navn(o, "name") for o in side["objects"]]
        if not side["hasNext"]:
            return filer
        naeste = _navn(side, "nextCursor")
        if naeste in set_foer:
            raise Fejl("STORAGE_LISTE", "gentaget cursor")
        set_foer.add(naeste)
        body["cursor"] = naeste


def hent(m: Miljoe, boette: str, sti: str, maal: Path) -> str:
    """Henter én fil til `maal` og giver dens sha256. `maal` skrives kun, når hele filen er modtaget."""
    dele = sti.split("/")
    if any(d in ("", ".", "..") for d in dele):
        raise Fejl("STORAGE_HENT", "ugyldig sti")
    try:
        ende = "object/" + "/".join(quote(d, safe="") for d in [boette, *dele])
    except UnicodeError:
        raise Fejl("STORAGE_HENT", "ugyldig sti") from None

    slut = time.monotonic() + FIL_TID

    def gem(svar) -> str:
        fd, midlertidig = tempfile.mkstemp(dir=maal.parent, prefix=".hent-")  # 0600
        try:
            sha, antal = hashlib.sha256(), 0
            with os.fdopen(fd, "wb") as fil:
                while stykke := svar.read1(1 << 20):  # read() venter på hele megabyten, også når den drypper
                    if time.monotonic() > slut:
                        raise Fejl("STORAGE_HENT", "en fil blev ikke færdig i tide")
                    fil.write(stykke)
                    sha.update(stykke)
                    antal += len(stykke)
            # read1(n) opdager ikke selv et afkortet svar; chunked fejler derimod i read1.
            if not svar.chunked:
                laengde = svar.headers.get("Content-Length")
                if laengde is None or int(laengde) != antal:
                    raise http.client.IncompleteRead(b"")
            os.replace(midlertidig, maal)
            return sha.hexdigest()
        finally:
            if os.path.exists(midlertidig):
                os.remove(midlertidig)

    return _kald(m, "STORAGE_HENT", ende, gem)

"""Giver én login-konto en ny adgangskode i et gendannet Supabase-projekt: python3 -I saet_kode.py <mappe fra udpak> <projektets id> <kontoens id>

Bruges af »gendan kode« (docs/runbooks/gendan-fra-sikkerhedskopi.md, trin 7). Adgangskoden og projektets hemmelige nøgle tastes, vises
ikke og gemmes ikke. De sendes kun til Supabases Auth Admin API over TLS, aldrig gennem SQL. Ved fejl vises en fast kode, ikke svaret.
"""
from __future__ import annotations

import getpass
import http.client
import json
import re
import sys
import urllib.error
import urllib.request
import warnings
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # python -I lægger ikke selv mappen i stien
import laeg_op  # noqa: E402
import storage  # noqa: E402
from miljoe import Fejl  # noqa: E402

BRUG = "brug: saet_kode.py <mappe fra udpak> <projektets id> <kontoens id>"
FEJL = {401: ("NOEGLE", "nøglen afvises"), 403: ("NOEGLE", "nøglen afvises"), 404: ("KONTO", "kontoen findes ikke"),
        422: ("KODE", "Supabase godtager ikke adgangskoden; vælg en anden")}


def saet_kode(url: str, konto: str, kode: str, noegle: str) -> None:
    hoveder = {"apikey": noegle, "Authorization": f"Bearer {noegle}", "Content-Type": "application/json", "User-Agent": "sikkerhedskopi/1"}
    kald = urllib.request.Request(f"{url}/auth/v1/admin/users/{konto}", json.dumps({"password": kode}).encode(), hoveder, method="PUT")
    try:
        with storage._AABNER.open(kald, timeout=storage.TIMEOUT) as svar:
            rigtig = json.loads(svar.read()).get("id") == konto
    except urllib.error.HTTPError as e:
        e.close()
        raise Fejl(*FEJL.get(e.code, ("AUTH", f"HTTP {e.code}; prøv igen"))) from None
    except (OSError, http.client.HTTPException):
        raise Fejl("FORBINDELSE", "projektet svarer ikke; prøv igen") from None
    except (ValueError, AttributeError):
        rigtig = False
    if not rigtig:
        raise Fejl("AUTH", "svaret kan ikke genkendes; prøv igen")
    print("OK kode")


def _tast(spoerg: str) -> str:
    """Kun når det kan tastes skjult. getpass ville ellers blot advare og vise det."""
    with warnings.catch_warnings():
        warnings.simplefilter("error", getpass.GetPassWarning)
        try:
            return getpass.getpass(spoerg)
        except getpass.GetPassWarning:
            raise Fejl("SYNLIG", "det kan ikke tastes skjult her; brug et almindeligt Terminal-vindue") from None
        except EOFError:
            raise Fejl("AFBRUDT", "intet svar; intet er ændret") from None


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(BRUG, file=sys.stderr)
        return 2
    mappe, projekt, konto = argv
    try:
        laeg_op.kontroller_projekt(mappe, projekt)
        if not re.fullmatch(r"[0-9a-f-]{36}", konto):
            raise Fejl("KONTO", "kontoens id er forkert")
        kode = _tast("Ny adgangskode: ")
        if len(kode) < 12 or len(kode.encode()) > 72 or _tast("Den samme igen: ") != kode:  # bcrypt bruger kun 72 tegn
            raise Fejl("KODE", "under 12 tegn, for lang eller ikke ens; intet er ændret")
        noegle = _tast("Projektets hemmelige nøgle: ")
        if not re.fullmatch(r"[!-~]+", noegle):
            raise Fejl("NOEGLE", "nøglen er tom eller har forkerte tegn; intet er ændret")
        saet_kode(f"https://{projekt}.supabase.co", konto, kode, noegle)
        return 0
    except Fejl as e:
        print(f"STOP {e.kode}: {e.tekst}", file=sys.stderr)
    except Exception as e:  # teksten kan rumme det tastede
        print(f"STOP UVENTET: {type(e).__name__}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

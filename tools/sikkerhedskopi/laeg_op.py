"""Lægger alle billedfiler fra en udpakket kopi op i et NYT Supabase-projekt: python3 -I laeg_op.py <mappe> <projektets id>

Bruges kun ved gendannelse (docs/runbooks/gendan-fra-sikkerhedskopi.md). Id'et skal være det, der står i projekt.txt i mappen fra
trin 1. Nøglen indtastes, vises ikke og gemmes ikke. Bøtterne skal findes og være private. Ligger der filer i projektet, som kopien
ikke har, stoppes der, før noget lægges op, og til sidst skal listen passe præcis. En fil, der allerede er der, overskrives ikke, men hentes og sammenlignes, så kommandoen
kan køres igen. Skærmen viser kun antal.
"""
from __future__ import annotations

import getpass
import hashlib
import http.client
import json
import mimetypes
import re
import sys
import urllib.error
import urllib.request
import warnings
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import quote

sys.path.insert(0, str(Path(__file__).resolve().parent))  # python -I lægger ikke selv mappen i stien
import kopi  # noqa: E402
import storage  # noqa: E402
from miljoe import PROD_ID, Fejl  # noqa: E402

BRUG = "brug: laeg_op.py <mappe fra udpak> <projektets id>"


def _filer(mappe: Path) -> list[tuple[Path, str, str, str]]:
    """(fil, bøtte, sti, sha256) for hver fil i kopien. Alle kontrolleres mod indholdslisten, før noget sendes."""
    try:
        filer = json.loads((mappe / "indhold.json").read_bytes())["filer"]
        ud = [(mappe / "filer" / f["boette"] / nr, f["boette"], f["sti"], f["sha256"]) for nr, f in filer.items()]
        hele = all(kopi.sha_fil(mappe / "filer" / f["boette"] / nr) == (f["sha256"], f["bytes"]) for nr, f in filer.items())
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        raise Fejl("INDHOLD", "indhold.json eller en af filerne mangler eller kan ikke læses") from None
    if not hele:
        raise Fejl("KOPI_AENDRET", "en af filerne er ikke den, indholdslisten beskriver")
    if any(d in ("", ".", "..") for _, _, sti, _ in ud for d in sti.split("/")):
        raise Fejl("INDHOLD", "en af stierne er ugyldig")
    return ud


def _kald(url: str, noegle: str, data: bytes | None = None, art: str = "") -> tuple[int, bytes]:
    hoveder = {"apikey": noegle, "Authorization": f"Bearer {noegle}", "User-Agent": "sikkerhedskopi/1"}
    if data is not None:
        hoveder |= {"Content-Type": art, "x-upsert": "false"}
    try:
        with storage._AABNER.open(urllib.request.Request(url, data=data, headers=hoveder), timeout=storage.TIMEOUT) as svar:
            return svar.status, svar.read()
    except urllib.error.HTTPError as e:
        with e:
            return e.code, e.read(4096)
    except (OSError, http.client.HTTPException):
        raise Fejl("FORBINDELSE", "projektet svarer ikke; kør kommandoen igen") from None


def _findes(status: int, krop: bytes) -> bool:
    try:
        return status == 409 or status == 400 and str(json.loads(krop).get("statusCode")) == "409"
    except (ValueError, AttributeError):
        return False


def _boetter(url: str, noegle: str) -> dict[str, bool]:
    status, krop = _kald(f"{url}/storage/v1/bucket", noegle)
    try:
        boetter = {b["id"]: b["public"] for b in json.loads(krop)} if status == 200 else None
    except (ValueError, KeyError, TypeError):
        boetter = None
    if boetter is None:
        raise Fejl("BOETTER", f"bøtterne kunne ikke læses (HTTP {status}); tjek projektets id og nøglen")
    return boetter


def laeg_op(mappe: Path, url: str, noegle: str) -> None:
    filer, boetter = _filer(mappe), _boetter(url, noegle)
    if mangler := {b for _, b, _, _ in filer} - {b for b, offentlig in boetter.items() if offentlig is False}:
        raise Fejl("BOETTER", f"{len(mangler)} bøtter mangler eller er ikke private; intet er lagt op")
    m, kendte = SimpleNamespace(storage_url=url, storage_noegle=noegle), {(b, sti) for _, b, sti, _ in filer}

    def i_projektet(boetter: dict[str, bool]) -> set[tuple[str, str]]:
        return {(b, sti) for b in boetter for sti in storage.list_filer(m, b)}
    if fremmede := i_projektet(boetter) - kendte:
        raise Fejl("FREMMEDE_FILER", f"{len(fremmede)} filer i projektet er ikke med i kopien; intet er lagt op")
    nye = gamle = 0
    for fil, boette, sti, sha in filer:
        art = mimetypes.guess_type(sti)[0] or "application/octet-stream"
        adresse = f"{url}/storage/v1/object/{quote(boette, safe='')}/{quote(sti)}"
        data = fil.read_bytes()
        if hashlib.sha256(data).hexdigest() != sha:
            raise Fejl("KOPI_AENDRET", f"en af filerne er ændret undervejs, efter {nye + gamle} filer")
        status, krop = _kald(adresse, noegle, data, art)
        if status == 200:
            nye += 1
        elif _findes(status, krop):
            status, krop = _kald(adresse, noegle)
            if status != 200:
                raise Fejl("LAEG_OP", f"en fil kunne ikke hentes og sammenlignes (HTTP {status}); kør kommandoen igen")
            if hashlib.sha256(krop).hexdigest() != sha:
                raise Fejl("ANDEN_FIL", "en fil i projektet er ikke den fra kopien; slet indholdet af bøtten, og kør igen")
            gamle += 1
        else:
            raise Fejl("LAEG_OP", f"HTTP {status} efter {nye + gamle} filer; kør kommandoen igen")
    if forskel := i_projektet(_boetter(url, noegle)) ^ kendte:
        raise Fejl("AFSTEMNING", f"{len(forskel)} filer mangler eller er for meget i projektet; kør kommandoen igen")
    print(f"ANTAL lagt_op {nye}\nANTAL fandtes {gamle}\nOK laeg_op: {nye + gamle} filer er i projektet")


def _noegle() -> str:
    """Nøglen, kun når den kan skrives skjult. getpass ville ellers blot advare og vise den."""
    with warnings.catch_warnings():
        warnings.simplefilter("error", getpass.GetPassWarning)
        try:
            return getpass.getpass("Projektets hemmelige nøgle: ").strip()
        except getpass.GetPassWarning:
            raise Fejl("NOEGLE", "nøglen kan ikke skrives skjult her; brug et almindeligt Terminal-vindue") from None


def kontroller_projekt(mappe: str, projekt: str) -> None:
    """Id'et skal være det, der blev skrevet i den udpakkede mappe, da projektet blev mærket. Bruges også af saet_kode.py."""
    if not re.fullmatch(r"[a-z]{20}", projekt) or projekt == PROD_ID:
        raise Fejl("FORKERT_PROJEKT", "id'et er forkert, eller det er det gamle projekt")
    try:
        rigtigt = (Path(mappe) / "projekt.txt").read_text(encoding="ascii").strip() == projekt
    except (OSError, ValueError):
        rigtigt = False
    if not rigtigt:
        raise Fejl("FORKERT_PROJEKT", "id'et er ikke det, der står i projekt.txt i mappen fra trin 1")


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(BRUG, file=sys.stderr)
        return 2
    mappe, projekt = argv
    try:
        kontroller_projekt(mappe, projekt)
        laeg_op(Path(mappe), f"https://{projekt}.supabase.co", _noegle())
        return 0
    except Fejl as e:
        print(f"STOP {e.kode}: {e.tekst}", file=sys.stderr)
    except Exception as e:  # teksten kan rumme data
        print(f"STOP UVENTET: {type(e).__name__}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

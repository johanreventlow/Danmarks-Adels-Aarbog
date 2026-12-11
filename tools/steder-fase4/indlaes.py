"""Steder fase 4, Task 1: input, stivagt til private filer og normalisering (kun stdlib).

Fundamentet, som de øvrige moduler i tools/steder-fase4 indlæser via sti. Ingen databaseadgang.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import tempfile
import uuid
from dataclasses import dataclass
from pathlib import Path

ROD_MILJOE = "STEDER_FASE4_PRIVAT_ROD"


def _sti_fejl(tekst: str) -> SystemExit:
    return SystemExit(f"STEDER_FASE4_STI: {tekst}")


def _rod() -> Path:
    r = os.environ.get(ROD_MILJOE)
    return Path(r) if r else Path.home() / ".private"


def sti_privat(p: Path) -> Path:
    """Afviser stier uden for den private rod og stier i et git-checkout (.git som mappe eller fil)."""
    rod = _rod().expanduser().resolve()
    sti = Path(p).expanduser().resolve()
    if sti != rod and rod not in sti.parents:
        raise _sti_fejl(f"stien ligger uden for den private rod: {sti}")
    for f in [sti, *sti.parents]:
        if (f / ".git").exists():
            raise _sti_fejl(f"stien ligger i et git-checkout: {f}")
    return sti


def sha256_fil(p: Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for blok in iter(lambda: f.read(1 << 20), b""):
            h.update(blok)
    return h.hexdigest()


def skriv_privat(p: Path, data: bytes) -> str:
    """Opretter mapper med 0700, skriver atomisk med 0600, afviser en eksisterende fil. Returnerer sha256."""
    sti = sti_privat(p)
    if sti.exists() or sti.is_symlink():
        raise _sti_fejl(f"filen findes allerede: {sti}")
    rod = _rod().expanduser().resolve()
    mangler = []
    d = sti.parent
    while d != rod and not d.exists():
        mangler.append(d)
        d = d.parent
    if not d.exists():
        mangler.append(d)
    for m in reversed(mangler):
        m.mkdir(mode=0o700)
        os.chmod(m, 0o700)
    fd, tmp = tempfile.mkstemp(dir=sti.parent, prefix=".tmp-")
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        # link() fejler, hvis målet findes: aldrig overskriv.
        try:
            os.link(tmp, sti)
        except FileExistsError:
            raise _sti_fejl(f"filen findes allerede: {sti}")
    finally:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
    return hashlib.sha256(data).hexdigest()


def stedform_norm(s: str) -> str:
    """Spejl af private.stedform_norm (schema.sql): lower, uden U+00AD, bindestreg+linjeskift samlet, blanktegn -> ét
    mellemrum, btrim (kun mellemrum)."""
    t = s.lower().replace("\u00ad", "")
    t = re.sub(r"-\r?\n", "", t)
    t = re.sub(r"\s+", " ", t)
    return t.strip(" ")


_RELATIV = re.compile(
    r"(^|[\s(,])(s\.\s?st\.|smst\.|s\.\s?m\.|s\.\s?[åÅ]\.)($|[\s),;])", re.IGNORECASE
)


def er_relativ_ordlyd(s: str | None) -> bool:
    """Spejl af private.er_relativ_ordlyd (schema.sql)."""
    if s is None:
        return False
    return _RELATIV.search(s) is not None


@dataclass
class Input:
    afgoerelser: list
    samlet: dict
    afvigelser: dict
    foer: dict
    redaktoer_uid: str
    sha: dict


def _laes_bytes(p: Path) -> tuple:
    with open(p, "rb") as f:
        b = f.read()
    return b, hashlib.sha256(b).hexdigest()


def laes_input(afg: Path, saml: Path, afv: Path, foer: Path, uid: str) -> Input:
    try:
        u = uuid.UUID(str(uid))
    except (ValueError, AttributeError, TypeError):
        raise SystemExit("STEDER_FASE4_INPUT: redaktoer_uid er ikke en UUID")
    if str(u) != str(uid):
        raise SystemExit("STEDER_FASE4_INPUT: redaktoer_uid er ikke en kanonisk (små bogstaver, med bindestreger) UUID")
    ba, sa = _laes_bytes(afg)
    bs, ss = _laes_bytes(saml)
    bv, sv = _laes_bytes(afv)
    bf, sf = _laes_bytes(foer)
    a = json.loads(ba.decode("utf-8"))
    afgoerelser = a["afgoerelser"] if isinstance(a, dict) else a
    samlet = {int(r["place_id"]): r for r in json.loads(bs.decode("utf-8"))}
    afvigelser = json.loads(bv.decode("utf-8"))
    f = json.loads(bf.decode("utf-8"))
    for kategori in ("steder", "navneformer"):
        for r in f.get(kategori, []):
            navn = r["navn"] if kategori == "steder" else r["navneform"]
            if navn is None:
                continue
            if stedform_norm(navn) != r["norm"]:
                raise SystemExit(
                    f"STEDER_FASE4_REGEL 9: norm afviger fra databasens for {kategori} id {r['id']}"
                )
    sha = {"afgoerelser": sa, "samlet": ss, "afvigelser": sv, "foer": sf}
    return Input(afgoerelser, samlet, afvigelser, f, str(u), sha)

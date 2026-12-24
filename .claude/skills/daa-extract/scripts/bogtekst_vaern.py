"""Poster, hvis tekst importens kort aldrig viser: dem, der står som udelukkede på kildens positivliste (`model_tilladelse.py`).

Kortfiler og klik-ark kan blive læst af en model, når svarene skal foreslås.  Teksten erstattes derfor, lige når den kommer fra
databasen, af en fast sætning med tekstens sha i bogstaver (så ingen tror, den rummer et årstal).  Sha'en gør, at et svar stadig er
bundet til netop den tekst: ændres den, stilles kortet igen.
"""
from __future__ import annotations

import copy
import hashlib
import json
from pathlib import Path
from typing import NamedTuple

LEVERANDOERFIL = Path(__file__).resolve().parents[1] / "references" / "model-leverandoerer.json"
NAVN = "Navnet vises ikke her"
NAVN_MED_TITEL = "greve (navnet vises ikke her)"   # reglen om navne med titel skal give samme svar som for bogens navn
_CIFRE = str.maketrans("0123456789", "ghijklmnop")
_START = "Bogens tekst vises ikke her, fordi den kan handle om en nulevende. Slå op i bogen. ["


class VaernFejl(ValueError):
    """Beskeden er en kode og højst et antal."""

    def __init__(self, kode: str):
        super().__init__(kode)
        self.kode = kode


class Vaern(NamedTuple):
    udelukkede: frozenset[str] = frozenset()
    alle: frozenset[str] = frozenset()   #: hver post på listen, også de tilladte: skal være præcis importens poster


def laes_udelukkede(sti: Path, *, leverandoerfil: Path = LEVERANDOERFIL) -> Vaern:
    """Listens poster fra den positivliste, repoet har låst med sha og antal."""
    import model_tilladelse   # sen import: kun ældre udgaver har en liste
    try:
        liste = json.loads(Path(sti).read_text(encoding="utf-8"))
        laas = json.loads(Path(leverandoerfil).read_text(encoding="utf-8"))["kilder"][liste["kilde"]]
        noegler = frozenset(u["record_key"] for u in liste["udelukkede"])
        alle = noegler | {t["record_key"] for t in liste["tilladte"]}
        gyldig = (len(alle) == len(liste["udelukkede"]) + len(liste["tilladte"]) and model_tilladelse.liste_sha256(liste) == liste["liste_sha256"] == laas["liste_sha256"]
                  and len(noegler) == len(liste["udelukkede"]) == laas["antal_udelukkede"] and len(liste["tilladte"]) == laas["antal_tilladte"])
    except (OSError, ValueError, KeyError, TypeError):
        raise VaernFejl("UDELUKKEDE_LISTE_UGYLDIG") from None
    if not gyldig:
        raise VaernFejl("UDELUKKEDE_LISTE_AFVIGER")
    return Vaern(noegler, alle)


def skjul(tekst: str) -> str:
    return tekst if tekst.startswith(_START) else _START + hashlib.sha256(tekst.encode("utf-8")).hexdigest().translate(_CIFRE) + "]"


def post(persona_key: str | None, praefiks: str) -> str:
    """Postnøglen bag en hovedposts eller en ægtefælles persona (`<præfiks><post>[#<sted>]`)."""
    return (persona_key or "").removeprefix(praefiks).split("#")[0]


def godkendelse(data: dict, vaern: Vaern) -> dict:
    """Hovedgodkendelsens grundlag (udvaelg_godkendelse.sql).  Listen skal have præcis importens poster: ellers hører den til en anden
    udgave eller en ældre læsning, og en tekst, der ikke måtte vises, ville slippe igennem."""
    if vaern.alle != set(data["noegler"]["poster"]):
        raise VaernFejl("UDELUKKEDE_LISTE_PASSER_IKKE_TIL_IMPORTEN")
    udelukkede = vaern.udelukkede
    ud = copy.deepcopy(data)
    for d in ud["doedsgrundlag"]:
        if d["noegle"].get("record_key") in udelukkede:
            d["tekster"] = [skjul(t) for t in d["tekster"]]
    for h in ud["huller"]:
        if h["record_key"] in udelukkede:
            for f in h["forekomster"]:
                f["klausuler"] = [skjul(t) for t in f["klausuler"]]
    return ud


def tillaeg(data: dict, udelukkede: frozenset[str], praefiks: str) -> dict:
    """Ægtefællernes grundlag (udvaelg_tillaeg.sql)."""
    import build_import_manifest as bim   # sen import: kun ældre udgaver har en liste
    ud = copy.deepcopy(data)
    for a in ud["aegtefaeller"]:
        if aegtefaelle_skjult(a, udelukkede, praefiks) and (a["navn"] or "").strip():
            a["navn"] = NAVN if bim.uden_opretteligt_navn(a["navn"]) is None else NAVN_MED_TITEL
        for v in a["vielser"]:
            if v["klausul"] is not None and post(v["hovedperson"], praefiks) in udelukkede:
                v["klausul"] = skjul(v["klausul"])
    return ud


def aegtefaelle_skjult(a: dict, udelukkede: frozenset[str], praefiks: str) -> bool:
    return bool({post(m, praefiks) for m in (a["persona_key"], *(v["hovedperson"] for v in a["vielser"]))} & udelukkede)


def tekster(poster: dict[str, list[str]], udelukkede: frozenset[str]) -> dict[str, list[str]]:
    """{postnøgle: [tekst]} (navnepar_tekster.sql)."""
    return {k: [skjul(t) for t in v] if k in udelukkede else v for k, v in poster.items()}


def visning(v: dict, aegtefaeller: list[dict], udelukkede: frozenset[str], praefiks: str) -> dict:
    """Klik-arkets visning (kort_ark_visning.sql): tekst, navn og årstal for posten selv og for dens ægtefæller."""
    if udelukkede - set(v["poster"]):
        raise VaernFejl("UDELUKKEDE_IKKE_I_IMPORTEN")
    ud = copy.deepcopy(v)
    for k in udelukkede:
        ud["poster"][k]["tekster"] = [skjul(t) for t in ud["poster"][k]["tekster"]]
    skjulte = {a["persona_key"] for a in aegtefaeller if aegtefaelle_skjult(a, udelukkede, praefiks)}
    for m, p in ud["personaer"].items():
        if m in skjulte or post(m, praefiks) in udelukkede:
            p.update(navn=NAVN, foedt=None, doed=None)
    return ud

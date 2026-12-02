"""Afgørelsespakke (trin 7b L0, spec §6.1b).

Gemmer menneskets og runnerens afgørelser med stabile nøgler, så en import kan
afspilles fra kopi til prod uden at afgørelserne træffes igen, og så forældede
afgørelser bliver til nye kort. Rent modul: kun stdlib, ingen database, ingen
model, ingen I/O.
"""
from __future__ import annotations

import hashlib
import json
import re
from dataclasses import dataclass

SCHEMA_VERSION = "creation-import-decision-package-v1"
ARTER = ("kort", "redaktoerkoe", "gennemsyn")
NOEGLE_FELTER = ("record_key", "persona_key", "praedikat", "indhold_sha256")

_UUID = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)
_HEX64 = re.compile(r"^[0-9a-fA-F]{64}$")
_HELTAL = re.compile(r"^[+-]?\d+$")


class PakkeFejl(Exception):
    """Fejl i en afgørelsespakke; koden står i `kode` og forrest i beskeden."""

    def __init__(self, kode: str, besked: str = ""):
        self.kode = kode
        super().__init__(f"{kode}: {besked}" if besked else kode)


@dataclass(frozen=True)
class Afspilning:
    gyldige: tuple
    forældede: tuple


def _kanonisk(obj) -> str:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def _sha(tekst: str) -> str:
    return hashlib.sha256(tekst.encode("utf-8")).hexdigest()


def noegle_tekst(noegle: dict) -> str:
    """Kanonisk tekst for et nøgleobjekt (nøglen i `aktuelle_input`)."""
    return _kanonisk(noegle)


def package_sha256(pkg: dict) -> str:
    return _sha(_kanonisk(pkg))


def input_sha256(art: str, grundlag: dict) -> str:
    """Input-sha for en afgørelse; pakken og kalderen bruger samme formel."""
    return _sha(_kanonisk({"art": art, "grundlag": grundlag}))


def _skema(betingelse: bool, besked: str) -> None:
    if not betingelse:
        raise PakkeFejl("PAKKE_SKEMA_UGYLDIG", besked)


def _tjek_noegle(noegle, hvor: str) -> None:
    _skema(isinstance(noegle, dict) and bool(noegle), f"{hvor}: noegle skal være et ikke-tomt objekt")
    for felt, vaerdi in noegle.items():
        if not isinstance(felt, str) or felt.endswith("_id"):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: nøglefeltet {felt!r} er et id-felt")
        _skema(felt in NOEGLE_FELTER, f"{hvor}: ukendt nøglefelt {felt!r}")
        if isinstance(vaerdi, bool) or not isinstance(vaerdi, (str, int)):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: {felt} har en ustabil værdi")
        if isinstance(vaerdi, int):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: {felt} er et heltal")
        _skema(vaerdi != "", f"{hvor}: {felt} er tom")
        if felt == "indhold_sha256" and _HEX64.match(vaerdi):
            continue  # indholdshash er stabilt, også hvis det kun består af cifre
        if _UUID.match(vaerdi):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: {felt} er en uuid")
        if _HELTAL.match(vaerdi.strip()):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: {felt} er et rent heltal")


def _felter(post, navne, hvor: str) -> None:
    _skema(isinstance(post, dict), f"{hvor}: skal være et objekt")
    for n in navne:
        _skema(n in post, f"{hvor}: mangler {n}")


def _tekst(post, navne, hvor: str) -> None:
    for n in navne:
        _skema(isinstance(post[n], str), f"{hvor}.{n}: skal være tekst")


def validate_package(pkg: dict) -> None:
    _skema(isinstance(pkg, dict), "pakken skal være et objekt")
    _skema(pkg.get("schema_version") == SCHEMA_VERSION, "forkert schema_version")
    _skema(isinstance(pkg.get("import_key"), str) and pkg["import_key"], "import_key mangler")
    for liste in ("profiles", "runner_output", "afgoerelser"):
        _skema(isinstance(pkg.get(liste), list), f"{liste} skal være en liste")

    profiler = set()
    for i, p in enumerate(pkg["profiles"]):
        _felter(p, ("profile_id", "profile_sha256"), f"profiles[{i}]")
        _tekst(p, ("profile_id", "profile_sha256"), f"profiles[{i}]")
        profiler.add(p["profile_id"])

    for i, r in enumerate(pkg["runner_output"]):
        hvor = f"runner_output[{i}]"
        _felter(r, ("noegle", "model", "forslag", "input_sha256"), hvor)
        _tekst(r, ("model", "input_sha256"), hvor)
        _tjek_noegle(r["noegle"], hvor)

    set_ = set()
    for i, a in enumerate(pkg["afgoerelser"]):
        hvor = f"afgoerelser[{i}]"
        _felter(a, ("noegle", "art", "valg", "input_sha256", "profile_id", "begrundelse"), hvor)
        _tekst(a, ("art", "input_sha256", "profile_id", "begrundelse"), hvor)
        _skema(a["art"] in ARTER, f"{hvor}: ukendt art {a['art']!r}")
        _skema(a["profile_id"] in profiler, f"{hvor}: profile_id findes ikke i profiles")
        _tjek_noegle(a["noegle"], hvor)
        nøgle = (a["art"], noegle_tekst(a["noegle"]))
        if nøgle in set_:
            raise PakkeFejl("PAKKE_DUBLET", f"{hvor}: nøglen findes allerede i arten {a['art']}")
        set_.add(nøgle)


def replay(pkg: dict, aktuelle_input: dict, aktuelle_profiler: dict) -> Afspilning:
    """Del afgørelserne i gyldige og forældede. Ingen I/O, ingen tilfældighed."""
    validate_package(pkg)
    profil_sha = {p["profile_id"]: p["profile_sha256"] for p in pkg["profiles"]}
    gyldige, forældede = [], []
    for a in pkg["afgoerelser"]:
        nt = noegle_tekst(a["noegle"])
        ny_input = aktuelle_input.get(nt)
        ny_profil = aktuelle_profiler.get(a["profile_id"])
        input_ok = ny_input is not None and ny_input == a["input_sha256"]
        profil_ok = ny_profil is not None and ny_profil == profil_sha[a["profile_id"]]
        if input_ok and profil_ok:
            gyldige.append(dict(a))
        else:
            forældede.append({
                "noegle": a["noegle"],
                "art": a["art"],
                "profile_id": a["profile_id"],
                "gammel_input_sha256": a["input_sha256"],
                "ny_input_sha256": ny_input,
                "gammel_profile_sha256": profil_sha[a["profile_id"]],
                "ny_profile_sha256": ny_profil,
            })

    def sorteringsnoegle(d):
        return (d["art"], noegle_tekst(d["noegle"]))

    return Afspilning(
        gyldige=tuple(sorted(gyldige, key=sorteringsnoegle)),
        forældede=tuple(sorted(forældede, key=sorteringsnoegle)),
    )

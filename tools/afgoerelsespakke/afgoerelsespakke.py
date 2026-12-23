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
#: `klasse` (7b L1a, designvalg 12) adskiller to afgørelsesklasser på samme post (fx clause_evidence og record_placement);
#: L0's klasser bruger det ikke. Det identificerer ikke noget alene (IDENTIFICERENDE_FELTER).
NOEGLE_FELTER = ("record_key", "persona_key", "praedikat", "indhold_sha256", "klasse")

IDENTIFICERENDE_FELTER = ("record_key", "persona_key", "indhold_sha256")
#: Værdierne `klasse` kan have (rettelsesrunde 1, fund 6): de nye afgørelsesklasser. Klasserne uden afgørelse
#: (designvalg 12) må aldrig stå i en afgørelse eller et runner-output; alt andet er ukendt. Samme to mængder som
#: build_import_manifest.NOEGLEKONTRAKT (test_noeglekontrakten_og_pakkens_klasser_er_ens).
#: 7b L1b (Task 20b) føjer fire kortklasser til: de bærer kortets afgørelse (identitet, dødsgrundlag, køn, disposition
#: inkl. slægtsvalget), men har ingen egen JSON-nøgle i manifestet; deres elementer har den deterministiske nøgleform.
KLASSER_MED_AFGOERELSE = ("clause_evidence", "record_persona_create", "record_placement",
                          "identity_rule", "person_from_persona", "koen_rule", "disposition")
KLASSER_UDEN_AFGOERELSE = ("structure_create", "header_evidence")
#: Krydstjekkets to valg på en record_placement (7b L1b): en post, der fejler krydstjekket, placeres ikke
#: (`hold_tilbage`: elementet udelades fra S4-manifestet), eller parret afvises (`par_forkert`: placeringen skrives,
#: men er utestet). De gælder kun klassen record_placement; de øvrige valg (`ja`, `ok`, `nej`) styrer manifestbyggeren.
PLACERING_HOLD_TILBAGE = "hold_tilbage"
PLACERING_PAR_FORKERT = "par_forkert"
KRYDSTJEK_VALG = (PLACERING_HOLD_TILBAGE, PLACERING_PAR_FORKERT)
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


def afgoerelse_noegle_tekst(art: str, noegle: dict) -> str:
    """Kanonisk tekst for (art, nøgle): nøglen i `aktuelle_input` og sorteringsnøglen."""
    return _kanonisk({"art": art, "noegle": noegle})


#: Den deterministiske nøgleform (7b L1a, designvalg 12): `<klasse>:` + sha256 af de navnefrie nøglefelter. Den hører til
#: klasser uden afgørelse (fx en strukturs slug og en overskrifts regelversion og tegnposition); en afgørelse kan aldrig
#: pege på den.
DETERMINISTISK_NOEGLE_RE = re.compile(r"^[a-z]+(?:_[a-z]+)*:[0-9a-f]{64}$")


def deterministisk_noegle_tekst(klasse: str, noegle: dict) -> str:
    """`<klasse>:` + sha256 af den kanoniske JSON af de navnefrie nøglefelter (samme kanonisering som pakken)."""
    return f"{klasse}:{_sha(_kanonisk(noegle))}"


def er_deterministisk_noegle(tekst) -> bool:
    return isinstance(tekst, str) and DETERMINISTISK_NOEGLE_RE.fullmatch(tekst) is not None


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
    if not any(f in noegle for f in IDENTIFICERENDE_FELTER):
        # Tjekkes efter de enkelte felter, så _id-felter melder USTABIL først.
        for felt in noegle:
            if isinstance(felt, str) and felt.endswith("_id"):
                raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: nøglefeltet {felt!r} er et id-felt")
        raise PakkeFejl(
            "PAKKE_SKEMA_UGYLDIG",
            f"{hvor}: nøglen skal indeholde mindst ét af {', '.join(IDENTIFICERENDE_FELTER)}",
        )
    for felt, vaerdi in noegle.items():
        if not isinstance(felt, str) or felt.endswith("_id"):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: nøglefeltet {felt!r} er et id-felt")
        _skema(felt in NOEGLE_FELTER, f"{hvor}: ukendt nøglefelt (gyldige: {', '.join(sorted(NOEGLE_FELTER))})")
        if isinstance(vaerdi, bool) or not isinstance(vaerdi, (str, int)):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: {felt} har en ustabil værdi")
        if isinstance(vaerdi, int):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: {felt} er et heltal")
        _skema(vaerdi != "", f"{hvor}: {felt} er tom")
        if felt == "klasse":
            if vaerdi in KLASSER_UDEN_AFGOERELSE:
                raise PakkeFejl("PAKKE_AFGOERELSE_FOR_DETERMINISTISK",
                                f"{hvor}: klassen {vaerdi} har ingen afgørelse (deterministisk nøgle)")
            if vaerdi not in KLASSER_MED_AFGOERELSE:
                raise PakkeFejl("PAKKE_KLASSE_UKENDT", f"{hvor}: ukendt klasse")
            continue
        if er_deterministisk_noegle(vaerdi):
            # En klasse med deterministisk nøgle har ingen afgørelse (designvalg 12); pakken må ikke pege på den.
            raise PakkeFejl("PAKKE_AFGOERELSE_FOR_DETERMINISTISK",
                            f"{hvor}: {felt} har den deterministiske nøgleform (klasse uden afgørelse)")
        if felt == "indhold_sha256" and _HEX64.fullmatch(vaerdi):
            continue  # indholdshash er stabilt, også hvis det kun består af cifre
        if _UUID.fullmatch(vaerdi.strip()):
            raise PakkeFejl("PAKKE_NOEGLE_USTABIL", f"{hvor}: {felt} er en uuid")
        if _HELTAL.fullmatch(vaerdi.strip()):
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
        if p["profile_id"] in profiler:
            raise PakkeFejl("PAKKE_DUBLET", f"profiles[{i}]: profile_id {p['profile_id']!r} findes allerede")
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
        _skema(a["art"] in ARTER, f"{hvor}: ukendt art (gyldige: {', '.join(sorted(ARTER))})")
        _skema(a["profile_id"] in profiler, f"{hvor}: profile_id findes ikke i profiles")
        _tjek_noegle(a["noegle"], hvor)
        _skema(a["valg"] not in KRYDSTJEK_VALG or a["noegle"].get("klasse") == "record_placement",
               f"{hvor}: valget {a['valg']!r} gælder kun record_placement")
        nøgle = afgoerelse_noegle_tekst(a["art"], a["noegle"])
        if nøgle in set_:
            raise PakkeFejl("PAKKE_DUBLET", f"{hvor}: nøglen findes allerede i arten {a['art']}")
        set_.add(nøgle)


def replay(pkg: dict, aktuelle_input: dict, aktuelle_profiler: dict) -> Afspilning:
    """Del afgørelserne i gyldige og forældede. Ingen I/O, ingen tilfældighed."""
    validate_package(pkg)
    profil_sha = {p["profile_id"]: p["profile_sha256"] for p in pkg["profiles"]}
    gyldige, forældede = [], []
    for a in pkg["afgoerelser"]:
        nt = afgoerelse_noegle_tekst(a["art"], a["noegle"])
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
        return afgoerelse_noegle_tekst(d["art"], d["noegle"])

    return Afspilning(
        gyldige=tuple(sorted(gyldige, key=sorteringsnoegle)),
        forældede=tuple(sorted(forældede, key=sorteringsnoegle)),
    )

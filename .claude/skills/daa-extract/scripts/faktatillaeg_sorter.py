"""Sortering af bogens forslag til tillægget (7b L2 og L3): `sorter(forslag)`.

Ren funktion, ingen database, ingen modelkald. Hvert forslag i `daa-faktatillaeg-udtraek/1` bliver enten en række
(`{slags, leverance, kode}`) eller talt under `uden_for_planen`. `kode` er sat, når afgørelsen er truffet her (udfaldet er
så `grund`); ellers er den `None`, og sammenligningen med databasen afgør den. `slags` og `leverance` er altid tabellens.
Teksten læses ikke. En status uden for databasens liste og en nøgle, der går igen, stopper; fejlteksten er kun koden.
"""
from __future__ import annotations

from collections import Counter

# Grundene, sorteringen selv giver (fra planens lukkede liste). Navnene står kun her.
FINDES_I_FORVEJEN = "findes_i_forvejen"
AFVIST = "afvist"
PERSON_UKENDT = "person_ukendt"
PERSON_FINDES_I_FORVEJEN = "person_findes_i_forvejen"
BLIVER_I_BIOGRAFIEN = "bliver_i_biografien"
INDTASTET_I_REDAKTIONEN = "indtastet_i_redaktionen"
IKKE_BYGGET = "ikke_bygget"

#: CHECK på private.interpretation.status.
STATUSSER = ("proposed", "accepted", "rejected", "unresolved", "superseded")

# Behandlinger, der ikke selv er en grund.
SKRIVES = "skrives"
KUN_UDEN_BINDING = "kun_uden_binding"
UDEN_FOR_PLANEN = "uden_for_planen"

_DATO_STED = ("dato", "sted")
_GODS = ("navn", "sted", "periode")
_HVERV = ("rolle", "navn", "periode")

#: Planens tabel: (prædikater, slags, leverance, delnavne i udsnittet, behandling).
TABEL = (
    (("person.title",), "titel", "L2", (), SKRIVES),
    (("person.byname",), "tilnavn", "L2", (), SKRIVES),
    (("person.floruit",), "floruit", "L2", (), SKRIVES),
    (("person.decoration",), "dekoration", "L2", (), SKRIVES),
    (("person.burial",), "begravelse", "L2", _DATO_STED, SKRIVES),
    (("person.baptism",), "dåb", "L2", _DATO_STED, SKRIVES),
    (("person.birth",), "fødsel", "L2", _DATO_STED, KUN_UDEN_BINDING),
    (("person.death",), "død", "L2", _DATO_STED, KUN_UDEN_BINDING),
    (("event.marriage",), "vielse", "L2", ("dato", "sted", "aegtefaelle"), SKRIVES),
    (("person.estate",), "ejerskab", "L3", _GODS, SKRIVES),
    (("event.acquisition",), "erhvervelse", "L3", (*_GODS, "maade"), SKRIVES),
    (("person.office",), "embede", "L3", _HVERV, SKRIVES),
    (("person.court_office",), "hofembede", "L3", _HVERV, SKRIVES),
    (("person.rank",), "grad", "L3", _HVERV, SKRIVES),
    (("person.military_service",), "tjeneste", "L3", _HVERV, SKRIVES),
    (("event.appointment",), "udnaevnelse", "L3", _HVERV, SKRIVES),
    (("event.dismissal",), "afsked", "L3", _HVERV, SKRIVES),
    (("person.education", "person.residence", "person.occupation", "event.travel", "person.name_variant"),
     "andet", None, (), BLIVER_I_BIOGRAFIEN),
    (("person.ennoblement", "lineage.adelsnavn"), "andet", None, (), INDTASTET_I_REDAKTIONEN),
    (("person.cause_of_death", "person.convent_entry", "event.divorce", "person.birth_name", "person.form_of_address",
      "person.identity", "person.name_part", "person.negation", "person.uncertainty", "person.unknown",
      "person.publication"), "andet", None, (), IKKE_BYGGET),
    (("person.name", "relation.child", "relation.parent", "relation.marriage", "mention.place", "mention.person",
      "mention.estate", "mention.organisation", "reference.cross_reference", "lineage.introduction",
      "genealogy.generation_header", "heraldry.blazon", "heraldry.description", "image.caption"),
     "andet", None, (), UDEN_FOR_PLANEN),
)

PRAEDIKATER = {
    praedikat: {"slags": slags, "leverance": leverance, "dele": dele, "behandling": behandling}
    for praedikater, slags, leverance, dele, behandling in TABEL
    for praedikat in praedikater
}


def sorter(forslag: list[dict]) -> dict:
    """Sortér forslagene; den første regel, der passer, vinder. Ukendt prædikat, ukendt status og dublet-nøgle stopper."""
    raekker: dict[str, dict] = {}
    uden_for: Counter[str] = Counter()
    navne_uden_binding = 0
    set_foer: set[str] = set()
    for f in forslag:
        praedikat = f["praedikat"]
        post = PRAEDIKATER.get(praedikat)
        if post is None:
            raise ValueError("FAKTATILLAEG_PRAEDIKAT_UKENDT")
        if f["status"] not in STATUSSER:
            raise ValueError("FAKTATILLAEG_STATUS_UKENDT")
        if f["noegle"] in set_foer:
            raise ValueError("FAKTATILLAEG_NOEGLE_DUBLET")
        set_foer.add(f["noegle"])
        behandling = post["behandling"]
        bundet = f["har_binding"]

        if behandling == UDEN_FOR_PLANEN or (bundet and behandling == KUN_UDEN_BINDING):
            uden_for[praedikat] += 1
            if praedikat == "person.name" and not bundet and f["status"] in ("proposed", "accepted"):
                navne_uden_binding += 1
            continue

        if bundet:
            kode = FINDES_I_FORVEJEN
        elif f["status"] == "superseded":
            uden_for[praedikat] += 1
            continue
        elif f["status"] == "rejected":
            kode = AFVIST
        elif behandling == INDTASTET_I_REDAKTIONEN:
            kode = INDTASTET_I_REDAKTIONEN
        elif f["person_id"] is None:
            kode = PERSON_UKENDT
        elif not f["fra_importen"]:
            kode = PERSON_FINDES_I_FORVEJEN
        elif behandling in (BLIVER_I_BIOGRAFIEN, IKKE_BYGGET):
            kode = behandling
        else:
            kode = None
        raekker[f["noegle"]] = {"slags": post["slags"], "leverance": post["leverance"], "kode": kode}
    return {"raekker": raekker, "uden_for_planen": dict(uden_for), "navne_uden_binding": navne_uden_binding}

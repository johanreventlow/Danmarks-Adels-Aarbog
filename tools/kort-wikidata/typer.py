"""Lukket typetabel: Wikidata-P31 (engelske typenavne) → `place.type` (kort spor 2, spec D.5).

Tabellen er *eksakt* på typenavnet (små bogstaver), ikke delstrenge: »district« må ikke ramme »electoral district«
(Kiel-fejlen), og »estate« må ikke ramme »housing estate«. Et typenavn, der ikke står her, giver `None`; en
kandidat uden kendt type er »svag« og kan aldrig alene give niveau 1 (matcheren sender rækken til niveau 3).
`match.py` skriver en optælling af ukendte typenavne, så tabellen kan udvides efter første rigtige kørsel.

Typenavnene er skrevet efter hukommelsen (ingen netværk under byggeriet) og er ikke målt mod den rigtige
typenavnliste. Rettes de, skal testene i test_match.py følge med.
"""
from __future__ import annotations

# Rækkefølgen er prioriteten, når et emne har flere P31: det mest stedfaste vinder (en herregård, der også er
# »castle«, er `gods`; en by, der også er »municipality«, er `by`; en kirke med kirkegård er `kirke`).
PRIORITET = ("kirke", "gods", "bygning", "gade", "by", "bydel", "sogn", "herred", "amt", "region", "land")

TABEL: dict[str, tuple[str, ...]] = {
    "kirke": (
        "church", "church building", "cathedral", "chapel", "cemetery", "parish church", "lutheran church",
        "church ruin", "graveyard", "churchyard", "basilica", "collegiate church", "abbey church",
        "monastery church", "village church", "castle chapel", "burial chapel", "palace chapel",
        "lutheran church building", "evangelical church building", "hospital church", "lutheran cathedral",
        "garrison church",  # Q1494386 (#659: Garnisons Kirke kunne ikke vælges i arket efter kørslen 4/12)
    ),
    "gods": (
        "manor house", "manor", "estate", "landed estate", "château", "chateau", "country house",
        "stately home", "manor estate", "rittergut", "herregård", "gutshaus", "manor farm", "hovedgård",
    ),
    "bygning": (
        "palace", "castle", "building", "house", "mansion", "villa", "fortress", "fort", "royal residence",
        "official residence", "residential building", "building complex", "townhouse", "city palace",
        "hunting lodge", "summer residence", "castle ruin", "monastery", "abbey", "convent", "nunnery",
    ),
    "gade": (
        "street", "square", "road", "town square", "avenue", "pedestrian street", "pedestrian zone",
    ),
    "by": (
        "town", "city", "village", "municipality", "big city", "capital", "capital city", "human settlement",
        "hamlet", "market town", "port city", "large town", "small town", "locality", "settlement",
        "urban area", "urban area in denmark", "urban area in sweden", "minor locality in sweden",
        "municipality of denmark", "municipality of germany", "municipality of sweden",
        "urban district of germany", "city of germany", "town in germany", "town in denmark",
        "village in denmark", "village in germany", "rural settlement", "former municipality",
        "former municipality of germany", "university town", "garrison town", "hanseatic city",
        # Efter første rigtige kørsel 4/12 (ukendte-typer.json):
        "municipality without town privileges in germany", "urban municipality in germany", "municipality seat",
        "district capital", "largest city", "major regional center", "medium regional center", "national capital",
        "state capital in germany", "college town", "metropolis", "global city", "city-state", "city or town",
        "village of poland", "comune of italy", "seaside resort", "ortslage", "einheitsgemeinde of lower saxony",
        "unitary municipality in germany", "mitgliedsgemeinde", "urban district of bavaria",
        "urban district in schleswig-holstein", "large independent city of lower saxony", "lutherstadt",
        "former municipality of denmark",
    ),
    "bydel": (
        "district", "quarter", "neighbourhood", "neighborhood", "ortsteil", "stadtteil", "city district",
        "suburb", "district of copenhagen", "district of berlin", "district of hamburg",
        "borough of berlin", "borough of hamburg", "quarter of hamburg", "locality of berlin", "district of kiel",
    ),
    "sogn": (
        "parish", "parish of the church of denmark", "parish of denmark", "ecclesiastical parish",
        "civil parish", "parish of the church of sweden", "kirchspiel", "former parish in denmark",
    ),
    "herred": ("hundred", "hundred of denmark", "herred", "hundred of sweden"),
    "amt": (
        "county of denmark", "amt", "district of germany", "rural district of germany",
        "district of schleswig-holstein", "district of mecklenburg-vorpommern", "county of sweden",
        "county of norway", "district of bavaria", "district of prussia",
    ),
    "region": (
        "region", "historical region", "province", "duchy", "historical province", "geographic region",
        "region of denmark", "state of germany", "countship", "barony", "fief", "fiefdom", "county",
        "lordship", "province of sweden", "historical province of sweden", "province of prussia",
    ),
    "land": (
        "country", "sovereign state", "historical country", "former country", "constituent country", "realm",
    ),
}

# Bygninger af herregårdsart: kun de giver et gods et sikkert match (målingens 20/20 var herregård/slot/palæ). En
# generisk bygning (house, building, villa, townhouse, fort …) med et godsnavn sendes til niveau 3.
HERREGAARDSAGTIG: frozenset[str] = frozenset({"castle", "palace", "mansion", "castle ruin", "city palace",
                                              "royal residence"})

# Administrative konstruktioner uden fysisk sted (spec D.5): foretrækkes aldrig frem for et by-emne med samme navn
# inden for få km (Kiel-valgkredsen). De har ingen type (`None`).
ADMINISTRATIV: frozenset[str] = frozenset({
    "electoral district", "constituency", "bundestag constituency", "landtag constituency",
    "electoral constituency", "voting district", "electoral unit", "statistical territorial entity",
    "administrative territorial entity", "postal code area", "census area",
})

# Emner, der aldrig er et sted for os, selv om de har koordinat (skibsvrag o.l.). De fjernes som kandidater.
IKKE_STED: frozenset[str] = frozenset({
    "ship", "shipwreck", "wreck", "steamship", "sailing ship", "frigate", "ship of the line", "ship type",
    "locomotive", "aircraft", "train", "family name", "surname", "given name",
})

_OPSLAG: dict[str, str] = {}
for _type, _navne in TABEL.items():
    for _n in _navne:
        assert _n not in _OPSLAG, f"typenavn står to gange: {_n}"
        assert _n not in ADMINISTRATIV and _n not in IKKE_STED, _n
        _OPSLAG[_n] = _type
assert set(TABEL) == set(PRIORITET)


def _norm(label: str) -> str:
    return " ".join((label or "").lower().split())


def label_type(label: str) -> str | None:
    """Ét typenavns type, eller None (ukendt, administrativ eller ikke-sted)."""
    return _OPSLAG.get(_norm(label))


def p31_til_type(p31_labels: list[str]) -> str | None:
    """Emnets type ud fra alle dets P31-typenavne; den højst prioriterede vinder. Ukendt → None."""
    fundne = {t for t in (label_type(l) for l in p31_labels) if t}
    for t in PRIORITET:
        if t in fundne:
            return t
    return None


def er_administrativ(p31_labels: list[str]) -> bool:
    """Sand, hvis emnet er en administrativ konstruktion uden fysisk sted (og ikke selv har en stedtype)."""
    return p31_til_type(p31_labels) is None and any(_norm(l) in ADMINISTRATIV for l in p31_labels)


def er_ikke_sted(p31_labels: list[str]) -> bool:
    """Sand, hvis emnet er et skib, et navn o.l. (og ikke samtidig har en stedtype)."""
    return p31_til_type(p31_labels) is None and any(_norm(l) in IKKE_STED for l in p31_labels)


def ukendte(p31_labels: list[str]) -> list[str]:
    """Typenavne, tabellen ikke kender (til optællingen efter en kørsel)."""
    return [_norm(l) for l in p31_labels
            if l and _norm(l) not in _OPSLAG and _norm(l) not in ADMINISTRATIV and _norm(l) not in IKKE_STED]

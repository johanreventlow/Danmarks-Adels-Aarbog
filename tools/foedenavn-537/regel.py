"""Regel for udskillelse af en ingifts fødenavn af bogens navn (#537, projektejerens valg 2/12).

Ren funktion uden database og uden I/O. Grupperne følger målingen i issue #537 (kommentar 2/12):

* ``partikel``        partikel inde i navnet → fødenavn = fra første partikel og frem (»Anna von Hesse«).
* ``to_ord``          to ord, sidste ord bruges aldrig som fornavn → fødenavn = sidste ord (»Anna Hansen«).
* ``to_ord_fornavn``  to ord, sidste ord bruges også som fornavn → klik-arket.
* ``flere_ord``       tre ord eller flere uden partikel → klik-arket.
* ``til_gods``        »til <gods>« i navnet → klik-arket (godset er aldrig en del af navnet, decisions 2026-10-03).
* ``komma`` · ``titelord`` · ``tegn`` (andet end bogstaver, bindestreg og apostrof; »NN«; usædvanligt mellemrum) ·
  ``mellemord`` (»født«, »gift«, »kaldet« …) · ``partikel_foerst`` → klik-arket.
* ``et_ord``          kun ét ord → intet at udskille.

Kun ``partikel`` og ``to_ord`` giver et fødenavn; resten afgøres af projektejeren i klik-arket.
Reglens fødenavn er altid en hale af navnet (hele ord), så personsidens deling (#539) kan vise det. Et svar fra
klik-arket kan være afskåret før »til« eller efter et komma (``slut_for``); så er det ingen hale, og personsiden viser
»Navn: <hele navnet>« og fødenavnet i sin egen række.
"""
from __future__ import annotations

import re
from dataclasses import dataclass

REGEL_GRUPPER = ("partikel", "to_ord")
KLIK_GRUPPER = ("komma", "titelord", "tegn", "mellemord", "til_gods", "partikel_foerst", "to_ord_fornavn", "flere_ord")

# Som PARTIKLER i packages/core/src/slaegtsnavn.ts, men uden »til«, der har sin egen gruppe.
PARTIKLER = frozenset({"von", "van", "de", "du", "da", "di", "af", "zu", "zum", "vom", "der", "la", "le"})
# Titelordene fra runbooken docs/runbooks/2026-11-28-titel-ud-af-navn.sql.
TITELORD = frozenset({
    "greve", "grevinde", "komtesse", "comtesse", "lensgreve", "lensgrevinde", "baron", "baronesse", "friherre",
    "friherreinde", "rigsgreve", "rigsgrevinde", "rigsfriherre", "fürst", "fürstin", "hertug", "hertuginde", "prins",
    "prinsesse",
})

# Ord, der fortæller noget om navnet i stedet for at være en del af det (»Anna von Hesse født Berg«).
MELLEMORD = frozenset({"født", "gift", "kaldet", "f", "g", "ugift", "enke", "egl", "eller"})
# Et ord af bogstaver, evt. med bindestreg eller apostrof inde i (»Hansen-Berg«, »O'Neill«).
_ORD = re.compile(r"[^\W\d_]+(?:[-'’][^\W\d_]+)*")


@dataclass(frozen=True)
class Udfald:
    gruppe: str
    ord: tuple[str, ...]          # navnets ord, som klik-arket viser dem
    foedenavn: str | None = None  # kun for REGEL_GRUPPER
    start: int | None = None      # indeks i `ord`, hvor fødenavnet begynder (forvalg i klik-arket)


def ord_i(navn: str) -> tuple[str, ...]:
    return tuple(navn.split())


def slut_for(ord_: tuple[str, ...]) -> int:
    """Hvor et fødenavn valgt i klik-arket slutter (eksklusivt): før »til« (godset er aldrig en del af navnet) og
    efter første ord med komma (»Hansen, Anna«); ellers navnets slutning."""
    for i, w in enumerate(ord_):
        if w.lower() == "til":
            return i
        if w.endswith(","):
            return i + 1
    return len(ord_)


def fornavne_af(navne: list[str]) -> frozenset[str]:
    """Ordene (små bogstaver) i navne, der er rene fornavne (født i slægten)."""
    return frozenset(w.lower() for n in navne for w in ord_i(n))


def fornavne_foran(navn: str) -> frozenset[str]:
    """Ordene foran efternavnet i en kandidats navn: alle før første partikel, ellers alle før sidste ord."""
    smaa = [w.lower() for w in ord_i(navn)]
    i = next((j for j, w in enumerate(smaa) if w in PARTIKLER), max(len(smaa) - 1, 1))
    return frozenset(smaa[:i])


def klassificer(navn: str, fornavne: frozenset[str]) -> Udfald:
    """Gruppe og evt. fødenavn for ét navn. `fornavne`: ord, der bruges som fornavn i basen (små bogstaver)."""
    ord_ = ord_i(navn)
    smaa = [w.lower() for w in ord_]
    if len(ord_) <= 1:
        return Udfald("et_ord", ord_)
    if navn.strip() != " ".join(ord_):  # hårdt eller dobbelt mellemrum: visningens deling (endsWith) ville ikke ramme
        return Udfald("tegn", ord_)
    if "," in navn:
        return Udfald("komma", ord_)
    if any(w.strip(".()[]") in TITELORD for w in smaa):
        return Udfald("titelord", ord_)
    if any(not _ORD.fullmatch(w) or w == "NN" for w in ord_):
        return Udfald("tegn", ord_)
    if any(w in MELLEMORD for w in smaa):
        return Udfald("mellemord", ord_)
    if "til" in smaa:
        return Udfald("til_gods", ord_)
    if smaa[0] in PARTIKLER:
        return Udfald("partikel_foerst", ord_)
    i = next((j for j, w in enumerate(smaa) if w in PARTIKLER), None)
    if i is not None:
        if i == len(ord_) - 1:  # »Anna von«: intet efternavn efter partiklen
            return Udfald("flere_ord", ord_)
        return Udfald("partikel", ord_, " ".join(ord_[i:]), i)
    if len(ord_) == 2:
        if smaa[1] in fornavne:
            return Udfald("to_ord_fornavn", ord_, start=1)
        return Udfald("to_ord", ord_, ord_[1], 1)
    return Udfald("flere_ord", ord_)

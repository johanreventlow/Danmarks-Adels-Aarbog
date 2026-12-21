"""Kønsregel for importens personer (7b L1b Task 10, B12, B35): `koen(kilder)`.

Ren funktion, ingen database, ingen modelkald. Hver kilde er `{art, noegle, vaerdi}`:
  art      boerneklausul | titelord | modpart
  noegle   kildens stabile nøgle (for titelord fortolkningens `interpretation_key`; B23: ingen lokale id'er)
  vaerdi   ordet, kønnet udledes af (titelord: en `person.title`-værdi; boerneklausul: datter/søn; modpart: personens EGET
           rolleord i en vielse, aldrig modpartens afledte køn, B12)
Resultatet er `{koen, kilder: [{art, noegle}]}` (kilderne sorteret og uden dubletter, uden bogtekst) eller `{kort: grund}` med
grund `ingen_kilde` | `uenig` | `ukendt_art` | `ugyldig_kilde`. Uenighed og manglende belæg giver aldrig et gæt (kort).

Titelordene er en LUKKET liste og skal matche hele værdien (»baron« er ikke en del af »baronesse«). Foldningen er kun ASCII A-Z
samt Æ/Ø/Å til små bogstaver og trimning af mellemrum (U+0020), så Python og serverens `private.koen_titelord` giver samme svar
uafhængigt af locale. Listerne deles med SQL-gruppen koen via tests/sql/import-kontrol/koen-ord.json (paritetstest).
"""
from __future__ import annotations

from typing import Any

#: Lukket titelordsliste (B12/Task 10-briefen): ord -> køn. Gengives tegn for tegn i serverens private.koen_titelord.
TITELORD_KOEN_GRUPPER = {
    "kvinde": ("komtesse", "baronesse", "frøken", "fru", "enke"),
    "mand": ("greve", "baron", "ridder", "væbner"),
}
#: En børneklausul (»Datter«, »N døtre«, »Søn«, »N sønner«), som private.relation_child_ref's køn.
BOERNEKLAUSUL_GRUPPER = {"kvinde": ("datter", "døtre"), "mand": ("søn", "sønner")}
#: Personens eget rolleord i en vielse (»hustru«, »enke«; »ægtemand«, »enkemand«).
MODPART_GRUPPER = {"kvinde": ("hustru", "enke"), "mand": ("ægtemand", "enkemand")}

ARTER = ("boerneklausul", "titelord", "modpart")

_ORD = {
    "titelord": {o: k for k, ord_ in TITELORD_KOEN_GRUPPER.items() for o in ord_},
    "boerneklausul": {o: k for k, ord_ in BOERNEKLAUSUL_GRUPPER.items() for o in ord_},
    "modpart": {o: k for k, ord_ in MODPART_GRUPPER.items() for o in ord_},
}
_FOLD = {**{ord(c): c.lower() for c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ"}, ord("Æ"): "æ", ord("Ø"): "ø", ord("Å"): "å"}


def _fold(tekst: str) -> str:
    return tekst.strip(" ").translate(_FOLD)


def titelord_koen(tekst: Any) -> str | None:
    """Køn af en `person.title`-værdi, når hele værdien er ét ord på den lukkede liste, ellers None."""
    if not isinstance(tekst, str):
        return None
    return _ORD["titelord"].get(_fold(tekst))


def _kilde_koen(art: str, vaerdi: str) -> str | None:
    return _ORD[art].get(_fold(vaerdi))


def koen(kilder: Any) -> dict:
    """Køn af en liste kilder, eller `{kort: grund}`. Se modulets docstring."""
    if not isinstance(kilder, (list, tuple)):
        return {"kort": "ugyldig_kilde"}
    signaler: dict[tuple[str, str], str] = {}
    for k in kilder:
        if not isinstance(k, dict) or not isinstance(k.get("art"), str) or not isinstance(k.get("noegle"), str) \
                or k["noegle"].strip() == "" or not isinstance(k.get("vaerdi"), str):
            return {"kort": "ugyldig_kilde"}
        if k["art"] not in ARTER:
            return {"kort": "ukendt_art"}
        kn = _kilde_koen(k["art"], k["vaerdi"])
        if kn is not None:  # et ord uden for den lukkede liste er intet signal (fail-closed)
            signaler[(k["art"], k["noegle"])] = kn
    if not signaler:
        return {"kort": "ingen_kilde"}
    if len(set(signaler.values())) != 1:
        return {"kort": "uenig"}
    return {"koen": next(iter(signaler.values())),
            "kilder": [{"art": a, "noegle": n} for a, n in sorted(signaler)]}

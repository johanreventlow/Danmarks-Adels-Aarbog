"""Krydstjek af modellens døds- og fødselsoplysninger mod opdelingens egen læsning af posten.

Den fejl, der betyder mest, er en ægtefælles dødsår sat på hovedpersonen: så bliver en levende vist som død.  Opdelingen
(`segment_flok.livsstatus`) læser kun teksten før vielsen og er lavet uden model.  Er de to uenige, skal oplysningen skrives
som uafklaret og afgøres af et menneske.  Det samme gælder et dødskors, der står alene ved en sen fødsel: det kan være en andens, og så
ville begge læse den samme fejl.
"""
from __future__ import annotations

import re

from vielser_klassisk import hovedpersonens_aar

_AAR = re.compile(r"(?<!\d)([12]\d{3})(?!\d)")
_DOED = frozenset({"person.death", "person.burial"})


def _hovedpersonens(claims: list[dict]) -> list[tuple[int, dict]]:
    return [(i, c) for i, c in enumerate(claims) if c.get("source_persona_id")]


def uafklarede(claims: list[dict], post: dict) -> set[int]:
    """Indeks på de oplysninger, opdelingen ikke bekræfter.  `post` er `segment_flok`s post med `liv`."""
    liv, ud = post["liv"], set()
    for i, c in _hovedpersonens(claims):
        aar = {int(a) for a in _AAR.findall(str(c["value"]))}
        if c["predicate"] in _DOED and (liv["status"] != "doed_i_bogen" or liv["kun_doedskors"]):
            ud.add(i)
        elif c["predicate"] == "person.death" and aar and aar != {hovedpersonens_aar(post["tekst"])[1]}:
            ud.add(i)                                    # en begravelse kan falde i året efter
        elif c["predicate"] == "person.birth" and aar and aar != {liv["foedt"]}:
            ud.add(i)
    return ud


def mangler(claims: list[dict], post: dict) -> list[str]:
    """Hvad opdelingen har læst, og udtrækket ikke har med."""
    har = {c["predicate"] for _, c in _hovedpersonens(claims)}
    ud = []
    if post["liv"]["status"] == "doed_i_bogen" and not har & _DOED:
        ud.append("MANGLER_DOED")
    if post["liv"]["foedt"] is not None and "person.birth" not in har:
        ud.append("MANGLER_FOEDSEL")
    return ud

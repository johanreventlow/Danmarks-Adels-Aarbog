"""Krydstjek af modellens døds- og fødselsoplysninger mod opdelingens egen læsning af posten.

Den fejl, der betyder mest, er en ægtefælles dødsår sat på hovedpersonen: så bliver en levende vist som død.  Opdelingen
(`segment_flok.livsstatus`) læser kun teksten før vielsen og er lavet uden model.  Er de to uenige, skal oplysningen skrives
som uafklaret og afgøres af et menneske.  Det samme gælder et dødskors, der står alene ved en sen fødsel: det kan være en andens, og så
ville begge læse den samme fejl.
"""
from __future__ import annotations

import re

from segment_flok import TVIVL_ORD, _anden_foer, uden_parenteser
from vielser_klassisk import _VIELSE, hovedpersonens_aar

_AAR = re.compile(r"(?<!\d)([12]\d{3})(?!\d)")
_DOED = frozenset({"person.death", "person.burial"})
#: Er alle årstal i posten højst dette, kan ingen i den leve i dag.
GAMMEL_GRAENSE = 1850
_MAERKER = {
    "person.birth": re.compile(r"(?<!\w)(?:f\.|[Ff]ødt(?!\w))"),
    "person.death": re.compile(r"†|(?<!\w)(?:[Dd]øde?|[Ff]alden|[Ff]aldt|[Dd]ræbt|[Dd]ruknede?|[Dd]ruknet|[Ss]kudt|[Ii]hjel\w*|[Mm]yrdet|[Hh]enrettet)(?!\w)"),
}


def _gammel_post_aar(praedikat: str, tekst: str) -> int | None:
    """Fødsels- eller dødsåret i en post, hvor alle årstal er senest GAMMEL_GRAENSE.  Den stramme læsning siger »ved ikke« ved ethvert ukendt ord
    (»f. 1622 i Prøveby, preussisk Løjtnant«) for at beskytte en, der kan leve.  Her er kun rigtigheden på spil: mærket skal stå præcis én gang i
    personens eget afsnit (før vielsen, uden parenteser), ingen anden må være nævnt før det, og leddet skal have ét årstal uden tvivl."""
    aar = [int(a) for a in _AAR.findall(tekst)]
    if praedikat not in _MAERKER or not aar or max(aar) > GAMMEL_GRAENSE:
        return None
    maske = uden_parenteser(tekst)[0]
    egen = maske[:m.start()] if (m := _VIELSE.search(maske)) else maske
    maerker = list(_MAERKER[praedikat].finditer(egen))
    if len(maerker) != 1 or _anden_foer(egen[:maerker[0].start()]):
        return None
    led = re.match(r"[^†;,]*", egen[maerker[0].end():])[0]
    ordret = tekst[maerker[0].end():maerker[0].end() + len(led)]      # masken er lige så lang som teksten; parenteserne tæller som tvivl
    fundet = _AAR.findall(led)
    return int(fundet[0]) if len(fundet) == 1 and _AAR.findall(ordret) == fundet and not re.search(TVIVL_ORD, ordret) else None


def _hovedpersonens(claims: list[dict]) -> list[tuple[int, dict]]:
    return [(i, c) for i, c in enumerate(claims) if c.get("source_persona_id")]


def uafklarede(claims: list[dict], post: dict) -> set[int]:
    """Indeks på de oplysninger, opdelingen ikke bekræfter.  `post` er `segment_flok`s post med `liv`."""
    liv, ud = post["liv"], set()
    for i, c in _hovedpersonens(claims):
        aar = {int(a) for a in _AAR.findall(str(c["value"]))}
        if len(aar) == 1 and not (liv["kun_doedskors"] and c["predicate"] in _DOED) and aar == {_gammel_post_aar(c["predicate"], post["tekst"])}:
            continue                                     # to uafhængige læsninger af en gammel post giver samme år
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

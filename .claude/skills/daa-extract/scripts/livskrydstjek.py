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
#: Er alle årstal i posten højst dette, og er de læst rigtigt, er den så gammel, at en enklere læsning er nok.  Årstal, der ikke kan læses, stopper reglen.
GAMMEL_GRAENSE = 1850
_MAERKER = {
    "person.birth": re.compile(r"(?<!\w)(?:f\.|[Ff]ødt(?!\w))"),
    "person.death": re.compile(r"†|(?<!\w)(?:[Dd]øde?|[Ff]alden|[Ff]aldt|[Dd]ræbt|[Dd]ruknede?|[Dd]ruknet|[Ii]hjel(?!sl(?:og|aar|år)|st[aø]k|skød)\w*|[Mm]yrdet|[Hh]enrettet)(?!\w)"),
}
_BLOED_TVIVL = re.compile(TVIVL_ORD + r"|(?<!\w)(?:[Vv]ist|[Vv]el|[Ss]iges|[Ss]kal|[Mm]ulig|[Ii]kke|[Ee]fter andre|[Ee]l\.|[Ee]ller)(?!\w)")
_INTERVAL = re.compile(r"\d{4}\s*(?:[—–/-]|(?:og|til|el\.|ell\.|eller)(?!\w))\s*\d|(?<!\w)[Mm]ellem(?!\w)")
#: »12/3 98«, »12 Marts 98«, »19I4«, »1 914«, »16..«: et årstal, _AAR ikke ser, kan være sent.
_ULAESELIGT_AAR = re.compile(r"\d{1,2}\.? *(?i:Jan|Feb|Mar|Apr|Maj|Jun|Jul|Aug|Sep|Okt|Nov|Dec)\w*\.? +\d{2}(?!\d)|(?<![\d.])\d{1,2}\. ?\d{1,2}\. ?\d{2}(?!\d)|(?<!\w)(?:[Ss]tud(?:ent|\.)?|[Kk]onf\.?|[Cc]and\.?) \d{2}(?![\d.])|\d{1,2}\s*/\s*\d{1,2}[ .]+\d{2}(?!\d)|(?<!\w)(?=[\dIlOo]{4}(?!\w))(?=\w*\d)(?=\w*[IlOo])[1Il2][\dIlOo]{3}|(?<![\d.,])[12] \d{3}(?![\d.])|(?<!\d)1\d\.\.|['’]\d{2}(?!\d)")
_NAVN = r"[A-ZÆØÅ][a-zæøåéüö]+"
#: En anden kan være nævnt: et fuldt navn (»Oberst Per Fiktiv«) efter personens eget led, eller ét navn efter et ord, der peger på en person (»efter Per«).
_NAVNGIVEN = re.compile(rf"(?<!\w){_NAVN} +(?:(?:v\.|von|de|van) +)?(?!(?:Kirke|Kloster|Slot|Skole|Sogn|Amt|Stift|Kapel|Hospital|Fæstning)(?!\w)){_NAVN}|(?<!\w)(?:efter|for|med|mod|hos|under|hvis|fulgte|efterfulgte|dræbte|solgt til) +{_NAVN}")
#: Samme, med et forkortet fornavn (»Oberst P. Fiktiv«).
_INITIAL = re.compile(rf"(?<![\w.])(?:[A-ZÆØÅ]\. ?)+(?:(?:v\.|von|de|van) +)?{_NAVN}")
_EFTER_NAVN = re.compile(rf"(?<!\w)(?:efter|for|med|mod|hos|under|hvis|fulgte|efterfulgte|dræbte|solgt til) +(?:[A-ZÆØÅ]\. ?)*{_NAVN}")
_EGET_MAERKE = {"person.birth": re.compile(r"(?<!\w)(?:f\.|[Ff]ødt(?!\w))"), "person.death": re.compile(_MAERKER["person.death"].pattern),
                "person.burial": re.compile(r"†|(?<!\w)(?:[Bb]egr|[Bb]isat)")}
_DATERET_LED = re.compile(r"[;,.] *(?=(?:\d{1,2}\.? (?:Jan|Feb|Mar|Apr|Maj|Jun|Jul|Aug|Sep|Okt|Nov|Dec)\w*\.? )?1\d{3}(?!\d))")
_GRAENSE = re.compile(r"(?<!\w)(?:før|inden|senest|efter|tidligst)(?!\w)", re.I)


def _gammel_post_aar(praedikat: str, tekst: str, vaerdi: str) -> int | None:
    """Fødsels- eller dødsåret i en post, hvor alle årstal kan læses og er senest GAMMEL_GRAENSE.  Den stramme læsning siger »ved ikke« ved ethvert
    ukendt ord (»f. 1622 i Prøveby, preussisk Løjtnant«).  Her skal mærket stå præcis én gang i personens eget afsnit (før vielsen, uden parenteser),
    ingen anden må være nævnt før det, leddet skal have ét årstal uden tvivl eller interval, og modellens værdi skal stå ordret om mærket.
    Et ord som »falden« kan være en andens død (»da Per Fiktiv døde 1651«) og tæller kun, når det åbner sit led; »†« ikke efter »der« og »som«."""
    aar = [int(a) for a in _AAR.findall(tekst)]
    if praedikat not in _MAERKER or not aar or max(aar) > GAMMEL_GRAENSE or _ULAESELIGT_AAR.search(tekst):
        return None
    maske = uden_parenteser(tekst)[0]
    egen = maske[:m.start()] if (m := _VIELSE.search(maske)) else maske
    maerker = list(_MAERKER[praedikat].finditer(egen))
    if len(maerker) != 1:
        return None
    start, slut = maerker[0].span()
    foran, led = egen[:start], re.match(r"[^†;,]*", egen[slut:])[0]
    sidste = re.split(r"[;,]", foran)[-1]
    # Leddet lige før mærket må ikke nævne en anden ved navn (»Arving efter Per Fiktiv, falden 1651«).  Postens første led er personens eget navn.
    foerste = re.match(r"[^;,]*", foran).end()
    naboled = max(foerste, re.search(r"[^;,]*(?:[;,][^;,]*)?$", foran).start())
    # Tvivl senere i afsnittet gælder også året (»† 1680, efter Gravstenen 1681«); masken er lige så lang som teksten.
    hale = len(egen) - slut if praedikat == "person.death" else re.match(r"[^†;,]*(?:[;,][^†;,]*)?", egen[slut:]).end()
    if _NAVNGIVEN.search(foran, naboled) or re.search(TVIVL_ORD, tekst[slut:slut + hale]):
        return None
    if _anden_foer(foran) or re.search(r"(?<!\w)(?:der|som|hvis|hvor|da)\s*$", foran) or re.search(r"(?<!\w)(?:vel|maaske|vistnok|vist) den(?!\w)", foran):
        return None
    if egen[start] != "†" and praedikat == "person.death" and not re.fullmatch(r"\s*(?:og\s*)?", sidste):
        return None
    ordret = tekst[start - len(sidste):slut + len(led)]              # masken er lige så lang som teksten; parenteserne tæller som tvivl
    efter = re.match(r"[;,]?\s*(?:efter andre|rettere|ell?er)(?!\w)", egen[slut + len(led):], re.I)
    fundet = _AAR.findall(led)
    if len(fundet) != 1 or efter or _AAR.findall(tekst[slut:slut + len(led)]) != fundet or _BLOED_TVIVL.search(ordret) or _INTERVAL.search(ordret):
        return None
    if re.search(r"(?<!\w)fald(?:t|en)(?!\w)", egen[start:slut], re.I) and re.search(r"(?<!\w)i (?:Unaade|Unåde|Benet|Armen)(?!\w)", led):
        return None
    steder = [m.start() for m in re.finditer(re.escape(vaerdi), tekst)]
    if not any(s <= start < s + len(vaerdi) for s in steder) or _GRAENSE.findall(led) != _GRAENSE.findall(vaerdi):
        return None                                                  # en anden dato, eller et tabt »før«
    return int(fundet[0])


def kan_vaere_en_andens(praedikat: str, tekst: str, aar: set[int]) -> bool:
    """Gælder begge læsninger, for de ser den samme tekst og kan tage fejl af det samme: er der nævnt en anden ved navn før mærket, kan et årstal i
    personens eget afsnit ikke læses, eller står der et senere årstal efter dødsåret, er oplysningen ikke bekræftet.  Et sted med to navne koster et kort."""
    maske = uden_parenteser(tekst)[0]
    egen = maske[:m.start()] if (m := _VIELSE.search(maske)) else maske
    if _ULAESELIGT_AAR.search(egen):
        return True
    if praedikat not in _EGET_MAERKE or not (m := _EGET_MAERKE[praedikat].search(egen)):
        return False
    foran = egen[:m.start()]
    # Et led, der begynder med et årstal (»1888 Kammerherre«), handler igen om personen selv; navne før det kan ikke eje mærket.
    fra = max((x.end() for x in _DATERET_LED.finditer(foran)), default=0)
    navn = fra or re.match(r"[^;,]*", foran).end()                   # ellers er postens første led personens eget navn
    if _NAVNGIVEN.search(foran, navn) or _INITIAL.search(foran, navn) or _EFTER_NAVN.search(foran, fra):
        return True
    # En begravelse eller et skifte kan falde året efter; et senere årstal er enten en andens eller modsiger døden.
    return praedikat in _DOED and bool(aar) and any(int(a) > max(aar) + 1 for a in _AAR.findall(egen, m.end()))


def _hovedpersonens(claims: list[dict]) -> list[tuple[int, dict]]:
    return [(i, c) for i, c in enumerate(claims) if c.get("source_persona_id")]


def uafklarede(claims: list[dict], post: dict) -> set[int]:
    """Indeks på de oplysninger, opdelingen ikke bekræfter.  `post` er `segment_flok`s post med `liv`."""
    liv, ud = post["liv"], set()
    for i, c in _hovedpersonens(claims):
        aar = {int(a) for a in _AAR.findall(str(c["value"]))}
        if aar and kan_vaere_en_andens(c["predicate"], post["tekst"], aar):
            ud.add(i)
            continue
        if len(aar) == 1 and not (liv["kun_doedskors"] and c["predicate"] in _DOED) and aar == {_gammel_post_aar(c["predicate"], post["tekst"], str(c["value"]))}:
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

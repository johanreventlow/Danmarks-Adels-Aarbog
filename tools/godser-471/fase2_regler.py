"""Årsregel og ejerform for godsernes ejerforhold (#471 fase 2).

Rene funktioner, kun stdlib. Reglerne PROPONERER en periodetekst og en ejerform
ud fra bogens parentes ved godsnavnet; projektejeren afgør hver række i arket.
`forvalg` er kun True, når reglen er entydig (spec afsnit 2 og 3).

Et citat med mere end én parentes må aldrig forvælges: kalderen (arket) tæller
`parenteser(citat)` og sætter forvalg=False, når der er flere end én.
"""
from __future__ import annotations

import re
from datetime import date
from dataclasses import dataclass

DASH = "–"
D = "[-–—−]"  # bindestreg, en-/em-tankestreg og Unicode-minus
MIN_AAR = 1100


@dataclass
class Forslag:
    periode: str | None
    forvalg: bool
    grund: str


def parenteser(citat: str) -> list[str]:
    """Indholdet af hver ydre parentes (indre parenteser balanceres med).

    En uafsluttet parentes giver det, der står efter '('. En lukkeparentes uden
    åbning ignoreres.
    """
    ud: list[str] = []
    dybde = 0
    start = 0
    for i, c in enumerate(citat):
        if c == "(":
            if dybde == 0:
                start = i + 1
            dybde += 1
        elif c == ")" and dybde > 0:
            dybde -= 1
            if dybde == 0:
                ud.append(citat[start:i].strip())
    if dybde > 0:
        ud.append(citat[start:].strip())
    return ud


# --- årstal ---------------------------------------------------------------

# Et tal med tusindtalspunktum eller en møntenhed efter sig er aldrig et årstal.
_TAL = re.compile(
    r"(?<![\d.])(\d{1,3}(?:\.\d{3})+|\d+)(?!\d)(\s*(?:Rdlr|Rd|Rbd|Rigsdaler|Rigsbankdaler|Rigsbankdlr|Mark|Daler|Specier|Courant|Sk|Skilling|Kr)\b\.?)?",
    re.IGNORECASE,
)


def _aar(tekst: str) -> list[int]:
    ud = []
    for m in _TAL.finditer(tekst):
        tal, moent = m.group(1), m.group(2)
        if moent or "." in tal or len(tal) != 4:
            continue
        if not MIN_AAR <= int(tal) <= date.today().year:
            continue
        ud.append(int(tal))
    return ud


# Kun årstal/spænd: »1728«, »1673–84«, »-1699«, »til 1780«.
_RENT = re.compile(rf"^(?:til\s+)?{D}?\s*(\d{{4}})(?:\s*{D}\s*(\d{{2}}|\d{{4}})?)?$")
# Projektejerens afgørelse 2026-11-30: netop denne række (Aakær og Dybvad).
_SAERLIG = re.compile(
    rf"^\s*(1802)\s+Medejer\s*,\s*(1816)\s*{D}\s*(1836)\s+Eneejer\s*$", re.IGNORECASE
)
# Ejerformsord i alle bøjninger (»Halvparten«, »medejere«, »Andelen«, »bortpantede«, »Forlening«): ét af dem slår
# forvalget fra, så ejerformen aldrig afgøres automatisk (spec afsnit 3). Samme stammer som rollereglerne nedenfor.
_EJERFORMSORD = re.compile(
    r"\bpant\w*|bortpant\w*|\budlagt\b|\bmedeje\w*|\bhalvpart\w*|\bandel\w*|\bsammen med\b"
    r"|\bforpagt\w*|\btil leje\b|\bforlen\w*",
    re.IGNORECASE,
)

# Årstallet skal stå tæt på verbet (højst 40 tegn uden cifre imellem).
_START = re.compile(
    r"\b(?:købt|arvet|tiltraadt|tilskødet|erhvervet)\b[^\d]{0,40}(\d{4})\b"
    r"|\b(?:fra|siden)\s+(\d{4})[.\s]*$",
    re.IGNORECASE,
)
_SLUT = re.compile(r"\b(?:solgt|afhændet|afstaaet)\b[^\d]{0,40}(\d{4})\b", re.IGNORECASE)
# »fra/siden <år> <noget>« er et navneskift, ikke en periode.
_NAVNESKIFT = re.compile(r"\b(?:fra|siden)\s+\d{4}\s+\S", re.IGNORECASE)
_PRONOMEN = re.compile(r"\b(?:ham|hende|hans|hendes)\b", re.IGNORECASE)


def _led_aar(m: re.Match) -> int:
    return int(m.group(1) or m.group(2) or 0) if m.re is _START else int(m.group(1))

_SLAEGT = (
    "broderen|søsteren|svogeren|svigermoderen|fasteren|faderen|moderen"
    "|hustruen|ham|hende|hans|hendes"
)
# Navnet skal være stort; slægtsord må stå med både stort og småt.
# Forholdsordet uanset store/små bogstaver (»Til Kongen«); navnet efter skal stadig være stort.
_MODPART_NAVN = re.compile(r"\b(?i:til|af|fra)\s+[A-ZÆØÅ]")
_MODPART_SLAEGT = re.compile(rf"\b(?:til|af|fra)\s+(?:{_SLAEGT})\b", re.IGNORECASE)


def har_modpart(led: str) -> bool:
    """Leddet har »til«/»af«/»fra« plus et navn eller en slægtsbetegnelse."""
    return bool(_MODPART_NAVN.search(led) or _MODPART_SLAEGT.search(led))


def _hel_aar(slut: str, start: int) -> int:
    """Totalt slutår; et tocifret slutår får startårets århundrede."""
    return int(str(start)[:2] + slut) if len(slut) == 2 else int(slut)


def _har_aarstal(tekst: str | None) -> bool:
    """Samme årstalsregel som periode_fejl i fase2.py og red_ret_ejerforhold: tre eller fire cifre."""
    return bool(tekst and re.search(r"\d{3,4}", tekst))


_FOER_START = "slutår før startår ({}) — intet forslag; skriv selv perioden med fire cifre, fx »1798–1802«"


def foreslaa_periode(parentes: str, nuvaerende_periode: str | None) -> Forslag:
    """Periodeforslag for én parentes. Erstatter forslaget en eksisterende periodetekst uden årstal (»engang«), er det
    aldrig forvalgt: tilfældet står ikke i årsreglen (spec §2), så projektejeren afgør det. Grunden nævner ikke teksten."""
    f = _foreslaa_periode_kerne(parentes, nuvaerende_periode)
    if f.periode and f.forvalg and (nuvaerende_periode or "").strip() and not _har_aarstal(nuvaerende_periode):
        return Forslag(f.periode, False, f"{f.grund} — erstatter en periodetekst uden årstal, vælg selv")
    return f


def _foreslaa_periode_kerne(parentes: str, nuvaerende_periode: str | None) -> Forslag:
    # Kun en periode med et årstal er »allerede en periode«; en tekst uden årstal (»engang«) står ikke i vejen.
    if _har_aarstal(nuvaerende_periode):
        return Forslag(None, False, "har allerede periode")
    p = parentes.strip()

    m = _SAERLIG.match(p)
    if m:
        return Forslag(
            f"{m.group(1)}{DASH}{m.group(3)}", True, "projektejerens afgørelse 2026-11-30"
        )

    ejerform = bool(_EJERFORMSORD.search(p))

    m = _RENT.match(p)
    if m:
        if m.group(2):
            a = int(m.group(1))
            if _hel_aar(m.group(2), a) < a:
                # »1798-02« læses som 1798–1702; --flet og RPC'en ville afvise et sådant forslag.
                return Forslag(None, False, _FOER_START.format(p))
        return Forslag(p, True, "rent årstal")

    if not _aar(p):
        return Forslag(None, False, "intet årstal")
    if _NAVNESKIFT.search(p):
        return Forslag(None, False, "navneskift (fra <år> <navn>), ikke en periode")

    starter: list[tuple[int, str]] = []
    slutter: list[tuple[int, str]] = []
    andet = False
    for led in (x.strip() for x in re.split(r"[,;]", p)):
        aar = _aar(led)
        if not aar:
            continue
        er_start, er_slut = _START.search(led), _SLUT.search(led)
        if len(aar) == 1 and er_start and not er_slut and _led_aar(er_start) == aar[0]:
            starter.append((aar[0], led))
        elif len(aar) == 1 and er_slut and not er_start and _led_aar(er_slut) == aar[0]:
            slutter.append((aar[0], led))
        else:
            andet = True
    if andet or len(starter) > 1 or len(slutter) > 1 or not (starter or slutter):
        return Forslag(None, False, "andre årstal — ingen periode")

    if starter and slutter:
        (s, start_led), (e, _) = starter[0], slutter[0]
        periode, grund = f"{s}{DASH}{e}", "købt → solgt"
        modpart = har_modpart(start_led)  # kun startleddet (spec afsnit 2)
        if e < s:
            return Forslag(None, False, _FOER_START.format(periode))
    elif starter:
        s, led = starter[0]
        periode, grund, modpart = f"{s}{DASH}", "købt/fra → startår", har_modpart(led)
    else:
        e, led = slutter[0]
        periode, grund, modpart = f"{DASH}{e}", "solgt → slutår", har_modpart(led)

    if modpart:
        return Forslag(periode, False, f"{grund}, men modpart — vælg selv")
    if _PRONOMEN.search(p):
        return Forslag(periode, False, f"{grund}, men pronomen (ham/hende/hans/hendes) — vælg selv")
    if ejerform:
        return Forslag(periode, False, f"{grund}, men ejerformsord — vælg selv")
    return Forslag(periode, True, grund)


# --- ejerform -------------------------------------------------------------

_PANTSATTE = re.compile(r"bortpant\w*|pantsat|\budlagt\b", re.IGNORECASE)
_PANT = re.compile(r"\bpant\w*", re.IGNORECASE)
# Efter pant-reglerne: »i Pant, sammen med Hr. Claus« er medpanthaver, ikke medejer.
_MEDEJER = re.compile(r"\bmedeje\w*|\bhalvpart\w*|\bandel\w*|\bsammen med\b", re.IGNORECASE)
_FORPAGT = re.compile(r"\bforpagt\w*", re.IGNORECASE)
_LEJE = re.compile(r"\btil leje\b", re.IGNORECASE)
_FORLENET = re.compile(r"\bforlen\w*", re.IGNORECASE)


def foreslaa_rolle(parentes: str) -> Forslag:
    """`periode` er her rollen (ejer/medejer/panthaver/forpagter/lejer) eller None."""
    p = parentes.strip()
    if _SAERLIG.match(p):
        return Forslag("ejer", True, "projektejerens afgørelse 2026-11-30")
    if _PANTSATTE.search(p):
        return Forslag("ejer", False, "personen pantsatte godset — ikke panthaver")
    if _PANT.search(p):
        return Forslag("panthaver", False, "pant — vælg selv")
    if _MEDEJER.search(p):
        return Forslag("medejer", False, "medejer/halvpart/andel/sammen med — vælg selv")
    if _FORPAGT.search(p):
        return Forslag("forpagter", False, "forpagtet — kan være ejeren, der forpagtede ud")
    if _LEJE.search(p):
        return Forslag("lejer", False, "til leje — vælg selv")
    if _FORLENET.search(p):
        return Forslag("ejer", False, "forlenet — ejer eller ingen ændring")
    return Forslag(None, False, "ingen ejerformsord")

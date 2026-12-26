#!/usr/bin/env python3
"""Tør segmentering af en stamtavle i DAA's klassiske form, hvor numrene starter forfra i hver børneflok.

  segment_flok.py verificeret-samlet.txt [--ud poster.json] [--facit facit.json]

Input er den verificerede OCR-tekst med markeringer (`ocr_laesning_brief.md`): `#pdfside`, `#side`, `#hoved`,
`{sp:}`, `{spk:}`, `{k:}` og `**…**`.  En adresse er (linje, slægtled, flok, nr.); en flok med ét barn har intet
nummer (`U`), og et dubleret trykt nummer får et løbenummer (`2/2`).

Forælderleddet læses af bogens egen henvisning sidst i forælderens post (»Børn: Sjette Slægtled II«) og er samtidig
kontrollen: hver flok efter første slægtled skal have præcis én forælder.

Fail-closed: en linje, som reglerne ikke genkender, er ulæst, og CLI'en ender med exit 1.  En linje inde i en post, der
ligner begyndelsen på en ny post (et nummer eller en navnemarkering), kan reglerne ikke afgøre: den står i
`mulige_poststarter` og giver exit 1, til linjerne er læst igennem og låst i `--facit`.  Kendt grænse: ren prosa
efter den sidste post (fx en kildeliste uden overskrift) ligner postens egen tekst og opdages ikke.

Formen `fortloebende` (`--form fortloebende`, først brugt til DAA 1929) har andre overskrifter: linjerne har fortløbende romertal med en
sidehenvisning »(S. nn)« efter titlen, stamrækken begynder ved linje I uden »Stamtavle.«, linjens første person er
unummereret, titler (»Hr.«, »Greve«) står før navnet, og en person, der føres videre som stamfader for en senere linje,
står kun med en henvisning (`viderefoert_i`).  Standardformen er uændret.

Et dødskors kan høre til en anden, der nævnes i teksten.  Hvor korset er det eneste, der gør personen død (intet
fødselsår, eller et årstal efter grænsen), står posten i `kun_doedskors`; også den liste skal låses i `--facit`.

Stdout er kun antal, linjenumre og adresser, aldrig bogtekst; `--ud` skrives privat (0600).  Personer fra listen kan leve
i dag (invariant 8).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

from ordinals import ordinal_to_int
from private_io import write_private_replace

#: Født senest dette år regnes for død, når bogen ikke nævner en dødsdato (7b-spec'ens S5, aldersreglen).
FOEDT_GRAENSE = 1906

_MARKERING = re.compile(r"\{(?:sp|spk|k):([^{}]*)\}")
_START = re.compile(r"^\*\*Stam(?:tavle|række)\.\*\*$")
_LINJE = re.compile(r"^\*\*([A-Z])\.\*\*$")
_SLAEGTLED = re.compile(r"^(\w+) Slægtled\.$")
_FLOK = re.compile(r"^([IVX]+)\.$")
_AEGTESKAB = re.compile(r"^\{k:(af .*Ægteskab.*:)\}$")
_NUMMERERET = re.compile(r"^(\d{1,3})\. (?=\{spk?:|en (?:Datter|Søn)\b)")
_NAVN_FOERST = re.compile(r"^\{spk?:")
_HENVISNING = re.compile(
    r"(?<!\w)(?:Børn|Sønner|Døtre|Søn|Datter):(?:\s*(\w+) Slægte?led\b(?:\s+([IVX]+)\b)?)?")
#: Herfra kan oplysningerne være en andens: vielse (også »g.m.«, »gift«, »viet«) eller en forældreparentes.
_ANDRE = re.compile(r"(?<!\w)(?:[Gg]ift\b|[Vv]iet\b|[Gg]\.(?=\s|m\.|\d))|\((?:F\.|Forældre)\s*:")
#: Et sikkert årstal: »4 Maj 1840 i Prøveby«.  Kun kendte former tæller; et ukendt ord ved årstallet gør det usikkert, for året kan bevise, at
#: nogen er død.  Mønstrene i MOENSTRE står ordret i databasens udkast, og `test_klassisk_udkast.py` holder dem ens.
_STORT = r"[A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.'’-]*"
_STEDET = rf"(?:i|paa|på|ved)(?: (?:{_STORT}|i|paa|på|ved|og|af|v[.]|pr[.]|du|de|la|der|am|an))* {_STORT}"
_MD = (r"(?:[Jj]an(?:uar)?|[Ff]eb(?:r|ruar)?|[Mm]ar(?:ts)?|[Aa]pr(?:il)?|[Mm]a[ji]|[Jj]uni?|[Jj]uli?|[Aa]ug(?:ust)?|[Ss]ep(?:t|tbr|tember)?|[Oo][kc]t(?:br|ober)?"
       r"|[Nn]ov(?:br|ember)?|[Dd]ec(?:br|ember)?)[.]?")
_DATO = rf"(?:(?:d[.] ?)?[0-9]{{1,2}}(?:[.]|/[0-9]{{1,2}}[.]?)?(?: {_MD})?|{_MD})"
_MAERKE = r"(?:†|d[.]|død|begr[.]|begravet|bisat|døbt)"
_ET_AAR = r"(?:1[0-9]{3}|20[0-9]{2})"
#: Efter årstallet kan kun bogens henvisning til børnene følge (»— Børn: Tredje Slægtled II.«).
_HALE = (r"[.]? ?(?:[—–] ?(?:(?:Børn|Sønner|Døtre|Søn|Datter):(?: [A-ZÆØÅ][a-zæøå]+ [Ss]lægte?led(?: [IVX]+)?| [0-9]{1,3}(?: ?[—–-] ?[0-9]{1,3})?)?[.]? ?)?)?")
_LED_AAR = rf" ?(?:{_MAERKE} ?)?(?:sm?st[.] )?(?:{_STEDET} )?(?:{_DATO} )?{_ET_AAR}(?: {_STEDET}| sm?st[.])? ?{_HALE}"
_LED_UDEN = rf" ?(?:{_MAERKE} ?)?(?:{_STEDET}|sm?st[.])? ?"
SIKKERT = re.compile(rf"(?:{_LED_AAR}|{_LED_UDEN})(?:,(?:{_LED_AAR}|{_LED_UDEN}))*")
#: Et forbehold skrevet med stort ligner et sted.
_FORBEHOLD_STORT = (r"(?<![A-Za-zæøå])(?:Ca|Cirka|Circa|O|C|Omk|Omkr|Omkring|Omtr|Omtrent|Omtrentlig|Henved|Vist|Vistnok|Maaskee?|Måske|Formentlig|Formodentlig|Muligvis|Rimeligvis"
    r"|Sandsynligvis|Antageligt?|Angiveligt?|Anslaaet|Skønsmæssigt?|Usikkert?|Uvist?|Tvivlsomt?|Tvivl|Skøn|Senere|Senest|Tidligst|Tidligere|Efter|Eft|El|Ell|Eller|Før|Inden|Endnu"
    r"|Siden|Ikke|Ej|Rettere|Mellem|Aar|Aaret|Aarene|Følge|Tiden|Fødselsaaret|Folketælling|Folketællingen|Kirkebog|Kirkebogen|Embedstid|Bevilling)(?![A-Za-zæøå])")
#: En parentes i teksten om et årstal er kun uden betydning, når den er et sted, en tvilling eller en nær slægtnings død (»1840 (Kbh.)«,
#: »1920 (Broder † 1921)«) eller et kirke- eller ordensmærke (»(V.F.)«, »(R*)«).  Al anden tekst kan være et forbehold og efterlader mærket ¤, som intet sikkert årstal kan indeholde.
_SLAEGT = r"(?:[Tt]villing)?(?:[Bb]ro(?:de)?r|[Ss]øster)(?:en)?|Fader(?:en)?|Moder(?:en)?|Enken?|Enkemanden?|Manden|Hustruen"
GOD_PARENTES = rf"[(] *(?:Tvill(?:[.]|ing(?:er)?)|Kbh(?:v?n)?[.]?|(?!(?:N[.]?B|E[.]?L|C[.]?A|U)[.]? *[)])(?:[A-ZÆØÅ][.]? ?){{1,3}}[*]?(?:[0-9][.]?)?|M[.]t[.] ?Kfh[.]|{_STEDET}|(?:{_SLAEGT}) †[^()?A-Za-zæøå]*) *[)]"
#: Boligen i skarpe parenteser (»[Testby ved Prøveaa, Prøveland.]«).
GOD_KLAMME = rf"\[ *{_STORT}(?:(?:,? |, ?)(?:(?:ved|i|paa|på|pr[.]) )?{_STORT})*[.]? *\]"
#: Ord, der må begynde leddet efter årstallet; ethvert andet lille ord kan være et forbehold (»1905, formentlig senere«).
_UDSAGNSORD = r"(?:levede|var|fik|solgte|købte|ejede|arvede|falden|druknet|myrdet|ihjelstukken|boede|udvandrede)"
_SMAA_ORD = rf"(?:i|paa|på|ved|g|d|gift|viet|død|døbt|dbt|sst|smst|indskr|immatr|indsk|stud|student|cand|exam|overord|kgl|dr|mag|fhv|konf|dimit|{_UDSAGNSORD})"
FORBEHOLD_EFTER = rf"^ *(?:[a-zæøå][^,]*)?¤|^ *(?!{_SMAA_ORD}(?![a-zæøå]))[a-zæøå]|^ *[0-9]{{1,2}}[.]? *(?:ell?[.]|eller|og)(?![a-zæøå])"
#: Tvivl hvor som helst i personens egen ordrette tekst, også i en parentes: så er intet årstal i den sikkert.
TVIVL_ORD = (r"[?]|(?<![A-Za-zæøå])(?:[Rr]ettere|[Uu]sikk|[Uu]vis|[Tt]vivl|[Ff]ormentlig|[Ff]ormodentlig|[Vv]istnok|[Mm]aaske|[Mm]åske|[Mm]uligvis|[Rr]imeligvis|[Ss]andsynlig|[Aa]ntagelig"
             r"|[Aa]ngivelig|[Aa]nslaa|[Ss]kønsm|[Gg]ætning|[Ii]følge|[Kk]ilder|[Aa]ttest|[Kk]irkebog|[Ff]ødselsaar|[Gg]ravsten|[Hh]enved|[Ee]ll[.]|[Ii]kke sikk|[Ff]orkert|[Ff]ejl)")
#: Herfra kan et »f.« eller et dødskors være en andens (»Datter af Per Prøve, f. 1799«, »Adoptivsøn af Per † 1901«).
ANDEN_PERSON = (r"(?<![A-Za-zæøå])(?:[A-Za-zæøå]*(?:[Dd]atter|[Ss]øn|[Ss]øster|[Bb]roder|[Bb]ror|[Ee]nke|[Ee]nkemand|[Hh]ustru|[Mm]yndling|[Bb]arn|[Ff]ader|[Mm]oder|[Ff]orældre)(?:en|n|ne|s)?"
                r"|[Nn]iece|[Nn]evø|[Kk]usine|[Ff]ætter|[Oo]nkel|[Tt]ante|[Aa]dopt[a-z]*|[Ff]orlovet|F[.]:|[DS][.] af|Dtr[.]|[Dd]øtre|[Ss]ønner|[Ff]raskilt|[Ss]kilt fra|[Ee]nkefrue?|[Gg]emal(?:inde)?|[Mm]oster|[Ff]aster"
                r"|[Ss]viger[a-z]*|[Ss]voger|[Ss]øskende)(?![a-zæøå])")
MOENSTRE = {"led_aar": _LED_AAR, "led_uden": _LED_UDEN, "forbehold": _FORBEHOLD_STORT, "god_parentes": GOD_PARENTES, "god_klamme": GOD_KLAMME,
            "udsagnsord": _UDSAGNSORD, "forbehold_efter": FORBEHOLD_EFTER, "tvivl_ord": TVIVL_ORD}
#: »Omkring« flytter kun året lidt og tæller, når det ligger mindst ti år før grænsen; »før 1700« er en øvre grænse.
_OMKRING = re.compile(rf" ?(?:o|c|ca|circa|omkr|omkring|omtr|omtrent)[.]? ({_ET_AAR})(?: {_STEDET})?[.]? ?", re.I)
_SENEST = re.compile(rf" ?(?:før|inden|senest) ({_ET_AAR})(?: {_STEDET})?[.]? ?", re.I)
#: Personens dødskors; »—†« er slutningen på et embede.
DOED = re.compile(r"(?<![—–-])†(?:[^;,†]*?\b(1\d{3})\b)?")
AAR = re.compile(r"\b(1\d{3})\b")


def _enkle_mellemrum(tekst: str) -> str:
    return re.sub(r"[ \t\n\r\u00a0\u202f]", " ", tekst)


def uden_klammer(tekst: str) -> str:
    """Boligen i skarpe parenteser bliver til et mellemrum, al anden tekst i dem til mærket ¤."""
    tekst = re.sub(rf"\[(?=[^\]\[]*{_FORBEHOLD_STORT})[^\]\[]*\]", "¤", tekst)
    return re.sub(r"\[[^\]\[]*\]", "¤", re.sub(GOD_KLAMME, " ", tekst))


def inderste_parenteser(tekst: str) -> str:
    """Ét lag: en parentes uden betydning for årstallet bliver til et mellemrum, enhver anden til mærket ¤."""
    tekst = re.sub(rf"[(](?=[^()]*{_FORBEHOLD_STORT})[^()]*[)]", "¤", tekst)
    return re.sub(r"[(][^()]*[)]", "¤", re.sub(GOD_PARENTES, " ", tekst))


def sikkert_aar(tekst: str) -> int | None:
    """Det ene årstal i teksten, når hele teksten har en kendt form.  None ved flere årstal eller et ukendt ord (»1900 ell. senere«)."""
    t = re.sub(r"[ \t\n\r]+", " ", uden_klammer(_enkle_mellemrum(tekst)))
    aar = set(re.findall(_ET_AAR, t)) if SIKKERT.fullmatch(t) and not re.search(_FORBEHOLD_STORT, t) else set()
    return int(aar.pop()) if len(aar) == 1 else None


def _anden_foer(foran: str) -> bool:
    """Nævner teksten en anden person?  Kun et barn uden navn, der åbner posten (»En Søn, f. 1860«), er personen selv."""
    selv = re.match(r"[ ¤]*(?:[0-9]+[.] *)?[Ee][nt] (?:[a-zæøå]+ )?(?:[Ss]øn|[Dd]atter|[Bb]arn)(?= *(?:[,.†]|$))", foran)
    return bool(re.search(ANDEN_PERSON, foran[selv.end():] if selv else foran))


def foedselsaar(egen: str) -> int | None:
    """Fødselsåret efter personens eget »f.« og før næste komma (»f. i Testby, 1704 Fændrik« har intet).  `egen` er personens egen ordrette
    tekst med parenteser.  »f.« skal følge efter navnet; None ved den mindste tvivl i teksten, og når »f.« kan være en andens."""
    maske, uafsluttet = uden_parenteser(egen)
    t = uden_klammer(_enkle_mellemrum(maske))
    m = re.search(r"(?<!\w)f\.([^†;,]*)(?:[;,]([^†;,]*))?", t)
    if not m or uafsluttet or re.search(TVIVL_ORD, egen) or re.search(FORBEHOLD_EFTER, m[2] or ""):
        return None
    foran = t[:m.start()].rstrip()
    if _anden_foer(foran) or re.search("[;†]", foran) or foran and not re.search(r"(?:,|(?<![^\s.])[A-ZÆØÅÄÖÜ][^\s¤]*)$", foran):
        return None                                     # »Else, vistnok f. 1905«
    if (aar := sikkert_aar(m[1])) is not None:
        return None if aar <= FOEDT_GRAENSE and sen_foedsel(egen) else aar      # »f. 1896; i Slægtsbogen staar født 1926«
    if sen_foedsel(egen):
        return None
    if n := _SENEST.fullmatch(re.sub(r"\s+", " ", m[1])):
        return int(n[1])
    n = _OMKRING.fullmatch(re.sub(r"\s+", " ", m[1]))
    return int(n[1]) if n and int(n[1]) <= FOEDT_GRAENSE - 10 else None


def sen_foedsel(egen: str) -> bool:
    """Står der et årstal efter grænsen ved et »f.«, som ikke kan læses sikkert (»f. 1930 i Prøveby (?)«)?  Så kan personen leve."""
    return any(int(a) > FOEDT_GRAENSE for m in re.finditer(r"(?<!\w)(?:f\.|[Ff]ødt)([^†;,]*)", egen) for a in re.findall(_ET_AAR, m[1]))


def sikkert_doedsaar(egen: str) -> int | None:
    """Personens dødsår, når korset er personens eget, og året er sikkert (»† efter 1918« og »† 1918 (rettere 1948)« er det ikke)."""
    t = uden_klammer(_enkle_mellemrum(uden_parenteser(egen)[0]))
    m = re.search(r"(?<![—–-])†([^†;,]*)", t)
    return sikkert_aar(m[1]) if m and not re.search(TVIVL_ORD, egen) and not _anden_foer(t[:m.start()]) else None


_LIGNER_POST = re.compile(r"^\s*(?:\d{1,3}\s*(?:[.,)—–-]|\{|$)|\{(?:spk?|k):)")
_KRYDSHENVISNING = re.compile(r"\b[Ss]e (?:videre )?S\. ?\d")

#: Formen `fortloebende`: titler før navnet, og numre sat i fed eller kursiv.
_TITEL = r"(?:(?:Hr\.|Lensgreve|Greve|Comtesse) )"
#: Navnet er spatieret; undtagelser er »({sp:Navn}?)«, »[Navn?]«, »En Søn« og en titel med umarkeret fornavn.
_NAVN_FORTL = _TITEL + r"*(?:\(?\{spk?:|\[\w+\?\]|[Ee]n (?:Datter|Søn)\b)|" + _TITEL + r"[A-ZÆØÅ]\w+ \{spk?:"
_NUMMERERET_FORTL = re.compile(r"^(?:\*\*|\{k:)?(\d{1,3})(?: ?\.\}? ?| (?=" + _TITEL + r"))(?=(?:\*\*)?(?:\{k:)?(?:" + _NAVN_FORTL + r")|\*\*)")
_NAVN_FOERST_FORTL = re.compile(r"^(?:\*\*)?(?:" + _NAVN_FORTL + ")")
_AEGTESKAB_FORTL = re.compile(r"^\{k:(af .*Ægteskab.*)\}$")
_KURSIV_FORTSAT = re.compile(r"^\{k:([^{}]*[:.])\}$")
_SLAEGTLED_FORTL = re.compile(r"^(\w+) Slægtled(\.?)$")
_LINJEHENVISNING = re.compile(r"^\(S\. ?\d+\.?\)\.?$")
_BOERN_SIDST = re.compile(r"(?:Børn|Sønner|Døtre|Søn|Datter):$")
_VIDEREFOERT = re.compile(r"Efterslægt,?\s+(?:se\s+)?([IVX]+)\b")
_ROMERTAL = {"I": 1, "V": 5, "X": 10}


def _romertal(s: str) -> int:
    tal = [_ROMERTAL[c] for c in s]
    return sum(-a if a < b else a for a, b in zip(tal, tal[1:] + [0]))


def _tolk_klassisk(linjer: list[str]) -> list[tuple[str, object]]:
    """Hver linjes art efter dens eget udseende (den form, 1948 er sat i)."""
    ud: list[tuple[str, object]] = []
    for l in linjer:
        if _START.match(l):
            ud.append(("start", None))
        elif m := _LINJE.match(l):
            ud.append(("linje", m.group(1)))
        elif m := _SLAEGTLED.match(l):
            ud.append(("led", ordinal_to_int(m.group(1))))
        elif m := _FLOK.match(l):
            ud.append(("flok", m.group(1)))
        elif l.startswith("**"):
            ud.append(("fed", None))
        elif m := _AEGTESKAB.match(l):
            ud.append(("aegteskab", m.group(1)))
        elif m := _NUMMERERET.match(l):
            ud.append(("nummer", (int(m.group(1)), l[m.end():])))
        elif _NAVN_FOERST.match(l):
            ud.append(("navn", l))
        else:
            ud.append(("tekst", None))
    return ud


def _tolk_fortloebende(linjer: list[str]) -> list[tuple[str, object]]:
    """Hver linjes art, hvor linjerne har fortløbende romertal.  Et romertal eller et »… Slægtled.« kan også være slutningen på en henvisning, der er
    brudt over to linjer; det afgøres af linjen før og den næste linje med en ny begyndelse."""
    brug = [i for i, l in enumerate(linjer) if l.strip() and not l.startswith("#")]
    ud: list[tuple[str, object]] = [("tekst", None)] * len(linjer)
    linjenr = 0

    def efter(k: int) -> str:
        """Første linje efter nr. k, der ikke er fed titel."""
        return next((linjer[j] for j in brug[k + 1:k + 8] if not linjer[j].startswith("**")), "")

    for k, i in enumerate(brug):
        l, foer = linjer[i], linjer[brug[k - 1]] if k else ""
        if m := _FLOK.match(l):
            if foer.endswith("Slægtled") and ud[brug[k - 1]][0] != "led":
                continue                                # »Børn: Femte Slægtled / II.«
            naeste = efter(k)
            ny_linje = _romertal(m.group(1)) == linjenr + 1 and (
                _LINJEHENVISNING.match(naeste) or (linjenr == 0 and naeste == "Første Slægtled."))
            if ny_linje:
                linjenr += 1
            ud[i] = ("linje" if ny_linje else "flok", m.group(1))
        elif (m := _SLAEGTLED_FORTL.match(l)) and (led := ordinal_to_int(m.group(1))) is not None:
            naeste = linjer[brug[k + 1]] if k + 1 < len(brug) else ""
            nr = _NUMMERERET_FORTL.match(naeste)
            begynder = naeste == "I." or naeste.startswith("**") or (nr and int(nr.group(1)) == 1) or (
                bool(_NAVN_FOERST_FORTL.match(naeste)) and not nr)
            if (begynder and m.group(2)) or not _BOERN_SIDST.search(foer):
                ud[i] = ("led", led)
        elif m := _AEGTESKAB_FORTL.match(l):
            if m.group(1)[-1] in ":.":
                ud[i] = ("aegteskab", m.group(1))
            elif rest := _KURSIV_FORTSAT.match(linjer[brug[k + 1]]):        # sat over to linjer
                ud[i], ud[brug[k + 1]] = ("aegteskab", saml([m.group(1), rest.group(1)])), ("fortsat", None)
        elif ud[i][0] == "fortsat":
            continue
        elif m := _NUMMERERET_FORTL.match(l):
            ud[i] = ("nummer", (int(m.group(1)), re.sub(r"^(?:\*\*|\{k:)?\d+(?: ?\.\}?)? ?", "", l)))
        elif l.startswith("**") and not _NAVN_FOERST_FORTL.match(l):
            ud[i] = ("fed", None)
        elif _NAVN_FOERST_FORTL.match(l):
            ud[i] = ("navn", l)
    return ud


FORMER = {"klassisk": _tolk_klassisk, "fortloebende": _tolk_fortloebende}


def ren(linje: str) -> str:
    """Linjen uden markeringer af skrifttype."""
    forrige = None
    while forrige != linje:
        forrige, linje = linje, _MARKERING.sub(r"\1", linje)
    return linje.replace("**", "")


def saml(linjer: list[str]) -> str:
    """Trykte linjer som løbende tekst; en orddeling samles kun før et lille bogstav."""
    ud = ""
    for linje in map(ren, linjer):
        if ud.endswith("-"):
            ud = ud[:-1] + linje if linje[:1].islower() else ud + linje
        else:
            ud = f"{ud} {linje}".strip()
    return ud


def uden_parenteser(tekst: str) -> tuple[str, bool]:
    """Teksten med parentesers indhold som mellemrum (samme længde), og om en parentes mangler sin slutning.  En parentes, der kan være et
    forbehold (»1905 i Prøveby (?)«), begynder med mærket ¤, så den ikke forsvinder."""
    ud, dybde, start = [], 0, 0
    for i, tegn in enumerate(tekst):
        if tegn == "(":
            start = start if dybde else i
            dybde += 1
        ud.append(" " if dybde else tegn)
        if tegn == ")" and dybde:
            dybde -= 1
            if not dybde and inderste_parenteser("(" + re.sub("[()]", "¤", _enkle_mellemrum(tekst[start + 1:i])) + ")") == "¤":
                ud[start] = "¤"
    return "".join(ud), dybde > 0


def livsstatus(tekst: str) -> dict:
    """Hvad bogen siger om personens eget liv, læst uden parenteser og kun før vielse og forældre."""
    maske = uden_parenteser(tekst)[0]                   # parenteser først: »f. 1905 (F.: Per Prøve) (rettere 1935)« er tvivl
    m = _ANDRE.search(maske)
    ordret, resten = (tekst[:m.start()], tekst[m.start():]) if m else (tekst, "")
    egen = maske[:len(ordret)]
    foedt, kors = foedselsaar(ordret), DOED.search(egen)
    if kors or re.search(r"\bdødfødt\b", egen):
        status = "doed_i_bogen"
    elif foedt is None:
        status = "mulig_nulevende" if sen_foedsel(ordret) else "uden_eget_aarstal"
    else:
        status = "foedt_senest_graense" if foedt <= FOEDT_GRAENSE else "mulig_nulevende"
    seneste = foedt if foedt is not None else max(map(int, AAR.findall(egen)), default=FOEDT_GRAENSE + 1)
    andens = bool(kors and _anden_foer(egen[:kors.start()]))
    return {"status": status, "foedt": foedt, "kun_doedskors": status == "doed_i_bogen" and (seneste > FOEDT_GRAENSE or andens),
            "kors_efter_vielse": "†" in resten,
            "bolig_i_bogen": bool(re.search(r"\[[^\]]+\]", tekst))}


def _navn(foerste: str) -> str:
    if re.match(r"[Ee]n (?:Datter|Søn)\b", foerste):
        return " ".join(foerste.split()[:2]).rstrip(",.")
    if m := re.match(r"\*\*([^*{]+)", foerste):          # »**Johan til Testgaard**, Efterslægt, III«
        return m.group(1).strip(" ,.")
    foerste = re.sub(r"^(?:\*\*)?(?:\{k:)?" + _TITEL + r"*\(?", "", foerste)
    dele = re.match(r"^(?:\{spk?:[^{}]*\}\s*)+", foerste)
    return " ".join(ren(dele.group(0)).split()) if dele else ren(re.split(r"[,†]", foerste)[0]).strip()


def _sider(linjer: list[str]) -> dict[int, str | None]:
    """PDF-side -> trykt sidetal; None er en side uden sidefod (en planche)."""
    sider, pdf = {}, None
    for linje in linjer:
        if linje.startswith("#pdfside "):
            pdf = int(linje.split()[1])
            sider[pdf] = None
        elif linje.startswith("#side "):
            sider[pdf] = linje[len("#side "):].strip() or None
    return sider


def segmenter(tekst: str, form: str = "klassisk", rettelser: dict | None = None) -> dict:
    """`rettelser` er trykfejl i bogens henvisninger: {"foraeldre": {flok: forælder}, "uden_flok": [adresse]}."""
    linjer = tekst.splitlines()
    arter, ny_form = FORMER[form](linjer), form == "fortloebende"
    sider = _sider(linjer)
    poster: list[dict] = []
    ulaeste: list[int] = []
    pdf = linje = led = flok = aegteskab = post = None
    sidste_nr = 0
    i_stamtavle = i_overskrift = False
    indledning = kontekst = 0
    mulige: list[int] = []                              # ligner en post, men er læst som løbende tekst
    nummerspring: list[int] = []                        # kun formen fortloebende
    kryds: list[str] = []                               # henviser til en anden side: måske samme person to steder
    tom_flok: int | None = None                         # linjen med en flok, der endnu ingen poster har

    def ny(nr: int | None, i: int, indhold: str) -> dict:
        p = {"linje": linje, "slaegtled": led, "flok": flok, "nr": nr, "aegteskab": aegteskab,
             "navn": _navn(indhold), "linjenumre": [i, i], "pdfsider": [pdf], "_l": [indhold]}
        poster.append(p)
        return p

    def luk_flok() -> None:
        nonlocal tom_flok
        if tom_flok is not None:
            ulaeste.append(tom_flok)
        tom_flok = None

    for i, (l, (art, vaerdi)) in enumerate(zip(linjer, arter), 1):
        if l.startswith("#pdfside "):
            pdf = int(l.split()[1])
            continue
        if not l.strip():
            continue
        if sider.get(pdf) is None:                      # planche: billedtekst, aldrig en del af en post
            if l.startswith("#") or art not in ("tekst", "navn", "fed"):
                ulaeste.append(i)                       # en tekstside, der mangler sin sidefod
            continue
        if l.startswith(("#hoved", "#side ")):
            continue
        if l.startswith("#"):                           # ukendt markering, fx `#note`
            ulaeste.append(i)
            continue
        if art == "start":
            luk_flok()
            i_stamtavle, linje, led, flok, aegteskab, post, i_overskrift = True, None, None, None, None, None, False
            continue
        if ny_form and art == "linje":
            i_stamtavle = True
        if not i_stamtavle:
            indledning += 1
            continue
        if art == "linje":
            luk_flok()
            linje, led, flok, aegteskab, post, i_overskrift = vaerdi, None, None, None, None, False
            continue
        if art == "led":
            luk_flok()
            led, flok, aegteskab, post, sidste_nr, i_overskrift = (
                vaerdi, None, None, None, 0, False)
            if led is None or linje is None:
                ulaeste.append(i)
            continue
        if art == "flok":
            luk_flok()
            tom_flok = i
            flok, aegteskab, post, sidste_nr, i_overskrift = vaerdi, None, None, 0, False
            if led is None:
                ulaeste.append(i)
            continue
        if ny_form and linje is not None and led is None:
            if art == "navn":                           # stamfaderen kan stå uden »Første Slægtled.« over sig
                led = 1
            else:
                kontekst += 1
                if art in ("nummer", "aegteskab"):      # en nummereret person uden slægtled over sig må ikke forsvinde i stilhed
                    ulaeste.append(i)
                continue
        if ny_form and art == "fed" and post is not None and not i_overskrift:
            art = "tekst"                               # fed skrift midt i en post; gennemses som mulig poststart
            mulige.append(i)
        if art == "fed":
            if led is None or (post is not None and not i_overskrift):
                ulaeste.append(i)
            i_overskrift = True
            continue
        if art == "fortsat":
            continue
        if art == "aegteskab":
            aegteskab, i_overskrift = vaerdi, False
            if led is None:
                ulaeste.append(i)
            continue
        if art == "nummer":
            (nr, indhold), i_overskrift = vaerdi, False
            if ny_form and led is not None and nr not in (sidste_nr, sidste_nr + 1):
                nummerspring.append(i)                  # trykfejl i nummereringen; låses i facit
            elif led is None or nr not in (sidste_nr, sidste_nr + 1) or nr == 0:
                ulaeste.append(i)
            sidste_nr, tom_flok = nr, None
            post = ny(nr, i, indhold)
            continue
        if post is None and led is not None and art == "navn":
            i_overskrift, tom_flok = False, None
            post = ny(None, i, l)
            continue
        if _LIGNER_POST.match(l):
            mulige.append(i)
        if post is not None:
            post["_l"].append(l)
            post["linjenumre"][1] = i
            if post["pdfsider"][-1] != pdf:
                post["pdfsider"].append(pdf)
        elif linje is not None and led is None:
            kontekst += 1                               # linjens egen betegnelse eller henvisning
            if _KRYDSHENVISNING.search(l):
                kryds.append(f"linje {linje}")
        else:
            ulaeste.append(i)
    luk_flok()
    _afslut(poster, sider)
    kryds += [p["adresse"] for p in poster if _KRYDSHENVISNING.search(p["tekst"])]
    rapport = _slaegtskab(poster, rettelser)
    if ny_form:
        rapport["nummerspring"] = nummerspring
        for p in poster:
            m = _VIDEREFOERT.search(p["tekst"])
            p["viderefoert_i"] = m.group(1) if m else None
        rapport["viderefoerte"] = {p["adresse"]: p["viderefoert_i"] for p in poster if p["viderefoert_i"]}
    rapport.update(
        poster=len(poster), unummererede=sum(p["nr"] is None for p in poster),
        pr_linje=dict(sorted(Counter(str(p["linje"]) for p in poster).items())),
        floks=len({_flok(p) for p in poster}), indledningslinjer=indledning, kontekstlinjer=kontekst,
        ulaeste_linjer=len(ulaeste), mulige_poststarter=mulige, krydshenvisninger=kryds,
        planchesider=[s for s, trykt in sider.items() if trykt is None],
        kun_doedskors=[p["adresse"] for p in poster if p["liv"]["kun_doedskors"]],
        dubletter=[p["adresse"].rsplit("/", 1)[0] for p in poster if p["adresse"].endswith("/2")],
        livsstatus=dict(sorted(Counter(p["liv"]["status"] for p in poster).items())),
        kilde_sha256=hashlib.sha256(tekst.encode("utf-8")).hexdigest())
    return {"poster": poster, "ulaeste": ulaeste, "rapport": rapport}


def _flok(p: dict) -> tuple:
    return p["linje"], p["slaegtled"], p["flok"]


def _afslut(poster: list[dict], sider: dict[int, str | None]) -> None:
    set_foer: Counter = Counter()
    for p in poster:
        p["tekst"] = saml(p.pop("_l"))
        p["sider"] = [sider[s] for s in p["pdfsider"]]
        base = f"{p['linje']}.{p['slaegtled']}.{p['flok'] or '-'}.{p['nr'] or 'U'}"
        set_foer[base] += 1
        p["adresse"] = base if set_foer[base] == 1 else f"{base}/{set_foer[base]}"
        p["liv"] = livsstatus(p["tekst"])


def _slaegtskab(poster: list[dict], rettelser: dict | None = None) -> dict:
    """Sæt `foraelder` efter bogens henvisninger og meld alt, der ikke går op."""
    floks = {_flok(p) for p in poster}
    peger: dict[tuple, list[str]] = {f: [] for f in floks}
    uden_flok = []
    for p in poster:
        for m in _HENVISNING.finditer(p["tekst"]):
            led = ordinal_to_int(m.group(1)) if m.group(1) else (p["slaegtled"] or 0) + 1
            maal = (p["linje"], led, m.group(2))
            if maal in peger and led == (p["slaegtled"] or 0) + 1:
                peger[maal].append(p["adresse"])
            else:
                uden_flok.append(p["adresse"])
    rettelser = rettelser or {}
    rettet = rettelser.get("foraeldre", {})
    navne = {f"{a}.{b}.{c or '-'}": (a, b, c) for a, b, c in floks}
    adresser = {p["adresse"] for p in poster}
    ukendte = sorted((rettet.keys() - navne.keys()) | (set(rettet.values()) - adresser)
                     | (set(rettelser.get("uden_flok", [])) - set(uden_flok)))
    if ukendte:                                         # en rettelse, der intet retter, er en fejl
        raise ValueError(f"RETTELSE_UDEN_MAAL {ukendte}")
    for navn, adresse in rettet.items():
        for liste in peger.values():
            liste[:] = [a for a in liste if a != adresse]
    for navn, adresse in rettet.items():
        peger[navne[navn]] = [adresse]
    uden_flok = [a for a in uden_flok if a not in rettet.values() and a not in rettelser.get("uden_flok", [])]
    for p in poster:
        kandidater = peger[_flok(p)]
        p["foraelder"] = kandidater[0] if len(kandidater) == 1 else None
    return {"floks_uden_foraelder": sorted(f"{a}.{b}.{c or '-'}" for a, b, c in floks
                                            if b != 1 and len(peger[(a, b, c)]) != 1),
            "henvisninger_uden_flok": uden_flok}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("kilde", type=Path)
    ap.add_argument("--ud", type=Path, help="poster som JSON (persondata: kun i en gitignoreret mappe)")
    ap.add_argument("--facit", type=Path, help="låste tal; enhver forskel giver exit 1")
    ap.add_argument("--form", choices=sorted(FORMER), default="klassisk", help="bogens opsætning (standard: klassisk)")
    ap.add_argument("--rettelser", type=Path, help="trykfejl i bogens henvisninger, kun som adresser")
    a = ap.parse_args(argv)
    r = segmenter(a.kilde.read_text(encoding="utf-8"), a.form,
                  json.loads(a.rettelser.read_text(encoding="utf-8")) if a.rettelser else None)
    print(json.dumps(r["rapport"], ensure_ascii=False, indent=1))
    if a.ud:
        write_private_replace(a.ud, json.dumps(r["poster"], ensure_ascii=False, indent=1) + "\n")
    fejl = len(r["ulaeste"]) + len(r["rapport"]["floks_uden_foraelder"]) + len(r["rapport"]["henvisninger_uden_flok"])
    if not r["poster"]:                                 # ingen genkendt begyndelse må ikke ligne et godt resultat
        print("INGEN_POSTER", file=sys.stderr)
        fejl += 1
    if fejl:
        print(f"STRUKTUR_ULAEST linjer={r['ulaeste']}", file=sys.stderr)
    for felt in ("mulige_poststarter", "kun_doedskors", "nummerspring"):
        if r["rapport"].get(felt) and not a.facit:          # skal læses igennem og låses
            print(f"{felt.upper()} {r['rapport'][felt]}", file=sys.stderr)
            fejl += 1
    if a.facit:
        facit = json.loads(a.facit.read_text(encoding="utf-8"))
        afviger = sorted(k for k in facit.keys() | r["rapport"].keys() if facit.get(k) != r["rapport"].get(k))
        if afviger:
            print(f"FACIT_AFVIGER felter={afviger}", file=sys.stderr)
            fejl += 1
    return 1 if fejl else 0


if __name__ == "__main__":
    sys.exit(main())

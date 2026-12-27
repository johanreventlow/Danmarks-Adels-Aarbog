"""#883, tillægskernens opgave 2: er en tekst kun en dato?

Python-udgaven af `private.er_kun_dato(text)` i schema.sql. De to skal svare ens, så arket og databasen aldrig er
uenige; grammatikken er beskrevet ved SQL-funktionen, og eksemplerne i tests/fixtures/kun-dato.json prøver begge.
Ændres den ene, skal den anden ændres med.

To forskelle på Pythons og PostgreSQL's udtryk er vigtige her:
- `re.ASCII`: kun a-z kan skrives med stort eller småt (ellers gælder `ſ` som s og Kelvin-tegnet som k). `øØ` står
  derfor som en klasse, og cifre skrives `[0-9]`.
- `fullmatch` og `\\Z`: Pythons `$` godtager et afsluttende linjeskift.
"""
from __future__ import annotations

import re

__all__ = ["er_kun_dato"]

# Delene står i samme orden og med samme navne som i SQL-funktionen.
_PAR = "(?:(?:gift(?: [1-9][°º])?|viet|skilt) )?"
_DAG = "(?:0?[1-9]|[12][0-9]|3[01])"
_NR = "(?:0?[1-9]|1[0-2])"
_AAR = "(?:1[0-9]{3}|20[0-9]{2}|[1-9][0-9]{2})"
_MAANED = ("(?:januar|februar|marts|april|maj|juni|juli|august|september|oktober|november|december"
           "|(?:jan|febr?|mar|apr|jun|jul|aug|sep(?:t(?:br)?)?|okt(?:br)?|nov(?:br)?|dec(?:br)?)[.]?)")
_DAGE = _DAG + "(?:[.]? ?[-–] ?" + _DAG + "|[.]? ?[(]" + _DAG + "[.]?[?]?[)])?"
_DATO = ("(?:(?:(?:den )?(?:" + _DAGE + "[.]? " + _MAANED + " |" + _DAG + "(?:/" + _NR + " |[.]" + _NR + "[.]))|"
         + _MAANED + " )?" + _AAR + "(?: ?[?]| ?[(][?][)])?)")
_AAR4 = "(?:1[0-9]{3}|20[0-9]{2})"
_ISO = _AAR4 + "-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12][0-9]|3[01])"

_FLAG = re.ASCII | re.IGNORECASE
# Én dato: rammer næsten alt.
_ENKELT = re.compile(_PAR + "(?:(?:ca[.]?|o[.]|omkr[.]|omkring|f[øØ]r|efter|senest) )?(?:" + _DATO + "|" + _ISO + ")",
                     _FLAG)
# To datoer eller år: her skal årene også passe sammen.
_SPAND = re.compile(_PAR + "(?:" + _DATO + " ?[-–] ?" + _DATO + "|mellem " + _DATO + " og " + _DATO
                    + "|mellem " + _DAG + "[.]? og " + _DAG + "[.]? " + _MAANED + " " + _AAR
                    + "|" + _AAR + "/(?:[0-9]{2}|" + _AAR + ")|" + _AAR4 + " ?[-–] ?[0-9]{2})", _FLAG)


def er_kun_dato(tekst: str | None) -> bool:
    """Samme svar som `private.er_kun_dato`. Teksten trimmes og normaliseres aldrig."""
    if tekst is None or len(tekst) > 60:
        return False
    if _ENKELT.fullmatch(tekst):
        return True
    if not _SPAND.fullmatch(tekst):
        return False
    if re.search("[0-9]{3}/", tekst):  # år/år: det andet år er det næste
        naeste = str(int(re.search("([0-9]{3,4})/", tekst)[1]) + 1)
        andet = tekst.split("/")[1]
        return naeste[-(2 if len(andet) == 2 else 4):] == andet
    if re.search(r"[0-9]{4} ?[-–] ?[0-9]{2}\Z", tekst):  # 1670-75
        return int(tekst[-2:]) > int(re.search("[0-9]{2}([0-9]{2}) ?[-–]", tekst)[1])
    sidste = int(re.search(r"([0-9]{3,4})[^0-9]*\Z", tekst)[1])
    return 0 <= sidste - int(re.search("[0-9]{3,4}", tekst)[0]) <= 100

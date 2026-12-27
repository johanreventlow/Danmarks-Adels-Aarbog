"""Python-tvillinger af databasens regler for stamtavler i de ældre årbøgers form.

SQL-siden er afsnittene klassisk-import-regler og klassisk-import-boern i `schema.sql`; `tests/fixtures/klassiske-regler.json` og
`tests/fixtures/doedsregel-v2.json` læses af begge sider, så de ikke kan glide fra hinanden.  Reglerne vælges i profilen;
de almindelige regler i `build_import_manifest.py` er uændrede.
"""
from __future__ import annotations

import re

from build_import_manifest import _grundlag_krav, _heltal, _navn_har_titel, _sha, barn_familie_ordinal, doedsgrundlag
from segment_flok import FORBEHOLD_EFTER, TVIVL_ORD, _UDSAGNSORD, inderste_parenteser, sen_foedsel, sikkert_aar, uden_klammer, uden_parenteser

_LED = ("første", "andet", "tredje", "fjerde", "femte", "sjette", "syvende", "ottende", "niende", "tiende", "ellevte", "tolvte",
        "trettende", "fjortende", "femtende", "sekstende", "syttende", "attende", "nittende", "tyvende")
_KOEN = {"sønner": "mand", "søn": "mand", "døtre": "kvinde", "datter": "kvinde"}
_B = "[A-Za-zÀ-ÖØ-öø-ÿ]"
_BARNEREF = re.compile(rf"([Bb]ørn|[Ss]ønner|[Dd]øtre|[Ss]øn|[Dd]atter)( ?\(\?\)|\?)?:"
                       rf"(?: *({_B}+) [Ss]lægte?led(?: +([IVX]+))?( ?\(\?\)|\?)?| *([0-9]{{1,3}})(?: *[-‑–—] *([0-9]{{1,3}}))?)?\.?")
#: Adelstitler, som databasens titelliste ikke kender i den gamle stavemåde.
GAMLE_ADELSTITLER = frozenset({"comtesse", "friin", "freiin", "freiherr"})
#: Med et af dem er resten et sted eller et fyrstenavn, der ikke kan deles.
_IKKE_DELES = frozenset({"til", "og", "af", "prins", "prinsesse", "hertug", "hertuginde"})
_NAVNEORD, _STORT = re.compile(rf"{_B}[A-Za-zÀ-ÖØ-öø-ÿ'’-]*\.?"), re.compile("[A-ZÀ-ÖØ-Þ]")
_PARENTES = re.compile(r"\([^()]*\)")
_NUMMER = r"(?: *[°º]|\. *gang(?![a-zæøåé]))"
_VIELSE = re.compile(
    r"(?<![a-zæøåé0-9])(?:(?:gift(?![a-zæøåé])|viet(?![a-zæøåé])|g\. *(?=m\.|med(?![a-zæøåé])|sst(?![a-zæøåé])|i |[0-9]))"
    rf"(?: *[1-9]{_NUMMER})?|[2-9]{_NUMMER})")
_BOGENS_NUMMER = re.compile(rf" *(?:[0-9]{{4}} +)?(?:(?:g\.|gift|viet) *)?([1-9][0-9]?){_NUMMER}")
_OVERSKRIFT = re.compile(rf"(?:[Bb]ørn +)?[Aa]f (?:({_B}+|[1-9])\.? +)?[ÆæÄä]gteskab(?: +(?:med|m\.) *([^:]+))? *[:.]?")
#: Resten af navnet må stå imellem (»til Prøvegaard«, »von Prøve«), men ikke en ny person.
FOEDT_FOERST = (r"^(?:[ ¤]+(?:til|paa|på|af|von|v[.]|de|van) (?![^,;†]*(?:[Dd]atter|[Ss]øn|[Ss]øster|[Bb]ro[dr]|[Ee]nke|[Gg]ift|gteskab|[Ff]ader|[Mm]oder|[Ff]orældre"
                r"|[Mm]yndling| (?:og|med|m[.]) ))[^,;†]*(?=,))?(?:[ ,¤]*,)? *f[.]([^†;,]*)(?:,([^†;]*))?(.*)$")
#: Et årstal mere kan være en rettelse, undtagen efter et udsagnsord (»f. 1596, levede 1625«).
AAR_MERE = rf"(?:^|,)(?! *{_UDSAGNSORD}(?![a-zæøå]))[^,]*[0-9]{{4}}"
_NUMMER_FOER = re.compile(rf"(?<![0-9])([1-9][0-9]?){_NUMMER}")
_FOEDT_HVER = re.compile(r"(?<![A-Za-zÀ-ÖØ-öø-ÿ0-9])(?:f[.]|[Ff]ødt)")
_ORDSKEL = re.compile(r"[ .,:;()-]+")


def _mellemrum(tekst: str) -> str:
    return tekst.replace("\u00a0", " ").replace("\u202f", " ")


def barneref_flok(raw: str | None) -> dict | None:
    """»Børn: Sjette Slægtled II«: en henvisning til en hel flok.  Antallet står ikke i bogen og er None, aldrig et optalt tal.  Et nøgent
    »Børn:« er næste slægtled uden floknummer (led og flok er None), og »Børn: 1—4.« det samme med bogens numre."""
    m = _BARNEREF.fullmatch(_mellemrum(raw or "").replace("\n", " ").strip(" "))
    if not m or m[3] and m[3].lower() not in _LED or m[7] and int(m[7]) < int(m[6]):
        return None
    return {"form": "flok", "count": None, "sex": _KOEN.get(m[1].lower()), "uncertain": bool(m[2] or m[5]),
            "gen_local": _LED.index(m[3].lower()) + 1 if m[3] else None, "gen_through": None, "section": m[4],
            "nr_from": int(m[6]) if m[6] else None, "nr_to": int(m[7] or m[6]) if m[6] else None}


def navn_uden_titel(navn: str) -> str | None:
    """»Else Baronesse von Prøve« -> »Else von Prøve«: præcis ét titelord med et navn før og efter.  Ellers None, også ved steder
    og fyrstenavne.  Mentionen i databasen er stadig bogens ordrette tekst."""
    ord_ = navn.split(" ")
    if any(not _NAVNEORD.fullmatch(o) or o.lower() in _IKKE_DELES for o in ord_):
        return None
    titler = [i for i, o in enumerate(ord_) if _navn_har_titel(o) or o.lower() in GAMLE_ADELSTITLER]
    if len(titler) != 1:
        return None
    i = titler[0]
    if i in (0, len(ord_) - 1) or re.search(rf"[^{_B[1:-1]}]", ord_[i]) or not all(_STORT.match(ord_[j]) for j in (0, i - 1, -1)):
        return None
    return " ".join(ord_[:i] + ord_[i + 1:])


def aegteskab_markoerer(tekst: str | None) -> int:
    """Antal vielser i en klausul, uden for parenteser; en parentes kan være delt over to klausuler."""
    t = _mellemrum((tekst or "").lower())
    for _ in range(5):
        ny = _PARENTES.sub(" ", t)
        if ny == t:
            break
        t = ny
    t = t.rsplit(")", 1)[-1].split("(", 1)[0]
    return len(_VIELSE.findall(t))


def book_ordinal(raw: str | None) -> int | None:
    m = _BOGENS_NUMMER.match(_mellemrum((raw or "").lower()))
    return int(m[1]) if m else None


def vielse_nummer(foer: str, raw: str) -> int | None:
    """Bogens nummer på en vielse, når modellens citat kun er navnet: det sidste nummer i klausulen foran citatet, efter det seneste semikolon
    og uden for parenteser (»… m. A. B.; 2° 1870 m. [C. D.]«)."""
    if (nummer := book_ordinal(raw)) is not None:
        return nummer
    t = _mellemrum(foer.lower())
    for _ in range(5):
        t = _PARENTES.sub(" ", t)
    fund = [] if "(" in t else _NUMMER_FOER.findall(t.rsplit(";", 1)[-1])
    return int(fund[-1]) if fund else None


def i_aaben_parentes(foer: str) -> bool:
    """Slutter teksten inde i en parentes?  Navnet efter den er så en andens ægtefælle (»Gift m. A. B. (g. 2° m. C. D.)«)."""
    return uden_parenteser(foer)[1]


def aegtefaelle_foedselsaar(tekst: str) -> str | None:
    """Ægtefællens fødselsår i klausulens tekst efter navnet, eller None.

    Året er bevis for, at ægtefællen er død, så det må aldrig være en andens: »f.« skal følge lige efter navnet, når parenteser er taget ud,
    teksten må kun have ét »f.« eller »født«, og året skal være sikkert.  Modellen gengiver kun navnet; serveren læser selv året igen, før den tager imod det."""
    t = re.sub(r"[ \t\n\r]", " ", _mellemrum(tekst))
    for _ in range(5):                                  # indefra: et muligt forbehold bliver til ¤, andet til mellemrum
        t = inderste_parenteser(t)
    t = uden_klammer(t)
    m = re.match(FOEDT_FOERST, t, re.S)
    if not m or re.search("[()]", t) or len(_FOEDT_HVER.findall(t)) != 1 or re.search(AAR_MERE, m[2] or "") \
            or re.search(FORBEHOLD_EFTER, m[2] or "") or re.search(TVIVL_ORD, tekst):
        return None
    aar = sikkert_aar(m[1])
    # Også i en parentes: »f. 1896; (født 1926)«.  Et fødselsår efter grænsen gør det læste usikkert, hvem det end står om.
    return str(aar) if aar and aar < 2000 and not sen_foedsel(tekst) else None


def aegteskabsoverskrift(tekst: str) -> dict:
    """Bogens overskrift over en børneflok: {nummer, navn}.  Uden læseligt nummer er også navnet None."""
    m = _OVERSKRIFT.fullmatch(_mellemrum(tekst).strip(" "))
    ord_ = m[1].lower() if m and m[1] else ""
    nummer = int(ord_) if ord_.isdigit() else _LED.index(ord_) + 1 if ord_ in _LED[:9] else None
    return {"nummer": nummer, "navn": (m[2] or "").strip(" ") or None if nummer else None}


def barn_ordinal(aegteskaber: list[dict], nummer: int | None, navn: str | None) -> int:
    """Vielsen, overskriften over barnet peger på; 0 er en familie uden den anden forælder.

    `aegteskaber` er forælderens ikke-afviste vielser: {ordinal, valg, bogens_nummer, navn, overset}.  `overset`: posten har flere
    vielser, end der er læst, så den eneste kendte er kun nr. 1, når overskriften også nævner hendes navn."""
    if nummer is None:
        return barn_familie_ordinal(aegteskaber)
    numre = [a.get("bogens_nummer") for a in aegteskaber]
    ord_ = [o for o in _ORDSKEL.split((navn or "").lower()) if len(o) >= 3]
    foerste = nummer == 1 and numre.count(None) == 1 and (2 in numre or len(numre) == 1 and bool(ord_ or not aegteskaber[0].get("overset")))
    fund = [a for a in aegteskaber if (a.get("bogens_nummer") == nummer or (foerste and a.get("bogens_nummer") is None))
            and (not ord_ or ord_[-1] in _ORDSKEL.split((a.get("navn") or "").lower()))]
    return fund[0]["ordinal"] if len(fund) == 1 and fund[0]["valg"] == "familie" else 0


def doedsgrundlag_v2(persona_key: str, aarstal: list[int], foedselsaar: list[int], doedsfaktum: bool, graense: int, *,
                     aarstal_uafklaret: list[int] = (), foedselsaar_uafklaret: list[int] = (), vielse_senest: int | None = None) -> dict:
    """Dødsregel 2: et bekræftet dødsfaktum; eller et afklaret fødselsår senest grænsen, intet senere fødselsår og intet årstal mere
    end 105 år efter det tidligste (så er et af dem fejllæst, og et menneske skal se posten); eller en vielse
    senest grænsen, når intet fødselsår er kendt; eller regel 1.

    `doedsfaktum` er kun sandt, når oplysningen er bekræftet (krydstjek eller et menneske).  Hash'en dækker fødselsårene og
    regelversionen, så et kort fra regel 1 aldrig gælder her."""
    _grundlag_krav(all(_heltal(a) and 1000 <= a <= 2099 for a in foedselsaar) and set(foedselsaar_uafklaret) <= set(foedselsaar),
                   "foedselsaar er ugyldige")
    v1 = doedsgrundlag(persona_key, aarstal, doedsfaktum, graense, aarstal_uafklaret)
    f, u = sorted(set(foedselsaar)), sorted(set(foedselsaar_uafklaret))
    grund = {k: v for k, v in v1.items() if k not in ("regel_opfyldt", "sha256")} | {"foedselsaar": f, "regel": 2}
    if u:
        grund["foedselsaar_uafklaret"] = u
    if vielse_senest is not None:
        _grundlag_krav(_heltal(vielse_senest) and not f, "vielse_senest gælder kun uden et fødselsår")
        grund["vielse_senest"] = vielse_senest
    opfyldt = doedsfaktum or v1["regel_opfyldt"] or (vielse_senest is not None and vielse_senest <= graense) or (
        len(f) > len(u) and all(a <= graense for a in f) and all(a <= f[0] + 105 for a in v1["aarstal"]))
    return {**grund, "regel_opfyldt": opfyldt, "sha256": _sha(grund)}

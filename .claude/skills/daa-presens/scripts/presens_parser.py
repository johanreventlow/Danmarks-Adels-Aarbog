#!/usr/bin/env python3
"""Tør opdeling af en præsensliste i poster, familiebånd og felter. Ingen model, ingen database.

  presens_parser.py verificeret.txt --udgave daa:2012-14 [--ud poster.json] [--rettelser rettelser.json]

Input er den verificerede læsning med markeringer (`daa-extract/scripts/ocr_laesning_brief.md` og
`references/laesning-tillaeg.md`): `**…**` overskrift, `{k:}` kursiv (afdød), `{sp:}`/`{spk:}` kapitæler (kaldenavn).

Tre ting, som listens form gør nødvendige:

* **Overskrifter er relative.** »SØSTRE« og »FARFARS FARBROR« er set fra grenens overhoved, som skifter mellem
  udgaverne.  Overskriften gemmes som trykt, og `slaegtskab` siger, hvor mange led op fælles stamfar er.
* **Numre er adresser, ikke identitet.**  Et barns forælder findes af bogens »Børn:« og nummerstilen, og hvert
  nummer skal følge det forrige.  Passer det ikke, står posten i `afvigelser`; der gættes ikke.
* **En fejl i bogen kan rettes, men kun synligt.**  `--rettelser` peger på en post og angiver den rigtige forælder;
  den trykte placering bevares i `trykt_placering`.

Fail-closed: en linje, ingen regel genkender, er ulæst, og ulæste linjer eller afvigelser giver exit 1.  Stdout er kun
antal og adresser, aldrig bogtekst; `--ud` skrives privat (0600), fordi listen handler om nulevende (invariant 8).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "daa-extract" / "scripts"))
from private_io import write_private_replace  # noqa: E402

MAANEDER = {m: i + 1 for i, ms in enumerate([
    ("jan", "januar"), ("febr", "feb", "februar"), ("marts", "mar"), ("april", "apr"), ("maj",), ("juni", "jun"),
    ("juli", "jul"), ("aug", "august"), ("sept", "sep", "september"), ("okt", "oktober"), ("nov", "november"),
    ("dec", "december")]) for m in ms}
_MD = "|".join(sorted(MAANEDER, key=len, reverse=True))
TITEL = (r"(?:[Ll]ens)?(?:[Gg]revinde|[Gg]reve|[Bb]aronesse|[Bb]aron)|[Kk]omtesse|[Ff]riherreinde|[Ff]riherre"
         r"|[Pp]rinsesse|[Pp]rins|Prinz|Graf|Gräfin")
KVINDE = re.compile(r"grevinde|komtesse|baronesse|friherreinde|prinsesse|gräfin", re.I)
MAND = re.compile(r"greve|baron(?!esse)|friherre(?!inde)|prins(?!esse)|prinz|graf", re.I)

_MARK = re.compile(r"\{(k|spk|sp):([^{}]*)\}")
_OVERSKRIFT = re.compile(r"^\*\*(.+?)\*\*$")
_KULD = re.compile(r"^af\s*(\d+\.|første|andet|tredje|fjerde)\s*ægteskab\s*:$", re.I)
#: »af faderens 2. ægteskab m. …:« – halvsøskende; teksten kan gå over flere linjer
_FADERENS = re.compile(r"^af faderens\s*(\d)\.\s*ægteskab\b")
_KULDTAL = {"første": 1, "andet": 2, "tredje": 3, "fjerde": 4}
_NUMMER = re.compile(
    r"^(?P<m>\((?:(?P<p>\d{1,2})\)?|(?P<pb>[a-z])(?=\s))|(?P<tal>\d{1,2})(?P<ts>[.)])|(?P<bog>[a-z])(?P<bs>[.)]))\s*"
    rf"(?=\S)(?!\d|(?:{_MD})\b)")
_BOERN = re.compile(r"(?:^|(?<=[\s.\]]))(Børn|Sønner|Døtre|Søn|Datter)\s*:\s*$")
_LINJE = re.compile(r"^(?:([IVX]+|\d+)\.?\s*LIN[JI]E|(DEN (?:ÆLDRE|YNGRE|\w+) LIN[JI]E)(?:\s*\(.*\))?)$", re.I)
_GREN = re.compile(r"^(\d+)\.\s*GREN$", re.I)
_FOEDT = re.compile(r"(?:(?<=[,\s])|^)f\.(?=\s*(?:\d|\.\.\.))")
_LOES = re.compile(rf"^(?:{TITEL})\s+[A-ZÆØÅ]")

#: Slægtskabsord → antal led op til den fælles stamfar og leddets art.  »far« = 1 led op, »farfar« = 2 …
_GRUND = {
    "enke": (0, "enke"), "mor": (1, "mor"), "stedmor": (1, "stedmor"), "far": (1, "far"),
    "søster": (1, "søskende"), "søstre": (1, "søskende"), "bror": (1, "søskende"),
    "brødre": (1, "søskende"), "søskende": (1, "søskende"), "halvsøster": (1, "halvsøskende"),
    "halvsøstre": (1, "halvsøskende"), "halvbror": (1, "halvsøskende"), "halvbrødre": (1, "halvsøskende"),
    "halvsøskende": (1, "halvsøskende"),
    "farbror": (2, "søskende"), "farbrødre": (2, "søskende"),
    "faster": (2, "søskende"), "fastre": (2, "søskende"), "farsøster": (2, "søskende"),
    "farsøstre": (2, "søskende"), "farsøskende": (2, "søskende"), "farmor": (2, "mor"), "farfar": (2, "far"),
}


class ParserFejl(Exception):
    """Fejlkode som streng, fx `RETTELSE_UKENDT_POST`."""


# ---------------------------------------------------------------- markeringer

def afmarkér(tekst: str) -> tuple[str, str]:
    """Ren tekst og en lige så lang streng med skrifttype pr. tegn: ` ` almindelig, `k` kursiv, `s` kapitæler,
    `S` kapitæler i kursiv."""
    ud, stil, pos = [], [], 0
    for m in _MARK.finditer(tekst):
        ud.append(tekst[pos:m.start()])
        stil.append(" " * (m.start() - pos))
        ud.append(m[2])
        stil.append({"k": "k", "sp": "s", "spk": "S"}[m[1]] * len(m[2]))
        pos = m.end()
    ud.append(tekst[pos:])
    stil.append(" " * (len(tekst) - pos))
    ren = "".join(ud)
    if "{" in ren or "}" in ren:
        raise ParserFejl("MARKERING_UGYLDIG")
    return ren, "".join(stil)


def saml(linjer: list[tuple[str, str]]) -> tuple[str, str]:
    """Trykte linjer til løbende tekst.  Bindestreg ved linjeslut fjernes kun, når ordet fortsætter med lille."""
    t, s = "", ""
    for ren, stil in linjer:
        if t.endswith("-") and not t.endswith(" -") and ren[:1].islower():
            t, s = t[:-1], s[:-1]
        elif t and not t.endswith("-"):
            t, s = t + " ", s + (stil[:1] if stil[:1] == s[-1:] else " ")
        t, s = t + ren, s + stil
    return t, s


# ---------------------------------------------------------------- slægtskab

def _nutid(ord_: str) -> str:
    """Ældre udgavers former: »farfaders« → »farfars«, »moder« → »mor«, »broder« → »bror«."""
    return re.sub(r"broder", "bror", re.sub(r"moder", "mor", re.sub(r"fader", "far", ord_)))


def slaegtskab(overskrift: str) -> dict | None:
    """»FARFARS FARBROR« → {'led_op': 4, 'art': 'søskende'}: afsnittets personer er børn af overhovedets
    forfader fire led op.  None, hvis overskriften ikke er et kendt slægtskab."""
    ord_ = _nutid(overskrift.lower()).replace("-", " ").split()
    if not ord_:
        return None
    op = 0
    for o in ord_[:-1]:
        if not o.endswith("s"):
            return None
        led = re.fullmatch(r"(?:far)+", o[:-1])
        if not led:
            return None
        op += len(o[:-1]) // 3
    sidste = ord_[-1]
    if sidste in _GRUND:
        n, art = _GRUND[sidste]
        return {"led_op": op + n, "art": art}
    if re.fullmatch(r"(?:far)+", sidste):
        return {"led_op": op + len(sidste) // 3, "art": "far"}
    m = re.fullmatch(r"((?:far)+)(søster|søstre|bror|brødre|søskende|mor)", sidste)
    if m:
        n, art = _GRUND[m[2]]
        return {"led_op": op + len(m[1]) // 3 + n, "art": art}
    return None


# ---------------------------------------------------------------- felter

_DATO = re.compile(rf"^(?:(?P<d>\d{{1,2}})\.?\s*(?=[a-z]))?(?:(?P<m>{_MD})\.?\s+)?(?P<y>1\d{{3}}|20\d{{2}})\b")


def laes_dato(raa: str) -> dict:
    """Bogens dato med grænser.  Uden sikkert årstal er grænserne tomme; den trykte tekst står altid i `raa`."""
    s = raa.strip()
    m = _DATO.match(s.lower())
    if not m or (m["d"] and not m["m"]):
        return {"raa": s, "min": None, "max": None}
    y = int(m["y"])
    if not m["m"]:
        return {"raa": s, "min": f"{y}-01-01", "max": f"{y}-12-31"}
    mo = MAANEDER[m["m"]]
    dage = [31, 29 if y % 4 == 0 and (y % 100 or y % 400 == 0) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mo - 1]
    if not m["d"]:
        return {"raa": s, "min": f"{y}-{mo:02d}-01", "max": f"{y}-{mo:02d}-{dage}"}
    d = int(m["d"])
    if not 1 <= d <= dage:
        return {"raa": s, "min": None, "max": None}
    return {"raa": s, "min": f"{y}-{mo:02d}-{d:02d}", "max": f"{y}-{mo:02d}-{d:02d}"}


def _dybde(t: str) -> list[int]:
    n, ud = 0, []
    for c in t:
        if c in "([":
            n += 1
        ud.append(n)
        if c in ")]":
            n = max(0, n - 1)
    return ud


def _del(t: str, moenster: str) -> list[int]:
    """Startpositioner for mønstret uden for parenteser."""
    d = _dybde(t)
    return [m.start() for m in re.finditer(moenster, t) if d[m.start()] == 0]


#: Forkortelser, hvis punktum hører til ordet og ikke slutter posten.
_FORKORT = re.compile(r"(?:^|[\s.(])(?:sst|K|Kr|sg|Kbh|Frbg|Chbg|A|m|H|D)\.$")


#: »cand.mag.«, »dr. phil.«, »Dr.ing.« beholder punktummet, »skovrider.« gør ikke
_TITELFORKORT = re.compile(r"(?:^|\s)(?:cand|dr|lic|mag|stud|af)\.?\s?[a-zæøå.]{2,8}\.$", re.I)
#: Led efter et stednavn, der hører til stedet: »i Prøveby, New York, U.S.A.«
_REGION = {"New Jersey", "New York", "California", "Calif", "CA", "Wash", "Connecticut", "U.S.A", "USA",
           "England", "Skotland", "Irland", "Tyskland",
           "Holsten", "Slesvig", "Mecklenburg", "Bayern", "Østrig", "Schweiz", "Frankrig", "Italien", "Spanien", "Portugal",
           "Belgien", "Holland", "Norge", "Sverige", "Finland", "Polen", "Rusland", "Canada", "Australien", "Argentina",
           "Brasilien", "Sydafrika", "Kenya", "Zimbabwe", "Seychellerne", "Texas", "Florida", "Nevada", "Ill", "Sussex",
           "Provincia Entre Ríos", "Wisc", "Thy", "Fyn", "Jylland", "Sjælland", "Lolland", "Falster", "Skåne"}


def _uden_slutpunktum(t: str) -> str:
    t = t.strip(" ,;")
    return t if _FORKORT.search(t) or _TITELFORKORT.search(t) else t.rstrip(" .,;")


def _begivenhed(t: str) -> dict:
    """»1. maj 1950 i Testby (Test K.)« → dato, sted og sogn."""
    t = t.strip(" ,;")
    if re.search(r"\)\s*\.$", t):
        t = t.rstrip(" .")
    if not re.fullmatch(r"\.+", t):
        t = _uden_slutpunktum(t)
    sogn = None
    # et stednavn kan ikke stå uden for parentesen efter sognet
    m = re.search(r"\(([^()]*)\)\s*$", t)
    if m:
        sogn, t = m[1].strip(), t[:m.start()].strip()
    m = re.search(r"(?:^|\s)(?:i|på|paa|ved)\s+(?=[A-ZÆØÅÖÜ])", t)
    # »sst.« er bogens henvisning til stedet i den foregående post
    n = re.search(r"\ssst\.?$", t)
    dato, sted = (t[:m.start()], t[m.end():]) if m else (t[:n.start()], "sst.") if n else (t, None)
    return {**laes_dato(dato), "sted": _uden_slutpunktum(sted) if sted else None, "sogn": sogn}


def _navn(t: str, stil: str) -> dict:
    ren = t.replace("°", "").strip(" ,.")
    kap = [(m.start(), m.group()) for m in re.finditer(r"[^\n]+", "".join(
        c if s in "sS" else "\n" for c, s in zip(t, stil))) if m.group().strip(" .°")]
    i_par = [x.strip(" .°") for i, x in kap if t[:i].endswith("(")]
    uden = [x.strip(" .°") for i, x in kap if not t[:i].endswith("(")]
    for x in i_par:
        ren = re.sub(rf"\s*\(\s*{re.escape(x)}\s*\)", "", ren)
    # »Erik Prøve (R¹*) (Hjv.F.T.)«: ordenstegn er ikke navne
    orden = re.findall(r"\(([^()]*[*.][^()]*)\)", ren)
    ren = re.sub(r"\s*\([^()]*[*.][^()]*\)", "", ren)
    titler = [m[1] for m in re.finditer(rf"(?<![\w-])({TITEL})(?![\w-])", ren)]
    if titler:
        ren = re.sub(rf"(?<![\w-]){titler[0]}(?![\w-])", "", ren, count=1)
    ren = re.sub(r"\s+", " ", ren).strip(" ,.")
    gods = None
    g = re.search(r"\s+til\s+(.+)$", ren)
    if g:
        gods, ren = g[1].strip(), ren[:g.start()].strip()
    return {"navn": ren or None, "kaldenavn": " ".join(uden or i_par) or None,
            "andet_kaldenavn": " ".join(i_par) if uden and i_par else None,
            "titel": titler[0] if titler else None, "til": gods, "ordener": orden}


def _partnerstilling(t: str, stil: str) -> tuple[int, bool]:
    """Hvor ægtefællens navn begynder, og om det er usikkert.  Stillingen står foran navnet: »læge, mag.scient. X Y«."""
    kap = next((i for i, s in enumerate(stil) if s in "sS" and t[i].isalpha()), None)
    if kap is None:
        slut = min([i for i in (t.find("("), t.find("*"), t.find("†")) if i >= 0], default=len(t))
        m = re.search(r"(?:^|\s)(?=[A-ZÆØÅÖÜ])", t[:slut])
        i = m.end() if m else 0
        return i, False
    foran = t[:kap].rstrip("( ")
    # fornavne lige foran kaldenavnet hører til navnet; er der flere ord med stort, kan det være en stilling
    m = re.search(rf"(?:(?<=\s)|^)(?:(?!(?:{TITEL})\b)[A-ZÆØÅÖÜ][\w-]*\s*)+$", foran)
    if not m:
        n = re.search(rf"(?:(?<=\s)|^)(?:{TITEL})\s*$", foran)
        return (n.start() if n else kap), False
    usikker = len(m.group().split()) > 1 or bool(re.match(r"[A-ZÆØÅÖÜ]", foran) and m.start() > 0)
    return m.start(), usikker


#: »og Eva Prøve«, »og komtesse Eva«
_OG_NAVN = rf"\sog\s+(?=(?:{TITEL})\s|[A-ZÆØÅ])"


def _og_navn(t: str, stil: str) -> list[int]:
    """Hvert »og« foran et navn; »og sygeplejerske {sp:Eva}« kendes på kapitælerne før næste komma."""
    navn = set(_del(t, _OG_NAVN))
    return [i for i in _del(t, r"\sog\.?\s") if i in navn
            or re.search("[sS]", stil[i:i + len(re.match(r"[^,*†]*", t[i:])[0])])]


#: ægtefællen i en vielse: »g. … m. X«, »m.X«, »med X«
_MED = r"(?<!\S)(?:m\.(?=\s|[A-ZÆØÅ])|med\s)"
_FORAELDRES_VIELSE = r"(?<![\w.])g\.(?=\s*\d)|;\s*\d°"
_FDATO = (r"(?:(?:ca|o|omkr|før|efter)\.?\s+)?(?:\d{1,2}\.\s*)?"
         r"(?:(?:jan|febr?|marts?|mar|apr(?:il)?|maj|juni?|juli?|aug|sept?|okt|nov|dec)\.?\s*)?\d{4}")
_FPARENTES_STED = r"\((?:b\.v\.|(?![MmGg]\.|[Mm]ed\s)[A-ZÆØÅ][\w .-]*\s(?:K|S|Sogn|Kirke|Amt)\.?)\)"
_FSTEDORD = rf"(?!(?:M\.?|Med|Dr\.?|{TITEL})\s)[A-ZÆØÅ][\w.'-]*"
_FSTED = rf"(?:sst\.?|(?:i|på|ved)\s+{_FSTEDORD}(?:\s(?:(?:i|på|ved|am|an|der|de|la)\s)?{_FSTEDORD})*)"
_FDATO_STED = rf"{_FDATO}(?:\s+{_FSTED})?(?:\s*{_FPARENTES_STED})*"
#: alt, der må stå mellem en forælders navn og hans eller hendes eget dødskors: fødslen og højst én vielse uden ægtefælle
_FOER_EGET_KORS = re.compile(rf"(?:[,\s]*\*\s*{_FDATO_STED})?(?:[,\s]*g\.\s*(?:\(b\.v\.\)\s*)?{_FDATO_STED})?[,\s]*")
#: selve korset: dato og sted, og derefter ikke en ægtefælle
_EGET_KORS = re.compile(rf"†\s*(?:{_FDATO_STED}|\.\.\.|…)?[\s.]*(?:$|g\.\s*\d|[,;](?!\s*(?:m\b|med\s+[A-ZÆØÅ]|og\b)))")
#: »læge, greve Ole Lund til Prøvegård«: stillinger uden stort begyndelsesbogstav og så ét navn
_ET_NAVN = re.compile(rf"(?:[^,A-ZÆØÅÖÜ;:&\d]+,)*\s*(?:[a-zæøåöü][\w.-]*\s+)*(?:[A-ZÆØÅÖÜ][\w.'-]*|\([^()]*\))"
                      rf"(?:\s+(?:født\s+)?(?:(?:{TITEL})\s+)?(?:(?:til|af|von|van|de|der|dem|zu|zum|zur)\s+)*(?:[A-ZÆØÅÖÜ][\w.'-]*|\([^()]*\)))*[\s,]*")
#: ord i navnet, der viser, at det handler om en anden eller om to
_ANDEN_PERSON = re.compile(r"(?<![\w.])(?:g|m|med|og|samt|gift|viet|enke\w*|skilt|manden?|hustru\w*|ægtefælle\w*|han|hun|søn|datter|søster|broder|bror|f\.:)(?!\w)", re.I)


def _eget_kors(t: str, stil: str) -> tuple[int | None, bool]:
    """(stedet, tvivl) for én forælders dødskors.

    En levende forælder må aldrig blive læst som død.  Derfor tæller korset kun, når alt foran det er genkendt som
    forælderens egne oplysninger; i alle andre tilfælde kan det være ægtefællens, og et menneske ser posten."""
    uden = re.sub(r"\((?:søn|datter) af [^()]*\)", lambda m: " " * len(m[0]), t)  # bedsteforældrene
    if "†" not in uden:
        return None, False
    d, k = _dybde(uden), uden.index("†")
    # »læge, greve Ole, * …«: alt før fødslen er stilling og navn; uden fødsel slutter navnet ved første komma
    navn = next((i for i in _del(uden[:k], r"\*")), None)
    if navn is None:
        navn = next(i for i, c in enumerate(uden) if d[i] == 0 and c == "," or i == k)
    egne = [x for x in re.split(r",\s*", uden[navn:k])]
    while (i := next((i for i, x in enumerate(egne) if i and x.strip(" .") in _REGION), None)) is not None:
        del egne[i]
    # »Ole til Prøvegård og Nygård« er to godser, »Ole til Prøvegård og Eva« er to personer
    hvem = re.sub(r"(\btil\s+[A-ZÆØÅ][\w-]*) og (?=[A-ZÆØÅ][\w-]*(?:g(?:aa|å)rd|holm|slot|hus|hoff?|skov|sted|feld)[\s,]*$)", r"\1 til ", uden[:navn])
    if uden.count("†") != 1 or "*" in uden[k:] or _ANDEN_PERSON.search(hvem) \
            or not _ET_NAVN.fullmatch(hvem) or not _EGET_KORS.match(uden, k) or not _FOER_EGET_KORS.fullmatch(", ".join(egne)) \
            or any(s in "sS" and d[i] == 0 for i, s in enumerate(stil[navn:k], navn)):
        return None, True
    return k, False


def _foraeldre(t: str, stil: str) -> list[dict]:
    """»søn af greve X, * …, † … og Y, * …, g. …« → op til to personer.  Kun overhovedets note har den form;
    ægtefællers »F.: læge A. B. og C. D.« har forkortede navne og bliver stående som tekst."""
    m = re.match(r"(?:søn|datter) af\s+", t)
    if not m:
        return []
    t, stil = t[m.end():], stil[m.end():]
    # et dødskors efter »og« er kun sikkert moderens, når hun har egen fødsel, eller faderen har sit eget kors
    skel = next((i for i in _og_navn(t, stil) if "*" in t[:i] and ("*" in t[i:] or "†" in t[:i] and "†" in t[i:])), None)
    dele = [(t, stil)] if skel is None else [(t[:skel], stil[:skel]), (t[skel + 4:], stil[skel + 4:])]
    ud = []
    for a, b in dele:
        k, tvivl = _eget_kors(a, b)
        g = _del(a, _FORAELDRES_VIELSE + r"|(?<![\w.])(?:g\.|gift\b|viet\b)")
        if g and (k is None or g[0] < k):  # »g. 2. nov. 1932, † 1998«: vielsen er ikke forælderens oplysning, men korset er
            a, b = a[:g[0]] + (a[k:] if k is not None else ""), b[:g[0]] + (b[k:] if k is not None else "")
        elif g:
            a, b = a[:g[0]], b[:g[0]]
        q = _person(a, b, partner=True)
        if k is None:
            q["doed"] = None
        q["afdoed"] = q["doed"] is not None
        q["foraeldre_kors_tvivl"] |= tvivl
        ud.append(q)
    return ud


def _tabt_foraelder(note: str, laest: list[dict]) -> bool:
    """»… og Eva Prøve« står i noten, men kun én person blev læst: den andens data kan være landet på den første."""
    if len(laest) != 1:
        return False
    uden_ordener = re.sub(r"\([^()]*\)", "", note)
    if max(uden_ordener.count("*"), uden_ordener.count("†")) > 1:
        return True
    # »til Prøvegård og Nygård« er to godser
    return any(not re.search(r"\btil\s+[A-ZÆØÅ][\w-]*$", note[:i]) for i in _del(note, _OG_NAVN))


_ENKE = re.compile(r"(?:enkemand|enke)\b\s*(?:fra\s+)?(.*)")


def navnloes_aegtefaelle(p: dict, a: dict) -> dict | None:
    """»g. 1. maj 1950, enke 2. juni 1990«: ægtefællen er ikke nævnt, men hans død er en oplysning om ham.  Kun noten ved
    selve vielsen tæller; den må aldrig gøre en anden ægtefælle død (se ENKENOTE_USIKKER)."""
    if a["partner"] or not a.get("enke_raa"):
        return None
    hvornaar = _ENKE.match(a["enke_raa"])[1]
    return {"navn": None, "kaldenavn": None, "andet_kaldenavn": None, "titel": None, "til": None, "ordener": [],
            "foedenavn": None, "stilling_foran": None, "navn_usikkert": False, "oevrigt": [], "foedsel": None,
            "doed": _begivenhed(hvornaar) if hvornaar else None, "afdoed": True}


def _enkenote_usikker(p: dict) -> bool:
    """En enkenote uden for vielserne, ved en navngiven eller skilt ægtefælle eller med en død før vielsen: et menneske afgør."""
    ved_vielse = [a for a in p["aegteskaber"] if a["enke_raa"]]
    if len([x for x in p["civil"] if _ENKE.match(x)]) != len(ved_vielse):
        return True
    if any(_ENKE.match(x) for a in p["aegteskaber"] if a["partner"] for x in a["partner"]["oevrigt"]):
        return True
    for a in ved_vielse:
        q = navnloes_aegtefaelle(p, a)
        if q is None or a["skilt"]:
            return True
        d, v = (q["doed"] or {}).get("max"), a["vielse"].get("min")
        if d and v and d < v:
            return True
    return False


def _parentes(t: str, stil: str, moenster: str) -> tuple[str, str, str | None]:
    """Tager den yderste parentes, der begynder med mønstret, ud af teksten."""
    d = _dybde(t)
    for i, c in enumerate(t):
        if c == "(" and d[i] == 1 and re.match(r"\(\s*(?:" + moenster + ")", t[i:]):
            j = i
            while j < len(t) and not (t[j] == ")" and d[j] == 1):
                j += 1
            return t[:i].rstrip() + t[j + 1:], stil[:len(t[:i].rstrip())] + stil[j + 1:], t[i + 1:j].strip()
    return t, stil, None


def _person(t: str, stil: str, partner: bool = False) -> dict:
    """Personens egen del eller ægtefællens: navn, forældre, fødsel, død og det øvrige i trykt rækkefølge."""
    p: dict = {"foraeldre_note": None, "tidligere_vielse": None, "foedenavn": None, "foedsel": None, "doed": None,
               "stilling_foran": None, "navn_usikkert": False, "oevrigt": []}
    skub = len(t) - len(t.lstrip())
    t, stil = t[skub:], stil[skub:]
    kursiv_felt = t, stil
    if partner:
        i, p["navn_usikkert"] = _partnerstilling(t, stil)
        p["stilling_foran"] = t[:i].strip(" ,") or None
        t, stil = t[i:], stil[i:]
    foer = t, stil
    t, stil, p["foraeldre_note"] = _parentes(t, stil, r"F\.|søn af|datter af|[Ff]orældre")
    t, stil, p["tidligere_vielse"] = _parentes(t, stil, r"g\.")
    p["foraeldre"], p["foraeldre_kors_tvivl"] = [], False
    if p["foraeldre_note"]:
        i = foer[0].index(p["foraeldre_note"])
        p["foraeldre"] = _foraeldre(p["foraeldre_note"], foer[1][i:i + len(p["foraeldre_note"])])
        # mærket er kun til afvigelsen i parse(); det må ikke blive hængende på forældrene
        p["foraeldre_kors_tvivl"] = any([q.pop("foraeldre_kors_tvivl") for q in p["foraeldre"]])
    d = _dybde(t)
    slut = next((i for i, c in enumerate(t) if d[i] == 0 and c in ",*†"), len(t))
    p.update(_navn(t[:slut], stil[:slut]))
    m = re.search(rf"(?<!,)\s({TITEL})$", p["stilling_foran"] or "")
    if m and not p["titel"]:            # »hofjægermester greve Ole Per {sp:Hans}«: titlen står før de første fornavne
        p["titel"], p["stilling_foran"] = m[1], p["stilling_foran"][:m.start()]
    # én kursiv del er nok: bogen sætter ikke altid titlen foran navnet i kursiv
    n = kursiv_felt[0].find(t[:slut]) if t[:slut] else 0
    n = max(n, 0)
    p["kursiv"] = any(s in "kS" for c, s in zip(kursiv_felt[0][n:n + slut], kursiv_felt[1][n:n + slut]) if c.isalpha())
    rest = t[slut:]
    d = _dybde(rest)
    led, start = [], 0
    for i, c in enumerate(rest):
        if d[i] == 0 and (c == "," or (c in "*†" and i > start)):
            led.append(rest[start:i])
            start = i + (c == ",")
    led.append(rest[start:])
    sidst = None        # seneste begivenhed med sted
    for x in led:
        x = x.strip(" ;")
        if not x.strip(" ."):
            continue
        if x.startswith("*") and p["foedsel"] is None:
            p["foedsel"] = _begivenhed(x[1:])
            sidst = p["foedsel"] if p["foedsel"]["sted"] else None
            continue
        elif x.startswith("†") and p["doed"] is None:
            p["doed"] = _begivenhed(x[1:])
            sidst = p["doed"] if p["doed"]["sted"] else None
            continue
        elif sidst is not None and (r := re.fullmatch(r"([^()]+?)[ .]*(?:\(([^()]*)\)[ .]*)?", x)) and r[1] in _REGION:
            # efter »i Prøveby« er »New York« en del af stedet, ikke en stilling; sognet kan stå efter: »CA. (Test K.)«
            sidst["sted"] += ", " + (x.rstrip(" ") if x.count(".") > 1 and not r[2] else r[1])
            sidst["sogn"] = sidst["sogn"] or r[2]
            continue
        elif re.match(r"født\s+\S", x) and p["foedenavn"] is None:
            p["foedenavn"] = x[5:].strip(" .")
        else:
            p["oevrigt"].append(_uden_slutpunktum(x))
        sidst = None
    return p


def _koen(p: dict, ordet: str | None = None) -> str:
    t = p.get("titel") or ""
    if KVINDE.search(t) or ordet in ("Datter", "Døtre"):
        return "kvinde"
    if MAND.search(t) or ordet in ("Søn", "Sønner"):
        return "mand"
    return "ukendt"


def laes_post(t: str, stil: str) -> dict:
    """Én posts løbende tekst (uden nummer) → felter."""
    # 1997-2002 skriver »f.« for »*«; tegnet vælges ens, så resten kun kender én form
    while m := _FOEDT.search(t):
        t, stil = t[:m.start()] + "*" + t[m.end():], stil[:m.start()] + stil[m.start()] + stil[m.end():]
    m = _BOERN.search(t)
    boern = m[1] if m else None
    if m:
        t, stil = t[:m.start()], stil[:m.start()]
    bopael = []
    while True:
        d = _dybde(t)  # »(søn af …, g. 1932 [m. Bo Vang], † 1998)« er ikke en bopæl og må ikke forsvinde
        m = next((m for m in re.finditer(r"\s*\[([^\[\]]*)\]\.?", t)
                  if d[m.start(1) - 1] == 1 or not re.search(r"\bm\.|\bmed\b|†", m[1], re.I)), None)
        if not m:
            break
        bopael.append(m[1].strip())
        t, stil = t[:m.start()] + t[m.end():], stil[:m.start()] + stil[m.end():]
    g = _del(t, r"(?<![\wæøåÆØÅ.])g\.(?=\s)")
    if g:
        egen, es = t[:g[0]], stil[:g[0]]
        viel, vs = t[g[0] + 2:], stil[g[0] + 2:]
    else:
        egen, es, viel, vs = t, stil, "", ""
    p = _person(egen, es)
    p["aegteskaber"] = []
    p["civil"] = [x for x in p["oevrigt"] if re.match(r"(?:enke|enkemand|skilt)\b", x)]
    p["oevrigt"] = [x for x in p["oevrigt"] if x not in p["civil"]]
    if viel:
        snit = [0] + _del(viel, r";\s*(?:g\.\s*)?\d°") + [len(viel)]
        for a, b in zip(snit, snit[1:]):
            v, s = viel[a:b], vs[a:b]
            m = re.match(r"[;\s]*(?:g\.\s*)?(?:(\d)°\s*)?", v)
            nr = int(m[1]) if m[1] else len(p["aegteskaber"]) + 1
            v, s = v[m.end():], s[m.end():]
            pos = _del(v, _MED)
            if pos:
                n = pos[0] + (2 if v[pos[0] + 1] == "." else 3)
                hvornaar, part, ps = v[:pos[0]], v[n:], s[n:]
                skub = len(part) - len(part.lstrip())
                part, ps = part[skub:], ps[skub:]
            else:
                hvornaar, part, ps = v, "", ""
            borgerlig = "(b.v.)" in hvornaar
            led = [x.strip() for x in re.split(r",\s*", hvornaar.replace("(b.v.)", "")) if x.strip()]
            while len(led) > 1 and re.sub(r"[ .]*(?:\([^()]*\))?[ .]*$", "", led[1]) in _REGION:
                led[0] += ", " + led.pop(1)
            civil = [x.strip(" .") for x in led[1:] if re.match(r"(?:enke|enkemand|skilt)\b", x)]
            andet = [x for x in led[1:] if x.strip(" .") not in civil]
            aeg = {"nr": nr, "vielse": _begivenhed(led[0] if led else ""), "borgerlig": borgerlig,
                   "vielse_oevrigt": andet, "partner": None, "skilt": False, "skilt_raa": None, "enke_raa": None}
            if part:
                q = _person(part, ps, partner=True)
                sk = [x for x in q["oevrigt"] if re.match(r"skilt\b", x)]
                q["oevrigt"] = [x for x in q["oevrigt"] if x not in sk]
                aeg["skilt"], aeg["skilt_raa"] = bool(sk), sk[0].rstrip(" .") if sk else None
                aeg["partner"] = q
            for c in civil:
                if c.startswith("skilt"):
                    aeg["skilt"], aeg["skilt_raa"] = True, c
                else:
                    p["civil"].append(c)
                    aeg["enke_raa"] = c
            p["aegteskaber"].append(aeg)
    p["bopael"] = bopael
    p["boern_ord"] = boern
    return p


# ---------------------------------------------------------------- opdeling

def _nummer(ren: str) -> tuple[str, int, int] | None:
    """(stil, ordenstal, længde).  Stilen er en del af adressen: `1.`, `a.`, `1)`, `a)` og `(1`."""
    m = _NUMMER.match(ren)
    if not m:
        return None
    if m["pb"]:
        return "(a", ord(m["pb"]) - 96, m.end()
    if m["p"]:
        return "(1", int(m["p"]), m.end()
    if m["tal"]:
        return "1" + m["ts"], int(m["tal"]), m.end()
    return "a" + m["bs"], ord(m["bog"]) - 96, m.end()


def parse(tekst: str, udgave: str, slaegtsnavne: tuple[str, ...] = ("REVENTLOW", "REVENTLOU")) -> dict:
    poster: list[dict] = []
    ulaest: list[int] = []
    afvig: list[dict] = []
    indledning: list[str] = []
    tavle = 0
    side = trykt = None
    linje = gren = None
    afsnit: dict | None = None       # {'overskrift','slaegtskab'}; None = overhovedets egen del
    stak: list[dict] = []            # åbne nummerrækker
    aaben: dict | None = None        # posten, linjerne lægges til
    kuld: int | None = None
    halv: str | None = None          # »af faderens 2. ægteskab …:«, som den gælder resten af afsnittet
    i_liste = henvisning = False
    henvisninger: list[str] = []
    hoved_nr: int | None = None

    def luk() -> None:
        nonlocal aaben
        if aaben is None:
            return
        t, s = saml(aaben.pop("_linjer"))
        t, s = t.rstrip(), s[:len(t.rstrip())]
        aaben["tekst"] = t
        felter = laes_post(t, s)
        aaben.update(felter)
        aaben["koen"] = _koen(felter, aaben.pop("_ord"))
        if aaben["koen"] == "ukendt" and (aaben["slaegtskab"] or {}).get("art") == "mor":
            aaben["koen"] = "kvinde"
        aaben = None

    def venter_boern() -> dict | None:
        """Den åbne post, hvis dens tekst indtil nu slutter med »Børn:«."""
        if aaben is None:
            return None
        t, _ = saml(aaben["_linjer"])
        m = _BOERN.search(t.rstrip())
        if m:
            aaben["_boern"] = m[1]
            return aaben
        return None

    def ny(ren: str, stil: str, nr: tuple[str, int, int] | None, nrlinje: int, loes: bool) -> None:
        nonlocal aaben, kuld, stak, hoved_nr
        foraelder = venter_boern()
        ordet = foraelder.pop("_boern") if foraelder else None
        luk()
        nstil, ordenstal, skub = nr if nr else (None, None, 0)
        n = len(poster)
        adr = {"linje": linje, "gren": gren, "afsnit": afsnit["overskrift"] if afsnit else None,
               "nummer": ren[:skub].strip() or None}
        post = {"id": f"{udgave}#{n + 1:03d}", "adresse": adr, "pdfside": side, "tekstlinje": nrlinje,
                "slaegtskab": None, "foraelder": None, "kuld": None, "overhoved": False,
                "trykt_placering": None, "_ord": ordet, "_linjer": [(ren[skub:], stil[skub:])]}
        if foraelder is not None:
            if ordenstal not in (None, 1):
                afvig.append({"kode": "FOERSTE_BARN_IKKE_NR_1", "post": post["id"], "tekstlinje": nrlinje})
            stak.append({"stil": nstil, "sidst": ordenstal, "foraelder": foraelder["id"], "ord": ordet,
                         "kuld": kuld})
            post["foraelder"], post["kuld"] = foraelder["id"], kuld
        elif loes:
            afvig.append({"kode": "LOES_POST", "post": post["id"], "tekstlinje": nrlinje})
        elif not stak:
            stak = [{"stil": nstil, "sidst": ordenstal, "foraelder": None, "ord": None, "kuld": None}]
            if ordenstal not in (None, 1):
                afvig.append({"kode": "FOERSTE_IKKE_NR_1", "post": post["id"], "tekstlinje": nrlinje})
        else:
            k = next((i for i in range(len(stak) - 1, -1, -1)
                      if stak[i]["stil"] == nstil and nstil and stak[i]["sidst"] + 1 == ordenstal), None)
            if k is None:
                afvig.append({"kode": "NUMMER_UDEN_PLADS", "post": post["id"], "tekstlinje": nrlinje})
            else:
                stak = stak[:k + 1]
                stak[k]["sidst"] = ordenstal
                if kuld is not None:
                    stak[k]["kuld"] = kuld
                post["foraelder"], post["kuld"] = stak[k]["foraelder"], stak[k]["kuld"]
                post["_ord"] = stak[k]["ord"]
        kuld = None
        if post["foraelder"] is None and not loes:
            if afsnit is None:
                post["overhoved"] = len([p for p in poster if p["overhoved"] and p["adresse"]["linje"] == linje
                                         and p["adresse"]["gren"] == gren]) == 0
                hoved_nr = n if post["overhoved"] else hoved_nr
            else:
                post["slaegtskab"] = afsnit["slaegtskab"]
                if halv:
                    post["slaegtskab"] = post["slaegtskab"] | {"art": "halvsøskende"}
                    post["kuld_raa"] = halv
        if hoved_nr is not None and not post["overhoved"]:
            post["overhoved_id"] = poster[hoved_nr]["id"]
        poster.append(post)
        aaben = post

    for nrl, raa in enumerate(tekst.splitlines(), 1):
        s = raa.strip()
        if not s:
            continue
        if s.startswith("#"):
            m = re.match(r"#pdfside\s+(\d+)", s)
            if m:
                side = int(m[1])
            elif s.startswith("#tavle"):
                tavle += 1
            elif s.startswith("#side"):
                trykt = s[5:].strip()
            elif not s.startswith("#hoved"):
                ulaest.append(nrl)
            continue
        m = _OVERSKRIFT.match(s)
        if m:
            o = re.sub(r"\s+", " ", _MARK.sub(r"\2", m[1])).strip()
            henvisning = False
            lm, gm = _LINJE.match(o), _GREN.match(o)
            sk = slaegtskab(o)
            blot_navn = re.sub(r"^(?:de|von)\s+", "", o, flags=re.I).rstrip("*").strip().upper() in slaegtsnavne
            if blot_navn and aaben is not None:      # 2003-05 skiller Ahlefeldts grene med navnet alene
                luk()
                stak, kuld, halv, i_liste = [], None, None, False
                linje, gren, afsnit, hoved_nr = o, None, None, None
            if o.startswith("SE "):                  # »SE PRØVE-DAL«: grenen står for sig selv længere fremme
                henvisninger.append(o)
                continue
            if lm or gm or sk:
                halv = None
                luk()
                stak, kuld, i_liste = [], None, True
            if lm:
                linje, gren, afsnit, hoved_nr = lm[1] or lm[2].upper(), None, None, None
            elif gm:
                gren, afsnit, hoved_nr = int(gm[1]), None, None
            elif sk:
                afsnit = {"overskrift": o, "slaegtskab": sk}
            elif not blot_navn:
                ulaest.append(nrl)
            continue
        ren, stil = afmarkér(s)
        if ren.startswith("Se »") and aaben is None:
            henvisning = True
        if henvisning:
            henvisninger.append(ren)
            continue
        if not i_liste and stil[0] == "s":
            i_liste = True      # 2003-05 har hverken linje- eller grenoverskrift før det første overhoved
        if not i_liste:
            indledning.append(ren)
            continue
        if ren.startswith("Uddød ") and aaben is None:      # »Uddød i mandslinjen 1996« under grenens navn
            indledning.append(ren)
            continue
        if _FADERENS.match(ren) or halv and not halv.endswith(":"):
            luk()
            halv = f"{halv} {ren}" if halv and not halv.endswith(":") else ren
            continue
        km = _KULD.match(ren.strip())
        if km:
            k = km[1].rstrip(".").lower()
            kuld = _KULDTAL.get(k) or int(k)
            continue
        nr = _nummer(ren)
        barn = venter_boern()
        if aaben is None or barn is not None:
            ny(ren, stil, nr, nrl, loes=False)
        elif nr and (any(x["stil"] == nr[0] and x["sidst"] and x["sidst"] + 1 == nr[1] for x in stak)
                     or re.match(rf"(?:{TITEL})\s", ren[nr[2]:])):
            ny(ren, stil, nr, nrl, loes=False)
        elif kuld is not None:
            # en kuldoverskrift uden en post bagefter
            ulaest.append(nrl)
            kuld = None
        elif _LOES.match(ren) and re.search(r"[.\]:]\s*$", saml(aaben["_linjer"])[0]) and ("*" in ren or _FOEDT.search(ren)):
            ny(ren, stil, None, nrl, loes=True)
        else:
            aaben["_linjer"].append((ren, stil))
    if venter_boern() is not None:
        aaben.pop("_boern")
        afvig.append({"kode": "BOERN_MANGLER", "post": aaben["id"], "tekstlinje": aaben["tekstlinje"]})
    luk()
    sidste_sted, partner_sted, forrige = None, None, None
    for p in poster:
        # barnets »sst.« lige efter forældrenes post er den sidst nævnte forælders fødested; ellers er to steder tvetydigt
        if partner_sted and partner_sted != sidste_sted:
            sidste_sted = partner_sted if p["foraelder"] == forrige else None
        steder = [p["foedsel"], p["doed"]]
        for a in p["aegteskaber"]:
            steder += [a["vielse"], *([a["partner"]["foedsel"]] if a["partner"] else [])]
        foedested = None
        for n, b in enumerate(steder):
            if not b or not b["sted"]:
                continue
            if b["sted"] == "sst.":
                # en fødsel peger på den forrige posts fødested, resten på personens eget; mangler det, gættes ikke
                b["sted_udledt"] = sidste_sted if n == 0 else foedested
                if n == 0:
                    foedested = sidste_sted
            elif n == 0:
                foedested = b["sted"]
        # kun den umiddelbart foregående post; ellers er stedet ukendt
        f = steder[0] or {}
        sidste_sted = f.get("sted_udledt") if f.get("sted") == "sst." else f.get("sted")
        partner = [a["partner"]["foedsel"] or {} for a in p["aegteskaber"] if a["partner"]]
        partner_sted = (partner[-1].get("sted_udledt") or partner[-1].get("sted")) if partner else None
        forrige = p["id"]
    boern = Counter(p["foraelder"] for p in poster if p["foraelder"])
    for p in poster:
        p.pop("_boern", None)
        # årbogen sætter kun børn op under slægtens mænd
        if p["koen"] == "ukendt" and boern[p["id"]] and not p["foedenavn"]:
            p["koen"] = "mand"
        if p["boern_ord"] and not boern[p["id"]]:
            afvig.append({"kode": "BOERN_MANGLER", "post": p["id"], "tekstlinje": p["tekstlinje"]})
        p["afdoed"] = p["doed"] is not None
        if p["afdoed"] != p["kursiv"]:
            afvig.append({"kode": "KURSIV_OG_DOEDSKORS_UENIGE", "post": p["id"], "tekstlinje": p["tekstlinje"]})
        for a in p["aegteskaber"]:
            q = a["partner"]
            if q:
                q["afdoed"] = q["doed"] is not None
                if q["afdoed"] != q["kursiv"]:
                    afvig.append({"kode": "KURSIV_OG_DOEDSKORS_UENIGE_PARTNER", "post": p["id"],
                                  "tekstlinje": p["tekstlinje"]})
                if q["navn_usikkert"]:
                    afvig.append({"kode": "PARTNERNAVN_USIKKERT", "post": p["id"], "tekstlinje": p["tekstlinje"]})
        if any(q and _tabt_foraelder(q["foraeldre_note"] or "", q["foraeldre"])
               for q in [p, *(a["partner"] for a in p["aegteskaber"])]):
            afvig.append({"kode": "FORAELDER_TABT", "post": p["id"], "tekstlinje": p["tekstlinje"]})
        if any([q.pop("foraeldre_kors_tvivl") for q in [p, *(a["partner"] for a in p["aegteskaber"])] if q]):
            afvig.append({"kode": "FORAELDERS_DOEDSKORS_TVIVL", "post": p["id"], "tekstlinje": p["tekstlinje"]})
        if _enkenote_usikker(p):
            afvig.append({"kode": "ENKENOTE_USIKKER", "post": p["id"], "tekstlinje": p["tekstlinje"]})
        if not p["navn"] or not p["foedsel"]:
            afvig.append({"kode": "NAVN_ELLER_FOEDSEL_MANGLER", "post": p["id"], "tekstlinje": p["tekstlinje"]})
    return {"udgave": udgave, "tekst_sha256": hashlib.sha256(tekst.encode()).hexdigest(), "sidste_trykte_side": trykt,
            "indledning": saml([(x, " " * len(x)) for x in indledning])[0], "henvisninger": henvisninger,
            "tavlelinjer": tavle,
            "poster": poster, "ulaeste_linjer": ulaest, "afvigelser": afvig}


# ---------------------------------------------------------------- rettelser og kontrol

def ret_trykfejl(tekst: str, rettelser: dict) -> str:
    """Bogens egne trykfejl, fx et dødsår i fremtiden.  Hver skal ramme netop sin linje; den trykte form gemmes af
    `anvend_rettelser` på posten."""
    linjer = tekst.splitlines()
    for r in rettelser.get("trykfejl", []):
        i = r["tekstlinje"] - 1
        if not r.get("grund") or not 0 <= i < len(linjer) or linjer[i].count(r["trykt"]) != 1:
            raise ParserFejl("TRYKFEJL_PASSER_IKKE")
        linjer[i] = linjer[i].replace(r["trykt"], r["rettet"])
    return "\n".join(linjer) + "\n"


def _saet(p: dict, sti: str, vaerdi) -> object:
    """Sætter fx `aegteskaber.0.partner.navn` og giver den gamle værdi tilbage."""
    *vej, felt = sti.split(".")
    o = p
    try:
        for led in vej:
            o = o[int(led)] if isinstance(o, list) else o[led]
        gammel = o[felt]
    except (KeyError, IndexError, ValueError, TypeError):
        raise ParserFejl("RETTELSE_UKENDT_FELT") from None
    o[felt] = vaerdi
    return gammel


def anvend_rettelser(res: dict, rettelser: dict) -> dict:
    """Rettelser af bogens placering og læste, godkendte afvigelser.  Bundet til tekstens sha256."""
    if rettelser.get("tekst_sha256") not in (res["tekst_sha256"], res.get("trykt_sha256")):
        raise ParserFejl("RETTELSER_ANDEN_TEKST")
    paa_id = {p["id"]: p for p in res["poster"]}
    godkendt = set()
    for r in rettelser.get("placering", []):
        p = paa_id.get(r["post"])
        if p is None or not r.get("grund"):
            raise ParserFejl("RETTELSE_UKENDT_POST")
        p["trykt_placering"] = {"foraelder": p["foraelder"], "adresse": dict(p["adresse"]),
                                "slaegtskab": p["slaegtskab"], "grund": r["grund"]}
        for felt in ("foraelder", "slaegtskab", "overhoved_id"):
            if felt in r:
                p[felt] = r[felt]
        if p["foraelder"] is not None and p["foraelder"] not in paa_id:
            raise ParserFejl("RETTELSE_UKENDT_FORAELDER")
        godkendt.add((p["id"], "LOES_POST"))
        godkendt.add((p["id"], "NUMMER_UDEN_PLADS"))
    for r in rettelser.get("trykfejl", []):
        p = next((p for p in reversed(res["poster"]) if p["tekstlinje"] <= r["tekstlinje"]), None)
        if p is None:
            raise ParserFejl("TRYKFEJL_UDEN_POST")
        p.setdefault("trykfejl", []).append({k: r[k] for k in ("trykt", "rettet", "grund")})
    for r in rettelser.get("felter", []):
        p = paa_id.get(r["post"])
        if p is None or not r.get("grund"):
            raise ParserFejl("RETTELSE_UKENDT_POST")
        gammel = _saet(p, r["felt"], r["vaerdi"])
        p.setdefault("feltrettelser", []).append({"felt": r["felt"], "maskinelt": gammel, "grund": r["grund"]})
        if r["felt"].endswith("partner.navn"):
            godkendt.add((p["id"], "PARTNERNAVN_USIKKERT"))
    for r in rettelser.get("laest", []):
        if not r.get("grund"):
            raise ParserFejl("LAEST_UDEN_GRUND")
        godkendt.add((r["post"], r["kode"]))
    kendte = {(a["post"], a["kode"]) for a in res["afvigelser"]}
    if {(r["post"], r["kode"]) for r in rettelser.get("laest", [])} - kendte:
        raise ParserFejl("LAEST_UDEN_AFVIGELSE")
    res["godkendte_afvigelser"] = [a for a in res["afvigelser"] if (a["post"], a["kode"]) in godkendt]
    res["afvigelser"] = [a for a in res["afvigelser"] if (a["post"], a["kode"]) not in godkendt]
    return res


def kontrol(res: dict) -> dict:
    """Kun antal; må vises."""
    ps = res["poster"]
    return {"poster": len(ps), "afdoede": sum(p["afdoed"] for p in ps), "nulevende": sum(not p["afdoed"] for p in ps),
            "overhoveder": sum(p["overhoved"] for p in ps), "med_foraelder": sum(bool(p["foraelder"]) for p in ps),
            "vielser": sum(len(p["aegteskaber"]) for p in ps),
            "partnere": sum(bool(a["partner"]) for p in ps for a in p["aegteskaber"]),
            "rettede_placeringer": sum(bool(p["trykt_placering"]) for p in ps),
            "ulaeste_linjer": len(res["ulaeste_linjer"]), "afvigelser": len(res["afvigelser"]),
            "godkendte_afvigelser": len(res.get("godkendte_afvigelser", []))}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("tekst", type=Path)
    ap.add_argument("--udgave", required=True)
    ap.add_argument("--slaegtsnavn", action="append", help="navn, der må stå alene som overskrift (standard: Reventlow)")
    ap.add_argument("--rettelser", type=Path)
    ap.add_argument("--ud", type=Path)
    a = ap.parse_args(argv)
    try:
        navne = tuple(n.upper() for n in a.slaegtsnavn) if a.slaegtsnavn else ("REVENTLOW", "REVENTLOU")
        trykt = a.tekst.read_text(encoding="utf-8")
        ret = json.loads(a.rettelser.read_text(encoding="utf-8")) if a.rettelser else None
        res = parse(ret_trykfejl(trykt, ret) if ret else trykt, a.udgave, navne)
        res["trykt_sha256"] = hashlib.sha256(trykt.encode()).hexdigest()
        if ret:
            res = anvend_rettelser(res, ret)
    except ParserFejl as e:
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    if a.ud:
        write_private_replace(a.ud, json.dumps(res, ensure_ascii=False, indent=1) + "\n")
    print(json.dumps(kontrol(res), ensure_ascii=False))
    for x in res["afvigelser"]:
        print(f"AFVIGELSE {x['kode']} {x['post']} tekstlinje={x['tekstlinje']}")
    for n in res["ulaeste_linjer"]:
        print(f"ULAEST tekstlinje={n}")
    return 1 if res["afvigelser"] or res["ulaeste_linjer"] else 0


if __name__ == "__main__":
    sys.exit(main())

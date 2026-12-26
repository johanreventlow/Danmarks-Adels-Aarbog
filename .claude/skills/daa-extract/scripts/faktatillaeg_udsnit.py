"""7b L2/L3, opgave 3: rolle, navn, periode, dato og sted som tegnpositioner i forslagets egen tekst.

Positionerne er `[fra, til)` i Unicode-tegn i den tekst, der kommer ind; teksten normaliseres aldrig, før den skæres.
Reglerne er smalle: et svar uden `aaben` kræver, at hvert ord står i en del eller er et af de få bindeord, reglen
kender (ved vielser desuden ægtefællens egen hale). Alt andet bliver et kort.
"""
from __future__ import annotations

import importlib.util
import re
import sys
import unicodedata
from pathlib import Path
from typing import NamedTuple

__all__ = ["AABEN", "DELE", "GRUNDE", "UdsnitFejl", "del_op", "kraever_ejerform", "tjek_udsnit"]


def _indlaes(navn: str, mappe: str, fil: str):
    """Et af repoets regelmoduler, hentet ved sti (dataclass kræver, at det står i sys.modules under sit navn)."""
    if navn not in sys.modules:
        sti = Path(__file__).resolve().parents[4] / "tools" / mappe / fil
        spec = importlib.util.spec_from_file_location(navn, sti)
        mod = importlib.util.module_from_spec(spec)
        sys.modules[navn] = mod
        spec.loader.exec_module(mod)
    return sys.modules[navn]


_regler = _indlaes("fase2_regler", "godser-471", "fase2_regler.py")
_navneregel = _indlaes("foedenavn537_regel", "foedenavn-537", "regel.py")  # titelord og partikler (#537)

_GODSSLAGS = ("ejerskab", "erhvervelse")
_EMBEDSSLAGS = ("embede", "hofembede", "grad", "tjeneste", "udnaevnelse", "afsked")
_DATOSLAGS = ("begravelse", "dåb", "fødsel", "død")
DELE = {
    **{s: () for s in ("titel", "tilnavn", "floruit", "dekoration", "andet")},
    **{s: ("dato", "sted") for s in _DATOSLAGS},
    "vielse": ("dato", "sted", "aegtefaelle"),
    "ejerskab": ("navn", "sted", "periode"),
    "erhvervelse": ("navn", "sted", "periode", "maade"),
    **{s: ("rolle", "navn", "periode") for s in _EMBEDSSLAGS},
}
AABEN = ("FLERE_NAVNE", "EJERFORM", "FORLENING", "FLERE_EMBEDER", "ROLLE_MANGLER", "FLERE_DATOER", "REST")
# Claudes grunde i udsnit.json. »intet_embede« kun ved embeder; den sidste kræver `samme_som`.
GRUNDE = ("om_en_anden", "ikke_et_gods", "intet_embede", "bliver_i_biografien", "samme_som_andet_forslag")
# Claudes afgørelser ved siden af delene (kun godser; `maal` også ved embeder, men ikke ved en afsked).
EJERFORMER = ("ejer", "medejer", "panthaver", "forpagter", "lejer")
ARTER = ("gård", "byejendom", "grevskab", "baroni", "stamhus", "landsby")  # aldrig »ikke_gods«
_AFGOERELSER = ("ejerform", "maal", "art")
_LAEST_UDOVER_DELE = {"floruit": ("periode",)}  # teksten deles ikke op, men perioden kan være læst


class UdsnitFejl(ValueError):
    """Beskeden er kun en kode, aldrig tekst fra forslaget."""


class _Aaben(Exception):
    def __init__(self, kode: str = "REST"):
        super().__init__(kode)
        self.kode = kode


# ---------------------------------------------------------------- opdeling i ord

_KOMB = "\u0300-\u036f\u1ab0-\u1aff\u1dc0-\u1dff\u20d0-\u20ff\ufe20-\ufe2f\u00ad"  # accenttegn og blød bindestreg
_BOGSTAV = rf"[^\W\d_][{_KOMB}]*"
_STREG = "[-\u2010-\u2015\u2212]"
_MDR = (r"(?<![^\W\d_])(?i:(?:januar|februar|marts|april|maj|juni|juli|august|september|oktober|november|december)"
        r"(?![^\W\d_])|(?:jan|febr?|mar|apr|jun|jul|aug|septbr|sept|sep|octbr|oct|okt|novbr|nov|decbr|dec)\.)")
_DAG = r"(?<![0-9])(?:3[01]|[12][0-9]|0?[1-9])"
_MND = r"(?:1[0-2]|0?[1-9])"
_AAR = r"(?:1[0-9]{3}|20[0-9]{2})(?![0-9])(?![./][0-9])"
_ENKELT = (rf"(?:(?:{_DAG}\.?\s*)?{_MDR}\s*{_AAR}|{_DAG}/{_MND}\s+{_AAR}|{_DAG}\.{_MND}\.\s?{_AAR}"
           rf"|(?<![0-9])(?<![0-9][.,/]){_AAR})")
_KVAL = r"(?:(?<![^\W\d_])(?i:ca\.|c\.|omkr\.|omtr\.|cirka|før|efter|senest|tidligst)\s*)?"
_DATO = rf"{_KVAL}{_ENKELT}"
_DOBBELT = rf"{_STREG}{_AAR}{_STREG}{_AAR}{_STREG}"  # »(-1700-1710-)«, kun i parentes
_TID = (rf"(?<=\(){_DOBBELT}(?=\))|{_DATO}(?:\s*{_STREG}\s*(?:†|{_DATO}|[0-9]{{2}}(?![0-9./]))|\s+til\s+{_DATO}|{_STREG})?"
        rf"|{_STREG}{_DATO}(?:\s*{_STREG}(?:\s*†)?)?"
        rf"|{_STREG}\s*†"
        rf"|(?<![^\W\d_])(?i:til)\s+{_DATO}")

_LEKSER = re.compile(
    r"(?P<blank>\s+)"
    r"|(?P<reltid>(?<![^\W\d_])(?i:s\.\s?(?:aa|å|m|d)\.))"
    r"|(?P<relsted>(?<![^\W\d_])(?i:s\.\s?st\.|smst\.|sammesteds(?![^\W\d_])))"
    r"|(?P<ordinal>(?<![0-9])[0-9](?:\s?[°º]|\.\s?[Gg]ang(?![^\W\d_])))"
    rf"|(?P<tid>{_TID})"
    r"|(?P<fork>(?<![^\W\d_])(?:[gG]m|[gG]|m|f|d|[bB]egr|dbt|frk|[hH]r)\.)"
    rf"|(?P<ord>(?:{_BOGSTAV})+(?:[-\u2010\u2011'’](?:{_BOGSTAV})+)*)"
    rf"|(?P<tegn>[,;:.()†*&]|{_STREG})"
    r"|(?P<ukendt>.)",
    re.DOTALL,
)


class _Tok(NamedTuple):
    art: str
    fra: int
    til: int
    ord: str   # NFC, små bogstaver, uden blød bindestreg; kun til at slå op med
    stort: bool


_MDNR = dict(zip("jan feb mar apr maj jun jul aug sep okt nov dec".split(), range(1, 13)), oct=10)
_DATODELE = re.compile(r"([0-9]{1,2})(?:\.?\s*([a-zæøå]+)\.?|/([0-9]{1,2})\s|\.([0-9]{1,2})\.)\s*([0-9]{4})")


def _umulig_dato(tid: str) -> bool:
    """31. februar, 31/4 o.l. Skudår efter den julianske regel før 1700, da Danmark skiftede kalender."""
    for dag, navn, skraa, punktum, aar in _DATODELE.findall(tid):
        md = _MDNR.get(navn[:3]) if navn else int(skraa or punktum)
        if md is None:
            continue
        a = int(aar)
        skud = a % 4 == 0 and (a < 1700 or a % 100 != 0 or a % 400 == 0)
        if int(dag) > (31, 29 if skud else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)[md - 1]:
            return True
    return False


def _norm(s: str) -> str:
    return unicodedata.normalize("NFC", s).replace("\u00ad", "").lower()


def _ordtegn(c: str) -> bool:
    return c.isalnum() or c == "\u00ad" or unicodedata.category(c).startswith("M")


def _skaerer(tekst: str, p: int) -> bool:
    """Position p ligger midt i et ord eller et tal."""
    return 0 < p < len(tekst) and _ordtegn(tekst[p - 1]) and _ordtegn(tekst[p])


class _Raekke:
    def __init__(self, tekst: str):
        self.tekst = tekst
        self.toks: list[_Tok] = []
        for m in _LEKSER.finditer(tekst):
            art, raa = m.lastgroup, m.group()
            if art == "blank":
                continue
            fra, til = m.span()
            if art == "ord" and not all(c.isalpha() or not c.isalnum() for c in raa):
                art = "ukendt"  # »²«, »Ⅳ« o.l.
            if self.toks and self.toks[-1].til == fra and _skaerer(tekst, fra):
                art = "ukendt"  # tal klistret til et ord
            if art == "tid" and re.match(_STREG, raa) and fra and _ordtegn(tekst[fra - 1]):
                art = "ukendt"  # »Prøvegaard-1700«: skillestreg eller »indtil«?
            if art in ("ukendt", "reltid") or (art == "tid" and _umulig_dato(_norm(raa))):
                raise _Aaben()
            self.toks.append(_Tok(art, fra, til, _norm(raa), raa[0].isupper()))
        while self.toks and self.toks[-1].ord in (".", ";"):  # sætningens slutning, men ikke punktummet i »S.«
            if self.toks[-1].ord == "." and self.klistret(len(self) - 1) and self.ord(len(self) - 2) in _STEDMAERKER_PUNKTUM:
                break
            self.toks.pop()

    def __len__(self) -> int:
        return len(self.toks)

    def ord(self, i: int) -> str | None:
        return self.toks[i].ord if 0 <= i < len(self.toks) else None

    def art(self, i: int) -> str | None:
        return self.toks[i].art if 0 <= i < len(self.toks) else None

    def frase(self, i: int, fraser) -> int:
        """Antal ord, den første frase, der passer ved i, dækker (0: ingen)."""
        for f in fraser:
            dele = f.split()
            if [self.ord(i + n) for n in range(len(dele))] == dele:
                return len(dele)
        return 0

    def stort_ord(self, i: int) -> bool:
        return self.art(i) == "ord" and self.toks[i].stort

    def klistret(self, i: int) -> bool:
        return 0 < i < len(self.toks) and self.toks[i - 1].til == self.toks[i].fra

    def span(self, i: int, j: int) -> list[int]:
        """Fra og med ord i til og med ord j."""
        return [self.toks[i].fra, self.toks[j].til]


# ---------------------------------------------------------------- ordlister

_AAR4 = re.compile(r"(?<![0-9])[0-9]{4}(?![0-9])")
_TOCIFRET = re.compile(rf"([0-9]{{4}})\s*{_STREG}\s*([0-9]{{2}})$")


def _aarstal(periode: str) -> list[int]:
    m = _TOCIFRET.search(periode)
    if m:
        return [int(m.group(1)), int(m.group(1)[:2] + m.group(2))]
    return [int(x) for x in _AAR4.findall(periode)]


def _tider(r: _Raekke, antal: int | None = None) -> None:
    """Højst én tidsangivelse blandt de første `antal` ord; en omvendt periode gættes ikke."""
    tider = [t for t in r.toks[:antal] if t.art == "tid"]
    if len(tider) > 1:
        raise _Aaben("FLERE_DATOER")
    for t in tider:
        aar = _aarstal(t.ord)
        if len(aar) > 1 and aar[0] > aar[-1]:
            raise _Aaben()


_ROLLE = re.compile(
    r"(?:(?:general|oberst|premier|sekond|second|kaptajn|vice|over|under|stift|gehejme|geheime)-)?"
    r"[^\W\d_]*(?:amtmand|lensmand|høvedsmand|rådmand|raadmand|mester|marskal|skænk|kammerherre|junker|løjtnant"
    r"|lieutenant|major|oberst|general|kaptajn|kaptain|capitain|fændrik|kornet|admiral|kommandør|adjudant|raad|råd"
    r"|foged|dommer|provst|biskop|forvalter|inspektør|assessor|deputeret|gesandt|minister|direktør|præsident"
    r"|skriver|sekretær|secretair|kansler|drost|rektor|professor|page|officer|rider|førster|kannik|prior|priorinde"
    r"|abbed|abbedisse|hofdame|væbner|ridder|præst|kurator|tolder|kasserer|bogholder|fiskal)")

# Ejerformsord og forlening. Ord på listerne tæller aldrig som en del af et godsnavn.
_FORLENING = re.compile(r"\b(?:forlen\w*|lensmand\w*|len|lenet|lehn|lehen)\b")
_EJERFORM_EKSTRA = re.compile(
    r"\b(?:leje|lejet|lejer|lejeren|lejede|lejemaa?l|lejemål|bortforpagt\w*|halv|halve|halvt|halvdel\w*"
    r"|(?:tredje|fjerde|femte|sjette|syvende|ottende)del\w*|part|parten|parter|parterne|anpart\w*|fælles\w*|udlæg\w*"
    r"|medbesid\w*)\b")
_EJERFORMSORD = re.compile(
    r"pant(?:e|et|er|ebrev|ebrevet|haver|haveren|haverske|sat|satte|sættelse|sætning|sætte)?|bortpant\w*|udlagt"
    r"|medeje\w*|halvpart\w*|andel(?:e|en|ene|s)?|sammen|forpagt\w*")

# Ord, der aldrig er en del af et navn, heller ikke med stort: titler, familie, tid, stand og småord.
# Fælles for gods, organisation, sted og ægtefælle (sammen med roller og ejerformsord, se _aldrig_navn).
_IKKE_NAVN = frozenset("""
greve greven grevinde baron baronen baronesse lensgreve lensbaron friherre friherreinde komtesse comtesse hr frk fru
frøken jomfru enkefru enkebaronesse kong konge kongen dronning dronningen prins prinsen prinsesse prinsessen hertug
hertugen hertuginde hertuginden fyrste fyrsten fyrstinde kejser kejseren kejserinde
datter dtr søn barn børn fader faderen broder broderen moder moderen søster søsteren svoger hustru hustruen enke enken
enkemand
aaret året aar år alderen dagen maaneden måneden julen juledag paasken påsken paaskedag påskedag pinsedag nytaarsdag
nytårsdag foraaret foråret sommeren efteraaret efteråret vinteren mandag tirsdag onsdag torsdag fredag lørdag løverdag
søndag
født død døbt begravet gift ugift viet skilt barnløs tjeneste tjenesten pension reserve reserven ventepenge naade nåde
unaade unåde afsked afskediget fradømt rejse rejsen slaget barsel barselseng fangenskab fængsel krigen sygdom
doktor dr magister mag handelsmand købmand godsejer proprietær forpagter kusine kusinen fætter niece nevø svigerinde
den det en et de sin sit sine hans hendes samme og eller samt i paa på ved med til af over efter fra siden
""".split())
_MAANEDSORD = frozenset(
    "januar februar marts april maj juni juli august september oktober november december".split())


def _aldrig_navn(o: str) -> bool:
    return bool(o in _IKKE_NAVN or o in _navneregel.TITELORD or _ROLLE.fullmatch(o) or _EJERFORMSORD.fullmatch(o)
                or _EJERFORM_EKSTRA.fullmatch(o) or _FORLENING.fullmatch(o))


# Et godsnavn godtages kun, når noget viser, at det er et navn (se `_godsnavn` og `_ejer`).
# Desuden aldrig kernen i et godsnavn.
_IKKE_GODSNAVN = frozenset("""
el ejer ejere ejeren ejede ejet ejerinde herre herren frue besidder besiddere godsejer havde besad købte købt arvede
arvet solgte solgt fik erhvervede erhvervet overtog skødede tilskødet godset godser godserne hovedgården
hovedgaarden indtil før senere tidligere ligeledes også ogsaa tillige derefter da hvor som var blev nævnt skrev sig
arving arvinger sogn herred amt kreds døden dødsdagen
""".split())
# Arten af det ejede er aldrig alene et navn.
_ARTSORD = frozenset("""
gaard gaarde gaarden gård gårde gården hus huse huset jord jorder jorden mølle møller møllen skov skove skoven tiende
tiender penge gods slot slottet kloster klosteret hovedgaard hovedgård kirke kirken kirker eng enge mark marker bol
fæste arvefæste sæde enkesæde herresæde majorat majoratet fideikommis fideikommisset grevskab grevskabet baroni
baroniet stamhus stamhuset landsby landsbyen købstad købstaden sum rente renter gave morgengave arv ejendom ejendommen
""".split())
# Et godsnavn på flere ord: forled, ét kerneord og evt. et efterled. Ellers kunne et ukendt udsagnsord med stort
# (»Afstod Prøvegaard«) glide med ind i navnet. Hverken forled eller efterled er et navn alene.
_FORLED = frozenset("""
store lille gammel gamle ny nye øster vester nørre sønder nør over neder nedre øvre sankt gross groß klein alt neu
hohen nieder ober grevskabet baroniet stamhuset
""".split())
_GODSFORLED = ("grevskabet", "baroniet", "stamhuset")  # forled, der selv siger, at et gods følger
_EFTERLED = ("gaard", "gård", "kloster", "slot", "hovedgaard", "hovedgård")
_GODSENDELSE = re.compile(
    r"(?:\w+-)*\w{2,}(?:gaard|gård|holm|lund|borg|dal|bjerg|bjærg|lev|rup|by|holt|næs|vold|sø|havn|rød|løkke|skov|kilde)")
# Sammensat len (»Prøvelen«) er en forlening, ikke et ejerforhold; »-dalen«, »-møllen« o.l. er ikke len.
_LEN_SAMMENSAT = re.compile(r"\b\w+(?:(?<!l)(?<!da)(?<!de)(?<!ki)(?<!sa)len|lehn)\b")
_BROEK = re.compile(r"[½⅓¼⅔¾]|(?<![0-9/])(?:1/[234]|2/3|3/4)(?![0-9/])")


def kraever_ejerform(tekst: str) -> bool:
    """Siger teksten pant, forlening, leje, forpagtning eller andel? Reglen standser ved det første, den ikke kan læse
    (»i pant s.å.« giver koden REST), så ordene søges for sig. Et ord med stort tæller kun, når det selv er et af dem
    (»Pantegaard« er ikke pant)."""
    ordlister = (_FORLENING, _EJERFORM_EKSTRA, _EJERFORMSORD)
    ordene = []
    for o in re.findall(rf"(?:{_BOGSTAV})+", unicodedata.normalize("NFC", tekst)):
        lille = _norm(o)
        if not o[0].isupper() or any(liste.fullmatch(lille) for liste in ordlister):
            ordene.append(lille)
    smaa = " ".join(ordene)
    return bool(_BROEK.search(tekst) or _FORLENING.search(smaa) or _LEN_SAMMENSAT.search(_norm(tekst))
                or _EJERFORM_EKSTRA.search(smaa) or _regler.foreslaa_rolle(smaa).periode is not None)


def _godsnavn(r: _Raekke, i: int) -> tuple[int, bool]:
    """Positionen efter godsnavnet fra i (eller i selv), og om formen alene viser, at det er et godsnavn."""
    j, bevis = i, False
    while r.stort_ord(j) and r.ord(j) in _FORLED:
        bevis = bevis or r.ord(j) in _GODSFORLED
        j += 1
    if not _er_godsord(r, j):
        return i, False
    bevis = bevis or bool(_GODSENDELSE.fullmatch(r.ord(j)))
    j += 1
    if r.ord(j) in _EFTERLED and r.stort_ord(j):
        bevis, j = True, j + 1
    return j, bevis


def _er_godsord(r: _Raekke, i: int) -> bool:
    if not r.stort_ord(i):
        return False
    o = r.toks[i].ord
    return (len(o) > 1 and o not in _IKKE_GODSNAVN and o not in _ARTSORD 
            and o not in _MAANEDSORD and not o.startswith("halv") and not _aldrig_navn(o))


_STEDMAERKER_PUNKTUM = ("s", "h", "a", "kr")
_STEDMAERKER = ("sogn", "herred", "amt", "kreds")
_KIRKEORD = ("kirke", "kapel", "kirkegaard", "kirkegård", "domkirke", "sogn", "kloster")


# Et sted uden mærke godtages kun, når sidste ord viser, at det er et sted (ikke »i Stilhed«, »ved Drukning«).
_STEDENDELSE = re.compile(
    r"(?:\w+-)*\w{2,}(?:by|købing|rup|lev|holm|gaard|gård|borg|burg|havn|lund|sted|bjerg|bjærg|dal|næs|holt|rød|sø|kilde|kirke"
    r"|kapel|kirkegaard|kirkegård|kloster)")
_KENDTE_BYER = frozenset("""
københavn odense aarhus århus aalborg ålborg randers roskilde ribe viborg kiel hamburg paris london altona sorø
horsens vejle kolding helsingør slesvig flensborg
""".split())


def _ligner_sted(o: str) -> bool:
    return bool(o in _KIRKEORD or o in _KENDTE_BYER or _STEDENDELSE.fullmatch(o))


def _stedord(r: _Raekke, i: int) -> bool:
    if not r.stort_ord(i):
        return False
    o = r.toks[i].ord
    return len(o) > 1 and o not in _MAANEDSORD and not _aldrig_navn(o)


def _sted_led(r: _Raekke, i: int, kraev_maerke: bool) -> int:
    """Ét stedled fra i: store ord og evt. mærke (»S.«, »Herred«). Returnerer positionen efter, eller i selv."""
    j = i
    while _stedord(r, j) and r.ord(j) not in _STEDMAERKER and not (
            r.ord(j) in _STEDMAERKER_PUNKTUM and r.ord(j + 1) == "."):
        j += 1
    if j == i:
        return i
    if r.ord(j) in _STEDMAERKER_PUNKTUM and r.ord(j + 1) == "." and r.klistret(j + 1):
        return j + 2
    if r.ord(j) in _STEDMAERKER or (not kraev_maerke and r.art(j) == "ord" and r.ord(j) in _KIRKEORD):
        return j + 1
    kirker = sum(r.ord(k).endswith(("kirke", "kapel")) for k in range(i, j))  # to kirker er to steder
    alene = j - i == 1 and r.ord(i) in _KIRKEORD  # »i Kirke« siger ikke hvilken
    return j if not kraev_maerke and not alene and kirker < 2 and _ligner_sted(r.ord(j - 1)) else i


def _sted(r: _Raekke, i: int, kraev_maerke: bool) -> int:
    """Et sted fra i, evt. med flere mærkede led efter komma. Returnerer positionen efter, eller i selv."""
    j = _sted_led(r, i, kraev_maerke)
    while j > i and r.ord(j) == ",":
        k = _sted_led(r, j + 1, True)
        if k == j + 1:
            break
        j = k
    return j


def _rest_efter(r: _Raekke, i: int) -> _Aaben:
    """Koden for det, reglen ikke kunne læse fra i: endnu et navn, eller bare rest."""
    if r.ord(i) in (",", "og", "samt", "eller", "med", "&"):
        j = i + 1
        while r.ord(j) in ("til", "i", "paa", "på", "over", "ved"):
            j += 1
        if r.stort_ord(j) and len(r.toks[j].ord) > 1:
            return _Aaben("FLERE_NAVNE")
    return _Aaben()


# ---------------------------------------------------------------- ejerskab og erhvervelse

_EJERFRASER = ("ejer af", "ejer til", "herre til", "til", "ejede", "ejer", "besad")
_MAADER = ("købte", "arvede", "erhvervede")


_NAVNGIVENDE_FRASER = ("ejer af", "ejer til", "herre til", "til")  # efter dem er et ukendt ord et godsnavn


def _ejer(slags: str, r: _Raekke) -> tuple[dict, None]:
    rest = list(r.tekst)
    for i, t in enumerate(r.toks):
        if _er_godsord(r, i):
            rest[t.fra:t.til] = " " * (t.til - t.fra)
    uden_navn = _norm("".join(rest))  # nøgleordene prøves på teksten uden navnet (»Pantegaard« er ikke pant)
    if _FORLENING.search(uden_navn) or _LEN_SAMMENSAT.search(_norm(r.tekst)):
        raise _Aaben("FORLENING")
    if _EJERFORM_EKSTRA.search(uden_navn) or _regler.foreslaa_rolle(uden_navn).periode is not None:
        raise _Aaben("EJERFORM")
    _tider(r)

    dele: dict = {}
    i, frase, navngivet = 0, False, False
    while i < len(r):
        n = 0 if frase else r.frase(i, _EJERFRASER)
        if n:
            navngivet = " ".join(r.ord(i + k) for k in range(n)) in _NAVNGIVENDE_FRASER
            frase, i = True, i + n
        elif r.art(i) == "tid":
            dele["periode"], i = r.span(i, i), i + 1
        elif slags == "erhvervelse" and "maade" not in dele and r.ord(i) in _MAADER:
            dele["maade"], i = r.span(i, i), i + 1
        elif r.ord(i) == "i" and r.art(i + 1) == "tid":
            i += 1
        else:
            break
    if frase and "maade" in dele:  # »købte til Prøvegaard« kan være et køb til godset
        raise _Aaben()

    j, bevis = _godsnavn(r, i)
    if j == i or not (bevis or navngivet):
        raise _Aaben()
    dele["navn"], i = r.span(i, j - 1), j

    while i < len(r):
        start = i + 1 if r.ord(i) in (",", "i", "paa", "på") else i
        parentes = r.ord(start) == "("
        k = start + 1 if parentes else start
        if "periode" not in dele and r.art(k) == "tid" and r.ord(i) not in ("paa", "på"):
            navn_del, slut = "periode", k + 1
        elif "sted" not in dele and (parentes or start > i):
            navn_del, slut = "sted", _sted(r, k, True)
        else:
            raise _rest_efter(r, i)
        if slut == k or (parentes and r.ord(slut) != ")"):
            raise _rest_efter(r, i)
        dele[navn_del], i = r.span(k, slut - 1), slut + 1 if parentes else slut
    return dele, None


# ---------------------------------------------------------------- embeder

_AFSKEDSFRASER = ("fik afsked som", "fik sin afsked som", "tog sin afsked som", "tog afsked som", "afsked som", "afskediget som",
                  "fratrådte som", "fratraadte som")
_UDNAEVNELSESFRASER = ("blev udnævnt til", "udnævnt til", "udnævntes til", "beskikket til", "udnævntes", "udnævnt",
                       "beskikket", "blev")
# Et organisationsnavn skal slutte på ét og kun ét ord for en institution (»Prøve Regiment«, »Prøveamt«).
_INSTITUTIONSORD = frozenset("""
amt amtet stift stiftet len lenet lehn birk herred regiment regimentet kloster domkapitel kompagni kancelli kancelliet
kammer kammeret kollegium kollegiet kommission kommissionen korps corps bataillon eskadron garde garden ret retten
""".split())
_INSTITUTIONSENDELSE = re.compile(
    r"\w{4,}amt(?:et)?"  # »Gesamt« er ikke et amt
    r"|\w+(?:stift(?:et)?|herred|regiment(?:et)?|kloster|domkapitel|kompagni|kancelli(?:et)?|kammer(?:et)?|kollegium"
    r"|kollegiet|kommission(?:en)?|korps|corps|bataillon|eskadron|garden?|birk)"
    r"|\w*(?:højeste|over|hof|lands|stifts|skifte|sø|krigs)ret(?:ten)?")


def _er_institution(o: str) -> bool:
    return o in _INSTITUTIONSORD or bool(_INSTITUTIONSENDELSE.fullmatch(o))


def _er_orgord(r: _Raekke, i: int) -> bool:
    if not r.stort_ord(i):
        return False
    o = r.toks[i].ord
    return len(o) > 1 and o != "frue" and o not in _MAANEDSORD and not _aldrig_navn(o)


def _embede(slags: str, r: _Raekke) -> tuple[dict, str | None]:
    roller = sum(1 for t in r.toks if t.art == "ord" and _ROLLE.fullmatch(t.ord))
    if roller != 1:
        raise _Aaben("FLERE_EMBEDER" if roller else "ROLLE_MANGLER")
    _tider(r)

    dele: dict = {}
    form = frase = None
    afventer = set()  # »til« efter »udnævnt«, »som« efter »nævnt«
    i = 0
    while i < len(r) and not (r.art(i) == "ord" and _ROLLE.fullmatch(r.ord(i))):
        n = 0 if frase else r.frase(i, _AFSKEDSFRASER if slags == "afsked" else _UDNAEVNELSESFRASER)
        if n:
            frase = r.ord(i + n - 1)
            if frase in ("udnævnt", "udnævntes", "beskikket"):
                afventer.add("til")
            i += n
        elif r.art(i) == "tid" and "periode" not in dele:
            dele["periode"], i = r.span(i, i), i + 1
        elif r.ord(i) in ("i", "den") and r.art(i + 1) == "tid":
            i += 1
        elif slags not in ("udnaevnelse", "afsked") and not form and r.ord(i) in ("var", "nævnt"):
            form = "naevnt"
            if r.ord(i) == "nævnt":
                afventer.add("som")
            i += 1
        elif r.ord(i) in afventer:
            afventer.discard(r.ord(i))
            i += 1
        else:
            raise _rest_efter(r, i)
    if i == len(r) or (slags == "afsked" and not frase):
        raise _Aaben()
    dele["rolle"], i = r.span(i, i), i + 1

    while i < len(r):
        if "periode" not in dele and r.art(i) == "tid":
            dele["periode"], i = r.span(i, i), i + 1
        elif "periode" not in dele and r.ord(i) in ("i", "den") and r.art(i + 1) == "tid":
            i += 1
        elif ("periode" not in dele and r.ord(i) == "(" and r.art(i + 1) == "tid" and r.ord(i + 2) == ")"
              and re.fullmatch(_DOBBELT, r.ord(i + 1))):
            dele["periode"], i = r.span(i + 1, i + 1), i + 3
        elif "navn" not in dele and r.ord(i) in ("i", "over", "paa", "på", "ved") and _er_orgord(r, i + 1):
            j = i + 1
            while _er_orgord(r, j):
                j += 1
            if r.art(j) == "ord" and r.ord(j) in _INSTITUTIONSORD:
                j += 1
            inst = [_er_institution(r.ord(k)) for k in range(i + 1, j)]
            sidste = r.ord(j - 1)
            alene = j - i == 2 and sidste in _INSTITUTIONSORD  # »ved Regimentet« siger ikke hvilket
            to_navne = sidste not in _INSTITUTIONSORD and any(_ligner_sted(r.ord(k)) for k in range(i + 1, j - 1))
            if sum(inst) != 1 or not inst[-1] or alene or to_navne:
                raise _Aaben()
            dele["navn"], i = r.span(i + 1, j - 1), j
        else:
            raise _rest_efter(r, i)
    return dele, form


# ---------------------------------------------------------------- dato med sted og vielse

_DATOPRAEFIKS = {
    "begravelse": ("begr.", "begravet"),
    "dåb": ("døbt", "dbt.", "dåb", "daab"),
    "fødsel": ("født", "f.", "*"),
    "død": ("død", "døde", "d.", "†"),
}
_STEDFORHOLD = ("i", "paa", "på", "ved", "over")


def _dato_og_sted(r: _Raekke, i: int, slut: int, dele: dict) -> None:
    """Ordene i:slut skal være højst én dato og højst ét sted."""
    while i < slut:
        if r.ord(i) == "," and dele:
            i += 1
            continue
        k = i + 1 if r.ord(i) in _STEDFORHOLD else i
        if r.art(i) == "tid" or (r.ord(i) in ("i", "den") and r.art(i + 1) == "tid"):
            i += r.art(i) != "tid"
            if "dato" in dele:
                raise _Aaben("FLERE_DATOER")
            aar = _aarstal(r.ord(i))
            if len(aar) > 1:
                raise _Aaben("FLERE_DATOER")
            if re.search(rf"{_STREG}|†|\btil\b", r.ord(i)):
                raise _Aaben()
            dele["dato"], i = r.span(i, i), i + 1
        elif "sted" not in dele and r.art(k) == "relsted":
            dele["sted"], i = r.span(k, k), k + 1
        elif "sted" not in dele and k > i and (j := _sted(r, k, False)) > k:
            dele["sted"], i = r.span(k, j - 1), j
        else:
            raise _Aaben()


def _dato(slags: str, r: _Raekke) -> tuple[dict, None]:
    _tider(r)
    dele: dict = {}
    _dato_og_sted(r, 1 if r.ord(0) in _DATOPRAEFIKS[slags] else 0, len(r), dele)
    if not dele:
        raise _Aaben()
    return dele, None


# Titler foran ægtefællens navn springes over (det gør roller som »Amtmand« også).
_TITELORD = _navneregel.TITELORD | frozenset(
    "frk. frk frøken fru frue jomfru enkefru enkebaronesse enken hr. lensbaron fyrste fyrstinde".split())
_PARTIKLER = _navneregel.PARTIKLER
_PATRONYM = re.compile(r"\w{2,}(?:sen|datter|son|søn|dtr)")
# Halen efter ægtefællens navn er hendes egne data; kun disse indledninger regnes for hale.
_HALE = re.compile(r"(?:f\.|født\b|†|\*|d\.|død\b|datter af\b|dtr\.\s?af\b|søn af\b|enke\b|F\.:)")
# Nævner halen en vielse, kan den være parrets egen; så gættes der ikke.
_HALE_VIELSE = re.compile(
    r"(?i:\b(?:gift|vie[dt]|viel|bryllup|ægte|copul|trolov|formæl)|\bgang\b|\b(?:anden|2den|tredje)\s+(?:hustru|mand|husbond)\b)|\bg\.|\b[gG]m\.|\bG\.\s?m\.|[°º]")
# Et led i halen, der selv begynder med en dato, er ikke tydeligt hendes (»…, f. 1680, 3. maj 1700«).
_HALE_DATO = re.compile(rf"[,;]\s*(?:(?:den|i)\s+)?(?:{_TID})")
_HALE_TID = re.compile(_TID)
# Et nyt navn efter punktum eller semikolon i halen kan være endnu en ægtefælle.
_HALE_NYT_NAVN = re.compile(r"[.;]\s+[A-ZÆØÅÄÖÜ][\w-]+\s+[A-ZÆØÅÄÖÜ][\w-]+")
_FOEDT_ELLER_DOED = re.compile(r"(?:(?<![^\W\d_])[fd]\.|†|\*)\s*$")


def _navneled(r: _Raekke, i: int) -> bool:
    if not r.stort_ord(i):
        return False
    o = r.toks[i].ord
    return len(o) > 1 and not _aldrig_navn(o) and o not in _KIRKEORD and not o.endswith(("kirke", "kapel"))


def _aegtefaelle(r: _Raekke, i: int, dele: dict) -> None:
    while r.ord(i) is not None and (r.ord(i) in _TITELORD or _ROLLE.fullmatch(r.ord(i))):
        i += 1
    j, sidste, led, tegn = i, None, 0, False  # tegn: partikel, slægtsled eller forbogstav
    while j < len(r):
        k = j
        while sidste is not None and r.ord(k) in _PARTIKLER:
            k += 1
        if _navneled(r, k):
            tegn = tegn or k > j or bool(_PATRONYM.fullmatch(r.ord(k)))
            sidste, led, j = k, led + 1, k + 1
        elif r.stort_ord(j) and len(r.ord(j)) == 1 and r.ord(j + 1) == "." and _navneled(r, j + 2):
            tegn, led, j = True, led + 1, j + 2  # forbogstav
        else:
            break
    # to ord med stort viser ikke alene et navn (»m. Kongelig Bevilling«)
    if led < 2 or not tegn:
        raise _Aaben()
    dele["aegtefaelle"] = r.span(i, sidste)

    i = sidste + 1
    if i >= len(r):
        return
    if r.ord(i) in _OG and r.stort_ord(i + 1):
        raise _Aaben("FLERE_NAVNE")
    if any(r.ord(k) in _VIELSESBINDEORD or (r.ord(k) in _OG and r.stort_ord(k + 1)) for k in range(i, len(r))):
        raise _Aaben()  # endnu et »m.« eller »og <navn>« i halen kan være endnu en ægtefælle
    if r.ord(i) in (",", ";", "("):
        i += 1
    if i >= len(r):
        raise _Aaben()
    hale = unicodedata.normalize("NFC", r.tekst[r.toks[i].fra:])
    if not _HALE.match(hale) or _HALE_VIELSE.search(hale) or _HALE_DATO.search(hale) or _HALE_NYT_NAVN.search(hale):
        raise _Aaben()
    # uden dato i hovedet kunne et løst årstal i halen være vielsens
    if "dato" not in dele and any(not _FOEDT_ELLER_DOED.search(hale[:t.start()]) for t in _HALE_TID.finditer(hale)):
        raise _Aaben()


_VIELSESBINDEORD = ("m.", "med", "gm.")
_OG = ("og", "samt", "&", "eller")


def _vielse(r: _Raekke) -> tuple[dict, None]:
    m = next((i for i, t in enumerate(r.toks) if t.ord in _VIELSESBINDEORD), None)
    hoved = len(r) if m is None else m
    _tider(r, hoved)  # hendes datoer efter »m.« må aldrig blive vielsens
    dele: dict = {}
    ordinaler = [i for i in range(hoved) if r.art(i) == "ordinal"]
    i = 1 if r.ord(0) in ("g.", "gift", "viet") else 0
    if len(ordinaler) > 1 or not len(r):
        raise _Aaben()
    if ordinaler:
        _dato_og_sted(r, i, ordinaler[0], dele)
        i = ordinaler[0] + 1
    _dato_og_sted(r, i, hoved, dele)
    if m is not None:
        _aegtefaelle(r, m + 1, dele)
    return dele, None


# ---------------------------------------------------------------- de to indgange

def del_op(slags: str, tekst: str) -> dict:
    """Delene af ét forslag, eller `aaben` med en kode og ingen dele."""
    if slags not in DELE:
        raise UdsnitFejl("FAKTATILLAEG_SLAGS_UKENDT")
    if not DELE[slags]:
        return {"dele": {}, "form": None, "aaben": None}
    try:
        if slags in _GODSSLAGS and _BROEK.search(tekst):  # før opdelingen: »1/2 1700« ligner ellers en dato
            raise _Aaben("EJERFORM")
        r = _Raekke(tekst)
        if slags in _GODSSLAGS:
            dele, form = _ejer(slags, r)
        elif slags in _EMBEDSSLAGS:
            dele, form = _embede(slags, r)
        elif slags == "vielse":
            dele, form = _vielse(r)
        else:
            dele, form = _dato(slags, r)
    except _Aaben as a:
        return {"dele": {}, "form": None, "aaben": a.kode}
    udsnit = {"dele": dele, "form": form, "aaben": None}
    if not _gyldigt(slags, tekst, udsnit):
        return {"dele": {}, "form": None, "aaben": "REST"}
    return udsnit


_STEDFORKORTELSE = re.compile(r"(?<![^\W\d_])(?:s|h|a|kr|st|smst)\.$")


# Et navn må slutte med punktum efter et ordenstal (»kong Ib 7.«) eller en kendt forkortelse (»Prøve Dragonreg.«).
_NAVNESLUT = re.compile(
    r"(?:(?<![0-9])[0-9]{1,3}|\w*(?:reg|regt|rgmt|regim|batl|bataill|komp|eskadr|kommiss|koll)"
    r"|(?<![^\W\d_])(?:bat|comp|esk|brig|div|inf|kav|drag|art|komm|dep|distr|dir))\.$")


def _parentes_indeni(ud: str) -> bool:
    """Udsnittet slutter med »)«, og parentesen begynder inde i det: »1700 (30. maj)«."""
    dybde = 0
    for c in ud:
        dybde += (c == "(") - (c == ")")
        if dybde < 0:
            return False
    return dybde == 0 and ud.endswith(")") and "(" in ud[1:]


def _kanter_ok(navn: str, ud: str) -> bool:
    """Ingen tegnsætning i kanten, bortset fra det, der hører til: »-1700«, »1410-†«, »Opdigt S.«, »s.st.«."""
    foerste, sidste = ud[0], ud[-1]
    if navn in ("dato", "periode"):
        return ((_ordtegn(foerste) or bool(re.match(_STREG, foerste)))
                and (_ordtegn(sidste) or sidste == "†" or bool(re.match(_STREG, sidste)) or _parentes_indeni(ud)))
    forkortet = {"sted": _STEDFORKORTELSE, "navn": _NAVNESLUT, "aegtefaelle": _NAVNESLUT}.get(navn)
    return _ordtegn(foerste) and (_ordtegn(sidste) or bool(forkortet and forkortet.search(_norm(ud))))


def _gyldigt(slags: str, tekst: str, udsnit: dict) -> bool:
    if not isinstance(udsnit, dict):
        return False
    if "grund" in udsnit:
        grund, samme = udsnit["grund"], udsnit.get("samme_som")
        return (set(udsnit) <= {"grund", "hvorfor", "samme_som"} and grund in GRUNDE
                and (grund != "intet_embede" or slags in _EMBEDSSLAGS)
                and (grund != "ikke_et_gods" or slags in _GODSSLAGS)
                and ("samme_som" in udsnit) == (grund == "samme_som_andet_forslag")
                and ("samme_som" not in udsnit or (isinstance(samme, str) and bool(samme))))
    if "flere" in udsnit:  # flere godser eller embeder i samme forslag, hvert sæt for sig
        saet = udsnit["flere"]
        return (slags in _GODSSLAGS + _EMBEDSSLAGS and set(udsnit) <= {"flere", "hvorfor"} and isinstance(saet, list)
                and len(saet) >= 2
                and all(isinstance(x, dict) and set(x) <= {"dele", "form", "laest", "hvorfor", *_AFGOERELSER}
                        and _gyldigt(slags, tekst, x) for x in saet))
    if (not set(udsnit) <= {"dele", "form", "aaben", "hvorfor", "laest", *_AFGOERELSER}
            or not isinstance(udsnit.get("dele"), dict)):
        return False
    if "ejerform" in udsnit and not (slags in _GODSSLAGS and udsnit["ejerform"] in EJERFORMER):
        return False
    if "art" in udsnit and not (slags in _GODSSLAGS and udsnit["art"] in (None, *ARTER)):
        return False
    if "maal" in udsnit and not (slags in _GODSSLAGS + _EMBEDSSLAGS and slags != "afsked" and type(udsnit["maal"]) is int):
        return False
    dele, form, aaben = udsnit["dele"], udsnit.get("form"), udsnit.get("aaben")
    if form not in (None, "naevnt") or (form and slags not in _EMBEDSSLAGS):
        return False
    laest = udsnit.get("laest", {})
    if "laest" in udsnit and not _laest_gyldigt(slags, udsnit):
        return False
    if aaben is not None:
        return aaben in AABEN and not dele and form is None and not laest
    # Et godsnavn skal stå i teksten; en rolle må være læst (ejefald, flertal).
    if ((slags in _GODSSLAGS and "navn" not in dele)
            or (slags in _EMBEDSSLAGS and "rolle" not in dele and "rolle" not in laest)):
        return False
    spaend = []
    for navn, v in dele.items():
        if navn not in DELE[slags] or not isinstance(v, (list, tuple)) or len(v) != 2 or any(type(x) is not int for x in v):
            return False
        fra, til = v
        if not 0 <= fra < til <= len(tekst):
            return False
        ud = tekst[fra:til]
        if not _kanter_ok(navn, ud) or not any(c.isalnum() or c == "†" for c in ud):
            return False
        if navn in ("navn", "rolle", "aegtefaelle") and _AAR4.search(ud):  # perioden hører ikke til navnet
            return False
        if _skaerer(tekst, fra) or _skaerer(tekst, til):
            return False
        spaend.append((fra, til))
    spaend.sort()
    return all(a[1] <= b[0] for a, b in zip(spaend, spaend[1:]))


def _laest_gyldigt(slags: str, udsnit: dict) -> bool:
    """`laest`: det, Claude har læst, men ikke kan klippe ud af teksten. Altid med `hvorfor`."""
    laest, hvorfor = udsnit["laest"], udsnit.get("hvorfor")
    return bool(isinstance(laest, dict) and laest and isinstance(hvorfor, str) and hvorfor.strip()) and all(
        navn in DELE[slags] + _LAEST_UDOVER_DELE.get(slags, ()) and navn not in udsnit["dele"] and isinstance(v, str) and any(c.isalnum() for c in v)
        and not (navn in ("navn", "rolle", "aegtefaelle") and _AAR4.search(v)) for navn, v in laest.items())


def tjek_udsnit(slags: str, tekst: str, udsnit: dict) -> None:
    """Afviser et udsnit, der ikke er ordrette, hele ord i teksten under de delnavne, `slags` har. Kun `laest` må
    bære ord, teksten ikke har."""
    if slags not in DELE:
        raise UdsnitFejl("FAKTATILLAEG_SLAGS_UKENDT")
    if not _gyldigt(slags, tekst, udsnit):
        raise UdsnitFejl("FAKTATILLAEG_UDSNIT_UGYLDIGT")

"""7b L2/L3, opgave 5: sammenligning, dækning og kommandoen (designets afsnit 5.3, 6 og 8).

Hvert forslag i udtrækket ender som præcis én række i planen eller tælles uden for den. En række er `skriv`, `kort`
eller `grund` med en kode fra den lukkede liste `KODER`. Tvivl bliver et kort, aldrig `skriv`.

Rækkefølgen pr. forslag, den første der passer vinder:
  1. sorteringens grund; 2. gruppen er ikke død (eller privat); 3. `unresolved`; 4. vielse uden tekst;
  5. en værdi af kun tegn; 6. udsnit (regler, ellers Claudes svar i udsnit.json, kun for de åbne);
  7. opslag og sammenligning med databasen.
Derefter, på alle rækker: en modstrid på et gods smitter alt, der ville blive skrevet på godset, og der skrives ikke på
en kladde eller et alias. Så holdes forslagene op mod hinanden (kun inden for samme samme_som-gruppe eller familie):
gentagelser, titel mod embede, embede mod udnævnelse og afsked. Til sidst prøver `tjek_daekning` den færdige plan.

udsnit.json: hvert svar bærer forslagets `version` og en `hvorfor` på yderste niveau, også ved `flere` og `grund`;
rækken viser den som `afgjort`, når svaret er brugt, ellers `afvist_af_vaern`. `laest` er dele, Claude har læst, men ikke kan klippe ud af teksten; planen
sammenligner med dem, og rækken viser dem. Et opdelt svar kan erstatte reglernes opdeling og kan vælge `ejerform`,
`maal` og `art`; en `grund` kan gives til enhver række, der ellers ville blive skrevet eller være et kort. Ingen af
delene kommer uden om værnene (`_vaern`): levende eller private, kladde og alias, og basens egne oplysninger.

Planen er en oversigt til tal og eftersyn. Den er ikke et manifest og kan ikke skrives i databasen.

Kommandoen (læser kun en lokal kopi; stdout og fejl er kun koder og antal):
  PGHOST=/tmp PGDATABASE=<kopi> python3 faktatillaeg.py udtraek --mappe <privat mappe> --import-key <nøgle>
  python3 faktatillaeg.py plan --mappe <privat mappe>
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import unicodedata
from collections import Counter
from dataclasses import dataclass, field, replace
from pathlib import Path

import faktatillaeg_opslag
import faktatillaeg_sorter
import faktatillaeg_udsnit
from private_io import check_private_path, write_private_replace

HER = Path(__file__).resolve().parent
SQL = HER / "faktatillaeg_udtraek.sql"
FORMAT_UDTRAEK = "daa-faktatillaeg-udtraek/1"
FORMAT_PLAN = "daa-faktatillaeg-plan/1"
_LISTER = ("forslag", "personer", "fakta", "familier", "forhold", "godser", "organisationer", "steder")

#: Planens lukkede liste. En kode uden for den stopper.
KODER = {
    "skriv": ("NY", "BEKRAEFTER", "NYT_GODS", "NY_ORGANISATION"),
    "kort": ("AABENT_UDSNIT", "UAFKLARET", "TRUKKET_TILBAGE", "UDEN_KONKLUSION", "ANDEN_VAERDI", "DELVIS_ENS",
             "FLERE_FAKTA", "TITEL_ELLER_EMBEDE", "ANDEN_PERIODE", "AFSKED_ALENE", "FLERE_FAMILIER",
             "AEGTEFAELLE_ANDET_NAVN", "AEGTEFAELLE_UDEN_NAVN", "PARTNER_IKKE_DOED", "GRUPPEMEDLEM_IKKE_DOEDT",
             "DATO_MANGLER", "GODS_FLERE", "GODS_MODSTRID", "ORGANISATION_FLERE", "PERSON_KLADDE_ELLER_ALIAS"),
    "grund": ("findes_i_forvejen", "samme_som_andet_forslag", "bliver_i_biografien", "indtastet_i_redaktionen",
              "person_findes_i_forvejen", "person_ukendt", "ingen_familie_med_begge", "ingen_dato_eller_sted",
              "om_en_anden", "ikke_et_gods", "intet_embede", "ikke_bygget", "afvist"),
}
_VAERST = ("kort", "skriv", "grund")  # en række med flere delresultater får det første af disse, den har
_FELTER = ("udfald", "kode", "maal", "dele", "laest", "form", "findes", "sted_id", "sted_mangler", "ejerform", "afgjort",
           "valgt_maal", "samme_som", "afvist_af_vaern", "afvist_begrundelse")
# Kort, ingen afgørelse i udsnit.json kan fjerne: dem afgør kun projektejeren (kladde og alias ses på personen).
_VAERNEDE = ("GRUPPEMEDLEM_IKKE_DOEDT", "PARTNER_IKKE_DOED", "TRUKKET_TILBAGE", "UDEN_KONKLUSION", "ANDEN_VAERDI",
             "FLERE_FAKTA")

# Én værdi pr. person; vielsen har én pr. familie. Resten kan have flere.
ENKELT_PR_PERSON = ("fødsel", "død", "dåb", "begravelse", "floruit")
_ENKELT = (*ENKELT_PR_PERSON, "vielse")
_FAKTASLAGS = ("titel", "tilnavn", "dekoration", *ENKELT_PR_PERSON)
_ALDRIG_SKRIV = ("fødsel", "død")
_MED_DATO = ("begravelse", "dåb", "fødsel", "død", "vielse")
_MED_STREG = ("begravelse", "dåb", "fødsel", "død")  # »1700« og »1700-« er ikke samme dato
_MED_DELVIS = ("titel", "tilnavn", "dekoration")
_GODS = ("ejerskab", "erhvervelse")
_EMBEDE = ("embede", "hofembede", "grad", "tjeneste", "udnaevnelse")  # »afsked« opretter aldrig noget

#: Listen i packages/core/src/adelsTitler.ts og de fyrstelige titler. Testen læser TS-filen.
ADELS_TITLER = frozenset("""
greve grevinde komtesse comtesse lensgreve lensgrevinde baron baronesse friherre friherreinde rigsgreve rigsgrevinde
hertug hertuginde fyrste fyrstinde prins prinsesse
""".split())


_STREG_RE = re.compile("[-\u2010-\u2015\u2212]")
# Et ordenstal i en vielses tekst siger, at der er mere end ét ægteskab at vælge mellem.
_ORDENSTAL_RE = re.compile(
    r"(?<![0-9])[0-9]\s?[°º]|(?<![0-9])[0-9]\s*\.\s*(?:gang|ægteskab|hustru|mand)\b"
    r"|\b(?:første|anden|andet|tredje|tredie|fjerde|femte|sidste|ii|iii|iv|[0-9]\s?(?:ste|den|det|die|dje|de|te))\.?"
    r"\s+(?:gang|ægteskab|hustru|mand)\b|\b(?:to|tre|tvende|[0-9])\s+gange\b", re.I)
# Alt, der kan være en tidsangivelse. Så længe teksten har en, er et tomt udsnit ikke et svar.
_TID_RE = re.compile(
    r"[0-9]|\bs\.\s?(?:aa|å|m|d)\.|\bsamme\s+(?:dag|aar|år|maaned|måned|tid)"
    r"|\b(?:januar|februar|marts|april|maj|juni|juli|august|september|oktober|november|december)\b"
    r"|\b(?:jan|febr?|mar|apr|jun|jul|aug|septbr|sept|sep|octbr|oct|okt|novbr|nov|decbr|dec)\."
    r"|\b(?:jul|juul|paaske|påske|pinse|nytaar|nytår|midsommer|mikkelsdag|mandag|tirsdag|onsdag|torsdag|fredag|lørdag"
    r"|løverdag|søndag|aaret|året|foraar|forår|sommer|efteraar|efterår|vinter|dagen|natten)\w*", re.I)
IKKE_FAERDIG = "FAKTATILLAEG_PLAN_IKKE_FAERDIG\n"  # ikke JSON: en gammel plan må ikke ligne svaret på en ny kørsel


class PlanFejl(Exception):
    """Beskeden er kun en kode, aldrig indhold fra udtrækket."""


# ---------------------------------------------------------------- lighed (lille kopi af factEquality.ts)

DATO_TYPER = frozenset(("fødsel", "dåb", "død", "begravelse"))
CA = frozenset(("ca", "o", "omkr", "circa"))
MAANEDER = {
    "jan": "1", "januar": "1", "feb": "2", "febr": "2", "februar": "2", "mar": "3", "marts": "3", "apr": "4",
    "april": "4", "maj": "5", "jun": "6", "juni": "6", "jul": "7", "juli": "7", "aug": "8", "august": "8", "sep": "9",
    "sept": "9", "september": "9", "okt": "10", "oktober": "10", "nov": "11", "november": "11", "dec": "12",
    "december": "12", "january": "1", "february": "2", "march": "3", "may": "5", "june": "6", "july": "7", "oct": "10",
    "october": "10", "septbr": "9", "oktbr": "10", "octbr": "10", "novbr": "11", "decbr": "12",
}


def _nfc(v: str | None) -> str:
    """NFC uden blød bindestreg og orddeling ved linjeskift. TS gør ingen af delene; uden NFC taber et dekomponeret
    »å« ringen og bliver lig »a«. En streg mellem tal står, for den er en periode."""
    s = unicodedata.normalize("NFC", v or "")
    s = re.sub(r"(?<=[^\W\d_])\u00ad\r?\n(?=[^\W\d_])", "", s)
    # Orddeling fortsætter med lille; »Premier-⏎Lieutenant« beholder sin bindestreg.
    s = re.sub(r"(?<=[^\W\d_])-\r?\n(?=([^\W\d_]))", lambda m: "" if m[1].islower() else m[0], s)
    return s.replace("\u00ad", "")


def _er_tom(v: str) -> bool:
    return all(c.isspace() or unicodedata.category(c)[0] in "PS" for c in v)


def _norm_dato(v: str) -> str:
    t = re.sub(r"[†*⚭]", " ", v.lower())
    t = re.sub(r"s\.\s*a\.", " sa ", t).replace("?", " ? ")
    t = re.sub(r"[.,;:()/\-–]", " ", t)
    return " ".join("ca" if w in CA else MAANEDER.get(w, w) for w in t.split())


def _norm_tekst(v: str | None) -> str:
    t = _nfc(v).lower().replace("?", " ? ")
    tegn = (c if c == "?" or c.isspace() or unicodedata.category(c)[0] in "LN" else " " for c in t)
    return " ".join("".join(tegn).split())


def faktavaerdier_ens(faktatype: str, a: str | None, b: str | None) -> bool:
    """`faktaVaerdierEns`: i tvivl er to værdier ikke ens."""
    a, b = _nfc(a), _nfc(b)
    if _er_tom(a) or _er_tom(b):
        return False
    norm = _norm_dato if faktatype in DATO_TYPER else _norm_tekst
    return norm(a) == norm(b)


def _dato_ens(slags: str, a: str | None, b: str | None) -> bool:
    if slags in _MED_STREG and bool(_STREG_RE.search(_nfc(a))) != bool(_STREG_RE.search(_nfc(b))):
        return False
    return faktavaerdier_ens("begravelse", a, b)


def _norm_periode(v: str | None) -> str:
    """Perioder holder på streg og kors: »-1710«, »1710« og »1710-†« er tre forskellige."""
    t = re.sub(r"\s*[-\u2010-\u2015\u2212]\s*", "-", _nfc(v).lower())
    return " ".join("ca" if w in CA else MAANEDER.get(w, w) for w in re.split(r"[\s.,;]+", t) if w)


def _periode_ens(a: str | None, b: str | None) -> bool:
    return not _er_tom(_nfc(a)) and not _er_tom(_nfc(b)) and _norm_periode(a) == _norm_periode(b)


_DAG_MND = r"(?:(?:[0-9]{1,2}/[0-9]{1,2}|(?:[0-9]{1,2} )?[0-9]{1,2}) )?"


def _startaar(periode: str | None) -> str | None:
    """Året, perioden begynder, kun når det står præcist: intet »ca.«, »før«, »-1700« eller »?«."""
    t = _norm_periode(periode)
    m = re.match(_DAG_MND + r"([0-9]{4})(?![0-9])", t)
    return m[1] if m and "?" not in t else None


def _praecist_aar(periode: str | None) -> str | None:
    """Året i en enkelt, præcis dato. En periode eller en forbeholden dato har intet."""
    m = re.fullmatch(_DAG_MND + r"([0-9]{4})", _norm_periode(periode))
    return m[1] if m else None


def _delvis(a: str | None, b: str | None) -> bool:
    a, b = _norm_tekst(a), _norm_tekst(b)
    return bool(a and b) and a != b and (a in b or b in a)


def _rummer_ord(tekst: str, ordene: str) -> bool:
    return bool(ordene) and f" {ordene} " in f" {tekst} "


def _navneled(navn: str | None) -> set:
    fold = faktatillaeg_opslag._F.fold
    return {fold(o) for o in re.split(r"[\s.,;:()\"»«]+", _nfc(navn))} - {""}


def _uden_slutpunktum(navn: str | None) -> str | None:
    """»Prøve Dragonreg.« slås op som »Prøve Dragonreg«."""
    return None if navn is None else navn.removesuffix(".")


def _orgnoegle(navn: str) -> str:
    return faktatillaeg_opslag._F.navn_ens(_uden_slutpunktum(faktatillaeg_opslag._rens(navn)[0]))


_TAL_RE = re.compile(r"[0-9]+|(?<![^\W\d_])(?:[IVX]{2,}|[IVX](?![.\w]))(?![^\W\d_])")
_ROMERTAL = {"I": 1, "V": 5, "X": 10}
_FORKORTET = {"karakt": "karakteriseret", "virkl": "virkelig"}


def _ordenstal(navn: str | None) -> list:
    """Navnets tal, også romertal: »kong Ib 7.«, »Christian VII«. Et enkelt bogstav med punktum er et forbogstav."""
    ud = []
    for t in _TAL_RE.findall(faktatillaeg_opslag._rens(navn)[0]):
        if t[0].isdigit():
            ud.append(int(t))
        else:
            v = [_ROMERTAL[c] for c in t]
            ud.append(sum(-x if x < max(v[i + 1:], default=0) else x for i, x in enumerate(v)))
    return ud


def _andet_tal(a: str | None, b: str | None) -> bool:
    """To navne med hver sit tal er to forskellige, hvor ens de end ellers staves."""
    ta, tb = _ordenstal(a), _ordenstal(b)
    return bool(ta and tb and ta != tb)


def _navneord(navn: str | None) -> set:
    return {_FORKORTET.get(o, o) for o in _norm_tekst(navn).split()}


def _ligner_organisationer(navn: str, db) -> set:
    """Organisationer, hvis ord alle findes i navnet eller omvendt. Kun til visning: de binder og afgør intet."""
    a = _navneord(navn)
    return {i for i, n in db.organisationer.items()
            if a and (b := _navneord(n)) and (a <= b or b <= a) and not _andet_tal(navn, n)}


def _slutaar(periode: str | None) -> int | None:
    """Året, perioden slutter. En enkelt dato, en åben periode og »-†« har intet."""
    m = re.search(r"(?:[-\u2010-\u2015\u2212]|(?<![^\W\d_])til(?![^\W\d_]))([^-\u2010-\u2015\u2212]*)$", periode or "")
    aar = faktatillaeg_udsnit._aarstal(periode) if m and re.search(r"[0-9]", m[1]) else []
    return aar[-1] if aar else None


# ---------------------------------------------------------------- udtrækket


class _Db:
    def __init__(self, udtraek: dict):
        self.kort_efter_reglerne: set = set()
        self.udtraek = udtraek
        self.kilde = udtraek["source_id"]
        self.personer = {p["id"]: p for p in udtraek["personer"]}
        self.godser = {g["id"]: g for g in udtraek["godser"]}
        self.organisationer = {o["id"]: o["navn"] for o in udtraek["organisationer"]}
        self._fakta = sorted(udtraek["fakta"], key=lambda x: x["id"])
        self._forhold = sorted(udtraek["forhold"], key=lambda x: x["id"])
        self._familier = sorted(udtraek["familier"], key=lambda x: x["id"])

    def fakta(self, art: str, ider, faktatype: str) -> list:
        return [x for x in self._fakta
                if x["subjekt"][0] == art and x["subjekt"][1] in ider and x["type"] == faktatype]

    def maal(self, maal: list) -> list:
        """En sammenlagt godsrække tæller på den overlevende."""
        art, id_ = maal
        if art == "estate" and (g := self.godser.get(id_)) and g["sammenlagt_i"]:
            id_ = g["sammenlagt_i"]
        return [art, id_]

    def forhold(self, gruppe, art: str) -> list:
        return [{**r, "maal": self.maal(r["maal"])} for r in self._forhold
                if r["person_id"] in gruppe and r["maal"][0] == art]

    def familier(self, gruppe) -> list:
        """(familie-id, de andre partnere) for de familier, et medlem af gruppen er partner i."""
        return [(f["id"], [p for p in f["partnere"] if p["id"] not in gruppe]) for f in self._familier
                if any(p["id"] in gruppe for p in f["partnere"])]


# ---------------------------------------------------------------- ét forslag (eller ét sæt af et forslag)


@dataclass
class _Post:
    noegle: str
    nr: int
    slags: str
    leverance: str | None
    tekst: str | None
    person_id: int | None
    gruppe: tuple = ()
    udfald: str = ""
    kode: str = ""
    maal: list | None = None
    dele: dict = field(default_factory=dict)
    laest: dict = field(default_factory=dict)  # dele, Claude har læst, men ikke kan klippe ud
    form: str | None = None
    findes: int | None = None
    sted_id: int | None = None
    sted_mangler: bool = False
    rolle: str = ""  # normaliseret; kun gods og embeder
    nyt: dict | None = None  # linjen til »nye godser« eller »nye organisationer«
    ejerform: str | None = None  # kun godser; bliver til rollen
    afgjort: str | None = None  # Claudes »hvorfor«, når afgørelsen er brugt
    afvist_af_vaern: bool = False  # rækken står, som reglerne gav den, trods et svar
    afvist_begrundelse: str | None = None
    valgt_maal: int | None = None  # Claudes valg i udsnit.json
    valgt_art: str | None = None
    samme_som: str | None = None  # nøglen, en »samme_som_andet_forslag« fra Claude peger på
    tvivl_maal: list | None = None  # godset, en fjernet række stred mod

    def ud(self, udfald: str, kode: str) -> None:
        self.udfald, self.kode = udfald, kode

    def skriv(self, kode: str) -> None:
        self.ud("skriv", kode)

    def kort(self, kode: str) -> None:
        self.ud("kort", kode)

    def grund(self, kode: str) -> None:
        self.ud("grund", kode)

    def del_(self, navn: str) -> str | None:
        if navn in self.laest:
            return self.laest[navn]
        v = self.dele.get(navn)
        return self.tekst[v[0]:v[1]] if v else None


# ---------------------------------------------------------------- fakta


def _lig_paastand(p: _Post, paastand: dict) -> bool:
    if p.slags in _MED_DATO and p.del_("dato") and paastand["dato"]:
        return _dato_ens(p.slags, p.del_("dato"), paastand["dato"])  # stedet står aldrig i datofeltet
    if p.slags == "floruit":
        return _periode_ens(p.del_("periode") or p.tekst, paastand["dato"] or paastand["tekst"])
    if p.slags in _MED_STREG:
        return _dato_ens(p.slags, p.tekst, paastand["tekst"])
    return faktavaerdier_ens(p.slags, p.tekst, paastand["tekst"])


def _mod_fakta(p: _Post, fakta: list, db: _Db) -> None:
    """Designets tabel 6.1. For typer med flere værdier tæller kun de ens, delvist ens og ikke afklarede fakta."""
    if p.slags in _ENKELT:
        mulige = fakta
    else:
        mulige = [x for x in fakta if x["konklusion"] != "afklaret" or any(
            _lig_paastand(p, a) or (p.slags in _MED_DELVIS and _delvis(p.tekst, a["tekst"])) for a in x["paastande"])]
    if not mulige:
        p.kort("DATO_MANGLER") if p.slags in _ALDRIG_SKRIV else p.skriv("NY")
        return
    if len(mulige) > 1:
        # Er præcis ét faktum ens, og er det afklaret med samme kilde, står oplysningen der allerede.
        praecise = [x for x in mulige if any(_lig_paastand(p, a) for a in x["paastande"])]
        if not (len(praecise) == 1 and praecise[0]["konklusion"] == "afklaret" and any(
                db.kilde in a["kilder"] and _lig_paastand(p, a) for a in praecise[0]["paastande"])):
            p.kort("FLERE_FAKTA")
            return
        mulige = praecise
    (x,) = mulige
    p.findes = x["id"]
    if x["konklusion"] == "tilbagetrukket":
        p.kort("TRUKKET_TILBAGE")
        return
    if x["konklusion"] != "afklaret":
        p.kort("UDEN_KONKLUSION")
        return
    ens = [a for a in x["paastande"] if _lig_paastand(p, a)]
    if any(db.kilde in a["kilder"] for a in ens):
        p.grund("findes_i_forvejen")
    elif any(a["valgt"] for a in ens):
        p.grund("findes_i_forvejen") if p.slags in _ALDRIG_SKRIV else p.skriv("BEKRAEFTER")
    elif not ens and p.slags in _MED_DELVIS and any(_delvis(p.tekst, a["tekst"]) for a in x["paastande"]):
        p.kort("DELVIS_ENS")
    else:
        p.kort("ANDEN_VAERDI")


def _faktum(p: _Post, db: _Db) -> None:
    p.maal = ["person", p.person_id]
    fakta = db.fakta("person", p.gruppe, p.slags)
    _mod_fakta(p, fakta, db)
    _sted(p, fakta, db)
    if p.slags == "titel" and p.udfald == "skriv":
        titel = _norm_tekst(p.tekst)
        if any(_rummer_ord(titel, _norm_tekst(r["rolle"])) for r in db.forhold(p.gruppe, "organisation")):
            p.kort("TITEL_ELLER_EMBEDE")


def _sted(p: _Post, fakta: list, db: _Db) -> None:
    """Et sted uden opslag er aldrig et kort; to kendte, forskellige steder er. `sted_mangler`: bogen nævner et sted,
    og faktummet får eller har ingen kobling."""
    sted = p.del_("sted")
    if sted is None:
        return
    svar = faktatillaeg_opslag.slaa_sted_op(sted, db.udtraek)
    p.sted_id = svar["ids"][0] if svar["udfald"] == "et_hit" else None
    kendt = next((x for x in fakta if x["id"] == p.findes), None)
    p.sted_mangler = (kendt["sted_id"] if kendt else p.sted_id) is None
    if kendt and p.sted_id is not None and kendt["sted_id"] not in (None, p.sted_id) and p.udfald != "kort":
        p.kort("ANDEN_VAERDI")


# ---------------------------------------------------------------- vielse


def _vielse_uden_tekst(p: _Post, db: _Db) -> None:
    """Udtrækket har holdt teksten tilbage. Der skrives aldrig, og der spørges ikke til dato eller sted."""
    familier = db.familier(p.gruppe)
    if any(not q["doed"] for _, andre in familier for q in andre):
        p.kort("PARTNER_IKKE_DOED")
    elif not any(andre for _, andre in familier):
        p.grund("ingen_familie_med_begge")
    else:
        p.kort("FLERE_FAMILIER")  # flere vielsesforslag, end der er døde ægtefæller


def _vielse(p: _Post, db: _Db) -> None:
    familier = db.familier(p.gruppe)
    if any(not q["doed"] for _, andre in familier for q in andre):
        p.kort("PARTNER_IKKE_DOED")
        return
    _sted(p, [], db)  # også når vielsen bliver et kort; gøres om mod faktummet nedenfor
    if not p.del_("dato") and not p.del_("sted"):
        p.grund("ingen_dato_eller_sted")
        return
    par = [(fid, andre) for fid, andre in familier if andre]
    if not par:
        p.grund("ingen_familie_med_begge")
        return

    navn = p.del_("aegtefaelle")
    led = _navneled(navn)

    def samme(q: dict) -> bool:
        db_led = _navneled(q["navn"])
        return bool(led and db_led) and (led <= db_led or db_led <= led)

    if navn is None and (len(familier) > 1 or _ORDENSTAL_RE.search(_nfc(p.tekst))):
        p.kort("FLERE_FAMILIER")  # uden navn kan vielsen være med den ukendte i en anden familie
    elif len(par) == 1 and len(par[0][1]) == 1:
        fid, (partner,) = par[0]
        if navn is not None and not _navneled(partner["navn"]):
            p.kort("AEGTEFAELLE_UDEN_NAVN")
        elif navn is not None and not samme(partner):
            p.kort("AEGTEFAELLE_ANDET_NAVN")
    else:
        traf = [fid for fid, andre in par if len(andre) == 1 and samme(andre[0])]
        fid = traf[0] if len(traf) == 1 else None
        if fid is None:
            p.kort("FLERE_FAMILIER")
    if p.udfald:
        return
    p.maal = ["family", fid]
    fakta = db.fakta("family", (fid,), "vielse")
    _mod_fakta(p, fakta, db)
    _sted(p, fakta, db)


# ---------------------------------------------------------------- godser, embeder og afskeder


def _uafklaret(raekker: list) -> str | None:
    """Koden, når et af fakta eller forholdene ikke er afklaret."""
    konklusioner = {x["konklusion"] for x in raekker} - {"afklaret"}
    if not konklusioner:
        return None
    return "TRUKKET_TILBAGE" if "tilbagetrukket" in konklusioner else "UDEN_KONKLUSION"


def _mod_forhold(p: _Post, db: _Db) -> bool:
    """Sammenlign med personens forhold til samme mål. False: der er ingen."""
    egne = [r for r in db.forhold(p.gruppe, p.maal[0]) if r["maal"] == p.maal]
    samme_rolle = [r for r in egne if _norm_tekst(r["rolle"]) == p.rolle]
    ens = [r for r in samme_rolle if _norm_periode(r["periode"]) == _norm_periode(p.del_("periode"))]
    if not egne:
        return False
    if kode := _uafklaret(egne):  # et trukket eller uafgjort forhold bekræftes aldrig
        tvivl = [r for r in egne if r["konklusion"] != "afklaret"]
        p.findes = tvivl[0]["id"] if len(tvivl) == 1 else None
        p.kort(kode)
        return True
    if len(ens) > 1:
        p.kort("FLERE_FAKTA")
        return True
    fundet = ens or samme_rolle or egne
    p.findes = fundet[0]["id"] if len(fundet) == 1 else None
    if ens:
        p.grund("findes_i_forvejen") if db.kilde in ens[0]["kilder"] else p.skriv("BEKRAEFTER")
    else:
        p.kort("ANDEN_PERIODE" if samme_rolle else "ANDEN_VAERDI")
    return True


def _ligner_ikke_gods(navn: str, sted: str | None, db: _Db) -> set:
    """Rækker mærket ikke_gods, hvis navn ligner. Kun til visning: de binder intet og afgør intet."""
    ikke = [{**g, "slags": None, "sammenlagt_i": None} for g in db.udtraek["godser"]
            if g["slags"] == faktatillaeg_opslag._F.IKKE_GODS]
    svar = faktatillaeg_opslag.slaa_gods_op(navn, sted, {**db.udtraek, "godser": ikke})
    return {*svar["ids"], *svar["ligner"]}


def _tjek_valgt(p: _Post, svar: dict, lovlige) -> None:
    """Claude må kun vælge et mål, der findes: ét af opslagets, når det fandt flere, og intet andet, når det ramte ét."""
    if (p.valgt_maal not in lovlige or svar["udfald"] == "ikke_gods"
            or (svar["udfald"] in ("et_hit", "flere") and p.valgt_maal not in svar["ids"])):
        raise PlanFejl("FAKTATILLAEG_UDSNIT_MAAL")


def _andet_forhold(p: _Post, db: _Db, svar: dict, rolle: str | None = None) -> bool:
    """Har personen allerede et forhold til en anden af opslagets muligheder, til samme tid?"""
    andre = {*svar["ids"], *svar["ligner"]} - {p.valgt_maal}
    periode = _norm_periode(p.del_("periode"))
    return any(r["maal"][1] in andre and (rolle is None or _norm_tekst(r["rolle"]) == rolle)
               and (not periode or _norm_periode(r["periode"]) in ("", periode))
               for r in db.forhold(p.gruppe, p.maal[0]))


def _valgt_gods(p: _Post, svar: dict, navn: str, sted: str | None, db: _Db) -> None:
    _tjek_valgt(p, svar, {i for i, g in db.godser.items()
                          if g["slags"] != faktatillaeg_opslag._F.IKKE_GODS and not g["sammenlagt_i"]})
    p.maal = ["estate", p.valgt_maal]
    modstrid = svar["modstrid"] if svar["udfald"] == "et_hit" else faktatillaeg_opslag._modstrid(
        faktatillaeg_opslag._gods_navn(navn), navn, sted, db.godser[p.valgt_maal],
        [g for g in db.godser.values() if g["sammenlagt_i"] == p.valgt_maal])
    if modstrid:
        p.kort("GODS_MODSTRID")
    elif _andet_forhold(p, db, svar):
        p.kort("DELVIS_ENS")
    elif not _mod_forhold(p, db):
        p.skriv("NY")


def _gods_gruppering(navn: str) -> str:
    """Navnet, et nyt gods samles under."""
    bog = faktatillaeg_opslag._gods_navn(_uden_slutpunktum(navn))
    return faktatillaeg_opslag._uden_artsord(bog.noegle) or bog.noegle


def _gods(p: _Post, db: _Db) -> None:
    navn, sted = p.del_("navn"), p.del_("sted")
    opslagsnavn = _uden_slutpunktum(navn)
    svar = faktatillaeg_opslag.slaa_gods_op(opslagsnavn, sted, db.udtraek)
    p.rolle = p.ejerform = p.ejerform or "ejer"  # alt andet end ejerskab er et åbent udsnit eller Claudes valg
    if p.valgt_maal is not None:
        _valgt_gods(p, svar, opslagsnavn, sted, db)
    elif svar["udfald"] == "ikke_gods":
        p.grund("ikke_et_gods")
    elif svar["udfald"] == "flere":
        p.kort("GODS_FLERE")
    elif svar["udfald"] == "et_hit":
        p.maal = ["estate", svar["ids"][0]]
        if svar["modstrid"]:
            p.kort("GODS_MODSTRID")
        elif not _mod_forhold(p, db):
            p.skriv("NY")
    else:
        bog = faktatillaeg_opslag._gods_navn(opslagsnavn)
        p.nyt = {"art_liste": "nye_godser", "gruppering": _gods_gruppering(navn),
                 "noegle": bog.noegle, "sted": sted, "navn": navn, "ligner": svar["ligner"],
                 # Arten gættes aldrig: opslagets »gård« er kun en standardværdi.
                 "art": p.valgt_art or (bog.art if bog.art in faktatillaeg_opslag._F.MAJORAT else None)}
        if any(r["maal"][1] in svar["ligner"] for r in db.forhold(p.gruppe, "estate")):
            p.kort("DELVIS_ENS")  # personen har allerede et gods, der ligner
        else:
            p.skriv("NYT_GODS")
        p.nyt["ligner"] = sorted({*svar["ligner"], *_ligner_ikke_gods(opslagsnavn, sted, db)})


def _embede(p: _Post, db: _Db) -> None:
    rolle, navn = p.del_("rolle"), p.del_("navn")
    p.rolle = _norm_tekst(rolle)
    orgs = [{**o, "navn": _uden_slutpunktum(o["navn"])} for o in db.udtraek["organisationer"]]
    svar = faktatillaeg_opslag.slaa_organisation_op(rolle, _uden_slutpunktum(navn),
                                                    {**db.udtraek, "organisationer": orgs})
    forhold = db.forhold(p.gruppe, "organisation")
    # Et navn med et andet tal er et andet navn, også når opslaget finder det næsten ens.
    ligner = [i for i in svar["ligner"] if not _andet_tal(navn or rolle, db.organisationer.get(i))]
    if p.valgt_maal is not None:
        _tjek_valgt(p, svar, db.organisationer)
        p.maal = ["organisation", p.valgt_maal]
        if _andet_forhold(p, db, svar, p.rolle):
            p.kort("DELVIS_ENS")
        else:
            _mod_forhold(p, db)
    elif svar["udfald"] == "flere":
        p.kort("ORGANISATION_FLERE")
        return
    elif svar["udfald"] == "et_hit":
        p.maal = ["organisation", svar["ids"][0]]
        _mod_forhold(p, db)
    else:
        p.nyt = {"art_liste": "nye_organisationer", "gruppering": _orgnoegle(navn or rolle),
                 "noegle": _orgnoegle(navn or rolle), "navn": navn or rolle, "efter_rolle": navn is None,
                 "ligner": sorted({*ligner, *_ligner_organisationer(navn or rolle, db)})}
    if not p.udfald:
        samme_rolle = [r["maal"][1] for r in forhold if _norm_tekst(r["rolle"]) == p.rolle]
        # Uden institution i bogen kan embedet være det, databasen har et andet sted, og omvendt.
        anden_slags = samme_rolle if navn is None else [
            i for i in samme_rolle if _norm_tekst(db.organisationer.get(i)) == p.rolle]
        if anden_slags or (p.nyt and any(r["maal"][1] in ligner for r in forhold)):
            p.kort("DELVIS_ENS")
        else:
            p.skriv("NY" if p.maal else "NY_ORGANISATION")
    if p.udfald == "skriv" and p.rolle not in ADELS_TITLER and any(
            _rummer_ord(_norm_tekst(a["tekst"]), p.rolle)
            for x in db.fakta("person", p.gruppe, "titel") for a in x["paastande"]):
        p.kort("TITEL_ELLER_EMBEDE")


def _afsked(p: _Post, db: _Db) -> None:
    p.rolle = _norm_tekst(p.del_("rolle"))
    p.kort("AFSKED_ALENE")  # afgøres mod de andre forslag i _afskeder


def _sammenlign(p: _Post, db: _Db) -> None:
    if p.slags == "vielse":
        _vielse(p, db)
    elif p.slags in _FAKTASLAGS:
        _faktum(p, db)
    elif p.slags in _GODS:
        _gods(p, db)
    elif p.slags in _EMBEDE:
        _embede(p, db)
    elif p.slags == "afsked":
        _afsked(p, db)
    else:
        raise PlanFejl("FAKTATILLAEG_SLAGS_UKENDT")


# ---------------------------------------------------------------- forslaget: udsnit og svar


def _svarsaet(slags: str, tekst: str, svar) -> list | None:
    """Sættene i Claudes opdelte svar, eller None (stadig ikke delt op)."""
    kraevet = "navn" if slags in _GODS else "rolle" if slags in (*_EMBEDE, "afsked") else None
    if not {"flere"} & set(svar) and isinstance(svar.get("dele"), dict):
        # Et svar med `laest` dømmes af `tjek_udsnit`: det skal være helt, ellers er det en fejl.
        if "laest" not in svar and (svar.get("aaben") or (kraevet and kraevet not in svar["dele"])):
            return None
        laest = svar.get("laest")
        dato_laest = isinstance(laest, dict) and "dato" in laest
        # En vielse må godt mangle datoen, når den har andre dele: årstallet kan høre til ægtefællen.
        uden_dato = "dato" not in svar["dele"] if slags in _MED_STREG else slags == "vielse" and not svar["dele"]
        if uden_dato and not dato_laest and _TID_RE.search(_nfc(tekst)):
            return None
    faktatillaeg_udsnit.tjek_udsnit(slags, tekst, svar)
    return svar.get("flere", [svar])


def _delt(p: _Post, saet: list, hvorfor: str, db: _Db) -> list:
    """Én post pr. sæt, sammenlignet med databasen."""
    poster = [replace(p, nr=nr, dele={k: list(v) for k, v in x["dele"].items()}, form=x.get("form"),
                      laest=dict(x.get("laest", {})), ejerform=x.get("ejerform"), valgt_maal=x.get("maal"),
                      valgt_art=x.get("art"), afgjort=x.get("hvorfor") or hvorfor)
              for nr, x in enumerate(saet)]
    for x in poster:
        _sammenlign(x, db)
    return poster


def _vaern(p: _Post, db: _Db) -> str | None:
    """Koden, rækken skal blive stående med, uanset hvad udsnit.json siger. None: afgørelsen må bruges."""
    if p.kode in _VAERNEDE:
        return p.kode
    familier = db.familier(p.gruppe) if p.slags == "vielse" else []
    if any(not q["doed"] for _, andre in familier for q in andre):
        return "PARTNER_IKKE_DOED"
    person = db.personer[p.person_id]
    if person["staged"] or not person["kanonisk"]:
        return "PERSON_KLADDE_ELLER_ALIAS"
    # Er rækken aldrig sammenlignet (åbent udsnit), ses der efter her.
    fakta = ([x for fid, _ in familier for x in db.fakta("family", (fid,), "vielse")] if p.slags == "vielse"
             else db.fakta("person", p.gruppe, p.slags))
    art = "estate" if p.slags in _GODS else "organisation" if p.slags in (*_EMBEDE, "afsked") else None
    if art and p.kode in ("AABENT_UDSNIT", "UAFKLARET", "AFSKED_ALENE"):
        fakta = fakta + [r for r in db.forhold(p.gruppe, art) if not p.rolle or _norm_tekst(r["rolle"]) == p.rolle]
    return _uafklaret(fakta + _tvillinger_i_basen(p, db))


def _ikke_et_andet_sted(poster: list, base: _Post) -> None:
    """Basen har forholdet (eller vielsen): et nyt svar må ikke skrive det én gang til på et andet mål."""
    def tid(p: _Post) -> str:
        return _norm_periode(p.del_("dato" if p.slags == "vielse" else "periode"))

    for p in poster:
        if (p.udfald == "skriv" and p.maal != base.maal and p.rolle == base.rolle
                and (not tid(p) or not tid(base) or tid(p) == tid(base))):
            p.kort("DELVIS_ENS")


def _afvis(p: _Post, hvorfor: str) -> _Post:
    """Svaret bruges ikke; rækken siger det og viser begrundelsen."""
    p.afvist_af_vaern, p.afvist_begrundelse = True, hvorfor
    return p


def _med_grund(p: _Post, svar: dict, db: _Db) -> _Post:
    """Claudes grund oven på det udfald, rækken ellers fik."""
    if p.udfald == "grund":
        return _afvis(p, svar["hvorfor"])
    if kode := _vaern(p, db):
        p.kort(kode)
        return _afvis(p, svar["hvorfor"])
    if p.tekst is None:  # ingen kan have læst en tekst, udtrækket holdt tilbage
        return _afvis(p, svar["hvorfor"])
    if p.kode == "GODS_MODSTRID":
        p.tvivl_maal = p.maal  # tvivlen om godset gælder stadig de andre rækker
    p.grund(svar["grund"])
    p.maal = p.nyt = p.findes = None
    p.samme_som, p.afgjort = svar.get("samme_som"), svar["hvorfor"]
    return p


def _afgoer(forslag: dict, raekke: dict, udsnit: dict, db: _Db) -> list:
    noegle = forslag["noegle"]
    p = _Post(noegle, 0, raekke["slags"], raekke["leverance"], forslag["tekst"], forslag["person_id"])
    svar = udsnit.get(noegle)
    grundsvar = svar if svar is not None and "grund" in svar else None
    delsvar = None if grundsvar is not None else svar
    if grundsvar is not None:
        faktatillaeg_udsnit.tjek_udsnit(p.slags, p.tekst or "", grundsvar)

    def faerdig(post: _Post) -> list:
        return [post if grundsvar is None else _med_grund(post, grundsvar, db)]

    def uden_opdeling() -> list:
        if delsvar is not None:
            raise PlanFejl("FAKTATILLAEG_UDSNIT_IKKE_AABEN")
        return faerdig(p)

    if raekke["kode"]:
        if svar is not None:  # sorteringen har lukket rækken: et svar må ikke falde bort i stilhed
            raise PlanFejl("FAKTATILLAEG_UDSNIT_IKKE_AABEN")
        p.grund(raekke["kode"])
        return [p]
    person = db.personer.get(p.person_id)
    if person is None:
        raise PlanFejl("FAKTATILLAEG_UDTRAEK_UGYLDIGT")
    p.gruppe = tuple(sorted(person["gruppe"]))
    if not person["gruppe_doed"]:
        p.kort("GRUPPEMEDLEM_IKKE_DOEDT")
        return uden_opdeling()
    if forslag["status"] == "unresolved":
        p.kort("UAFKLARET")
        return uden_opdeling()
    if p.tekst is None and p.slags == "vielse":
        _vielse_uden_tekst(p, db)
        return uden_opdeling()
    if not (p.tekst or "").strip():
        raise PlanFejl("FAKTATILLAEG_TEKST_MANGLER")
    if _er_tom(_nfc(p.tekst)):
        p.kort("UAFKLARET")  # »–« eller »?« siger intet, og der er intet at dele op
        return faerdig(p) if delsvar is None else [_afvis(p, delsvar["hvorfor"])]

    regel = faktatillaeg_udsnit.del_op(p.slags, p.tekst)
    if regel["aaben"] is None:
        base = replace(p, dele={k: list(v) for k, v in regel["dele"].items()}, form=regel["form"])
        _sammenlign(base, db)
        if delsvar is None:
            return faerdig(base)
        saet = _svarsaet(p.slags, p.tekst, delsvar)
        if saet is None:
            raise PlanFejl("FAKTATILLAEG_UDSNIT_UGYLDIGT")
        if kode := _vaern(base, db):  # et nyt svar må ikke lave kortet om
            base.kort(kode)
            return [_afvis(base, delsvar["hvorfor"])]
        # Reglens kort bygger på alle dens dele: et svar, der udelader en af dem, løser det ikke.
        if ((base.udfald == "kort" or p.noegle in db.kort_efter_reglerne)
                and any(set(base.dele) - set(x["dele"]) for x in saet)):
            return [_afvis(base, delsvar["hvorfor"])]
        poster = _delt(p, saet, delsvar["hvorfor"], db)
        if base.kode in ("findes_i_forvejen", "BEKRAEFTER"):
            _ikke_et_andet_sted(poster, base)
        return poster
    saet = None if delsvar is None else _svarsaet(p.slags, p.tekst, delsvar)
    if saet is None:
        p.kort("AABENT_UDSNIT")
        return faerdig(p)
    if (p.slags in _GODS and any(not x.get("ejerform") for x in saet)
            and (regel["aaben"] in ("EJERFORM", "FORLENING") or faktatillaeg_udsnit.kraever_ejerform(p.tekst))):
        raise PlanFejl("FAKTATILLAEG_UDSNIT_UGYLDIGT")  # pant og forlening må ikke stille blive til »ejer«
    return _delt(p, saet, delsvar["hvorfor"], db)


# ---------------------------------------------------------------- forslagene mod hinanden
# `poster` står i nøglernes orden, så den første vinder altid ved lighed. Kun poster, der ville blive skrevet, kan
# gøre andre til »samme_som_andet_forslag«.


def _modstrid_smitter(poster: list) -> None:
    """Strider bogen og basen om et gods i én række, skrives intet på det gods fra nogen række."""
    tvivl = {tuple(p.maal) for p in poster if p.kode == "GODS_MODSTRID" and p.maal}
    tvivl |= {tuple(p.tvivl_maal) for p in poster if p.tvivl_maal}
    for p in poster:
        if p.udfald == "skriv" and p.maal and tuple(p.maal) in tvivl:
            p.kort("GODS_MODSTRID")


def _kladder_og_alias(poster: list, db: _Db) -> None:
    """Designets 5.2: der skrives ikke på en kladde eller et alias. Rækken bliver et kort, ikke et stop."""
    for p in poster:
        if p.udfald == "skriv" and (db.personer[p.person_id]["staged"] or not db.personer[p.person_id]["kanonisk"]):
            p.kort("PERSON_KLADDE_ELLER_ALIAS")
            if p.afgjort:
                _afvis(p, p.afgjort)
                p.afgjort = None


def _klumper(poster, noegle) -> list:
    ud: dict = {}
    for p in poster:
        ud.setdefault(noegle(p), []).append(p)
    return list(ud.values())


def _poster_ens(a: _Post, b: _Post) -> bool:
    da, db_ = a.del_("dato"), b.del_("dato")
    if bool(da) != bool(db_):
        return False
    if not da:
        if a.slags == "floruit":
            return _periode_ens(a.del_("periode") or a.tekst, b.del_("periode") or b.tekst)
        if a.slags in _MED_STREG:
            return _dato_ens(a.slags, a.tekst, b.tekst)
        return faktavaerdier_ens(a.slags, a.tekst, b.tekst)
    steder = {_norm_tekst(x.del_("sted")) for x in (a, b)} - {""}
    return _dato_ens(a.slags, da, db_) and len(steder) < 2


def _gentagne_fakta(poster: list) -> None:
    skrives = [p for p in poster if p.udfald == "skriv" and p.slags in (*_FAKTASLAGS, "vielse")]
    for klump in _klumper(skrives, lambda p: (p.slags, tuple(p.maal) if p.slags == "vielse" else p.gruppe)):
        if klump[0].slags in _ENKELT:
            if not all(_poster_ens(a, b) for a in klump for b in klump if a is not b):
                for p in klump:
                    p.kort("ANDEN_VAERDI")
                continue
            vinder = min(klump, key=lambda p: (p.del_("sted") is None, p.noegle, p.nr))
            for p in klump:
                if p is not vinder:
                    p.grund("samme_som_andet_forslag")
            continue
        foerste = []
        for ens in _klumper(klump, lambda p: _norm_tekst(p.tekst)):
            foerste.append(ens[0])
            for p in ens[1:]:
                p.grund("samme_som_andet_forslag")
        if klump[0].slags in _MED_DELVIS:
            delvise = [a for a in foerste if any(_delvis(a.tekst, b.tekst) for b in foerste)]
            for p in delvise:
                p.kort("DELVIS_ENS")


def _adelige_embeder(poster: list) -> None:
    """Adelige titler bliver titler: et embede med en adelstitel skrives aldrig."""
    for p in poster:
        if p.slags not in _EMBEDE or p.udfald == "grund" or p.rolle not in ADELS_TITLER:
            continue
        titler = [t for t in poster
                  if t.slags == "titel" and t.gruppe == p.gruppe and _norm_tekst(t.tekst) == p.rolle]
        if any(t.udfald == "skriv" or t.kode == "findes_i_forvejen" for t in titler):
            p.grund("samme_som_andet_forslag")
        else:
            p.kort("TITEL_ELLER_EMBEDE")


def _nye_navne(poster: list) -> None:
    """To nye med samme navn, men forskellig art eller forskelligt sted, eller næsten ens navne: kort."""
    nye = [p for p in poster if p.nyt and p.udfald != "grund"]
    for art_liste, kode in (("nye_godser", "GODS_MODSTRID"), ("nye_organisationer", "ORGANISATION_FLERE")):
        egne = [p for p in nye if p.nyt["art_liste"] == art_liste]
        grupper = _klumper(egne, lambda p: p.nyt["gruppering"])
        tvivl = set()
        for g in grupper:
            steder = {_norm_tekst(p.nyt.get("sted")) for p in g} - {""}
            arter = {p.nyt.get("art") for p in g}
            kendte = arter - {None}
            # En ukendt art strider ikke mod »gård«, men mod et grevskab, baroni eller stamhus.
            uens_art = len(kendte) > 1 or (None in arter and bool(kendte & set(faktatillaeg_opslag._F.MAJORAT)))
            if len({p.nyt["noegle"] for p in g}) > 1 or uens_art or len(steder) > 1:
                tvivl.add(g[0].nyt["gruppering"])
        for i, a in enumerate(grupper):
            for b in grupper[i + 1:]:
                if any(faktatillaeg_opslag._naesten(x.nyt["noegle"], y.nyt["noegle"])
                       and not (art_liste == "nye_organisationer" and _andet_tal(x.nyt["navn"], y.nyt["navn"]))
                       for x in a for y in b):
                    tvivl |= {a[0].nyt["gruppering"], b[0].nyt["gruppering"]}
        for p in egne:
            if p.udfald == "skriv" and p.nyt["gruppering"] in tvivl:
                p.kort(kode)


def _maalnoegle(p: _Post) -> tuple:
    return tuple(p.maal) if p.maal else ("ny", p.nyt["gruppering"])


def _samtidige_embeder(poster: list, db: _Db) -> None:
    """Samme rolle i samme periode to steder kan være ét embede under to navne: alt nyt på det mål bliver et kort.
    Et forslag med institution mod et uden afgøres i `_gentagne_forhold`."""
    embeder = [p for p in poster if p.slags in _EMBEDE and p.udfald != "grund" and (p.maal or p.nyt)]
    tvivl = set()
    for p in embeder:
        periode = _norm_periode(p.del_("periode"))
        if not periode or p.kode == "BEKRAEFTER":
            continue
        andre = [tuple(r["maal"]) for r in db.forhold(p.gruppe, "organisation")
                 if _norm_tekst(r["rolle"]) == p.rolle and _norm_periode(r["periode"]) == periode]
        andre += [_maalnoegle(q) for q in embeder
                  if (q.gruppe, q.rolle, _norm_periode(q.del_("periode")), bool(q.del_("navn")))
                  == (p.gruppe, p.rolle, periode, bool(p.del_("navn")))]
        if any(m != _maalnoegle(p) for m in andre):
            tvivl.add((p.gruppe, p.rolle, _maalnoegle(p)))
    for p in embeder:
        if p.kode in ("NY", "NY_ORGANISATION") and (p.gruppe, p.rolle, _maalnoegle(p)) in tvivl:
            p.kort("DELVIS_ENS")


def _delklumper(klump: list) -> list | None:
    """Klumpen delt i (mulige vindere, medlemmer), der hver bliver til én række. None: perioderne strider."""
    periode = {id(p): _norm_periode(p.del_("periode")) for p in klump}
    perioder = set(periode.values()) - {""}
    uden = [p for p in klump if not periode[id(p)]]
    if len(perioder) <= 1:
        return [(klump, klump)]
    # Ét forslag, delt med `flere`, nævner selv alle perioderne: det er flere ejertider eller embedstider.
    if any(perioder <= {periode[id(p)] for p in klump if p.noegle == n} for n in {p.noegle for p in klump}):
        if len({tuple(faktatillaeg_udsnit._aarstal(x)) for x in perioder}) < len(perioder):
            return None  # samme år skrevet på to måder kan være den samme tid
        ens = [[p for p in klump if periode[id(p)] == x] for x in sorted(perioder)]
        ens[0] += uden
        return [(e, e) for e in ens]
    if klump[0].slags in _GODS:
        return None
    embeder = [p for p in klump if p.slags != "udnaevnelse" and periode[id(p)]]
    udnaevnt = [p for p in klump if p.slags == "udnaevnelse" and periode[id(p)]]
    if len({periode[id(p)] for p in embeder}) != 1 or any(p.form for p in embeder):
        return None
    aar = _startaar(embeder[0].del_("periode"))
    if aar is None or any(_praecist_aar(p.del_("periode")) != aar for p in udnaevnt):
        return None
    # Embedet med periode vinder over udnævnelsen i sit startår. Har embedet kun det samme bare år, siger udnævnelsens dag mere.
    return [(udnaevnt if _norm_periode(embeder[0].del_("periode")) == aar and len({periode[id(p)] for p in udnaevnt}) == 1
             else embeder, klump)]


def _uden_institution(p: _Post) -> bool:
    return p.slags in _EMBEDE and not p.del_("navn") and p.valgt_maal is None


def _tvillinger_i_basen(p: _Post, db: _Db) -> list:
    """Forholdene i basen, en grad eller tjeneste uden institution kan være: samme rolle, en institution, passende tid."""
    if p.slags not in ("grad", "tjeneste") or not _uden_institution(p):
        return []
    periode = _norm_periode(p.del_("periode"))
    return [r for r in db.forhold(p.gruppe, "organisation")
            if _norm_tekst(r["rolle"]) == p.rolle and (not periode or _norm_periode(r["periode"]) == periode)
            and _norm_tekst(db.organisationer.get(r["maal"][1])) != p.rolle]


def _tvillinger(poster: list, db: _Db) -> None:
    """En grad eller tjeneste uden institution er samme oplysning som den ene, der nævner den."""
    for p in poster:
        if p.slags not in ("grad", "tjeneste") or not _uden_institution(p) or p.kode not in (
                "NY", "NY_ORGANISATION", "DELVIS_ENS"):
            continue
        periode = _norm_periode(p.del_("periode"))

        def passer(anden: str | None) -> bool:
            return not periode or _norm_periode(anden) == periode

        i_basen = _tvillinger_i_basen(p, db)
        if kode := _uafklaret(i_basen):
            p.kort(kode)
            continue
        maal = {tuple(r["maal"]) for r in i_basen}
        egne = [q for q in poster
                if q.slags in _EMBEDE and q.gruppe == p.gruppe and q.rolle == p.rolle and q.del_("navn")
                and (q.udfald != "grund" or q.kode in ("findes_i_forvejen", "samme_som_andet_forslag"))
                and passer(q.del_("periode"))]
        maal |= {_maalnoegle(q) if q.maal or q.nyt else ("?", q.noegle, q.nr) for q in egne}
        if len(maal) == 1 and not any(q.udfald == "kort" for q in egne):
            p.grund("samme_som_andet_forslag")
            p.maal = p.nyt = None
            p.findes = i_basen[0]["id"] if not egne and len(i_basen) == 1 else None  # tvillingen står kun i basen


def _gentagne_forhold(poster: list, db: _Db) -> None:
    """Samme gods eller embede to gange bliver til ét: det med periode (og udnævnelsen frem for »nævnt«)."""
    skrives = [p for p in poster if p.udfald == "skriv" and p.slags in (*_GODS, *_EMBEDE)]
    _saml([p for p in skrives if not _uden_institution(p)])
    _tvillinger(poster, db)  # før de uden institution samles: hver af dem holdes op mod tvillingen
    _saml([p for p in skrives if p.udfald == "skriv" and _uden_institution(p)])
    # »amtmand« uden institution kan være det samme som »amtmand i Prøveamt«.
    navngivne = {(p.gruppe, p.rolle) for p in poster
                 if p.slags in _EMBEDE and p.udfald != "grund" and p.del_("navn")}
    for p in poster:
        if p.slags in _EMBEDE and p.udfald == "skriv" and not p.del_("navn") and (p.gruppe, p.rolle) in navngivne:
            p.kort("DELVIS_ENS")


def _to_roller(poster: list) -> None:
    """Samme person og gods til samme tid med to ejerformer kan være ét forhold: begge bliver kort."""
    godser = [p for p in poster if p.udfald == "skriv" and p.slags in _GODS]
    for klump in _klumper(godser, lambda p: (p.gruppe, _maalnoegle(p))):
        tid = {id(p): _norm_periode(p.del_("periode")) for p in klump}
        tvivl = [a for a in klump if any(a.rolle != b.rolle and (not tid[id(a)] or not tid[id(b)]
                                                                 or tid[id(a)] == tid[id(b)]) for b in klump)]
        for p in tvivl:
            p.kort("DELVIS_ENS")


def _saml(skrives: list) -> None:
    for klump in _klumper(skrives, lambda p: (p.gruppe, p.slags in _GODS, _maalnoegle(p), p.rolle)):
        delt = _delklumper(klump)
        if delt is None:
            for p in klump:
                p.kort("ANDEN_PERIODE")
            continue
        for kandidater, medlemmer in delt:
            vinder = min(kandidater, key=lambda p: (p.del_("periode") is None, p.form is not None,
                                                    p.del_("maade") is None, p.noegle, p.nr))
            for p in medlemmer:
                if p is not vinder:
                    p.grund("samme_som_andet_forslag")


def _titler_mod_embeder(poster: list) -> None:
    for t in poster:
        if t.slags != "titel" or t.udfald != "skriv":
            continue
        titel = _norm_tekst(t.tekst)
        embeder = [p for p in poster if p.slags in _EMBEDE and p.gruppe == t.gruppe]  # en afsked opretter intet
        ens = {p.udfald for p in embeder if p.rolle == titel and p.rolle not in ADELS_TITLER}
        if "skriv" in ens:
            t.grund("samme_som_andet_forslag")
        elif "kort" in ens or any(
                # ordet står i en længere titel, eller i et embede, der ikke er delt op endnu
                (p.udfald != "grund" and p.rolle not in ADELS_TITLER and p.rolle != titel
                 and _rummer_ord(titel, p.rolle))
                or (p.kode == "AABENT_UDSNIT" and titel not in ADELS_TITLER
                    and _rummer_ord(_norm_tekst(p.tekst), titel))
                for p in embeder):
            t.kort("TITEL_ELLER_EMBEDE")


def _afskeder(poster: list, db: _Db) -> None:
    """En afsked opretter intet. Slutter samme rolle allerede det år, siger den ikke noget nyt."""
    for p in poster:
        if p.slags != "afsked" or p.kode != "AFSKED_ALENE":
            continue
        aar = faktatillaeg_udsnit._aarstal(p.del_("periode") or "")
        if not aar:
            continue
        kendte = [(db.organisationer.get(r["maal"][1], ""), r["periode"], r["konklusion"])
                  for r in db.forhold(p.gruppe, "organisation") if _norm_tekst(r["rolle"]) == p.rolle]
        kendte += [(x.del_("navn") or x.del_("rolle"), x.del_("periode"), "afklaret") for x in poster
                   if x.slags in _EMBEDE and x.udfald == "skriv" and x.gruppe == p.gruppe and x.rolle == p.rolle]
        navn = p.del_("navn")
        passer = [{"konklusion": konklusion} for org, periode, konklusion in kendte
                  if _slutaar(periode) == aar[-1] and (navn is None or _orgnoegle(org) == _orgnoegle(navn))]
        if kode := _uafklaret(passer):
            p.kort(kode)
        elif passer:
            p.grund("samme_som_andet_forslag")


# ---------------------------------------------------------------- planen


def _slagsfamilie(slags: str) -> str:
    return "gods" if slags in _GODS else "embede" if slags in (*_EMBEDE, "afsked") else slags


def _tjek_samme_som(pr_noegle: dict, db: _Db) -> None:
    """Claudes »samme som« skal pege på en anden række af samme familie af slags i gruppen, der skrives eller allerede
    findes (også lukket af sorteringen), uden kort."""
    for noegle, egne in pr_noegle.items():
        for p in egne:
            if p.samme_som is None:
                continue
            maal = pr_noegle.get(p.samme_som, [])
            person = db.personer.get(maal[0].person_id) if maal else None
            if (p.samme_som == noegle or person is None or tuple(sorted(person["gruppe"])) != p.gruppe
                    or _slagsfamilie(maal[0].slags) != _slagsfamilie(p.slags)
                    or any(q.udfald == "kort" for q in maal)
                    or not any(q.udfald == "skriv" or q.kode == "findes_i_forvejen" for q in maal)):
                raise PlanFejl("FAKTATILLAEG_UDSNIT_SAMME_SOM")


def _felter(p: _Post) -> dict:
    return {**{f: getattr(p, f) for f in _FELTER}, "valgt_maal": p.valgt_maal is not None}


def _raekke(poster: list) -> dict:
    hoved = poster[0]
    ud = {"noegle": hoved.noegle, "slags": hoved.slags, "leverance": hoved.leverance}
    if len(poster) == 1:
        return {**ud, **_felter(hoved)}
    vaerst = min(poster, key=lambda p: (_VAERST.index(p.udfald), p.nr))
    tomme = {**dict.fromkeys(_FELTER), "sted_mangler": False, "valgt_maal": False, "afvist_af_vaern": False}
    fra_svaret = {f: next((getattr(p, f) for p in poster if getattr(p, f)), None)
                  for f in ("afgjort", "afvist_begrundelse")}
    if any(p.afvist_af_vaern for p in poster):
        fra_svaret["afgjort"] = None  # er ét sæt afvist, er svaret ikke brugt som givet
    return {**ud, **tomme, **fra_svaret, "udfald": vaerst.udfald, "kode": vaerst.kode,
            "afvist_af_vaern": any(p.afvist_af_vaern for p in poster),
            "delresultater": [_felter(p) for p in poster]}


def _nye(poster: list, art_liste: str, flere: set) -> list:
    """Én linje pr. nyt navn med det, alle rækkerne ved, også gentagelserne. `delresultater` siger for en nøgle med
    flere sæt, hvilke af dem linjen hører til."""
    egne = [p for p in poster if p.nyt and p.nyt["art_liste"] == art_liste
            and (p.udfald != "grund" or (p.kode == "samme_som_andet_forslag"
                                         and not (p.slags in _EMBEDE and p.rolle in ADELS_TITLER)))]
    linjer = []
    for g in _klumper(egne, lambda p: p.nyt["gruppering"]):
        if all(p.udfald == "grund" for p in g):
            continue
        linje = {"navn": g[0].nyt["navn"]}
        if art_liste == "nye_godser":
            steder = {_norm_tekst(p.nyt["sted"]): p.nyt["sted"] for p in g if p.nyt["sted"]}
            linje |= {"art": next((p.nyt["art"] for p in g if p.nyt["art"]), None),
                      "sted": next(iter(steder.values())) if len(steder) == 1 else None}
        else:
            linje |= {"efter_rolle": g[0].nyt["efter_rolle"]}
        noegler = sorted({p.noegle for p in g})
        linje |= {"ligner": sorted({i for p in g for i in p.nyt["ligner"]}), "noegler": noegler,
                  "delresultater": {n: sorted(p.nr for p in g if p.noegle == n) for n in noegler if n in flere}}
        linjer.append(linje)
    return linjer


def laeg_plan(udtraek: dict, udsnit: dict) -> dict:
    if not isinstance(udsnit, dict):
        raise PlanFejl("FAKTATILLAEG_UDSNIT_UGYLDIGT")
    forslag = sorted(udtraek["forslag"], key=lambda f: f["noegle"])
    sorteret = faktatillaeg_sorter.sorter(forslag)
    versioner = {f["noegle"]: f["version"] for f in forslag}
    if set(udsnit) - set(versioner):
        raise PlanFejl("FAKTATILLAEG_UDSNIT_UKENDT_NOEGLE")
    for noegle, svar in udsnit.items():
        if not isinstance(svar, dict):
            raise PlanFejl("FAKTATILLAEG_UDSNIT_UGYLDIGT")
        if type(svar.get("version")) is not int or svar["version"] != versioner[noegle]:
            raise PlanFejl("FAKTATILLAEG_UDSNIT_FORAELDET")  # svaret hører til en anden udgave af forslaget
        if not (isinstance(svar.get("hvorfor"), str) and svar["hvorfor"].strip()):
            raise PlanFejl("FAKTATILLAEG_UDSNIT_UGYLDIGT")
    udsnit = {n: {k: v for k, v in svar.items() if k != "version"} for n, svar in udsnit.items()}
    if set(udsnit) - set(sorteret["raekker"]):
        raise PlanFejl("FAKTATILLAEG_UDSNIT_IKKE_AABEN")

    db = _Db(udtraek)
    if any("grund" not in svar for svar in udsnit.values()):
        # »Reglernes kort« er også dem, der først opstår mellem forslagene: planen uden svar siger hvilke.
        db.kort_efter_reglerne = {r["noegle"] for r in laeg_plan(udtraek, {})["raekker"] if r["udfald"] == "kort"}
    pr_noegle = {f["noegle"]: _afgoer(f, sorteret["raekker"][f["noegle"]], udsnit, db)
                 for f in forslag if f["noegle"] in sorteret["raekker"]}
    poster = [p for egne in pr_noegle.values() for p in egne]

    # De to første står forrest: en række, der alligevel ikke skrives, må ikke vinde over en anden.
    _modstrid_smitter(poster)
    _kladder_og_alias(poster, db)
    _gentagne_fakta(poster)
    _adelige_embeder(poster)
    _nye_navne(poster)
    _samtidige_embeder(poster, db)
    _gentagne_forhold(poster, db)
    _to_roller(poster)
    _titler_mod_embeder(poster)
    _afskeder(poster, db)
    _tjek_samme_som(pr_noegle, db)  # til sidst: målets udfald er først endeligt her
    flere = {n for n, egne in pr_noegle.items() if len(egne) > 1}

    plan = {
        "format": FORMAT_PLAN,
        "raekker": [_raekke(egne) for egne in pr_noegle.values()],
        "nye_godser": _nye(poster, "nye_godser", flere),
        "nye_organisationer": _nye(poster, "nye_organisationer", flere),
        "uden_for_planen": sorteret["uden_for_planen"],
        "navne_uden_binding": sorteret["navne_uden_binding"],
    }
    tjek_daekning(udtraek, plan)
    return plan


def _forholdsnoegle(tekst: str, slags: str, raekke: dict, gruppe) -> tuple:
    """Hvad et `skriv` af et gods eller embede bliver til: gruppe, mål, rolle og periode."""
    def vaerdi(navn: str) -> str | None:
        if navn in raekke["laest"]:
            return raekke["laest"][navn]
        v = raekke["dele"].get(navn)
        return tekst[v[0]:v[1]] if v else None

    gods, navn = slags in _GODS, vaerdi("navn")
    rolle = raekke["ejerform"] if gods else _norm_tekst(vaerdi("rolle"))
    maal = tuple(raekke["maal"]) if raekke["maal"] else (
        "ny", _gods_gruppering(navn) if gods else _orgnoegle(navn or vaerdi("rolle")))
    return tuple(sorted(gruppe)), gods, maal, rolle, _norm_periode(vaerdi("periode"))


def tjek_daekning(udtraek: dict, plan: dict) -> None:
    """Værn for sig på den færdige plan: hver nøgle præcis én gang, kun kendte koder og intet `skriv`, der ikke må."""
    forslag = {f["noegle"]: f for f in udtraek["forslag"]}
    noegler = [r["noegle"] for r in plan["raekker"]]
    raekker = set(noegler)
    talt = Counter(f["praedikat"] for n, f in forslag.items() if n not in raekker)
    if len(raekker) != len(noegler) or raekker - set(forslag) or dict(talt) != plan["uden_for_planen"]:
        raise PlanFejl("FAKTATILLAEG_DAEKNING")

    udfald = [(r, x) for r in plan["raekker"] for x in (r, *r.get("delresultater", ()))]
    if any(x["kode"] not in KODER.get(x["udfald"], ()) for _, x in udfald):
        raise PlanFejl("FAKTATILLAEG_KODE_UKENDT")

    db = _Db(udtraek)
    skrevne: set = set()
    for r, x in udfald:
        if x["udfald"] != "skriv" or "delresultater" in x:
            continue
        person = db.personer.get(forslag[r["noegle"]]["person_id"])
        if r["slags"] in _ALDRIG_SKRIV or person is None or not person["gruppe_doed"]:
            raise PlanFejl("FAKTATILLAEG_VAERN")
        if r["slags"] in _ENKELT and x["kode"] == "NY":
            art, id_ = x["maal"]
            ider = person["gruppe"] if art == "person" else (id_,)
            if db.fakta(art, ider, r["slags"]):
                raise PlanFejl("FAKTATILLAEG_VAERN")
        # Sidste værn for designets 5.2; rækkerne har allerede fået kortet PERSON_KLADDE_ELLER_ALIAS.
        if person["staged"]:
            raise PlanFejl("FAKTATILLAEG_PERSON_KLADDE")
        if not person["kanonisk"]:
            raise PlanFejl("FAKTATILLAEG_PERSON_ALIAS")
        if r["slags"] in (*_GODS, *_EMBEDE):
            noegle = _forholdsnoegle(forslag[r["noegle"]]["tekst"], r["slags"], x, person["gruppe"])
            if noegle in skrevne:
                raise PlanFejl("FAKTATILLAEG_DOBBELT_SKRIV")
            skrevne.add(noegle)


def taellinger(udtraek: dict, plan: dict) -> dict:
    """Kun antal: det, kommandoen må skrive ud."""
    tekster = {f["noegle"]: f["tekst"] for f in udtraek["forslag"]}
    pr_slags: dict = {}
    pr_kode: dict = {}
    for r in plan["raekker"]:
        pr_slags.setdefault(r["slags"], Counter())[r["udfald"]] += 1
        pr_kode.setdefault(r["udfald"], Counter())[r["kode"]] += 1
    aabne = Counter(faktatillaeg_udsnit.del_op(r["slags"], tekster[r["noegle"]])["aaben"]
                    for r in plan["raekker"] if r["kode"] == "AABENT_UDSNIT")
    return {
        "raekker": len(plan["raekker"]),
        "pr_slags": pr_slags,
        "pr_kode": pr_kode,
        "kort_pr_leverance": Counter(r["leverance"] for r in plan["raekker"] if r["udfald"] == "kort"),
        "nye_godser": len(plan["nye_godser"]),
        "nye_organisationer": len(plan["nye_organisationer"]),
        "steder_uden_opslag": sum(r["slags"] in _MED_DATO and ("sted" in r["dele"] or "sted" in r["laest"])
                                  and r["sted_id"] is None for r in plan["raekker"]),
        "aabne_udsnit": aabne,
        "uden_for_planen": plan["uden_for_planen"],
        "navne_uden_binding": plan["navne_uden_binding"],
    }


# ---------------------------------------------------------------- kommandoen


def _json(data: bytes | str, kode: str):
    def uden_dubletter(par):
        ud = dict(par)
        if len(ud) != len(par):
            raise ValueError(kode)
        return ud

    try:
        return json.loads(data, object_pairs_hook=uden_dubletter)
    except (ValueError, RecursionError):
        raise PlanFejl(kode) from None


def _laes_udtraek(data: bytes | str) -> dict:
    kode = "FAKTATILLAEG_UDTRAEK_UGYLDIGT"
    d = _json(data, kode)
    if not (isinstance(d, dict) and d.get("format") == FORMAT_UDTRAEK and type(d.get("source_id")) is int
            and type(d.get("udeladt_ikke_doed")) is int and all(isinstance(d.get(k), list) for k in _LISTER)
            # Et udtræk fra før forholdene fik konklusion må tages igen.
            and all(isinstance(r, dict) and "konklusion" in r for r in d["forhold"])):
        raise PlanFejl(kode)
    return d


def _hent_udtraek(psql, import_key: str) -> tuple[str, dict]:
    i_planen = ",".join(p for p, v in faktatillaeg_sorter.PRAEDIKATER.items()
                        if v["behandling"] != faktatillaeg_sorter.UDEN_FOR_PLANEN)
    try:
        exitkode, stdout, stderr = psql(SQL, {"import_key": import_key, "i_planen": i_planen})
    except (OSError, UnicodeError):
        raise PlanFejl("FAKTATILLAEG_PSQL_FEJL") from None
    if exitkode != 0:
        ukendt = "FAKTATILLAEG_IMPORT_UKENDT"
        raise PlanFejl(ukendt if ukendt in stderr else "FAKTATILLAEG_PSQL_FEJL")
    return stdout, _laes_udtraek(stdout)


def _udtraek(mappe: Path, import_key: str, psql) -> dict:
    ud = check_private_path(mappe / "udtraek.json", mappe)
    if psql is None:
        import run_import_chain  # den eneste vej til en database: en lokal kopi over en socket

        psql = run_import_chain.lokal_kopi_kald()[0]
    raa, d = _hent_udtraek(psql, import_key)
    write_private_replace(ud, raa)
    return {"forslag": len(d["forslag"]), "personer": len(d["personer"]), "udeladt_ikke_doed": d["udeladt_ikke_doed"]}


def _plan(mappe: Path) -> dict:
    ud = check_private_path(mappe / "plan.json", mappe)
    if ud.exists():
        write_private_replace(ud, IKKE_FAERDIG)
    raa = check_private_path(mappe / "udtraek.json", mappe).read_bytes()
    svar = check_private_path(mappe / "udsnit.json", mappe)
    raa_svar = svar.read_bytes() if svar.exists() else b"{}"
    udtraek = _laes_udtraek(raa)
    plan = laeg_plan(udtraek, _json(raa_svar, "FAKTATILLAEG_UDSNIT_UGYLDIGT"))
    # Arket og skriverne skal kunne se, hvad planen bygger på.
    plan["grundlag"] = {"import_key": udtraek["import_key"], "udtraek_sha256": hashlib.sha256(raa).hexdigest(),
                        "udsnit_sha256": hashlib.sha256(raa_svar).hexdigest()}
    write_private_replace(ud, json.dumps(plan, ensure_ascii=False, indent=1, sort_keys=True) + "\n")
    return taellinger(udtraek, plan)


def main(argv: "list[str] | None" = None, psql=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    under = parser.add_subparsers(dest="hvad", required=True)
    for navn in ("udtraek", "plan"):
        kommando = under.add_parser(navn)
        kommando.add_argument("--mappe", required=True, type=Path, help="privat mappe uden for repoet")
        if navn == "udtraek":
            kommando.add_argument("--import-key", required=True)
    a = parser.parse_args(argv)
    try:
        rapport = _udtraek(a.mappe, a.import_key, psql) if a.hvad == "udtraek" else _plan(a.mappe)
    except OSError:
        print("FAKTATILLAEG_FIL_FEJL", file=sys.stderr)
        return 2
    except Exception as fejl:  # ingen traceback og ingen besked, der kan rumme indhold: kun en kode
        kode = str(getattr(fejl, "kode", fejl))
        print(kode if re.fullmatch(r"[A-Z][A-Z0-9_]+", kode) else "FAKTATILLAEG_INTERN_FEJL", file=sys.stderr)
        return 2
    print(json.dumps(rapport, ensure_ascii=False, indent=1, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())

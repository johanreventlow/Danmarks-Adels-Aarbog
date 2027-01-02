"""Slår gods, organisation og sted op i udtrækket (7b L2/L3, opgave 4; designets afsnit 8).

Hver funktion får delen fra udsnittet og udtrækket (`daa-faktatillaeg-udtraek/1`) og svarer
`{"udfald", "ids", "ligner", "modstrid"}`. Intet opslag vælger mellem to muligheder: ved tvivl er svaret »flere«,
en modstrid eller »ingen«. `ligner` binder aldrig: ved »ingen« er den det eneste værn mod et nyt gods, vi allerede
har, og ellers rummer den kun `ikke_gods`-rækker, som aldrig står i `ids`. Godsreglerne kommer fra #471 (`tools/godser-471/forslag.py`, hentet ved sti og uændret).
"""
from __future__ import annotations

import hashlib
import importlib.util
import re
import sys
import unicodedata
from dataclasses import dataclass
from pathlib import Path


def _indlaes_forslag():
    navn = "godser471_forslag"  # ikke »forslag«: CI kører tools/godser-471's tests i samme proces
    if navn not in sys.modules:
        sti = Path(__file__).resolve().parents[4] / "tools" / "godser-471" / "forslag.py"
        spec = importlib.util.spec_from_file_location(navn, sti)
        modul = importlib.util.module_from_spec(spec)
        sys.modules[navn] = modul  # dataclass slår modulet op, mens det indlæses
        spec.loader.exec_module(modul)
    return sys.modules[navn]


_F = _indlaes_forslag()

_PARENTES_RE = re.compile(r"\([^()]*\)|\[[^\[\]]*\]")
_AARSTAL_RE = re.compile(r"(?:\bca\.\s*)?\b1\d{3}\b(?:\s*[-\u2010-\u2014]\s*(?:\d{1,4}\b|†)?)?")
# Led i en stedangivelse: »Prøve S., Opdigt H.«, »(Prøve Sogn)« og »i Prøve S. i Opdigt H.«.
_LED_RE = re.compile(r"[(),;]|(?:^|(?<=\s))(?:i|paa|på|ved)\s+")
_MARKOER_RE = re.compile(r"(?<!\w)(?:S\.|Sogn|H\.|Herred)(?!\w)")
# Ord, der kun siger, hvad slags ejendom navnet er. De ses der bort fra i `ligner`, aldrig i et hit.
# Ingen eksisterende liste dækker dem: AFFIX (kort-wikidata) og _BETEGNELSE (#471 fase 2b) tager kun ord for enden.
_ARTSORD_RE = re.compile(
    r"(?:lens)?(?:grevskab|baroni)(?:et|er|erne|ene)?|stamhus(?:et|e|ene)?|majorat(?:et|er)?"
    r"|(?:allodial|fideikommis)?gods(?:et|er|erne)?|fideikommis(?:set)?|(?:hoved|herre|sæde)?g(?:å|aa)rd(?:en|e|ene)?"
    r"|len(?:et)?|slot(?:tet)?|landsted(?:et)?|gut|schloss|rittergut|herrenhaus|gutshaus")
# Samme mønster som private.er_relativ_ordlyd i schema.sql.
_RELATIV_RE = re.compile(r"(^|[\s(,])(s\.\s?st\.|smst\.|s\.\s?m\.|s\.\s?[åÅ]\.)($|[\s),;])", re.I)


@dataclass(frozen=True)
class _Navn:
    noegle: str  # hele navnet; kun ens nøgler er et hit
    kerne: str  # uden tilføjelse (»ved …«, », … H.«, »med …«)
    led: frozenset  # navnene i en liste (»X og Y«)
    parenteser: tuple
    art: str  # gård | grevskab | baroni | stamhus, efter formordet


def _svar(udfald: str, ids=(), ligner=(), modstrid: str | None = None) -> dict:
    return {"udfald": udfald, "ids": sorted(ids), "ligner": sorted(ligner), "modstrid": modstrid}


def _uden_parenteser(tekst: str) -> tuple[str, tuple]:
    parenteser = []
    while fund := _PARENTES_RE.findall(tekst):
        parenteser += [p[1:-1].strip() for p in fund if p[1:-1].strip()]
        tekst = _PARENTES_RE.sub(" ", tekst)
    return tekst, tuple(parenteser)


def _rens(tekst: str | None) -> tuple[str, tuple]:
    """Navnet uden årstal, parenteser og »til«, og parentesernes indhold."""
    s = unicodedata.normalize("NFC", tekst or "").replace("\u00ad", "")
    s, parenteser = _uden_parenteser(_AARSTAL_RE.sub("", s))
    s = re.sub(r"\s+([,.;:])", r"\1", re.sub(r"\s+", " ", s)).strip(" ,;:")
    s = re.sub(r"\s+til$", "", re.sub(r"^til\s+", "", s, flags=re.I), flags=re.I)
    return s, parenteser


# Samme tegn som i private.tillaeg_maal_navneform: blanktegn og parentestegn bliver mellemrum, usynlige tegn forsvinder.
_FORM_TEGN = {ord(c): " " for c in "\t\n\v\f\r \x85\xa0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a"
              "\u2028\u2029\u202f\u205f\u3000()"} | {c: None for c in (0xAD, *range(0x200B, 0x2010), *range(0x202A, 0x202F), *range(0x2060, 0x2065), 0xFEFF)}
# Tegn, der aldrig må stå i et nyt navn; samme som i private.tillaeg_kort_tekst_ok.
_NAVN_FORBUDT = re.compile("^ | $|  |[\x01-\x1f\x7f-\xa0\xad\u1680\u2000-\u200f\u2028-\u202f\u205f-\u206f\u2588\u3000\ufeff]")


def maal_navneform(navn: str) -> str:
    """Navnet, som serveren sammenligner nye og kendte mål på (trinnet nyt_maal). Snævrere end søgningen nedenfor."""
    s = unicodedata.normalize("NFC", navn.translate(_FORM_TEGN)).lower()
    return " ".join(x for x in s.split(" ") if x)


def maal_navn_ok(navn: str) -> bool:
    """Om serveren tager imod navnet på et nyt mål, som det er skrevet."""
    return (len(navn) <= 200 and any(c.isalpha() or c.isdecimal() for c in navn) and unicodedata.is_normalized("NFC", navn)
            and not _NAVN_FORBUDT.search(navn))


def maal_noegle(art: str, navn: str) -> str:
    """Nøglen i elementet tillaeg:nyt_maal:<nøgle>; art er gods eller organisation."""
    return hashlib.sha256(f"{art}:{maal_navneform(navn)}".encode()).hexdigest()


def _gods_navn(tekst: str | None) -> _Navn:
    s, parenteser = _rens(tekst)
    n = _F.parse_navn(s)
    # parse_navn skærer »X med Y« ned til X. Så smalt rammes her ikke: hele navnet er nøglen, og X er kernen.
    sammensat = n.liste in ("med", "flertal") or n.sammen_med
    return _Navn(_F.navn_ens(s if sammensat else n.hoved), _F.navn_ens(n.kerne),
                 frozenset(_F.navn_ens(d) for d in n.dele), parenteser, n.art)


def _naesten(a: str, b: str) -> bool:
    fa, fb = _F.fold(a), _F.fold(b)
    return bool(fa) and (fa == fb or _F._naer(fa, fb))


def _parentes_strid(a: tuple, b: tuple) -> bool:
    """Begge har en parentes, og ingen er ens (#471: »Prøve (Testø)« og »Prøve (Opdigtland)« er to)."""
    ea, eb = {_F.navn_ens(x) for x in a}, {_F.navn_ens(x) for x in b}
    return bool(ea and eb and not ea & eb)


def _uden_artsord(navn: str) -> str:
    """Navnet foldet uden art-ord. Består det kun af art-ord, er svaret tomt og ligner intet."""
    return _F.fold(" ".join(o for o in navn.split() if not _ARTSORD_RE.fullmatch(o.strip(",.;:"))))


def _stednavnsled(tekst: str | None) -> list[str]:
    """Leddene i en stedangivelse, med »sogn« og »herred« skrevet med stort."""
    t = re.sub(r"(?<!\w)(sogn|herred)(?!\w)", lambda m: m[1].capitalize(), unicodedata.normalize("NFC", tekst or ""))
    return [led.strip() for led in _LED_RE.split(t)]


def _egne(tekst: str | None) -> set:
    """Det i en stedangivelse, der hverken er sogn, herred eller en relativ henvisning (»s.st.«): egnen, foldet."""
    ud = set()
    for led in _stednavnsled(tekst):
        if not _RELATIV_RE.search(led):
            rest = re.sub(r"^\W*(?:og\s+)?", "", _MARKOER_RE.split(led)[-1])
            ud.add(_F.fold(rest))
    return ud - {""}


def _sogne_og_herreder(*tekster: str | None) -> dict:
    """{»sogn«|»herred«: {foldede navne}}. Kun fold: »Øster« og »Vester« må aldrig blive ens (ikke `samme_sted`)."""
    ud: dict = {}
    for tekst in tekster:
        for led in _stednavnsled(tekst):
            dele = _F.sted_dele(led) if len(_MARKOER_RE.findall(led)) == 1 else {}
            for niveau, navn in dele.items() or _F.sogne_i_navn(led):
                ud.setdefault(niveau, set()).add(_F.fold(navn))
    return ud


def _modstrid(bog: _Navn, navn: str, sted: str | None, gods: dict, sammenlagte: list) -> str | None:
    """Modstrid mellem bogen og det overlevende gods. En sammenlagt rækkes sted og parentes tæller kun for det,
    den overlevende intet siger om. Stedet går forud for arten."""
    bogens = _sogne_og_herreder(navn, sted)
    egne = _sogne_og_herreder(gods["navn"], gods["sted"])
    arvede = _sogne_og_herreder(*(t for g in sammenlagte for t in (g["navn"], g["sted"])))
    db = {niveau: egne.get(niveau) or arvede.get(niveau) for niveau in egne.keys() | arvede.keys()}
    faelles = bogens.keys() & db.keys()
    if bogens and db:
        # Kun et sogn over for kun et herred kan ikke sammenlignes: så spørges der.
        if not faelles or any(not bogens[n] & db[n] for n in faelles):
            return "sted"

    # Parenteser med sogn eller herred er sammenlignet ovenfor.
    def egn(parenteser):
        return tuple(p for p in parenteser if not _sogne_og_herreder(p))

    db_egn = egn(_gods_navn(gods["navn"]).parenteser) or tuple(
        p for g in sammenlagte for p in egn(_gods_navn(g["navn"]).parenteser))
    if _parentes_strid(egn(bog.parenteser), db_egn):
        return "sted"
    # En anden egn end godsets (designets afsnit 8). Egne kendes ikke fra en liste: forskellig tekst er nok.
    par_egne = set().union(*map(_egne, _gods_navn(gods["navn"]).parenteser)) or set().union(
        *(_egne(p) for g in sammenlagte for p in _gods_navn(g["navn"]).parenteser))
    sted_egne = _egne(gods["sted"]) or set().union(*(_egne(g["sted"]) for g in sammenlagte))
    bog_egne = _egne(sted).union(*map(_egne, bog.parenteser))
    if bog_egne:
        if par_egne | sted_egne and not bog_egne & (par_egne | sted_egne):
            return "sted"
    elif par_egne and _sogne_og_herreder(sted) and not faelles:
        return "sted"  # bogens sogn eller herred kan ikke holdes op mod egnen
    if gods["slags"] and (gods["slags"] in _F.MAJORAT) != (bog.art in _F.MAJORAT):
        return "art"
    return None


def slaa_gods_op(navn: str, sted: str | None, udtraek: dict) -> dict:
    bog = _gods_navn(navn)
    if not bog.noegle:
        return _svar("ingen")
    godser = {g["id"]: g for g in udtraek["godser"]}
    bog_uden_art = {_uden_artsord(bog.noegle), _uden_artsord(bog.kerne)} - {""}
    ramte: dict = {}  # overlevende id -> de rækker, der bærer navnet
    tilfoejede, lignende = set(), set()  # »X ved …« til bogens »X«; næsten ens
    for g in godser.values():
        db = _gods_navn(g["navn"])
        if not db.noegle:
            continue
        overlevende = g["sammenlagt_i"] or g["id"]
        if db.noegle == bog.noegle:
            ramte.setdefault(overlevende, []).append(g)
        elif db.kerne == bog.noegle:
            tilfoejede.add(overlevende)
        elif (_naesten(bog.noegle, db.noegle) or _naesten(bog.kerne, db.kerne) or bog.noegle in db.led
              or bog_uden_art & {_uden_artsord(db.noegle), _uden_artsord(db.kerne)}):
            lignende.add(overlevende)

    mulige = set(ramte) | (tilfoejede if ramte else set())
    if not mulige:
        return _svar("ingen", ligner=[i for i in tilfoejede | lignende if godser[i]["slags"] != _F.IKKE_GODS])
    # En ikke_gods-række bindes aldrig og står derfor aldrig i `ids`; den vises i `ligner`.
    ikke_gods = {i for i in mulige if godser[i]["slags"] == _F.IKKE_GODS}
    if ikke_gods == mulige:
        return _svar("ikke_gods", ligner=ikke_gods)
    if len(mulige) > 1:
        return _svar("flere", mulige - ikke_gods, ligner=ikke_gods)
    (gid,) = mulige
    sammenlagte = [g for g in ramte[gid] if g["id"] != gid]
    return _svar("et_hit", mulige, modstrid=_modstrid(bog, navn, sted, godser[gid], sammenlagte))


def slaa_organisation_op(rolle: str, navn: str | None, udtraek: dict) -> dict:
    """Nævner bogen en institution, slås kun den op; ellers organisationen med rollens navn (K15)."""
    s, parenteser = _rens(rolle if navn is None else navn)
    noegle = _F.navn_ens(s)
    if not noegle:
        return _svar("ingen")
    ramte, lignende = {}, set()
    for r in udtraek["organisationer"]:
        db, db_parenteser = _rens(r["navn"])
        db = _F.navn_ens(db)
        if db == noegle:
            ramte[r["id"]] = db_parenteser
        elif _naesten(noegle, db):
            lignende.add(r["id"])
    if len(ramte) > 1:
        return _svar("flere", ramte)
    if ramte:
        (oid, db_parenteser), = ramte.items()
        if not _parentes_strid(parenteser, db_parenteser):
            return _svar("et_hit", [oid])
        lignende.add(oid)
    return _svar("ingen", ligner=lignende)


def _stedform(tekst: str) -> str:
    """private.stedform_norm (schema.sql). Parenteser hører med til skrivemåden."""
    s = unicodedata.normalize("NFC", tekst).lower().replace("\u00ad", "")
    return re.sub(r"\s+", " ", re.sub(r"-\r?\n", "", s)).strip()


def slaa_sted_op(sted: str, udtraek: dict) -> dict:
    """Kun samme skrivemåde rammer. Bærer flere steder navnet, når parenteserne ses der bort fra, er svaret »flere«.
    `steder[].former` er udtrækkets former med `opslag=true`."""
    if _RELATIV_RE.search(sted):
        return _svar("relativ")
    noegle = _stedform(sted)
    navn = _stedform(_uden_parenteser(sted)[0])
    if not navn:
        return _svar("ingen")
    samme_navn, ramte = set(), set()
    for s in udtraek["steder"]:
        for form in s["former"]:
            if _stedform(_uden_parenteser(form)[0]) == navn:
                samme_navn.add(s["id"])
                if _stedform(form) == noegle:
                    ramte.add(s["id"])
    if len(samme_navn) > 1:
        return _svar("flere", samme_navn)
    return _svar("et_hit", ramte) if ramte else _svar("ingen")

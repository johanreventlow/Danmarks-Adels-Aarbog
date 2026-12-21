#!/usr/bin/env python3
"""Kort spor 2: matcher steder og godser mod Wikidata-cachen (spec D) og bygger godshandlingerne (spec B).

Input (i `<mappe>`, privat, uden for repoet):
- `steder.json`, `godser.json` fra `udtraek.R` (kun offentlige brugsspor, D.0);
- `alle_steder.json` fra `udtraek.R` (alle steder; kun genbrugsmål for godssteder, aldrig slået op);
- `cache/*.jsonl` fra `wikidata.py`.

Output (i `<mappe>`):
- `match.jsonl` — én linje pr. sted og pr. gods, skema som Task 6-7 forbruger;
- `match.jsonl.sha256` — KUN når ingen række er `'fejl'` (ellers fjernes en gammel, og exit-koden er 1);
- `match-grunde.jsonl` — `{"art", "id", "grund"}` pr. linje (hvorfor rækken fik sit niveau);
- `ukendte-typer.json` — optælling af P31-typenavne, typetabellen ikke kender (udvid `typer.py` ud fra den).

Niveauer: 1 = sikker identitet og punkt på selve stedet (`sikker`); 2 = sikker identitet, punkt på et større sted i
nærheden, eller kun fundet uden for kernen (altid `omtrentlig`, spec D.1); 3 = identiteten er usikker;
4 = intet match; `'fejl'` = Wikidata-cachen er ufuldstændig for rækken (aldrig 4).

Runde 2 (efter stikprøve 1): på niveau 2 betyder `qid` »punktet er lånt herfra«, ikke identitet. Efterregler for et
ellers sikkert niveau-1-match: R2 alias uden slægtskab med label → niveau 2 (kræver `cache/etiketter.json`; mangler
nogen, skrives `mangler-etiketter.json`, og kørslen stopper med exit 1: kør `wikidata.py --etiketter <mappe>`, derefter
match igen), R3 gods/bygning med en landsby inden for 50 m → niveau 2, R4 nærnavn-gods (Levenshtein 1) → niveau 3.

Kør: python3 -I tools/kort-wikidata/match.py <mappe>
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import math
import os
import re
import sys
import unicodedata
from collections import Counter
from pathlib import Path

HER = Path(__file__).resolve().parent


def _laes_modul(navn: str, fil: str):
    # `python3 -I` lægger ikke scriptets mappe på sys.path, og »typer« er også et PyPI-navn: indlæs søskende via sti.
    if navn in sys.modules:
        return sys.modules[navn]
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


typer = _laes_modul("kort_typer", "typer.py")

# --- konstanter (spec D, »Til byggeren«) ---------------------------------------------------------------------------
# Kontekstgrænsen (»X ved Y«, overordnet sted) og navnefællereglens befolkningsgrænse. Udgangspunkterne fra spec'en
# (25 km, 20.000). De er IKKE målt mod de rigtige data (byggeren har hverken prod- eller netværksadgang); testene
# dækker spec'ens kendte fejl (Osterhof ved Itzehoe ~300 km, Skovridergården ved Støvring ~230 km, Paris/Wittenberg-
# fælden) med god margin. Controlleren justerer efter første rigtige kørsel og noterer værdien her.
KONTEKST_KM = 25.0
BEFOLKNING_MIN = 20000
SAMME_STED_KM = 5.0   # målingens `samme_sted`: kandidater inden for 5 km er ét sted
ADMIN_KM = 5.0        # en valgkreds o.l. viger for et stedemne med samme navn inden for 5 km (Kiel)

KERNE = (8.0, 53.0, 15.5, 58.0)      # vest, syd, øst, nord (som wikidata.KERNE)
EUROPA = (-11.0, 35.0, 32.0, 71.0)

PUNKT_TYPER = frozenset({"by", "bydel", "sogn", "kirke", "gods", "bygning", "gade"})
BY_NIVEAU = frozenset({"by", "bydel", "sogn"})
OMRAADE = frozenset({"land", "region"})
IKKE_GODSSTED = frozenset({"sogn", "herred", "amt", "land", "region"})

# --- målingens normalisering (wd_local.py, uændret bortset fra navnene) -------------------------------------------
AFFIX = re.compile(r"^(gut|herrenhaus|gutshaus|schloss|rittergut|hof|herregarden|slottet)\s+|\s+(herregard|hovedgard|gods"
                   r"|slot|gut|gard|gaard|sateri|slott|herrgard)$")


def _grundnorm(s: str) -> str:
    """Målingens `norm` uden det sidste trin (AFFIX); bruges også til at se, om navnet bærer et bygningsaffiks."""
    s = unicodedata.normalize("NFKD", (s or "").lower())
    s = s.replace("aa", "a").replace("å", "a").replace("ø", "o").replace("æ", "ae").replace("ß", "ss")
    s = "".join(c for c in s if not unicodedata.combining(c))
    s = re.sub(r"[^a-z0-9]+", " ", s).strip()
    return re.sub(r"\s*\b(nævnt|naevnt)\b.*$", "", s)


def norm(s: str) -> str:
    return AFFIX.sub("", _grundnorm(s)).strip()


KIRKE = re.compile(r"\s+(domkirkes kor|domkirke|klosterkirke|kirkegård|kirkegaard|kirke|kapel|slotskirke)$", re.I)


def varianter(navn: str) -> list[tuple[str, str]]:
    n = re.sub(r"\([^)]*\)", "", navn or "").strip()
    n = re.sub(r"^(til|paa|på)\s+", "", n, flags=re.I)
    n = re.sub(r"^(grevskab(et|erne)?|baroni(et)?|stamhus(et)?)\s+", "", n, flags=re.I)
    n = n.split(",")[0].strip()
    n = re.split(r"\s+(i|ved|bei|paa|på)\s+", n)[0].strip()
    n = re.split(r"\s+og\s+", n)[0].strip()
    out = [(n, "fuld")] if n else []
    m = KIRKE.search(n)
    if m:
        by = KIRKE.sub("", n).strip()
        if by:
            out.append((by, "by"))
    if "aa" in n.lower():
        out.append((re.sub("aa", "å", n).replace("Aa", "Å"), out[0][1] if out else "fuld"))
    return out


# --- forkortelser og henvisninger (spec D.4; lukket liste) --------------------------------------------------------
# Foldes kun ud til matching, aldrig i navnet. K./S./H. foldes kun efter et ord (»Jordløse K.«), ikke forrest, hvor
# »S.« typisk er Sankt.
FORKORTELSER = (
    (re.compile(r"(?<!\w)Kbhvn\.?(?!\w)"), "København"),
    (re.compile(r"(?<=\w)\s+K\.(?=\s|,|$)"), " Kirke"),
    (re.compile(r"(?<=\w)\s+S\.(?=\s|,|$)"), " Sogn"),
    (re.compile(r"(?<=\w)\s+H\.(?=\s|,|$)"), " Herred"),
)

HENVISNINGER = frozenset({"smst", "sammesteds", "samme sted", "s st", "smstds", "ibid", "ibidem", "do", "dito"})


def foldud(navn: str) -> str:
    s = navn or ""
    for rx, ud in FORKORTELSER:
        s = rx.sub(ud, s)
    return s


def er_henvisning(navn: str) -> bool:
    return norm(navn) in HENVISNINGER


def raekketype(navn: str) -> str | None:
    """Stedets art ud fra navnet alene (efter udfoldning): kirke, sogn, herred, amt eller None."""
    v = varianter(foldud(navn))
    if not v:
        return None
    grund = v[0][0]
    if KIRKE.search(grund):
        return "kirke"
    for ord_, t in (("sogn", "sogn"), ("herred", "herred"), ("amt", "amt")):
        if re.search(rf"\s{ord_}$", grund, re.I):
            return t
    return None


def har_bygningsaffiks(navn: str) -> bool:
    """»Brombøl Slot«, »Schloss Brombøl«, »Lunde Herregård«: navnet siger bygning/gods, selv om `norm` fjerner ordet."""
    v = varianter(foldud(navn))
    return bool(v) and bool(AFFIX.search(_grundnorm(v[0][0])))


# Sogn står bevidst IKKE her (fix-runde 2, controllerens afgørelse): et fundet sogn er et punktkrav, og et ufundet
# sogn (»Lunde, Vesterby S.«) er en punkttilføjelse, der ikke kan findes → niveau 3.
OMRAADEORD = re.compile(r"\b(herred|amt|landkreds|landkreis|kreis|provins|provinz|stift|hertugdømme|herzogtum"
                        r"|region)\b", re.I)


def er_omraadenavn(navn: str) -> bool:
    """En tilføjelse, der efter navnet er et område (herred, amt, Landkreis …), ikke et punkt. Et sogn er et punkt."""
    return raekketype(navn) in ("herred", "amt") or bool(OMRAADEORD.search(foldud(navn)))


# Godsets art (vocab estate_slags): kun majorater kan matche et område (grevskabet som enhed, spec B).
MAJORATER = frozenset({"grevskab", "baroni", "stamhus"})

# Grunde, der markerer en usikker identitet, som navnereglen aldrig løfter (fix-runde 1).
BLOKERENDE_GRUNDE = ("kontekstbrud", "navnefælle", "kontekst ikke fundet", "nærnavn-gods")


def kontekstnavne(navn: str) -> list[str]:
    """Stednavne i tilføjelser: »X ved Y« / »X i Y« / »X, Y, Z« → [Y] / [Y, Z]. Fra det fulde navn (før varianter)."""
    n = re.sub(r"\([^)]*\)", "", foldud(navn)).strip()
    n = re.sub(r"^(til|paa|på)\s+", "", n, flags=re.I)
    dele = [d.strip() for d in n.split(",")]
    ud = []
    m = re.split(r"\s+(?:i|ved|bei|paa|på)\s+", dele[0], maxsplit=1)
    if len(m) == 2 and m[1].strip():
        ud.append(m[1].strip())
    ud += [d for d in dele[1:] if d]
    return ud


# --- geometri -----------------------------------------------------------------------------------------------------

def km(a: dict, b: dict) -> float:
    """Haversine-afstand i km (målingens formel)."""
    return 6371 * 2 * math.asin(math.sqrt(
        math.sin(math.radians(b["lat"] - a["lat"]) / 2) ** 2
        + math.cos(math.radians(a["lat"])) * math.cos(math.radians(b["lat"]))
        * math.sin(math.radians(b["lon"] - a["lon"]) / 2) ** 2))


def _i_boks(e: dict, boks) -> bool:
    return e.get("lat") is not None and boks[1] <= e["lat"] <= boks[3] and boks[0] <= e["lon"] <= boks[2]


def i_kernen(e: dict) -> bool:
    return _i_boks(e, KERNE)


def i_europa(e: dict) -> bool:
    return _i_boks(e, EUROPA)


def samme_sted(pick: list[dict], graense: float = SAMME_STED_KM) -> bool:
    return all(km(pick[0], e) <= graense for e in pick[1:])


# --- kontekst og opslag -------------------------------------------------------------------------------------------

def byg_kontekst(kerne: list[dict], byer: list[dict], typenavne: dict[str, str], fejl: dict | None = None,
                  landenavne: dict[str, str] | None = None, etiketter: dict | None = None) -> dict:
    """Navneindeks over alle emner (kerne + byer) og et særskilt indeks over byerne (navnefællereglen).
    `etiketter` ({QID: {labels, aliases}}, fra wikidata.py --etiketter) aktiverer alias-reglen R2; uden dem springes den
    over. `alle` er alle emner i Europa (til R3 og R4); `_cache` rummer afledte indekser, bygget ved første brug."""
    def med_label(e):
        return {**e, "label": e.get("label") or (e["names"][0] if e.get("names") else "")}

    indeks: dict[str, list[dict]] = {}
    set_qid: set[str] = set()
    alle: list[dict] = []
    for e in [*kerne, *byer]:
        if e["qid"] in set_qid or not i_europa(e):
            continue
        set_qid.add(e["qid"])
        e = med_label(e)
        alle.append(e)
        for n in {norm(x) for x in e.get("names", [])}:
            if n:
                indeks.setdefault(n, []).append(e)
    byidx: dict[str, list[dict]] = {}
    for e in map(med_label, byer):
        if i_europa(e):
            for n in {norm(x) for x in e.get("names", [])}:
                if n:
                    byidx.setdefault(n, []).append(e)
    # Navne som »Gut X: Herrenhaus« (#659, Wittenberg): kolonet overlever `norm`, så emnet rammer aldrig det bare »X«.
    # Delen før kolonet indekseres særskilt og bruges KUN til arkets kandidatliste, aldrig af `klassificer`.
    kolonidx: dict[str, list[dict]] = {}
    for e in alle:
        egne = {norm(x) for x in e.get("names", [])}
        for n in {norm(x.split(":")[0]) for x in e.get("names", []) if ":" in x} - egne:
            if n:
                kolonidx.setdefault(n, []).append(e)
    f = {"fliser": [], "lande": [], "typer": []}
    f.update(fejl or {})
    return {"indeks": indeks, "byer": byidx, "kolon": kolonidx, "typer": typenavne, "fejl": f,
            "landenavne": landenavne or {}, "etiketter": etiketter, "alle": alle, "_cache": {}}


def slaa_op(navn: str, kontekst: dict) -> list[dict]:
    """Kandidater for et navn: alle emner, hvis normaliserede navn er lig en variant af det udfoldede navn.
    Hver kandidat bærer `variant` og `art` ('fuld' eller 'by' = kirkenavnet uden »Kirke«)."""
    out, set_ = [], set()
    for v, art in varianter(foldud(navn)):
        for e in kontekst["indeks"].get(norm(v), []):
            if e["qid"] not in set_:
                set_.add(e["qid"])
                out.append({**e, "variant": v, "art": art})
    return out


def _annoter(k: dict, kontekst: dict) -> dict:
    labels = [kontekst["typer"].get(p, "") for p in k.get("p31", [])]
    return {**k, "labels": labels, "type": typer.p31_til_type(labels), "admin": typer.er_administrativ(labels),
            "ikke_sted": typer.er_ikke_sted(labels), "kerne": i_kernen(k)}


def kontekstkrav(raekke: dict, kontekst: dict) -> tuple[list[list[dict]], list[str], list[str], bool]:
    """Afstandskrav fra tilføjelser i navnet og fra det overordnede steds punkt.

    Returnerer (krav, omraader, ufundne, usikker):
    - `krav`: én liste af mulige punkter pr. tilføjelse, der kan findes som punkt, plus det overordnede steds punkt.
      Fejl lukket: ethvert fundet emne tæller som punkt, også med ukendt type; kun land/region/amt/herred og
      ikke-steder springes over.
    - `omraader`: tilføjelser, der er områder (findes kun som land/region/amt/herred, eller er et områdenavn som
      »Vesterby Herred«, »Flensborg Landkreds«): intet krav, ingen bekræftelse.
    - `ufundne`: tilføjelser, der burde være et punkt, men ikke kan findes. Rækken går til niveau 3 (spec A: en usikker
      identitet skrives aldrig automatisk).
    - `usikker`: opslaget kan ikke stoles på (typenavne for et kontekstemne mangler, eller en tilføjelse findes ikke,
      mens bylisten er ufuldstændig): rækken er `fejl`."""
    fejl = kontekst.get("fejl") or {}
    ftyper = set(fejl.get("typer") or [])
    krav, omraader, ufundne, usikker = [], [], [], False
    for cn in kontekstnavne(raekke["navn"]):
        ents = [_annoter(e, kontekst) for e in slaa_op(cn, kontekst)]
        if any(p in ftyper for e in ents for p in e["p31"]):
            usikker = True
        ents = [e for e in ents if not e["ikke_sted"]]
        punkter = [e for e in ents if e["type"] not in ("land", "region", "amt", "herred")]
        byer = [e for e in punkter if e["type"] in ("by", "bydel")] or punkter
        if byer:
            krav.append(byer)
        elif ents or er_omraadenavn(cn):
            omraader.append(cn)
            if fejl.get("lande"):  # en manglende by på bylisten kunne have gjort tilføjelsen til et punkt (fix-runde 2)
                usikker = True
        else:
            ufundne.append(cn)
            if fejl.get("lande"):
                usikker = True
    fp = raekke.get("foraelderpunkt")
    if fp and fp.get("lat") is not None and fp.get("lon") is not None:
        krav.append([{"lat": fp["lat"], "lon": fp["lon"]}])
    return krav, omraader, ufundne, usikker


def _overholder(k: dict, krav: list[list[dict]]) -> bool:
    return all(any(km(k, p) <= KONTEKST_KM for p in req) for req in krav)


def _navnefaeller(valgte: list[dict], kontekst: dict) -> list[dict]:
    qids = {k["qid"] for k in valgte}
    ud, set_ = [], set()
    for v in {norm(k["variant"]) for k in valgte if k.get("variant")}:
        for b in kontekst["byer"].get(v, []):
            if (b["qid"] not in qids and b["qid"] not in set_ and not i_kernen(b)
                    and (b.get("befolkning") or 0) >= BEFOLKNING_MIN
                    and all(km(b, k) > SAMME_STED_KM for k in valgte)):
                set_.add(b["qid"])
                ud.append(b)
    return ud


# --- klassifikation (spec D.1-D.5) --------------------------------------------------------------------------------

def _res(niveau, grund, sikkerhed=None, qid=None, lat=None, lon=None, type_=None, qid_rolle=None) -> dict:
    """`qid_rolle`: 'identitet' (stedet ER emnet) | 'laant' (punktet er lånt fra emnet) | None (ingen QID)."""
    assert (qid is None) == (qid_rolle is None), (qid, qid_rolle)
    return {"niveau": niveau, "sikkerhed": sikkerhed, "qid": qid, "lat": lat, "lon": lon, "type": type_,
            "grund": grund, "qid_rolle": qid_rolle}


def _herregaardsagtig(k: dict) -> bool:
    """Et gods' sikre match: en herregård, eller en bygning af herregårdsart (castle/palace/mansion). Målingens 20/20
    dækkede kun dem; en generisk bygning (house, building, villa …) er ikke nok til `sikker`."""
    return k["type"] == "gods" or (k["type"] == "bygning"
                                    and any(typer._norm(l) in typer.HERREGAARDSAGTIG for l in k["labels"]))


def _typelag(gods: bool, rtype: str | None, pulje: list[dict], majorat: bool = False,
             bygningsnavn: bool = False) -> list[tuple[str, list[dict]]]:
    if gods:
        lag = [("gods", [k for k in pulje if _herregaardsagtig(k) and k["art"] == "fuld"])]
        if majorat:  # kun et områdemajorat kan matche grevskabet/baroniet som enhed (spec B)
            lag.append(("region", [k for k in pulje if k["type"] in OMRAADE]))
        return lag + [("by", [k for k in pulje if k["type"] in BY_NIVEAU])]
    if bygningsnavn:  # »X Slot«/»Schloss X«: samme filter som et gods' sikre lag (fix-runde 2); ellers niveau 3
        return [("bygningsnavn", [k for k in pulje if _herregaardsagtig(k) and k["art"] == "fuld"])]
    if rtype == "kirke":
        return [("kirke", [k for k in pulje if k["type"] == "kirke" and k["art"] == "fuld"]),
                ("kirkebygning", [k for k in pulje if k["type"] in ("bygning", "gods") and k["art"] == "fuld"]),
                ("by", [k for k in pulje if k["type"] in BY_NIVEAU and k["art"] == "by"])]
    return [("alle", [k for k in pulje if k["type"] is not None])]


def _prio(rtype: str | None, gods: bool, bygningsnavn: bool = False):
    """Hvilken kandidat i en klynge (≤ 5 km), der er stedet. Et nøgent stednavn er bebyggelsen, ikke slottet ved
    den (»Schloss X« og »X Slot« normaliseres til X); navnereglen (spec B) flytter et godsnavn til herregården."""
    if gods or bygningsnavn:
        orden = ("gods", "bygning") + typer.PRIORITET
    elif rtype == "kirke":
        orden = ("kirke",) + typer.PRIORITET
    else:
        orden = ((rtype,) if rtype else ()) + ("by", "bydel") + typer.PRIORITET

    def noegle(k: dict) -> int:
        return orden.index(k["type"]) if k["type"] in orden else len(orden)
    return noegle


# --- efterregler for niveau 1 (runde 2: R2 alias, R3 delt landsbykoordinat, R4 nærnavn-gods) ---------------------------
KOPI_M = 50.0               # R3: et gods/en bygning med en landsby inden for så mange meter har fået landsbyens punkt
NAERNAVN_MIN = 5            # R4: rækkens normaliserede navn skal have mindst så mange tegn
IKKE_NAERNAVN = frozenset({"gods", "sogn", "herred", "kirke"})   # R4: disse typer er specifikke nok
GUT = re.compile(r"^(gut|schloss|slot)\s+")


def levenshtein(a: str, b: str) -> int:
    if a == b:
        return 0
    if len(a) < len(b):
        a, b = b, a
    foer = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        nu = [i]
        for j, cb in enumerate(b, 1):
            nu.append(min(foer[j] + 1, nu[j - 1] + 1, foer[j - 1] + (ca != cb)))
        foer = nu
    return foer[-1]


def _noegle(s: str) -> str:
    """R2's sammenligningsnøgle: `norm` uden alt ikke-alfanumerisk."""
    return re.sub(r"[^a-z0-9]", "", norm(s))


def _beslaegtet(a: str, b: str) -> bool:
    """Den ene nøgle indeholder den anden, eller Levenshtein ≤ 2."""
    return bool(a) and bool(b) and (a in b or b in a or levenshtein(a, b) <= 2)


ADMIN_ORD = frozenset({"kommune", "kommun", "municipality", "gemeinde", "kreis", "landkreis", "amt", "sogn", "parish",
                       "socken", "herred", "kirchspiel"})


def _label_noegle(s: str) -> str:
    """En labels sammenligningsnøgle uden administrative ord (»Nordhof Kommune« → »nordhof«): et alias som »Kommune«
    er ikke slægt med en label bare fordi labelen indeholder ordet."""
    ord_ = [o for o in norm(s).split() if o not in ADMIN_ORD]
    return "".join(ord_) or _noegle(s)


def alias_paa_stoerre_sted(navn: str, qid: str, kontekst: dict) -> str | None:
    """R2: 'alias' hvis navnet kun rammer aliaser på emnet (ingen label), og intet ramt alias er beslægtet med nogen
    label (administrative ord fjernet) — så er emnet et større sted (fx en kommune), som stedet kun er et alias på.
    'tom' (fail-closed) hvis etiketterne for QID'en findes, men emnet ikke har nogen labels (slettet/uden labels).
    None ellers, også uden etiketter for QID'en (reglen er så inaktiv)."""
    et = (kontekst.get("etiketter") or {}).get(qid)
    if et is None:
        return None
    if et.get("findes_ikke") or not et.get("labels"):
        return "tom"
    vn = {_noegle(v) for v, _ in varianter(foldud(navn))} - {""}
    labels = {_noegle(x) for x in et["labels"]} - {""}
    label_noegler = {_label_noegle(x) for x in et["labels"]} - {""}
    aliaser = {_noegle(x) for x in et.get("aliases", [])} - {""}
    if vn & labels:
        return None
    ramt = vn & aliaser
    # Bærer emnets label(s) et administrativt ord (kommune, sogn …), som rækkens eget navn ikke bærer, er emnet et
    # større sted (»Nordhof Kommune« for rækken »Nordhof«), selv om aliaset ligner labelen.
    raekke_ord = {o for v, _ in varianter(foldud(navn)) for o in norm(v).split()}
    label_admin = {o for x in et["labels"] for o in norm(x).split()} & ADMIN_ORD
    if ramt and (label_admin - raekke_ord):
        return "alias"
    if ramt and not any(_beslaegtet(a, l) for a in ramt for l in label_noegler):
        return "alias"
    return None


def _by_grid(kontekst: dict) -> dict:
    """Emner af type `by` i et gitter på ~1,1 km (celle = lat/lon · 100 afrundet) — R3."""
    c = kontekst["_cache"]
    if "by_grid" not in c:
        grid: dict[tuple, list[dict]] = {}
        for e in kontekst.get("alle", []):
            if typer.p31_til_type([kontekst["typer"].get(p, "") for p in e.get("p31", [])]) == "by":
                grid.setdefault((round(e["lat"] * 100), round(e["lon"] * 100)), []).append(e)
        c["by_grid"] = grid
    return c["by_grid"]


def delt_landsbykoordinat(valgt: dict, kontekst: dict) -> dict | None:
    """R3: et ANDET emne af type `by` inden for KOPI_M meter af valgtes punkt (returnerer emnet)."""
    grid = _by_grid(kontekst)
    ci, cj = round(valgt["lat"] * 100), round(valgt["lon"] * 100)
    for di in (-1, 0, 1):
        for dj in (-1, 0, 1):
            for e in grid.get((ci + di, cj + dj), []):
                if e["qid"] != valgt["qid"] and km(valgt, e) * 1000 <= KOPI_M:
                    return e
    return None


def _naernavn(s: str) -> str:
    """R4's nøgle: navnet uden alt efter »:«, »(« og », «, uden Gut/Schloss/Slot, normaliseret."""
    s = re.split(r"[:(,]", s or "")[0]
    return GUT.sub("", norm(s)).strip()


def _gods_navne(kontekst: dict) -> dict[int, list[tuple[str, dict]]]:
    """Emner af godstype eller med et navn, der begynder med »Gut «: (nøgle, emne) grupperet efter nøglens længde."""
    c = kontekst["_cache"]
    if "gods_navne" not in c:
        pr_laengde: dict[int, list[tuple[str, dict]]] = {}
        for e in kontekst.get("alle", []):
            er_gods = typer.p31_til_type([kontekst["typer"].get(p, "") for p in e.get("p31", [])]) == "gods"
            for n in {x for x in e.get("names", []) if x}:
                if er_gods or n.lower().startswith("gut "):
                    nk = _naernavn(n)
                    if nk:
                        pr_laengde.setdefault(len(nk), []).append((nk, e))
        c["gods_navne"] = pr_laengde
    return c["gods_navne"]


def naernavn_gods(navn: str, valgt_qid: str, kontekst: dict) -> list[dict]:
    """R4: andre gods-emner (eller »Gut …«), hvis normaliserede navn har Levenshtein = 1 til rækkens (min. 5 tegn)."""
    mit = _naernavn(varianter(foldud(navn))[0][0]) if varianter(foldud(navn)) else ""
    if len(mit) < NAERNAVN_MIN:
        return []
    ud: dict[str, dict] = {}
    for laengde in (len(mit) - 1, len(mit), len(mit) + 1):
        for nk, e in _gods_navne(kontekst).get(laengde, []):
            if e["qid"] != valgt_qid and e["qid"] not in ud and levenshtein(mit, nk) == 1:
                ud[e["qid"]] = e
    return sorted(ud.values(), key=lambda e: e["qid"])


def _efterregler(raekke: dict, gods: bool, valgt: dict, ptype: str | None, lat, lon, kontekst: dict,
                 niveau: int, rolle: str) -> dict | None:
    """Regler for en række med et punkt (niveau 1, eller niveau 2 for R2/R4). Returnerer det nye resultat eller None.
    Rækkefølge: R4 (niveau 3), R2 (lånt), R3 (identitet) — opfylder en række både R2 og R3, vinder lånt.
    R2 gælder identitetsrækker på niveau 1 og 2 (også søgefund uden for kernen); R3 kun niveau 1; R4 niveau 1 og 2."""
    navn, qid = raekke["navn"], valgt["qid"]
    # R4: et gods' egen type er valgtes type (en landsby ved et gods på by-niveau er ikke specifik nok); et stedes er
    # dets art ud fra navnet/typen.
    r4_type = valgt["type"] if gods else ptype
    # Et gods matchet til en herregård/et slot/palæ er specifikt nok; et almindeligt sted, hvis kandidat er et slot, er
    # det ikke (et slot i ét land kan have næsten samme navn som et gods i et andet) → R4 gælder stadig.
    herregaard = gods and valgt["type"] in ("gods", "bygning") and _herregaardsagtig(valgt)
    if r4_type not in IKKE_NAERNAVN and not (herregaard and valgt.get("art", "fuld") == "fuld"):
        naer = naernavn_gods(navn, qid, kontekst)
        if naer:
            r = _res(3, f"nærnavn-gods: {naer[0].get('label') or naer[0]['qid']} ({naer[0]['qid']}) har næsten samme "
                        f"navn som {valgt.get('label') or qid} ({qid})")
            r["ekstra_kandidater"] = [_annoter(e, kontekst) for e in naer[:3]]
            r["vis_forst"] = [qid, *[e["qid"] for e in naer[:3]]]
            return r
    if rolle != "identitet":
        return None  # R2 og R3 gælder kun identitetsrækker (et lånt punkt er allerede lånt)
    omtrentlig_type = "gods" if gods else raekketype(navn)
    alias = alias_paa_stoerre_sted(navn, qid, kontekst)
    if alias == "tom":
        return _res(3, f"etiketter mangler indhold for {qid} (slettet emne eller uden labels) — identiteten kan ikke "
                       "afgøres")
    if alias == "alias":
        return _res(2, f"alias på større sted ({qid}); navnet er kun et alias på emnet", "omtrentlig", qid, lat, lon,
                    omtrentlig_type, "laant")
    if niveau == 1 and ptype in ("gods", "bygning"):
        by = delt_landsbykoordinat(valgt, kontekst)
        if by:
            return _res(2, f"koordinat delt med landsby ({by['qid']}); punkt fra {qid}", "omtrentlig", qid, lat, lon,
                        omtrentlig_type, "identitet")  # emnet er selve godset/bygningen; kun punktet er delt
    return None


def klassificer(raekke: dict, kandidater: list[dict], kontekst: dict) -> dict:
    """Niveau, sikkerhed, QID, punkt og type for én række (`art` = 'sted' eller 'gods').

    `kandidater` er `slaa_op(raekke["navn"], kontekst)`. `raekke["foraelderpunkt"]` ({lat, lon} eller None) er det
    overordnede steds punkt (for et gods: sognets) og giver et afstandskrav som en tilføjelse i navnet. For et gods
    bærer `raekke["slags"]` godsets art; kun majorater (grevskab/baroni/stamhus) kan matche et område."""
    navn = raekke["navn"]
    gods = raekke.get("art") == "gods"
    majorat = gods and raekke.get("slags") in MAJORATER
    fejl = kontekst.get("fejl") or {}
    if er_henvisning(navn):
        return _res(4, "henvisning (smst. o.l.) matches ikke")
    if fejl.get("fliser"):
        return _res("fejl", f"{len(fejl['fliser'])} kernefliser fejlede eller mangler i cachen — kør wikidata.py igen")
    rtype = raekketype(navn)
    bygningsnavn = not gods and rtype is None and har_bygningsaffiks(navn)
    alle = [_annoter(k, kontekst) for k in kandidater]
    mangler = sorted({p for k in alle for p in k["p31"] if p in set(fejl.get("typer") or [])})
    if mangler:
        return _res("fejl", f"typenavne mangler for {', '.join(mangler[:5])} — kør wikidata.py igen")
    c = [k for k in alle if not k["ikke_sted"]]
    stedemner = [k for k in c if not k["admin"]]
    c = [k for k in c if not k["admin"] or not any(km(k, o) <= ADMIN_KM for o in stedemner)]

    krav, omraader, ufundne, usikker = kontekstkrav(raekke, kontekst)
    if usikker:
        return _res("fejl", "konteksten kan ikke afgøres med en ufuldstændig cache — kør wikidata.py igen")
    note = f"; tilføjelse er et område (intet afstandskrav): {', '.join(omraader)}" if omraader else ""
    bekraeftet = False
    if krav and c:
        inden = [k for k in c if _overholder(k, krav)]
        if not inden:
            return _res(3, f"kontekstbrud: ingen kandidat inden for {KONTEKST_KM:g} km af konteksten{note}")
        c, bekraeftet = inden, True

    lande_fejl = bool(fejl.get("lande"))
    if not c:
        if lande_fejl:
            return _res("fejl", "intet i kernen, og bylisten er ufuldstændig — kør wikidata.py igen")
        return _res(4, "intet match" + note)
    if ufundne:  # en tilføjelse, der burde være et punkt, kan ikke findes: identiteten kan ikke afgøres
        return _res(3, f"kontekst ikke fundet: {', '.join(ufundne)}" + note)
    kerne = [k for k in c if k["kerne"]]
    pulje = kerne or c
    uden_for = not kerne
    if uden_for and lande_fejl:
        return _res("fejl", "kun fundet uden for kernen, og bylisten er ufuldstændig — kør wikidata.py igen")

    lag = next(((n, m) for n, m in _typelag(gods, rtype, pulje, majorat, bygningsnavn) if m), None)
    if lag is None:
        if bygningsnavn:
            return _res(3, "navnet angiver en bygning/et gods, men ingen kandidat er det" + note)
        return _res(3, "kun svage kandidater (ukendt eller upassende type)" + note)
    lagnavn, p = lag
    if not samme_sted(p):
        return _res(3, f"flere mulige steder ({len(p)})" + note)
    valgt = sorted(p, key=_prio(rtype, gods, bygningsnavn))[0]
    utypede = [k for k in pulje if k["type"] is None and km(k, valgt) > SAMME_STED_KM]
    if utypede:
        return _res(3, f"kandidat af ukendt type andetsteds ({utypede[0]['qid']})" + note)
    t = valgt["type"]

    # Navnefælle (D.2): et kernematch på et nøgent stednavn eller på by-niveau accepteres kun, hvis ingen større by
    # uden for kernen hedder det samme. En kirke med eget emne og en herregård er specifikke nok til at gå fri.
    # Et bygningsnavn (»X Slot«) går IKKE fri (fix-runde 2): et slot ved en landsby af samme navn som en storby er
    # stadig Wittenberg-fælden.
    specifik = (rtype == "kirke" and valgt["art"] == "fuld") or (gods and t not in BY_NIVEAU)
    if not uden_for and not bekraeftet and not specifik:
        if lande_fejl:
            return _res("fejl", "navnefælletjekket kræver bylisten, som er ufuldstændig — kør wikidata.py igen")
        nf = _navnefaeller(p, kontekst)
        if nf:
            return _res(3, f"navnefælle: {nf[0]['label']} ({nf[0]['qid']}, {nf[0].get('befolkning')} indb.) uden for "
                           f"kernen" + note)

    # `rolle`: »identitet« = rækken ER emnet; »laant« = punktet er taget fra et større sted i nærheden (gods → landsby/
    # kommune, kirke → kirkeby). Søgefund uden for kernen er emnet selv (identitet), kun omtrentlig.
    rolle = "identitet"
    if t in OMRAADE:
        niveau, sikkerhed, lat, lon = 1, None, None, None
        ptype = "region" if gods else t
    elif gods:
        if lagnavn == "gods":
            niveau, sikkerhed, ptype = 1, "sikker", "gods"
        else:  # gods → landsbyen eller kommunen
            niveau, sikkerhed, ptype, rolle = 2, "omtrentlig", "gods", "laant"
        lat, lon = valgt["lat"], valgt["lon"]
    elif rtype == "kirke":
        if lagnavn == "by":  # kirke → kirkebyen
            niveau, sikkerhed, rolle = 2, "omtrentlig", "laant"
        else:
            niveau, sikkerhed = 1, "sikker"
        ptype, lat, lon = "kirke", valgt["lat"], valgt["lon"]
    else:
        niveau, sikkerhed, ptype, lat, lon = 1, "sikker", rtype or t, valgt["lat"], valgt["lon"]
    grund = {"gods": "herregård/bygning", "region": "område", "by": "by-niveau", "kirke": "kirke",
             "kirkebygning": "kirke som bygning", "bygningsnavn": "bygning/gods efter navnet", "alle": t}[lagnavn]
    if uden_for and niveau == 1:
        # Søgefund uden for kernen er højst niveau 2 og dermed `omtrentlig` (spec D.1; controllerens afgørelse i
        # fix-runde 1). Task 6 udtager laget efter kerne-flaget (kandidater[0].kerne), ikke efter sikkerheden.
        niveau = 2
        if lat is not None:
            sikkerhed = "omtrentlig"
    grund = f"{grund} ({valgt['qid']})" + (" uden for kernen" if uden_for else "") + (
        "; kontekst bekræftet" if bekraeftet else "") + note
    if niveau in (1, 2) and lat is not None:
        ny = _efterregler(raekke, gods, valgt, ptype, lat, lon, kontekst, niveau, rolle)
        if ny is not None:
            ny["grund"] += f" [var niveau {niveau}: {grund}]"
            return ny
    return _res(niveau, grund, sikkerhed, valgt["qid"], lat, lon, ptype, rolle)


def vis_kandidater(raekke: dict, kandidater: list[dict], kontekst: dict, res: dict, maks: int = 5) -> list[dict]:
    """Op til `maks` kandidater til arket: den valgte først, så kernen, så afstand. Navnefæller uden for kernen tages
    med. `km` er afstanden til konteksten (tilføjelse/overordnet sted) eller til den valgte kandidat."""
    c = [_annoter(k, kontekst) for k in kandidater]
    c = [k for k in c if not k["ikke_sted"]]
    set_ = {k["qid"] for k in c}
    for v, _ in varianter(foldud(raekke["navn"])):
        for b in kontekst["byer"].get(norm(v), []):
            if b["qid"] not in set_ and (b.get("befolkning") or 0) >= BEFOLKNING_MIN:
                set_.add(b["qid"])
                c.append(_annoter({**b, "variant": v, "art": "fuld"}, kontekst))
        for e in (kontekst.get("kolon") or {}).get(norm(v), []):  # »Gut X: Herrenhaus« — kun til visning (#659)
            if e["qid"] not in set_:
                a = _annoter({**e, "variant": v, "art": "kolon"}, kontekst)
                if not a["ikke_sted"]:
                    set_.add(e["qid"])
                    c.append(a)
    for x in res.get("ekstra_kandidater") or []:  # R4: det nærnavnede gods vises sammen med rækkens egen kandidat
        if x["qid"] not in set_:
            set_.add(x["qid"])
            c.append(x)
    forst = set(res.get("vis_forst") or [])
    krav = kontekstkrav(raekke, kontekst)[0]
    ref = krav[0][0] if krav else next((k for k in c if k["qid"] == res.get("qid")), None)
    # Ved lige afstand (altid uden referencepunkt) vises en kandidat uden kendt stedtype (bakke, fortidsminde …) efter
    # dem med (#659, Sandbjerg: uden referencepunkt sorteredes efter QID som tekst, og herregården faldt uden for de
    # viste). Med referencepunkt afgør afstanden først: typetabellen har huller.
    c.sort(key=lambda k: (k["qid"] != res.get("qid"), k["qid"] not in forst, not k["kerne"],
                          km(ref, k) if ref else 0.0, k["type"] is None, k["qid"]))
    et = kontekst.get("etiketter") or {}

    def label(k):
        navn = k.get("label") or (k["names"][0] if k.get("names") else "")
        ls = (et.get(k["qid"]) or {}).get("labels") or []
        # names[0] kan være et alias (SPARQL blander label og alias): med etiketter vises en rigtig label.
        return navn if (not ls or navn in ls) else ls[0]
    return [{"qid": k["qid"], "label": label(k), "type": k["type"],
             "lat": k["lat"], "lon": k["lon"], "km": round(km(ref, k), 1) if ref else None, "kerne": k["kerne"],
             "land": landetekst(k, kontekst)}
            for k in c[:maks]]


def landetekst(k: dict, kontekst: dict) -> str | None:
    """Kandidatens land (spec E): landets label (da/en/de), eller koden, hvis labelen mangler; None uden P17."""
    navne = kontekst.get("landenavne") or {}
    land = k.get("land") or []
    dele = [navne.get(q) or q for q in ([land] if isinstance(land, str) else land)]
    return ", ".join(dele) if dele else None


# --- godshandling (spec B) ----------------------------------------------------------------------------------------

def godsstednavn(navn: str) -> str:
    """Godsets navn uden tilføjelser (»Stamhuset Frisenvold (1731)« → »Frisenvold«): navnet på et nyt godssted."""
    v = varianter(navn)
    return v[0][0] if v else (navn or "").strip()


def navnenoegle(navn: str) -> str:
    """Et gods' navn uden tilføjelser, normaliseret (»Stamhuset Frisenvold (1731)« → »frisenvold«)."""
    v = varianter(foldud(navn))
    return norm(v[0][0]) if v else ""


def fuldnoegle(navn: str) -> str:
    """Et steds HELE normaliserede navn (spec B.1 »samme normaliserede navn«): tilføjelser som »ved Kiel« eller
    », Voer Sogn« fjernes ikke, så »Ravnsholt ved Kiel« aldrig er godset Ravnsholt."""
    return norm(foldud(navn))


# #659 (Tønder): et gods, hvis navn er en administrativ enhed (»Tønder Slot, Herreder og Fogderi«), får aldrig et
# eksisterende sted som godssted alene på navnet — navnets første del er byen, ikke godset. En stedsangivelse
# (»Kollerup, Galten Herred«, »Gottesgabe (Kappel Herred)«, »Rudbjerggaard, Maribo Amt«) gør ikke godset til et område.
OMRAADEGODS = re.compile(r"\b(herred(er)?|fogderi(er)?|amt(er)?|len)\b", re.I)
_KUN_OMRAADEORD = re.compile(r"^(?:(?:herred(?:er)?|fogderi(?:er)?|amt(?:er)?|len|og|samt)\s*)+$", re.I)


def er_omraadegods(navn: str) -> bool:
    """Hovednavnet er et område (»Lille Tønder Len«), eller en kommadel består kun af områdeord (», Herreder og
    Fogderi«). Parenteser og kommadele med et egennavn (»Galten Herred«) er stedsangivelser."""
    dele = [d.strip() for d in re.sub(r"\([^)]*\)", "", foldud(navn)).split(",")]
    return bool(OMRAADEGODS.search(dele[0])) or any(d and _KUN_OMRAADEORD.match(d) for d in dele[1:])
SLOTSAFFIKS = re.compile(r"^(schloss|slottet)\s+|\s+(slot|slott|schloss)$")


def _slotsnavn(navn: str) -> bool:
    """»Tønder Slot« / »Schloss Husum«: navnets første variant bærer et slotsaffiks (som `norm` fjerner)."""
    v = varianter(foldud(navn))
    return bool(v) and bool(SLOTSAFFIKS.search(_grundnorm(v[0][0])))


def ikke_godssted_for(gods_navn: str, sted: dict) -> bool:
    """#659: stedet må ikke blive godssted for godset på navnet alene.
    - Godset er en administrativ enhed (`er_omraadegods`): intet sted genbruges.
    - Godset er et slot (»X Slot«), stedet hedder bare »X« og er ikke selv et gods/en bygning: stedet er byen ved
      slottet (Tønder, Husum), ikke slottet."""
    if er_omraadegods(gods_navn):
        return True
    return (_slotsnavn(gods_navn) and not _slotsnavn(sted.get("navn") or "")
            and stedtype(sted) not in ("gods", "bygning"))


def stedtype(sted: dict) -> str | None:
    """Stedets art: den gemte type, ellers navnets (»Vesterby S.« → sogn), ellers matchens."""
    return sted.get("type") or raekketype(sted.get("navn") or "") or (sted.get("match") or {}).get("type")


def godshandlinger(godser: list[dict], steder: list[dict], match: dict[int, dict]) -> list[dict]:
    """Ét godssted pr. gruppe af godser (spec B).

    `godser`: estate-rækker (id, navn, slags, sted_id). `steder`: place-rækker (id, navn, type, parent_id) med deres
    egen match i `match` (klassificer-resultat eller None) og evt. `kontekstkrav` (stedets afstandskrav fra
    `kontekstkrav`). Steder uden for D.0 (fra `alle_steder.json`) kan stå med `match` None: de bruges kun som
    genbrugsmål, aldrig til Wikidata-opslag. `match`: godsets klassificer-resultat pr. estate-id.

    Navnereglen (fix-runde 1): et sted er kun genbrugs-/omklassificeringsmål, hvis dets HELE normaliserede navn er
    lig godsets navn uden tilføjelser, dets egen match ikke er `fejl` eller en usikker 3'er (kontekstbrud, navnefælle,
    kontekst ikke fundet), og dets afstandskrav holder for godsets punkt (har godset intet punkt, holder kravet ikke).

    Hver handling: `estate_ids`, `genbrug_place_id`, `parent_id` (de tre felter i inputfilens `godshandling`) samt
    godsstedets `navn`, `niveau`, `sikkerhed`, `qid`, `lat`, `lon`, `type`, `omklassificer` (steder, der efter
    navnereglen følger godset) og `konflikt` (steder med samme navn som godser med forskellig identitet)."""
    stedmap = {s["id"]: s for s in steder}

    def egnet(s: dict, punkt: dict | None) -> bool:
        mm = s.get("match") or {}
        if mm.get("niveau") == "fejl":
            return False
        if mm.get("niveau") == 3 and str(mm.get("grund", "")).startswith(BLOKERENDE_GRUNDE):
            return False
        kk = s.get("kontekstkrav") or []
        return not kk or (punkt is not None and _overholder(punkt, kk))

    def er_sogn(pid):
        s = stedmap.get(pid)
        return s is not None and stedtype(s) in ("sogn", "herred")

    ingen = _res(4, "intet match")
    grupper: dict[tuple, list[dict]] = {}
    for e in sorted(godser, key=lambda x: x["id"]):
        m = match.get(e["id"]) or ingen
        # R1a: kun et niveau-1-match er en identitet, som godser kan dele. På niveau 2 betyder QID'en »punktet er taget
        # herfra« (fx kommunens), så to godser i samme kommune må ikke lægges på ét godssted.
        qid = m.get("qid") if m.get("niveau") in (1, 2) and m.get("qid_rolle") == "identitet" else None
        grupper.setdefault(("qid", qid) if qid else ("id", e["id"]), []).append(e)

    idx: dict[str, list[dict]] = {}
    for s in steder:
        if stedtype(s) not in IKKE_GODSSTED:
            n = fuldnoegle(s.get("navn") or "")
            if n:
                idx.setdefault(n, []).append(s)

    udkast = []
    for (art, qid), g in grupper.items():
        m = match.get(g[0]["id"]) or ingen
        eqid = m.get("qid") if m.get("niveau") in (1, 2) else None  # også når punktet er lånt (niveau 2)
        punkt = {"lat": m["lat"], "lon": m["lon"]} if eqid and m.get("lat") is not None else None
        samme = sorted({s["id"] for e in g for s in idx.get(navnenoegle(e["navn"]), [])
                        if egnet(s, punkt) and not ikke_godssted_for(e["navn"], s)})
        udkast.append((qid if art == "qid" else None, g, samme))
    krav = Counter(pid for _, _, samme in udkast for pid in samme)

    ud = []
    for qid, g, samme in udkast:
        m = match.get(g[0]["id"]) or ingen
        qid = m.get("qid") if m.get("niveau") in (1, 2) else None  # gruppens QID (niveau 2: lånt punkt, ikke identitet)
        fri = [pid for pid in samme if krav[pid] == 1]
        konflikt = [pid for pid in samme if krav[pid] > 1]
        sted_ids = sorted({e["sted_id"] for e in g if e.get("sted_id") is not None})
        genbrug = None
        if fri:
            paa_sted = [pid for pid in sted_ids if pid in fri]
            if paa_sted:
                genbrug = paa_sted[0]
            elif qid:
                samme_qid = [pid for pid in fri if (stedmap[pid].get("match") or {}).get("qid") == qid]
                genbrug = (samme_qid or fri)[0]  # navneregel: stedet følger godset frem for landsbyen
            elif len(fri) == 1 and not konflikt:
                genbrug = fri[0]
        sogn = next((pid for pid in sted_ids if er_sogn(pid)), None)
        if genbrug is None:
            parent = sogn
        else:
            parent = sogn if (stedmap[genbrug].get("parent_id") is None and sogn != genbrug) else None
        if qid:
            omraade = m.get("type") in OMRAADE
            vaerdi = {"niveau": m["niveau"], "sikkerhed": None if omraade else m.get("sikkerhed"), "qid": qid,
                      "lat": None if omraade else m.get("lat"), "lon": None if omraade else m.get("lon"),
                      "type": "region" if omraade else "gods", "qid_rolle": m.get("qid_rolle")}
        else:
            vaerdi = {"niveau": m["niveau"], "sikkerhed": None, "qid": None, "lat": None, "lon": None, "type": "gods",
                      "qid_rolle": None}
        ud.append({"estate_ids": [e["id"] for e in g], "genbrug_place_id": genbrug, "parent_id": parent,
                   "navn": godsstednavn(g[0]["navn"]), **vaerdi, "omklassificer": fri, "konflikt": konflikt,
                   "grund": m.get("grund", "")})
    return ud


# --- kørsel -------------------------------------------------------------------------------------------------------

def _punkt(pid, stedmap: dict, res: dict) -> dict | None:
    """Et steds punkt som kontekst: den gemte koordinat, ellers et matchet punkt på et punktsted (ikke land/region)."""
    s = stedmap.get(pid)
    if s is None:
        return None
    if s.get("lat") is not None and s.get("lon") is not None:
        return {"lat": s["lat"], "lon": s["lon"]}
    r = res.get(pid)
    if r and r["niveau"] in (1, 2) and r["lat"] is not None and r["type"] in PUNKT_TYPER:
        return {"lat": r["lat"], "lon": r["lon"]}
    return None


def _eget_punkt_krav(sted: dict) -> list[list[dict]]:
    """Et steds egen gemte koordinat som krav: godsets punkt skal ligge inden for KONTEKST_KM af den."""
    if sted.get("lat") is not None and sted.get("lon") is not None:
        return [[{"lat": sted["lat"], "lon": sted["lon"]}]]
    return []


def genbrugskrav(sted: dict, stedmap: dict, alle_map: dict, res: dict) -> list[list[dict]]:
    """Afstandskrav for et genbrugsmål uden for D.0 (fix-runde 2), kun ud fra gemte data — intet Wikidata-opslag:
    det overordnede steds punkt (et D.0-sted: gemt eller matchet punkt via `_punkt`; ellers dets gemte lat/lon i
    alle_steder.json) og stedets egen gemte koordinat. Godsets punkt skal opfylde dem alle (`egnet`)."""
    krav = []
    pid = sted.get("parent_id")
    if pid is not None:
        if pid in stedmap:
            fp = _punkt(pid, stedmap, res)
        else:
            far = alle_map.get(pid) or {}
            fp = {"lat": far["lat"], "lon": far["lon"]} if far.get("lat") is not None and far.get(
                "lon") is not None else None
        if fp:
            krav.append([fp])
    return krav + _eget_punkt_krav(sted)


def koer(mappe, boks=None, trin=None) -> dict:
    wikidata = _laes_modul("kort_wikidata", "wikidata.py")
    mappe = Path(mappe)
    data = wikidata.indlaes(mappe, boks or wikidata.KERNE, trin or wikidata.TRIN)
    k = byg_kontekst(data["kerne"], data["byer"], data["typer"], data["fejl"], data.get("landenavne"))
    steder = json.loads((mappe / "steder.json").read_text(encoding="utf-8"))
    godser = json.loads((mappe / "godser.json").read_text(encoding="utf-8"))
    # Alle steder (id, navn, type, parent_id, lat, lon) — kun som genbrugsmål for godssteder (spec B.1), aldrig slået
    # op i Wikidata og uden egen linje i match.jsonl (controllerens afgørelse (a), fix-runde 1).
    alle_steder = json.loads((mappe / "alle_steder.json").read_text(encoding="utf-8"))
    stedmap = {s["id"]: s for s in steder}
    kand = {("sted", s["id"]): slaa_op(s["navn"] or "", k) for s in steder}
    kand.update({("gods", e["id"]): slaa_op(e["navn"] or "", k) for e in godser})

    def raekke(art, x, fp):
        return {"art": art, "id": x["id"], "navn": x["navn"] or "", "foraelderpunkt": fp, "slags": x.get("slags")}

    def klassificer_alt():
        # To gennemløb: først uden overordnet punkt (kun gemte koordinater), så med de overordnede steders matchede
        # punkt.
        r1 = {s["id"]: klassificer(raekke("sted", s, _punkt(s.get("parent_id"), stedmap, {})),
                                   kand[("sted", s["id"])], k) for s in steder}
        r2 = {s["id"]: klassificer(raekke("sted", s, _punkt(s.get("parent_id"), stedmap, r1)),
                                   kand[("sted", s["id"])], k) for s in steder}
        g2 = {e["id"]: klassificer(raekke("gods", e, _punkt(e.get("sted_id"), stedmap, r2)), kand[("gods", e["id"])],
                                   k) for e in godser}
        return r1, r2, g2

    # R2: alias-reglen kræver etiketter for alle QID'er, rækkerne ender på (niveau 1 og 2). Første gennemløb kører uden
    # etiketter og samler QID'erne (reglen ændrer aldrig en rækkes QID, så mængden er den samme med dem); mangler nogen,
    # skrives listen, og der skrives ingen match.jsonl.
    etiketter = wikidata.laes_etiketter(mappe)

    def mangler_fra(grupper) -> list[str]:
        behov = {r["qid"] for gruppe in grupper for r in gruppe.values() if r["niveau"] in (1, 2) and r.get("qid")}
        return sorted(q for q in behov if q not in etiketter)

    def stop(mangler_et) -> dict:
        _skriv_atomisk(mappe / "mangler-etiketter.json", json.dumps(mangler_et, ensure_ascii=False))
        print(f"FEJL: {len(mangler_et)} QID'er mangler etiketter (labels/aliaser) — kør "
              f"`python3 -I tools/kort-wikidata/wikidata.py --etiketter <mappe>`, derefter match igen. "
              f"Ingen ny match.jsonl skrevet: en match.jsonl/match.jsonl.sha256 fra en tidligere kørsel er FORÆLDET og må "
              f"ikke bruges.")
        return {"linjer": 0, "sha256": None, "fejl": 0, "taelling": {}, "mangler_etiketter": len(mangler_et)}

    res1, res, gres = klassificer_alt()
    mangler_et = mangler_fra((res1, res, gres))
    if mangler_et:
        return stop(mangler_et)
    k["etiketter"] = etiketter
    res1, res, gres = klassificer_alt()
    # Efter etiketterne kan et andet gennemløb ende på et QID, første gennemløb ikke så: beregn behovet igen, så R2
    # aldrig er tavst slået fra for et QID uden etiketter.
    mangler_et = mangler_fra((res1, res, gres))
    if mangler_et:
        return stop(mangler_et)
    alle_map = {s["id"]: s for s in alle_steder}
    d0 = [{**s, "match": res[s["id"]],
           "kontekstkrav": kontekstkrav(raekke("sted", s, _punkt(s.get("parent_id"), stedmap, res)), k)[0]
           + _eget_punkt_krav(s)}
          for s in steder]
    # Steder uden for D.0 slås ikke op; deres krav bygges kun af gemte data (fix-runde 2).
    ekstra = [{**s, "match": None, "kontekstkrav": genbrugskrav(s, stedmap, alle_map, res)}
              for s in alle_steder if s["id"] not in stedmap]
    handlinger = godshandlinger(godser, d0 + ekstra, gres)

    pr_gods = {}
    for h in handlinger:
        for pid in h["konflikt"]:
            if pid in res and res[pid]["niveau"] != "fejl":
                res[pid] = _res(3, "navnekonflikt: flere godser med samme navn og forskellig identitet")
        for pid in h["omklassificer"]:  # navneregel (spec B.1): stedet er herregården
            if pid in res:  # steder uden for D.0 har ingen linje; godslinjen bærer værdierne
                res[pid] = _res(h["niveau"], f"navneregel: følger godset ({h['grund']})", h["sikkerhed"], h["qid"],
                                h["lat"], h["lon"], h["type"], h["qid_rolle"])
        for eid in h["estate_ids"]:
            pr_gods[eid] = h
    for h in handlinger:
        if h["genbrug_place_id"] in res:
            s = res[h["genbrug_place_id"]]
            assert (s["qid"], s["lat"], s["lon"], s["type"], s["qid_rolle"]) == (
                h["qid"], h["lat"], h["lon"], h["type"], h["qid_rolle"]), h

    linjer, grunde, ukendte = [], [], Counter()
    for s in steder:
        r = res[s["id"]]
        linjer.append({"art": "sted", "id": s["id"], "navn": s["navn"], "niveau": r["niveau"],
                       "sikkerhed": r["sikkerhed"], "qid": r["qid"], "qid_rolle": r["qid_rolle"], "lat": r["lat"],
                       "lon": r["lon"], "type": r["type"], "godshandling": None,
                       "foer": {f: s.get(f) for f in ("navn", "lat", "lon", "type", "parent_id", "koord_kilde",
                                                     "koord_sikkerhed", "wikidata_qid")},
                       "kandidater": vis_kandidater(raekke("sted", s, None), kand[("sted", s["id"])], k, r)})
        grunde.append({"art": "sted", "id": s["id"], "grund": r["grund"]})
    for e in godser:
        h = pr_gods[e["id"]]
        linjer.append({"art": "gods", "id": e["id"], "navn": e["navn"], "niveau": h["niveau"],
                       "sikkerhed": h["sikkerhed"], "qid": h["qid"], "qid_rolle": h["qid_rolle"], "lat": h["lat"],
                       "lon": h["lon"], "type": h["type"],
                       "godshandling": {"estate_ids": h["estate_ids"], "genbrug_place_id": h["genbrug_place_id"],
                                        "parent_id": h["parent_id"],
                                        # steder, der efter navnereglen følger godset (må ikke afgøres hver for sig)
                                        "foelger_steder": sorted(h["omklassificer"])},
                       "foer": {f: e.get(f) for f in ("navn", "slags", "sted_id", "godssted_id")},
                       "kandidater": vis_kandidater(raekke("gods", e, None), kand[("gods", e["id"])], k,
                                                    gres[e["id"]])})
        grunde.append({"art": "gods", "id": e["id"], "grund": gres[e["id"]]["grund"]})
    for kl in kand.values():
        for x in kl:
            ukendte.update(typer.ukendte([data["typer"].get(p, "") for p in x.get("p31", [])]))

    tekst = "".join(json.dumps(l, ensure_ascii=False) + "\n" for l in linjer)
    _skriv_atomisk(mappe / "match.jsonl", tekst)
    sha = hashlib.sha256(tekst.encode("utf-8")).hexdigest()
    n_fejl = sum(l["niveau"] == "fejl" for l in linjer)
    sha_fil = mappe / "match.jsonl.sha256"
    if n_fejl:
        # Ingen frossen fil, så længe en række er 'fejl': en gammel .sha256 fjernes, så den aldrig binder en ny fil.
        if sha_fil.exists():
            sha_fil.unlink()
    else:
        _skriv_atomisk(sha_fil, f"{sha}  match.jsonl\n")
    _skriv_atomisk(mappe / "match-grunde.jsonl", "".join(json.dumps(g, ensure_ascii=False) + "\n" for g in grunde))
    _skriv_atomisk(mappe / "ukendte-typer.json", json.dumps(dict(ukendte.most_common()), ensure_ascii=False, indent=1))

    taelling = Counter((l["art"], str(l["niveau"])) for l in linjer)
    if n_fejl:
        print(f"match.jsonl: {len(linjer)} linjer — sha256 TILBAGEHOLDT: {n_fejl} rækker er 'fejl'")
    else:
        print(f"match.jsonl: {len(linjer)} linjer, sha256 {sha}")
    for art in ("sted", "gods"):
        print(f"  {art}: " + ", ".join(f"niveau {n}: {taelling[(art, n)]}" for n in ("1", "2", "3", "4", "fejl")))
    if ukendte:
        print("ukendte typenavne (mest brugte): " + ", ".join(f"{n} ({c})" for n, c in ukendte.most_common(15)))
    if any(data["fejl"].values()):
        print("ADVARSEL: cachen er ufuldstændig: " + "; ".join(f"{a}: {', '.join(map(str, v[:5]))}"
                                                            for a, v in data["fejl"].items() if v))
    if n_fejl:
        print(f"FEJL: {n_fejl} rækker er 'fejl' — ingen match.jsonl.sha256 skrevet. Kør wikidata.py igen.")
    return {"linjer": len(linjer), "sha256": None if n_fejl else sha, "fejl": n_fejl, "taelling": dict(taelling)}


def _skriv_atomisk(sti: Path, tekst: str) -> None:
    tmp = sti.with_name(sti.name + ".tmp")
    tmp.write_text(tekst, encoding="utf-8")
    os.replace(tmp, sti)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Kort spor 2: Wikidata-matcher")
    ap.add_argument("mappe", help="privat arbejdsmappe (steder.json, godser.json, cache/) uden for repoet")
    args = ap.parse_args(argv)
    wikidata = _laes_modul("kort_wikidata", "wikidata.py")
    r = koer(wikidata.uden_for_repo(args.mappe))
    return 1 if r["fejl"] or r.get("mangler_etiketter") else 0


if __name__ == "__main__":
    sys.exit(main())

"""Ægtefællens navn i de ældre årbøgers sprogform (»Gift 1° 4 Maj 1860 m. Anna Prøve, f. 1840«).

Den nuværende regel (`relation_persona_extract_v3`) er lavet til 2018-20's form og læser »Maj« som navnet.  Her findes
navnets begyndelse og slutning; partnertræf, dødsregel og dubletværn er v3's egne, kaldt med det fundne navn.

En tvivl bliver til parkering (`None`), aldrig til et gæt: en ukendt titel, et sted uden forholdsord eller et navn, der
fortsætter efter et ord, reglen ikke kender.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

import relation_persona_extract_v3 as v3
from relation_persona_extract_v2 import CAP, fold_raw_text, windows
from klassiske_regler import GAMLE_ADELSTITLER, aegtefaelle_foedselsaar, i_aaben_parentes, navn_uden_titel, vielse_nummer
from segment_flok import uden_parenteser

_LISTE = json.loads((Path(__file__).resolve().parents[1] / "references" / "klassiske-titler.json").read_text(encoding="utf-8"))
TITLER, ENDELSER = frozenset(_LISTE["titler"]), tuple(_LISTE["endelser"])
_MAANED = (r"(?:Jan(?:uar)?|Feb(?:r|ruar)?|Marts|Mar|Apr(?:il)?|Maj|Mai|Jun[ii]?|Jul[ii]?|Aug(?:ust)?|Sep(?:t(?:br|ember)?)?|Okt(?:br|ober)?"
           r"|Oct(?:br|ober)?|Nov(?:br|ember)?|Dec(?:br|ember)?)\b\.?")
#: Vielsens begyndelse: vielsesord, nummer, dato og »sst.«, i vilkårlig orden.
_HOVED = re.compile(r"\s*(?:(?:(?:gift|viet|kopuleret)\b|g\.|sst\.|\d{1,2}\s*[°º]|\d{1,4}\b[./]?|ca\.|o\.|" + _MAANED + r")[\s,]*)+", re.I)
#: Et månedsnavn uden dag eller år er et fornavn (»August«, »Maj«, »Jan«).
_KUN_MAANED = re.compile(r"\s*(?:" + _MAANED + r"[\s,]*)+", re.I)
_NUMMER = re.compile(r"(\d{1,2})\s*[°º]")
_BINDEORD = re.compile(r"(?<!\w)(?:m\.|med\b)\s*")
_STED = re.compile(r"(?:i|paa|på|ved)\s")
_ORD = re.compile(r"\S+")
#: Ord, der beskriver personen i stedet for at navngive hende, også med stort begyndelsesbogstav.
_IKKE_NAVN = frozenset({"datter", "datteren", "enke", "enken", "frøken", "søn", "sønnen", "søster", "broder", "hustru", "hustruen", "kusine", "kusinen",
                         "fætter", "fætteren", "veninde", "veninden"})
#: Slægtsord, der også som sammensætning beskriver.  Et patronym (»Jensdatter«) er et navn og er ikke med.
_SLAEGTSORD = _IKKE_NAVN | {a + b for a in ("søster", "broder", "sted", "stif", "pleje", "adoptiv", "sviger", "sønne", "datter", "halv")
                            for b in ("datter", "søn", "søster", "broder")} | {"niece", "nevø"}
#: Et lille ord, der altid ligger efter navnet.
_EFTER_NAVN = frozenset({"til", "paa", "på", "i", "fra", "ved", "levede", "død", "enke", "datter", "søn", "og", "f", "født"})
#: Fornavne, bogen forkorter midt i navnet.
_FORKORTET = frozenset({"marg", "cathr", "cath", "kath", "magd", "christ", "elis", "soph", "charl", "carol", "fred", "wilh", "vilh", "ferd", "alex", "henr", "kirst"})
_PARTIKLER = v3.PARTICLES | {"v.", "d."}


def _er_titel(ord_: str) -> bool:
    return ord_.lower() in TITLER or ord_.lower().rstrip(".") in TITLER


def navnestart(raw: str) -> int | None:
    """Første tegn efter vielsens dato og bindeord; 0, når teksten begynder med navnet."""
    hoved = _HOVED.match(raw)
    if not hoved or _KUN_MAANED.fullmatch(hoved[0]):     # »August Prøve«: et fornavn, ingen dato
        return len(raw) - len(raw.lstrip())
    rest = raw[hoved.end():]
    bind = _BINDEORD.search(uden_parenteser(rest)[0])    # »i Kbh. (B) m. …«: kirken står i en parentes
    if bind and (bind.start() == 0 or _STED.match(rest)):
        return hoved.end() + bind.end()
    return None if bind or _STED.match(rest) else hoved.end()


def _partikler_foer_navn(ord_: list, i: int) -> bool:
    """Følger der et navn, eventuelt efter flere partikler (»von der Prøve«)?"""
    while i < len(ord_) and ord_[i][1] in _PARTIKLER:
        i += 1
    return i < len(ord_) and CAP.fullmatch(ord_[i][1].rstrip(",.;:?")) is not None


def _efter_parentes(tekst: str) -> str:
    """Teksten lige efter parentesen, når kun mellemrum skiller dem; ellers tom."""
    slut = tekst.find(")")
    return tekst[slut + 1:].lstrip() if slut >= 0 and tekst[slut + 1:slut + 2].isspace() else ""


def navn(raw: str) -> tuple[int, int] | None:
    start = navnestart(raw)
    if start is None:
        return None
    ord_ = [(m.start(), m[0]) for m in _ORD.finditer(raw, start)]
    while ord_ and _er_titel(ord_[0][1].rstrip(",")):
        ord_.pop(0)
    if not ord_ or not CAP.fullmatch(ord_[0][1].rstrip(",.;:?")) or ord_[0][1].rstrip(",.;:?").lower() in _SLAEGTSORD:
        return None
    if len(ord_) > 1 and ord_[0][1].lower().endswith(ENDELSER):
        return None                                      # ligner en titel, listen ikke kender
    fra, til, hele = ord_[0][0], None, 0
    for i, (pos, o) in enumerate(ord_):
        bare = o.split("(")[0].rstrip(",.;:?")
        naeste = ord_[i + 1][1] if i + 1 < len(ord_) else ""
        efter = _efter_parentes(raw[pos:]) if til and o.startswith("(") else ""
        if efter[:1].isupper() or efter.split(" ")[0] in _PARTIKLER:
            return None                                  # »Ole (Olle) Prøve«: navnet fortsætter efter parentesen
        if i and bare.lower() in _SLAEGTSORD and bare[:1].isupper():
            return None                                  # »Anna Prøve Datter af …«: hvor navnet slutter, kan ikke afgøres
        if CAP.fullmatch(bare):
            punktum = o == bare + "."
            if punktum and len(bare) > 1 and (len(bare) <= 3 or bare.lower() in _FORKORTET) and naeste[:1].isupper():
                return None                              # »Fr. Prøve« eller en ny sætning: kan ikke afgøres
            if punktum and len(bare) > 1 and naeste in _PARTIKLER and _partikler_foer_navn(ord_, i + 1):
                return None                              # »Else Cathr. v. Prøve«: navnet fortsætter efter forkortelsen
            til, hele = pos + len(bare), hele + (len(bare) > 1)
            if punktum and len(bare) == 1 and (CAP.fullmatch(naeste.rstrip(",.;:?")) or naeste in _PARTIKLER and _partikler_foer_navn(ord_, i + 1)):
                continue                                 # en initial
            if o != bare:
                break
        elif (o == bare and bare.lower() in v3.PARTICLES or o in ("v.", "d.")) and _partikler_foer_navn(ord_, i + 1):
            continue
        elif o[0] in "(†," or bare in _EFTER_NAVN:
            break
        else:
            return None                                  # navnet kan fortsætte efter et ukendt ord eller tegn
    return (fra, til) if til and hele else None


def _uden_forkortede_partikler(navnet: str) -> str:
    """Navnet uden »v.« og »d.«: `navn` har godkendt dem som partikler, men v3's titelspærring kender kun de udskrevne."""
    return " ".join(o for o in navnet.split() if o not in ("v.", "d."))


def bogens_nummer(raw: str) -> int | None:
    """Ægteskabets nummer, når det står i vielsens begyndelse."""
    hoved = _HOVED.match(raw or "")
    m = _NUMMER.search(hoved[0]) if hoved else None
    return int(m[1]) if m else None


def _propose(row: dict, cutoff: int, name_override: str | None) -> dict:
    raw = row.get("raw") or ""
    # v3's egne spærringer (hovedperson, klausuler, nummer) kommer først og er uændrede.
    foer = v3.propose({**row, "raw": ""}, cutoff)
    if foer["reason"] != "intet_vindue":
        return foer
    tekst = row["clauses"][0]["verbatim_text"]
    vinduer = windows(tekst, raw, "folded")
    nummer = bogens_nummer(raw) or (vielse_nummer(tekst[:vinduer[0][0]], raw) if len(vinduer) == 1 else None)
    if nummer is not None and nummer != row["marriage_ordinal"]:
        return {"tok": "U", "reason": "nummer_modsiger_bog"}
    if len(vinduer) != 1:
        return {"tok": "U", "reason": "intet_vindue" if not vinduer else "tvetydigt_vindue"}
    fra, til = vinduer[0]
    fundet = navn(tekst[fra:til])
    if fundet is None:
        return {"tok": "U", "reason": "navn_uklart"}
    if i_aaben_parentes(tekst[:fra + fundet[0]]):
        return {"tok": "U", "reason": "navn_i_parentes"}     # ægtefællens eget andet ægteskab, ikke hovedpersonens
    regel = tekst[fra + fundet[0]:fra + fundet[1]]
    try:
        p = v3.propose({**row, "raw": regel}, cutoff, name_override or regel)
    except v3.NameOverrideError:
        if name_override:
            raise
        return {"tok": "U", "reason": "navn_uklart"}
    if "name_from" in p:
        if p["name_from"] != fra + fundet[0]:            # samme navn et andet sted i klausulen
            return {"tok": "U", "reason": "tvetydigt_vindue"}
        p = {**p, "span_from": fra, "span_to": til, "name_basis": "sheet" if name_override else "rule"}
        navnet = tekst[p["name_from"]:p["name_to"]]
        navnet = navn_uden_titel(navnet) or navnet           # som databasen: »Else Baronesse Prøve« oprettes som »Else Prøve«
        if p["reason"] == "titel_i_navn" and v3.title_free(_uden_forkortede_partikler(navnet)):
            aar = p["clause_years"]                      # som v3's sidste skridt
            p.update({"tok": "D", "reason": "aldersregel"} if aar and max(aar) <= cutoff else {"tok": "N", "reason": "kan_ikke_erklaeres_afdoed"})
        # En anden titel midt i navnet (»Hans Kammerherre Prøve«) er heller ikke et navn; reglen kender den og parkerer.
        if p["tok"] in ("D", "N") and any(o in GAMLE_ADELSTITLER or _er_titel(o) for o in navnet.lower().split()):
            p.update(tok="U", reason="titel_i_navn")
    return p


def propose(row: dict, cutoff: int, name_override: str | None = None, text_form: str = "raw") -> dict:
    """Som `relation_persona_extract_v3.propose`; spændene er målt i klausulens oprindelige tekst."""
    if text_form == "raw" and len(row.get("clauses") or []) == 1:
        tekst, org = fold_raw_text(row["clauses"][0]["verbatim_text"])
        p = _propose({**row, "raw": fold_raw_text(row.get("raw") or "")[0],
                      "clauses": [{**row["clauses"][0], "verbatim_text": tekst}]}, cutoff, name_override)
        p.update({k: org[p[k]] for k in ("span_from", "name_from") if k in p})
        p.update({k: org[p[k] - 1] + 1 for k in ("span_to", "name_to") if k in p})
        if "name_to" in p and p["tok"] in ("S", "D", "N") and (aar := aegtefaelle_foedselsaar(row["clauses"][0]["verbatim_text"][p["name_to"]:])):
            p["birth_raw"] = aar
    else:
        p = _propose(row, cutoff, name_override)
    if name_override is not None and "name_from" not in p:
        raise v3.NameOverrideError("ingen navnestart")
    return p

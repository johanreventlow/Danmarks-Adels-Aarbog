#!/usr/bin/env python3
"""Fra præsenslistens eksport til de forslag, tillægskernen skriver (#883, opgave 12b; planens afsnit »Hvad kernen kræver af B4«).

  presens_forslag.py plan importklar.json --poster poster.json --ud forslagsplan.json [--foer importklar-uden-udelad.json]
  presens_forslag.py profiler forslagsplan.json --navn <kort navn> --citat 'DAA 1901, s. {page_from}' --praedikater person.title,… --ud profiler.json
  presens_forslag.py manifest forslagsplan.json --trin kilde|klausul|persona|forslag --profiler profiler.json --source-id N
                              --import-id UUID [--omtaler omtaler.json] --ud manifest.json

Ingen database og ingen model.  De fire manifester køres i rækkefølgen kilde, klausul, persona, forslag med `apply_reimport.R`; `persona` skal bruge
omtalernes id'er fra basen (`presens_omtaler.sql`).  Derefter laver `presens_visning.sql` og `presens_kernark.py` arket til kernen.

* Kildeteksten er posternes tekst uden bopæl, én post pr. linje.  Hver person med egen post er én record.  Ægtefællen får sin egen record
  (`liste#012/v1`) med netop det stykke, der handler om hende eller ham: så er hun hovedperson i den, og vielsens bevis kan pege på hendes persona.
* Kun det, der står ordret i teksten, bliver et forslag.  Datoen er sin egen, hele værdi, og stedet er en omtale for sig (`mention.place`).
* Hver vielse i eksporten giver netop ét forslag, også uden dato.  `raw` er bogens ord til og med dato og sted, uden ægtefællens navn.
* Alt andet i eksporten står i `ikke_foreslaaet` med en grund, så arket kan vise det.

Bopæl, forældreforhold og udeladte personer bliver aldrig et forslag, heller ikke gennem den støttende klausul: så stopper planen.  Stdout er kun antal.
"""
from __future__ import annotations

import argparse
import calendar
import hashlib
import json
import os
import re
import subprocess
import sys
import unicodedata
from collections import Counter
from pathlib import Path

import presens_udelad
from presens_basis import TillaegFejl, skriv
from presens_eksport import FORMAT as EKSPORT_FORMAT
from presens_eksport import UDELADT, _bopaelsord, _glat, _ord
from presens_parser import _MED, _del, _dybde
from presens_tillaeg import kontrol_bopael, kontrolsum
from presens_udelad import DAEK, UDELADT_TEKST

import build_import_manifest as bim  # noqa: E402  (stien sættes af presens_eksport)
from afgoerelsespakke import afgoerelse_noegle_tekst, deterministisk_noegle_tekst  # noqa: E402
from tillaeg_dato import er_kun_dato  # noqa: E402
from validate import derive_date_info  # noqa: E402

FORMAT = "daa-presens-forslag/2"      # 2: planen siger, hvilke poster et menneske har afgjort ikke er en bopæl
PROFILER = "daa-presens-forslagsprofiler/1"
IKKE_BOPAEL, SVAR_IKKE_BOPAEL = "daa-presens-ikke-bopael/1", "ikke bopæl"
REGLER = "praesensliste-klausuler@1"
MELLEMRUM = [" ", "\n"]
#: Listens oplysninger, der har en skriveregel i basen.  Alt andet bliver i teksten.
PRAEDIKAT = {"navn": "person.name", "titel": "person.title", "stilling": "person.occupation", "fødsel": "person.birth", "død": "person.death"}
VIELSE, SKILSMISSE, STED = "event.marriage", "event.divorce", "mention.place"
#: De prædikater, en liste kan få i sin profil.  Skilsmissen er kun en kontrol: listen siger tit bare »skilt«.
KAN_FORESLAAS = (*PRAEDIKAT.values(), VIELSE)
_TEGN = {"fødsel": "*", "død": "†"}
#: trin: (klassen i manifestet, tællingens navn, arten i elementnøglen)
TRIN = {"kilde": ("source_evidence", "source_evidence"), "klausul": ("clause_evidence", "clause_evidence"),
        "persona": ("record_persona_create", "record_persona_create"), "forslag": ("interpretation_proposal", "interpretation_proposals")}
ART = "gennemsyn"
#: Basen tager kun klausuler fra en metode med dette navn (validate_clause_observation); reglens egen version står efter den.
METODE = {"klausul": "clause_segment_v1"}


def sha(t: str) -> str:
    return hashlib.sha256(t.encode("utf-8")).hexdigest()


def krav(ok, kode: str) -> None:
    if not ok:
        raise TillaegFejl(kode)


# ---------------------------------------------------------------- teksten

#: En parentes om andre end posten: forældrenoten, et tidligere ægteskab, og hvad der ellers har dato- eller ægteskabstegn i sig.
_NOTE_ORD = re.compile(r"\(\s*(?:F\.|forældre|(?:\w*søn|\w*datter|\w*barn|dtr\.?|[sd]\.)\s+af\b)", re.I)
_NOTE_TEGN = re.compile(r"[*†~⚭]|(?<!\w)[gm]\.(?=\s|\d|[A-ZÆØÅ])")


def noter(tekst: str) -> list[tuple[int, int]]:
    """De yderste parenteser, der handler om andre end postens person.  Intet i dem er bevis for noget om hende eller ham."""
    d, ud = _dybde(tekst), []
    for a in (i for i, c in enumerate(tekst) if c == "(" and d[i] == 1):
        b = next((j for j in range(a, len(tekst)) if tekst[j] == ")" and d[j] == 1), len(tekst) - 1) + 1
        if _NOTE_ORD.match(tekst, a) or _NOTE_TEGN.search(tekst, a, b):
            ud.append((a, b))
    return ud


def klausuler(tekst: str) -> list[tuple[int, int]]:
    """Teksten delt ved komma og semikolon uden for parenteser.  En klamme (bopæl eller noget udeladt) og en note om andre står altid for sig."""
    snit, dybde = {0, len(tekst)}, 0
    for a, b in noter(tekst):
        while b < len(tekst) and tekst[b] in ".,;":
            b += 1
        snit |= {a, b}
    for i, c in enumerate(tekst):
        if c == "[" and dybde == 0:
            snit.add(i)
        dybde += (c in "([") - (c in ")]" and dybde > 0)
        if dybde == 0 and (c == "]" or c in ",;"):
            j = i + 1
            while c == "]" and j < len(tekst) and tekst[j] in ".,;":
                j += 1
            snit.add(j)
    ud = []
    for a, b in zip(s := sorted(snit), s[1:]):
        t = tekst[a:b]
        if t.strip(" \n"):
            ud.append((a + len(t) - len(t.lstrip(" \n")), b - len(t) + len(t.rstrip(" \n"))))
    return ud


def _steder(tekst: str, raa: str, fra: int, til: int) -> list[tuple[int, int]]:
    """Hvert sted, `raa` står som hele ord mellem de to positioner og uden for parenteser; luft og ° tæller ikke, som i eksporten."""
    moenster, d = re.compile(r"(?<!\w)" + r"[\s°]*".join(map(re.escape, _glat(raa))) + r"(?!\w)"), _dybde(tekst)
    return [m.span() for m in moenster.finditer(tekst, fra, til) if d[m.start()] == 0]


def _find(tekst: str, raa: str, fra: int, til: int) -> tuple[int, int] | None:
    return next(iter(_steder(tekst, raa, fra, til)), None)


def _find_dato(tekst: str, raa: str, fra: int, til: int, tegn: str) -> tuple[int, int] | None:
    """Datoen lige efter sit eget tegn: tegnet står uden for parenteser, og intet komma eller nyt tegn står imellem."""
    d = _dybde(tekst)
    for a in (i for i in range(fra, til) if tekst[i] == tegn and d[i] == 0):
        slut = next((i for i in range(a + 1, til) if d[i] == 0 and tekst[i] in ",;*†["), til)
        if (s := _find(tekst, raa, a + 1, slut)):
            return s
    return None


def _find_ord(tekst: str, raa: str, fra: int, til: int, brugt: set) -> tuple[int, int] | None:
    """Ordets eget sted: »lektor« i »fhv. lektor, lektor« er det sidste.  Et helt led går forud for et stykke af et led, og et sted bruges kun én gang."""
    def helt(s: tuple[int, int]) -> bool:
        return bool(re.search(r"(?:^|[,;)\]])\s*$", tekst[fra:s[0]]) and re.match(r"\.?\s*(?:[,;(\[]|$)", tekst[s[1]:til]))
    ledige = [s for s in _steder(tekst, raa, fra, til) if s not in brugt]
    s = next((s for s in ledige if helt(s)), ledige[0] if ledige else None)
    brugt.add(s)
    return s


def _vielser(tekst: str) -> dict[int, dict]:
    """Posten delt som i `presens_parser.py`: {nr: {raa: (fra, til), partner: (fra, til) | None}} og 0: hovedpersonens eget stykke."""
    g = _del(tekst, r"(?<![\wæøåÆØÅ.])g\.(?=\s)")
    ud = {0: {"raa": (0, g[0] if g else len(tekst)), "partner": None}}
    if not g:
        return ud
    snit = [g[0], *(x + 1 for x in _del(tekst, r";\s*(?:g\.\s*)?\d°") if x > g[0]), len(tekst)]
    for a, b in zip(snit, snit[1:]):
        a += len(tekst[a:b]) - len(tekst[a:b].lstrip())
        m = re.match(r"(?:g\.\s*)?(?:(\d)°\s*)?", tekst[a:b])
        nr = int(m[1]) if m[1] else len(ud)
        med = [x for x in _del(tekst[a:b], _MED)]
        slut = b
        # En klamme uden for parenteser er bopælen eller noget udeladt; stykket om ægtefællen slutter før den.
        dybde = _dybde(tekst[a:b])
        slut = min([slut, *(a + i for i, c in enumerate(tekst[a:b]) if c == "[" and dybde[i] == 1)])
        partner = None
        if med:
            n = a + med[0] + (2 if tekst[a + med[0] + 1] == "." else 3)
            n += len(tekst[n:slut]) - len(tekst[n:slut].lstrip())
            partner = (n, slut - (len(tekst[n:slut]) - len(tekst[n:slut].rstrip())))
            slut = a + med[0]
        raa = tekst[a:slut]
        krav(nr not in ud, "FORSLAG_VIELSE_TVETYDIG")
        ud[nr] = {"raa": (a, a + len(raa.rstrip(" ,;"))), "partner": partner}
    return ud


#: Et ægteskab begynder med »g.«, »gift«, »⚭« eller et nummer (»2°«, »2)«); står flere af dem sammen, er de ét tegn.
_AEGTESKAB = re.compile(r"(?:(?<![\d.])\d\s?[°)]\s*)?(?:(?<![\wæøåÆØÅ.])g\.(?=\s|\d|m\.)|(?<!\w)gift(?!\w)|⚭)(?:\s*\d\s?[°)])?|(?<![\d.])\d\s?[°)]", re.I)
_MED_TEGN = re.compile(r"(?<!\S)m\.(?=\s|[A-ZÆØÅ])")


def antal_vielser(tekst: str) -> tuple[int, int]:
    """(ægteskabstegn, »m.«) uden for parenteser.  Talt i teksten selv, uden om parseren, så et tabt ægteskab kan ses."""
    d = _dybde(tekst)
    return tuple(sum(d[m.start()] == 0 for m in r.finditer(tekst)) for r in (_AEGTESKAB, _MED_TEGN))


_TVIVL = ((re.compile(r"[*†~°⚭]"), "der står et tegn for en dato eller et ægteskab i den"), (re.compile(r"(?<!\w)[mg]\.(?=\s|\d|[A-ZÆØÅ]|$)|(?<!\w)gift(?!\w)", re.I), "der står et ægteskab i den"),
          (re.compile(r"\d"), "der står et tal i den"), (re.compile(r"(?<!\w)(?:\w*søn|\w*datter|dtr\.?|enke|enkemand|født|f\.)(?!\w)", re.I), "den handler måske om en slægtning"))


def tvivl(vaerdi: str, navne: list[str]) -> list[str]:
    """Hvorfor en titel eller stilling måske er en læsefejl.  Tom, når der ikke er noget at spørge om."""
    ud = [grund for m, grund in _TVIVL if m.search(vaerdi)]
    egne = {x.casefold() for n in navne for x in re.findall(r"[^\W\d_]{2,}", n or "")} - {"af", "von", "van", "de", "og", "til"}
    return ud + (["personens eget navn står i den"] if egne & {x.casefold() for x in re.findall(r"[^\W\d_]{2,}", vaerdi)} else [])


# ---------------------------------------------------------------- ligner teksten en adresse?

#: Kun hele ord: »3. mar« er en dato, »3 Maribo« er en adresse.
_HELT = r"(?![^\W_])"
_MAANED = (r"(?:jan(?:uar)?|febr?(?:uar)?|mar(?:ts)?|apr(?:il)?|maj|juni?|juli?|aug(?:ust)?|sept?(?:br|ember)?|okt(?:br|ober)?|nov(?:br|ember)?|dec(?:br|ember)?)" + _HELT)
_ENHED = r"(?:kl(?:asse)?|gr(?:ad)?|gang|reg(?:t|iment)?|bat(?:aljon)?|komp(?:agni)?|esk(?:adron)?|div(?:ision)?|afd(?:eling)?)" + _HELT
#: Tallet er en dag i en dato (3. maj, 3.-5. maj, 3.5.1950, 3/5 1950) eller nummeret på et ægteskab.
_ER_DATO = rf"\s?°|\.?\s*(?:[-–/]\s*\d{{1,2}}\.?\s*)?(?i:{_MAANED})|\s?[./]\s?\d{{1,2}}\s?[./\s-]\s?(?:1\d|20)\d\d(?!\d)"
_HUSNR = rf"\d{{1,3}}\s?[A-Za-z]?(?!\w)(?!{_ER_DATO})"
_VEJ = (r"(?:vej|gade|gd|all[eé]|stræde|plads|pl|torv|vænge|boulevard|park|have|bakke|kaj|sti|vang|toft|krog|gård|mark|høj|strand|skov|bro|dal|lund|ager|str|stra(?:ß|ss)e|platz|gata|väg"
        r"|street|road|avenue|lane|drive|square)(?:e?n|e?t|s)?")
_ADRESSE = [re.compile(m, f) for m, f in (
    (rf"{_VEJ}\.?,?\s+(?:nr\.?\s*)?{_HUSNR}", re.I),                                         # hemmelig allé 3
    (rf"(?<!\w)[A-ZÆØÅÄÖÜ][\w'’-]{{2,}}\.?,?\s+(?:[Nn]r\.?\s*)?{_HUSNR}(?!\.\s*{_ENHED}|\s*(?:års|år){_HELT})", 0),                 # Skovhuset 3
    (rf"{_VEJ}\.?\s+(?!(?:1\d|20)\d\d(?!\d))\d{{4,5}}(?!\w)", re.I),                          # Main Street 9876
    (r"(?<!\w)\d{1,5}[A-Z]?,?\s+(?:rue|via|(?:[A-Z][\w.'’-]+\s+){1,3}(?:Street|Road|Rd|Avenue|Ave|Lane|Drive|Square|Boulevard|Blvd|Court|Terrace|Place|Crescent))(?!\w)", 0),
    (r"(?<![\w-])[A-Z]{1,2}-\s?\d{4,5}(?!\d)", 0),                                             # DK-1234
    (r"(?<![\d.])(?!(?:1\d|20)\d\d(?!\d))\d{4,5}(?![\d.])|(?<!\d)\d{3} \d{2}\s+[A-ZÆØÅÄÖÜ]", 0),   # et tal, der ikke kan være et årstal
    (r"(?<!\w)[A-Z]{1,2}\d{1,2}[A-Z]? \d[A-Z]{2}(?!\w)", 0),
    (r"(?<!\w)(?:bor|bopæl\w*|bosat|bosiddende|boende|ophold(?:er|ssted)\w*|adr|adresse\w*|c/o|post ?bo(?:ks|x)|wohnhaft)(?!\w)", re.I),
    (r"(?<!\w)\d{1,2}\.?\s*(?:sal|th|tv|mf)(?!\w)|(?<!\w)st\.?\s*(?:th|tv|mf)(?!\w)", re.I),
    (r"(?<!\w)(?:tlf|tel|telefon(?:nr|nummer)?|mobil(?:nr|tlf|telefon)?|fax)(?!\w)|\+\d{2}\s?\d", re.I),
    (r"(?<![\d.])(?!\d{2}\.\d{2}\.\d{4})\d{2}[ .]?\d{2}[ .]?\d{2}[ .]?\d{2}(?![\d.]\d|\d)", 0),    # 12 34 56 78
    (r"@|(?<!\w)(?:e-?)?mail(?!\w)|www\.|https?:|\w\.(?:dk|com|org|net|test)(?!\w)", re.I),
    (r"[\[\]]", 0))]
#: Et årstal foran et ord med stort er kun en dato, når der står noget tidsligt foran det; ellers er det et postnummer (»1950 Frederiksberg«).
_AARSTAL_ORD = re.compile(r"(?<![\d.])(?:1\d|20)\d\d\s+[A-ZÆØÅÄÖÜ][^\W\d_]{2,}")
_TID_FORAN = re.compile(rf"(?:[*†~°⚭]|[-–/]|(?<!\w)(?:{_MAANED}|ca|o|omkr|omkring|før|efter|siden|fra|til|indtil|i|og|el|eller|år|g|gift|viet|skilt|enke|enkemand)\.?)\s*$", re.I)
_FREMMEDE_KLAMMER = re.compile("[［］【】〔〕｛｝{}⟦⟧〈〉《》]")


def ligner_bopael(tekst: str) -> bool:
    """Ligner noget i teksten en adresse, et telefonnummer eller en mail, der ikke står i en klamme?  Hellere et falsk stop end en adresse i basen."""
    if _FREMMEDE_KLAMMER.search(tekst):
        return True
    t = re.sub("[\u00ad\u200b-\u200d\u2060\ufeff]", "", tekst.replace(UDELADT, " ; ").replace(UDELADT_TEKST, " ; "))
    t = re.sub(r"\s+", " ", unicodedata.normalize("NFKC", t))
    t = re.sub(r"(?<=[a-zæøåäöüé])- (?=[a-zæøåäöüé])", "", t)        # delt over to linjer
    return any(m.search(t) for m in _ADRESSE) or any(not _TID_FORAN.search(t[:m.start()]) for m in _AARSTAL_ORD.finditer(t))


def bopael_gennemsyn(eksport: dict) -> dict:
    """De poster, der ligner en bopæl, til et menneske: læs teksten, og skriv »ikke bopæl« og hvem, du er, for hver enkelt.  Filen er selv svaret."""
    return {"format": IKKE_BOPAEL, "udgave": eksport["udgave"],
            "poster": [{"record_key": p["record_key"], "tekst_sha256": sha(p["tekst"]), "tekst": p["tekst"], "svar": None, "hvem": None} for p in eksport["poster"] if ligner_bopael(p["tekst"])]}


def _kontrol_adresser(eksport: dict, afgjort: dict | None) -> dict[str, str]:
    """Hele den tekst, der går i basen, post for post.  Et falsk stop kan kun afgøres for netop den post med netop den tekst.  Svaret er de afgjorte
    og deres teksters summer; de følger med i planen, så den kan prøves igen, hver gang den læses."""
    svar = {}
    if afgjort is not None:
        krav(isinstance(afgjort, dict) and afgjort.get("format") == IKKE_BOPAEL and afgjort.get("udgave") == eksport["udgave"] and isinstance(afgjort.get("poster"), list), "FORSLAG_IKKE_BOPAEL_FORMAT")
        for x in afgjort["poster"]:
            krav(isinstance(x, dict) and {"record_key", "tekst_sha256", "svar", "hvem"} <= set(x) and x["record_key"] not in svar and x["svar"] in (None, SVAR_IKKE_BOPAEL), "FORSLAG_IKKE_BOPAEL_FORMAT")
            krav(x["svar"] is None or isinstance(x["hvem"], str) and x["hvem"].strip(), f"FORSLAG_IKKE_BOPAEL_UDEN_HVEM:{x['record_key']}")
            svar[x["record_key"]] = x["tekst_sha256"] if x["svar"] else None
    ligner = {p["record_key"]: sha(p["tekst"]) for p in eksport["poster"] if ligner_bopael(p["tekst"])}
    aabne = [n for n, s in ligner.items() if svar.get(n) != s]
    krav(not aabne, f"FORSLAG_LIGNER_BOPAEL:{','.join(aabne)}")
    krav(set(svar) <= set(ligner), f"FORSLAG_IKKE_BOPAEL_RAMMER_IKKE:{','.join(sorted(set(svar) - set(ligner)))}")
    return dict(sorted(ligner.items()))


# ---------------------------------------------------------------- planen

_MDR = {m: i for i, m in enumerate(("jan", "feb", "mar", "apr", "maj", "jun", "jul", "aug", "sep", "okt", "nov", "dec"), 1)}
_DAGE = re.compile(rf"(?<!\d)(\d{{1,2}})\.?\s*({_MAANED})\.?(?:\s*(\d{{4}}))?", re.I)
_TAL = re.compile(r"(?<!\d)(\d{1,2})\s*[./-]\s*(\d{1,2})\s*[./-]\s*(\d{4})(?!\d)")


def umulig(raa: str | None) -> bool:
    """Er der en dag i datoen, som kalenderen ikke har (31. april, 32. maj, 29. febr. 1951)?  Eksportens regel ville sætte den som grænse."""
    raa = raa or ""
    dage = [(int(d), _MDR[m[:3].lower()], int(a or 2000)) for d, m, a in _DAGE.findall(raa)] + [(int(d), int(m), int(a)) for d, m, a in _TAL.findall(raa)]
    return any(a < 1 or not 1 <= m <= 12 or not 1 <= d <= calendar.monthrange(a, m)[1] for d, m, a in dage)


def _dato(raa: str, paa: dict) -> dict | None:
    """Datoens grænser efter eksportens regel, hvis teksten kun er en dato.  Parserens egne grænser må ikke sige noget andet."""
    if not er_kun_dato(raa):
        return None
    d = derive_date_info(raa)
    if (d["date_min"], d["date_max"]) == (None, None) or d["qualifier"] == "floruit":
        return None
    if paa.get("date_min") and (paa["date_min"], paa["date_max"]) != (d["date_min"], d["date_max"]):
        return None
    return {"date_min": d["date_min"], "date_max": d["date_max"], "date_qualifier": d["qualifier"], "date_certainty": d["certainty"]}


class _Post:
    """En record: et stykke af kildeteksten med sine klausuler og sine forslag."""

    def __init__(self, noegle: str, navn_paa: str, fra: int, tekst: str, side: int):
        self.noegle, self.person, self.fra, self.tekst, self.side = noegle, navn_paa, fra, tekst, side
        self.dele, self.forslag = klausuler(tekst), []

    def citer(self, a: int, b: int) -> list[int]:
        return [i for i, (x, y) in enumerate(self.dele, 1) if x < b and a < y]

    def foresla(self, praedikat: str, value, spaend: tuple[int, int], **mere) -> bool:
        """Falsk, hvis en klausul rører noget udeladt.  Samme oplysning i samme klausul er ét forslag."""
        citeret = self.citer(*spaend)
        if any(UDELADT_TEKST in self.tekst[a:b] or DAEK in self.tekst[a:b] or UDELADT in self.tekst[a:b] for a, b in (self.dele[i - 1] for i in citeret)):
            return False
        ens = [f for f in self.forslag if (f["praedikat"], f["value"], f["klausuler"]) == (praedikat, value, citeret)]
        if not ens:
            self.forslag.append({"claim_id": f"{self.noegle}:{praedikat}:{sum(f['praedikat'] == praedikat for f in self.forslag) + 1}", "noegle": self.person,
                                 "praedikat": praedikat, "value": value, "klausuler": citeret} | mere)
        return True

    def data(self) -> dict:
        return {"record_key": self.noegle, "noegle": self.person, "side": self.side, "char_from": self.fra, "char_to": self.fra + len(self.tekst),
                "tekst": self.tekst, "klausuler": [list(x) for x in self.dele], "forslag": self.forslag}


def _oplysninger(post: _Post, q: dict, fra: int, til: int, tavse: list) -> None:
    brugt: set = set()
    for u in q["paastande"]:
        def tavs(grund: str) -> None:
            tavse.append({"noegle": q["noegle"], "type": u["type"], "trykt": u["trykt"], "grund": grund})
        if u["type"] not in PRAEDIKAT:
            tavs("kun i teksten")
            continue
        if u["grundlag"] != "ordret" or not u["trykt"]:
            tavs("står ikke ordret")
            continue
        if u["type"] in _TEGN:
            spaend = _find_dato(post.tekst, u["trykt"], fra, til, _TEGN[u["type"]])
        else:
            spaend = _find_ord(post.tekst, u["trykt"], fra, til, brugt)
        if spaend is None:
            tavs("ikke fundet i sit eget stykke")
            continue
        mere = {}
        if u["type"] in _TEGN:
            mere["dato"] = _dato(u["vaerdi"], u)
            if mere["dato"] is None:
                tavs("ikke kun en dato")
                continue
        if not post.foresla(PRAEDIKAT[u["type"]], u["vaerdi"], spaend, **mere):
            tavs("rører noget udeladt")
            continue
        if u.get("sted_trykt") and (s := _find(post.tekst, u["sted_trykt"], spaend[1], til)):
            post.foresla(STED, {"raw": u["sted_trykt"]}, s, om=PRAEDIKAT[u["type"]], sogn=u.get("sogn"))


def _udeladte(eksport: dict) -> set[str]:
    u = eksport.get("udeladt") or {}
    return {*u.get("poster", []), *u.get("personer", [])}


def lav_plan(eksport: dict, res: dict, ikke_bopael: dict | None = None) -> dict:
    krav(eksport.get("format") == EKSPORT_FORMAT and eksport.get("bopael") == "udeladt", "EKSPORT_FORMAT")
    krav([res[k] for k in ("udgave", "tekst_sha256")] == [eksport[k] for k in ("udgave", "tekst_sha256")], "LISTE_OG_EKSPORT_PASSER_IKKE")
    afgjort = _kontrol_adresser(eksport, ikke_bopael)
    udeladte = _udeladte(eksport)
    vielser_af: dict[str, list[dict]] = {}
    for r in eksport["relationer"]:
        if r["type"] == "ægteskab":
            vielser_af.setdefault(r["fra"], []).append(r)
    dele, poster, vielser, tavse, pos = [], [], [], [], 0
    med_her = {p["record_key"] for p in eksport["poster"]}
    for p in res["poster"]:
        # Talt i listen selv, før nogen blev udeladt.  »m.« kan mangle, men der kan aldrig være flere af dem end ægteskaber.
        tegn, med = antal_vielser(p["tekst"])
        krav(p["id"] not in med_her or tegn == len(p["aegteskaber"]) >= med, f"FORSLAG_ANTAL_AEGTESKABER:{p['id']}")
    for p in eksport["poster"]:
        tekst, personer = p["tekst"], {q["noegle"]: q for q in p["personer"]}
        krav(not any(umulig(u["trykt"]) for n, q in personer.items() if n == p["record_key"] or "/v" in n for u in q["paastande"] if u["type"] in _TEGN)
             and not any(umulig(r[k]) for r in vielser_af.get(p["record_key"], []) for k in ("trykt", "skilt_trykt")), f"FORSLAG_UMULIG_DATO:{p['record_key']}")
        dele.append(tekst)
        hoved = _Post(p["record_key"], p["record_key"], pos, tekst, p["pdfside"])
        poster.append(hoved)
        snit = _vielser(tekst)
        q = personer.pop(p["record_key"], None)
        krav(q is not None, f"FORSLAG_POST_UDEN_PERSON:{p['record_key']}")
        _oplysninger(hoved, q, *snit[0]["raa"], tavse)
        for r in vielser_af.pop(p["record_key"], []):
            s = snit.get(r["nr"])
            # En ægtefælle, bogen ikke navngiver, kan ikke genkendes: hun får ingen post, og vielsen bliver valgt fra i arket.
            navnloes = r["til"] is None or bool(personer.get(r["til"], {}).get("uden_navn"))
            if navnloes and r["til"]:
                tavse += [{"noegle": p["record_key"], "type": f"ægtefællens {u['type']}", "trykt": u["trykt"], "grund": "ægtefællen er uden navn"} for u in personer.pop(r["til"])["paastande"]]
            til = None if navnloes else r["til"]
            krav(s, f"FORSLAG_VIELSE_IKKE_FUNDET:{p['record_key']}")
            a, b = s["raa"]
            raa, dato = tekst[a:b], None
            if r["trykt"]:
                d = _find(raa, r["trykt"], 0, len(raa))
                krav(d, f"FORSLAG_VIELSE_IKKE_FUNDET:{p['record_key']}")
                if (g := _dato(raa[d[0]:d[1]], r)):
                    dato = {"char_from": d[0], "char_to": d[1]} | g
            krav(len(raa) <= 512 and hoved.foresla(VIELSE, {"raw": raa}, (a, b), dato=dato, nr=r["nr"], partner=til), f"FORSLAG_VIELSE_ROERER_UDELADT:{p['record_key']}")
            vielser.append({"noegle": p["record_key"], "partner": til, "navnloes": navnloes, "nr": r["nr"], "sted": r["sted"], "sogn": r["sogn"], "skilt": r["skilt"], "skilt_trykt": r["skilt_trykt"]})
            if til and (q := personer.pop(til, None)):
                krav(s["partner"] and s["partner"][1] > s["partner"][0], f"FORSLAG_AEGTEFAELLE_IKKE_FUNDET:{r['til']}")
                x, y = s["partner"]
                egen = _Post(r["til"], r["til"], pos + x, tekst[x:y], p["pdfside"])
                poster.append(egen)
                _oplysninger(egen, q, 0, y - x, tavse)
        for q in personer.values():     # forældrenoten: hører til den, der har sin egen post, eller bliver i teksten
            tavse += [{"noegle": q["noegle"], "type": u["type"], "trykt": u["trykt"], "grund": "om en anden end postens person"} for u in q["paastande"]]
        pos += len(tekst) + 1
    krav(not vielser_af, "FORSLAG_VIELSE_UDEN_POST")
    ud = {"format": FORMAT, "udgave": eksport["udgave"], "tekst_sha256": eksport["tekst_sha256"], "eksport_sha256": kontrolsum(eksport), "kildetekst": "\n".join(dele),
          "poster": [x.data() for x in poster if x.dele], "vielser": vielser, "vielser_i_kilden": sum(r["type"] == "ægteskab" for r in eksport["relationer"]),
          "ikke_foreslaaet": tavse, "ikke_bopael": afgjort, "udeladt": len(udeladte)}      # kun antallet: nøglen er også et spor
    ud["antal"] = dict(sorted(Counter(f["praedikat"] for p in ud["poster"] for f in p["forslag"]).items()))
    kontrol(ud, eksport, res)
    return ud | {"plan_sha256": kontrolsum(ud)}


def kontrol(plan: dict, eksport: dict, res: dict) -> None:
    """Sidste værn, på det færdige: bopæl, udeladte personer, forældreforhold, antal og positioner."""
    # Talt i eksporten her igen: planens eget tal kan have samme fejl som planen.
    krav(plan["antal"].get(VIELSE, 0) == plan["vielser_i_kilden"] == sum(r["type"] == "ægteskab" for r in eksport["relationer"]), "FORSLAG_ANTAL_VIELSER")
    noegler = [p["record_key"] for p in plan["poster"]]
    krav(len(noegler) == len(set(noegler)), "FORSLAG_POST_DOBBELT")
    roert, ude = [], _udeladte(eksport)
    for p in plan["poster"]:
        if "/" not in p["record_key"] and UDELADT_TEKST not in p["tekst"] and DAEK not in p["tekst"]:
            krav(antal_vielser(p["tekst"])[0] == sum(f["praedikat"] == VIELSE for f in p["forslag"]), f"FORSLAG_ANTAL_AEGTESKABER:{p['record_key']}")
        krav(plan["kildetekst"][p["char_from"]:p["char_to"]] == p["tekst"], "FORSLAG_POSITION")
        for f in p["forslag"]:
            krav(f["praedikat"] in (*KAN_FORESLAAS, STED), "FORSLAG_PRAEDIKAT")
            krav(f["klausuler"], "FORSLAG_UDEN_KLAUSUL")
            citeret = [p["tekst"][a:b] for a, b in (p["klausuler"][i - 1] for i in f["klausuler"])]
            krav(not any(m in t for t in citeret for m in (UDELADT, UDELADT_TEKST, DAEK)), "FORSLAG_KLAUSUL_UDELADT")
            krav(not any(a < d and c < b for a, b in (p["klausuler"][i - 1] for i in f["klausuler"]) for c, d in noter(p["tekst"])), f"FORSLAG_ROERER_NOTE_OM_ANDRE:{p['record_key']}")
            vaerdi = f["value"] if isinstance(f["value"], str) else f["value"]["raw"]
            krav(_glat(vaerdi) in _glat("".join(citeret)), "FORSLAG_IKKE_I_KLAUSULEN")
            roert += [{"noegle": f["noegle"], "trykt": t} for t in [vaerdi, *citeret]]
    krav(not ude & ({p["noegle"] for p in plan["poster"]} | {v["partner"] for v in plan["vielser"]} | {t["noegle"] for t in plan["ikke_foreslaaet"]}), "FORSLAG_UDELADT_PERSON")
    kontrol_bopael(res, eksport, {"paastande": roert}, [])
    # Kildeteksten er netop de poster, der er prøvet for adresser: ikke ét tegn mere.
    krav(plan["kildetekst"] == "\n".join(p["tekst"] for p in eksport["poster"]), "FORSLAG_KILDETEKST_ER_EN_ANDEN")
    _planens_adresser(plan)
    # Hele kildeteksten går i basen, ikke kun det, forslagene rører.  Et ord, der i listen selv kun står i klammer, må ikke være med; her regnes
    # der ud fra listen, så en eksport, hvor en adresse er sluppet ud af klammen, også bliver fanget.
    aabne = _ord(" ".join(re.sub(r"\[[^\[\]]*\]", " ", p["tekst"]) for p in res["poster"]))
    lukkede = {x for p in res["poster"] for x in _bopaelsord(p)} - aabne
    krav(not lukkede & _ord(plan["kildetekst"].replace(UDELADT, " ").replace(UDELADT_TEKST, " ")), "BOPAEL_I_TILLAEG")


def _planens_adresser(plan: dict) -> None:
    """Al tekst, planen sender til basen, er i en post, og ingen post ligner en bopæl uden at være afgjort for netop den tekst."""
    uden_for, pos = [], 0
    for p in (egne := [p for p in plan["poster"] if "/" not in p["record_key"]]):
        krav(p["char_from"] >= pos and plan["kildetekst"][p["char_from"]:p["char_to"]] == p["tekst"], "FORSLAG_KILDETEKST_ER_EN_ANDEN")
        uden_for.append(plan["kildetekst"][pos:p["char_from"]])
        pos = p["char_to"]
    krav(not "".join([*uden_for, plan["kildetekst"][pos:]]).strip(), "FORSLAG_KILDETEKST_ER_EN_ANDEN")
    # En ægtefælles stykke er taget ud af hovedpostens tekst; er det ikke, skal det prøves for sig.
    tekster = {p["record_key"]: p["tekst"] for p in egne}
    loese = [p for p in plan["poster"] if "/" in p["record_key"] and p["tekst"] not in tekster.get(p["record_key"].split("/")[0], "")]
    ramte = [n for n, t in [*tekster.items(), *((p["record_key"], p["tekst"]) for p in loese)] if ligner_bopael(t) and plan["ikke_bopael"].get(n) != sha(t)]
    krav(not ramte, f"FORSLAG_LIGNER_BOPAEL:{','.join(ramte)}")


def laes_plan(plan: dict) -> dict:
    """Planen fra filen.  Den prøves for adresser igen: reglen kan være blevet strengere, siden planen blev lavet."""
    krav(isinstance(plan, dict) and plan.get("format") == FORMAT and isinstance(plan.get("ikke_bopael"), dict), "FORSLAGSPLAN_FORMAT")
    krav(plan.get("plan_sha256") == kontrolsum({k: v for k, v in plan.items() if k != "plan_sha256"}), "FORSLAGSPLAN_AENDRET")
    _planens_adresser(plan)
    return plan


# ---------------------------------------------------------------- profiler og manifester

def lav_profiler(plan: dict, navn: str, citat: str, praedikater: list[str]) -> dict:
    """Fire skriverprofiler med samme opsætning; basen vil have højst én ny slags skrivning pr. profil."""
    krav(re.fullmatch(r"[a-z0-9][a-z0-9-]*", navn) and citat.count("{page_from}") == 1, "FORSLAG_PROFIL")
    krav(praedikater and len(set(praedikater)) == len(praedikater) and set(praedikater) <= set(KAN_FORESLAAS), "FORSLAG_PRAEDIKAT")
    # Hver slags, planen foreslår, skal være med; ellers ville oplysningen ligge i basen uden hverken at blive skrevet eller valgt fra.
    krav(set(plan["antal"]) - {STED} <= set(praedikater), "FORSLAG_PRAEDIKAT_MANGLER_I_PROFILEN")
    config = {"citation_label_template": citat, "extractor_version": REGLER, "rendition_key": f"{navn}-liste",
              "rendition_kind": "ocr_text", "rendition_metadata": {"bopael": "udeladt", "udgave": plan["udgave"]}, "run_key_prefix": f"{navn}:", "schema_version": FORMAT,
              "text_form": "raw", "helpost_observation_kind": "person_post", "persona_key_prefix": f"{navn}:",
              "tillaeg": {"grundlag": None, "bogtekst": "ny", "praedikater": sorted(praedikater)}}
    return {"format": PROFILER, "plan_sha256": plan["plan_sha256"],
            "profiler": [{"trin": t, "profile_id": f"{navn}-{t}", "profile_version": "v1", "profile_sha256": bim._sha(c), "writer_config": c}
                         for t in TRIN for c in [config | {"observation_extraction_method": METODE.get(t, "presens_parser")}]]}


def _element(trin: str, noegle: str, payload: dict) -> dict:
    klasse = TRIN[trin][0]
    if trin == "forslag":
        nt = deterministisk_noegle_tekst(klasse, {"record_key": noegle})
    else:
        nt = afgoerelse_noegle_tekst(ART, {"record_key": noegle} if trin == "kilde" else {"klasse": klasse, "record_key": noegle})
    return {"element_id": f"{klasse.replace('_', '-')}:{noegle}", "dependency_class": klasse, "element_key": nt, **payload}


def _kilde(plan: dict, p: dict) -> dict:
    return {"disposition": "retain_source_only", "category": "person_post", "source_record_key": p["record_key"], "source_span": {k: p[k] for k in ("char_from", "char_to")},
            "page_evidence": {"page_from": p["side"], "page_to": p["side"]}, "verbatim_text": p["tekst"], "rendition_content_sha256": sha(plan["kildetekst"])}


def _klausul(plan: dict, p: dict) -> dict:
    return {"source_record_key": p["record_key"], "rendition_content_sha256": sha(plan["kildetekst"]), "rendition_projection_sha256": sha(plan["kildetekst"]),
            "parent_verbatim_sha256": sha(p["tekst"]), "ledger_sha256": plan["plan_sha256"], "clause_rules_version": REGLER, "segmenter_version": FORMAT, "gap_charset": MELLEMRUM,
            "clauses": [{"ordinal": i, "char_from": a, "char_to": b, "rendition_char_from": p["char_from"] + a, "rendition_char_to": p["char_from"] + b,
                         "classification": "record_text", "flags": [], "verbatim_sha256": sha(p["tekst"][a:b])} for i, (a, b) in enumerate(p["klausuler"], 1)]}


def _forslag(plan: dict, p: dict) -> dict:
    slags = {"person": "property", "event": "event", "mention": "mention"}
    return {"source_record_key": p["record_key"], "runner_manifest_sha256": plan["plan_sha256"], "model_version": "presens_parser", "prompt_version": FORMAT,
            "claims": [{"claim_id": f["claim_id"], "predicate": f["praedikat"], "interpretation_kind": slags[f["praedikat"].split(".")[0]], "value": f["value"], "confidence": 1,
                        "persona_role": "other" if f["praedikat"] == STED else "principal",
                        "cited_clauses": [{"ordinal": i, "verbatim_sha256": sha(p["tekst"][slice(*p["klausuler"][i - 1])])} for i in f["klausuler"]]} for f in p["forslag"]]}


def lav_manifest(plan: dict, trin: str, profiler: dict, *, source_id: int, import_id: str, omtaler: dict | None = None) -> dict:
    plan = laes_plan(plan)
    krav(profiler.get("format") == PROFILER and profiler.get("plan_sha256") == plan["plan_sha256"], "FORSLAGSPROFIL_PASSER_IKKE")
    profil = next(x for x in profiler["profiler"] if x["trin"] == trin)
    krav(bim._sha(profil["writer_config"]) == profil["profile_sha256"], "FORSLAGSPROFIL_AENDRET")
    krav(type(source_id) is int and 0 < source_id <= bim.SOURCE_ID_MAKS and bim._uuid(import_id), "FORSLAG_IMPORT")
    poster = plan["poster"]
    if trin == "persona":
        omtaler = omtaler or {}
        krav(set(omtaler) == {p["record_key"] for p in poster}, "FORSLAG_OMTALER_PASSER_IKKE")
        nyttelast = [{"source_record_key": p["record_key"], "mention_id": omtaler[p["record_key"]], "mention_text_sha256": sha(p["tekst"])} for p in poster]
    else:
        poster = [p for p in poster if trin != "forslag" or p["forslag"]]
        nyttelast = [{"kilde": _kilde, "klausul": _klausul, "forslag": _forslag}[trin](plan, p) for p in poster]
    if trin != "forslag":       # de samme prøver, som manifestbyggeren selv laver
        nyttelast = [_genprov(trin, x) for x in nyttelast]
    operationer = sorted((_element(trin, p["record_key"], x) for p, x in zip(poster, nyttelast)), key=lambda o: o["element_key"])
    ud = {"source": {"id": source_id, "profile_id": profil["profile_id"], "profile_sha256": profil["profile_sha256"]}, "operationsklasse": "skelet",
          "expected_counts": {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0} | {TRIN[trin][1]: len(operationer)}, "operations": operationer,
          "import": {"id": import_id, "package_sha256": plan["plan_sha256"]}, "provenance": {"generator": FORMAT, "trin": trin, "plan_sha256": plan["plan_sha256"]}}
    return ud | {"manifest_content_sha256": bim._sha(ud)}


def _genprov(trin: str, x: dict) -> dict:
    klasse, g = TRIN[trin][0], dict(x)
    e = {"dependency_class": klasse, "noegle": {"record_key": x["source_record_key"]}}
    if trin == "kilde":
        g.pop("disposition")
    if trin == "persona":
        e["database"] = {"mention_id": g.pop("mention_id")}
    return bim.PAYLOAD_BYGGERE[klasse]({**e, "grundlag": g}, {}, {})


# ---------------------------------------------------------------- kommandolinjen

def privat_mappe(sti: Path) -> Path:
    """Filen må kun ligge uden for git eller et sted, git ignorerer.  Kan git ikke svare, er svaret nej."""
    mappe = sti.resolve().parent
    krav(mappe.is_dir(), "ARK_MAPPE_FINDES_IKKE")
    if not any((m / ".git").exists() for m in (mappe, *mappe.parents)):
        return sti
    miljoe = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    try:
        r = subprocess.run(["git", "-C", str(mappe), "check-ignore", "-q", str(mappe / sti.name)], env=miljoe, capture_output=True)
    except OSError:
        raise TillaegFejl("ARK_MAPPE_I_GIT") from None
    krav(r.returncode == 0, "ARK_MAPPE_I_GIT")
    return sti


def json_af(raa: bytes | str, navn: str):
    """Filens indhold.  To ens nøgler i samme fil er en fejl: ellers vandt den sidste i stilhed.  Fejlen nævner filen, aldrig indholdet."""
    def par(x: list[tuple]) -> dict:
        krav(len({k for k, _ in x}) == len(x), f"FIL_DOBBELT_NOEGLE:{navn}")
        return dict(x)
    try:
        return json.loads(raa, object_pairs_hook=par)
    except TillaegFejl:
        raise
    except (ValueError, RecursionError):
        raise TillaegFejl(f"FIL_UGYLDIG:{navn}") from None


def laes_fil(sti: Path):
    try:
        raa = sti.read_bytes()
    except OSError:
        raise TillaegFejl(f"FIL_KAN_IKKE_LAESES:{sti.name}") from None
    return json_af(raa, sti.name)


#: Det, et forkert filindhold giver længere inde: en fejl, der kan forstås, uden at vise indholdet.
FORKERT_INDHOLD = (KeyError, TypeError, AttributeError, IndexError, ValueError)


def forkert_indhold(v: argparse.Namespace) -> str:
    return "FIL_HAR_FORKERT_INDHOLD:" + ",".join(x.name for k, x in vars(v).items() if isinstance(x, Path) and k != "ud")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    under = ap.add_subparsers(dest="hvad", required=True)
    a = under.add_parser("plan")
    a.add_argument("eksport", type=Path)
    a.add_argument("--poster", type=Path, required=True)
    a.add_argument("--foer", type=Path, help="eksporten, før nogen blev udeladt; kræves, når nogen er det")
    a.add_argument("--set-efter", action="append", default=[])
    a.add_argument("--navnebror", action="append", default=[])
    a.add_argument("--slaegtsnavn", action="append", default=[])
    a.add_argument("--ikke-bopael", type=Path, help="filen fra `bopael`, hvor et menneske har afgjort hver post for sig")
    d = under.add_parser("bopael", help="de poster, der ligner en bopæl uden for klammerne, til et menneske")
    d.add_argument("eksport", type=Path)
    b = under.add_parser("profiler")
    b.add_argument("plan", type=Path)
    b.add_argument("--navn", required=True)
    b.add_argument("--citat", required=True)
    b.add_argument("--praedikater", required=True)
    c = under.add_parser("manifest")
    c.add_argument("plan", type=Path)
    c.add_argument("--trin", choices=list(TRIN), required=True)
    c.add_argument("--profiler", type=Path, required=True)
    c.add_argument("--source-id", type=int, required=True)
    c.add_argument("--import-id", required=True)
    c.add_argument("--omtaler", type=Path)
    for x in (a, b, c, d):
        x.add_argument("--ud", type=Path, required=True)
    v = ap.parse_args(argv)
    try:
        privat_mappe(v.ud)
        if v.hvad == "plan":
            eksport = laes_fil(v.eksport)
            ud = lav_plan(eksport, laes_fil(v.poster), laes_fil(v.ikke_bopael) if v.ikke_bopael else None)
            if eksport.get("udeladt"):
                krav(v.foer, "FORSLAG_UDELAD_IKKE_EFTERPROEVET")
                foer = laes_fil(v.foer)
                krav(kontrolsum(foer) == eksport["udeladt"]["foer_sha256"], "FORSLAG_UDELAD_IKKE_EFTERPROEVET")
                skriv(v.ud, ud)
                try:
                    presens_udelad.efterproev(foer, eksport, v.ud, v.set_efter, tuple(v.slaegtsnavn) or presens_udelad.SLAEGTSNAVNE, v.navnebror)
                except BaseException:
                    v.ud.unlink()       # en plan med et spor af en udeladt må ikke blive liggende
                    raise
        elif v.hvad == "bopael":
            ud = bopael_gennemsyn(laes_fil(v.eksport))
        elif v.hvad == "profiler":
            ud = lav_profiler(laes_plan(laes_fil(v.plan)), v.navn, v.citat, v.praedikater.split(","))
        else:
            ud = lav_manifest(laes_fil(v.plan), v.trin, laes_fil(v.profiler), source_id=v.source_id, import_id=v.import_id, omtaler=laes_fil(v.omtaler) if v.omtaler else None)
        skriv(v.ud, ud)
    except (TillaegFejl, presens_udelad.EksportFejl, bim.ManifestFejl) as e:
        print(f"FEJL {getattr(e, 'kode', None) or e}", file=sys.stderr)
        return 2
    except FORKERT_INDHOLD:
        print(f"FEJL {forkert_indhold(v)}", file=sys.stderr)
        return 2
    print(json.dumps({"plan": lambda: {"poster": len(ud["poster"]), "vielser_i_kilden": ud["vielser_i_kilden"], "forslag": ud["antal"],
                                       "ikke_foreslaaet": dict(Counter(t["grund"] for t in ud["ikke_foreslaaet"]))},
                      "bopael": lambda: {"skal_ses": len(ud["poster"])}, "profiler": lambda: {"profiler": len(ud["profiler"])}, "manifest": lambda: ud["expected_counts"]}[v.hvad](), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())

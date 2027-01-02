"""7b L2: arket til tillægskernen, bygget af den godkendte plan (plan 2026-12-31-7b-l2-skriver, opgave 3).

  python3 faktatillaeg_ark.py --godkendt <mappe> --mappe <mappe> [--leverance L2|L3] [--uden-kopi]

--godkendt: ark.html (arket, et menneske godkendte), plan.json, udtraek.json og godkendelse.json, og udsnit.json med Claudes svar på de åbne udsnit (også
»laest«-datoer).
--mappe: det nye udtræk og den nye plan fra kopien, binding-L2.json (faktatillaeg_binding.py) og forslag.json (tillaeg_forslag.sql mod tillæggets import).

Programmet skriver ark.json (tillaeg-ark-v1) i --mappe: én linje pr. række, planen siger skrives, og en grund til resten. Det vælger aldrig selv. Det, det
ikke selv må afgøre, bliver til kort.json og et stop: en titel, der bliver den viste, en værdi, personen har i forvejen, og en dato, der
- ikke dækker bogens ord, har flere årstal uden et bindeord imellem (»begr. 1601 i Kirken, opført 1590«), eller har en nægtelse ved sig,
- er usikkert læst (måned uden dag, århundrede, mærkedag eller ord om en anden hændelse, uden at udsnittets »laest« siger datoen), eller
- er læst til noget andet, end ordene selv siger (»døbt 1601« med »laest« 1610).

datoer.json i --mappe viser de læste datoer, også vielsernes og med --uden-kopi: én linje pr. dateret oplysning med bogens ord, den tekst, datoen er læst af,
grænser, kvalifikator, sikkerhed og regelnavn. Programmet påstår ikke, at nogen har set dem. Se filen, før arket bruges.
datoer-sammenhaeng.json er de af dem, hvis læste værdi ikke står i ordene, og som ordene heller ikke modsiger: »25. s.m.« eller »samme dag«, hvor året står før
i posten. Programmet kan ikke prøve dem, så hver linje skal holdes op mod bogen; `hvorfor` er svarets egen grund.

Titel- og datokort besvares i afgoerelser.json i --mappe: {format: faktatillaeg-afgoerelser-v1, ark_sha256 (det godkendte ark.html), godkendt_plan_sha256,
besluttet_af, grund, titler: [{noegle, person_id, ny, vist_nu, svar: "vis"}], datoer: [{noegle, person_id, slags, tekst, svar: {date_min, date_max,
date_qualifier, date_certainty}}]}. Et svar gælder kun sit eget kort, gentaget ord for ord. Dubletter og vielsers datoer kan ikke besvares her. --uden-kopi tæller og finder kort af det godkendte udtræk alene; tallene er et skøn, indtil de er regnet på en kopi.

Med --leverance L3 bliver hver række til 1-5 forhold til et gods eller et embede (faktatillaeg_forhold.py; binding-L3.json og forslag.json mod L3's import).
Filerne i --mappe er da:
- kort.json: citater, der kan nævne en anden person (»citat«), og læste ord, hvis sted i teksten ikke er entydigt (»sted_i_teksten«: ordet står flere steder
  eller kun med en anden skrivemåde). afgoerelser.json har listerne »citater« og »steder« i stedet for »titler« og »datoer« (en tom kan udelades). Hvert svar er
  kortet ord for ord uden »kort« og med »svar«: {char_from, char_to}, positioner i kortets »tekst«. Et stedsvar skal være en af kortets »muligheder«.
- konflikter.json: alt, serveren ville stoppe på, samlet; [], når der ingen er. Den laves på den lokale kopi (PGHOST=<socket> PGDATABASE=<kopi>), også når
  der er åbne kort. Med en eneste konflikt skrives intet ark.
- forhold.json: hvert forhold, som serveren læser det. Se filen, før arket bruges.
- nye-godser-sted.json: de nye godser, hvor bogen nævner et sted, til redaktøren.
Skrives ark.json, står dets sum på skærmen (ark_json_sha256). Den gives til pakken: build_import_manifest.py --tillaeg … --ark-sha256 <sum>.

Skærmen viser kun koder og antal. Filerne rummer bogens ord og skrives med 0600 uden for git.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

import build_import_manifest as bim
import faktatillaeg
import faktatillaeg_binding as fb
import faktatillaeg_forhold as ff
import tillaeg_pakke
from faktatillaeg import PlanFejl
from private_io import check_private_path, write_private_replace
from tillaeg_dato import er_kun_dato
from validate import _KIRKEDAG_BEVAEGELIGE, _KIRKEDAG_FASTE, _SOENDAG_EFTER_LOOSE_RE, derive_date_info

LEVERANCER = ("L2", "L3")
#: Planens slags, programmet kan skrive. Alt andet stopper.
SLAGS = ("titel", "tilnavn", "dekoration", "floruit", "dåb", "begravelse", "vielse")
MED_STED = ("dåb", "begravelse", "vielse")
UDFALD = {"NY": "nyt", "BEKRAEFTER": "paastand"}
#: Kun uden en kopi; ellers siger forslagsfilens regler det.
FLERE = ("titel", "erhverv", "tilnavn", "dekoration")
TEKST_DATO = ("person.floruit", "person.baptism", "person.burial")
DATO_RAA = ("person.birth", "person.death")
#: Titlerne, siden sætter øverst (private.person_visnings_fakt).
ADEL = {"greve", "grevinde", "komtesse", "comtesse", "lensgreve", "lensgrevinde", "baron", "baronesse", "friherre", "friherreinde", "rigsgreve", "rigsgrevinde"}

MAANEDER = {"jan": 1, "januar": 1, "feb": 2, "febr": 2, "februar": 2, "mar": 3, "marts": 3, "apr": 4, "april": 4, "maj": 5, "jun": 6, "juni": 6, "jul": 7, "juli": 7,
            "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9, "okt": 10, "oktober": 10, "nov": 11, "november": 11, "dec": 12, "december": 12}
DAG_MAANED = re.compile(r"(?<!\d)(\d{1,2})\.\s*(" + "|".join(sorted(MAANEDER, key=len, reverse=True)) + r")\b", re.I)
AARSTAL = re.compile(r"(?<!\d)(1\d{3}|20\d{2})(?!\d)")
#: Et årstal lige efter en dag (»5. maj 1601«) er dagens eget; ellers gælder det nærmeste foran (»1401 (30. juni)«).
EGET_AARSTAL = re.compile(r"\.?\s*(1\d{3}|20\d{2})(?!\d)")
KORT_TAL = re.compile(r"(?<!\d)\d{1,2}(?!\d)")
MAANED_ALENE = re.compile(r"\b(?:" + "|".join(sorted(MAANEDER, key=len, reverse=True)) + r")\b", re.I)
AARHUNDREDE = re.compile(r"\d{2,4}\s*[-'’´`]?\s*(?:erne|tallet)\b|århundred|aarhundred|\bårh\b", re.I)
#: Mærkedage: datolæserens egne (validate) og de former, den ikke kender. Ugedage alene er ikke mærkedage.
MAERKEDAGE = (*(m for m, _ in (*_KIRKEDAG_FASTE, *_KIRKEDAG_BEVAEGELIGE)), _SOENDAG_EFTER_LOOSE_RE,
              re.compile(r"\b(?!ons|tirs|tors)\w+s[- ]?dag(?:en)?\b|\b\w*misse\b|\bjul(?:en|edag|eaften)\b|\bnytår\w*|\badvent\b"))
#: Ord om en hændelse. Står en anden hændelses ord ved datoen, kan den være den andens.
HAENDELSER = {slags: re.compile(udtryk, re.I) for slags, udtryk in (
    ("dåb", r"døbt\b|\bdåb"), ("begravelse", r"\bbegr|\bbisat\b|\bjordet\b"), ("vielse", r"\bgift\b|\bg\.|\bviet\b|\bbryllup|\btrolov|⚭|∞"),
    ("skilsmisse", r"\bskilt\b|\bskilsmisse"), ("fødsel", r"\bfødt\b|\bfødsel|\bf\.(?=\s*\d)|\*"),
    ("død", r"\bdød(?:e|s\w*|fødte?)?\b|†|\bfaldet\b|\bfaldt\b|\bdruknet\b"),
    ("bygning", r"\bopført|\bbygget\b|\bopbygget\b|\bombygget\b|\bgrundlagt\b|\bnedrevet\b|\bnedbrudt\b"))}
#: En nægtelse vender datoens mening (»nævnes ikke efter 1402«); datolæseren ser kun »efter 1402«.
NAEGTELSE = re.compile(r"\b(?:ikke|icke|ej|aldrig|næppe|hverken)\b", re.I)
NAEGTET_DATO = re.compile(NAEGTELSE.pattern + r".*?(?:\d|\bs\.\s*(?:aa|[åamd])\.)", re.I | re.S)
#: Det, der må stå mellem to årstal, når de er ét spænd eller en opremsning.
MELLEM_AAR = re.compile(r"(?:[\s,.()\[\]/–—&-]|\b(?:og|til|indtil|samt|eller|senest|sidst|siden|den|ca|o)\b)*", re.I)
#: »1701-05« og »1701/02«: to årstal. Et årti eller et århundrede: alle dets år.
KORT_AARSTAL = re.compile(r"(?<!\d)(\d{4})\s*[-–—/]\s*(\d{1,2})(?!\d)")
AARTI = re.compile(r"(?<!\d)(\d{4})\s*[-'’´`]?\s*(?:erne|tallet)\b", re.I)
#: Ordene peger på en dato, der står et andet sted i posten.
HENVISNING = re.compile(r"\bs\.\s*(?:aa|[åamd])\b|\bsamme (?:dag|dato|år|aar|måned|maaned)\b|\b(?:året|aaret|dagen|måneden|maaneden) (?:efter|før|derpå|derefter|forud)\b|\bnæste (?:år|aar|dag)\b", re.I)

AFGOERELSER, AFGOERELSE_FORMAT = "afgoerelser.json", "faktatillaeg-afgoerelser-v1"
AFGOERELSE_FELTER = {"format", "ark_sha256", "godkendt_plan_sha256", "besluttet_af", "grund"}
#: {liste i svarfilen: (kortets art, kortets indhold, som svaret gentager)}
SVARLISTER = {"titler": ("titel", {"noegle", "person_id", "ny", "vist_nu"}), "datoer": ("dato", {"noegle", "person_id", "slags", "tekst"})}
SVARLISTER_L3 = {"citater": ("citat", {"noegle", "nr", "person_id", "tekst", "udsnit", "ord"}),
                 "steder": ("sted_i_teksten", {"noegle", "nr", "person_id", "felt", "tekst", "laest", "muligheder"})}


def krav(ok: bool, kode: str) -> None:
    if not ok:
        raise PlanFejl(kode)


def raekkefoelge(noegler: list) -> list:
    """Den rækkefølge, faktummerne oprettes i: pakken deler efter nøglen i manifester, og et manifest sorterer efter en sum af nøglen."""
    n, pr = sorted(noegler), tillaeg_pakke.ELEMENTER_PR_MANIFEST
    return [x for i in range(0, len(n), pr) for x in sorted(n[i:i + pr], key=lambda x: bim.deterministisk_noegle_tekst("tillaeg", {"trin": "faktum", "noegle": x}))]


def _laes_json(mappe: Path, navn: str, kode: str):
    return faktatillaeg._json(fb._laes(mappe, navn), kode)


def laes_godkendt(godkendt: Path) -> "tuple[dict, dict, dict, str, str]":
    """(plan, udtræk, udsnit, arkets sum, planens sum), når filerne stadig er dem, svaret blev givet på."""
    kode = "FAKTATILLAEG_ARK_GODKENDELSE"
    svar = _laes_json(godkendt, "godkendelse.json", kode)
    raa_plan, plan, _, udtraek = fb._laes_plan(godkendt)
    ark_sha, plan_sha, raa_udsnit = fb._sha(fb._laes(godkendt, "ark.html")), fb._sha(raa_plan), fb._laes(godkendt, "udsnit.json")
    krav(isinstance(svar, dict) and (svar.get("ark_sha256"), svar.get("plan_sha256"), svar.get("grundlag"), svar.get("svar"))
         == (ark_sha, plan_sha, plan["grundlag"], fb.SVAR_I_ORDEN) and fb._sha(raa_udsnit) == plan["grundlag"].get("udsnit_sha256"), kode)
    return plan, udtraek, faktatillaeg._json(raa_udsnit, kode), ark_sha, plan_sha


def laes_kopi(mappe: Path, ark_sha: str, plan_sha: str, leverance: str) -> "tuple[dict, dict, dict, dict]":
    """(plan, udtræk, binding, forslag) fra kopien, når bindingen hører til netop dem og det godkendte ark."""
    raa_plan, plan, raa_udtraek, udtraek = fb._laes_plan(mappe)
    b = _laes_json(mappe, "binding-" + leverance + ".json", "FAKTATILLAEG_ARK_BINDING")
    ventet = {"format": fb.FORMAT, "leverance": leverance, "ark_sha256": ark_sha, "godkendt_plan_sha256": plan_sha, "plan_sha256": fb._sha(raa_plan),
              "udtraek_sha256": fb._sha(raa_udtraek), "import_key": udtraek["import_key"], "p_maal": fb.find_maal(udtraek, plan, leverance)}
    krav(isinstance(b, dict) and all(b.get(k) == v for k, v in ventet.items()) and isinstance(b.get("tilstand"), dict), "FAKTATILLAEG_ARK_BINDING")
    return plan, udtraek, b, _laes_json(mappe, "forslag.json", "FAKTATILLAEG_ARK_FORSLAG")


def _om_en_anden(svar: object) -> bool:
    if isinstance(svar, dict):
        return svar.get("grund") == "om_en_anden" or any(_om_en_anden(v) for v in svar.values())
    return isinstance(svar, list) and any(_om_en_anden(v) for v in svar)


def _daekker(tekst: str, d: dict, kun: "set | None" = None) -> bool:
    """Ligger hvert årstal og hver dag i teksten inden for grænserne? Læseren tager fx kun den første af to dage. Et kort tal uden for en forstået dag (»s.m.«,
    »3.-5. maj«, »4/11«, »1401-17«) kan være en dag eller et år, ingen har prøvet, og så dækker de ikke. Med `kun` prøves kun de årstal og deres dage."""
    fra, til = d["date_min"], d["date_max"]
    aar = [(m.start(), int(m[0])) for m in AARSTAL.finditer(tekst)]
    if KORT_TAL.search(DAG_MAANED.sub(" ", tekst)) or any(fra and a < int(fra[:4]) or til and a > int(til[:4]) for _, a in aar if kun is None or a in kun):
        return False
    for m in DAG_MAANED.finditer(tekst):
        if not aar:
            return False
        eget = EGET_AARSTAL.match(tekst, m.end())
        det = int(eget[1]) if eget else next((a for p, a in reversed(aar) if p < m.start()), aar[0][1])
        if kun is not None and det not in kun:
            continue
        dag = f"{det:04d}-{MAANEDER[m[2].lower()]:02d}-{int(m[1]):02d}"
        if fra and dag < fra or til and dag > til:
            return False
    return True


def _datofelter(tekst: str) -> dict:
    l = derive_date_info(tekst)
    return {"date_min": l["date_min"], "date_max": l["date_max"], "date_qualifier": l["qualifier"], "date_certainty": l["certainty"]}


def _usikker(tekst: str, slags: str) -> bool:
    """Kan teksten læses til grænser, der ser sikre ud, men ikke er det? En nægtelse, en måned uden dag, et århundrede, en mærkedag eller ord om en anden
    hændelse eller om bygningen."""
    t = tekst.lower()
    return bool(NAEGTELSE.search(t) or MAANED_ALENE.search(DAG_MAANED.sub(" ", t)) or AARHUNDREDE.search(t) or any(m.search(t) for m in MAERKEDAGE)
                or any(m.search(t) for navn, m in HAENDELSER.items() if navn != slags))


def _fremmed_aar(tekst: str) -> bool:
    """Står der to årstal, som ikke er ét spænd eller en opremsning i stigende orden? Så hører det ene måske til noget andet (»begr. 1601 i Kirken, opført 1590«)."""
    t = DAG_MAANED.sub(" ", tekst)
    aar = list(AARSTAL.finditer(t))
    return any(a[0] != b[0] and (a[0] > b[0] or not MELLEM_AAR.fullmatch(t, a.end(), b.start())) for a, b in zip(aar, aar[1:]))


def _staar_i_ordene(laest: str, tekst: str) -> "bool | None":
    """Passer den læste værdi til ordene? True: hvert årstal og hver dag i den står der. False: ordene siger selv noget andet. None: ordene siger det ikke (»25. s.m.«,
    hvor året står før i posten), eller det kan ikke afgøres; den er læst af sammenhængen."""
    dage = lambda t: {(int(m[1]), MAANEDER[m[2].lower()]) for m in DAG_MAANED.finditer(t)}
    aar = lambda t: {int(m[0]) for m in AARSTAL.finditer(t)}
    egne = aar(tekst) | {int(m[1][:4 - len(m[2])] + m[2]) for m in KORT_AARSTAL.finditer(tekst)}
    tiaar = [(int(m[1]), int(m[1]) + (9 if int(m[1]) % 100 else 99)) for m in AARTI.finditer(tekst)]
    nye_aar = {a for a in aar(laest) - egne if not any(fra <= a <= til for fra, til in tiaar)}
    nye_dage = dage(laest) - dage(tekst)
    if not nye_aar and not nye_dage:
        return True
    if HENVISNING.search(tekst):
        return None
    # Et løst tal kan være et forkortet årstal (»1401, 03 og 05«) eller en dag i en form, reglen ikke kender (»4/11«).
    loese = {int(x) for x in KORT_TAL.findall(DAG_MAANED.sub(" ", tekst))}
    if egne and any(a % 100 not in loese for a in nye_aar) or dage(tekst) and any(d not in loese for d, _ in nye_dage):
        return False
    return None


def _laest_dato(tekst: str, r: dict, slags: str) -> "tuple[dict | None, str | None, bool]":
    """(grænserne, den tekst de er læst af, om den er læst af sammenhængen): den læste værdi i udsnit.json går forud, så udsnittet, ellers hele teksten.
    (None, None, False): datoen skal på et kort. Uden en læst værdi giver også en usikker tekst et kort (_usikker). En nægtelse foran datoen gør det altid:
    den kan stå uden for udsnittet, og en læst værdi viser ikke, at nogen har set den."""
    laest, dele, kort = r.get("laest") or {}, r.get("dele") or {}, (None, None, False)
    navne = [k for k in ("dato", "periode") if k in laest]
    if len(navne) > 1 or NAEGTET_DATO.search(tekst) or not navne and _usikker(tekst, slags):
        return kort
    kilde = laest[navne[0]] if navne else tekst[slice(*dele["dato"])] if "dato" in dele else tekst
    d = _datofelter(kilde)
    passer = _staar_i_ordene(kilde, tekst) if navne else True
    # Også når udsnittet eller den læste værdi har valgt ét af to årstal: ingen har set valget. Dækker grænserne dem begge, er der intet valg.
    valgt = _fremmed_aar(tekst) and any(d["date_min"] and int(a) < int(d["date_min"][:4]) or d["date_max"] and int(a) > int(d["date_max"][:4]) for a in AARSTAL.findall(tekst))
    if (d["date_min"], d["date_max"]) == (None, None) or not _daekker(kilde, d) or _fremmed_aar(kilde) or valgt or passer is False:
        return kort
    return d, kilde, passer is None


def _norm(tekst: str) -> str:
    """Som private.binding_value_matches: NFC, uden hensyn til store og små bogstaver og yderste mellemrum."""
    return unicodedata.normalize("NFC", tekst).strip(" ").lower()


def _valgt(x: "dict | None") -> "str | None":
    return None if x is None else next((a["tekst"] for a in x["paastande"] if a["valgt"]), None)


def _rang(x: dict) -> tuple:
    """Sorteringen i private.person_visnings_fakt for en titel; ved lighed vinder det ældste faktum."""
    afklaret, tekst = x["konklusion"] == "afklaret", _valgt(x)
    return afklaret and tekst is not None, afklaret, (tekst or "").strip().lower() in ADEL


def titelkort(nye: list, udtraek: dict) -> list:
    """Nye titler, der bliver den øverst viste, når de oprettes i pakkens rækkefølge."""
    plads = {n: i for i, n in enumerate(raekkefoelge([o["noegle"] for o in nye]))}
    pr_person = defaultdict(list)
    for o in sorted((o for o in nye if o["slags"] == "titel" and o["udfald"] == "nyt"), key=lambda o: plads[o["noegle"]]):
        pr_person[o["person_id"]].append(o)
    kort = []
    for pid, titler in sorted(pr_person.items()):
        top = max((x for x in udtraek["fakta"] if x["subjekt"] == ["person", pid] and x["type"] == "titel"), key=lambda x: (_rang(x), -x["id"]), default=None)
        rang, vist = None if top is None else _rang(top), _valgt(top)
        for o in titler:
            ny = True, True, o["tekst"].strip().lower() in ADEL
            if rang is None or ny > rang:
                kort.append({"kort": "titel", "noegle": o["noegle"], "person_id": pid, "ny": o["tekst"], "vist_nu": vist})
                rang, vist = ny, o["tekst"]
    return kort


def dubletkort(nye: list) -> list:
    """Nye værdier af en slags med flere, som personen eller et alias har i forvejen, eller som arket selv har to gange."""
    ens = defaultdict(list)
    for o in nye:
        if o["flere"] and o["udfald"] == "nyt":
            ens[(min(o["gruppe"]), o["slags"], _norm(o["tekst"]))].append(o)
    return [{"kort": "dublet", "noegle": o["noegle"], "person_id": o["person_id"], "slags": slags, "tekst": o["tekst"]}
            for (_, slags, ord_), os_ in sorted(ens.items()) for o in os_ if len(os_) > 1 or ord_ in o["har"]]


def oplysning(r: dict, x: dict, udtraek: dict, regler: "dict | None") -> "tuple[dict, bool]":
    """Én skriv-række prøvet mod udtrækket fra kopien: (det, arket skal bruge, om datoen skal på et kort)."""
    slags, praedikat, tekst, pid, noegle = r["slags"], x["praedikat"], x["tekst"], x["person_id"], r["noegle"]
    krav(slags in SLAGS and r["kode"] in UDFALD and "delresultater" not in r and (r["sted_id"] is None or slags in MED_STED), "FAKTATILLAEG_ARK_UKENDT_SLAGS")
    uenig = "FAKTATILLAEG_ARK_KOPI_UENIG"
    person = next((p for p in udtraek["personer"] if p["id"] == pid), None)
    krav(person is not None and isinstance(tekst, str), uenig)
    gruppe = set(person["gruppe"]) | {pid}
    krav(r["sted_id"] is None or any(s["id"] == r["sted_id"] for s in udtraek["steder"]), uenig)
    o = {"noegle": noegle, "slags": slags, "praedikat": praedikat, "tekst": tekst, "person_id": pid, "gruppe": gruppe, "udfald": UDFALD[r["kode"]], "sted_id": r["sted_id"]}
    art, maal = r["maal"]
    if slags == "vielse":
        partnere = {p["id"] for f in udtraek["familier"] if f["id"] == maal for p in f["partnere"]}
        andre = partnere - gruppe
        krav(art == "family" and o["udfald"] == "nyt" and partnere & gruppe and len(andre) == 1, uenig)
        o |= {"family_id": maal, "anden": andre.pop(), "dato": None, "flere": False}
        if "dato" in (r.get("laest") or {}):
            return o, True
        if "dato" in (r.get("dele") or {}):
            fra, til = r["dele"]["dato"]
            # En nægtelse lige foran udsnittet (»g. ikke før 1625«) hører til datoen; i et andet led af sætningen gør den ikke.
            if not er_kun_dato(tekst[fra:til]) or _usikker(tekst[fra:til], slags) or NAEGTELSE.search(re.split(r"[,.;]\s", tekst[:fra])[-1]):
                return o, True
            o["dato"], o["laest_tekst"] = {"char_from": fra, "char_to": til, **_datofelter(tekst[fra:til])}, tekst[fra:til]
        return o, False
    krav(art == "person" and maal in gruppe, uenig)
    regel = regler[praedikat] if regler else {"tekst_dato": praedikat in TEKST_DATO, "dato": praedikat in DATO_RAA, "flere": slags in FLERE}
    findes = [f for f in udtraek["fakta"] if f["subjekt"][0] == "person" and f["subjekt"][1] in gruppe and f["type"] == slags]
    # Et nyt faktum af en slags, personen kun har ét af, har planens eget værn (tjek_daekning) allerede afvist.
    krav(o["udfald"] == "nyt" or any(f["id"] == r["findes"] for f in findes), uenig)
    o |= {"fact_id": r["findes"] if o["udfald"] == "paastand" else None, "flere": regel["flere"], "dato": None,
          "har": {_norm(a["tekst"]) for f in findes for a in f["paastande"] if a["tekst"] is not None}}
    if regel.get("tekst_dato"):
        o["dato"], o["laest_tekst"], sammenhaeng = _laest_dato(tekst, r, slags)
        if sammenhaeng:
            o["sammenhaeng"] = r.get("afgjort")
        return o, o["dato"] is None
    if regel["dato"]:
        o["dato"], o["laest_tekst"] = _datofelter(tekst), tekst
    return o, False


def _svarnoegle(art: str, k: dict) -> tuple:
    """(art, nøgle) i L2; (art, nøgle, nr, felt) i L3, hvor samme forhold kan have flere kort."""
    return (art, k["noegle"], k["nr"], k.get("felt")) if "nr" in k else (art, k["noegle"])


def laes_afgoerelser(mappe: Path, ark_sha: str, plan_sha: str, svarlister: dict = SVARLISTER) -> "tuple[dict | None, str | None]":
    """(svarfilen, dens sum) eller (None, None), når der ikke er nogen."""
    if not check_private_path(mappe / AFGOERELSER, mappe).exists():
        return None, None
    form, felt = "FAKTATILLAEG_ARK_AFGOERELSE_FORM", "FAKTATILLAEG_ARK_AFGOERELSE_FELT"
    raa = fb._laes(mappe, AFGOERELSER)
    a = faktatillaeg._json(raa, form)
    krav(isinstance(a, dict), form)
    if svarlister is SVARLISTER_L3:   # en liste uden svar kan udelades
        a = {**{liste: [] for liste in svarlister}, **a}
    krav(set(a) == AFGOERELSE_FELTER | set(svarlister), felt)
    krav(a["format"] == AFGOERELSE_FORMAT and all(isinstance(a[k], str) and a[k].strip() for k in ("besluttet_af", "grund"))
         and all(isinstance(a[k], list) and all(isinstance(s, dict) for s in a[k]) for k in svarlister), form)
    krav((a["ark_sha256"], a["godkendt_plan_sha256"]) == (ark_sha, plan_sha), "FAKTATILLAEG_ARK_AFGOERELSE_SUM")
    svar = [(felter, s) for liste, (_, felter) in svarlister.items() for s in a[liste]]
    krav(all(set(s) == felter | {"svar"} for felter, s in svar), felt)
    krav(all(isinstance(s["noegle"], str) for _, s in svar), form)
    krav(all(type(s.get("nr", 0)) is int and isinstance(s.get("felt", ""), str) for _, s in svar), form)
    # L2's lister har intet »nr«; der må en nøgle kun besvares én gang på tværs af listerne.
    dobbelt = len(svar) - len({("muligheder" in felter, "udsnit" in felter, s["noegle"], s.get("nr"), s.get("felt")) for felter, s in svar})
    krav(not dobbelt, f"FAKTATILLAEG_ARK_AFGOERELSE_DOBBELT:{dobbelt}")
    return a, fb._sha(raa)


def _ordret(raekke: dict, uden: str) -> str:
    return json.dumps({k: v for k, v in raekke.items() if k != uden}, sort_keys=True)


def _svar_daekker(tekst: str, dato: dict) -> bool:
    """Dækker svaret teksten? Hører et af årstallene måske til noget andet, skal svarets egne år stå i teksten, og kun de prøves. Har teksten intet årstal, men peger
    på et (»ikke før 25. s.m.«), kan kun dagen og måneden prøves: de skal være en af svarets grænser."""
    graenser = [dato[k] for k in ("date_min", "date_max") if dato[k]]
    egne = {int(a) for a in AARSTAL.findall(tekst)}
    if not egne and HENVISNING.search(tekst):
        md = {(MAANEDER[m[2].lower()], int(m[1])) for m in DAG_MAANED.finditer(tekst)}
        return (md <= {(int(g[5:7]), int(g[8:])) for g in graenser}
                and {int(x) for x in KORT_TAL.findall(DAG_MAANED.sub(" ", tekst))} <= {int(g[8:]) for g in graenser})
    if not _fremmed_aar(tekst):
        return _daekker(tekst, dato)
    valgt = {int(g[:4]) for g in graenser}
    return valgt <= egne and _daekker(tekst, dato, valgt)


def _svaret_dato(kort: dict, dato: object) -> None:
    """Et svar på et datokort: gyldigt efter pakkens egen regel, og det dækker teksten (_svar_daekker)."""
    kode = "FAKTATILLAEG_ARK_AFGOERELSE_DATO"
    krav(kort["slags"] != "vielse", "FAKTATILLAEG_ARK_AFGOERELSE_VIELSE")
    krav(isinstance(dato, dict) and set(dato) == tillaeg_pakke.DATO_NOEGLER, kode)
    try:
        tillaeg_pakke._tekstdato(kort["noegle"], kort["tekst"], dato, kort["slags"])
    except Exception as fejl:
        raise PlanFejl(kode) from fejl
    krav(_svar_daekker(kort["tekst"], dato), "FAKTATILLAEG_ARK_AFGOERELSE_DAEKKER")


def brug_svar(kort: list, afgoerelser: dict, svarlister: dict = SVARLISTER) -> dict:
    """{(art, nøgle): svaret} for de kort, svarfilen besvarer. Et svar gælder kun, når det gentager kortet, som det regnes nu, ord for ord."""
    pr_kort = {_svarnoegle(k["kort"], k): k for k in kort}
    par = [(pr_kort.get(_svarnoegle(art, s)), s) for liste, (art, _) in svarlister.items() for s in afgoerelser[liste]]
    uden = sum(k is None for k, _ in par)
    krav(not uden, f"FAKTATILLAEG_ARK_AFGOERELSE_UDEN_KORT:{uden}")
    andet = sum(_ordret(k, "kort") != _ordret(s, "svar") for k, s in par)
    krav(not andet, f"FAKTATILLAEG_ARK_AFGOERELSE_ANDET_KORT:{andet}")
    forkerte = sum(k["kort"] == "titel" and s["svar"] != "vis" for k, s in par)
    krav(not forkerte, f"FAKTATILLAEG_ARK_AFGOERELSE_SVAR:{forkerte}")
    for k, s in par:
        if k["kort"] == "dato":
            _svaret_dato(k, s["svar"])
        if k["kort"] == "sted_i_teksten":
            valg = s["svar"]
            krav(isinstance(valg, dict) and all(type(v) is int for v in valg.values()) and valg in k["muligheder"], "FAKTATILLAEG_ARK_AFGOERELSE_STED")
    return {_svarnoegle(k["kort"], k): s["svar"] for k, s in par}


def vielsesbeviser(vielser: list, forslag: dict, data: dict, personer: dict) -> dict:
    """{nøgle: bevis}. De parter, bevisets form kræver på personlisten, føjes til `personer`. Grundlagets binding går forud for en persona alene."""
    beviser = {}
    for o in vielser:
        egen, anden = o["person_id"], o["anden"]
        bindinger = [(b["promotion_id"], p) for b in sorted(data["bindinger"], key=lambda b: b["promotion_id"])
                     if b["family_id"] == o["family_id"] and egen in [p["person_id"] for p in b["parter"]] for p in b["parter"] if p["person_id"] == anden]
        valgt = next(((i, p) for i, p in bindinger if personer.get(anden, p["persona_key"]) == p["persona_key"]), None)
        if valgt:
            personer[anden] = valgt[1]["persona_key"]
            beviser[o["noegle"]] = {"art": "familiebinding", "promotion_id": valgt[0], "persona_id": valgt[1]["persona_id"]}
            continue
        persona = next((p for p in sorted(data["personaer"], key=lambda p: p["persona_key"])
                        if p["person_id"] == anden and p["persona_id"] != forslag[o["noegle"]]["persona_id"]), None)
        krav(persona is not None, "FAKTATILLAEG_ARK_BEVIS")
        beviser[o["noegle"]] = {"art": "persona", "persona_id": persona["persona_id"]}
    return beviser


def byg_ark(oplysninger: list, dispositioner: list, binding: dict, data: dict, ark_sha: str, afgoerelser_sha: "str | None", nye_maal: list = ()) -> dict:
    forslag = {f["noegle"]: f for f in data["forslag"]}
    vielser = [o for o in oplysninger if o["slags"] == "vielse"]
    personer = {}
    # Serveren slår ja'et til en titel op på forslagets egen persona, så den går forud for vielsernes bindinger.
    for o in oplysninger:
        if o.get("ja"):
            noegle = forslag[o["noegle"]]["persona_key"]
            krav(personer.setdefault(o["person_id"], noegle) == noegle, "FAKTATILLAEG_ARK_TITEL_PERSONA")
    beviser = vielsesbeviser(vielser, forslag, data, personer)
    for o in oplysninger:
        personer.setdefault(o["person_id"], forslag[o["noegle"]]["persona_key"])
    imp = data["import"]
    return {"schema_version": tillaeg_pakke.ARK_VERSION, "import_id": imp["id"], "import_key": imp["import_key"], "maal": binding["p_maal"],
            "tilstand": binding["tilstand"], "afgoerelse_sha256": ark_sha,
            "vielser_i_kilden": sum(f["praedikat"] == "event.marriage" for f in forslag.values()) if "event.marriage" in imp["praedikater"] else None,
            "personer": sorted(({"persona_key": k, "person_id": p} for p, k in personer.items()), key=lambda p: p["persona_key"]),
            "dispositioner": dispositioner, **({} if afgoerelser_sha is None else {"afgoerelser_sha256": afgoerelser_sha}),
            # Ja kun fra et bundet svar på titlens eget kort; uden svaret stopper kortet, før arket skrives.
            "fakta": [{"noegle": o["noegle"], "person_id": o["person_id"], "udfald": o["udfald"], "fact_id": o["fact_id"], "maa_aendre_visning": o["ja"], "dato": o["dato"],
                       **({} if o["sted_id"] is None else {"sted_id": o["sted_id"]})} for o in oplysninger if o["slags"] not in ("vielse", "forhold")],
            **({"forhold": [{k: o[k] for k in ("noegle", "person_id", "forhold")} for o in oplysninger if o["slags"] == "forhold"]}
               if any(o["slags"] == "forhold" for o in oplysninger) else {}),
            **({"nye_maal": [{"art": m["art"], "navn": m["navn"]} for m in sorted(nye_maal, key=lambda m: m["noegle"])]} if nye_maal else {}),
            "vielser": [{"noegle": o["noegle"], "family_id": o["family_id"], "sted_id": o["sted_id"], "bevis": beviser[o["noegle"]], "dato": o["dato"]} for o in vielser]}


def _regel_navn(o: dict) -> str:
    af_teksten = o["slags"] == "vielse" or _datofelter(o["tekst"]) == o["dato"]
    return tillaeg_pakke.DATOREGEL if af_teksten else tillaeg_pakke.DATOREGEL_SAMMENHAENG


def datolinjer(oplysninger: list, kun_sammenhaeng: bool = False) -> str:
    """datoer.json: en liste med én linje pr. dateret oplysning. datoer-sammenhaeng.json: kun dem, der er læst af sammenhængen, med svarets grund."""
    linjer = [json.dumps({"noegle": o["noegle"], "slags": o["slags"], "tekst": o["tekst"], "laest_tekst": o["laest_tekst"], "date_min": o["dato"]["date_min"],
                          "date_max": o["dato"]["date_max"], "kvalifikator": o["dato"]["date_qualifier"], "sikkerhed": o["dato"]["date_certainty"],
                          "regel": _regel_navn(o), **({"hvorfor": o["sammenhaeng"]} if kun_sammenhaeng else {})}, ensure_ascii=False)
              for o in sorted(oplysninger, key=lambda o: (o["slags"], o["noegle"])) if o["dato"] is not None and ("sammenhaeng" in o or not kun_sammenhaeng)]
    return "[\n" + "".join(f"{x},\n" for x in linjer[:-1]) + "".join(f"{x}\n" for x in linjer[-1:]) + "]\n"


def _skriv_ark(ud_ark: Path, oplysninger: list, grunde: dict, binding: dict, data: dict, ark_sha: str, afgoerelser_sha: "str | None", nye_maal: list = ()) -> str:
    """Skriver ark.json og giver dets sum."""
    dispositioner = sorted(({"noegle": f"{f['noegle']}#{f['value_sha256']}", "praedikat": f["praedikat"], "grund": grunde[f["noegle"]]}
                            for f in data["forslag"] if f["noegle"] in grunde), key=lambda d: d["noegle"])
    tekst = json.dumps(byg_ark(oplysninger, dispositioner, binding, data, ark_sha, afgoerelser_sha, nye_maal), ensure_ascii=False, indent=1, sort_keys=True) + "\n"
    tillaeg_pakke.byg(tekst.encode(), data)   # pakkens egne stopregler, før arket ligger der
    write_private_replace(ud_ark, tekst)
    return fb._sha(tekst.encode())


def _json_fil(v: object) -> str:
    return json.dumps(v, ensure_ascii=False, indent=1, sort_keys=True) + "\n"


def _l3(ud: dict, mappe: Path, plan: dict, skrives: list, forslag: dict, grunde: dict, uden_grund: int, binding, data, ark_sha: str, plan_sha: str, psql) -> "tuple[dict, list]":
    """L3's halvdel af koer(): (rapport, kort). Uden kort og konflikter er ark.json skrevet."""
    nye_maal, hvor = ff.nye_maal(plan)
    raekker = [ff.raekke(r, forslag[r["noegle"]], hvor) for r in skrives]
    oplysninger, alle, konflikter = [o for o, _, _ in raekker], [k for _, kort, _ in raekker for k in kort], [k for _, _, x in raekker for k in x]
    afgoerelser, afgoerelser_sha = laes_afgoerelser(mappe, ark_sha, plan_sha, SVARLISTER_L3)
    svar = {} if afgoerelser is None else brug_svar(alle, afgoerelser, SVARLISTER_L3)
    pr_noegle = {o["noegle"]: o for o in oplysninger}
    for (art, noegle, nr, navn), s in svar.items():
        if art == "citat":
            ff.brug_citat(pr_noegle[noegle], nr, s)
        else:
            pr_noegle[noegle]["forhold"][nr][navn] = s
    kort = [k for k in alle if _svarnoegle(k["kort"], k) not in svar]
    # Ordene i et udsnit, et menneske har udpeget, er tilladt; de følger med til forhold.json, så de kan ses.
    udpeget = {}
    for art, noegle, nr, _ in svar:
        o = pr_noegle[noegle]
        if art == "citat":
            c = o["forhold"][nr]["citat"]
            udpeget[(noegle, nr)] = ff.andre_personer(o["tekst"], (c["char_from"], c["char_to"]), o["alle_dele"])
    linjer: list = []
    if data is not None:
        krav(all(o["praedikat"] in data.get("forholdsregler", {}) for o in oplysninger), "FAKTATILLAEG_ARK_FORSLAG")
        fundne, linjer = ff.find_konflikter(psql or fb._lokal_kopi(), mappe, data, binding, nye_maal, oplysninger)
        konflikter += fundne
        linjer = [{**l, "andre_ord": udpeget[k]} if udpeget.get(k := (l.get("noegle"), l.get("nr"))) else l for l in linjer]
        write_private_replace(ud["konflikter.json"], _json_fil(konflikter))
        write_private_replace(ud["forhold.json"], _json_fil(linjer))
    med_sted = ff.godser_med_sted(plan)
    write_private_replace(ud["nye-godser-sted.json"], _json_fil(med_sted))
    forhold = [f for o in oplysninger for f in o["forhold"]]
    rapport = {"leverance": "L3", "uden_kopi": data is None, "antal": Counter(o["planens_slags"] for o in oplysninger), "i_alt": len(oplysninger), "forhold": len(forhold),
               "personer": len({o["person_id"] for o in oplysninger}), "dispositioner": Counter(grunde.values()), "dispositioner_i_alt": len(grunde), "uden_grund": uden_grund,
               "nye_godser": sum(m["art"] == "gods" for m in nye_maal), "nye_organisationer": sum(m["art"] == "organisation" for m in nye_maal),
               "nye_godser_med_sted": len(med_sted), "laeste_ord": {n: sum("tekst" in (f[n] or {}) for f in forhold) for n in ("rolle", "periode")},
               "uden_periode": sum(f["periode"] is None for f in forhold), "naevnt_som": sum(f["naevnt_som"] for f in forhold),
               "kort": Counter(k["kort"] for k in kort), "konflikter": Counter(k["konflikt"] for k in konflikter)}
    if afgoerelser is not None:
        rapport["besvaret"] = Counter(n[0] for n in svar)
    if kort:
        write_private_replace(ud["kort.json"], _json_fil(kort))
    elif data is not None and not konflikter:
        rapport["ark_json_sha256"] = _skriv_ark(ud["ark.json"], oplysninger, grunde, binding, data, ark_sha, afgoerelser_sha, nye_maal)
    return rapport, kort


def koer(godkendt: Path, mappe: Path, uden_kopi: bool, leverance: str = "L2", psql=None) -> "tuple[dict, list]":
    """(rapport, kort). Uden kort og med en kopi er ark.json skrevet."""
    navne = ("ark.json", "kort.json", *(("datoer.json", "datoer-sammenhaeng.json") if leverance == "L2" else ("konflikter.json", "forhold.json", "nye-godser-sted.json")))
    ud = {n: check_private_path(mappe / n, mappe) for n in navne}
    # Et gammelt ark eller en gammel datofil må aldrig blive liggende efter en kørsel, der stopper.
    for sti in ud.values():
        if sti.exists():
            write_private_replace(sti, fb.IKKE_FAERDIG)
    plan, udtraek, udsnit, ark_sha, plan_sha = laes_godkendt(godkendt)
    binding = data = None
    if not uden_kopi:
        godkendt_plan = udtraek, plan
        plan, udtraek, binding, data = laes_kopi(mappe, ark_sha, plan_sha, leverance)
        # Samme sammenligning som bindingsprogrammet: retter nogen kopiens plan og bindingens sum af den, er det ikke længere det godkendte.
        krav(all(plan["grundlag"].get(k) == godkendt_plan[1]["grundlag"].get(k) for k in ("import_key", "udsnit_sha256")), "FAKTATILLAEG_GRUNDLAG_AFVIGER")
        krav(not fb.forskelle(godkendt_plan, (udtraek, plan)), "FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN")

    raekker = {r["noegle"]: r for r in plan["raekker"]}
    egne = [r for r in plan["raekker"] if r["leverance"] == leverance]
    krav(not any(r["udfald"] == "kort" for r in egne), "FAKTATILLAEG_ARK_AABNE_KORT")
    skrives = sorted((r for r in egne if r["udfald"] == "skriv"), key=lambda r: r["noegle"])
    andens = sum(_om_en_anden(udsnit.get(r["noegle"])) for r in skrives)
    krav(not andens, f"FAKTATILLAEG_ARK_OM_EN_ANDEN:{andens}")
    set_fra_udtraek = {x["noegle"]: x for x in udtraek["forslag"]}

    if data is None:
        slags = {set_fra_udtraek[r["noegle"]]["praedikat"] for r in skrives}
        importens = {n: x["praedikat"] for n, x in set_fra_udtraek.items() if x["praedikat"] in slags}
    else:
        importens = {f["noegle"]: f["praedikat"] for f in data["forslag"]}
        for f in data["forslag"]:
            x = set_fra_udtraek.get(f["noegle"])
            vaerdi = f["value"] if isinstance(f["value"], str) else f["value"].get("raw")
            krav(x is not None and (f["version"], f["praedikat"], f["person_id"]) == (x["version"], x["praedikat"], x["person_id"])
                 and x["tekst"] in (None, vaerdi) and bim._sha(f["value"]) == f["value_sha256"], "FAKTATILLAEG_ARK_KOPI_UENIG")
    mangler = sum(r["noegle"] not in importens for r in skrives)
    krav(not mangler, "FAKTATILLAEG_ARK_ANTAL")

    regler = None if data is None else data["regler"]
    oplysninger, datokort = [], []
    for r in skrives if leverance == "L2" else ():
        o, til_menneske = oplysning(r, set_fra_udtraek[r["noegle"]], udtraek, regler)
        if til_menneske:
            datokort.append({"kort": "dato", "noegle": o["noegle"], "person_id": o["person_id"], "slags": o["slags"], "tekst": o["tekst"]})
        oplysninger.append(o)

    udeladt = sorted(set(importens) - {r["noegle"] for r in skrives})
    grunde = {n: raekker[n]["kode"] for n in udeladt
              if n in raekker and raekker[n]["udfald"] == "grund" and (data is None or raekker[n]["kode"] in data["grunde"])}
    uden_grund = len(udeladt) - len(grunde)
    krav(data is None or not uden_grund, f"FAKTATILLAEG_ARK_UDEN_GRUND:{uden_grund}")
    krav(len(skrives) + len(grunde) + uden_grund == len(importens), "FAKTATILLAEG_ARK_ANTAL")
    if leverance == "L3":
        return _l3(ud, mappe, plan, skrives, set_fra_udtraek, grunde, uden_grund, binding, data, ark_sha, plan_sha, psql)

    nye = [o for o in oplysninger if o["slags"] != "vielse"]
    alle = [*titelkort(nye, udtraek), *dubletkort(nye), *datokort]
    afgoerelser, afgoerelser_sha = laes_afgoerelser(mappe, ark_sha, plan_sha)
    svar = {} if afgoerelser is None else brug_svar(alle, afgoerelser)
    for o in nye:
        o["ja"] = ("titel", o["noegle"]) in svar
        if ("dato", o["noegle"]) in svar:
            o["dato"], o["laest_tekst"] = svar[("dato", o["noegle"])], o["tekst"]
    kort = [k for k in alle if (k["kort"], k["noegle"]) not in svar]
    titler = [k for k in kort if k["kort"] == "titel"]
    antal_kort = Counter(k["kort"] for k in kort)
    if titler:
        antal_kort["titel_personer"] = len({k["person_id"] for k in titler})
    dateret = {o["noegle"] for o in oplysninger if o["dato"] is not None} - {k["noegle"] for k in kort if k["kort"] == "dato"}
    rapport = {"uden_kopi": uden_kopi, "antal": Counter(o["slags"] for o in oplysninger), "i_alt": len(oplysninger),
               "dispositioner": Counter(grunde.values()), "uden_grund": uden_grund, "steder": sum(o["sted_id"] is not None for o in oplysninger),
               "datoer": Counter(_regel_navn(o) for o in oplysninger if o["noegle"] in dateret), "kort": antal_kort,
               "laest_af_sammenhaengen": sum("sammenhaeng" in o for o in oplysninger),
               "vielser_uden_dato": sum(o["slags"] == "vielse" and o["dato"] is None for o in oplysninger)}
    if afgoerelser is not None:
        rapport |= {"besvaret": Counter(art for art, _ in svar)}   # besluttet_af står i svarfilen og skrives ikke på skærmen
    write_private_replace(ud["datoer.json"], datolinjer(oplysninger))
    write_private_replace(ud["datoer-sammenhaeng.json"], datolinjer(oplysninger, kun_sammenhaeng=True))
    if kort:
        write_private_replace(ud["kort.json"], _json_fil(kort))
    elif data is not None:
        _skriv_ark(ud["ark.json"], oplysninger, grunde, binding, data, ark_sha, afgoerelser_sha)
    return rapport, kort


def main(argv: "list[str] | None" = None, psql=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--godkendt", required=True, type=Path, help="privat mappe uden for git med det godkendte ark og svaret")
    parser.add_argument("--mappe", required=True, type=Path, help="privat mappe uden for git med kopiens udtræk, plan, binding og forslag")
    parser.add_argument("--uden-kopi", action="store_true", help="tæl og find kort af det godkendte udtræk; skriv intet ark")
    parser.add_argument("--leverance", default="L2", choices=LEVERANCER, help="L2: øvrige oplysninger; L3: godser og embeder")
    a = parser.parse_args(argv)
    try:
        rapport, kort = koer(a.godkendt, a.mappe, a.uden_kopi, a.leverance, psql)
    except OSError:
        print("FAKTATILLAEG_FIL_FEJL", file=sys.stderr)
        return 2
    except Exception as fejl:   # ingen traceback og ingen besked, der kan rumme indhold: kun en kode
        kode = str(getattr(fejl, "kode", fejl))
        print(kode if re.fullmatch(r"[A-Z][A-Z0-9_]+(:[0-9]+)?", kode) else "FAKTATILLAEG_INTERN_FEJL", file=sys.stderr)
        return 2
    print(json.dumps(rapport, ensure_ascii=False, indent=1, sort_keys=True))
    if kort:
        print(f"FAKTATILLAEG_ARK_KORT_UBESVARET:{len(kort)}" if "besvaret" in rapport else "FAKTATILLAEG_ARK_KORT", file=sys.stderr)
        return 2
    if rapport.get("konflikter"):
        print(f"FAKTATILLAEG_ARK_KONFLIKTER:{sum(rapport['konflikter'].values())}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

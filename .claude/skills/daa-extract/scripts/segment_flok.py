#!/usr/bin/env python3
"""Tør segmentering af en stamtavle i DAA's klassiske form, hvor numrene starter forfra i hver børneflok.

  segment_flok.py verificeret-samlet.txt [--ud poster.json] [--facit facit.json]

Input er den verificerede OCR-tekst med markeringer (`ocr_laesning_brief.md`): `#pdfside`, `#side`, `#hoved`,
`{sp:}`, `{spk:}`, `{k:}` og `**…**`.  En adresse er (linje, slægtled, flok, nr.); en flok med ét barn har intet
nummer (`U`), og et dubleret trykt nummer får et løbenummer (`2/2`).

Forælderleddet læses af bogens egen henvisning sidst i forælderens post (»Børn: Sjette Slægtled II«) og er samtidig
kontrollen: hver flok efter første slægtled skal have præcis én forælder.

Fail-closed: en linje, som reglerne ikke genkender, er ulæst, og CLI'en ender med exit 1.  En linje inde i en post, der
ligner begyndelsen på en ny post (et nummer eller en navnemarkering), kan reglerne ikke afgøre: den står i
`mulige_poststarter` og giver exit 1, til linjerne er læst igennem og låst i `--facit`.  Kendt grænse: ren prosa
efter den sidste post (fx en kildeliste uden overskrift) ligner postens egen tekst og opdages ikke.

Et dødskors kan høre til en anden, der nævnes i teksten.  Hvor korset er det eneste, der gør personen død (intet
fødselsår, eller et årstal efter grænsen), står posten i `kun_doedskors`; også den liste skal låses i `--facit`.

Stdout er kun antal, linjenumre og adresser, aldrig bogtekst; `--ud` skrives privat (0600).  Personer fra listen kan leve
i dag (invariant 8).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

from ordinals import ordinal_to_int
from private_io import write_private_replace

#: Født senest dette år regnes for død, når bogen ikke nævner en dødsdato (7b-spec'ens S5, aldersreglen).
FOEDT_GRAENSE = 1906

_MARKERING = re.compile(r"\{(?:sp|spk|k):([^{}]*)\}")
_START = re.compile(r"^\*\*Stam(?:tavle|række)\.\*\*$")
_LINJE = re.compile(r"^\*\*([A-Z])\.\*\*$")
_SLAEGTLED = re.compile(r"^(\w+) Slægtled\.$")
_FLOK = re.compile(r"^([IVX]+)\.$")
_AEGTESKAB = re.compile(r"^\{k:(af .*Ægteskab.*:)\}$")
_NUMMERERET = re.compile(r"^(\d{1,3})\. (?=\{spk?:|en (?:Datter|Søn)\b)")
_NAVN_FOERST = re.compile(r"^\{spk?:")
_HENVISNING = re.compile(
    r"(?<!\w)(?:Børn|Sønner|Døtre|Søn|Datter):(?:\s*(\w+) Slægtled\b(?:\s+([IVX]+)\b)?)?")
#: Herfra kan oplysningerne være en andens: vielse (også »g.m.«, »gift«, »viet«) eller en forældreparentes.
_ANDRE = re.compile(r"(?<!\w)(?:[Gg]ift\b|[Vv]iet\b|[Gg]\.(?=\s|m\.|\d))|\((?:F\.|Forældre)\s*:")
#: Fødselsåret står før første komma; »f. i Testby, 1704 Fændrik« har intet fødselsår, og »f. efter 1900« er ikke et år.
FOEDT = re.compile(r"(?<!\w)f\.(?!\s*(?:efter|ca\b|omkr))[^†;,]*?\b(1\d{3})\b")
#: Personens dødskors; »—†« er slutningen på et embede.
DOED = re.compile(r"(?<![—–-])†(?:[^;,†]*?\b(1\d{3})\b)?")
AAR = re.compile(r"\b(1\d{3})\b")
_LIGNER_POST = re.compile(r"^\s*(?:\d{1,3}\s*(?:[.,)—–-]|\{|$)|\{(?:spk?|k):)")
_KRYDSHENVISNING = re.compile(r"\b[Ss]e (?:videre )?S\. ?\d")


def ren(linje: str) -> str:
    """Linjen uden markeringer af skrifttype."""
    forrige = None
    while forrige != linje:
        forrige, linje = linje, _MARKERING.sub(r"\1", linje)
    return linje.replace("**", "")


def saml(linjer: list[str]) -> str:
    """Trykte linjer som løbende tekst; en orddeling samles kun før et lille bogstav."""
    ud = ""
    for linje in map(ren, linjer):
        if ud.endswith("-"):
            ud = ud[:-1] + linje if linje[:1].islower() else ud + linje
        else:
            ud = f"{ud} {linje}".strip()
    return ud


def uden_parenteser(tekst: str) -> tuple[str, bool]:
    """Teksten med parentesers indhold som mellemrum (samme længde), og om en parentes mangler sin slutning."""
    ud, dybde = [], 0
    for tegn in tekst:
        if tegn == "(":
            dybde += 1
        ud.append(" " if dybde else tegn)
        if tegn == ")" and dybde:
            dybde -= 1
    return "".join(ud), dybde > 0


def livsstatus(tekst: str) -> dict:
    """Hvad bogen siger om personens eget liv, læst uden parenteser og kun før vielse og forældre."""
    m = _ANDRE.search(tekst)
    egen, resten = (tekst[:m.start()], tekst[m.start():]) if m else (tekst, "")
    egen = uden_parenteser(egen)[0]
    f = FOEDT.search(egen)
    foedt = int(f.group(1)) if f else None
    if DOED.search(egen) or re.search(r"\bdødfødt\b", egen):
        status = "doed_i_bogen"
    elif foedt is None:
        status = "uden_eget_aarstal"
    else:
        status = "foedt_senest_graense" if foedt <= FOEDT_GRAENSE else "mulig_nulevende"
    seneste = foedt if foedt is not None else max(map(int, AAR.findall(egen)), default=FOEDT_GRAENSE + 1)
    return {"status": status, "foedt": foedt, "kun_doedskors": status == "doed_i_bogen" and seneste > FOEDT_GRAENSE,
            "kors_efter_vielse": "†" in resten,
            "bolig_i_bogen": bool(re.search(r"\[[^\]]+\]", tekst))}


def _navn(foerste: str) -> str:
    if re.match(r"en (?:Datter|Søn)\b", foerste):
        return " ".join(foerste.split()[:2]).rstrip(",.")
    dele = re.match(r"^(?:\{spk?:[^{}]*\}\s*)+", foerste)
    return " ".join(ren(dele.group(0)).split())


def _sider(linjer: list[str]) -> dict[int, str | None]:
    """PDF-side -> trykt sidetal; None er en side uden sidefod (en planche)."""
    sider, pdf = {}, None
    for linje in linjer:
        if linje.startswith("#pdfside "):
            pdf = int(linje.split()[1])
            sider[pdf] = None
        elif linje.startswith("#side "):
            sider[pdf] = linje[len("#side "):].strip() or None
    return sider


def segmenter(tekst: str) -> dict:
    linjer = tekst.splitlines()
    sider = _sider(linjer)
    poster: list[dict] = []
    ulaeste: list[int] = []
    pdf = linje = led = flok = aegteskab = post = None
    sidste_nr = 0
    i_stamtavle = i_overskrift = False
    indledning = kontekst = 0
    mulige: list[int] = []                              # ligner en post, men er læst som løbende tekst
    kryds: list[str] = []                               # henviser til en anden side: måske samme person to steder
    tom_flok: int | None = None                         # linjen med en flok, der endnu ingen poster har

    def ny(nr: int | None, i: int, indhold: str) -> dict:
        p = {"linje": linje, "slaegtled": led, "flok": flok, "nr": nr, "aegteskab": aegteskab,
             "navn": _navn(indhold), "linjenumre": [i, i], "pdfsider": [pdf], "_l": [indhold]}
        poster.append(p)
        return p

    def luk_flok() -> None:
        nonlocal tom_flok
        if tom_flok is not None:
            ulaeste.append(tom_flok)
        tom_flok = None

    for i, l in enumerate(linjer, 1):
        if l.startswith("#pdfside "):
            pdf = int(l.split()[1])
            continue
        if not l.strip():
            continue
        if sider.get(pdf) is None:                      # planche: billedtekst, aldrig en del af en post
            if l.startswith("#") or any(m.match(l) for m in (_START, _LINJE, _SLAEGTLED, _FLOK, _AEGTESKAB, _NUMMERERET)):
                ulaeste.append(i)                       # en tekstside, der mangler sin sidefod
            continue
        if l.startswith(("#hoved", "#side ")):
            continue
        if l.startswith("#"):                           # ukendt markering, fx `#note`
            ulaeste.append(i)
            continue
        if _START.match(l):
            luk_flok()
            i_stamtavle, linje, led, flok, aegteskab, post, i_overskrift = True, None, None, None, None, None, False
            continue
        if not i_stamtavle:
            indledning += 1
            continue
        if m := _LINJE.match(l):
            luk_flok()
            linje, led, flok, aegteskab, post, i_overskrift = m.group(1), None, None, None, None, False
            continue
        if m := _SLAEGTLED.match(l):
            luk_flok()
            led, flok, aegteskab, post, sidste_nr, i_overskrift = (
                ordinal_to_int(m.group(1)), None, None, None, 0, False)
            if led is None or linje is None:
                ulaeste.append(i)
            continue
        if m := _FLOK.match(l):
            luk_flok()
            tom_flok = i
            flok, aegteskab, post, sidste_nr, i_overskrift = m.group(1), None, None, 0, False
            if led is None:
                ulaeste.append(i)
            continue
        if l.startswith("**"):
            if led is None or (post is not None and not i_overskrift):
                ulaeste.append(i)
            i_overskrift = True
            continue
        if m := _AEGTESKAB.match(l):
            aegteskab, i_overskrift = m.group(1), False
            if led is None:
                ulaeste.append(i)
            continue
        if m := _NUMMERERET.match(l):
            nr, i_overskrift = int(m.group(1)), False
            if led is None or nr not in (sidste_nr, sidste_nr + 1) or nr == 0:
                ulaeste.append(i)
            sidste_nr, tom_flok = nr, None
            post = ny(nr, i, l[m.end():])
            continue
        if post is None and led is not None and _NAVN_FOERST.match(l):
            i_overskrift, tom_flok = False, None
            post = ny(None, i, l)
            continue
        if _LIGNER_POST.match(l):
            mulige.append(i)
        if post is not None:
            post["_l"].append(l)
            post["linjenumre"][1] = i
            if post["pdfsider"][-1] != pdf:
                post["pdfsider"].append(pdf)
        elif linje is not None and led is None:
            kontekst += 1                               # linjens egen betegnelse eller henvisning
            if _KRYDSHENVISNING.search(l):
                kryds.append(f"linje {linje}")
        else:
            ulaeste.append(i)
    luk_flok()
    _afslut(poster, sider)
    kryds += [p["adresse"] for p in poster if _KRYDSHENVISNING.search(p["tekst"])]
    rapport = _slaegtskab(poster)
    rapport.update(
        poster=len(poster), unummererede=sum(p["nr"] is None for p in poster),
        pr_linje=dict(sorted(Counter(str(p["linje"]) for p in poster).items())),
        floks=len({_flok(p) for p in poster}), indledningslinjer=indledning, kontekstlinjer=kontekst,
        ulaeste_linjer=len(ulaeste), mulige_poststarter=mulige, krydshenvisninger=kryds,
        planchesider=[s for s, trykt in sider.items() if trykt is None],
        kun_doedskors=[p["adresse"] for p in poster if p["liv"]["kun_doedskors"]],
        dubletter=[p["adresse"].rsplit("/", 1)[0] for p in poster if p["adresse"].endswith("/2")],
        livsstatus=dict(sorted(Counter(p["liv"]["status"] for p in poster).items())),
        kilde_sha256=hashlib.sha256(tekst.encode("utf-8")).hexdigest())
    return {"poster": poster, "ulaeste": ulaeste, "rapport": rapport}


def _flok(p: dict) -> tuple:
    return p["linje"], p["slaegtled"], p["flok"]


def _afslut(poster: list[dict], sider: dict[int, str | None]) -> None:
    set_foer: Counter = Counter()
    for p in poster:
        p["tekst"] = saml(p.pop("_l"))
        p["sider"] = [sider[s] for s in p["pdfsider"]]
        base = f"{p['linje']}.{p['slaegtled']}.{p['flok'] or '-'}.{p['nr'] or 'U'}"
        set_foer[base] += 1
        p["adresse"] = base if set_foer[base] == 1 else f"{base}/{set_foer[base]}"
        p["liv"] = livsstatus(p["tekst"])


def _slaegtskab(poster: list[dict]) -> dict:
    """Sæt `foraelder` efter bogens henvisninger og meld alt, der ikke går op."""
    floks = {_flok(p) for p in poster}
    peger: dict[tuple, list[str]] = {f: [] for f in floks}
    uden_flok = []
    for p in poster:
        for m in _HENVISNING.finditer(p["tekst"]):
            led = ordinal_to_int(m.group(1)) if m.group(1) else (p["slaegtled"] or 0) + 1
            maal = (p["linje"], led, m.group(2))
            if maal in peger and led == (p["slaegtled"] or 0) + 1:
                peger[maal].append(p["adresse"])
            else:
                uden_flok.append(p["adresse"])
    for p in poster:
        kandidater = peger[_flok(p)]
        p["foraelder"] = kandidater[0] if len(kandidater) == 1 else None
    return {"floks_uden_foraelder": sorted(f"{a}.{b}.{c or '-'}" for a, b, c in floks
                                            if b != 1 and len(peger[(a, b, c)]) != 1),
            "henvisninger_uden_flok": uden_flok}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("kilde", type=Path)
    ap.add_argument("--ud", type=Path, help="poster som JSON (persondata: kun i en gitignoreret mappe)")
    ap.add_argument("--facit", type=Path, help="låste tal; enhver forskel giver exit 1")
    a = ap.parse_args(argv)
    r = segmenter(a.kilde.read_text(encoding="utf-8"))
    print(json.dumps(r["rapport"], ensure_ascii=False, indent=1))
    if a.ud:
        write_private_replace(a.ud, json.dumps(r["poster"], ensure_ascii=False, indent=1) + "\n")
    fejl = len(r["ulaeste"]) + len(r["rapport"]["floks_uden_foraelder"]) + len(r["rapport"]["henvisninger_uden_flok"])
    if not r["poster"]:                                 # ingen genkendt begyndelse må ikke ligne et godt resultat
        print("INGEN_POSTER", file=sys.stderr)
        fejl += 1
    if fejl:
        print(f"STRUKTUR_ULAEST linjer={r['ulaeste']}", file=sys.stderr)
    for felt in ("mulige_poststarter", "kun_doedskors"):
        if r["rapport"][felt] and not a.facit:          # skal læses igennem og låses
            print(f"{felt.upper()} {r['rapport'][felt]}", file=sys.stderr)
            fejl += 1
    if a.facit:
        facit = json.loads(a.facit.read_text(encoding="utf-8"))
        afviger = sorted(k for k in facit.keys() | r["rapport"].keys() if facit.get(k) != r["rapport"].get(k))
        if afviger:
            print(f"FACIT_AFVIGER felter={afviger}", file=sys.stderr)
            fejl += 1
    return 1 if fejl else 0


if __name__ == "__main__":
    sys.exit(main())

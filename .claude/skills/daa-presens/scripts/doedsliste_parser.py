#!/usr/bin/env python3
"""Del årbøgernes dødslister op i poster, og giv samme person ét nummer på tværs af slægter og årbøger.

    doedsliste_parser.py 1997-99=<verificeret.txt> 2000-02=<verificeret.txt> … --ud doedslister.json

En post er »† dødsdato: navn, født navn, * fødselsdato« (ældre: »Død … f. …«) under en slægtsoverskrift med fed.  Forkortede
slægtsnavne (»A.-L.«) står, som de er trykt.  Datoer uden sikkert årstal har tomme grænser.  Stdout viser kun antal og steder.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from presens_parser import _MD, _navn, _uden_slutpunktum, afmarkér, laes_dato, saml  # noqa: E402
from presens_sammenlign import fold  # noqa: E402
from private_io import write_private_replace  # noqa: E402

_SLAEGT = re.compile(r"^\*\*([^*]+)\*\*(.*)$")
_GREN = re.compile(r"^[IVX]+ LIN[JI]E\b", re.I)
_START = re.compile(r"^(?:†|Død\b(?: den\b)?)\s*")
_DOED = re.compile(r"((?:\([^)]*\)\s*)?(?:o\.\s*)?(?:\.{2,}|\d{1,2}\.?(?!\d))?\s*(?:før\s+)?(?:[A-Za-z]{3,9}\.?\s*(?=\d{4}))?(?:\d{4})?)"
                   r"\s*[.:]*\s*(?=[^\d\s.:])")
_DAG = rf"\d{{1,2}}\.?\s*(?:(?:{_MD})\b\.?\s*)?\d{{4}}"
_FOEDT = re.compile(rf"[\s,]*(?:\*\s*|(?<=[\s,])f\.\s*(?=[\d.])|(?<=,)\s*(?={_DAG}))({_DAG}|\.{{2,}}\s*(?:\d{{4}})?|\d{{4}})", re.I)
_PIGENAVN = re.compile(r"(?:,|\s)\s*\(?(?:[Ff]ødt\.?|føst|f\.)(?:\s+(?=\S)|(?=[A-ZÆØÅ]))")
_STAND = re.compile(r"^((?:(?:Fru\b\.?|Frk\.|[Kk]ammerherreinde|[Kk]ammerherre|[Hh]ofjægermester),?\s+)+)")
_SKILT = re.compile(r"[\s,]*\bskilt(?:\s+\d{4})?\s*\.?$")


def dato(raa: str) -> dict:
    """Som `laes_dato`, men tåler listens »okt.2004«, »8. Juni 1984«, »... 1983« og »før 1968«."""
    raa = raa.strip()
    t = re.sub(r"^\([^)]*\)\s*", "", raa)
    t = re.sub(r"^\.{2,}\s*", "", t)
    foer = re.match(r"før\s+(\d{4})$", t)
    if foer:
        return {"raa": raa, "min": None, "max": f"{int(foer[1]) - 1}-12-31"}
    t = re.sub(rf"\b({_MD})\b\.?\s*(?=\d{{4}})", lambda m: m[1].lower() + ". ", t, flags=re.I)
    return {**laes_dato(t), "raa": raa}


def laes_post(ren: str, stil: str) -> dict | None:
    s = _START.match(ren)
    d = _DOED.match(ren, s.end())
    if not d:
        return None
    t, stil = ren[d.end():], stil[d.end():]
    f = _FOEDT.search(t)
    hale = t[f.end():] if f else ""
    navn = t[:f.start()] if f else t
    skilt = _SKILT.search(hale) or (None if f else _SKILT.search(navn))
    if skilt and f:
        hale = hale[:skilt.start()]
    elif skilt:
        navn = navn[:skilt.start()]
    stand = _STAND.match(navn)
    start = stand.end() if stand else 0
    p = _PIGENAVN.search(navn, start)
    slut = p.start() if p else len(navn)
    n = _navn(navn[start:slut], stil[start:slut])
    if not n["navn"] or not n["navn"][0].isupper():
        return None
    return {"doed": dato(d[1]), **{k: v for k, v in n.items() if v}, "stand": stand[1].strip() if stand else None,
            "foedenavn": _uden_slutpunktum(navn[p.end():].strip().removesuffix(")")) if p else None, "foedt": dato(f[1]) if f else None,
            "skilt": bool(skilt), "note": hale.strip(" .,") or None}


def parse(tekst: str, udgave: str) -> tuple[list[dict], list[int]]:
    """Poster og numrene på de tekstlinjer, der ikke kunne læses."""
    poster, ulaest, side, slaegt, gren, blok = [], [], None, None, None, []

    def luk() -> None:
        if blok:
            ren, stil = saml([afmarkér(x) for _, x, _ in blok])
            p = laes_post(ren, stil)
            if p and slaegt:
                poster.append({"udgave": udgave, "side": blok[0][2], "tekstlinje": blok[0][0], "slaegt": slaegt, "gren": gren,
                               "tekst": ren, **p})
            else:
                ulaest.append(blok[0][0])
            blok.clear()

    # blok er (linjenummer, tekst, side); saml() får kun teksten
    for nr, l in enumerate(tekst.splitlines(), 1):
        l = l.strip()
        if l.startswith("#pdfside "):
            side = int(l.split()[1])
        if not l or l.startswith("#"):
            continue
        o = _SLAEGT.match(l)
        if o:
            luk()
            navn, rest = o[1].strip(" .,:"), o[2].strip()
            if navn == "DØDSLISTE":
                continue
            slaegt, gren = navn, rest.strip(" .,:") or None
            m = re.search(r"(?:^|\s)(†.*)$", rest)
            if m:       # posten står på samme linje som slægtsnavnet
                gren = rest[:m.start()].strip(" .,:") or None
                blok.append((nr, m[1], side))
        elif _START.match(l):
            luk()
            blok.append((nr, l, side))
        elif blok and not _GREN.match(l):
            blok.append((nr, l, side))
        elif slaegt:
            luk()
            if gren or not _GREN.match(l):
                ulaest.append(nr)
            gren = l.strip(" .,:")
    luk()
    return poster, ulaest


def _navneled(p: dict) -> set[str]:
    return {x for x in fold(f"{p['navn']} {p.get('kaldenavn') or ''}").split() if len(x) > 2}


def _samme(a: dict, b: dict) -> bool:
    """Den enes kaldenavn (ellers fornavn) er blandt den andens navne, og dødsårene ligger højst to år fra hinanden."""
    def kald(p: dict) -> str:
        return fold(p.get("kaldenavn") or p["navn"]).split()[0]
    aar = [int(p["doed"]["min"][:4]) for p in (a, b) if p["doed"]["min"]]
    if len(aar) == 2 and abs(aar[0] - aar[1]) > 2:
        return False
    return kald(a) in _navneled(b) or kald(b) in _navneled(a)


def nummerer(poster: list[dict]) -> None:
    """Sæt `person` på hver post.  Uden fuld fødselsdato slås poster ikke sammen."""
    dage: dict[str, list[dict]] = {}
    naeste = 1
    for p in poster:
        f = p["foedt"]
        fuld = f and f["min"] and f["min"] == f["max"]
        ens = next((q for q in dage.get(f["min"], []) if _samme(p, q)), None) if fuld else None
        if ens:
            p["person"] = ens["person"]
        else:
            p["person"], naeste = naeste, naeste + 1
        if fuld:
            dage.setdefault(f["min"], []).append(p)


def afvigelser(poster: list[dict]) -> list[tuple[str, dict]]:
    ud, foerste = [], {}
    for p in poster:
        d, f = p["doed"], p["foedt"]
        for felt, x in (("DOEDSDATO_ULAEST", d), ("FOEDSELSDATO_ULAEST", f)):
            if x and re.search(r"\d", x["raa"]) and not (x["min"] or x["max"]):
                ud.append((felt, p))
        if f and f["min"] and d["max"] and d["max"] < f["min"]:
            ud.append(("DOED_FOER_FOEDT", p))
        q = foerste.setdefault(p["person"], p)
        a, b = q["doed"], d
        if a["min"] and b["min"] and (a["max"] < b["min"] or b["max"] < a["min"]):
            ud.append(("TO_DOEDSDATOER", p))
    return ud


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("lister", nargs="+", metavar="UDGAVE=FIL")
    ap.add_argument("--ud", type=Path, required=True)
    a = ap.parse_args(argv)
    alle, fejl = [], 0
    for x in a.lister:
        udgave, _, fil = x.partition("=")
        poster, ulaest = parse(Path(fil).read_text(encoding="utf-8"), udgave)
        alle += poster
        fejl += len(ulaest)
        print(f"{udgave} poster={len(poster)} slaegter={len({p['slaegt'] for p in poster})} ulaeste={len(ulaest)}")
        for n in ulaest:
            print(f"ULAEST {udgave} tekstlinje={n}")
    nummerer(alle)
    afv = afvigelser(alle)
    for kode, p in afv:
        print(f"AFVIGELSE {kode} {p['udgave']} side={p['side']} tekstlinje={p['tekstlinje']}")
    write_private_replace(a.ud, json.dumps(alle, ensure_ascii=False, indent=1) + "\n")
    print(f"I alt poster={len(alle)} personer={len({p['person'] for p in alle})} afvigelser={len(afv)}")
    return 1 if fejl else 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Sammenlign læsninger af samme side linje for linje (OCR-øvelsen, decisions 2026-12-02).

  ocr_sammenlign.py --arbejde D --vidner opus-hel,sonnet-hel [--abbyy] --sider 522-524 --ud R.json

Vidner:
  * modellæsninger i `D/laesning/<navn>/s<p>.txt` (diplomatisk transskription efter ocr_laesning_brief.md)
  * PDF'ens OCR-lag fra `D/abbyy/s<p>.linjer.json` (med --abbyy; vidnenavn `abbyy`) — linjeboksenes linjer, så
    hver række kan pege på et udsnit af scanningen

Sammenligningen er en **fejlfinder, ikke et facit**: den finder steder, hvor vidnerne er uenige, og klassificerer
dem.  Enighed beviser intet (to modeller kan begge »rette« et navn).  Rapporten indeholder bogtekst og skrives 0600;
scriptet printer kun antal.

Normalisering til sammenligning (`noegle`): markeringer fjernes (`{sp:…}`, `{spk:…}`, `{k:…}`, `**…**`, `⟨?…⟩`),
`#hoved`/`#side`/`#note`-præfikser fjernes, `#pdfside` udelades, hævede cifre foldes til almindelige, `’` til `'`, blødt
bindestreg ved linjeslut bliver `-`, og **alle mellemrum fjernes** — OCR-lagets spatiering (`H a n s`) og modellens
`{sp:Hans}` skal kunne mødes.  Mellemrumsfejl måles derfor ikke.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import unicodedata
from difflib import SequenceMatcher
from pathlib import Path

ABBYY = "abbyy"
_HAEVET = str.maketrans("⁰¹²³⁴⁵⁶⁷⁸⁹", "0123456789")
#: Typografisk og lige apostrof kan ikke skelnes i en 1-bit-scanning (pilot 2026-12-02); foldes.
_APOSTROF = str.maketrans("’‘", "''")
_MARK = re.compile(r"\{(?:sp|spk|k):([^{}]*)\}")
_TVIVL = re.compile(r"⟨\?([^⟩]*)⟩")
#: Mindste lighed (0-1), for at to linjer kan parres i justeringen.
PAR_TAERSKEL = 0.5


# ---------------------------------------------------------------- normalisering

def laes_vidne(tekst: str, abbyy: bool) -> list[str]:
    """Vidnets linjer i læserækkefølge; tomme linjer og `#pdfside` udelades, diplomatisk form bevares."""
    ud = []
    for linje in tekst.splitlines():
        s = linje.strip()
        if not s or s.startswith("#pdfside"):
            continue
        if abbyy:
            s = re.sub(r"\s+", " ", s)
        ud.append(s)
    return ud


def noegle(linje: str) -> str:
    """Sammenligningsform: uden markeringer, uden mellemrum."""
    s = unicodedata.normalize("NFC", linje)
    s = re.sub(r"^#(?:hoved|side|note)\s*", "", s)
    s = _MARK.sub(r"\1", s)
    s = _TVIVL.sub(r"\1", s)
    s = s.replace("⟨ulæseligt⟩", "�").replace("**", "")
    s = re.sub("­$", "-", s).replace("­", "")
    s = s.translate(_HAEVET).translate(_APOSTROF)
    return re.sub(r"\s+", "", s)


def lighed(a: str, b: str) -> float:
    if not a and not b:
        return 1.0
    return SequenceMatcher(None, a, b, autojunk=False).ratio()


# ---------------------------------------------------------------- justering

def juster(pivot: list[str], andet: list[str]) -> list[tuple[int | None, int | None]]:
    """Global linjejustering (Needleman-Wunsch) på nøgler; par kræver lighed ≥ PAR_TAERSKEL.

    Returnerer par (i, j) i rækkefølge; `None` = linjen mangler hos den ene."""
    a, b = [noegle(x) for x in pivot], [noegle(x) for x in andet]
    n, m = len(a), len(b)
    GAP = -0.4
    score = [[0.0] * (m + 1) for _ in range(n + 1)]
    for i in range(1, n + 1):
        score[i][0] = i * GAP
    for j in range(1, m + 1):
        score[0][j] = j * GAP
    sim = [[lighed(a[i], b[j]) for j in range(m)] for i in range(n)]
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            s = sim[i - 1][j - 1]
            par = score[i - 1][j - 1] + (s if s >= PAR_TAERSKEL else -1.0)
            score[i][j] = max(par, score[i - 1][j] + GAP, score[i][j - 1] + GAP)
    par_liste: list[tuple[int | None, int | None]] = []
    i, j = n, m
    while i > 0 or j > 0:
        if i > 0 and j > 0:
            s = sim[i - 1][j - 1]
            if s >= PAR_TAERSKEL and abs(score[i][j] - (score[i - 1][j - 1] + s)) < 1e-9:
                par_liste.append((i - 1, j - 1))
                i, j = i - 1, j - 1
                continue
        if i > 0 and abs(score[i][j] - (score[i - 1][j] + GAP)) < 1e-9:
            par_liste.append((i - 1, None))
            i -= 1
        else:
            par_liste.append((None, j - 1))
            j -= 1
    return par_liste[::-1]


def raekker_med_idx(vidner: dict[str, list[str]], pivot_navn: str) -> list[dict[str, int | None]]:
    """Fletter alle vidner til rækker {vidne: linjeindeks|None} langs pivotens linjer; ekstra linjer hos et vidne
    bliver egne rækker lige før den pivotlinje, de står foran."""
    pivot = vidner[pivot_navn]
    match: dict[str, dict[int, int]] = {}
    ekstra: dict[int, list[tuple[str, int]]] = {}
    for navn, linjer in vidner.items():
        if navn == pivot_navn:
            continue
        match[navn] = {}
        naeste_pivot = 0
        for i, j in juster(pivot, linjer):
            if i is not None:
                naeste_pivot = i + 1
                if j is not None:
                    match[navn][i] = j
            else:
                ekstra.setdefault(naeste_pivot, []).append((navn, j))
    ud: list[dict[str, int | None]] = []
    for i in range(len(pivot) + 1):
        for navn, j in ekstra.get(i, []):
            r: dict[str, int | None] = {v: None for v in vidner}
            r[navn] = j
            ud.append(r)
        if i < len(pivot):
            ud.append({v: (i if v == pivot_navn else match[v].get(i)) for v in vidner})
    return ud


def raekker(vidner: dict[str, list[str]], pivot_navn: str) -> list[dict[str, str | None]]:
    """Som `raekker_med_idx`, men med linjernes tekst."""
    return [{v: (None if j is None else vidner[v][j]) for v, j in r.items()}
            for r in raekker_med_idx(vidner, pivot_navn)]


# ---------------------------------------------------------------- klassifikation

def form(linje: str) -> str:
    """Modellinjens diplomatiske form (markeringer, hævet skrift, apostrof) med samlet mellemrum."""
    return re.sub(r"\s+", " ", unicodedata.normalize("NFC", linje)).strip()


def klasse(raekke: dict[str, str | None]) -> str:
    """`enige`, `form` (samme tekst, men modellerne markerer forskelligt — fx hvilket navn der er kaldenavn),
    `modeller_mod_abbyy`, `flertal` (ét vidne afviger), `alle_forskellige` eller `linje_mangler`."""
    if any(v is None for v in raekke.values()):
        return "linje_mangler"
    n = {k: noegle(v) for k, v in raekke.items()}
    vaerdier = set(n.values())
    if len(vaerdier) == 1:
        if len({form(v) for k, v in raekke.items() if k != ABBYY}) > 1:
            return "form"
        return "enige"
    modeller = {k: v for k, v in n.items() if k != ABBYY}
    if ABBYY in n and len(set(modeller.values())) == 1:
        return "modeller_mod_abbyy"
    if len(vaerdier) < len(n):
        return "flertal"
    return "alle_forskellige"


_TEGN = set(".,;:!?()[]»«\"'-—")


def kategorier(a: str, b: str) -> list[str]:
    """Tegnkategorier for forskellene mellem to linjers nøgler (sorteret, unikke)."""
    na, nb = noegle(a), noegle(b)
    kat = set()
    for op, i1, i2, j1, j2 in SequenceMatcher(None, na, nb, autojunk=False).get_opcodes():
        if op == "equal":
            continue
        stykke = set(na[i1:i2] + nb[j1:j2])
        if stykke & {"†", "+"} or (stykke == {"t"} and ("†" in na or "†" in nb)):
            kat.add("kors")
        if any(c.isdigit() for c in stykke):
            kat.add("cifre")
        if stykke & _TEGN:
            kat.add("tegnsaetning")
        if any(c.isalpha() and c != "t" for c in stykke) or (stykke == {"t"} and "kors" not in kat):
            kat.add("bogstaver")
        if not kat:
            kat.add("andet")
    return sorted(kat)


def afstand(a: str, b: str) -> int:
    """Levenshtein-afstand på tegn."""
    if len(a) < len(b):
        a, b = b, a
    forrige = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        nu = [i]
        for j, cb in enumerate(b, 1):
            nu.append(min(forrige[j] + 1, nu[j - 1] + 1, forrige[j - 1] + (ca != cb)))
        forrige = nu
    return forrige[-1]


# ---------------------------------------------------------------- fornuftstjek

_ROM = {"I": 1, "V": 5, "X": 10, "L": 50}
#: En linje, der starter med »22. Marts«, er en dato (fortsat fra forrige linje), ikke et post-nummer.
_MAANED = r"(?:Jan|Febr|Marts|April|Maj|Mai|Juni|Juli|Aug|Sept|Okt|Nov|Dec)\b"


def romertal(s: str) -> int | None:
    if not s or any(c not in _ROM for c in s):
        return None
    v = 0
    for i, c in enumerate(s):
        n = _ROM[c]
        v += -n if i + 1 < len(s) and _ROM[s[i + 1]] > n else n
    return v


def _tekst(linje: str) -> str:
    return re.sub(r"^#(?:hoved|side|note)\s*", "", _TVIVL.sub(r"\1", _MARK.sub(r"\1", linje)).replace("**", "")).strip()


def fornuftstjek(linjer: list[str | None]) -> list[list[str]]:
    """Tjek, der ikke afhænger af, at læserne er enige — pr. linje en liste af fund:

    * `nummer_spring`: et post-nummer (`7.` forrest) følger ikke forrige nummer + 1 (1 starter forfra)
    * `romertal_spring`: et romertal på egen linje (`II.`) følger ikke forrige + 1 (I starter forfra)
    * `doed_foer_foedt`: på samme linje står `f. … ÅÅÅÅ` efterfulgt af `† … ÅÅÅÅ` med et tidligere dødsår

    Et slægtledshoved (`… Slægtled.`) nulstiller begge tællere.  Linjerne gives i dokumentrækkefølge."""
    ud: list[list[str]] = []
    sidste_nr: int | None = None
    sidste_rom: int | None = None
    for linje in linjer:
        fund: list[str] = []
        if linje is None:
            ud.append(fund)
            continue
        t = _tekst(linje)
        if re.search(r"Slægtled[.,]?$", t):
            sidste_nr = sidste_rom = None
        rm = re.fullmatch(r"([IVXL]+)\.", t)
        if rm and romertal(rm.group(1)):
            v = romertal(rm.group(1))
            if v != 1 and sidste_rom is not None and v != sidste_rom + 1:
                fund.append("romertal_spring")
            sidste_rom, sidste_nr = v, None
        nm = re.match(r"(\d{1,2})\.\s(?!" + _MAANED + r")", t)
        if nm:
            v = int(nm.group(1))
            if v != 1 and sidste_nr is not None and v != sidste_nr + 1:
                fund.append("nummer_spring")
            sidste_nr = v
        fm = re.search(r"\bf\.\s[^†]*?(\d{4})(.*)", t)
        if fm:
            dm = re.search(r"†[^\d†]*?(\d{4})", fm.group(2))
            if dm and int(dm.group(1)) < int(fm.group(1)):
                fund.append("doed_foer_foedt")
        ud.append(fund)
    return ud


def saet_fornuftstjek(rapport: dict) -> int:
    """Kør fornuftstjek på pivotens linjer på tværs af sider; skriv `tjek` på de rækker, der har fund."""
    raekker = [r for _, s in sorted(rapport["sider"].items(), key=lambda x: int(x[0])) for r in s["raekker"]]
    antal = 0
    for r, fund in zip(raekker, fornuftstjek([r["linjer"].get(rapport["pivot"]) for r in raekker])):
        if fund:
            r["tjek"] = fund
            antal += 1
    return antal


# ---------------------------------------------------------------- side og rapport

def sammenlign_side(vidner: dict[str, list[str]], pivot_navn: str) -> dict:
    ud_raekker = []
    for nr, idx in enumerate(raekker_med_idx(vidner, pivot_navn)):
        r = {v: (None if j is None else vidner[v][j]) for v, j in idx.items()}
        k = klasse(r)
        post = {"nr": nr, "klasse": k, "linjer": r, "idx": idx}
        if k == "form":
            post["kategorier"] = ["markering"]
        elif k not in ("enige", "linje_mangler"):
            kat: set[str] = set()
            navne = list(r)
            for x in range(len(navne)):
                for y in range(x + 1, len(navne)):
                    kat.update(kategorier(r[navne[x]], r[navne[y]]))
            post["kategorier"] = sorted(kat)
        ud_raekker.append(post)
    parvis = {}
    navne = list(vidner)
    for x in range(len(navne)):
        for y in range(x + 1, len(navne)):
            a = "".join(noegle(l) for l in vidner[navne[x]])
            b = "".join(noegle(l) for l in vidner[navne[y]])
            parvis[f"{navne[x]}~{navne[y]}"] = {"afstand": afstand(a, b), "tegn": max(len(a), len(b))}
    return {"linjeantal": {k: len(v) for k, v in vidner.items()}, "raekker": ud_raekker, "parvis": parvis}


def main(argv: list[str] | None = None) -> int:
    from ocr_forbered import parse_sider
    from private_io import write_private_replace

    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--arbejde", type=Path, required=True)
    ap.add_argument("--vidner", required=True, help="modellæsninger, kommasepareret; første er pivot")
    ap.add_argument("--abbyy", action="store_true")
    ap.add_argument("--sider", required=True)
    ap.add_argument("--ud", type=Path, required=True)
    a = ap.parse_args(argv)
    modeller = [v.strip() for v in a.vidner.split(",") if v.strip()]
    rapport = {"vidner": modeller + ([ABBYY] if a.abbyy else []), "pivot": modeller[0], "sider": {}}
    for side in parse_sider(a.sider):
        vidner = {}
        for v in modeller:
            f = a.arbejde / "laesning" / v / f"s{side}.txt"
            if not f.exists():
                print(f"FEJL: mangler {v} s{side}", file=sys.stderr)
                return 2
            vidner[v] = laes_vidne(f.read_text(encoding="utf-8"), abbyy=False)
        if a.abbyy:
            # Linjeboksenes linjer (ikke -layout-teksten), så rækkens indeks peger på en bbox til arkets udsnit.
            bokse = json.loads((a.arbejde / "abbyy" / f"s{side}.linjer.json").read_text(encoding="utf-8"))
            vidner[ABBYY] = laes_vidne("\n".join(b["tekst"] for b in bokse), abbyy=True)
            if len(vidner[ABBYY]) != len(bokse):
                print(f"FEJL: tom OCR-linje i s{side} forskyder bbox-indeks", file=sys.stderr)
                return 2
        rapport["sider"][str(side)] = sammenlign_side(vidner, modeller[0])
    rapport["fornuftstjek"] = saet_fornuftstjek(rapport)
    write_private_replace(a.ud, json.dumps(rapport, ensure_ascii=False, indent=1))
    taelling: dict[str, int] = {}
    for s in rapport["sider"].values():
        for r in s["raekker"]:
            taelling[r["klasse"]] = taelling.get(r["klasse"], 0) + 1
    print("OK " + " ".join(f"{k}={v}" for k, v in sorted(taelling.items())) + f" fornuftstjek={rapport['fornuftstjek']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

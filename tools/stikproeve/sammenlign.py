#!/usr/bin/env python3
"""Holder et blindt læst facit op mod en LOKAL kopi af databasen og skriver kun forskellene.

  python3 tools/stikproeve/sammenlign.py <kopiens navn> <facitmappe i kilderepoet> --bog <bogfil>

Facitmappen har facit.jsonl og udvalg.json, og poster.json ligger i mappen over.  Forskellene skrives som forskelle.json og forskelle.md i facitmappen, som skal
ligge i det private kilderepo.  Skærmen viser kun antal.  Programmet læser kun og forbinder aldrig til andet end en lokal socket.
En ALVORLIG forskel er person, forælder, ægtefælle, børn, en anden dato eller levende/død.  En oplysning, der mangler i databasen, tæller for sig selv.
UAFKLARET er en dato, programmet ikke selv kan afgøre (fx »foråret 1700«), og som et menneske skal se på."""
from __future__ import annotations

import argparse
import difflib
import json
import os
import re
import subprocess
import sys
import unicodedata
from collections import Counter
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / ".claude/skills/daa-extract/scripts"))
import flok_s1  # noqa: E402
import lokal_kopi as lk  # noqa: E402

ALVORLIG, MANGLER, MINDRE, UAFKLARET = "ALVORLIG", "MANGLER", "MINDRE", "UAFKLARET"
ENS = 0.75   #: så meget skal to navneled ligne hinanden; stavemåder må afvige


def led(navn: "str | None") -> list:
    n = unicodedata.normalize("NFD", (navn or "").lower().replace("ø", "o").replace("æ", "ae").replace("å", "aa"))
    n = "".join(c for c in n if not unicodedata.combining(c))
    return [x for x in re.findall(r"[a-z]+", n) if x not in {"von", "af", "de", "der", "den", "van", "til", "greve", "grevinde", "comtesse", "baron", "baronesse", "hr", "eller"}]


def ligner(a: "str | None", b: "str | None") -> float:
    """Andelen af det korteste navns led, der findes i det andet."""
    x, y = sorted((led(a), led(b)), key=len)
    return sum(any(difflib.SequenceMatcher(None, p, r).ratio() >= ENS for r in y) for p in x) / len(x) if x else 0.0


def forbehold(raa: "str | None") -> str:
    """Datoens indledende forbehold: ca, før, efter eller intet."""
    m = re.match(r"(?:(?:f|d|født|død|†)\.?\s+)?(omkring|omkr|omtr|ca|o|c|før|efter)\b", (raa or "").strip().lower())
    return "" if not m else m[1] if m[1] in ("før", "efter") else "ca"


def dato(facit: "str | None", db: list) -> "str | None":
    """None, når de passer; ellers MANGLER, ALVORLIG eller UAFKLARET (samme år, men programmet kan ikke afgøre resten)."""
    if not facit:
        return ALVORLIG if db else None
    if not db:
        return MANGLER
    if re.fullmatch(r"\d{4}(-\d\d){0,2}", facit):
        ens = [d for d in db if (d["min"] or "").startswith(facit) and (d["max"] or "").startswith(facit)]
        return ALVORLIG if not ens else None if any(not forbehold(d["raw"]) for d in ens) else UAFKLARET
    aar = re.findall(r"\d{4}", facit)
    faelles = [d for d in db if any(a in f"{d['raw']} {d['min']} {d['max']}" for a in aar)]
    if aar and not faelles:
        return ALVORLIG
    enkel = re.fullmatch(r"(o\.|før|efter) (\d{4})", facit)
    return None if enkel and any(forbehold(d["raw"]) == forbehold(facit) and re.findall(r"\d{4}", d["raw"] or "") == [enkel[2]] for d in faelles) else UAFKLARET


def foraelder_adresse(f: "dict | str") -> str:
    """Facit skriver forælderen som bogens adresse eller i dele."""
    return f if isinstance(f, str) else f"{f['linje']}.{f['led']}.{f['flok']}.{f['nr'].replace('-', 'U')}"


def sammenlign(f: dict, db: dict, foraelder_ider: list, kun_forbindelser: bool = False) -> list:
    """[(slags, felt, facit, database)] for én post.  Med kun_forbindelser ses der bort fra datoer og levende."""
    if not db["personer"]:
        return [(ALVORLIG, "person", f["fornavne"], None)]
    ud, p = [], db["personer"][0]
    samlet = {k: [d for x in db["personer"] for d in x[k]] for k in ("foedt", "doed")}
    if ligner(f["fornavne"], p["navn"]) < 1:
        ud.append((MINDRE, "navn", f["fornavne"], p["navn"]))
    if {"m": "mand", "k": "kvinde"}[f["koen"]] != p["koen"]:
        ud.append((MINDRE, "køn", f["koen"], p["koen"]))
    datofelter = () if kun_forbindelser else ("foedt", "doed")
    for felt in datofelter:
        if s := dato(f[felt], samlet[felt]):
            ud.append((s, felt, f[felt], samlet[felt]))
    if not kun_forbindelser and any(x["levende"] is not False for x in db["personer"]) != f["kan_vaere_nulevende"]:
        ud.append((ALVORLIG if f["kan_vaere_nulevende"] else MINDRE, "levende", f["kan_vaere_nulevende"], [x["levende"] for x in db["personer"]]))
    navne = [x["navn"] for x in db["foraeldre"]]
    if not {x["id"] for x in db["foraeldre"]} & set(foraelder_ider) if f["foraelder"] else navne:
        ud.append((ALVORLIG, "forælder", f["foraelder"], navne))
    andre = [x["navn"] for x in db["foraeldre"] if x["id"] not in foraelder_ider]
    if f["anden_foraelder"] and navne and not any(ligner(f["anden_foraelder"], n) >= 0.5 for n in andre):
        ud.append((ALVORLIG if andre else MANGLER, "anden forælder", f["anden_foraelder"], andre))
    rest = list(db["aegteskaber"])
    for v in f["vielser"]:
        navn = lambda a: (a["aegtefaelle"] or {}).get("navn")
        bedst = max(rest, key=lambda a: ligner(v["navn"], navn(a)), default=None)
        if bedst is None or ligner(v["navn"], navn(bedst)) < 0.5:
            ud.append((MANGLER, "ægtefælle", v["navn"], [navn(a) for a in rest]))
            continue
        rest.remove(bedst)
        for felt in datofelter:
            if s := dato(v[felt], bedst["aegtefaelle"][felt]):
                ud.append((s, f"ægtefælle {felt}", [v["navn"], v[felt]], bedst["aegtefaelle"][felt]))
        if v["boern"] is not None and v["boern"] != bedst["boern"]:
            ud.append((ALVORLIG, "børn i ægteskabet", [v["navn"], v["boern"]], bedst["boern"]))
    for a in rest:
        ud.append((ALVORLIG, "ægtefælle ikke i facit", None, [navn_ if (navn_ := (a["aegtefaelle"] or {}).get("navn")) else "uden navn", a["boern"]]))
    if (n := sum(a["boern"] for a in db["aegteskaber"])) != f["boern"]:
        ud.append((ALVORLIG, "børn i alt", f["boern"], n))
    return ud


def main(argv: "list[str] | None" = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("base")
    ap.add_argument("facit", type=Path)
    ap.add_argument("--bog", required=True, type=Path)
    ap.add_argument("--kun-forbindelser", action="store_true", help="facit har kun forældre, ægtefæller og børn, ingen datoer")
    a = ap.parse_args(argv)
    mappe = a.facit.resolve()
    if REPO in mappe.parents or mappe == REPO:
        print("STOP STIKPROEVE_MAPPE: facit skal ligge i det private kilderepo", file=sys.stderr)
        return 1
    bog = json.loads(a.bog.read_text(encoding="utf-8"))
    facit = [json.loads(x) for x in (mappe / "facit.jsonl").read_text(encoding="utf-8").splitlines()]
    valgt = json.loads((mappe / "udvalg.json").read_text(encoding="utf-8"))["udvalg"]
    if sorted(f["id"] for f in facit) != sorted({u["id"] for u in valgt}):
        print("STOP STIKPROEVE_FACIT: facit og udvalg har ikke de samme poster, hver én gang", file=sys.stderr)
        return 1
    adresse, lag = {u["id"]: u["adresse"] for u in valgt}, {u["id"]: u["lag"] for u in valgt}
    poster = json.loads((mappe.parent / "poster.json").read_text(encoding="utf-8"))
    rk = {k: f"{n['linje']}-{n['nr_label']}" for k, n in flok_s1.noegler([*dict.fromkeys([*(p["adresse"] for p in poster), *adresse.values()])], slaegtskode=bog["slaegtskode"]).items()}
    far = {f["id"]: rk[foraelder_adresse(f["foraelder"])] for f in facit if f["foraelder"]}
    try:
        env = lk.lokalt_miljoe({**os.environ, "PGHOST": os.environ.get("PGHOST") or "/tmp", "PGDATABASE": a.base})
    except lk.LokalKopiFejl as fejl:
        print(f"STOP {lk.KODE}: {fejl}", file=sys.stderr)
        return 1
    r = subprocess.run(["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-v", f"praefiks={bog['personpraefiks']}", "-v", f"noegle={bog['noegle']}",
                        "-v", "poster=" + json.dumps(sorted({*far.values(), *(rk[adresse[f["id"]]] for f in facit)})), "-f", lk.VAGT, "-f", Path(__file__).with_name("personer.sql")],
                       capture_output=True, text=True, encoding="utf-8", env={**env, "PGCLIENTENCODING": "UTF8"})
    if r.returncode:   # databasens fejltekst kan rumme data
        kode = re.search(r"\b[A-Z]+(?:_[A-Z]+)+\b|ERROR:  \w+ \S+ does not exist", r.stderr)
        print(f"STOP STIKPROEVE_DATABASE: {kode[0] if kode else 'psql fejlede'}", file=sys.stderr)
        return 1
    db = json.loads(r.stdout)
    if not any(d["personer"] for d in db.values()):
        print("STOP STIKPROEVE_IMPORT: kopien rummer ikke bogens personer", file=sys.stderr)
        return 1
    ud = [{"id": f["id"], "lag": lag[f["id"]], "adresse": adresse[f["id"]], "slags": s, "felt": felt, "facit": x, "database": y}
          for f in facit for s, felt, x, y in sammenlign(f, db[rk[adresse[f["id"]]]], db[far[f["id"]]]["ider"] if f["id"] in far else [], a.kun_forbindelser)]
    (mappe / "forskelle.json").write_text(json.dumps(ud, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    vis = lambda x: json.dumps(x, ensure_ascii=False).replace("|", "/")
    (mappe / "forskelle.md").write_text("| Id | Adresse | Slags | Felt | Facit | Database |\n|---|---|---|---|---|---|\n" + "".join(
        f"| {u['id']} | {u['adresse']} | {u['slags']} | {u['felt']} | {vis(u['facit'])} | {vis(u['database'])} |\n" for u in ud), encoding="utf-8")
    print(f"ANTAL poster {len(facit)}, uden forskel {len(facit) - len({u['id'] for u in ud})}")
    for (s, felt), n in sorted(Counter((u["slags"], u["felt"]) for u in ud).items()):
        print(f"ANTAL {s} {felt}: {n}")
    for navn in sorted(set(lag.values())):
        print(f"ANTAL poster med alvorlig forskel i laget {navn}: {len({u['id'] for u in ud if u['lag'] == navn and u['slags'] == ALVORLIG})} af {sum(x == navn for x in lag.values())}")
    print("OK stikproeve: forskellene ligger i facitmappen")
    return 0


if __name__ == "__main__":
    sys.exit(main())

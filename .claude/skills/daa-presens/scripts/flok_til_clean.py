#!/usr/bin/env python3
"""Oversæt en stamtavle med børneflokke (`segment_flok.py` + `vielser_klassisk.py`) til den form, presens_sammenlign.py læser.

    flok_til_clean.py <poster.json> <vielser.json> --ud clean.json

Bogens numre begynder forfra i hver flok, så hver linje får fortløbende numre; bogens egen adresse står i `nr_label`.  Kun fødsel, død
og vielser læses ud af teksten; resten bliver i `narrative`.  Kønnet er `mand` for den, der står børn under (årbogen følger kun slægtens
mænd), ellers `ukendt`.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from presens_parser import _MD, laes_dato  # noqa: E402
from private_io import write_private_replace  # noqa: E402

_DATO = rf"(?:\d{{1,2}}\.?\s+)?(?:(?:{_MD})\b\.?\s+)?(?:\d{{4}}|s\. ?A\.)"
_STED = r"(?:\s+(?:i|paa|ved)\s+(?P<sted>[A-ZÆØÅ][^,;.()\[\]†]*)|\s+(?P<sst>smst|sst)\.)?"
_FOEDT = re.compile(rf"\bf\.\s+(?P<dato>{_DATO}){_STED}", re.I)
_DOED = re.compile(rf"†\s+(?P<dato>{_DATO}){_STED}", re.I)
_VIET = re.compile(rf"^(?P<dato>{_DATO}){_STED}", re.I)
_GIFT = re.compile(r"\b(?:g\.|gift)\s+(?:\d°|\d|m\.|sst|smst)", re.I)


def _find(moenster: re.Pattern, t: str) -> dict | None:
    m = moenster.search(t)
    if not m:
        return None
    d = laes_dato(m["dato"].lower())
    return {"date_raw": m["dato"], "date_min": d["min"], "date_max": d["max"],
            "sted": m["sted"].strip() if m["sted"] else "sst." if m["sst"] else None}


def byg(poster: list[dict], vielser: list[dict]) -> list[dict]:
    nr, i_linje = {}, {}
    for p in poster:
        i_linje[p["linje"]] = nr[p["adresse"]] = i_linje.get(p["linje"], 0) + 1
    gift: dict[str, list[dict]] = {}
    for v in vielser:
        gift.setdefault(v["adresse"], []).append(v)
    boern: dict[str, list[int]] = {}
    for p in poster:
        if p["foraelder"]:
            boern.setdefault(p["foraelder"], []).append(nr[p["adresse"]])
    ud = []
    for p in poster:
        g = _GIFT.search(p["tekst"])
        eget = p["tekst"][:g.start()] if g else p["tekst"]
        fakta = [{"faktatype": k, **f} for k, m in (("fødsel", _FOEDT), ("død", _DOED)) if (f := _find(m, eget))]
        aeg = []
        for v in gift.get(p["adresse"], []):
            foer, _, om = v["tekst"].partition("m. ")
            viet = _find(_VIET, foer) or {}
            # ægtefællens egne datoer; den næste mand eller kone står i parentes
            om = re.split(r"\(g\. \d°", om)[0]
            aeg.append({"ordinal": v["nr"], "partner_navn": v["betegnelse"], "dato_raw": viet.get("date_raw"),
                        "date_min": viet.get("date_min"), "date_max": viet.get("date_max"), "sted": viet.get("sted"),
                        "skilt": bool(re.search(r"\bskilt\b", om)), "partner_foedsel": _find(_FOEDT, om),
                        "partner_doed": _find(_DOED, om), "partner_erhverv": [], "kilde_span": v["tekst"]})
        b = sorted(boern.get(p["adresse"], []))
        if b and b != list(range(b[0], b[-1] + 1)):
            raise ValueError(f"BOERN_IKKE_FORTLOEBENDE {p['adresse']}")
        ud.append({"linje": p["linje"], "nr": nr[p["adresse"]], "nr_label": f"{nr[p['adresse']]}({p['adresse']})", "navn": p["navn"],
                   "koen": "mand" if b else "ukendt", "facts": fakta, "aegteskaber": aeg,
                   "boern": {"antal": len(b), "nr_range": [b[0], b[-1]]} if b else None, "narrative": p["tekst"]})
    return ud


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("poster", type=Path)
    ap.add_argument("vielser", type=Path)
    ap.add_argument("--ud", type=Path, required=True)
    a = ap.parse_args(argv)
    ud = byg(json.loads(a.poster.read_text(encoding="utf-8")), json.loads(a.vielser.read_text(encoding="utf-8")))
    write_private_replace(a.ud, json.dumps(ud, ensure_ascii=False, indent=1) + "\n")
    tal = {k: sum(any(f["faktatype"] == k and f["date_min"] for f in p["facts"]) for p in ud) for k in ("fødsel", "død")}
    print(f"poster={len(ud)} foedt={tal['fødsel']} doed={tal['død']} vielser={sum(len(p['aegteskaber']) for p in ud)}"
          f" med_boern={sum(bool(p['boern']) for p in ud)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

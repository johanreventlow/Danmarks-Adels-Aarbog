#!/usr/bin/env python3
"""Samler det, vi har, i ét format (`daa-presens-basis/1`), som tillægget holder en præsensliste op mod.  Ingen database.

  presens_basis.py clean.json --udgave daa:1939 --sammenligning sammenligning.json --ud basis.json

* `personer`  – {id, slaegt, doed, noder, titler}; én pr. identitet, også når personen både har sin egen post og er nævnt som
                ægtefælle.  `noder` er hele noder fra `presens_sammenlign.py`; `titler` er alle postens titler.
* `familier`  – {id, partnere, boern, boern_uvist}.  Udtrækket siger ikke, hvilket ægteskab et barn er af: har forælderen flere,
                står barnet i `boern_uvist` i hver.  En forælder uden et kendt ægteskab får en familie med én partner.
* `fravalgte` – {id, noder}: personer, et svar har sagt ikke skal oprettes.

`id` er personens første node i udgaveordenen og skifter ikke, når flere lister kommer til.  Identitetsnumrene skifter fra kørsel
til kørsel og skrives aldrig i filen.  Stdout er kun antal; filen skrives privat (0600).
"""
from __future__ import annotations

import argparse
import copy
import json
import sys
from pathlib import Path

from presens_sammenlign import noder_af_stamtavle, write_private_replace

FORMAT = "daa-presens-basis/1"
SLAEGTSNAVNE = ("Reventlow", "Reventlou")


class TillaegFejl(Exception):
    """Fejlkode som streng; højst node-id'er, aldrig navne eller datoer."""


def _doed(n: dict) -> bool:
    return any(n["doed"].get(k) for k in ("raa", "min", "sted"))


def _foej(liste: list, *nye) -> None:
    liste += [x for x in dict.fromkeys(nye) if x and x not in liste]


def kontrol(basis: dict) -> dict:
    kendte = {p["id"] for p in basis["personer"]}
    noder = [n["id"] for p in basis["personer"] + basis["fravalgte"] for n in p["noder"]]
    if len(kendte) != len(basis["personer"]) or len(set(noder)) != len(noder):
        raise TillaegFejl("BASIS_DOBBELT_PERSON")
    if any(x not in kendte for f in basis["familier"] for k in ("partnere", "boern", "boern_uvist") for x in f[k]):
        raise TillaegFejl("BASIS_UKENDT_PERSON")
    return basis


def paa_identitet(raekker: list[dict], identitet: dict[str, int]) -> dict[int, list[dict]]:
    """identitet → personerne i basis.  Flere end én betyder, at sammenligningen siden har samlet to, vi har hver for sig.  Har den
    omvendt delt en, vi har som én, kan ingen vide, hvem af dem listen taler om; så passer basis og sammenligning ikke sammen."""
    ud: dict[int, list[dict]] = {}
    for r in raekker:
        if any(n["id"] not in identitet for n in r["noder"]):
            raise TillaegFejl(f"NODE_UDEN_IDENTITET:{r['id']}")
        flere = {identitet[n["id"]] for n in r["noder"]}
        if len(flere) > 1:
            raise TillaegFejl(f"BASIS_FLERE_IDENTITETER:{r['id']}")
        for i in flere:
            ud.setdefault(i, []).append(r)
    return ud


def basis_af_stamtavle(poster: list[dict], udgave: str, identitet: dict[str, int],
                       slaegtsnavne: tuple[str, ...] = SLAEGTSNAVNE) -> dict:
    noder = noder_af_stamtavle(poster, udgave)
    titler: dict[str, list] = {}        # noden har kun postens første titel
    for p, n in zip(poster, [n for n in noder if n["rolle"] == "post"]):
        titler[n["id"]] = [f.get("vaerdi") for f in p.get("facts") or [] if f["faktatype"] == "titel"]
        for a, v in zip(p.get("aegteskaber") or [], n["vielser"]):
            titler[v["partner"]] = [a.get("partner_titel")]
    personer: dict[int, dict] = {}
    pid: dict[str, str] = {}
    for n in noder:
        if n["id"] not in identitet:
            raise TillaegFejl(f"NODE_UDEN_IDENTITET:{n['id']}")
        q = personer.setdefault(identitet[n["id"]], {"id": n["id"], "slaegt": None, "doed": False, "noder": [], "titler": []})
        q["noder"].append(n)
        q["doed"] = q["doed"] or _doed(n)
        q["slaegt"] = q["slaegt"] or (slaegtsnavne[0] if n["rolle"] == "post" else None)
        _foej(q["titler"], *titler[n["id"]])
        pid[n["id"]] = q["id"]
    familier: dict[frozenset, dict] = {}
    for n in noder:
        for v in n["vielser"]:
            par = [pid[n["id"]], pid[v["partner"]]]
            familier.setdefault(frozenset(par), {"id": v["partner"], "partnere": par, "boern": [], "boern_uvist": []})
    for n in noder:
        if n["foraelder"]:
            far = pid[n["foraelder"]]
            hans = [f for f in familier.values() if far in f["partnere"]] or [familier.setdefault(
                frozenset([far]), {"id": f"{far}/u", "partnere": [far], "boern": [], "boern_uvist": []})]
            for f in hans:
                _foej(f["boern" if len(hans) == 1 else "boern_uvist"], pid[n["id"]])
    return kontrol({"format": FORMAT, "slaegtsnavne": list(slaegtsnavne), "personer": list(personer.values()),
                    "familier": list(familier.values()), "fravalgte": []})


def laeg_til(basis: dict, plan: dict, noder: list[dict], identitet: dict[str, int]) -> dict:
    """Basis, som den ser ud for den næste liste, når planen er udført.  Listens noder kommer på både nye og kendte personer."""
    if any(r["udfald"] == "kort" for r in plan["personer"] + plan["familier"]):
        raise TillaegFejl("KORT_UBESVARET")
    kontrol(basis)
    ny = copy.deepcopy(basis)
    paa_node = {n["id"]: n for n in noder}
    person = {p["id"]: p for p in ny["personer"]}
    fravalgt = {p["id"]: p for p in ny["fravalgte"]}
    slaegt = {b["id"]: b["slaegt"] for f in plan["familier"] for b in f["boern"]}
    for r in plan["personer"]:
        if r["udfald"] == "ny":
            person[r["id"]] = q = {"id": r["id"], "slaegt": slaegt.get(r["id"]), "doed": False, "noder": [], "titler": []}
            ny["personer"].append(q)
        elif r["udfald"] == "ikke_oprettet":
            if r["id"] not in fravalgt:
                fravalgt[r["id"]] = {"id": r["id"], "noder": []}
                ny["fravalgte"].append(fravalgt[r["id"]])
            q = fravalgt[r["id"]]
        elif r["udfald"] == "kendt":
            q = person[r["id"]]
        else:
            continue        # en ægtefælle uden navn er kun en oplysning
        egne = copy.deepcopy([paa_node[k] for k in r["noegler"]])
        if len({identitet[n["id"]] for n in egne}) != 1:
            raise TillaegFejl(f"PLAN_PASSER_IKKE:{r['id']}")
        q["noder"] += egne
        if "titler" in q:
            _foej(q["titler"], *[n["titel"] for n in egne])
            q["doed"] = q["doed"] or any(_doed(n) for n in egne) or r["levende"] is False or r.get("doedsfald", False)
    familie = {f["id"]: f for f in ny["familier"]}
    for f in plan["familier"]:
        if f["udfald"] == "opret":
            familie[f["familie_id"]] = g = {"id": f["familie_id"], "partnere": list(f["partnere"]), "boern": [], "boern_uvist": []}
            ny["familier"].append(g)
        if f["udfald"] in ("opret", "udvid"):
            _foej(familie[f["familie_id"]]["boern"], *[b["id"] for b in f["boern"]])
    return kontrol(ny)


def skriv(sti: Path, v: dict) -> None:
    write_private_replace(sti, json.dumps(v, ensure_ascii=False, indent=1) + "\n")


def antal(basis: dict) -> dict:
    return {"personer": len(basis["personer"]), "familier": len(basis["familier"]), "fravalgte": len(basis["fravalgte"])}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("stamtavle", type=Path)
    ap.add_argument("--udgave", required=True)
    ap.add_argument("--sammenligning", type=Path, required=True)
    ap.add_argument("--slaegtsnavn", action="append", default=[], help="slægtens navn først, derefter andre stavemåder")
    ap.add_argument("--ud", type=Path, required=True)
    a = ap.parse_args(argv)
    try:
        b = basis_af_stamtavle(json.loads(a.stamtavle.read_text(encoding="utf-8")), a.udgave,
                               json.loads(a.sammenligning.read_text(encoding="utf-8"))["identitet"],
                               tuple(a.slaegtsnavn) or SLAEGTSNAVNE)
    except TillaegFejl as e:
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    skriv(a.ud, b)
    print(json.dumps(antal(b)))
    return 0


if __name__ == "__main__":
    sys.exit(main())

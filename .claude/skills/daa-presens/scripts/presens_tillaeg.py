#!/usr/bin/env python3
"""Afgør, hvad en præsensliste betyder for dem, vi har: hvem er kendt eller ny.  Ingen database."""
from __future__ import annotations

from collections import Counter

from presens_basis import TillaegFejl, paa_identitet
from presens_sammenlign import _aarsafstand, _dag, _faelles_navn, fold, lydnoegle, navneled

FORMAT = "daa-presens-tillaeg/1"


# ---------------------------------------------------------------- kort og svar

def _spoerg(r: dict, svar: dict, grund: str, noegler: list[str], valg: list[str], **mere) -> dict | None:
    """Svaret på et spørgsmål om rækken.  Uden svar bliver rækken et kort, og resultatet er None.  Kortets id er grund + nøgler,
    så det er det samme i næste runde.  »kobling« er intet svar: det skrives i `kobling.json`, og så findes kortet ikke længere."""
    noegler = sorted(set(noegler))
    kid = f"{grund}:{'+'.join(noegler)}"
    s = svar.get(kid)
    if s is None:
        r |= {"udfald": "kort", "grund": grund, "kort_id": kid, "kort": {"id": kid, "grund": grund, "noegler": noegler, "valg": valg} | mere}
        return None
    if s.get("valg") not in valg or s["valg"] == "kobling":
        raise TillaegFejl(f"SVAR_UGYLDIGT:{kid}")
    r["svar"].append({"id": kid} | s)
    return s


def _venter(r: dict, paa: dict) -> None:
    """Rækken kan først afgøres, når et kort om en anden række er besvaret."""
    r |= {"udfald": "kort", "grund": "VENTER_PAA_KORT", "kort_id": paa["kort_id"]}


# ---------------------------------------------------------------- personer (T2, N1, N2, N3)

def _personer(eksport: dict) -> dict[str, dict]:
    return {q["noegle"]: q for p in eksport["poster"] for q in p["personer"]}


def _som_node(q: dict) -> dict:
    """Eksportens person med de felter, navne- og datoreglerne i `presens_sammenlign.py` bruger."""
    v = {a["type"]: a for a in reversed(q["paastande"])}
    return {k: (v.get(k) or {}).get("vaerdi") for k in ("navn", "kaldenavn")} | {
        k: {"min": v.get(t, {}).get("date_min"), "max": v.get(t, {}).get("date_max")} for k, t in (("foedsel", "fødsel"), ("doed", "død"))}


def slaegtsord(basis: dict) -> set[str]:
    return {x for n in basis["slaegtsnavne"] for x in fold(n).split()}


def _ligner(a: dict, b: dict, slaegt: set[str]) -> bool:
    """Kan to personer være den samme?  To fulde fødselsdatoer afgør det sammen med navnet; mangler den ene, er det navnet alene,
    medmindre årstallene udelukker det."""
    if _dag(a["foedsel"]) and _dag(b["foedsel"]):
        return _dag(a["foedsel"]) == _dag(b["foedsel"]) and _faelles_navn(a, b)
    x, y = ({lydnoegle(z) for z in navneled(n["navn"], slaegt)} for n in (a, b))
    foer = any(m["doed"].get("max") and n["foedsel"].get("min") and m["doed"]["max"] < n["foedsel"]["min"] for m, n in ((a, b), (b, a)))
    return bool(x) and x == y and not foer and (_aarsafstand(a["foedsel"], b["foedsel"]) or 0) <= 1


def baand(eksport: dict) -> list[dict]:
    """Hvert barn-forælder-bånd i listen med nummeret på sin relation.  Fra en overskrift tæller kun overhovedets mor og far og
    dets søskende, som `noder_af_liste` giver overhovedets forælder; et fjernere slægtskab er ikke et bånd."""
    ud = [{"nr": nr, "barn": r["fra"], "foraelder": r["til"], "regel": r["grundlag"], "kuld": r.get("kuld")}
          for nr, r in enumerate(eksport["relationer"]) if r["type"] == "barn_af"]
    forrest: dict[str, str] = {}        # en forældrenote går forud for bogens opstilling
    for x in sorted(ud, key=lambda x: x["regel"] != "forældrenote"):
        forrest.setdefault(x["barn"], x["foraelder"])
    for nr, r in enumerate(eksport["relationer"]):
        if r["type"] == "slægtskab_til_overhoved" and r["led_op"] == 1 and r["til"]:
            if r["art"] in ("mor", "far"):
                ud.append({"nr": nr, "barn": r["til"], "foraelder": r["fra"], "regel": r["grundlag"], "kuld": None})
            elif r["art"] == "søskende" and r["til"] in forrest:
                ud.append({"nr": nr, "barn": r["fra"], "foraelder": forrest[r["til"]], "regel": r["grundlag"], "kuld": None})
    return ud


def afgoer_personer(eksport: dict, sammenligning: dict, basis: dict, svar: dict) -> list[dict]:
    """Én række pr. person i listen: `kendt`, `ny`, `kort`, `ikke_oprettet` eller `kun_oplysning` (en ægtefælle uden navn).

    `id` er personens id i basis, også for den, der først kommer til nu.  `levende` er listens svar for en ny og null for alle
    andre: hos en, vi har, røres feltet ikke.  Siger listen, at en kendt er død, og ved vi det ikke, er `doedsfald` sand (N7)."""
    identitet = sammenligning["identitet"]
    alle = _personer(eksport)
    if set(alle) - set(identitet):
        raise TillaegFejl("NODE_UDEN_IDENTITET")
    grupper: dict[int, list[str]] = {}
    for k in alle:
        grupper.setdefault(identitet[k], []).append(k)
    kendte, fravalgte = (paa_identitet(basis[k], identitet) for k in ("personer", "fravalgte"))
    noder = {i: [_som_node(alle[k]) for k in ks] for i, ks in grupper.items()}
    nye = [i for i in grupper if i not in kendte]
    slaegt = slaegtsord(basis)
    vores = {n["id"] for p in basis["personer"] for n in p["noder"]}

    def ref(i: int) -> list[str]:
        return [p["id"] for p in kendte.get(i, []) + fravalgte.get(i, [])] or grupper.get(i, [])[:1]

    muligt: dict[int, set[str]] = {}
    for m in sammenligning["mulige"]:
        i, j = identitet[m["node"]], m["identitet"]
        if i != j and m["node"] in alle:
            muligt.setdefault(i, set()).update(ref(j))
        elif i != j and m["node"] in vores and j in grupper:
            muligt.setdefault(j, set()).update(ref(i))
    ud: dict[int, dict] = {}
    for i, ks in grupper.items():
        vi = kendte.get(i, [])
        doed = any(alle[k]["levende_pr_udgave"] is False for k in ks)
        r = ud[i] = {"id": (ref(i) or ks)[0], "noegler": ks, "udfald": None, "basis_id": None, "grund": None, "levende": None,
                     "doedsfald": False, "svar": []}
        if vi:
            if len(vi) > 1:
                s = _spoerg(r, svar, "MULIGT_TRAEF", [*ks, *(p["id"] for p in vi)], ["kendt", "kobling"], mod=[p["id"] for p in vi])
                if s is None:
                    continue
                vi = [p for p in vi if p["id"] == s.get("vaerdi")]
                if not vi:
                    raise TillaegFejl(f"SVAR_UGYLDIGT:{r['svar'][-1]['id']}")
            r |= {"id": vi[0]["id"], "udfald": "kendt", "basis_id": vi[0]["id"], "doedsfald": doed and not vi[0]["doed"]}
            continue
        if i in fravalgte:
            r |= {"udfald": "ikke_oprettet", "grund": "FRAVALGT_TIDLIGERE"}
            continue
        navnloes = not any(n["navn"] for n in noder[i])
        dubletter = [p["id"] for p in basis["personer"] + basis["fravalgte"] if any(
            _ligner(a, b, slaegt) for a in noder[i] for b in p["noder"])]
        dubletter += [grupper[j][0] for j in nye if j != i and j not in fravalgte and any(
            _ligner(a, b, slaegt) for a in noder[i] for b in noder[j])]
        naer = sorted(muligt.get(i, ()))
        spoergsmaal = [("MULIGT_TRAEF", naer)] if i in muligt else []
        if dubletter := [x for x in dubletter if x not in naer]:
            spoergsmaal.append(("MULIG_DUBLET", dubletter))
        for grund, mod in spoergsmaal:
            # to nye, der ligner hinanden, deler kortet; der kan den ene ikke fravælges alene
            fravalg = [] if set(mod) & set(alle) else ["ikke_oprettet"]
            s = _spoerg(r, svar, grund, ks + mod, ["kun_oplysning" if navnloes else "ny", *fravalg, "kobling"], mod=mod)
            if s is None:
                break
            if s["valg"] == "ikke_oprettet":
                r["udfald"] = "ikke_oprettet"
                break
        else:
            r |= {"udfald": "kun_oplysning", "grund": "UDEN_NAVN"} if navnloes else {"udfald": "ny", "levende": not doed}
    # et bånd gennem en, der ikke oprettes, tæller ikke; et bånd gennem en anden løs gør ingen af dem faste
    naboer: dict[int, set[int]] = {}
    for a, b in [(x["barn"], x["foraelder"]) for x in baand(eksport)] + [
            (x["fra"], x["til"]) for x in eksport["relationer"] if x["type"] == "ægteskab" and x["til"]]:
        a, b = identitet[a], identitet[b]
        if "ikke_oprettet" not in (ud[a]["udfald"], ud[b]["udfald"]):
            naboer.setdefault(a, set()).add(b)
            naboer.setdefault(b, set()).add(a)
    faste, koe = set(), [i for i in grupper if i in kendte]
    while koe:
        i = koe.pop()
        if i not in faste:
            faste.add(i)
            koe += naboer.get(i, ())
    for i, r in ud.items():
        if r["udfald"] == "ny" and i not in faste:
            levende = r["levende"]
            r["levende"] = None
            s = _spoerg(r, svar, "UDEN_BAAND", grupper[i], ["ny", "ikke_oprettet", "kobling"])
            if s:
                r |= {"udfald": s["valg"], "levende": levende if s["valg"] == "ny" else None}
    return list(ud.values())


# ---------------------------------------------------------------- planen

def laeg_plan(eksport: dict, sammenligning: dict, basis: dict, svar: dict | None = None) -> dict:
    svar = svar or {}
    personer = afgoer_personer(eksport, sammenligning, basis, svar)
    raekker = personer
    if tabt := set(svar) - {s["id"] for r in raekker for s in r["svar"]}:
        raise TillaegFejl(f"SVAR_RAMMER_IKKE:{len(tabt)}")
    kort = {r["kort"]["id"]: r.pop("kort") for r in raekker if "kort" in r}
    return {"format": FORMAT, "udgave": eksport["udgave"], "personer": personer, "kort": [kort[k] for k in sorted(kort)],
            "optaelling": {"personer": dict(Counter(r["udfald"] for r in personer))}}

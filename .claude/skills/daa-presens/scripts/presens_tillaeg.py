#!/usr/bin/env python3
"""Afgør, hvad en præsensliste betyder for dem, vi har: hvem er kendt eller ny, og hvilken familie hører de til.  Ingen database."""
from __future__ import annotations

import re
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


# ---------------------------------------------------------------- familier (N4, N5, N6)

_IKKE_BARN = re.compile(r"adopt|(?:pleje|sted)(?:b[aø]rn|søn|sønner|datter|døtre)\b", re.I)
_UDEN_FOR = ("ikke_oprettet", "kun_oplysning")


def afgoer_familier(eksport: dict, personer: list[dict], basis: dict, svar: dict) -> tuple[list[dict], list[dict]]:
    """Familierne, listen rører, og hver relation i eksporten (samme rækkefølge) med sit udfald og sin familie.

    En familie er `findes`, `udvid`, `opret` eller `kort`; `boern` er dem, der kommer til, med rolle og slægt.  `partnere` og `boern`
    bruger personernes `id`.  Barnets anden forælder findes af alle listens bånd til barnet, ellers `kuld`, ellers forælderens
    eneste ægteskab; ellers er det et kort."""
    raekke = {k: r for r in personer for k in r["noegler"]}
    person = {r["id"]: r for r in personer}
    vores = {p["id"]: p for p in basis["personer"]}
    vore_familier = {f["id"]: f for f in basis["familier"]}
    alle = _personer(eksport)
    tekst = {p["record_key"]: p["tekst"] for p in eksport["poster"]}
    rel = [{"nr": nr, "type": r["type"], "fra": r["fra"], "til": r["til"], "udfald": None, "grund": None, "familie_id": None, "svar": []}
           for nr, r in enumerate(eksport["relationer"])]
    fam: dict[str, dict] = {}
    ny_slaegt: dict[str, str | None] = {}

    def familie(fid: str) -> dict:
        if fid not in fam:
            if fid not in vore_familier:
                raise TillaegFejl(f"SVAR_UGYLDIGT:{fid}")
            fam[fid] = {"udfald": "findes", "familie_id": fid, "partnere": list(vore_familier[fid]["partnere"]), "boern": [],
                        "bevis": [], "virkning": [], "relationer": []}
        return fam[fid]

    def har(p: str) -> list[str]:
        return [f["id"] for f in basis["familier"] if p in f["partnere"]] + [
            f["familie_id"] for f in fam.values() if f["udfald"] == "opret" and p in f["partnere"]]

    def parrets(r: dict, a: str, b: str, fid: str) -> dict | None:
        """Den ene familie, der har a og b som par.  Er en af dem ny, oprettes den; er begge kendte, afgør et menneske det."""
        hits = [f for f in har(a) if f in har(b)]
        if len(hits) == 1:
            return familie(hits[0])
        alene = [f["id"] for f in basis["familier"] if len(f["partnere"]) == 1 and f["partnere"][0] in (a, b)]
        if hits:
            s = _spoerg(r, svar, "FLERE_FAMILIER", [a, b], ["familie", "kun_oplysning"], mod=hits)
        elif a in vores and b in vores:
            s = _spoerg(r, svar, "IKKE_ET_PAR", [a, b], ["opret", "kun_oplysning"])
        elif alene:                 # vi har børnene, men ikke hvem de er med
            s = _spoerg(r, svar, "FAMILIE_MED_EN_PARTNER", [a, b], ["opret", "kun_oplysning"], mod=alene)
        else:
            s = {"valg": "opret"}
        if not s or s["valg"] == "kun_oplysning":
            r["udfald"] = r["udfald"] or "kun_oplysning"
            return None
        if s["valg"] == "familie":
            if s.get("vaerdi") not in hits:
                raise TillaegFejl(f"SVAR_UGYLDIGT:{r['svar'][-1]['id']}")
            return familie(s["vaerdi"])
        fam[fid] = {"udfald": "opret", "familie_id": fid, "partnere": [a, b], "boern": [], "bevis": [], "virkning": [], "relationer": []}
        return fam[fid]

    def uden_for(r: dict, *ps: dict) -> bool:
        """En af personerne kommer ikke med, eller er selv et kort: så følger relationen med."""
        for p in sorted(ps, key=lambda p: p["udfald"] == "kort"):
            if p["udfald"] in _UDEN_FOR:
                r |= {"udfald": p["udfald"], "grund": "AEGTEFAELLE_UDEN_NAVN" if p["udfald"] == "kun_oplysning" else "PERSON_IKKE_OPRETTET"}
                return True
            if p["udfald"] == "kort":
                _venter(r, p)
                return True
        return False

    def koen(p: str) -> str | None:
        kilder = [n["koen"] for n in vores[p]["noder"]] if p in vores else [alle[k]["koen"] for k in person[p]["noegler"]]
        return next((k for k in kilder if k in ("mand", "kvinde")), None)

    def slaegt_af(p: str) -> str | None:
        return vores[p]["slaegt"] if p in vores else ny_slaegt.get(p)

    def faderens(par: list[str]) -> str | None:
        far = [p for p in par if koen(p) == "mand"]
        return slaegt_af(far[0]) if len(far) == 1 else None

    def saet_barn(f: dict, bid: str, rolle: str, slaegt: str | None, bevis: dict) -> None:
        f["boern"].append({"id": bid, "rolle": rolle, "slaegt": slaegt})
        f["bevis"].append(bevis)
        f["udfald"] = "udvid" if f["udfald"] == "findes" else f["udfald"]
        ny_slaegt[bid] = slaegt

    for u in rel:
        if u["type"] == "ægteskab":
            if u["til"] is None:
                u |= {"udfald": "kun_oplysning", "grund": "AEGTEFAELLE_IKKE_NAEVNT"}
            elif not uden_for(u, a := raekke[u["fra"]], b := raekke[u["til"]]) and (f := parrets(u, a["id"], b["id"], u["til"])):
                u["familie_id"] = f["familie_id"]
    for r in personer:              # »den løse person er barn i denne familie«
        for s in r["svar"]:
            if r["udfald"] == "ny" and s["id"].startswith("UDEN_BAAND:") and s.get("vaerdi"):
                f = familie(s["vaerdi"])
                saet_barn(f, r["id"], "barn", faderens(f["partnere"]), {"noegle": r["noegler"][0], "regel": "svar", "grundlag": ["svar"]})

    af_barn: dict[str, list[dict]] = {}
    for x in baand(eksport):
        af_barn.setdefault(raekke[x["barn"]]["id"], []).append(x)

    def anden(xs: list[dict], ps: list[str]) -> tuple[dict | None, str | None]:
        """(den anden forælders række, reglen).  Rækken kan selv være et kort."""
        if len(ps) == 2:
            return person[ps[1]], "forældrenote" if all(x["regel"] == "forældrenote" for x in xs) else "flere bånd"
        if len(ps) > 2:
            return None, None
        kuld = next((x for x in xs if x["kuld"]), None)
        viet = [r for r in eksport["relationer"] if r["type"] == "ægteskab" and (
            (r["fra"], r["nr"]) == (kuld["foraelder"], kuld["kuld"]) if kuld else r["fra"] in person[ps[0]]["noegler"])]
        med = {raekke[r["til"]]["id"] if r["til"] else None for r in viet}
        if len(med) != 1 or None in med or (p := person[med.pop()])["udfald"] in _UDEN_FOR:
            return None, None
        return p, "kuld" if kuld else "eneste ægteskab"

    def barnets(r: dict, b: dict, xs: list[dict]) -> dict | None:
        """Familien, barnet hører til; None, når r er et kort, kun en oplysning eller allerede findes."""
        bid, ps = b["id"], list(dict.fromkeys(raekke[x["foraelder"]]["id"] for x in xs))
        p2, regel = anden(xs, ps)
        if uden_for(r, *[person[p] for p in ps], *([p2] if p2 else [])):
            return None
        par = list(dict.fromkeys(ps + ([p2["id"]] if p2 else [])))
        if bid in vores:
            krav = set(par if regel == "kuld" else ps)
            hos = [f for f in basis["familier"] if krav <= set(f["partnere"]) and bid in f["boern"] + f["boern_uvist"]]
            hos = [f for f in hos if set(par) <= set(f["partnere"])] or hos
            if hos:
                r |= {"udfald": "findes", "grund": None if len(hos) == 1 else "AEGTESKAB_UVIST"}
                return familie(hos[0]["id"]) if len(hos) == 1 else None
            s = _spoerg(r, svar, "NYT_BAAND_TIL_KENDT", [bid, *krav], ["godkend", "kun_oplysning"])
            if not s or s["valg"] == "kun_oplysning":
                r["udfald"] = r["udfald"] or "kun_oplysning"
                return None
        f = None
        if not regel:
            mod = sorted({f for p in ps for f in har(p)})
            s = _spoerg(r, svar, "ANDEN_FORAELDER_UVIS", [bid, *ps], ["familie", "kun_oplysning"], mod=mod)
            if not s or s["valg"] == "kun_oplysning":
                r["udfald"] = r["udfald"] or "kun_oplysning"
                return None
            if s.get("vaerdi") not in mod:
                raise TillaegFejl(f"SVAR_UGYLDIGT:{r['svar'][-1]['id']}")
            f, regel = familie(s["vaerdi"]), "svar"
            par = f["partnere"]
        rolle, slaegt = "barn", None
        spoergsmaal = []
        if not any(k in tekst for p in par if p in person for k in person[p]["noegler"]):
            spoergsmaal.append(("FORAELDER_UDEN_POST", ["godkend"]))
        if any(_IKKE_BARN.search(tekst.get(k, "")) for p in [bid, *par] if p in person for k in person[p]["noegler"]):
            spoergsmaal.append(("IKKE_ALMINDELIGT_BARN", ["barn", "adoptivbarn", "plejebarn", "stedbarn"]))
        for grund, valg in spoergsmaal:
            s = _spoerg(r, svar, grund, [bid, *ps], [*valg, "kun_oplysning"])
            if not s or s["valg"] == "kun_oplysning":
                r["udfald"] = r["udfald"] or "kun_oplysning"
                return None
            rolle = s["valg"] if s["valg"] != "godkend" else rolle
        if bid not in vores and rolle in ("barn", "adoptivbarn") and not (slaegt := faderens(par)):
            s = _spoerg(r, svar, "SLAEGT_IKKE_GENNEM_FAREN", [bid, *ps], ["med_slaegt", "uden_slaegt", "kun_oplysning"])
            if not s or s["valg"] == "kun_oplysning":
                r["udfald"] = r["udfald"] or "kun_oplysning"
                return None
            slaegt = basis["slaegtsnavne"][0] if s["valg"] == "med_slaegt" else None
        f = f or parrets(r, *par, f"{b['noegler'][0]}/f")
        if f:
            saet_barn(f, bid, rolle, slaegt, {"noegle": xs[0]["barn"], "regel": regel, "grundlag": sorted({x["regel"] for x in xs})})
        return f

    def behandl(bid: str) -> None:
        xs = af_barn.pop(bid, [])
        for x in xs:                # en ny fars slægt skal være afgjort før barnets
            behandl(raekke[x["foraelder"]]["id"])
        xs = [x for x in xs if raekke[x["foraelder"]]["udfald"] not in _UDEN_FOR or not uden_for(rel[x["nr"]], raekke[x["foraelder"]])]
        if not xs:
            return
        r: dict = {"udfald": None, "grund": None, "familie_id": None, "svar": []}
        b = person[bid]
        if not uden_for(r, b) and (f := barnets(r, b, xs)):
            r["familie_id"] = f["familie_id"]
        for x in xs:
            rel[x["nr"]] |= r

    for bid in list(af_barn):
        behandl(bid)

    i_baand = {x["nr"]: x for x in baand(eksport)}
    ventende: dict[tuple, dict] = {}
    for u in rel:
        if u["udfald"] is None and u["familie_id"] is None:
            u |= {"udfald": "kun_oplysning", "grund": "FJERNT_SLAEGTSKAB"}
        elif u["udfald"] == "kort":
            x = i_baand.get(u["nr"])
            barn = x and raekke[x["barn"]]["id"]
            f = ventende.setdefault((u["kort_id"], barn), {
                "udfald": "kort", "grund": u["grund"], "kort_id": u["kort_id"], "familie_id": None, "partnere": [],
                "boern": [{"id": barn, "rolle": None, "slaegt": None}] if barn else [], "bevis": [], "virkning": [], "relationer": []})
            f["partnere"] += [i for i in (raekke[k]["id"] for k in ([x["foraelder"]] if x else [u["fra"], u["til"]]))
                              if i not in f["partnere"]]
            f["relationer"].append(u["nr"])
        elif u["familie_id"]:
            u["udfald"] = u["udfald"] or fam[u["familie_id"]]["udfald"]
            if u["type"] == "ægteskab" and u["udfald"] == "udvid":
                u["udfald"] = "findes"          # vielsen har vi; det er barnet, der er nyt
            fam[u["familie_id"]]["relationer"].append(u["nr"])
    for f in fam.values():
        f["virkning"] = _virkning(f, person, basis)
    return [*fam.values(), *ventende.values()], rel


def _virkning(f: dict, person: dict[str, dict], basis: dict) -> list[str]:
    """Det, basis kan forudsige (N6).  Hvad gæster faktisk mister, måles i databasen."""
    if f["udfald"] == "findes":
        return []
    ud = []
    if any(person.get(i, {}).get("levende") for i in [*f["partnere"], *(b["id"] for b in f["boern"])]):
        ud.append("ny_levende_i_familien")
    kendte = {p["id"] for p in basis["personer"]} & set(f["partnere"])
    if f["udfald"] == "opret" and kendte:
        ud.append("ny_familie_hos_kendt")
    andre = [g for g in basis["familier"] if kendte & set(g["partnere"]) and (g["boern"] or g["boern_uvist"])]
    if f["boern"] and andre and not any(g["id"] == f["familie_id"] and g["boern"] for g in andre):
        ud.append("foraelder_faar_flere_familier_med_boern")
    return ud


# ---------------------------------------------------------------- planen

def laeg_plan(eksport: dict, sammenligning: dict, basis: dict, svar: dict | None = None) -> dict:
    svar = svar or {}
    personer = afgoer_personer(eksport, sammenligning, basis, svar)
    familier, relationer = afgoer_familier(eksport, personer, basis, svar)
    raekker = [*personer, *relationer]
    if tabt := set(svar) - {s["id"] for r in raekker for s in r["svar"]}:
        raise TillaegFejl(f"SVAR_RAMMER_IKKE:{len(tabt)}")
    kort: dict[str, dict] = {}
    for r in raekker:
        if "kort" in r:
            kort.setdefault(r["kort"]["id"], r.pop("kort"))
    return {"format": FORMAT, "udgave": eksport["udgave"], "personer": personer, "familier": familier,
            "relationer": relationer, "kort": [kort[k] for k in sorted(kort)],
            "optaelling": {k: dict(Counter(r["udfald"] for r in v)) for k, v in (
                ("personer", personer), ("familier", familier), ("relationer", relationer))}}

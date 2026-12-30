#!/usr/bin/env python3
"""Afgør, hvad en præsensliste betyder for dem, vi har: hvem er kendt eller ny, hvilken familie hører de til, og hvad er nyt om dem.

  presens_tillaeg.py importklar.json --poster poster.json --basis basis.json --sammenligning sammenligning.json
                     [--svar svar.json] --ud tillaeg.json

Ingen database og ingen model.  Planen (`daa-presens-tillaeg/1`) giver hver person, relation og påstand i listen netop ét udfald.
Tvivl er et **kort**, og et kort bliver aldrig til »ny« uden et svar.

`svar.json` er {basis_sha256, eksport_sha256, kort: {id: {valg, vaerdi?}}}; ret den, og kør igen, til der ingen kort er.  Er nogen holdt
ude med `presens_eksport.py --udelad`, bindes svarene til eksporten uden valgene (`svar_sum`), så de overlever.  »Det er
samme person som …« skrives kun i `kobling.json`; kør så `presens_sammenlign.py` igen, og kortet er væk.  Det, næste liste skal holdes
op mod, laves først af `presens_tillaeg_ark.py godkend`.  Stdout er kun antal; filerne skrives privat (0600), og bopæl kommer aldrig med.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

from presens_basis import FORMAT as BASIS_FORMAT
from presens_basis import TillaegFejl, adelstitler, paa_identitet, skriv
from presens_eksport import FORMAT as EKSPORT_FORMAT
from presens_eksport import UDELADT, _aabne_ord, _bopaele, _bopaelsord, _glat, _ord, _roerer
from presens_parser import TITEL, laes_dato
from presens_sammenlign import (_TITELORD, _aarsafstand, _dag, _faelles_navn, _i_prosa, _med_foedenavn, _stilling_noegle,
                                bedoem, fakta, fold, lydnoegle, navneled, noder_af_liste)

FORMAT = "daa-presens-tillaeg/1"


# ---------------------------------------------------------------- kort og svar

#: valg, der kommer an på, hvad vi har; et gammelt svar kan nævne et, der ikke længere er der
_SKIFTENDE_VALG = {"MULIGT_TRAEF": ("kendt", "ny", "kun_oplysning", "ikke_oprettet"), "MULIG_DUBLET": ("ny", "kun_oplysning", "ikke_oprettet"),
                   "NY_ADELSTITEL": ("nyt_faktum", "aendret")}


class _Udgaaet(Exception):
    """Svaret med dette kort-id peger på noget, der ikke længere er en mulighed; `laeg_plan` stiller kortet igen."""


def _spoerg(r: dict, svar: dict, grund: str, noegler: list[str], valg: list[str], **mere) -> dict | None:
    """Svaret på et spørgsmål om rækken.  Uden svar bliver rækken et kort, og resultatet er None.  Kortets id er grund + nøgler,
    så det er det samme i næste runde.  »kobling« er intet svar: det skrives i `kobling.json`, og så findes kortet ikke længere."""
    noegler = sorted(set(noegler))
    kid = f"{grund}:{'+'.join(noegler)}"
    s = svar.get(kid)
    if s is None:
        r |= {"udfald": "kort", "grund": grund, "kort_id": kid, "kort": {"id": kid, "grund": grund, "noegler": noegler, "valg": valg} | mere}
        return None
    if s.get("valg") not in {*valg, *_SKIFTENDE_VALG.get(grund, ())} - {"kobling", "udelad"}:      # begge skrives i egne filer
        raise TillaegFejl(f"SVAR_UGYLDIGT:{kid}")
    if s["valg"] not in valg or s["valg"] in ("kendt", "familie") and s.get("vaerdi") not in mere["mod"]:
        raise _Udgaaet(kid)
    r["svar"].append({"id": kid} | s)
    return s


def _noegler(*personer: dict) -> list[str]:
    """Personerne i et kort-id: hver med både sit id og sine poster i listen.  Rettes en kobling, er spørgsmålet et andet, og det gamle
    svar rammer ikke."""
    return [x for r in personer for x in (r["id"], *r["noegler"])]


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
    """Kan to personer være den samme?  Samme fødselsdag og et fælles navn, eller samme fulde navn, medmindre årstallene udelukker det:
    en dato kan være trykt forkert, så højst ét års forskel er ingen udelukkelse."""
    if _dag(a["foedsel"]) and _dag(a["foedsel"]) == _dag(b["foedsel"]) and _faelles_navn(a, b):
        return True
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


def _naere(eksport: dict, basis: dict, identitet: dict[str, int]) -> tuple[dict[int, set[int]], dict[int, set[tuple[int, str | None]]]]:
    """(barn → forældre, ægtefælle → {(gift med, år)}), i identiteter og af både basis og listen; året kan mangle."""
    foraeldre: dict[int, set[int]] = {}
    gift: dict[int, set[tuple[int, str | None]]] = {}
    paa_id = {p["id"]: identitet[p["noder"][0]["id"]] for p in basis["personer"]}
    baandene = [(b, p) for f in basis["familier"] for b in f["boern"] + f["boern_uvist"] for p in f["partnere"]]
    for b, p in [(paa_id[b], paa_id[p]) for b, p in baandene] + [(identitet[x["barn"]], identitet[x["foraelder"]]) for x in baand(eksport)]:
        foraeldre.setdefault(b, set()).add(p)
    vielser = [(n["partner_til"], n["id"], (n.get("viet") or {}).get("min")) for k in ("personer", "fravalgte") for p in basis[k] for n in p["noder"]
               if n.get("partner_til") and n["navn"]]
    vielser += [(r["fra"], r["til"], r["date_min"]) for r in eksport["relationer"] if r["type"] == "ægteskab" and r["til"]]
    for a, b, dag in vielser:
        if a in identitet:
            for x, y in ((a, b), (b, a)):
                gift.setdefault(identitet[x], set()).add((identitet[y], dag and dag[:4]))
    return foraeldre, gift


def afgoer_personer(eksport: dict, sammenligning: dict, basis: dict, svar: dict, loese: frozenset = frozenset()) -> list[dict]:
    """Én række pr. person i listen: `kendt`, `ny`, `kort`, `ikke_oprettet` eller `kun_oplysning` (en ægtefælle uden navn).

    `id` er personens id i basis, også for den, der først kommer til nu.  `levende` er listens svar for en ny og null for alle
    andre: hos en, vi har, røres feltet ikke.  Siger listen, at en kendt er død, og ved vi det ikke, er `doedsfald` sand (N7).
    Har den ene af to poster et dødstegn og den anden ikke, er det et kort; en kendt er stadig `kendt`, for det er kun tegnet, der er uvist.
    `loese` er dem, hvis bånd til en kendt faldt væk ved et svar om familien.  Er en person koblet sammen med sin egen ægtefælle,
    forælder eller overhovedets søskende, er koblingen forkert, og planen stopper."""
    identitet = sammenligning["identitet"]
    alle = _personer(eksport)
    if set(alle) - set(identitet):
        raise TillaegFejl("NODE_UDEN_IDENTITET")
    for a, b in [(x["fra"], x["til"]) for x in eksport["relationer"] if x["til"]] + [(x["barn"], x["foraelder"]) for x in baand(eksport)]:
        if identitet[a] == identitet[b]:
            raise TillaegFejl(f"KOBLET_MED_SIN_EGEN_FAMILIE:{a}")
    grupper: dict[int, list[str]] = {}
    for k in alle:
        grupper.setdefault(identitet[k], []).append(k)
    kendte, fravalgte = (paa_identitet(basis[k], identitet) for k in ("personer", "fravalgte"))
    noder = {i: [_som_node(alle[k]) for k in ks] for i, ks in grupper.items()}
    slaegt = slaegtsord(basis)
    vores = {n["id"] for p in basis["personer"] for n in p["noder"]}
    samlet: dict[int, list[dict]] = {}          # alt, vi ved om hver: basis og listens egne poster, hvor en kendt kan have fået et nyt navn
    for i, ps in [*kendte.items(), *fravalgte.items()]:
        samlet.setdefault(i, []).extend(n for p in ps for n in p["noder"])
    for i, ns in noder.items():
        samlet.setdefault(i, []).extend(ns)
    foraeldre, gift = _naere(eksport, basis, identitet)

    def dublet(i: int, j: int) -> bool:
        """Er det muligvis den samme?  Navn og dato, samme ægtefælle og vielsesår, eller et fælles navn med et andet barn af samme
        forælder eller en anden, der er gift med den samme.  Ens egen forælder, barn eller ægtefælle er det aldrig."""
        viet, ogsaa_viet = gift.get(i, set()), gift.get(j, set())
        if j in foraeldre.get(i, ()) or i in foraeldre.get(j, ()) or j in {p for p, _ in viet}:
            return False
        if any(_ligner(a, b, slaegt) for a in noder[i] for b in samlet[j]):
            return True
        if any(aar for _, aar in viet & ogsaa_viet):
            return True
        return bool(foraeldre.get(i, set()) & foraeldre.get(j, set()) or {p for p, _ in viet} & {p for p, _ in ogsaa_viet}) and any(
            _faelles_navn(a, b) for a in noder[i] for b in samlet[j])

    def ref(i: int) -> list[str]:
        return [p["id"] for p in kendte.get(i, []) + fravalgte.get(i, [])] or grupper.get(i, [])[:1]

    muligt: dict[int, set[str]] = {}
    udeladte = _udeladte(eksport)
    # den slettede kan også stå i en andens post; bliver den node tilbage, kommer personen ind igen som ny
    valgte = {identitet[k] for k in (eksport.get("udeladt") or {}).get("valgte", []) if k in identitet}
    if ogsaa := sorted(k for k in alle if identitet[k] in valgte):
        raise TillaegFejl("UDELADT_ANDEN_NODE:" + ",".join(ogsaa))
    ude = {j for j in set(identitet.values()) if udeladte and {k for k, v in identitet.items() if v == j} <= udeladte}
    for m in sammenligning["mulige"]:
        i, j = identitet[m["node"]], m["identitet"]
        if m["node"] in udeladte or j in ude:
            continue
        if i != j and m["node"] in alle:
            muligt.setdefault(i, set()).update(ref(j))
        elif i != j and m["node"] in vores and j in grupper:
            muligt.setdefault(j, set()).update(ref(i))

    def er_doed(r: dict) -> bool:
        tegn = {alle[k]["levende_pr_udgave"] for k in r["noegler"]}
        if not {True, False} <= tegn:
            return False in tegn
        s = _spoerg(r, svar, "LEVENDE_ELLER_DOED", _noegler(r), ["levende", "doed"])
        return bool(s) and s["valg"] == "doed"
    ud: dict[int, dict] = {}
    for i, ks in grupper.items():
        vi = kendte.get(i, [])
        r = ud[i] = {"id": (ref(i) or ks)[0], "noegler": ks, "udfald": None, "basis_id": None, "grund": None, "levende": None,
                     "doedsfald": False, "svar": []}
        if vi:
            if len(vi) > 1:
                s = _spoerg(r, svar, "MULIGT_TRAEF", [*ks, *(p["id"] for p in vi)], ["kendt"], mod=[p["id"] for p in vi])
                if s is None:
                    continue
                vi = [p for p in vi if p["id"] == s["vaerdi"]]
            r["id"] = vi[0]["id"]
            r["doedsfald"] = not vi[0]["doed"] and er_doed(r)
            r |= {"udfald": "kendt", "basis_id": r["id"]}
            continue
        if i in fravalgte:
            r |= {"udfald": "ikke_oprettet", "grund": "FRAVALGT_TIDLIGERE"}
            continue
        navnloes = not any(n["navn"] for n in noder[i])
        dubletter = [x for j in samlet if j != i and dublet(i, j) for x in ref(j)]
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
            if navnloes:
                r |= {"udfald": "kun_oplysning", "grund": "UDEN_NAVN"}
                continue
            r["udfald"] = "ny"
            doed = er_doed(r)
            if r["udfald"] == "ny":
                r["levende"] = not doed
    slettede = basis.get("slettede", [])
    if slettede:
        _tidligere_slettet(eksport, identitet, ud, kendte, slettede, svar)
    fravaelg = ["udelad"] if slettede else []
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
        if r["udfald"] == "ny" and (i not in faste or r["id"] in loese):
            levende = r["levende"]
            r["levende"] = None
            s = _spoerg(r, svar, "UDEN_BAAND", grupper[i], ["ny", "ikke_oprettet", "kobling", *fravaelg])
            if s:
                r |= {"udfald": s["valg"], "levende": levende if s["valg"] == "ny" else None}
    return list(ud.values())


def _tidligere_slettet(eksport: dict, identitet: dict[str, int], raekker: dict[int, dict], kendte: dict, slettede: list[dict],
                       svar: dict) -> None:
    """En ny, der står i samme rolle til en kendt som en slettet tekst, er altid et kort.  Vi husker ikke, hvem der blev slettet."""
    gift = [x for x in eksport["relationer"] if x["type"] == "ægteskab" and x["til"]]
    boern = [(x["barn"], x["foraelder"]) for x in baand(eksport)]
    # også forælderens ægtefælle (kuldets, når bogen siger det): hellere et kort for meget end en slettet, der kommer igen
    boern += [(x["barn"], v["til"]) for x in baand(eksport) for v in gift
              if v["fra"] == x["foraelder"] and x["kuld"] in (None, v["nr"])]
    par = [(a, "barn", b) for a, b in boern] + [(b, "forælder", a) for a, b in boern]
    par += [(a, "ægtefælle", b) for x in gift for a, b in ((x["fra"], x["til"]), (x["til"], x["fra"]))]
    for i, r in raekker.items():
        if r["udfald"] != "ny":
            continue
        hits = [(p["id"], rolle, s["udgave"]) for a, rolle, b in par if identitet[a] == i for p in kendte.get(identitet[b], [])
                for s in slettede if (s["kendt"], s["rolle"]) == (p["id"], rolle)]
        if not hits:
            continue
        levende = r["levende"]
        r["levende"] = None
        kendt = sorted({h[0] for h in hits})
        s = _spoerg(r, svar, "TIDLIGERE_SLETTET", [*_noegler(r), *kendt], ["ny", "udelad"], egne=list(r["noegler"]), kendt=kendt,
                    rolle=sorted(h[1] for h in hits)[0], udgaver=sorted({h[2] for h in hits}))
        if s:
            r |= {"udfald": "ny", "levende": levende}


# ---------------------------------------------------------------- familier (N4, N5, N6)

# Også sammensætninger, bøjninger, bindestreger og forkortelser. En markør i en
# anden post er kun et varsel. I barnets egen post er den et ubetinget nej.
# »Samme sted d. 4. maj« og »St. D. 1980« er ikke stedbørn, så et løst »sted«
# og en forkortelse foran et tal eller et stort bogstav tæller ikke.
_BARNEORD = r"(?:barn|børn|søn|datter|døtr|øtr)"
_IKKE_BARN = re.compile(
    rf"adopt|\b(?:pleje|sted|stif|pap)(?:\s?[‐‑–-]\s?)?(?:{_BARNEORD}|[bsd]\.)"
    rf"|\b(?:pleje|(?<!samme )sted)\s+{_BARNEORD}"
    rf"|\b(?:pl|plej|st)\.[\s‐‑–-]*(?:{_BARNEORD}|(?-i:[bsd])\.(?!\s*\d))", re.I)


def ikke_barn(tekst: str) -> bool:
    return bool(_IKKE_BARN.search(tekst))


def udelukkelse(eksport: dict, noegler: list[str]) -> str | None:
    """Et barn med en forælder kun i en note får ikke en anden forælder ved gæt."""
    egne = set(noegler)
    if any(ikke_barn(p["tekst"]) for p in eksport["poster"] if p["record_key"] in egne):
        return "IKKE_ALMINDELIGT_BARN"
    noter = {k for k, q in _personer(eksport).items() if q["rolle"] == "forælder"}
    if egne <= noter or any(x["barn"] in egne and x["foraelder"] in noter for x in baand(eksport)):
        return "FORAELDER_UDEN_POST"
    return None


def tillaegsvalg(grund: str) -> list[str]:
    return ["kun_oplysning"] if grund in ("IKKE_ET_PAR", "NYT_BAAND_TIL_KENDT") else ["opret", "kun_oplysning"]


def familienoegle(ny: str) -> str:
    """Familien skrives på den nye persons kort, med personens egen nøgle."""
    return ny


_UDEN_FOR = ("ikke_oprettet", "kun_oplysning")


def afgoer_familier(eksport: dict, personer: list[dict], basis: dict, svar: dict) -> tuple[list[dict], list[dict]]:
    """Familierne, listen rører, og hver relation i eksporten (samme rækkefølge) med sit udfald og sin familie.

    En familie er `findes`, `udvid`, `opret` eller `kort`; `boern` er dem, der kommer til, med rolle og slægt.  `partnere` og `boern`
    bruger personernes `id`.  Barnets anden forælder findes af alle listens bånd til barnet, ellers `kuld`, ellers forælderens
    eneste ægteskab; ellers er det et kort."""
    raekke = {k: r for r in personer for k in r["noegler"]}
    person = {r["id"]: r for r in personer}
    vores = {p["id"]: p for p in basis["personer"]}
    udeladte = _udeladte(eksport)
    vore_familier = {f["id"]: f for f in basis["familier"]}
    alle = _personer(eksport)
    tekst = {p["record_key"]: p["tekst"] for p in eksport["poster"]}
    rel = [{"nr": nr, "type": r["type"], "fra": r["fra"], "til": r["til"], "udfald": None, "grund": None, "familie_id": None, "svar": []}
           for nr, r in enumerate(eksport["relationer"])]
    fam: dict[str, dict] = {}
    ny_slaegt: dict[str, str | None] = {}
    aabne: dict[str, dict] = {}         # nye, hvis eget bånd er et kort: deres børns slægt kan ikke afgøres endnu

    def familie(fid: str) -> dict:
        if fid not in fam:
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
        par = _noegler(person[a], person[b])
        alene = [f["id"] for f in basis["familier"] if len(f["partnere"]) == 1 and f["partnere"][0] in (a, b)]
        if hits:
            s = _spoerg(r, svar, "FLERE_FAMILIER", par, ["familie", "kun_oplysning"], mod=hits)
        elif a in vores and b in vores:
            s = _spoerg(r, svar, "IKKE_ET_PAR", par, tillaegsvalg("IKKE_ET_PAR"))
        elif alene:                 # vi har børnene, men ikke hvem de er med
            boern = {x["barn"] for x in baand(eksport) if raekke[x["foraelder"]]["id"] in (a, b)}
            kendt_barn = any(raekke[k]["id"] in vore_familier[i]["boern"] + vore_familier[i]["boern_uvist"] for i in alene for k in boern)
            s = _spoerg(r, svar, "FAMILIE_MED_EN_PARTNER", par, ["kun_oplysning"] if kendt_barn else tillaegsvalg("FAMILIE_MED_EN_PARTNER"), mod=alene)
        else:
            s = {"valg": "opret"}
        if not s or s["valg"] == "kun_oplysning":
            r["udfald"] = r["udfald"] or "kun_oplysning"
            return None
        if s["valg"] == "familie":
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
        # det, vi har, går forud; listen svarer, når vi ikke kender kønnet
        kilder = [n["koen"] for n in vores[p]["noder"]] if p in vores else []
        kilder += [alle[k]["koen"] for k in person[p]["noegler"]] if p in person else []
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
                if s["vaerdi"] not in {*vore_familier, *fam}:
                    raise _Udgaaet(s["id"])
                f = familie(s["vaerdi"])
                saet_barn(f, r["id"], "barn", faderens(f["partnere"]), {"noegle": r["noegler"][0], "regel": "svar", "grundlag": ["svar"]})

    af_barn: dict[str, list[dict]] = {}
    for x in baand(eksport):
        af_barn.setdefault(raekke[x["barn"]]["id"], []).append(x)

    def anden(xs: list[dict], ps: list[str], tabt: bool) -> tuple[dict | None, str | None]:
        """(den anden forælders række, reglen).  Rækken kan selv være et kort.  Nævner bogen en forælder, der ikke kommer med
        (`tabt`), er det ham eller hende, der er den anden; så må ægteskaberne ikke pege på en tredje."""
        if len(ps) == 2:
            return person[ps[1]], "forældrenote" if all(x["regel"] == "forældrenote" for x in xs) else "flere bånd"
        if tabt or len(ps) > 2:
            return None, None
        kuld = next((x for x in xs if x["kuld"]), None)
        viet = [r for r in eksport["relationer"] if r["type"] == "ægteskab" and (
            (r["fra"], r["nr"]) == (kuld["foraelder"], kuld["kuld"]) if kuld else r["fra"] in person[ps[0]]["noegler"])]
        # er et af forælderens ægteskaber taget ud, kan det være den anden forælder; så gættes der ikke på et andet
        if not kuld and any(k.startswith(f"{n}/v") for n in person[ps[0]]["noegler"] for k in udeladte):
            return None, None
        med = {raekke[r["til"]]["id"] if r["til"] else None for r in viet}
        if len(med) != 1 or None in med or (p := person[med.pop()])["udfald"] in _UDEN_FOR:
            return None, None
        return p, "kuld" if kuld else "eneste ægteskab"

    def barnets(r: dict, b: dict, xs: list[dict], tabt: bool) -> dict | None:
        """Familien, barnet hører til; None, når r er et kort, kun en oplysning eller allerede findes."""
        bid, ps = b["id"], list(dict.fromkeys(raekke[x["foraelder"]]["id"] for x in xs))
        navne = _noegler(b, *(person[p] for p in ps))
        p2, regel = anden(xs, ps, tabt)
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
            s = _spoerg(r, svar, "NYT_BAAND_TIL_KENDT", _noegler(b, *(person[p] for p in krav)), tillaegsvalg("NYT_BAAND_TIL_KENDT"))
            if not s or s["valg"] == "kun_oplysning":
                r["udfald"] = r["udfald"] or "kun_oplysning"
                return None
        f = None
        if not regel:
            mod = sorted({f for p in ps for f in har(p)})
            s = _spoerg(r, svar, "ANDEN_FORAELDER_UVIS", navne, ["familie", "kun_oplysning"], mod=mod)
            if not s or s["valg"] == "kun_oplysning":
                r["udfald"] = r["udfald"] or "kun_oplysning"
                return None
            f, regel = familie(s["vaerdi"]), "svar"
            par = f["partnere"]
        rolle, slaegt = "barn", None
        spoergsmaal = []
        if any(ikke_barn(tekst.get(k, "")) for p in par if p in person for k in person[p]["noegler"]):
            spoergsmaal.append(("IKKE_ALMINDELIGT_BARN", ["barn"]))
        for grund, valg in spoergsmaal:
            s = _spoerg(r, svar, grund, navne, [*valg, "kun_oplysning"])
            if not s or s["valg"] == "kun_oplysning":
                r["udfald"] = r["udfald"] or "kun_oplysning"
                return None
            rolle = s["valg"] if s["valg"] != "godkend" else rolle
        if bid not in vores and not (slaegt := faderens(par)):
            if venter := next((aabne[p] for p in par if p in aabne), None):
                return _venter(r, venter)
            s = _spoerg(r, svar, "SLAEGT_IKKE_GENNEM_FAREN", navne, ["uden_slaegt", "kun_oplysning"])
            if not s or s["valg"] == "kun_oplysning":
                r["udfald"] = r["udfald"] or "kun_oplysning"
                return None
        f = f or parrets(r, *par, familienoegle(next((p for p in par if p not in vores), bid)))
        if f:
            saet_barn(f, bid, rolle, slaegt, {"noegle": xs[0]["barn"], "regel": regel, "grundlag": sorted({x["regel"] for x in xs})})
        return f

    def behandl(bid: str) -> None:
        xs = af_barn.pop(bid, [])
        for x in xs:                # en ny fars slægt skal være afgjort før barnets
            behandl(raekke[x["foraelder"]]["id"])
        alle_baand = len(xs)
        xs = [x for x in xs if raekke[x["foraelder"]]["udfald"] not in _UDEN_FOR or not uden_for(rel[x["nr"]], raekke[x["foraelder"]])]
        if not xs:
            return
        r: dict = {"udfald": None, "grund": None, "familie_id": None, "svar": []}
        b = person[bid]
        if not uden_for(r, b) and (f := barnets(r, b, xs, len(xs) < alle_baand)):
            r["familie_id"] = f["familie_id"]
        if r["udfald"] == "kort":
            aabne[bid] = r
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


# ---------------------------------------------------------------- oplysninger (T3, T4, N7)

_KUN_I_TEKSTEN = ("kaldenavn", "andet_kaldenavn", "foedenavn", "til", "orden")
_KODE = {"fødsel": "FOEDSEL", "død": "DOED"}
_RANG = ("bekraeftet", "modstrid", "mere_praecis", "aendret")       # en modstrid med én kilde må ikke skjules af en, der ved mindre
#: (udfald, nuance, den node, oplysningen er holdt op mod, grund)
Dom = tuple[str, "str | None", "str | None", "str | None"]
NYT: Dom = ("nyt_faktum", None, None, None)


def _bedst(domme: list[tuple]) -> Dom | None:
    """Det bedste svar gælder; ved ens rang det uden forbehold, og er alt ændret, den seneste node."""
    def rang(x):
        nr, d = x
        return _RANG.index(d[0]), d[1] is not None, -nr if d[0] == "aendret" else nr
    return (*min(enumerate(domme), key=rang)[1], None) if domme else None


def _doem(k: str, gammel, ny, node: str) -> tuple:
    udfald, nuance = bedoem(k, gammel, ny)
    return "mere_praecis" if udfald == "nyt" else udfald, nuance, node


def _led(b: dict) -> dict:
    """En begivenheds dele.  En dato, vi ikke kan læse, er stadig en dato; »...« er det ikke.  Udtrækket af 1939 har ofte kun året
    som grænser, selv om dagen er trykt; så gælder den trykte dag, ellers kunne en modstrid gemme sig som »mere præcis«."""
    raa, sted = b.get("raa") or "", b.get("sted_udledt") or b.get("sted")
    dato, trykt = (b["min"], b["max"]) if b.get("min") else None, laes_dato(raa.lower().lstrip("*† "))
    if dato and trykt["min"] and dato[0] <= trykt["min"] and trykt["max"] <= dato[1]:
        dato = trykt["min"], trykt["max"]
    return {"dato": dato, "sted": sted if sted != "sst." else None, "sogn": b.get("sogn"),
            "ulaest": fold(raa) if not b.get("min") and re.search(r"\d", raa) else None}


def _begivenhed(ny: dict, gamle: list[tuple[str, dict]]) -> Dom:
    """Fødsel, død og vielse er én påstand: datoen afgør udfaldet, og stedet følger med, medmindre det er i modstrid."""
    n = _led(ny)
    gl = [(i, g) for i, g in ((i, _led(b)) for i, b in gamle) if any(g.values())]
    if not any(n.values()):
        return "kun_i_teksten", None, None, "UDEN_DATO_OG_STED"
    if not gl:
        return NYT
    dom = None
    med = [(i, g) for i, g in gl if g["dato"]]
    if n["ulaest"] or n["dato"] and not med and any(g["ulaest"] for _, g in gl):
        dom = next((("bekraeftet", None, i, None) for i, g in gl if n["ulaest"] and g["ulaest"] == n["ulaest"]), None)
        if dom is None:
            return "modstrid", None, gl[0][0], "DATO_KAN_IKKE_LAESES"
    elif n["dato"]:
        # har vi begivenheden uden dato, hører datoen til det faktum, vi har
        dom = _bedst([_doem("foedsel_dato", g["dato"], n["dato"], i) for i, g in med]) or ("mere_praecis", "dato", gl[0][0], None)
    for k in ("sted", "sogn"):
        if n[k] and (dom is None or dom[0] != "modstrid"):
            d = _bedst([_doem(f"foedsel_{k}", g[k], n[k], i) for i, g in gl if g[k]])
            if d and d[0] == "modstrid":
                return "modstrid", k, d[2], None
            if dom is None:
                dom = d or ("mere_praecis", k, gl[0][0], None)
            elif not d and dom[1] is None:
                dom = (dom[0], f"nyt {k}", dom[2], None)
    return dom


def _navnet(ny: dict, gamle: list[dict], identitet: dict[str, int], slaegt: set[str]) -> Dom:
    n = fakta([ny], identitet, slaegt).get("navn")
    gl = [(m["id"], g) for m in gamle if (g := fakta([m], identitet, slaegt).get("navn"))]
    if not gl:
        return NYT
    if not n:
        return "modstrid", None, gl[0][0], "NAVN_KAN_IKKE_SAMMENLIGNES"
    domme = []
    for i, g in gl:
        d = _doem("navn", g["v"], n["v"], i)
        if d[0] == "modstrid" and (samme := _med_foedenavn(g, n)):
            d = (*samme, i)
        domme.append(d)
    return _bedst(domme)


def _titel_noegle(t: str) -> str:
    t = fold(t).replace("lens", "")
    return lydnoegle(_TITELORD.get(t, t))


def _skiftende(vaerdi: str, titel: bool, gamle: list[dict], titler: list[tuple[str, str]]) -> Dom:
    """Én titel eller stilling.  En stilling kan også stå som titel hos os; den er kun »ændret«, når vi har en anden stilling."""
    titler = [(m["id"], x) for m in gamle for x in [m["titel"], *(x for x in m["stilling"] if re.fullmatch(TITEL, x))] if x] + titler
    stillinger = [(m["id"], x) for m in gamle for x in m["stilling"]]
    noegle = _titel_noegle if titel else _stilling_noegle
    for i, x in titler if titel else stillinger + titler:
        if noegle(x) == noegle(vaerdi) and fold(x):
            return "bekraeftet", None, i, None
    stam = [m for m in gamle if m.get("prosa") and m["navn"]]
    prosa = _i_prosa("stilling", {"raa": vaerdi}, stam)[0] == "bekraeftet" or titel and _i_prosa(
        "titel", {"v": fold(vaerdi), "raa": vaerdi}, stam)[0] == "bekraeftet"
    har = titler if titel else stillinger
    return ("aendret" if har else "nyt_faktum", "i prosaen" if prosa else None, har[-1][0] if har else None, None)


def _dele(vaerdi: str, node: dict, gamle: list[dict], titler: list[tuple[str, str]]) -> Dom:
    """En stilling foran navnet kan være flere (»smed, bager«), men er én påstand og får det svar, der ændrer mest."""
    dele = [vaerdi] if vaerdi in node["stilling"] else [x.strip() for x in vaerdi.split(",") if x.strip()]
    domme = [_skiftende(x, bool(re.fullmatch(TITEL, x)), gamle, titler) for x in dele]
    nye = [d for d in domme if d[0] != "bekraeftet"]
    if not nye or len(nye) == len(dele) == 1:
        return domme[0]
    udfald, nuance, mod, _ = next((d for d in nye if d[0] == "aendret"), nye[0])
    antal = len(dele) - len(nye)
    return udfald, f"delvis bekræftet ({antal} af {len(dele)})" if antal else nuance, mod, None


def _saml(b: Dom, e: Dom, titel: bool, kode: str) -> Dom:
    """Basis' svar (b) og svaret fra personens andre poster i den samme liste (e)."""
    if e[0] == "modstrid" or titel and e[0] == "aendret":
        return "modstrid", e[1], e[2], f"POSTERNE_ER_UENIGE_{kode}"
    return e if b[0] in ("nyt_faktum", "aendret", "doedsfald") and e[0] in ("bekraeftet", "mere_praecis") else b


def afgoer_paastande(eksport: dict, noder: list[dict], identitet: dict[str, int], personer: list[dict], familier: list[dict],
                     basis: dict, svar: dict | None = None) -> list[dict]:
    """Én række pr. påstand i eksporten, derefter én pr. vielse og en pr. skilsmisse, som eksporten har på relationerne.

    `mod` er den node, oplysningen er holdt op mod: i basis, eller i den samme liste, når personen står i to poster.  Post nummer to
    bekræfter kun den første; `udfald_mod_basis` siger, om oplysningen er ny for os, og dermed hvilken del den godkendes i."""
    svar = svar or {}
    raekke = {k: r for r in personer for k in r["noegler"]}
    vores = {p["id"]: p for p in basis["personer"]}
    paa_node = {n["id"]: n for n in noder}
    slaegt = slaegtsord(basis)
    ud: list[dict] = []

    def ny(noegle: str, type_: str, trykt: str | None, grundlag: str, **mere) -> dict:
        ud.append({"noegle": noegle, "type": type_, "udfald": None, "trykt": trykt, "grundlag": grundlag, "mod": None, "nuance": None,
                   "udfald_mod_basis": None, "grund": None, "svar": []} | mere)
        return ud[-1]

    def saet(u: dict, dom: Dom, mod_basis: str, noegler: list[str]) -> None:
        """Skriver dommen; en modstrid er et kort, til et menneske har svaret."""
        u |= dict(zip(("udfald", "nuance", "mod", "grund"), dom)) | {"udfald_mod_basis": mod_basis}
        if dom[0] == "modstrid":
            grund = dom[3] or f"MODSTRID_{_KODE.get(u['type'], u['type'].upper())}"
            s = _spoerg(u, svar, grund, noegler, ["modstrid", "modstrid_vaelg_om", "kun_i_teksten"], mod=dom[2])
            if s:
                u |= {"udfald": s["valg"].removesuffix("_vaelg_om"), "grund": grund}

    def personens(u: dict, r: dict) -> bool:
        """Kommer personen ikke med, eller venter den på et kort, følger oplysningen med."""
        if r["udfald"] == "kort":
            _venter(u, r)
        elif r["udfald"] in _UDEN_FOR:
            u |= {"udfald": r["udfald"], "grund": "PERSON_IKKE_OPRETTET" if r["udfald"] == "ikke_oprettet" else "UDEN_NAVN"}
        return u["udfald"] is not None

    for q in _personer(eksport).values():
        k = q["noegle"]
        r, node = raekke[k], paa_node[k]
        kendt = vores.get(r["id"])
        gamle = kendt["noder"] if kendt else []
        titler = [(kendt["id"], t) for t in kendt["titler"]] if kendt else []
        egne = [paa_node[x] for x in r["noegler"][:r["noegler"].index(k)]]
        for a in q["paastande"]:
            t = a["type"]
            u = ny(k, t, a["trykt"], a["grundlag"])
            if personens(u, r):
                continue
            if t in _KUN_I_TEKSTEN:
                u |= {"udfald": "kun_i_teksten", "grund": "INGEN_PLADS_I_MODELLEN"}
                continue
            if t == "død" and any(s["id"].startswith("LEVENDE_ELLER_DOED:") and s["valg"] == "levende" for s in r["svar"]):
                u |= {"udfald": "kun_i_teksten", "grund": "LEVENDE_ELLER_DOED"}
                continue
            titel = t == "titel" or t == "stilling" and bool(re.fullmatch(TITEL, a["vaerdi"]))
            if t == "navn":
                b, e = (_navnet(node, m, identitet, slaegt) for m in (gamle, egne))
            elif t in ("fødsel", "død"):
                f = {"fødsel": "foedsel", "død": "doed"}[t]
                b, e = (_begivenhed(node[f], [(m["id"], m[f]) for m in ms]) for ms in (gamle, egne))
            elif titel:
                b, e = _skiftende(a["vaerdi"], True, gamle, titler), _skiftende(a["vaerdi"], True, egne, [])
            elif t == "stilling":
                b, e = _dele(a["vaerdi"], node, gamle, titler), _dele(a["vaerdi"], node, egne, [])
            else:
                raise TillaegFejl(f"UKENDT_PAASTAND:{k}")
            if t == "død" and kendt and not kendt["doed"] and b[0] == "nyt_faktum":
                b = ("doedsfald", *b[1:])
            dom = _saml(b, e, titel, _KODE.get(t, t.upper()))
            saet(u, dom, b[0], _noegler(r))
            # titlen holdes op mod basis alene, så begge listens poster får samme svar, og én ny titel gør hele påstanden til et kort
            adel = [a["vaerdi"]] if t == "titel" else adelstitler(a["vaerdi"]) if t == "stilling" else []
            domme = [d for x in adel if kendt and dom[0] != "modstrid" and (d := _skiftende(x, True, gamle, titler))[0] != "bekraeftet"]
            if domme and (s := _spoerg(u, svar, "NY_ADELSTITEL", _noegler(r), [domme[0][0], "kun_i_teksten"], mod=dom[2])):
                u |= {"grund": "NY_ADELSTITEL"} | ({"udfald": "kun_i_teksten"} if s["valg"] == "kun_i_teksten" else {})

    familie = {nr: f for f in familier for nr in f["relationer"]}
    tekst = {p["record_key"]: _glat(p["tekst"]) for p in eksport["poster"]}
    foer: dict[str, list[tuple[str, dict]]] = {}        # familie → vielser, listen allerede har nævnt
    for nr, x in enumerate(eksport["relationer"]):
        if x["type"] != "ægteskab":
            continue
        u = ny(x["fra"], "vielse", x["trykt"], "ordret" if x["trykt"] and _glat(x["trykt"]) in tekst[x["fra"]] else "udledt", relation=nr)
        par = [raekke[x[k]] for k in ("fra", "til") if x[k]]
        f = familie.get(nr)
        if f and f["udfald"] == "kort":
            _venter(u, f)
        elif not f:
            u |= {"udfald": "ikke_oprettet", "grund": "PERSON_IKKE_OPRETTET"} if any(r["udfald"] == "ikke_oprettet" for r in par) else {
                "udfald": "kun_i_teksten", "grund": "INGEN_FAMILIE"}
        else:
            # kun den med egen post bærer vielsen i sin node, så begge ægtefællers noder spørges
            hos = [vores[r["id"]]["noder"] if r["id"] in vores else [] for r in par]
            gamle = [(n["id"], v["dato"]) for mine, hendes in (hos, hos[::-1]) for n in mine for v in n["vielser"]
                     if v["partner"] in {m["id"] for m in hendes} and v["dato"]]
            vielse = {"raa": x["trykt"], "min": x["date_min"], "max": x["date_max"], "sted": x["sted"], "sogn": x["sogn"]}
            egne = foer.setdefault(f["familie_id"], [])
            b = _begivenhed(vielse, gamle)
            saet(u, _saml(b, _begivenhed(vielse, egne), False, "VIELSE"), b[0], [f["familie_id"], *(k for r in par for k in r["noegler"])])
            egne.append((x["fra"], vielse))
        if x["skilt"]:
            ny(x["fra"], "skilsmisse", x["skilt_trykt"], "ordret", relation=nr).update(
                udfald="kun_i_teksten", grund="INGEN_PLADS_I_MODELLEN")
    return ud


# ---------------------------------------------------------------- planen

def regnskab(eksport: dict, plan: dict) -> None:
    """Hver person, relation og påstand i eksporten har netop ét udfald.  Vielser og skilsmisser tælles for sig, én pr. relation:
    eksporten har dem på relationerne og ikke blandt påstandene."""
    alle = _personer(eksport)
    viet = {nr: r for nr, r in enumerate(eksport["relationer"]) if r["type"] == "ægteskab"}
    paa = [r for r in plan["paastande"] if "relation" not in r]
    ens = (sorted(k for r in plan["personer"] for k in r["noegler"]) == sorted(alle)
           and [r["nr"] for r in plan["relationer"]] == list(range(len(eksport["relationer"])))
           and Counter((r["noegle"], r["type"]) for r in paa) == Counter((k, a["type"]) for k, q in alle.items() for a in q["paastande"])
           and [r["relation"] for r in plan["paastande"] if r["type"] == "vielse"] == list(viet)
           and [r["relation"] for r in plan["paastande"] if r["type"] == "skilsmisse"] == [nr for nr, r in viet.items() if r["skilt"]])
    if not ens or any(r["udfald"] is None for k in ("personer", "familier", "relationer", "paastande") for r in plan[k]):
        raise TillaegFejl("TILLAEG_REGNSKAB")


def _uden_baand(personer: list[dict], familier: list[dict]) -> set[str]:
    """Nye uden en vej til en kendt gennem de familier, planen har.  Den, et menneske selv har sagt ja til, tæller ikke med."""
    grupper = [{*f["partnere"], *(b["id"] for b in f["boern"])} for f in familier]
    med = {r["id"] for r in personer if r["udfald"] == "kendt"}
    while flere := [g for g in grupper if g & med and g - med]:
        med = med.union(*flere)
    return {r["id"] for r in personer if r["udfald"] == "ny" and r["id"] not in med
            and not any(s["id"].startswith("UDEN_BAAND:") for s in r["svar"])}


def kontrolsum(v: dict) -> str:
    return hashlib.sha256(json.dumps(v, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


def uroert(plan: dict) -> None:
    """Planens egen kontrolsum passer stadig: ingen har rettet i filen, siden den blev lavet."""
    if kontrolsum({k: v for k, v in plan.items() if k != "plan_sha256"}) != plan.get("plan_sha256"):
        raise TillaegFejl("PLAN_AENDRET")


def kontrol_bopael(res: dict, eksport: dict, plan: dict, noder: list[dict]) -> None:
    """Sidste værn, med eksportens egne regler: ord, der kun er trykt i en adresse, må hverken nå planen eller den næste basis."""
    aabent = _ord(" ".join(q["tekst"].replace(UDELADT, " ") for q in eksport["poster"]))
    naboer = {x for p in res["poster"] for x in _bopaelsord(p)} - aabent
    tekster: dict[str, list[str]] = {}
    for u in plan["paastande"]:
        tekster.setdefault(u["noegle"].split("/")[0], []).append(u["trykt"])
    for n in noder:
        # `sted_udledt` er en anden posts fødested, som »sst.« peger på, og må gerne også være en adresse
        b = [n["foedsel"], n["doed"], n.get("viet"), *(v["dato"] for v in n["vielser"])]
        tekster.setdefault(n["id"].split("/")[0], []).extend(
            [n["navn"], n["kaldenavn"], n["titel"], n["foedenavn"], *n["stilling"], *((x or {}).get(k) for x in b for k in ("raa", "sted", "sogn"))])
    paa_noegle = {q["record_key"]: q for q in eksport["poster"]}
    for p in res["poster"]:
        if not (q := paa_noegle.get(p["id"])):
            continue
        trykt = q["tekst"].replace(UDELADT, " ")
        lukkede, glat = naboer | _bopaelsord(p) - _ord(trykt), _glat(trykt)
        adresser = [m for m in _bopaele(p) if m not in glat]
        if any(_roerer(lukkede, v, _aabne_ord(q["tekst"])) or any(m in _glat(v) for m in adresser) for v in tekster.get(p["id"], []) if v):
            raise TillaegFejl(f"BOPAEL_I_TILLAEG:{p['id']}")


def _udeladte(eksport: dict) -> set[str]:
    return set((eksport.get("udeladt") or {}).get("personer", []))


def svar_sum(eksport: dict) -> str:
    """Det, `svar.json` bindes til: eksporten, før nogen blev udeladt, så de andre svar overlever."""
    return (eksport.get("udeladt") or {}).get("foer_sha256") or kontrolsum(eksport)


def _naevner(kid: str, s: dict, udeladte: set[str]) -> bool:
    """Peger svaret på en udeladt, eller på en familie opkaldt efter en (»<node>/f«, »<node>/u«)?"""
    dele = [*kid.partition(":")[2].split("+"), str(s.get("vaerdi") or "")]
    return any(x in udeladte or x.endswith(("/f", "/u")) and x[:-2] in udeladte for x in dele)


def laes_noder(res: dict, eksport: dict) -> list[dict]:
    """Listens noder uden de udeladte og uden henvisninger til dem."""
    ude = set((eksport.get("udeladt") or {}).get("poster", []))
    alle = [p["id"] for p in res["poster"]]
    if [res[k] for k in ("udgave", "tekst_sha256")] != [eksport[k] for k in ("udgave", "tekst_sha256")] \
            or ude - set(alle) or [k for k in alle if k not in ude] != [p["record_key"] for p in eksport["poster"]]:
        raise TillaegFejl("LISTE_OG_EKSPORT_PASSER_IKKE")
    noder, vaek = noder_af_liste(res), _udeladte(eksport)
    if not vaek:
        return noder
    # søskende har fået overhovedets forælder; er overhovedet ude, ved vi ikke længere, hvem den er
    mistet = {p["id"] for p in res["poster"] if p.get("overhoved_id") in vaek
              and (p["slaegtskab"] or {}).get("art") == "søskende" and p["slaegtskab"]["led_op"] == 1}
    ud = [n for n in noder if n["id"] not in vaek]
    for n in ud:
        if n["id"] in mistet or n["foraelder"] in vaek:
            n["foraelder"] = None
        n["vielser"] = [v for v in n["vielser"] if v["partner"] not in vaek
                        and not (n["rolle"] == "post" and f"{n['id']}/v{v['nr']}" in vaek)]
        if n.get("partner_til") in vaek:
            n["partner_til"], n["viet"] = None, None
    return ud


def laeg_plan(eksport: dict, noder: list[dict], sammenligning: dict, basis: dict, svar: dict | None = None) -> dict:
    """Planen for listen.  `svar` er de svar, der blev brugt; `overfloedige_svar` er dem, der ikke længere rammer et kort, dem, en
    kobling har gjort forældede (`udgaaet`), og dem, der peger på noget, der er væk.  Arket viser dem, så intet svar forsvinder stille."""
    udeladte = _udeladte(eksport)
    alle_svar = {k: s for k, s in (svar or {}).items() if not (udeladte and _naevner(k, s, udeladte))}
    svar = {k: s for k, s in alle_svar.items() if not s.get("udgaaet")}
    while True:
        try:
            return _planen(eksport, noder, sammenligning, basis, alle_svar, svar)
        except _Udgaaet as e:
            svar.pop(e.args[0])


def _planen(eksport: dict, noder: list[dict], sammenligning: dict, basis: dict, alle_svar: dict, svar: dict) -> dict:
    loese: frozenset = frozenset()
    brugt: set[str] = set()
    while True:         # et svar om familien kan tage det eneste bånd fra en ny person; så er hun et kort (N3)
        personer = afgoer_personer(eksport, sammenligning, basis, svar, loese)
        for r in personer:
            if r["udfald"] != "kendt" and (grund := udelukkelse(eksport, r["noegler"])):
                # En tidligere sletning kræver stadig et aktivt valg om at
                # holde teksten ude, selv om personen aldrig kan oprettes.
                if r.get("grund") == "TIDLIGERE_SLETTET":
                    r["kort"]["valg"] = ["udelad"]
                    continue
                r.pop("kort", None)
                r.update(udfald="ikke_oprettet", grund=grund, levende=None)
        familier, relationer = afgoer_familier(eksport, personer, basis, svar)
        brugt |= {s["id"] for r in [*personer, *relationer] for s in r["svar"]}
        if not (nye := _uden_baand(personer, familier) - loese):
            break
        loese |= nye
    paastande = afgoer_paastande(eksport, noder, sammenligning["identitet"], personer, familier, basis, svar)
    raekker = [*personer, *relationer, *paastande]
    brugt |= {s["id"] for r in raekker for s in r["svar"]}
    kort: dict[str, dict] = {}
    for r in raekker:
        if "kort" in r:
            kort.setdefault(r["kort"]["id"], r.pop("kort"))
    plan = {"format": FORMAT, "udgave": eksport["udgave"], "basis_sha256": kontrolsum(basis), "eksport_sha256": kontrolsum(eksport),
            "personer": personer, "familier": familier,
            "relationer": relationer, "paastande": paastande, "kort": [kort[k] for k in sorted(kort)],
            "svar": {k: alle_svar[k] for k in sorted(brugt)},
            "overfloedige_svar": {k: alle_svar[k] for k in sorted(set(alle_svar) - brugt)},
            "optaelling": {k: dict(Counter(r["udfald"] for r in v)) for k, v in (
                ("personer", personer), ("familier", familier), ("relationer", relationer),
                ("paastande", [r for r in paastande if "relation" not in r]), ("vielser", [r for r in paastande if r["type"] == "vielse"]))}}
    if "udeladt" in eksport:
        plan["svar_sum"] = svar_sum(eksport)
    regnskab(eksport, plan)
    return plan | {"plan_sha256": kontrolsum(plan)}         # svarene er med i kontrolsummen


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("eksport", type=Path)
    for navn in ("poster", "basis", "sammenligning", "ud"):
        ap.add_argument(f"--{navn}", type=Path, required=True)
    ap.add_argument("--svar", type=Path)
    a = ap.parse_args(argv)
    eksport, res, basis, sammenligning = (json.loads(f.read_text(encoding="utf-8")) for f in (a.eksport, a.poster, a.basis, a.sammenligning))
    svar = json.loads(a.svar.read_text(encoding="utf-8")) if a.svar else None
    try:
        if (eksport.get("format"), basis.get("format")) != (EKSPORT_FORMAT, BASIS_FORMAT):
            raise TillaegFejl("UKENDT_FORMAT")
        noder = laes_noder(res, eksport)
        if svar and (svar["basis_sha256"], svar["eksport_sha256"]) != (kontrolsum(basis), svar_sum(eksport)):
            raise TillaegFejl("SVAR_FORAELDET")
        plan = laeg_plan(eksport, noder, sammenligning, basis, svar and svar["kort"])
        kontrol_bopael(res, eksport, plan, noder)
        skriv(a.ud, plan)
        droppet = sum(_naevner(k, s, _udeladte(eksport)) for k, s in (svar["kort"] if svar else {}).items())
        print(json.dumps({"udgave": plan["udgave"]} | plan["optaelling"] | {"kort": dict(Counter(k["grund"] for k in plan["kort"]))}
                         | ({"udeladte_svar": droppet} if droppet else {}), ensure_ascii=False))
    except TillaegFejl as e:
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

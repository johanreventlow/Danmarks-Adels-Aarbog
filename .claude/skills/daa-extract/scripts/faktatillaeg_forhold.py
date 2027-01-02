"""7b L3: planens godser og embeder som forhold (plan 2027-01-01-7b-l3-skriver, opgave 6). Bruges af faktatillaeg_ark.py --leverance L3.

Hver række, planen siger skrives, bliver 1-5 forhold i serverens payloadform. Ord, der står i forslagets tekst, bliver til positioner; kun læste ord, der
ikke står der, sendes som tekst. Står et læst ord flere steder, eller kun med en anden skrivemåde, vælger et menneske stedet. Citatet er det mindste udsnit, der dækker rækkens udpegede dele, eller hele teksten, når intet er udpeget.

En anden person i citatet: et ord inde i citatet og uden for rækkens dele, der er et slægtsord (»Hustru«, »Broderen«, »gift«) eller har stort begyndelsesbogstav
og hverken er en måned, en titel, et embede, et kendt sted eller en institution. Et sted lige efter en titel tæller som et navn (»Grev Holm«). Reglen stopper
hellere for tit: kortet kan besvares med det samme udsnit.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

import faktatillaeg
import faktatillaeg_udsnit as fu
from faktatillaeg import PlanFejl
from faktatillaeg_opslag import maal_noegle
from private_io import check_private_path, write_private_replace

SQL = Path(__file__).with_name("faktatillaeg_konflikter.sql")
GODS, EMBEDE = ("ejerskab", "erhvervelse"), ("embede", "hofembede", "grad", "tjeneste", "udnaevnelse")
KODER = ("NY", "BEKRAEFTER", "NYT_GODS", "NY_ORGANISATION")
MAKS_FORHOLD = 5
SLAEGTSORD = re.compile(
    r"(?:(?:stif|sviger|halv|bedste|olde|tipolde|fos?ter|pleje|far|mor|sted|enke)-?)*"
    r"(?:datter|døtre|dtr|søn|sønner|barn|børn|børne|fader|far|broder|bror|brødre|moder|mor|søster|søstre|svoger|svigerinde|hustru|frue|enke|mand|ægtefælle|gemal|gemalinde"
    r"|husbond|fætter|kusine|niece|nevø|forældre|arving|onkel|tante|formand|efterfølger)(?:e|en|ens|et|er|erne|ernes|s|ne|nes|n|ns|r|rs)?"
    r"|gift|viet|ham|hende|kong|konge[ns]*|dronning(?:en|ens)?")
_GIFT = ("g.", "gm.")


def krav(ok: bool, kode: str) -> None:
    if not ok:
        raise PlanFejl(kode)


def forekomster(tekst: str, v: str) -> list:
    """Alle steder, ordene står i teksten som hele ord, uden hensyn til store og små bogstaver. Serveren afviser selv en læst værdi, den kan finde."""
    steder = []
    for fra in range(len(tekst) - len(v) + 1):
        til = fra + len(v)
        if tekst[fra:til].lower() == v.lower() and not fu._skaerer(tekst, fra) and not fu._skaerer(tekst, til):
            steder.append({"char_from": fra, "char_to": til})
    return steder


def felt(x: dict, navn: str, tekst: str) -> "tuple[dict | None, list]":
    """(feltet, de mulige steder et menneske skal vælge mellem). Stedet vælges kun selv, når ordet står præcis ét sted med samme skrivemåde. Ellers står feltet
    på det første mulige, til kortet er besvaret, så kopien kan spørges imens; intet ark skrives, før der er svaret."""
    if navn in (x["laest"] or {}):
        v = x["laest"][navn]
        alle = forekomster(tekst, v)
        ens = [p for p in alle if tekst[p["char_from"]:p["char_to"]] == v]
        if len(ens) == 1:
            return ens[0], []
        return (alle[0], alle) if alle else ({"tekst": v}, [])
    d = (x["dele"] or {}).get(navn)
    return (None if d is None else {"char_from": d[0], "char_to": d[1]}), []


def citat(tekst: str, dele: dict) -> "tuple[int, int]":
    if dele:
        return min(d[0] for d in dele.values()), max(d[1] for d in dele.values())
    return len(tekst) - len(tekst.lstrip()), len(tekst.rstrip())


def andre_personer(tekst: str, udsnit: "tuple[int, int]", dele: list) -> list:
    """Ordene i citatet, der kan være en anden person. `dele`: alle rækkens udpegede stykker, også de andre forholds."""
    try:
        r, ud = fu._Raekke(tekst), []
    except fu._Aaben:   # teksten kan ikke deles i ord (»Prøvegaard-1700«): et menneske udpeger citatet
        return [tekst[slice(*udsnit)]]
    for i, t in enumerate(r.toks):
        if t.art not in ("ord", "fork") or t.til <= udsnit[0] or t.fra >= udsnit[1] or any(a <= t.fra and t.til <= b for a, b in dele):
            continue
        efter_titel = i > 0 and (r.toks[i - 1].ord in fu._TITELORD or r.toks[i - 1].ord in fu._IKKE_NAVN and r.toks[i - 1].stort)
        kendt = (t.ord in fu._MAANEDSORD or t.ord in fu._TITELORD or bool(fu._ROLLE.fullmatch(t.ord)) or fu._aldrig_navn(t.ord)
                 or not efter_titel and (fu._ligner_sted(t.ord) or fu._er_institution(t.ord)))
        if SLAEGTSORD.fullmatch(t.ord) or t.ord in _GIFT or t.stort and not kendt:
            ud.append(tekst[t.fra:t.til])
    return ud


def nye_maal(plan: dict) -> "tuple[list, dict]":
    """([{noegle, art, navn}] for hver af planens linjer, {(forslag, nr eller None): nøglen})."""
    liste, hvor = [], {}
    for art, navn in (("gods", "nye_godser"), ("organisation", "nye_organisationer")):
        for g in plan[navn]:
            n = maal_noegle(art, g["navn"])
            liste.append({"noegle": n, "art": art, "navn": g["navn"]})
            for f in g["noegler"]:
                for nr in g["delresultater"].get(f, [None]):
                    krav((f, nr) not in hvor, "FAKTATILLAEG_ARK_NYT_MAAL")
                    hvor[(f, nr)] = (art, n)
    return liste, hvor


def raekke(r: dict, x: dict, hvor: dict) -> "tuple[dict, list, list]":
    """(det, arket bruger, kortene, konflikterne) for én række. `x` er forslaget fra udtrækket."""
    tekst, slags = x["tekst"], r["slags"]
    krav(slags in GODS + EMBEDE and isinstance(tekst, str) and x["person_id"] is not None, "FAKTATILLAEG_ARK_UKENDT_SLAGS")
    saet = list(enumerate(r["delresultater"])) if "delresultater" in r else [(None, r)]
    alle_dele = [tuple(d) for _, s in saet for d in (s["dele"] or {}).values()]
    saet = [(nr, s) for nr, s in saet if s["udfald"] == "skriv"]
    krav(0 < len(saet) <= MAKS_FORHOLD and all(s["kode"] in KODER for _, s in saet), "FAKTATILLAEG_ARK_ANTAL_FORHOLD")
    forhold, kort, konflikter = [], [], []
    for plads, (nr, s) in enumerate(saet):
        gods = slags in GODS
        if s["maal"]:
            krav(s["maal"][0] == ("estate" if gods else "organisation"), "FAKTATILLAEG_ARK_UKENDT_SLAGS")
            maal = {"id": s["maal"][1]}
        else:
            art, n = hvor.get((r["noegle"], nr), (None, None))
            krav(art == ("gods" if gods else "organisation"), "FAKTATILLAEG_ARK_NYT_MAAL")
            maal = {"ny": n}
        rolle, rollesteder = ({"kode": s["ejerform"]}, []) if gods else felt(s, "rolle", tekst)
        krav(rolle is not None, "FAKTATILLAEG_ARK_UKENDT_SLAGS")
        periode, periodesteder = felt(s, "periode", tekst)
        for navn, muligheder in (("rolle", rollesteder), ("periode", periodesteder)):
            if muligheder:
                kort.append({"kort": "sted_i_teksten", "noegle": r["noegle"], "nr": plads, "person_id": x["person_id"], "felt": navn, "tekst": tekst,
                             "laest": s["laest"][navn], "muligheder": muligheder})
        fra, til = citat(tekst, s["dele"] or {})
        if andre := andre_personer(tekst, (fra, til), alle_dele):
            kort.append({"kort": "citat", "noegle": r["noegle"], "nr": plads, "person_id": x["person_id"], "tekst": tekst, "udsnit": [fra, til], "ord": andre})
        if s["kode"] == "BEKRAEFTER":
            konflikter.append({"konflikt": "PLANEN_BEKRAEFTER", "noegle": r["noegle"], "nr": plads, "person_id": x["person_id"]})
        forhold.append({"maal": maal, "rolle": rolle, "periode": periode, "naevnt_som": not gods and s["form"] == "naevnt",
                        "citat": {"char_from": fra, "char_to": til}})
    o = {"noegle": r["noegle"], "slags": "forhold", "planens_slags": slags, "person_id": x["person_id"], "praedikat": x["praedikat"], "tekst": tekst, "forhold": forhold,
         "sted_id": None, "dato": None, "dele": [list((s["dele"] or {}).values()) for _, s in saet]}
    return o, kort, konflikter


def brug_citat(o: dict, nr: int, svar: object) -> None:
    """Et udpeget udsnit: hele ord i teksten, og det skal ramme mindst én af forholdets egne dele."""
    t = o["tekst"]
    ok = isinstance(svar, dict) and set(svar) == {"char_from", "char_to"} and all(type(v) is int for v in svar.values())
    krav(ok, "FAKTATILLAEG_ARK_AFGOERELSE_CITAT")
    fra, til = svar["char_from"], svar["char_to"]
    krav(0 <= fra < til <= len(t) and not fu._skaerer(t, fra) and not fu._skaerer(t, til) and t[fra:til] == t[fra:til].strip() and any(c.isalnum() for c in t[fra:til])
         and (not o["dele"][nr] or any(a < til and fra < b for a, b in o["dele"][nr])), "FAKTATILLAEG_ARK_AFGOERELSE_CITAT")
    o["forhold"][nr]["citat"] = svar


def find_konflikter(psql, mappe: Path, data: dict, binding: dict, maal: list, oplysninger: list) -> "tuple[list, list]":
    """(konflikterne, linjerne, som serveren læser dem) fra kopien. Bogens ord går i en privat fil og aldrig på kommandolinjen."""
    ind = check_private_path(mappe / "forhold-ind.json", mappe)
    write_private_replace(ind, json.dumps({
        "import_key": data["import"]["import_key"], "maal": binding["p_maal"], "tilstand": binding["tilstand"]["samlet"], "nye_maal": maal,
        "forhold": [{"noegle": o["noegle"], "person_id": o["person_id"], "rule": data["forholdsregler"][o["praedikat"]]["regel"], "forhold": o["forhold"]}
                    for o in oplysninger]}, ensure_ascii=False) + "\n")
    try:
        exitkode, stdout, stderr = psql(SQL, {"fil": str(ind)})
    except (OSError, UnicodeError):
        raise PlanFejl("FAKTATILLAEG_PSQL_FEJL") from None
    finally:
        write_private_replace(ind, '{"format": "ikke-faerdig"}\n')
    if exitkode != 0:
        raise PlanFejl("FAKTATILLAEG_ARK_KOPI_UENIG" if "FAKTATILLAEG_ARK_KOPI_UENIG" in stderr else "FAKTATILLAEG_PSQL_FEJL")
    svar = faktatillaeg._json(stdout, "FAKTATILLAEG_PSQL_FEJL")
    krav(isinstance(svar, dict) and set(svar) == {"konflikter", "linjer"} and all(isinstance(v, list) for v in svar.values()), "FAKTATILLAEG_PSQL_FEJL")
    return svar["konflikter"], svar["linjer"]


def godser_med_sted(plan: dict) -> list:
    """De nye godser, hvor bogen nævner et sted. Importen sætter hverken sted eller art; det gør redaktøren bagefter."""
    return [{k: g[k] for k in ("navn", "sted", "art", "noegler")} for g in plan["nye_godser"] if g["sted"]]

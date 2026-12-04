#!/usr/bin/env python3
"""Bulk-udtræk fra Wikidatas SPARQL-tjeneste til kort spor 2 (spec D). Sender kun koordinatgrænser, landekoder og
typekoder — aldrig data fra os.

Tre trin, alle genoptagelige:
1. **fliser**: alle emner med koordinat (P625) i kerneområdet (53–58°N × 8–15,5°E), 0,25° ad gangen; en flise, der
   giver timeout på serveren, deles i fire (op til 4 gange).
2. **byer**: landene i Europa (én forespørgsel) og for hvert land emnerne med ≥ 20.000 indbyggere (P1082). Målingens
   samlede Europa-forespørgsel gav timeout; derfor pr. land, og et land med timeout deles i befolkningsbånd.
3. **typer**: typenavne (en/de/da) for alle P31-koder, emnerne bruger.

Cachen er JSONL i `<mappe>/cache/` (fliser.jsonl, byer.jsonl, typer.jsonl). Hver forespørgsel skrives som én linje,
så snart den er færdig (flush + fsync), med `status` = `ok` | `delt` | `fejl`. Den sidste linje pr. nøgle gælder.
En genkørsel springer `ok`/`delt` over og prøver `fejl` og manglende igen. **Et fejlet kald er `fejl`, aldrig et tomt
svar:** `indlaes()` lister alle fejlede *og manglende* nøgler, og matcheren gør de berørte rækker til `fejl`.

Kør: python3 -I tools/kort-wikidata/wikidata.py <mappe>      (mappen skal ligge uden for repoet)
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

EP = "https://query.wikidata.org/sparql"
UA = "daa-kort-matcher/0.1 (offline batch script; python urllib)"
LANGS = '"da","de","sv","en","nb","mul"'
TYPESPROG = ("en", "de", "da")

KERNE = (8.0, 53.0, 15.5, 58.0)  # vest, syd, øst, nord
TRIN = 0.25
MAKS_DYBDE = 4
FORSOEG = 5
BEFOLKNING_MIN = 20000
BEFOLKNINGSBAAND = ((20000, 50000), (50000, 200000), (200000, None))
TYPEBATCH = 200

ENTITET = "http://www.wikidata.org/entity/"


class HentFejl(Exception):
    """Et kald, der er opgivet efter alle forsøg (ikke en timeout, der kan deles)."""


# --- HTTP ---------------------------------------------------------------------------------------------------------

def hent(q: str, opener=urllib.request.urlopen, sov=time.sleep) -> list | None:
    """Kør én SPARQL-forespørgsel. Returnerer rækkerne, None ved serverens timeout (kan deles), og rejser HentFejl,
    når alle forsøg er brugt. Et afkortet eller ugyldigt svar er en fejl, aldrig et tomt resultat."""
    data = urllib.parse.urlencode({"query": q}).encode()
    sidste = ""
    for forsoeg in range(FORSOEG):
        sov(1.0)
        try:
            req = urllib.request.Request(EP, data=data, headers={
                "User-Agent": UA, "Accept": "application/sparql-results+json",
                "Content-Type": "application/x-www-form-urlencoded"})
            with opener(req, timeout=90) as r:
                svar = json.loads(r.read())
            rows = svar["results"]["bindings"]
            if not isinstance(rows, list):
                raise ValueError("bindings er ikke en liste")
            return rows
        except urllib.error.HTTPError as e:
            ra = e.headers.get("Retry-After") if e.headers else None
            kode = e.code
            e.close()
            sidste = f"HTTP {kode}"
            if kode in (429, 503):
                sov((int(ra) if ra and ra.isdigit() else 30) + 3)
                continue
            if kode in (500, 502, 504):  # typisk serverens timeout
                return None
            sov(5 * (forsoeg + 1))
        except (ValueError, KeyError, TypeError) as ex:  # afkortet/ugyldig JSON (JSONDecodeError er en ValueError)
            sidste = f"ugyldigt svar: {str(ex)[:80]}"
            sov(5 * (forsoeg + 1))
        except Exception as ex:  # noqa: BLE001 — netværksfejl
            if "timed out" in str(ex):
                return None
            sidste = str(ex)[:120]
            sov(5 * (forsoeg + 1))
    raise HentFejl(f"opgav efter {FORSOEG} forsøg ({sidste}): {q[:100]}")


# --- cache --------------------------------------------------------------------------------------------------------

def laes_cache(sti: Path) -> dict[str, dict]:
    """Sidste post pr. nøgle. En ulæselig linje (fx en afbrudt skrivning) springes over: nøglen tæller så som
    manglende og hentes igen — den bliver aldrig til et tomt svar."""
    sti = Path(sti)
    if not sti.exists():
        return {}
    out: dict[str, dict] = {}
    for linje in sti.read_text(encoding="utf-8").split("\n"):
        if not linje.strip():
            continue
        try:
            rec = json.loads(linje)
        except json.JSONDecodeError:
            continue
        if isinstance(rec, dict) and "noegle" in rec and "status" in rec:
            out[rec["noegle"]] = rec
    return out


def skriv_post(sti: Path, rec: dict) -> None:
    sti = Path(sti)
    sti.parent.mkdir(parents=True, exist_ok=True)
    behov_nl = sti.exists() and sti.stat().st_size > 0 and not sti.read_bytes().endswith(b"\n")
    with open(sti, "a", encoding="utf-8") as f:
        if behov_nl:  # en afbrudt linje må ikke smelte sammen med den næste post
            f.write("\n")
        f.write(json.dumps(rec, ensure_ascii=False) + "\n")
        f.flush()
        os.fsync(f.fileno())


def _cache(mappe) -> Path:
    return Path(mappe) / "cache"


# --- fliser -------------------------------------------------------------------------------------------------------

# Cacheformatets version for fliser: 2 = med `land` (P17). En `ok`-flise uden v=2 stammer fra før land og tæller som
# manglende (genhentes), aldrig som »intet land«.
FLISE_VERSION = 2


def _frange(a: float, b: float, trin: float):
    x = a
    while x < b - 1e-9:
        yield round(x, 5)
        x += trin


def top_fliser(boks=KERNE, trin=TRIN) -> list[tuple]:
    w0, s0, e0, n0 = boks
    return [(w, s, round(w + trin, 5), round(s + trin, 5)) for s in _frange(s0, n0, trin) for w in _frange(w0, e0, trin)]


def delfliser(w, s, e, n) -> list[tuple]:
    mw, ms = round((w + e) / 2, 5), round((s + n) / 2, 5)
    return [(w, s, mw, ms), (mw, s, e, ms), (w, ms, mw, n), (mw, ms, e, n)]


def flise_noegle(w, s, e, n) -> str:
    return f"t_{w}_{s}_{e}_{n}"


def flise_q(w, s, e, n) -> str:
    return f"""SELECT ?item ?c (GROUP_CONCAT(DISTINCT ?t;separator="|") AS ?p31)
 (GROUP_CONCAT(DISTINCT ?l;separator="|") AS ?land)
 (GROUP_CONCAT(DISTINCT ?nm;separator="|") AS ?names) WHERE {{
 SERVICE wikibase:box {{ ?item wdt:P625 ?c .
  bd:serviceParam wikibase:cornerSouthWest "Point({w} {s})"^^geo:wktLiteral .
  bd:serviceParam wikibase:cornerNorthEast "Point({e} {n})"^^geo:wktLiteral . }}
 OPTIONAL {{ ?item wdt:P31 ?t }}
 OPTIONAL {{ ?item wdt:P17 ?l }}
 {{ ?item rdfs:label ?nm }} UNION {{ ?item skos:altLabel ?nm }}
 FILTER(LANG(?nm) IN ({LANGS}))
}} GROUP BY ?item ?c"""


def _flise(sti, cache, run, sov, w, s, e, n, dybde):
    noegle = flise_noegle(w, s, e, n)
    rec = cache.get(noegle)
    if rec and rec["status"] == "ok" and rec.get("v") == FLISE_VERSION:
        return  # en flise uden land-feltet (ældre cacheformat) tæller som manglende og hentes igen
    if rec and rec["status"] == "delt":
        for d in delfliser(w, s, e, n):
            _flise(sti, cache, run, sov, *d, dybde + 1)
        return
    try:
        rows = run(flise_q(w, s, e, n))
        if rows is None and dybde >= MAKS_DYBDE:
            for _ in range(3):
                sov(30)
                rows = run(flise_q(w, s, e, n))
                if rows is not None:
                    break
            if rows is None:
                raise HentFejl("timeout efter fire delinger og tre forsøg")
    except HentFejl as ex:
        post = {"noegle": noegle, "status": "fejl", "fejl": str(ex)[:200]}
        skriv_post(sti, post)
        cache[noegle] = post
        print(f"{noegle}: FEJL ({str(ex)[:80]})", flush=True)
        return
    if rows is None:
        post = {"noegle": noegle, "status": "delt"}
        skriv_post(sti, post)
        cache[noegle] = post
        for d in delfliser(w, s, e, n):
            _flise(sti, cache, run, sov, *d, dybde + 1)
        return
    post = {"noegle": noegle, "status": "ok", "v": FLISE_VERSION, "data": rows}
    skriv_post(sti, post)
    cache[noegle] = post


def hent_fliser(mappe, run, boks=KERNE, trin=TRIN, sov=time.sleep) -> None:
    sti = _cache(mappe) / "fliser.jsonl"
    cache = laes_cache(sti)
    for t in top_fliser(boks, trin):
        _flise(sti, cache, run, sov, *t, 0)


# --- byer pr. land ------------------------------------------------------------------------------------------------

LANDE_Q = """SELECT DISTINCT ?land WHERE {
 { ?land wdt:P31 wd:Q6256 } UNION { ?land wdt:P31 wd:Q3624078 }
 ?land wdt:P30 wd:Q46 .
}"""


def by_q(land: str, lo: int, hi: int | None) -> str:
    graense = f"?pop >= {lo}" + (f" && ?pop < {hi}" if hi else "")
    return f"""SELECT ?item ?c (MAX(?pop) AS ?befolkning) (GROUP_CONCAT(DISTINCT ?t;separator="|") AS ?p31)
 (GROUP_CONCAT(DISTINCT ?nm;separator="|") AS ?names) WHERE {{
 ?item wdt:P17 wd:{land} ; wdt:P1082 ?pop ; wdt:P625 ?c .
 FILTER({graense})
 OPTIONAL {{ ?item wdt:P31 ?t }}
 {{ ?item rdfs:label ?nm }} UNION {{ ?item skos:altLabel ?nm }}
 FILTER(LANG(?nm) IN ({LANGS}))
}} GROUP BY ?item ?c"""


def _baand_noegle(land, lo, hi):
    return f"by_{land}_{lo}_{hi or 'max'}"


def _kald(sti, cache, noegle, q, run, sov, del_ved_timeout=False):
    """Én forespørgsel med cache. Returnerer status ('ok'/'delt'/'fejl')."""
    rec = cache.get(noegle)
    if rec and rec["status"] in ("ok", "delt"):
        return rec["status"]
    try:
        rows = run(q)
        if rows is None and not del_ved_timeout:
            sov(30)
            rows = run(q)
            if rows is None:
                raise HentFejl("timeout")
    except HentFejl as ex:
        post = {"noegle": noegle, "status": "fejl", "fejl": str(ex)[:200]}
        skriv_post(sti, post)
        cache[noegle] = post
        print(f"{noegle}: FEJL ({str(ex)[:80]})", flush=True)
        return "fejl"
    post = {"noegle": noegle, "status": "delt"} if rows is None else {"noegle": noegle, "status": "ok", "data": rows}
    skriv_post(sti, post)
    cache[noegle] = post
    return post["status"]


def _qid(uri: str) -> str:
    return uri.rsplit("/", 1)[1]


def hent_byer(mappe, run, sov=time.sleep) -> None:
    sti = _cache(mappe) / "byer.jsonl"
    cache = laes_cache(sti)
    if _kald(sti, cache, "lande", LANDE_Q, run, sov) != "ok":
        return
    lande = sorted({_qid(b["land"]["value"]) for b in cache["lande"]["data"]})
    for land in lande:
        status = _kald(sti, cache, f"by_{land}", by_q(land, BEFOLKNING_MIN, None), run, sov, del_ved_timeout=True)
        if status == "delt":
            for lo, hi in BEFOLKNINGSBAAND:
                _kald(sti, cache, _baand_noegle(land, lo, hi), by_q(land, lo, hi), run, sov)


# --- typenavne ----------------------------------------------------------------------------------------------------

def typer_q(qids: list[str]) -> str:
    vals = " ".join("wd:" + q for q in qids)
    sprog = ",".join(f'"{s}"' for s in TYPESPROG)
    return (f"SELECT ?t ?l ?sprog WHERE {{ VALUES ?t {{ {vals} }} ?t rdfs:label ?l . "
            f"FILTER(LANG(?l) IN ({sprog})) BIND(LANG(?l) AS ?sprog) }}")


def _typer_hentet(cache: dict) -> dict[str, dict]:
    navne: dict[str, dict] = {}
    for rec in cache.values():
        if rec["status"] == "ok":
            for q in rec["qids"]:
                navne.setdefault(q, {})
            for q, d in rec["data"].items():
                navne[q].update(d)
    return navne


def hent_typer(mappe, run, sov=time.sleep) -> None:
    sti = _cache(mappe) / "typer.jsonl"
    cache = laes_cache(sti)
    raekker = [*_alle_raekker(mappe, "fliser"), *_alle_raekker(mappe, "byer")]
    lande = laes_cache(_cache(mappe) / "byer.jsonl").get("lande", {})
    landeliste = {_qid(b["land"]["value"]) for b in lande.get("data", []) if lande.get("status") == "ok"}
    # typenavne OG landenavne hentes med samme mekanisme (én label-forespørgsel for alle koder)
    brugte = sorted({p for e in raekker for p in _p31(e)} | {q for e in raekker for q in _land(e)} | landeliste)
    mangler = [q for q in brugte if q not in _typer_hentet(cache)]
    for i in range(0, len(mangler), TYPEBATCH):
        batch = mangler[i:i + TYPEBATCH]
        noegle = "typer_" + hashlib.sha1(" ".join(batch).encode()).hexdigest()[:16]
        try:
            rows = run(typer_q(batch))
            if rows is None:
                raise HentFejl("timeout")
        except HentFejl as ex:
            post = {"noegle": noegle, "status": "fejl", "qids": batch, "fejl": str(ex)[:200]}
            skriv_post(sti, post)
            cache[noegle] = post
            print(f"typenavne ({len(batch)}): FEJL ({str(ex)[:80]})", flush=True)
            continue
        data: dict[str, dict] = {}
        for b in rows:
            data.setdefault(_qid(b["t"]["value"]), {})[b["sprog"]["value"]] = b["l"]["value"]
        post = {"noegle": noegle, "status": "ok", "qids": batch, "data": data}
        skriv_post(sti, post)
        cache[noegle] = post


# --- indlæsning til matcheren -------------------------------------------------------------------------------------

def _p31(b: dict) -> list[str]:
    return [_qid(t) for t in b.get("p31", {}).get("value", "").split("|") if t]


def _land(b: dict) -> list[str]:
    return [_qid(t) for t in b.get("land", {}).get("value", "").split("|") if t]


def _alle_raekker(mappe, art) -> list[dict]:
    rows = []
    for rec in laes_cache(_cache(mappe) / f"{art}.jsonl").values():
        if rec["status"] == "ok" and rec["noegle"] != "lande" and (art != "fliser" or rec.get("v") == FLISE_VERSION):
            rows.extend(rec["data"])
    return rows


def _entitet(b: dict) -> dict | None:
    c = b.get("c", {}).get("value", "")
    if not c.startswith("Point(") or not c.endswith(")"):
        return None
    try:
        lon, lat = (float(x) for x in c[6:-1].split())
    except ValueError:
        return None
    names = [n for n in b.get("names", {}).get("value", "").split("|") if n]
    e = {"qid": _qid(b["item"]["value"]), "names": names, "label": names[0] if names else "", "p31": _p31(b),
         "lat": lat, "lon": lon, "land": _land(b)}
    if "befolkning" in b:
        try:
            e["befolkning"] = int(float(b["befolkning"]["value"]))
        except ValueError:
            pass
    return e


def _entiteter(rows: list[dict]) -> list[dict]:
    out: dict[str, dict] = {}
    for b in rows:
        e = _entitet(b)
        if e is None:
            continue
        if e["qid"] in out:  # flere koordinater eller flere bånd: første punkt, største befolkning
            if e.get("befolkning", 0) > out[e["qid"]].get("befolkning", 0):
                out[e["qid"]]["befolkning"] = e["befolkning"]
            out[e["qid"]]["land"] = list(dict.fromkeys([*out[e["qid"]]["land"], *e["land"]]))
            continue
        out[e["qid"]] = e
    return list(out.values())


# Gulv for bylisten (fix-runde 1): en landeliste eller byliste, der kommer »ok« tilbage, men tom eller delvis (forkert
# landekode, ændret Wikidata-model), må ikke gøre navnefælletjekket blindt. Bylisten tæller kun som komplet, hvis den
# har mindst MIN_LANDE lande, alle ankerlande og alle ankerbyer (≥ 20.000 indbyggere, spec D.2's kendte navnefæller).
# Ellers står mangelen i fejl["lande"], og alle grene, der bruger bylisten, giver 'fejl'. MIN_LANDE er ikke målt
# (Europas lande med P31 country/sovereign state og P30 Europa er ~45-50); 35 er et forsigtigt gulv.
MIN_LANDE = 35
ANKERLANDE = {"Q35": "DK", "Q183": "DE", "Q142": "FR", "Q36": "PL", "Q34": "SE"}
ANKERBYER = ("paris", "hannover", "wittenberg")


def _enkel(s: str) -> str:
    s = unicodedata.normalize("NFKD", (s or "").lower())
    return " ".join("".join(c for c in s if not unicodedata.combining(c)).split())


def _har_by(byer: list[dict], anker: str) -> bool:
    """Ankerbyen findes, hvis et navn er ankeret eller ender på det (»Lutherstadt Wittenberg«)."""
    return any(_enkel(n) == anker or _enkel(n).endswith(" " + anker) for e in byer for n in e["names"])


def indlaes(mappe, boks=KERNE, trin=TRIN) -> dict:
    """Cachen som matcherens input: {"kerne": [...], "byer": [...], "typer": {p31: navn}, "fejl": {...}}.
    `fejl` lister fejlede *og manglende* fliser, lande og typekoder."""
    fl = laes_cache(_cache(mappe) / "fliser.jsonl")
    fejl_fliser: list[str] = []
    kerne_rows: list[dict] = []

    def gaa(w, s, e, n):
        rec = fl.get(flise_noegle(w, s, e, n))
        if not rec or rec["status"] == "fejl":
            fejl_fliser.append(flise_noegle(w, s, e, n))
        elif rec["status"] == "delt":
            for d in delfliser(w, s, e, n):
                gaa(*d)
        elif rec.get("v") != FLISE_VERSION:  # cacheformat uden land: manglende, ikke »intet land«
            fejl_fliser.append(flise_noegle(w, s, e, n))
        else:
            kerne_rows.extend(rec["data"])

    for t in top_fliser(boks, trin):
        gaa(*t)

    by = laes_cache(_cache(mappe) / "byer.jsonl")
    fejl_lande: list[str] = []
    by_rows: list[dict] = []
    if not by.get("lande") or by["lande"]["status"] != "ok":
        fejl_lande.append("landelisten")
    else:
        lande = sorted({_qid(b["land"]["value"]) for b in by["lande"]["data"]})
        if len(lande) < MIN_LANDE:
            fejl_lande.append(f"landelisten har kun {len(lande)} lande (gulv {MIN_LANDE})")
        fejl_lande += [f"ankerland {kode} ({q}) mangler" for q, kode in ANKERLANDE.items() if q not in lande]
        for land in lande:
            rec = by.get(f"by_{land}")
            med_land = {"land": {"value": ENTITET + land}}  # landet er forespørgslens P17-værdi
            if rec and rec["status"] == "ok":
                by_rows.extend({**b, **med_land} for b in rec["data"])
            elif rec and rec["status"] == "delt":
                for lo, hi in BEFOLKNINGSBAAND:
                    r2 = by.get(_baand_noegle(land, lo, hi))
                    if r2 and r2["status"] == "ok":
                        by_rows.extend({**b, **med_land} for b in r2["data"])
                    else:
                        fejl_lande.append(f"{land} ({lo}-{hi or 'max'})")
            else:
                fejl_lande.append(land)

    kerne = _entiteter(kerne_rows)
    byer = _entiteter(by_rows)
    if "landelisten" not in fejl_lande:
        fejl_lande += [f"ankerby {a} mangler" for a in ANKERBYER if not _har_by(byer, a)]
    hentet = _typer_hentet(laes_cache(_cache(mappe) / "typer.jsonl"))
    typenavne = {q: next((d[s] for s in TYPESPROG if d.get(s)), "") for q, d in hentet.items()}
    brugte = {p for e in kerne + byer for p in e["p31"]}
    fejl_typer = sorted(brugte - set(hentet))
    # Landenavne: da, så en, så de (spec E viser landet på kortet); mangler et navn, bruges koden på kortet.
    landenavne = {q: next((d[s] for s in ("da", "en", "de") if d.get(s)), "") for q, d in hentet.items()}
    return {"kerne": kerne, "byer": byer, "typer": typenavne, "landenavne": landenavne,
            "fejl": {"fliser": fejl_fliser, "lande": fejl_lande, "typer": fejl_typer}}


def hent_alt(mappe, run=None, boks=KERNE, trin=TRIN, sov=time.sleep) -> dict:
    if run is None:
        def run(q):
            return hent(q, sov=sov)
    hent_fliser(mappe, run, boks, trin, sov)
    hent_byer(mappe, run, sov)
    hent_typer(mappe, run, sov)
    data = indlaes(mappe, boks, trin)
    f = data["fejl"]
    print(f"kerne: {len(data['kerne'])} emner | byer: {len(data['byer'])} | typenavne: {len(data['typer'])}",
          flush=True)
    print(f"fejl: {len(f['fliser'])} fliser, {len(f['lande'])} lande, {len(f['typer'])} typekoder"
          + (" — kør igen for at hente dem" if any(f.values()) else ""), flush=True)
    for art in ("fliser", "lande", "typer"):
        if f[art]:
            print(f"  {art}: {', '.join(f[art][:20])}{' …' if len(f[art]) > 20 else ''}", flush=True)
    return data


# --- etiketter (labels og aliaser i alle sprog) --------------------------------------------------------------------
# Kort spor 2, runde 2 (R2): matcheren skal kunne se, om et navn er emnets label eller kun et alias (SPARQL-laget
# blander dem i `names`). Hentes via wbgetentities (≤ 50 QID'er pr. kald) for de QID'er, match.py skriver i
# `<mappe>/mangler-etiketter.json`. Resultatet står i `<mappe>/cache/etiketter.json`: {QID: {"labels": [...],
# "aliases": [...]}}. En QID, Wikidata ikke kender (slettet), får `"findes_ikke": true` og tomme lister; en QID, der
# ikke kunne hentes, står IKKE i filen (så match.py bliver ved med at kræve den) og i `<mappe>/etiketter-fejl.json`.

API = "https://www.wikidata.org/w/api.php"
ETIKETBLOK = 50


def hent_api(ids: list[str], opener=urllib.request.urlopen, sov=time.sleep) -> dict:
    """Ét wbgetentities-kald (labels + aliaser). Samme pause, Retry-After og forsøg som `hent`; et afkortet, ugyldigt
    eller fejlmeldt svar er en fejl (HentFejl), aldrig et tomt resultat."""
    url = API + "?" + urllib.parse.urlencode({"action": "wbgetentities", "ids": "|".join(ids),
                                              "props": "labels|aliases", "format": "json"})
    sidste = ""
    for forsoeg in range(FORSOEG):
        sov(1.0)
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
            with opener(req, timeout=90) as r:
                svar = json.loads(r.read())
            if not isinstance(svar, dict) or "error" in svar or not isinstance(svar.get("entities"), dict):
                raise ValueError("svar uden entities" + (f" ({svar['error'].get('code')})" if isinstance(
                    svar, dict) and isinstance(svar.get("error"), dict) else ""))
            return svar["entities"]
        except urllib.error.HTTPError as e:
            ra = e.headers.get("Retry-After") if e.headers else None
            kode = e.code
            e.close()
            sidste = f"HTTP {kode}"
            if kode in (429, 503):
                sov((int(ra) if ra and ra.isdigit() else 30) + 3)
                continue
            sov(5 * (forsoeg + 1))
        except (ValueError, KeyError, TypeError) as ex:
            sidste = f"ugyldigt svar: {str(ex)[:80]}"
            sov(5 * (forsoeg + 1))
        except Exception as ex:  # noqa: BLE001 — netværksfejl
            sidste = str(ex)[:120]
            sov(5 * (forsoeg + 1))
    raise HentFejl(f"opgav efter {FORSOEG} forsøg ({sidste}): {len(ids)} QID'er")


def _etiket_post(e: dict) -> dict:
    if not isinstance(e, dict) or "missing" in e:
        return {"labels": [], "aliases": [], "findes_ikke": True}
    labels = [v["value"] for v in (e.get("labels") or {}).values() if isinstance(v, dict) and v.get("value")]
    aliaser = [a["value"] for lst in (e.get("aliases") or {}).values() if isinstance(lst, list)
               for a in lst if isinstance(a, dict) and a.get("value")]
    return {"labels": labels, "aliases": aliaser}


def _skriv_json_atomisk(sti: Path, data) -> None:
    sti.parent.mkdir(parents=True, exist_ok=True)
    tmp = sti.with_name(sti.name + ".tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, sti)


def laes_etiketter(mappe) -> dict:
    sti = _cache(mappe) / "etiketter.json"
    if not sti.exists():
        return {}
    try:
        d = json.loads(sti.read_text(encoding="utf-8"))
    except (OSError, ValueError) as ex:
        raise SystemExit(f"{sti} kan ikke læses ({ex}) — slet den og kør wikidata.py --etiketter igen")
    if not isinstance(d, dict):
        raise SystemExit(f"{sti} har ikke formen {{QID: {{labels, aliases}}}}")
    return d


def hent_etiketter(mappe, api=None, sov=time.sleep) -> dict:
    """Henter etiketter for QID'erne i `<mappe>/mangler-etiketter.json`, der endnu ikke står i cachen. Skriver
    cachen atomisk efter hver blok. Returnerer {"hentet", "fejlet", "i_forvejen"}."""
    if api is None:
        def api(ids):
            return hent_api(ids, sov=sov)
    mappe = Path(mappe)
    mf = mappe / "mangler-etiketter.json"
    if not mf.exists():
        raise SystemExit(f"{mf} findes ikke — kør match.py først (den skriver listen over QID'er)")
    ids = json.loads(mf.read_text(encoding="utf-8"))
    if not isinstance(ids, list) or not all(isinstance(q, str) for q in ids):
        raise SystemExit(f"{mf} skal være en liste af QID'er")
    sti = _cache(mappe) / "etiketter.json"
    cache = laes_etiketter(mappe)
    ids = sorted(set(ids))
    mangler = [q for q in ids if q not in cache]
    fejlede: list[dict] = []
    hentet = 0
    for i in range(0, len(mangler), ETIKETBLOK):
        blok = mangler[i:i + ETIKETBLOK]
        try:
            ents = api(blok)
        except HentFejl as ex:
            fejlede.append({"qids": blok, "fejl": str(ex)[:200]})
            print(f"etiketter ({len(blok)}): FEJL ({str(ex)[:80]})", flush=True)
            continue
        ikke_svaret = [q for q in blok if q not in ents]
        if ikke_svaret:
            fejlede.append({"qids": ikke_svaret, "fejl": "ikke med i svaret"})
            print(f"etiketter: {len(ikke_svaret)} QID'er ikke med i svaret", flush=True)
        for q in blok:
            if q in ents:
                cache[q] = _etiket_post(ents[q])
                hentet += 1
        _skriv_json_atomisk(sti, cache)
    fejl_sti = mappe / "etiketter-fejl.json"
    if fejlede:
        _skriv_json_atomisk(fejl_sti, fejlede)
    elif fejl_sti.exists():
        fejl_sti.unlink()
    n_fejl = sum(len(f["qids"]) for f in fejlede)
    print(f"etiketter: {hentet} hentet, {n_fejl} fejlet, {len(ids) - len(mangler)} lå i cachen"
          + (" — kør igen for at hente de fejlede" if n_fejl else ""), flush=True)
    return {"hentet": hentet, "fejlet": n_fejl, "i_forvejen": len(ids) - len(mangler)}


def uden_for_repo(mappe) -> Path:
    """Private filer må aldrig ligge i repoet (spec D.6)."""
    p = Path(mappe).expanduser().resolve()
    repo = Path(__file__).resolve().parents[2]
    if p == repo or repo in p.parents:
        raise SystemExit(f"mappen {p} ligger i repoet — brug en privat mappe uden for repoet")
    return p


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Kort spor 2: henter Wikidata-fliser, byer og typenavne til cachen")
    ap.add_argument("mappe", help="privat arbejdsmappe uden for repoet (cache i <mappe>/cache/)")
    ap.add_argument("--etiketter", action="store_true",
                    help="hent labels og aliaser for QID'erne i <mappe>/mangler-etiketter.json (skrevet af match.py)")
    args = ap.parse_args(argv)
    mappe = uden_for_repo(args.mappe)
    mappe.mkdir(parents=True, exist_ok=True)
    if args.etiketter:
        return 1 if hent_etiketter(mappe)["fejlet"] else 0
    data = hent_alt(mappe)
    return 1 if any(data["fejl"].values()) else 0


if __name__ == "__main__":
    sys.exit(main())

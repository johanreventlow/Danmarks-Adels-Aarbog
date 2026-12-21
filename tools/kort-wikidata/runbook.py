#!/usr/bin/env python3
"""Kort spor 2, Task 7: datablokken til prod fra den godkendte, fletede inputfil (spec B, C, G.3).

    python3 -I tools/kort-wikidata/runbook.py <match-godkendt.jsonl> <ud.sql> [--alle-steder <alle_steder.json>]

Input (privat, uden for repoet):
- `<input>` fra flet.py (Task 6) med `<input>.sha256` (frosset) og godkendelsesmærket `<input>.godkendt.json`. Mærket
  skal have `godkendt: true`, `stop: false` og `output_sha256` = inputfilens sha256; ellers afvises filen.
- `alle_steder.json` fra udtraek.R (Task 5), som standard ved siden af inputfilen: førtilstanden for et genbrugt sted
  uden egen sted-linje og for stedet bag en genberegnet forælder.

Output: `<ud>` (SQL) og `<ud>.sha256` (`<sha>  <navn>`, tjekbar med `shasum -a 256 -c`), begge skrevet atomisk og
aldrig overskrevet. Returværdien (og CLI'ens udskrift) er filens sha256. SQL'en har ingen BEGIN/COMMIT og ingen
psql-metakommandoer: den køres i ÉN transaktion af kalderen (`psql -1 -f` eller Supabase-MCP `apply_migration`) og
afviser selv at køre uden (KORT_SPOR2_IKKE_EN_TRANSAKTION). Den bærer inputfilens, mærkets og alle_steder.json's
sha256 samt HTML-, svar- og matchfilens sha256 fra mærket i sit hoved og igen i sidste linje af udskriften
(KORT_SPOR2_BEVIS, med de forventede tal). Den rummer steds- og godsnavne (som forudsætninger), aldrig personer og
aldrig kandidatlister.

Klynger (spec G.3, H1): ét ændringssæt pr. klynge. En godsklynge = én godshandling (et godssted og alle de godser, der
får det som godssted_id); en stedklynge = ét øvrigt sted på niveau 1/2. Ingen række skrives i to klynger. Et genbrugt
sted skrives kun i godsets klynge; dets egen sted-linje skal være enig med godslinjen, ellers afvises filen.

Generatoren afviser (SystemExit, intet skrevet) i stedet for at gætte: se `_fejl`-kaldene. Kørsel, sha-tjek, backup,
generalprøve, prod og fortrydelse: docs/runbooks/2026-12-03-kort-spor2-datablok.md (fortryd:
docs/runbooks/2026-12-03-kort-spor2-fortryd.sql).
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import math
import os
import re
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent


def _laes_modul(navn: str, fil: str):
    # `python3 -I` lægger ikke scriptets mappe på sys.path: indlæs søskende via sti (som match.py).
    if navn in sys.modules:
        return sys.modules[navn]
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


match = _laes_modul("kort_match", "match.py")
byg_ark = _laes_modul("kort_byg_ark", "byg_ark.py")

RUNBOOK_DOK = "docs/runbooks/2026-12-03-kort-spor2-datablok.md"
TAG = "$kortspor2$"
OPERATION = "kort_spor2"
PRAEFIKS = "kort-spor2:"
PLACE_TYPER = frozenset({"gods", "kirke", "bygning", "gade", "bydel", "by", "sogn", "herred", "amt", "land", "region",
                         "andet"})
OMRAADE = frozenset({"land", "region"})
SIKKERHED = frozenset({"sikker", "omtrentlig"})
QID = re.compile(r"^Q[1-9][0-9]*$")
TOLERANCE = "1e-9"  # grader (~0,1 mm): udtrækkets JSON-koordinater mod basens double precision
STEDFELTER = ("navn", "lat", "lon", "type", "parent_id")
GODSFELTER = ("navn", "slags", "sted_id")


def _fejl(msg: str):
    raise SystemExit(f"runbook afviser: {msg}")


# --- SQL-literaler (ingen fritekst i kommentarer eller uden for '…') ------------------------------------------------

def _tekst(s) -> str:
    if s is None:
        return "NULL::text"
    if not isinstance(s, str):
        _fejl(f"ventede tekst, fik {type(s).__name__}")
    if TAG in s or "\x00" in s:
        _fejl("en tekst rummer dollar-tagget $kortspor2$ eller et NUL-tegn")
    return "'" + s.replace("'", "''") + "'"


def _tal(x) -> str:
    if x is None:
        return "NULL::double precision"
    if isinstance(x, bool) or not isinstance(x, (int, float)) or not math.isfinite(float(x)):
        _fejl(f"ugyldig koordinat {x!r}")
    return f"{float(x)!r}::double precision"


def _id(x) -> str:
    if x is None:
        return "NULL::bigint"
    if isinstance(x, bool) or not isinstance(x, int):
        _fejl(f"ugyldigt id {x!r}")
    return f"{x}::bigint"


def _ids(xs) -> str:
    return "ARRAY[" + ",".join(str(int(x)) for x in xs) + "]::bigint[]"


def _tekstids(xs) -> str:
    return "ARRAY[" + ",".join(f"'{int(x)}'" for x in xs) + "]::text[]"


def _er_id(x) -> bool:
    return isinstance(x, int) and not isinstance(x, bool)


def _koord_lig(kol: str, x) -> str:
    """Førtilstandens koordinat (fra udtrækket) mod basens: NULL eller inden for TOLERANCE."""
    if x is None:
        return f"{kol} IS NULL"
    return f"({kol} IS NOT NULL AND abs({kol} - {_tal(x)}) < {TOLERANCE})"


def _sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


# --- indlæsning og validering ---------------------------------------------------------------------------------------

def _laes_maerke(input_sti: Path, input_sha: str) -> tuple[dict, str]:
    p = input_sti.with_name(input_sti.name + ".godkendt.json")
    if not p.is_file():
        _fejl(f"{p.name} mangler — inputfilen er ikke godkendt af flet.py (Task 6)")
    raa = p.read_bytes()
    try:
        m = json.loads(raa.decode("utf-8"))
    except (ValueError, UnicodeDecodeError) as e:
        _fejl(f"godkendelsesmærket kan ikke læses: {e}")
    if not isinstance(m, dict) or m.get("godkendt") is not True or m.get("stop") is not False:
        _fejl("godkendelsesmærket siger ikke godkendt=true og stop=false")
    if m.get("output_sha256") != input_sha:
        _fejl("godkendelsesmærkets output_sha256 er ikke inputfilens sha256 — mærket hører til en anden fil")
    for k in ("input_sha256", "html_sha256", "svar_sha256"):
        if not isinstance(m.get(k), str) or not re.fullmatch(r"[0-9a-f]{64}", m[k]):
            _fejl(f"godkendelsesmærket mangler en gyldig {k}")
    return m, _sha(raa)


def _valider_raekke(r: dict):
    art, rid = r.get("art"), r.get("id")
    if art not in ("sted", "gods") or not _er_id(rid):
        _fejl(f"ukendt række (art {art!r}, id {rid!r})")
    hvem = f"{art} {rid}"
    if r.get("niveau") not in (1, 2, 3, 4):
        _fejl(f"{hvem}: ugyldigt niveau {r.get('niveau')!r}")
    if not isinstance(r.get("foer"), dict):
        _fejl(f"{hvem}: førtilstanden mangler")
    t, lat, lon, sik, qid = r.get("type"), r.get("lat"), r.get("lon"), r.get("sikkerhed"), r.get("qid")
    if t is not None and t not in PLACE_TYPER:
        _fejl(f"{hvem}: type {t!r} er ikke i place_type")
    if (lat is None) != (lon is None):
        _fejl(f"{hvem}: lat og lon skal begge være sat eller begge mangle")
    if lat is not None:
        _tal(lat), _tal(lon)
        if not (-90 <= lat <= 90 and -180 <= lon <= 180):
            _fejl(f"{hvem}: koordinaten ligger uden for jorden")
        if sik not in SIKKERHED:
            _fejl(f"{hvem}: koordinat uden sikkerhed (sikker/omtrentlig)")
        if t in OMRAADE:
            _fejl(f"{hvem}: et land/en region har aldrig en koordinat")
    if sik is not None and sik not in SIKKERHED:
        _fejl(f"{hvem}: ukendt sikkerhed {sik!r}")
    rolle = r.get("qid_rolle")
    if r["niveau"] in (1, 2):
        if not isinstance(qid, str) or not QID.match(qid):
            _fejl(f"{hvem}: niveau {r['niveau']} uden gyldig QID")
        if rolle not in ("identitet", "laant"):
            _fejl(f"{hvem}: niveau {r['niveau']} uden qid_rolle (identitet/laant) — inputfilen er fra før "
                  "QID-rollen og må ikke bruges")
        if rolle == "laant" and lat is None:
            _fejl(f"{hvem}: et lånt QID uden koordinat (punktet skal være lånt fra emnet)")
    elif qid is not None or lat is not None or rolle is not None:
        _fejl(f"{hvem}: niveau {r['niveau']} med QID, qid_rolle eller koordinat")


def _foer_sted(pid: int, steder: dict, alle: dict, hvorfor: str) -> dict:
    """Et steds førtilstand: fra dets sted-linje, ellers fra alle_steder.json (Task 5-kontrakten). Afviser uden.

    Fix-runde 1 (I3): førtilstanden dækker også koord_kilde og koord_sikkerhed, som kernen overskriver. En sted-linje
    skal have begge felter (Task 5's `foer`); alle_steder.json har dem ikke (kun id, navn, type, parent_id, lat, lon),
    så dér læses de som ukendte. Et udtræk fra før DDL'en har koordinater uden kilde; DDL-blokken backfiller netop de
    rækker (`lat IS NOT NULL AND koord_kilde IS NULL`) til 'ukendt'/'sikker', så det er den forventede værdi. Efter
    DDL'en kan en koordinat ikke stå uden kilde (CHECK place_koord_proveniens), så reglen rammer kun før-DDL-udtræk."""
    if pid in steder:
        f = steder[pid]["foer"]
        felter = STEDFELTER + ("koord_kilde", "koord_sikkerhed")
    elif pid in alle:
        f = alle[pid]
        felter = STEDFELTER
    else:
        _fejl(f"sted {pid} ({hvorfor}): førtilstanden mangler — hverken en sted-linje eller en række i alle_steder.json")
    for k in felter:
        if k not in f:
            _fejl(f"sted {pid} ({hvorfor}): førtilstanden mangler feltet {k}")
    if not isinstance(f["navn"], str) or not f["navn"].strip():
        _fejl(f"sted {pid} ({hvorfor}): førtilstanden har intet navn")
    ud = {k: f[k] for k in STEDFELTER}
    ud["wikidata_qid"] = f.get("wikidata_qid")
    kilde, sik = f.get("koord_kilde"), f.get("koord_sikkerhed")
    if f["lat"] is not None and kilde is None:
        kilde, sik = "ukendt", (sik if sik is not None else "sikker")
    ud["koord_kilde"], ud["koord_sikkerhed"] = kilde, sik
    return ud


def _bevar_koordinat(pid: int, ny_lat, fs: dict, hvad: str):
    """I1: ingen skrivning må sætte lat/lon NULL på et sted, hvis førtilstand har en koordinat (alle veje)."""
    if ny_lat is None and fs["lat"] is not None:
        _fejl(f"sted {pid}: {hvad} ville fjerne stedets eksisterende koordinat — afgør det i arket/flet")


def planlaeg(rækker: list[dict], alle_steder: list[dict]) -> list[dict]:
    """Klyngerne, fail closed. Hver: art, nr (sættes af kalderen), og hvad blokken skal tjekke og skrive."""
    set_noegler = set()
    for r in rækker:
        _valider_raekke(r)
        n = (r["art"], r["id"])
        if n in set_noegler:
            _fejl(f"{r['art']} {r['id']} står to gange")
        set_noegler.add(n)
    steder = {r["id"]: r for r in rækker if r["art"] == "sted"}
    gods = {r["id"]: r for r in rækker if r["art"] == "gods"}
    alle = {}
    for s in alle_steder:
        if not isinstance(s, dict) or not _er_id(s.get("id")):
            _fejl("alle_steder.json har en række uden gyldigt id")
        alle[s["id"]] = s

    # Godsgrupper (krav 2): hvert medlem har sin egen række med præcis samme gruppe og samme værdier.
    grupper: dict[tuple, list[dict]] = {}
    for r in gods.values():
        gh = r.get("godshandling")
        if not isinstance(gh, dict) or not isinstance(gh.get("estate_ids"), list) or not gh["estate_ids"]:
            _fejl(f"gods {r['id']}: godshandlingen mangler")
        ids = gh["estate_ids"]
        if not all(_er_id(x) for x in ids) or len(set(ids)) != len(ids) or r["id"] not in ids:
            _fejl(f"gods {r['id']}: ugyldig estate_ids {ids!r}")
        for k in ("genbrug_place_id", "parent_id"):
            if gh.get(k) is not None and not _er_id(gh[k]):
                _fejl(f"gods {r['id']}: ugyldig {k}")
        for k in GODSFELTER:
            if k not in r["foer"]:
                _fejl(f"gods {r['id']}: førtilstanden mangler feltet {k}")
        if r["foer"]["sted_id"] is not None and not _er_id(r["foer"]["sted_id"]):
            _fejl(f"gods {r['id']}: ugyldigt sted_id i førtilstanden")
        grupper.setdefault(tuple(sorted(ids)), []).append(r)
    for noegle, medl in grupper.items():
        for eid in noegle:
            if eid not in gods:
                _fejl(f"godserne {list(noegle)}: gods {eid} står i gruppen, men har ingen egen række")
            egen = tuple(sorted(gods[eid]["godshandling"]["estate_ids"]))
            if egen != noegle:
                _fejl(f"godserne {list(noegle)} og {list(egen)} er uenige om gruppen (gods {eid})")
        rep = medl[0]
        for r in medl[1:]:
            for f in ("niveau", "sikkerhed", "qid", "qid_rolle", "lat", "lon", "type"):
                if r.get(f) != rep.get(f):
                    _fejl(f"godserne {list(noegle)} er uenige om {f} (gods {rep['id']} og {r['id']})")
            for f in ("genbrug_place_id", "parent_id", "genbrug_ryddet"):
                if r["godshandling"].get(f) != rep["godshandling"].get(f):
                    _fejl(f"godserne {list(noegle)} er uenige om {f} (gods {rep['id']} og {r['id']})")
        if rep.get("type") not in ("gods", "region"):
            _fejl(f"godserne {list(noegle)}: et godssted er gods eller region (fik {rep.get('type')!r})")

    # Spec B.2: godser med samme QID deler ét sted; ét sted genbruges af højst én godshandling.
    qid_hos: dict[str, tuple] = {}
    genbrug_hos: dict[int, tuple] = {}
    for noegle, medl in grupper.items():
        rep = medl[0]
        if rep["niveau"] in (1, 2) and rep.get("qid_rolle") == "identitet":  # et lånt QID kan deles af flere
            if rep["qid"] in qid_hos:
                _fejl(f"QID {rep['qid']} står på to godshandlinger ({list(qid_hos[rep['qid']])} og {list(noegle)})")
            qid_hos[rep["qid"]] = noegle
        g = rep["godshandling"].get("genbrug_place_id")
        if g is not None:
            if g in genbrug_hos:
                _fejl(f"sted {g} genbruges af to godshandlinger ({list(genbrug_hos[g])} og {list(noegle)})")
            genbrug_hos[g] = noegle

    klynger = []
    for noegle in sorted(grupper):
        rep = gods[noegle[0]]
        gh = rep["godshandling"]
        genbrug = gh.get("genbrug_place_id")
        koord = rep["lat"] is not None
        har_qid = rep["niveau"] in (1, 2)
        k = {"art": "gods", "godser": [gods[e] for e in noegle], "estate_ids": list(noegle), "rep": rep,
             "genbrug": genbrug, "type": rep["type"],
             # `qid` = værdien i kolonnen wikidata_qid: kun en identitet. Et lånt punkt giver NULL (QID'et står kun i
             # ændringssættets beskrivelse, `laant_qid`). `skriv` = saet_stedkoordinat skal kaldes (koordinat/identitet).
             "qid": rep["qid"] if har_qid and rep.get("qid_rolle") == "identitet" else None,
             "laant_qid": rep["qid"] if har_qid and rep.get("qid_rolle") == "laant" else None, "skriv": har_qid,
             "lat": rep["lat"], "lon": rep["lon"], "sikkerhed": rep["sikkerhed"] if koord else None}
        if genbrug is not None:
            fs = _foer_sted(genbrug, steder, alle, f"genbrugt af godserne {list(noegle)}")
            if genbrug in steder:
                linje = steder[genbrug]
                for f in ("niveau", "qid", "qid_rolle", "lat", "lon", "sikkerhed", "type"):
                    if linje.get(f) != rep.get(f):
                        _fejl(f"sted {genbrug} er genbrugt af godserne {list(noegle)}, men stedets egen linje er "
                              f"uenig med godslinjen om {f} — afgør det i arket/flet (fx et arkvalg på kun den ene)")
            if rep["type"] == "region" and fs["lat"] is not None:
                _fejl(f"sted {genbrug}: et områdemajorat (region) kan ikke genbruge et sted med koordinat")
            if k["skriv"]:  # så kaldes saet_stedkoordinat, som skriver lat/lon (også NULL)
                _bevar_koordinat(genbrug, rep["lat"], fs, f"godshandlingen {list(noegle)} (QID uden koordinat)")
            k["foer_sted"] = fs
            k["navn"] = None
            k["parent"] = ("fil", gh["parent_id"]) if gh.get("parent_id") is not None else ("ingen", None)
        else:
            navn = match.godsstednavn(rep["navn"] or "")
            if not navn.strip():
                _fejl(f"godserne {list(noegle)}: det nye godssted får intet navn")
            k["navn"] = navn
            k["foer_sted"] = None
            if gh.get("parent_id") is not None:
                k["parent"] = ("fil", gh["parent_id"])
            elif gh.get("genbrug_ryddet") is not True:
                # Slutreview M3: matcheren satte bevidst NULL (fx S er ikke et sogn/herred); kun når flet har ryddet et
                # genbrug, genberegnes forælderen.
                k["parent"] = ("ingen", None)
            else:
                # Krav 3: parent_id genberegnes fra godsernes sted_id (se Reglen i filens hoved).
                sted_ids = sorted({g["foer"]["sted_id"] for g in k["godser"] if g["foer"]["sted_id"] is not None})
                if len(sted_ids) != 1:
                    k["parent"] = ("ingen", None)
                else:
                    s = sted_ids[0]
                    fs = _foer_sted(s, steder, alle, f"sted_id for godserne {list(noegle)}")
                    samme = match.fuldnoegle(fs["navn"]) == match.navnenoegle(rep["navn"] or "")
                    k["parent"] = ("foraelder" if samme else "sted", s)
                    k["parent_navn"] = fs["navn"]
        klynger.append(k)

    for pid in sorted(steder):
        r = steder[pid]
        if r["niveau"] not in (1, 2) or pid in genbrug_hos:
            continue
        fs = _foer_sted(pid, steder, alle, "sted-linjen")
        _bevar_koordinat(pid, r["lat"], fs, f"skrivningen (type {r.get('type')!r})")
        klynger.append({"art": "sted", "pid": pid, "foer_sted": fs, "skriv": True,
                        "qid": r["qid"] if r.get("qid_rolle") == "identitet" else None,
                        "laant_qid": r["qid"] if r.get("qid_rolle") == "laant" else None, "lat": r["lat"],
                        "lon": r["lon"], "sikkerhed": r["sikkerhed"] if r["lat"] is not None else None,
                        "type": r.get("type"), "parent": ("-", None)})

    # Ingen række i to klynger (skrevne steder og godser).
    skrevne = [k["genbrug"] for k in klynger if k["art"] == "gods" and k["genbrug"] is not None] + \
              [k["pid"] for k in klynger if k["art"] == "sted"]
    if len(skrevne) != len(set(skrevne)):
        _fejl("et sted står i to klynger")
    alle_godser = [e for k in klynger if k["art"] == "gods" for e in k["estate_ids"]]
    if len(alle_godser) != len(set(alle_godser)):
        _fejl("et gods står i to klynger")
    for i, k in enumerate(klynger, 1):
        k["nr"] = i
    return klynger


# --- SQL ------------------------------------------------------------------------------------------------------------

def _foer_sted_sql(pid: int, fs: dict) -> str:
    return (f"SELECT 1 FROM public.place p WHERE p.id = {pid} AND p.navn IS NOT DISTINCT FROM {_tekst(fs['navn'])}"
            f"\n       AND {_koord_lig('p.lat', fs['lat'])} AND {_koord_lig('p.lon', fs['lon'])}"
            f"\n       AND p.parent_id IS NOT DISTINCT FROM {_id(fs['parent_id'])}"
            f" AND p.type IS NOT DISTINCT FROM {_tekst(fs['type'])}"
            f"\n       AND p.wikidata_qid IS NOT DISTINCT FROM {_tekst(fs.get('wikidata_qid'))}"
            f"\n       AND p.koord_kilde IS NOT DISTINCT FROM {_tekst(fs['koord_kilde'])}"
            f" AND p.koord_sikkerhed IS NOT DISTINCT FROM {_tekst(fs['koord_sikkerhed'])}")


def _saet_kald(sted_sql: str, k: dict) -> str:
    return (f"PERFORM private.saet_stedkoordinat({sted_sql}, {_tal(k['lat'])}, {_tal(k['lon'])}, 'wikidata', "
            f"{_tekst(k['qid'])}, {_tekst(k['sikkerhed'])}, {_tekst(k['type'])});")


def _maal_sql(sted_sql: str, k: dict, type_sql: str) -> str:
    """Stedet har efter skrivningen præcis målværdierne (koordinat og proveniens som én enhed)."""
    return (f"SELECT 1 FROM public.place p WHERE p.id = {sted_sql}"
            f"\n       AND p.lat IS NOT DISTINCT FROM {_tal(k['lat'])} AND p.lon IS NOT DISTINCT FROM {_tal(k['lon'])}"
            f"\n       AND p.koord_kilde IS NOT DISTINCT FROM 'wikidata'"
            f" AND p.wikidata_qid IS NOT DISTINCT FROM {_tekst(k['qid'])}"
            f"\n       AND p.koord_sikkerhed IS NOT DISTINCT FROM {_tekst(k['sikkerhed'])}"
            f" AND p.type IS NOT DISTINCT FROM {type_sql}")


def _syv_b(steder: list[int], godser: list[int]) -> str:
    return ("SELECT 1 FROM private.creation_import_write w JOIN private.creation_import i ON i.id = w.import_id"
            "\n     WHERE i.vindue_lukket_at IS NULL"
            f"\n       AND ((w.tabel = 'place' AND w.pk->>'id' = ANY({_tekstids(steder)}))"
            f"\n         OR (w.tabel = 'estate' AND w.pk->>'id' = ANY({_tekstids(godser)})))")


def _spring(k: dict, n: int, art: str, rid: int) -> str:
    return f"""  IF v_grund IS NULL AND EXISTS ({_syv_b([k['genbrug']] if k.get('genbrug') is not None else ([k['pid']] if art == 'sted' else []), k.get('estate_ids', []))}) THEN
    v_grund := 'står på en 7b-skriveliste, hvis fortrydelsesvindue er åbent';
  END IF;
  IF v_grund IS NOT NULL THEN
    RAISE NOTICE 'KORT_SPOR2_SPRUNGET %', 'klynge {n} ({art} {rid}): ' || v_grund;
    INSERT INTO pg_temp.ks2_sprunget VALUES ({n}, '{art}', {rid}, v_grund);
    RETURN;
  END IF;"""


def _nyt_saet(n: int, art: str, rid: int, subjekt: str, laant_qid: str | None = None) -> str:
    # Et lånt punkt skriver intet QID i kolonnen; QID'et står kun her i beskrivelsen (kun validerede Q-tal).
    laant = f" · punkt lånt fra {laant_qid}" if laant_qid else ""
    assert laant_qid is None or QID.match(laant_qid), laant_qid
    return f"""  -- 4. Klyngens eget ændringssæt; beviser sætgrænsen (begin_change_set genbruger ellers et aktivt sæt).
  v_cs := public.begin_change_set('{OPERATION}', '{PRAEFIKS} {art} {rid}{laant}', '{subjekt}', {rid});
  IF v_cs IS NULL OR current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text
     OR EXISTS (SELECT 1 FROM pg_temp.ks2_saet s WHERE s.change_set = v_cs)
     OR EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = v_cs) THEN
    RAISE EXCEPTION 'KORT_SPOR2_SAET: klynge {n} fik ikke et nyt, tomt ændringssæt' USING ERRCODE = '55000';
  END IF;"""


def _aktivt(n: int) -> str:
    return f"""  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'KORT_SPOR2_SAET: et ændringssæt er allerede aktivt før klynge {n}' USING ERRCODE = '55000';
  END IF;"""


def _slut(n: int, art: str, rid: int) -> str:
    return f"""  INSERT INTO pg_temp.ks2_saet VALUES ({n}, '{art}', {rid}, v_cs, v_sted);
  -- 7. Nulstil konteksten, så næste klynge får sit eget sæt.
  PERFORM set_config('app.change_set_id', '', true);
END {TAG};"""


def _gods_blok(k: dict, af: int) -> str:
    n, ids = k["nr"], k["estate_ids"]
    rid = ids[0]
    pmode, pid = k["parent"]
    steder_m = str(k["genbrug"]) if k["genbrug"] is not None else "ny"
    parent_m = f"{pmode}:{pid}" if pid is not None else "ingen"
    l = [f"-- KLYNGE {n}/{af} gods steder={steder_m} godser={','.join(map(str, ids))} parent={parent_m}",
         f"DO {TAG}", "DECLARE v_cs bigint; v_sted bigint; v_parent bigint; v_grund text; v_n bigint;", "BEGIN",
         _aktivt(n),
         "  -- 2. Lås klyngens rækker (id-orden: stedet, så godserne)."]
    if k["genbrug"] is not None:
        l.append(f"  PERFORM 1 FROM public.place p WHERE p.id = {k['genbrug']} FOR NO KEY UPDATE;")
    l.append(f"  PERFORM 1 FROM public.estate e WHERE e.id = ANY({_ids(ids)}) ORDER BY e.id FOR NO KEY UPDATE;")
    l.append("  -- 3. Førtilstanden under låsen; en afvigelse springer klyngen over (ingen fejl).")
    for g in k["godser"]:
        f = g["foer"]
        l.append(f"""  IF v_grund IS NULL AND NOT EXISTS (SELECT 1 FROM public.estate e WHERE e.id = {g['id']}
       AND e.navn IS NOT DISTINCT FROM {_tekst(f['navn'])} AND e.slags IS NOT DISTINCT FROM {_tekst(f['slags'])}
       AND e.sted_id IS NOT DISTINCT FROM {_id(f['sted_id'])}) THEN
    v_grund := 'gods {g['id']}: navn, slags eller sted_id står ikke som i filen';
  END IF;""")
    l.append(f"""  IF v_grund IS NULL AND EXISTS (SELECT 1 FROM public.estate e WHERE e.id = ANY({_ids(ids)}) AND e.godssted_id IS NOT NULL) THEN
    v_grund := 'et gods har allerede et godssted (godssted_id er ikke NULL)';
  END IF;
  IF v_grund IS NULL AND EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'estate'
       AND r.subjekt_id = ANY({_ids(ids)}) AND r.rolle = 'sammenlagt_i') THEN
    v_grund := 'et gods er lagt sammen i et andet (sammenlagt_i)';
  END IF;""")
    if k["genbrug"] is not None:
        l.append(f"""  IF v_grund IS NULL AND NOT EXISTS ({_foer_sted_sql(k['genbrug'], k['foer_sted'])}) THEN
    v_grund := 'det genbrugte sted {k['genbrug']} står ikke som i filen';
  END IF;""")
    if pmode == "fil":
        l.append(f"""  v_parent := {pid};
  IF v_grund IS NULL AND NOT EXISTS (SELECT 1 FROM public.place p WHERE p.id = {pid}) THEN
    v_grund := 'forælderen (sted {pid}) findes ikke';
  END IF;""")
    elif pmode in ("sted", "foraelder"):
        valg = f"v_parent := {pid};" if pmode == "sted" else "v_parent := v_n;"
        l.append(f"""  -- Reglen (krav 3): forælderen læses nu, under låsen, fra godsets sted_id ({pmode}).
  SELECT p.parent_id INTO v_n FROM public.place p WHERE p.id = {pid} AND p.navn IS NOT DISTINCT FROM {_tekst(k['parent_navn'])};
  IF NOT FOUND THEN
    IF v_grund IS NULL THEN v_grund := 'godsets sted {pid} står ikke som i filen'; END IF;
  ELSE
    {valg}
  END IF;""")
    else:
        l.append("  v_parent := NULL;")
    l.append(_spring(k, n, "gods", rid))
    l.append(_nyt_saet(n, "gods", rid, "estate", k.get("laant_qid")))
    l.append("  -- 5. Kernen: godsstedet (genbrug eller nyt) og godsernes godssted_id; så koordinaten i samme sæt.")
    l.append(f"  v_sted := private.opret_godssted({_ids(ids)}, {_tekst(k['navn'])}, "
             f"{k['genbrug'] if k['genbrug'] is not None else 'NULL'}, {_tekst(k['type'])}, v_parent);")
    if k["genbrug"] is not None:
        l.append(f"""  -- 6. Retur-id.
  IF v_sted IS DISTINCT FROM {k['genbrug']} THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: opret_godssted gav sted %, ventede {k['genbrug']}', v_sted;
  END IF;""")
    else:
        l.append(f"""  -- 6. Retur-id: et nyt sted med godsstedets navn, type og forælder.
  IF v_sted IS NULL OR NOT EXISTS (SELECT 1 FROM public.place p WHERE p.id = v_sted AND p.navn = {_tekst(k['navn'])}
       AND p.type = {_tekst(k['type'])} AND p.parent_id IS NOT DISTINCT FROM v_parent) THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: opret_godssted gav ikke det ventede nye sted (%)', v_sted;
  END IF;""")
    if k["skriv"]:
        l.append("  " + _saet_kald("v_sted", k))
        l.append(f"""  IF NOT EXISTS ({_maal_sql('v_sted', k, _tekst(k['type']))}) THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: godsstedet har ikke målværdierne';
  END IF;""")
    l.append(f"""  SELECT count(*) INTO v_n FROM public.estate e WHERE e.id = ANY({_ids(ids)}) AND e.godssted_id = v_sted;
  IF v_n <> {len(ids)} THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: % af {len(ids)} godser peger på godsstedet', v_n;
  END IF;
  IF EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = v_cs
       AND NOT ((ce.tabel = 'place' AND ce.row_pk->>'id' = v_sted::text)
             OR (ce.tabel = 'estate' AND ce.row_pk->>'id' = ANY({_tekstids(ids)})))) THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: sættet rører rækker uden for klyngen';
  END IF;
  SELECT count(*) INTO v_n FROM public.change_event ce WHERE ce.change_set_id = v_cs AND ce.tabel = 'estate';
  IF v_n <> {len(ids)} THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: % estate-hændelser i sættet, ventede {len(ids)}', v_n;
  END IF;""")
    l.append(_slut(n, "gods", rid))
    return "\n".join(l)


def _sted_blok(k: dict, af: int) -> str:
    n, pid, fs = k["nr"], k["pid"], k["foer_sted"]
    type_efter = _tekst(k["type"]) if k["type"] is not None else _tekst(fs["type"])
    l = [f"-- KLYNGE {n}/{af} sted steder={pid} godser= parent=-",
         f"DO {TAG}", "DECLARE v_cs bigint; v_sted bigint := " + str(pid) + "; v_grund text; v_n bigint;", "BEGIN",
         _aktivt(n),
         "  -- 2. Lås stedet.",
         f"  PERFORM 1 FROM public.place p WHERE p.id = {pid} FOR NO KEY UPDATE;",
         "  -- 3. Førtilstanden under låsen; en afvigelse springer klyngen over (ingen fejl).",
         f"""  IF v_grund IS NULL AND NOT EXISTS ({_foer_sted_sql(pid, fs)}) THEN
    v_grund := 'sted {pid} står ikke som i filen';
  END IF;
  IF v_grund IS NULL AND EXISTS ({_maal_sql(str(pid), k, type_efter)}) THEN
    v_grund := 'sted {pid} har allerede målværdierne';
  END IF;""",
         _spring(k, n, "sted", pid),
         _nyt_saet(n, "sted", pid, "place", k.get("laant_qid")),
         "  -- 5. Kernen: koordinat og proveniens i én UPDATE (land/region: ingen koordinat, kun type og QID).",
         "  " + _saet_kald(str(pid), k),
         f"""  -- 6. Kontrol: målværdierne, og sættet rører kun stedet.
  IF NOT EXISTS ({_maal_sql(str(pid), k, type_efter)}) THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: sted {pid} har ikke målværdierne';
  END IF;
  IF EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = v_cs
       AND NOT (ce.tabel = 'place' AND ce.row_pk->>'id' = '{pid}')) THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: sættet rører rækker uden for klyngen';
  END IF;
  SELECT count(*) INTO v_n FROM public.change_event ce WHERE ce.change_set_id = v_cs;
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: klynge {n}: % hændelser i sættet, ventede 1', v_n;
  END IF;""",
         _slut(n, "sted", pid)]
    return "\n".join(l)


def byg_sql(klynger: list[dict], shaer: dict) -> str:
    af = len(klynger)
    godser = sorted(e for k in klynger if k["art"] == "gods" for e in k["estate_ids"])
    n_gods = sum(k["art"] == "gods" for k in klynger)
    n_nye = sum(k["art"] == "gods" and k["genbrug"] is None for k in klynger)
    hoved = f"""-- Kort spor 2 (Wikidata): datablok — koordinater på steder og godssteder (spec B, C, G.3).
-- Genereret af tools/kort-wikidata/runbook.py; ret ikke i hånden (generér igen fra den godkendte fil).
-- Inputfil sha256 {shaer['input']}
-- Godkendelsesmærke sha256 {shaer['maerke']}
--   match.jsonl sha256 {shaer['match']} · ark.html sha256 {shaer['html']} · svar sha256 {shaer['svar']}
-- alle_steder.json sha256 {shaer['alle']}
-- {af} klynger: {n_gods} godsklynger ({n_nye} nye godssteder, {n_gods - n_nye} genbrugte steder, {len(godser)} godser) og
-- {af - n_gods} stedklynger. Ét DO-statement og ét ændringssæt (operation '{OPERATION}', summary '{PRAEFIKS} <art> <id>') pr.
-- klynge; ingen række står i to klynger. Alt i ÉN transaktion: en fejl ruller det hele tilbage.
--
-- Runbook: {RUNBOOK_DOK}. Trinene, kort:
--   1. sha-tjek af denne fil mod generatorens sidefil: shasum -a 256 -c <fil>.sha256 (Linux: sha256sum -c);
--   2. backup af place og estate til ~/.private/ (se runbooken);
--   3. generalprøve på en prod-kopi/stand-in (rulles tilbage): psql -X -v ON_ERROR_STOP=1 -c BEGIN -f <fil> -c ROLLBACK
--      — mål tiden;
--   4. prod, kun på projektejerens ja og uden andre redaktører: psql -X -1 -v ON_ERROR_STOP=1 -f <fil>
--      (eller Supabase-MCP apply_migration med filens indhold); gem udskriften — sidste linje er KORT_SPOR2_BEVIS;
--   5. verify-enheden kort-spor2-koordinater skal være grøn;
--   6. fortryd: docs/runbooks/2026-12-03-kort-spor2-fortryd.sql (finder selv sættene).
-- Filen har ingen BEGIN/COMMIT og ingen psql-metakommandoer; kørt uden én omsluttende transaktion afviser den sig selv
-- (KORT_SPOR2_IKKE_EN_TRANSAKTION), før noget er skrevet.
--
-- Pr. klynge: (1) et aktivt ændringssæt i sessionen → KORT_SPOR2_SAET (fejl); (2) lås klyngens rækker FOR NO KEY
-- UPDATE i id-orden; (3) førtilstanden: place.navn/lat/lon/parent_id/type/wikidata_qid/koord_kilde/koord_sikkerhed og
-- estate.navn/slags/sted_id,
-- godssted_id IS NULL, ingen sammenlagt_i-relation, ingen række på en 7b-skriveliste med åbent vindue
-- (private.creation_import.vindue_lukket_at IS NULL) — en afvigelse giver NOTICE KORT_SPOR2_SPRUNGET og springer
-- klyngen over uden fejl og uden ændringssæt; (4) begin_change_set og bevis for et nyt, tomt sæt; (5) kernen
-- (private.opret_godssted / private.saet_stedkoordinat); (6) retur-id, målværdier og sætgrænse (KORT_SPOR2_KONTROL,
-- fejl); (7) nulstil app.change_set_id.
-- Hvad der skrives: steder på niveau 1/2 får koordinat og proveniens (kilde 'wikidata', QID, sikkerhed, type) i én
-- UPDATE; land/region får type og QID uden koordinat. Hvert gods i en godkendt godshandling får et godssted (også
-- uden match, spec B.5) og, med en QID, godsstedets koordinat i samme sæt. Steder på niveau 3/4 skrives ikke.
-- Reglen for forælderen til et NYT godssted uden forælder i filen (krav 3; place.type er NULL i prod, så typen
-- bruges ikke). Kun når flet har ryddet godshandlingens genbrug (godshandling.genbrug_ryddet = true); ellers er et NULL
-- fra matcheren bevidst og bliver stående (ingen forælder). Når genbrug er ryddet: har godserne præcis ét sted_id S, og har S samme normaliserede navn som det nye godssted (S var
-- genbrugsmålet), bliver forælderen S's parent_id, læst under låsen; ellers S selv. Har godserne intet eller flere
-- forskellige sted_id, ingen forælder. S's navn er en forudsætning (afviger det: KORT_SPOR2_SPRUNGET).
-- Fejl før første klynge (intet skrevet): KORT_SPOR2_IKKE_EN_TRANSAKTION (filen køres ikke i én transaktion),
-- KORT_SPOR2_STANDARD_STRINGS (standard_conforming_strings er ikke on: literalerne ville kunne læses anderledes),
-- KORT_SPOR2_AKTOER (ingen redaktionsprofil), KORT_SPOR2_DDL_MANGLER (blokken kort-spor2-koordinater er ikke i basen),
-- KORT_SPOR2_7B_MANGLER (skrivelisten findes ikke), STEDER_STRUKTUR_MANGLER (blokken steder-navneform er ikke i basen;
-- filen tager fortryd/slet-låsen delt og strukturlåsen, før den låser tabellerne), KORT_SPOR2_ESTATE_SAET_EFTER_DDL (et af filens godser er redigeret
-- efter spor 2's DDL i et sæt uden for kort spor 2 — snapshottet har godssted_id, så sættet kunne efter importen kun
-- fortrydes med force; afklar det, før filen køres eller genkøres).
-- Til sidst: KORT_SPOR2_DATABLOK skrevet=<n> sprunget=<m> klynger={af}, listen over sprungne og sættene, og som
-- sidste linje KORT_SPOR2_BEVIS med filens kilde-shaer og de forventede tal (bevis i den gemte udskrift).
"""
    start = f"""
-- Én omsluttende transaktion er et krav: markøren sættes transaktionslokalt og læses i næste sætning. Uden en
-- transaktion (autocommit) er den væk igen, og filen stopper her.
SELECT set_config('kort_spor2.transaktion', pg_current_xact_id()::text, true) IS NOT NULL AS transaktion;
DO {TAG}
BEGIN
  IF coalesce(current_setting('kort_spor2.transaktion', true), '') IS DISTINCT FROM pg_current_xact_id()::text THEN
    RAISE EXCEPTION 'KORT_SPOR2_IKKE_EN_TRANSAKTION: kør filen i én transaktion (psql -1 eller apply_migration) — intet skrevet'
      USING ERRCODE = '25000';
  END IF;
  IF current_setting('standard_conforming_strings') IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'KORT_SPOR2_STANDARD_STRINGS: standard_conforming_strings skal være on — intet skrevet'
      USING ERRCODE = '22000';
  END IF;
END {TAG};
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '110s';
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO {TAG}
BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'KORT_SPOR2_AKTOER: aktøren er ikke redaktion — intet skrevet' USING ERRCODE = '42501';
  END IF;
  IF (SELECT count(*) FROM pg_attribute WHERE attrelid = 'public.place'::regclass AND attnum > 0 AND NOT attisdropped
        AND attname IN ('koord_kilde','wikidata_qid','koord_sikkerhed')) <> 3
     OR NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.estate'::regclass AND attnum > 0
        AND NOT attisdropped AND attname = 'godssted_id')
     OR to_regprocedure('private.saet_stedkoordinat(bigint,double precision,double precision,text,text,text,text)') IS NULL
     OR to_regprocedure('private.opret_godssted(bigint[],text,bigint,text,bigint)') IS NULL
     OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_estate_godssted' AND tgrelid = 'public.estate'::regclass) THEN
    RAISE EXCEPTION 'KORT_SPOR2_DDL_MANGLER: blokken kort-spor2-koordinater er ikke i basen — intet skrevet' USING ERRCODE = '55000';
  END IF;
  IF to_regclass('private.creation_import_write') IS NULL OR to_regclass('private.creation_import') IS NULL THEN
    RAISE EXCEPTION 'KORT_SPOR2_7B_MANGLER: 7b''s skriveliste findes ikke — intet skrevet' USING ERRCODE = '55000';
  END IF;
END {TAG};
-- STRUKTURLAAS: låserækkefølgen (steder fase 3) — fortryd/slet-låsen delt, så strukturlåsen eksklusivt, FØR tabellåsen
-- nedenfor. Hjælperne (saet_stedkoordinat/opret_godssted) asserter strukturlåsen og fejler ellers med
-- STEDER_STRUKTUR_MANGLER; blokken steder-navneform skal derfor være i basen.
DO {TAG}
BEGIN
  IF to_regprocedure('private.steder_struktur_laas()') IS NULL THEN
    RAISE EXCEPTION 'STEDER_STRUKTUR_MANGLER: blokken steder-navneform (private.steder_struktur_laas) er ikke i basen — intet skrevet'
      USING ERRCODE = '55000';
  END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  PERFORM private.steder_struktur_laas();
END {TAG};
-- STRUKTURLAAS slut
-- Ingen anden skriver på steder, godser og relationer, mens filen kører (læsere påvirkes ikke).
LOCK TABLE public.place, public.estate, public.relation IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE ks2_saet (nr int PRIMARY KEY, art text NOT NULL, id bigint NOT NULL, change_set bigint NOT NULL UNIQUE,
                            sted bigint NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE ks2_sprunget (nr int PRIMARY KEY, art text NOT NULL, id bigint NOT NULL, grund text NOT NULL) ON COMMIT DROP;
-- Krav 4 (vinduet mellem DDL og data), under låsen: et ændringssæt uden for kort spor 2, der har logget en af filens
-- godser med godssted_id i snapshottet, er skrevet efter DDL'en. Kort spor 2's egne sæt (en tidligere kørsel af filen)
-- tæller ikke; deres klynger springes over nedenfor, fordi godssted_id ikke længere er NULL.
DO {TAG}
DECLARE v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM public.change_event ce JOIN public.change_set cs ON cs.id = ce.change_set_id
   WHERE ce.tabel = 'estate' AND ce.row_pk->>'id' = ANY({_tekstids(godser)})
     AND (coalesce(ce.foer ? 'godssted_id', false) OR coalesce(ce.efter ? 'godssted_id', false))
     AND cs.operation IS DISTINCT FROM '{OPERATION}';
  IF v_n > 0 THEN
    RAISE EXCEPTION 'KORT_SPOR2_ESTATE_SAET_EFTER_DDL: % hændelser — et af filens godser er redigeret efter spor 2''s DDL (snapshot med godssted_id, uden for kort spor 2); fortryd/genkørsel kræver afklaring — intet skrevet', v_n
      USING ERRCODE = '55000';
  END IF;
END {TAG};
"""
    blokke = [(_gods_blok(k, af) if k["art"] == "gods" else _sted_blok(k, af)) for k in klynger]
    slut = f"""
-- SLUTKONTROL: hver klynge er enten skrevet i sit eget kort-spor2-sæt eller sprunget over; intet sæt er aktivt.
DO {TAG}
DECLARE v_s int; v_k int; v_n int;
BEGIN
  SELECT count(*) INTO v_s FROM pg_temp.ks2_saet;
  SELECT count(*) INTO v_k FROM pg_temp.ks2_sprunget;
  IF v_s + v_k <> {af} OR EXISTS (SELECT 1 FROM pg_temp.ks2_saet s JOIN pg_temp.ks2_sprunget k USING (nr)) THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: % skrevne + % sprungne klynger, ventede {af}', v_s, v_k;
  END IF;
  SELECT count(*) INTO v_n FROM public.change_set cs JOIN pg_temp.ks2_saet s ON s.change_set = cs.id
   WHERE cs.operation = '{OPERATION}' AND cs.summary LIKE '{PRAEFIKS} %' AND cs.reverterer_id IS NULL;
  IF v_n <> v_s THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: % af % sæt har operation/summary som ventet', v_n, v_s;
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'KORT_SPOR2_KONTROL: et ændringssæt er stadig aktivt efter sidste klynge';
  END IF;
  RAISE NOTICE 'KORT_SPOR2_DATABLOK skrevet=% sprunget=% klynger={af}', v_s, v_k;
END {TAG};
SELECT format('KORT_SPOR2_SPRUNGET nr=%s %s %s: %s', nr, art, id, grund) AS sprunget FROM pg_temp.ks2_sprunget ORDER BY nr;
SELECT format('KORT_SPOR2_SAET nr=%s %s %s saet=%s sted=%s', nr, art, id, change_set, sted) AS saet
  FROM pg_temp.ks2_saet ORDER BY nr;
SELECT format('KORT_SPOR2_DATABLOK skrevet=%s sprunget=%s klynger=%s',
              (SELECT count(*) FROM pg_temp.ks2_saet), (SELECT count(*) FROM pg_temp.ks2_sprunget), {af}) AS resultat;
-- Bevis i den gemte udskrift (I2): filens kilde-shaer og generatorens forventede tal.
SELECT 'KORT_SPOR2_BEVIS input={shaer['input']} maerke={shaer['maerke']} match={shaer['match']} html={shaer['html']} svar={shaer['svar']} alle_steder={shaer['alle']} klynger={af} godsklynger={n_gods} stedklynger={af - n_gods} godser={len(godser)} nye_godssteder={n_nye}' AS bevis;
"""
    return hoved + start + "\n" + "\n\n".join(blokke) + "\n" + slut


def _skriv_atomisk(sti: Path, tekst: str):
    """tmp + os.link: fejler, hvis målet findes (ingen overskrivning, ingen tjek-så-skriv-race)."""
    tmp = sti.with_name(f"{sti.name}.{os.getpid()}.tmp")
    tmp.write_text(tekst, encoding="utf-8")
    try:
        os.link(tmp, sti)
    except FileExistsError:
        _fejl(f"{sti} findes allerede — datablokken overskrives aldrig; vælg et nyt filnavn")
    finally:
        tmp.unlink(missing_ok=True)


def generer(input_sti, ud_sql, alle_steder_sti=None) -> str:
    """Skriver datablokken til `ud_sql` og returnerer dens sha256. Afviser (SystemExit) uden at skrive noget."""
    input_sti = byg_ark.uden_for_repo(input_sti)
    ud = byg_ark.uden_for_repo(ud_sql)
    alle_sti = byg_ark.uden_for_repo(alle_steder_sti if alle_steder_sti else input_sti.with_name("alle_steder.json"))
    sha_sti = ud.with_name(ud.name + ".sha256")
    for p in (ud, sha_sti):
        if p.exists():
            _fejl(f"{p} findes allerede — datablokken og dens sha overskrives aldrig; vælg et nyt filnavn")
    rækker, input_sha = byg_ark.laes_input(input_sti)
    maerke, maerke_sha = _laes_maerke(input_sti, input_sha)
    if not alle_sti.is_file():
        _fejl(f"{alle_sti.name} mangler — førtilstanden for genbrugte steder kan ikke tjekkes")
    alle_raa = alle_sti.read_bytes()
    try:
        alle = json.loads(alle_raa.decode("utf-8"))
    except (ValueError, UnicodeDecodeError) as e:
        _fejl(f"alle_steder.json kan ikke læses: {e}")
    if not isinstance(alle, list):
        _fejl("alle_steder.json er ikke en liste")
    klynger = planlaeg(rækker, alle)
    tekst = byg_sql(klynger, {"input": input_sha, "maerke": maerke_sha, "match": maerke["input_sha256"],
                              "html": maerke["html_sha256"], "svar": maerke["svar_sha256"], "alle": _sha(alle_raa)})
    sha = _sha(tekst.encode("utf-8"))
    ud.parent.mkdir(parents=True, exist_ok=True)
    _skriv_atomisk(ud, tekst)
    _skriv_atomisk(sha_sti, f"{sha}  {ud.name}\n")  # sidst: tjekbar med shasum -a 256 -c / sha256sum -c
    return sha


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Kort spor 2: datablok (SQL) fra den godkendte inputfil")
    ap.add_argument("input", help="match-godkendt.jsonl fra flet.py (med .sha256 og .godkendt.json)")
    ap.add_argument("ud", help="datablokkens sti (uden for repoet; overskrives aldrig)")
    ap.add_argument("--alle-steder", default=None, help="alle_steder.json (standard: ved siden af inputfilen)")
    a = ap.parse_args(argv)
    sha = generer(a.input, a.ud, a.alle_steder)
    print(f"datablok: {a.ud} sha256 {sha}")
    print(f"sha-fil: {a.ud}.sha256 (tjek: shasum -a 256 -c / sha256sum -c; runbook: {RUNBOOK_DOK})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

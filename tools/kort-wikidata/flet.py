"""Kort spor 2, Task 6: fletter menneskets svar ind i inputfilen (fail closed).

    python3 -I tools/kort-wikidata/flet.py <match.jsonl> <svar.json> <ud.jsonl> [--html <ark.html>]

Afviser (SystemExit med en klar besked, intet skrevet), hvis
- svarenes `html_sha256` ikke er HTML-filens sha256 (HTML-filen findes ud fra `--html`, ellers `html_fil` i svarene
  i svarenes eller inputfilens mappe), eller HTML-filen er ændret siden den blev bygget;
- svarenes `input_sha256` (eller den i HTML'en) ikke er inputfilens sha256, eller inputfilen ikke er frosset;
- et svar henviser til et kort, der ikke findes i HTML'en/inputfilen, eller et kort står to gange;
- et påkrævet svar mangler (hvert stikprøvekort: ok / forkert_identitet / for_upraecist; hvert arkkort: et kandidatvalg
  med præcision, `ingen` eller et eksplicit `spring`);
- et kandidatvalg ikke findes blandt rækkens kandidater;
- `ud_sti` ligger i repoet eller findes i forvejen (flet overskriver aldrig en fil).

Stopreglen (projektejerens valg): 1 identitetsfejl blandt sikre steder eller sikre godser stopper; i »omtrentlige« og
»uden for kernen« stopper 2 eller flere. »For upræcist« stopper aldrig; rækken bliver niveau 2 `omtrentlig`.
Ved en godkendt fletning skrives `<ud>`, `<ud>.sha256` og SIDST godkendelsesmærket `<ud>.godkendt.json` (sha256 af input, HTML,
svarfil og output, stop=false, afvist_identitet, antal). Task 7 skal afvise et input uden et matchende mærke. Alle tre
filer skrives atomisk (tmp + os.replace) og overskrives aldrig.
Ved `stop` rapporteres alt, men der skrives INGEN fil (så Task 7 aldrig kan tage en afvist fil for godkendt).
Ellers skrives den fletede fil (samme JSONL-skema som match.jsonl) plus `<ud>.sha256`; hashen står også i returværdien.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent


def _laes_byg():
    spec = importlib.util.spec_from_file_location("kort_byg_ark", HER / "byg_ark.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["kort_byg_ark"] = mod
    spec.loader.exec_module(mod)
    return mod


byg_ark = _laes_byg()


def _laes_match():
    if "kort_match" in sys.modules:
        return sys.modules["kort_match"]
    spec = importlib.util.spec_from_file_location("kort_match", HER / "match.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["kort_match"] = mod
    spec.loader.exec_module(mod)
    return mod


match = _laes_match()

STOP_VED = {"sikre_steder": 1, "sikre_godser": 1, "omtrentlige": 2, "uden_for_kernen": 2}
STIKPROEVE_VALG = {"ok", "forkert_identitet", "for_upraecist"}
OMRAADE = ("land", "region")


def _fejl(msg: str):
    raise SystemExit(f"flet afviser: {msg}")


def _find_html(svar: dict, html_sti, svar_sti: Path, input_sti: Path) -> Path:
    if html_sti:
        p = Path(html_sti)
        if not p.is_file():
            _fejl(f"HTML-filen {p} findes ikke")
        return p
    navn = svar.get("html_fil")
    if not navn or Path(navn).name != navn:
        _fejl("svarene nævner ikke HTML-filens navn — angiv den med html_sti/--html")
    for mappe in (svar_sti.parent, input_sti.parent):
        if (mappe / navn).is_file():
            return mappe / navn
    _fejl(f"HTML-filen {navn} findes ikke ved siden af svarene eller inputfilen — angiv den med html_sti/--html")


PLACE_TYPER = {"gods", "kirke", "bygning", "gade", "bydel", "by", "sogn", "herred", "amt", "land", "region", "andet"}


def _ryd_genbrug(r: dict) -> int:
    """Rydder `genbrug_place_id`, når det hvilede på en QID, der nu ryddes/ændres. Returnerer 1, hvis noget blev ryddet.
    `parent_id` røres ikke (Task 7 genberegner det mod databasen)."""
    gh = r.get("godshandling")
    if r["art"] == "gods" and gh and gh.get("genbrug_place_id") is not None:
        gh["genbrug_place_id"] = None
        gh["genbrug_ryddet"] = True  # Task 7 genberegner kun da parent_id (slutreview M3)
        return 1
    return 0


def _nulstil(r: dict, niveau: int) -> int:
    """Niveau 3/4: ingen identitet og ingen koordinat. Et gods beholder sin type (spec B.5: også et umatchet gods får et
    godssted af type gods; et områdemajorat beholder region); et sted får ingen type. Genbrug ryddes KUN, hvis rækken
    havde en QID, som nu ryddes (genbrug fra navn/sted_id på en QID-løs række bevares). Returnerer antal ryddede genbrug."""
    gods_type = ("region" if r.get("type") == "region" else "gods") if r["art"] == "gods" else None
    havde_qid = r.get("qid") is not None
    r["niveau"] = niveau
    for f in ("sikkerhed", "qid", "lat", "lon", "type"):
        r[f] = None
    r["qid_rolle"] = None
    r["type"] = gods_type
    return _ryd_genbrug(r) if havde_qid else 0


def _skriv_atomisk(sti: Path, tekst: str):
    """Skriver via en tmp-fil og `os.link`, som fejler, hvis målet findes (race-frit; ingen overskrivning)."""
    tmp = sti.with_name(f"{sti.name}.{os.getpid()}.tmp")
    tmp.write_text(tekst, encoding="utf-8")
    try:
        os.link(tmp, sti)
    except FileExistsError:
        _fejl(f"{sti} findes allerede — flet overskriver aldrig")
    finally:
        tmp.unlink(missing_ok=True)


def _split_grupper(nye: list[dict], ændrede: set[int], grupper: dict[int, tuple]):
    """En godsgruppe (flere estate_ids på én handling) må ikke forblive samlet, når et medlems QID er ændret/ryddet:
    hvert medlem får sin egen handling. Genbrug og parent_id følger medlemmets egen (allerede evt. ryddede) værdi."""
    ved = {r["id"]: r for r in nye if r["art"] == "gods"}
    for eid in sorted(ændrede):
        gruppe = grupper.get(eid) or (eid,)
        if len(gruppe) < 2:
            continue
        for m in gruppe:
            r = ved.get(m)
            if r is None or not r.get("godshandling"):
                continue
            gh = r["godshandling"]
            r["godshandling"] = {"estate_ids": [m], "genbrug_place_id": gh.get("genbrug_place_id"),
                                 "parent_id": gh.get("parent_id")}
            if "foelger_steder" in gh:
                r["godshandling"]["foelger_steder"] = gh["foelger_steder"]
            if gh.get("genbrug_ryddet"):
                r["godshandling"]["genbrug_ryddet"] = True



def _genbrugspar(rækker: list[dict]) -> dict[tuple, list[tuple]]:
    """For hver række i et genbrugspar (stedet g og de godser, hvis `genbrug_place_id` er g): de ØVRIGE rækker i parret.
    Godser i samme godsgruppe (flere estate_ids på én handling) hører også sammen."""
    ved = {(r["art"], r["id"]) for r in rækker}
    over: dict[tuple, tuple] = {}  # række → repræsentant (union-find med stikomprimering)

    def rod(x):
        while over.get(x, x) != x:
            over[x] = over.get(over[x], over[x])
            x = over[x]
        return x

    def forbind(a, b):
        over[rod(a)] = rod(b)

    for r in rækker:
        if r["art"] != "gods":
            continue
        gh = r.get("godshandling") or {}
        g = gh.get("genbrug_place_id")
        if g is not None and ("sted", g) in ved:
            forbind(("gods", r["id"]), ("sted", g))
        for s in gh.get("foelger_steder") or []:  # steder, der efter navnereglen følger godset
            if ("sted", s) in ved:
                forbind(("gods", r["id"]), ("sted", s))
        for e in gh.get("estate_ids") or []:
            if ("gods", e) in ved:
                forbind(("gods", r["id"]), ("gods", e))
    knuder = {x for kv in over.items() for x in kv}
    komp: dict[tuple, list[tuple]] = {}
    for x in sorted(knuder):
        komp.setdefault(rod(x), []).append(x)
    ud: dict[tuple, list[tuple]] = {}
    for medlemmer in komp.values():
        for m in medlemmer:
            ud[m] = [x for x in medlemmer if x != m]
    return ud


def _genbrugsmaal_faar_godsets_type(nye: list[dict]):
    """Spec B.4 (som match.py): et sted, der stadig er genbrugsmål for en godshandling, får godshandlingens type
    (gods/region) — også efter et omtrentligt valg eller »ingen«, hvor stedet ellers ville få en type ud fra navnet eller
    ingen. Uden dette kunne et fælles valg på et genbrugspar aldrig blive enigt om type (slutreview, re-review)."""
    sted = {r["id"]: r for r in nye if r["art"] == "sted"}
    for r in nye:
        if r["art"] != "gods":
            continue
        g = (r.get("godshandling") or {}).get("genbrug_place_id")
        if g is not None and g in sted:
            sted[g]["type"] = r["type"]


def _afvis_koblede_uenigheder(nye: list[dict]):
    """Slutreview M2: afviser straks (mens arket stadig er åbent) de to uenigheder, som runbook.py ellers først afviser i
    Task 7: (1) et genbrugt sted og dets gods uenige om niveau/QID/koordinat/sikkerhed/type (fx et arkvalg på kun det
    ene); (2) to godshandlinger, der ender med samme QID. Runbookens kontrol bliver stående som anden linje."""
    sted = {r["id"]: r for r in nye if r["art"] == "sted"}
    grupper: dict[tuple, dict] = {}
    for r in nye:
        if r["art"] == "gods":
            grupper.setdefault(tuple(sorted((r.get("godshandling") or {}).get("estate_ids") or [r["id"]])), r)
    qid_hos: dict[str, tuple] = {}
    for noegle, rep in grupper.items():
        if rep["niveau"] in (1, 2) and rep.get("qid_rolle") == "identitet":  # et lånt QID kan deles af flere
            if rep["qid"] in qid_hos:
                _fejl(f"QID {rep['qid']} står på to godshandlinger ({list(qid_hos[rep['qid']])} og {list(noegle)}) — "
                      "ret et af valgene, så de ikke peger på samme QID")
            qid_hos[rep["qid"]] = noegle
    for noegle, rep in grupper.items():
        g = (rep.get("godshandling") or {}).get("genbrug_place_id")
        linje = sted.get(g) if g is not None else None
        if linje is None:
            continue
        for f in ("niveau", "qid", "lat", "lon", "sikkerhed", "type", "qid_rolle"):
            if linje.get(f) != rep.get(f):
                _fejl(f"sted {g} er genbrugt af godserne {list(noegle)}, men stedets egen linje er uenig med godslinjen "
                      f"om {f} — vælg samme kandidat og samme præcision (eller »ingen af dem«) på begge kort "
                      "(stedet og godset), eller spring begge over")


LAANT_FOR_GODS = frozenset({"by", "bydel", "sogn", "herred", "amt"})
LAANT_FOR_BYGNING = frozenset({"by", "bydel", "sogn"})


def _er_laant_valg(r: dict, c: dict, godsregel: bool) -> bool:
    """Er kandidaten et større sted end rækken selv (så et valg kun kan låne dens punkt)? Et gods (og et sted, der er
    godsets genbrugsmål eller følgested) kan ikke være en by/et sogn/herred/amt; en kirke eller en bygning kan ikke være
    en by/bydel/sogn. Så er identitet udelukket, uanset hvad der blev valgt."""
    t = c.get("type")
    foer_type = (r.get("foer") or {}).get("type")   # stedets nuværende type i databasen (arkrækker står med type None)
    if godsregel or r["art"] == "gods" or foer_type == "gods":
        return t in LAANT_FOR_GODS
    navn = r.get("navn") or ""
    if (match.raekketype(navn) == "kirke" or match.har_bygningsaffiks(navn)
            or r.get("type") in ("kirke", "bygning") or foer_type in ("kirke", "bygning")):
        return t in LAANT_FOR_BYGNING
    return False


def _anvend_arkvalg(r: dict, valg: str, praecision, c, ændrede: set[int], godsregel: bool = False,
                    nedgraderet: list | None = None) -> int:
    """Anvender ét arkvalg (`kandidat` med kandidaten `c` og præcision, eller `ingen`) på rækken `r` — både for et kort og
    for en genbrugspartner, der arver valget. Rollen afgøres af kandidatens type i forhold til rækken (`_er_laant_valg`),
    ikke kun af præcisionen: et »præcist« valg af et større sted bliver lånt (niveau 2/omtrentlig) og logges i
    `nedgraderet`. Returnerer antal ryddede genbrug."""
    ryddet = 0
    if valg == "ingen":
        if r["art"] == "gods":
            ændrede.add(r["id"])
        return _nulstil(r, 4)
    laant_type = _er_laant_valg(r, c, godsregel)
    identitet = praecision == "praecis" and not laant_type
    if praecision == "praecis" and laant_type and nedgraderet is not None:
        nedgraderet.append(f"{r['art']}:{r['id']}")
    niveau = 1 if identitet else 2
    omraade = c.get("type") in OMRAADE
    if r["art"] == "gods":
        if r.get("qid") != c["qid"]:
            ændrede.add(r["id"])
        if r.get("qid") is not None and r["qid"] != c["qid"]:
            ryddet += _ryd_genbrug(r)  # genbrug hvilede på den gamle QID; en QID-løs række beholder sit genbrug
    r["niveau"], r["qid"] = niveau, c["qid"]
    # Præcist valg af et emne af rækkens egen slags = »stedet er emnet«; ellers er punktet lånt (ingen positiv
    # bekræftelse af identitet).
    r["qid_rolle"] = "identitet" if identitet else "laant"
    if omraade:
        r["lat"] = r["lon"] = r["sikkerhed"] = None
    else:
        r["lat"], r["lon"] = c["lat"], c["lon"]
        r["sikkerhed"] = "sikker" if niveau == 1 else "omtrentlig"
    if r["art"] == "gods":
        r["type"] = "region" if omraade else "gods"
    elif niveau == 2 and not omraade:
        # Omtrentlig placering: stedet beholder sin egen art ud fra navnet (som match.klassificer), ikke kandidatens
        # (»Jordløse Kirke« mod byen »Jordløse« er stadig en kirke; slutreview M1). Uden en art i navnet: ingen type.
        r["type"] = match.raekketype(r["navn"])
    else:
        r["type"] = c["type"]
    return ryddet


def flet(input_sti, svar_sti, ud_sti, html_sti=None, tilsidesaet: tuple[str, list[str]] | None = None) -> dict:
    input_sti, svar_sti = Path(input_sti), Path(svar_sti)
    ud = byg_ark.uden_for_repo(ud_sti)
    byg_ark.uden_for_repo(input_sti)
    byg_ark.uden_for_repo(svar_sti)
    sha_sti = ud.with_name(ud.name + ".sha256")
    godkendt_sti = ud.with_name(ud.name + ".godkendt.json")
    for p in (ud, sha_sti, godkendt_sti):
        if p.exists():
            _fejl(f"{p} findes allerede — flet overskriver aldrig; vælg et nyt filnavn")
    rækker, input_sha = byg_ark.laes_input(input_sti)
    svar_raa = svar_sti.read_bytes() if svar_sti.is_file() else b""
    try:
        svar = json.loads(svar_raa.decode("utf-8"))
    except (OSError, ValueError, UnicodeDecodeError) as e:
        _fejl(f"svarfilen kan ikke læses: {e}")
    if not isinstance(svar, dict) or not isinstance(svar.get("svar"), list):
        _fejl("svarfilen har ikke formen {…, svar: […]}")

    html = _find_html(svar, html_sti, svar_sti, input_sti)
    data, html_angivet, html_genberegnet = byg_ark.laes_side(html)
    if html_angivet != html_genberegnet:
        _fejl("HTML-filen er ændret, siden den blev bygget (sha256 passer ikke til sit eget mærke)")
    if svar.get("html_sha256") != html_angivet:
        _fejl("svarene er lavet fra en anden HTML-fil (html_sha256 passer ikke)")
    if svar.get("input_sha256") != input_sha or data.get("input_sha256") != input_sha:
        _fejl("svarene/HTML'en er bygget af en anden inputfil (input_sha256 passer ikke)")

    ved_id = {(r["art"], r["id"]): r for r in rækker}
    kort = {(k["kort"], k["art"], k["id"]): k for k in data["kort"]}
    for k in kort.values():
        if (k["art"], k["id"]) not in ved_id:
            _fejl(f"HTML'ens kort {k['art']} {k['id']} findes ikke i inputfilen")

    givet: dict[tuple, dict] = {}
    for s in svar["svar"]:
        if not isinstance(s, dict):
            _fejl("et svar er ikke et objekt")
        nøgle = (s.get("kort"), s.get("art"), s.get("id"))
        if nøgle not in kort:
            _fejl(f"svar til ukendt id: {nøgle}")
        if nøgle in givet:
            _fejl(f"kortet {nøgle} er besvaret to gange")
        givet[nøgle] = s
    mangler = [n for n in kort if n not in givet]
    if mangler:
        _fejl(f"{len(mangler)} kort mangler et svar (første: {mangler[0]})")

    # Validér alle svar, før noget regnes.
    for nøgle, s in givet.items():
        v, k = s.get("valg"), kort[nøgle]
        if nøgle[0] == "stikproeve":
            if v not in STIKPROEVE_VALG:
                _fejl(f"stikprøvekortet {nøgle} mangler et gyldigt svar (ok / forkert_identitet / for_upraecist), fik {v!r}")
        else:
            if v in ("ingen", "spring"):
                continue
            if v != "kandidat":
                _fejl(f"arkkortet {nøgle} mangler et svar (kandidat / ingen / spring), fik {v!r}")
            if s.get("praecision") not in ("praecis", "omtrentlig"):
                _fejl(f"arkkortet {nøgle}: kandidat valgt uden præcision (praecis/omtrentlig)")
            kands = {c["qid"]: c for c in ved_id[(nøgle[1], nøgle[2])].get("kandidater") or []}
            if s.get("qid") not in kands:
                _fejl(f"arkkortet {nøgle}: den valgte QID findes ikke blandt rækkens kandidater")
            if s["praecision"] == "omtrentlig" and kands[s["qid"]].get("type") in OMRAADE:
                _fejl(f"arkkortet {nøgle}: et land/en region har aldrig en koordinat — »omtrentlig« kan ikke vælges for "
                      f"kandidaten {s['qid']} (vælg »præcis« for et områdemajorat, eller »ingen af dem«)")
            if kands[s["qid"]].get("type") not in PLACE_TYPER:
                _fejl(f"arkkortet {nøgle}: kandidaten {s['qid']} har ukendt type ({kands[s['qid']].get('type')!r}) — "
                      "vælg »ingen af dem« eller »spring over« (typen skal være en kode fra place_type)")

    # Stikprøven.
    afvist = {lag: 0 for lag in STOP_VED}
    for nøgle, s in givet.items():
        if nøgle[0] == "stikproeve" and s["valg"] == "forkert_identitet":
            afvist[kort[nøgle]["lag"]] += 1
    over = [lag for lag, grænse in STOP_VED.items() if afvist[lag] >= grænse]
    stop = bool(over)
    grund = ("stop: " + "; ".join(f"{afvist[l]} identitetsfejl i {l} (grænse {STOP_VED[l]})" for l in over)) if stop \
        else "ingen stopregel udløst"
    resultat = {"stop": stop, "grund": grund, "afvist_identitet": afvist}
    antal_valg = {"kandidat": 0, "ingen": 0, "spring": 0}
    for nøgle, s in givet.items():
        if nøgle[0] == "ark":
            antal_valg[s["valg"]] += 1
    resultat.update({"ark_valg": antal_valg, "skrevet": False, "sha256": None, "ud": None,
                     "for_upraecist": sum(1 for s in givet.values() if s["valg"] == "for_upraecist")})
    # Projektejerens tilsidesættelse af stopreglen gælder kun præcis de navngivne kort (fail closed: et andet afvist
    # kort, eller et navngivet kort, der ikke er afvist, giver stadig stop). Kortet selv går til niveau 3 som altid.
    tilsidesat = None
    if stop and tilsidesaet is not None:
        begrundelse, kortliste = tilsidesaet
        afviste = sorted(f"{n[1]}:{n[2]}" for n, s in givet.items()
                         if n[0] == "stikproeve" and s["valg"] == "forkert_identitet")
        if not begrundelse.strip() or sorted(kortliste) != afviste:
            _fejl(f"--tilsidesaet-stop skal have en begrundelse og navngive præcis de afviste kort {afviste}, "
                  f"fik {sorted(kortliste)}")
        tilsidesat = {"begrundelse": begrundelse, "kort": afviste, "grund": grund}
        stop = False
        resultat.update({"stop": False, "stop_tilsidesat": tilsidesat})
    if stop:
        return resultat

    # Fletning. Dårligste udfald pr. QID fra stikprøven gælder alle rækker med samme QID (samme punkt, samme identitet).
    # Runde 2 (R1b): på niveau 1 er QID'en en identitet — et udfald på et niveau-1-kort gælder alle rækker med samme QID
    # på niveau 1 OG 2 (en forkert identitet gør også de punkter, der er lånt fra emnet, forkerte). På niveau 2 er QID'en
    # kun »punktet er taget herfra«: et udfald på et niveau-2-kort gælder kun kortets egen række og dens genbrugspartnere.
    orden = {"ok": 0, "for_upraecist": 1, "forkert_identitet": 2}
    værst_qid: dict[str, str] = {}
    værst_raekke: dict[tuple, str] = {}
    par = _genbrugspar(rækker)
    for nøgle, s in givet.items():
        if nøgle[0] != "stikproeve":
            continue
        rk = (nøgle[1], nøgle[2])
        q = ved_id[rk].get("qid")
        if ved_id[rk].get("qid_rolle") == "identitet":
            if q and orden[s["valg"]] > orden.get(værst_qid.get(q, "ok"), 0):
                værst_qid[q] = s["valg"]
        else:
            for m in (rk, *par.get(rk, [])):
                if orden[s["valg"]] > orden.get(værst_raekke.get(m, "ok"), 0):
                    værst_raekke[m] = s["valg"]
    grupper = {r["id"]: tuple(sorted((r.get("godshandling") or {}).get("estate_ids") or [r["id"]]))
               for r in rækker if r["art"] == "gods"}
    ændrede: set[int] = set()  # gods-id'er, hvis QID er ryddet eller ændret
    ryddet = 0  # antal godshandlinger, hvis genbrug_place_id blev ryddet (Task 7 genberegner parent_id mod databasen)
    nye = [json.loads(json.dumps(r)) for r in rækker]
    for r in nye:
        udfald = max([værst_raekke.get((r["art"], r["id"]), "ok"), værst_qid.get(r.get("qid") or "", "ok")],
                     key=lambda u: orden[u])
        if udfald == "forkert_identitet":
            if r["art"] == "gods":
                ændrede.add(r["id"])
            ryddet += _nulstil(r, 3)
        elif udfald == "for_upraecist" and r["niveau"] in (1, 2):
            r["niveau"], r["sikkerhed"] = 2, ("omtrentlig" if r.get("lat") is not None else r.get("sikkerhed"))
            if (r["art"] == "sted" and r.get("qid_rolle") == "laant" and r.get("lat") is not None
                    and r.get("type") not in OMRAADE):
                # Et lånt punkt: stedet beholder sin egen art ud fra navnet (som arkvejen, slutreview M1), ikke
                # kandidatens (»by«). En identitetsrække (stedet ER emnet) beholder emnets type; et gods gods/region.
                r["type"] = match.raekketype(r["navn"])
    ved_nyt = {(r["art"], r["id"]): r for r in nye}
    # Steder, der er godsets genbrugsmål eller følger det efter navnereglen, bedømmes efter godsreglen (et gods er aldrig
    # en by), så stedet og godset altid ender enige om rollen.
    godsregel = {("sted", s) for r in rækker if r["art"] == "gods" for s in
                 [(r.get("godshandling") or {}).get("genbrug_place_id"),
                  *((r.get("godshandling") or {}).get("foelger_steder") or [])] if s is not None}
    nedgraderet: list[str] = []
    arv = byg_ark.arvinger(rækker, {(n[1], n[2]): n[0] for n in givet})
    krav: dict[tuple, list[tuple]] = {}  # række uden eget kort → (valg, præcision, kandidat) fra parrets arkkort
    for nøgle, s in givet.items():
        if nøgle[0] != "ark" or s["valg"] == "spring":
            continue
        rk = (nøgle[1], nøgle[2])
        c = None if s["valg"] == "ingen" else next(c for c in ved_id[rk]["kandidater"] if c["qid"] == s["qid"])
        ryddet += _anvend_arkvalg(ved_nyt[rk], s["valg"], s.get("praecision"), c, ændrede, rk in godsregel, nedgraderet)
        for pk in arv.get(rk, []):
            krav.setdefault(pk, []).append((s["valg"], s.get("praecision"), c))
    arvet = 0  # antal rækker uden eget kort, der arvede et arkvalg fra deres genbrugspartner
    for pk, k in krav.items():
        if any((v, p, c and c["qid"]) != (k[0][0], k[0][1], k[0][2] and k[0][2]["qid"]) for v, p, c in k):
            continue  # to arkkort i samme par er uenige: ingen arv (uenighedstjekket afviser dem alligevel)
        valg, praec, c = k[0]
        pc = c
        if c is not None:
            pc = next((x for x in ved_id[pk].get("kandidater") or [] if x["qid"] == c["qid"] and x.get("type") in PLACE_TYPER), c)
        ryddet += _anvend_arkvalg(ved_nyt[pk], valg, praec, pc, ændrede, pk in godsregel, nedgraderet)
        arvet += 1
    _split_grupper(nye, ændrede, grupper)
    _genbrugsmaal_faar_godsets_type(nye)
    _afvis_koblede_uenigheder(nye)
    tekst = "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in nye)
    sha = hashlib.sha256(tekst.encode("utf-8")).hexdigest()
    html_sha = html_angivet
    svar_sha = hashlib.sha256(svar_raa).hexdigest()
    godkendt = {"godkendt": True, "stop": False, "input_sha256": input_sha, "html_sha256": html_sha,
                "svar_sha256": svar_sha, "output_sha256": sha, "afvist_identitet": afvist,
                "antal": {"raekker": len(nye), "stikproevekort": sum(1 for n in givet if n[0] == "stikproeve"),
                          "arkkort": sum(1 for n in givet if n[0] == "ark"), "ark_valg": antal_valg,
                          "for_upraecist": resultat["for_upraecist"], "genbrug_ryddet": ryddet, "arvet": arvet,
                          "praecis_nedgraderet": sorted(nedgraderet)}}
    if tilsidesat is not None:  # projektejerens afgørelse står i det hash-bundne mærke
        godkendt["stop_tilsidesat"] = tilsidesat
    ud.parent.mkdir(parents=True, exist_ok=True)
    _skriv_atomisk(ud, tekst)
    _skriv_atomisk(sha_sti, f"{sha}  {ud.name}\n")
    _skriv_atomisk(godkendt_sti, json.dumps(godkendt, ensure_ascii=False, indent=1) + "\n")  # sidst: mærket for godkendt
    resultat.update({"skrevet": True, "sha256": sha, "ud": str(ud), "godkendt": str(godkendt_sti),
                     "input_sha256": input_sha, "html_sha256": html_sha, "svar_sha256": svar_sha, "genbrug_ryddet": ryddet, "arvet": arvet,
                     "praecis_nedgraderet": sorted(nedgraderet)})
    return resultat


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Kort spor 2: fletter svar fra ark/stikprøve ind i inputfilen (fail closed)")
    ap.add_argument("input")
    ap.add_argument("svar")
    ap.add_argument("ud")
    ap.add_argument("--html", default=None)
    ap.add_argument("--tilsidesaet-stop", default=None, metavar="BEGRUNDELSE",
                    help="projektejerens afgørelse: flet trods stopreglen (kræver --kort)")
    ap.add_argument("--kort", action="append", default=[], metavar="ART:ID",
                    help="et afvist stikprøvekort, som afgørelsen gælder (gentag; skal være præcis de afviste)")
    a = ap.parse_args(argv)
    if a.kort and a.tilsidesaet_stop is None:
        ap.error("--kort kræver --tilsidesaet-stop")
    tils = (a.tilsidesaet_stop, a.kort) if a.tilsidesaet_stop is not None else None
    r = flet(a.input, a.svar, a.ud, a.html, tils)
    print(json.dumps(r, ensure_ascii=False, indent=1))
    return 2 if r["stop"] else 0


if __name__ == "__main__":
    sys.exit(main())

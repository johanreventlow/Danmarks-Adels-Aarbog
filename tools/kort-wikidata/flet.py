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
Ved `stop` rapporteres alt, men der skrives INGEN fil (så Task 7 aldrig kan tage en afvist fil for godkendt).
Ellers skrives den fletede fil (samme JSONL-skema som match.jsonl) plus `<ud>.sha256`; hashen står også i returværdien.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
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


def _nulstil(r: dict, niveau: int):
    r["niveau"] = niveau
    for f in ("sikkerhed", "qid", "lat", "lon", "type"):
        r[f] = None


def flet(input_sti, svar_sti, ud_sti, html_sti=None) -> dict:
    input_sti, svar_sti = Path(input_sti), Path(svar_sti)
    ud = byg_ark.uden_for_repo(ud_sti)
    byg_ark.uden_for_repo(input_sti)
    byg_ark.uden_for_repo(svar_sti)
    if ud.exists():
        _fejl(f"{ud} findes allerede — flet overskriver aldrig; vælg et nyt filnavn")
    rækker, input_sha = byg_ark.laes_input(input_sti)
    try:
        svar = json.loads(svar_sti.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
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
            if s.get("qid") not in [c["qid"] for c in ved_id[(nøgle[1], nøgle[2])].get("kandidater") or []]:
                _fejl(f"arkkortet {nøgle}: den valgte QID findes ikke blandt rækkens kandidater")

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
    if stop:
        return resultat

    # Fletning. Dårligste udfald pr. QID fra stikprøven gælder alle rækker med samme QID (samme punkt, samme identitet).
    orden = {"ok": 0, "for_upraecist": 1, "forkert_identitet": 2}
    værst: dict[str, str] = {}
    for nøgle, s in givet.items():
        if nøgle[0] == "stikproeve":
            q = ved_id[(nøgle[1], nøgle[2])].get("qid")
            if q and orden[s["valg"]] > orden.get(værst.get(q, "ok"), 0):
                værst[q] = s["valg"]
    nye = [json.loads(json.dumps(r)) for r in rækker]
    for r in nye:
        udfald = værst.get(r.get("qid") or "")
        if udfald == "forkert_identitet":
            _nulstil(r, 3)
        elif udfald == "for_upraecist" and r["niveau"] in (1, 2):
            r["niveau"], r["sikkerhed"] = 2, ("omtrentlig" if r.get("lat") is not None else r.get("sikkerhed"))
    ved_nyt = {(r["art"], r["id"]): r for r in nye}
    for nøgle, s in givet.items():
        if nøgle[0] != "ark" or s["valg"] == "spring":
            continue
        r = ved_nyt[(nøgle[1], nøgle[2])]
        if s["valg"] == "ingen":
            _nulstil(r, 4)
            continue
        c = next(c for c in ved_id[(nøgle[1], nøgle[2])]["kandidater"] if c["qid"] == s["qid"])
        niveau = 1 if s["praecision"] == "praecis" else 2
        omraade = c.get("type") in OMRAADE
        r["niveau"], r["qid"] = niveau, c["qid"]
        if omraade:
            r["lat"] = r["lon"] = r["sikkerhed"] = None
        else:
            r["lat"], r["lon"] = c["lat"], c["lon"]
            r["sikkerhed"] = "sikker" if niveau == 1 else "omtrentlig"
        if r["art"] == "gods":
            r["type"] = "region" if omraade else "gods"
        else:
            r["type"] = c["type"]
    tekst = "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in nye)
    ud.parent.mkdir(parents=True, exist_ok=True)
    ud.write_text(tekst, encoding="utf-8")
    sha = hashlib.sha256(tekst.encode("utf-8")).hexdigest()
    ud.with_name(ud.name + ".sha256").write_text(f"{sha}  {ud.name}\n", encoding="utf-8")
    resultat.update({"skrevet": True, "sha256": sha, "ud": str(ud)})
    return resultat


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Kort spor 2: fletter svar fra ark/stikprøve ind i inputfilen (fail closed)")
    ap.add_argument("input")
    ap.add_argument("svar")
    ap.add_argument("ud")
    ap.add_argument("--html", default=None)
    a = ap.parse_args(argv)
    r = flet(a.input, a.svar, a.ud, a.html)
    print(json.dumps(r, ensure_ascii=False, indent=1))
    return 2 if r["stop"] else 0


if __name__ == "__main__":
    sys.exit(main())

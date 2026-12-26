#!/usr/bin/env python3
"""Faktaudtræk med Claude efter et godkendt manifest.

  run_evidence_claude.py --manifest m.json --approved-sha256 SHA --runner-input input.json --positivliste liste.json
      --forslagsprofil profil.json --cache-dir lager/ --ud svar.json

Valgreglen er 43b's: to svar fra den første model, og ved uenighed om indholdet afgør den anden.  Svarene gemmes i et
lager, så en afbrudt kørsel fortsætter, hvor den slap.  Lageret er bundet til inputtet: svar givet med andre person-id'er ville
miste alle personoplysninger, så de skal først gennem `genbind_svar.py`.  Svarfilen skrives først, når alle poster er dækket.

`--kun` henter kun svar til nogle af posterne (en prøve, eller en del af kørslen i sin egen proces) og skriver ingen svarfil.

Umiddelbart før hvert modelkald efterprøves positivlisten, tekstens sha, klausulerne og CLI-versionen.  Konsollen viser kun
postnøgler, antal og koder.
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from pathlib import Path
from typing import Any, Mapping

import build_claude_manifest as bcm
import claude_profil
import claude_runner
import evidence_extract
import evidence_runner
import model_tilladelse
from build_43b_manifest import bundles_of, manifest_sha256, valgregel_binding
from build_43b_proposal_manifest import stopgrund
from evidence_runner import RunnerError, canonical_clause_set, canonical_record_input, sha256_text
from private_io import PrivateIOError, write_private_new, write_private_replace
from reimport_profile import FRASORTER_UKENDTE_TILSTANDE, laes_afvisningsregel
from run_evidence_43b import (KOERSLER, TERRA_GENKOER_ERROR_KINDS, TERRA_MAKS_FORSOEG, VALGREGEL, KaldStop, KoerselsCache, med_roller,
                              runner_output_post, stop_reason, vaelg)

BESVARET = ("green", "delvis")
#: Filen i svarlageret med sha for det input, svarene hører til.
LAGERMAERKE = "input-sha256"


def lager_af_input(cache_dir: Path, input_sha: str) -> bool:
    """Hører lageret til netop dette input?  Et tomt lager mærkes; svar uden mærke hører ikke til nogen."""
    maerke = cache_dir / LAGERMAERKE
    if not maerke.exists():
        if cache_dir.exists() and any(cache_dir.iterdir()):
            return False
        cache_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            write_private_new(maerke, input_sha.encode("utf-8"))
        except PrivateIOError:                           # en anden kørsel nåede det først; dens mærke gælder
            pass
    return maerke.read_text(encoding="utf-8") == input_sha


def koer_post(rec: Mapping[str, Any], *, foer_kald, ident: Mapping[str, Any], cache_dir, kald, binding: Mapping[str, Any],
              rolle_map: dict, tilstand: str, stavevarianter: Mapping[str, str] | None = None) -> dict:
    """Én post efter valgreglen, i samme form som 43b's `koer_valgregel`.

    `kald(model, rec)` giver den `run`, `run_record` bruger.  `foer_kald(rec)` kaldes lige før modellen, ikke når svaret
    kommer fra lageret, og kaster `KaldStop`."""
    frasorter = tilstand in FRASORTER_UKENDTE_TILSTANDE
    udfald: dict[str, Any] = {}
    alle: dict[str, Any] = {}
    gemte: dict[str, str] = {}
    afviste: dict[str, list] = {}

    def laes(raa: str, omskrivninger: Counter | None = None) -> list:
        try:
            return evidence_runner.partition_record_claims(json.loads(raa)["claims"], rec, stavevarianter=stavevarianter,
                                                           omskrivninger=omskrivninger)[1]
        except (ValueError, KeyError, TypeError):
            return []

    def koer(koersel: str, nummer: int = 1):
        model, sidste = binding["modeller"][koersel], {}
        lager, i = KoerselsCache(cache_dir, koersel), dict(ident, model=model)
        klient = kald(model, rec)

        def vagt(argv, **kw):
            foer_kald(rec)
            haendelser, sidste["besked"] = klient(argv, **kw)
            return haendelser, sidste["besked"]
        u = evidence_runner.run_record(rec, ident=i, cache=lager, run=vagt, frasorter_ukendt_praedikat=frasorter,
                                       stavevarianter=stavevarianter)
        if (hit := lager.get(i)) is not None:
            gemte[koersel] = hit["raw"]
        raa = gemte.get(koersel, sidste.get("besked"))
        # Er alle claims afvist, gemmes svaret ikke; stopreglen skal stadig kunne se hvorfor.
        afviste[koersel] = laes(raa) if u.status == "failed" and u.error_kind == "validation_failed" and raa else list(u.rejected)
        udfald[koersel] = alle[f"{koersel}:{nummer}"] = u
        return u

    def resultat(valg, koersel, stop=None, praedikat=None) -> dict:
        omskrivninger: Counter = Counter()
        ukendte = sum(a["fejl"] == "RUNNER_CLAIM_PREDICATE_INVALID" for raa in gemte.values() for a in laes(raa, omskrivninger))
        tal = {"antal_ukendte_praedikater": ukendte}
        if stavevarianter is not None:
            tal["antal_omskrevne_praedikater"] = sum(omskrivninger.values())
        return {"valg": valg, "koersel": koersel, "model": binding["modeller"][koersel], "udfald": udfald[koersel],
                "alle_udfald": alle, "svar_sha256": {k: sha256_text(gemte[k]) if k in gemte else None for k in KOERSLER},
                "stop": stop, "stop_predicate": praedikat, "taellinger": tal, "afviste": afviste.get(koersel, [])}

    def stop(koersel: str, u) -> tuple | None:
        grund = stopgrund(rec, list(u.claims), afviste[koersel], rolle_map, frasorter_ukendt_praedikat=frasorter)
        if grund:
            return f"STOP_{grund[0]}", grund[1]
        return (stop_reason(u.error_kind), None) if stop_reason(u.error_kind) else None

    def ukendt(navn: str, u) -> str:
        return f"STOP_{navn}_{(u.error_kind or 'unknown').upper()}"

    for koersel in ("terra-1", "terra-2"):
        for nummer in range(1, TERRA_MAKS_FORSOEG + 1):
            u = koer(koersel, nummer)
            if s := stop(koersel, u):
                return resultat(None, koersel, *s)
            if u.status in BESVARET:
                break
            if u.error_kind not in TERRA_GENKOER_ERROR_KINDS or nummer == TERRA_MAKS_FORSOEG:
                return resultat(None, koersel, ukendt("TERRA", u))
    if vaelg(*(med_roller(udfald[k].claims, rolle_map) for k in ("terra-1", "terra-2"))) == "foerste":
        return resultat("foerste", "terra-1")
    u = koer("sol")
    if s := stop("sol", u):
        return resultat("sol", "sol", *s)
    return resultat("sol", "sol", None if u.status in BESVARET else ukendt("SOL", u))


def _grundlag(a, cli_version, leverandoerfil: Path) -> dict:
    """Alt efterprøves mod det godkendte manifest, før noget sendes.  Fejl er `ClaudeManifestFejl` med en kode."""
    kraev = bcm._kraev
    laes = lambda sti: json.loads(sti.read_text(encoding="utf-8"))  # noqa: E731
    m, liste, leverandoerer, forslag = laes(a.manifest), laes(a.positivliste), laes(leverandoerfil), laes(a.forslagsprofil)
    kraev(m.get("manifest_sha256") == a.approved_sha256, "MANIFEST_NOT_APPROVED")
    kraev(manifest_sha256(m) == a.approved_sha256, "MANIFEST_TAMPERED")
    kraev(m["schema_version"] == bcm.SCHEMA and m["leverandoer"] == "anthropic", "MANIFEST_IKKE_CLAUDE")
    model_tilladelse.kontroller_koersel(liste, leverandoerer, kilde=m["kilde"], leverandoer="anthropic",
                                        manifest_sha256=a.approved_sha256)
    kraev(liste["liste_sha256"] == m["positivliste_sha256"], "POSITIVLISTE_DRIFT")
    kraev(bcm.kode_sha256() == m["runner_code_sha256"], "RUNNER_CODE_DRIFT")
    kraev(m["runner_contract_version"] == evidence_runner.RUNNER_CONTRACT_VERSION
          and m["adapter_version"] == claude_runner.ADAPTER_VERSION, "RUNNER_CONTRACT_DRIFT")
    skema = bcm.SKEMA.read_text(encoding="utf-8")
    kraev(sha256_text(skema) == m["claims_schema_sha256"], "SCHEMA_DRIFT")
    kraev(cli_version() == m["claude_cli_version"], "CLAUDE_VERSION_DRIFT")
    profil = claude_profil.load_profile(m["profile_id"])
    kraev((profil["version"], profil["prompt_sha256"]) == (m["profile_version"], m["prompt_sha256"]), "PROFILE_DRIFT")
    kraev(valgregel_binding(VALGREGEL, profil, forslag) == m["valgregel"], "VALGREGEL_DRIFT")
    runner_input = laes(a.runner_input)
    records = runner_input["records"]
    kraev(bcm.input_sha256(runner_input) == m["runner_input_sha256"] and sorted(records) == m["records"]
          and bundles_of(m) == {bcm.BUNDT: m["records"]} and runner_input["source_id"] == m["source_id"], "RUNNER_INPUT_DRIFT")
    for noegle, rec in records.items():
        kraev(rec["record_key"] == noegle and canonical_record_input(rec) == m["record_input_sha256"][noegle], "RUNNER_INPUT_DRIFT")
        bcm.kontroller_post(rec, liste, leverandoerer, m["kilde"])
    tilstand, stavevarianter = laes_afvisningsregel(forslag)
    kraev(tilstand is not None, "FORSLAGSPROFIL_UDEN_AFVISNINGSREGEL")
    kraev(lager_af_input(a.cache_dir, m["runner_input_sha256"]), "CLAUDE_LAGER_ANDET_INPUT")
    return {"manifest": m, "liste": liste, "leverandoerer": leverandoerer, "skema": json.loads(skema), "records": records,
            "prompt": evidence_extract.resolve_prompt(profil["prompt_file"], profil["prompt_sha256"]),
            "rolle_map": forslag["persona_role_map"], "tilstand": tilstand, "stavevarianter": stavevarianter}


def main(argv: list[str] | None = None, *, kald=None, cli_version=claude_runner.claude_cli_version,
         leverandoerfil: Path = model_tilladelse.LEVERANDOERFIL) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    for navn in ("manifest", "runner-input", "positivliste", "forslagsprofil", "cache-dir", "ud"):
        ap.add_argument(f"--{navn}", type=Path, required=True)
    ap.add_argument("--approved-sha256", required=True, help="manifestets hash fra projektejerens ja")
    ap.add_argument("--kun", type=Path, help="JSON-liste med postnøgler: fyld kun svarlageret for dem, skriv ingen svarfil")
    a = ap.parse_args(argv)
    try:
        g = _grundlag(a, cli_version, leverandoerfil)
        udvalg = json.loads(a.kun.read_text(encoding="utf-8")) if a.kun else g["manifest"]["records"]
        bcm._kraev(isinstance(udvalg, list) and udvalg and len(set(udvalg)) == len(udvalg) and set(udvalg) <= g["records"].keys(),
                   "CLAUDE_UDVALG_UGYLDIGT")
    except (ValueError, KeyError, TypeError, OSError) as fejl:
        print(f"{bcm.fejlkode(fejl)} — intet er sendt.", file=sys.stderr)
        return 1
    m = g["manifest"]

    def klient(model, rec):
        return claude_runner.lav_run(model, g["prompt"], g["skema"], claude_runner.post_tekst(rec), cli_version=m["claude_cli_version"])

    antal_kald = 0

    def foer_kald(rec):
        nonlocal antal_kald
        # Listen og leverandørfilen læses igen: trækkes et ja tilbage undervejs, gælder det fra næste kald.
        try:
            liste, lev = (json.loads(s.read_text(encoding="utf-8")) for s in (a.positivliste, leverandoerfil))
            bcm._kraev(liste["liste_sha256"] == m["positivliste_sha256"], "POSITIVLISTE_DRIFT")
            model_tilladelse.kontroller_koersel(liste, lev, kilde=m["kilde"], leverandoer="anthropic",
                                                manifest_sha256=m["manifest_sha256"])
            bcm.kontroller_post(rec, liste, lev, m["kilde"])
            bcm._kraev(canonical_record_input(rec) == m["record_input_sha256"][rec["record_key"]], "RUNNER_INPUT_DRIFT")
            bcm._kraev(cli_version() == m["claude_cli_version"], "CLAUDE_VERSION_DRIFT")
            antal_kald += 1
            bcm._kraev(antal_kald <= m["budget"]["maks"], "MODELKALD_OVER_BUDGET")
        except (ValueError, KeyError, TypeError, OSError) as fejl:
            raise KaldStop(bcm.fejlkode(fejl)) from None

    ud, forbrug, valgt_antal = [], Counter(), Counter()
    for noegle in udvalg:
        rec = g["records"][noegle]
        ident = {"profile_id": m["profile_id"], "profile_version": m["profile_version"], "model": m["model"],
                 "prompt_sha256": m["prompt_sha256"], "record_key": noegle, "record_input_sha256": canonical_record_input(rec),
                 "clause_set_sha256": canonical_clause_set(rec), "claims_schema_sha256": m["claims_schema_sha256"],
                 "runner_contract_version": m["runner_contract_version"]}
        try:
            v = koer_post(rec, foer_kald=foer_kald, ident=ident, cache_dir=a.cache_dir, kald=kald or klient, binding=m["valgregel"],
                          rolle_map=g["rolle_map"], tilstand=g["tilstand"], stavevarianter=g["stavevarianter"])
            stop = v["stop"]
        except KaldStop as fejl:
            stop = fejl.kode
        except RunnerError as fejl:                      # fx et andet svar i lageret (RUNNER_CACHE_CONFLICT)
            stop = bcm.fejlkode(fejl)
        if stop:
            print(f"{stop} ved {noegle} — kørslen stopper. {len(ud)} af {len(udvalg)} poster er færdige; "
                  "samme kommando fortsætter herfra.", file=sys.stderr)
            return 1
        for u in v["alle_udfald"].values():
            if not u.from_cache:
                forbrug.update({k: t for k, t in (u.usage or {}).items() if isinstance(t, int)})
        valgt_antal[v["valg"]] += 1
        ud.append(runner_output_post(rec, ident, v))
        print(f"  {noegle} valg={v['valg']} oplysninger={len(v['udfald'].claims)} afviste={len(v['afviste'])}")
    if not a.kun:
        write_private_replace(a.ud, json.dumps({"valgregel": VALGREGEL, "manifest_sha256": m["manifest_sha256"], "runner_output": ud},
                                               ensure_ascii=False, indent=1))
    print(json.dumps({"poster": len(ud), "enige": valgt_antal["foerste"], "afgjort_af_anden_model": valgt_antal["sol"],
                      "forbrug": dict(sorted(forbrug.items()))}, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())

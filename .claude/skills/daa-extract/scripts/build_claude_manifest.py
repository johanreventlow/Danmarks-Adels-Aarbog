#!/usr/bin/env python3
"""Input og manifest til faktaudtræk med Claude.

  build_claude_manifest.py --kilde K --s1 s1.json --s2 s2.json --kildetekst kildetekst.txt --positivliste liste.json
      --profil-id daa-1948-klassisk-v1 --forslagsprofil profil.json --persona-prefix 1948: --restore-identity X
      --input-ud input.json --ud manifest.json

Inputtet rummer kun de poster, positivlisten tillader; en udelukket post står der hverken med nøgle eller tekst.  Én
kørsel dækker ét S1-manifest: personposterne eller slægtsteksten.

Manifestets hash er det, projektejeren siger ja til.  Det binder inputfilen, positivlisten, prompten, modellerne, CLI-
versionen, forslagsprofilen og kørslens kode.  Det rummer ingen tekst fra bogen.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path
from typing import Any, Mapping

import claude_profil
import claude_runner
import evidence_extract
import evidence_runner
import model_tilladelse
from build_43b_manifest import manifest_sha256, valgregel_binding
from evidence_runner import canonical_record_input, sha256_text
from private_io import write_private_replace
from reimport_profile import laes_afvisningsregel
from run_evidence_43b import TERRA_MAKS_FORSOEG

SCRIPTS = Path(__file__).resolve().parent
SKEMA = SCRIPTS.parent / "references" / "evidence-claims-1.0.json"
SCHEMA = "evidence-run-manifest-claude-1.0"
BUNDT = "bundt_1"
VALGREGEL = "to-terra-sol"
#: Filerne, hvis indhold afgør, hvad der sendes, og hvordan svaret læses.  `test_kodelisten_er_hele_importgrafen` finder
#: selv de moduler, kørslen importerer, og fejler, hvis et mangler her.
KODEFILER = (
    "build_43b_manifest.py", "build_43b_proposal_manifest.py", "build_claude_manifest.py", "build_source_evidence_manifest.py",
    "claude_profil.py", "claude_runner.py", "clause_ledger.py", "compare_interpretation_proposal_projection.py",
    "decision_sheet_core.py", "evidence_contract.py", "evidence_extract.py", "evidence_runner.py", "flok_s1.py",
    "kildetekst_af_ocr.py", "model_tilladelse.py", "ordinals.py", "private_io.py", "reimport_profile.py", "run_evidence_43b.py",
    "run_evidence_claude.py", "segment.py", "segment_flok.py", "vielser_klassisk.py",
    "../../../../tools/afgoerelsespakke/afgoerelsespakke.py",
    "../references/interpretation-predicates.json", "../references/extraction-profiles-claude.json")


class ClaudeManifestFejl(ValueError):
    """Beskeden er kun en kode."""


def _kraev(betingelse: Any, kode: str) -> None:
    if not betingelse:
        raise ClaudeManifestFejl(kode)


def kode_sha256(scripts: Path = SCRIPTS) -> str:
    h = hashlib.sha256()
    for navn in KODEFILER:
        h.update(navn.encode("utf-8") + b"\0" + (scripts / navn).read_bytes() + b"\0")
    return h.hexdigest()


def input_sha256(runner_input: Mapping[str, Any]) -> str:
    return sha256_text(json.dumps(runner_input, ensure_ascii=False, sort_keys=True, separators=(",", ":")))


def udskaer(s1: dict, s2: dict, kildetekst: str, liste: dict, *, source_id: int, persona_key_prefix: str, udelukkede: bool = False) -> dict:
    """Listens tilladte (eller udelukkede) poster med S2's klausuler, skåret af S1's ordrette tekst."""
    from build_import_manifest import import_persona_id   # kun her: selve kørslen bruger den ikke
    _kraev(s1["source"]["id"] == s2["source"]["id"] == source_id, "CLAUDE_INPUT_KILDE_AFVIGER")
    tekst_sha = sha256_text(kildetekst)
    _kraev(all(op["rendition_content_sha256"] == tekst_sha for m in (s1, s2) for op in m["operations"]),
           "CLAUDE_INPUT_KILDETEKST_AFVIGER")
    arter = {op["category"] for op in s1["operations"]}
    _kraev(len(arter) == 1, "CLAUDE_INPUT_BLANDEDE_ARTER")
    slaegtstekst = arter == {"slaegt_tekst"}
    helposter = {op["source_record_key"]: op for op in s1["operations"]}
    klausuler = {op["source_record_key"]: op for op in s2["operations"]}
    paa_listen = {navn: {t["record_key"]: t for t in liste[navn] if t["record_key"].startswith("slaegt-tekst:") == slaegtstekst}
                  for navn in ("tilladte", "udelukkede")}
    ventede = paa_listen["udelukkede" if udelukkede else "tilladte"]
    # Begge veje: en post i S1, listen slet ikke kender, er et tegn på en forældet liste.
    _kraev(ventede and ventede.keys() <= helposter.keys() & klausuler.keys()
           and helposter.keys() == paa_listen["tilladte"].keys() | paa_listen["udelukkede"].keys(), "CLAUDE_INPUT_DAEKNING")
    records = {}
    for noegle in sorted(ventede):
        tekst, s2op = helposter[noegle]["verbatim_text"], klausuler[noegle]
        _kraev(s2op["parent_verbatim_sha256"] == sha256_text(tekst) == ventede[noegle]["tekst_sha256"], "CLAUDE_INPUT_TEKST_AFVIGER")
        udskaarne = [{"ordinal": k["ordinal"], "verbatim_text": tekst[k["char_from"]:k["char_to"]],
                      "verbatim_sha256": k["verbatim_sha256"]} for k in s2op["clauses"]]
        _kraev(udskaarne and all(sha256_text(k["verbatim_text"]) == k["verbatim_sha256"] for k in udskaarne),
               "CLAUDE_INPUT_KLAUSUL_AFVIGER")
        records[noegle] = {"record_key": noegle, "post_verbatim_text": tekst, "clauses": udskaarne,
                           "persona_id": "" if slaegtstekst else import_persona_id(source_id, persona_key_prefix + noegle)}
    return {"schema_version": "runner-input-1.0", "source_id": source_id, "records": records}


def byg_input(s1: dict, s2: dict, kildetekst: str, *, source_id: int, persona_key_prefix: str, liste: dict,
              leverandoerer: dict, kilde: str) -> dict:
    """Modellens input: kun de tilladte poster, hver efterprøvet mod positivlisten."""
    ud = udskaer(s1, s2, kildetekst, liste, source_id=source_id, persona_key_prefix=persona_key_prefix)
    for rec in ud["records"].values():
        kontroller_post(rec, liste, leverandoerer, kilde)
    return ud


def kontroller_post(rec: Mapping[str, Any], liste: dict, leverandoerer: dict, kilde: str) -> None:
    """Posten er på listen med netop denne tekst, og ingen klausul rummer tekst fra en anden post."""
    model_tilladelse.kontroller(liste, leverandoerer, kilde=kilde, leverandoer="anthropic", record_key=rec["record_key"],
                                tekst=rec["post_verbatim_text"])
    evidence_runner.check_clauses_within_post(rec)


def byg_manifest(runner_input: dict, *, profil: dict, forslagsprofil: dict, liste: dict, kilde: str, restore_identity: str,
                 cli_version: str) -> dict:
    laes_afvisningsregel(forslagsprofil)
    _kraev(forslagsprofil["source_id"] == runner_input["source_id"], "CLAUDE_MANIFEST_KILDE_AFVIGER")
    noegler = sorted(runner_input["records"])
    m = {"schema_version": SCHEMA, "status": "pending", "leverandoer": profil["leverandoer"], "kilde": kilde,
         "source_id": runner_input["source_id"], "restore_identity": restore_identity, "records": noegler,
         "bundter": {BUNDT: noegler},
         "record_input_sha256": {k: canonical_record_input(r) for k, r in runner_input["records"].items()},
         "runner_input_sha256": input_sha256(runner_input), "positivliste_sha256": liste["liste_sha256"],
         "profile_id": profil["profile_id"], "profile_version": profil["version"], "prompt_file": profil["prompt_file"],
         "prompt_sha256": profil["prompt_sha256"], "model": profil["model_id"],
         "claims_schema_sha256": sha256_text(SKEMA.read_text(encoding="utf-8")),
         "runner_contract_version": evidence_runner.RUNNER_CONTRACT_VERSION, "adapter_version": claude_runner.ADAPTER_VERSION,
         "claude_cli_version": cli_version, "runner_code_sha256": kode_sha256(),
         "valgregel": valgregel_binding(VALGREGEL, profil, forslagsprofil),
         "budget": {"enhed": "modelkald", "min": 2 * len(noegler), "maks": (2 * TERRA_MAKS_FORSOEG + 1) * len(noegler)}}
    m["manifest_sha256"] = manifest_sha256(m)
    return m


def fejlkode(fejl: BaseException) -> str:
    """Koden fra en fejl, eller en fast kode: en besked kan rumme en postnøgle eller tekst."""
    ord_ = re.split(r"[\s:]", str(fejl), maxsplit=1)[0]
    return ord_ if re.fullmatch(r"[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+", ord_) else "CLAUDE_INPUT_UGYLDIGT"


def main(argv: list[str] | None = None, *, cli_version=claude_runner.claude_cli_version,
         leverandoerfil: Path = model_tilladelse.LEVERANDOERFIL) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    for navn in ("s1", "s2", "kildetekst", "positivliste", "forslagsprofil", "input-ud", "ud"):
        ap.add_argument(f"--{navn}", type=Path, required=True)
    for navn in ("kilde", "profil-id", "persona-prefix", "restore-identity"):
        ap.add_argument(f"--{navn}", required=True)
    a = ap.parse_args(argv)
    laes = lambda sti: json.loads(sti.read_text(encoding="utf-8"))  # noqa: E731
    try:
        s1, liste = laes(a.s1), laes(a.positivliste)
        runner_input = byg_input(s1, laes(a.s2), a.kildetekst.read_bytes().decode("utf-8"), source_id=s1["source"]["id"],
                                 persona_key_prefix=a.persona_prefix, liste=liste, leverandoerer=laes(leverandoerfil), kilde=a.kilde)
        m = byg_manifest(runner_input, profil=claude_profil.load_profile(a.profil_id), forslagsprofil=laes(a.forslagsprofil),
                         liste=liste, kilde=a.kilde, restore_identity=a.restore_identity, cli_version=cli_version())
    except (ValueError, KeyError, TypeError, OSError, evidence_extract.ExtractionError) as fejl:
        print(fejlkode(fejl), file=sys.stderr)
        return 1
    write_private_replace(a.input_ud, json.dumps(runner_input, ensure_ascii=False, indent=1))
    write_private_replace(a.ud, json.dumps(m, ensure_ascii=False, indent=1))
    print(json.dumps({"poster": len(m["records"]), "modelkald": m["budget"], "manifest_sha256": m["manifest_sha256"]}, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())

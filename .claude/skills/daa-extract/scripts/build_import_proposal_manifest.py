#!/usr/bin/env python3
"""Byg én S3-importbatch af frosset runner_output. Læser hverken cache eller model."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import sys

import build_import_manifest as bim
from afgoerelsespakke import deterministisk_noegle_tekst, input_sha256, package_sha256, validate_package
from build_43b_manifest import VALGREGLER, forslagsprofil_sha256
from build_43b_proposal_manifest import (
    interpretation_key_input, model_run_manifest, model_run_manifest_sha256, persona_rolle,
    stopgrund, uden_modpart, verify_runner_manifest,
)
from compare_interpretation_proposal_projection import strict_json_loads
from evidence_extract import predicate_kind
from evidence_runner import canonical_clause_set, canonical_record_input, partition_record_claims, sha256_text
import livskrydstjek
from private_io import write_private_replace
from reimport_profile import FRASORTER_UKENDTE_TILSTANDE, laes_afvisningsregel, load_profile
from segment_flok import livsstatus

KLASSE = "interpretation_proposal"
#: De oplysninger, databasen kræver krydstjekkets svar på, når profilen har valgt uafklarede_forslag.
LIV = ("person.birth", "person.death", "person.burial")
KOERSEL = {"foerste": "terra-1", "sol": "sol"}


def require(condition, code):
    if not condition:
        raise ValueError(code)


def read_json(path):
    raw = path.read_text(encoding="utf-8")
    strict_json_loads(raw)  # Afvis dublerede nøgler, ikke-endelige tal og ugyldige tegn.
    return json.loads(raw)


def operation(key, row, rec, profil, runner, model_sha, *, frasorter_ukendt_praedikat=False,
              stavevarianter=None):
    valg = row.get("valg")
    regel = runner["valgregel"]["regel"]
    ground = {"record_key": key, "record_input_sha256": canonical_record_input(rec),
              "clause_set_sha256": canonical_clause_set(rec), "prompt_sha256": runner["prompt_sha256"],
              "profile_id": runner["profile_id"], "profile_version": runner["profile_version"], "valgregel": regel}
    hashes = row.get("svar_sha256")
    require(rec.get("record_key") == key and valg in KOERSEL and row.get("valgregel") == regel
            and row.get("runner_manifest_sha256") == runner["manifest_sha256"]
            and row["model"] == runner["valgregel"]["modeller"][KOERSEL[valg]]
            and isinstance(hashes, dict) and bim.HEX64.fullmatch(hashes.get(KOERSEL[valg]) or "")
            and row["input_sha256"] == input_sha256("runner_output", ground),
            "S3_RUNNER_OUTPUT_GRUNDLAG_AFVIGER")

    claims, afviste = partition_record_claims(row["forslag"], rec, stavevarianter=stavevarianter)
    roles = profil["persona_role_map"]
    fejl = stopgrund(rec, claims, afviste, roles, frasorter_ukendt_praedikat=frasorter_ukendt_praedikat)
    if fejl:
        raise ValueError(f"PROPOSAL_{fejl[0]}")
    # Pakken fryser runnerens gyldige claims. Afvisninger står som tælling i rækken.
    require(not afviste, "S3_RUNNER_OUTPUT_UGYLDIG")
    cited = {c["ordinal"]: c["verbatim_sha256"] for c in rec["clauses"]}
    krydstjek = "uafklarede_forslag" in profil["writer_config"]
    tekst = rec["post_verbatim_text"]
    uafklarede = livskrydstjek.uafklarede(claims, {"tekst": tekst, "liv": livsstatus(tekst)}) if krydstjek else set()
    payload = {}
    for i, c in enumerate(claims):
        pred, value = c["predicate"], c["value"]
        if pred.startswith("relation.") and uden_modpart(value, profil["no_counterpart_denylist"]):
            continue
        ordinals = sorted(set(c["clause_ordinals"]))
        claim_id = sha256_text(interpretation_key_input(profil["source_id"], key, pred, ordinals, value))[:32]
        payload.setdefault(claim_id, {
            "claim_id": claim_id, "predicate": pred, "interpretation_kind": predicate_kind(pred),
            "value": value, "confidence": c["confidence"], "persona_role": persona_rolle(pred, roles),
            "cited_clauses": [{"ordinal": o, "verbatim_sha256": cited[o]} for o in ordinals],
        })
        if krydstjek and pred in LIV and payload[claim_id]["persona_role"] == "principal":
            require(c.get("source_persona_id"), "S3_KRYDSTJEK_MANGLER")   # krydstjekket ser kun hovedpersonens egne oplysninger
            payload[claim_id]["uafklaret"] = i in uafklarede
    require(payload, "S3_FORSLAG_MANGLER")
    return {"dependency_class": KLASSE, "element_id": f"interpretation-proposal:{key}",
            "element_key": deterministisk_noegle_tekst(KLASSE, {"record_key": key}),
            "source_record_key": key, "claims": list(payload.values()), "model_version": row["model"],
            "runner_manifest_sha256": model_sha, "prompt_version": runner["prompt_sha256"]}


def build_manifest(pkg, profil, runner, records, *, import_id, expected_package_sha):
    validate_package(pkg)
    pkg_sha = package_sha256(pkg)
    require(pkg_sha == expected_package_sha, "S3_PAKKE_SHA_AFVIGER")
    require(bim._uuid(import_id), "MANIFEST_IMPORT_ID_UGYLDIG")
    pid, psha = profil["profile_id"], profil["profile_sha256"]
    require(any(p["profile_id"] == pid and p["profile_sha256"] == psha for p in pkg["profiles"]),
            "S3_PAKKE_PROFIL_AFVIGER")
    binding = runner.get("valgregel", {})
    tilstand, stavevarianter = laes_afvisningsregel(profil)
    require(runner.get("source_id") == profil["source_id"] <= bim.SOURCE_ID_MAKS
            and isinstance(binding, dict) and binding.get("regel") in VALGREGLER
            and binding.get("forslagsprofil_sha256") == forslagsprofil_sha256(
                {k: v for k, v in profil.items() if k != "profile_sha256"})
            and tilstand is not None,
            "S3_RUNNER_PROFIL_AFVIGER")

    rows = {}
    for row in pkg["runner_output"]:
        if row.get("profile_id") != pid:
            continue
        key = row["noegle"].get("record_key")
        require(set(row["noegle"]) == {"record_key"} and key not in rows, "S3_RUNNER_OUTPUT_UGYLDIG")
        rows[key] = row
    require(rows and rows.keys() == set(runner["records"]) and rows.keys() <= records.keys(),
            "S3_RUNNER_OUTPUT_DAEKNING_AFVIGER")

    model_runs = {}
    operations = []
    for key, row in sorted(rows.items()):
        model = row["model"]
        if model not in model_runs:
            model_manifest = model_run_manifest(runner, model)
            model_runs[model] = {"manifest": model_manifest, "manifest_sha256": model_run_manifest_sha256(model_manifest)}
        operations.append(operation(key, row, records[key], profil, runner, model_runs[model]["manifest_sha256"],
                                    frasorter_ukendt_praedikat=tilstand in FRASORTER_UKENDTE_TILSTANDE,
                                    stavevarianter=stavevarianter))
    operations.sort(key=lambda op: op["element_key"])
    preview_sha = sha256_text(bim._kanonisk([rows[key] for key in sorted(rows)]))
    manifest = {
        "source": {"id": profil["source_id"], "profile_id": pid, "profile_sha256": psha},
        "import": {"id": import_id, "package_sha256": pkg_sha},
        "operations": operations,
        "expected_counts": {"person_creates": 0, "source_evidence": 0, "canonical_delta": 0,
                            "interpretation_proposals": len(operations)},
        "provenance": {"generator": "build_import_proposal_manifest.py:v1",
                       "runner_manifest_sha256": runner["manifest_sha256"], "model_runs": model_runs,
                       "database_preview_sha256": preview_sha},
    }
    manifest["manifest_content_sha256"] = sha256_text(bim._kanonisk(manifest))
    return manifest


def krydstjek_tal(manifest, records):
    """Kun antal: bekræftede og uafklarede livsoplysninger, og de poster, hvor bogen har en død eller fødsel, udtrækket mangler."""
    svar = [c["uafklaret"] for op in manifest["operations"] for c in op["claims"] if "uafklaret" in c]
    tal = {"bekraeftet": svar.count(False), "uafklaret": svar.count(True)}
    for op in manifest["operations"]:
        tekst = records[op["source_record_key"]]["post_verbatim_text"]
        egne = [{"predicate": c["predicate"], "source_persona_id": c["persona_role"] == "principal"} for c in op["claims"]]
        for kode in livskrydstjek.mangler(egne, {"tekst": tekst, "liv": livsstatus(tekst)}):
            tal[kode.lower()] = tal.get(kode.lower(), 0) + 1
    return tal


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("runner-manifest", "runner-input", "profile", "pakke", "out"):
        parser.add_argument(f"--{name}", type=Path, required=True)
    for name in ("import-id", "expect-package-sha256", "expect-runner-manifest-sha256"):
        parser.add_argument(f"--{name}", required=True)
    args = parser.parse_args(argv)
    try:
        runner = read_json(args.runner_manifest)
        require(isinstance(runner, dict), "S3_MANIFEST_INPUT_UGYLDIG")
        verify_runner_manifest(runner, args.expect_runner_manifest_sha256)
        profil = load_profile(args.profile, allow_proposal=True)
        source = read_json(args.runner_input)
        require(isinstance(source, dict) and type(source.get("source_id")) is int
                and source["source_id"] == profil["source_id"] and isinstance(source.get("records"), dict),
                "S3_RUNNER_KILDE_AFVIGER")
        manifest = build_manifest(read_json(args.pakke), profil, runner, source["records"], import_id=args.import_id,
                                  expected_package_sha=args.expect_package_sha256)
        write_private_replace(args.out, json.dumps(manifest, ensure_ascii=False, indent=2))
    except (ValueError, KeyError, TypeError, OSError) as exc:
        # Artefakternes private indhold må ikke fremgå af konsoludskriften.
        code = str(exc).split(maxsplit=1)[0].rstrip(":") if isinstance(exc, ValueError) and str(exc) else ""
        print(code if re.fullmatch(r"[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+", code) else "S3_MANIFEST_INPUT_UGYLDIG",
              file=sys.stderr)
        return 1
    print(json.dumps({"elementer": len(manifest["operations"]),
                      "manifest_content_sha256": manifest["manifest_content_sha256"],
                      "preview_sha256": manifest["provenance"]["database_preview_sha256"],
                      **({"krydstjek": krydstjek_tal(manifest, source["records"])}
                         if "uafklarede_forslag" in profil["writer_config"] else {})}))
    return 0


if __name__ == "__main__":
    sys.exit(main())

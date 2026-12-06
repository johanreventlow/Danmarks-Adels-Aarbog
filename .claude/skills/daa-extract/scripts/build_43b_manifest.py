#!/usr/bin/env python3
"""Pre-run-manifestet til 4.3b og 4.5 (spec §10).

Spec §10 kræver projektejerens GO med **manifest-hash og budget** — ikke kun en
ledger-SHA (anden læsers R5). Manifestet bygges derfor FØR modellen kaldes og
binder alt, kørslen er godkendt til: records, deres inputhashes, ledgeren,
profilen, prompten, modellen, outputskemaet, runner-kontrakten, runner-koden og
budgettet. `check_contract` genvaliderer det ved kørslen (4.5-review, fund 3).

Manifestets hash er GO-grundlaget. Indeholder ingen biografitekst.
"""
from __future__ import annotations

import argparse, hashlib, json, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from private_io import write_private_replace  # noqa: E402
import evidence_extract, evidence_runner
from reimport_profile import laes_afvisningsregel

SCRIPTS = Path(__file__).resolve().parent
SKEMA = SCRIPTS.parent / "references" / "evidence-claims-1.0.json"
#: Filerne, hvis bytes afgør hvad der sendes, hvad modellen kan læse, og hvordan svaret
#: valideres — relativt til scripts-mappen.  Prompt og outputskema er særskilt
#: indholdshashede i manifestet.  Listen omfatter også denne fil, fordi den definerer
#: kontrollen (4.5-kodereview, fund 2).
#: `build_43b_proposal_manifest.py` er med, fordi valgreglen (7b L1a) tager rollerne og
#: stopreglen derfra: de afgør, om sol kaldes, og om bundtet stopper.
RUNNER_CODE_FILES = ("evidence_extract.py", "evidence_runner.py", "run_evidence_43b.py",
                     "private_io.py", "decision_sheet_core.py",
                     "build_43b_manifest.py", "build_43b_proposal_manifest.py", "reimport_profile.py",
                     "sandbox/runner-gate.sb.template",
                     "sandbox/gate-access-test.sh",
                     "../references/interpretation-predicates.json",
                     "../references/extraction-profiles.json")
OVERHEAD = 15266


def runner_code_sha256(scripts_dir: Path = SCRIPTS) -> str:
    h = hashlib.sha256()
    for navn in RUNNER_CODE_FILES:
        h.update(navn.encode("utf-8") + b"\0" + (scripts_dir / navn).read_bytes() + b"\0")
    return h.hexdigest()


def _same_id(value, expected: int) -> bool:
    """Et kilde-id er et positivt heltal (ikke bool: True == 1 i Python) og lig det forventede."""
    return type(value) is int and value > 0 and value == expected


def manifest_sha256(manifest: dict) -> str:
    krop = {k: v for k, v in manifest.items() if k != "manifest_sha256"}
    return hashlib.sha256(json.dumps(krop, ensure_ascii=False, sort_keys=True,
                                     separators=(",", ":")).encode("utf-8")).hexdigest()


#: Valgreglerne for modelkørsler (7b L1a designvalg 3). Lukket sæt: en ny regel er kode.
VALGREGLER = ("to-terra-sol",)


def forslagsprofil_sha256(forslagsprofil: dict) -> str:
    """Hash over HELE forslagsprofilen (kanonisk JSON), ikke kun writer_config.

    Rollekortet og afvisningsreglen ligger uden for writer_config, men afgør valget mellem
    svarene og om kørslen stopper; derfor binder manifestet hele filens indhold."""
    return evidence_runner.sha256_text(json.dumps(forslagsprofil, ensure_ascii=False, sort_keys=True,
                                                  separators=(",", ":")))


def valgregel_binding(regel: str, profil: dict, forslagsprofil: dict) -> dict:
    """Valgreglens del af GO-grundlaget: regel, de tre kørslers modeller og forslagsprofilen.

    `to-terra-sol` (projektejeren 2026-12-03): kørsel 1 og 2 med profilens model, ved uenighed
    afgør eskaleringsmodellen. Modellerne kommer fra profilen, ikke fra en literal her."""
    if regel not in VALGREGLER:
        raise ValueError(f"VALGREGEL_UNKNOWN {regel}")
    return {
        "regel": regel,
        "modeller": {"terra-1": profil["model_id"], "terra-2": profil["model_id"],
                     "sol": profil["escalation_model_id"]},
        "forslagsprofil_id": forslagsprofil["profile_id"],
        "forslagsprofil_sha256": forslagsprofil_sha256(forslagsprofil),
        "kald_pr_post": {"min": 2, "maks": 3},
    }


def bundles_of(manifest: dict) -> dict[str, list[str]]:
    if "bundter" in manifest:
        return manifest["bundter"]
    return {"bundt_1": manifest["bundt_1"], "bundt_2": manifest["bundt_2"]}


def build_manifest(udvalg: dict, *, dagsvaerk: str, restore_identity: str,
                   ledger_sha256: str, profil: dict, claims_schema_sha256: str,
                   code_sha256: str | None = None, codex_cli_version: str | None = None,
                   source_id: int | None = None, valgregel: dict | None = None) -> dict:
    antal_records = len(udvalg["records"])
    budget = {
        "enhed": "input-tokens",
        "overhead_pr_kald": OVERHEAD,
        "antal_kald": antal_records,
        "forventet_overhead_i_alt": OVERHEAD * antal_records,
        "note": "Nyttelasten kommer oveni og afhænger af postlængden. "
                "Ingen kroneomregning (afvigelse D).",
    }
    if valgregel is not None:
        minimum = antal_records * valgregel["kald_pr_post"]["min"]
        maksimum = antal_records * valgregel["kald_pr_post"]["maks"]
        budget["antal_kald"] = {"min": minimum, "maks": maksimum}
        budget["forventet_overhead_i_alt"] = {
            "min": OVERHEAD * minimum,
            "maks": OVERHEAD * maksimum,
        }
    manifest = {
        "schema_version": "evidence-run-manifest-1.0",
        "status": "pending",
        "dagsvaerk": dagsvaerk,
        "restore_identity": restore_identity,
        "records": udvalg["records"],
        "record_input_sha256": udvalg["record_input_sha256"],
        "strata_version": udvalg["strata_version"],
        "eligibility_ledger_sha256": ledger_sha256,
        "profile_id": profil["profile_id"],
        "profile_version": profil["version"],
        "prompt_file": profil["prompt_file"],
        "prompt_sha256": profil["prompt_sha256"],
        "model": profil["model_id"],
        "claims_schema_sha256": claims_schema_sha256,
        "runner_contract_version": evidence_runner.RUNNER_CONTRACT_VERSION,
        "budget": budget,
    }
    if "bundter" in udvalg:
        manifest["bundter"] = udvalg["bundter"]
        manifest["strata_sha256"] = udvalg["strata_sha256"]
    else:
        manifest["bundt_1"] = udvalg["bundt_1"]
        manifest["bundt_2"] = udvalg["bundt_2"]
    if code_sha256 is not None:
        manifest["runner_code_sha256"] = code_sha256
    if source_id is not None:
        manifest["source_id"] = source_id
    if codex_cli_version is not None:
        manifest["codex_cli_version"] = codex_cli_version
    # Kun når en valgregel er valgt: manifester uden forbliver byte-ens med før.
    if valgregel is not None:
        manifest["valgregel"] = valgregel
    manifest["manifest_sha256"] = manifest_sha256(manifest)
    return manifest


def check_contract(manifest: dict, *, schema_text: str, runner_contract_version: str,
                   code_sha256: str, codex_cli_version: str) -> str | None:
    """None hvis kørselsmiljøet er det godkendte; ellers en navngivet STOP-kode."""
    if manifest_sha256(manifest) != manifest.get("manifest_sha256"):
        return "MANIFEST_TAMPERED"
    if evidence_runner.sha256_text(schema_text) != manifest["claims_schema_sha256"]:
        return "SCHEMA_DRIFT"
    if runner_contract_version != manifest["runner_contract_version"]:
        return "RUNNER_CONTRACT_DRIFT"
    if "runner_code_sha256" in manifest and code_sha256 != manifest["runner_code_sha256"]:
        return "RUNNER_CODE_DRIFT"
    # Review 35, P1: CLI'en opdaterer sig selv, og grænsens opførsel afhænger af den.
    # Ethvert manifest SKAL binde versionen; de historiske (4.3b/4.5) stoppes allerede
    # af RUNNER_CONTRACT_DRIFT ovenfor.
    if "codex_cli_version" not in manifest:
        return "CODEX_VERSION_UNBOUND"
    if "codex_cli_version" in manifest and codex_cli_version != manifest["codex_cli_version"]:
        return "CODEX_VERSION_DRIFT"
    # Kontrakt 1.4: nye manifester binder altid kørselskoden (spec 6c-1 §4.4 pkt. 4).
    if evidence_runner.contract_at_least(manifest["runner_contract_version"], (1, 4)) \
            and "runner_code_sha256" not in manifest:
        return "RUNNER_CODE_SHA_MISSING"
    return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--selection", required=True)
    ap.add_argument("--ledger", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--restore-identity", required=True)
    ap.add_argument("--dagsvaerk", default="4.3b")
    # Kilden følger runner-inputtet (`source_id` på toppen). Krævet for nye dagsværk;
    # 4.3b/4.5-manifesterne blev bygget uden og beholder det.
    ap.add_argument("--runner-input")
    # Ingen standard (7b L1a): en ny slægt eller udgave må ikke stiltiende få 2018-20's profil.
    # De historiske 4.3b/4.5-manifester er bygget og hashet; de genbygges ikke her.
    ap.add_argument("--profile-id", required=True)
    # Valgreglen (7b L1a designvalg 3) binder regel, modeller og forslagsprofilen i GO-grundlaget.
    ap.add_argument("--valgregel", choices=VALGREGLER)
    ap.add_argument("--forslagsprofil", help="writerprofilen for fortolkningsforslag (kræves med --valgregel)")
    args = ap.parse_args()

    udvalg = json.loads(Path(args.selection).read_text(encoding="utf-8"))
    profil = evidence_extract.load_profile(args.profile_id)
    evidence_extract.resolve_prompt(profil["prompt_file"], profil["prompt_sha256"])
    valgregel = None
    if args.valgregel:
        if not args.forslagsprofil:
            print("VALGREGEL_FORSLAGSPROFIL_MISSING — valgreglen kræver --forslagsprofil (rollekortet).")
            return 1
        forslagsprofil = json.loads(Path(args.forslagsprofil).read_text(encoding="utf-8"))
        try:
            laes_afvisningsregel(forslagsprofil)
        except ValueError as exc:
            print(str(exc))
            return 1
        valgregel = valgregel_binding(args.valgregel, profil, forslagsprofil)
    elif args.forslagsprofil:
        print("FORSLAGSPROFIL_UDEN_VALGREGEL — --forslagsprofil bruges kun med --valgregel.")
        return 1
    source_id = None
    if args.runner_input:
        source_id = json.loads(Path(args.runner_input).read_text(encoding="utf-8")).get("source_id")
        if not isinstance(source_id, int) or isinstance(source_id, bool) or source_id <= 0:
            print("RUNNER_INPUT_SOURCE_MISSING — runner-inputtet bærer ikke et source_id.")
            return 1
        # Fund F1 (final-review): ledgeren skal være lavet af samme kilde som runner-inputtet og på det
        # snapshot, manifestet binder. Ellers kan en anden kildes (eller et andet snapshots)
        # privatlivsafgørelse godkende en record med samme nøgle og tekst. Fravær er uenighed.
        try:
            ledger_doc = json.loads(Path(args.ledger).read_text(encoding="utf-8"))
        except (OSError, ValueError):
            ledger_doc = None
        if not isinstance(ledger_doc, dict) or not _same_id(ledger_doc.get("source_id"), source_id):
            print("MANIFEST_SOURCE_MISMATCH — ledgerens source_id er ikke runner-inputtets.")
            return 1
        restore = ledger_doc.get("restore_identity")
        if not isinstance(restore, str) or restore != args.restore_identity:
            print("MANIFEST_RESTORE_IDENTITY_MISMATCH — ledgerens restore_identity er ikke --restore-identity.")
            return 1
    elif args.dagsvaerk not in ("4.3b", "4.5"):
        print("RUNNER_INPUT_SOURCE_MISSING — nye dagsværk kræver --runner-input.")
        return 1
    manifest = build_manifest(
        udvalg, dagsvaerk=args.dagsvaerk, restore_identity=args.restore_identity,
        ledger_sha256=hashlib.sha256(Path(args.ledger).read_bytes()).hexdigest(),
        profil=profil,
        claims_schema_sha256=evidence_runner.sha256_text(SKEMA.read_text(encoding="utf-8")),
        # Kontrakt 1.4: ethvert nyt manifest binder kørselskoden — også et med standard-dagsværket
        # 4.3b, ellers afviser runneren det selv (RUNNER_CODE_SHA_MISSING). De historiske
        # 4.3b-manifester er bygget og hashet; de genbygges ikke her.
        code_sha256=runner_code_sha256(),
        codex_cli_version=evidence_runner.codex_cli_version(), source_id=source_id,
        valgregel=valgregel)

    out = Path(args.out)
    write_private_replace(out, json.dumps(manifest, ensure_ascii=False, indent=2))
    print(f"MANIFEST_OK records={len(manifest['records'])} bundter={sorted(bundles_of(manifest))}")
    print(f"  manifest_sha256: {manifest['manifest_sha256']}")
    print(f"  ledger_sha256:   {manifest['eligibility_ledger_sha256'][:32]}…")
    print(f"  prompt_sha256:   {manifest['prompt_sha256'][:32]}…")
    print(f"  model:           {manifest['model']}  profil {manifest['profile_version']}")
    print(f"  codex-cli:       {manifest.get('codex_cli_version', '-')}")
    overhead = manifest["budget"]["forventet_overhead_i_alt"]
    if isinstance(overhead, dict):
        print(f"  budget:          ~{overhead['min']:,}-{overhead['maks']:,} input-tokens overhead")
    else:
        print(f"  budget:          ~{overhead:,} input-tokens overhead")
    if valgregel:
        print(f"  valgregel:       {valgregel['regel']} ({valgregel['kald_pr_post']['min']}-"
              f"{valgregel['kald_pr_post']['maks']} kald pr. post)")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Kørslen for dagsværk 4.3b: rigtige records gennem modellen (plan Task 3).

Genbruger 4.3a's runner, gate, ledger og cache. Det nye er, at inputtet
er virkelige biografier i stedet for en opdigtet post.

Kræver et GODKENDT pre-run-manifest: kørslen nægter at starte, hvis manifestets
hash ikke er den, projektejeren gav GO til, eller hvis nogen record uden for
manifestet skulle nå at blive sendt.

PII: scriptet printer kun nøgler, tal og prædikater — aldrig biografitekst.
Bedømmelsesarket (som SKAL rumme tekst) skrives 0600 i en privat mappe.

**Valgreglen `to-terra-sol`** (trin 7b L1a, designvalg 3-4; `--valgregel`): hver post køres
to gange med profilens model. Er de to svar enige om INDHOLDET (`indholdsnoegle`), gælder
det første; ellers kører eskaleringsmodellen posten, og dens svar gælder uden kort. En
manglende Terra-kørsel prøves én gang igen og stopper derefter; den er aldrig uenighed.
Regel, modeller og forslagsprofil er bundet i manifestet. Hvilken model og regel der gav
svaret, står i udskriftens `runner_output` (til afgørelsespakken).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import unicodedata
from collections import Counter
from pathlib import Path
from typing import Any, Mapping

sys.path.insert(0, str(Path(__file__).resolve().parent))
from private_io import write_private_replace  # noqa: E402

import evidence_extract
import evidence_runner
from build_43b_manifest import bundles_of, check_contract, runner_code_sha256, valgregel_binding
from build_43b_proposal_manifest import persona_rolle, stopgrund
from evidence_runner import (EligibilityError, ResponseCache, build_gate_profile, build_gated_argv,
                             canonical_clause_set, canonical_record_input, kontroller_ledger, load_ledger,
                             prepare_call_dir, run_record_guarded, sha256_text)
from reimport_profile import FRASORTER_UKENDTE_TILSTANDE, laes_afvisningsregel

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools" / "afgoerelsespakke"))
import afgoerelsespakke  # noqa: E402


#: Udfald, der stopper bundtet: `tool_use` er et brud på grænsen (review 35, P1), og
#: `quota_exhausted` er spec §6.6's stopbetingelse.  Næste record sendes ikke.
STOP_KINDS = ("tool_use", "quota_exhausted")


def stop_reason(error_kind: str | None) -> str | None:
    return f"STOP_{error_kind.upper()}" if error_kind in STOP_KINDS else None


# ===========================================================================
# Valgreglen to-terra-sol (7b L1a, designvalg 3-4)
# ===========================================================================

VALGREGEL = "to-terra-sol"
#: De tre kørsler. Hver har sin egen cachenøgle, så kørsel 2 aldrig rammer kørsel 1's svar.
KOERSLER = ("terra-1", "terra-2", "sol")
#: Et Terra-kald og højst én eksplicit genkørsel. En tredje automatisk prøve er ikke tilladt.
TERRA_MAKS_FORSOEG = 2
#: Disse fejl betyder et manglende/ugyldigt svar og må genkøres. Andre fejl stopper straks.
TERRA_GENKOER_ERROR_KINDS = ("timeout", "schema_violation", "validation_failed")
#: Ledende markører på dato-prædikater (designvalg 4; faldgrube fra 6c-2). Efter casefold.
_DATO_MARKOER = re.compile(r"^(?:f\.|\*|†|d\.|begr\.)\s*")


def _norm(tekst: str) -> str:
    """NFC, casefold, sammenfoldet whitespace. Ikke builderens `normaliser` (NFKC + tegnsætning)."""
    t = unicodedata.normalize("NFC", unicodedata.normalize("NFC", tekst).casefold())
    return re.sub(r"\s+", " ", t).strip()


def normaliseret_vaerdi(predicate: str, value: Any) -> str:
    """Værdien, som indholdssammenligningen ser den.

    En streng normaliseres direkte. Et objekt er `raw`; en `normalized`, der ikke er null, er
    også indhold og hæftes på efter en skilletegn (\\x1f). Kun for prædikater med
    `value_kind = date_raw` fjernes ledende markører (`f.`, `*`, `†`, `d.`, `begr.`), gentaget,
    så »f. 3. maj« og »3. maj« er samme indhold, mens »d. ældre« som titel ikke røres."""
    if isinstance(value, str):
        tekst = _norm(value)
    elif isinstance(value, Mapping):
        tekst = _norm(str(value.get("raw", "")))
        if value.get("normalized") is not None:
            tekst += "\x1f" + _norm(str(value["normalized"]))
    else:
        tekst = json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    if evidence_extract.PREDICATES.get(predicate, {}).get("value_kind") == "date_raw":
        forrige = None
        while forrige != tekst:
            forrige, tekst = tekst, _DATO_MARKOER.sub("", tekst, count=1)
    return tekst


def indholdsnoegle(claims: list[dict]) -> tuple[tuple[str, str, str], ...]:
    """Svarets indhold som et sorteret multisæt af `(predicate, persona_role, normaliseret value)`.

    `cited_clauses` (de citerede ordinaler), `confidence`, `claim_id` og rækkefølgen tæller ikke
    (designvalg 4). Hvert claim skal bære `persona_role` (se `med_roller`)."""
    return tuple(sorted((c["predicate"], c["persona_role"], normaliseret_vaerdi(c["predicate"], c["value"]))
                        for c in claims))


def med_roller(claims, rolle_map: dict) -> list[dict]:
    """Claims med `persona_role` fra forslagsprofilens kort; et prædikat uden rolle får `ukendt`."""
    return [dict(c, persona_role=persona_rolle(c["predicate"], rolle_map) or "ukendt") for c in claims]


def vaelg(foerste: list[dict] | None, andet: list[dict] | None) -> str:
    """`foerste` ved ens gyldige Terra-svar, ellers `sol`; manglende svar er en fejl."""
    if foerste is None or andet is None:
        raise ValueError("TERRA_SVAR_MANGLER")
    if indholdsnoegle(foerste) == indholdsnoegle(andet):
        return "foerste"
    return "sol"


def valgregel_cache_key(ident: Mapping[str, Any], koersel: str) -> str:
    """Cachenøgle for én af valgreglens kørsler: runnerens nøgle + regel + kørsel.

    Runnerens egen nøgle (`ResponseCache.key`) skelner sol fra terra via `model`, men ikke
    kørsel 1 fra 2. Nøglen her gør, og den rører ikke nøglerne for kørsler uden valgregel."""
    if koersel not in KOERSLER:
        raise ValueError(f"VALGREGEL_KOERSEL_UKENDT {koersel}")
    return sha256_text("\x1f".join((ResponseCache.key(ident), VALGREGEL, koersel)))


class KoerselsCache(ResponseCache):
    """`ResponseCache` for én af valgreglens kørsler (samme append-only-regler, 0600/0700)."""

    def __init__(self, root, koersel: str):
        if koersel not in KOERSLER:
            raise ValueError(f"VALGREGEL_KOERSEL_UKENDT {koersel}")
        super().__init__(root)
        self.koersel = koersel

    def _path(self, ident: Mapping[str, Any]) -> Path:
        return self.root / f"{valgregel_cache_key(ident, self.koersel)}.json"


class KaldStop(Exception):
    """Et værn før et enkelt modelkald slog til (gate eller Codex-version)."""

    def __init__(self, kode: str):
        super().__init__(kode)
        self.kode = kode


def koer_valgregel(rec: Mapping[str, Any], *, ledger: Mapping[str, Any], ident: Mapping[str, Any],
                   cache_dir, kald, binding: Mapping[str, Any], rolle_map: dict,
                   tilstand: str | None, stavevarianter: Mapping[str, str] | None = None) -> dict:
    """Kør én post efter `to-terra-sol` og returnér valget.

    `kald(model)` giver den run-funktion, `run_record` skal bruge for modellen (i tests en
    falsk modelklient). Et stopudfald (`tool_use`, `quota_exhausted`) stopper straks; næste
    kørsel sendes ikke.

    Prædikattællingerne omfatter ukendte prædikater og omskrivninger i de cachede
    svar fra de gennemførte kørsler (terra-1, terra-2 og evt. sol). Hvert cachet
    svar tæller én gang, også ved genforsøg.
    """
    udfald: dict[str, Any] = {}
    alle_udfald: dict[str, Any] = {}
    cachede_svar: dict[str, str] = {}
    afviste_pr_koersel: dict[str, list] = {}
    forsoeg: dict[str, int] = {k: 0 for k in KOERSLER}
    frasorter_ukendt_praedikat = tilstand in FRASORTER_UKENDTE_TILSTANDE

    def afvisninger(raw: str, *, omskrivninger: Counter[str] | None = None) -> list:
        try:
            _, afviste = evidence_runner.partition_record_claims(
                json.loads(raw)["claims"], rec, stavevarianter=stavevarianter, omskrivninger=omskrivninger)
        except (ValueError, KeyError, TypeError):
            return []
        return afviste

    def koer(koersel: str):
        forsoeg[koersel] += 1
        model = binding["modeller"][koersel]
        cache = KoerselsCache(cache_dir, koersel)
        i = dict(ident, model=model)
        run, sidste = kald(model), {}

        def opfang(argv, **kw):
            # Svaret gemmes kun i hukommelsen: er ALLE claims afvist, er udfaldet failed uden `rejected`,
            # og svaret caches ikke. Stopreglen skal stadig kunne se, hvorfor det blev afvist.
            events, besked = run(argv, **kw)
            sidste["besked"] = besked
            return events, besked

        u = run_record_guarded(rec, ledger=ledger, ident=i, cache=cache, run=opfang,
                               frasorter_ukendt_praedikat=frasorter_ukendt_praedikat,
                               stavevarianter=stavevarianter)
        hit = cache.get(i)
        if hit is not None:
            cachede_svar[koersel] = hit["raw"]
        afviste = list(u.rejected)
        raw = cachede_svar.get(koersel, sidste.get("besked"))
        if u.status == "failed" and u.error_kind == "validation_failed" and raw is not None:
            afviste = afvisninger(raw)
        afviste_pr_koersel[koersel] = afviste
        udfald[koersel] = u
        alle_udfald[f"{koersel}:{forsoeg[koersel]}"] = u
        return u

    def indhold(u):
        return med_roller(u.claims, rolle_map) if u.status in ("green", "delvis") else None

    def resultat(valg, koersel, stop=None, stop_predicate=None):
        svar_sha = {k: sha256_text(cachede_svar[k]) if k in cachede_svar else None for k in KOERSLER}
        omskrivninger = Counter()
        antal_ukendte = sum(
            a["fejl"] == "RUNNER_CLAIM_PREDICATE_INVALID"
            for raw in cachede_svar.values()
            for a in afvisninger(raw, omskrivninger=omskrivninger)
        )
        taellinger = {"antal_ukendte_praedikater": antal_ukendte}
        if stavevarianter is not None:
            taellinger["antal_omskrevne_praedikater"] = sum(omskrivninger.values())
        return {"valg": valg, "koersel": koersel, "model": binding["modeller"][koersel],
                "udfald": udfald[koersel], "alle_udfald": dict(alle_udfald), "svar_sha256": svar_sha,
                "stop": stop, "stop_predicate": stop_predicate, "taellinger": taellinger,
                # Det valgte svars afviste claims, også når ALLE blev afvist (stopreglen læser dem).
                "afviste": afviste_pr_koersel.get(koersel, [])}

    def strukturel_stop(koersel: str, u) -> tuple[str, str] | None:
        if tilstand is None:
            return None
        return stopgrund(rec, list(u.claims), afviste_pr_koersel[koersel], rolle_map,
                          frasorter_ukendt_praedikat=frasorter_ukendt_praedikat)

    for koersel in ("terra-1", "terra-2"):
        for nummer in range(1, TERRA_MAKS_FORSOEG + 1):
            u = koer(koersel)
            grund = strukturel_stop(koersel, u)
            if grund:
                return resultat(None, koersel, f"STOP_{grund[0]}", grund[1])
            if stop_reason(u.error_kind):
                return resultat(None, koersel, stop_reason(u.error_kind))
            if u.status in ("green", "delvis"):
                break
            if u.error_kind in TERRA_GENKOER_ERROR_KINDS and nummer < TERRA_MAKS_FORSOEG:
                continue
            return resultat(None, koersel, f"STOP_TERRA_{(u.error_kind or 'UNKNOWN').upper()}")
    valg = vaelg(indhold(udfald["terra-1"]), indhold(udfald["terra-2"]))
    if valg == "foerste":
        return resultat("foerste", "terra-1")
    u = koer("sol")
    grund = strukturel_stop("sol", u)
    if grund:
        return resultat("sol", "sol", f"STOP_{grund[0]}", grund[1])
    if stop_reason(u.error_kind):
        return resultat("sol", "sol", stop_reason(u.error_kind))
    if u.status not in ("green", "delvis"):
        return resultat("sol", "sol", f"STOP_SOL_{(u.error_kind or 'UNKNOWN').upper()}")
    return resultat("sol", "sol")


def runner_output_post(rec: Mapping[str, Any], ident: Mapping[str, Any], valgt: dict) -> dict:
    """Ét `runner_output`-element til afgørelsespakken: hvilken model og regel gav svaret."""
    grundlag = {"record_key": rec["record_key"], "record_input_sha256": ident["record_input_sha256"],
                "clause_set_sha256": ident["clause_set_sha256"], "prompt_sha256": ident["prompt_sha256"],
                "profile_id": ident["profile_id"], "profile_version": ident["profile_version"],
                "valgregel": VALGREGEL}
    return {"noegle": {"record_key": rec["record_key"]}, "model": valgt["model"], "valgregel": VALGREGEL,
            "valg": valgt["valg"], "forslag": [dict(c) for c in valgt["udfald"].claims],
            "svar_sha256": valgt["svar_sha256"],
            **valgt["taellinger"],
            "input_sha256": afgoerelsespakke.input_sha256("runner_output", grundlag)}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--approved-sha256", required=True,
                    help="manifest-hashen fra projektejerens GO")
    ap.add_argument("--runner-input", required=True)
    ap.add_argument("--ledger", required=True)
    ap.add_argument("--bundle", required=True)
    ap.add_argument("--cache-dir", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--judgement-sheet", required=True)
    ap.add_argument("--valgregel", choices=[VALGREGEL],
                    help="kør hver post efter valgreglen; skal være den, manifestet binder")
    ap.add_argument("--forslagsprofil", help="writerprofilen for forslag (rollekortet); kræves med --valgregel")
    ap.add_argument("--writer-profile", dest="writer_profile",
                    help="kildeevidens-writerprofilen (JSON i references/reimport-profiles), som en v2-ledger er "
                         "bygget efter; årstalsreglen hentes derfra")
    args = ap.parse_args()

    manifest = json.loads(Path(args.manifest).read_text(encoding="utf-8"))
    if manifest.get("manifest_sha256") != args.approved_sha256:
        print("MANIFEST_NOT_APPROVED — hashen er ikke den, der blev givet GO til.")
        return 1

    runner_input_doc = json.loads(Path(args.runner_input).read_text(encoding="utf-8"))
    runner_input = runner_input_doc["records"]
    ledger = load_ledger(json.loads(Path(args.ledger).read_text(encoding="utf-8")))
    if hashlib.sha256(Path(args.ledger).read_bytes()).hexdigest() != manifest["eligibility_ledger_sha256"]:
        print("LEDGER_DRIFT — ledgeren er ikke den, manifestet blev godkendt med.")
        return 1

    profil = evidence_extract.load_profile(manifest["profile_id"])
    # Ledgerens politik skal høre til profilens udgave (trin 6c-1): ellers kunne en 2018-20-ledger
    # godkende 1939-poster efter 2018-20's regler.
    try:
        kontroller_ledger(ledger, profil["edition"], args.writer_profile)
    except EligibilityError as exc:
        print(f"{exc} — ledgerens politik hører ikke til profilens udgave.")
        return 1
    if profil["version"] != manifest["profile_version"]:
        print("PROFILE_DRIFT — profilversionen er ændret siden GO.")
        return 1
    prompt = evidence_extract.resolve_prompt(profil["prompt_file"], profil["prompt_sha256"])
    if profil["prompt_sha256"] != manifest["prompt_sha256"]:
        print("PROMPT_DRIFT — prompten er ændret siden GO. Beviset nulstilles.")
        return 1

    skema_sti = Path(__file__).resolve().parents[1] / "references" / "evidence-claims-1.0.json"
    skema_tekst = skema_sti.read_text(encoding="utf-8")
    # Den godkendte kontrakt genvalideres FØR første kald (4.5-review, fund 3).
    try:
        codex_version = evidence_runner.codex_cli_version()
    except evidence_runner.RunnerError as exc:
        print(f"{exc} — Codex-versionen kan ikke aflæses. Intet sendes.")
        return 1
    fejl = check_contract(manifest, schema_text=skema_tekst,
                          runner_contract_version=evidence_runner.RUNNER_CONTRACT_VERSION,
                          code_sha256=runner_code_sha256(), codex_cli_version=codex_version)
    if fejl:
        print(f"{fejl} — kørselsmiljøet er ikke det, der blev givet GO til. Intet sendes.")
        return 1
    # Fund F1 (final-review): kilde og snapshot krydstjekkes FØR call-dir og ethvert kald. En record med
    # samme nøgle og tekst i en anden kilde har samme input-hash; kun kilde-id'et skiller den ene kildes
    # privatlivsafgørelse fra den andens. Historiske manifester (kontrakt <= 1.3, uden source_id) er
    # allerede stoppet af RUNNER_CONTRACT_DRIFT ovenfor og beholder den opførsel.
    if evidence_runner.contract_at_least(manifest["runner_contract_version"], (1, 4)):
        kilder = (runner_input_doc.get("source_id"), ledger.get("source_id"), manifest.get("source_id"))
        if not all(type(k) is int and k > 0 for k in kilder) or len(set(kilder)) != 1:
            print("RUN_SOURCE_MISMATCH — runner-input, ledger og manifest er ikke fra samme kilde. Intet sendes.")
            return 1
        if ledger.get("restore_identity") != manifest.get("restore_identity") \
                or not isinstance(manifest.get("restore_identity"), str):
            print("RUN_RESTORE_IDENTITY_MISMATCH — ledgeren er ikke fra manifestets snapshot. Intet sendes.")
            return 1
    # Valgreglen er en del af GO-grundlaget: flag og manifest skal være enige, og rollekortet skal
    # komme fra netop den forslagsprofil, manifestet binder. Alt afgøres FØR første kald.
    binding = manifest.get("valgregel")
    rolle_map, tilstand, stavevarianter = None, None, None
    if args.valgregel is None and binding is not None:
        print(f"VALGREGEL_DRIFT — manifestet binder {binding.get('regel')}, men kørslen er uden --valgregel. "
              "Intet sendes.")
        return 1
    if args.valgregel is not None:
        if binding is None:
            print("VALGREGEL_UNBOUND — manifestet binder ingen valgregel. Intet sendes.")
            return 1
        if binding.get("regel") != args.valgregel:
            print("VALGREGEL_DRIFT — --valgregel er ikke manifestets. Intet sendes.")
            return 1
        if not args.forslagsprofil:
            print("VALGREGEL_FORSLAGSPROFIL_MISSING — valgreglen kræver --forslagsprofil. Intet sendes.")
            return 1
        forslagsprofil = json.loads(Path(args.forslagsprofil).read_text(encoding="utf-8"))
        forventet_binding = valgregel_binding(args.valgregel, profil, forslagsprofil)
        if forventet_binding["forslagsprofil_sha256"] != binding.get("forslagsprofil_sha256"):
            print("FORSLAGSPROFIL_DRIFT — forslagsprofilen er ikke den, manifestet binder. Intet sendes.")
            return 1
        if binding.get("modeller") != forventet_binding["modeller"] or manifest["model"] != profil["model_id"]:
            print("VALGREGEL_MODEL_DRIFT — manifestets modeller afviger fra ekstraktionsprofilen. Intet sendes.")
            return 1
        rolle_map = forslagsprofil["persona_role_map"]
        try:
            tilstand, stavevarianter = laes_afvisningsregel(forslagsprofil)
        except ValueError as exc:
            print(f"{exc} — Intet sendes.")
            return 1
    elif args.forslagsprofil:
        print("FORSLAGSPROFIL_UDEN_VALGREGEL — --forslagsprofil bruges kun med --valgregel. Intet sendes.")
        return 1

    frasorter_ukendt_praedikat = tilstand in FRASORTER_UKENDTE_TILSTANDE
    taellefelter = ["antal_ukendte_praedikater"]
    if stavevarianter is not None:
        taellefelter.append("antal_omskrevne_praedikater")
    skema = json.loads(skema_tekst)
    cache = ResponseCache(args.cache_dir)
    home = os.path.expanduser("~")
    repo = Path(__file__).resolve().parents[4]

    bundter = bundles_of(manifest)
    if args.bundle not in bundter:
        print(f"BUNDLE_UNKNOWN {args.bundle} — manifestet har {sorted(bundter)}")
        return 1
    keys = bundter[args.bundle]
    print(f"== {args.bundle}: {len(keys)} records ==\n")

    resultater, ark, runner_output = [], [], []
    stoppet = None
    for key in keys:
        # CLI'en kan opdatere sig selv midt i et bundt; versionen tjekkes før HVERT kald.
        try:
            nu = evidence_runner.codex_cli_version()
        except evidence_runner.RunnerError as exc:
            print(f"{exc} før {key} — stopper. Intet mere sendes.")
            stoppet = "RUNNER_CODEX_VERSION_UNKNOWN"
            break
        if nu != manifest["codex_cli_version"]:
            print(f"CODEX_VERSION_DRIFT før {key} — stopper. Intet mere sendes.")
            stoppet = "CODEX_VERSION_DRIFT"
            break
        rec = runner_input[key]
        ident = {
            "profile_id": manifest["profile_id"], "profile_version": manifest["profile_version"],
            "model": manifest["model"], "prompt_sha256": manifest["prompt_sha256"],
            # record_key er MED i cache-identiteten: 591 records har kun 588 unikke
            # helposthashes, så tre par ville ellers dele cachepost (#147, fund 2
            # ved reviewet af plan 4.4).
            "record_key": key,
            "record_input_sha256": canonical_record_input(rec),
            # Klausulsættet (kontrakt 1.2, review 35 P4): en omsegmenteret post må
            # ikke ramme et svar, der citerer den gamle opdeling.
            "clause_set_sha256": evidence_runner.canonical_clause_set(rec),
            "claims_schema_sha256": manifest["claims_schema_sha256"],
            "runner_contract_version": manifest["runner_contract_version"],
        }
        try:
            # Før call-dir: klausulerne skal ligge i den godkendte helpost (4.5-kodereview, fund 1).
            evidence_runner.check_clauses_within_post(rec)
        except evidence_runner.EligibilityError as exc:
            print(f"{exc} — stopper. Intet mere sendes.")
            return 1
        try:
            # Eligibility FØR call-dir: en record, der ikke må sendes, får ingen call-dir med sin tekst,
            # ingen gate-kørsel og ingen tekst i bedømmelsesarket (run_record_guarded's løfte). Udfaldet
            # er det samme synlige `not_eligible`, som run_record_guarded giver; den tjekker igen nedenfor.
            evidence_runner.check_eligibility(ledger, key, canonical_record_input(rec),
                                              text=rec.get("post_verbatim_text"))
        except evidence_runner.EligibilityError:
            resultat = {
                "record_key": key, "status": "failed", "error_kind": "not_eligible",
                "antal_klausuler": len(rec["clauses"]), "antal_claims": 0, "praedikater": [],
                "usage": {}, "afviste": [], "fra_cache": False,
            }
            if binding is not None:
                resultat.update(dict.fromkeys(taellefelter, 0))
            resultater.append(resultat)
            print(f"  {key:10} failed  not_eligible — sendes ikke")
            ark.append({"record_key": key, "udfald": "not_eligible", "klausuler": [], "claims": []})
            continue
        with prepare_call_dir(rec, skema) as call_dir:
            profil_sti = call_dir / "gate.sb"
            profil_sti.write_text(build_gate_profile(call_dir=str(call_dir), home=home),
                                  encoding="utf-8")
            # Adgangstesten umiddelbart før kaldet — ikke tidligere på dagen.
            import subprocess
            gate = subprocess.run(
                [str(Path(__file__).resolve().parent / "sandbox" / "gate-access-test.sh"),
                 str(profil_sti), str(call_dir), str(repo)],
                capture_output=True, text=True, cwd=str(call_dir))
            if gate.returncode != 0:
                print(f"GATE_FAILED før {key} — stopper. Intet mere sendes.")
                return 1

            afsendt = rec   # prompten bindes til PRÆCIS det objekt, guarden ser

            def kald(model):
                """Run-funktionen for ét kald med `model` (valgreglen kører op til tre pr. post)."""
                def gated_run(argv, *, cwd=None, timeout=900):
                    if binding is not None:
                        # Op til tre kald pr. post: versionen tjekkes før HVERT kald, ikke kun pr. post.
                        try:
                            nu_kald = evidence_runner.codex_cli_version()
                        except evidence_runner.RunnerError:
                            raise KaldStop("RUNNER_CODEX_VERSION_UNKNOWN")
                        if nu_kald != manifest["codex_cli_version"]:
                            raise KaldStop("CODEX_VERSION_DRIFT")
                    fuld = build_gated_argv(
                        profile_path=str(profil_sti), model=model,
                        call_dir=str(call_dir), schema_path=str(call_dir / "schema.json"),
                        prompt=prompt + "\n\n## Posten\n\n" + json.dumps(
                            {"record_key": afsendt["record_key"],
                             "persona_id": afsendt["persona_id"],
                             "clauses": [{"ordinal": c["ordinal"], "verbatim_text": c["verbatim_text"]}
                                         for c in afsendt["clauses"]]},
                            ensure_ascii=False, indent=2))
                    return evidence_runner.run_codex(fuld, cwd=str(call_dir), timeout=timeout)
                return gated_run

            valgt = None
            if binding is None:
                udfald = run_record_guarded(rec, ledger=ledger, ident=ident,
                                            cache=cache, run=kald(manifest["model"]))
            else:
                try:
                    valgt = koer_valgregel(rec, ledger=ledger, ident=ident, cache_dir=args.cache_dir,
                                           kald=kald, binding=binding, rolle_map=rolle_map, tilstand=tilstand,
                                           stavevarianter=stavevarianter)
                except KaldStop as exc:
                    print(f"{exc.kode} før et kald for {key} — stopper. Intet mere sendes.")
                    stoppet = exc.kode
                    break
                udfald = valgt["udfald"]

        praedikater = sorted({c["predicate"] for c in udfald.claims})
        if valgt is None:
            usage = dict(udfald.usage or {})
        else:
            # Budgettet: alle kørsler for posten tæller, ikke kun den valgte.
            usage = {}
            for u in valgt["alle_udfald"].values():
                for felt, tal in (u.usage or {}).items():
                    if isinstance(tal, int):
                        usage[felt] = usage.get(felt, 0) + tal
        resultat = {
            "record_key": key, "status": udfald.status, "error_kind": udfald.error_kind,
            "antal_klausuler": len(rec["clauses"]), "antal_claims": len(udfald.claims),
            "praedikater": praedikater, "usage": usage,
            "afviste": [r["fejl"] for r in udfald.rejected],
            "fra_cache": udfald.from_cache,
        }
        if valgt is not None:
            resultat.update({"valgregel": VALGREGEL, "valg": valgt["valg"], "model": valgt["model"],
                             "svar_sha256": valgt["svar_sha256"],
                             **valgt["taellinger"]})
        resultater.append(resultat)
        print(f"  {key:10} {udfald.status:7} klausuler={len(rec['clauses']):2} "
              f"claims={len(udfald.claims):2}  {','.join(praedikater[:4])}")
        if valgt is not None:
            s = valgt["svar_sha256"]
            print(f"             valg={valgt['valg'] or '-'} model={valgt['model']} "
                  f"terra-1={s['terra-1'] or '-'} terra-2={s['terra-2'] or '-'} sol={s['sol'] or '-'}")
            print("             " + " ".join(f"{felt}={resultat[felt]}" for felt in taellefelter))
        if usage:
            print(f"             forbrug: {usage.get('input_tokens', 0)} ind / "
                  f"{usage.get('output_tokens', 0)} ud / "
                  f"{usage.get('reasoning_output_tokens', 0)} reasoning")

        if valgt is not None and valgt["stop"]:
            stoppet = valgt["stop"]
            predikat = (f" predicate={valgt['stop_predicate']}"
                        if valgt["stop_predicate"] is not None else "")
            print(f"{stoppet} ved {key}{predikat} — bundtet stopper. Intet mere sendes.")
        elif stop_reason(udfald.error_kind):
            stoppet = stop_reason(udfald.error_kind)
            print(f"{stoppet} ved {key} — bundtet stopper. Intet mere sendes.")
        elif valgt is not None:
            grund = stopgrund(rec, list(udfald.claims), valgt["afviste"], rolle_map,
                              frasorter_ukendt_praedikat=frasorter_ukendt_praedikat) \
                if tilstand is not None else None
            if grund:
                # Review focus 5: writeren ville afvise hele posten; driveren stopper med posten nævnt.
                # Gælder også et valgt svar, hvor alle claims blev afvist (failed/validation_failed).
                stoppet = f"STOP_{grund[0]}"
                print(f"{stoppet} ved {key} predicate={grund[1]} — bundtet stopper. Intet mere sendes.")
            elif udfald.status in ("green", "delvis"):
                runner_output.append(runner_output_post(rec, ident, valgt))

        # Bedømmelsesarket er det ENESTE sted, teksten står. 0600, uden for repoet.
        ark.append({
            "record_key": key,
            "klausuler": [{"ordinal": c["ordinal"], "tekst": c["verbatim_text"]}
                          for c in rec["clauses"]],
            "claims": [dict(c) for c in udfald.claims],
            "dom": {"praecision": None, "klausulbinding": None, "ordrethed": None},
            "forventede_udtraek": "UDFYLDES AF MENNESKET: hvilke udsagn i teksten burde "
                                  "have givet et claim? (grundlag for dækningsmålet)",
        })
        if stoppet:
            break

    # `delvis` TÆLLER MED: recorden har en valideret post, blot ikke alle claims.
    # Tabet står i regnskabet via antallet af afviste. Samme regel som batch_status —
    # den blev rettet dér, men ikke her, så bundt 2 meldte falsk PENDING.
    green = sum(1 for r in resultater if r["status"] in ("green", "delvis"))
    tokens = sum(r["usage"].get("input_tokens", 0) for r in resultater)
    delvise = sum(1 for r in resultater if r["status"] == "delvis")
    print(f"\n== {green}/{len(keys)} dækket ({delvise} delvis) · {sum(r['antal_claims'] for r in resultater)} claims "
          f"· {tokens:,} input-tokens ==")
    if green != len(keys):
        print("BATCH_PENDING — ikke alle records har en valideret post.")
    if stoppet:
        print(f"BUNDLE_STOPPED {stoppet}")

    udskrift = {"bundle": args.bundle, "manifest_sha256": manifest["manifest_sha256"],
                "resultater": resultater}
    if binding is not None:
        for felt in taellefelter:
            udskrift[felt] = sum(r[felt] for r in resultater)
        print("bundt i alt: " + " ".join(f"{felt}={udskrift[felt]}" for felt in taellefelter))
        # Til afgørelsespakkens runner_output (designvalg 3): model og regel pr. post med et svar.
        udskrift["valgregel"] = VALGREGEL
        udskrift["runner_output"] = runner_output
        foerste = sum(1 for r in resultater if r.get("valg") == "foerste")
        print(f"valgregel {VALGREGEL}: foerste={foerste} sol={sum(1 for r in resultater if r.get('valg') == 'sol')}")
    write_private_replace(Path(args.out), json.dumps(udskrift, ensure_ascii=False, indent=2))
    sheet = Path(args.judgement_sheet)
    write_private_replace(sheet, json.dumps(ark, ensure_ascii=False, indent=2))
    print(f"\nresultat:          {args.out}")
    print(f"bedømmelsesark:    {sheet}  (indeholder tekst — 0600, uden for repoet)")
    print(f"ark-sha256:        {sha256_text(sheet.read_text(encoding='utf-8'))}")
    return 0 if green == len(keys) and not stoppet else 1


if __name__ == "__main__":
    raise SystemExit(main())

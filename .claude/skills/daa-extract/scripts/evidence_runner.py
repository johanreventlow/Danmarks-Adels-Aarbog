#!/usr/bin/env python3
"""Model-runner for den fælles fortolkningskæde (#147 dagsværk 4.3a).

Modellen ser ÉN helpost ad gangen med dens klausuler og returnerer claims, der
citerer klausul-**ordinaler**.  Det er en anden kontrakt end
`evidence_extract.validate_output`, hvis strict bundle-vej kræver hele
renditionens tekst og rendition-absolutte offsets (spec §6.1).

Kun bundle-/offset-halvdelen er ny.  Vokabular og værdiformer genbruges fra 4.2's
`private.interpretation_predicate` gennem `evidence_extract`, så der ikke opstår et
parallelt prædikatsæt, der kan drive fra databasen.

Modulet kalder ikke selv Codex: kaldet ligger bag en injicerbar søm, så tests
aldrig starter en model.
"""
from __future__ import annotations

import hashlib
import re
import unicodedata
from collections import Counter
from typing import Any, Mapping, Sequence

from evidence_extract import ALLOWED_MODELS, PREDICATES, ExtractionError, predicate_kind, validate_claim_value


class RunnerError(ValueError):
    """Fejl i runnerens egen kontrakt.  Alle er fail-closed: batchen forbliver
    `pending`, og intet merges."""


#: Lukket nøglesæt.  Payloaden lagres permanent i `private.reimport_event`, så et
#: frit felt ville være en vej for kildetekst ind i en tabel, vi ikke rydder.
CLAIM_KEYS = {"clause_ordinals", "predicate", "value", "confidence", "source_persona_id"}
REQUIRED_CLAIM_KEYS = {"clause_ordinals", "predicate", "value", "confidence"}


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def normalize_ws(text: str) -> str:
    """Den ENE definition af »samme tekst« for ordrethed: NFC, blanktegn samlet.

    Linjeskift og dobbelte mellemrum er sats, ikke tekst.  Store/små bogstaver og
    tegnsætning er derimod en del af den ordrette form.  Afgørelsesarket
    (`decision_sheet_html`) importerer netop denne funktion, så runnerens afvisning
    og arkets ordret-mærke ikke kan drive fra hinanden.
    """
    return re.sub(r"\s+", " ", unicodedata.normalize("NFC", text)).strip()


#: Prædikat-formerne, hvis værdi SKAL stå ordret i en citeret klausul (review 35,
#: fund P10).  Kun datoer: promptens regel 3 og stopkriteriets nævner (»claims m.
#: ordret krav«).  Titler o.l. må skæres til (4.3b), og objekt-`raw` håndhæves
#: ikke — projektejerens valg 2026-09-26, fordi to omskrevne hændelser i 4.3b var
#: bedømt sande.  Udvid ikke uden en ny beslutning.
VERBATIM_VALUE_KINDS = {"date_raw"}


def canonical_record_input(export: Mapping[str, Any]) -> str:
    """Den ENE definition af en records input-identitet.

    Anden læser (4.3b-review, fund 3) fandt, at ledgeren og runneren hashede to
    forskellige ting: R-eksporten `string_agg(verbatim_text)` over observationer,
    Python en JSON-serialisering af hele record-objektet.  De kan aldrig matche, så
    kontrollen ville enten afvise alt eller blive omgået for at komme videre.

    Definitionen her er valgt, fordi BÅDE SQL og Python kan producere den bit for
    bit: helpostens ordrette tekst, intet andet.  Klausulerne er udskåret af netop
    den tekst, så ændrer den sig, er klausulerne også andre.
    """
    text = export.get("post_verbatim_text")
    if not isinstance(text, str) or not text:
        raise EligibilityError("RECORD_INPUT_TEXT_MISSING")
    return sha256_text(text)


def canonical_clause_set(export: Mapping[str, Any]) -> str:
    """Hash over klausulsættet: sorteret `(ordinal, sha256(tekst))` (review 35, P4).

    `canonical_record_input` binder kun helposten, men modellen citerer ordinaler.
    Klippes den samme helpost anderledes (P3/#189), peger et cachet svars ordinal 2
    på en anden klausul — derfor indgår klausulsættet i cache-nøglen.  Hashen
    beregnes af teksten, ikke af eksportens egen hash-kolonne (`_clause_index`
    efterprøver den undervejs).
    """
    index = _clause_index(export)
    pairs = [[ordinal, sha256_text(index[ordinal]["verbatim_text"])] for ordinal in sorted(index)]
    return sha256_text(json.dumps(pairs, separators=(",", ":")))


def check_clauses_within_post(export: Mapping[str, Any]) -> None:
    """Klausulerne skal være ordnede, ikke-overlappende udsnit af helposten.

    Ledgeren og manifestet binder kun helpostens tekst (`canonical_record_input`),
    men modellen ser klausulerne.  Uden dette tjek kunne tekst fra en anden — evt.
    udelukket — record rejse med som klausul under en eligible record (4.5-kodereview,
    fund 1).  Målt 2026-09-24: alle 591 records i 2018-20-inputtet opfylder det.
    """
    text = export.get("post_verbatim_text")
    clauses = export.get("clauses")
    if not isinstance(text, str) or not isinstance(clauses, Sequence) \
            or isinstance(clauses, (str, bytes)):
        raise EligibilityError(f"CLAUSE_OUTSIDE_POST record={export.get('record_key')}")
    pos = 0
    for clause in sorted(clauses, key=lambda c: c.get("ordinal", 0) if isinstance(c, Mapping) else 0):
        fragment = clause.get("verbatim_text") if isinstance(clause, Mapping) else None
        i = text.find(fragment, pos) if isinstance(fragment, str) and fragment else -1
        if i < 0:
            raise EligibilityError(f"CLAUSE_OUTSIDE_POST record={export.get('record_key')}")
        pos = i + len(fragment)


def _clause_index(export: Mapping[str, Any]) -> dict[int, Mapping[str, Any]]:
    """Ordinal → klausul, med hashen efterprøvet undervejs.

    Eksporten er vores eget artefakt, ikke modellens.  Skrider dens tekst fra sin
    egen hash, er grundlaget for hele valideringen væk — så det tjekkes her frem
    for at blive antaget.
    """
    clauses = export.get("clauses")
    if not isinstance(clauses, Sequence) or isinstance(clauses, (str, bytes)):
        raise RunnerError("RUNNER_EXPORT_INVALID")
    index: dict[int, Mapping[str, Any]] = {}
    for clause in clauses:
        if not isinstance(clause, Mapping):
            raise RunnerError("RUNNER_EXPORT_INVALID")
        ordinal, text = clause.get("ordinal"), clause.get("verbatim_text")
        if not isinstance(ordinal, int) or isinstance(ordinal, bool) or ordinal < 1:
            raise RunnerError("RUNNER_EXPORT_INVALID")
        if not isinstance(text, str) or ordinal in index:
            raise RunnerError("RUNNER_EXPORT_INVALID")
        if clause.get("verbatim_sha256") != sha256_text(text):
            raise RunnerError("RUNNER_EXPORT_HASH_MISMATCH")
        index[ordinal] = clause
    return index


def partition_record_claims(claims: Any, export: Mapping[str, Any], *,
                            stavevarianter: Mapping[str, str] | None = None,
                            omskrivninger: Counter[str] | None = None) -> tuple[list, list]:
    """Del claims i (gyldige, afviste) — ét ugyldigt claim fælder ikke resten.

    Projektejerens afgørelse 2026-09-12 efter bundt 1: modellen ramte værdiformen
    i 34 af 35 tilfælde, men ét objekt hvor der skulle stå en streng fældede hele
    posten og dens seks øvrige, korrekte claims.  Ved den fejlrate ville omtrent
    hver tredje rige post gå tabt — ikke fordi udtrækket var dårligt, men fordi ét
    felt havde forkert type.

    Det er lige så sikkert: et afvist claim lagres aldrig.  Forskellen er kun, hvor
    meget der reddes.  Posten markeres `delvis`, så tabet forbliver synligt.

    Afviste bærer deres fejltoken, så mønstre kan tælles frem for at forsvinde.
    Stavevarianter omskrives i en kopi før validering. En tæller kan følge
    omskrivningerne, også når claimet derefter afvises af en anden kontrol.

    Containeren skal være en liste (review 36, K2).  `null`, en streng eller et
    objekt kaster `RUNNER_CLAIMS_INVALID` i stedet for at blive til `([], [])` —
    ellers var `afviste and not gyldige` falsk, og posten blev cachet og meldt grøn
    uden fakta.  Den tomme liste er stadig gyldig: en post uden udtrækbare fakta er
    ikke en fejl.
    """
    if not isinstance(claims, list):
        raise RunnerError("RUNNER_CLAIMS_INVALID")
    gyldige, afviste = [], []
    for claim in claims:
        if stavevarianter and isinstance(claim, Mapping):
            predicate = claim.get("predicate")
            if isinstance(predicate, str) and predicate in stavevarianter:
                claim = dict(claim, predicate=stavevarianter[predicate])
                if omskrivninger is not None:
                    omskrivninger[predicate] += 1
        try:
            validate_record_claims([claim], export)
        except RunnerError as exc:
            afviste.append({"claim": claim, "fejl": str(exc)})
        else:
            gyldige.append(claim)
    return gyldige, afviste


def validate_record_claims(claims: Any, export: Mapping[str, Any]) -> None:
    """Validér modellens claims mod den record, den faktisk fik at se.

    Kaster ved FØRSTE ugyldige claim.  Brug `partition_record_claims`, når et
    enkelt dårligt claim ikke skal fælde de øvrige.

    En tom liste er gyldig: en record uden udtrækbare fakta er ikke en fejl.
    """
    if not isinstance(claims, Sequence) or isinstance(claims, (str, bytes)):
        raise RunnerError("RUNNER_CLAIMS_INVALID")
    index = _clause_index(export)
    persona_id = export.get("persona_id")

    for claim in claims:
        if not isinstance(claim, Mapping):
            raise RunnerError("RUNNER_CLAIM_INVALID")
        keys = set(claim)
        if not keys <= CLAIM_KEYS or not REQUIRED_CLAIM_KEYS <= keys:
            raise RunnerError("RUNNER_CLAIM_KEYS_INVALID")

        ordinals = claim["clause_ordinals"]
        if (not isinstance(ordinals, Sequence) or isinstance(ordinals, (str, bytes))
                or not ordinals):
            raise RunnerError("RUNNER_CLAIM_ORDINAL_REQUIRED")
        for ordinal in ordinals:
            if not isinstance(ordinal, int) or isinstance(ordinal, bool):
                raise RunnerError("RUNNER_CLAIM_ORDINAL_REQUIRED")
            if ordinal not in index:
                raise RunnerError("RUNNER_CLAIM_ORDINAL_UNKNOWN")

        predicate = claim["predicate"]
        if not isinstance(predicate, str):
            raise RunnerError("RUNNER_CLAIM_PREDICATE_INVALID")
        # Opslaget validerer prædikatet mod tabellen.  Udsagnsformen (`interpretation_kind`)
        # HENTES her og modtages aldrig fra modellen: den er ikke en nøgle i CLAIM_KEYS,
        # så et forsøg afvises allerede af nøglesættet ovenfor.  4.2's lære — formen blev
        # før gættet ud fra præfikset og kunne ikke skelne `event.marriage` fra
        # `relation.marriage`.
        try:
            predicate_kind(predicate)
        except ExtractionError as exc:
            raise RunnerError("RUNNER_CLAIM_PREDICATE_INVALID") from exc

        try:
            validate_claim_value(predicate, claim["value"])
        except ExtractionError as exc:
            raise RunnerError("RUNNER_CLAIM_VALUE_INVALID") from exc

        # Formen er gyldig; står værdien også i det, claimet citerer?  Klausulerne
        # sammenføjes i ordinalorden, så en værdi, der krydser en klausulgrænse,
        # ikke afvises.  Et tjek af formen alene lod en ISO-omregnet dato passere.
        if PREDICATES[predicate].get("value_kind") in VERBATIM_VALUE_KINDS:
            cited = " ".join(index[o]["verbatim_text"] for o in sorted(set(ordinals)))
            if normalize_ws(claim["value"]) not in normalize_ws(cited):
                raise RunnerError("RUNNER_CLAIM_VALUE_NOT_VERBATIM")

        confidence = claim["confidence"]
        if (not isinstance(confidence, (int, float)) or isinstance(confidence, bool)
                or not 0.0 <= float(confidence) <= 1.0):
            raise RunnerError("RUNNER_CLAIM_CONFIDENCE_INVALID")

        # Persona-reglen, spec §6.1 fund 3a: et person.*-claim må citere HVILKEN SOM
        # HELST klausul under den helpost, personaen har mention i.  Det er bevidst
        # bredere end `validate_output`'s "delmængde af personaens egne
        # mention-observationer" — klausullaget har ikke mentions pr. klausul.
        # Ret ikke dette tilbage uden at læse §6.1.
        # `source_persona_id` er ALTID en nøgle i svaret: structured outputs kræver,
        # at hvert felt står i `required`, så valgfriheden udtrykkes med null frem
        # for fravær (målt mod API'et 2026-09-12).  Et null er derfor legitimt for
        # ikke-person-claims — men ikke for person.*.
        if predicate.startswith("person."):
            claimed = claim.get("source_persona_id")
            if not isinstance(claimed, str) or not claimed.strip() or claimed != persona_id:
                raise RunnerError("RUNNER_CLAIM_PERSONA_REQUIRED")


# ===========================================================================
# Runneren, svar-cachen og fejltaksonomien (dagsværk 4.3a, Task 3)
# ===========================================================================

import contextlib
import json
import os
import shutil
import subprocess
import tempfile
from dataclasses import dataclass
from pathlib import Path

from private_io import write_private_replace

#: Bumpes, når runnerens egen kontrakt ændrer sig (argv, parsing, validering).
#: Indgår i cache-nøglen, så et gammelt råsvar ikke genbruges under nye regler.
#: 1.1 (2026-09-26): date_raw-værdier skal stå ordret i en citeret klausul.
#: 1.2 (2026-09-27): klausulsættet indgår i cache-nøglen (review 35, P4).
#: 1.3 (2026-09-28): et kald med værktøjsbrug fældes (`tool_use`, review 35, P1).  Et
#:     1.2-svar kan være skrevet af et kald, der kørte en kommando; strømmen gemmes
#:     ikke i cachen, så det kan ikke efterprøves og må ikke genbruges.
#: 1.4 (2026-11-01): kvotefejl uden `error.type` klassificeres på teksten; nye manifester
#:     binder `runner_code_sha256` og `source_id`.  Cache-nøglen er 1.3's.
RUNNER_CONTRACT_VERSION = "evidence-runner-1.4"

#: Modelpolitikken er frossen (decisions 2026-09-06, valg 1).

#: Spec §6.3.  Alle er fail-closed: batchen forbliver `pending`, intet merges.
ERROR_KINDS = {"quota_exhausted", "model_refusal", "schema_violation",
               "timeout", "validation_failed", "unknown",
               # Ikke en kørselsfejl: recorden måtte slet ikke sendes (§9.2).
               # Den står i taksonomien, så udelukkede records kan tælles frem for
               # at forsvinde ud af regnskabet.
               "not_eligible",
               # Review 35, P1: modellen har brugt et værktøj (kørt en kommando, rørt en
               # fil, søgt på nettet).  Et brud på grænsen, ikke et kvalitetsudfald.
               "tool_use"}

#: De eneste item-typer, et kald uden værktøjsbrug må rumme.  TILLADELSESLISTE:
#: en ny værktøjstype i en senere CLI-version skal fælde recorden, ikke glide igennem.
#: `error` er CLI'ens meddelelse om en fejl, ikke et værktøj; selve fejlen afgøres af
#: `turn.failed`.
ALLOWED_ITEM_TYPES = {"agent_message", "reasoning", "error"}

#: Spec §6.3 + anden læsers R7.  De to sidste felter er R7's tilføjelse: uden dem
#: kan et ændret outputskema eller en ændret runner genbruge et gammelt råsvar.
#: `record_key` er MED, selv om `record_input_sha256` afleder af teksten: to records
#: kan have identisk helposttekst.  Målt i 2018-20: 591 records, kun 588 unikke
#: teksthashes — TRE kollisioner i de faktiske data.  Uden nøglen ville to poster
#: dele cachepost, og et cachet svar kunne ikke henføres til den record, det
#: beskriver.  (Anden læsers fund 2 ved reviewet af plan 4.4.)
#:
#: `clause_set_sha256` (1.2, review 35 P4): modellen citerer klausul-ordinaler, så en
#: omsegmentering af samme helpost må ikke genbruge et svar, hvis ordinal 2 nu er en
#: anden klausul.
CACHE_KEY_FIELDS = ("profile_id", "profile_version", "model", "prompt_sha256",
                    "record_key", "record_input_sha256", "clause_set_sha256",
                    "claims_schema_sha256", "runner_contract_version")

#: Nøgleudledningen følger den kontrakt, identiteten bærer — ikke den aktuelle.  Så
#: kan 4.3b/4.5's caches stadig adresseres, som de blev skrevet, og en ukendt
#: kontrakt har ingen udledning frem for et gæt.
_PRE_CLAUSE_SET_FIELDS = tuple(f for f in CACHE_KEY_FIELDS if f != "clause_set_sha256")
CACHE_KEY_FIELDS_BY_CONTRACT = {
    "evidence-runner-1.0": _PRE_CLAUSE_SET_FIELDS,
    "evidence-runner-1.1": _PRE_CLAUSE_SET_FIELDS,
    "evidence-runner-1.2": CACHE_KEY_FIELDS,
    # 1.3 og 1.4 registreres eksplicit: konstanten flytter sig, 2018-20's 1.3-cache skal
    # stadig kunne adresseres. 1.4 ændrer ikke nøglen (kun kvoteklassifikation og binding).
    "evidence-runner-1.3": CACHE_KEY_FIELDS,
    "evidence-runner-1.4": CACHE_KEY_FIELDS,
}


def contract_at_least(version, minimum: tuple[int, int]) -> bool:
    """`evidence-runner-M.N` >= (M, N). Ukendt form er ikke >= noget."""
    m = re.fullmatch(r"evidence-runner-(\d+)\.(\d+)", version) if isinstance(version, str) else None
    return bool(m) and (int(m.group(1)), int(m.group(2))) >= minimum

#: Fejltyper aflæses af `turn.failed`'s `error.type`.  Ukendte former bliver
#: `unknown` — aldrig stiltiende accepteret.
_FAILURE_TYPES = {
    "usage_limit_reached": "quota_exhausted",
    "quota_exceeded": "quota_exhausted",
    "rate_limit_exceeded": "quota_exhausted",
    "refusal": "model_refusal",
    "content_filter": "model_refusal",
    "output_schema_violation": "schema_violation",
    "invalid_output": "schema_violation",
}


def build_argv(*, model: str, call_dir: str, schema_path: str, prompt: str) -> list[str]:
    """Argv for ét modelkald (spec §6.2 + afvigelse A).

    `--ignore-user-config` er afvigelse A: uden den injicerer CLI'en brugerens
    `~/.codex/AGENTS.md` i hvert kald, og den ligger uden for `prompt_sha256` —
    så et "reproducerbart" kald ville ikke være det.  Målt: 6.288 af 21.554
    input-tokens.

    Prompten sendes som det POSITIONELLE argument — dens indhold, ikke en sti.
    `-` ville betyde "læs prompten fra stdin", og stdin er lukket (`DEVNULL`),
    så kaldet ville få en tom prompt.  Kalderen læser filen og hasher de samme
    bytes til `prompt_sha256`, så hashen og det afsendte ikke kan divergere.
    """
    if model not in ALLOWED_MODELS:
        raise RunnerError("RUNNER_MODEL_NOT_ALLOWED")
    if not isinstance(prompt, str) or not prompt.strip():
        raise RunnerError("RUNNER_PROMPT_REQUIRED")
    return ["codex", "exec", "--model", model, "--sandbox", "read-only", "--ephemeral",
            "--ignore-rules", "--ignore-user-config", "--skip-git-repo-check",
            "-C", call_dir, "--json", "--output-schema", schema_path, prompt]


def _events(jsonl: str) -> list[dict]:
    parsed = []
    for line in jsonl.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue  # en ulæselig linje er ikke et regnskab; den ignoreres her
        if isinstance(event, dict):
            parsed.append(event)
    return parsed


#: Hændelsestyper på øverste niveau, som et kald uden værktøjsbrug kan rumme.
_KNOWN_EVENT_TYPES = {"thread.started", "turn.started", "turn.completed", "turn.failed",
                      "item.started", "item.updated", "item.completed", "error"}


def tool_items(jsonl: str) -> list[str]:
    """Item-typer i strømmen, som ikke er svar eller ræsonnement — i rækkefølge, unikke.

    Review 35, P1: beskyttelsen mod, at modellen læser uden for call-dir, hvilede på,
    at Codex' indre `--sandbox read-only` ikke kan starte inde i Seatbelt (rc=71) —
    en utilsigtet egenskab ved en selvopdaterende binær.  Dette tjek gør det til en
    regel: har modellen KØRT noget, er recorden fældet, uanset hvad den svarede.
    """
    fundne: list[str] = []

    def fund(navn: str) -> None:
        if navn not in fundne:
            fundne.append(navn)

    # Fail-closed på selve strømmen: en ulæselig linje eller en ukendt hændelsestype
    # kan være et afkortet eller nyt værktøjs-item (review af P1).
    for line in jsonl.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            fund("ulæselig_linje")
            continue
        if not isinstance(event, dict) or event.get("type") not in _KNOWN_EVENT_TYPES:
            fund("ukendt_hændelse")
    for event in _events(jsonl):
        if event.get("type") not in ("item.started", "item.updated", "item.completed"):
            continue
        item = event.get("item")
        item_type = item.get("type") if isinstance(item, Mapping) else None
        if item_type not in ALLOWED_ITEM_TYPES:
            fund(str(item_type))
    return fundne


#: Det eneste miljø, Codex får.  Barneprocessen arver ellers hele skallen — fx
#: GH_TOKEN og PG-variabler — og ingen Seatbelt-filregel dækker miljøvariabler.
_CODEX_ENV_KEYS = ("PATH", "HOME", "TMPDIR", "USER", "LANG")


def codex_env(environ: Mapping[str, str] | None = None) -> dict:
    source = os.environ if environ is None else environ
    return {k: source[k] for k in _CODEX_ENV_KEYS if k in source}


_CODEX_VERSION_RE = re.compile(r"codex-cli (\d+\.\d+\.\d+)")


def codex_cli_version(*, run=None) -> str:
    """Den installerede Codex-CLI's version, som den står i `codex --version`.

    Review 35, P1: CLI'en opdaterer sig selv (0.153.4 d. 11/9, 0.155.1 d. 25/9), og
    grænsens opførsel afhænger af den.  Versionen bindes derfor i manifestet, og en
    uventet form er en fejl — aldrig et gæt.
    """
    if run is None:
        def run(argv):
            return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True,
                                  text=True, timeout=30, env=codex_env()).stdout
    try:
        output = run(["codex", "--version"])
    except (OSError, subprocess.SubprocessError):
        raise RunnerError("RUNNER_CODEX_VERSION_UNKNOWN") from None
    match = _CODEX_VERSION_RE.fullmatch((output or "").strip())
    if match is None:
        raise RunnerError("RUNNER_CODEX_VERSION_UNKNOWN")
    return match.group(1)


def parse_usage(jsonl: str) -> dict:
    """Forbruget fra `turn.completed` (spec §6.4).

    Et manglende `usage` på en ellers vellykket tur er `unknown`, ikke nul: nul
    ville være en løgn i budgettet, og budgettet er hele grunden til 4.3a.
    """
    for event in _events(jsonl):
        if event.get("type") == "turn.completed":
            usage = event.get("usage")
            if isinstance(usage, dict) and usage:
                return usage
            raise RunnerError("RUNNER_USAGE_UNKNOWN")
    raise RunnerError("RUNNER_USAGE_UNKNOWN")


def classify_failure(jsonl: str, *, exit_code: int | None, timed_out: bool = False) -> str:
    """Fejltype efter spec §6.3.  Ukendt er en rigtig kategori, ikke en rest."""
    if timed_out:
        return "timeout"
    for event in _events(jsonl):
        if event.get("type") == "turn.failed":
            error = event.get("error")
            if isinstance(error, dict) and error.get("type") is not None:
                return _FAILURE_TYPES.get(error.get("type"), "unknown")
            # CLI'en udsender kvotefejl uden `error.type` (eller med en ren streng):
            # kun teksten bærer da årsagen.
            message = error if isinstance(error, str) else (
                error.get("message") if isinstance(error, dict) else None)
            if isinstance(message, str) and "usage limit" in message.lower():
                return "quota_exhausted"
            return "unknown"
    return "unknown"


class ResponseCache:
    """Per-record uforanderlig svar-cache (spec §6.3).

    Append-only: en eksisterende nøgle med afvigende værdi er en konflikt, ikke
    en overskrivning — ellers kunne en kørsel stille erstatte et svar, en tidligere
    validering byggede på.  Filer er `0600` i en `0700`-mappe (§9.1); `tempfile`-
    standarder og brugerens umask er ikke kontrakten.
    """

    def __init__(self, root):
        self.root = Path(root)
        self.root.mkdir(parents=True, exist_ok=True)
        os.chmod(self.root, 0o700)

    @staticmethod
    def key(ident: Mapping[str, Any]) -> str:
        fields = CACHE_KEY_FIELDS_BY_CONTRACT.get(ident.get("runner_contract_version"))
        if fields is None:
            raise RunnerError("RUNNER_CACHE_CONTRACT_UNKNOWN")
        missing = set(fields) - set(ident)
        if missing:
            raise RunnerError("RUNNER_CACHE_IDENT_INCOMPLETE")
        material = "\x1f".join(str(ident[field]) for field in fields)
        return hashlib.sha256(material.encode("utf-8")).hexdigest()

    def _path(self, ident: Mapping[str, Any]) -> Path:
        return self.root / f"{self.key(ident)}.json"

    def get(self, ident: Mapping[str, Any]) -> dict | None:
        path = self._path(ident)
        if not path.exists():
            return None
        return json.loads(path.read_text(encoding="utf-8"))

    def put(self, ident: Mapping[str, Any], *, raw: str, usage: Mapping[str, Any]) -> None:
        path = self._path(ident)
        entry = {"raw": raw, "usage": dict(usage)}
        if path.exists():
            if json.loads(path.read_text(encoding="utf-8")) != entry:
                raise RunnerError("RUNNER_CACHE_CONFLICT")
            return
        # 0600 fra starten og atomisk (review 36, K10): svaret skrives til en tempfil og
        # erstatter først det endelige navn, når det er helt skrevet.  En afbrudt kørsel
        # efterlader derfor aldrig en trunkeret cachefil, som `get` ikke kan læse, og som
        # ville spærre genkørslen.  Append-only-tjekket ovenfor står uændret foran.
        write_private_replace(path, json.dumps(entry, ensure_ascii=False, sort_keys=True))


@dataclass(frozen=True)
class RecordOutcome:
    record_key: str
    status: str                      # "green" | "failed"
    error_kind: str | None = None
    usage: Mapping[str, Any] | None = None
    claims: tuple = ()
    rejected: tuple = ()
    from_cache: bool = False

    def log_line(self) -> str:
        """Til logs: type og record-nøgle, ALDRIG tekst (spec §6.3).

        Hverken modellens svar, kildeteksten eller fejlbeskeder må herind — en
        logfil er ikke et sted, persondata skal kunne ende.
        """
        if self.status in ("green", "delvis"):
            afvist = f" afviste={len(self.rejected)}" if self.rejected else ""
            return (f"record={self.record_key} status={self.status}"
                    f" cached={str(self.from_cache).lower()}{afvist}")
        return f"record={self.record_key} status=failed kind={self.error_kind}"


def extract_last_message(jsonl: str) -> str:
    """Modellens sidste svar, hentet ud af selve hændelsesstrømmen.

    Svaret ligger i det SIDSTE `item.completed` med `type: agent_message`.  Der kan
    være flere: en tur kan begynde med "Jeg forsøger at læse filen…" og først
    derefter give svaret.  stderr er IKKE svaret — den bærer fx
    "Reading additional input from stdin...", som aldrig kan parses som JSON.
    """
    sidste = ""
    for event in _events(jsonl):
        if event.get("type") == "item.completed":
            item = event.get("item")
            if isinstance(item, Mapping) and item.get("type") == "agent_message":
                text = item.get("text")
                if isinstance(text, str):
                    sidste = text
    return sidste


def run_codex(argv: Sequence[str], *, cwd: str | None = None, timeout: int = 600):
    """Produktionssømmen: ét ikke-interaktivt Codex-kald med lukket stdin.

    Kaldet forventes at køre bag Seatbelt-gaten
    (`scripts/sandbox/runner-gate.sb.template`) med `cwd` sat til call-dir — se
    gatens hoved for hvorfor begge dele er nødvendige.

    Returnerer `(hændelsesstrøm, sidste besked)`.  Begge udledes af stdout;
    `--json` gør strømmen selvbærende, så der behøves ingen `-o`-fil — og dermed
    ét privat artefakt mindre at rydde op efter.
    """
    completed = subprocess.run(list(argv), cwd=cwd, stdin=subprocess.DEVNULL,
                               capture_output=True, text=True, timeout=timeout,
                               env=codex_env())
    return completed.stdout, extract_last_message(completed.stdout)


def svar_ugyldigt_efter_frasortering(gyldige, afviste, *, frasorter_ukendt_praedikat: bool) -> bool:
    """Et svar med kun afviste claims kan bruges tomt, hvis reglen tillader alle afvisningerne."""
    return bool(afviste) and not gyldige and (
        not frasorter_ukendt_praedikat
        or any(a["fejl"] != "RUNNER_CLAIM_PREDICATE_INVALID" for a in afviste)
    )


def run_record(export: Mapping[str, Any], *, ident: Mapping[str, Any], cache: ResponseCache,
               run=run_codex, argv: Sequence[str] | None = None, cwd: str | None = None,
               frasorter_ukendt_praedikat: bool = False,
               stavevarianter: Mapping[str, str] | None = None) -> RecordOutcome:
    """Kør én record gennem modellen, eller hent den fra cachen.

    Fail-closed hele vejen: et svar, der ikke kan valideres, cachelagres **ikke**
    og kan derfor ikke senere genbruges som grønt.
    """
    record_key = str(export.get("record_key", ""))

    # Klausulsættet i nøglen beregnes af kalderen; det skal være DETTE inputs sæt,
    # ellers kan et svar for en anden segmentering hentes eller gemmes (P4).  Samme
    # lære som eligibility-værnet: en hash, kalderen blot opgiver, beviser intet.
    if "clause_set_sha256" in CACHE_KEY_FIELDS_BY_CONTRACT.get(ident.get("runner_contract_version"), ()) \
            and ident.get("clause_set_sha256") != canonical_clause_set(export):
        raise RunnerError("RUNNER_CLAUSE_SET_DRIFT")

    hit = cache.get(ident)
    if hit is not None:
        # Cachen er data, ikke en garanti: den revalideres.  Fejler den, er udfaldet
        # et fail-closed resultat som alle andre steder — ikke en exception, der
        # ville vælte hele batchen i stedet for at markere én record.
        try:
            raa = json.loads(hit["raw"])["claims"]
        except (json.JSONDecodeError, KeyError, TypeError):
            return RecordOutcome(record_key, "failed", error_kind="validation_failed",
                                 usage=hit.get("usage"), from_cache=True)
        try:
            gyldige, afviste = partition_record_claims(raa, export, stavevarianter=stavevarianter)
        except RunnerError:
            # Ikke-liste-container (review 36, K2): også en gammel cachefil fældes.
            return RecordOutcome(record_key, "failed", error_kind="validation_failed",
                                 usage=hit.get("usage"), from_cache=True)
        if svar_ugyldigt_efter_frasortering(gyldige, afviste,
                                          frasorter_ukendt_praedikat=frasorter_ukendt_praedikat):
            return RecordOutcome(record_key, "failed", error_kind="validation_failed",
                                 usage=hit.get("usage"), from_cache=True)
        return RecordOutcome(record_key, "green" if not afviste else "delvis",
                             usage=hit["usage"], claims=tuple(gyldige),
                             rejected=tuple(afviste), from_cache=True)

    try:
        events, last_message = run(argv or [], cwd=cwd)
    except subprocess.TimeoutExpired:
        return RecordOutcome(record_key, "failed", error_kind="timeout")

    # En fejlet tur klassificeres som før (spec §6.6 stopper på `quota_exhausted`);
    # recorden er fældet og caches ikke, uanset værktøjsbrug.
    if any(event.get("type") == "turn.failed" for event in _events(events)):
        try:
            usage = parse_usage(events)
        except RunnerError:
            usage = None
        kind = classify_failure(events, exit_code=1)
        # Kvote bevarer sin type (§6.6's stop); ellers vinder værktøjsbruget, så bruddet
        # står i loggen og stopper bundtet (review af P1).
        if kind != "quota_exhausted" and tool_items(events):
            kind = "tool_use"
        return RecordOutcome(record_key, "failed", usage=usage, error_kind=kind)

    # Derefter værktøjsbrug, FØR svaret læses: et gyldigt svar redder ikke et kald, der
    # har kørt en kommando, og det må aldrig nå cachen (review 35, P1).
    if tool_items(events):
        try:
            usage = parse_usage(events)
        except RunnerError:
            usage = None
        return RecordOutcome(record_key, "failed", error_kind="tool_use", usage=usage)

    try:
        usage = parse_usage(events)
    except RunnerError:
        return RecordOutcome(record_key, "failed",
                             error_kind=classify_failure(events, exit_code=1))

    try:
        payload = json.loads(last_message)
        claims = payload["claims"]
    except (json.JSONDecodeError, KeyError, TypeError):
        # Forbruget er brugt, selv om svaret er ubrugeligt — og budgettet er hele
        # grunden til 4.3a, så tallet må ikke tabes her.
        return RecordOutcome(record_key, "failed", error_kind="schema_violation", usage=usage)

    try:
        gyldige, afviste = partition_record_claims(claims, export, stavevarianter=stavevarianter)
    except RunnerError:
        # En `claims`, der ikke er en liste, er et skemabrud på linje med en manglende
        # nøgle (review 36, K2) — og må aldrig nå cachen.
        return RecordOutcome(record_key, "failed", error_kind="schema_violation", usage=usage)
    if svar_ugyldigt_efter_frasortering(gyldige, afviste,
                                      frasorter_ukendt_praedikat=frasorter_ukendt_praedikat):
        return RecordOutcome(record_key, "failed", error_kind="validation_failed", usage=usage)

    # Cachen gemmer det RÅ svar; valideringen køres igen ved hvert opslag, så en
    # senere regelændring ikke stiltiende godkender noget, der blev afvist i dag.
    cache.put(ident, raw=last_message, usage=usage)
    return RecordOutcome(record_key, "green" if not afviste else "delvis",
                         usage=usage, claims=tuple(gyldige), rejected=tuple(afviste))


@contextlib.contextmanager
def prepare_call_dir(record_input: Mapping[str, Any], schema: Mapping[str, Any], *, root=None):
    """Kaldets egen mappe: præcis det, modellen skal se — og intet andet.

    Sammen med Seatbelt-gaten er dette afvigelse C's afhjælpning: mappen er den
    ENESTE læsbare del af brugerens data under kaldet, og gaten håndhæver det.
    Mappen ligger uden for repoet, er `0700`, og filerne oprettes `0600` med
    `O_EXCL` (§9.1) — aldrig via umask.

    Ryddes i `finally`, også ved kvotestop, timeout og exception: en efterladt
    mappe med kildetekst er et fund, ikke et restprodukt.
    """
    call_dir = Path(tempfile.mkdtemp(prefix="daa-evidence-", dir=root))
    os.chmod(call_dir, 0o700)
    try:
        for navn, indhold in (("record.json", record_input), ("schema.json", schema)):
            sti = call_dir / navn
            fd = os.open(sti, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                json.dump(indhold, handle, ensure_ascii=False, sort_keys=True)
        yield call_dir
    finally:
        shutil.rmtree(call_dir, ignore_errors=True)


def batch_status(record_states: Sequence[tuple[str, str]]) -> str:
    """En batch er kun `green`, når HVER record har en valideret post (spec §6.3).

    Delvis dækning er `pending` — også en tom batch, som ellers ville være
    "grøn" på et tomt grundlag.
    """
    if not record_states:
        return "pending"
    # `delvis` tæller med: recorden HAR en valideret post, blot ikke alle claims.
    # Tabet står i regnskabet via antallet af afviste claims.
    return "green" if all(state in ("green", "delvis") for _, state in record_states) else "pending"


# ===========================================================================
# Eligibility-ledgeren (dagsværk 4.3a, Task 5 — spec §9.1-9.2)
#
# Invariant 8 er projektets hårdeste: prosa om levende personer må aldrig sendes
# til en model.  Ledgeren er den ene af to mekanismer, der håndhæver det —
# Seatbelt-gaten er den anden.  De dækker hver sin halvdel:
#
#   ledgeren  styrer hvad vi SENDER
#   gaten     styrer hvad modellen selv kan HENTE
#
# GRUNDREGLEN ER, AT FRAVÆR IKKE ER TILLADELSE.  En record, der ikke står i
# ledgeren som eksplicit `eligible`, sendes ikke — heller ikke når ledgeren i
# øvrigt er gyldig.  En udelukkelsesliste, man kun tjekker for tilstedeværelse,
# beskytter intet: den siger, hvem der er forbudt, men ikke hvem der er godkendt.
# ===========================================================================

LEDGER_SCHEMA_VERSION = "evidence-eligibility-1.0"

#: Årsagerne pr. politik (ledgerens `policy_version`; trin 6c-1, spec §4.3, Codex fund 5).
#: Lukkede sæt: en ukendt politik eller en årsag uden for politikkens sæt betyder, at
#: ledgeren er skrevet af noget, denne kode ikke kender — og så er den ikke troværdig.
EXCLUSION_REASONS = {
    # §9.2's fire regler (2018-20).
    "exclusion-2018-20-v1": frozenset({
        "principal_living",           # 1. hovedpersonen er levende eller uafklaret
        "relative_living",            # 2. partner eller barn i samme family er levende
        "spouse_undated_marriage",    # 3. partner uden dødsdato, vielse >=1950 eller udateret
        "birth_year_text_filter",     # 4. teksten rummer "f." + fødselsår >=1950
    }),
    # Spec 6c-1 §4.3 (1939).
    "exclusion-1939-v1": frozenset({
        "no_published_persona",       # 1a. ingen entydig persona med published binding
        "principal_living",           # 1b. bindingspersonen levende/privat/staged (NULL tæller)
        "same_as_partner_living",     # 2. en samme_som-partner levende/privat
        "relative_living",            # 3. et andet family-medlem levende
        "text_year_ge_1915",          # 4. helposten rummer et årstal >=1915 (streng + OCR-tolerant)
    }),
    # 7b L1a Task 10: v1 + årstalsreglen. Records uden person (en ny slægt har endnu ingen personer)
    # og `slaegt_tekst` afgøres eksplicit af `eligibility_reasons_v2`, aldrig af en standardværdi.
    "exclusion-2018-20-v2": frozenset({
        "principal_living",
        "relative_living",
        "spouse_undated_marriage",
        "birth_year_text_filter",
        "tekstaar_over_doedsgraense",  # 5. teksten rummer et årstal over profilens dødsgrænse
    }),
}

#: Politik → den udgave (ekstraktionsprofilens `edition`), den gælder for.  En ledger må kun
#: bruges til en kørsel på sin egen udgave: 2018-20's regler frikender ikke 1939's poster.
POLICY_EDITION = {
    "exclusion-2018-20-v1": "2018-20",
    "exclusion-2018-20-v2": "2018-20",
    "exclusion-1939-v1": "1939",
}
assert set(POLICY_EDITION) == set(EXCLUSION_REASONS)

# ---- exclusion-2018-20-v2: den rene afgørelse (spejlet i export_model_eligibility_policy.R) ----------
#: Politikkens kanoniske årsagsrækkefølge. R-filen har samme vektor; paritetstesten sammenligner dem.
EXCLUSION_REASONS_V2_ORDER = ("principal_living", "relative_living", "spouse_undated_marriage",
                              "birth_year_text_filter", "tekstaar_over_doedsgraense")
assert set(EXCLUSION_REASONS_V2_ORDER) == EXCLUSION_REASONS["exclusion-2018-20-v2"]

#: Default for profilens dødsgrænse (spec: `relation_person_create`'s aldersregel).
DOEDSGRAENSE_DEFAULT = 1906
#: Recordarter, der må mangle person: kun disse kan frikendes uden en person at slå op på.
RECORD_KINDER_UDEN_PERSON = frozenset({"person_post", "slaegt_tekst"})
#: Importens rendition: en record uden person frikendes kun, hvis den er oprettet af den kørsel, der forankrede
#: den i denne rendition (`import_record`). En record, hvis person er slettet (GDPR), har også ingen person,
#: men er ikke importens egen og er udelukket.
IMPORT_RENDITION_KEY_V2 = "daa-2018-20-pdftotext-r2-7b"

#: Grænserne for en dødsgrænse (profildata). Strenge heltal i begge sprog.
DOEDSGRAENSE_MIN, DOEDSGRAENSE_MAX = 1000, 2100
#: En grænse over standarden (1906) er en bevidst afgørelse og kræver `begrundelse` og `afgjort`; uden dem må
#: grænsen højst være standarden. Ellers var en høj grænse (fx 2100) en skjult slå-fra-knap uden afgørelse.
DOEDSGRAENSE_UDEN_BEGRUNDELSE_MAX = DOEDSGRAENSE_DEFAULT

#: En begrundelse/afgørelse, der kun består af blanktegn, er tom. Samme eksplicitte tegnklasse som R-politikfilen
#: (ikke Pythons .strip(), ikke R's trimws): blanktegn, NBSP, nul-bredde-tegn, retningsmærker og BOM.
BLANK_TEKST_PATTERN = r"^[\t-\r\x1c-\x20\x85\xa0 ᠎ -‏ -  -⁤　﻿]*$"
_BLANK_TEKST = re.compile(BLANK_TEKST_PATTERN)


def _tekst_udfyldt(vaerdi: Any) -> bool:
    return isinstance(vaerdi, str) and not _BLANK_TEKST.match(vaerdi)

#: Årstalsregel (fail-closed, som 1939's): hvert vindue på fire tegn vurderes for sig, så et år, der er
#: indlejret i en længere cifferrække eller klistret til et bogstav/ciffer/ikke-ASCII-tegn, ikke kan skjule sig
#: (overlappende vinduer). Et vindue er et OCR-tolerant tal, hvis første tegn er 1, 2, l eller I og de næste tre
#: er cifre eller OCR-forvekslinger (l, I, O, o, S, B); det tæller kun som årstal til og med TEKSTAAR_AAR_MAX.
#: Eksplicitte ASCII-klasser, så Python (re) og R (PCRE) afgør præcis det samme.
TEKSTAAR_VINDUE_PATTERN = r"^[12lI][0-9OoSBlI]{3}$"
TEKSTAAR_AAR_MAX = 2199
TEKSTAAR_OCR_TABEL = {"l": "1", "I": "1", "O": "0", "o": "0", "S": "5", "B": "8"}
_TEKSTAAR_VINDUE = re.compile(TEKSTAAR_VINDUE_PATTERN)
_TEKSTAAR_OCR = str.maketrans(TEKSTAAR_OCR_TABEL)


def _check_graense(graense: Any) -> int:
    if isinstance(graense, bool) or not isinstance(graense, int) \
            or not DOEDSGRAENSE_MIN <= graense <= DOEDSGRAENSE_MAX:
        raise ValueError("doedsgraense skal være et heltal mellem 1000 og 2100")
    return graense


#: Sentinel: profilen har intet `tekstaar_regel`-objekt (JSON null er IKKE det samme og afvises).
REGEL_MANGLER = object()


def tekstaar_regel_tilstand(regel: Any = REGEL_MANGLER) -> dict[str, Any]:
    """Profilens `tekstaar_regel` (rendition_metadata) som reglens tilstand; ValueError for enhver anden form.

    Mangler objektet (REGEL_MANGLER), gælder grænsen 1906 og reglen er aktiv (fail-closed). Præcis tre former:
      * {"doedsgraense": <heltal 1000-1906>}  -> aktiv med den grænse;
      * {"doedsgraense": <heltal 1000-2100>, "begrundelse": <udfyldt tekst>, "afgjort": <udfyldt tekst>}
        -> aktiv med den grænse; en grænse over 1906 kræver denne form (bevidst afgørelse);
      * {"aktiv": false, "begrundelse": <udfyldt tekst>, "afgjort": <udfyldt tekst>}  -> slået fra, bevidst.
    Ukendte nøgler, en grænse der ikke er et heltal, grænse sammen med aktiv eller en begrundelse af blanktegn
    afvises. Spejlet i export_model_eligibility_policy.R (tekstaar_regel_tilstand); fixturen `regel_cases` deles
    af begge sprog. Tilstanden er {"aktiv": True, "doedsgraense": n} eller {"aktiv": False}.
    """
    if regel is REGEL_MANGLER:
        return {"aktiv": True, "doedsgraense": DOEDSGRAENSE_DEFAULT}
    if not isinstance(regel, dict):
        raise ValueError("tekstaar_regel skal være et objekt")
    noegler = set(regel)
    if noegler == {"doedsgraense"}:
        graense = _check_graense(regel["doedsgraense"])
        if graense > DOEDSGRAENSE_UDEN_BEGRUNDELSE_MAX:
            raise ValueError("en dødsgrænse over 1906 kræver begrundelse og afgjort")
        return {"aktiv": True, "doedsgraense": graense}
    afgoerelse = _tekst_udfyldt(regel.get("begrundelse")) and _tekst_udfyldt(regel.get("afgjort"))
    if noegler == {"doedsgraense", "begrundelse", "afgjort"} and afgoerelse:
        return {"aktiv": True, "doedsgraense": _check_graense(regel["doedsgraense"])}
    if noegler == {"aktiv", "begrundelse", "afgjort"} and regel["aktiv"] is False and afgoerelse:
        return {"aktiv": False}
    raise ValueError("tekstaar_regel har en ugyldig form")


def tekstaar_gaelder(regel: Mapping[str, Any], import_record: Any) -> tuple[bool, int]:
    """Gælder årstalsreglen for en record, og med hvilken grænse? `regel` er en tilstand fra
    `tekstaar_regel_tilstand`. En profil kan kun slå reglen fra for importens egne records (`import_record`
    præcis True); for alle andre gælder den med standardgrænsen, uanset profilen. Spejlet i R."""
    if regel["aktiv"]:
        return True, regel["doedsgraense"]
    if import_record is True:
        return False, DOEDSGRAENSE_DEFAULT
    return True, DOEDSGRAENSE_DEFAULT


def tekstaar_over_graense(text: Any, graense: Any = DOEDSGRAENSE_DEFAULT) -> bool:
    """Rummer teksten et årstal over dødsgrænsen?  Fail-closed delstrengssøgning (alle overlappende vinduer)."""
    graense = _check_graense(graense)
    if not isinstance(text, str):
        raise ValueError("tekst skal være en streng")
    for start in range(len(text) - 3):
        vindue = text[start:start + 4]
        if _TEKSTAAR_VINDUE.match(vindue) and graense < int(vindue.translate(_TEKSTAAR_OCR)) <= TEKSTAAR_AAR_MAX:
            return True
    return False


def eligibility_reasons_v2(facts: Any, graense: Any = DOEDSGRAENSE_DEFAULT, aar_regel_aktiv: Any = True) -> list[str]:
    """Udelukkelsesårsagerne for én record under `exclusion-2018-20-v2`; tom liste = eligible.

    `facts`: person_status ("linked" | "none"), record_kind, text, import_record og — for linked — de fire
    v1-regler.  Alt, der ikke er et eksplicit positivt svar, er en udelukkelse (fail-closed):
      * ingen eller tom tekst, eller en ukendt person_status → principal_living;
      * "none" (ingen person) frikendes kun for recordarter i RECORD_KINDER_UDEN_PERSON OG kun, når
        `import_record` er præcis True (recorden er importens egen; en record, hvis person er slettet, er det
        ikke);
      * "linked" frikender kun, når `principal_living` er eksplicit False (NULL er et hit), mens de
        øvrige v1-regler som i v1 kun udelukker ved eksplicit True;
      * et årstal over grænsen udelukker altid (tekstaar_over_doedsgraense).
    """
    if not isinstance(facts, dict):
        raise ValueError("facts skal være et objekt")
    graense = _check_graense(graense)
    if aar_regel_aktiv is not True and aar_regel_aktiv is not False:
        raise ValueError("aar_regel_aktiv skal være en bool")
    text = facts.get("text")
    har_tekst = isinstance(text, str) and text != ""
    status = facts.get("person_status")
    hit: set[str] = set()
    if not har_tekst:
        hit.add("principal_living")
    if status == "linked":
        if facts.get("principal_living") is not False:
            hit.add("principal_living")
    elif status == "none":
        kind = facts.get("record_kind")
        if not isinstance(kind, str) or kind not in RECORD_KINDER_UDEN_PERSON \
                or facts.get("import_record") is not True:
            hit.add("principal_living")
    else:
        hit.add("principal_living")
    for regel in ("relative_living", "spouse_undated_marriage", "birth_year_text_filter"):
        if facts.get(regel) is True:
            hit.add(regel)
    if aar_regel_aktiv and har_tekst and tekstaar_over_graense(text, graense):
        hit.add("tekstaar_over_doedsgraense")
    return [r for r in EXCLUSION_REASONS_V2_ORDER if r in hit]

_LEDGER_FIELDS = ("schema_version", "policy_version", "rules_script_sha256",
                  "source_id", "restore_identity", "records")


class EligibilityError(RunnerError):
    """Rejst når en record ikke må sendes — eller når ledgeren ikke kan stoles på.

    Arver fra `RunnerError`, så den fanges af de samme fail-closed veje, men har
    egen type, fordi den er et PERSONDATA-værn og ikke en almindelig kørselsfejl.
    """


def _ledger_regel(ledger: Mapping[str, Any]) -> dict[str, Any]:
    regel = ledger.get("tekstaar_regel")
    if isinstance(regel, Mapping) and set(regel) == {"aktiv"} and regel["aktiv"] is False:
        return {"aktiv": False}
    if isinstance(regel, Mapping) and set(regel) == {"aktiv", "doedsgraense"} and regel["aktiv"] is True:
        try:
            return {"aktiv": True, "doedsgraense": _check_graense(regel["doedsgraense"])}
        except ValueError:
            pass
    raise EligibilityError("LEDGER_INCOMPLETE")


def load_ledger(ledger: Mapping[str, Any]) -> dict:
    """Validér ledgerens skema og provenance (R3).

    Hashen over selve eksportresultatet er ikke nok: uden regelversion,
    script-hash og snapshot-identitet kan en gammel eller fejlimplementeret
    ledger være internt konsistent og alligevel forkert.  Og fordi *fravær*
    læses som tilladelse i den forkerte implementering, er netop det farligt.
    """
    if not isinstance(ledger, Mapping):
        raise EligibilityError("LEDGER_INCOMPLETE")
    for field in _LEDGER_FIELDS:
        if field not in ledger or ledger[field] in (None, ""):
            raise EligibilityError("LEDGER_INCOMPLETE")
    if ledger["schema_version"] != LEDGER_SCHEMA_VERSION:
        raise EligibilityError("LEDGER_SCHEMA_UNKNOWN")
    policy = ledger["policy_version"]
    if not isinstance(policy, str) or policy not in EXCLUSION_REASONS:
        raise EligibilityError("LEDGER_POLICY_UNKNOWN")
    allowed_reasons = EXCLUSION_REASONS[policy]
    if policy == "exclusion-2018-20-v2":
        # v2's årstalsregel er profildata; ledgeren gemmer reglens tilstand: {"aktiv": true, "doedsgraense": n}
        # eller {"aktiv": false}. Alt andet (mangler, ukendte nøgler, ugyldig grænse) kan ikke stoles på.
        _ledger_regel(ledger)
        # Reglerne bor i to filer (eksportscriptet og politikfilen): ledgeren binder politikfilens hash, og
        # optællingen af records uden person (importens egne), som eksporten har kontrolleret mod det forventede.
        pol = ledger.get("rules_policy_sha256")
        if not isinstance(pol, str) or not re.fullmatch(r"[0-9a-f]{64}", pol):
            raise EligibilityError("LEDGER_INCOMPLETE")
        antal = ledger.get("uden_person_antal")
        if isinstance(antal, bool) or not isinstance(antal, int) or antal < 0:
            raise EligibilityError("LEDGER_INCOMPLETE")
        # Én kilde til afgørelsen: writerprofilen. Ledgeren binder profilens id og sha256 (hash af writer_config),
        # og kørslen henter reglen fra netop den profil (check_ledger_edition).
        pid, psha = ledger.get("writer_profile_id"), ledger.get("writer_profile_sha256")
        if not isinstance(pid, str) or not pid.strip() or not isinstance(psha, str) \
                or not re.fullmatch(r"[0-9a-f]{64}", psha):
            raise EligibilityError("LEDGER_INCOMPLETE")

    records = ledger["records"]
    if not isinstance(records, Mapping):
        raise EligibilityError("LEDGER_INCOMPLETE")
    for record_key, row in records.items():
        if not isinstance(row, Mapping):
            raise EligibilityError("LEDGER_INCOMPLETE")
        status = row.get("status")
        if status not in ("eligible", "excluded"):
            raise EligibilityError("LEDGER_STATUS_INVALID")
        reasons = row.get("reasons")
        if not isinstance(reasons, Sequence) or isinstance(reasons, (str, bytes)):
            raise EligibilityError("LEDGER_REASON_REQUIRED")
        if status == "excluded" and not reasons:
            # En udelukkelse uden årsag kan ikke efterprøves af et menneske.
            raise EligibilityError("LEDGER_REASON_REQUIRED")
        if status == "eligible" and reasons:
            # Selvmodsigende række: ledgeren siger både ja og nej. Ingen af delene kan stoles på.
            raise EligibilityError("LEDGER_REASON_ON_ELIGIBLE")
        for reason in reasons:
            if not isinstance(reason, str) or reason not in allowed_reasons:
                raise EligibilityError("LEDGER_REASON_UNKNOWN")
        sha = row.get("record_input_sha256")
        if not isinstance(sha, str) or len(sha) != 64:
            raise EligibilityError("LEDGER_INCOMPLETE")
        if policy == "exclusion-2018-20-v2" and not isinstance(row.get("import_record"), bool):
            # Rækken skal sige, om recorden er importens egen: kun dér kan profilen slå årstalsreglen fra.
            raise EligibilityError("LEDGER_INCOMPLETE")
    return dict(ledger)


def load_writer_profile(path: Any) -> dict[str, Any]:
    """Indlæs writerprofilen (profilfilen i references/reimport-profiles) med samme validator og hash som
    databasen (profile_sha256 = hash af writer_config). Den ene kilde til årstalsreglen."""
    from reimport_profile import load_profile  # sen import: reimport_profile importerer selv herfra
    return load_profile(Path(path), allow_proposal=True)


def _writer_profil_regel(profil: Any, ledger: Mapping[str, Any]) -> tuple[dict[str, Any], Any]:
    """(Reglens tilstand, profilens udgave) fra netop den writerprofil, ledgeren binder. Afviser en anden profil (id eller sha256),
    en profil, hvis hash ikke svarer til dens writer_config, og en ugyldig regel (fail-closed)."""
    fejl = EligibilityError("LEDGER_WRITER_PROFIL_MISMATCH")
    if not isinstance(profil, Mapping) or not isinstance(profil.get("writer_config"), Mapping):
        raise fejl
    from reimport_profile import canonical_json_sha256
    try:
        egen_sha = canonical_json_sha256(profil["writer_config"])
    except (TypeError, ValueError):
        raise fejl from None
    if profil.get("profile_sha256") != egen_sha \
            or profil.get("profile_id") != ledger.get("writer_profile_id") \
            or egen_sha != ledger.get("writer_profile_sha256"):
        raise fejl
    metadata = profil["writer_config"].get("rendition_metadata")
    if not isinstance(metadata, Mapping):
        raise fejl
    try:
        return tekstaar_regel_tilstand(metadata.get("tekstaar_regel", REGEL_MANGLER)), metadata.get("edition")
    except ValueError:
        raise EligibilityError("LEDGER_TEKSTAAR_REGEL_MISMATCH") from None


def check_ledger_edition(ledger: Mapping[str, Any], edition: Any, writer_profile: Any = None) -> None:
    """Afvis en ledger, hvis politik ikke hører til kørslens udgave (profilens `edition`).

    Fail-closed: en ukendt eller manglende udgave matcher ingen politik.  For en v2-ledger kræves den writerprofil
    (`load_writer_profile`), ledgeren binder (id og sha256): reglen hentes fra netop den profil, profilens
    udgave skal være kørslens, og ledgerens gemte regeltilstand skal være lig profilens.  Uden profil, med en
    anden profil eller med en ugyldig regel afvises ledgeren.  En anden politik har ingen årstalsregel, og
    argumentet ignoreres.
    """
    validated = load_ledger(ledger)
    if POLICY_EDITION[validated["policy_version"]] != edition:
        raise EligibilityError("LEDGER_POLICY_EDITION_MISMATCH")
    if validated["policy_version"] == "exclusion-2018-20-v2":
        profil, profil_udgave = _writer_profil_regel(writer_profile, validated)
        if profil_udgave != edition:
            raise EligibilityError("LEDGER_WRITER_PROFIL_MISMATCH")
        if _ledger_regel(validated) != profil:
            raise EligibilityError("LEDGER_TEKSTAAR_REGEL_MISMATCH")


def kontroller_ledger(ledger: Mapping[str, Any], edition: Any, writer_profile_sti: str | None) -> None:
    """Ledgerens politik skal høre til udgaven, og for en v2-ledger skal reglen komme fra netop den writerprofil,
    ledgeren binder (id og sha256): profilfilen er den ene kilde til årstalsafgørelsen. Mangler eller kan profilen
    ikke læses, afvises v2-ledgeren (LEDGER_WRITER_PROFIL_MISMATCH); andre politikker ignorerer profilen."""
    profil = None
    if writer_profile_sti is not None:
        try:
            profil = load_writer_profile(writer_profile_sti)
        except ValueError:  # ProfileError
            profil = None
    check_ledger_edition(ledger, edition, profil)


def check_eligibility(ledger: Mapping[str, Any], record_key: str,
                      record_input_sha256: str, *, text: str | None = None) -> str:
    """Må denne record sendes til en model?  Kaster, hvis svaret ikke er et klart ja.

    Rækkefølgen er en del af værnet: ledgeren valideres, FØR nogen record slås op,
    så en utroværdig ledger ikke kan nå at godkende noget.

    `text` er den tekst, der faktisk sendes. Under en v2-ledger kontrollerer værnet selv årstalsreglen
    på den (forsvar i dybden mod en ledger, R har skrevet) og kræver, at teksten er givet.
    """
    validated = load_ledger(ledger)
    row = validated["records"].get(str(record_key))
    if row is None:
        # Fravær er ikke tilladelse.
        raise EligibilityError(f"RECORD_UNKNOWN record={record_key}")
    if row["status"] != "eligible":
        raise EligibilityError(
            f"RECORD_EXCLUDED record={record_key} reasons={','.join(row['reasons'])}")
    if row["record_input_sha256"] != record_input_sha256:
        # Ledgeren godkendte ét bestemt input; et andet er ikke dækket af den godkendelse.
        raise EligibilityError(f"RECORD_INPUT_DRIFT record={record_key}")
    if validated["policy_version"] == "exclusion-2018-20-v2":
        if not isinstance(text, str) or text == "":
            raise EligibilityError(f"RECORD_TEXT_UNAVAILABLE record={record_key}")
        # Profilen kan kun slå reglen fra for importens egne records; rækken bærer det (load_ledger kræver feltet).
        gaelder, graense = tekstaar_gaelder(_ledger_regel(validated), row["import_record"])
        if gaelder and tekstaar_over_graense(text, graense):
            raise EligibilityError(
                f"RECORD_EXCLUDED record={record_key} reasons=tekstaar_over_doedsgraense")
    return "eligible"


def run_record_guarded(export: Mapping[str, Any], *, ledger: Mapping[str, Any],
                       **kwargs) -> RecordOutcome:
    """`run_record` med eligibility-værnet foran.

    Preflighten kører FØR prompt, call-dir og subproces overhovedet bygges: en
    record, der ikke må sendes, efterlader intet spor på disken og starter aldrig
    Codex.  Et værn, der først spørger efter at have skrevet kildeteksten til en
    midlertidig mappe, har allerede fejlet.

    **Hashen beregnes HER af `export`** — den modtages ikke længere som argument.
    Anden læser (4.3b-review, fund 2) påviste hullet: da kalderen selv angav
    `record_input_sha256`, kunne den opgive en godkendt records nøgle og hash og
    derefter sende et andet indhold videre.  Værnet beviste altså ikke, at det
    guardede input var det afsendte.  Nu er de to pr. konstruktion det samme.

    Udelukkede records forsvinder ikke ud af regnskabet (§9.2): de får et synligt
    `not_eligible`-udfald med record-nøglen, så de kan tælles og ses i køen.
    """
    record_key = str(export.get("record_key", ""))
    try:
        check_eligibility(ledger, record_key, canonical_record_input(export),
                          text=export.get("post_verbatim_text"))
        check_clauses_within_post(export)
    except EligibilityError:
        return RecordOutcome(record_key, "failed", error_kind="not_eligible")
    return run_record(export, **kwargs)


def build_gate_profile(*, call_dir: str, home: str, extra_deny: Sequence[str] = ()) -> str:
    """Udfyld Seatbelt-skabelonen for ét kald.

    Skabelonen ligger i `sandbox/runner-gate.sb.template` og bærer selv
    begrundelserne.  Kort: hele hjemmemappen er lukket for læsning, og kun
    `~/.codex`, `~/.local` og call-dir er åbne.  `~/Library` er bevidst IKKE med —
    den var åben i et tidligere udkast, og `~/Library/Keychains` var læsbar med den.
    """
    template = (Path(__file__).resolve().parent / "sandbox" / "runner-gate.sb.template")
    profile = template.read_text(encoding="utf-8")
    # Seatbelt matcher den OPLØSTE sti: /var/folders og /tmp er symlinks til /private/…,
    # og en uopløst call-dir ville ikke blive genåbnet efter spærringen af dem.
    call_dir = os.path.realpath(call_dir)
    denies = "\n".join(f'(deny file-read* (subpath "{path}"))' for path in extra_deny)
    codex_dir = os.path.realpath(os.path.join(home, ".codex"))
    return (profile.replace("__CODEX_DIR__", codex_dir)
                   .replace("__HOME__", home)
                   .replace("__CALL_DIR__", call_dir)
                   .replace("__EXTRA_DENY__", denies))


def build_gated_argv(*, profile_path: str, **kwargs) -> list[str]:
    """`build_argv` pakket ind i Seatbelt-gaten.

    Det er DENNE form, der må bruges mod rigtige data: `codex exec --sandbox
    read-only` alene er ikke en læsegrænse (se profilens hoved).  Kaldet skal køre
    med call-dir som arbejdsmappe — ellers fejler det med »Operation not
    permitted«, fordi cwd selv er spærret.
    """
    return ["sandbox-exec", "-f", profile_path] + build_argv(**kwargs)

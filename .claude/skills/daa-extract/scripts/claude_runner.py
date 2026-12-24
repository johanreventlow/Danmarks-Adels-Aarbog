"""Claude som modelklient i evidenskørslen: `claude -p` oversat til den hændelsesform, `run_record` læser.

`evidence_runner.run_record` validerer, klassificerer og gemmer svar ens for alle modeller.  Den kalder
`run(argv, cwd=…)` og får `(hændelser, sidste besked)`.  Dette modul giver den en `run` for Claude, så intet i
evidence_runner ændres.

Isolationen er en regel, ikke en antagelse: strømmens første hændelse skal sige, at modellen kun har værktøjet
`StructuredOutput` (det, CLI'en selv afleverer svaret med), ingen MCP-servere, og den bestilte model og version.
Ellers er kaldet fejlet, uanset svaret.  Posten sendes på stdin og står aldrig i argumenterne.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import tempfile
from typing import Any, Mapping

from evidence_runner import RunnerError

ADAPTER_VERSION = "claude-adapter-1.0"
MODELLER = ("claude-sonnet-5-6", "claude-opus-5-6")
SVARVAERKTOEJ = "StructuredOutput"
#: Hele miljøet.  En API-nøgle i skallen må hverken ændre konto eller afregning.
_MILJOE = ("PATH", "HOME", "TMPDIR", "USER", "LANG")
#: CLI'en må ikke opdatere sig selv midt i en kørsel; versionen er en del af det godkendte manifest.
_FAST = {"CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_AUTOUPDATER": "1"}
#: Oplysende hændelser uden betydning for svaret.  Alt, der ikke er nævnt i dette modul, stopper kaldet.
_OPLYSENDE = frozenset({"rate_limit_event"})
_SYSTEM = frozenset({"init", "status", "thinking_tokens"})
#: CLI'ens besked til sin egen skærm.  Den må kun bære disse felter; alt andet er en ukendt hændelse.
_SKAERM = {"type": "system", "subtype": "ui_invalidate", "event": "ui.render"}
_SKAERM_FELTER = frozenset({*_SKAERM, "uuid", "session_id", "written_at"})
_KVOTE = re.compile(r"usage limit|rate.?limit|limit reached|quota", re.I)


def _cli(argv: list[str], run) -> str:
    try:
        r = run(argv, capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL, env=miljoe())
    except (OSError, subprocess.SubprocessError):
        raise RunnerError("RUNNER_CLAUDE_VERSION_UNKNOWN") from None
    m = re.match(r"(\d+\.\d+\.\d+)\b", r.stdout or "")
    if r.returncode or not m:
        raise RunnerError("RUNNER_CLAUDE_VERSION_UNKNOWN")
    return m[1]


def claude_cli_version(run=subprocess.run) -> str:
    return _cli(["claude", "--version"], run)


def svarskema(skema: Mapping[str, Any]) -> dict:
    """Skemaet uden de tre nøgler, CLI'en ikke skal have."""
    return {k: v for k, v in skema.items() if k not in ("$schema", "$id", "schema_version")}


def byg_argv(model: str, prompt: str, skema: Mapping[str, Any]) -> list[str]:
    if model not in MODELLER:
        raise RunnerError("RUNNER_CLAUDE_MODEL_UNKNOWN")
    return ["claude", "-p", "--model", model, "--tools", "", "--safe-mode", "--strict-mcp-config", "--setting-sources", "",
            "--no-session-persistence", "--disable-slash-commands", "--no-chrome", "--permission-prompts", "none",
            "--output-format", "stream-json", "--verbose", "--system-prompt", prompt,
            "--json-schema", json.dumps(svarskema(skema), ensure_ascii=False)]


def miljoe(environ: Mapping[str, str] | None = None) -> dict[str, str]:
    kilde = os.environ if environ is None else environ
    return {k: kilde[k] for k in _MILJOE if k in kilde} | _FAST


def _forbrug(usage: Any) -> dict[str, int]:
    u = usage if isinstance(usage, dict) else {}
    tal = lambda k: u[k] if isinstance(u.get(k), int) else 0  # noqa: E731
    return {"input_tokens": tal("input_tokens") + tal("cache_creation_input_tokens") + tal("cache_read_input_tokens"),
            "cached_input_tokens": tal("cache_read_input_tokens"), "output_tokens": tal("output_tokens")}


class _Brud(Exception):
    """Strømmen er ikke et isoleret kald med den bestilte model."""


def _init_ok(e: dict, model: str, cli_version: str) -> bool:
    return (e.get("tools") == [SVARVAERKTOEJ] and e.get("mcp_servers") == [] and e.get("model") == model
            and e.get("claude_code_version") == cli_version and not e.get("skills") and not e.get("slash_commands"))


def _skaermbesked(e: dict) -> bool:
    return e.keys() <= _SKAERM_FELTER and all(e.get(k) == v for k, v in _SKAERM.items())


def oversaet(stdout: str, *, model: str, cli_version: str) -> tuple[str, str]:
    """`claude -p`-strømmen som `(hændelser, sidste besked)` i Codex-form."""
    ud: list[dict] = []
    slut: dict | None = None
    startet = False
    fejl: str | None = None
    try:
        for linje in filter(str.strip, stdout.splitlines()):
            try:
                e = json.loads(linje)
            except json.JSONDecodeError:
                raise _Brud from None
            type_ = e.get("type") if isinstance(e, dict) else None
            if slut is not None:
                raise _Brud                              # intet må følge efter resultatet
            if type_ == "system":
                if _skaermbesked(e):
                    continue
                if e.get("subtype") not in _SYSTEM:
                    raise _Brud
                if e.get("subtype") == "init":
                    if startet or not _init_ok(e, model, cli_version):
                        raise _Brud
                    startet = True
                    ud += [{"type": "thread.started"}, {"type": "turn.started"}]
            elif type_ in _OPLYSENDE:
                continue
            elif not startet:
                raise _Brud
            elif type_ == "assistant":
                for blok in e["message"]["content"]:
                    if blok["type"] == "tool_use" and blok["name"] != SVARVAERKTOEJ:
                        ud.append({"type": "item.completed", "item": {"type": str(blok["name"])}})
                    elif blok["type"] in ("thinking", "redacted_thinking"):
                        ud.append({"type": "item.completed", "item": {"type": "reasoning"}})
                    elif blok["type"] in ("tool_use", "text"):
                        ud.append({"type": "item.completed", "item": {"type": "agent_message"}})
                    else:
                        raise _Brud
            elif type_ == "user":
                if any(b.get("type") != "tool_result" for b in e["message"]["content"]):
                    raise _Brud
            elif type_ == "result":
                slut = e
            else:
                raise _Brud
        if not startet or slut is None:
            raise _Brud
        svar = slut.get("structured_output")
        if slut.get("stop_reason") == "refusal":
            fejl = "refusal"
        elif slut.get("is_error") or slut.get("subtype") != "success":
            tekst = f"{slut.get('result') or ''} {slut.get('errors') or ''}"
            fejl = "usage_limit_reached" if slut.get("api_error_status") == 429 or _KVOTE.search(tekst) else \
                "output_schema_violation" if slut.get("subtype") == "error_max_structured_output_retries" else "claude_error"
        elif set(slut.get("modelUsage") or {}) != {model}:
            raise _Brud
        elif not isinstance(svar, dict):
            fejl = "output_schema_violation"
    except (_Brud, KeyError, TypeError, AttributeError):
        fejl, svar = "isolation_violation", None
    if slut is not None:
        ud.append({"type": "turn.completed", "usage": _forbrug(slut.get("usage"))})
    if fejl:
        # Kun koden: beskeden fra CLI'en kan gengive posten.
        ud.append({"type": "turn.failed", "error": {"type": fejl}})
        svar = None
    return "\n".join(json.dumps(e) for e in ud), json.dumps(svar, ensure_ascii=False) if svar is not None else ""


def lav_run(model: str, prompt: str, skema: Mapping[str, Any], post_tekst: str, *, cli_version: str,
            popen=subprocess.run, timeout: int = 300):
    """En `run(argv, cwd=None)` til `run_record`.  Argumenterne dannes her; kalderens bruges ikke."""
    argv = byg_argv(model, prompt, skema)

    def run(_argv=None, *, cwd=None):
        with tempfile.TemporaryDirectory(prefix="claude-kald-") as tom:
            r = popen(argv, input=post_tekst, cwd=tom, env=miljoe(), capture_output=True, text=True, timeout=timeout)
        return oversaet(r.stdout or "", model=model, cli_version=cli_version)
    return run


def post_tekst(rec: Mapping[str, Any]) -> str:
    """Det, modellen ser af posten: nøgle, persona og klausuler, intet andet."""
    return "## Posten\n\n" + json.dumps(
        {"record_key": rec["record_key"], "persona_id": rec["persona_id"],
         "clauses": [{"ordinal": c["ordinal"], "verbatim_text": c["verbatim_text"]} for c in rec["clauses"]]},
        ensure_ascii=False, indent=2)

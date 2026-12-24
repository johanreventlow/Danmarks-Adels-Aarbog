"""Tests for claude_runner.py.  Strømmen er optaget fra et rigtigt kald med en opdigtet post."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path
from types import SimpleNamespace

import pytest

import claude_runner as cr
import evidence_runner as er
from proev_claude_live import GRUNDPOST, SKEMA

MODEL, VERSION = "claude-sonnet-5-6", "2.1.357"
STROEM = [json.loads(l) for l in (Path(__file__).parent / "fixtures" / "claude-stroem-opdigtet.jsonl").read_text(encoding="utf-8").splitlines()]


def stroem(aendr=None):
    s = json.loads(json.dumps(STROEM))
    if aendr:
        aendr(s)
    return "\n".join(map(json.dumps, s))


def init(s):
    return s[0]


def slut(s):
    return s[-1]


def udfald(aendr=None, *, raa=None, version=VERSION):
    """Hele vejen: falsk proces -> oversaet -> den rigtige run_record."""
    sidst = {}

    def popen(argv, **k):
        sidst.update(argv=argv, **k)
        return SimpleNamespace(stdout=stroem(aendr) if raa is None else raa, stderr="Ole Prøve", returncode=0)
    run = cr.lav_run(MODEL, "PROMPT", SKEMA, cr.post_tekst(GRUNDPOST), cli_version=version, popen=popen)
    ident = {"profile_id": "p", "profile_version": "1", "model": MODEL, "prompt_sha256": "0", "record_key": GRUNDPOST["record_key"],
             "record_input_sha256": er.canonical_record_input(GRUNDPOST), "clause_set_sha256": er.canonical_clause_set(GRUNDPOST),
             "claims_schema_sha256": "0", "runner_contract_version": er.RUNNER_CONTRACT_VERSION}

    class Lager(dict):
        def get(self, _i):
            return None

        def put(self, i, **k):
            self["gemt"] = k
    lager = Lager()
    return er.run_record(GRUNDPOST, ident=ident, cache=lager, run=run), lager, sidst


def test_optaget_stroem_giver_groent_svar():
    u, lager, _ = udfald()
    assert (u.status, len(u.claims)) == ("green", 6) and "gemt" in lager
    assert u.usage["input_tokens"] == 2 + 808 + 7221


def _afvist(aendr=None, **k):
    u, lager, _ = udfald(aendr, **k)
    assert u.status == "failed" and "gemt" not in lager and u.claims == ()
    return u.error_kind


def test_fremmed_vaerktoej_bliver_tool_use():
    def f(s):
        s[1]["message"]["content"].insert(0, {"type": "tool_use", "name": "Bash", "input": {}})
    assert _afvist(f) == "tool_use"


@pytest.mark.parametrize("felt, vaerdi", [
    ("tools", ["StructuredOutput", "Bash"]), ("tools", []), ("mcp_servers", [{"name": "x"}]), ("model", "claude-opus-5-6"),
    ("claude_code_version", "2.1.358"), ("skills", ["x"]), ("slash_commands", ["x"])])
def test_init_uden_isolation_stopper(felt, vaerdi):
    assert _afvist(lambda s: init(s).update({felt: vaerdi})) == "unknown"
    ud, besked = cr.oversaet(stroem(lambda s: init(s).update({felt: vaerdi})), model=MODEL, cli_version=VERSION)
    assert "isolation_violation" in ud and besked == ""


def test_anden_model_i_modelusage_stopper():
    assert _afvist(lambda s: slut(s)["modelUsage"].update({"claude-haiku-5-5": {}})) == "unknown"
    assert _afvist(lambda s: slut(s).update(modelUsage={})) == "unknown"


def test_forkert_cli_version_stopper():
    assert _afvist(version="9.9.9") == "unknown"


@pytest.mark.parametrize("aendr", [
    lambda s: s.insert(1, {"type": "ny_haendelse"}), lambda s: s.insert(1, {"type": "system", "subtype": "hook_started"}),
    lambda s: s.pop(0), lambda s: s.pop(), lambda s: s.append(s[1]), lambda s: s.insert(1, s[0]),
    lambda s: s[1]["message"].update(content=[{"type": "ny_blok"}]), lambda s: s[1].pop("message")])
def test_ukendt_eller_ufuldstaendig_stroem_stopper(aendr):
    assert _afvist(aendr) == "unknown"


SKAERM = {"type": "system", "subtype": "ui_invalidate", "event": "ui.render", "uuid": "0", "session_id": "0", "written_at": "2026-01-01T00:00:00Z"}


@pytest.mark.parametrize("plads", [0, 1])
def test_skaermbesked_uden_indhold_springes_over(plads):
    u, lager, _ = udfald(lambda s: s.insert(plads, SKAERM))
    assert (u.status, len(u.claims)) == ("green", 6) and "gemt" in lager


@pytest.mark.parametrize("besked", [{**SKAERM, "event": "ui.input"}, {**SKAERM, "content": "x"}, {k: v for k, v in SKAERM.items() if k != "event"}])
def test_anden_skaermbesked_stopper(besked):
    _afvist(lambda s: s.insert(0, besked))


def test_skaermbesked_efter_resultatet_stopper():
    _afvist(lambda s: s.append(SKAERM))


def test_skaermbesked_erstatter_ikke_starten():
    _afvist(lambda s: s.__setitem__(0, SKAERM))


def test_ulaeselig_og_tom_stroem_stopper():
    assert _afvist(raa=stroem()[:-20]) == "unknown"
    assert _afvist(raa="") == "unknown"


def test_kvote_afvisning_og_manglende_svar():
    fejl = lambda **k: (lambda s: slut(s).update(is_error=True, structured_output=None, **k))  # noqa: E731
    assert _afvist(fejl(subtype="success", result="You've hit your usage limit")) == "quota_exhausted"
    assert _afvist(fejl(subtype="error_during_execution", api_error_status=429)) == "quota_exhausted"
    assert _afvist(fejl(subtype="error_max_structured_output_retries")) == "schema_violation"
    assert _afvist(fejl(subtype="error_during_execution")) == "unknown"
    assert _afvist(lambda s: slut(s).update(stop_reason="refusal")) == "model_refusal"
    assert _afvist(lambda s: slut(s).pop("structured_output")) == "schema_violation"


def test_posten_staar_ikke_i_argv_og_mappen_er_tom():
    _, _, k = udfald()
    assert "Prøve" not in " ".join(k["argv"]) and "Prøvegaard" in k["input"]
    assert not Path(k["cwd"]).exists() and "claude-kald-" in k["cwd"]


def test_miljoe_er_lukket(monkeypatch):
    for n in ("ANTHROPIC_API_KEY", "PGPASSWORD", "GH_TOKEN"):
        monkeypatch.setenv(n, "x")
    monkeypatch.setenv("LANG", "da_DK.UTF-8")
    _, _, k = udfald()
    fast = {"CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC", "DISABLE_AUTOUPDATER"}                       # ingen opdatering midt i en kørsel
    assert set(k["env"]) <= {"PATH", "HOME", "TMPDIR", "USER", "LANG"} | fast and k["env"]["LANG"] == "da_DK.UTF-8"
    assert {k["env"][n] for n in fast} == {"1"}


def test_argv_er_de_proevede():
    a = cr.byg_argv(MODEL, "PROMPT", SKEMA)
    assert a[a.index("--tools") + 1] == "" and a[a.index("--setting-sources") + 1] == ""
    assert {"--safe-mode", "--strict-mcp-config", "--no-session-persistence", "--disable-slash-commands"} <= set(a)
    assert not {"$schema", "$id", "schema_version"} & set(json.loads(a[a.index("--json-schema") + 1]))


def test_ukendt_model_afvises():
    with pytest.raises(er.RunnerError, match="^RUNNER_CLAUDE_MODEL_UNKNOWN$"):
        cr.byg_argv("claude-haiku-5-5", "PROMPT", SKEMA)


def test_cli_version():
    svar = lambda ud, kode=0: (lambda *a, **k: SimpleNamespace(stdout=ud, returncode=kode))  # noqa: E731
    assert cr.claude_cli_version(svar("2.1.357 (Claude Code)\n")) == "2.1.357"
    for daarlig in (svar("ukendt"), svar("2.1.357", 1)):
        with pytest.raises(er.RunnerError, match="^RUNNER_CLAUDE_VERSION_UNKNOWN$"):
            cr.claude_cli_version(daarlig)

    def mangler(*a, **k):
        raise FileNotFoundError("claude")
    with pytest.raises(er.RunnerError, match="^RUNNER_CLAUDE_VERSION_UNKNOWN$"):
        cr.claude_cli_version(mangler)


def test_timeout_og_stderr_naar_ikke_ud():
    def popen(argv, **k):
        raise subprocess.TimeoutExpired("claude", 1)
    run = cr.lav_run(MODEL, "PROMPT", SKEMA, "x", cli_version=VERSION, popen=popen)
    u = er.run_record(GRUNDPOST, ident={"runner_contract_version": "x"}, cache=SimpleNamespace(get=lambda i: None), run=run)
    assert u.error_kind == "timeout"
    ud, _ = cr.oversaet(stroem(lambda s: slut(s).update(is_error=True, result="Ole Prøve")), model=MODEL, cli_version=VERSION)
    assert "Prøve" not in ud

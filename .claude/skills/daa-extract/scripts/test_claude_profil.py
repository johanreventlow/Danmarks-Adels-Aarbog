"""Tests for claude_profil.py og den klassiske prompt."""
from __future__ import annotations

import json
import re

import pytest

import claude_profil as cp
import evidence_extract
from evidence_extract import REFERENCES

ID = "daa-1948-klassisk-v1"


def fil(tmp_path, **over):
    d = json.loads(cp.PROFILER.read_text(encoding="utf-8"))
    d["profiles"][ID].update(over)
    p = tmp_path / "p.json"
    p.write_text(json.dumps(d), encoding="utf-8")
    return p


def test_profil_indlaeses():
    p = cp.load_profile(ID)
    assert (p["profile_id"], p["model_id"], p["escalation_model_id"]) == (ID, "claude-sonnet-5-6", "claude-opus-5-6")


def test_prompt_sha_bindes(tmp_path):
    with pytest.raises(evidence_extract.ExtractionError, match="EXTRACTION_PROMPT_FILE_DRIFT"):
        cp.load_profile(ID, fil(tmp_path, prompt_sha256="0" * 64))


@pytest.mark.parametrize("over, kode", [
    ({"model_id": "gpt-5.6-terra"}, "CLAUDE_PROFIL_MODEL"), ({"model_id": "claude-opus-5-6"}, "CLAUDE_PROFIL_MODEL"),
    ({"leverandoer": "openai"}, "CLAUDE_PROFIL_LEVERANDOER"), ({"ekstra": "x"}, "CLAUDE_PROFIL_FELTER"),
    ({"version": ""}, "CLAUDE_PROFIL_FELTER")])
def test_ugyldig_profil_afvises(tmp_path, over, kode):
    with pytest.raises(cp.ClaudeProfilFejl, match=f"^{kode}$"):
        cp.load_profile(ID, fil(tmp_path, **over))


def test_klausulregler_foelger_profilen(tmp_path):
    assert cp.klausulregler(cp.load_profile(ID))["version"] == "clause-rules-klassisk-v1"
    assert cp.klausulregler(cp.load_profile("daa-1929-klassisk-v1"))["version"] == "clause-rules-klassisk-1929-v1"
    for navn in ("findes-ikke.json", "../references/klausulregler-klassisk.json"):
        with pytest.raises(cp.ClaudeProfilFejl, match="^CLAUDE_PROFIL_KLAUSULREGLER$"):
            cp.klausulregler(cp.load_profile(ID, fil(tmp_path, klausulregler=navn)))
    with pytest.raises(evidence_extract.ExtractionError):
        cp.klausulregler(cp.load_profile(ID, fil(tmp_path, klausulregler="interpretation-predicates.json")))


def test_ukendt_profil_afvises():
    with pytest.raises(cp.ClaudeProfilFejl, match="^CLAUDE_PROFIL_UKENDT$"):
        cp.load_profile("daa-1939-v1")


def test_prompt_naevner_kun_kendte_praedikater():
    tekst = (REFERENCES / cp.load_profile(ID)["prompt_file"]).read_text(encoding="utf-8")
    raa = json.loads((REFERENCES / "interpretation-predicates.json").read_text(encoding="utf-8"))
    kendte = set(re.findall(r"[a-z]+\.[a-z_]+", json.dumps(raa)))
    naevnte = set(re.findall(r"`((?:person|event|relation|mention|reference|lineage|genealogy)\.[a-z_]+)`", tekst))
    assert naevnte and naevnte <= kendte


def test_prompten_er_1_2_0_plus_ét_afsnit():
    ny = (REFERENCES / "evidence-extract-prompt-1.3.0-klassisk.md").read_text(encoding="utf-8")
    gammel = (REFERENCES / "evidence-extract-prompt-1.2.0.md").read_text(encoding="utf-8")
    uden = re.sub(r"## Den ældre sprogform\n.*?(?=## Poster uden persona)", "", ny, flags=re.S)
    assert uden.split("-->", 1)[1] == gammel.split("-->", 1)[1]

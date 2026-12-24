"""Ekstraktionsprofiler til Claude (`references/extraction-profiles-claude.json`).

De ligger i deres egen fil, fordi `extraction-profiles.json` er en del af Codex-kørslens låste kode: en ny linje dér ville
gøre alle godkendte manifester ugyldige.
"""
from __future__ import annotations

import json
from pathlib import Path

import evidence_extract
from claude_runner import MODELLER

PROFILER = Path(__file__).resolve().parents[1] / "references" / "extraction-profiles-claude.json"
_FELTER = frozenset({"edition", "version", "leverandoer", "model_id", "escalation_model_id", "prompt_version", "prompt_file",
                     "prompt_sha256", "layout", "record_identity"})
_KLASSISKE_KLAUSULREGLER = "klausulregler-klassisk.json"


class ClaudeProfilFejl(ValueError):
    pass


def load_profile(profile_id: str, path: Path = PROFILER) -> dict:
    """Profilen med `profile_id`.  Prompten efterprøves her, så en ændret prompt stopper før manifestet."""
    alle = json.loads(path.read_text(encoding="utf-8"))["profiles"]
    if profile_id not in alle:
        raise ClaudeProfilFejl("CLAUDE_PROFIL_UKENDT")
    profil = alle[profile_id]
    if set(profil) - {"klausulregler"} != _FELTER or not all(isinstance(v, str) and v for v in profil.values()):
        raise ClaudeProfilFejl("CLAUDE_PROFIL_FELTER")
    if profil["leverandoer"] != "anthropic":
        raise ClaudeProfilFejl("CLAUDE_PROFIL_LEVERANDOER")
    if not {profil["model_id"], profil["escalation_model_id"]} <= set(MODELLER) or profil["model_id"] == profil["escalation_model_id"]:
        raise ClaudeProfilFejl("CLAUDE_PROFIL_MODEL")
    evidence_extract.resolve_prompt(profil["prompt_file"], profil["prompt_sha256"])
    return {"profile_id": profile_id, **profil}


def klausulregler(profil: dict) -> dict:
    """Sætningsreglerne for profilens udgave: filen i profilens valgfrie felt `klausulregler`, ellers den klassiske.

    Udtræk og import skal bruge samme regler; ellers passer svarenes klausulnumre ikke."""
    navn = profil.get("klausulregler", _KLASSISKE_KLAUSULREGLER)
    if Path(navn).name != navn or not (PROFILER.parent / navn).is_file():
        raise ClaudeProfilFejl("CLAUDE_PROFIL_KLAUSULREGLER")
    regler = json.loads((PROFILER.parent / navn).read_text(encoding="utf-8")).get("clause_rules")
    evidence_extract.validate_clause_rules(regler)
    return regler

#!/usr/bin/env python3
"""Manuel prøve af Claude-klienten på opdigtede poster.  Koster rigtige kald; kører ikke i CI.

  proev_claude_live.py MODEL [--optag fil.jsonl]     én post, hele vejen gennem run_record
  proev_claude_live.py MODEL --regler [--gange 2]    én post pr. regel i den klassiske prompt

Teksterne står i filen.  Scriptet tager ingen kildefiler, så det kan ikke komme til at sende bogtekst.
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import claude_profil
import claude_runner as cr
import evidence_extract
import evidence_runner as er

REFS = Path(__file__).resolve().parents[1] / "references"
SKEMA = json.loads((REFS / "evidence-claims-1.0.json").read_text(encoding="utf-8"))


def lav_post(noegle: str, *klausuler: str) -> dict:
    ks = [{"ordinal": i, "verbatim_text": t, "verbatim_sha256": er.sha256_text(t)} for i, t in enumerate(klausuler, 1)]
    return {"record_key": noegle, "persona_id": f"persona-{noegle}", "post_verbatim_text": " ".join(klausuler), "clauses": ks}


GRUNDPOST = lav_post("PX-A.1.0-1", "Ole Prøve til Prøvegaard, f. 1640.", "1670 g. m. Else Fiktiv.", "† 1699.")


def _claims(u, praedikat: str) -> list[tuple[str, float]]:
    return [(c["value"] if isinstance(c["value"], str) else c["value"]["raw"], c["confidence"]) for c in u.claims
            if c["predicate"] == praedikat]


def _v(u, praedikat: str) -> list[str]:
    return [v for v, _ in _claims(u, praedikat)]


#: Én post pr. regel i afsnittet »Den ældre sprogform« og det, svaret skal opfylde.
REGLER = [
    (lav_post("PX-R.1.0-1", "Ole Prøve til Prøvegaard.", "1603 g. m. Inger Digt."),
     lambda u: any("1603" in v and "Inger Digt" in v for v in _v(u, "event.marriage")) and not _v(u, "person.birth")),
    (lav_post("PX-R.1.0-2", "Ole Prøve, f. 1670 i Prøveby.", "g. sst. 1701 m. Inger Digt."),
     lambda u: any("sst." in v for v in _v(u, "event.marriage")) and not any("Prøveby" in v for v in _v(u, "event.marriage"))),
    (lav_post("PX-R.1.0-3", "Ole Prøve, g. 1° 1603 m. Inger Digt;", "2° 1611 Birte Eksempel."),
     lambda u: len(_v(u, "event.marriage")) == 2 and {"Inger Digt", "Birte Eksempel"} <= set(_v(u, "relation.marriage"))),
    (lav_post("PX-R.1.0-4", "Ole Prøve, Obrist til Hest, f. 1670 i Kiøbenhavn."),
     lambda u: any("Obrist" in v for p in ("person.rank", "person.military_service", "person.title", "person.office") for v in _v(u, p))
     and not any("Oberst" in json.dumps(dict(c), ensure_ascii=False) for c in u.claims)),
    (lav_post("PX-R.1.0-5", "Ole Prøve, f. 1581?", "g. m. Inger Digt?"),
     lambda u: all(k and all("?" in v and s <= 0.5 for v, s in k) for k in (_claims(u, "person.birth"), _claims(u, "relation.marriage")))),
    (lav_post("PX-R.1.0-6", "Ole Prøve (1521) til Prøvegaard."),
     lambda u: any("1521" in v for v in _v(u, "person.floruit")) and not _v(u, "person.birth") and not _v(u, "person.death")),
    (lav_post("PX-R.1.0-7", "Ole Prøve, f. 1579 † 1650;", "g. 1603 m. Inger Digt (F.: Per Digt og Ane Eksempel), f. 1583 † 1641."),
     lambda u: _v(u, "relation.parent") == [] and _v(u, "person.birth") == ["f. 1579"] and _v(u, "person.death") == ["† 1650"]),
    (lav_post("PX-R.1.0-8", "Ole Prøve † 1640;", "g. 1603 m. Inger Digt (g. 2° 1646 m. Ib Fiktiv)."),
     lambda u: len(_v(u, "event.marriage")) == 1 and _v(u, "relation.marriage") == ["Inger Digt"]),
]


def koer(post: dict, model: str, prompt: str, version: str, *, optag: Path | None = None) -> er.RecordOutcome:
    ident = {"profile_id": "proeve", "profile_version": "1", "model": model, "prompt_sha256": er.sha256_text(prompt),
             "record_key": post["record_key"], "record_input_sha256": er.canonical_record_input(post),
             "clause_set_sha256": er.canonical_clause_set(post), "claims_schema_sha256": er.sha256_text(json.dumps(SKEMA)),
             "runner_contract_version": er.RUNNER_CONTRACT_VERSION}

    def popen(*a, **k):
        r = subprocess.run(*a, **k)
        if optag:
            optag.write_text(r.stdout, encoding="utf-8")
        return r
    with tempfile.TemporaryDirectory() as lager:
        return er.run_record(post, ident=ident, cache=er.ResponseCache(lager),
                             run=cr.lav_run(model, prompt, SKEMA, cr.post_tekst(post), cli_version=version, popen=popen))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("model", choices=cr.MODELLER)
    ap.add_argument("--optag", type=Path)
    ap.add_argument("--regler", action="store_true")
    ap.add_argument("--gange", type=int, default=1)
    ap.add_argument("--vis", action="store_true", help="vis svaret for de regler, der fejler (opdigtet tekst)")
    a = ap.parse_args()
    version = cr.claude_cli_version()
    if a.regler:
        profil = claude_profil.load_profile("daa-1948-klassisk-v1")
        prompt = evidence_extract.resolve_prompt(profil["prompt_file"], profil["prompt_sha256"])
        ok = 0
        with ThreadPoolExecutor(4) as pulje:
            opgaver = [(n, i, pulje.submit(koer, post, a.model, prompt, version))
                       for n in range(1, a.gange + 1) for i, (post, _) in enumerate(REGLER, 1)]
            for n, i, f in opgaver:
                u = f.result()
                bestaaet = u.status == "green" and REGLER[i - 1][1](u)
                ok += bestaaet
                print(f"kørsel {n} regel {i}: {'ok' if bestaaet else 'FEJL'} {u.status} {u.error_kind or ''}")
                if a.vis and not bestaaet:
                    print("   ", [(c["predicate"], c["value"], c["confidence"]) for c in u.claims], [dict(x)["fejl"] for x in u.rejected])
        print(f"{ok}/{len(opgaver)}")
        return 0 if ok == len(opgaver) else 1
    prompt = (REFS / "evidence-extract-prompt-1.2.0.md").read_text(encoding="utf-8")
    u = koer(GRUNDPOST, a.model, prompt, version, optag=a.optag)
    print(a.model, version, u.status, u.error_kind, len(u.claims), dict(u.usage or {}))
    return 0 if u.status == "green" else 1


if __name__ == "__main__":
    sys.exit(main())

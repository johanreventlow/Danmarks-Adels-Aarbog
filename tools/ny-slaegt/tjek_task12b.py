#!/usr/bin/env python3
"""Kør fase 1 for tre slægter to gange på lokale arbejdsfiler og sammenlign alle bytes."""
from __future__ import annotations

import argparse
from collections import Counter
import json
import re
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
DAA_EXTRACT = ROOT / ".claude" / "skills" / "daa-extract"
PROFILES = DAA_EXTRACT / "references" / "reimport-profiles"
PROFILE_FILES = {
    "struktur": "ny-slaegt-struktur-*-v1.json",
    "kilde": "daa-2018-20-r2*source-evidence-v1.json",
    "klausul": "daa-2018-20-r2*clause-evidence-v1.json",
    "persona": "daa-2018-20-r2-persona-v1.json",
    "header": "daa-2018-20-r2-header-v1.json",
    "placering": "daa-2018-20-r2-placement-v1.json",
    "forslag": "daa-2018-20-r2*interpretation-proposal-v2.json",
}
ANTAL = {"structure_create": 3, "source_evidence": 104, "clause_evidence": 104,
         "record_persona_create": 101, "header_evidence": 44, "record_placement": 93}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rendition", required=True, type=Path)
    parser.add_argument("--slaegt-tekster", required=True, type=Path)
    parser.add_argument("--stamtavle-sider", required=True)
    args = parser.parse_args()
    command = [sys.executable, str(DAA_EXTRACT / "scripts" / "prepare_import_chain.py"),
               "--rendition", str(args.rendition), "--slaegt-tekster", str(args.slaegt_tekster),
               "--stamtavle-sider", args.stamtavle_sider, "--import-key", "task-12b",
               "--import-id", "00000000-0000-4000-8000-000000000011"]
    for role, pattern in PROFILE_FILES.items():
        for path in sorted(PROFILES.glob(pattern)):
            command.extend((f"--{role}-profil", str(path)))

    temp_parent = Path(tempfile.gettempdir()).resolve()
    if temp_parent == ROOT or ROOT in temp_parent.parents:
        print("FORBEREDELSE_TEMP_I_REPO", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(dir=temp_parent) as temp:
        result = []
        batches = []
        for run in ("a", "b"):
            output = Path(temp) / run
            process = subprocess.run([*command, "--ud-mappe", str(output)], capture_output=True)
            if process.returncode:
                error = process.stderr.strip()
                code = error.decode("ascii") if re.fullmatch(rb"[A-Z0-9_]+", error) else "FORBEREDELSE_FEJL"
                print(code, file=sys.stderr)
                return 2
            result.append(process.stdout)
            batches.append({f.relative_to(output): f.read_bytes() for f in output.rglob("*") if f.is_file()})
        if batches[0] != batches[1] or result[0] != result[1]:
            print("FORBEREDELSE_BYTES_AFVIGER", file=sys.stderr)
            return 2
        if json.loads(result[0])["antal"] != ANTAL:
            print("FORBEREDELSE_TAELLING_AFVIGER", file=sys.stderr)
            return 2
        elements = json.loads(batches[0][Path("preview.json")])["elementer"]
        keys = {e["noegle"]["record_key"]: e["grundlag"]["category"]
                for e in elements if e["dependency_class"] == "source_evidence"}
        uden_nummer = {key for key in keys if key.startswith("record-")}
        placeringer = {e["noegle"]["record_key"] for e in elements if e["dependency_class"] == "record_placement"}
        if (Counter(keys.values()) != {"person_post": 101, "slaegt_tekst": 3}
                or len(uden_nummer) != 8 or uden_nummer & placeringer):
            print("FORBEREDELSE_RECORD_DAEKNING_AFVIGER", file=sys.stderr)
            return 2
        sys.stdout.buffer.writelines(result)
    return 0


if __name__ == "__main__":
    sys.exit(main())

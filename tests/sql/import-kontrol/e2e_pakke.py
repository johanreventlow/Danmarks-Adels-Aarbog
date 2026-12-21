#!/usr/bin/env python3
"""Opdigtet afgørelsespakke, profil og databasepreview til ende-til-ende-beviset (7b L0 Task 12).

Kun stdlib; ingen database, intet netværk. Kaldes af tests/sql/test-import-ende-til-ende.sh.

  e2e_pakke.py pakke   --antal N --profil-sha HEX --ud FIL      afgørelsespakken (ingen database-id'er: samme bytes
                                                                for alle baser med samme profil)
  e2e_pakke.py profil  --profil-sha HEX --ud FIL               profilen til build_import_manifest.py
  e2e_pakke.py preview --antal N --placeringer FIL --ud FIL    databasepreviewet; placeringer = linjer
                                                                »record_key|placement_uuid« fra basen
  e2e_pakke.py sha     FIL                                     sha256 af filens bytes (hex)
  e2e_pakke.py navne   --antal N                               de opdigtede navne, én pr. linje (til M4-kontrollen)

Elementerne (alle opdigtede; nøglerne rummer aldrig navne, M4):
  source_evidence (art gennemsyn, valg ja)  testslaegt-e2e-k1..kN
  source_evidence (art gennemsyn, valg nej) testslaegt-e2e-k0  (springes over af manifestbyggeren)
  person_create   (art kort, valg ja)       testslaegt-e2e-p1..pN; navnet »Testine Opdigtsen <i>« står kun i
                                             grundlagets name og narrative.text, aldrig i nøglen.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tools" / "afgoerelsespakke"))

from afgoerelsespakke import SCHEMA_VERSION, input_sha256  # noqa: E402

IMPORT_KEY = "testslaegt-e2e-import"
SOURCE_ID = 990041
PROFILE_ID = "l0e2e-profil"
PREVIEW_SCHEMA_VERSION = "creation-import-database-preview-v1"
RENDITION_SHA = "5" * 64


def _sha_tekst(tekst: str) -> str:
    return hashlib.sha256(tekst.encode("utf-8")).hexdigest()


def navn(i: int) -> str:
    return f"Testine Opdigtsen {i}"


def _kilde(record_key: str, side: int, tekst: str) -> dict:
    return {"source_record_key": record_key, "source_span": {"char_from": 0, "char_to": len(tekst)},
            "page_evidence": {"page_from": side, "page_to": side}, "verbatim_text": tekst,
            "rendition_content_sha256": RENDITION_SHA}


def elementer(antal: int) -> list[dict]:
    """(noegle, art, dependency_class, grundlag, valg); grundlaget er uden database-id'er."""
    ud = []
    for i in range(0, antal + 1):
        rk = f"testslaegt-e2e-k{i}"
        ud.append({"noegle": {"record_key": rk}, "art": "gennemsyn", "dependency_class": "source_evidence",
                   "grundlag": _kilde(rk, i + 1, f"testslaegt-e2e kildepost {i}"), "valg": "nej" if i == 0 else "ja"})
    for i in range(1, antal + 1):
        rk = f"testslaegt-e2e-p{i}"
        grundlag = {**_kilde(rk, 1, rk), "persona_key": f"l0e2e:{rk}", "placement_role": "principal_member",
                    "placement_basis_sha256": _sha_tekst(f"l0e2e-placering:{rk}"), "name": navn(i),
                    "narrative": {"text": f"{navn(i)} er en opdigtet person i ende-til-ende-testen."}}
        ud.append({"noegle": {"record_key": rk}, "art": "kort", "dependency_class": "person_create",
                   "grundlag": grundlag, "valg": "ja"})
    return ud


def pakke(antal: int, profil_sha: str) -> dict:
    return {
        "schema_version": SCHEMA_VERSION, "import_key": IMPORT_KEY,
        "profiles": [{"profile_id": PROFILE_ID, "profile_sha256": profil_sha}],
        "runner_output": [],
        "afgoerelser": [{"noegle": e["noegle"], "art": e["art"], "valg": e["valg"],
                         "input_sha256": input_sha256(e["art"], e["grundlag"]), "profile_id": PROFILE_ID,
                         "begrundelse": "opdigtet e2e-afgørelse"} for e in elementer(antal)],
    }


def preview(antal: int, placeringer: dict[str, str]) -> dict:
    ud = []
    for e in elementer(antal):
        el = {k: e[k] for k in ("noegle", "art", "dependency_class", "grundlag")}
        if e["dependency_class"] == "person_create":
            el["database"] = {"source_record_placement_id": placeringer[e["noegle"]["record_key"]]}
        ud.append(el)
    return {"schema_version": PREVIEW_SCHEMA_VERSION, "elementer": ud}


def _skriv(sti: str, data: dict) -> None:
    Path(sti).write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main(argv: list[str]) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = p.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("pakke"); a.add_argument("--antal", type=int, required=True)
    a.add_argument("--profil-sha", required=True); a.add_argument("--ud", required=True)
    b = sub.add_parser("profil"); b.add_argument("--profil-sha", required=True); b.add_argument("--ud", required=True)
    c = sub.add_parser("preview"); c.add_argument("--antal", type=int, required=True)
    c.add_argument("--placeringer", required=True); c.add_argument("--ud", required=True)
    d = sub.add_parser("sha"); d.add_argument("fil")
    e = sub.add_parser("navne"); e.add_argument("--antal", type=int, required=True)
    args = p.parse_args(argv)
    if args.cmd == "pakke":
        _skriv(args.ud, pakke(args.antal, args.profil_sha))
    elif args.cmd == "profil":
        _skriv(args.ud, {"source_id": SOURCE_ID, "profile_id": PROFILE_ID, "profile_sha256": args.profil_sha})
    elif args.cmd == "preview":
        placeringer = {}
        for linje in Path(args.placeringer).read_text(encoding="utf-8").splitlines():
            if linje.strip():
                rk, uuid = linje.split("|")
                placeringer[rk] = uuid
        _skriv(args.ud, preview(args.antal, placeringer))
    elif args.cmd == "sha":
        print(hashlib.sha256(Path(args.fil).read_bytes()).hexdigest())
    else:
        for i in range(1, args.antal + 1):
            print(navn(i))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

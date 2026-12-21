#!/usr/bin/env python3
"""Skriv relationspersonaernes skelet-manifest til L1b-kæden (slutreview V3): `--relationspersona-manifest` til run_import_chain.py --rygrad.

Manifestet bygges af udtrækket fra relation_persona_extract_v3.py (`{expected_counts, authorized_elements}`) og relationsprofilen
(`reimport-relation-persona-profile-v1`), i den form driveren og R's validate_reimport_manifest kræver: `operations` med
`element_key` `relation_persona:<sha256 af {"interpretation_key": k}>` (som de andre klassers deterministiske nøgle), element-id
`relation-persona:<interpretation_key>` og elementets felter som payload, `operationsklasse: skelet`, `import` (kørslens import-id og
L1a-pakkens sha), `source` (relationsprofilen), `expected_counts` (profilens to basistællinger, `canonical_delta: 0` og
`relation_personas` = antal operationer), `provenance.database_preview_sha256` (L1a's fase 2-`preview.json`, hashet som build_manifest
binder et preview) og `manifest_content_sha256`. Uddata skrives privat (0600), kanonisk JSON; stdout er kun antal og sha256.
Exit 0 = skrevet, 2 = stoppet med en kode (stderr).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import build_import_manifest as bim  # noqa: E402
from afgoerelsespakke import PakkeFejl, deterministisk_noegle_tekst, package_sha256, validate_package  # noqa: E402
from compare_interpretation_proposal_projection import strict_json_loads  # noqa: E402
from private_io import PrivateIOError, write_private_replace  # noqa: E402
import reimport_profile as rp  # noqa: E402


class ByggFejl(ValueError):
    pass


def _krav(ok, kode: str) -> None:
    if not ok:
        raise ByggFejl(kode)


def _laes(sti: Path) -> "tuple[object, str]":
    raa = Path(sti).read_bytes()
    try:
        return strict_json_loads(raa.decode("utf-8")), hashlib.sha256(raa).hexdigest()
    except (ValueError, UnicodeError):
        raise ByggFejl("RELPERS_INPUT_UGYLDIG") from None


def byg_manifest(udtraek: dict, profil: dict, pakke: dict, preview: dict, *, import_id: str, udtraek_sha256: str) -> dict:
    _krav(profil.get("profile_schema_version") == rp.RELATION_PERSONA_PROFILE_SCHEMA_VERSION, "RELPERS_PROFIL_UGYLDIG")
    _krav(isinstance(udtraek, dict) and isinstance(udtraek.get("authorized_elements"), dict)
          and isinstance(udtraek.get("expected_counts"), dict), "RELPERS_UDTRAEK_UGYLDIG")
    _krav(isinstance(import_id, str) and bim.UUID_RE.fullmatch(import_id), "RELPERS_IMPORT_ID_UGYLDIG")
    try:
        validate_package(pakke)
        pakke_sha = package_sha256(pakke)
        preview_sha = bim.preview_sha256(preview)
    except (PakkeFejl, bim.ManifestFejl):
        raise ByggFejl("RELPERS_PAKKE_ELLER_PREVIEW_UGYLDIG") from None
    elementer = udtraek["authorized_elements"]
    relation_profil = profil["writer_config"]["rendition_metadata"]["relation_profile"]
    operationer = []
    for noegle, e in elementer.items():
        _krav(isinstance(e, dict) and isinstance(e.get("interpretation_key"), str) and e["interpretation_key"]
              and noegle == f"relation-persona:{e['interpretation_key']}", "RELPERS_ELEMENT_UGYLDIG")
        _krav(e.get("profile") == relation_profil and not (bim.RESERVEREDE & set(e)), "RELPERS_PROFIL_AFVIGER")
        operationer.append({"element_id": noegle, "dependency_class": "relation_persona",
                            "element_key": deterministisk_noegle_tekst("relation_persona", {"interpretation_key": e["interpretation_key"]}),
                            **e})
    operationer.sort(key=lambda o: o["element_key"])
    _krav(len({o["element_key"] for o in operationer}) == len(operationer), "RELPERS_ELEMENT_DUBLET")
    _krav(udtraek["expected_counts"].get(bim.RELATION_PERSONA_TAELLING) == len(operationer), "RELPERS_TAELLING_AFVIGER")
    manifest = {
        "source": {"id": profil["source_id"], "profile_id": profil["profile_id"], "profile_sha256": profil["profile_sha256"]},
        "expected_counts": {**profil["expected_counts"], "canonical_delta": 0, bim.RELATION_PERSONA_TAELLING: len(operationer)},
        "operations": operationer,
        "import": {"id": import_id, "package_sha256": pakke_sha},
        "operationsklasse": bim.SKELET,
        "provenance": {"generator": "byg_relationspersona_manifest.py:v1", "database_preview_sha256": preview_sha,
                       "udtraek_sha256": udtraek_sha256},
    }
    manifest["manifest_content_sha256"] = bim._sha(manifest)
    return manifest


def main(argv: "list[str] | None" = None) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--udtraek", required=True, type=Path, help="uddata fra relation_persona_extract_v3.py (--out)")
    p.add_argument("--profil", required=True, type=Path, help="relationsprofilen (reimport-relation-persona-profile-v1)")
    p.add_argument("--pakke", required=True, type=Path, help="L1a-pakken (pakke.json fra fase 2)")
    p.add_argument("--preview", required=True, type=Path, help="L1a's databasepreview (preview.json fra fase 2)")
    p.add_argument("--import-id", required=True)
    p.add_argument("--ud", required=True, type=Path, help="manifestfilen (skrives privat, erstattes atomisk)")
    a = p.parse_args(argv)
    try:
        udtraek, udtraek_sha = _laes(a.udtraek)
        pakke, _ = _laes(a.pakke)
        preview, _ = _laes(a.preview)
        try:
            profil = rp.load_profile(a.profil)
        except rp.ProfileError:
            raise ByggFejl("RELPERS_PROFIL_UGYLDIG") from None
        manifest = byg_manifest(udtraek, profil, pakke, preview, import_id=a.import_id, udtraek_sha256=udtraek_sha)
        raa = (bim._kanonisk(manifest) + "\n").encode("utf-8")
        write_private_replace(a.ud, raa)
    except (ByggFejl, PrivateIOError, OSError) as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False), file=sys.stderr)
        return 2
    print(json.dumps({"status": "skrevet", "sha256": hashlib.sha256(raa).hexdigest(), "antal": len(manifest["operations"])}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())

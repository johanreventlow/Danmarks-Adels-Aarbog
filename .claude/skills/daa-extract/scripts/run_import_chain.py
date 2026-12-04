#!/usr/bin/env python3
"""Generel kædedriver for en import (trin 7b L1a, Task 11, designvalg 11).

En import er en kæde af manifester, ét pr. skriverprofil, som køres i rækkefølgen S0, S1, S2, S2b, S4-header,
S4-placement under samme import. Driveren kører dem efter en kædefil og stopper ved første fejl. Den har ingen
indbygget viden om slægter, udgaver eller klasser ud over rækkefølgen i ``build_import_manifest.KLASSE_RAEKKEFOELGE``;
kædefilen er data.

Kædefilen::

    {"schema_version": "import-chain-v1",
     "import_id": "<uuid>",
     "steps": [{"navn": "S0", "klasse": "structure_create",
                "profil": "<sti til profilfilen>", "manifest": "<sti til manifestet>",
                "preview_sha256": "<hex64>", "authorization": {"id": "<uuid>"}}, …]}

Stierne er relative til kædefilen. ``authorization`` kræves kun ved ``--apply`` (autorisationen er et menneskeligt
skridt; driveren opretter den aldrig). Fortolkningen (S3) har sin egen kæde og hører ikke hjemme her.

Gangen:

1. Kædefilen og profilerne valideres, før noget køres: kendte klasser, stigende rækkefølge (hver klasse højst én
   gang), en profil pr. trin, og ved ``--apply`` en autorisation pr. trin.
2. Hvert trin læser sit manifest, når trinnet køres (S2b's manifest bærer ``mention_id`` fra S1 og findes først, når
   S1 er anvendt), og tjekker det mod kæden: ét ``import.id`` og én ``package_sha256`` på tværs af trin, ``source``
   svarer til profilfilen, og alle operationer har trinnets klasse.
3. Runneren (``apply_reimport.R``) kaldes med manifestets filhash og previewets hash. Et trin lykkes kun, hvis
   runneren slutter med exit 0 og meddeler status ``finalized`` eller ``already_applied``; alt andet stopper kæden.
   Et allerede anvendt trin afspilles af runneren (``already_applied``), så en genkørsel efter et stop er sikker.

Begrænsning: en tør kørsel (``--dry-run``) ruller hvert trins batch tilbage, så trin, der bygger på det forrige
(S2 efter S1), kan ikke bestå før det forrige er anvendt. En tør kørsel af en hel kæde er derfor kun meningsfuld på en
kopi, hvor trinnene er anvendt efter hinanden.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, Callable

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import build_import_manifest as bim  # noqa: E402
from reimport_profile import ProfileError, load_profile  # noqa: E402

SCHEMA_VERSION = "import-chain-v1"
STEP_NOEGLER = {"navn", "klasse", "profil", "manifest", "preview_sha256"}
STEP_VALGFRI = {"authorization"}
OK_STATUS = ("finalized", "already_applied")
HEX64 = re.compile(r"^[0-9a-f]{64}$")
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
RUNNER = HER / "apply_reimport.R"

#: (returkode, stdout, stderr) for et runnerkald; kan erstattes i tests.
Runner = Callable[[list], "tuple[int, str, str]"]


class KaedeFejl(Exception):
    """Fejl i kædefilen eller et trin; koden står i `kode` og forrest i beskeden."""

    def __init__(self, kode: str, besked: str = ""):
        self.kode = kode
        super().__init__(f"{kode}: {besked}" if besked else kode)


def _krav(betingelse: bool, kode: str, besked: str = "") -> None:
    if not betingelse:
        raise KaedeFejl(kode, besked)


def _laes_json(sti: Path, kode: str) -> Any:
    try:
        return json.loads(sti.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        raise KaedeFejl(kode, str(sti.name)) from None


def laes_kaede(sti: Path) -> dict:
    """Indlæs og valider kædefilen (kun dens form; manifesterne læses ved hvert trin)."""
    sti = Path(sti)
    kaede = _laes_json(sti, "KAEDE_ULAESELIG")
    _krav(isinstance(kaede, dict) and set(kaede) == {"schema_version", "import_id", "steps"}
          and kaede["schema_version"] == SCHEMA_VERSION, "KAEDE_FORM_UGYLDIG", "schema_version, import_id og steps")
    _krav(isinstance(kaede["import_id"], str) and UUID_RE.fullmatch(kaede["import_id"]) is not None,
          "KAEDE_FORM_UGYLDIG", "import_id skal være en uuid med små bogstaver")
    steps = kaede["steps"]
    _krav(isinstance(steps, list) and steps, "KAEDE_FORM_UGYLDIG", "steps skal være en ikke-tom liste")
    navne, forrige = set(), -1
    for i, s in enumerate(steps):
        hvor = f"steps[{i}]"
        _krav(isinstance(s, dict) and STEP_NOEGLER <= set(s) <= STEP_NOEGLER | STEP_VALGFRI,
              "KAEDE_FORM_UGYLDIG", f"{hvor}: forkerte nøgler")
        _krav(all(isinstance(s[k], str) and s[k].strip() for k in ("navn", "klasse", "profil", "manifest")),
              "KAEDE_FORM_UGYLDIG", f"{hvor}: navn, klasse, profil og manifest skal være tekst")
        _krav(s["navn"] not in navne, "KAEDE_FORM_UGYLDIG", f"{hvor}: navnet står to gange")
        navne.add(s["navn"])
        _krav(isinstance(s["preview_sha256"], str) and HEX64.fullmatch(s["preview_sha256"]) is not None,
              "KAEDE_FORM_UGYLDIG", f"{hvor}: preview_sha256 skal være hex64")
        _krav(s["klasse"] in bim.KLASSE_RAEKKEFOELGE, "KAEDE_KLASSE_UKENDT", f"{hvor}: {s['klasse']}")
        plads = bim.KLASSE_RAEKKEFOELGE.index(s["klasse"])
        _krav(plads > forrige, "KAEDE_RAEKKEFOELGE_FORKERT",
              f"{hvor}: {s['klasse']} må ikke stå efter en klasse, der kommer senere i kæden (eller to gange)")
        forrige = plads
        if "authorization" in s:
            a = s["authorization"]
            _krav(isinstance(a, dict) and set(a) == {"id"} and isinstance(a["id"], str)
                  and UUID_RE.fullmatch(a["id"]) is not None, "KAEDE_FORM_UGYLDIG", f"{hvor}: authorization skal være {{id}}")
    return kaede


def _profil_for_trin(basis: Path, step: dict) -> dict:
    try:
        return load_profile(basis / step["profil"])
    except ProfileError as fejl:
        raise KaedeFejl("KAEDE_PROFIL_UGYLDIG", f"{step['navn']}: {fejl}") from None


def _tjek_manifest(basis: Path, kaede: dict, step: dict, profil: dict, kaede_pakke: list) -> tuple[Path, str]:
    """Læs trinnets manifest og tjek det mod kæden; returnerer (sti, filhash)."""
    sti = basis / step["manifest"]
    rå = sti.read_bytes() if sti.is_file() else None
    _krav(rå is not None, "KAEDE_MANIFEST_MANGLER", step["navn"])
    try:
        manifest = json.loads(rå.decode("utf-8"))
    except ValueError:
        raise KaedeFejl("KAEDE_MANIFEST_UGYLDIG", f"{step['navn']}: ikke JSON") from None
    _krav(isinstance(manifest, dict) and isinstance(manifest.get("import"), dict)
          and isinstance(manifest.get("source"), dict) and isinstance(manifest.get("operations"), list),
          "KAEDE_MANIFEST_UGYLDIG", f"{step['navn']}: import, source og operations skal findes")
    _krav(manifest["import"].get("id") == kaede["import_id"], "KAEDE_IMPORT_ID_AFVIGER", step["navn"])
    pakke = manifest["import"].get("package_sha256")
    _krav(isinstance(pakke, str) and HEX64.fullmatch(pakke) is not None, "KAEDE_MANIFEST_UGYLDIG",
          f"{step['navn']}: package_sha256")
    if kaede_pakke:
        _krav(kaede_pakke[0] == pakke, "KAEDE_PAKKE_AFVIGER", step["navn"])
    else:
        kaede_pakke.append(pakke)
    src = manifest["source"]
    _krav(src.get("profile_id") == profil["profile_id"] and src.get("profile_sha256") == profil["profile_sha256"]
          and src.get("id") == profil["source_id"], "KAEDE_PROFIL_AFVIGER",
          f"{step['navn']}: manifestets source svarer ikke til profilfilen")
    klasser = {o.get("dependency_class") for o in manifest["operations"] if isinstance(o, dict)}
    _krav(manifest["operations"] and klasser == {step["klasse"]}, "KAEDE_KLASSE_AFVIGER",
          f"{step['navn']}: operationerne skal alle være {step['klasse']}")
    return sti, hashlib.sha256(rå).hexdigest()


def standard_runner(argv: list) -> "tuple[int, str, str]":
    r = subprocess.run(["Rscript", str(RUNNER), *argv], capture_output=True, text=True)
    return r.returncode, r.stdout, r.stderr


def _runner_status(stdout: str) -> "str | None":
    """Runnerens status fra dens JSON-uddata (hele stdout eller det sidste JSON-objekt)."""
    try:
        resultat = json.loads(stdout)
    except ValueError:
        start = stdout.rfind("\n{")
        try:
            resultat = json.loads(stdout[start + 1:]) if start >= 0 else None
        except ValueError:
            return None
    return resultat.get("status") if isinstance(resultat, dict) and isinstance(resultat.get("status"), str) else None


def koer_kaede(sti: Path, *, modus: str, runner: Runner = standard_runner) -> dict:
    """Kør kæden. Returnerer {"status": "faerdig"|"stoppet", "trin": [...], "stoppet_ved"?, "fejl"?}."""
    _krav(modus in ("dry-run", "apply"), "KAEDE_MODUS_UGYLDIG", modus)
    sti = Path(sti)
    basis = sti.parent
    kaede = laes_kaede(sti)
    profiler = {}
    for s in kaede["steps"]:
        profiler[s["navn"]] = _profil_for_trin(basis, s)
        if modus == "apply":
            _krav("authorization" in s, "KAEDE_AUTORISATION_MANGLER", s["navn"])
    rapport: list[dict] = []
    pakke: list = []
    for s in kaede["steps"]:
        try:
            manifeststi, filsha = _tjek_manifest(basis, kaede, s, profiler[s["navn"]], pakke)
        except KaedeFejl as fejl:
            return {"status": "stoppet", "trin": rapport, "stoppet_ved": s["navn"], "fejl": str(fejl)}
        argv = ["--manifest", str(manifeststi), "--manifest-sha256", filsha, "--preview-sha256", s["preview_sha256"]]
        if modus == "dry-run":
            argv.append("--dry-run")
        else:
            argv += ["--apply", "--authorization", json.dumps(s["authorization"], separators=(",", ":"))]
        kode, stdout, stderr = runner(argv)
        status = _runner_status(stdout)
        post = {"navn": s["navn"], "klasse": s["klasse"], "exit": kode, "status": status}
        rapport.append(post)
        if kode != 0 or status not in OK_STATUS:
            # Runnerens egen fejlkode (første linje af stderr) er den eneste detalje, der bringes videre.
            linje = next((l for l in stderr.splitlines() if l.strip()), "")
            return {"status": "stoppet", "trin": rapport, "stoppet_ved": s["navn"],
                    "fejl": f"RUNNER_FEJL: exit {kode}, status {status}" + (f", {linje[:200]}" if linje else "")}
    return {"status": "faerdig", "trin": rapport}


def main(argv: "list[str] | None" = None, runner: Runner = standard_runner) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--kaede", required=True, help="kædefilen (data)")
    gruppe = parser.add_mutually_exclusive_group(required=True)
    gruppe.add_argument("--dry-run", action="store_true")
    gruppe.add_argument("--apply", action="store_true")
    args = parser.parse_args(argv)
    try:
        resultat = koer_kaede(Path(args.kaede), modus="apply" if args.apply else "dry-run", runner=runner)
    except KaedeFejl as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return 2
    print(json.dumps(resultat, ensure_ascii=False, indent=2))
    return 0 if resultat["status"] == "faerdig" else 2


if __name__ == "__main__":
    sys.exit(main())

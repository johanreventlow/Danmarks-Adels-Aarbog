#!/usr/bin/env python3
"""Generel kædedriver for en import (trin 7b L1a, Task 11, designvalg 11; rettelsesrunde 1).

En import er en kæde af manifester, ét pr. skriverprofil, som køres i rækkefølgen S0, S1, S2, S2b, S4-header,
S4-placement under samme import. En klasse kan have flere trin (S0 har et pr. slægt, S1 og S2 et pr. observationsart).
Driveren kører trinnene i kædefilens rækkefølge og stopper ved første trin, der fejler eller venter.
Kædeskemaet kræver de seks klasser. Kædefilen angiver trinnene og deres profiler.

Kædefilen (``import-chain-v2``)::

    {"schema_version": "import-chain-v2",
     "import_id": "<uuid>",
     "pakke": "<sti til afgørelsespakken>",
     "steps": [{"navn": "S0-a", "klasse": "structure_create",
                "profil": "<sti til profilfilen>", "manifest": "<sti til manifestet>",
                "preview_sha256": "<hex64>",            # udfyldes, når manifestet er bygget
                "authorization": {"id": "<uuid>"}},     # udfyldes, når et menneske har autoriseret trinnet
               …]}

Stierne er relative til kædefilen. ``preview_sha256`` og ``authorization`` er valgfri: et trin uden dem venter.
For L1a køres kæden først med ``--stop-foer-s4``. Efter S2b returnerer den ``klar_til_s3``;
efter begge særskilte S3-importbatches genoptages kæden uden flaget, så S4 kan køres.

Før noget køres (``KaedeFejl``, exit 2):

1. Kædefilens form; alle seks klasser i ikke-faldende rækkefølge (flere trin pr. klasse er tilladt);
   hvert navn, hver profil og hvert manifest højst én gang.
2. Hver profilfil indlæses; dens skema skal give trinnets klasse (``KAEDE_PROFIL_KLASSE_AFVIGER``).
3. Kæden skal være komplet (fund 7): afgørelsespakkens profiler er præcis trinnenes, med samme sha
   (``KAEDE_UFULDSTAENDIG``, ``KAEDE_PROFIL_AFVIGER``). Pakken er det menneskelige grundlag, som hvert manifest binder
   med ``package_sha256``; et udeladt trin (fx S2b) giver derfor en afvisning, ikke »færdig«.

Trin for trin (fund 2):

4. Mangler manifestet eller ``preview_sha256``, stopper kæden med status ``venter_paa_manifest`` (exit 4). S2b's
   manifest kan først bygges, når S1 er anvendt (mention_id).
5. Manifestet tjekkes mod kæden: ``import.id``, pakkens sha, ``source`` = profilfilen, alle operationer har trinnets
   klasse, og antallet er profilens pinnede tælling (``KAEDE_TAELLING_AFVIGER``, fund 3).
6. Prøven: runneren kører trinnet med ``--dry-run``. Den udsteder selv en autorisation i transaktionen og ruller alt
   tilbage. Ingen rækker bevares, men identity-sekvenserne kan rykke frem og efterlade huller i id'erne.
   Det er accepteret og svarer til den eksisterende runners ``--dry-run`` (Ruling 28).
   Er batchen allerede finaliseret, svarer databasen ``already_applied``, og trinnet er færdigt uden nogen
   autorisation fra kædefilen. En autorisation er nemlig brugt (``consumed``), når dens batch er begyndt, og
   ``red_preflight_reimport_authorization`` afviser en forbrugt eller udløbet autorisation (schema.sql), så en
   genkørsel med trinnets gamle autorisation ville fejle. Svarer prøven ``finalized`` (trinnet ville skrive), skal
   trinnet have en autorisation; mangler den, stopper kæden med status ``venter_paa_autorisation`` (exit 3).
7. Med ``--apply`` anvendes trinnet med sin autorisation; det lykkes ved exit 0 og status ``finalized`` eller
   ``already_applied``. Alt andet (også i prøven) stopper kæden med status ``stoppet`` (exit 2) og runnerens første
   fejllinje.

En genkørsel af samme kædefil efter et stop genoptager derfor: de færdige trin er ``already_applied`` (databasen
afgør det), og kørslen fortsætter ved det første trin, der ikke er færdigt.

Begrænsning: ``--dry-run`` kører kun prøven for hvert trin. Et trin, der bygger på et ikke-anvendt forrige trin
(S2 efter S1), fejler derfor i en tør kørsel; den er kun meningsfuld på en kopi, hvor trinnene anvendes efter hinanden.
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
from afgoerelsespakke import PakkeFejl, package_sha256, validate_package  # noqa: E402
from reimport_profile import ProfileError, load_profile  # noqa: E402

SCHEMA_VERSION = "import-chain-v2"
KAEDE_KLASSER = ("structure_create", "source_evidence", "clause_evidence", "record_persona_create",
                 "header_evidence", "record_placement")
KAEDE_NOEGLER = {"schema_version", "import_id", "pakke", "steps"}
STEP_NOEGLER = {"navn", "klasse", "profil", "manifest"}
STEP_VALGFRI = {"preview_sha256", "authorization"}
OK_STATUS = ("finalized", "already_applied")
#: Prøvens svar: already_applied = færdig; finalized = trinnet ville skrive (rullet tilbage).
PROEVE_STATUS = ("already_applied", "finalized")
#: Exitkoderne pr. kørselsstatus. KaedeFejl (afvist før noget kører) giver også 2.
EXIT = {"faerdig": 0, "klar_til_s3": 0, "stoppet": 2, "venter_paa_autorisation": 3, "venter_paa_manifest": 4}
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
    """Indlæs og valider kædefilens form (profiler, pakke og manifester læses af koer_kaede)."""
    sti = Path(sti)
    kaede = _laes_json(sti, "KAEDE_ULAESELIG")
    _krav(isinstance(kaede, dict) and set(kaede) == KAEDE_NOEGLER and kaede["schema_version"] == SCHEMA_VERSION,
          "KAEDE_FORM_UGYLDIG", f"kædefilen skal være {sorted(KAEDE_NOEGLER)} med schema_version {SCHEMA_VERSION}")
    _krav(isinstance(kaede["import_id"], str) and UUID_RE.fullmatch(kaede["import_id"]) is not None,
          "KAEDE_FORM_UGYLDIG", "import_id skal være en uuid med små bogstaver")
    _krav(isinstance(kaede["pakke"], str) and kaede["pakke"].strip(), "KAEDE_FORM_UGYLDIG", "pakke skal være en sti")
    steps = kaede["steps"]
    _krav(isinstance(steps, list) and steps, "KAEDE_FORM_UGYLDIG", "steps skal være en ikke-tom liste")
    navne, profiler, manifester, klasser, forrige = set(), set(), set(), set(), -1
    for i, s in enumerate(steps):
        hvor = f"steps[{i}]"
        _krav(isinstance(s, dict) and STEP_NOEGLER <= set(s) <= STEP_NOEGLER | STEP_VALGFRI,
              "KAEDE_FORM_UGYLDIG", f"{hvor}: forkerte nøgler")
        _krav(all(isinstance(s[k], str) and s[k].strip() for k in STEP_NOEGLER),
              "KAEDE_FORM_UGYLDIG", f"{hvor}: navn, klasse, profil og manifest skal være tekst")
        for felt, set_ in (("navn", navne), ("profil", profiler), ("manifest", manifester)):
            _krav(s[felt] not in set_, "KAEDE_FORM_UGYLDIG", f"{hvor}: {felt} står to gange")
            set_.add(s[felt])
        if "preview_sha256" in s:
            _krav(isinstance(s["preview_sha256"], str) and HEX64.fullmatch(s["preview_sha256"]) is not None,
                  "KAEDE_FORM_UGYLDIG", f"{hvor}: preview_sha256 skal være hex64")
        if "authorization" in s:
            a = s["authorization"]
            _krav(isinstance(a, dict) and set(a) == {"id"} and isinstance(a["id"], str)
                  and UUID_RE.fullmatch(a["id"]) is not None, "KAEDE_FORM_UGYLDIG", f"{hvor}: authorization skal være {{id}}")
        _krav(s["klasse"] in KAEDE_KLASSER, "KAEDE_KLASSE_UKENDT", f"{hvor}: {s['klasse']}")
        plads = KAEDE_KLASSER.index(s["klasse"])
        _krav(plads >= forrige, "KAEDE_RAEKKEFOELGE_FORKERT",
              f"{hvor}: {s['klasse']} må ikke stå efter en klasse, der kommer senere i kæden")
        forrige = plads
        klasser.add(s["klasse"])
    mangler = [klasse for klasse in KAEDE_KLASSER if klasse not in klasser]
    _krav(not mangler, "KAEDE_UFULDSTAENDIG", f"manglende klasser: {', '.join(mangler)}")
    return kaede


def _profil_for_trin(basis: Path, step: dict) -> dict:
    """Trinnets kædeprofil (klasse, tælling) udledt af profilfilen; klassen skal være trinnets."""
    try:
        kp = bim.kaedeprofil(load_profile(basis / step["profil"]))
    except (ProfileError, bim.ManifestFejl) as fejl:
        raise KaedeFejl("KAEDE_PROFIL_UGYLDIG", f"{step['navn']}: {fejl}") from None
    _krav(kp["klasser"] == [step["klasse"]], "KAEDE_PROFIL_KLASSE_AFVIGER",
          f"{step['navn']}: profilens skema giver {kp['klasser'][0]}, trinnet siger {step['klasse']}")
    return kp


def _pakke_for_kaeden(basis: Path, kaede: dict, profiler: dict) -> str:
    """Pakkens sha; kæden skal have præcis et trin pr. profil i pakken, med samme sha (fund 7)."""
    pkg = _laes_json(basis / kaede["pakke"], "KAEDE_PAKKE_ULAESELIG")
    try:
        validate_package(pkg)
    except PakkeFejl as fejl:
        raise KaedeFejl("KAEDE_PAKKE_ULAESELIG", str(fejl)) from None
    i_pakken = {p["profile_id"]: p["profile_sha256"] for p in pkg["profiles"]}
    i_kaeden = {kp["profile_id"]: kp["profile_sha256"] for kp in profiler.values()}
    for pid, sha in sorted(i_kaeden.items()):
        _krav(i_pakken.get(pid) == sha, "KAEDE_PROFIL_AFVIGER",
              f"{pid}: profilen står ikke i pakken med samme sha")
    mangler = sorted(set(i_pakken) - set(i_kaeden))
    _krav(not mangler, "KAEDE_UFULDSTAENDIG", f"pakkens profiler uden trin i kæden: {', '.join(mangler)}")
    return package_sha256(pkg)


def _tjek_manifest(sti: Path, kaede: dict, step: dict, profil: dict, pakke_sha: str) -> str:
    """Tjek trinnets manifest mod kæden; returnerer filhashen."""
    rå = sti.read_bytes()
    try:
        manifest = json.loads(rå.decode("utf-8"))
    except ValueError:
        raise KaedeFejl("KAEDE_MANIFEST_UGYLDIG", f"{step['navn']}: ikke JSON") from None
    _krav(isinstance(manifest, dict) and isinstance(manifest.get("import"), dict)
          and isinstance(manifest.get("source"), dict) and isinstance(manifest.get("operations"), list)
          and isinstance(manifest.get("expected_counts"), dict),
          "KAEDE_MANIFEST_UGYLDIG", f"{step['navn']}: import, source, expected_counts og operations skal findes")
    _krav(manifest["import"].get("id") == kaede["import_id"], "KAEDE_IMPORT_ID_AFVIGER", step["navn"])
    _krav(manifest["import"].get("package_sha256") == pakke_sha, "KAEDE_PAKKE_AFVIGER",
          f"{step['navn']}: manifestet binder ikke kædens afgørelsespakke")
    src = manifest["source"]
    _krav(src.get("profile_id") == profil["profile_id"] and src.get("profile_sha256") == profil["profile_sha256"]
          and src.get("id") == profil["source_id"], "KAEDE_PROFIL_AFVIGER",
          f"{step['navn']}: manifestets source svarer ikke til profilfilen")
    klasser = {o.get("dependency_class") for o in manifest["operations"] if isinstance(o, dict)}
    _krav(manifest["operations"] and klasser == {step["klasse"]}, "KAEDE_KLASSE_AFVIGER",
          f"{step['navn']}: operationerne skal alle være {step['klasse']}")
    navn = bim.TAELLING[step["klasse"]]
    forventet = profil["expected_counts"][navn]
    afvig = {k: v for k, v in profil["expected_counts"].items() if manifest["expected_counts"].get(k, 0) != v}
    _krav(len(manifest["operations"]) == forventet and not afvig, "KAEDE_TAELLING_AFVIGER",
          f"{step['navn']}: {len(manifest['operations'])} operationer, profilen pinner {forventet} ({navn})")
    return hashlib.sha256(rå).hexdigest()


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


def _fejllinje(kode: int, status: "str | None", stderr: str) -> str:
    # Runnerens egen fejlkode (første linje af stderr) er den eneste detalje, der bringes videre.
    linje = next((l for l in stderr.splitlines() if l.strip()), "")
    return f"RUNNER_FEJL: exit {kode}, status {status}" + (f", {linje[:200]}" if linje else "")


def koer_kaede(sti: Path, *, modus: str, runner: Runner = standard_runner, stop_foer_s4: bool = False) -> dict:
    """Kør kæden. Returnerer {"status": "faerdig"|"klar_til_s3"|"stoppet"|"venter_paa_manifest"|"venter_paa_autorisation",
    "trin": [...], "stoppet_ved"?, "fejl"?}. En KaedeFejl betyder, at intet er kørt."""
    _krav(modus in ("dry-run", "apply"), "KAEDE_MODUS_UGYLDIG", modus)
    _krav(not stop_foer_s4 or modus == "apply", "KAEDE_MODUS_UGYLDIG", "--stop-foer-s4 kræver --apply")
    sti = Path(sti)
    basis = sti.parent
    kaede = laes_kaede(sti)
    profiler = {s["navn"]: _profil_for_trin(basis, s) for s in kaede["steps"]}
    pakke_sha = _pakke_for_kaeden(basis, kaede, profiler)
    rapport: list[dict] = []

    def stop(status: str, s: dict, fejl: "str | None" = None) -> dict:
        ud = {"status": status, "trin": rapport, "stoppet_ved": s["navn"]}
        if fejl is not None:
            ud["fejl"] = fejl
        return ud

    for s in kaede["steps"]:
        if stop_foer_s4 and s["klasse"] == "header_evidence":
            return stop("klar_til_s3", s)
        manifeststi = basis / s["manifest"]
        if not manifeststi.is_file() or "preview_sha256" not in s:
            return stop("venter_paa_manifest", s)
        try:
            filsha = _tjek_manifest(manifeststi, kaede, s, profiler[s["navn"]], pakke_sha)
        except KaedeFejl as fejl:
            return stop("stoppet", s, str(fejl))
        basis_argv = ["--manifest", str(manifeststi), "--manifest-sha256", filsha, "--preview-sha256", s["preview_sha256"]]
        # Prøven: databasen afgør, om trinnet er færdigt (already_applied) eller ville skrive (finalized, rullet tilbage).
        kode, stdout, stderr = runner([*basis_argv, "--dry-run"])
        proeve = _runner_status(stdout)
        post = {"navn": s["navn"], "klasse": s["klasse"], "proeve": proeve, "exit": kode, "status": proeve}
        rapport.append(post)
        if kode != 0 or proeve not in PROEVE_STATUS:
            return stop("stoppet", s, _fejllinje(kode, proeve, stderr))
        if proeve == "already_applied" or modus == "dry-run":
            continue
        if "authorization" not in s:
            post["status"] = None
            return stop("venter_paa_autorisation", s)
        kode, stdout, stderr = runner([*basis_argv, "--apply", "--authorization",
                                       json.dumps(s["authorization"], separators=(",", ":"))])
        status = _runner_status(stdout)
        post.update(exit=kode, status=status)
        if kode != 0 or status not in OK_STATUS:
            return stop("stoppet", s, _fejllinje(kode, status, stderr))
    return {"status": "faerdig", "trin": rapport}


def main(argv: "list[str] | None" = None, runner: Runner = standard_runner) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--kaede", required=True, help="kædefilen (data)")
    parser.add_argument("--stop-foer-s4", action="store_true", help="stop efter S2b og returnér klar_til_s3")
    gruppe = parser.add_mutually_exclusive_group(required=True)
    gruppe.add_argument("--dry-run", action="store_true")
    gruppe.add_argument("--apply", action="store_true")
    args = parser.parse_args(argv)
    try:
        resultat = koer_kaede(Path(args.kaede), modus="apply" if args.apply else "dry-run", runner=runner,
                              stop_foer_s4=args.stop_foer_s4)
    except KaedeFejl as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return EXIT["stoppet"]
    print(json.dumps(resultat, ensure_ascii=False, indent=2))
    return EXIT[resultat["status"]]


if __name__ == "__main__":
    sys.exit(main())

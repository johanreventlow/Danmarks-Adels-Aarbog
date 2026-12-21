#!/usr/bin/env python3
"""Skriv godkendelsens inputfil til L1b-kæden (7b L1b, Task 20h): `{"disposition": [...], "par": [...], "navnepar": [...]}`.

Filen er `--godkendelse-input` til run_import_chain.py --rygrad; kæden læser den sha-pinnet. Tre lister, som databasen ikke har:
  - `par`: forældreparrene som `foraeldre_par`-dispositionsrækker (krydstjek_placering.foraeldre_par_dispositioner). De afledes af
    krydstjekkets eksport (foraeldre_par_eksport.sql, nu med occurrence_key pr. record), de verificerede S4-placeringer og
    krydstjekkets afgørelsesfil, som kæden selv bruger; en åben afvigelse stopper værktøjet (BYG_INPUT_KRYDSTJEK_AABEN).
  - `navnepar`: de par, der kun har et par S3-navne (ingen børneklausul). De bliver ingen dispositionsrækker, men giver byggeren
    `kun_navnepar`, så et barn med kun et navnepar får kortet `navnepar` i stedet for at blive udeladt.
  - `disposition`: redaktørens dispositioner. De hentes fra L1b's afgørelsespakke (`--afgoerelser` + sha), som kæden også læser: kort-
    afgørelser af klassen `disposition` med nøglen `{record_key: K, praedikat: P, klasse: "disposition"}`. P er
    `hovedpost` (K = record_key; valg `ikke_oprettet` | `prod_person`), `aegteskab` (K = vielse_noegle `<uuid>#<hex64>`; valg `familie` | `nn` |
    `uden_navn` | `ikke_oprettet` | `prod_person` | `hovedpost_ikke_oprettet`) eller `klausul` (K = occurrence_key; valg
    `ikke_aegteskab-<n>` | `overset_godkendt-<n>`, n = antal markører, dispositionen lukker). `input_sha256` er
    `afgoerelsespakke.input_sha256("kort", {"art": P, "noegle": K})`; en forældet sha, en ukendt nøgle eller et ukendt valg stopper
    (aldrig et gæt). Kort uden `praedikat` (slægtskortene) hører til kæden og springes over.

Værktøjet kan ikke vide, hvilke dispositioner der mangler: en manglende afgørelse viser sig i kæden som et dækningshul (red_import_daekning).
Uddata skrives privat (0600), deterministisk (sorteret, kanonisk JSON); stdout er kun antal og sha256 (rækkerne rummer record_keys).
Exit 0 = skrevet, 2 = stoppet med en kode (stderr).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import build_import_manifest as bim  # noqa: E402
import run_import_chain as ric  # noqa: E402
from afgoerelsespakke import PakkeFejl, input_sha256, validate_package  # noqa: E402
from krydstjek_placering import ParEksportFejl, foraeldre_navnepar, foraeldre_par_dispositioner, krydstjek_port  # noqa: E402
from private_io import PrivateIOError, write_private_replace  # noqa: E402

KORT = "kort"
PRAEDIKATER = ("hovedpost", "aegteskab", "klausul")
VIELSE_RE = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}#[0-9a-f]{64}")
KLAUSUL_VALG_RE = re.compile(r"(ikke_aegteskab|overset_godkendt)-([1-9][0-9]{0,5})")


def _krav(betingelse: bool, kode: str, besked: str = "") -> None:
    if not betingelse:
        raise ric.KaedeFejl(kode, besked)


def _kanonisk(obj) -> str:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def disposition_element(praedikat: str, noegle: str, valg: str) -> dict:
    """Previewelementet (klasse disposition) for en redaktørafgørelse; ValueError med en tekst, hvis valget ikke passer til arten."""
    if praedikat == "hovedpost":
        g = {"art": "hovedpost", "noegle": noegle, "valg": None, "grund": valg}
        n = {"art": "hovedpost", "noegle": noegle}
    elif praedikat == "aegteskab":
        g = {"art": "aegteskab", "noegle": noegle, **({"valg": "familie", "grund": None} if valg == "familie"
                                                      else {"valg": "disposition", "grund": valg})}
        n = {"art": "aegteskab", "noegle": noegle}
    else:
        m = KLAUSUL_VALG_RE.fullmatch(valg)
        if m is None:
            raise ValueError(f"klausulvalget {valg!r} er ikke ikke_aegteskab-<n> eller overset_godkendt-<n>")
        g = {"occurrence_key": noegle, "grund": m.group(1), "daekker": int(m.group(2))}
        n = {"art": "aegteskab", "noegle": "klausul:" + noegle}
    element = {"dependency_class": "disposition", "noegle": n, "grundlag": g}
    try:   # byggerne er autoriteten på, hvad et gyldigt grundlag er (valg, grund, nøgleform)
        (bim.byg_klausul_disposition if praedikat == "klausul" else bim.byg_disposition)(element, None, {})
    except bim.ManifestFejl as fejl:
        raise ValueError(str(fejl)) from None
    return element


def dispositioner_fra_afgoerelser(pakke: dict, kp: dict, eksport: dict) -> list:
    """Redaktørens dispositionselementer fra L1b's afgørelsespakke (se modulets doc). Sorteret på (art, nøgle)."""
    _krav({"profile_id": kp["profile_id"], "profile_sha256": kp["profile_sha256"]} in pakke["profiles"], "KAEDE_PROFIL_AFVIGER",
          "rygradsprofilen står ikke i afgørelsespakken med samme sha")
    records = {r["record_key"] for r in eksport["records"]}
    occurrences = {r["occurrence_key"] for r in eksport["records"]}
    ud = []
    for a in pakke["afgoerelser"]:
        noegle = a["noegle"]
        if noegle.get("klasse") != "disposition" or "praedikat" not in noegle:
            continue   # slægtskortene (uden praedikat) og andre klasser hører til kæden
        hvor = f"{noegle.get('record_key')!r}/{noegle['praedikat']}"
        _krav(a["art"] == KORT and set(noegle) == {"record_key", "praedikat", "klasse"} and noegle["praedikat"] in PRAEDIKATER,
              "BYG_INPUT_DISPOSITION_UGYLDIG", f"{hvor}: en disposition er et kort med nøglen {{record_key, praedikat, klasse}}")
        _krav(a["profile_id"] == kp["profile_id"], "BYG_INPUT_DISPOSITION_UGYLDIG", f"{hvor}: afgørelsen hører til en anden profil")
        p, k = noegle["praedikat"], noegle["record_key"]
        _krav(a["input_sha256"] == input_sha256(KORT, {"art": p, "noegle": k}), "BYG_INPUT_DISPOSITION_FORAELDET",
              f"{hvor}: input_sha256 er ikke kortets")
        _krav({"hovedpost": k in records, "klausul": k in occurrences, "aegteskab": VIELSE_RE.fullmatch(k) is not None}[p],
              "BYG_INPUT_DISPOSITION_UKENDT_NOEGLE", f"{hvor}: nøglen findes ikke i krydstjekkets eksport")
        try:
            ud.append(disposition_element(p, k, a["valg"]))
        except ValueError as fejl:
            raise ric.KaedeFejl("BYG_INPUT_DISPOSITION_UGYLDIG", f"{hvor}: {fejl}") from None
    return sorted(ud, key=lambda e: (_kanonisk(e["noegle"]), _kanonisk(e["grundlag"])))


def byg_input(kaede_sti: Path, *, fase1_sha: str, fase2_sha: "str | None", krydstjek_afgoerelser, krydstjek_afgoerelser_sha,
              afgoerelser: Path, afgoerelser_sha: str, psql=ric.standard_psql) -> dict:
    """{"disposition", "par", "navnepar"}: samme verificerede grundlag som kæden bruger ved porten mellem S3 og S4 (fase-hashes, S4-manifester,
    krydstjekkets eksport og afgørelsesfil), plus L1b's afgørelsespakke. KaedeFejl = intet skrevet."""
    sti = Path(kaede_sti)
    basis = sti.parent
    kaede, filer = ric._godkendt_kaede(sti, fase1_sha, fase2_sha)
    profiler = {s["navn"]: ric._profil_for_trin(basis, s) for s in kaede["steps"]}
    pakke = ric._pakke_for_kaeden(basis, kaede, profiler)
    pakke_sha = ric.package_sha256(pakke)
    placeringstrin = {}
    for s in kaede["steps"]:
        if s["klasse"] != "record_placement":
            continue
        _krav("preview_sha256" in s, "BYG_INPUT_PLACERINGSTRIN_MANGLER", f"{s['navn']}: manifestet er ikke bygget")
        try:
            rå = (basis / s["manifest"]).read_bytes()
        except OSError:
            raise ric.KaedeFejl("KAEDE_MANIFEST_AFVIGER", s["navn"]) from None
        placeringstrin[s["navn"]] = ric._tjek_manifest_bytes(rå, kaede, s, profiler[s["navn"]], pakke_sha, filer[s["manifest"]], pakke)
    _krav(ric.PREVIEW_FIL in filer, ric.GRUNDLAG_AFVIGER)
    preview = ric._laes_json(basis / ric.PREVIEW_FIL, ric.GRUNDLAG_AFVIGER, sha=filer[ric.PREVIEW_FIL])
    try:
        elementer = bim._valider_preview(preview)
    except bim.ManifestFejl:
        raise ric.KaedeFejl(ric.GRUNDLAG_AFVIGER) from None
    eksport, _ = ric._frisk_eksport(psql, kaede)
    ric._tjek_eksport(eksport, kaede, elementer)
    for i, r in enumerate(eksport["records"]):
        _krav(isinstance(r.get("occurrence_key"), str) and r["occurrence_key"], "BYG_INPUT_EKSPORT_UDEN_OCCURRENCE_KEY",
              f"records[{i}]: foraeldre_par_eksport.sql giver ikke occurrence_key")
    krydstjek_pakke = ric._laes_afgoerelser(krydstjek_afgoerelser, krydstjek_afgoerelser_sha, pakke)
    placeringer, oevrige = ric._placeringer_i_s4(placeringstrin, elementer)
    data = {"klausuler": eksport["klausuler"], "s3_navne": eksport["s3_navne"]}
    port = krydstjek_port(data, placeringer, krydstjek_pakke, oevrige)
    _krav(not port["afviger"], "BYG_INPUT_KRYDSTJEK_AABEN",
          f"{len(port['afviger'])} åbne afvigelser: afgør dem i krydstjekkets afgørelsesfil først")
    noegler = {r["occurrence_id"]: r["occurrence_key"] for r in eksport["records"]}
    try:
        par = foraeldre_par_dispositioner(data, placeringer, krydstjek_pakke, occurrence_noegler=noegler, oevrige_grundlag=oevrige)
    except ParEksportFejl as fejl:
        raise ric.KaedeFejl("BYG_INPUT_PAR_UDEN_OCCURRENCE_KEY", str(fejl)[:200]) from None
    navnepar = foraeldre_navnepar(data, placeringer, krydstjek_pakke, oevrige_grundlag=oevrige)
    _krav(isinstance(afgoerelser_sha, str) and ric.HEX64.fullmatch(afgoerelser_sha), "KAEDE_AFGOERELSER_UGYLDIG", "sha mangler")
    afg = ric._laes_json(Path(afgoerelser), "KAEDE_AFGOERELSER_UGYLDIG", sha=afgoerelser_sha)
    try:
        validate_package(afg)
    except PakkeFejl as fejl:
        raise ric.KaedeFejl("KAEDE_AFGOERELSER_UGYLDIG", str(fejl)) from None
    disposition = dispositioner_fra_afgoerelser(afg, ric._rygrad_profil(basis), eksport)
    return {"disposition": disposition, "navnepar": navnepar, "par": par}


def main(argv: "list[str] | None" = None, psql=ric.standard_psql) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--kaede", required=True, type=Path, help="kædefilen (kaede.json i fase 2-mappen)")
    p.add_argument("--fase1-sha256", required=True)
    p.add_argument("--fase2-sha256")
    p.add_argument("--krydstjek-afgoerelser", type=Path, help="krydstjekkets afgørelsesfil, som kæden brugte")
    p.add_argument("--krydstjek-afgoerelser-sha256")
    p.add_argument("--afgoerelser", required=True, type=Path, help="L1b's afgørelsespakke (redaktørens dispositioner)")
    p.add_argument("--afgoerelser-sha256", required=True)
    p.add_argument("--ud", required=True, type=Path, help="inputfilen (skrives privat, erstattes atomisk)")
    a = p.parse_args(argv)
    try:
        data = byg_input(a.kaede, fase1_sha=a.fase1_sha256, fase2_sha=a.fase2_sha256, krydstjek_afgoerelser=a.krydstjek_afgoerelser,
                         krydstjek_afgoerelser_sha=a.krydstjek_afgoerelser_sha256, afgoerelser=a.afgoerelser,
                         afgoerelser_sha=a.afgoerelser_sha256, psql=psql)
        raa = (_kanonisk(data) + "\n").encode("utf-8")
        write_private_replace(a.ud, raa)
    except (ric.KaedeFejl, PrivateIOError, OSError) as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return 2
    print(json.dumps({"status": "skrevet", "sha256": hashlib.sha256(raa).hexdigest(),
                      **{k: len(v) for k, v in data.items()}}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())

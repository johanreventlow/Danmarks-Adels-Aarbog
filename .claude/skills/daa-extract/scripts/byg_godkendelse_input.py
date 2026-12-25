#!/usr/bin/env python3
"""Skriv godkendelsens inputfil til L1b-kæden (7b L1b, Task 20h): `{"disposition": [...], "par": [...], "navnepar": [...], "grundlag": {...}}`.

Filen er `--godkendelse-input` til run_import_chain.py --rygrad; kæden læser den sha-pinnet. Tre lister, som databasen ikke har:
  - `par`: forældreparrene som `foraeldre_par`-dispositionsrækker (krydstjek_placering.foraeldre_par_dispositioner). De afledes af
    krydstjekkets eksport (foraeldre_par_eksport.sql, nu med occurrence_key pr. record), de verificerede S4-placeringer og
    krydstjekkets afgørelsesfil, som kæden selv bruger; en åben afvigelse stopper værktøjet (BYG_INPUT_KRYDSTJEK_AABEN).
  - `navnepar`: de par, der kun har et par S3-navne (ingen børneklausul). De bliver ingen dispositionsrækker. Kæden stiller et kort for hvert par
    (`venter_paa_navnepar`), før hovedgodkendelsen fryses; svaret `uden_foraelder_i_importen` ligger i L1b's pakke, ikke i denne fil. Et par, ingen
    har besvaret, giver byggeren `kun_navnepar`, så familien stopper i stedet for at barnet udelades uden besked.
  - `disposition`: redaktørens dispositioner. De hentes fra L1b's afgørelsespakke (`--afgoerelser` + sha), som kæden også læser: kort-
    afgørelser af klassen `disposition` med nøglen `{record_key: K, praedikat: P, klasse: "disposition"}`. P er
    `hovedpost` (K = record_key; valg `ikke_oprettet` | `prod_person`), `aegteskab` (K = vielse_noegle `<uuid>#<hex64>`; valg `familie` | `nn` |
    `uden_navn` | `ikke_oprettet` | `prod_person` | `hovedpost_ikke_oprettet`) eller `klausul` (K = occurrence_key; valg
    `ikke_aegteskab-<n>` | `overset_godkendt-<n>`, n = antal markører, dispositionen lukker). `input_sha256` er
    `afgoerelsespakke.input_sha256("kort", {"art": P, "noegle": K})`; en forældet sha, en ukendt nøgle eller et ukendt valg stopper
    (aldrig et gæt). Kort uden `praedikat` (slægtskortene) hører til kæden og springes over.

Værktøjet kan ikke vide, hvilke dispositioner der mangler: en manglende afgørelse viser sig i kæden som et dækningshul (red_import_daekning).
Nøgler: en hovedpost- eller klausulnøgle slås op i krydstjekkets eksport; en vielsesnøgle (`aegteskab`) tjekkes kun på formen `<uuid>#<hex64>`
(`VIELSE_RE`), ikke mod databasen (serveren tjekker heller kun formen, schema.sql, import_vielse_noegle): en forkert, men velformet nøgle
viser sig først som et dækningshul. `input_sha256` for et dispositionskort binder kun nøglen (`{art, noegle}`), ikke data; `…_FORAELDET` fanger
derfor en tastefejl i sha'en, aldrig ændrede data (record_key, occurrence_key og vielsesnøglen står fast inden for en import).
Kæden kræver desuden, at filens `disposition` er præcis dem, den afledes af afgørelsespakken, kæden kører med (`KAEDE_GODKENDELSE_INPUT_FORAELDET`),
og at krydstjekkets afgørelsesfil er den, kæden brugte ved porten før S4 (`krydstjek-bundet.json`; `BYG_INPUT_KRYDSTJEK_AFVIGER`).
`grundlag` = {import_id, krydstjek_afgoerelser_sha256} (Codex-review af #786, fund 5): kæden kræver kædens import og den krydstjekfil, porten
før S4 er bundet til (`KAEDE_GODKENDELSE_INPUT_GRUNDLAG_AFVIGER`), så en fil fra et ældre krydstjek ikke kan genbruges.
Uddata skrives privat (0600), deterministisk (sorteret, kanonisk JSON); stdout er kun antal og sha256 (rækkerne rummer record_keys).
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
import run_import_chain as ric  # noqa: E402
from afgoerelsespakke import PakkeFejl, validate_package  # noqa: E402
from krydstjek_placering import ParEksportFejl, foraeldre_navnepar, foraeldre_par_dispositioner, krydstjek_port  # noqa: E402
from private_io import PrivateIOError, write_private_replace  # noqa: E402

_krav = ric._krav
_kanonisk = ric._kanonisk
disposition_element = ric.disposition_element
dispositioner_fra_afgoerelser = ric.dispositioner_fra_afgoerelser


def byg_input(kaede_sti: Path, *, fase1_sha: str, fase2_sha: "str | None", krydstjek_afgoerelser, krydstjek_afgoerelser_sha,
              afgoerelser: Path, afgoerelser_sha: str, psql=ric.standard_psql, lokal_kopi: bool = False) -> dict:
    """{"disposition", "par", "navnepar"}: samme verificerede grundlag som kæden bruger ved porten mellem S3 og S4 (fase-hashes, S4-manifester,
    krydstjekkets eksport og afgørelsesfil), plus L1b's afgørelsespakke. KaedeFejl = intet skrevet."""
    sti = Path(kaede_sti)
    basis = sti.parent
    kaede, filer = ric._godkendt_kaede(sti, fase1_sha, fase2_sha)
    profiler = {s["navn"]: ric._profil_for_trin(basis, s) for s in kaede["steps"]}
    pakke = ric._pakke_for_kaeden(basis, kaede, profiler, lokal_kopi)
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
    flok = ric._flokform(basis, kaede)
    eksport, _ = ric._frisk_eksport(psql, kaede, flok)
    ric._tjek_eksport(eksport, kaede, elementer, flok)
    for i, r in enumerate(eksport["records"]):
        _krav(isinstance(r.get("occurrence_key"), str) and r["occurrence_key"], "BYG_INPUT_EKSPORT_UDEN_OCCURRENCE_KEY",
              f"records[{i}]: foraeldre_par_eksport.sql giver ikke occurrence_key")
    # MINDRE 3: krydstjekkets afgørelsesfil skal være den, kæden brugte ved porten før S4 (en anden fil giver andre `par`)
    _krav(ric.laes_krydstjek_bundet(basis) == (krydstjek_afgoerelser_sha if krydstjek_afgoerelser is not None else None),
          "BYG_INPUT_KRYDSTJEK_AFVIGER", "krydstjekkets afgørelsesfil er ikke den, kæden brugte ved S4 (eller kæden brugte ingen)")
    data, krydstjek_pakke = ric._krydstjek_data(eksport, ric._laes_afgoerelser(krydstjek_afgoerelser, krydstjek_afgoerelser_sha, pakke, flok, lokal_kopi))
    placeringer, oevrige = ric._placeringer_i_s4(placeringstrin, elementer)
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
    # Codex-review af #786, fund 5: filens grundlag (importen og krydstjekkets afgørelsesfil), som kæden kræver uændret ved indlæsningen
    grundlag = {"import_id": kaede["import_id"],
                "krydstjek_afgoerelser_sha256": krydstjek_afgoerelser_sha if krydstjek_afgoerelser is not None else None}
    return {"disposition": disposition, "navnepar": navnepar, "par": par, "grundlag": grundlag}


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
    p.add_argument("--lokal-kopi", action="store_true", help="læs kun fra en lokal kopi, som kædens flag (lokal_kopi.py)")
    a = p.parse_args(argv)
    try:
        ric._tjek_privat_mappe(a.kaede.parent)
        ric._brug_fejlmappe(a.kaede.parent)
        if a.lokal_kopi:
            psql, _ = ric.lokal_kopi_kald()
        data = byg_input(a.kaede, fase1_sha=a.fase1_sha256, fase2_sha=a.fase2_sha256, krydstjek_afgoerelser=a.krydstjek_afgoerelser,
                         krydstjek_afgoerelser_sha=a.krydstjek_afgoerelser_sha256, afgoerelser=a.afgoerelser,
                         afgoerelser_sha=a.afgoerelser_sha256, psql=psql, lokal_kopi=a.lokal_kopi)
        raa = (_kanonisk(data) + "\n").encode("utf-8")
        write_private_replace(a.ud, raa)
    except (ric.KaedeFejl, PrivateIOError, OSError) as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return 2
    print(json.dumps({"status": "skrevet", "sha256": hashlib.sha256(raa).hexdigest(),
                      **{k: len(v) for k, v in data.items() if k != "grundlag"}}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())

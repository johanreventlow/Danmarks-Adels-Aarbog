#!/usr/bin/env python3
"""Importens profiler til en flok-stamtavle, bygget af bogens datafil og den korrekturlæste tekst.  Ingen database og ingen modelkald.

  flok_profiler.py --bog references/udgaver/<bog>.json --kilde <id> --verificeret t.txt [--indledning i.json] --saml-orddeling o.json --ud-mappe NY

Mappen får profilerne, kildeteksten, sidekortet og `argumenter.json` med prepare_import_chain.py's argumenter.  Stdout er kun antal.
Kildens id står i hver profil, så mappen bygges igen, når kilden er oprettet i databasen.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

import build_clause_ledger
import build_import_manifest as bim
import claude_profil
import evidence_extract
import flok_s1
import kildetekst_af_ocr as ko
import reimport_profile as rp
import segment_flok
from flok_s4 import overskrifter
from private_io import write_private_new

SKABELONER = evidence_extract.REFERENCES / "reimport-profiles"
#: Bogens datafil: `noegle` er kildens importnøgle, `navn` profilernes forstavelse, `version` udtrækkets og `profilversion` profilernes.
FELTER = {"noegle", "navn", "version", "profilversion", "udgave", "titel", "aar", "citat", "slaegtskode", "personpraefiks", "relationsprofil", "klausulprofil",
          "slaegt", "skema", "linjer", "doedsgraense", "poster_i_haanden"}


class FlokProfilFejl(ValueError):
    """Beskeden er kun en kode."""


def _krav(ok: object, kode: str) -> None:
    if not ok:
        raise FlokProfilFejl(kode)


def tjek_bog(bog: dict) -> dict:
    _krav(isinstance(bog, dict) and set(bog) == FELTER, "FLOK_PROFIL_BOG_FELTER")
    _krav(set(bog["slaegt"]) == {"slug", "navn", "sorteringsnavn"} and "{page_from}" in bog["citat"] and isinstance(bog["poster_i_haanden"], bool), "FLOK_PROFIL_BOG_UGYLDIG")
    _krav(len({k for k, _ in bog["linjer"]}) == len(bog["linjer"]) > 0, "FLOK_PROFIL_BOG_LINJER")
    return bog


def byg(bog: dict, tekst: str, led: list, behold: list, kilde: int, opdeling: dict | None = None, rettelser_sha256: str | None = None) -> dict:
    """{rendition, sidekort, poster, profiler: [(plads, navn, profil)]}.  `led` er posterne fra indledningen.

    `opdeling` er segment_flok.segmenters `form` og `rettelser`, når bogen ikke har den klassiske form; `rettelser_sha256` er rettelsesfilens."""
    tjek_bog(bog)
    navn, version, opdeling = bog["navn"], bog["version"], opdeling or {}
    _krav(bool(opdeling.get("rettelser")) == bool(rettelser_sha256), "FLOK_PROFIL_RETTELSER")
    r = flok_s1.s1_poster(tekst, led, slaegtskode=bog["slaegtskode"], behold_bindestreg=behold, **opdeling)
    kildetekst, sha, n = r["kildetekst"], r["kildetekst_sha256"], len(r["poster"])
    koder = sorted(k for k, _ in bog["linjer"])
    _krav({p["linjekode"] for p in r["poster"]} == set(koder), "FLOK_PROFIL_LINJER_AFVIGER")
    cfg = {"citation_label_template": bog["citat"], "extractor_version": version, "observation_extraction_method": "deterministic_segment_v1",
           "rendition_key": f"{navn}-tekst", "rendition_kind": "ocr_text", "run_key_prefix": f"{navn}:", "schema_version": version,
           "rendition_metadata": {"edition": bog["udgave"], "kilde_sha256": hashlib.sha256(tekst.encode()).hexdigest(),
                                  "pages": [int(x) for x in re.findall(r"(?m)^### PAGE (\d+) ###$", kildetekst)]}}
    if opdeling:
        cfg["rendition_metadata"] |= {"flok_form": opdeling["form"]} | ({"flok_rettelser_sha256": rettelser_sha256} if rettelser_sha256 else {})
    base, ud = {"source_id": kilde, "profile_version": bog["profilversion"]}, []

    def add(slot, slut, **felter):
        ud.append((slot, f"{navn}-{slut}", {**base, "profile_id": f"{navn}-{slut}", **felter}))

    def skabelon(fil):
        return json.loads((SKABELONER / f"daa-2018-20-r2-{fil}.json").read_text(encoding="utf-8"))

    add("struktur", "struktur", profile_schema_version=rp.STRUCTURE_PROFILE_SCHEMA_VERSION,
        writer_config={"writer_kind": "structure", "structure_profile_version": bog["profilversion"]},
        struktur={"slaegt": bog["slaegt"], "rod": {"navn": bog["slaegt"]["navn"], "slaegtsnavn": bog["slaegt"]["navn"]},
                  "skema": {"kind": "stamtavle", "label": bog["skema"]},
                  "linjer": [{"kode": k, "canonical_label": k, "navn": linje, "sort_order": i} for i, (k, linje) in enumerate(bog["linjer"], 1)]})
    regler = claude_profil.klausulregler(claude_profil.load_profile(bog["klausulprofil"]))["version"]
    for kind, antal in (("person_post", n), ("slaegt_tekst", 1)):
        w = {**cfg, "helpost_observation_kind": kind}
        add("kilde", f"kilde-{kind}", profile_schema_version=rp.PROFILE_SCHEMA_VERSION, raw_text_sha256=sha, segment_version=version,
            writer_config=w, expected_counts={"source_evidence": antal, "person_creates": 0})
        add("klausul", f"klausul-{kind}", profile_schema_version=rp.CLAUSE_PROFILE_SCHEMA_VERSION, raw_text_sha256=sha, clause_rules_version=regler,
            segmenter_version=build_clause_ledger.segmenter_version(),
            writer_config={**w, "observation_extraction_method": "clause_segment_v1", "text_form": "folded_projection@anywhere"},
            expected_counts={"clause_evidence": antal, "source_evidence": 0, "person_creates": 0})
    forslag = [("model", "interpretation-proposal-v3", {"helpost_observation_kind": "person_post", "uafklarede_forslag": True}),
               ("slaegtstekst", "slaegt-tekst-interpretation-proposal-v3", {"helpost_observation_kind": "slaegt_tekst"})]
    if bog["poster_i_haanden"]:
        forslag.append(("haand", "interpretation-proposal-v3", {"helpost_observation_kind": "person_post", "forslag_ophav": "menneske"}))
    for slut, fil, over in forslag:
        add("forslag", f"forslag-{slut}", **{k: v for k, v in skabelon(fil).items() if k not in base and k != "profile_id"}
            | {"edition": bog["udgave"], "writer_config": {**cfg, "observation_extraction_method": "clause_segment_v1",
                                                           "schema_version": "interpretation-proposal-manifest-v1", **over}})
    alle = sorted([*led, *segment_flok.segmenter(tekst, **opdeling)["poster"]], key=lambda p: p["linjenumre"])
    antal_h = len(overskrifter(tekst, ko.omform(tekst, behold_bindestreg=behold, poster=alle), opdeling.get("form", "klassisk"))) + bool(led)
    for slot, klasse, antal, w in (("persona", "record_persona_create", n, {"helpost_observation_kind": "person_post", "persona_key_prefix": bog["personpraefiks"]}),
                                   ("header", "header_evidence", antal_h, {}), ("placering", "record_placement", n, {})):
        ekstra = {"header_profile": {"grammar": "flok", "entry_codes": koder, "run_key": f"{navn}-h", "slaegtskode": bog["slaegtskode"]}} if slot == "header" else {}
        add(slot, slot, profile_schema_version=next(s for s, k in bim.PROFILSKEMA_KLASSE.items() if k == klasse), raw_text_sha256=sha,
            writer_config={**cfg, "observation_extraction_method": "deterministic_header_v1" if slot != "persona" else cfg["observation_extraction_method"], **w},
            expected_counts={klasse: antal, "source_evidence": 0, "person_creates": 0}, **ekstra)
    for slot, fil in (("rygrad", "rygrad"), ("relationspersona", "relation-persona")):
        p = skabelon(f"{fil}-v1")
        gammel = p["writer_config"]
        meta = {**cfg["rendition_metadata"], **{k: gammel["rendition_metadata"][k] for k in ("rygrad", "relation_profile") if k in gammel["rendition_metadata"]}}
        for sted in (meta, meta.get("rygrad", {})):
            if "relation_profile" in sted:
                sted["relation_profile"] = bog["relationsprofil"]
        w = {**cfg, **{k: gammel[k] for k in ("observation_extraction_method", "schema_version")}, "rendition_metadata": meta}
        if slot == "rygrad":
            # Porten slår kun to personer sammen af sig selv ved fuldt sammenfald; med 0,7 er navnet og ét årstal nok.
            meta["rygrad"]["klynge"]["sikker"] = "1"
            w |= {"helpost_observation_kind": "person_post", "persona_key_prefix": bog["personpraefiks"], "doedsgraense": bog["doedsgraense"], "doedsregel_version": 2,
                  "uafklarede_forslag": True, "kan_leve": True, "mor_af_overskrift": True}
        add(slot, slot, profile_schema_version=p["profile_schema_version"], raw_text_sha256=sha, writer_config=w, expected_counts=p["expected_counts"])
    return {"rendition": kildetekst, "sidekort": r["sidekort"], "poster": r["poster"], "profiler": ud}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    for navn in ("bog", "verificeret", "saml-orddeling", "ud-mappe"):
        ap.add_argument(f"--{navn}", type=Path, required=True)
    ap.add_argument("--indledning", type=Path)
    ap.add_argument("--flok-form", choices=sorted(segment_flok.FORMER), help="stamtavlens opstilling (standard: klassisk)")
    ap.add_argument("--flok-rettelser", type=Path, help="rettelser til opdelingen (samme fil som segment_flok --rettelser)")
    ap.add_argument("--kilde", type=int, required=True)
    a = ap.parse_args(argv)
    laes = lambda sti: json.loads(sti.read_text(encoding="utf-8"))  # noqa: E731
    m = a.ud_mappe.absolute()
    try:
        bog = tjek_bog(laes(a.bog))
        _krav(a.flok_form or not a.flok_rettelser, "FLOK_PROFIL_RETTELSER")
        opdeling = {"form": a.flok_form, **({"rettelser": laes(a.flok_rettelser)} if a.flok_rettelser else {})} if a.flok_form else None
        ud = byg(bog, a.verificeret.read_bytes().decode("utf-8"), laes(a.indledning)["poster"] if a.indledning else [], ko.laes_orddeling(a.saml_orddeling), a.kilde,
                 opdeling, hashlib.sha256(a.flok_rettelser.read_bytes()).hexdigest() if a.flok_rettelser else None)
        _krav(not m.exists() and not m.is_symlink(), "FLOK_PROFIL_MAPPE_FINDES")
    except (ValueError, KeyError, TypeError, OSError, AttributeError) as fejl:
        print(str(fejl) if isinstance(fejl, FlokProfilFejl) else re.split(r"[ :]", str(fejl), maxsplit=1)[0] if isinstance(fejl, (flok_s1.FlokS1Fejl, ko.OmformFejl))
              else "FLOK_PROFIL_INPUT_UGYLDIG", file=sys.stderr)
        return 1
    m.mkdir(mode=0o700)
    skriv = lambda navn, x: write_private_new(m / navn, json.dumps(x, ensure_ascii=False, indent=1).encode("utf-8"))  # noqa: E731
    write_private_new(m / "rendition.txt", ud["rendition"].encode("utf-8"))
    skriv("sidekort.json", ud["sidekort"])
    arg = ["--rendition", str(m / "rendition.txt"), "--verificeret", str(a.verificeret.absolute()), "--saml-orddeling", str(a.saml_orddeling.absolute()),
           *(["--indledning", str(a.indledning.absolute())] if a.indledning else []), *(["--flok-form", a.flok_form] if a.flok_form else []),
           *(["--flok-rettelser", str(a.flok_rettelser.absolute())] if a.flok_rettelser else []), "--fortolkningsprofil", bog["klausulprofil"], "--import-key", bog["noegle"]]
    for slot, navn, profil in ud["profiler"]:
        skriv(f"{navn}.json", profil)
        arg += [f"--{slot}-profil", str(m / f"{navn}.json")]
    skriv("argumenter.json", arg)
    print(json.dumps({"poster": len(ud["poster"]), "profiler": len(ud["profiler"]), "sidekort": len(ud["sidekort"])}))
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Forbered en 7b L1a-import uden DB eller model.

Fase 1 leverer basispakken og det samlede profilsæt til red_create_import.
Fase 2 binder S1's mentions med --fra, --fase1-sha256 og --mentions. Kør kæden til og med
S2b med --stop-foer-s4. Frys derefter S3's runner_output med --fra (fase 2),
--fase2-sha256 og --s3-output. Kør to særskilte S3-importbatches, og genoptag så kæden til S4.
Hver fase bruger en ny --ud-mappe.
Skriv autorisationer i en kørselskopi af kaede.json i samme mappe.
Krydstjekket mellem S3 og S4 (7b L1b) læser fase 2's preview.json og pakke.json uændret og desuden de verificerede
S4-placeringsmanifester (kun de placeringer, S4 skriver, testes; previewets øvrige indgår i udledningen af parrene);
dets eksport køres af
run_import_chain selv mod databasen ved porten (psql; libpq-miljøet), og afgørelsesfilen
(--krydstjek-afgoerelser[-sha256]) er et flag til run_import_chain; ingen af dem hører til fasernes hash-bundne grundlag.
"""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import sys
import tempfile

import build_clause_evidence_manifest as cem
import build_clause_ledger
import build_creation_preview as s4
import build_import_manifest as bim
import build_source_evidence_manifest as sem
import build_source_evidence_rendition as rend
import claude_profil
import clause_segment
from compare_interpretation_proposal_projection import strict_json_loads
import evidence_extract
import flok_s1
import flok_s4
import haandark
import kildetekst_af_ocr
from private_io import write_private_new
import reimport_profile as rp
import run_import_chain as ric
import segment
import segment_flok
from afgoerelsespakke import PakkeFejl, SCHEMA_VERSION, input_sha256, package_sha256, validate_package


SLOTS = {
    "struktur": ("structure_create", None),
    "kilde": ("source_evidence", 2),
    "klausul": ("clause_evidence", 2),
    "persona": ("record_persona_create", 1),
    "header": ("header_evidence", 1),
    "placering": ("record_placement", 1),
}
#: Den opstilling, flokformen kræver af en Claude-profil.
KLASSISK_LAYOUT = "klassisk_stamtavle"
PERSON = sem.KATEGORI_PERSON_POST
SLAEGT = sem.KATEGORI_SLAEGT_TEKST
S3_PROFILER = ric.S3_PROFILER
#: 7b L1b (slutreview V1): rygrads- og relationsprofilen skal stå i importens profilsæt (red_authorize_import_reimport kræver det).
#: Filnavnene er kædens egne (profiler/rygrad.json, profiler/relationspersona.json); kommandolinjens slot er nøglen.
L1B_PROFILER = {"rygrad": (ric.RYGRAD_PROFIL, rp.RYGRAD_PROFILE_SCHEMA_VERSION),
                "relationspersona": (ric.RELATIONSPERSONA_PROFIL, rp.RELATION_PERSONA_PROFILE_SCHEMA_VERSION)}


class PreparationError(ValueError):
    pass


def require(condition, code):
    if not condition:
        raise PreparationError(code)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read_json(path, code):
    try:
        raw = path.read_text(encoding="utf-8")
        # Behold de almindelige JSON-tal til pakkehashen efter den strenge validering.
        strict_json_loads(raw)
        return json.loads(raw)
    except (OSError, ValueError):
        raise PreparationError(code) from None


def load_profiles(profile_paths):
    groups = {}
    seen = set()
    for slot, (cls, count) in SLOTS.items():
        paths = profile_paths[slot]
        require(len(paths) >= (count or 1), "FORBEREDELSE_PROFIL_MANGLER")
        require(count is None or len(paths) == count, "FORBEREDELSE_PROFIL_ANTAL_AFVIGER")
        group = []
        for path in paths:
            require(path.is_file(), "FORBEREDELSE_PROFIL_MANGLER")
            profile = rp.load_profile(path)
            require(bim.PROFILSKEMA_KLASSE.get(profile["profile_schema_version"]) == cls,
                    "FORBEREDELSE_PROFIL_KLASSE_AFVIGER")
            pid = profile["profile_id"]
            require(pid not in seen, "FORBEREDELSE_PROFIL_DUBLET")
            seen.add(pid)
            group.append(profile)
        groups[cls] = sorted(group, key=lambda p: p["profile_id"])
    profiles = [p for group in groups.values() for p in group]
    require(len({p["source_id"] for p in profiles}) == 1, "FORBEREDELSE_KILDE_AFVIGER")
    return groups, profiles


def by_observation_kind(profiles):
    by_kind = {bim.kaedeprofil(p)["fordeling"]["observation_kind"]: p for p in profiles}
    require(len(by_kind) == len(profiles), "MANIFEST_ELEMENT_FLERE_PROFILER")
    require(set(by_kind) == {PERSON, SLAEGT}, "MANIFEST_ELEMENT_UDEN_PROFIL")
    return by_kind


def s3_profile_files(paths, package, source_profiles, l1b=None):
    """Profilsættet til red_create_import omfatter også de særskilte S3-batches og, hvis `l1b` ({slot: sti}) er givet, L1b-profilerne."""
    code = "FORBEREDELSE_S3_PROFIL_AFVIGER"
    profiles = [rp.load_profile(path, allow_proposal=True) for path in paths]
    kinds = {ric.s3_plads(p["writer_config"]): p for p in profiles}
    slots = ric.s3_filer(ric.S3_HAAND in kinds)
    require(len(kinds) == len(profiles) and kinds.keys() == slots.keys(), code)
    source = by_observation_kind(source_profiles)
    registered = list(package["profiles"])
    files = {}
    for slot, path in slots.items():
        p = kinds[slot]
        kind = p["writer_config"]["helpost_observation_kind"]
        require(p["source_id"] == source[kind]["source_id"] and p.get("operation") == "interpretation_proposal"
                and all(b["profile_id"] != p["profile_id"] for b in registered), code)
        writer, s1_writer = p["writer_config"], source[kind]["writer_config"]
        require(all(writer[k] == s1_writer[k] for k in ("rendition_key", "rendition_kind"))
                and writer["rendition_metadata"].get("tekstaar_regel")
                == s1_writer["rendition_metadata"].get("tekstaar_regel"), code)
        registered.append({k: p[k] for k in ("profile_id", "profile_sha256")})
        files[path] = s4.preview_bytes({k: v for k, v in p.items() if k != "profile_sha256"})
    for slot, path in (l1b or {}).items():
        navn, skema = L1B_PROFILER[slot]
        p = rp.load_profile(path)
        require(p["profile_schema_version"] == skema and p["source_id"] == source[PERSON]["source_id"]
                and all(b["profile_id"] != p["profile_id"] for b in registered), "FORBEREDELSE_L1B_PROFIL_AFVIGER")
        if slot == "rygrad":
            # Dødsregel 2 bygger på krydstjekket, og kun sammen med den må poster holdes uden for modellen.
            v2 = "doedsregel_version" in p["writer_config"]
            require(("uafklarede_forslag" in kinds[PERSON]["writer_config"]) == v2 and (v2 or ric.S3_HAAND not in kinds),
                    "FORBEREDELSE_S3_PROFILVALG_AFVIGER")
        registered.append({k: p[k] for k in ("profile_id", "profile_sha256")})
        files[navn] = s4.preview_bytes({k: v for k, v in p.items() if k != "profile_sha256"})
    files[ric.IMPORT_PROFILER_FIL] = s4.preview_bytes(registered)
    return files


def l1b_paths(args):
    """De to L1b-profiler (begge eller ingen) fra kommandolinjen."""
    given = {slot: getattr(args, slot + "_profil") for slot in L1B_PROFILER}
    require(all(given.values()) or not any(given.values()), "FORBEREDELSE_L1B_PROFIL_AFVIGER")
    return given if all(given.values()) else None


def s3_record_kinds(elements):
    return {e["noegle"]["record_key"]: e["grundlag"]["category"]
            for e in elements if e["dependency_class"] == "source_evidence"}


def freeze_s3(previous, paths, fase2_sha):
    code = "FORBEREDELSE_S3_OUTPUT_UGYLDIG"
    _, approved = ric.laes_grundlag(previous / ric.FASE2_GRUNDLAG, fase2_sha, "FORBEREDELSE_FASE2_AFVIGER")
    profile_code = "FORBEREDELSE_S3_FORSLAGSPROFIL_AFVIGER"
    profiles = {}
    for slot, path in ric.s3_filer(ric.S3_HAAND_FIL in approved).items():
        # Fase 2 binder hele den kanonisk skrevne profilfil, inklusive afvisningsreglen.
        require(path in approved, profile_code)
        profile = ric._laes_json(previous / path, profile_code, sha=approved[path])
        profile["profile_sha256"] = rp.canonical_json_sha256(profile["writer_config"])
        profiles[slot] = profile
    chain = ric.laes_kaede(previous / "kaede.json")
    require(all((previous / s["manifest"]).is_file() and "preview_sha256" in s for s in chain["steps"]), code)
    package = read_json(previous / "pakke.json", code)
    validate_package(package)
    preview = bim._valider_preview(read_json(previous / "preview.json", code))
    kinds = s3_record_kinds(preview)
    registered = read_json(previous / ric.IMPORT_PROFILER_FIL, code)
    s3_registered = package["profiles"] + [{k: p[k] for k in ("profile_id", "profile_sha256")} for p in profiles.values()]
    # L1b's profiler er registreret på importen, når de er bundet i den godkendte fase 2, men hører ikke til S3-pakken: de afgøres i L1b's egen pakke.
    l1b = []
    for navn, skema in L1B_PROFILER.values():
        if navn in approved:
            p = ric._laes_json(previous / navn, code, sha=approved[navn])
            require(isinstance(p, dict) and p.get("profile_schema_version") == skema and isinstance(p.get("writer_config"), dict), code)
            l1b.append({"profile_id": p.get("profile_id"), "profile_sha256": rp.canonical_json_sha256(p["writer_config"])})
    require(len(l1b) in (0, len(L1B_PROFILER)) and registered == s3_registered + l1b and not package["runner_output"], code)
    rows, slots = {}, {}
    for path in paths:
        result = read_json(path, code)
        require(isinstance(result, dict) and isinstance(result.get("runner_output"), list)
                and result.get("valgregel") == "to-terra-sol"
                and isinstance(result.get("manifest_sha256"), str)
                and bim.HEX64.fullmatch(result["manifest_sha256"]), code)
        for row in result["runner_output"]:
            require(isinstance(row, dict) and isinstance(row.get("noegle"), dict), code)
            key = row["noegle"].get("record_key")
            require(isinstance(key, str) and key in kinds and key not in rows, code)
            # Et menneskes læsning hører altid til håndens profil, og modellens svar aldrig.
            slots[key] = ric.S3_HAAND if row.get("model") == haandark.MODEL and kinds[key] == PERSON else kinds[key]
            require(slots[key] in profiles and (row.get("model") == haandark.MODEL) == (slots[key] == ric.S3_HAAND), code)
            rows[key] = {**row, "profile_id": profiles[slots[key]]["profile_id"],
                         "runner_manifest_sha256": result["manifest_sha256"]}
    require(rows.keys() == kinds.keys() and set(slots.values()) == profiles.keys(), "FORBEREDELSE_S3_OUTPUT_DAEKNING_AFVIGER")
    frozen = {**package, "profiles": s3_registered, "runner_output": [rows[key] for key in sorted(rows)]}
    ukendte = [row.get("antal_ukendte_praedikater") for row in rows.values()]
    require(all(type(n) is int and n >= 0 for n in ukendte), "FORBEREDELSE_S3_PRAEDIKATTAELLING_UGYLDIG")
    frozen["antal_ukendte_praedikater"] = sum(ukendte)
    v3_slots = {slot for slot, profile in profiles.items()
                if (profile.get("afvisningsregel") or {}).get("tilstand") == rp.OMSKRIV_STAVEVARIANTER}
    if v3_slots:
        omskrevne = [row.get("antal_omskrevne_praedikater") for key, row in rows.items() if slots[key] in v3_slots]
        require(all(type(n) is int and n >= 0 for n in omskrevne), "FORBEREDELSE_S3_OMSKRIVNINGSTAELLING_UGYLDIG")
        frozen["antal_omskrevne_praedikater"] = sum(omskrevne)
    validate_package(frozen)
    return frozen


def review_element(cls, ground):
    key = {"record_key": ground["source_record_key"]}
    if cls != "source_evidence":
        key["klasse"] = cls
    return {"dependency_class": cls, "noegle": key, "art": s4.ART, "grundlag": ground}


def clause_elements(profile, operations, text, rules):
    version = build_clause_ledger.segmenter_version()
    require(version == profile["segmenter_version"], "LEDGER_SEGMENTER_VERSION_MISMATCH")
    require(rules["version"] == profile["clause_rules_version"], "LEDGER_RULES_VERSION_MISMATCH")
    records = []
    for op in operations:
        result = clause_segment.build_record_ledger(op["source_record_key"], op["element_id"], op["verbatim_text"], rules)
        require(not result["gap_violations"], "FORBEREDELSE_KLAUSUL_MELLEMRUM_UGYLDIGT")
        records.append({
            "record_key": op["source_record_key"],
            "parent_char_from": op["source_span"]["char_from"],
            "parent_char_to": op["source_span"]["char_to"],
            "parent_verbatim_sha256": op["verbatim_sha256"],
            "rendition_content_sha256": op["rendition_content_sha256"],
            "rules_version": rules["version"],
            "ledger_sha256": result["ledger_sha256"],
            "clauses": result["clauses"],
        })
    ledger = {"schema_version": cem.LEDGER_SCHEMA_VERSION, "rules_version": rules["version"],
              "segmenter_version": version, "gap_charset": rules["gap_charset"], "records": records}
    # Den eksisterende bygger oversætter relative klausulspænd til renditionsspænd.
    manifest = cem.build_manifest(profile, ledger, text, sha(s4.preview_bytes(ledger)))
    return [review_element("clause_evidence", {key: op[key] for key in bim.CLAUSE_NOEGLER})
            for op in manifest["operations"]]


def clause_rules(profile_id):
    """Klausulreglerne: fra ekstraktionsprofilen, eller fra den regelfil, en Claude-profil peger på."""
    if profile_id not in json.loads(claude_profil.PROFILER.read_text(encoding="utf-8"))["profiles"]:
        return evidence_extract.load_profile(profile_id).get("clause_rules")
    require(claude_profil.load_profile(profile_id)["layout"] == KLASSISK_LAYOUT, "FORBEREDELSE_KLAUSULREGLER_MANGLER")
    return claude_profil.klausulregler(claude_profil.load_profile(profile_id))


def _build_preview_flok(groups, args):
    """Forhåndsvisningen for en flok-stamtavle: poster, nøgler og overskrifter læses af den korrekturlæste tekst, og kildeteksten, den
    giver, skal være renditionen, byte for byte.  Slægtsteksten er teksten foran stamtavlen."""
    data = args.rendition.read_bytes()
    structure, = groups["structure_create"]
    header, = groups["header_evidence"]
    source = by_observation_kind(groups["source_evidence"])
    clause = by_observation_kind(groups["clause_evidence"])
    config = source[PERSON]["writer_config"]
    non_structure = [p for cls, group in groups.items() if cls != "structure_create" for p in group]
    require(not any("segment_profile" in p for p in non_structure), "FORBEREDELSE_SEGMENTPROFIL_AFVIGER")
    require(all(p["raw_text_sha256"] == sha(data) for p in non_structure)
            and all(p["writer_config"][key] == config[key] for p in non_structure
                    for key in ("rendition_key", "rendition_kind", "rendition_metadata")), "FORBEREDELSE_RENDITION_AFVIGER")
    raw = args.verificeret.read_bytes()
    metadata = config["rendition_metadata"]
    require(metadata.get("kilde_sha256") == sha(raw), "FORBEREDELSE_KILDETEKST_AFVIGER")
    # En glemt form eller rettelsesfil kan give de samme poster med andre forældre, så profilen siger, hvad der hører til.
    require(metadata.get("flok_form", "klassisk") == (args.flok_form or "klassisk")
            and metadata.get("flok_rettelser_sha256") == (sha(args.flok_rettelser.read_bytes()) if args.flok_rettelser else None),
            "FORBEREDELSE_OPSTILLING_AFVIGER")
    verificeret = raw.decode("utf-8")
    indledning = read_json(args.indledning, "FORBEREDELSE_INDLEDNING_UGYLDIG")["poster"] if args.indledning else []
    behold = kildetekst_af_ocr.laes_orddeling(args.saml_orddeling)
    kode = header["header_profile"]["slaegtskode"]
    opstilling = {"form": args.flok_form or "klassisk",
                  "rettelser": read_json(args.flok_rettelser, "FORBEREDELSE_RETTELSER_UGYLDIG") if args.flok_rettelser else None}
    resultat = flok_s1.s1_poster(verificeret, indledning, slaegtskode=kode, behold_bindestreg=behold, **opstilling)
    text = resultat["kildetekst"]
    require(text.encode("utf-8") == data, "FORBEREDELSE_KILDETEKST_AFVIGER")
    for profile in source.values():
        rend.check_page_markers(data, rend.profile_pages(profile))
    s1_person = sem.build_manifest(source[PERSON], data, resultat["poster"])
    require(not flok_s1.sideafvigelser(s1_person, text), "SOURCE_EVIDENCE_PAGE_MISMATCH")
    s1_slaegt = sem.build_manifest(source[SLAEGT], data, [], slaegt_tekster=[
        flok_s1.slaegtstekst(text, structure["struktur"]["slaegt"]["slug"], stamtavle_fra=resultat.get("stamtavle_fra"))])
    preview_s4 = flok_s4.build_preview(verificeret=verificeret, indledning=indledning, slaegtskode=kode, behold_bindestreg=behold,
                                       source_evidence_manifest=s1_person, header_profile=header, structure_profiles=[structure], **opstilling)
    return _collect_elements(groups, clause, s1_person, s1_slaegt, text, preview_s4, args)


def build_preview(groups, args):
    header, = groups["header_evidence"]
    flok = header["header_profile"]["grammar"] == rp.FLOK_FORM
    require(flok == (args.verificeret is not None), "FORBEREDELSE_SEGMENTPROFIL_AFVIGER")
    if flok:
        return _build_preview_flok(groups, args)
    data = args.rendition.read_bytes()
    text = data.decode("utf-8")
    structures = groups["structure_create"]
    non_structure = [p for cls, group in groups.items() if cls != "structure_create" for p in group]
    rendition_sha = sha(data)
    require(all(p["raw_text_sha256"] == rendition_sha for p in non_structure), "FORBEREDELSE_RENDITION_AFVIGER")
    source = by_observation_kind(groups["source_evidence"])
    clause = by_observation_kind(groups["clause_evidence"])
    grammar = source[PERSON].get("segment_profile")
    segment_profile = segment.UDGAVE_PROFILER.get(grammar, {})
    require(segment_profile.get("segmenter") is segment._segment_stamtavle_generel
            and header["header_profile"]["grammar"] == grammar
            and all(p.get("segment_profile") == grammar for p in (*source.values(), *clause.values())),
            "FORBEREDELSE_SEGMENTPROFIL_AFVIGER")
    config = source[PERSON]["writer_config"]
    require(all(p["writer_config"][key] == config[key]
                for p in non_structure for key in ("rendition_key", "rendition_kind", "rendition_metadata")),
            "FORBEREDELSE_RENDITION_AFVIGER")
    for profile in source.values():
        rend.check_page_markers(data, rend.profile_pages(profile))
    tree = rend.restrict_to_pages(text, rend.parse_sider(args.stamtavle_sider))
    posts, summary = segment.segmenter_stamtavle_generel(tree.splitlines(), segment_profile)
    require(not summary["ulaeste_overskrifter"], "FORBEREDELSE_SEGMENTERING_ULAEST")
    texts = read_json(args.slaegt_tekster, "FORBEREDELSE_TEKSTER_UGYLDIGE")
    require(isinstance(texts, list) and all(isinstance(t, dict) and isinstance(t.get("slaegt_slug"), str)
                                          for t in texts), "FORBEREDELSE_TEKSTER_UGYLDIGE")
    slugs = {p["struktur"]["slaegt"]["slug"] for p in structures}
    text_slugs = {t["slaegt_slug"] for t in texts}
    require(text_slugs <= slugs, "FORBEREDELSE_RECORD_UKENDT")
    require(text_slugs == slugs, "SOURCE_EVIDENCE_COUNT_MISMATCH")
    s1_person = sem.build_manifest(source[PERSON], data, posts)
    s1_slaegt = sem.build_manifest(source[SLAEGT], data, [], slaegt_tekster=texts)
    preview_s4 = s4.build_preview(rendition_bytes=data, segment_profile=segment_profile, posts=posts,
                                  source_evidence_manifest=s1_person, header_profile=header, structure_profiles=structures)
    return _collect_elements(groups, clause, s1_person, s1_slaegt, text, preview_s4, args)


def _collect_elements(groups, clause, s1_person, s1_slaegt, text, preview_s4, args):
    """Kædens elementer; ens for alle opdelinger."""
    rules = clause_rules(args.fortolkningsprofil)
    require(rules, "FORBEREDELSE_KLAUSULREGLER_MANGLER")
    elements = [bim.element_fra_strukturprofil(p, source_id=p["source_id"]) for p in groups["structure_create"]]
    for kind, manifest in ((PERSON, s1_person), (SLAEGT, s1_slaegt)):
        operations = manifest["operations"]
        elements.extend(review_element("source_evidence", {key: op[key] for key in (*bim.KILDE_FELTER, "category")})
                        for op in operations)
        elements.extend(clause_elements(clause[kind], operations, text, rules))
    elements.extend(review_element("record_persona_create", {
        "source_record_key": op["source_record_key"], "mention_text_sha256": op["verbatim_sha256"],
    }) for op in s1_person["operations"])
    elements.extend(preview_s4["elementer"])
    return {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": sorted(elements, key=bim._element_key)}


def bind_mentions(preview, path, *, import_id, source_id):
    export = read_json(path, "FORBEREDELSE_MENTION_UGYLDIG")
    require(isinstance(export, dict) and set(export) == {"import_id", "source_id", "mentions"}
            and isinstance(export["mentions"], list), "FORBEREDELSE_MENTION_UGYLDIG")
    require(export["import_id"] == import_id and type(export["source_id"]) is int
            and export["source_id"] == source_id, "FORBEREDELSE_MENTION_GRUNDLAG_AFVIGER")
    targets = {e["noegle"]["record_key"]: e for e in preview["elementer"]
               if e["dependency_class"] == "record_persona_create"}
    ids = set()
    by_record = {}
    for row in export["mentions"]:
        require(isinstance(row, dict) and set(row) == {"record_key", "mention_id"}
                and isinstance(row["record_key"], str) and bim._uuid(row["mention_id"]),
                "FORBEREDELSE_MENTION_UGYLDIG")
        key, mention = row["record_key"], row["mention_id"]
        require(key in targets, "FORBEREDELSE_MENTION_UKENDT")
        require(key not in by_record and mention not in ids, "FORBEREDELSE_MENTION_DUBLET")
        by_record[key] = mention
        ids.add(mention)
    require(by_record.keys() == targets.keys(), "FORBEREDELSE_MENTION_MANGLER")
    for key, element in targets.items():
        element["database"] = {"mention_id": by_record[key]}


def build_package(preview, profiles, import_key):
    elements = bim._valider_preview(preview)
    categories = {e["noegle"]["record_key"]: e["grundlag"]["category"]
                  for e in elements if e["dependency_class"] == "source_evidence"}
    owners = {cls: [p for p in profiles if p["klasser"] == [cls]] for cls in ric.KAEDE_KLASSER}
    counts = Counter()
    decisions = []
    for e in elements:
        cls = e["dependency_class"]
        require(cls in owners, "MANIFEST_KLASSE_UKENDT")
        if "record_key" in e["noegle"]:
            require(e["noegle"]["record_key"] in categories, "FORBEREDELSE_RECORD_UKENDT")
        matches = bim.matchende_profiler(e, owners[cls], categories)
        require(matches, "MANIFEST_ELEMENT_UDEN_PROFIL")
        require(len(matches) == 1, "MANIFEST_ELEMENT_FLERE_PROFILER")
        pid = matches[0]["profile_id"]
        counts[pid] += 1
        if bim.NOEGLEKONTRAKT[cls]["kraever_afgoerelse"]:
            decisions.append({"art": e["art"], "noegle": e["noegle"], "valg": "ja", "profile_id": pid,
                              "input_sha256": input_sha256(e["art"], e["grundlag"]),
                              "begrundelse": "Maskinelt ja. Projektejeren godkender pakken samlet ved sha i Task 13."})
    for p in profiles:
        count_key = bim.TAELLING[p["klasser"][0]]
        actual = {count_key: counts[p["profile_id"]]}
        require(all(actual.get(key, 0) == expected for key, expected in p["expected_counts"].items()),
                "MANIFEST_TAELLING_AFVIGER")
    return {"schema_version": SCHEMA_VERSION, "import_key": import_key, "runner_output": [], "afgoerelser": decisions,
            "profiles": [{k: p[k] for k in ("profile_id", "profile_sha256")} for p in profiles]}


def build_files(preview, pkg, raw_profiles, profiles, import_id, *, bound, haand=False):
    ready = [p["profile_id"] for p in profiles if bound or p["klasser"] != ["record_persona_create"]]
    manifests = {p["profile_id"]: m for p, m in
                 bim.build_manifests(pkg, profiles, preview, import_id=import_id, kun_profiler=ready)}

    steps = []
    files = {"preview.json": s4.preview_bytes(preview), "pakke.json": s4.preview_bytes(pkg)}
    # Filnavne er bestemt af den kanoniske trinorden og indeholder ingen profil- eller recordnavne.
    for index, (p, raw) in enumerate(zip(profiles, raw_profiles), 1):
        pid = p["profile_id"]
        cls = p["klasser"][0]
        profile_path, manifest_path = f"profiler/{index:02}.json", f"manifester/{index:02}.json"
        files[profile_path] = s4.preview_bytes({k: v for k, v in raw.items() if k != "profile_sha256"})
        step = {"navn": f"{index:02}-{cls}", "klasse": cls, "profil": profile_path, "manifest": manifest_path}
        if pid in manifests:
            manifest = manifests[pid]
            files[manifest_path] = s4.preview_bytes(manifest)
            step["preview_sha256"] = manifest["provenance"]["database_preview_sha256"]
        steps.append(step)
    files["kaede.json"] = s4.preview_bytes({"schema_version": ric.SCHEMA_VERSION, "import_id": import_id,
                                            "pakke": "pakke.json", "steps": steps, "s3_profiler": ric.s3_filer(haand)})
    return files


def flok_inputs(args):
    return args.verificeret, args.indledning, args.saml_orddeling, args.flok_form, args.flok_rettelser


def prepare(args):
    paths = {slot: getattr(args, slot + "_profil") for slot in SLOTS}
    initial = (args.rendition, args.import_key, args.import_id)
    if args.fra is None:
        texts = (args.slaegt_tekster, args.stamtavle_sider)
        # Flokformen læser selv poster og slægtstekst af den korrekturlæste tekst.
        require(all(texts) and not any(flok_inputs(args)) or args.verificeret and not any(texts), "FORBEREDELSE_ARGUMENT_UGYLDIG")
        require(all(initial) and args.import_key.strip() and args.mentions is None
                and args.fase1_sha256 is None, "FORBEREDELSE_ARGUMENT_UGYLDIG")
        require(len(args.forslag_profil) >= len(S3_PROFILER), "FORBEREDELSE_S3_PROFIL_AFVIGER")
        groups, raw = load_profiles(paths)
        profiles = [bim.kaedeprofil(p) for p in raw]
        preview = build_preview(groups, args)
        package = build_package(preview, profiles, args.import_key)
        files = build_files(preview, package, raw, profiles, args.import_id, bound=False, haand=len(args.forslag_profil) > len(S3_PROFILER))
        files.update(s3_profile_files(args.forslag_profil, package, groups["source_evidence"], l1b_paths(args)))
        files[ric.FASE1_GRUNDLAG] = ric.grundlag_bytes(files)
    else:
        require(not any((*initial, args.slaegt_tekster, args.stamtavle_sider, *flok_inputs(args))) and not any(paths.values()) and not args.forslag_profil and l1b_paths(args) is None
                and args.mentions is not None,
                "FORBEREDELSE_ARGUMENT_UGYLDIG")
        preview, files = resume(args.fra, args.mentions, args.fase1_sha256)
    return files, Counter(e["dependency_class"] for e in preview["elementer"])


def prepare_profile_set(args):
    """Profilsættet skal ligge klar, før import-id'et oprettes i databasen."""
    require(not any((args.fra, args.rendition, args.slaegt_tekster, args.stamtavle_sider,
                    args.import_key, args.import_id, args.mentions, args.s3_output, args.fase1_sha256, *flok_inputs(args))),
            "FORBEREDELSE_ARGUMENT_UGYLDIG")
    groups, raw = load_profiles({slot: getattr(args, slot + "_profil") for slot in SLOTS})
    base = {"profiles": [{k: p[k] for k in ("profile_id", "profile_sha256")} for p in raw]}
    return s3_profile_files(args.forslag_profil, base, groups["source_evidence"], l1b_paths(args))


def resume(previous, mentions, fase1_sha):
    code = "FORBEREDELSE_FASE1_AFVIGER"
    chain = ric.laes_kaede(previous / "kaede.json")
    require(not any("authorization" in step for step in chain["steps"]), "FORBEREDELSE_BRUG_KOERSELSKOPI")
    fase1_raw, approved = ric.laes_grundlag(previous / ric.FASE1_GRUNDLAG, fase1_sha, code)
    ric.tjek_filer(previous, approved, code)
    paths = {slot: [] for slot in SLOTS}
    slots = {cls: slot for slot, (cls, _) in SLOTS.items()}
    for index, step in enumerate(chain["steps"], 1):
        path = f"profiler/{index:02}.json"
        require(step["profil"] == path, code)
        paths[slots[step["klasse"]]].append(previous / path)
    groups, raw = load_profiles(paths)
    profiles = [bim.kaedeprofil(p) for p in raw]
    preview = read_json(previous / "preview.json", code)
    package = read_json(previous / "pakke.json", code)
    require(isinstance(package, dict) and isinstance(package.get("import_key"), str), code)
    require(package == build_package(preview, profiles, package["import_key"]), code)
    import_id = chain["import_id"]
    haand = (previous / ric.S3_HAAND_FIL).is_file()
    before = build_files(preview, package, raw, profiles, import_id, bound=False, haand=haand)
    s3_paths = [previous / path for path in ric.s3_filer(haand).values()]
    require(all(path.is_file() for path in s3_paths), code)
    l1b = {slot: previous / navn for slot, (navn, _) in L1B_PROFILER.items() if (previous / navn).is_file()}
    require(len(l1b) in (0, len(L1B_PROFILER)), code)
    proposal_files = s3_profile_files(s3_paths, package, groups["source_evidence"], l1b or None)
    before.update(proposal_files)
    require(ric.grundlag_bytes(before) == fase1_raw, code)
    bind_mentions(preview, mentions, import_id=import_id, source_id=profiles[0]["source_id"])
    kinds = s3_record_kinds(preview["elementer"])
    for kind in S3_PROFILER:
        proposal_files[f"s3-{kind}-records.json"] = s4.preview_bytes(
            sorted(key for key, actual in kinds.items() if actual == kind))
    files = {**build_files(preview, package, raw, profiles, import_id, bound=True, haand=haand), **proposal_files,
             ric.FASE1_GRUNDLAG: fase1_raw}
    files[ric.FASE2_GRUNDLAG] = ric.grundlag_bytes(files)
    return preview, files


def write_outputs(output, files):
    require(not output.exists() and not output.is_symlink(), "FORBEREDELSE_UD_FINDES")
    ric._tjek_privat_mappe(output)
    # Hele leverancen flyttes først på plads, efter at alle filer er skrevet.
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        staging = Path(temp) / "artefakter"
        staging.mkdir(mode=0o700)
        for name, data in files.items():
            dest = staging / name
            dest.parent.mkdir(mode=0o700, exist_ok=True)
            write_private_new(dest, data)
        require(not output.exists() and not output.is_symlink(), "FORBEREDELSE_UD_FINDES")
        staging.rename(output)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0],
                                     epilog="Skriv autorisationer i en kopi af kaede.json i samme mappe.")
    parser.add_argument("--rendition", type=Path)
    parser.add_argument("--stamtavle-sider", help="Absolutte PDF-sider, fx 2-4")
    parser.add_argument("--slaegt-tekster", type=Path)
    parser.add_argument("--verificeret", type=Path, help="Flokformen: den korrekturlæste tekst (i stedet for sider og slægtstekster)")
    parser.add_argument("--indledning", type=Path, help="Flokformen: poster fra indledningen")
    parser.add_argument("--saml-orddeling", type=Path, help="Flokformen: orddelingsvalget, kildeteksten er lavet med")
    parser.add_argument("--flok-form", choices=sorted(segment_flok.FORMER), help="Flokformen: stamtavlens opstilling (standard: klassisk)")
    parser.add_argument("--flok-rettelser", type=Path, help="Flokformen: rettelser til opdelingen (samme fil som segment_flok --rettelser)")
    parser.add_argument("--fortolkningsprofil", default="daa-2018-20-r2-v1", help="Profil-id for klausulreglerne")
    parser.add_argument("--import-id")
    parser.add_argument("--import-key")
    parser.add_argument("--fra", type=Path, help="Oprindelig ud-mappe med den urørte kaede.json")
    parser.add_argument("--fase1-sha256", help="Godkendt SHA-256 for fase1-grundlag.json (påkrævet med --mentions)")
    parser.add_argument("--fase2-sha256", help="Godkendt SHA-256 for fase2-grundlag.json (påkrævet med --s3-output)")
    parser.add_argument("--mentions", type=Path)
    parser.add_argument("--forslag-profil", type=Path, action="append", default=[],
                        help="Angiv begge S3-profiler i fase 1, og håndens som den tredje, når poster er tastet ind")
    parser.add_argument("--kun-profiler", action="store_true", help="Byg profilsættet før red_create_import")
    parser.add_argument("--s3-output", type=Path, action="append", default=[],
                        help="Frys runner_output fra hvert S3-bundt, med --fra FASE2")
    parser.add_argument("--ud-mappe", type=Path, required=True, help="Ny mappe under en eksisterende forælder")
    for slot in SLOTS:
        parser.add_argument(f"--{slot}-profil", type=Path, action="append", default=[])
    for slot in L1B_PROFILER:
        parser.add_argument(f"--{slot}-profil", type=Path, help="L1b-profil (begge eller ingen), med i importens profilsæt i fase 1")
    args = parser.parse_args(argv)
    try:
        require(args.s3_output or args.fase2_sha256 is None, "FORBEREDELSE_ARGUMENT_UGYLDIG")
        if args.kun_profiler:
            files, counts = prepare_profile_set(args), {}
        elif args.s3_output:
            require(args.fra is not None and not any((args.rendition, args.slaegt_tekster, args.stamtavle_sider,
                    args.import_key, args.import_id, args.mentions, args.forslag_profil, args.fase1_sha256, *flok_inputs(args),
                    *(getattr(args, slot + "_profil") for slot in (*SLOTS, *L1B_PROFILER)))), "FORBEREDELSE_ARGUMENT_UGYLDIG")
            package = freeze_s3(args.fra, args.s3_output, args.fase2_sha256)
            write_outputs(args.ud_mappe, {"s3-pakke.json": s4.preview_bytes(package)})
            print(json.dumps({"antal": len(package["runner_output"]), "package_sha256": package_sha256(package)}))
            return 0
        else:
            files, counts = prepare(args)
        write_outputs(args.ud_mappe, files)
    except (PreparationError, bim.ManifestFejl, PakkeFejl, rp.ProfileError, sem.ManifestError, cem.BuildError,
            rend.RenditionError, s4.PreviewError, flok_s1.FlokS1Fejl, flok_s4.FlokS4Fejl, kildetekst_af_ocr.OmformFejl,
            claude_profil.ClaudeProfilFejl, evidence_extract.ExtractionError, ric.KaedeFejl) as error:
        # Payloadtekster og editionsnøgler hører kun til i artefakterne.
        print(re.split(r"[ :]", str(error), maxsplit=1)[0], file=sys.stderr)
        return 2
    except (OSError, UnicodeError):
        print("FORBEREDELSE_IO_FEJL", file=sys.stderr)
        return 2
    except (ValueError, KeyError, TypeError, AttributeError):
        print("FORBEREDELSE_INPUT_UGYLDIG", file=sys.stderr)
        return 2
    print(json.dumps({"antal": counts, "sha256": {name: sha(data) for name, data in files.items()}}, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())

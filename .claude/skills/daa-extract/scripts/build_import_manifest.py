#!/usr/bin/env python3
"""Generel manifestbygger for en import (trin 7b L0, Task 11).

Bygger et lukket, ikke-autoriserende reimport-manifest, som apply_reimport.R kan
udføre, ud fra tre input. Ingen database, intet netværk, ingen model.

Design
------
- **Afgørelsespakken** (tools/afgoerelsespakke) bærer afgørelser, ikke indhold.
- **Profilen** er et lukket objekt::

      {"source_id": <int, 1 ≤ source_id ≤ 2147483647 (runnerens R-integer)>,
       "profile_id": <skriverprofil>, "profile_sha256": <hex64>,
       "profiles": [{"profile_id", "profile_sha256"}, …]}   # valgfri, øvrige profiler

  Skriverprofilen bliver manifestets ``source``. Alle profilernes sha'er er
  ``aktuelle_profiler`` ved afspilningen.
- **Databasepreviewet** bærer indholdet::

      {"schema_version": PREVIEW_SCHEMA_VERSION,
       "elementer": [{"noegle", "art", "dependency_class", "grundlag", "database"?}]}

  ``noegle`` har samme nøglefelter som pakken. ``grundlag`` er alt det indhold,
  payloaden bygges af, og det hashes med ``input_sha256(art, grundlag)``. Et
  ændret grundlag gør derfor afgørelsen forældet. ``database`` rummer
  databasegenererede id'er (fx placeringens uuid). De hashes ikke, så en
  afgørelse truffet på en kopi ikke forældes i prod, hvor id'erne er andre.

Gangen i ``build_manifest``:

1. Import-id'et, profilen, pakken og previewet valideres. Hvert previewelement
   skal have en kendt ``dependency_class`` (ellers ``MANIFEST_KLASSE_UKENDT``,
   også når valget er »nej«) og en nøgle med kun de tilladte nøglefelter.
2. ``aktuelle_input`` = {afgoerelse_noegle_tekst(art, noegle): input_sha256(art,
   grundlag)} for alle previewelementer. ``replay`` kaldes altid med profilens
   sha'er. Forældede afgørelser, pakkeprofiler som afviger fra profilen
   (også når ingen afgørelse bruger dem), og en skriverprofil, som ikke står
   i pakken med samme sha, stopper bygningen med
   ``MANIFEST_FORAELDEDE_AFGOERELSER``. Undtagelsen bærer kortene
   (``foraeldede``, ``profilafvigelser``); kalderen skriver dem.
3. Et previewelement uden afgørelse stopper med ``MANIFEST_ELEMENT_UAFGJORT``.
4. ``valg`` er lukket: ``SKRIV_VALG`` ("ja", "ok") giver en operation,
   ``SPRING_VALG`` ("nej") udelader elementet, alt andet er
   ``MANIFEST_VALG_UKENDT``.
5. ``PAYLOAD_BYGGERE[dependency_class](element, afgoerelse, profil)`` bygger
   writerens payload (kontrakten står i test_build_import_manifest.py med
   henvisning til writerfunktionerne i schema.sql). Ugyldigt grundlag giver
   ``MANIFEST_GRUNDLAG_UGYLDIG``.
6. Hver operation er ``{"element_id", "dependency_class", "element_key", …payload}``.
   ``element_id`` er klassens præfiks + nøglens record_key (præfikserne kræves af
   validate_reimport_authorization_payload). ``element_key`` er
   ``afgoerelse_noegle_tekst(art, noegle)``: kun pakkens stabile nøglefelter,
   aldrig navne, datoer eller bogtekst (planens M4); runnerens ``set_element``
   sætter den som elementmærke før writerkaldet. Runneren fjerner alle tre
   runnerfelter (element_id, dependency_class og element_key;
   ``reimport_runner_felter`` / ``reimport_operation_payload`` i
   apply_reimport_helpers.R), så hverken writerens payload eller den
   autoriserede payload indeholder element_key.
7. Rækkefølgen er deterministisk: klasserne i ``KLASSE_RAEKKEFOELGE``
   (source_evidence før person_create), inden for en klasse sorteret på
   ``element_key``.
8. Manifestet har validate_reimport_manifest's nøgler plus ``provenance`` og
   ``import`` = {"id": import_id, "package_sha256": …}. Aktøren står ikke i
   manifestet; runneren slår den op. ``manifest_content_sha256`` beregnes
   sidst, kanonisk, over alt andet. Previewets elementer og profilens
   ``profiles`` sorteres, før noget hashes, så inputrækkefølgen ikke påvirker
   manifestet.

Manifestets sha er ikke ens mellem kopi og prod. Den afhænger af
placeringens uuid i person_create-payloaden (databasegenereret) og af
``import.id``. Writeren skriver sha'en i ``extraction_run.run_key`` og
``input_sha256``; en sammenligning kopi→prod må derfor ikke regne med den.
indholdshash.sql undtager de to kolonner (Ruling 28), og
test-import-ende-til-ende.sh beviser samme TOTAL med forskellig manifest-sha.
Runneren (apply_reimport_helpers.R) genberegner ``manifest_content_sha256`` for
manifester med ``import`` med samme kanonisering og afviser ulighed.

Placeringens uuid ligger uden for grundlaget. At placeringen er den samme i
prod som på kopien, sikres kun, hvis den, der laver previewet, lægger en id-fri
hash af placeringens indhold i ``grundlag.placement_basis_sha256``.

L1 tilføjer klasser ved at registrere en payloadbygger, et element-id-præfiks,
en tælling og en plads i rækkefølgen. Element-id'et er i L0 præfiks +
``record_key`` for begge klasser; en klasse uden ``record_key`` i nøglen skal
have sin egen element-id-funktion.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import uuid
from pathlib import Path
from typing import Any, Callable

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools" / "afgoerelsespakke"))

from afgoerelsespakke import (  # noqa: E402
    ARTER,
    IDENTIFICERENDE_FELTER,
    NOEGLE_FELTER,
    PakkeFejl,
    afgoerelse_noegle_tekst,
    input_sha256,
    package_sha256,
    replay,
    validate_package,
)

GENERATOR = "build_import_manifest.py:v1"
PREVIEW_SCHEMA_VERSION = "creation-import-database-preview-v1"
SKRIV_VALG = frozenset({"ja", "ok"})
SPRING_VALG = frozenset({"nej"})

HEX64 = re.compile(r"^[0-9a-f]{64}$")
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
PLACEMENT_ROLLER = ("principal_member", "co_principal")
PERSONA_NAVNERUM = "daa:source-persona"

#: apply_reimport_helpers.R (validate_reimport_manifest) kræver, at manifestets source.id er et R-integer; jsonlite læser
#: større heltal som double, så runneren ville afvise manifestet (Codex MELLEM2). Byggeren afviser derfor selv over grænsen.
SOURCE_ID_MAKS = 2_147_483_647
PROFIL_NOEGLER = {"source_id", "profile_id", "profile_sha256"}
PROFIL_VALGFRI = {"profiles"}
ELEMENT_NOEGLER = {"noegle", "art", "dependency_class", "grundlag"}
ELEMENT_VALGFRI = {"database"}


class ManifestFejl(Exception):
    """Fejl i manifestbygningen; koden står i `kode` og forrest i beskeden."""

    def __init__(self, kode: str, besked: str = "", *, foraeldede=(), profilafvigelser=()):
        self.kode = kode
        self.foraeldede = list(foraeldede)
        self.profilafvigelser = list(profilafvigelser)
        super().__init__(f"{kode}: {besked}" if besked else kode)


def _kanonisk(obj: Any) -> str:
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def _sha(obj: Any) -> str:
    return hashlib.sha256(_kanonisk(obj).encode("utf-8")).hexdigest()


def artifact_tekst(value: Any) -> str:
    """Uddataformen (samme som artifact_sha i de ældre byggere)."""
    return json.dumps(value, ensure_ascii=False, indent=2) + "\n"


# --- små tjek -----------------------------------------------------------------------------------------------------

def _tekst(v: Any) -> bool:
    return isinstance(v, str) and v.strip() != ""


def _heltal(v: Any) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def _hex(v: Any) -> bool:
    return isinstance(v, str) and HEX64.fullmatch(v) is not None


def _uuid(v: Any) -> bool:
    return isinstance(v, str) and UUID_RE.fullmatch(v) is not None


def _grundlag_krav(betingelse: bool, besked: str) -> None:
    if not betingelse:
        raise ManifestFejl("MANIFEST_GRUNDLAG_UGYLDIG", besked)


# --- payloadbyggere -----------------------------------------------------------------------------------------------

KILDE_FELTER = ("source_record_key", "source_span", "page_evidence", "verbatim_text", "rendition_content_sha256")


def _kildefelter(element: dict) -> dict:
    """Felterne ensure_reimport_source_evidence kræver, valideret som writeren gør det."""
    g = element["grundlag"]
    for felt in KILDE_FELTER:
        _grundlag_krav(felt in g, f"grundlaget mangler {felt}")
    _grundlag_krav(_tekst(g["source_record_key"]), "source_record_key er tom")
    _grundlag_krav(g["source_record_key"] == element["noegle"].get("record_key"),
                   "source_record_key afviger fra nøglens record_key")
    span, side = g["source_span"], g["page_evidence"]
    _grundlag_krav(isinstance(span, dict) and set(span) == {"char_from", "char_to"}
                   and all(_heltal(span[k]) for k in span)
                   and span["char_from"] >= 0 and span["char_to"] > span["char_from"], "source_span er ugyldig")
    _grundlag_krav(isinstance(side, dict) and set(side) == {"page_from", "page_to"}
                   and all(_heltal(side[k]) for k in side)
                   and side["page_from"] >= 1 and side["page_to"] >= side["page_from"], "page_evidence er ugyldig")
    _grundlag_krav(isinstance(g["verbatim_text"], str) and g["verbatim_text"] != "", "verbatim_text er tom")
    _grundlag_krav(_hex(g["rendition_content_sha256"]), "rendition_content_sha256 er ikke hex64")
    return {
        "source_record_key": g["source_record_key"],
        "source_span": {"char_from": span["char_from"], "char_to": span["char_to"]},
        "page_evidence": {"page_from": side["page_from"], "page_to": side["page_to"]},
        "verbatim_text": g["verbatim_text"],
        "rendition_content_sha256": g["rendition_content_sha256"],
    }


def byg_source_evidence(element: dict, afgoerelse: dict, profil: dict) -> dict:
    g = element["grundlag"]
    _grundlag_krav(set(g) <= set(KILDE_FELTER) | {"category"}, "ukendt felt i grundlaget")
    _grundlag_krav("database" not in element, "source_evidence har ingen databasefelter")
    payload = {"disposition": "retain_source_only", **_kildefelter(element)}
    if "category" in g:
        _grundlag_krav(_tekst(g["category"]), "category er tom")
        payload["category"] = g["category"]
    return payload


PERSON_FELTER = KILDE_FELTER + ("persona_key", "placement_role", "placement_basis_sha256", "name", "narrative")


def source_persona_id(source_id: int, persona_key: str) -> str:
    """Deterministisk persona-uuid af kilden og den stabile persona-nøgle."""
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"{PERSONA_NAVNERUM}:{source_id}:{persona_key}"))


def byg_person_create(element: dict, afgoerelse: dict, profil: dict) -> dict:
    g = element["grundlag"]
    _grundlag_krav(set(g) == set(PERSON_FELTER), "grundlaget har ikke præcis person_create's felter")
    db = element.get("database")
    _grundlag_krav(isinstance(db, dict) and set(db) == {"source_record_placement_id"}
                   and _uuid(db["source_record_placement_id"]), "database.source_record_placement_id er ugyldig")
    _grundlag_krav(_tekst(g["persona_key"]), "persona_key er tom")
    if "persona_key" in element["noegle"]:
        _grundlag_krav(g["persona_key"] == element["noegle"]["persona_key"], "persona_key afviger fra nøglen")
    _grundlag_krav(g["placement_role"] in PLACEMENT_ROLLER, "placement_role er ugyldig")
    _grundlag_krav(_hex(g["placement_basis_sha256"]), "placement_basis_sha256 er ikke hex64")
    _grundlag_krav(_tekst(g["name"]), "name er tom")
    fortaelling = g["narrative"]
    _grundlag_krav(isinstance(fortaelling, dict) and set(fortaelling) == {"text"} and _tekst(fortaelling["text"]),
                   "narrative.text er ugyldig")
    review = afgoerelse["input_sha256"]
    _grundlag_krav(_hex(review), "afgørelsens input_sha256 er ikke hex64")
    return {
        **_kildefelter(element),
        "source_id": profil["source_id"],
        "source_persona_id": source_persona_id(profil["source_id"], g["persona_key"]),
        "persona_key": g["persona_key"],
        "source_record_placement_id": db["source_record_placement_id"],
        "placement_role": g["placement_role"],
        "placement_basis_sha256": g["placement_basis_sha256"],
        # Det gennemsete input og selve afgørelsen (kanonisk) binder placeringen til pakken.
        "placement_review_sha256": review,
        "placement_decision_sha256": _sha(afgoerelse),
        "name": g["name"],
        "narrative": {"text": fortaelling["text"]},
    }


PAYLOAD_BYGGERE: dict[str, Callable[[dict, dict, dict], dict]] = {
    "source_evidence": byg_source_evidence,
    "person_create": byg_person_create,
}
KLASSE_RAEKKEFOELGE = ("source_evidence", "person_create")
#: Præfikserne kræves af validate_reimport_authorization_payload i schema.sql.
ELEMENT_PRAEFIKS = {"source_evidence": "source-evidence:", "person_create": "person-create:"}
#: Tællingsnavnene i validate_reimport_manifest's expected_counts.
TAELLING = {"source_evidence": "source_evidence", "person_create": "person_creates"}
RESERVEREDE = {"element_id", "dependency_class", "element_key"}


# --- validering af input ------------------------------------------------------------------------------------------

def _valider_profil(profil: Any) -> dict[str, str]:
    def fejl(besked: str) -> None:
        raise ManifestFejl("MANIFEST_PROFIL_UGYLDIG", besked)

    if not isinstance(profil, dict) or not PROFIL_NOEGLER <= set(profil) \
            or set(profil) - PROFIL_NOEGLER - PROFIL_VALGFRI:
        fejl("profilen skal have source_id, profile_id, profile_sha256 og eventuelt profiles")
    if not _heltal(profil["source_id"]) or profil["source_id"] <= 0:
        fejl("source_id skal være et positivt heltal")
    if profil["source_id"] > SOURCE_ID_MAKS:
        fejl(f"source_id skal være højst {SOURCE_ID_MAKS} (runnerens heltalsgrænse)")
    if not isinstance(profil.get("profiles", []), list):
        fejl("profiles skal være en liste")
    aktuelle: dict[str, str] = {}
    for p in [{"profile_id": profil["profile_id"], "profile_sha256": profil["profile_sha256"]},
              *profil.get("profiles", [])]:
        if not isinstance(p, dict) or set(p) != {"profile_id", "profile_sha256"}:
            fejl("en profil skal være {profile_id, profile_sha256}")
        if not _tekst(p["profile_id"]) or not _hex(p["profile_sha256"]):
            fejl("profile_id skal være tekst og profile_sha256 hex64")
        if p["profile_id"] in aktuelle:
            fejl(f"profile_id {p['profile_id']!r} står to gange")
        aktuelle[p["profile_id"]] = p["profile_sha256"]
    return aktuelle


def _valider_noegle(noegle: Any, hvor: str) -> None:
    if not isinstance(noegle, dict) or not noegle or not set(noegle) <= set(NOEGLE_FELTER) \
            or not any(f in noegle for f in IDENTIFICERENDE_FELTER) \
            or not all(_tekst(v) for v in noegle.values()):
        raise ManifestFejl("MANIFEST_NOEGLE_UGYLDIG",
                           f"{hvor}: nøglen må kun have {', '.join(NOEGLE_FELTER)} med tekstværdier")


def _valider_preview(preview: Any) -> list[dict]:
    if not isinstance(preview, dict) or set(preview) != {"schema_version", "elementer"} \
            or preview["schema_version"] != PREVIEW_SCHEMA_VERSION or not isinstance(preview["elementer"], list):
        raise ManifestFejl("MANIFEST_PREVIEW_UGYLDIG", "previewet skal være {schema_version, elementer}")
    set_ = set()
    for i, e in enumerate(preview["elementer"]):
        hvor = f"elementer[{i}]"
        if not isinstance(e, dict) or not ELEMENT_NOEGLER <= set(e) or set(e) - ELEMENT_NOEGLER - ELEMENT_VALGFRI \
                or e["art"] not in ARTER or not isinstance(e["grundlag"], dict):
            raise ManifestFejl("MANIFEST_PREVIEW_UGYLDIG", f"{hvor}: forkert form")
        if e["dependency_class"] not in PAYLOAD_BYGGERE:
            raise ManifestFejl("MANIFEST_KLASSE_UKENDT", f"{hvor}: {e['dependency_class']!r}")
        _valider_noegle(e["noegle"], hvor)
        if not _tekst(e["noegle"].get("record_key")):
            raise ManifestFejl("MANIFEST_NOEGLE_UGYLDIG", f"{hvor}: {e['dependency_class']} kræver record_key")
        nt = afgoerelse_noegle_tekst(e["art"], e["noegle"])
        if nt in set_:
            raise ManifestFejl("MANIFEST_PREVIEW_DUBLET", f"{hvor}: nøglen står to gange")
        set_.add(nt)
    return preview["elementer"]


# --- bygningen ----------------------------------------------------------------------------------------------------

def build_manifest(pkg: dict, profil: dict, database_preview: dict, *, import_id: str) -> dict:
    if not _uuid(import_id):
        raise ManifestFejl("MANIFEST_IMPORT_ID_UGYLDIG", "import_id skal være en uuid med små bogstaver")
    aktuelle_profiler = _valider_profil(profil)
    validate_package(pkg)
    # Inputrækkefølgen må ikke påvirke noget, der hashes eller skrives (review Minor 1).
    elementer = sorted(_valider_preview(database_preview),
                       key=lambda e: afgoerelse_noegle_tekst(e["art"], e["noegle"]))
    profil_normaliseret = dict(profil)
    if "profiles" in profil:
        profil_normaliseret["profiles"] = sorted(profil["profiles"], key=lambda p: p["profile_id"])
    preview_normaliseret = {"schema_version": database_preview["schema_version"], "elementer": elementer}

    aktuelle_input = {afgoerelse_noegle_tekst(e["art"], e["noegle"]): input_sha256(e["art"], e["grundlag"])
                      for e in elementer}
    afspilning = replay(pkg, aktuelle_input, aktuelle_profiler)
    pakke_profiler = {p["profile_id"]: p["profile_sha256"] for p in pkg["profiles"]}
    afvigende = {pid for pid, sha in pakke_profiler.items() if aktuelle_profiler.get(pid) != sha}
    # Skriverprofilen bliver manifestets source; pakken skal være truffet under præcis den (review Important 1).
    if pakke_profiler.get(profil["profile_id"]) != profil["profile_sha256"]:
        afvigende.add(profil["profile_id"])
    profilafvigelser = [
        {"profile_id": pid, "pakke_profile_sha256": pakke_profiler.get(pid),
         "aktuel_profile_sha256": aktuelle_profiler.get(pid)}
        for pid in sorted(afvigende)
    ]
    if afspilning.forældede or profilafvigelser:
        raise ManifestFejl(
            "MANIFEST_FORAELDEDE_AFGOERELSER",
            f"{len(afspilning.forældede)} forældede afgørelser, {len(profilafvigelser)} profilafvigelser",
            foraeldede=afspilning.forældede, profilafvigelser=profilafvigelser)

    afgoerelser = {afgoerelse_noegle_tekst(a["art"], a["noegle"]): a for a in afspilning.gyldige}
    operationer: list[dict] = []
    sprunget = 0
    for e in elementer:
        element_key = afgoerelse_noegle_tekst(e["art"], e["noegle"])
        a = afgoerelser.get(element_key)
        if a is None:
            raise ManifestFejl("MANIFEST_ELEMENT_UAFGJORT", f"ingen afgørelse for {element_key}")
        if a["valg"] in SPRING_VALG:
            sprunget += 1
            continue
        if a["valg"] not in SKRIV_VALG:
            raise ManifestFejl("MANIFEST_VALG_UKENDT", f"{a['valg']!r} for {element_key}")
        klasse = e["dependency_class"]
        payload = PAYLOAD_BYGGERE[klasse](e, a, profil)
        if RESERVEREDE & set(payload):
            raise ManifestFejl("MANIFEST_GRUNDLAG_UGYLDIG", "payloaden bruger et reserveret feltnavn")
        operationer.append({
            "element_id": ELEMENT_PRAEFIKS[klasse] + e["noegle"]["record_key"],
            "dependency_class": klasse,
            "element_key": element_key,
            **payload,
        })

    operationer.sort(key=lambda o: (KLASSE_RAEKKEFOELGE.index(o["dependency_class"]), o["element_key"]))
    ids = [o["element_id"] for o in operationer]
    if len(ids) != len(set(ids)):
        raise ManifestFejl("MANIFEST_ELEMENT_DUBLET", "to operationer har samme element_id")

    taelling = {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0}
    for o in operationer:
        taelling[TAELLING[o["dependency_class"]]] += 1

    manifest = {
        "source": {"id": profil["source_id"], "profile_id": profil["profile_id"],
                   "profile_sha256": profil["profile_sha256"]},
        "expected_counts": taelling,
        "operations": operationer,
        "import": {"id": import_id, "package_sha256": package_sha256(pkg)},
        "provenance": {
            "generator": GENERATOR,
            "profil_sha256": _sha(profil_normaliseret),
            "database_preview_sha256": _sha(preview_normaliseret),
            "afgoerelser": {"skrevet": len(operationer), "sprunget_over": sprunget},
        },
    }
    manifest["manifest_content_sha256"] = _sha(manifest)
    return manifest


# --- CLI ----------------------------------------------------------------------------------------------------------

def _laes(sti: str) -> Any:
    return json.loads(Path(sti).read_text(encoding="utf-8"))


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--pakke", required=True)
    parser.add_argument("--profil", required=True)
    parser.add_argument("--database-preview", required=True)
    parser.add_argument("--import-id", required=True)
    parser.add_argument("--ud", required=True)
    args = parser.parse_args(argv)
    ud = Path(args.ud)
    if ud.exists():
        raise ManifestFejl("MANIFEST_UD_FINDES", str(ud))
    manifest = build_manifest(_laes(args.pakke), _laes(args.profil), _laes(args.database_preview),
                              import_id=args.import_id)
    ud.write_text(artifact_tekst(manifest), encoding="utf-8")
    print(json.dumps({
        "manifest_content_sha256": manifest["manifest_content_sha256"],
        "manifest_bytes_sha256": hashlib.sha256(ud.read_bytes()).hexdigest(),
        "expected_counts": manifest["expected_counts"],
    }, ensure_ascii=False, indent=2))


def _cli() -> int:
    try:
        main()
    except ManifestFejl as fejl:
        # Kortene (forældede afgørelser og profilafvigelser) skrives af kalderen; de bærer kun nøgler og sha'er.
        print(json.dumps({"fejl": fejl.kode, "besked": str(fejl), "foraeldede": fejl.foraeldede,
                          "profilafvigelser": fejl.profilafvigelser}, ensure_ascii=False, indent=2), file=sys.stderr)
        return 2
    except PakkeFejl as fejl:
        print(json.dumps({"fejl": fejl.kode, "besked": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(_cli())

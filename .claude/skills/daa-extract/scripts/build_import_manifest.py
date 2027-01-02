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
   ``MANIFEST_VALG_UKENDT``. For ``record_placement`` (krydstjekket, 7b L1b) skriver også ``par_forkert``
   (placeringen er utestet) og ``hold_tilbage`` udelader elementet (``skriv_valg``/``spring_valg``).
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

7b L1a (Task 11)
----------------
- Fem nye klasser: structure_create, clause_evidence, record_persona_create, header_evidence og record_placement.
  Payloadkontrakterne står i test_build_import_manifest.py med kilden i schema.sql pr. nøgle.
- ``NOEGLEKONTRAKT`` (designvalg 12) siger pr. klasse, om en afgørelse kræves (``kraever_afgoerelse``), og hvilke
  nøglefelter elementet nøgles på. Afgørelsesklasserne bruger pakkens nøgle (``art`` + ``noegle``); de tre nye bærer
  ``klasse`` i nøglen, så to klasser på samme post ikke får samme pakkenøgle. De deterministiske klasser
  (structure_create, header_evidence) har ingen ``art`` og ingen afgørelse; deres ``element_key`` er
  ``<klasse>:`` + sha256 af de navnefrie nøglefelter (``afgoerelsespakke.deterministisk_noegle_tekst``).
- Designvalg 11: ét manifest pr. skriverprofil. En profil kan deklarere ``klasser`` (højst én ny klasse, fordi
  validate_reimport_manifest i R kun tillader basens tællinger plus én ny); ``build_manifests`` fordeler previewets
  elementer på profilerne. Kæden af manifester køres af ``run_import_chain.py`` (kædefilen er data).

Rettelsesrunde 1 (Task 11-review)
---------------------------------
- **Kædeprofilen udledes af profilfilen** (``kaedeprofil``): klassen af ``profile_schema_version``
  (``PROFILSKEMA_KLASSE``), tællingen af profilens ``expected_counts`` (strukturprofilen: én struktur) og
  fordelingen af profilens data. CLI'en tager de rigtige profilfiler (``--profiler``); strukturelementerne bygges af
  strukturprofilerne.
- **Flere profiler pr. klasse** (Critical 1): S0 har en strukturprofil pr. slægt, S1 og S2 en profil pr. helpostens
  observationsart (designvalg 6). En profil kan bære ``fordeling`` = ét felt og én værdi; et element hører til den
  profil i sin klasse, hvis fordelingsværdi er elementets:
    ``slug_sha256``       strukturelementets nøgle;
    ``rule_version``      overskriftens nøgle (headerprofilens run_key);
    ``observation_kind``  for kildeevidens grundlagets ``category`` (writerens record_kind; udeladt = writerens
                          standard ``person``); for klausul og persona kategorien i samme posts kildeevidenselement i
                          previewet (``helpost_observation_kind`` i profilen; udeladt = ``person_post`` som i schema.sql).
  To profiler i samme klasse skal begge have en fordeling på samme felt med forskellige værdier
  (``MANIFEST_KLASSE_FLERE_PROFILER``), så et element aldrig kan høre til to. Et element, ingen profil vil have, stopper
  bygningen (``MANIFEST_ELEMENT_UDEN_PROFIL``), og en afgørelse truffet under en anden profil end den, der skriver
  elementet, stopper den (``MANIFEST_AFGOERELSE_PROFIL_AFVIGER``).
- **Tællingen håndhæves** (fund 3): har profilen ``expected_counts``, skal manifestets tælling være præcis den
  (``MANIFEST_TAELLING_AFVIGER``); i en kæde kræves den. En valgt profil uden elementer er derfor en fejl.
- **Trinvis bygning** (fund 2): ``kun_profiler`` / ``--kun-profil`` bygger kun de valgte profilers manifester, men
  pakken afspilles og elementerne fordeles stadig mod hele previewet. Så kan S2b bygges, når S1 er anvendt og
  mention_id kendes, og alle kædens manifester binder samme pakke.
- **Unummererede poster placeres ikke i L1a** (projektejeren 4/12): et record_placement-element for en post med den
  unummererede nøgleform stopper bygningen (``MANIFEST_PLACERING_UNUMMERERET``), uanset afgørelsen.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import re
import sys
import uuid
from pathlib import Path
from typing import Any, Callable

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools" / "afgoerelsespakke"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_source_evidence_manifest as sem  # noqa: E402
import kandidatgate as kg  # noqa: E402
import reimport_profile as rp  # noqa: E402

from afgoerelsespakke import (  # noqa: E402
    ARTER,
    IDENTIFICERENDE_FELTER,
    NOEGLE_FELTER,
    PLACERING_HOLD_TILBAGE,
    PLACERING_PAR_FORKERT,
    PakkeFejl,
    afgoerelse_noegle_tekst,
    deterministisk_noegle_tekst,
    input_sha256,
    package_sha256,
    replay,
    validate_package,
)

GENERATOR = "build_import_manifest.py:v1"
PREVIEW_SCHEMA_VERSION = "creation-import-database-preview-v1"
SKRIV_VALG = frozenset({"ja", "ok"})
SPRING_VALG = frozenset({"nej"})
#: Dødskortets svar for en hovedpost, der kan leve i dag: hun oprettes som levende og er skjult. Kun med profilvalget kan_leve; ægtefæller får det aldrig.
KAN_LEVE = "kan_leve"

HEX64 = re.compile(r"^[0-9a-f]{64}$")
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
PLACEMENT_ROLLER = ("principal_member", "co_principal")
PERSONA_NAVNERUM = "daa:source-persona"


def skriv_valg(klasse: str) -> frozenset:
    """Valgene, der giver en operation; en record_placement kan også være `par_forkert` (krydstjekket, 7b L1b)."""
    return SKRIV_VALG | {PLACERING_PAR_FORKERT} if klasse == "record_placement" else SKRIV_VALG


def spring_valg(klasse: str) -> frozenset:
    """Valgene, der udelader elementet; en record_placement kan også være `hold_tilbage` (krydstjekket, 7b L1b)."""
    return SPRING_VALG | {PLACERING_HOLD_TILBAGE} if klasse == "record_placement" else SPRING_VALG


#: apply_reimport_helpers.R (validate_reimport_manifest) kræver, at manifestets source.id er et R-integer; jsonlite læser
#: større heltal som double, så runneren ville afvise manifestet (Codex MELLEM2). Byggeren afviser derfor selv over grænsen.
SOURCE_ID_MAKS = 2_147_483_647
PROFIL_NOEGLER = {"source_id", "profile_id", "profile_sha256"}
PROFIL_VALGFRI = {"profiles", "klasser", "expected_counts", "fordeling", "doedsgraense", "gate", "valg"}
#: De felter, en profil kan fordele elementer på (rettelsesrunde 1); se modulets docstring.
FORDELINGSFELTER = ("observation_kind", "slug_sha256", "rule_version")
#: schema.sql private.writer_config_helpost_kind: en profil uden helpost_observation_kind læser 'person_post'.
STANDARD_HELPOST = "person_post"
#: schema.sql ensure_reimport_source_evidence: coalesce(category,'person') som record_kind og observation_kind.
STANDARD_KATEGORI = "person"
ELEMENT_NOEGLER = {"noegle", "dependency_class", "grundlag"}
ELEMENT_VALGFRI = {"database", "art"}
TAL_MAKS = 999_999_999  # writerne kræver '^[0-9]{1,9}$' for tegnpositioner, sider, generationer og sort_order
SLUG_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")


class ManifestFejl(Exception):
    """Fejl i manifestbygningen; koden står i `kode` og forrest i beskeden."""

    def __init__(self, kode: str, besked: str = "", *, foraeldede=(), profilafvigelser=(), art: "str | None" = None, aabne_kort=()):
        self.kode = kode
        self.art = art   # kun MANIFEST_KORT_AABENT: kortets art (identitet, doedsgrundlag, disposition); driveren melder venter_paa_<art>
        self.aabne_kort = list(aabne_kort)   # kun MANIFEST_KORT_AABENT: alle åbne kort af arten, som {art, noegle, grund, input_sha256} (M2)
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


def _grundlag_krav(betingelse: bool, besked: str, kode: str = "MANIFEST_GRUNDLAG_UGYLDIG") -> None:
    if not betingelse:
        raise ManifestFejl(kode, besked)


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
    """Deterministisk persona-uuid af kilden og den stabile persona-nøgle. Kun person_create (person og persona i ét kald), hvor writeren opretter
    personaen med payloadens id. L1b's writere finder en persona, L1a eller relationspersonaerne har oprettet: import_persona_id."""
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"{PERSONA_NAVNERUM}:{source_id}:{persona_key}"))


def import_persona_id(source_id: int, persona_key: str) -> str:
    """Id'et på en persona, record_persona_create (S2b) eller relation_persona har oprettet: Python-spejl af private.content_uuid('source-persona',
    {source_id, persona_key}). Teksten er jsonb::text (nøglerne efter længde, så alfabet). Testvektoren er beregnet i SQL."""
    tekst = json.dumps({"kind": "source-persona", "source_id": source_id, "key_version": 1, "persona_key": persona_key}, ensure_ascii=False)
    return sem.deterministic_uuid(tekst)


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


# --- 7b L1a: de fem nye klasser ---------------------------------------------------------------------------------------
# Hver bygger validerer grundlaget, som writeren validerer sin payload (lukkede nøglesæt), og returnerer payloaden.
# Kilden pr. nøgle står i test_build_import_manifest.py.

def _noegle_felter_lukket(g: Any, felter: set, hvad: str) -> None:
    _grundlag_krav(isinstance(g, dict) and set(g) == felter, f"{hvad} har ikke præcis nøglerne {sorted(felter)}")


def _tal(v: Any, nederst: int = 0) -> bool:
    return _heltal(v) and nederst <= v <= TAL_MAKS


def _tekst_eller_null(v: Any) -> bool:
    return v is None or _tekst(v)


def _tekst_ren(v: Any) -> bool:
    return _tekst(v) and v == v.strip()


def _ingen_database(element: dict) -> None:
    _grundlag_krav("database" not in element, f"{element['dependency_class']} har ingen databasefelter")


def byg_structure_create(element: dict, afgoerelse: dict | None, profil: dict) -> dict:
    # schema.sql private.write_structure_create: nøglerne er præcis linjer, rod, skema, slaegt (ingen source_id).
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, {"slaegt", "rod", "linjer", "skema"}, "grundlaget")
    _noegle_felter_lukket(g["slaegt"], {"navn", "sorteringsnavn", "slug"}, "slaegt")
    _grundlag_krav(all(_tekst(g["slaegt"][k]) for k in ("navn", "sorteringsnavn", "slug")), "slaegt har en tom tekst")
    _grundlag_krav(SLUG_RE.fullmatch(g["slaegt"]["slug"]) is not None, "slug har ugyldig form")
    _noegle_felter_lukket(g["rod"], {"navn", "slaegtsnavn"}, "rod")
    _grundlag_krav(all(_tekst(g["rod"][k]) for k in g["rod"]), "rod har en tom tekst")
    _noegle_felter_lukket(g["skema"], {"kind", "label"}, "skema")
    _grundlag_krav(g["skema"]["kind"] == "stamtavle" and _tekst(g["skema"]["label"]), "skema er ugyldigt")
    linjer = g["linjer"]
    _grundlag_krav(isinstance(linjer, list) and linjer, "linjer skal være en ikke-tom liste")
    for l in linjer:
        _noegle_felter_lukket(l, {"canonical_label", "kode", "navn", "sort_order"}, "linje")
        _grundlag_krav(_tekst(l["canonical_label"]) and _tekst(l["navn"]) and _tekst_ren(l["kode"]),
                       "en linje har en ugyldig tekst")
        _grundlag_krav(_tal(l["sort_order"]), "sort_order skal være et heltal mellem 0 og 999999999")
    _grundlag_krav(len({l["kode"] for l in linjer}) == len(linjer), "kode er ikke entydig")
    _grundlag_krav(len({l["sort_order"] for l in linjer}) == len(linjer), "sort_order er ikke entydig")
    _grundlag_krav(element["noegle"] == {"source_id": profil["source_id"],
                                         "slug_sha256": hashlib.sha256(g["slaegt"]["slug"].encode("utf-8")).hexdigest()},
                   "nøglen svarer ikke til profilens kilde og slugget", kode="MANIFEST_NOEGLE_UGYLDIG")
    return copy.deepcopy(g)


KLAUSUL_NOEGLER = {"ordinal", "char_from", "char_to", "rendition_char_from", "rendition_char_to", "classification",
                   "flags", "verbatim_sha256"}
KLAUSUL_KLASSER = ("record_text", "structural_header")
CLAUSE_NOEGLER = {"source_record_key", "rendition_content_sha256", "rendition_projection_sha256",
                  "parent_verbatim_sha256", "ledger_sha256", "clause_rules_version", "segmenter_version", "gap_charset",
                  "clauses"}


def _noegle_record_key(element: dict, g: dict) -> None:
    _grundlag_krav(_tekst(g.get("source_record_key")) and g["source_record_key"] == element["noegle"].get("record_key"),
                   "source_record_key afviger fra nøglens record_key")


def byg_clause_evidence(element: dict, afgoerelse: dict, profil: dict) -> dict:
    # schema.sql private.clause_write_prepare (clause_evidence) og clause_write_set: lukkede nøglesæt.
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, CLAUSE_NOEGLER, "grundlaget")
    _noegle_record_key(element, g)
    for felt in ("rendition_content_sha256", "rendition_projection_sha256", "parent_verbatim_sha256", "ledger_sha256"):
        _grundlag_krav(_hex(g[felt]), f"{felt} er ikke hex64")
    _grundlag_krav(_tekst(g["clause_rules_version"]) and _tekst(g["segmenter_version"]), "versionen er tom")
    _grundlag_krav(isinstance(g["gap_charset"], list) and g["gap_charset"]
                   and all(isinstance(t, str) and t != "" for t in g["gap_charset"]), "gap_charset er ugyldig")
    klausuler = g["clauses"]
    _grundlag_krav(isinstance(klausuler, list) and klausuler, "clauses skal være en ikke-tom liste")
    forrige_slut = -1
    for i, k in enumerate(klausuler, start=1):
        _noegle_felter_lukket(k, KLAUSUL_NOEGLER, "klausul")
        _grundlag_krav(k["ordinal"] == i and _heltal(k["ordinal"]), "ordinal skal være 1..n i rækkefølge")
        _grundlag_krav(all(_tal(k[f]) for f in ("char_from", "char_to", "rendition_char_from", "rendition_char_to")),
                       "en klausulposition er ugyldig")
        _grundlag_krav(k["char_to"] > k["char_from"] and k["rendition_char_to"] > k["rendition_char_from"],
                       "en klausul er tom")
        _grundlag_krav(k["char_from"] >= forrige_slut, "klausulerne overlapper eller er ikke i rækkefølge")
        forrige_slut = k["char_to"]
        _grundlag_krav(k["classification"] in KLAUSUL_KLASSER, "classification er ugyldig")
        _grundlag_krav(isinstance(k["flags"], list) and all(_tekst(f) for f in k["flags"]), "flags er ugyldige")
        _grundlag_krav(_hex(k["verbatim_sha256"]), "klausulens verbatim_sha256 er ikke hex64")
    return copy.deepcopy(g)


def byg_record_persona_create(element: dict, afgoerelse: dict, profil: dict) -> dict:
    # schema.sql private.write_record_persona_create: præcis source_record_key, mention_id, mention_text_sha256.
    g = element["grundlag"]
    _noegle_felter_lukket(g, {"source_record_key", "mention_text_sha256"}, "grundlaget")
    _noegle_record_key(element, g)
    _grundlag_krav(_hex(g["mention_text_sha256"]), "mention_text_sha256 er ikke hex64")
    db = element.get("database")
    # mention_id er databasegenereret (S1) og ligger derfor uden for grundlaget, som placeringens uuid i L0.
    _grundlag_krav(isinstance(db, dict) and set(db) == {"mention_id"} and _uuid(db["mention_id"]),
                   "database.mention_id er ugyldig")
    return {"source_record_key": g["source_record_key"], "mention_id": db["mention_id"],
            "mention_text_sha256": g["mention_text_sha256"]}


HEADER_KINDS = ("header_linje", "header_slaegtled", "header_kuld", "header_aegteskab")
HEADER_NOEGLER = {"kind", "element_id", "char_from", "char_to", "page_from", "page_to", "verbatim_text", "verbatim_sha256"}


def byg_header_evidence(element: dict, afgoerelse: dict | None, profil: dict) -> dict:
    # schema.sql private.write_header_evidence_import og write_header_evidence.
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, {"run_key", "rendition_content_sha256", "header"}, "grundlaget")
    _grundlag_krav(_tekst(g["run_key"]) and _hex(g["rendition_content_sha256"]), "run_key eller renditionens sha er ugyldig")
    h = g["header"]
    _noegle_felter_lukket(h, HEADER_NOEGLER, "header")
    _grundlag_krav(all(_tal(h[f]) for f in ("char_from", "char_to", "page_from", "page_to")), "en headerposition er ugyldig")
    _grundlag_krav(h["char_to"] > h["char_from"] and h["page_to"] >= h["page_from"], "headerens spænd er ugyldigt")
    _grundlag_krav(h["kind"] in HEADER_KINDS, "kind er ugyldig")
    _grundlag_krav(h["element_id"] == f"header:{h['char_from']}", "header.element_id skal være header:<char_from>")
    _grundlag_krav(isinstance(h["verbatim_text"], str) and h["verbatim_text"] != "", "verbatim_text er tom")
    _grundlag_krav(h["verbatim_sha256"] == hashlib.sha256(h["verbatim_text"].encode("utf-8")).hexdigest(),
                   "verbatim_sha256 er ikke sha256 af verbatim_text")
    _grundlag_krav(element["noegle"] == {"rule_version": g["run_key"], "char_from": h["char_from"]},
                   "nøglen svarer ikke til regelversionen og tegnpositionen", kode="MANIFEST_NOEGLE_UGYLDIG")
    return copy.deepcopy(g)


PLACERING_NOEGLER = {"source_record_key", "slaegt_slug", "entry_code", "printed_number", "generation_local",
                     "generation_global", "generation_label_raw", "kuld_label", "section_path", "header_run_key",
                     "header_char_from"}


def byg_record_placement(element: dict, afgoerelse: dict, profil: dict) -> dict:
    # schema.sql private.record_placement_plan: præcis elleve nøgler, også nulværdierne.
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, PLACERING_NOEGLER, "grundlaget")
    _noegle_record_key(element, g)
    _grundlag_krav(_tekst(g["slaegt_slug"]) and _tekst(g["entry_code"]) and _tekst(g["header_run_key"]),
                   "slaegt_slug, entry_code eller header_run_key er tom")
    _grundlag_krav(all(_tekst_eller_null(g[f]) for f in ("printed_number", "generation_label_raw", "kuld_label")),
                   "en tekst er ugyldig")
    _grundlag_krav(all(g[f] is None or _tal(g[f]) for f in ("generation_local", "generation_global")),
                   "en generation er ugyldig")
    _grundlag_krav(_tal(g["header_char_from"]), "header_char_from er ugyldig")
    _grundlag_krav(isinstance(g["section_path"], list) and all(_tekst(s) for s in g["section_path"]),
                   "section_path er ugyldig")
    return copy.deepcopy(g)


# --- 7b L1b Task 7: personer fra en eksisterende persona (S5) --------------------------------------------------------
# Rene funktioner. Dispatch (PAYLOAD_BYGGERE, nøglekontrakt) er koblet på i Task 20b; serveren genberegner
# dødsgrundlaget og er autoriteten (schema.sql public.red_apply_reimport_person_from_persona).

AAR_RE = re.compile(r"(?<![0-9])(1[0-9]{3}|20[0-9]{2})(?![0-9])")
DOEDSGRAENSE_MAKS = 1906  # som serveren (schema.sql: doedsgraense 1000-1906); ingen standardværdi, grænsen kommer fra profilen


def aarstal_i_tekst(tekst: str) -> list[int]:
    """Årstal 1000-2099 i en tekst, som writerens regex (?<![0-9])(1[0-9]{3}|20[0-9]{2})(?![0-9])."""
    return [int(m) for m in AAR_RE.findall(tekst)]


def doedsgrundlag(persona_key: str, aarstal: list[int], doedsfaktum: bool, graense: int, aarstal_uafklaret: list[int] = ()) -> dict:
    """Dødsgrundlaget for en persona: sorterede, distinkte årstal, om et dødsfaktum findes og grænseåret.

    `aarstal` er alle årstal, `aarstal_uafklaret` dem af dem, der kun står i uafklarede (unresolved) fortolkninger. `regel_opfyldt`: mindst ét
    afklaret årstal eller et dødsfaktum, og alle årstal (også de uafklarede) <= grænsen (fail-closed).
    Statusreglen hører til serveren (schema.sql, private.persona_aar_og_faktum); et dødsfaktum tæller kun fra proposed/accepted, og denne
    funktion får de færdige inputs. `sha256` binder et `kort`-valg til netop dette grundlag: kanonisk JSON af de fire grundfelter, og af
    `aarstal_uafklaret`, når der er nogen (feltet findes ellers ikke).
    """
    _grundlag_krav(_tekst(persona_key), "persona_key er tom")
    _grundlag_krav(isinstance(aarstal, list) and all(_heltal(a) and 1000 <= a <= 2099 for a in aarstal),
                   "aarstal er ugyldige")
    _grundlag_krav(isinstance(aarstal_uafklaret, (list, tuple)) and all(_heltal(a) and a in aarstal for a in aarstal_uafklaret),
                   "aarstal_uafklaret er ugyldige")
    _grundlag_krav(isinstance(doedsfaktum, bool), "doedsfaktum er ikke boolsk")
    _grundlag_krav(_heltal(graense) and 1000 <= graense <= DOEDSGRAENSE_MAKS, "graense er ugyldig")
    grund = {"persona_key": persona_key, "aarstal": sorted(set(aarstal)), "doedsfaktum": doedsfaktum,
             "graense": graense}
    if aarstal_uafklaret:
        grund["aarstal_uafklaret"] = sorted(set(aarstal_uafklaret))
    opfyldt = (bool(set(aarstal) - set(aarstal_uafklaret)) or doedsfaktum) and all(a <= graense for a in grund["aarstal"])
    return {**grund, "regel_opfyldt": opfyldt, "sha256": _sha(grund)}


def byg_person_from_persona(element: dict, afgoerelse: dict | None, profil: dict) -> dict:
    # schema.sql public.red_apply_reimport_person_from_persona: præcis seks payloadnøgler.
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, {"record_key", "persona_key", "identitet_version", "placering", "doedsgrundlag"},
                          "grundlaget")
    _grundlag_krav(_tekst(g["record_key"]) and _tekst(g["persona_key"]), "record_key eller persona_key er tom")
    if "record_key" in element["noegle"]:
        _grundlag_krav(g["record_key"] == element["noegle"]["record_key"], "record_key afviger fra nøglen",
                       kode="MANIFEST_NOEGLE_UGYLDIG")
    _grundlag_krav(_tal(g["identitet_version"]), "identitet_version er ugyldig")
    p = g["placering"]
    _grundlag_krav(isinstance(p, dict) and p.get("art") in ("stamtavle", "uden_koordinat"), "placering.art er ugyldig")
    if p["art"] == "stamtavle":
        _noegle_felter_lukket(p, {"art", "source_record_placement_id"}, "placering")
        _grundlag_krav(isinstance(p["source_record_placement_id"], str) and re.fullmatch(
            r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", p["source_record_placement_id"]) is not None,
            "source_record_placement_id er ikke et uuid")
        placering = {"art": "stamtavle", "source_record_placement_id": p["source_record_placement_id"]}
    else:
        _noegle_felter_lukket(p, {"art", "slaegt_id", "noegle"}, "placering")
        _grundlag_krav(_tal(p["slaegt_id"]) and _tekst(p["noegle"]), "slaegt_id eller noegle er ugyldig")
        _grundlag_krav(p["noegle"] == g["record_key"], "placering.noegle skal være record_key")
        placering = {"art": "uden_koordinat", "slaegt_id": p["slaegt_id"], "noegle": p["noegle"]}
    d = g["doedsgrundlag"]
    _grundlag_krav(isinstance(d, dict) and d.get("basis") in ("regel", "kort"), "doedsgrundlag.basis er ugyldig")
    if d["basis"] == "regel":
        _noegle_felter_lukket(d, {"basis"}, "doedsgrundlag")
        doeds = {"basis": "regel"}
    else:
        # Kortets sha står i godkendelsens disposition (art=doedsgrundlag); payloaden bærer kun nøglen og valget.
        _noegle_felter_lukket(d, {"basis", "noegle", "valg"}, "doedsgrundlag")
        _grundlag_krav(d["noegle"] == g["record_key"], "doedsgrundlag.noegle skal være record_key")
        _grundlag_krav(d["valg"] in doedsvalg(profil.get("valg", {})), "doedsgrundlag.valg skal være afdoed (eller kan_leve, hvis profilen har valgt det)")
        doeds = {"basis": "kort", "noegle": d["noegle"], "valg": d["valg"]}
    return {
        "source_id": profil["source_id"],
        "record_key": g["record_key"],
        "source_persona_id": import_persona_id(profil["source_id"], g["persona_key"]),
        "identitet_version": g["identitet_version"],
        "placering": placering,
        "doedsgrundlag": doeds,
    }


#: 7b L1b Task 9 (S7a, B34c/B28): faktatype -> (promotionsregel, regelversion); regelnøglen er også fortolkningens prædikat
#: (person.name, person.birth, person.death). Serveren kræver præcis denne afbildning og den gældende regelversion.
FACT_CREATE_REGLER = {"navn": ("person-name-v1", 1), "fødsel": ("person-birth-v1", 1), "død": ("person-death-v1", 1)}
FACT_CREATE_DATOREGEL = "datolaesning-v1"

# B34h: den delte, lukkede »kun dato«-grammatik. Samme udtryk, tegn for tegn, som serverens private.fact_create_har_sted
# (schema.sql, sektionen 7B L1B). Kun enkelte mellemrum (andet blanktegn => har_sted), ingen \b/\w/\s, kun ASCII-casefold.
_FC_MARK = r"(?:f\.|fød\.|født|\*|†|d\.|død|døde|falden|faldt|dræbt|druknet|druknede|skudt)"
_FC_NUM = r"[0-9(][0-9/.?()–-]*"
_FC_MAANED = (r"(?:jan(?:uar)?|feb(?:r(?:uar)?)?|mar(?:ts)?|apr(?:il)?|maj|jun(?:i)?|jul(?:i)?|aug(?:ust)?"
              r"|sep(?:t(?:ember)?)?|okt(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?")
_FC_KVAL = r"(?:ca\.|o\.|omkr\.|før|efter|mellem|og)"
_FC_TOKEN = rf"(?:{_FC_NUM}|{_FC_MAANED}|{_FC_KVAL})"
FACT_CREATE_DATO_ALENE = rf"^(?:{_FC_MARK} ?)?{_FC_TOKEN}(?: {_FC_TOKEN})*$"
_FC_DATO_RE = re.compile(FACT_CREATE_DATO_ALENE, re.IGNORECASE | re.ASCII)


def fact_create_har_sted(tekst: str) -> bool:
    """True, når fødsels-/dødsværdien ikke er en ren datoangivelse (så mulig stedangivelse): fail-closed, springes over."""
    return _FC_DATO_RE.fullmatch(tekst) is None


def fact_create_dato_udsendbar(info: dict) -> bool:
    """True, når de afledte datofelter er dem serveren accepterer (I1): mindst én grænse, gyldige ISO-datoer, min <= max og
    kendt kvalifikator, sikkerhed og kalender. Ellers springer manifestet posten over (tælles som rest) i stedet for at
    udsende en payload, der vælter hele batchen med FACT_CREATE_DATO_UGYLDIG."""
    import datetime
    graenser = []
    for felt in ("date_min", "date_max"):
        v = info.get(felt)
        if v is None:
            graenser.append(None)
            continue
        if not isinstance(v, str) or re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", v) is None:
            return False
        try:
            graenser.append(datetime.date.fromisoformat(v))
        except ValueError:
            return False
    if graenser[0] is None and graenser[1] is None:
        return False
    if graenser[0] is not None and graenser[1] is not None and graenser[0] > graenser[1]:
        return False
    return (info.get("qualifier") in (None, "before", "after", "between", "about", "floruit")
            and info.get("certainty") in (None, "uncertain") and info.get("calendar") in (None, "gregoriansk", "juliansk"))


#: Grundene fra det seneste byggerkald, der gav None. `build_manifest` læser den lige efter kaldet; alle andre kan se bort fra den.
_SPRINGGRUNDE: list[str] = []


def _spring(grund: str) -> None:
    """En bygger springer elementet over: returnér None og navngiv grunden (et fast ord, aldrig data), så kædens rapport kan vise den."""
    _SPRINGGRUNDE.append(grund)


def byg_fact_create(element: dict, afgoerelse: dict | None, profil: dict) -> dict | None:
    """Payload til public.red_apply_reimport_fact_create (præcis 14 nøgler, ingen bogtekst, ingen lokale id'er).

    Nøglesæt: source_id, record_key, faktatype, interpretation_key, rule_key, rule_version, date_raw, date_min, date_max,
    date_qualifier, date_certainty, calendar, date_regel, vaerdi_sha256. Datofelterne kommer fra validate.derive_date_info
    (regel datolaesning-v1, B28). Fødsel/død med stedangivelse (fact_create_har_sted, B34h) giver None: stedet hører til
    S7b, og serveren afviser den alligevel (FACT_CREATE_HAR_STED). Datoer uden grænse, med ugyldig ISO-dato eller min > max giver også None
    (I1, fact_create_dato_udsendbar). Klyngemedlemmer (B34i) udelades af opstrøms udvælgelse: kun oprettelsespersonaen får fact_create. vaerdi_sha256 er sha256 af den kanoniske JSON af
    fortolkningens værdi som gemt (en streng). Registreret i PAYLOAD_BYGGERE (Task 20b).
    """
    import validate  # sen import: validate henter clause_ledger

    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, {"record_key", "faktatype", "interpretation_key", "vaerdi"}, "grundlaget")
    _grundlag_krav(_tekst(g["record_key"]), "record_key er tom")
    if "record_key" in element["noegle"]:
        _grundlag_krav(g["record_key"] == element["noegle"]["record_key"], "record_key afviger fra nøglen",
                       kode="MANIFEST_NOEGLE_UGYLDIG")
    _grundlag_krav(g["faktatype"] in FACT_CREATE_REGLER, "faktatype er ugyldig")
    _grundlag_krav(_uuid(g["interpretation_key"]), "interpretation_key er ikke et uuid")
    _grundlag_krav(isinstance(g["vaerdi"], str) and g["vaerdi"].strip() != "", "vaerdi er tom")
    regel_noegle, regel_version = FACT_CREATE_REGLER[g["faktatype"]]
    if g["faktatype"] == "navn":
        info = {"date_min": None, "date_max": None, "qualifier": None, "certainty": None, "calendar": None}
        date_raw = None
        date_regel = None
    else:
        if fact_create_har_sted(g["vaerdi"]):
            return _spring("ikke_en_ren_dato")
        info = validate.derive_date_info(g["vaerdi"])
        if not fact_create_dato_udsendbar(info):
            return _spring("dato_kan_ikke_laeses")
        date_raw = g["vaerdi"]
        date_regel = FACT_CREATE_DATOREGEL
    return {
        "source_id": profil["source_id"],
        "record_key": g["record_key"],
        "faktatype": g["faktatype"],
        "interpretation_key": g["interpretation_key"],
        "rule_key": regel_noegle,
        "rule_version": regel_version,
        "date_raw": date_raw,
        "date_min": info["date_min"],
        "date_max": info["date_max"],
        "date_qualifier": info["qualifier"],
        "date_certainty": info["certainty"],
        "calendar": info["calendar"],
        "date_regel": date_regel,
        "vaerdi_sha256": _sha(g["vaerdi"]),
    }


#: 7b L1b Task 10 (B35b): de køns-arter, serveren kan efterprøve ud fra data, der findes i PR 2. `boerneklausul` (barnets køn
#: ligger i FORÆLDRENS relation.child; koblingen er B14-parret, som først Task 12 skriver) og `modpart` (ingen kønsmarkeret
#: rolleord i vielsesfortolkningerne) udsendes ikke, og serveren afviser dem med KOEN_RULE_KILDE_ART_IKKE_VERIFICERBAR.
KOEN_RULE_ARTER_UDSENDT = ("titelord",)
KOEN_RULE_REGEL = "koen-v1"


#: Loftet på kilder pr. payload (I1). Delt med serveren via tests/sql/import-kontrol/koen-ord.json ("maks_kilder"); pinnet af tests.
KOEN_RULE_MAKS_KILDER = 8
_KOEN_KILDE_FELTER = {"art", "noegle", "vaerdi", "status", "praedikat", "vaerdi_form", "skrevet_af_importen"}


def byg_koen_rule(element: dict, afgoerelse: dict | None, profil: dict) -> dict | None:
    """Payload til public.red_apply_reimport_koen_rule (præcis fire nøgler: persona_key, koen, rule, kilder).

    Grundlaget er `{persona_key, er_oprettelsespersona, kort_samme, kilder: [{art, noegle, vaerdi, status, praedikat, vaerdi_form,
    skrevet_af_importen}]}`; `vaerdi` er ordet, kønnet udledes af, og forlader aldrig byggeren (ingen bogtekst, B23). Ingen
    person_id (B35a): serveren afleder personen af personaens accepterede identitet. Byggeren springer over (None) på alt, serveren
    ville afvise og dermed vælte batchen (I3): personaen er ikke oprettelsespersonaen (klyngemedlem) eller er kort_samme; en
    titelord-kilde med prædikat != person.title eller status rejected er ikke et signal og udelades. B35h: kønnet regnes af alle
    øvrige kilder med et læsbart ord (også objektform via `raw`, og kilder importen ikke har skrevet, og status unresolved), så
    en uenig kilde, serveren ikke kan efterprøve, giver None og ikke skjules; kun de efterprøvelige (proposed/accepted,
    streng, skrevet af importen) udsendes. Uenighed, intet belæg eller ingen verificerbar kilde
    giver None (B35f: Pythons `{kort: grund}` bliver ikke en payload; grunden er `koen_rule_udfald`, og kæden gør den til et kort
    af arten `koen`, se `koen_kort_grund`). En kilde med ulæselig værdi (objektform uden `raw`-streng, B35i) giver `ugyldig_kilde`. Højst
    KOEN_RULE_MAKS_KILDER kilder udsendes, de første efter bytesortering på noegle (alle er enige, så udvalget er sikkert).
    Registreret i PAYLOAD_BYGGERE (Task 20b).
    """
    payload, kort = koen_rule_udfald(element)
    return payload if payload is not None else _spring(f"koen_{kort or 'kan_ikke_efterproeves'}")


def koen_rule_udfald(element: dict) -> "tuple[dict | None, str | None]":
    """(payload, kortgrund) for et koen_rule-element: reglen i byg_koen_rule, med grunden fra `koen_regel`, når den giver
    `{kort: grund}`. Payload og grund er aldrig begge sat."""
    import koen_regel  # sen import: modulet er en ren hjælpefunktion

    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, {"persona_key", "er_oprettelsespersona", "kort_samme", "kilder"}, "grundlaget")
    _grundlag_krav(_tekst_ren(g["persona_key"]), "persona_key er tom")
    if "persona_key" in element["noegle"]:
        _grundlag_krav(g["persona_key"] == element["noegle"]["persona_key"], "persona_key afviger fra nøglen",
                       kode="MANIFEST_NOEGLE_UGYLDIG")
    _grundlag_krav(isinstance(g["er_oprettelsespersona"], bool) and isinstance(g["kort_samme"], bool),
                   "er_oprettelsespersona og kort_samme skal være sandhedsværdier")
    kilder = g["kilder"]
    _grundlag_krav(isinstance(kilder, list), "kilder er ikke en liste")
    signal: list[dict] = []
    efterproevelige: set[tuple[str, str]] = set()
    for k in kilder:
        _noegle_felter_lukket(k, _KOEN_KILDE_FELTER, "en kilde")
        _grundlag_krav(k["art"] in koen_regel.ARTER, "kildens art er ugyldig")
        _grundlag_krav(_tekst_ren(k["noegle"]), "kildens noegle er tom")
        _grundlag_krav(k["vaerdi_form"] in ("streng", "objekt"), "vaerdi_form er ugyldig")
        _grundlag_krav(isinstance(k["status"], str) and isinstance(k["praedikat"], str)
                       and isinstance(k["skrevet_af_importen"], bool), "kildens status, praedikat eller skrevet_af_importen er ugyldig")
        ord_ = k["vaerdi"] if k["vaerdi_form"] == "streng" else (k["vaerdi"].get("raw") if isinstance(k["vaerdi"], dict) else None)
        _grundlag_krav(k["vaerdi_form"] != "streng" or isinstance(k["vaerdi"], str), "kildens vaerdi er ikke en tekst")
        if k["art"] == "titelord":
            _grundlag_krav(_uuid(k["noegle"]), "titelordets noegle er ikke en interpretation_key")
        # B35h: kønnet regnes af ALLE ikke-afviste kilder med et læsbart ord, også dem serveren ikke kan efterprøve
        # (ikke skrevet af importen, objektform med raw), så en uenig titel giver kort 'uenig' og ikke skjules. Kun de
        # efterprøvelige (proposed/accepted, person.title, strengform, skrevet af importen) sendes.
        if k["status"] == "rejected":
            continue
        if k["art"] == "titelord" and k["praedikat"] != "person.title":
            continue
        if not isinstance(ord_, str):   # B35i: ulæselig værdi er ugyldig_kilde (kort), ikke en lydløs udeladelse
            signal.append({"art": k["art"], "noegle": k["noegle"], "vaerdi": None})
            continue
        signal.append({"art": k["art"], "noegle": k["noegle"], "vaerdi": ord_})
        if k["status"] in ("proposed", "accepted") and (
                k["art"] != "titelord" or (k["vaerdi_form"] == "streng" and k["skrevet_af_importen"])):
            efterproevelige.add((k["art"], k["noegle"]))
    if not g["er_oprettelsespersona"] or g["kort_samme"]:
        return None, None
    r = koen_regel.koen(signal)
    if "kort" in r:
        return None, r["kort"]
    udsendt = [k for k in r["kilder"] if k["art"] in KOEN_RULE_ARTER_UDSENDT
               and (k["art"], k["noegle"]) in efterproevelige][:KOEN_RULE_MAKS_KILDER]
    if not udsendt:
        return None, None
    return {"persona_key": g["persona_key"], "koen": r["koen"], "rule": KOEN_RULE_REGEL, "kilder": udsendt}, None


#: Kortgrunde, der bliver et kort af arten `koen` (B35f, Å7): uenighed og en ulæselig eller ukendt kilde. `ingen_kilde` (ingen titelord)
#: er det normale for de fleste personer og er ikke et kort; køn forbliver NULL til L2.
KOEN_KORT_GRUNDE = ("uenig", "ugyldig_kilde", "ukendt_art")


def koen_kort_grund(element: dict) -> str | None:
    """Grunden til et kort af arten `koen` for et koen_rule-element (B35f), ellers None."""
    grund = koen_rule_udfald(element)[1]
    return grund if grund in KOEN_KORT_GRUNDE else None


#: 7b L1b Task 11 (B36f): Python-tvillingen af private.aegteskab_markoerer, den ene definition af en ægteskabsmarkør. Den tæller
#: markører ved sætningsgrænser inde i en klausul (start, efter ». «, »; « og »– «), uden parenteser; en markør er `gift` eller `g.`
#: efterfulgt af ciffer, `°`/`º`, `m.` eller `med`. relation_book_ordinal (bogens ordinal) beholder sin egen kontrakt og er en delmængde
#: af denne: fixturen tests/fixtures/relation-book-ordinal.json (antal pr. form; expect for ordinalerne) holder de to sammen.
_AEGTESKAB_PARENTES = re.compile(r"\([^()]*\)")
# B36k: `gift` tæller ved enhver ordgrænse (ikke ugift/medgift/giftermål); `g.` kræver en grænse (start, ». «, »; «, »,«, »:«, »–«,
# »—«, » - «) og et efterled (ciffer, °/º, `m.`, `med`). NBSP normaliseres til mellemrum før optællingen (tvilling af SQL).
_AEGTESKAB_MARKOER = re.compile(
    r"(?<![a-zæøåé])gift(?![a-zæøåé])"
    r"|(?:^\s*|[.;]\s+|[,:]\s*|[–—]\s*|\s-\s+)g\.\s*(?:[0-9°º]|m\.|med(?![a-zæøåé]))")


def aegteskab_markoerer(tekst: str | None) -> int:
    t = (tekst or "").lower().replace(" ", " ").replace(" ", " ")
    for _ in range(5):   # indlejrede parenteser: som serveren højst fem omgange
        ny = _AEGTESKAB_PARENTES.sub("", t)
        if ny == t:
            break
        t = ny
    return len(_AEGTESKAB_MARKOER.findall(t))


def _navn_har_titel(navn: str) -> bool:
    """Tvilling af private.relation_name_has_title: ord delt på alle ikke-ordtegn mod den lukkede titelliste (incl. rigs-/lens-)."""
    import relation_persona_extract_v3 as r3  # sen import: modulet er en ren hjælpefunktion

    return any(w and r3.is_title(w) for w in re.split(r"[^0-9a-zà-öø-ÿ]+", navn.lower()))


def uden_opretteligt_navn(navn: "str | None") -> "str | None":
    """Hvorfor importen ikke kan oprette en ægtefælle med det navn (SPOUSE_CREATE_NAVN_MANGLER, SPOUSE_CREATE_NAME_TITLE), ellers None."""
    return "personen er uden navn i bogen" if not (navn or "").strip() else "navnet har en titel" if _navn_har_titel(navn) else None


#: Minor 4 (S6-rækkefølgen): ægtefællens person oprettes FØR navnet (så navnehændelsen bærer personen i canonical_person_id og
#: slettes med den); spouse_name uden person er dog lovligt (hændelsen får da NULL, bevidst). Tages i brug, når kæden bygges (Task 20).
S6_RAEKKEFOELGE = ("spouse_create", "spouse_name")

_SPOUSE_CREATE_FELTER = {"persona_key", "principal_persona_key", "navn", "identitet_grundlag", "har_identitet", "hovedperson_egen",
                         "doedsgrundlag"}


def byg_spouse_create(element: dict, afgoerelse: dict | None, profil: dict) -> dict | None:
    """Payload til public.red_apply_reimport_spouse_create (præcis fire nøgler: source_id, source_persona_id, principal_persona_key,
    doedsgrundlag; ingen person_id, grundlag eller identitet_version, B36b).

    Grundlaget er `{persona_key, principal_persona_key, navn, identitet_grundlag, har_identitet, hovedperson_egen, doedsgrundlag}`;
    `navn` er mentionens ordrette navn og forlader aldrig byggeren. B36e: byggeren springer over (None) på alt, serveren ville afvise og
    dermed vælte batchen:
      - titel i navnet (SPOUSE_CREATE_NAME_TITLE);
      - `identitet_grundlag != "ny_person"`: serveren kræver præcis identitetsrækken ny_person for ægtefællens persona_key (B25,
        OPRETTELSESGATE); en klynge-, kort_samme- eller helt manglende række (None) er ikke nok;
      - `har_identitet`: ægtefællen har allerede en identitet (bundet i led B eller oprettet før): SPOUSE_CREATE_IDENTITET_DRIFT;
      - `hovedperson_egen` falsk: hovedpersonen er ikke importens egen person; det dækker en offentlig person (kort_samme),
        en hovedperson uden accepteret identitet (HOVEDPERSON_MANGLER) og en fremmed (IMPORT_PERSON_FREMMED).
    I stedet står en disposition (nn, uden_navn, ...) eller et kort. Registreret i PAYLOAD_BYGGERE (Task 20b).
    """
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, _SPOUSE_CREATE_FELTER, "grundlaget")
    for felt in ("persona_key", "principal_persona_key"):
        _grundlag_krav(_tekst_ren(g[felt]), f"{felt} er tom")
    _grundlag_krav(_tekst(g["navn"]) and g["navn"].strip(), "navn er tom")   # som serveren: et mellemrum i enden er ikke en fejl, når tillægget er låst
    if "persona_key" in element["noegle"]:
        _grundlag_krav(g["persona_key"] == element["noegle"]["persona_key"], "persona_key afviger fra nøglen", kode="MANIFEST_NOEGLE_UGYLDIG")
    _grundlag_krav(isinstance(g["har_identitet"], bool) and isinstance(g["hovedperson_egen"], bool),
                   "har_identitet og hovedperson_egen skal være sandhedsværdier")
    _grundlag_krav(g["identitet_grundlag"] is None or isinstance(g["identitet_grundlag"], str), "identitet_grundlag skal være tekst eller None")
    d = g["doedsgrundlag"]
    _grundlag_krav(isinstance(d, dict) and d.get("basis") in ("regel", "kort"), "doedsgrundlag.basis er ugyldig")
    if d["basis"] == "regel":
        _noegle_felter_lukket(d, {"basis"}, "doedsgrundlag")
        doeds = {"basis": "regel"}
    else:
        _noegle_felter_lukket(d, {"basis", "noegle", "valg"}, "doedsgrundlag")
        _grundlag_krav(d["noegle"] == g["persona_key"], "doedsgrundlag.noegle skal være persona_key")
        _grundlag_krav(d["valg"] == "afdoed", "doedsgrundlag.valg skal være afdoed")
        doeds = {"basis": "kort", "noegle": d["noegle"], "valg": "afdoed"}
    if _navn_har_titel(g["navn"]):
        return _spring("titel_i_navnet")
    if g["identitet_grundlag"] != "ny_person" or g["har_identitet"]:
        return _spring("bindes_eller_er_uafgjort")
    if not g["hovedperson_egen"]:
        return _spring("hovedperson_ikke_importens")
    return {
        "source_id": profil["source_id"],
        "source_persona_id": import_persona_id(profil["source_id"], g["persona_key"]),
        "principal_persona_key": g["principal_persona_key"],
        "doedsgrundlag": doeds,
    }


_SPOUSE_NAME_FELTER = {"persona_key", "observation_id", "name_from", "name_to", "navn", "disposition_grund"}


def byg_spouse_name(element: dict, afgoerelse: dict | None, profil: dict) -> dict | None:
    """Payload til public.red_apply_reimport_spouse_name (præcis fire nøgler: persona_key, observation_id, name_from, name_to; ingen
    bogtekst, B36c). Grundlaget bærer også `navn` (mentionens ordrette navn) til titeltjekket og `disposition_grund` (grunden i en
    aegteskabsdisposition for ægtefællens vielse, ellers None); de udsendes aldrig. Titel i navnet giver None (serveren afviser med
    SPOUSE_NAME_TITLE, B36e), og et ægteskab med disposition nn/uden_navn giver None (pladsholdernavnet »NN« er ikke et navn;
    serveren afviser samme tilfælde med SPOUSE_NAME_DISPOSITION). Registreret i PAYLOAD_BYGGERE (Task 20b).
    """
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, _SPOUSE_NAME_FELTER, "grundlaget")
    _grundlag_krav(_tekst_ren(g["persona_key"]), "persona_key er tom")
    if "persona_key" in element["noegle"]:
        _grundlag_krav(g["persona_key"] == element["noegle"]["persona_key"], "persona_key afviger fra nøglen", kode="MANIFEST_NOEGLE_UGYLDIG")
    _grundlag_krav(_uuid(g["observation_id"]), "observation_id er ikke et uuid")
    _grundlag_krav(_tal(g["name_from"]) and _tal(g["name_to"]) and g["name_from"] < g["name_to"], "name_from/name_to er ugyldige")
    _grundlag_krav(_tekst(g["navn"]) and g["navn"].strip(), "navn er tomt")
    _grundlag_krav(g["disposition_grund"] is None or isinstance(g["disposition_grund"], str), "disposition_grund skal være tekst eller None")
    if _navn_har_titel(g["navn"]):
        return _spring("titel_i_navnet")
    if g["disposition_grund"] in ("nn", "uden_navn"):
        return _spring("disponeret_uden_navn")
    return {"persona_key": g["persona_key"], "observation_id": g["observation_id"], "name_from": g["name_from"], "name_to": g["name_to"]}


def family_create_element_id(record_key: str, ordinal: int) -> str:
    """B37b: elementet er skrivelistens familienøgle, `family_create:<sha256-hex af '<record_key>:<ordinal>'>`. Tasks 6's
    familie-accept slår familien op med `family_ref ~ '^family_create:[0-9a-f]{64}$'` mod skrivelistens `element_id`; ordinal er 0
    for en eneforælderfamilie."""
    return "family_create:" + hashlib.sha256(f"{record_key}:{ordinal}".encode("utf-8")).hexdigest()


_FAMILY_CREATE_FELTER = {"record_key", "ordinal", "foraelder_persona_key", "foraelder_bundet", "foraelder_egen", "aegtefaelle_persona_key",
                         "aegtefaelle_fremmed", "vielse_aegtefaelle", "vielse_noegle", "har_familie_valg", "aegteskaber", "born", "boerneklausul"}
_FAMILY_BARN_FELTER = {"record_key", "persona_key", "bundet", "egen", "par_godkendt", "kun_navnepar", "par_klausuler", "fra_egen_post"}
_KLAUSUL_NOEGLER = {"occurrence_key", "char_from", "char_to"}


def barn_familie_ordinal(aegteskaber: list[dict]) -> int:
    """B37l/B37q: børnenes familie, den delte fail-closed regel (SQL: private.family_barn_ordinal; eksempler i
    tests/sql/import-kontrol/familie-barn-ordinal.json). `aegteskaber` er forælderens ikke-afviste ægteskaber i kørslen som
    `[{ordinal, valg}]` (`valg` er B2-rækkens valg eller None). Har forælderen præcis ét ægteskab i alt, og har det valget `familie`, giver
    det dets ordinal; ellers (ingen, flere, eller det ene er disponeret) 0, så børnene står i eneforælderfamilien. Et disponeret ægteskab
    (nn osv.) er stadig en mulig mor, så det tæller med i antallet. B14-parrets `kuld` bruges ikke (slægtleddets romertalsgruppe)."""
    if len(aegteskaber) == 1 and aegteskaber[0]["valg"] == "familie":
        return aegteskaber[0]["ordinal"]
    return 0


def byg_family_create(element: dict, afgoerelse: dict | None, profil: dict) -> dict | None:
    """Payload til public.red_apply_reimport_family_create (præcis otte nøgler; persona-nøgler, ingen person-id'er og ingen bogtekst,
    B37a og B37d). Grundlaget er `{record_key, ordinal, foraelder_persona_key, foraelder_bundet, foraelder_egen, aegtefaelle_persona_key,
    aegtefaelle_fremmed, vielse_aegtefaelle:{persona_key,bundet}|None, vielse_noegle, har_familie_valg, aegteskaber:[{ordinal,valg}],
    born:[{record_key, persona_key, bundet, egen, par_godkendt, kun_navnepar, fra_egen_post,
    par_klausuler:[{occurrence_key,char_from,char_to}]}], boerneklausul}`;
    flagene er kendsgerninger fra kæden (identitetsbinding, ejerskab, B14-parrets klausuler) og forlader aldrig byggeren. `born` er alle
    forælderens børn; byggeren vælger de børn, der hører til netop denne familie (B37l).
    Selektorkontrakten (Task 20, B37r/B37q), som SQL og Python kun er enige om, hvis selektoren holder den:
      - `kun_navnepar` er sand for et barn, som placeringen sætter under forælderen, og som kun har et navnepar (ingen godkendt
        klausulpar) og ikke er afgjort `par_forkert`; den afhænger ikke af `par_godkendt`. Et barn afgjort `par_forkert` har
        `par_godkendt=False` og `kun_navnepar=False` og udelukkes uden at blokere;
      - `aegteskaber` bygges med serverens kriterier: relation.marriage-fortolkninger med status <> 'rejected' (som `relation_marriage_ordinals`; også `unresolved`), forælderens
        persona som principal, ordinalen fra `private.relation_marriage_ordinals`, og `valg` fra B2-rækken (art aegteskab) med samme pakke-sha
        (None uden række). Alle forælderens ægteskaber tæller, også de disponerede.
      - et barn med `kun_navnepar`, der ikke er identitetsbundet (`bundet=False`), udelades uden kort (som andre ubundne børn); selektoren må
        ikke regne med et `navnepar`-kort dér (R-m1).
    Byggeren springer over (None) eller giver et kort `{"kort": grund}` i stedet for at lade serveren afvise og vælte batchen (B37f, B37m, B37o):
      - hovedpersonen har ingen identitetsbinding (FAMILY_CREATE_PERSONA_UBUNDET): None;
      - en navngiven ægtefælle (`aegtefaelle_persona_key` sat), som ikke er identitetsbundet (`vielse_aegtefaelle.bundet` falsk;
        FAMILY_CREATE_PERSONA_UBUNDET): None (C-I8; aldrig en payload, som vælter batchen);
      - en vielsesfamilie (ordinal>0) uden B2-rækken `{"valg":"familie"}` (FAMILY_CREATE_VIELSE_UDEN_FAMILIE): None;
      - en eneforælderfamilie (ordinal 0) uden et eneste barn, der kan komme med: None;
      - hovedpersonen er en prod-person (IMPORT_PERSON_FREMMED): None. Importen skriver intet på en person, der findes i forvejen, så hele familien
        udelades (B37m, rettet 23/12: et kort ville stoppe S8, efter at godkendelsen er låst, og intet svar kunne lukke det);
      - et barn, der er en prod-person, eller hvis person ikke er oprettet af barnets egen post (`fra_egen_post` falsk: et klyngemedlem bundet af
        identity_rule; serveren kræver barnets egen person_from_persona-hændelse, FAMILY_CREATE_BARN_PERSONA), udelades; søskende skrives.
        Kæden viser de udeladte led i rapportens `opgaver` (run_import_chain.familie_udfald), før godkendelsen fryses;
      - ægtefællen er en skjult prod-person: kort `prod_person` (fail-closed; kæden afviser svaret, før tillægget fryses);
      - med profilvalget mor_af_overskrift bærer hvert barn `overskrift` ({observation_id, nummer, navn} eller None) og hvert ægteskab desuden
        {bogens_nummer, navn, overset}: hvert barn hører til den vielse, bogens overskrift peger på (klassiske_regler.barn_ordinal), og klausulen er
        den første, denne families børn har fælles;
      - et barn med kun et navnepar, eller børn der ikke deler den ene klausul og ref (FAMILY_CREATE_BARN_KLAUSUL): kort `navnepar` /
        `flere_klausuler` for hele familien, aldrig et delvist familieled (B37o).
    Børn der ikke hører til denne familie (B37l), uden identitetsbinding eller uden godkendt B14-par udelades. Børnene sorteres efter
    record_key. Dubletter af barnets nøgle, en ægtefælle der ikke er vielsens og en udeladt bundet ægtefælle er grundlagsfejl (serveren
    afviser dem). Registreret i PAYLOAD_BYGGERE (Task 20b).
    """
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, _FAMILY_CREATE_FELTER, "grundlaget")
    _grundlag_krav(_tekst_ren(g["record_key"]) and _tekst_ren(g["foraelder_persona_key"]), "record_key eller foraelder_persona_key er tom")
    _grundlag_krav(_tal(g["ordinal"]), "ordinal skal være et heltal >= 0")
    for felt in ("foraelder_bundet", "foraelder_egen", "aegtefaelle_fremmed", "har_familie_valg"):
        _grundlag_krav(isinstance(g[felt], bool), f"{felt} skal være en sandhedsværdi")
    _grundlag_krav(_tekst_eller_null(g["aegtefaelle_persona_key"]) and _tekst_eller_null(g["vielse_noegle"]),
                   "aegtefaelle_persona_key og vielse_noegle skal være tekst eller None")
    _grundlag_krav((g["ordinal"] > 0) == (g["vielse_noegle"] is not None), "vielse_noegle hører til netop en vielsesfamilie (ordinal>0)")
    va = g["vielse_aegtefaelle"]
    _grundlag_krav(va is None or (isinstance(va, dict) and set(va) == {"persona_key", "bundet"} and _tekst_ren(va["persona_key"])
                                  and isinstance(va["bundet"], bool)), "vielse_aegtefaelle er ugyldig")
    mor = any("overskrift" in b for b in g["born"] if isinstance(b, dict)) if isinstance(g["born"], list) else False
    _grundlag_krav(mor == ("mor_af_overskrift" in profil.get("valg", {})) or not g["born"],
                   "børnenes overskrift skal med, netop når profilen har valgt mor_af_overskrift")
    aegteskab_felter = {"ordinal", "valg"} | ({"bogens_nummer", "navn", "overset"} if mor else set())
    _grundlag_krav(isinstance(g["aegteskaber"], list) and all(
        isinstance(a, dict) and (set(a) == aegteskab_felter or not g["born"]) and _tal(a["ordinal"]) and (a["valg"] is None or isinstance(a["valg"], str))
        for a in g["aegteskaber"]), "aegteskaber er ugyldig")
    if "record_key" in element["noegle"]:
        _grundlag_krav(g["record_key"] == element["noegle"]["record_key"] and g["ordinal"] == element["noegle"].get("ordinal"),
                       "record_key/ordinal afviger fra nøglen", kode="MANIFEST_NOEGLE_UGYLDIG")
    _grundlag_krav(isinstance(g["born"], list), "born skal være en liste")
    for b in g["born"]:
        _noegle_felter_lukket(b, _FAMILY_BARN_FELTER | ({"overskrift"} if mor else set()), "barnet")
        o = b.get("overskrift")
        _grundlag_krav(o is None or (isinstance(o, dict) and set(o) == {"observation_id", "nummer", "navn"} and _uuid(o["observation_id"])
                                     and (o["nummer"] is None or _tal(o["nummer"], 1)) and _tekst_eller_null(o["navn"])), "barnets overskrift er ugyldig")
        _grundlag_krav(_tekst_ren(b["record_key"]) and _tekst_ren(b["persona_key"]), "barnets nøgler er tomme")
        _grundlag_krav(all(isinstance(b[f], bool) for f in ("bundet", "egen", "par_godkendt", "kun_navnepar", "fra_egen_post")),
                       "bundet, egen, par_godkendt, kun_navnepar og fra_egen_post skal være sandhedsværdier")
        _grundlag_krav(isinstance(b["par_klausuler"], list), "par_klausuler skal være en liste")
        for k in b["par_klausuler"]:
            _noegle_felter_lukket(k, _KLAUSUL_NOEGLER | {"ref"}, "parrets klausul")
            _grundlag_krav(_tekst_ren(k["occurrence_key"]) and _tal(k["char_from"]) and _tal(k["char_to"]) and k["char_from"] < k["char_to"],
                           "parrets klausul er ugyldig")
    _grundlag_krav(len({b["record_key"] for b in g["born"]}) == len(g["born"]), "dublet af barnets record_key")
    k = g["boerneklausul"]
    _grundlag_krav(k is None or (isinstance(k, dict) and set(k) == _KLAUSUL_NOEGLER
                                 and _tekst_ren(k["occurrence_key"]) and _tal(k["char_from"]) and _tal(k["char_to"])
                                 and k["char_from"] < k["char_to"]), "boerneklausul er ugyldig")
    if not g["foraelder_bundet"]:
        return _spring("foraelder_uden_person")
    if g["ordinal"] > 0 and not g["har_familie_valg"]:
        return _spring("vielsen_er_ikke_valgt_til_familie")
    if not g["foraelder_egen"]:
        return _spring("hovedpersonen_findes_allerede")                                                     # B37m
    # B37l: børnene hører kun til den familie, den delte regel peger på.
    if mor:
        import klassiske_regler   # sen import: modulet bruger dette
        egne = [b for b in g["born"] if klassiske_regler.barn_ordinal(g["aegteskaber"], (b["overskrift"] or {}).get("nummer"),
                                                                       (b["overskrift"] or {}).get("navn")) == g["ordinal"]]
    else:
        egne = g["born"] if barn_familie_ordinal(g["aegteskaber"]) == g["ordinal"] else []
    if any(b["kun_navnepar"] and b["bundet"] for b in egne):
        return {"kort": "navnepar"}                                                                       # B37r: før filteret
    born = sorted((b for b in egne if b["bundet"] and b["par_godkendt"] and b["egen"] and b["fra_egen_post"]), key=lambda b: b["record_key"])
    if g["ordinal"] == 0 and not born:
        return _spring("ingen_boern_uden_for_aegteskab")
    if g["ordinal"] > 0 and g["aegtefaelle_fremmed"]:
        return {"kort": "prod_person"}                                                                      # B37m
    if born:
        _grundlag_krav(k is not None, "børn kræver en boerneklausul")
        if any(not b["par_klausuler"] for b in born):
            return {"kort": "navnepar"}                                                                       # B37o
        if mor:   # klausulen er denne families, ikke alle forælderens børns
            faelles = [x for x in born[0]["par_klausuler"] if all(x in b["par_klausuler"] for b in born)]
            if not faelles:
                return {"kort": "flere_klausuler"}
            k = {f: faelles[0][f] for f in _KLAUSUL_NOEGLER}
        fundet = [[kl for kl in b["par_klausuler"] if {x: kl[x] for x in _KLAUSUL_NOEGLER} == k] for b in born]
        if any(not f for f in fundet) or len({json.dumps(f[0]["ref"], sort_keys=True) for f in fundet}) != 1:
            return {"kort": "flere_klausuler"}                                                                # B37o
    if g["ordinal"] > 0:
        # Serverens spejl: ægtefællen er vielsens ægtefælle-part, og en bundet ægtefælle kan ikke udelades (M6).
        if g["aegtefaelle_persona_key"] is not None:
            _grundlag_krav(va is not None and va["persona_key"] == g["aegtefaelle_persona_key"],
                           "aegtefaelle_persona_key er ikke vielsens ægtefælle-part")
            if not va["bundet"]:
                return _spring("aegtefaelle_uden_person")   # C-I8 (B36e): en navngiven, ubunden ægtefælle afvises af serveren (FAMILY_CREATE_PERSONA_UBUNDET); intet sendes
        _grundlag_krav(not (va is not None and va["bundet"] and g["aegtefaelle_persona_key"] is None),
                       "vielsens bundne ægtefælle skal med (aegtefaelle_persona_key)")
    else:
        _grundlag_krav(g["aegtefaelle_persona_key"] is None, "en eneforælderfamilie har ingen ægtefælle")
    return {
        "source_id": profil["source_id"],
        "record_key": g["record_key"],
        "ordinal": g["ordinal"],
        "foraelder_persona_key": g["foraelder_persona_key"],
        "aegtefaelle_persona_key": g["aegtefaelle_persona_key"],
        "vielse_noegle": g["vielse_noegle"],
        "born": [{"record_key": b["record_key"], "persona_key": b["persona_key"],
                  **({"overskrift": b["overskrift"] and {f: b["overskrift"][f] for f in ("observation_id", "nummer")}} if mor else {})} for b in born],
        "boerneklausul": k if born else None,
    }


def family_marriage_element_id(record_key: str, ordinal: int) -> str:
    """B37h: element 3 hedder `family_marriage:<samme hex som family_create-elementet>`."""
    return "family_marriage:" + family_create_element_id(record_key, ordinal).split(":", 1)[1]


_FAMILY_MARRIAGE_FELTER = {"record_key", "ordinal", "foraelder_persona_key", "foraelder_bundet", "foraelder_egen", "aegtefaelle_persona_key",
                           "aegtefaelle_bundet", "aegtefaelle_fremmed", "har_familie_valg", "vielse_noegle", "familie_element"}


def byg_family_marriage(element: dict, afgoerelse: dict | None, profil: dict) -> dict | None:
    """Payload til public.red_apply_reimport_family_marriage (S8 element 3, B37h; præcis seks nøgler: source_id, record_key, ordinal,
    foraelder_persona_key, aegtefaelle_persona_key, vielse_noegle; ingen person-id'er og ingen bogtekst). Serveren afleder familien (element 1),
    den accepterede vielse (element 2), ordinalen og personerne. Grundlaget er `{record_key, ordinal (>0), foraelder_persona_key,
    foraelder_bundet, foraelder_egen, aegtefaelle_persona_key|None, aegtefaelle_bundet, aegtefaelle_fremmed, har_familie_valg, vielse_noegle,
    familie_element}`; `familie_element` er sand, når element 1 (byg_family_create) gav en payload (ikke et kort og ikke None);
    flagene er kendsgerninger fra kæden (identitetsbinding, ejerskab) og forlader aldrig byggeren. En eneforælderfamilie (ordinal 0) har intet
    element 3 (grundlagsfejl). Byggeren springer over (None) eller giver et kort i stedet for at lade serveren afvise (B37f, B37m):
      - element 1 gav ingen payload (navnepar, flere_klausuler, prod_person eller intet): None (ingen familie i skrivelisten; I-1);
      - hovedpersonen har ingen identitetsbinding, eller vielsen mangler B2-rækken `{"valg":"familie"}`: None;
      - ægtefællen er ubundet eller findes ikke (der er intet at promovere; serveren kræver begge partnere): None;
      - hovedpersonen er en prod-person, eller ægtefællen en skjult prod-person (`aegtefaelle_fremmed`): kort `prod_person`.
    En offentlig ægtefælle er ikke fremmed: serveren sender den gennem `udskyd_partner` (promotionen skrives ved aktiveringen).
    Selektorkontrakten (Task 20): elementet står efter familie-elementet og vielsens accept (`familie-accept-v1`) i S8-rækkefølgen, og
    `vielse_noegle` er B32's nøgle for netop denne vielse. Registreret i PAYLOAD_BYGGERE (Task 20b).
    """
    g = element["grundlag"]
    _ingen_database(element)
    _noegle_felter_lukket(g, _FAMILY_MARRIAGE_FELTER, "grundlaget")
    _grundlag_krav(_tekst_ren(g["record_key"]) and _tekst_ren(g["foraelder_persona_key"]), "record_key eller foraelder_persona_key er tom")
    _grundlag_krav(_tal(g["ordinal"], 1) and g["ordinal"] <= 99, "ordinal skal være et heltal 1-99 (en eneforælderfamilie har intet element 3)")
    for felt in ("foraelder_bundet", "foraelder_egen", "aegtefaelle_bundet", "aegtefaelle_fremmed", "har_familie_valg", "familie_element"):
        _grundlag_krav(isinstance(g[felt], bool), f"{felt} skal være en sandhedsværdi")
    _grundlag_krav(_tekst_ren(g["vielse_noegle"]) and re.fullmatch(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}#[0-9a-f]{64}",
                                                                   g["vielse_noegle"]) is not None, "vielse_noegle skal være uuid#sha256-hex")
    _grundlag_krav(_tekst_eller_null(g["aegtefaelle_persona_key"]), "aegtefaelle_persona_key skal være tekst eller None")
    _grundlag_krav((g["aegtefaelle_persona_key"] is not None) or not g["aegtefaelle_bundet"], "en bundet ægtefælle skal have en persona-nøgle")
    if "record_key" in element["noegle"]:
        _grundlag_krav(g["record_key"] == element["noegle"]["record_key"] and g["ordinal"] == element["noegle"].get("ordinal"),
                       "record_key/ordinal afviger fra nøglen", kode="MANIFEST_NOEGLE_UGYLDIG")
    if not g["foraelder_bundet"]:
        return _spring("foraelder_uden_person")
    if not g["har_familie_valg"]:
        return _spring("vielsen_er_ikke_valgt_til_familie")
    if g["aegtefaelle_persona_key"] is None or not g["aegtefaelle_bundet"]:
        return _spring("aegtefaelle_uden_person")
    if not g["familie_element"]:
        return _spring("familien_skrives_ikke")
    if not g["foraelder_egen"] or g["aegtefaelle_fremmed"]:
        return {"kort": "prod_person"}                                                                      # B37m
    return {
        "source_id": profil["source_id"],
        "record_key": g["record_key"],
        "ordinal": g["ordinal"],
        "foraelder_persona_key": g["foraelder_persona_key"],
        "aegtefaelle_persona_key": g["aegtefaelle_persona_key"],
        "vielse_noegle": g["vielse_noegle"],
    }


def membership_create_element_id(persona_key: str) -> str:
    """B38a: elementet hedder `membership-create:<persona_key>` (som koen-rule); personen afledes af personaens identitet."""
    return "membership-create:" + persona_key


_MEMBERSHIP_CREATE_FELTER = {"record_key", "persona_key", "bundet", "egen", "er_oprettelsespersona", "placering", "har_slaegtskort",
                             "placering_rolle"}


def byg_membership_create(element: dict, afgoerelse: dict | None, profil: dict) -> dict | None:
    """Payload til public.red_apply_reimport_membership_create (præcis to nøgler: persona_key og grundlag; ingen person-id, slægt eller
    linje, B38a/B38b). Serveren afleder personen af personaens accepterede identitet og slægt/linje af placeringen (stamtavle) eller af
    B2-slægtskortet (uden_koordinat); payloaden bærer kun, hvilken af de to veje der gælder: `{"art":"stamtavle",
    "source_record_placement_id":<uuid>}` eller `{"art":"uden_koordinat","noegle":<record_key>}`.
    Grundlaget er `{record_key, persona_key, bundet, egen, er_oprettelsespersona, placering, placering_rolle, har_slaegtskort}`; flagene er
    kendsgerninger fra kæden. `placering_rolle` er rollen på personaens gældende, accepterede persona-placering på postens record
    (`principal_member` eller `co_principal`), eller None uden en sådan (uden_koordinat). Placeringens id kommer fra databasen (I1, som byg_person_create): `element["database"]` er præcis
    `{"source_record_placements": [uuid, ...]}`, de gældende, accepterede placeringer på postens record.
    Selektorkontrakten (Task 20): listen læses fra `private.source_record_placement_current` (decision_status accepted) før kørslen, og
    kun for oprettelsespersonaer, hvis persona-placering har rollen `principal_member` (M1; serveren kræver den rolle). Byggeren springer
    over (None) på alt, serveren ville afvise og dermed vælte batchen (B38a, B37f): personaen er ubundet, bundet til en prod-person
    (`egen` falsk), eller ikke oprettelsespersonaen (ægtefælle eller klyngemedlem); en stamtavlepost uden præcis én gældende placering;
    en uden_koordinat-post, hvis record har en placering, eller uden slægtskort. En oprettelsespersona, hvis placering har rollen
    `co_principal` (S5 genbruger den, men membership_create kræver `principal_member`; I3), giver kortet `{"kort": "co_principal"}`,
    aldrig en payload (MEMBERSHIP_CREATE_PLACERING ville vælte batchen). Registreret i PAYLOAD_BYGGERE (Task 20b).
    """
    g = element["grundlag"]
    _noegle_felter_lukket(g, _MEMBERSHIP_CREATE_FELTER, "grundlaget")
    _grundlag_krav(g["placering_rolle"] in PLACEMENT_ROLLER + (None,), "placering_rolle skal være principal_member, co_principal eller None")
    db = element.get("database")
    _grundlag_krav(isinstance(db, dict) and set(db) == {"source_record_placements"} and isinstance(db["source_record_placements"], list)
                   and all(_uuid(x) for x in db["source_record_placements"]), "database.source_record_placements er ugyldig")
    _grundlag_krav(_tekst_ren(g["record_key"]) and _tekst_ren(g["persona_key"]), "record_key eller persona_key er tom")
    _grundlag_krav(len(g["record_key"]) <= 200, "record_key er over 200 tegn (serverens loft på noegle)")
    for felt in ("bundet", "egen", "er_oprettelsespersona", "har_slaegtskort"):
        _grundlag_krav(isinstance(g[felt], bool), f"{felt} skal være en sandhedsværdi")
    _grundlag_krav(g["placering"] in ("stamtavle", "uden_koordinat"), "placering skal være stamtavle eller uden_koordinat")
    if "persona_key" in element["noegle"]:
        _grundlag_krav(g["persona_key"] == element["noegle"]["persona_key"], "persona_key afviger fra nøglen",
                       kode="MANIFEST_NOEGLE_UGYLDIG")
    if not g["bundet"] or not g["egen"] or not g["er_oprettelsespersona"]:
        return _spring("person_ikke_oprettet_af_posten")
    if g["placering_rolle"] == "co_principal":
        return {"kort": "co_principal"}                                                                    # I3
    placeringer = db["source_record_placements"]
    if g["placering"] == "stamtavle":
        if len(placeringer) != 1:
            return _spring("ikke_praecis_en_placering")
        return {"persona_key": g["persona_key"],
                "grundlag": {"art": "stamtavle", "source_record_placement_id": placeringer[0]}}
    if placeringer or not g["har_slaegtskort"]:
        return _spring("uden_slaegtskort")
    return {"persona_key": g["persona_key"], "grundlag": {"art": "uden_koordinat", "noegle": g["record_key"]}}


#: B36a: formerne for dispositionsrækkerne i afgørelsespakken (art hovedpost og aegteskab), som import_godkendelse validerer dem.
DISPOSITION_HOVEDPOST_GRUNDE = ("ikke_oprettet", "prod_person")
DISPOSITION_AEGTESKAB_GRUNDE = ("nn", "uden_navn", "ikke_oprettet", "prod_person", "hovedpost_ikke_oprettet")


def byg_disposition(element: dict, afgoerelse: dict | None, profil: dict) -> dict:
    """En række til afgørelsespakkens `dispositioner` (art, noegle, vaerdi), ikke en payload: dispositionerne skrives kun af
    import_godkendelse (B2, B22, B36a; ingen dispositionswriter). Grundlaget er `{art, noegle, valg, grund}`:
    vielse_konfidens -> `{"konfidens": sandsynlig|formodet}` (grund None; kun databasen til ældre udgaver kender den);
    hovedpost -> `{"grund": ikke_oprettet|prod_person}` (valg skal være None); aegteskab -> `{"valg":"familie"}` (grund None) eller
    `{"valg":"disposition","grund": nn|uden_navn|ikke_oprettet|prod_person|hovedpost_ikke_oprettet}`. Nøglen er hverken et tal eller et
    uuid (4a-reglen). Registreres i kæden i Task 20.
    """
    g = element["grundlag"]
    _noegle_felter_lukket(g, {"art", "noegle", "valg", "grund"}, "grundlaget")
    _grundlag_krav(g["art"] in ("hovedpost", "aegteskab", "vielse_konfidens", "samme_person"), "art er ugyldig")
    _grundlag_krav(_tekst_ren(g["noegle"]) and re.fullmatch(r"([+-]?[0-9]+|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})",
                                                                g["noegle"].strip(), re.IGNORECASE) is None, "noegle er ugyldig")
    if g["art"] == "hovedpost":
        _grundlag_krav(g["valg"] is None and g["grund"] in DISPOSITION_HOVEDPOST_GRUNDE, "hovedpostens grund er ugyldig")
        vaerdi = {"grund": g["grund"]}
    elif g["art"] == "vielse_konfidens":
        _grundlag_krav(g["valg"] in VIELSE_KONFIDENSER and g["grund"] is None and VIELSE_NOEGLE_RE.fullmatch(g["noegle"]) is not None, "vielsens konfidens er ugyldig")
        vaerdi = {"konfidens": g["valg"]}
    elif g["art"] == "samme_person":   # valg: post:<record_key> eller person:<id>; grund: begrundelsen, som forbindelsen bærer
        m = SAMME_PERSON_VALG_RE.fullmatch(g["valg"]) if isinstance(g["valg"], str) else None
        _grundlag_krav(m is not None and isinstance(g["grund"], str) and g["grund"].strip() != "" and m.group("post") != g["noegle"], "samme person er ugyldig")
        return {"art": "samme_person", "noegle": g["noegle"], **(
            {"vaerdi": {"maal": "post", "begrundelse": g["grund"], "record_key": m.group("post")}} if m.group("post") else
            {"vaerdi": {"maal": "person", "begrundelse": g["grund"]}, "person_id": int(m.group("person"))})}
    elif g["valg"] == "familie":
        _grundlag_krav(g["grund"] is None, "en familie har ingen grund")
        vaerdi = {"valg": "familie"}
    else:
        _grundlag_krav(g["valg"] == "disposition" and g["grund"] in DISPOSITION_AEGTESKAB_GRUNDE, "aegteskabets valg eller grund er ugyldig")
        vaerdi = {"valg": "disposition", "grund": g["grund"]}
    return {"art": g["art"], "noegle": g["noegle"], "vaerdi": vaerdi}


#: En vielse, bogen eller redaktøren er usikker på. »Sikker« er standarden og skrives ikke.
VIELSE_KONFIDENSER = ("sandsynlig", "formodet")
#: Posten er samme person som en anden post i bogen eller en person, der findes i databasen i forvejen.
SAMME_PERSON_VALG_RE = re.compile(r"post:(?P<post>\S+)|person:(?P<person>-?[1-9][0-9]{0,15})")
#: Forbindelsens begrundelse, når svaret er givet på identitetskortet; den står på forbindelsen, så den siger ikke, hvem der svarede.
SAMME_PERSON_KORT = "Redaktionen har afgjort, at det er samme person."
DISPOSITION_KLAUSUL_GRUNDE = ("ikke_aegteskab", "overset_godkendt")


def byg_klausul_disposition(element: dict, afgoerelse: dict | None, profil: dict) -> dict:
    """B36g: klausuldispositionen for markører uden brugbart S3-forslag (S3 overså ægteskabet, det eneste forslag er afvist, eller
    markøren er falsk). Grundlaget er `{occurrence_key, grund, daekker}`; rækken bliver
    `{"art":"aegteskab","noegle":"klausul:<occurrence_key>","vaerdi":{"valg":"klausul","grund":..,"daekker":n}}`. `daekker` er antallet
    af markører i postens klausuler, dispositionen lukker (heltal >= 1; gaten tæller den kun, hvis den ikke overstiger antallet).
    """
    g = element["grundlag"]
    _noegle_felter_lukket(g, {"occurrence_key", "grund", "daekker"}, "grundlaget")
    _grundlag_krav(_tekst_ren(g["occurrence_key"]), "occurrence_key er tom")
    _grundlag_krav(g["grund"] in DISPOSITION_KLAUSUL_GRUNDE, "klausulens grund er ugyldig")
    _grundlag_krav(_tal(g["daekker"], 1), "daekker skal være et heltal >= 1")
    return {"art": "aegteskab", "noegle": "klausul:" + g["occurrence_key"],
            "vaerdi": {"valg": "klausul", "grund": g["grund"], "daekker": g["daekker"]}}


# --- 7b L1b Task 20c: godkendelse, accept og identitetsregel fra pakken -------------------------------------------------
# Rene funktioner (ingen database). Payloadformerne er writernes (schema.sql: red_apply_reimport_import_godkendelse,
# _interpretation_accept og _identity_rule); serveren er autoriteten og genkontrollerer alt mod databasen.

ACCEPT_REGLER = {"pakke-accept-v1": ("person.name", "person.birth", "person.death"),
                 "relationspersona-accept-v1": ("person.birth", "person.death"),
                 "familie-accept-v1": ("relation.marriage",)}
FAMILY_REF_RE = re.compile(r"^family_create:[0-9a-f]{64}$")
IDENTITET_REGEL = "import-klynge-v1"
IDENTITET_GRUNDLAG = ("ny_person", "klynge", "kort_samme")
DISPOSITION_ARTER = ("slaegt", "identitet", "hovedpost", "aegteskab", "prod_person", "uden_familie", "foraeldre_par",
                     "doedsgrundlag", "vielse_konfidens", "samme_person")
_TAL_ELLER_UUID = re.compile(r"[+-]?[0-9]+|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", re.IGNORECASE)
#: R's sikre heltalsgrænse (apply_reimport_helpers.R reimport_json_safe_max): et større id mister præcision i jsonlite.
R_HELTAL_MAKS = 9_007_199_254_740_991


def _id_nogle_i(v: Any) -> bool:
    """Serverens id-fri-regel for en dispositions `vaerdi`: ingen nøgle `id`/`ids`/`*_id(s)` (uanset versaler) og ingen
    uuid-streng, uanset dybde."""
    if isinstance(v, dict):
        return any(re.search(r"(^|_)ids?$", k, re.IGNORECASE) or _id_nogle_i(x) for k, x in v.items())
    if isinstance(v, list):
        return any(_id_nogle_i(x) for x in v)
    return isinstance(v, str) and UUID_RE.fullmatch(v.lower()) is not None


def _disposition_ren(d: Any) -> dict:
    """En dispositionsrække som import_godkendelse validerer den (lukkede former, id-fri, B36a/C-I2/B37j). Strengere end serveren
    på identitet (lukket for alle tre grundlag), så en payload, der bygges her, aldrig afvises af formen. `foraeldre_par` tjekkes kun
    på rækkens form (konfidens, kuld, 1-20 klausuler); klausulelementerne valideres ikke her, som serveren gør
    (private.foraeldre_par_vaerdi_ok)."""
    def krav(ok: bool, hvad: str) -> None:
        _grundlag_krav(bool(ok), f"disposition: {hvad}", kode="MANIFEST_DISPOSITION_UGYLDIG")
    krav(isinstance(d, dict) and {"art", "noegle", "vaerdi"} <= set(d) <= {"art", "noegle", "vaerdi", "person_id"}, "forkert form")
    art, noegle, v = d["art"], d["noegle"], d["vaerdi"]
    krav(art in DISPOSITION_ARTER, f"ukendt art {art!r}")
    krav(isinstance(noegle, str) and noegle.strip() != "" and _TAL_ELLER_UUID.fullmatch(noegle.strip()) is None,
         "noegle skal være en tekst, hverken tal eller uuid")
    krav(isinstance(v, dict) and not _id_nogle_i(v), "vaerdi skal være et id-frit objekt")
    if "person_id" in d:
        pid = d["person_id"]
        krav(art in ("identitet", "prod_person", "samme_person") and _heltal(pid) and abs(pid) <= R_HELTAL_MAKS, "person_id er ugyldigt eller på forkert art")
    if art == "identitet":
        g = v.get("grundlag")
        krav(g in IDENTITET_GRUNDLAG, "identitetens grundlag er ugyldigt")
        krav(set(v) == {"grundlag", "klynge", "oprettelsespost"} if g == "klynge" else set(v) == {"grundlag"}, "identitetens form er ugyldig")
        krav((g == "kort_samme") == ("person_id" in d), "person_id hører til kort_samme og kun til den")
        if g == "klynge":
            krav(_hex(v["klynge"]) and _tekst(v["oprettelsespost"]), "klyngens sha eller oprettelsespost er ugyldig")
    elif art == "hovedpost":
        krav(v in ({"grund": "ikke_oprettet"}, {"grund": "prod_person"}), "hovedpostens form er ugyldig")
    elif art == "aegteskab":
        if noegle.startswith("klausul:"):
            krav(set(v) == {"valg", "grund", "daekker"} and v["valg"] == "klausul" and v["grund"] in DISPOSITION_KLAUSUL_GRUNDE
                 and _tal(v["daekker"], 1) and v["daekker"] <= 999_999, "klausuldispositionens form er ugyldig")
        else:
            krav(v == {"valg": "familie"} or (set(v) == {"valg", "grund"} and v["valg"] == "disposition"
                                              and v["grund"] in DISPOSITION_AEGTESKAB_GRUNDE), "ægteskabsdispositionens form er ugyldig")
    elif art == "foraeldre_par":
        k = v.get("klausuler")
        krav(set(v) == {"input_sha256", "klausuler", "konfidens", "kuld"} and _hex(v["input_sha256"])
             and v["konfidens"] in ("sikker", "sandsynlig", "formodet") and (v["kuld"] is None or isinstance(v["kuld"], str))
             and isinstance(k, list) and 1 <= len(k) <= 20, "forældreparrets form er ugyldig")
    elif art == "vielse_konfidens":
        krav(VIELSE_NOEGLE_RE.fullmatch(noegle) is not None and set(v) == {"konfidens"} and v["konfidens"] in VIELSE_KONFIDENSER, "vielsens konfidens er ugyldig")
    elif art == "samme_person":
        krav(isinstance(v.get("begrundelse"), str) and v["begrundelse"].strip() != "", "samme person kræver en begrundelse")
        krav(set(v) == {"maal", "begrundelse"} and v["maal"] == "person" if "person_id" in d else
             set(v) == {"maal", "begrundelse", "record_key"} and v["maal"] == "post" and _tekst(v["record_key"]) and v["record_key"] != noegle, "målet for samme person er ugyldigt")
    elif art == "doedsgrundlag":
        krav(set(v) == {"valg", "grundlag_sha256"} and v["valg"] in ("afdoed", KAN_LEVE) and _hex(v["grundlag_sha256"]), "dødskortets form er ugyldig")
    elif art == "slaegt":
        krav(set(v) == {"struktur_noegle"} and isinstance(v["struktur_noegle"], str) and SLUG_RE.fullmatch(v["struktur_noegle"]),
             "slægtskortets form er ugyldig")
    return d


def _disposition_noegle(d: dict) -> tuple[str, str]:
    return d["art"], d["noegle"]


def byg_samme_som(element: dict, afgoerelse: dict | None, profil: dict) -> dict:
    """Payload til public.red_apply_reimport_samme_som: præcis {record_key, source_id}. De to personer og begrundelsen finder serveren selv i den
    godkendte disposition."""
    g = element["grundlag"]
    _noegle_felter_lukket(g, {"record_key"}, "grundlaget")
    _grundlag_krav(_tekst(g["record_key"]) and g["record_key"] == element["noegle"].get("record_key"), "record_key er ugyldig")
    return {"record_key": g["record_key"], "source_id": profil["source_id"]}


def byg_tillaeg(element: dict, afgoerelse: dict | None, profil: dict) -> dict:
    """Payload til public.red_apply_reimport_tillaeg (#883): trinnets egen payload uændret. Trinnets funktion på serveren kender formen; her kræves
    kun, at der er noget, undtagen i trinnene om nye personer, hvis payload altid er tom. Navne og tekst står aldrig i nøglen, for den gemmes i
    databasens hændelse, og det gør payloaden ikke."""
    g = element["grundlag"]
    if element["noegle"].get("trin") in TILLAEG_TOMME_TRIN:
        _grundlag_krav(g == {}, "trinnet har ingen payload")
    else:
        _grundlag_krav(bool(g), "et trin i et tillæg skal have en payload")
    return copy.deepcopy(g)


def kraev_ingen_kaede(raekker: list[dict]) -> None:
    """Serverens regel (IMPORT_GODKENDELSE_SAMME_PERSON_KAEDE): en post, der selv er samme person som en tredje, kan ikke være målet."""
    maal = {r["noegle"]: r["vaerdi"].get("record_key") for r in raekker if r["art"] == "samme_person"}
    kaede = sorted(n for n, m in maal.items() if m in maal)
    if kaede:
        n = kaede[0]
        raise ManifestFejl("MANIFEST_SAMME_PERSON_KAEDE", f"{n} er samme person som {maal[n]}, som selv peger videre; lad begge pege på den sidste post eller person")


def byg_import_godkendelse(s3_pakke_sha256: str, afgoerelse_sha256: str, s3_manifester: list[dict], dispositioner: list[dict]) -> dict:
    """Payloaden til public.red_apply_reimport_import_godkendelse: {s3_pakke_sha256, afgoerelse_sha256, s3_manifester:
    [{batch_id, manifest_text}], dispositioner}. `s3_manifester` sorteres på batch_id og `dispositioner` på (art, noegle), så
    inputrækkefølgen aldrig når payloaden; en dublet (art, noegle) er MANIFEST_DISPOSITION_DUBLET (serveren: DISPOSITION_UGYLDIG).

    Byte-stabilitet (serveren hasher `p_payload::text` og afviser en anden payload i samme kørsel som IMPORT_GODKENDELSE_DRIFT):
    runneren sender JSON-teksten som `$3::jsonb`, og `jsonb::text` er en funktion af værdien alene (nøgler sorteret efter
    længde og bytes, faste mellemrum); kun array-rækkefølgen bevares, og den fastlægger vi her. Tallene er heltal."""
    _grundlag_krav(_hex(s3_pakke_sha256) and _hex(afgoerelse_sha256), "pakke- eller afgørelsessha er ikke hex64")
    _grundlag_krav(isinstance(s3_manifester, list), "s3_manifester er ikke en liste")
    for m in s3_manifester:
        _noegle_felter_lukket(m, {"batch_id", "manifest_text"}, "s3_manifester")
        _grundlag_krav(_uuid(m["batch_id"]) and isinstance(m["manifest_text"], str), "batch_id eller manifest_text er ugyldig")
    _grundlag_krav(len({m["batch_id"] for m in s3_manifester}) == len(s3_manifester), "batch_id står to gange")
    _grundlag_krav(isinstance(dispositioner, list), "dispositioner er ikke en liste")
    rene = [_disposition_ren(copy.deepcopy(d)) for d in dispositioner]
    kraev_ingen_kaede(rene)
    if len({_disposition_noegle(d) for d in rene}) != len(rene):
        raise ManifestFejl("MANIFEST_DISPOSITION_DUBLET", "to dispositioner har samme (art, noegle)")
    return {"s3_pakke_sha256": s3_pakke_sha256, "afgoerelse_sha256": afgoerelse_sha256,
            "s3_manifester": sorted((dict(m) for m in s3_manifester), key=lambda m: m["batch_id"]),
            "dispositioner": sorted(rene, key=_disposition_noegle)}


#: Tillægsgodkendelsen (B41) må kun rumme disse arter, og en vielse kun afgøres på de to måder (serveren: IMPORT_GODKENDELSE_TILLAEG_ART hhv.
#: IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG).
TILLAEG_ARTER = ("identitet", "doedsgrundlag", "aegteskab")
VIELSE_JA = {"valg": "familie"}
VIELSE_NEJ = {"valg": "disposition", "grund": "ikke_oprettet"}
VIELSE_NOEGLE_RE = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}#[0-9a-f]{64}")


def byg_import_godkendelse_tillaeg(tillaeg_til: str, s3_pakke_sha256: str, afgoerelse_sha256: str, dispositioner: list[dict]) -> dict:
    """Payloaden til tillægsgodkendelsen: præcis {tillaeg_til, s3_pakke_sha256, afgoerelse_sha256, dispositioner} og mindst én disposition.
    `tillaeg_til` er hovedgodkendelsens `afgoerelse_sha256`; `s3_pakke_sha256` er den samme som dens. Rækkerne valideres og sorteres som
    hovedgodkendelsens (byte-stabilt), men kun arterne i TILLAEG_ARTER og kun vielsens to værdier er lovlige."""
    _grundlag_krav(_hex(tillaeg_til), "tillaeg_til er ikke hex64")
    p = byg_import_godkendelse(s3_pakke_sha256, afgoerelse_sha256, [], dispositioner)
    del p["s3_manifester"]
    _grundlag_krav(bool(p["dispositioner"]), "et tillæg skal have mindst én disposition", kode="MANIFEST_DISPOSITION_UGYLDIG")
    for d in p["dispositioner"]:
        _grundlag_krav(d["art"] in TILLAEG_ARTER, f"arten {d['art']!r} hører ikke til et tillæg", kode="MANIFEST_DISPOSITION_UGYLDIG")
        _grundlag_krav(d["art"] != "aegteskab" or (VIELSE_NOEGLE_RE.fullmatch(d["noegle"]) is not None and d["vaerdi"] in (VIELSE_JA, VIELSE_NEJ)),
                       "vielsens nøgle eller værdi er ugyldig i et tillæg", kode="MANIFEST_DISPOSITION_UGYLDIG")
        _grundlag_krav(d["art"] != "doedsgrundlag" or d["vaerdi"]["valg"] == "afdoed", "en ægtefælle oprettes kun som afdød", kode="MANIFEST_DISPOSITION_UGYLDIG")
    return {"tillaeg_til": tillaeg_til, **p}


def _byg_import_godkendelse_element(element: dict, afgoerelse: Any, profil: dict) -> dict:
    """Godkendelsen som manifestelement: grundlaget er de fire argumenter; nøglen er `afgoerelse_sha256` (id'et `import-godkendelse:<sha>`).
    Et grundlag med `tillaeg_til` er tillægget (uden `s3_manifester`)."""
    g = element["grundlag"]
    _ingen_database(element)
    if "tillaeg_til" in g:
        _noegle_felter_lukket(g, {"tillaeg_til", "s3_pakke_sha256", "afgoerelse_sha256", "dispositioner"}, "tillæggets grundlag")
        _grundlag_krav(g["afgoerelse_sha256"] == element["noegle"]["afgoerelse_sha256"], "afgoerelse_sha256 afviger fra nøglen",
                       kode="MANIFEST_NOEGLE_UGYLDIG")
        return byg_import_godkendelse_tillaeg(g["tillaeg_til"], g["s3_pakke_sha256"], g["afgoerelse_sha256"], g["dispositioner"])
    _noegle_felter_lukket(g, {"s3_pakke_sha256", "afgoerelse_sha256", "s3_manifester", "dispositioner"}, "grundlaget")
    _grundlag_krav(g["afgoerelse_sha256"] == element["noegle"]["afgoerelse_sha256"], "afgoerelse_sha256 afviger fra nøglen",
                   kode="MANIFEST_NOEGLE_UGYLDIG")
    return byg_import_godkendelse(g["s3_pakke_sha256"], g["afgoerelse_sha256"], g["s3_manifester"], g["dispositioner"])


def byg_interpretation_accept(element: dict, afgoerelse: Any, profil: dict) -> dict:
    """Payload til public.red_apply_reimport_interpretation_accept: {interpretation_key, version, predicate, value_sha256, regel,
    package_sha256, family_ref?} (family_ref netop for familie-accept-v1). Grundlaget er payloaden; `package_sha256` er S3-pakkens sha
    (godkendelsens `s3_pakke_sha256`, ikke nødvendigvis manifestets egen pakke-sha, som ændres, når gatens poster kommer i pakken).
    Prædikatet skal passe til reglen (serveren: INTERPRETATION_ACCEPT_PRAEDIKAT). Elementet nøgles på interpretation_key (id'et
    `interpretation-accept:<interpretation_key>`); en fortolkning accepteres højst én gang pr. kørsel."""
    g = element["grundlag"]
    _ingen_database(element)
    familie = g.get("regel") == "familie-accept-v1"
    _noegle_felter_lukket(g, {"interpretation_key", "version", "predicate", "value_sha256", "regel", "package_sha256"}
                          | ({"family_ref"} if familie else set()), "grundlaget")
    _grundlag_krav(_uuid(g["interpretation_key"]), "interpretation_key er ikke et uuid")
    _grundlag_krav(g["interpretation_key"] == element["noegle"]["interpretation_key"], "interpretation_key afviger fra nøglen",
                   kode="MANIFEST_NOEGLE_UGYLDIG")
    _grundlag_krav(_tal(g["version"], 1) and g["version"] <= 999_999_999, "version er ugyldig")
    _grundlag_krav(g["regel"] in ACCEPT_REGLER and g["predicate"] in ACCEPT_REGLER[g["regel"]], "regel eller prædikat er ugyldigt")
    _grundlag_krav(_hex(g["value_sha256"]) and _hex(g["package_sha256"]), "value_sha256 eller package_sha256 er ikke hex64")
    if familie:
        _grundlag_krav(isinstance(g["family_ref"], str) and FAMILY_REF_RE.fullmatch(g["family_ref"]) is not None, "family_ref er ugyldig")
    return dict(g)


def byg_identity_rule(element: dict, afgoerelse: Any, profil: dict) -> dict | None:
    """Payload til public.red_apply_reimport_identity_rule. Grundlaget er `{persona_key, grundlag, identitet_version, klynge?,
    person_id?}`: `klynge` (sha256 af klyngen) giver {grundlag, identitet_version, klynge, rule, source_id, source_persona_id},
    `kort_samme` (prod-personen, `person_id`) giver {grundlag, identitet_version, noegle=persona_key, person_id, rule, source_id,
    source_persona_id}; `ny_person` er ikke en regel (R8a) og giver None, så elementet springes over. Afgørelsen står i
    godkendelsens identitetsrække (dispositioner_fra_pakke), aldrig i payloaden. Nøgle: persona_key (id'et `identity-rule:<persona_key>`)."""
    g = element["grundlag"]
    _ingen_database(element)
    art = g.get("grundlag")
    _grundlag_krav(art in IDENTITET_GRUNDLAG, "identitetens grundlag er ugyldigt")
    ekstra = {"klynge": {"klynge", "oprettelsespost"}, "kort_samme": {"person_id"}, "ny_person": set()}[art]
    _noegle_felter_lukket(g, {"persona_key", "grundlag", "identitet_version"} | ekstra, "grundlaget")
    _grundlag_krav(_tekst_ren(g["persona_key"]) and g["persona_key"] == element["noegle"]["persona_key"],
                   "persona_key er tom eller afviger fra nøglen", kode="MANIFEST_NOEGLE_UGYLDIG")
    _grundlag_krav(_tal(g["identitet_version"]), "identitet_version er ugyldig")
    if art == "ny_person":
        return _spring("ny_person_oprettes_af_s5_s6")
    if art == "klynge":
        _grundlag_krav(_tekst_ren(g["oprettelsespost"]), "oprettelsespost er tom")
        if g["oprettelsespost"] == g["persona_key"]:
            return _spring("oprettelsesposten")  # den oprettes af S5; serveren afviser en klynge-regel for den (IDENTITY_RULE_OPRETTELSESPOST)
    payload = {"grundlag": art, "identitet_version": g["identitet_version"], "rule": IDENTITET_REGEL,
               "source_id": profil["source_id"], "source_persona_id": import_persona_id(profil["source_id"], g["persona_key"])}
    if art == "klynge":
        _grundlag_krav(_hex(g["klynge"]), "klynge er ikke hex64")
        payload["klynge"] = g["klynge"]
    else:
        _grundlag_krav(_heltal(g["person_id"]) and abs(g["person_id"]) <= R_HELTAL_MAKS, "person_id er ugyldigt")
        payload.update(noegle=g["persona_key"], person_id=g["person_id"])
    return payload


def _kortafgoerelse(pakke: dict, noegle: dict, grundlag_sha: str) -> dict | None:
    """Pakkens gyldige afgørelse for et kort: art kort, samme nøgle og samme input_sha256 (en forældet lukker aldrig)."""
    for a in pakke["afgoerelser"]:
        if a["art"] == kg.KORT_ART and a["noegle"] == noegle and a["input_sha256"] == grundlag_sha:
            return a
    return None


def doedsvalg(valg: dict) -> tuple[str, ...]:
    """Svarene på en hovedposts dødskort, der opretter personen, efter kædeprofilens `valg`."""
    return ("afdoed", KAN_LEVE) if valg.get("kan_leve") is True else ("afdoed",)


def _kraev_regelversion(grundlag: dict, valg: dict) -> None:
    _grundlag_krav(grundlag.get("regel", 1) == valg.get("doedsregel_version", 1), "doedsgrundlagets regelversion er ikke profilens",
                   kode="MANIFEST_DOEDSREGEL_AFVIGER")


def _kraev_ingen_modsigelse(pakke: dict, noegle: dict) -> None:
    """Dødsreglen er opfyldt, så serveren opretter eller binder personen som afdød uden kort. Har redaktøren på et tidligere eller det aktuelle
    grundlag svaret andet end »afdoed«, vinder svaret: kæden stopper, og posten tages ud med opret_ikke, eller svaret fjernes bevidst."""
    if any(a["art"] == kg.KORT_ART and a["noegle"] == noegle and a["valg"] != "afdoed" for a in pakke["afgoerelser"]):
        navn = noegle.get("record_key") or noegle.get("persona_key")
        raise ManifestFejl("MANIFEST_DOEDSREGEL_MODSIGER_SVAR", f"{navn}: bogens årstal opfylder nu dødsreglen, men dødskortet er besvaret med andet end "
                           "afdoed; tag posten ud med identitetsvalget opret_ikke, eller fjern svaret, hvis personen er død")


def _identitetsvalg(gate: dict, pakke: dict) -> dict[str, tuple[str, dict]]:
    """{persona_key: (valg, klynge)} for alle gatens personaer (kandidatgate.afgjort_valg); åbne kort er MANIFEST_KORT_AABENT."""
    aabne = kg.aabne_kort(gate, pakke)  # tjekker også, at pakken bærer gatens poster uændret (GateFejl GATE_PAKKE_AFVIGER)
    if aabne:
        # Samme form som de andre arters kort ({art, noegle, grund, input_sha256}) og valgene; gatens rigere kort (kandidater) står i gate-trinnet.
        kort = [{"art": "identitet", "noegle": kg.persona_noegle(k["persona_key"]), "grund": f"identitet: {k['persona_key']}",
                 "input_sha256": k["input_sha256"], "valg": k["valg"]} for k in aabne]
        raise ManifestFejl("MANIFEST_KORT_AABENT", f"identitet: {len(aabne)} åbne kort, første {aabne[0]['persona_key']}",
                           art="identitet", aabne_kort=kort)
    return {m: (kg.afgjort_valg(gate, pakke, m, k), k) for m, k in kg.alle_personer(gate)}


def udtagne_personaer(gate: dict, pakke: dict) -> set[str]:
    """De personaer, redaktøren har taget ud med `opret_ikke`. Afhænger kun af gaten og pakken, så en frossen godkendelse kan efterprøves."""
    return {m for m, k in kg.alle_personer(gate) if kg.afgjort_valg(gate, pakke, m, k) == kg.OPRET_IKKE}


def _kort_samme_raekke(m: str, v: str, k: dict) -> dict:
    person = kg.kort_samme_person(v)   # kort_samme:<person_id>: prod-personen, som skal stå i gatens liste; uden id præcis én kandidat
    if person is None and len(k["prod_kandidater"]) != 1:
        raise ManifestFejl("MANIFEST_KORT_PERSON_UENTYDIG", f"{m}: kort_samme uden person_id kræver præcis én prod-kandidat")
    if person is not None and not any(c["person_id"] == person for c in k["prod_kandidater"]):
        raise ManifestFejl("MANIFEST_KORT_PERSON_UENTYDIG", f"{m}: kort_samme:{person} peger uden for kandidatlisten")
    return {"art": "identitet", "noegle": m, "vaerdi": {"grundlag": "kort_samme"},
            "person_id": k["prod_kandidater"][0]["person_id"] if person is None else person}


def samme_person_aliasser(pakke: dict, valg: "dict | None") -> set[str]:
    """Personaerne til de poster, pakken erklærer som samme person som en anden. En sådan post bliver altid sin egen person, også når gaten har sat den i
    en klynge: ellers ville den ene posts tekst og plads i stamtavlen gå tabt. Kræver, at profilen har valgt en ældre udgaves regler."""
    poster = [a["noegle"]["record_key"] for a in pakke["afgoerelser"] if a["noegle"].get("praedikat") == "samme_person"]
    if poster and not valg:
        raise ManifestFejl("MANIFEST_VALG_UKENDT", "profilen har ikke valgt en ældre udgaves regler, så en post kan ikke erklæres samme person som en anden")
    return {valg["persona_key_prefix"] + p for p in poster}


def _identitetsraekker(gate: dict, pakke: dict, oprettelsesposter: dict, aliasser: "set[str] | None" = None) -> list[dict]:
    """Identitetsrækkerne (art identitet, nøgle persona_key) for en gate-fil og de valg, pakken har truffet.

    ny_person-udfald: en singleton er `ny_person`, en sikker klynge med flere medlemmer er `klynge` med den oprettelsespost,
    udvælgeren har valgt (medlemmet med stamtavleplacering, B7; gaten kender ikke placeringer). kort: pakkens valg pr. persona
    (kandidatgate.VALG). `kort_samme` binder til prod-kandidaten: uden id kræves præcis én kandidat; `kort_samme:<person_id>` vælger den kandidat i
    gatens liste, som har det id. En persona med valget `opret_ikke` får ingen række; er der kun ét medlem tilbage i en klynge, gaten har
    dannet, er det en `ny_person`. samme_klynge (led B) hører til tillægsgodkendelsen (tillaeg_dispositioner) og afvises her."""
    _grundlag_krav(isinstance(gate, dict) and gate.get("led") == "A", "hovedgodkendelsen kræver en gate for led A",
                   kode="MANIFEST_GATE_LED")
    valg = _identitetsvalg(gate, pakke)
    for m, (_, k) in valg.items():
        if k["udfald"] == "samme_klynge":
            raise ManifestFejl("MANIFEST_IDENTITET_SAMME_KLYNGE", f"{m}: samme_klynge (led B) bygges af tillægsgodkendelsen")
    raekker, aliasser = [], aliasser or set()
    for m in sorted(aliasser & set(valg)):
        v, k = valg[m]
        if v != "ny_person" and not (v == "klynge" and kg.gatens_valg(k, "A") == "klynge"):
            raise ManifestFejl("MANIFEST_SAMME_PERSON_MODSIGES", f"{m} er erklæret samme person som en anden post, men identitetskortet er besvaret anderledes; svar ny_person")
    for m, (v, k) in sorted(valg.items(), key=lambda x: x[0]):
        resten = [x for x in k["medlemmer"] if valg[x][0] != kg.OPRET_IKKE and x not in aliasser]
        if v == kg.OPRET_IKKE:
            continue
        if v == "ny_person" or m in aliasser or kg.samme_person(v) is not None or (v == "klynge" and resten == [m] and len(k["medlemmer"]) > 1 and kg.gatens_valg(k, "A") == "klynge"):
            raekker.append({"art": "identitet", "noegle": m, "vaerdi": {"grundlag": "ny_person"}})
        elif v == "klynge":
            op = oprettelsesposter.get(k["klynge_id"])
            if op not in resten or len(resten) < 2:
                raise ManifestFejl("MANIFEST_OPRETTELSESPOST_MANGLER", f"klynge {k['klynge_id'][:12]}: ingen gyldig oprettelsespost")
            raekker.append({"art": "identitet", "noegle": m,
                            "vaerdi": {"grundlag": "klynge", "klynge": k["klynge_id"], "oprettelsespost": op}})
        else:
            raekker.append(_kort_samme_raekke(m, v, k))
    # Et klyngemedlem og dets oprettelsespost skal begge være klynge med samme klynge og oprettelsespost (serveren: IDENTITY_RULE_OPRETTELSESPOST).
    ved_nogle = {r["noegle"]: r for r in raekker}
    for r in raekker:
        if r["vaerdi"]["grundlag"] == "klynge":
            o = ved_nogle.get(r["vaerdi"]["oprettelsespost"])
            if o is None or o["vaerdi"] != {**r["vaerdi"]}:
                raise ManifestFejl("MANIFEST_OPRETTELSESPOST_MANGLER", f"{r['noegle']}: oprettelsesposten er ikke selv klynge med samme sha")
    return raekker


def _doedsgrundlag_ens(g: Any) -> bool:
    """Grundlaget er resultatet af `doedsgrundlag(...)` eller regel 2's `doedsgrundlag_v2(...)` (sha'en passer til grundfelterne)."""
    try:
        if isinstance(g, dict) and "regel" in g:
            import klassiske_regler   # sen import: modulet bruger dette
            return g == klassiske_regler.doedsgrundlag_v2(
                g["persona_key"], g["aarstal"], g["foedselsaar"], g["doedsfaktum"], g["graense"], aarstal_uafklaret=g.get("aarstal_uafklaret", []),
                foedselsaar_uafklaret=g.get("foedselsaar_uafklaret", []), vielse_senest=g.get("vielse_senest"))
        return isinstance(g, dict) and g == doedsgrundlag(g["persona_key"], g["aarstal"], g["doedsfaktum"], g["graense"], g.get("aarstal_uafklaret", []))
    except (KeyError, ManifestFejl):
        return False


def doedskort_sha(grundlag: dict, tekster: list[str]) -> str:
    """Et dødskort (hovedpostens og ægtefællens) binder både dødsgrundlaget og den tekst fra bogen, kortet viser: ændres teksten, er svaret
    forældet. Dispositionsrækken bærer stadig kun serverens egen sha af dødsgrundlaget."""
    return input_sha256(kg.KORT_ART, {"doedsgrundlag": grundlag, "klausuler": tekster})


def _kraev_bogtekst(noegle: str, tekster: Any) -> None:
    """Et dødskort stilles aldrig uden bogens tekst."""
    if not (isinstance(tekster, list) and tekster and all(isinstance(t, str) and t.strip() for t in tekster)):
        raise ManifestFejl("MANIFEST_KLAUSULTEKST_MANGLER", f"{noegle}: dødskortet kan ikke stilles, fordi bogens tekst mangler eller er tom")


def _afgjort_kort(pakke: dict, noegle: dict, grundlag: dict) -> dict | None:
    return _kortafgoerelse(pakke, noegle, input_sha256(kg.KORT_ART, grundlag))


def _aabne_kort_fejl(aabne: list[dict], art: str) -> None:
    if aabne:
        raise ManifestFejl("MANIFEST_KORT_AABENT", f"{art}: {len(aabne)} åbne kort, første {aabne[0]['grund'].split(': ', 1)[1]}", art=art, aabne_kort=aabne)


def _bindes(r: dict) -> bool:
    """En identitetsrække, som identitetsreglen binder til en anden persons post (S5 opretter ikke personen af denne post)."""
    return r["art"] == "identitet" and r["vaerdi"]["grundlag"] != "ny_person" and r["vaerdi"].get("oprettelsespost") != r["noegle"]


def ubrugte_svar(pakke: dict, raekker: list[dict], *, gate: dict, doedsgrundlag: list[dict], slaegt: list[dict]) -> list[dict]:
    """De svar på hovedposternes døds- og slægtskort, hovedgodkendelsen ikke skriver, fordi et andet svar gør dem overflødige: posten er taget ud
    eller bindes til en anden person. De modsiger ikke noget og stopper derfor ikke, men vises i rapporten ({art, noegle, grund}). Et svar, der
    siger det samme (»nej« på en udtaget post, »afdoed« når dødsreglen selv er opfyldt), er ikke med."""
    poster = {d["grundlag"]["persona_key"]: d for d in doedsgrundlag}
    ude = {poster[m]["noegle"].get("record_key") for m in udtagne_personaer(gate, pakke) if m in poster}
    regel = {d["noegle"].get("record_key") for d in doedsgrundlag if d["grundlag"]["regel_opfyldt"]}
    skrevet = {(r["art"], r["noegle"]) for r in raekker}
    stillet = {"doedsgrundlag": {d["noegle"].get("record_key") for d in doedsgrundlag} - regel, "slaegt": {s["record_key"] for s in slaegt}}
    ud = []
    for a in pakke["afgoerelser"]:
        n = a["noegle"]
        art = {("person_from_persona", 2): "doedsgrundlag", ("disposition", 2): "slaegt"}.get((n.get("klasse"), len(n)))
        post = n.get("record_key")
        if a["art"] != kg.KORT_ART or art is None or post not in stillet[art] or (art, post) in skrevet or (art == "doedsgrundlag" and a["valg"] not in ("afdoed", KAN_LEVE)):
            continue
        ud.append({"art": art, "noegle": n, "grund": "posten er taget ud og bliver ikke oprettet" if post in ude else
                   "posten bindes til en anden person og bliver ikke oprettet selv"})
    return sorted(ud, key=lambda u: (u["art"], u["noegle"]["record_key"]))


def dispositioner_fra_pakke(pakke: dict, *, gate: dict, doedsgraense: int, oprettelsesposter: dict | None = None, doedsgrundlag: list[dict] = (),
                            slaegt: list[dict] = (), elementer: list[dict] = (), par: list[dict] = (), valg: "dict | None" = None) -> list[dict]:
    """Én liste dispositionsrækker (art, noegle, vaerdi[, person_id]), sorteret på (art, noegle), til import_godkendelse.

    Input (alt kommer fra udvælgerne og er allerede id-frit; pakken er afgørelsespakken med gatens poster):
      - `gate`: en gate-fil (led A; led B bygges af tillægsgodkendelsen) → `identitet`, med pakkens kortvalg og `oprettelsesposter`
        ({klynge_id: persona_key}, udvælgerens valg for klynger med flere medlemmer);
      - `doedsgrundlag`: [{noegle: {record_key|persona_key, klasse: person_from_persona}, grundlag: doedsgrundlag(...), tekster: [bogens tekst]}]. En
        regel opfyldt giver ingen række; ellers kræves en afgørelse (valg `afdoed` → række, `nej` → ingen række). Kortets sha binder også
        teksten (doedskort_sha), og uden tekst stilles kortet ikke (MANIFEST_KLAUSULTEKST_MANGLER); teksten står aldrig i fejl eller kort her;
      - `slaegt`: [{record_key, struktur_noegler: [slug]}] (R3, poster uden koordinat); afgørelsens valg er slug'en;
      - `elementer`: previewelementer af klassen `disposition` (hovedpost, ægteskab, klausul) med deres grundlag (byg_disposition og
        byg_klausul_disposition; de er afgjort af udvælgeren);
      - `par`: rækkerne fra krydstjek_placering.foraeldre_par_dispositioner.
    `valg` er kædeprofilens (kaedeprofil): dødsreglens version, og om dødskortet har svaret `kan_leve`. Det svar gælder kun en post, der bliver sin egen person: en klynge eller et
    kort_samme binder til en afdød, så dér behandles svaret som et »nej«.
    Et kort uden afgørelse i pakken (identitet, doedsgrundlag, slaegt) er MANIFEST_KORT_AABENT med arten; dublet (art, noegle)
    er MANIFEST_DISPOSITION_DUBLET. Ingen række bygges af et åbent kort.

    En post, redaktøren har taget ud (`opret_ikke` på identitetskortet), får ingen identitets-, døds- eller slægtsrække, men dispositionen
    hovedpost `ikke_oprettet`, så hullet i dækningen er lukket af samme valg. Et »nej« på dødskortet åbner identitetskortet med netop det valg,
    både for et medlem af en klynge, gaten selv har dannet, og for en post, der er sin egen person: S5 opretter den ikke, så hullet ville ellers
    først ses ved dækningen, når godkendelsen ikke kan ændres.

    Redaktørens egen disposition af en hovedpost lukker kun hullet i dækningen; S5 og identitetsreglen læser identiteten. Passer de to ikke sammen
    (`ikke_oprettet` med en identitet, `prod_person` med ny_person eller klynge), åbnes identitetskortet med de svar, der passer. En udtaget post
    beholder redaktørens egen grund. Slægtskortet stilles sidst og kun for poster, personen oprettes af (ubrugte_svar viser resten)."""
    validate_package(pakke)
    _grundlag_krav(rp._doedsgraense_ok(doedsgraense), "doedsgraense (fra profilen) er ugyldig", kode="MANIFEST_PROFIL_UGYLDIG")
    valg = valg or {}
    opretter = doedsvalg(valg)
    aliasser = samme_person_aliasser(pakke, valg)
    # En klynge uden gyldig oprettelsespost meldes først efter dødskortene: er et medlem »nej«, er vejen ud at tage det ud af klyngen.
    uden_post: "ManifestFejl | None" = None
    try:
        rk = list(_identitetsraekker(gate, pakke, oprettelsesposter or {}, aliasser))
    except ManifestFejl as fejl:
        if fejl.kode != "MANIFEST_OPRETTELSESPOST_MANGLER":
            raise
        rk, uden_post = [], fejl
    ude = udtagne_personaer(gate, pakke)
    ude_poster: dict[str, str] = {}   # persona_key -> record_key for de udtagne
    aabne: list[dict] = []   # M2: alle åbne kort samles, så menneskets svar nævner dem alle (med den input_sha256, afgørelsen skal bære)
    nej: dict[str, str] = {}   # persona_key -> record_key for dem, hvis dødskort er besvaret »nej«
    levende: dict[str, str] = {}   # og for dem, der er besvaret »kan leve«
    for d in doedsgrundlag:
        felt = "record_key" if "record_key" in d["noegle"] else "persona_key"
        _grundlag_krav(set(d) == {"noegle", "grundlag", "tekster"} and set(d["noegle"]) == {felt, "klasse"} and d["noegle"]["klasse"] == "person_from_persona"
                       and _doedsgrundlag_ens(d["grundlag"]), "doedsgrundlag-input er ugyldigt")
        _grundlag_krav(d["grundlag"]["graense"] == doedsgraense, "doedsgrundlagets graense er ikke profilens",
                       kode="MANIFEST_DOEDSGRAENSE_AFVIGER")
        _kraev_regelversion(d["grundlag"], valg)
        if d["grundlag"]["persona_key"] in ude:
            ude_poster[d["grundlag"]["persona_key"]] = d["noegle"][felt]
            continue
        if d["grundlag"]["regel_opfyldt"]:
            _kraev_ingen_modsigelse(pakke, d["noegle"])
            continue
        _kraev_bogtekst(d["noegle"][felt], d["tekster"])
        kort_sha = doedskort_sha(d["grundlag"], d["tekster"])
        a = _kortafgoerelse(pakke, d["noegle"], kort_sha)
        if a is None:
            aabne.append({"art": "doedsgrundlag", "noegle": d["noegle"], "grund": f"doedsgrundlag: {d['noegle'][felt]}",
                          "input_sha256": kort_sha, "valg": [*opretter, *sorted(spring_valg("person_from_persona"))]})
            continue
        if a["valg"] in spring_valg("person_from_persona"):
            nej[d["grundlag"]["persona_key"]] = d["noegle"][felt]
            continue
        # Fejlene nævner aldrig svaret selv: det er fri tekst, og kædens rapport skrives til stdout.
        _grundlag_krav(a["valg"] in opretter, f"dødskortet {d['noegle'][felt]}: svaret skal være et af "
                       f"{', '.join([*opretter, *sorted(spring_valg('person_from_persona'))])}", kode="MANIFEST_VALG_UKENDT")
        if a["valg"] == KAN_LEVE:
            levende[d["grundlag"]["persona_key"]] = d["noegle"][felt]
        rk.append({"art": "doedsgrundlag", "noegle": d["noegle"][felt],
                   "vaerdi": {"valg": a["valg"], "grundlag_sha256": d["grundlag"]["sha256"]}})
    _grundlag_krav(set(ude_poster) == ude, "en udtaget persona har ingen hovedpost i dødsgrundlaget, så hullet kan ikke disponeres")
    _aabne_kort_fejl(aabne, "doedsgrundlag")
    egne_disp = []   # redaktørens egne dispositioner
    for e in elementer:
        _grundlag_krav(isinstance(e, dict) and e.get("dependency_class") == "disposition" and isinstance(e.get("grundlag"), dict),
                       "disposition-element er ugyldigt")
        egne_disp.append((byg_klausul_disposition if "occurrence_key" in e["grundlag"] else byg_disposition)(e, None, {}))
    egen_grund = {r["noegle"]: r["vaerdi"]["grund"] for r in egne_disp if r["art"] == "hovedpost"}
    valgte = _identitetsvalg(gate, pakke)
    nej.update({m: post for m, post in levende.items() if m in valgte and valgte[m][0] not in ("ny_person", kg.OPRET_IKKE)})
    poster = {d["grundlag"]["persona_key"]: d["noegle"].get("record_key", d["noegle"].get("persona_key")) for d in doedsgrundlag}
    kort = []
    for m, (v, k) in sorted(valgte.items(), key=lambda x: x[0]):
        gatens_klynge = kg.gatens_valg(k, "A") == "klynge"
        grund = egen_grund.get(poster.get(m))
        binder = v == "kort_samme" or kg.kort_samme_person(v) is not None
        if m in nej and (gatens_klynge or v == "ny_person" or kg.samme_person(v) is not None):
            # En »nej«-post, der kun kan tages ud: gaten har sat den i en klynge, eller den er sin egen person. Svaret skal ikke ændres til »afdoed«.
            kort.append(_udtagningskort(gate, m, k))
        elif m not in nej and v != kg.OPRET_IKKE and grund == "ikke_oprettet":
            kort.append(_udtagningskort(gate, m, k, "posten er disponeret »ikke_oprettet«"))
        elif m not in nej and v != kg.OPRET_IKKE and grund == "prod_person" and not binder:
            # S5 ville oprette en dublet af personen, eller identitetsreglen binde posten til en ny person.
            kort.append(_udtagningskort(gate, m, k, "posten er disponeret »prod_person«, men ville blive oprettet eller bundet til en ny person"
                                        + ("; klyngens andre poster oprettes stadig, medmindre de også tages ud" if len(k["medlemmer"]) > 1 else ""),
                                        [x for x in kg.gyldige_valg(k, "A") if x == kg.OPRET_IKKE or x.startswith("kort_samme")]))
    if kort:
        raise ManifestFejl("MANIFEST_KORT_AABENT", f"identitet: {len(kort)} poster må ikke oprettes eller bindes som valgt, første "
                           f"{kort[0]['noegle']['persona_key']}", art="identitet", aabne_kort=kort)
    if uden_post is not None:
        raise uden_post
    # Fund 3: en klynge eller et kort_samme, redaktøren selv har valgt, binder personaen til en person, der oprettes (eller findes) som afdød;
    # serveren ser ikke på medlemmets eget dødskort. Et »nej« stopper derfor, i stedet for blot at udelade dødsrækken.
    bundet_nej = sorted(r["noegle"] for r in rk
                        if r["art"] == "identitet" and r["vaerdi"]["grundlag"] != "ny_person" and r["noegle"] in nej)
    if bundet_nej:
        raise ManifestFejl("MANIFEST_IDENTITET_NEJ", f"{len(bundet_nej)} personaer med dødskortet »nej« eller »kan leve« er valgt til en klynge eller kort_samme "
                                                     f"og må ikke bindes (vælg opret_ikke), fx {', '.join(bundet_nej[:3])}")
    bundne = {poster.get(r["noegle"]) for r in rk if _bindes(r)}
    for s in slaegt:
        _noegle_felter_lukket(s, {"record_key", "struktur_noegler"}, "slaegt-input")
        _grundlag_krav(isinstance(s["struktur_noegler"], list) and s["struktur_noegler"]
                       and all(isinstance(x, str) and SLUG_RE.fullmatch(x) for x in s["struktur_noegler"]), "struktur_noegler er ugyldig")
        if s["record_key"] in ude_poster.values() or s["record_key"] in bundne:
            continue
        grundlag = {"art": "slaegt", "record_key": s["record_key"], "struktur_noegler": sorted(set(s["struktur_noegler"]))}
        a = _afgjort_kort(pakke, {"record_key": s["record_key"], "klasse": "disposition"}, grundlag)
        if a is None:
            aabne.append({"art": "disposition", "noegle": {"record_key": s["record_key"], "klasse": "disposition"},
                          "grund": f"disposition: slaegt {s['record_key']}", "input_sha256": input_sha256(kg.KORT_ART, grundlag)})
            continue
        _grundlag_krav(a["valg"] in grundlag["struktur_noegler"], f"slægtskortet {s['record_key']}: svaret skal være et af "
                       f"{', '.join(grundlag['struktur_noegler'])}", kode="MANIFEST_VALG_UKENDT")
        rk.append({"art": "slaegt", "noegle": s["record_key"], "vaerdi": {"struktur_noegle": a["valg"]}})
    _aabne_kort_fejl(aabne, "disposition")
    # En udtaget post får dispositionen `ikke_oprettet`, medmindre redaktøren selv har givet hovedposten en grund: art og nøgle må kun stå én gang.
    udtaget = [{"art": "hovedpost", "noegle": n, "vaerdi": {"grund": "ikke_oprettet"}} for n in sorted(ude_poster.values()) if n not in egen_grund]
    rk.extend(egne_disp)
    rk.extend(udtaget)
    # Fund 2: parrene har ingen kort og kontrolleres ikke mod pakken; andre arter må ikke kunne komme ind ad den vej.
    _grundlag_krav(all(isinstance(p, dict) and p.get("art") == "foraeldre_par" for p in par), "par må kun bære foraeldre_par")
    rk.extend(copy.deepcopy(list(par)))
    rk.extend(_samme_person_raekker(valgte, poster, valg))
    _kraev_samme_person_mulig(rk, poster, levende)
    for r in rk:
        _disposition_ren(r)
    if len({_disposition_noegle(r) for r in rk}) != len(rk):
        raise ManifestFejl("MANIFEST_DISPOSITION_DUBLET", "to dispositioner har samme (art, noegle)")
    return sorted(rk, key=_disposition_noegle)



def _samme_person_raekker(valgte: dict, poster: dict, valg: dict) -> list[dict]:
    """Forbindelserne fra identitetskortets svar »samme_person:<person_id>«."""
    ud = []
    for m, (v, _) in sorted(valgte.items()):
        if (person := kg.samme_person(v)) is not None:
            if not valg:
                raise ManifestFejl("MANIFEST_VALG_UKENDT", f"{m}: profilen har ikke svaret samme_person")
            ud.append({"art": "samme_person", "noegle": poster[m], "vaerdi": {"maal": "person", "begrundelse": SAMME_PERSON_KORT}, "person_id": person})
    return ud


def _kraev_samme_person_mulig(rk: list[dict], poster: dict, levende: dict) -> None:
    """Det, serveren først ville afvise, når godkendelsen er skrevet og ikke kan ændres: begge poster skal blive personer, posten selv sin egen, de må ikke
    allerede være den samme, og ingen af dem må kunne leve (SAMME_SOM_PERSON_MANGLER, _SIG_SELV, _IKKE_AFDOED)."""
    kraev_ingen_kaede(rk)
    persona, ident = {p: m for m, p in poster.items()}, {r["noegle"]: r for r in rk if r["art"] == "identitet"}
    for r in rk:
        if r["art"] != "samme_person":
            continue
        fejl, alias = None, ident.get(persona.get(r["noegle"]))
        maal = ident.get(persona.get(r["vaerdi"].get("record_key"))) if r["vaerdi"]["maal"] == "post" else r
        if alias is None or alias["vaerdi"]["grundlag"] != "ny_person":
            fejl = "posten bliver ikke sin egen person"
        elif maal is None:
            fejl = f"posten {r['vaerdi']['record_key']} bliver ikke en person"
        elif {r["noegle"], r["vaerdi"].get("record_key")} & set(levende.values()):
            fejl = "en af de to er besvaret »kan leve«, og kun afdøde kan forbindes"
        if fejl:
            raise ManifestFejl("MANIFEST_SAMME_PERSON_UMULIG", f"{r['noegle']} kan ikke forbindes som samme person: {fejl}; ret svaret eller fjern erklæringen")


def _udtagningskort(gate: dict, persona_key: str, klynge: dict, grund: str = "dødskortet er »nej«", valg: "list[str] | None" = None) -> dict:
    """Identitetskortet for en persona, der ikke kan bindes eller oprettes som valgt: samme nøgle og sha som gatens kort."""
    return {"art": "identitet", "noegle": kg.persona_noegle(persona_key), "grund": f"identitet: {persona_key}: {grund}",
            "input_sha256": kg.persona_input_sha256(gate, klynge), "valg": valg or [kg.OPRET_IKKE]}


def _oprettelsespost_led_b(m: str, v: str, k: dict, hovedposter: dict[str, dict]) -> dict:
    """Klyngerækkens værdi for en ægtefælle, der er samme person som en af importens egne. Oprettelsesposten er den hovedpost, S5 oprettede
    personen af: den blandt kandidatens personaer, der i hovedgodkendelsen er ny_person eller klynge på sig selv. Er den selv en klynge, er
    klyngens sha dens; ellers er den led B-klyngens."""
    post = kg.klynge_post(v)
    kandidater = [c for c in k["egne_kandidater"] if post is None or post in c["persona_keys"]]
    poster = [p for c in kandidater for p in c["persona_keys"] if p in hovedposter
              and (hovedposter[p] == {"grundlag": "ny_person"} or hovedposter[p].get("oprettelsespost") == p)]
    if len(kandidater) != 1 or len(poster) != 1:
        raise ManifestFejl("MANIFEST_OPRETTELSESPOST_MANGLER", f"{m}: klyngen har ikke præcis én oprettelsespost i hovedgodkendelsen")
    return {"grundlag": "klynge", "klynge": hovedposter[poster[0]].get("klynge", k["klynge_id"]), "oprettelsespost": poster[0]}


def _dobbeltpar_kort(gate: dict, valg: dict, ved: dict, identitet: dict[str, dict], hovedposter: dict[str, dict]) -> list[dict]:
    """Kort for de ægtefæller, hvis identitetsrækker giver to familier for samme par (eller en person gift med sig selv). `identitet` er kun de
    rækker, der skrives: en vielse med »nej« på dødskortet giver ingen familie. Det sker, når begge ægtefæller
    har egen post, og begge vielser siger »samme person«: S8 opretter en familie pr. vielse, og serveren binder kun en vielse til et par med
    præcis én familie (relation_binding_state), så S8 ville standse på et tillæg, der ikke kan ændres. Redaktøren tager den ene ud
    (`opret_ikke`); den andens vielse bærer ægteskabet."""
    def person(noegle: str, raekke: dict) -> tuple:
        v = raekke.get("vaerdi", raekke)
        pid = raekke.get("person_id")
        return ("person", pid) if pid is not None else ("persona", v.get("oprettelsespost", noegle))

    par: dict[frozenset, set[str]] = {}
    antal: dict[frozenset, int] = {}
    for m, r in identitet.items():
        for v in ved[m]["vielser"]:
            if v["hovedperson"] is not None:
                p = frozenset((person(v["hovedperson"], hovedposter.get(v["hovedperson"], {})), person(m, r)))
                par.setdefault(p, set()).add(m)
                antal[p] = antal.get(p, 0) + 1
    ramt = sorted({m for p, ms in par.items() if len(p) == 1 or antal[p] > 1 for m in ms})
    return [_udtagningskort(gate, m, valg[m][1], "samme par i mere end én vielse; tag alle undtagen én ud") for m in ramt]


def tillaeg_dispositioner(pakke: dict, *, gate: dict, doedsgraense: int, aegtefaeller: list[dict], hovedposter: dict[str, dict],
                          profilvalg: "dict | None" = None) -> list[dict]:
    """Tillægsgodkendelsens rækker for led B, sorteret på (art, noegle). Tom liste, når ingen ægtefælle er uafgjort.

    `aegtefaeller` er udvaelg_tillaeg.sql's personaer ({persona_key, navn, hovedperson_egen, doedsgrundlag, antal_vielser,
    vielser: [{noegle, hovedperson, klausul}]}) og skal
    være præcis gate B's; `hovedposter` er hovedgodkendelsens identitetsværdier pr. persona_key. Pr. ægtefælle:
      - ny_person, kort_samme (+ person_id) eller klynge (oprettelsesposten er hovedposten): identitetsrækken, `familie` for alle hendes
        vielser og, når dødsreglen ikke er opfyldt, dødskortet;
      - `opret_ikke`, eller »nej« på dødskortet ved ny_person/kort_samme: ingen identitet, og hver vielse disponeres `ikke_oprettet`.
    Uanset svaret skal alle hendes ikke-afviste vielser kunne afgøres (MANIFEST_TILLAEG_VIELSE_MANGLER).
    Åbne kort (MANIFEST_KORT_AABENT) i rækkefølgen identitet, samme par to gange (_dobbeltpar_kort), dødsgrundlag, identitet efter et »nej« i
    en klynge. Dødskortet kræver
    klausulens tekst (MANIFEST_KLAUSULTEKST_MANGLER); teksten er aldrig i fejl eller i kortene her, kun dens sha."""
    validate_package(pakke)
    _grundlag_krav(rp._doedsgraense_ok(doedsgraense), "doedsgraense (fra profilen) er ugyldig", kode="MANIFEST_PROFIL_UGYLDIG")
    _grundlag_krav(isinstance(gate, dict) and gate.get("led") == "B", "tillægget kræver en gate for led B", kode="MANIFEST_GATE_LED")
    valg = _identitetsvalg(gate, pakke)
    ved = {a["persona_key"]: a for a in aegtefaeller}
    if len(ved) != len(aegtefaeller) or set(ved) != set(valg):
        afvig = sorted(set(ved) ^ set(valg))
        raise ManifestFejl("MANIFEST_TILLAEG_POPULATION_AFVIGER", f"gate B og udvælgeren har ikke de samme ægtefæller ({len(afvig)} afviger, fx "
                                                                   f"{', '.join(afvig[:3])})")
    rk: list[dict] = []
    kan_ikke: list[dict] = []    # ny_person, som S6 ikke kan oprette: et valg må træffes, før rækken skrives (den kan ikke ændres bagefter)
    doedskort: list[dict] = []
    udtag: list[dict] = []
    identitet: dict[str, dict] = {}   # identitetsrækken pr. valg; den skrives først (i rk), når dødskortet er besvaret
    for m, (v, k) in sorted(valg.items(), key=lambda x: x[0]):
        a = ved[m]
        d, noegler = a["doedsgrundlag"], [x["noegle"] for x in a["vielser"]]
        _grundlag_krav(_doedsgrundlag_ens(d) and d["persona_key"] == m and bool(noegler), "ægtefællens dødsgrundlag eller vielser er ugyldige")
        _grundlag_krav(d["graense"] == doedsgraense, "doedsgrundlagets graense er ikke profilens", kode="MANIFEST_DOEDSGRAENSE_AFVIGER")
        _kraev_regelversion(d, profilvalg or {})
        # Hver af hendes ikke-afviste vielser skal kunne afgøres nu, uanset svaret: et »ja« kræver `familie` på dem alle, og en vielse uden række
        # er et hul i dækningen, som et anvendt tillæg ikke kan lukke. Kontrollen står før kortene, så ingen svarer på et kort uden udvej.
        if len(set(noegler)) != a["antal_vielser"]:
            raise ManifestFejl("MANIFEST_TILLAEG_VIELSE_MANGLER", f"{m}: {a['antal_vielser']} vielser er ikke afvist, men tillægget kan kun afgøre "
                                                                  f"{len(set(noegler))}; en uafklaret vielse skal foreslås eller afvises først")
        doed: "list[dict] | None" = []
        if v == "ny_person" and (not a["hovedperson_egen"] or uden_opretteligt_navn(a["navn"])):
            grund = f"{uden_opretteligt_navn(a['navn'])} og kan ikke oprettes" if a["hovedperson_egen"] else "hovedpersonen er ikke importens egen, så ægtefællen kan ikke oprettes"
            kan_ikke.append(_udtagningskort(gate, m, k, grund, [x for x in kg.gyldige_valg(k, "B") if x != "ny_person"]))
            continue
        if v == "ny_person":
            identitet[m] = {"art": "identitet", "noegle": m, "vaerdi": {"grundlag": "ny_person"}}
        elif v == "klynge" or kg.klynge_post(v) is not None:
            identitet[m] = {"art": "identitet", "noegle": m, "vaerdi": _oprettelsespost_led_b(m, v, k, hovedposter)}
        elif v != kg.OPRET_IKKE:
            identitet[m] = _kort_samme_raekke(m, v, k)
        if v != kg.OPRET_IKKE and d["regel_opfyldt"]:
            _kraev_ingen_modsigelse(pakke, {"persona_key": m, "klasse": "person_from_persona"})
        if v != kg.OPRET_IKKE and not d["regel_opfyldt"]:
            tekster = [x["klausul"] for x in a["vielser"]]
            _kraev_bogtekst(m, tekster)
            sha = doedskort_sha(d, tekster)
            noegle = {"persona_key": m, "klasse": "person_from_persona"}
            svar = _kortafgoerelse(pakke, noegle, sha)
            if svar is None or svar["valg"] not in ("afdoed", *spring_valg("person_from_persona")):
                doedskort.append({"art": "doedsgrundlag", "noegle": noegle, "grund": f"doedsgrundlag: {m}", "input_sha256": sha,
                                  "valg": ["afdoed", *sorted(spring_valg("person_from_persona"))]})
                continue
            if svar["valg"] == "afdoed":
                doed = [{"art": "doedsgrundlag", "noegle": m, "vaerdi": {"valg": "afdoed", "grundlag_sha256": d["sha256"]}}]
            elif v == "klynge" or kg.klynge_post(v) is not None:
                udtag.append(_udtagningskort(gate, m, k))
                continue
            else:
                doed = None
        if v == kg.OPRET_IKKE or doed is None:
            rk.extend({"art": "aegteskab", "noegle": n, "vaerdi": dict(VIELSE_NEJ)} for n in noegler)
            continue
        rk.append(identitet[m])
        rk.extend({"art": "aegteskab", "noegle": n, "vaerdi": dict(VIELSE_JA)} for n in noegler)
        rk.extend(doed)
    dobbelt = _dobbeltpar_kort(gate, valg, ved, {r["noegle"]: r for r in rk if r["art"] == "identitet"}, hovedposter)
    for art, kort in (("identitet", kan_ikke), ("identitet", dobbelt), ("doedsgrundlag", doedskort), ("identitet", udtag)):
        if kort:
            raise ManifestFejl("MANIFEST_KORT_AABENT", f"{art}: {len(kort)} åbne kort, første {kort[0]['noegle']['persona_key']}", art=art, aabne_kort=kort)
    for r in rk:
        _disposition_ren(r)
    if len({_disposition_noegle(r) for r in rk}) != len(rk):   # to ægtefæller i samme vielse (en køpost): serveren kræver præcis én
        raise ManifestFejl("MANIFEST_DISPOSITION_DUBLET", "to dispositioner har samme (art, noegle)")
    return sorted(rk, key=_disposition_noegle)


PAYLOAD_BYGGERE: dict[str, Callable[[dict, Any, dict], dict | None]] = {
    "source_evidence": byg_source_evidence,
    "person_create": byg_person_create,
    "structure_create": byg_structure_create,
    "clause_evidence": byg_clause_evidence,
    "record_persona_create": byg_record_persona_create,
    "header_evidence": byg_header_evidence,
    "record_placement": byg_record_placement,
    # 7b L1b (Task 20b). En bygger må returnere None (elementet springes over og tælles i `sprunget_over`).
    "person_from_persona": byg_person_from_persona,
    "fact_create": byg_fact_create,
    "koen_rule": byg_koen_rule,
    "spouse_name": byg_spouse_name,
    "spouse_create": byg_spouse_create,
    "family_create": byg_family_create,
    "family_marriage": byg_family_marriage,
    "membership_create": byg_membership_create,
    "samme_som": byg_samme_som,
    # Task 20c: godkendelsen, accepten og identitetsreglen (writer-operationer; R's tilladte tællinger kender dem).
    "import_godkendelse": _byg_import_godkendelse_element,
    "interpretation_accept": byg_interpretation_accept,
    "identity_rule": byg_identity_rule,
    "tillaeg": byg_tillaeg,
}
#: Klasser, hvis element kan blive et kort i stedet for en payload (B35f): element -> kortgrund eller None.
KORT_BYGGERE: dict[str, Callable[[dict], str | None]] = {"koen_rule": koen_kort_grund}
#: Klassernes plads i kæden S0, S1, S2, S2b, S4-header, S4-placement; person_create hører til efter S4. L1b følger kædens
#: rækkefølge (S5, S7a, køn, S6 med personen før navnet (S6_RAEKKEFOELGE), S8). `import_godkendelse`, `interpretation_accept` og
#: `identity_rule` kommer med deres byggere (Task 20c); accepten står mellem family_create og family_marriage (B32, B37h), og
#: identitetsreglen står efter S5, fordi serveren slår den person op, S5 har oprettet til oprettelsesposten
#: (IDENTITY_RULE_OPRETTELSESPOST_IKKE_OPRETTET).
KLASSE_RAEKKEFOELGE = ("structure_create", "source_evidence", "clause_evidence", "record_persona_create",
                       "header_evidence", "record_placement", "person_create",
                       "import_godkendelse",
                       "person_from_persona", "identity_rule", "fact_create", "koen_rule", "spouse_create", "spouse_name", "samme_som",
                       "family_create", "interpretation_accept", "family_marriage", "membership_create", "tillaeg")
#: L1a's nye klasser: en L1a-profil ejer højst én af dem (R's validate_reimport_manifest: basens tællinger plus én ny).
NYE_KLASSER = ("structure_create", "clause_evidence", "record_persona_create", "header_evidence", "record_placement")
#: L1b's klasser med byggere (Task 20b). Deres elementer har ingen JSON-nøgle i pakken: nøglen er den deterministiske
#: ``<klasse>:<sha256>`` (som R's reimport_element_key_valid kræver), og kortene lukkes af pakkens kortklasser.
L1B_KLASSER = ("person_from_persona", "fact_create", "koen_rule", "spouse_name", "spouse_create", "family_create",
               "family_marriage", "membership_create", "samme_som")
#: Godkendelsens klasser (Task 20c): writer-operationer med deterministisk nøgle, som L1b-klasserne. Kun deres plads i rækkefølgen
#: er et valg: godkendelsen kommer før S5, identitetsreglen lige efter S5, og accepten står mellem family_create og family_marriage (B32, B37h);
#: de tidligere accepter (pakke-accept-v1, relationspersona-accept-v1) står i egne manifester og er ikke bundet af pladsen.
L1B_GODKENDELSE = ("import_godkendelse", "interpretation_accept", "identity_rule")
#: #883: et tillægs trin. Klassen er ikke en del af grundimportens kæde og står derfor hverken i L1B_KLASSER eller i driverens KAEDE_KLASSER, som
#: kræver hver klasse i hver kædefil. Elementet er ``tillaeg:<trin>:<nøgle>``, og trinnene står i serverens private.tillaeg_trin().
TILLAEG_KLASSER = ("tillaeg",)
TILLAEG_TRIN_RE = re.compile(r"[a-z_]+")
#: Serverens rækkefølge i et tillæg: godkendelsen først, personen før hans fakta, og et forslag er godkendt, før det skrives. Ukendte trin kommer sidst.
TILLAEG_TRIN_RAEKKEFOELGE = ("godkendelse", "ny_person", "person", "accept", "ny_familie", "nyt_barn", "faktum", "vielse", "nyt_maal", "forhold")
#: Trinnene, hvor alt står på den nye persons kort i godkendelsen.
TILLAEG_TOMME_TRIN = ("ny_person", "ny_familie", "nyt_barn")
#: Nøglens form er serverens (private.tillaeg_element_led): den gemmes i databasen og må ikke rumme et navn eller en dato. Formen
#: kan ikke se dem alle; resten afviser serveren, når autorisationen udstedes (TILLAEG_NOEGLE_UKENDT). Fælles eksempler:
#: tests/sql/import-kontrol/tillaeg-noegler.json.
TILLAEG_NOEGLE_RE = re.compile(r"(?!.*[A-Z][a-z]{2})[A-Za-z0-9](?:[A-Za-z0-9._:#-]|/[vf][0-9]){0,199}")
#: R1 (B22, Å4): `skelet` skrives igen uændret i en senere kørsel (L1a, S3 og relationspersonaer; et L1a-manifest bærer
#: ingen R1-nøgler), `slettes` slettes af fortrydelsen og bærer kørselsnummeret `koersel` i sin sha. Alt i L1b er `slettes`,
#: også de tre klasser, der først får byggere i Task 20c; `relation_persona` er skelet og bygges ikke her.
OPERATIONSKLASSE = {
    "relation_persona": "skelet",
    **{k: "slettes" for k in L1B_KLASSER + L1B_GODKENDELSE + TILLAEG_KLASSER},
}
SKELET, SLETTES = "skelet", "slettes"
KOERSEL_MAKS = 2_147_483_647  # R kræver et R-integer
#: Tællinger, der altid står i expected_counts (R: base_counts); resten er klassens eget navn.
BASIS_TAELLINGER = frozenset({"source_evidence", "person_creates", "canonical_delta"})
#: Tællingen for klassen `relation_persona` hedder `relation_personas` i expected_counts (serverens og R's navn); bygges ikke her.
RELATION_PERSONA_TAELLING = "relation_personas"
_G, _A, _I = "import_godkendelse", "interpretation_accept", "identity_rule"
_P, _F, _K, _SN, _SC, _FC, _FM = ("person_from_persona", "fact_create", "koen_rule", "spouse_name", "spouse_create",
                                   "family_create", "family_marriage")
#: De kombinationer af klassetællinger ud over basen, R's validate_reimport_manifest tillader for de klasser, bim kender
#: (apply_reimport_helpers.R, `identical(sort(count_names), …)`; test_taellingskombinationer_spejler_r sammenligner dem).
#: Intet bredere: serveren afviser alt andet med REIMPORT_MANIFEST_COUNTS_INVALID.
TILLADTE_TAELLINGER = frozenset(frozenset(k) for k in (
    (), *((n,) for n in NYE_KLASSER),
    (_G,), (_A,), (_G, _A), (_P,), (_G, _A, _P), (_I,), (_P, _I), (_G, _A, _P, _I),
    (_F,), (_P, _F), (_G, _A, _P, _F), (_G, _A, _P, _I, _F),
    (_K,), (_P, _K), (_P, _F, _K), (_G, _A, _P, _K), (_G, _A, _P, _I, _F, _K),
    (_SC,), (_SN,), (_SN, _SC), (_P, _SN, _SC), (_P, _F, _SN, _SC), (_P, _F, _K, _SN, _SC),
    (_G, _A, _P, _I, _F, _K, _SN, _SC),
    (_FC,), (_FM,), (_FC, _FM), (_FC, _A, _FM), (_A, _FM), (_G, _A, _P, _I, _F, _K, _SN, _SC, _FC, _FM),
    ("membership_create",), (_P, "membership_create"),
    (_G, _A, _P, _I, _F, _K, "membership_create", _SN, _SC, _FC, _FM),
    (_G, _A, _P, _I, _F, _K, _SN, _SC, _FC),
    # Task 20g: relationspersonaerne (skelet) står alene i deres manifest; tællingen hedder som serverens (flertal).
    (RELATION_PERSONA_TAELLING,),
    # Samme person i to poster: forbindelserne står alene i deres manifest.
    ("samme_som",),
    # Et tillægs trin (#883) står alene i deres manifest.
    ("tillaeg",),
))
#: Designvalg 12: nøglekontrakten pr. klasse. `noegle_felter` er felterne i elementets nøgle (sorteret); en klasse uden
#: afgørelse har navnefrie felter og nøgleformen ``<klasse>:<sha256>``.
NOEGLEKONTRAKT = {
    "source_evidence": {"kraever_afgoerelse": True, "noegle_felter": ("record_key",)},
    "person_create": {"kraever_afgoerelse": True, "noegle_felter": ("record_key",)},
    "clause_evidence": {"kraever_afgoerelse": True, "noegle_felter": ("klasse", "record_key")},
    "record_persona_create": {"kraever_afgoerelse": True, "noegle_felter": ("klasse", "record_key")},
    "record_placement": {"kraever_afgoerelse": True, "noegle_felter": ("klasse", "record_key")},
    "structure_create": {"kraever_afgoerelse": False, "noegle_felter": ("slug_sha256", "source_id")},
    "header_evidence": {"kraever_afgoerelse": False, "noegle_felter": ("char_from", "rule_version")},
    # L1b (Task 20b): deterministisk nøgle; felterne er dem, element-id'et afledes af (R:140-163, schema.sql-writerne).
    "person_from_persona": {"kraever_afgoerelse": False, "noegle_felter": ("record_key",)},
    "fact_create": {"kraever_afgoerelse": False, "noegle_felter": ("interpretation_key", "record_key")},
    "koen_rule": {"kraever_afgoerelse": False, "noegle_felter": ("persona_key",)},
    "spouse_name": {"kraever_afgoerelse": False, "noegle_felter": ("persona_key",)},
    "spouse_create": {"kraever_afgoerelse": False, "noegle_felter": ("persona_key",)},
    "family_create": {"kraever_afgoerelse": False, "noegle_felter": ("ordinal", "record_key")},
    "family_marriage": {"kraever_afgoerelse": False, "noegle_felter": ("ordinal", "record_key")},
    "membership_create": {"kraever_afgoerelse": False, "noegle_felter": ("persona_key",)},
    "samme_som": {"kraever_afgoerelse": False, "noegle_felter": ("record_key",)},
    "import_godkendelse": {"kraever_afgoerelse": False, "noegle_felter": ("afgoerelse_sha256",)},
    "interpretation_accept": {"kraever_afgoerelse": False, "noegle_felter": ("interpretation_key",)},
    "identity_rule": {"kraever_afgoerelse": False, "noegle_felter": ("persona_key",)},
    "tillaeg": {"kraever_afgoerelse": False, "noegle_felter": ("noegle", "trin")},
}
#: Præfikserne kræves af validate_reimport_authorization_payload i schema.sql: klassenavnet med bindestreger; kun
#: family_create og family_marriage har understreg (``^family_create:.+$``).
ELEMENT_PRAEFIKS = {k: k.replace("_", "-") + ":" for k in KLASSE_RAEKKEFOELGE}
ELEMENT_PRAEFIKS.update(family_create="family_create:", family_marriage="family_marriage:")


def element_praefiks(klasse: str) -> str:
    return ELEMENT_PRAEFIKS[klasse]


#: Tællingsnavnene i validate_reimport_manifest's expected_counts. L0's to har deres gamle navne; de nye bruger klassens.
TAELLING = {"source_evidence": "source_evidence", "person_create": "person_creates",
            **{k: k for k in NYE_KLASSER + L1B_KLASSER + L1B_GODKENDELSE + TILLAEG_KLASSER}}
RESERVEREDE = {"element_id", "dependency_class", "element_key"}


def _element_key(e: dict) -> str:
    """Pakkens nøgle for en afgørelsesklasse; `<klasse>:<sha256>` for en deterministisk klasse."""
    klasse = e["dependency_class"]
    if NOEGLEKONTRAKT[klasse]["kraever_afgoerelse"]:
        return afgoerelse_noegle_tekst(e["art"], e["noegle"])
    return deterministisk_noegle_tekst(klasse, e["noegle"])


def _element_id(e: dict) -> str:
    klasse, n = e["dependency_class"], e["noegle"]
    if klasse == "family_create":
        return family_create_element_id(n["record_key"], n["ordinal"])
    if klasse == "family_marriage":
        return family_marriage_element_id(n["record_key"], n["ordinal"])
    if klasse == "fact_create":
        return element_praefiks(klasse) + n["interpretation_key"]
    if klasse in ("koen_rule", "spouse_name", "spouse_create", "membership_create", "identity_rule"):
        return element_praefiks(klasse) + n["persona_key"]
    if klasse == "interpretation_accept":
        return element_praefiks(klasse) + n["interpretation_key"]
    if klasse == "import_godkendelse":
        return element_praefiks(klasse) + n["afgoerelse_sha256"]
    if klasse == "structure_create":
        return element_praefiks(klasse) + n["slug_sha256"]
    if klasse == "header_evidence":
        return f"{element_praefiks(klasse)}{n['rule_version']}:{n['char_from']}"
    if klasse == "tillaeg":
        return f"{element_praefiks(klasse)}{n['trin']}:{n['noegle']}"
    return element_praefiks(klasse) + n["record_key"]  # også person_from_persona (`person-from-persona:<record_key>`)


#: Klasser, hvis writer kræver element-id = præfiks + et felt i payloaden (schema.sql: `p_element_id<>'…:'||(p_payload->>'…')`).
#: Byggeren ser kun nøglen; derfor kontrolleres id'et mod payloaden, så serveren aldrig afviser det, der blev bygget.
PAYLOAD_ID_FELT = {"person_from_persona": "record_key", "samme_som": "record_key", "fact_create": "interpretation_key", "koen_rule": "persona_key",
                   "spouse_name": "persona_key", "membership_create": "persona_key",
                   "interpretation_accept": "interpretation_key", "import_godkendelse": "afgoerelse_sha256"}


def _id_stemmer_med_payload(klasse: str, element_id: str, payload: dict) -> bool:
    if klasse in PAYLOAD_ID_FELT:
        return element_id == element_praefiks(klasse) + payload[PAYLOAD_ID_FELT[klasse]]
    if klasse == "family_create":
        return element_id == family_create_element_id(payload["record_key"], payload["ordinal"])
    if klasse == "family_marriage":
        return element_id == family_marriage_element_id(payload["record_key"], payload["ordinal"])
    return True  # spouse_create og identity_rule (ingen persona_key i payloaden): serveren afleder id'et af source_persona_id, som byggeren selv har afledt af nøglens persona_key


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
    if "klasser" in profil:
        k = profil["klasser"]
        if not isinstance(k, list) or not k or not all(isinstance(x, str) and x in PAYLOAD_BYGGERE for x in k) \
                or len(set(k)) != len(k):
            fejl("klasser skal være en ikke-tom liste af forskellige kendte klasser")
        if frozenset(TAELLING[x] for x in k) - BASIS_TAELLINGER not in TILLADTE_TAELLINGER:
            raise ManifestFejl("MANIFEST_EN_KLASSE_PR_PROFIL",
                               "profilens klasser er ikke en kombination, runnerens tællinger tillader")
    if "expected_counts" in profil:
        ec = profil["expected_counts"]
        if not isinstance(ec, dict) or not ec \
                or not all(isinstance(k, str) and _heltal(v) and v >= 0 for k, v in ec.items()):
            fejl("expected_counts skal være {tællingsnavn: heltal ≥ 0}")
    if "fordeling" in profil:
        f = profil["fordeling"]
        if not isinstance(f, dict) or len(f) != 1 or next(iter(f)) not in FORDELINGSFELTER \
                or not _tekst(next(iter(f.values()))):
            fejl(f"fordeling skal være ét af {', '.join(FORDELINGSFELTER)} med en tekstværdi")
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


def _valider_deterministisk_noegle(klasse: str, noegle: Any, hvor: str) -> None:
    felter = set(NOEGLEKONTRAKT[klasse]["noegle_felter"])
    ok = isinstance(noegle, dict) and set(noegle) == felter
    if ok and klasse == "structure_create":
        ok = _heltal(noegle["source_id"]) and noegle["source_id"] > 0 and _hex(noegle["slug_sha256"])
    if ok and klasse == "header_evidence":
        ok = _tekst(noegle["rule_version"]) and _tal(noegle["char_from"])
    if ok and klasse in L1B_KLASSER + L1B_GODKENDELSE:
        ok = all(_tal(v) if f == "ordinal" else _tekst(v) for f, v in noegle.items())
    if ok and klasse == "tillaeg":
        ok = all(_tekst(noegle[f]) and m.fullmatch(noegle[f]) is not None for f, m in (("trin", TILLAEG_TRIN_RE), ("noegle", TILLAEG_NOEGLE_RE)))
    if not ok:
        raise ManifestFejl("MANIFEST_NOEGLE_UGYLDIG", f"{hvor}: {klasse} har en ugyldig deterministisk nøgle")


def _valider_preview(preview: Any) -> list[dict]:
    if not isinstance(preview, dict) or set(preview) != {"schema_version", "elementer"} \
            or preview["schema_version"] != PREVIEW_SCHEMA_VERSION or not isinstance(preview["elementer"], list):
        raise ManifestFejl("MANIFEST_PREVIEW_UGYLDIG", "previewet skal være {schema_version, elementer}")
    set_ = set()
    for i, e in enumerate(preview["elementer"]):
        hvor = f"elementer[{i}]"
        if not isinstance(e, dict) or not ELEMENT_NOEGLER <= set(e) or set(e) - ELEMENT_NOEGLER - ELEMENT_VALGFRI \
                or not isinstance(e["grundlag"], dict):
            raise ManifestFejl("MANIFEST_PREVIEW_UGYLDIG", f"{hvor}: forkert form")
        if e["dependency_class"] not in PAYLOAD_BYGGERE:
            raise ManifestFejl("MANIFEST_KLASSE_UKENDT", f"{hvor}: {e['dependency_class']!r}")
        klasse = e["dependency_class"]
        if NOEGLEKONTRAKT[klasse]["kraever_afgoerelse"]:
            if e.get("art") not in ARTER:
                raise ManifestFejl("MANIFEST_PREVIEW_UGYLDIG", f"{hvor}: {klasse} kræver en art")
            _valider_noegle(e["noegle"], hvor)
            if not _tekst(e["noegle"].get("record_key")):
                raise ManifestFejl("MANIFEST_NOEGLE_UGYLDIG", f"{hvor}: {klasse} kræver record_key")
            if klasse == "record_placement" and sem.er_unummereret_record_key(e["noegle"]["record_key"]):
                # Projektejeren 4/12: de unummererede poster placeres ikke i L1a; de bliver kort i L2. Tjekket står
                # før afgørelsen læses, så et »nej« ikke kan skjule elementet.
                raise ManifestFejl("MANIFEST_PLACERING_UNUMMERERET",
                                   f"{hvor}: en unummereret post får ingen placering i denne import")
            if klasse in NYE_KLASSER:
                if e["noegle"].get("klasse") != klasse or set(e["noegle"]) != {"record_key", "klasse"}:
                    raise ManifestFejl("MANIFEST_NOEGLE_UGYLDIG", f"{hvor}: nøglen skal være record_key og klasse={klasse}")
            elif "klasse" in e["noegle"]:
                raise ManifestFejl("MANIFEST_NOEGLE_UGYLDIG", f"{hvor}: {klasse} har ingen klasse i nøglen")
        else:
            if "art" in e:
                raise ManifestFejl("MANIFEST_PREVIEW_UGYLDIG", f"{hvor}: {klasse} har ingen afgørelse og ingen art")
            _valider_deterministisk_noegle(klasse, e["noegle"], hvor)
        nt = _element_key(e)
        if nt in set_:
            raise ManifestFejl("MANIFEST_PREVIEW_DUBLET", f"{hvor}: nøglen står to gange")
        set_.add(nt)
    return preview["elementer"]


# --- bygningen ----------------------------------------------------------------------------------------------------

#: Klasserne en profil uden ``klasser`` må eje (L0: dagens to).
L0_KLASSER = ("source_evidence", "person_create")


def _delmaengde_af_pakken(pkg: dict, profil: dict, elementer: list[dict]) -> dict:
    """Pakken som den ser ud for en delmængde af elementerne: kun de afgørelser og profiler, delmængden bruger.

    Hele pakken er allerede valideret og afspillet af ``build_manifests``; ``package_sha256`` beregnes stadig af den
    fulde pakke, så alle kædens manifester binder samme pakke."""
    nogler = {_element_key(e) for e in elementer if NOEGLEKONTRAKT[e["dependency_class"]]["kraever_afgoerelse"]}
    afg = [a for a in pkg["afgoerelser"] if afgoerelse_noegle_tekst(a["art"], a["noegle"]) in nogler]
    egne = {profil["profile_id"], *(p["profile_id"] for p in profil.get("profiles", [])), *(a["profile_id"] for a in afg)}
    return {**pkg, "afgoerelser": afg, "runner_output": [],
            "profiles": [p for p in pkg["profiles"] if p["profile_id"] in egne]}


#: Kortklasserne er pakkeklasser uden elementer med afgørelse: deres afgørelser bindes af dispositionerne i godkendelsen
#: (dispositioner_fra_pakke), ikke af manifestets afspilning. Andre klassers forældede afgørelser stopper stadig bygningen.
KORTKLASSER = ("identity_rule", "person_from_persona", "koen_rule", "disposition")


def _uden_kortafgoerelser(pkg: dict) -> dict:
    """Pakken uden kortafgørelserne (art kort på kortklasserne); andre arter på de klasser (gennemsyn, redaktørkø) afspilles stadig."""
    return {**pkg, "afgoerelser": [a for a in pkg["afgoerelser"]
                                   if not (a["art"] == kg.KORT_ART and a["noegle"].get("klasse") in KORTKLASSER)]}


def preview_sha256(database_preview: dict) -> str:
    """`provenance.database_preview_sha256`: sha af previewet med elementerne i nøgleorden (som build_manifest binder det)."""
    elementer = sorted(_valider_preview(database_preview), key=_element_key)
    return _sha({"schema_version": database_preview["schema_version"], "elementer": elementer})


def _operationsmetadata(klasser: set, koersel: Any) -> dict:
    """R1 (B22): `operationsklasse` og `koersel` for manifestets klasser; {} for L1a, som intet har (hashene står).

    `slettes` kræver `koersel` (heltal 1..R-integer), `skelet` og klasser uden R1-klasse tillader den ikke, og et manifest
    må ikke blande de to (R's validate_reimport_manifest: ét `operationsklasse` pr. manifest)."""
    r1 = {OPERATIONSKLASSE[k] for k in klasser if k in OPERATIONSKLASSE}
    if len(r1) > 1:
        raise ManifestFejl("MANIFEST_OPERATIONSKLASSE_BLANDET", "et manifest må ikke blande skelet- og slettes-klasser")
    if r1 != {SLETTES}:
        if koersel is not None:
            raise ManifestFejl("MANIFEST_KOERSEL_UVENTET", "koersel hører kun til slettes-klasser")
        return {"operationsklasse": SKELET} if r1 else {}
    if koersel is None:
        raise ManifestFejl("MANIFEST_KOERSEL_MANGLER", "et slettes-manifest skal have koersel")
    if not _heltal(koersel) or not 0 < koersel <= KOERSEL_MAKS:
        raise ManifestFejl("MANIFEST_KOERSEL_UGYLDIG", f"koersel skal være et heltal 1-{KOERSEL_MAKS}")
    return {"operationsklasse": SLETTES, "koersel": koersel}


def _trin_nummer(operation: dict) -> int:
    """Trinnets plads i et tillæg; 0 for alle andre klasser, hvis rækkefølge er uændret."""
    if operation["dependency_class"] not in TILLAEG_KLASSER:
        return 0
    trin = operation["element_id"].split(":", 2)[1]
    return TILLAEG_TRIN_RAEKKEFOELGE.index(trin) if trin in TILLAEG_TRIN_RAEKKEFOELGE else len(TILLAEG_TRIN_RAEKKEFOELGE)


def build_manifest(pkg: dict, profil: dict, database_preview: dict, *, import_id: str,
                   kun_elementer: bool = False, koersel: int | None = None, inputfiler: dict | None = None,
                   sprunget_ud: dict | None = None) -> dict:
    """`inputfiler` ({navn: hex64 | [hex64]}) er sha'erne af de pinnede inputfiler, manifestet er bygget af; de står i `provenance`
    (R sender den aldrig til serveren), så manifestets sha binder dem (kædedriverens V-a). `sprunget_ud` fyldes med {klasse: {grund: antal}} for
    de elementer, der ikke bliver til en operation (til kædens rapport; manifestet bærer kun det samlede tal)."""
    if not _uuid(import_id):
        raise ManifestFejl("MANIFEST_IMPORT_ID_UGYLDIG", "import_id skal være en uuid med små bogstaver")
    aktuelle_profiler = _valider_profil(profil)
    validate_package(pkg)
    pakke_sha = package_sha256(pkg)
    # Inputrækkefølgen må ikke påvirke noget, der hashes eller skrives (review Minor 1).
    elementer = sorted(_valider_preview(database_preview), key=_element_key)
    tilladte = set(profil.get("klasser", L0_KLASSER))
    for e in elementer:
        if e["dependency_class"] not in tilladte:
            raise ManifestFejl("MANIFEST_KLASSE_UDEN_FOR_PROFIL",
                               f"{e['dependency_class']} hører ikke til profilens klasser")
    profil_normaliseret = dict(profil)
    if "profiles" in profil:
        profil_normaliseret["profiles"] = sorted(profil["profiles"], key=lambda p: p["profile_id"])

    aktuelle_input = {_element_key(e): input_sha256(e["art"], e["grundlag"])
                      for e in elementer if NOEGLEKONTRAKT[e["dependency_class"]]["kraever_afgoerelse"]}
    if kun_elementer:
        pkg = _delmaengde_af_pakken(pkg, profil, elementer)
        validate_package(pkg)
    metadata = _operationsmetadata({e["dependency_class"] for e in elementer} | set(profil.get("klasser", ())), koersel)
    afspilning = replay(_uden_kortafgoerelser(pkg), aktuelle_input, aktuelle_profiler)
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

    def tael_sprunget(klasse: str, grund: str) -> None:
        if sprunget_ud is not None:
            pr_klasse = sprunget_ud.setdefault(klasse, {})
            pr_klasse[grund] = pr_klasse.get(grund, 0) + 1

    for e in elementer:
        element_key = _element_key(e)
        klasse = e["dependency_class"]
        if NOEGLEKONTRAKT[klasse]["kraever_afgoerelse"]:
            a = afgoerelser.get(element_key)
            if a is None:
                raise ManifestFejl("MANIFEST_ELEMENT_UAFGJORT", f"ingen afgørelse for {element_key}")
            if a["valg"] in spring_valg(klasse):
                sprunget += 1
                tael_sprunget(klasse, f"svaret_{a['valg']}")
                continue
            if a["valg"] not in skriv_valg(klasse):
                raise ManifestFejl("MANIFEST_VALG_UKENDT", f"{element_key}: svaret skal være et af "
                                   f"{', '.join(sorted(skriv_valg(klasse) | spring_valg(klasse)))}")
        else:
            a = None  # deterministisk klasse: ingen afgørelse, bygges direkte af profil og preview
        _SPRINGGRUNDE.clear()
        payload = PAYLOAD_BYGGERE[klasse](e, a, profil)
        if payload is None:   # byggeren springer elementet over (serveren ville afvise det); tælles som sprunget over
            sprunget += 1
            tael_sprunget(klasse, _SPRINGGRUNDE[-1] if _SPRINGGRUNDE else "andet")
            continue
        if "kort" in payload:   # et kort er ikke en payload; kortene lukkes af udvælgeren/kæden (Task 20c/20e), aldrig her
            raise ManifestFejl("MANIFEST_ELEMENT_KORT", f"{element_key} giver kortet {payload['kort']!r}")
        if RESERVEREDE & set(payload):
            raise ManifestFejl("MANIFEST_GRUNDLAG_UGYLDIG", "payloaden bruger et reserveret feltnavn")
        if not _id_stemmer_med_payload(klasse, _element_id(e), payload):
            raise ManifestFejl("MANIFEST_NOEGLE_UGYLDIG", f"{element_key}: element-id'et stemmer ikke med payloaden")
        operationer.append({
            "element_id": _element_id(e),
            "dependency_class": klasse,
            "element_key": element_key,
            **payload,
        })

    operationer.sort(key=lambda o: (KLASSE_RAEKKEFOELGE.index(o["dependency_class"]), _trin_nummer(o), o["element_key"]))
    ids = [o["element_id"] for o in operationer]
    if len(ids) != len(set(ids)):
        raise ManifestFejl("MANIFEST_ELEMENT_DUBLET", "to operationer har samme element_id")

    taelling = {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0}
    # R accepterer tællinger på 0; en L1b-profils klasser står i tællingen, også når byggeren springer alle elementer over.
    for k in profil.get("klasser", ()):
        if k in L1B_KLASSER + L1B_GODKENDELSE:
            taelling[TAELLING[k]] = 0
    for o in operationer:
        navn = TAELLING[o["dependency_class"]]
        taelling[navn] = taelling.get(navn, 0) + 1
    if frozenset(taelling) - BASIS_TAELLINGER not in TILLADTE_TAELLINGER:
        raise ManifestFejl("MANIFEST_EN_KLASSE_PR_PROFIL", "manifestets klasser er ikke en kombination, runnerens tællinger tillader")
    if "expected_counts" in profil:
        # Fund 3: profilens pinnede tælling er manifestets (som build_source_evidence_manifest's COUNT_MISMATCH).
        afvig = {k: {"manifest": taelling.get(k, 0), "profil": v}
                 for k, v in sorted(profil["expected_counts"].items()) if taelling.get(k, 0) != v}
        if afvig:
            raise ManifestFejl("MANIFEST_TAELLING_AFVIGER", f"{profil['profile_id']}: {afvig}")

    manifest = {
        "source": {"id": profil["source_id"], "profile_id": profil["profile_id"],
                   "profile_sha256": profil["profile_sha256"]},
        "expected_counts": taelling,
        "operations": operationer,
        "import": {"id": import_id, "package_sha256": pakke_sha},
        **metadata,
        "provenance": {
            "generator": GENERATOR,
            "profil_sha256": _sha(profil_normaliseret),
            "database_preview_sha256": preview_sha256(database_preview),
            "afgoerelser": {"skrevet": len(operationer), "sprunget_over": sprunget},
            **({"input_sha256": inputfiler} if inputfiler is not None else {}),
        },
    }
    manifest["manifest_content_sha256"] = _sha(manifest)
    return manifest


def element_fra_strukturprofil(strukturprofil: dict, *, source_id: int) -> dict:
    """Previewelementet for S0 (structure_create), bygget direkte af strukturprofilens data (ingen afgørelse)."""
    g = strukturprofil["struktur"]
    slug = g["slaegt"]["slug"]
    return {"noegle": {"source_id": source_id, "slug_sha256": hashlib.sha256(slug.encode("utf-8")).hexdigest()},
            "dependency_class": "structure_create", "grundlag": copy.deepcopy(g)}


#: Kædeprofilens klasse pr. profilskema (rettelsesrunde 1): profilfilens skema afgør, hvilken writer den hører til.
PROFILSKEMA_KLASSE = {
    rp.STRUCTURE_PROFILE_SCHEMA_VERSION: "structure_create",
    rp.PROFILE_SCHEMA_VERSION: "source_evidence",
    rp.CLAUSE_PROFILE_SCHEMA_VERSION: "clause_evidence",
    rp.RECORD_PERSONA_PROFILE_SCHEMA_VERSION: "record_persona_create",
    rp.HEADER_EVIDENCE_PROFILE_SCHEMA_VERSION: "header_evidence",
    rp.RECORD_PLACEMENT_PROFILE_SCHEMA_VERSION: "record_placement",
    #: Rygradsprofilen ejer alle L1b-klasserne (Task 20d); kombinationen står i TILLADTE_TAELLINGER. `samme_som` står kun i sit eget manifest, og
    #: driveren sætter klassen for trinnet, så kædeprofilerne er de samme som før klassen fandtes.
    rp.RYGRAD_PROFILE_SCHEMA_VERSION: tuple(k for k in L1B_KLASSER if k != "samme_som") + L1B_GODKENDELSE,
}
#: Klasserne, hvis profiler fordeler på helpostens observationsart (designvalg 6).
OBSERVATIONSART_KLASSER = ("source_evidence", "clause_evidence", "record_persona_create")


#: Rygradsprofilens valg af regler, som byggerne og driveren skal kende (`valg` i kædeprofilen).
RYGRAD_VALG = ("doedsregel_version", "kan_leve", "mor_af_overskrift")


def kaedeprofil(profil: dict) -> dict:
    """Kædeprofilen for en indlæst profilfil (reimport_profile.load_profile): kilde, profil og sha, klassen af
    profilskemaet, tællingen af profilens expected_counts (strukturprofilen: én struktur) og fordelingen."""
    klasse = PROFILSKEMA_KLASSE.get(profil.get("profile_schema_version")) if isinstance(profil, dict) else None
    if klasse is None:
        raise ManifestFejl("MANIFEST_PROFIL_UGYLDIG", "profilen hører ikke til en kædeklasse (ukendt profilskema)")
    ud = {"source_id": profil["source_id"], "profile_id": profil["profile_id"],
          "profile_sha256": profil["profile_sha256"], "klasser": [klasse] if isinstance(klasse, str) else list(klasse)}
    if klasse == "structure_create":
        ud["expected_counts"] = {"person_creates": 0, "source_evidence": 0, "structure_create": 1}
        slug = profil["struktur"]["slaegt"]["slug"]
        ud["fordeling"] = {"slug_sha256": hashlib.sha256(slug.encode("utf-8")).hexdigest()}
        return ud
    ud["expected_counts"] = dict(profil["expected_counts"])
    if profil.get("profile_schema_version") == rp.RYGRAD_PROFILE_SCHEMA_VERSION:
        ud["doedsgraense"] = profil["writer_config"]["doedsgraense"]   # dødsgrundlaget bindes til profilens grænse
        # Gatens tærskler og version (strenge, som profilen har dem): driveren sender dem til gate-CLI'en og kræver lighed.
        ud["gate"] = dict(profil["writer_config"]["rendition_metadata"]["rygrad"]["klynge"])
        valg = {f: profil["writer_config"][f] for f in RYGRAD_VALG if f in profil["writer_config"]}
        if valg:   # reglerne for en ældre udgave; uden dem er kædeprofilen som før
            ud["valg"] = {**valg, "persona_key_prefix": profil["writer_config"]["persona_key_prefix"]}
    if klasse in OBSERVATIONSART_KLASSER:
        ud["fordeling"] = {"observation_kind": profil["writer_config"].get("helpost_observation_kind", STANDARD_HELPOST)}
    elif klasse == "header_evidence":
        header = profil.get("header_profile")
        if not isinstance(header, dict) or not _tekst(header.get("run_key")):
            raise ManifestFejl("MANIFEST_PROFIL_UGYLDIG", "headerprofilen mangler header_profile.run_key")
        ud["fordeling"] = {"rule_version": header["run_key"]}
    return ud


def laes_kaedeprofiler(stier: list) -> tuple[list[dict], list[dict]]:
    """(kædeprofiler, strukturelementer) for profilfilerne; strukturprofilernes elementer bygges af deres data."""
    profiler, elementer = [], []
    for sti in stier:
        try:
            profil = rp.load_profile(Path(sti))
        except rp.ProfileError as fejl:
            raise ManifestFejl("MANIFEST_PROFIL_UGYLDIG", f"{Path(sti).name}: {fejl}") from None
        kp = kaedeprofil(profil)
        profiler.append(kp)
        if kp["klasser"] == ["structure_create"]:
            elementer.append(element_fra_strukturprofil(profil, source_id=profil["source_id"]))
    return profiler, elementer


def _fordelingsvaerdi(e: dict, felt: str, kategori: dict) -> Any:
    """Elementets værdi for et fordelingsfelt (None, hvis elementet ikke har det)."""
    klasse = e["dependency_class"]
    if felt == "slug_sha256" and klasse == "structure_create":
        return e["noegle"]["slug_sha256"]
    if felt == "rule_version" and klasse == "header_evidence":
        return e["noegle"]["rule_version"]
    if felt == "observation_kind":
        if klasse == "source_evidence":
            return e["grundlag"].get("category", STANDARD_KATEGORI)
        return kategori.get(e["noegle"].get("record_key"))
    return None


def matchende_profiler(element: dict, kandidater: list[dict], kategorier: dict) -> list[dict]:
    """Profiler i elementets klasse, hvis fordelingsfelter matcher elementet."""
    return [p for p in kandidater
            if all(_fordelingsvaerdi(element, felt, kategorier) == vaerdi
                   for felt, vaerdi in p.get("fordeling", {}).items())]


def build_manifests(pkg: dict, profiler: list, database_preview: dict, *, import_id: str,
                    kun_profiler: list | None = None, koersel: int | None = None) -> list[tuple[dict, dict]]:
    """Ét manifest pr. skriverprofil (designvalg 11): [(profil, manifest), …] i kædens rækkefølge (klassens plads,
    derefter profile_id).

    Hver klasse skal have mindst én profil; har den flere, fordeles elementerne entydigt efter profilernes
    ``fordeling`` (modulets docstring). Pakken afspilles først mod hele previewet og alle profilerne, så en forældet
    afgørelse eller en afvigende profil stopper hele kæden, ikke kun det manifest, den hører til. ``kun_profiler``
    vælger, hvilke profilers manifester der bygges; fordelingen og afspilningen gælder stadig hele previewet."""
    if not isinstance(profiler, list) or not profiler:
        raise ManifestFejl("MANIFEST_PROFIL_UGYLDIG", "profiler skal være en ikke-tom liste")
    aktuelle: dict[str, str] = {}
    ejere: dict[str, list[dict]] = {}
    for p in profiler:
        aktuelle.update(_valider_profil(p))
        if "klasser" not in p or "expected_counts" not in p:
            raise ManifestFejl("MANIFEST_PROFIL_UGYLDIG", "en profil i en kæde skal deklarere klasser og expected_counts")
        for k in p["klasser"]:
            ejere.setdefault(k, []).append(p)
    if len(aktuelle) != len(profiler):
        raise ManifestFejl("MANIFEST_PROFIL_UGYLDIG", "profile_id står to gange")
    for k, ps in sorted(ejere.items()):
        if len(ps) > 1:
            felter = {tuple(p.get("fordeling", {})) for p in ps}
            vaerdier = {next(iter(p["fordeling"].values())) for p in ps if "fordeling" in p}
            if any("fordeling" not in p for p in ps) or len(felter) != 1 or len(vaerdier) != len(ps):
                raise ManifestFejl("MANIFEST_KLASSE_FLERE_PROFILER",
                                   f"{k} ejes af {len(ps)} profiler uden hver sin værdi på samme fordelingsfelt")
    if kun_profiler is not None:
        if not isinstance(kun_profiler, list) or not kun_profiler or len(set(kun_profiler)) != len(kun_profiler) \
                or not set(kun_profiler) <= {p["profile_id"] for p in profiler}:
            raise ManifestFejl("MANIFEST_PROFIL_UGYLDIG", "kun_profiler skal være forskellige profile_id'er fra profilerne")
    if not _uuid(import_id):
        raise ManifestFejl("MANIFEST_IMPORT_ID_UGYLDIG", "import_id skal være en uuid med små bogstaver")
    validate_package(pkg)
    elementer = _valider_preview(database_preview)
    for e in elementer:
        if e["dependency_class"] not in ejere:
            raise ManifestFejl("MANIFEST_KLASSE_UDEN_PROFIL", f"{e['dependency_class']} har ingen profil")
    aktuelt_input = {_element_key(e): input_sha256(e["art"], e["grundlag"])
                     for e in elementer if NOEGLEKONTRAKT[e["dependency_class"]]["kraever_afgoerelse"]}
    afspilning = replay(_uden_kortafgoerelser(pkg), aktuelt_input, aktuelle)
    pakke_profiler = {p["profile_id"]: p["profile_sha256"] for p in pkg["profiles"]}
    afvigende = sorted(pid for pid, sha in pakke_profiler.items() if aktuelle.get(pid) != sha)
    afvigende += sorted(pid for pid in aktuelle if pid not in pakke_profiler)
    if afspilning.forældede or afvigende:
        profilafvigelser = [{"profile_id": pid, "pakke_profile_sha256": pakke_profiler.get(pid),
                             "aktuel_profile_sha256": aktuelle.get(pid)} for pid in afvigende]
        raise ManifestFejl("MANIFEST_FORAELDEDE_AFGOERELSER",
                           f"{len(afspilning.forældede)} forældede afgørelser, {len(profilafvigelser)} profilafvigelser",
                           foraeldede=afspilning.forældede, profilafvigelser=profilafvigelser)

    # Fordelingen: hvert element til præcis én profil i sin klasse (fail-closed).
    kategori = {e["noegle"]["record_key"]: e["grundlag"].get("category", STANDARD_KATEGORI)
                for e in elementer if e["dependency_class"] == "source_evidence"}
    afgoerelsesprofil = {afgoerelse_noegle_tekst(a["art"], a["noegle"]): a["profile_id"] for a in pkg["afgoerelser"]}
    fordelt: dict[str, list[dict]] = {p["profile_id"]: [] for p in profiler}
    for e in elementer:
        nt = _element_key(e)
        kandidater = matchende_profiler(e, ejere[e["dependency_class"]], kategori)
        if not kandidater:
            raise ManifestFejl("MANIFEST_ELEMENT_UDEN_PROFIL", f"ingen profil i {e['dependency_class']} vil have {nt}")
        if len(kandidater) > 1:
            raise ManifestFejl("MANIFEST_ELEMENT_FLERE_PROFILER", f"{nt} passer til flere profiler")
        pid = kandidater[0]["profile_id"]
        if NOEGLEKONTRAKT[e["dependency_class"]]["kraever_afgoerelse"] \
                and afgoerelsesprofil.get(nt, pid) != pid:
            raise ManifestFejl("MANIFEST_AFGOERELSE_PROFIL_AFVIGER",
                               f"afgørelsen for {nt} er truffet under {afgoerelsesprofil[nt]}, men {pid} skriver den")
        fordelt[pid].append(e)

    valgte = profiler if kun_profiler is None else [p for p in profiler if p["profile_id"] in kun_profiler]
    resultat = []
    for p in sorted(valgte, key=lambda x: (min(KLASSE_RAEKKEFOELGE.index(k) for k in x["klasser"]), x["profile_id"])):
        preview = {"schema_version": database_preview["schema_version"], "elementer": fordelt[p["profile_id"]]}
        slettes = any(OPERATIONSKLASSE.get(k) == SLETTES for k in p["klasser"])
        resultat.append((p, build_manifest(pkg, p, preview, import_id=import_id, kun_elementer=True,
                                           koersel=koersel if slettes else None)))
    return resultat


# --- CLI ----------------------------------------------------------------------------------------------------------

def _laes(sti: str) -> Any:
    return json.loads(Path(sti).read_text(encoding="utf-8"))


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--pakke", required=True)
    parser.add_argument("--profil")
    parser.add_argument("--profiler", nargs="+",
                        help="kædens profilfiler (én pr. trin): ét manifest pr. profil i --ud-mappe; strukturprofilernes "
                             "elementer bygges af profilerne")
    parser.add_argument("--database-preview", required=True)
    parser.add_argument("--import-id", required=True)
    parser.add_argument("--ud")
    parser.add_argument("--ud-mappe")
    parser.add_argument("--kun-profil", action="append",
                        help="byg kun denne profils manifest (kan gentages); pakken afspilles mod hele previewet")
    args = parser.parse_args(argv)
    if bool(args.profil) == bool(args.profiler) or bool(args.ud) == bool(args.ud_mappe) \
            or bool(args.profil) != bool(args.ud):
        parser.error("brug enten --profil og --ud eller --profiler og --ud-mappe")
    if args.kun_profil and not args.profiler:
        parser.error("--kun-profil kræver --profiler")
    preview = _laes(args.database_preview)
    if args.profil:
        ud = Path(args.ud)
        if ud.exists():
            raise ManifestFejl("MANIFEST_UD_FINDES", str(ud))
        manifest = build_manifest(_laes(args.pakke), _laes(args.profil), preview, import_id=args.import_id)
        ud.write_text(artifact_tekst(manifest), encoding="utf-8")
        print(json.dumps({
            "manifest_content_sha256": manifest["manifest_content_sha256"],
            "manifest_bytes_sha256": hashlib.sha256(ud.read_bytes()).hexdigest(),
            "expected_counts": manifest["expected_counts"],
        }, ensure_ascii=False, indent=2))
        return
    mappe = Path(args.ud_mappe)
    profiler, strukturelementer = laes_kaedeprofiler(args.profiler)
    if not isinstance(preview, dict) or not isinstance(preview.get("elementer"), list):
        raise ManifestFejl("MANIFEST_PREVIEW_UGYLDIG", "previewet skal være {schema_version, elementer}")
    preview = {**preview, "elementer": [*preview["elementer"], *strukturelementer]}
    manifester = build_manifests(_laes(args.pakke), profiler, preview, import_id=args.import_id,
                                 kun_profiler=args.kun_profil)
    mapper = [(mappe / f"{p['profile_id']}.json", m) for p, m in manifester]
    if any(sti.exists() for sti, _ in mapper):
        raise ManifestFejl("MANIFEST_UD_FINDES", str(mappe))
    mappe.mkdir(parents=True, exist_ok=True)
    oversigt = []
    for sti, m in mapper:
        sti.write_text(artifact_tekst(m), encoding="utf-8")
        oversigt.append({"fil": sti.name, "manifest_content_sha256": m["manifest_content_sha256"],
                         "manifest_bytes_sha256": hashlib.sha256(sti.read_bytes()).hexdigest(),
                         "expected_counts": m["expected_counts"]})
    print(json.dumps(oversigt, ensure_ascii=False, indent=2))


def _cli() -> int:
    if "--tillaeg" in sys.argv[1:]:   # et tillæg til en udgivet import (#883) har sit eget ark og sin egen pakke
        import tillaeg_pakke
        return tillaeg_pakke.cli(sys.argv[1:])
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

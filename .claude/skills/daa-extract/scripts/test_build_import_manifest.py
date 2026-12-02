"""Tests for build_import_manifest (trin 7b L0, Task 11). Alle data er opdigtede."""
from __future__ import annotations

import copy
import hashlib
import json
import random
import re
import subprocess
import sys
import uuid
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402

IMPORT_ID = "0b9c7a52-5d1e-4c1a-9f00-000000000011"
SKRIVER = "testslaegt-a-skriver-v1"
FORTOLKNING = "testslaegt-a-fortolkning-v1"
HEX_RE = re.compile(r"^[0-9a-f]{64}$")
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")


def _profil():
    return {
        "source_id": 77,
        "profile_id": SKRIVER,
        "profile_sha256": "a" * 64,
        "profiles": [{"profile_id": FORTOLKNING, "profile_sha256": "b" * 64}],
    }


def _kilde_grundlag(n):
    return {
        "source_record_key": f"testslaegt-a:post-{n}",
        "source_span": {"char_from": 10 * n, "char_to": 10 * n + 9},
        "page_evidence": {"page_from": n, "page_to": n},
        "verbatim_text": f"testslaegt-a kildepost {n}",
        "rendition_content_sha256": "5" * 64,
    }


def _person_grundlag(n):
    g = _kilde_grundlag(n)
    g.update({
        "persona_key": f"testslaegt-a:persona-{n}",
        "placement_role": "principal_member",
        "placement_basis_sha256": "2" * 64,
        "name": f"Opdigtet Testnavn{n}",
        "narrative": {"text": f"Opdigtet Testnavn{n} er en testperson."},
    })
    return g


def _preview():
    elementer = []
    for n in (1, 2):
        elementer.append({
            "noegle": {"record_key": f"testslaegt-a:post-{n}"},
            "art": "gennemsyn",
            "dependency_class": "source_evidence",
            "grundlag": _kilde_grundlag(n),
        })
    for n in (3, 4):
        elementer.append({
            "noegle": {"record_key": f"testslaegt-a:post-{n}", "persona_key": f"testslaegt-a:persona-{n}"},
            "art": "kort",
            "dependency_class": "person_create",
            "grundlag": _person_grundlag(n),
            "database": {"source_record_placement_id": f"00000000-0000-4000-8000-00000000000{n}"},
        })
    return {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}


def _pakke(preview, valg=None):
    valg = valg or {}
    afg = []
    for e in preview["elementer"]:
        rk = e["noegle"]["record_key"]
        afg.append({
            "noegle": e["noegle"],
            "art": e["art"],
            "valg": valg.get(rk, "ja" if e["art"] == "kort" else "ok"),
            "input_sha256": ap.input_sha256(e["art"], e["grundlag"]),
            "profile_id": FORTOLKNING if e["dependency_class"] == "person_create" else SKRIVER,
            "begrundelse": "opdigtet begrundelse",
        })
    return {
        "schema_version": ap.SCHEMA_VERSION,
        "import_key": "testimport-a",
        "profiles": [
            {"profile_id": SKRIVER, "profile_sha256": "a" * 64},
            {"profile_id": FORTOLKNING, "profile_sha256": "b" * 64},
        ],
        "runner_output": [],
        "afgoerelser": afg,
    }


def _byg(pkg=None, profil=None, preview=None):
    preview = preview if preview is not None else _preview()
    pkg = pkg if pkg is not None else _pakke(preview)
    return bim.build_manifest(pkg, profil if profil is not None else _profil(), preview, import_id=IMPORT_ID)


def _kode(fn):
    with pytest.raises(bim.ManifestFejl) as e:
        fn()
    assert str(e.value).startswith(e.value.kode)
    return e.value


def _skriv(sti, data):
    sti.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _cli(tmp_path, navn, pkg, profil, preview):
    for fil, data in (("pakke.json", pkg), ("profil.json", profil), ("preview.json", preview)):
        _skriv(tmp_path / fil, data)
    ud = tmp_path / navn
    bim.main(["--pakke", str(tmp_path / "pakke.json"), "--profil", str(tmp_path / "profil.json"),
              "--database-preview", str(tmp_path / "preview.json"), "--import-id", IMPORT_ID, "--ud", str(ud)])
    return ud.read_bytes()


# --- determinisme -------------------------------------------------------------------------------------------------

def test_samme_pakke_samme_bytes(tmp_path):
    preview = _preview()
    pkg = _pakke(preview)
    a = _cli(tmp_path, "a.json", pkg, _profil(), preview)
    b = _cli(tmp_path, "b.json", pkg, _profil(), preview)
    assert a == b
    manifest = json.loads(a)
    # Uddata har artifact_sha-formen: indent=2 + linjeskift.
    assert a.decode("utf-8") == json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
    # Rækkefølgen kommer af sorteringen, ikke af previewens rækkefølge.
    blandet = copy.deepcopy(preview)
    random.Random(7).shuffle(blandet["elementer"])
    assert blandet["elementer"] != preview["elementer"]
    assert _byg(pkg, None, blandet)["operations"] == manifest["operations"]


def test_operationernes_raekkefoelge():
    ops = _byg()["operations"]
    assert [o["dependency_class"] for o in ops] == ["source_evidence"] * 2 + ["person_create"] * 2
    for klasse in ("source_evidence", "person_create"):
        noegler = [o["element_key"] for o in ops if o["dependency_class"] == klasse]
        assert noegler == sorted(noegler)


# --- manifestets form ---------------------------------------------------------------------------------------------

def test_manifestets_form():
    m = _byg()
    # validate_reimport_manifest's påkrævede nøgler + provenance (tilladt) + import (Task 12).
    assert set(m) == {"manifest_content_sha256", "source", "expected_counts", "operations", "provenance", "import"}
    assert m["source"] == {"id": 77, "profile_id": SKRIVER, "profile_sha256": "a" * 64}
    assert m["expected_counts"] == {"source_evidence": 2, "person_creates": 2, "canonical_delta": 0}
    assert m["import"] == {"id": IMPORT_ID, "package_sha256": ap.package_sha256(_pakke(_preview()))}
    uden = {k: v for k, v in m.items() if k != "manifest_content_sha256"}
    kanonisk = json.dumps(uden, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    assert m["manifest_content_sha256"] == hashlib.sha256(kanonisk.encode("utf-8")).hexdigest()
    ids = [o["element_id"] for o in m["operations"]]
    assert len(ids) == len(set(ids))
    assert ids == ["source-evidence:testslaegt-a:post-1", "source-evidence:testslaegt-a:post-2",
                   "person-create:testslaegt-a:post-3", "person-create:testslaegt-a:post-4"]
    for o in m["operations"]:
        assert o["element_key"] == ap.afgoerelse_noegle_tekst(
            "kort" if o["dependency_class"] == "person_create" else "gennemsyn",
            json.loads(o["element_key"])["noegle"])


def test_element_key_uden_navne():
    """Planens M4: element-nøglen bærer kun pakkens stabile nøglefelter, aldrig navne eller tekst."""
    m = _byg()
    for o in m["operations"]:
        noegle = json.loads(o["element_key"])["noegle"]
        assert set(noegle) <= set(ap.NOEGLE_FELTER)
        assert "Testnavn" not in o["element_key"] and "Testnavn" not in o["element_id"]
        assert "kildepost" not in o["element_key"] and "kildepost" not in o["element_id"]


# --- payload-kontrakten -------------------------------------------------------------------------------------------
#
# Udledt af hele writerkæden i schema.sql (Codex fund 2). Testen kontrollerer formen; at kontrakten er rigtig, bevises
# af det faktiske writerkald i Task 12's ende-til-ende-test. Facit for formen: tests/sql/import-kontrol/syntetisk-import.sql.
# Runneren (apply_reimport_helpers.R, reimport_operation_payload) fjerner de tre runnerfelter (OPERATION_NOEGLER); resten
# er payloaden, både til writeren og i den autoriserede payload.

OPERATION_NOEGLER = {
    "element_id",        # validate_reimport_manifest: entydig; validate_reimport_authorization_payload: præfiks pr. klasse
    "dependency_class",  # validate_reimport_manifest: lukket klasseliste
    "element_key",       # ingen writer læser den; runnerens set_element (planens M4). Fjernes fra payloaden.
}

SOURCE_EVIDENCE_KONTRAKT = {
    # red_apply_reimport_source_evidence: p_payload->>'disposition' skal være 'retain_source_only'.
    "disposition",
    # ensure_reimport_source_evidence: nullif(btrim(p_payload->>'source_record_key'),'') må ikke være NULL;
    # source_record.record_key.
    "source_record_key",
    # ensure_reimport_source_evidence: v_span:=p_payload->'source_span'; char_from >= 0, char_to > char_from.
    "source_span.char_from",
    "source_span.char_to",
    # ensure_reimport_source_evidence: v_page:=p_payload->'page_evidence'; page_from >= 1, page_to >= page_from.
    "page_evidence.page_from",
    "page_evidence.page_to",
    # ensure_reimport_source_evidence: v_text:=p_payload->>'verbatim_text', ikke tom.
    "verbatim_text",
    # ensure_reimport_source_evidence: p_payload->>'rendition_content_sha256' ~ '^[0-9a-f]{64}$'.
    "rendition_content_sha256",
}
# ensure_reimport_source_evidence: coalesce(p_payload->>'category','person') (record_kind/observation_kind). Valgfri.
SOURCE_EVIDENCE_VALGFRI = {"category"}

PERSON_CREATE_KONTRAKT = {
    # red_apply_reimport_person_create: nullif(btrim(p_payload->>'name'),'') må ikke være NULL.
    "name",
    # red_apply_reimport_person_create: (p_payload->>'source_id')::bigint = batchens source_id.
    "source_id",
    # red_apply_reimport_person_create: placement_role IN ('principal_member','co_principal').
    "placement_role",
    # red_apply_reimport_person_create: placement_basis/review/decision_sha256 ~ '^[0-9a-f]{64}$'.
    "placement_basis_sha256",
    "placement_review_sha256",
    "placement_decision_sha256",
    # red_apply_reimport_person_create: person_external_id.record_key; ensure_reimport_source_evidence: ikke tom.
    "source_record_key",
    # ensure_reimport_source_evidence (kaldt med p_payload||'{"category":"person"}'): span, side, tekst, rendition.
    "source_span.char_from",
    "source_span.char_to",
    "page_evidence.page_from",
    "page_evidence.page_to",
    "verbatim_text",
    "rendition_content_sha256",
    # red_apply_reimport_person_create: (p_payload->>'source_record_placement_id')::uuid, accepteret placering.
    "source_record_placement_id",
    # red_apply_reimport_person_create: v_persona:=(p_payload->>'source_persona_id')::uuid.
    "source_persona_id",
    # red_apply_reimport_person_create: source_persona.persona_key:=p_payload->>'persona_key'.
    "persona_key",
    # red_apply_reimport_person_create: red_upsert_person_narrative_record(…, p_payload->'narrative'->>'text', …).
    "narrative.text",
}
# Forbudt i person_create: 'category' (konservativt). Writeren sender p_payload||'{"category":"person"}' videre, og
# ensure_reimport_source_evidence sammenligner den autoriserede payload med p_payload eller p_payload-'category'.
# En category ≠ 'person' fejler derfor med REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED; 'person' ville gå igennem, men
# writeren sætter den selv, så byggeren udelader den altid. 'disposition' hører kun til source_evidence.
PERSON_CREATE_FORBUDT = {"category", "disposition"}


def _stier(obj, praefiks=""):
    ud = set()
    for k, v in obj.items():
        sti = f"{praefiks}{k}"
        if isinstance(v, dict):
            ud |= _stier(v, sti + ".")
        else:
            ud.add(sti)
    return ud


def _payload(o):
    """Som runnerens reimport_operation_payload: operationen uden de tre runnerfelter."""
    return {k: v for k, v in o.items() if k not in OPERATION_NOEGLER}


def test_payload_kontrakt():
    m = _byg()
    se = [o for o in m["operations"] if o["dependency_class"] == "source_evidence"]
    pc = [o for o in m["operations"] if o["dependency_class"] == "person_create"]
    assert se and pc
    for o in se:
        p = _payload(o)
        stier = _stier(p)
        assert SOURCE_EVIDENCE_KONTRAKT <= stier
        assert stier - SOURCE_EVIDENCE_KONTRAKT <= SOURCE_EVIDENCE_VALGFRI
        assert p["disposition"] == "retain_source_only"
        assert o["element_id"].startswith("source-evidence:")
    for o in pc:
        p = _payload(o)
        stier = _stier(p)
        assert stier == PERSON_CREATE_KONTRAKT
        assert not (PERSON_CREATE_FORBUDT & set(p))
        assert o["element_id"].startswith("person-create:")
        assert type(p["source_id"]) is int and p["source_id"] == 77
        assert p["placement_role"] in ("principal_member", "co_principal")
        for k in ("placement_basis_sha256", "placement_review_sha256", "placement_decision_sha256"):
            assert HEX_RE.fullmatch(p[k])
        assert UUID_RE.fullmatch(p["source_record_placement_id"])
        assert UUID_RE.fullmatch(p["source_persona_id"])
        assert p["narrative"]["text"]
        assert p["name"].strip()
    for o in se + pc:
        p = _payload(o)
        assert set(o) - set(p) == OPERATION_NOEGLER
        assert "element_key" not in p
        assert p["source_record_key"].strip()
        assert p["verbatim_text"]
        assert HEX_RE.fullmatch(p["rendition_content_sha256"])
        span, side = p["source_span"], p["page_evidence"]
        assert all(type(span[k]) is int for k in span) and all(type(side[k]) is int for k in side)
        assert span["char_from"] >= 0 and span["char_to"] > span["char_from"]
        assert side["page_from"] >= 1 and side["page_to"] >= side["page_from"]


def test_persona_id_er_deterministisk():
    a, b = _byg(), _byg()
    ids = [o["source_persona_id"] for o in a["operations"] if o["dependency_class"] == "person_create"]
    assert ids == [o["source_persona_id"] for o in b["operations"] if o["dependency_class"] == "person_create"]
    assert len(set(ids)) == len(ids)
    assert all(uuid.UUID(i).version == 5 for i in ids)


def test_placering_er_ikke_en_del_af_grundlaget():
    """Placeringens uuid er databasegenereret og står uden for grundlaget, så afgørelsen ikke forældes fra kopi til prod."""
    preview = _preview()
    pkg = _pakke(preview)
    andet = copy.deepcopy(preview)
    andet["elementer"][2]["database"]["source_record_placement_id"] = "00000000-0000-4000-8000-0000000000aa"
    m = _byg(pkg, None, andet)
    assert m["operations"][2]["source_record_placement_id"] == "00000000-0000-4000-8000-0000000000aa"


# --- fejlregler ---------------------------------------------------------------------------------------------------

def test_foraeldet_stopper():
    preview = _preview()
    pkg = _pakke(preview)
    preview["elementer"][0]["grundlag"]["verbatim_text"] = "testslaegt-a ændret kildepost"
    fejl = _kode(lambda: _byg(pkg, None, preview))
    assert fejl.kode == "MANIFEST_FORAELDEDE_AFGOERELSER"
    assert [f["noegle"] for f in fejl.foraeldede] == [{"record_key": "testslaegt-a:post-1"}]


def test_afgoerelse_uden_element_stopper():
    preview = _preview()
    pkg = _pakke(preview)
    del preview["elementer"][1]
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_FORAELDEDE_AFGOERELSER"


def test_profilaendring_stopper():
    profil = _profil()
    profil["profiles"][0]["profile_sha256"] = "c" * 64
    fejl = _kode(lambda: _byg(profil=profil))
    assert fejl.kode == "MANIFEST_FORAELDEDE_AFGOERELSER"
    assert fejl.foraeldede and all(f["profile_id"] == FORTOLKNING for f in fejl.foraeldede)


def test_profilaendring_uden_afgoerelse_stopper():
    """En pakkeprofil, som ingen afgørelse bruger, men som afviger fra profilen, er også en forældelse."""
    preview = _preview()
    pkg = _pakke(preview)
    pkg["profiles"].append({"profile_id": "testslaegt-a-ubrugt-v1", "profile_sha256": "d" * 64})
    fejl = _kode(lambda: _byg(pkg, None, preview))
    assert fejl.kode == "MANIFEST_FORAELDEDE_AFGOERELSER"
    assert fejl.profilafvigelser == [{"profile_id": "testslaegt-a-ubrugt-v1",
                                      "pakke_profile_sha256": "d" * 64, "aktuel_profile_sha256": None}]


def test_skriverprofil_mangler_i_pakken_stopper():
    """Review Important 1, probe A: skriverprofilen (manifestets source) skal stå i pakken med samme sha."""
    preview = _preview()
    pkg = _pakke(preview)
    for a in pkg["afgoerelser"]:
        a["profile_id"] = FORTOLKNING
    pkg["profiles"] = [p for p in pkg["profiles"] if p["profile_id"] != SKRIVER]
    profil = _profil()
    profil["profile_sha256"] = "e" * 64
    fejl = _kode(lambda: _byg(pkg, profil, preview))
    assert fejl.kode == "MANIFEST_FORAELDEDE_AFGOERELSER"
    assert fejl.foraeldede == []
    assert fejl.profilafvigelser == [{"profile_id": SKRIVER, "pakke_profile_sha256": None,
                                      "aktuel_profile_sha256": "e" * 64}]


def test_skriverprofil_aendret_sha_stopper():
    preview = _preview()
    pkg = _pakke(preview)
    for a in pkg["afgoerelser"]:
        a["profile_id"] = FORTOLKNING  # ingen afgørelse bruger skriverprofilen, så kun profiltjekket kan fange det
    profil = _profil()
    profil["profile_sha256"] = "e" * 64
    fejl = _kode(lambda: _byg(pkg, profil, preview))
    assert fejl.kode == "MANIFEST_FORAELDEDE_AFGOERELSER"
    assert fejl.profilafvigelser == [{"profile_id": SKRIVER, "pakke_profile_sha256": "a" * 64,
                                      "aktuel_profile_sha256": "e" * 64}]


def test_ekstra_profil_kun_i_profilen_er_tilladt():
    """Review probe B: en ikke-skriverprofil, som pakken ikke nævner, er harmløs."""
    profil = _profil()
    profil["profiles"].append({"profile_id": "testslaegt-a-ekstra-v1", "profile_sha256": "f" * 64})
    assert _byg(profil=profil)["source"]["profile_id"] == SKRIVER


def test_inputraekkefoelge_giver_byte_ens_manifest(tmp_path):
    """Review Minor 1: manifestet er en ren funktion af indholdet, ikke af preview- og profilrækkefølgen."""
    preview = _preview()
    pkg = _pakke(preview)
    profil = _profil()
    profil["profiles"].append({"profile_id": "testslaegt-a-ekstra-v1", "profile_sha256": "f" * 64})
    omvendt_preview = copy.deepcopy(preview)
    omvendt_preview["elementer"].reverse()
    omvendt_profil = copy.deepcopy(profil)
    omvendt_profil["profiles"].reverse()
    a = _cli(tmp_path, "a.json", pkg, profil, preview)
    b = _cli(tmp_path, "b.json", pkg, omvendt_profil, omvendt_preview)
    assert a == b


def test_ukendt_klasse():
    preview = _preview()
    pkg = _pakke(preview)
    preview["elementer"][0]["dependency_class"] = "ukendt_klasse"
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_KLASSE_UKENDT"


def test_ukendt_klasse_ogsaa_naar_valget_er_nej():
    preview = _preview()
    pkg = _pakke(preview, {"testslaegt-a:post-3": "nej"})
    preview["elementer"][2]["dependency_class"] = "ukendt_klasse"
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_KLASSE_UKENDT"


def test_element_uden_afgoerelse_stopper():
    preview = _preview()
    pkg = _pakke(preview)
    pkg["afgoerelser"] = pkg["afgoerelser"][:-1]
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_ELEMENT_UAFGJORT"


def test_nej_springes_over():
    preview = _preview()
    m = _byg(_pakke(preview, {"testslaegt-a:post-2": "nej", "testslaegt-a:post-4": "nej"}), None, preview)
    assert [o["element_id"] for o in m["operations"]] == ["source-evidence:testslaegt-a:post-1",
                                                          "person-create:testslaegt-a:post-3"]
    assert m["expected_counts"] == {"source_evidence": 1, "person_creates": 1, "canonical_delta": 0}


def test_ukendt_valg_stopper():
    preview = _preview()
    pkg = _pakke(preview, {"testslaegt-a:post-1": "maaske"})
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_VALG_UKENDT"


@pytest.mark.parametrize("noegle", [
    {"record_key": "testslaegt-a:post-1", "navn": "Opdigtet"},
    {"praedikat": "foedt"},
    {},
])
def test_preview_noegle_ugyldig(noegle):
    preview = _preview()
    pkg = _pakke(_preview())
    preview["elementer"][0]["noegle"] = noegle
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_NOEGLE_UGYLDIG"


def test_preview_dublet():
    preview = _preview()
    pkg = _pakke(_preview())
    preview["elementer"].append(copy.deepcopy(preview["elementer"][0]))
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_PREVIEW_DUBLET"


@pytest.mark.parametrize("klasse,felt,vaerdi", [
    ("source_evidence", "rendition_content_sha256", "A" * 64),
    ("source_evidence", "source_span", {"char_from": 5, "char_to": 5}),
    ("source_evidence", "page_evidence", {"page_from": 0, "page_to": 1}),
    ("source_evidence", "verbatim_text", ""),
    ("source_evidence", "ekstra", "x"),
    ("person_create", "name", "  "),
    ("person_create", "placement_role", "anden"),
    ("person_create", "narrative", {"text": ""}),
    ("person_create", "category", "person"),
    ("person_create", "source_record_key", "testslaegt-a:post-99"),
])
def test_grundlag_ugyldigt(klasse, felt, vaerdi):
    preview = _preview()
    element = next(e for e in preview["elementer"] if e["dependency_class"] == klasse)
    element["grundlag"][felt] = vaerdi
    pkg = _pakke(preview)  # afgørelsen dækker det ugyldige grundlag, så fejlen kommer fra payloadbyggeren
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


def test_placering_skal_vaere_uuid():
    preview = _preview()
    preview["elementer"][2]["database"]["source_record_placement_id"] = "42"
    pkg = _pakke(preview)
    assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


@pytest.mark.parametrize("import_id", ["", "ikke-en-uuid", IMPORT_ID.upper()])
def test_import_id_skal_vaere_uuid(import_id):
    preview = _preview()
    with pytest.raises(bim.ManifestFejl) as e:
        bim.build_manifest(_pakke(preview), _profil(), preview, import_id=import_id)
    assert e.value.kode == "MANIFEST_IMPORT_ID_UGYLDIG"


@pytest.mark.parametrize("aendring", [
    lambda p: p.update(source_id=0),
    lambda p: p.update(source_id=True),
    lambda p: p.update(profile_sha256="A" * 64),
    lambda p: p.update(ekstra=1),
    lambda p: p["profiles"].append({"profile_id": SKRIVER, "profile_sha256": "a" * 64}),
])
def test_profil_ugyldig(aendring):
    profil = _profil()
    aendring(profil)
    assert _kode(lambda: _byg(profil=profil)).kode == "MANIFEST_PROFIL_UGYLDIG"


def test_source_id_graense():
    """Codex MELLEM2: R kræver et integer (højst 2^31-1); byggeren afviser derfor større source_id selv."""
    profil = _profil()
    profil["source_id"] = 2147483647
    m = _byg(profil=profil)
    assert m["source"]["id"] == 2147483647
    assert {o["source_id"] for o in m["operations"] if o["dependency_class"] == "person_create"} == {2147483647}
    profil["source_id"] = 2147483648
    fejl = _kode(lambda: _byg(profil=profil))
    assert fejl.kode == "MANIFEST_PROFIL_UGYLDIG"
    assert "2147483647" in str(fejl)


def test_cli_naegter_at_overskrive(tmp_path):
    preview = _preview()
    _cli(tmp_path, "m.json", _pakke(preview), _profil(), preview)
    with pytest.raises(bim.ManifestFejl) as e:
        _cli(tmp_path, "m.json", _pakke(preview), _profil(), preview)
    assert e.value.kode == "MANIFEST_UD_FINDES"


def test_cli_som_script(tmp_path):
    """Scriptet kører selvstændigt; en forældelse giver exit 2, kortene på stderr og ingen uddatafil."""
    preview = _preview()
    pkg = _pakke(preview)
    for fil, data in (("pakke.json", pkg), ("profil.json", _profil()), ("preview.json", preview)):
        _skriv(tmp_path / fil, data)
    argv = [sys.executable, str(HER / "build_import_manifest.py"), "--pakke", str(tmp_path / "pakke.json"),
            "--profil", str(tmp_path / "profil.json"), "--database-preview", str(tmp_path / "preview.json"),
            "--import-id", IMPORT_ID, "--ud"]
    ok = subprocess.run([*argv, str(tmp_path / "ok.json")], capture_output=True, text=True)
    assert ok.returncode == 0, ok.stderr
    assert (tmp_path / "ok.json").read_bytes() == _cli(tmp_path, "inproc.json", pkg, _profil(), preview)
    preview["elementer"][3]["grundlag"]["name"] = "Opdigtet Andetnavn"
    _skriv(tmp_path / "preview.json", preview)
    stop = subprocess.run([*argv, str(tmp_path / "stop.json")], capture_output=True, text=True)
    assert stop.returncode == 2
    kort = json.loads(stop.stderr)
    assert kort["fejl"] == "MANIFEST_FORAELDEDE_AFGOERELSER"
    assert [k["noegle"]["record_key"] for k in kort["foraeldede"]] == ["testslaegt-a:post-4"]
    assert "Andetnavn" not in stop.stderr
    assert not (tmp_path / "stop.json").exists()


# --- tværsprogsfixturen (Codex HØJ1) -------------------------------------------------------------------------------
#
# tests/testthat/test-apply-reimport.R genberegner manifest_content_sha256 i R og kræver Pythons værdi. Fixturerne er
# CLI'ens uddata for opdigtede input med æøå, citationstegn, backslash, linjeskift, tab, et heltal over 2^31-1 (R læser
# det som double) og, i den tomme variant, operations = []. Testen her kræver, at de committede filer er byte-ens med
# det, CLI'en bygger nu; så kan hverken R-siden eller Python-siden drive uden at én af dem går rød.

TVAERSPROG_FIXTURE = HER.parents[3] / "tests" / "testthat" / "fixtures" / "import-manifest-python.json"
TVAERSPROG_FIXTURE_TOM = HER.parents[3] / "tests" / "testthat" / "fixtures" / "import-manifest-python-tom.json"


def tvaersprog_input(tom=False):
    """(pakke, profil, preview) for tværsprogsfixturen; alt opdigtet."""
    preview = _preview()
    for e in preview["elementer"]:
        g = e["grundlag"]
        g["verbatim_text"] = g["verbatim_text"] + " – æøå ÆØÅ \"citat\" \\ </x\n\tny linje"
        if e["dependency_class"] == "person_create":
            g["name"] = "Opdigtet Østergård-Åkjær"
            g["narrative"] = {"text": "Opdigtet \"Østergård\" \\ boede på Ærø.\nAnden linje."}
    preview["elementer"][0]["grundlag"]["source_span"] = {"char_from": 2147483000, "char_to": 3000000000}
    profil = _profil()
    profil["source_id"] = 2147483647
    valg = {e["noegle"]["record_key"]: "nej" for e in preview["elementer"]} if tom else None
    return _pakke(preview, valg), profil, preview


def byg_tvaersprog_fixture(mappe, tom=False):
    """CLI'ens bytes for tværsprogsfixturen (bruges også til at genskabe de committede filer)."""
    pkg, profil, preview = tvaersprog_input(tom)
    return _cli(Path(mappe), "tom.json" if tom else "fuld.json", pkg, profil, preview)


@pytest.mark.parametrize("tom,fil", [(False, TVAERSPROG_FIXTURE), (True, TVAERSPROG_FIXTURE_TOM)])
def test_tvaersprogsfixturen_er_cli_ens_uddata(tmp_path, tom, fil):
    bygget = byg_tvaersprog_fixture(tmp_path, tom)
    assert fil.read_bytes() == bygget
    m = json.loads(bygget)
    assert (m["operations"] == []) is tom
    if not tom:
        assert m["operations"][0]["source_span"]["char_to"] > 2**31 - 1
        assert "æøå" in bygget.decode("utf-8")


# --- ingen udgave- eller slægtsliteraler -------------------------------------------------------------------------

def test_ingen_literaler():
    kilde = (HER / "build_import_manifest.py").read_text(encoding="utf-8")
    for moenster in (r"1939", r"2018", r"(?i)reventlow", r"record-", r"source_id\s*=\s*\d"):
        assert not re.search(moenster, kilde), moenster

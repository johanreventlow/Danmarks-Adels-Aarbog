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
import build_source_evidence_manifest as sem  # noqa: E402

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

STRUKTURPROFILER = sorted((HER.parent / "references" / "reimport-profiles").glob("ny-slaegt-struktur-*-v1.json"))


def _navne_fra_strukturprofilerne():
    """Slægtsnavnene står i strukturprofilerne (data); testen læser dem derfra i stedet for at gentage dem."""
    navne = set()
    for fil in STRUKTURPROFILER:
        s = json.loads(fil.read_text(encoding="utf-8"))["struktur"]
        navne |= {s["slaegt"]["slug"], s["slaegt"]["navn"], s["slaegt"]["sorteringsnavn"],
                  s["rod"]["navn"], s["rod"]["slaegtsnavn"]}
    return {n for n in navne if n}


def test_ingen_literaler():
    kilde = (HER / "build_import_manifest.py").read_text(encoding="utf-8")
    for moenster in (r"1939", r"2018", r"(?i)reventlow", r"record-", r"source_id\s*=\s*\d"):
        assert not re.search(moenster, kilde), moenster


def test_ingen_literaler_udvidet_til_slaegtsnavne_og_kaedens_scripts():
    """7b L1a Task 11: slægts- og udgavenavne står aldrig i funktioner, scripts eller CI-jobs. Strukturprofilerne er
    kilden til navnene (data); koden, driveren og de nye profilers loader må ikke gentage dem."""
    assert STRUKTURPROFILER, "ingen strukturprofiler fundet"
    navne = _navne_fra_strukturprofilerne()
    assert navne, "strukturprofilerne har ingen navne"
    nye_filer = [HER / "build_import_manifest.py", HER / "run_import_chain.py",
                 HER.parents[3] / "tools" / "afgoerelsespakke" / "afgoerelsespakke.py",
                 HER / "apply_reimport_helpers.R", HER / "apply_reimport.R"]  # fund 8: runnerens gatewaygrene
    aeldre_filer = [HER / "reimport_profile.py", HER / "build_clause_evidence_manifest.py"]  # kommentarer nævner udgaver
    for fil in nye_filer + aeldre_filer:
        tekst = fil.read_text(encoding="utf-8")
        for navn in navne:
            assert re.search(re.escape(navn), tekst, re.I) is None, (fil.name, "slægtsnavn")
        assert not re.search(r"(?i)reventlow", tekst), (fil.name, "reventlow")
    for fil in nye_filer:
        tekst = fil.read_text(encoding="utf-8")
        for moenster in (r"(?<![\d.])1939(?![\d.])", r"(?<![\d.])2018-20"):
            assert not re.search(moenster, tekst), (fil.name, moenster)
    ci = (HER.parents[3] / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
    for navn in navne:
        assert re.search(re.escape(navn), ci, re.I) is None, "slægtsnavn i CI"


# --- 7b L1a Task 11: klasserne structure_create, clause_evidence, record_persona_create, header_evidence og ----------
# --- record_placement (designvalg 11-12) -------------------------------------------------------------------------------
#
# Payloadkontrakterne er udledt af writerne i schema.sql (sektionen 7B L1A og clause_write_prepare/clause_write_set).
# Hver nøgle står med kilden til dens krav. Elementerne er opdigtede; slægten hedder testslaegt-a.

SLAEGT = "testslaegt-a"
NYE_KLASSER = ("structure_create", "clause_evidence", "record_persona_create", "header_evidence", "record_placement")
TEST_REGEL = "testregel-v1"
PRAEFIKSER = {  # tabellen i planens operationsregister; præfikset kræves af validate_reimport_authorization_payload
    "structure_create": "structure-create:", "clause_evidence": "clause-evidence:",
    "record_persona_create": "record-persona-create:", "header_evidence": "header-evidence:",
    "record_placement": "record-placement:", "source_evidence": "source-evidence:", "person_create": "person-create:",
}


def _s(tekst):
    return hashlib.sha256(tekst.encode("utf-8")).hexdigest()


def _struktur_grundlag(slug=SLAEGT):
    return {
        "slaegt": {"navn": "Testslaegt-a", "sorteringsnavn": "testslaegt-a", "slug": slug},
        "rod": {"navn": "Testslaegt-a", "slaegtsnavn": "Testslaegt-a"},
        "linjer": [
            {"kode": "I", "navn": "testslaegt-a linje I", "canonical_label": "testslaegt-a I", "sort_order": 1},
            {"kode": "II", "navn": "testslaegt-a linje II", "canonical_label": "testslaegt-a II", "sort_order": 2},
        ],
        "skema": {"kind": "stamtavle", "label": "testslaegt-a stamtavle"},
    }


def _struktur_element(slug=SLAEGT, source_id=77):
    return {"noegle": {"source_id": source_id, "slug_sha256": _s(slug)}, "dependency_class": "structure_create",
            "grundlag": _struktur_grundlag(slug)}


def _klausul(ordinal, cf, ct, klasse="record_text"):
    return {"ordinal": ordinal, "char_from": cf, "char_to": ct, "rendition_char_from": 100 + cf,
            "rendition_char_to": 100 + ct, "classification": klasse, "flags": [], "verbatim_sha256": _s(f"k{ordinal}")}


def _klausul_grundlag(n):
    return {
        "source_record_key": f"testslaegt-a:post-{n}", "rendition_content_sha256": "5" * 64,
        "rendition_projection_sha256": "6" * 64, "parent_verbatim_sha256": "7" * 64,
        "clause_rules_version": "testregler-v1", "segmenter_version": "testsegmenter-v1", "ledger_sha256": "8" * 64,
        "gap_charset": [" "], "clauses": [_klausul(1, 0, 10), _klausul(2, 11, 30, "structural_header")],
    }


def _klausul_element(n):
    return {"noegle": {"record_key": f"testslaegt-a:post-{n}", "klasse": "clause_evidence"}, "art": "gennemsyn",
            "dependency_class": "clause_evidence", "grundlag": _klausul_grundlag(n)}


def _persona_element(n):
    return {"noegle": {"record_key": f"testslaegt-a:post-{n}", "klasse": "record_persona_create"}, "art": "gennemsyn",
            "dependency_class": "record_persona_create",
            "grundlag": {"source_record_key": f"testslaegt-a:post-{n}", "mention_text_sha256": _s(f"tekst{n}")},
            "database": {"mention_id": f"00000000-0000-4000-8000-00000000010{n}"}}


def _overskrift(char_from=120, kind="header_linje", tekst="Testlinje I"):
    return {"kind": kind, "element_id": f"header:{char_from}", "char_from": char_from, "char_to": char_from + len(tekst),
            "page_from": 1, "page_to": 1, "verbatim_text": tekst, "verbatim_sha256": _s(tekst)}


def _header_element(char_from=120):
    return {"noegle": {"rule_version": TEST_REGEL, "char_from": char_from}, "dependency_class": "header_evidence",
            "grundlag": {"run_key": TEST_REGEL, "rendition_content_sha256": "5" * 64, "header": _overskrift(char_from)}}


def _placering_grundlag(n):
    return {
        "source_record_key": f"testslaegt-a:post-{n}", "slaegt_slug": SLAEGT, "entry_code": "I", "printed_number": str(n),
        "generation_local": 1, "generation_global": None, "generation_label_raw": "Første", "kuld_label": None,
        "section_path": ["header:120"], "header_run_key": TEST_REGEL, "header_char_from": 120,
    }


def _placering_element(n):
    return {"noegle": {"record_key": f"testslaegt-a:post-{n}", "klasse": "record_placement"}, "art": "gennemsyn",
            "dependency_class": "record_placement", "grundlag": _placering_grundlag(n)}


def _l1a_elementer(klasse):
    return {"structure_create": lambda: [_struktur_element()],
            "clause_evidence": lambda: [_klausul_element(1), _klausul_element(2)],
            "record_persona_create": lambda: [_persona_element(1), _persona_element(2)],
            "header_evidence": lambda: [_header_element(120), _header_element(240)],
            "record_placement": lambda: [_placering_element(1), _placering_element(2)]}[klasse]()


def _l1a_profil(klasse, source_id=77):
    return {"source_id": source_id, "profile_id": f"testslaegt-a-{klasse}-v1",
            "profile_sha256": _s(f"profil-{klasse}"), "klasser": [klasse]}


def _l1a_pakke(elementer, profiler):
    """En pakke med en afgørelse pr. element, der kræver en (art findes); profilerne står i pakken."""
    afg = []
    for e in elementer:
        if "art" not in e:
            continue
        afg.append({"noegle": e["noegle"], "art": e["art"], "valg": "ok", "input_sha256": ap.input_sha256(e["art"], e["grundlag"]),
                    "profile_id": next(p["profile_id"] for p in profiler if e["dependency_class"] in p["klasser"]),
                    "begrundelse": "opdigtet begrundelse"})
    return {"schema_version": ap.SCHEMA_VERSION, "import_key": "testimport-a",
            "profiles": [{"profile_id": p["profile_id"], "profile_sha256": p["profile_sha256"]} for p in profiler],
            "runner_output": [], "afgoerelser": afg}


def _l1a_byg(klasse, elementer=None):
    elementer = elementer if elementer is not None else _l1a_elementer(klasse)
    profil = _l1a_profil(klasse)
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    return bim.build_manifest(_l1a_pakke(elementer, [profil]), profil, preview, import_id=IMPORT_ID)


def _l1a_ops(klasse):
    m = _l1a_byg(klasse)
    assert m["operations"] and {o["dependency_class"] for o in m["operations"]} == {klasse}
    return m, m["operations"]


# Payload-kontrakterne: de stier writeren kræver (lukket nøglesæt), med kilden pr. nøgle. Runnerfelterne (OPERATION_NOEGLER)
# fjernes af runneren, og resten er payloaden.

STRUCTURE_CREATE_KONTRAKT = {
    # schema.sql private.write_structure_create, STRUCTURE_PAYLOAD_INVALID: payloadens nøgler er præcis linjer, rod, skema,
    # slaegt (ingen source_id: skemaets kilde er batchens, Codex M2).
    "slaegt.navn", "slaegt.sorteringsnavn",  # slægtens nøgler er præcis navn, slug, sorteringsnavn, alle ikke-tomme tekster
    "slaegt.slug",                           # slug ~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'; elementnøglen er structure-create:<sha256 af slug>
    "rod.navn", "rod.slaegtsnavn",           # rodens nøgler er præcis navn, slaegtsnavn (lineage.slaegtsnavn, uden partikel)
    "skema.kind", "skema.label",             # skemaets nøgler er præcis kind, label; kind = 'stamtavle'
    "linjer",                                # array af {canonical_label, kode, navn, sort_order}; kode og sort_order er entydige
}
CLAUSE_EVIDENCE_KONTRAKT = {
    # schema.sql private.clause_write_prepare, p_operation='clause_evidence': v_keys (ni nøgler, lukket) og
    # REIMPORT_WRITER_CLAUSE_EVIDENCE_INVALID.
    "source_record_key",            # element-id = clause-evidence:<source_record_key>; recorden findes (CLAUSE_EVIDENCE_RECORD_MISSING)
    "rendition_content_sha256",     # ~ '^[0-9a-f]{64}$'; helpostens rendition (REIMPORT_WRITER_RENDITION_DRIFT)
    "rendition_projection_sha256",  # ~ '^[0-9a-f]{64}$'
    "parent_verbatim_sha256",       # ~ '^[0-9a-f]{64}$'; = sha256 af helpostens gældende tekst (CLAUSE_EVIDENCE_PARENT_TEXT_DRIFT)
    "ledger_sha256",                # ~ '^[0-9a-f]{64}$'
    "clause_rules_version", "segmenter_version",  # ikke-tomme tekster
    "gap_charset",                  # ikke-tomt array (clause_write_set: tegnene mellem klausulerne)
    "clauses",                      # ikke-tomt array; hver klausul har præcis de otte nøgler i CLAUSE_KONTRAKT
}
CLAUSE_KONTRAKT = {
    # schema.sql private.clause_write_set: lukket nøglesæt pr. klausul
    "ordinal", "char_from", "char_to", "rendition_char_from", "rendition_char_to", "classification", "flags", "verbatim_sha256",
}
RECORD_PERSONA_CREATE_KONTRAKT = {
    # schema.sql private.write_record_persona_create, RECORD_PERSONA_CREATE_PAYLOAD_INVALID: præcis tre tekstnøgler.
    "source_record_key",     # element-id = record-persona-create:<source_record_key>; persona-nøglen = profilens prefix || nøglen
    "mention_id",            # uuid, helpostens ene mention (RECORD_PERSONA_MENTION_DRIFT); databasegenereret i S1 (preview.database)
    "mention_text_sha256",   # ~ '^[0-9a-f]{64}$'; = sha256 af mentionens tekst
}
HEADER_EVIDENCE_KONTRAKT = {
    # schema.sql private.write_header_evidence_import, HEADER_EVIDENCE_PAYLOAD_INVALID: nøglerne er præcis header,
    # rendition_content_sha256, run_key; header har præcis de otte nøgler nedenfor.
    "run_key",                    # ikke-tom tekst; element-id = header-evidence:<run_key>:<header.char_from>
    "rendition_content_sha256",   # ~ '^[0-9a-f]{64}$'; renditionen findes (HEADER_EVIDENCE_RENDITION_MISSING)
    "header.kind",                # write_header_evidence: header_linje|header_slaegtled|header_kuld|header_aegteskab
    "header.element_id",          # write_header_evidence: = 'header:'||char_from
    "header.char_from", "header.char_to", "header.page_from", "header.page_to",  # tal ~ '^[0-9]{1,9}$'
    "header.verbatim_text",       # write_header_evidence: ikke tom
    "header.verbatim_sha256",     # write_header_evidence: = sha256 af verbatim_text
}
RECORD_PLACEMENT_KONTRAKT = {
    # schema.sql private.record_placement_plan, RECORD_PLACEMENT_PAYLOAD_INVALID: præcis elleve nøgler (også nulværdier).
    "source_record_key", "slaegt_slug", "entry_code", "header_run_key",  # ikke-tomme tekster
    "printed_number", "generation_label_raw", "kuld_label",              # tekst eller null
    "generation_local", "generation_global",                             # tal ~ '^[0-9]{1,9}$' eller null
    "header_char_from",                                                  # tal ~ '^[0-9]{1,9}$'
    "section_path",                                                      # array af tekster
}
KONTRAKTER = {
    "structure_create": STRUCTURE_CREATE_KONTRAKT, "clause_evidence": CLAUSE_EVIDENCE_KONTRAKT,
    "record_persona_create": RECORD_PERSONA_CREATE_KONTRAKT, "header_evidence": HEADER_EVIDENCE_KONTRAKT,
    "record_placement": RECORD_PLACEMENT_KONTRAKT,
}


@pytest.mark.parametrize("klasse", NYE_KLASSER)
def test_payload_kontrakt_pr_ny_klasse(klasse):
    """Som L0's test_payload_kontrakt: præcis writerens nøglesæt, element-id med klassens præfiks, ingen runnerfelter."""
    m, ops = _l1a_ops(klasse)
    for o in ops:
        p = _payload(o)
        assert _stier(p) == KONTRAKTER[klasse], klasse
        assert set(o) - set(p) == OPERATION_NOEGLER
        assert "element_key" not in p
        assert o["element_id"].startswith(PRAEFIKSER[klasse])
    assert m["expected_counts"] == {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0, klasse: len(ops)}
    assert m["source"]["profile_id"] == f"testslaegt-a-{klasse}-v1"


def test_payload_kontrakt_structure_create_detaljer():
    _, (o,) = _l1a_ops("structure_create")
    p = _payload(o)
    assert o["element_id"] == "structure-create:" + _s(SLAEGT)
    assert "source_id" not in p and "source_id" not in p["skema"]
    assert [sorted(l) for l in p["linjer"]] == [["canonical_label", "kode", "navn", "sort_order"]] * 2
    assert all(type(l["sort_order"]) is int for l in p["linjer"])
    assert p["skema"]["kind"] == "stamtavle"


def test_payload_kontrakt_clause_evidence_detaljer():
    _, ops = _l1a_ops("clause_evidence")
    for o in ops:
        p = _payload(o)
        assert o["element_id"] == "clause-evidence:" + p["source_record_key"]
        assert [sorted(c) for c in p["clauses"]] == [sorted(CLAUSE_KONTRAKT)] * 2
        assert [c["ordinal"] for c in p["clauses"]] == [1, 2]
        assert all(HEX_RE.fullmatch(p[k]) for k in ("rendition_content_sha256", "rendition_projection_sha256",
                                                    "parent_verbatim_sha256", "ledger_sha256"))
        assert all(type(c[k]) is int for c in p["clauses"] for k in ("char_from", "char_to", "rendition_char_from",
                                                                      "rendition_char_to", "ordinal"))


def test_payload_kontrakt_record_persona_create_detaljer():
    _, ops = _l1a_ops("record_persona_create")
    for o in ops:
        p = _payload(o)
        assert o["element_id"] == "record-persona-create:" + p["source_record_key"]
        assert UUID_RE.fullmatch(p["mention_id"]) and HEX_RE.fullmatch(p["mention_text_sha256"])
    # mention_id er databasegenereret: den hører til previewets database, ikke til grundlaget, så den ikke forælder
    # afgørelsen fra kopi til prod.
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": _l1a_elementer("record_persona_create")}
    pkg = _l1a_pakke(preview["elementer"], [_l1a_profil("record_persona_create")])
    andet = copy.deepcopy(preview)
    andet["elementer"][0]["database"]["mention_id"] = "00000000-0000-4000-8000-0000000001aa"
    m = bim.build_manifest(pkg, _l1a_profil("record_persona_create"), andet, import_id=IMPORT_ID)
    assert m["operations"][0]["mention_id"] == "00000000-0000-4000-8000-0000000001aa"


def test_payload_kontrakt_header_evidence_detaljer():
    _, ops = _l1a_ops("header_evidence")
    for o in ops:
        p = _payload(o)
        h = p["header"]
        assert o["element_id"] == f"header-evidence:{p['run_key']}:{h['char_from']}"
        assert h["element_id"] == f"header:{h['char_from']}"
        assert h["kind"] in ("header_linje", "header_slaegtled", "header_kuld", "header_aegteskab")
        assert h["verbatim_sha256"] == _s(h["verbatim_text"])
        assert "parsed" not in h


def test_payload_kontrakt_record_placement_detaljer():
    _, ops = _l1a_ops("record_placement")
    for o in ops:
        p = _payload(o)
        assert o["element_id"] == "record-placement:" + p["source_record_key"]
        assert len(p) == 11
        assert p["generation_global"] is None and p["kuld_label"] is None  # nulværdierne skal med
        assert type(p["header_char_from"]) is int and type(p["generation_local"]) is int
        assert all(isinstance(x, str) for x in p["section_path"])


# --- nøglekontrakten pr. klasse (designvalg 12) ------------------------------------------------------------------------

def test_noeglekontrakt_pr_klasse():
    k = bim.NOEGLEKONTRAKT
    assert set(k) == set(NYE_KLASSER) | {"source_evidence", "person_create"} | set(bim.L1B_KLASSER) | set(bim.L1B_GODKENDELSE) \
        | set(bim.TILLAEG_KLASSER)
    for klasse, c in k.items():
        assert set(c) == {"kraever_afgoerelse", "noegle_felter"}, klasse
        assert isinstance(c["kraever_afgoerelse"], bool) and c["noegle_felter"], klasse
        assert set(bim.PAYLOAD_BYGGERE) >= {klasse}
    assert {klasse for klasse, c in k.items() if not c["kraever_afgoerelse"]} == (
        {"structure_create", "header_evidence"} | set(bim.L1B_KLASSER) | set(bim.L1B_GODKENDELSE)
        | set(bim.TILLAEG_KLASSER))
    # Afgørelsesklasser nøgles på pakkens felter; deterministiske klasser på navnefri nøglefelter.
    # L0's to klasser beholder nøglen uden klassefelt (golden); de nye afgørelsesklasser bærer `klasse`, så to klasser
    # på samme post ikke får samme pakkenøgle.
    for klasse in ("source_evidence", "person_create"):
        assert k[klasse]["kraever_afgoerelse"] is True and k[klasse]["noegle_felter"] == ("record_key",)
    for klasse in ("clause_evidence", "record_persona_create", "record_placement"):
        assert k[klasse]["kraever_afgoerelse"] is True and k[klasse]["noegle_felter"] == ("klasse", "record_key")
    assert k["structure_create"]["noegle_felter"] == ("slug_sha256", "source_id")
    assert k["header_evidence"]["noegle_felter"] == ("char_from", "rule_version")
    for klasse, praefiks in PRAEFIKSER.items():
        assert bim.element_praefiks(klasse) == praefiks


@pytest.mark.parametrize("klasse", ["clause_evidence", "record_persona_create", "record_placement"])
def test_afgoerelsesklasse_element_key_er_pakkens_noegle(klasse):
    _, ops = _l1a_ops(klasse)
    for o in ops:
        noegle = json.loads(o["element_key"])["noegle"]
        assert noegle == {"record_key": o["element_id"].split(":", 1)[1], "klasse": klasse}
        assert o["element_key"] == ap.afgoerelse_noegle_tekst("gennemsyn", noegle)
        assert "Testnavn" not in o["element_key"]


def test_deterministisk_klasse_element_key_er_klasse_og_sha_uden_navne():
    _, (s,) = _l1a_ops("structure_create")
    assert s["element_key"] == ap.deterministisk_noegle_tekst("structure_create",
                                                               {"slug_sha256": _s(SLAEGT), "source_id": 77})
    assert re.fullmatch(r"structure_create:[0-9a-f]{64}", s["element_key"])
    assert SLAEGT not in s["element_key"] and "Testslaegt" not in s["element_key"]
    _, hs = _l1a_ops("header_evidence")
    assert [h["element_key"] for h in hs] == sorted(
        ap.deterministisk_noegle_tekst("header_evidence", {"rule_version": TEST_REGEL, "char_from": c}) for c in (120, 240))
    assert all(re.fullmatch(r"header_evidence:[0-9a-f]{64}", h["element_key"]) and TEST_REGEL not in h["element_key"]
               for h in hs)


def test_deterministisk_klasse_med_afgoerelse_i_pakken_afvises():
    """Designvalg 12: en deterministisk klasse uden afgørelse må ikke have en afgørelse i pakken."""
    elementer = _l1a_elementer("structure_create")
    profil = _l1a_profil("structure_create")
    pkg = _l1a_pakke(elementer, [profil])
    nt = ap.deterministisk_noegle_tekst("structure_create", elementer[0]["noegle"])
    pkg["afgoerelser"].append({"noegle": {"record_key": nt}, "art": "gennemsyn", "valg": "ok", "input_sha256": "a" * 64,
                               "profile_id": profil["profile_id"], "begrundelse": "må ikke findes"})
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    with pytest.raises(ap.PakkeFejl) as e:
        bim.build_manifest(pkg, profil, preview, import_id=IMPORT_ID)
    assert e.value.kode == "PAKKE_AFGOERELSE_FOR_DETERMINISTISK"


def test_deterministisk_element_har_ingen_art_og_afgoerelseselement_kraever_en():
    for klasse in ("structure_create", "header_evidence"):
        elementer = _l1a_elementer(klasse)
        pkg = _l1a_pakke(elementer, [_l1a_profil(klasse)])
        elementer[0]["art"] = "gennemsyn"
        preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
        fejl = _kode(lambda: bim.build_manifest(pkg, _l1a_profil(klasse), preview, import_id=IMPORT_ID))
        assert fejl.kode == "MANIFEST_PREVIEW_UGYLDIG"
    for klasse in ("clause_evidence", "record_persona_create", "record_placement"):
        elementer = _l1a_elementer(klasse)
        pkg = _l1a_pakke(elementer, [_l1a_profil(klasse)])
        del elementer[0]["art"]
        preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
        fejl = _kode(lambda: bim.build_manifest(pkg, _l1a_profil(klasse), preview, import_id=IMPORT_ID))
        assert fejl.kode == "MANIFEST_PREVIEW_UGYLDIG"


def test_deterministisk_noegle_skal_svare_til_grundlaget():
    e = _struktur_element()
    e["noegle"]["slug_sha256"] = _s("et-andet-navn")
    assert _kode(lambda: _l1a_byg("structure_create", [e])).kode == "MANIFEST_NOEGLE_UGYLDIG"
    e = _struktur_element(source_id=78)  # nøglens kilde afviger fra profilens
    assert _kode(lambda: _l1a_byg("structure_create", [e])).kode == "MANIFEST_NOEGLE_UGYLDIG"
    h = _header_element()
    h["noegle"]["char_from"] = 121
    assert _kode(lambda: _l1a_byg("header_evidence", [h])).kode == "MANIFEST_NOEGLE_UGYLDIG"
    h = _header_element()
    h["noegle"]["rule_version"] = "andet-v1"
    assert _kode(lambda: _l1a_byg("header_evidence", [h])).kode == "MANIFEST_NOEGLE_UGYLDIG"


def test_deterministisk_nøgle_navnefri_i_hele_manifestet():
    """Ingen slug, intet navn og ingen bogtekst i element_key eller element_id for header; slug-sha er elementets id."""
    m = _l1a_byg("structure_create")
    for o in m["operations"]:
        assert SLAEGT not in o["element_key"]
    m = _l1a_byg("header_evidence")
    assert all("Testlinje" not in o["element_key"] for o in m["operations"])


@pytest.mark.parametrize("klasse,felt,vaerdi", [
    ("structure_create", "ekstra", "x"),
    ("structure_create", "skema", {"kind": "presensliste", "label": "x"}),
    ("structure_create", "skema", {"kind": "stamtavle", "label": "x", "source_id": 77}),
    ("structure_create", "slaegt", {"navn": "Testslaegt-a", "sorteringsnavn": "t", "slug": "Ugyldig Slug"}),
    ("structure_create", "slaegt", {"navn": " ", "sorteringsnavn": "t", "slug": SLAEGT}),
    ("structure_create", "rod", {"navn": "Testslaegt-a"}),
    ("structure_create", "linjer", []),
    ("structure_create", "linjer", [{"kode": "I", "navn": "n", "canonical_label": "c", "sort_order": "1"}]),
    ("structure_create", "linjer", [{"kode": "I", "navn": "n", "canonical_label": "c", "sort_order": 1},
                                    {"kode": "I", "navn": "m", "canonical_label": "d", "sort_order": 2}]),
    ("structure_create", "linjer", [{"kode": "I", "navn": "n", "canonical_label": "c", "sort_order": 1},
                                    {"kode": "II", "navn": "m", "canonical_label": "d", "sort_order": 1}]),
    ("structure_create", "linjer", [{"kode": " I", "navn": "n", "canonical_label": "c", "sort_order": 1}]),
    ("clause_evidence", "ekstra", "x"),
    ("clause_evidence", "ledger_sha256", "A" * 64),
    ("clause_evidence", "gap_charset", []),
    ("clause_evidence", "clauses", []),
    ("clause_evidence", "clauses", [_klausul(2, 0, 10)]),
    ("clause_evidence", "clauses", [_klausul(1, 0, 10), _klausul(2, 5, 30)]),
    ("clause_evidence", "clauses", [_klausul(1, 0, 10, "layout")]),
    ("clause_evidence", "clauses", [{**_klausul(1, 0, 10), "verbatim_text": "bogtekst"}]),
    ("clause_evidence", "clauses", [{**_klausul(1, 0, 10), "flags": [""]}]),
    ("clause_evidence", "source_record_key", "testslaegt-a:post-99"),
    ("record_persona_create", "mention_text_sha256", "xyz"),
    ("record_persona_create", "ekstra", "x"),
    ("record_persona_create", "source_record_key", "testslaegt-a:post-99"),
    ("header_evidence", "run_key", ""),
    ("header_evidence", "header", {**_overskrift(), "parsed": {"x": 1}}),
    ("header_evidence", "header", {**_overskrift(), "kind": "header_ukendt"}),
    ("header_evidence", "header", {**_overskrift(), "element_id": "header:999"}),
    ("header_evidence", "header", {**_overskrift(), "verbatim_sha256": "0" * 64}),
    ("header_evidence", "header", {**_overskrift(), "char_from": -1, "element_id": "header:-1"}),
    ("header_evidence", "header", {**_overskrift(), "verbatim_text": ""}),
    ("record_placement", "section_path", "header:120"),
    ("record_placement", "generation_local", "1"),
    ("record_placement", "generation_local", -1),
    ("record_placement", "header_char_from", None),
    ("record_placement", "entry_code", ""),
    ("record_placement", "ekstra", "x"),
    ("record_placement", "source_record_key", "testslaegt-a:post-99"),
])
def test_grundlag_ugyldigt_for_ny_klasse(klasse, felt, vaerdi):
    elementer = _l1a_elementer(klasse)
    elementer[0]["grundlag"][felt] = vaerdi
    if klasse == "header_evidence" and felt == "header":
        elementer[0]["noegle"]["char_from"] = vaerdi["char_from"]
    fejl = _kode(lambda: _l1a_byg(klasse, elementer))
    assert fejl.kode in ("MANIFEST_GRUNDLAG_UGYLDIG", "MANIFEST_NOEGLE_UGYLDIG")


def test_grundlag_mangler_noegle_for_ny_klasse():
    for klasse in ("structure_create", "clause_evidence", "record_persona_create", "header_evidence", "record_placement"):
        elementer = _l1a_elementer(klasse)
        key = sorted(elementer[0]["grundlag"])[0]
        del elementer[0]["grundlag"][key]
        assert _kode(lambda: _l1a_byg(klasse, elementer)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


def test_persona_kraever_mention_i_databasen():
    elementer = _l1a_elementer("record_persona_create")
    del elementer[0]["database"]
    assert _kode(lambda: _l1a_byg("record_persona_create", elementer)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"
    elementer = _l1a_elementer("record_persona_create")
    elementer[0]["database"]["mention_id"] = "42"
    assert _kode(lambda: _l1a_byg("record_persona_create", elementer)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


def test_database_hos_klasser_uden_databasefelter_afvises():
    for klasse in ("structure_create", "clause_evidence", "header_evidence", "record_placement"):
        elementer = _l1a_elementer(klasse)
        elementer[0]["database"] = {"x": "y"}
        assert _kode(lambda: _l1a_byg(klasse, elementer)).kode in ("MANIFEST_GRUNDLAG_UGYLDIG", "MANIFEST_PREVIEW_UGYLDIG")


# --- ét manifest pr. profil (designvalg 11); flere profiler pr. klasse (rettelsesrunde 1, Critical 1 og fund 3) --------

def _kaedeprofil(klasse, n=1, *, profil_id=None, fordeling=None, source_id=77):
    """En kædeprofil (den form, `kaedeprofil` udleder af en profilfil): klasse, tælling og eventuel fordeling."""
    pid = profil_id or f"testslaegt-a-{klasse}-v1"
    p = {"source_id": source_id, "profile_id": pid, "profile_sha256": _s(f"profil-{pid}"), "klasser": [klasse],
         "expected_counts": {"person_creates": 0, "source_evidence": 0}}
    p["expected_counts"][bim.TAELLING[klasse]] = n
    if fordeling is not None:
        p["fordeling"] = fordeling
    return p


def _kaede_input():
    """Preview med seks klasser og én profil pr. klasse (S0, S1, S2, S2b, S4-header, S4-placement)."""
    elementer = [_struktur_element(), *_clause_og_kilde_elementer()]
    elementer += [_persona_element(1), _header_element(120), _placering_element(1)]
    klasser = ["structure_create", "source_evidence", "clause_evidence", "record_persona_create", "header_evidence",
               "record_placement"]
    profiler = [_kaedeprofil(k) for k in klasser]
    return elementer, profiler


def _clause_og_kilde_elementer():
    kilde = {"noegle": {"record_key": "testslaegt-a:post-1"}, "art": "gennemsyn", "dependency_class": "source_evidence",
             "grundlag": _kilde_grundlag(1)}
    return [kilde, _klausul_element(1)]


def _pakke_til(elementer, profiler, rute=None):
    """En pakke med en afgørelse pr. afgørelseselement under den profil, `rute` (record_key → profile_id) eller klassen
    peger på; alle profilerne står i pakken."""
    rute = rute or {}
    afg = []
    for e in elementer:
        if "art" not in e:
            continue
        pid = rute.get((e["dependency_class"], e["noegle"]["record_key"])) \
            or next(p["profile_id"] for p in profiler if e["dependency_class"] in p["klasser"])
        afg.append({"noegle": e["noegle"], "art": e["art"], "valg": "ok",
                    "input_sha256": ap.input_sha256(e["art"], e["grundlag"]), "profile_id": pid,
                    "begrundelse": "opdigtet begrundelse"})
    return {"schema_version": ap.SCHEMA_VERSION, "import_key": "testimport-a",
            "profiles": [{"profile_id": p["profile_id"], "profile_sha256": p["profile_sha256"]} for p in profiler],
            "runner_output": [], "afgoerelser": afg}


def _kaede_manifester(elementer=None, profiler=None, pkg=None, **kw):
    e, p = _kaede_input()
    elementer, profiler = elementer or e, profiler or p
    pkg = pkg or _pakke_til(elementer, profiler)
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    return pkg, bim.build_manifests(pkg, profiler, preview, import_id=IMPORT_ID, **kw)


def test_et_manifest_pr_profil():
    pkg, resultat = _kaede_manifester()
    assert [p["profile_id"] for p, _ in resultat] == [
        f"testslaegt-a-{k}-v1" for k in ("structure_create", "source_evidence", "clause_evidence", "record_persona_create",
                                         "header_evidence", "record_placement")]
    for profil, m in resultat:
        klasser = {o["dependency_class"] for o in m["operations"]}
        assert klasser == set(profil["klasser"])
        assert m["source"] == {"id": 77, "profile_id": profil["profile_id"], "profile_sha256": profil["profile_sha256"]}
        assert m["import"] == {"id": IMPORT_ID, "package_sha256": ap.package_sha256(pkg)}
    # Tællingen er basens tre plus højst én ny nøgle pr. manifest (R's validate_reimport_manifest afviser flere).
    for _, m in resultat[2:]:
        assert len(m["expected_counts"]) == 4
    # Hvert manifest er byte-ens med det, der bygges for sin profil alene.
    for profil, m in resultat:
        elementer = [e for e in _kaede_input()[0] if e["dependency_class"] in profil["klasser"]]
        alene = bim.build_manifest(pkg, profil, {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer},
                                   import_id=IMPORT_ID, kun_elementer=True)
        assert alene == m


def test_en_klasse_uden_profil_stopper():
    e, p = _kaede_input()
    p = [x for x in p if x["klasser"] != ["header_evidence"]]
    fejl = _kode(lambda: _kaede_manifester(e, p))
    assert fejl.kode == "MANIFEST_KLASSE_UDEN_PROFIL"


def test_to_profiler_i_samme_klasse_uden_entydig_fordeling_stopper():
    """Et element må aldrig kunne høre til to profiler: to profiler i samme klasse kræver hver sin fordelingsværdi på
    samme fordelingsfelt; ellers stopper bygningen, før et element fordeles."""
    e, p = _kaede_input()
    for ekstra, aendr in (
            ({"profile_id": "testslaegt-a-header-dublet-v1"}, None),                        # ingen fordeling
            ({"profile_id": "testslaegt-a-header-dublet-v1", "fordeling": {"rule_version": TEST_REGEL}},  # den ene uden
             None),
            ({"profile_id": "testslaegt-a-header-dublet-v1", "fordeling": {"rule_version": TEST_REGEL}},  # samme værdi
             {"rule_version": TEST_REGEL}),
            ({"profile_id": "testslaegt-a-header-dublet-v1", "fordeling": {"rule_version": "anden-v1"}},  # andet felt
             {"observation_kind": "person_post"}),
    ):
        profiler = [dict(x) for x in p]
        if aendr is not None:
            next(x for x in profiler if x["klasser"] == ["header_evidence"])["fordeling"] = aendr
        dublet = {**_kaedeprofil("header_evidence"), **ekstra}
        dublet["profile_sha256"] = _s(dublet["profile_id"])
        profiler.append(dublet)
        fejl = _kode(lambda: _kaede_manifester(e, profiler, _pakke_til(e, profiler)))
        assert fejl.kode == "MANIFEST_KLASSE_FLERE_PROFILER", ekstra


def test_en_ny_klasse_pr_profil():
    """R tillader kun basens tællinger plus én ny nøgle; en profil må derfor højst eje én ny klasse."""
    e, p = _kaede_input()
    p = [x for x in p if x["klasser"] not in (["header_evidence"], ["record_placement"])]
    p.append({**_kaedeprofil("header_evidence"), "klasser": ["header_evidence", "record_placement"]})
    fejl = _kode(lambda: _kaede_manifester(e, p, _pakke_til(e, p)))
    assert fejl.kode == "MANIFEST_EN_KLASSE_PR_PROFIL"


def test_element_uden_for_profilens_klasser_stopper():
    elementer = _l1a_elementer("clause_evidence")
    profil = {**_l1a_profil("clause_evidence"), "klasser": ["source_evidence"]}
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    fejl = _kode(lambda: bim.build_manifest(_l1a_pakke(elementer, [_l1a_profil("clause_evidence")]), profil, preview,
                                            import_id=IMPORT_ID))
    assert fejl.kode == "MANIFEST_KLASSE_UDEN_FOR_PROFIL"


def test_ny_klasse_kraever_deklareret_profilklasse():
    """Uden `klasser` gælder L0's to klasser; en ny klasse i en profil uden deklaration afvises (golden uændret)."""
    elementer = _l1a_elementer("clause_evidence")
    profil = {k: v for k, v in _l1a_profil("clause_evidence").items() if k != "klasser"}
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    pkg = _l1a_pakke(elementer, [_l1a_profil("clause_evidence")])
    assert _kode(lambda: bim.build_manifest(pkg, profil, preview, import_id=IMPORT_ID)).kode == "MANIFEST_KLASSE_UDEN_FOR_PROFIL"


def test_forkert_klasseliste_i_profil():
    for klasser in ([], "clause_evidence", ["ukendt_klasse"], ["clause_evidence", "clause_evidence"]):
        profil = {**_l1a_profil("clause_evidence"), "klasser": klasser}
        elementer = _l1a_elementer("clause_evidence")
        preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
        pkg = _l1a_pakke(elementer, [_l1a_profil("clause_evidence")])
        assert _kode(lambda: bim.build_manifest(pkg, profil, preview, import_id=IMPORT_ID)).kode == "MANIFEST_PROFIL_UGYLDIG"


def test_forældet_afgoerelse_stopper_hele_kaeden():
    """En ændret kildetekst forælder afgørelsen, også når den hører til en anden profils klasse end den, der bygges."""
    e, p = _kaede_input()
    pkg = _pakke_til(e, p)
    e[1]["grundlag"]["verbatim_text"] = "testslaegt-a ændret kildepost"
    fejl = _kode(lambda: _kaede_manifester(e, p, pkg))
    assert fejl.kode == "MANIFEST_FORAELDEDE_AFGOERELSER"


def test_manifester_er_deterministiske_og_uafhaengige_af_previewraekkefoelge():
    e, p = _kaede_input()
    pkg = _pakke_til(e, p)
    _, a = _kaede_manifester(e, p, pkg)
    blandet = list(e)
    random.Random(3).shuffle(blandet)
    assert blandet != e
    _, b = _kaede_manifester(blandet, p, pkg)
    assert [json.dumps(m, sort_keys=True) for _, m in a] == [json.dumps(m, sort_keys=True) for _, m in b]


def test_golden_manifest_uden_nye_klasser_er_uaendret_med_klasser_deklareret():
    """Deklarerer en L0-profil sine to klasser, er manifestet byte-ens med det uden deklaration (kun profilens hash)."""
    preview = _preview()
    pkg = _pakke(preview)
    uden = _byg(pkg, None, preview)
    profil = _profil()
    profil["klasser"] = ["source_evidence", "person_create"]
    med = bim.build_manifest(pkg, profil, preview, import_id=IMPORT_ID)
    assert uden["operations"] == med["operations"] and uden["expected_counts"] == med["expected_counts"]


# --- fordelingen på flere profiler i samme klasse ----------------------------------------------------------------------

def _kilde_element(n, kategori):
    g = _kilde_grundlag(n)
    if kategori is not None:
        g["category"] = kategori
    return {"noegle": {"record_key": f"testslaegt-a:post-{n}"}, "art": "gennemsyn",
            "dependency_class": "source_evidence", "grundlag": g}


def _to_slags_input():
    """Post 1 er en personpost, post 2 en slægtstekst: S1 og S2 har hver to profiler (designvalg 6)."""
    elementer = [_kilde_element(1, "person_post"), _kilde_element(2, "slaegt_tekst"),
                 _klausul_element(1), _klausul_element(2)]
    profiler = [
        _kaedeprofil("source_evidence", profil_id="se-person", fordeling={"observation_kind": "person_post"}),
        _kaedeprofil("source_evidence", profil_id="se-tekst", fordeling={"observation_kind": "slaegt_tekst"}),
        _kaedeprofil("clause_evidence", profil_id="ce-person", fordeling={"observation_kind": "person_post"}),
        _kaedeprofil("clause_evidence", profil_id="ce-tekst", fordeling={"observation_kind": "slaegt_tekst"}),
    ]
    rute = {("source_evidence", "testslaegt-a:post-1"): "se-person", ("source_evidence", "testslaegt-a:post-2"): "se-tekst",
            ("clause_evidence", "testslaegt-a:post-1"): "ce-person", ("clause_evidence", "testslaegt-a:post-2"): "ce-tekst"}
    return elementer, profiler, rute


def test_to_profiler_i_samme_klasse_fordeles_efter_observationsarten():
    """Kildeevidensen fordeles efter grundlagets category (writerens observationsart); klausulen efter sin posts
    kildeevidens. Hver profil får sit eget manifest med netop sine poster, og alle binder samme pakke."""
    e, p, rute = _to_slags_input()
    pkg = _pakke_til(e, p, rute)
    resultat = bim.build_manifests(pkg, p, {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": e},
                                   import_id=IMPORT_ID)
    fundet = {profil["profile_id"]: [o["element_id"] for o in m["operations"]] for profil, m in resultat}
    assert fundet == {"se-person": ["source-evidence:testslaegt-a:post-1"],
                      "se-tekst": ["source-evidence:testslaegt-a:post-2"],
                      "ce-person": ["clause-evidence:testslaegt-a:post-1"],
                      "ce-tekst": ["clause-evidence:testslaegt-a:post-2"]}
    assert [profil["profile_id"] for profil, _ in resultat] == ["se-person", "se-tekst", "ce-person", "ce-tekst"]
    assert {m["import"]["package_sha256"] for _, m in resultat} == {ap.package_sha256(pkg)}


def test_to_strukturprofiler_fordeles_efter_slugget():
    a, b = _struktur_element("testslaegt-a"), _struktur_element("testslaegt-b")
    profiler = [_kaedeprofil("structure_create", profil_id="st-b", fordeling={"slug_sha256": _s("testslaegt-b")}),
                _kaedeprofil("structure_create", profil_id="st-a", fordeling={"slug_sha256": _s("testslaegt-a")})]
    pkg = _pakke_til([a, b], profiler)
    resultat = bim.build_manifests(pkg, profiler, {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": [a, b]},
                                   import_id=IMPORT_ID)
    assert [(p["profile_id"], m["operations"][0]["slaegt"]["slug"]) for p, m in resultat] == [
        ("st-a", "testslaegt-a"), ("st-b", "testslaegt-b")]


@pytest.mark.parametrize("aendring", ["ukendt_kategori", "ingen_kategori", "klausul_uden_kildeelement"])
def test_element_uden_profil_stopper_lukket(aendring):
    """Et element, ingen profil vil have, stopper bygningen (fail-closed); det udelades aldrig tavst."""
    e, p, rute = _to_slags_input()
    if aendring == "ukendt_kategori":
        e[1]["grundlag"]["category"] = "andet_slags"
    elif aendring == "ingen_kategori":
        del e[1]["grundlag"]["category"]  # writeren skriver da 'person' (coalesce), som ingen profil har
    else:
        e = [x for x in e if not (x["dependency_class"] == "source_evidence" and x["noegle"]["record_key"].endswith("-2"))]
        p = [x for x in p if x["profile_id"] != "se-tekst"]
    fejl = _kode(lambda: bim.build_manifests(_pakke_til(e, p, rute), p,
                                             {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": e},
                                             import_id=IMPORT_ID))
    assert fejl.kode == "MANIFEST_ELEMENT_UDEN_PROFIL"


def test_afgoerelse_under_en_anden_profil_end_den_skrivende_stopper():
    e, p, rute = _to_slags_input()
    rute[("source_evidence", "testslaegt-a:post-2")] = "se-person"
    fejl = _kode(lambda: bim.build_manifests(_pakke_til(e, p, rute), p,
                                             {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": e},
                                             import_id=IMPORT_ID))
    assert fejl.kode == "MANIFEST_AFGOERELSE_PROFIL_AFVIGER"


def test_fordeling_er_lukket():
    e, p, rute = _to_slags_input()
    for forkert in ({"observation_kind": ""}, {"observation_kind": 1}, {"ukendt_felt": "x"},
                    {"observation_kind": "person_post", "slug_sha256": "a" * 64}, "person_post", {}):
        profiler = [dict(x) for x in p]
        profiler[0]["fordeling"] = forkert
        fejl = _kode(lambda: bim.build_manifests(_pakke_til(e, profiler, rute), profiler,
                                                 {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": e},
                                                 import_id=IMPORT_ID))
        assert fejl.kode == "MANIFEST_PROFIL_UGYLDIG", forkert


# --- tællingen håndhæves pr. manifest (fund 3) --------------------------------------------------------------------------

def test_taellingen_haandhaeves_pr_manifest():
    e, p, rute = _to_slags_input()
    p[2]["expected_counts"]["clause_evidence"] = 2  # ce-person forventer to, men får én
    fejl = _kode(lambda: bim.build_manifests(_pakke_til(e, p, rute), p,
                                             {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": e},
                                             import_id=IMPORT_ID))
    assert fejl.kode == "MANIFEST_TAELLING_AFVIGER"


def test_taellingen_haandhaeves_ogsaa_i_et_enkelt_manifest():
    elementer = _l1a_elementer("clause_evidence")
    profil = _kaedeprofil("clause_evidence", 3)
    pkg = _pakke_til(elementer, [profil])
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    assert _kode(lambda: bim.build_manifest(pkg, profil, preview, import_id=IMPORT_ID)).kode == "MANIFEST_TAELLING_AFVIGER"
    profil["expected_counts"]["clause_evidence"] = 2
    assert bim.build_manifest(pkg, profil, preview, import_id=IMPORT_ID)["expected_counts"]["clause_evidence"] == 2


def test_en_valgt_profil_uden_elementer_stopper():
    """En profil, der ikke får noget element, er ikke et tomt trin: tællingen afviger (ingen tavs udeladelse)."""
    e, p = _kaede_input()
    e = [x for x in e if x["dependency_class"] != "header_evidence"]
    fejl = _kode(lambda: _kaede_manifester(e, p))
    assert fejl.kode == "MANIFEST_TAELLING_AFVIGER"


def test_kaedeprofil_kraever_taelling():
    e, p = _kaede_input()
    del p[2]["expected_counts"]
    assert _kode(lambda: _kaede_manifester(e, p)).kode == "MANIFEST_PROFIL_UGYLDIG"


# --- trinvis bygning: S2b bygges, når S1 er anvendt (fund 2 og Critical 1) ---------------------------------------------

def test_kun_udvalgte_profiler_bygges_mod_hele_previewet():
    """Før S1 kender ingen persona sin mention_id. Previewet har alle elementer (personaerne uden database), og
    byggeren bygger kun de valgte profiler; pakken afspilles stadig mod hele previewet, så alle manifester binder samme
    pakke. Bagefter bygges personaprofilen alene, nu med mention_id."""
    e, p = _kaede_input()
    for x in e:
        if x["dependency_class"] == "record_persona_create":
            del x["database"]
    pkg = _pakke_til(e, p)
    persona = next(x["profile_id"] for x in p if x["klasser"] == ["record_persona_create"])
    andre = [x["profile_id"] for x in p if x["profile_id"] != persona]
    # Alle profiler på én gang kan ikke bygges: personaen mangler sin mention_id.
    assert _kode(lambda: _kaede_manifester(e, p, pkg)).kode == "MANIFEST_GRUNDLAG_UGYLDIG"
    _, foerst = _kaede_manifester(e, p, pkg, kun_profiler=andre)
    assert [x["profile_id"] for x, _ in foerst] == andre
    e2, _ = _kaede_input()
    _, siden = _kaede_manifester(e2, p, pkg, kun_profiler=[persona])
    assert [x["profile_id"] for x, _ in siden] == [persona]
    assert {m["import"]["package_sha256"] for _, m in foerst + siden} == {ap.package_sha256(pkg)}
    # Et manifest bygget i første omgang er byte-ens med det, en fuld bygning giver.
    _, fuld = _kaede_manifester(e2, p, pkg)
    assert dict((x["profile_id"], m) for x, m in fuld)[andre[0]] == foerst[0][1]


def test_kun_profiler_med_ukendt_profil_afvises():
    assert _kode(lambda: _kaede_manifester(kun_profiler=["findes-ikke"])).kode == "MANIFEST_PROFIL_UGYLDIG"


# --- de unummererede poster placeres ikke (projektejeren 4/12, fund 5) -------------------------------------------------

def _unummereret_noegle():
    return sem.unummereret_record_key(source_id=77, rendition_key="testrendition-a", efter_record_key="testslaegt-a:post-1",
                                      ordinal=1)


@pytest.mark.parametrize("valg", ["ok", "nej"])
def test_placering_for_unummereret_post_afvises(valg):
    """En unummereret post (record-<uuid>) får ingen placering i L1a: byggeren fejler lukket, også når afgørelsen er
    »nej«, så den aldrig kan skjules af en afgørelse."""
    noegle = _unummereret_noegle()
    elementer = [_placering_element(1)]
    elementer[0]["noegle"]["record_key"] = noegle
    elementer[0]["grundlag"]["source_record_key"] = noegle
    profil = _l1a_profil("record_placement")
    pkg = _l1a_pakke(elementer, [profil])
    pkg["afgoerelser"][0]["valg"] = valg
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    assert _kode(lambda: bim.build_manifest(pkg, profil, preview, import_id=IMPORT_ID)).kode == \
        "MANIFEST_PLACERING_UNUMMERERET"


def test_unummereret_post_faar_gerne_kildeevidens_klausuler_og_persona():
    noegle = _unummereret_noegle()
    for klasse in ("clause_evidence", "record_persona_create"):
        elementer = _l1a_elementer(klasse)[:1]
        elementer[0]["noegle"]["record_key"] = noegle
        elementer[0]["grundlag"]["source_record_key"] = noegle
        profil = _l1a_profil(klasse)
        m = bim.build_manifest(_l1a_pakke(elementer, [profil]), profil,
                               {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}, import_id=IMPORT_ID)
        assert len(m["operations"]) == 1


# --- strukturprofilen er data (S0) -------------------------------------------------------------------------------------

def test_strukturelement_bygges_af_strukturprofilens_data():
    profil = {"struktur": _struktur_grundlag()}
    e = bim.element_fra_strukturprofil(profil, source_id=77)
    assert e == _struktur_element()
    assert e["grundlag"] == profil["struktur"]


# --- kædeprofilen udledes af de rigtige profilfiler ---------------------------------------------------------------------

REIMPORT_PROFILER = HER.parent / "references" / "reimport-profiles"
#: Den rigtige kædes profilsæt som (klasse, tælling). De 8 unummererede poster placeres ikke i L1a.
#: Filerne findes uden udgavenavne i testen: headerprofilen er den eneste af sin art, og kæden er
#: de kædeprofiler, der bruger dens rendition, plus strukturprofilerne.
RIGTIG_KAEDE = sorted([("structure_create", 1)] * 3 + [("source_evidence", 101), ("source_evidence", 3),
                       ("clause_evidence", 101), ("clause_evidence", 3), ("record_persona_create", 101),
                       ("header_evidence", 44), ("record_placement", 93)])


def rigtige_kaedeprofilfiler():
    """Stierne til den rigtige kædes profilfiler (tre strukturprofiler + syv skriverprofiler), fundet af data."""
    from reimport_profile import load_profile
    alle = {}
    for fil in sorted(REIMPORT_PROFILER.glob("*.json")):
        try:
            alle[fil] = load_profile(fil)
        except Exception:  # noqa: BLE001 — profiler uden for kæden (fx tomme pladsholdere) er ikke med
            continue
    headere = [p for p in alle.values() if p["profile_schema_version"] == "reimport-header-evidence-profile-v1"]
    assert len(headere) == 1, "forventede præcis én headerprofil"
    rendition = headere[0]["writer_config"]["rendition_key"]
    filer = [f for f, p in alle.items() if p["profile_schema_version"] in bim.PROFILSKEMA_KLASSE
             and isinstance(bim.PROFILSKEMA_KLASSE[p["profile_schema_version"]], str)  # L1b's batchprofil (flere klasser) er ikke med i L1a-kæden
             and (p["profile_schema_version"] == "ny-slaegt-struktur-profile-v1"
                  or p["writer_config"].get("rendition_key") == rendition)]
    return filer


def test_kaedeprofilen_udledes_af_de_rigtige_profilfiler():
    from reimport_profile import load_profile
    filer = rigtige_kaedeprofilfiler()
    set_ = []
    for fil in filer:
        rigtig = load_profile(fil)
        kp = bim.kaedeprofil(rigtig)
        assert len(kp["klasser"]) == 1, fil.name
        klasse = kp["klasser"][0]
        set_.append((klasse, kp["expected_counts"][bim.TAELLING[klasse]]))
        assert (kp["source_id"], kp["profile_id"], kp["profile_sha256"]) == \
            (rigtig["source_id"], rigtig["profile_id"], rigtig["profile_sha256"])
        if klasse in ("source_evidence", "clause_evidence", "record_persona_create"):
            assert kp["fordeling"] == {"observation_kind": rigtig["writer_config"]["helpost_observation_kind"]}, fil.name
        elif klasse == "header_evidence":
            assert kp["fordeling"] == {"rule_version": rigtig["header_profile"]["run_key"]}
        elif klasse == "structure_create":
            assert kp["fordeling"] == {"slug_sha256": _s(rigtig["struktur"]["slaegt"]["slug"])}
        else:
            assert "fordeling" not in kp
    assert sorted(set_) == RIGTIG_KAEDE


def test_kaedeprofil_afviser_en_profil_uden_kaedeklasse():
    from reimport_profile import load_profile
    andre = [load_profile(f) for f in sorted(REIMPORT_PROFILER.glob("*legacy-migration*.json"))
             + sorted(REIMPORT_PROFILER.glob("*clause-revision*.json"))]
    assert andre
    for rigtig in andre:
        assert _kode(lambda: bim.kaedeprofil(rigtig)).kode == "MANIFEST_PROFIL_UGYLDIG"


def test_noeglekontrakten_og_pakkens_klasser_er_ens():
    """Fund 6: pakken kender præcis de klasser, NOEGLEKONTRAKT siger bærer `klasse` (afgørelse) eller ingen afgørelse."""
    med_klasse = {k for k, v in bim.NOEGLEKONTRAKT.items() if v["kraever_afgoerelse"] and "klasse" in v["noegle_felter"]}
    uden = {k for k, v in bim.NOEGLEKONTRAKT.items() if not v["kraever_afgoerelse"]}
    # L1b (Task 20b): de fire kortklasser er pakkeklasser (de bærer kortets afgørelse: identitet, dødsgrundlag, køn og
    # disposition), men har ingen egen JSON-nøgle i manifestet: deres elementer er L1b-klasser med deterministisk
    # nøgle (`kraever_afgoerelse` falsk) eller, for `disposition`, slet ikke en manifestklasse (rækken står i godkendelsen).
    # identity_rule er også en manifestklasse (Task 20c): godkendelsens tre klasser har deterministisk nøgle.
    kortklasser = {"identity_rule", "person_from_persona", "koen_rule", "disposition"}
    assert set(ap.KLASSER_MED_AFGOERELSE) == med_klasse | kortklasser
    assert set(ap.KLASSER_UDEN_AFGOERELSE) == uden - set(bim.L1B_KLASSER) - set(bim.L1B_GODKENDELSE) - set(bim.TILLAEG_KLASSER)
    assert kortklasser - {"disposition"} <= set(bim.L1B_KLASSER) | set(bim.L1B_GODKENDELSE)


# --- tværsprogsfixturer for de nye klasser (R genberegner sha og kontrollerer begge nøgleformer) ---------------------

L1A_FIXTURE = {  # klasse -> fixturefil under tests/testthat/fixtures
    "structure_create": HER.parents[3] / "tests" / "testthat" / "fixtures" / "import-manifest-python-struktur.json",
    "record_persona_create": HER.parents[3] / "tests" / "testthat" / "fixtures" / "import-manifest-python-persona.json",
}


def l1a_tvaersprog_input(klasse):
    """(pakke, profil, preview) for en ny klasses tværsprogsfixture; alt opdigtet, med æøå og tegn, der kræver escape."""
    elementer = _l1a_elementer(klasse)
    for e in elementer:
        if klasse == "structure_create":
            e["grundlag"]["rod"]["navn"] = "Testslægt-Ø \"citat\" \\ æøå"
            e["grundlag"]["linjer"][0]["navn"] = "linje I – æøå\ttab"
    profil = _l1a_profil(klasse, source_id=2147483647)
    for e in elementer:
        if klasse == "structure_create":
            e["noegle"]["source_id"] = 2147483647
    return _l1a_pakke(elementer, [profil]), profil, {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}


def byg_l1a_tvaersprog_fixture(mappe, klasse):
    pkg, profil, preview = l1a_tvaersprog_input(klasse)
    ud = Path(mappe) / f"{klasse}.json"
    for fil, data in (("pakke.json", pkg), ("profil.json", profil), ("preview.json", preview)):
        _skriv(Path(mappe) / fil, data)
    bim.main(["--pakke", str(Path(mappe) / "pakke.json"), "--profil", str(Path(mappe) / "profil.json"),
              "--database-preview", str(Path(mappe) / "preview.json"), "--import-id", IMPORT_ID, "--ud", str(ud)])
    return ud.read_bytes()


@pytest.mark.parametrize("klasse", sorted(L1A_FIXTURE))
def test_l1a_tvaersprogsfixturen_er_cli_ens_uddata(tmp_path, klasse):
    bygget = byg_l1a_tvaersprog_fixture(tmp_path, klasse)
    assert L1A_FIXTURE[klasse].read_bytes() == bygget
    m = json.loads(bygget)
    assert m["expected_counts"][klasse] == len(m["operations"]) >= 1
    assert "æøå" in bygget.decode("utf-8") or klasse != "structure_create"


# --- 7b L1b Task 20b: L1b-klasserne, R1 (operationsklasse/koersel) og tællingskombinationerne ----------------------------
# Elementerne er de samme opdigtede som i byggernes egne tests; her prøves registreringen, ikke payloadkontrakterne.

def _l1b_elementer(klasse):
    import test_family_create_manifest as t_fc
    import test_family_marriage_manifest as t_fm
    import test_fact_create as t_f
    import test_koen_regel as t_k
    import test_membership_create_manifest as t_m
    import test_person_from_persona as t_p
    import test_spouse_manifest as t_s
    import test_godkendelse_manifest as t_g
    e = {"import_godkendelse": t_g._godkendelse_element, "interpretation_accept": t_g._accept,
         "identity_rule": t_g._regel, "person_from_persona": t_p._element, "fact_create": t_f._element, "koen_rule": t_k._element,
         "spouse_name": t_s._name, "spouse_create": t_s._create, "family_create": t_fc._element,
         "family_marriage": t_fm._element, "membership_create": t_m._element,
         "samme_som": lambda: {"dependency_class": "samme_som", "noegle": {"record_key": "testpost-0001"}, "grundlag": {"record_key": "testpost-0001"}}}[klasse]()
    if klasse == "fact_create":  # id'et afledes af interpretation_key; én post kan have flere fakta
        e["noegle"] = {"interpretation_key": e["grundlag"]["interpretation_key"], "record_key": e["grundlag"]["record_key"]}
    return [e]


def _tillaeg_element(trin="proeve", noegle="ab" * 32, **payload):
    return {"noegle": {"trin": trin, "noegle": noegle}, "dependency_class": "tillaeg",
            "grundlag": payload or {"vaerdi": "Zimbelord", "dato": {"min": "1712-05-04", "raa": None}, "udsnit": [[3, 12]]}}


def test_tillaeg_elementet_har_serverens_form():
    (o,) = _alle_klasser_byg_med("tillaeg", [_tillaeg_element()])["operations"]
    assert o["element_id"] == "tillaeg:proeve:" + "ab" * 32 and re.fullmatch(r"tillaeg:[0-9a-f]{64}", o["element_key"])
    assert {k: v for k, v in o.items() if k not in bim.RESERVEREDE} == _tillaeg_element()["grundlag"]     # payloaden er urørt
    # To trin med samme nøgle er to elementer; det samme trin og den samme nøgle er en dublet.
    to = _alle_klasser_byg_med("tillaeg", [_tillaeg_element(), _tillaeg_element("andet")])
    assert to["expected_counts"]["tillaeg"] == 2 and len({o["element_id"] for o in to["operations"]}) == 2
    assert _kode(lambda: _alle_klasser_byg_med("tillaeg", [_tillaeg_element(), _tillaeg_element(x=1)])).kode == "MANIFEST_PREVIEW_DUBLET"
    for trin, noegle in (("Proeve", "a"), ("pro-eve", "a"), ("pro:eve", "a"), ("", "a"), ("proeve", ""), ("proeve\n", "a"), (None, "a")):
        assert _kode(lambda: _alle_klasser_byg_med("tillaeg", [_tillaeg_element(trin, noegle)])).kode == "MANIFEST_NOEGLE_UGYLDIG", trin
    tomt = {**_tillaeg_element(), "grundlag": {}}
    assert _kode(lambda: _alle_klasser_byg_med("tillaeg", [tomt])).kode == "MANIFEST_GRUNDLAG_UGYLDIG"


def test_tillaeg_noeglen_har_serverens_form():
    """Listerne deles med SQL (test-tillaeg-kerne.sql, art_noegle) og R (test-apply-reimport.R)."""
    n = json.loads((HER.parents[3] / "tests/sql/import-kontrol/tillaeg-noegler.json").read_text(encoding="utf-8"))
    # »kun_serveren« er navne og datoer med nøglens form: dem kan kun databasen afvise, når autorisationen udstedes.
    for k in n["gyldige"] + n["kun_serveren"] + ["a" * 200]:
        (o,) = _alle_klasser_byg_med("tillaeg", [_tillaeg_element(noegle=k)])["operations"]
        assert o["element_id"] == f"tillaeg:proeve:{k}"
    assert any("Kvastebro" in k for k in n["ugyldige"])
    for k in n["ugyldige"] + ["a" * 201, 7, None]:
        f = _kode(lambda: _alle_klasser_byg_med("tillaeg", [_tillaeg_element(noegle=k)]))
        assert f.kode == "MANIFEST_NOEGLE_UGYLDIG" and "Kvastebro" not in str(f), k


def test_tillaeg_staar_alene_og_uden_for_grundimportens_kaede():
    import run_import_chain as ric
    assert "tillaeg" not in bim.L1B_KLASSER and "tillaeg" not in ric.KAEDE_KLASSER and bim.OPERATIONSKLASSE["tillaeg"] == "slettes"
    assert [k for k in bim.TILLADTE_TAELLINGER if "tillaeg" in k] == [frozenset({"tillaeg"})]


def _alle_klasser_byg(klasse, **kw):
    """(manifest) for en registreret klasse, uanset om den hører til L0, L1a eller L1b."""
    if klasse in bim.L1B_KLASSER + bim.L1B_GODKENDELSE:
        elementer = _l1b_elementer(klasse)
    elif klasse in bim.TILLAEG_KLASSER:
        elementer = [_tillaeg_element()]
    elif klasse in bim.NYE_KLASSER:
        elementer = _l1a_elementer(klasse)
    else:
        p = _preview()
        p = {**p, "elementer": [e for e in p["elementer"] if e["dependency_class"] == klasse]}
        return bim.build_manifest(_pakke(p), _profil(), p, import_id=IMPORT_ID, **kw)
    profil = _l1a_profil(klasse)
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    return bim.build_manifest(_l1a_pakke(elementer, [profil]), profil, preview, import_id=IMPORT_ID, **kw)


@pytest.mark.parametrize("klasse", sorted(bim.PAYLOAD_BYGGERE))
def test_koersel_kun_for_slettes(klasse):
    if bim.OPERATIONSKLASSE.get(klasse) == "slettes":
        assert _kode(lambda: _alle_klasser_byg(klasse)).kode == "MANIFEST_KOERSEL_MANGLER"
        assert _kode(lambda: _alle_klasser_byg(klasse, koersel=None)).kode == "MANIFEST_KOERSEL_MANGLER"
        for ugyldig in (0, -1, True, "2", 2.0, bim.KOERSEL_MAKS + 1):
            assert _kode(lambda: _alle_klasser_byg(klasse, koersel=ugyldig)).kode == "MANIFEST_KOERSEL_UGYLDIG", ugyldig
        a, b = _alle_klasser_byg(klasse, koersel=2), _alle_klasser_byg(klasse, koersel=3)
        assert a["operations"] and {o["dependency_class"] for o in a["operations"]} == {klasse}
        assert (a["operationsklasse"], a["koersel"]) == ("slettes", 2) and b["koersel"] == 3
        assert a["manifest_content_sha256"] != b["manifest_content_sha256"]
        sans = {k: v for k, v in a.items() if k != "manifest_content_sha256"}
        assert bim._sha(sans) == a["manifest_content_sha256"]            # begge nøgler er med i sha'en
        assert a["operations"] == b["operations"]                          # koersel ændrer kun manifestet, ikke operationerne
    else:
        # L0 og L1a: ingen nye nøgler (byte-identisk med før, så L1a's hashes står), og koersel er uventet.
        uden = _alle_klasser_byg(klasse)
        assert uden["operations"] and {o["dependency_class"] for o in uden["operations"]} == {klasse}
        assert set(uden) == {"source", "expected_counts", "operations", "import", "provenance", "manifest_content_sha256"}
        assert bim._sha({k: v for k, v in uden.items() if k != "manifest_content_sha256"}) == uden["manifest_content_sha256"]
        assert _alle_klasser_byg(klasse, koersel=None) == uden
        assert _kode(lambda: _alle_klasser_byg(klasse, koersel=2)).kode == "MANIFEST_KOERSEL_UVENTET"


@pytest.mark.parametrize("klasse", sorted(bim.PAYLOAD_BYGGERE))
def test_koersel_skelet(klasse, monkeypatch):
    # Ingen registreret klasse er skelet endnu (relation_persona bygges ikke her); formen prøves ved at gøre klassen til skelet.
    monkeypatch.setitem(bim.OPERATIONSKLASSE, klasse, "skelet")
    m = _alle_klasser_byg(klasse)
    assert m["operationsklasse"] == "skelet" and "koersel" not in m
    assert bim._sha({k: v for k, v in m.items() if k != "manifest_content_sha256"}) == m["manifest_content_sha256"]
    assert _kode(lambda: _alle_klasser_byg(klasse, koersel=2)).kode == "MANIFEST_KOERSEL_UVENTET"


def test_operationsklasserne_og_blandede_manifester():
    assert bim.OPERATIONSKLASSE["relation_persona"] == "skelet"
    assert {k for k in bim.L1B_KLASSER} <= {k for k, v in bim.OPERATIONSKLASSE.items() if v == "slettes"}
    assert not set(bim.OPERATIONSKLASSE) & (set(bim.NYE_KLASSER) | {"source_evidence", "person_create"})
    assert _kode(lambda: bim._operationsmetadata({"relation_persona", "family_create"}, 1)).kode \
        == "MANIFEST_OPERATIONSKLASSE_BLANDET"


def test_koersel_videresendes_af_build_manifests():
    klasse = "family_create"
    profil = {**_l1a_profil(klasse), "expected_counts": {"family_create": 1}}
    elementer = _l1b_elementer(klasse)
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    pkg = _l1a_pakke(elementer, [profil])
    ((_, m),) = bim.build_manifests(pkg, [profil], preview, import_id=IMPORT_ID, koersel=2)
    assert (m["operationsklasse"], m["koersel"]) == ("slettes", 2)
    assert _kode(lambda: bim.build_manifests(pkg, [profil], preview, import_id=IMPORT_ID)).kode == "MANIFEST_KOERSEL_MANGLER"


def _pakke_med_klasse(klasse, noegle=None):
    return {"schema_version": ap.SCHEMA_VERSION, "import_key": "testimport-a",
            "profiles": [{"profile_id": SKRIVER, "profile_sha256": "a" * 64}], "runner_output": [],
            "afgoerelser": [{"noegle": noegle or {"klasse": klasse, "persona_key": "testslaegt-a:persona-1"}, "art": "kort",
                             "valg": "ja", "input_sha256": "c" * 64, "profile_id": SKRIVER, "begrundelse": "opdigtet"}]}


def test_ukendt_klasse_afvist():
    # (1) Pakken: en afgørelse på en klasse uden afgørelse eller en ukendt klasse afvises; de fire kortklasser godtages.
    for klasse in ("identity_rule", "person_from_persona", "koen_rule", "disposition"):
        ap.validate_package(_pakke_med_klasse(klasse))
    for klasse in ("family_create", "spouse_create", "import_godkendelse", "ukendt_klasse"):
        with pytest.raises(ap.PakkeFejl) as e:
            ap.validate_package(_pakke_med_klasse(klasse))
        assert e.value.kode == "PAKKE_KLASSE_UKENDT", klasse
    # (2) Previewet: en klasse uden bygger er ukendt, selv om valget er »nej«.
    for klasse in ("ukendt_klasse", "disposition", "relation_persona"):
        preview = _preview()
        pkg = _pakke(preview)
        preview["elementer"][0]["dependency_class"] = klasse
        assert _kode(lambda: _byg(pkg, None, preview)).kode == "MANIFEST_KLASSE_UKENDT", klasse


@pytest.mark.parametrize("klasse", bim.L1B_KLASSER)
def test_l1b_element_id_og_element_key_har_serverens_form(klasse):
    (e,) = _l1b_elementer(klasse)
    m = _alle_klasser_byg(klasse, koersel=1)
    (o,) = m["operations"]
    assert o["element_key"] == bim.deterministisk_noegle_tekst(klasse, e["noegle"])
    assert re.fullmatch(klasse + r":[0-9a-f]{64}", o["element_key"])
    # Præfikset: klassenavnet med bindestreg (schema.sql validate_reimport_authorization_payload), men understreg for familien.
    praefiks = klasse + ":" if klasse in ("family_create", "family_marriage") else klasse.replace("_", "-") + ":"
    assert bim.element_praefiks(klasse) == praefiks and o["element_id"].startswith(praefiks)
    g = e["grundlag"]
    forventet = {"person_from_persona": g.get("record_key"), "fact_create": g.get("interpretation_key"),
                 "koen_rule": g.get("persona_key"), "spouse_name": g.get("persona_key"), "spouse_create": g.get("persona_key"),
                 "membership_create": g.get("persona_key"), "samme_som": g.get("record_key")}
    if klasse in forventet:
        assert o["element_id"] == praefiks + forventet[klasse]
    else:  # familien: sha256 af '<record_key>:<ordinal>', samme hex for element 1 og 3
        assert o["element_id"] == praefiks + bim.family_create_element_id(g["record_key"], g["ordinal"]).split(":", 1)[1]


def test_l1b_element_id_der_ikke_stemmer_med_payloaden_afvises():
    (e,) = _l1b_elementer("fact_create")
    e["noegle"]["interpretation_key"] = "33333333-3333-4333-8333-333333333333"   # serveren kræver payloadens
    assert _kode(lambda: _alle_klasser_byg_med("fact_create", [e])).kode == "MANIFEST_NOEGLE_UGYLDIG"
    (e,) = _l1b_elementer("fact_create")
    del e["noegle"]["interpretation_key"]
    assert _kode(lambda: _alle_klasser_byg_med("fact_create", [e])).kode == "MANIFEST_NOEGLE_UGYLDIG"


def _alle_klasser_byg_med(klasse, elementer, koersel=1, profil=None):
    profil = profil or _l1a_profil(klasse)
    preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
    return bim.build_manifest(_l1a_pakke(elementer, [profil]), profil, preview, import_id=IMPORT_ID, koersel=koersel)


def test_bygger_der_springer_over_taelles_og_kort_er_ikke_en_payload():
    (e,) = _l1b_elementer("koen_rule")
    e["grundlag"]["kort_samme"] = True            # byg_koen_rule giver None
    m = _alle_klasser_byg_med("koen_rule", [e])
    assert m["operations"] == [] and m["provenance"]["afgoerelser"] == {"skrevet": 0, "sprunget_over": 1}
    assert m["expected_counts"] == {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0, "koen_rule": 0}   # review 20b: 0-tælling for profilens L1b-klasse
    (e,) = _l1b_elementer("membership_create")
    e["grundlag"]["placering_rolle"] = "co_principal"   # byg_membership_create giver kortet co_principal
    assert _kode(lambda: _alle_klasser_byg_med("membership_create", [e])).kode == "MANIFEST_ELEMENT_KORT"


def test_s8_kombinationen_og_intet_bredere():
    # R tillader family_create + interpretation_accept + family_marriage (accepten får sin bygger i 20c) og de to alene.
    assert frozenset({"family_create", "interpretation_accept", "family_marriage"}) in bim.TILLADTE_TAELLINGER
    fc, fm = _l1b_elementer("family_create")[0], _l1b_elementer("family_marriage")[0]
    profil = {**_l1a_profil("family_create"), "klasser": ["family_create", "family_marriage"],
              "expected_counts": {"family_create": 1, "family_marriage": 1}}
    m = _alle_klasser_byg_med("family_create", [fm, fc], profil=profil)
    assert [o["dependency_class"] for o in m["operations"]] == ["family_create", "family_marriage"]   # B32/B37h
    assert m["operations"][0]["element_id"].split(":")[1] == m["operations"][1]["element_id"].split(":")[1]
    # Intet bredere: family_create sammen med person_from_persona eller en L1a-klasse er ikke en kombination, R tillader.
    for andre in ("person_from_persona", "record_placement"):
        profil = {**_l1a_profil("family_create"), "klasser": ["family_create", andre]}
        assert _kode(lambda: bim._valider_profil(profil)).kode == "MANIFEST_EN_KLASSE_PR_PROFIL", andre


def test_taellingskombinationer_spejler_r():
    """TILLADTE_TAELLINGER er R's `identical(sort(count_names), …)`-liste, begrænset til de klasser, bim kender."""
    r = (HER / "apply_reimport_helpers.R").read_text(encoding="utf-8")
    kendte = set(bim.TAELLING.values()) | {"import_godkendelse", "interpretation_accept", "identity_rule",
                                           bim.RELATION_PERSONA_TAELLING}
    fra_r = set()
    for m in re.finditer(r'identical\(sort\(count_names\), sort\(c\(base_counts((?:, "[a-z_]+")*)\)\)\)', r):
        navne = frozenset(re.findall(r'"([a-z_]+)"', m.group(1)))
        if navne <= kendte:
            fra_r.add(navne)
    assert fra_r == set(bim.TILLADTE_TAELLINGER) - {frozenset()}
    # Basen alene (L0) er R's første kombination.
    assert "identical(sort(count_names), sort(base_counts))" in r

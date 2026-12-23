"""7b L1b Task 20g: skeletprofilen for relation_persona og valget af relation_profile. Opdigtede data."""
import copy
import json
from pathlib import Path

import pytest

import build_import_manifest as bim
import reimport_profile as rp

PROFILER = Path(__file__).resolve().parent.parent / "references" / "reimport-profiles"
FIL = PROFILER / "daa-2018-20-r2-relation-persona-v1.json"
RYGRAD_FIL = PROFILER / "daa-2018-20-r2-rygrad-v1.json"
RM = ("rendition_metadata",)


def profil():
    return json.loads(FIL.read_text(encoding="utf-8"))


def indlaes(tmp_path, p):
    sti = tmp_path / "p.json"
    sti.write_text(json.dumps(p, ensure_ascii=False), encoding="utf-8")
    return rp.load_profile(sti)


def med(p, noegler, vaerdi):
    p = copy.deepcopy(p)
    obj = p["writer_config"]
    for n in noegler[:-1]:
        obj = obj[n]
    obj[noegler[-1]] = vaerdi
    return p


def test_relationspersonaprofilen_indlaeses():
    p = rp.load_profile(FIL)
    assert p["profile_schema_version"] == rp.RELATION_PERSONA_PROFILE_SCHEMA_VERSION
    assert p["expected_counts"] == {"person_creates": 0, "source_evidence": 0}
    assert "rygrad" not in p["writer_config"]["rendition_metadata"]
    assert "doedsgraense" not in p["writer_config"] and "persona_key_prefix" not in p["writer_config"]


def test_relation_profile_er_den_samme_i_rygrad_og_relationspersonaprofilen():
    # Valget i 20g: begge peger på relationsprofilrækken v3 (den, relation_marriage_sheet_v3 og profiles/relation-persona-2018-20.json bruger).
    rel = rp.load_profile(FIL)["writer_config"]["rendition_metadata"]["relation_profile"]
    ryg = rp.load_profile(RYGRAD_FIL)["writer_config"]["rendition_metadata"]["rygrad"]["relation_profile"]
    assert rel == ryg == "relation-persona-2018-20-v3"
    standard = json.loads((Path(__file__).resolve().parent.parent / "profiles" / "relation-persona-2018-20.json")
                          .read_text(encoding="utf-8"))
    assert standard["relation_profile"] == rel


def test_relation_profile_i_profil_sha(tmp_path):
    sha = indlaes(tmp_path, profil())["profile_sha256"]
    andet = indlaes(tmp_path, med(profil(), RM + ("relation_profile",), "relation-persona-2018-20-v2"))["profile_sha256"]
    assert sha != andet


@pytest.mark.parametrize("vaerdi", ["", "andet", None, 3, "relation-persona-"])
def test_ugyldig_relation_profile_afvises(tmp_path, vaerdi):
    with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
        indlaes(tmp_path, med(profil(), RM + ("relation_profile",), vaerdi))


def test_relation_profile_kraeves(tmp_path):
    p = profil()
    del p["writer_config"]["rendition_metadata"]["relation_profile"]
    with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
        indlaes(tmp_path, p)


def test_relation_profile_i_metadata_er_kun_tilladt_i_relationspersonaprofilen(tmp_path):
    for fil in ("daa-2018-20-r2-persona-v1.json", "daa-2018-20-r2-rygrad-v1.json"):
        p = json.loads((PROFILER / fil).read_text(encoding="utf-8"))
        p["writer_config"]["rendition_metadata"]["relation_profile"] = "relation-persona-2018-20-v3"
        with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
            indlaes(tmp_path, p)


def test_relationspersonaprofilen_afviser_rygrad_persona_og_graense(tmp_path):
    for noegler, vaerdi in ((("doedsgraense",), 1906), (("persona_key_prefix",), "r2:"),
                            (RM + ("rygrad",), {"klynge": {}, "relation_profile": "x", "regler": {}})):
        with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
            indlaes(tmp_path, med(profil(), noegler, vaerdi))


def test_relationspersonaprofilens_taellinger_og_noegler(tmp_path):
    p = profil()
    p["expected_counts"] = {"person_creates": 0, "source_evidence": 0, "relation_personas": 5}
    with pytest.raises(rp.ProfileError, match="PROFILE_EXPECTED_COUNTS_INVALID"):
        indlaes(tmp_path, p)
    p = profil()
    p["ekstra"] = 1
    with pytest.raises(rp.ProfileError, match="PROFILE_KEYS_INVALID"):
        indlaes(tmp_path, p)


def test_relation_persona_er_skelet_og_taelles_som_relation_personas():
    assert bim.OPERATIONSKLASSE["relation_persona"] == "skelet"
    assert frozenset({bim.RELATION_PERSONA_TAELLING}) in bim.TILLADTE_TAELLINGER
    assert bim.RELATION_PERSONA_TAELLING == "relation_personas"

"""7b L1b Task 20d: dødsgrænsen og rygradsprofilen. Opdigtede data."""
import copy
import json
from pathlib import Path

import pytest

import build_import_manifest as bim
import reimport_profile as rp

PROFILER = Path(__file__).resolve().parent.parent / "references" / "reimport-profiles"
RYGRAD_FIL = PROFILER / "daa-2018-20-r2-rygrad-v1.json"
#: Pinnet: L1a's r2-persona-profil er uændret af 20d.
R2_PERSONA_SHA = "e79cbf57ff81091c274df6084fb9de40095aa653bb877c76e5dd53a05f27112f"


def rygrad_dict():
    return json.loads(RYGRAD_FIL.read_text(encoding="utf-8"))


def skriv(tmp_path, profil):
    sti = tmp_path / "p.json"
    sti.write_text(json.dumps(profil, ensure_ascii=False), encoding="utf-8")
    return sti


def indlaes(tmp_path, profil):
    return rp.load_profile(skriv(tmp_path, profil))


def sti_til(profil, *noegler):
    for n in noegler[:-1]:
        profil = profil[n]
    return profil, noegler[-1]


def med(profil, noegler, vaerdi):
    p = copy.deepcopy(profil)
    obj, nøgle = sti_til(p["writer_config"], *noegler)
    obj[nøgle] = vaerdi
    return p


RYGRAD = ("rendition_metadata", "rygrad")


def test_rygradsprofilen_indlaeses_og_giver_kaedeprofil_for_l1b_klasserne(tmp_path):
    p = rp.load_profile(RYGRAD_FIL)
    assert p["writer_config"]["doedsgraense"] == 1906
    kp = bim.kaedeprofil(p)
    assert kp["klasser"] == [k for k in bim.L1B_KLASSER if k != "samme_som"] + list(bim.L1B_GODKENDELSE)
    assert kp["expected_counts"] == {"person_creates": 0, "source_evidence": 0}
    assert "fordeling" not in kp
    # Klasserne er en kombination, runnerens tællinger tillader (profilvalideringen i kæden).
    bim._valider_profil({k: kp[k] for k in ("source_id", "profile_id", "profile_sha256", "klasser", "expected_counts")})


def test_doedsgraense_i_profilhash(tmp_path):
    base = rygrad_dict()
    sha = indlaes(tmp_path, base)["profile_sha256"]
    varianter = {
        "doedsgraense": med(base, ("doedsgraense",), 1900),
        "sikker": med(base, RYGRAD + ("klynge", "sikker"), "0.8"),
        "kandidat": med(base, RYGRAD + ("klynge", "kandidat"), "0.4"),
        "gate_version": med(base, RYGRAD + ("klynge", "gate_version"), "import-gate-3"),
        "relation_profile": med(base, RYGRAD + ("relation_profile",), "relation-persona-2018-20-v2"),
        "regel": med(base, RYGRAD + ("regler", "koen"), "koen-v2"),
    }
    shaer = {navn: indlaes(tmp_path, p)["profile_sha256"] for navn, p in varianter.items()}
    assert all(s != sha for s in shaer.values())
    assert len(set(shaer.values())) == len(shaer)


@pytest.mark.parametrize("vaerdi", [1907, 999, 2100, "1906", True, False, 1906.0, None, [1906], {"a": 1}])
def test_ugyldig_doedsgraense_afvises(tmp_path, vaerdi):
    with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
        indlaes(tmp_path, med(rygrad_dict(), ("doedsgraense",), vaerdi))


def test_doedsgraense_graenserne_accepteres(tmp_path):
    for g in (1000, 1906):
        assert indlaes(tmp_path, med(rygrad_dict(), ("doedsgraense",), g))["writer_config"]["doedsgraense"] == g


def test_rygradsprofilen_kraever_alle_fire_felter(tmp_path):
    for noegle in (("doedsgraense",), ("persona_key_prefix",), ("helpost_observation_kind",)):
        p = rygrad_dict()
        del p["writer_config"][noegle[0]]
        with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
            indlaes(tmp_path, p)
    p = rygrad_dict()
    del p["writer_config"]["rendition_metadata"]["rygrad"]
    with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
        indlaes(tmp_path, p)


@pytest.mark.parametrize("noegler,vaerdi", [
    (RYGRAD + ("ukendt",), 1),
    (RYGRAD + ("klynge", "ukendt"), "x"),
    (RYGRAD + ("regler", "ukendt"), "x-v1"),
    (RYGRAD + ("klynge", "kandidat"), 0.5),          # flydende tal afvises (kanonisk JSON)
    (RYGRAD + ("klynge", "kandidat"), "0.9"),        # kandidat > sikker
    (RYGRAD + ("klynge", "kandidat"), "0"),
    (RYGRAD + ("klynge", "sikker"), "1.5"),
    (RYGRAD + ("klynge", "sikker"), "0,7"),
    (RYGRAD + ("klynge", "gate_version"), "gate-2"),
    (RYGRAD + ("relation_profile",), ""),
    (RYGRAD + ("relation_profile",), "andet"),
    (RYGRAD + ("regler", "koen"), "koen"),
    (RYGRAD + ("regler", "koen"), "datolaesning-v1"),
    (RYGRAD + ("regler", "accept"), "pakke-accept-v0"),
    (RYGRAD + ("regler", "klynge"), 1),
    (RYGRAD, None),
    (RYGRAD, []),
])
def test_ugyldig_rygrad_afvises(tmp_path, noegler, vaerdi):
    with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
        indlaes(tmp_path, med(rygrad_dict(), noegler, vaerdi))


def test_manglende_rygradnoegle_afvises(tmp_path):
    for sti in (RYGRAD + ("klynge",), RYGRAD + ("regler",), RYGRAD + ("relation_profile",),
                RYGRAD + ("klynge", "sikker"), RYGRAD + ("regler", "dato")):
        p = rygrad_dict()
        obj, nøgle = sti_til(p["writer_config"], *sti)
        del obj[nøgle]
        with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
            indlaes(tmp_path, p)


def test_rygrad_er_kun_tilladt_i_rygradsprofilen(tmp_path):
    persona = json.loads((PROFILER / "daa-2018-20-r2-persona-v1.json").read_text(encoding="utf-8"))
    persona["writer_config"]["rendition_metadata"]["rygrad"] = rygrad_dict()["writer_config"]["rendition_metadata"]["rygrad"]
    with pytest.raises(rp.ProfileError, match="PROFILE_WRITER_CONFIG_INVALID"):
        indlaes(tmp_path, persona)


def test_l1a_profiler_har_uaendret_sha():
    assert rp.load_profile(PROFILER / "daa-2018-20-r2-persona-v1.json")["profile_sha256"] == R2_PERSONA_SHA


def test_rygradsprofilens_tællinger_afvises_hvis_andre(tmp_path):
    p = rygrad_dict()
    p["expected_counts"] = {"person_creates": 0, "source_evidence": 0, "person_from_persona": 5}
    with pytest.raises(rp.ProfileError, match="PROFILE_EXPECTED_COUNTS_INVALID"):
        indlaes(tmp_path, p)


def test_rygradsprofilens_regler_og_relationsprofil_er_byggernes():
    """MINDRE: profilen binder reglerne i sin sha, men kun `klynge` blev læst; her holdes resten lig byggernes konstanter og relationsprofilens navn.
    `boerneklausul` har ingen konstant i byggerne (reglen bruges kun som profilbundet navn)."""
    regler = rp.load_profile(RYGRAD_FIL)["writer_config"]["rendition_metadata"]["rygrad"]
    assert regler["regler"]["accept"] in bim.ACCEPT_REGLER and regler["regler"]["relationspersona_accept"] in bim.ACCEPT_REGLER
    assert regler["regler"]["familie_accept"] in bim.ACCEPT_REGLER
    assert (regler["regler"]["accept"], regler["regler"]["relationspersona_accept"], regler["regler"]["familie_accept"]) \
        == tuple(bim.ACCEPT_REGLER)
    assert regler["regler"]["koen"] == bim.KOEN_RULE_REGEL
    assert regler["regler"]["dato"] == bim.FACT_CREATE_DATOREGEL
    assert regler["regler"]["klynge"] == bim.IDENTITET_REGEL
    relation = rp.load_profile(PROFILER / "daa-2018-20-r2-relation-persona-v1.json")
    assert regler["relation_profile"] == relation["writer_config"]["rendition_metadata"]["relation_profile"]


def test_kaedeprofilen_for_rygrad_bærer_doedsgraensen():
    from reimport_profile import load_profile
    kp = bim.kaedeprofil(load_profile(RYGRAD_FIL))
    assert kp["doedsgraense"] == 1906
    assert bim._valider_profil(kp)
    assert "doedsgraense" not in bim.kaedeprofil(load_profile(PROFILER / "daa-2018-20-r2-persona-v1.json"))

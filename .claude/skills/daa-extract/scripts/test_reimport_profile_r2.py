"""7b L1a Task 10: de valgfrie profilnøgler `pages` og `segment_profile`. Opdigtede data."""
import json

import pytest

import reimport_profile as rp
from test_reimport_profile import KNOWN_VECTOR, FIXTURE_WRITER_CONFIG, profile_dict, write


def r2_dict(pages=(21, 22, 370, 371), **overrides):
    profile = profile_dict(**overrides)
    profile["writer_config"]["rendition_metadata"]["pages"] = list(pages)
    profile["pdftotext_args"] = {"layout": True, "first_page": min(pages), "last_page": max(pages),
                                 "pages": list(pages), "page_marker": "### PAGE {page} ###"}
    profile["segment_profile"] = "2018-20-r2"
    return profile


def test_r2_profil_med_sideliste_og_segmentprofil_indlaeses(tmp_path):
    loaded = rp.load_profile(write(tmp_path, r2_dict()))
    assert loaded["writer_config"]["rendition_metadata"]["pages"] == [21, 22, 370, 371]
    # Hashen binder sidelisten: en anden sideliste er en anden rendition.
    andre = rp.load_profile(write(tmp_path, r2_dict(pages=(21, 22, 370))))
    assert andre["profile_sha256"] != loaded["profile_sha256"]


def test_v1_profil_uden_nye_noegler_har_uaendret_hash(tmp_path):
    # Valgfrie nøgler udeladt = default: v1's profilhash er uændret.
    assert rp.canonical_json_sha256(FIXTURE_WRITER_CONFIG) == KNOWN_VECTOR
    loaded = rp.load_profile(write(tmp_path, profile_dict()))
    assert loaded["profile_sha256"] == KNOWN_VECTOR
    assert "pages" not in loaded["writer_config"]["rendition_metadata"]


@pytest.mark.parametrize("pages", [[], [370, 21], [21, 21], [21, "22"], [21, True], [0, 5], "21-22", [21.5]])
def test_ugyldig_sideliste_afvises(tmp_path, pages):
    raw = r2_dict()
    raw["writer_config"]["rendition_metadata"]["pages"] = pages
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))


def test_sidelisten_i_args_skal_svare_til_metadata(tmp_path):
    raw = r2_dict()
    raw["pdftotext_args"]["pages"] = [21, 22, 370]
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))
    raw = r2_dict()
    raw["pdftotext_args"]["first_page"] = 22
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))
    # pages i args uden pages i metadata (eller omvendt) er heller ikke tilladt.
    raw = r2_dict()
    del raw["writer_config"]["rendition_metadata"]["pages"]
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))
    raw = r2_dict()
    del raw["pdftotext_args"]["pages"]
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))


@pytest.mark.parametrize("vaerdi", ["", 7, None, ["2018-20-r2"]])
def test_segment_profile_skal_vaere_tekst(tmp_path, vaerdi):
    raw = r2_dict()
    raw["segment_profile"] = vaerdi
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))


def test_ukendt_toppniveaunoegle_afvises_stadig(tmp_path):
    raw = r2_dict()
    raw["noget_andet"] = 1
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))

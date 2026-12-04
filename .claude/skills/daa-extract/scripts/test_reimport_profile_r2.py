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


def test_tekstaar_regel_i_profilen_er_valgfri_og_bundet_af_hashen(tmp_path):
    """M3: årstalsreglen er profildata (rendition_metadata.tekstaar_regel); udeladt = aktiv med 1906."""
    base = rp.load_profile(write(tmp_path, r2_dict()))["profile_sha256"]
    for regel in ({"doedsgraense": 1700},
                  {"doedsgraense": 1920, "begrundelse": "Opdigtet begrundelse.", "afgjort": "Opdigtet afgørelse"},
                  {"aktiv": False, "begrundelse": "Opdigtet begrundelse.", "afgjort": "Opdigtet afgørelse"}):
        med = r2_dict()
        med["writer_config"]["rendition_metadata"]["tekstaar_regel"] = regel
        loaded = rp.load_profile(write(tmp_path, med))
        assert loaded["writer_config"]["rendition_metadata"]["tekstaar_regel"] == regel
        assert loaded["profile_sha256"] != base


@pytest.mark.parametrize("regel", [
    None, {}, 1906, [1906], {"doedsgraense": 1906.0}, {"doedsgraense": "1906"}, {"doedsgraense": True},
    {"doedsgraense": 999}, {"doedsgraense": 2101}, {"aktiv": False}, {"aktiv": False, "afgjort": "x"},
    {"doedsgraense": 1907}, {"doedsgraense": 2100}, {"doedsgraense": 1950, "begrundelse": "b"},
    {"aktiv": False, "begrundelse": "\u00a0", "afgjort": "x"},
    {"aktiv": False, "begrundelse": "", "afgjort": "x"}, {"aktiv": True, "doedsgraense": 1906},
    {"doedsgraense": 1906, "aktiv": False, "begrundelse": "b", "afgjort": "x"},
    {"doedsgraense": 1906, "andet": 1}])
def test_ugyldig_tekstaar_regel_afvises(tmp_path, regel):
    raw = r2_dict()
    raw["writer_config"]["rendition_metadata"]["tekstaar_regel"] = regel
    with pytest.raises(rp.ProfileError):
        rp.load_profile(write(tmp_path, raw))


def test_de_to_r2_profiler_slaar_aarstalsreglen_fra_med_begrundelse():
    """Projektejerens afgørelse 2026-12-04: slægterne uddøde i 1400-tallet; reglen holder ikke r2-posterne tilbage."""
    from pathlib import Path
    mappe = Path(__file__).resolve().parent.parent / "references" / "reimport-profiles"
    for navn in ("daa-2018-20-r2-source-evidence-v1.json", "daa-2018-20-r2-slaegt-tekst-source-evidence-v1.json"):
        regel = rp.load_profile(mappe / navn)["writer_config"]["rendition_metadata"]["tekstaar_regel"]
        assert regel["aktiv"] is False
        assert "1400-tallet" in regel["begrundelse"] and "2026-12-04" in regel["afgjort"]

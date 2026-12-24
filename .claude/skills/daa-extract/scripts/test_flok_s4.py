"""Tests for flok_s4.py — kun opdigtede personer og datoer (repoet er offentligt)."""
from __future__ import annotations

import pytest

import build_import_manifest as bim
import build_source_evidence_manifest as sem
import flok_s1
import flok_s4
from evidence_runner import sha256_text
from test_segment_flok import RETTELSER_FORTL, TEKST, TEKST_FORTL

AELDRE = TEKST.replace("Indledning om slægten.\n", "Indledning om slægten. En ældre Bog giver\nfølgende Række:\nAage (1301), Fader til\nBent (1340).\n")
LED = [{"adresse": "I.1", "linjenumre": [5, 5], "pdfsider": [10]}, {"adresse": "I.2", "linjenumre": [6, 6], "pdfsider": [10]}]
# Prøveteksten har sidetal på side 10.
assert AELDRE.split("\n")[4].startswith("Aage") and AELDRE.split("\n")[5].startswith("Bent")


FORTL = {"form": "fortloebende", "rettelser": RETTELSER_FORTL}


def byg(tekst=TEKST, indledning=(), behold=None, formvalg=None, koder=("A", "B"), **over):
    formvalg = formvalg or {}
    r = flok_s1.s1_poster(tekst, list(indledning), slaegtskode="PX", behold_bindestreg=behold, **formvalg)
    s1 = sem.build_manifest({"raw_text_sha256": r["kildetekst_sha256"], "source_id": 7, "profile_id": "px", "profile_sha256": "0" * 64,
                             "segment_version": "px", "expected_counts": {"source_evidence": len(r["poster"]), "person_creates": 0},
                             "writer_config": {}}, r["kildetekst"].encode(), r["poster"])
    koder = (["I"] if indledning else []) + list(koder)
    d = {"verificeret": tekst, "indledning": list(indledning), "slaegtskode": "PX", "behold_bindestreg": behold,
         "source_evidence_manifest": s1,
         "header_profile": {"source_id": 7, "raw_text_sha256": r["kildetekst_sha256"],
                            "header_profile": {"grammar": "flok", "entry_codes": koder, "run_key": "px-overskrifter"}},
         "structure_profiles": [{"source_id": 7, "struktur": {"slaegt": {"slug": "px"}, "linjer": [{"kode": k} for k in koder]}}]}
    return flok_s4.build_preview(**{**d, **formvalg, **over}), r["kildetekst"]


def dele(preview):
    h = {e["grundlag"]["header"]["element_id"]: e["grundlag"]["header"] for e in preview["elementer"] if e["dependency_class"] == "header_evidence"}
    return h, {e["noegle"]["record_key"]: e["grundlag"] for e in preview["elementer"] if e["dependency_class"] == "record_placement"}


def sti(h, g):
    return [h[i]["verbatim_text"] for i in g["section_path"]]


def test_hver_post_faar_bogens_overskrifter():
    preview, tekst = byg()
    h, p = dele(preview)
    assert len(p) == 8 and all(set(g) == bim.PLACERING_NOEGLER for g in p.values())
    assert sti(h, p["PX-A.1.0-U"]) == ["A.", "Første Slægtled."]
    assert sti(h, p["PX-A.3.II-2b"]) == ["A.", "Tredje Slægtled.", "II.", "af andet Ægteskab med Ida Opdigtet:"]
    assert sti(h, p["PX-B.1.0-U"]) == ["B.", "Første Slægtled."]
    for x in h.values():
        assert tekst[x["char_from"]:x["char_to"]] == x["verbatim_text"] and x["verbatim_sha256"] == sha256_text(x["verbatim_text"])


def test_numre_led_og_flok():
    _, p = dele(byg()[0])
    felter = ("entry_code", "printed_number", "generation_local", "generation_global", "generation_label_raw", "kuld_label")
    assert [p["PX-A.1.0-U"][f] for f in felter] == ["A", None, 1, None, "Første", None]
    assert [p["PX-A.3.II-2a"][f] for f in felter] == ["A", "2a", 3, None, "Tredje", "II"]


def test_aeldre_foelge_faar_sin_egen_linje():
    h, p = dele(byg(AELDRE, LED)[0])
    for noegle, led in (("PX-I.1.0-U", 1), ("PX-I.2.0-U", 2)):
        assert (p[noegle]["entry_code"], p[noegle]["generation_local"], p[noegle]["generation_label_raw"]) == ("I", led, None)
        assert sti(h, p[noegle]) == ["En ældre Bog giver følgende Række:"]
    assert sti(h, p["PX-A.1.0-U"]) == ["A.", "Første Slægtled."]


def test_fortloebende_linjer_med_romertal():
    """Linje I er her en almindelig linje, og en flok med samme tal er ikke en linje."""
    preview, tekst = byg(TEKST_FORTL, behold=[], formvalg=FORTL, koder=("I", "II"))
    h, p = dele(preview)
    assert len(p) == 12 and sti(h, p["PX-I.1.0-U"]) == ["I.", "Første Slægtled."]
    assert sti(h, p["PX-I.3.I-1"]) == ["I.", "Tredje Slægtled", "I.", "af første Ægteskab med Else Fiktiv:"]
    assert sti(h, p["PX-I.3.II-U"]) == ["I.", "Tredje Slægtled", "II."]
    assert sti(h, p["PX-II.2.0-2"]) == ["II.", "Andet Slægtled."]
    # Stamfaderen i linje II står uden »Første Slægtled.« over sig.
    assert sti(h, p["PX-II.1.0-U"]) == ["II."]
    assert (p["PX-II.1.0-U"]["generation_local"], p["PX-II.1.0-U"]["generation_label_raw"]) == (1, None)
    for x in h.values():
        assert " ".join(tekst[x["char_from"]:x["char_to"]].split()) == x["verbatim_text"]


def test_med_samlede_ord():
    h, p = dele(byg(behold=[])[0])
    assert len(p) == 8 and sti(h, p["PX-A.2.0-2"]) == ["A.", "Andet Slægtled."]


def test_foelge_uden_indledende_saetning_stopper():
    with pytest.raises(flok_s4.FlokS4Fejl, match="^FLOK_S4_FOELGE_UDEN_INDLEDNING$"):
        byg(AELDRE.replace("Række:", "Række."), LED)


def test_uenighed_med_opdeleren_stopper(monkeypatch):
    rigtig = flok_s4.overskrifter
    monkeypatch.setattr(flok_s4, "overskrifter", lambda v, r, form: [x for x in rigtig(v, r, form) if x[0] != "aegteskab"])
    with pytest.raises(flok_s4.FlokS4Fejl, match="^FLOK_S4_OVERSKRIFT_UENIG PX-A.3.II-1$"):
        byg()


def test_forkert_kildetekst_linjer_eller_poster_stopper():
    profil = {"source_id": 7, "raw_text_sha256": "0" * 64, "header_profile": {"grammar": "flok", "entry_codes": ["A", "B"], "run_key": "px"}}
    with pytest.raises(flok_s4.FlokS4Fejl, match="^FLOK_S4_KILDETEKST_AFVIGER$"):
        byg(header_profile=profil)
    with pytest.raises(flok_s4.FlokS4Fejl, match="^FLOK_S4_LINJER_AFVIGER$"):
        byg(structure_profiles=[{"source_id": 7, "struktur": {"slaegt": {"slug": "px"}, "linjer": [{"kode": "A"}]}}])
    with pytest.raises(flok_s4.FlokS4Fejl, match="^FLOK_S4_POSTER_AFVIGER$"):
        byg(slaegtskode="PY")

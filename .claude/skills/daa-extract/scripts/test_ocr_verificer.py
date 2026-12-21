"""Tests for ocr_verificer.py — kun opdigtede linjer (repoet er offentligt)."""
from __future__ import annotations

import pytest

import ocr_verificer as ov


def _rapport():
    r = lambda nr, k, m1, m2, ab, kat=(): {"nr": nr, "klasse": k, "kategorier": list(kat),
                                            "linjer": {"m1": m1, "m2": m2, "abbyy": ab}}
    return {"pivot": "m1", "vidner": ["m1", "m2", "abbyy"], "sider": {"7": {"raekker": [
        r(0, "enige", "{sp:Ole} f. 1801", "{sp:Ole} f. 1801", "O l e f. 1801"),
        r(1, "modeller_mod_abbyy", "† 1850:", "† 1850:", "t 1850;", ["kors", "tegnsaetning"]),
        r(2, "flertal", "i Oldenborg", "i Oldenburg", "i Oldenborg", ["bogstaver"]),
        r(3, "enige", "g. 1825 m.", "g. 1825 m.", "g. 1825 m."),
    ]}}}


NOEGLE = {"ark_sha256": "abc", "valg": {"s7-r2": {"a": ["m1", "abbyy"], "b": ["m2"]},
                                         "s7-r3": {"laesning": ["m1"], "triage": "enige"}}}


def test_verificer_bygger_tekst_og_maaler():
    afg = {"ark_sha256": "abc", "svar": [
        {"id": "s7-r2", "type": "afgoer", "valg": "a", "tekst": "i Oldenborg"},
        {"id": "s7-r3", "type": "guld", "valg": "egen", "tekst": "g. 1826 m."},
    ]}
    sider, m = ov.verificer(_rapport(), NOEGLE, afg)
    assert sider["7"] == ["{sp:Ole} f. 1801", "† 1850:", "i Oldenborg", "g. 1826 m."]
    assert m["status"] == {"enige": 1, "auto": 1, "afgjort": 1, "guld_fejl": 1}
    assert m["vidner"]["m2"]["linjer_med_fejl"] == 2  # Oldenburg + guld-fejlen
    assert m["vidner"]["abbyy"]["kategorier"]["kors"] == 1
    assert [t["vidne"] for t in m["troevaerdige_modelfejl"]] == ["m2", "m1", "m2"]
    assert m["guld"]["tjekket"] == 1 and m["guld"]["fejl"] == 1
    assert m["guld"]["fund"] == [{"id": "s7-r3", "triage": "enige", "stikproeve": "vaegtet",
                                  "accepteret": "g. 1825 m.", "rigtig": "g. 1826 m."}]
    assert m["guld"]["stikproever"]["vaegtet"] == {"tjekket": 1, "fejl": 1, "pulje": None, "oevre_95": 1.0}


def test_uafgjort_beholder_pivot_og_maales_ikke():
    afg = {"ark_sha256": "abc", "svar": [{"id": "s7-r2", "type": "afgoer", "valg": "tvivl"}]}
    sider, m = ov.verificer(_rapport(), NOEGLE, afg)
    assert sider["7"][2] == "i Oldenborg"
    assert m["status"]["uafgjort"] == 1 and m["status"]["guld_uafgjort"] == 1
    assert m["vidner"]["m2"]["linjer_med_fejl"] == 0


def test_egen_laesning_bevares_ordret_og_tvivl_flages():
    afg = {"ark_sha256": "abc", "svar": [
        {"id": "s7-r2", "type": "afgoer", "valg": "egen", "tekst": "i Olden⟨?⟩borg (?)"}]}
    sider, m = ov.verificer(_rapport(), NOEGLE, afg)
    assert sider["7"][2] == "i Olden⟨?⟩borg (?)"
    assert m["status"]["egen_tvivl"] == 1


def test_tvivlsmarkering_fjernes_ved_bekraeftelse():
    assert ov.ren("f. ⟨?1801⟩ i {sp:Ole}") == "f. 1801 i {sp:Ole}"


def test_raa_ocr_form():
    assert ov.raa_ocr_form("Mar­") == ["bloedt_bindestreg"]
    assert ov.raa_ocr_form("1. H a n s J e n s e n til Lund") == ["spatiering_uden_markering"]
    assert ov.raa_ocr_form("1. {sp:Hans Jensen} til Lund, f. 2 Maj i K. — B.") == []


def test_oevre_graense():
    assert ov.oevre_graense(0, 40) == pytest.approx(0.0722, abs=1e-3)   # »3/n-reglen« ≈ 0,075
    assert ov.oevre_graense(0, 100) == pytest.approx(0.0295, abs=1e-3)
    assert ov.oevre_graense(2, 100) == pytest.approx(0.0616, abs=2e-3)
    assert ov.oevre_graense(0, 0) is None


def test_saml_ark_og_stikproever_pr_ark():
    n1 = {"ark_sha256": "abc", "valg": {"s7-r2": {"a": ["m1", "abbyy"], "b": ["m2"]}}}
    n2 = {"ark_sha256": "def", "valg": {"s7-r3": {"laesning": ["m1"], "triage": "enige",
                                                   "stikproeve": "uvaegtet", "pulje": 2}}}
    a1 = {"ark_sha256": "abc", "svar": [{"id": "s7-r2", "type": "afgoer", "valg": "a", "tekst": "i Oldenborg"}]}
    a2 = {"ark_sha256": "def", "svar": [{"id": "s7-r3", "type": "guld", "valg": "stemmer", "tekst": "g. 1825 m."}]}
    noegle, afg = ov.saml_ark([(n1, a1), (n2, a2)])
    sider, m = ov.verificer(_rapport(), noegle, afg)
    assert sider["7"][2:] == ["i Oldenborg", "g. 1825 m."]
    assert m["guld"]["stikproever"]["uvaegtet"]["tjekket"] == 1
    assert m["guld"]["stikproever"]["uvaegtet"]["pulje"] == 2
    with pytest.raises(ov.VerificerError, match="ARK_SHA_AFVIGER"):
        ov.saml_ark([(n1, a2)])
    with pytest.raises(ov.VerificerError, match="DOBBELT_KORT"):
        ov.saml_ark([(n1, a1), (n1, a1)])


def test_forkert_ark_afvises():
    with pytest.raises(ov.VerificerError, match="ARK_SHA_AFVIGER"):
        ov.verificer(_rapport(), NOEGLE, {"ark_sha256": "xyz", "svar": []})

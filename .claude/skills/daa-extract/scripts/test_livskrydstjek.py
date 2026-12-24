"""Tests for livskrydstjek.py — opdigtede poster, delt af den rigtige opdeling."""
from __future__ import annotations

from livskrydstjek import mangler, uafklarede
from segment_flok import livsstatus

EGEN = "Ole Prøve, f. 1640 † 1699; g. 1670 m. Else Fiktiv, f. 1650 † 1710."
UDEN_DOED = "Ole Prøve, f. 1640; g. 1670 m. Else Fiktiv, f. 1650 † 1710."


def post(tekst):
    return {"tekst": tekst, "liv": livsstatus(tekst)}


def c(praedikat, vaerdi, persona="p"):
    return {"clause_ordinals": [1], "predicate": praedikat, "value": vaerdi, "confidence": 1.0, "source_persona_id": persona}


NAVN = c("person.name", "Ole Prøve")


def test_ens_giver_intet():
    claims = [NAVN, c("person.birth", "f. 1640"), c("person.death", "† 1699")]
    assert uafklarede(claims, post(EGEN)) == set() and mangler(claims, post(EGEN)) == []


def test_aegtefaelles_doed_paa_hovedpersonen_er_uafklaret():
    assert uafklarede([NAVN, c("person.birth", "f. 1640"), c("person.death", "† 1710")], post(UDEN_DOED)) == {2}
    assert uafklarede([c("person.burial", "begr. 1710")], post(UDEN_DOED)) == {0}


def test_forbyttet_doedsaar_er_uafklaret():
    assert uafklarede([c("person.death", "† 1710")], post(EGEN)) == {0}


def test_forbyttet_foedselsaar_er_uafklaret():
    assert uafklarede([c("person.birth", "f. 1650")], post(EGEN)) == {0}


def test_foedsel_uden_aarstal_i_opdelingen_er_uafklaret():
    assert uafklarede([c("person.birth", "f. 1640")], post("Ole Prøve † 1699.")) == {0}


def test_manglende_oplysninger_meldes():
    assert mangler([NAVN], post(EGEN)) == ["MANGLER_DOED", "MANGLER_FOEDSEL"]


def test_claims_om_andre_roeres_ikke():
    claims = [c("event.marriage", {"raw": "g. 1670", "normalized": None}, None), c("person.death", "† 1710", None)]
    assert uafklarede(claims, post(UDEN_DOED)) == set()


def test_et_kors_der_kan_vaere_en_andens_er_uafklaret():
    """Sen fødsel og ét kors uden årstal af egen fødsel: opdelingen og modellen kan læse den samme fejl."""
    p = post(EGEN)
    p["liv"]["kun_doedskors"] = True
    assert uafklarede([c("person.death", "† 1699")], p) == {0}

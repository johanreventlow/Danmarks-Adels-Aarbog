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


def test_gammel_post_bekraeftes_af_en_enklere_laesning():
    # Den stramme læsning kender ikke »preussisk«, »her« eller »falden«; i en post, hvor alle årstal er senest 1850, kan ingen leve.
    for tekst, praedikat, vaerdi, forkert in (
        ("2. Ole Prøve til Prøvegaard, f. 6 Maj 1692 i Prøveby, preussisk Lieutenant. [Testby.]", "person.birth", "f. 6 Maj 1692", "f. 6 Maj 1693"),
        ("5. Per Prøve, f. 7 Jan. 1710; 1725 immatr. i Testby, 1728 i Prøveby † her 17 Aug. 1732.", "person.death", "† her 17 Aug. 1732", "† 1728"),
        ("3. Per Prøve, falden ved Prøvebjerg 10 Okt. 1471.", "person.death", "falden ved Prøvebjerg 10 Okt. 1471", "falden 1417"),
    ):
        p = post(tekst)
        assert uafklarede([c(praedikat, vaerdi)], p) == set(), tekst
        assert uafklarede([c(praedikat, forkert)], p) == {0}, tekst


def test_nyere_post_beholder_den_stramme_laesning():
    assert uafklarede([c("person.birth", "f. 6 Maj 1892")], post("2. Ole Prøve, f. 6 Maj 1892 i Prøveby, preussisk Lieutenant.")) == {0}
    assert uafklarede([c("person.death", "† her 1732")], post("2. Ole Prøve † her 1732; Gaarden solgtes 1851.")) == {0}


def test_gammel_post_med_tvivl_eller_en_anden_person_er_uafklaret():
    for tekst, vaerdi in (
        ("2. Ole Prøve, solgte Godset med sin Hustru Else Fiktiv † her 1360.", "† her 1360"),          # hvem døde?
        ("2. Ole Prøve † her 21 Sept. 1690(?).", "† her 21 Sept. 1690(?)"),
        ("2. Ole Prøve † her 1690, efter andre falden 1692.", "† her 1690"),                              # to mærker
        ("2. Ole Prøve † her 1608 eller 1609.", "† her 1608 eller 1609"),
        ("2. Ole Prøve, boede her; gift 1670 m. Else Fiktiv † her 1710.", "† her 1710"),                 # efter vielsen
    ):
        assert uafklarede([c("person.death", vaerdi)], post(tekst)) == {0}, tekst

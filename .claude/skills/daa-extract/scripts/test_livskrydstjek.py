"""Tests for livskrydstjek.py — opdigtede poster, delt af den rigtige opdeling."""
from __future__ import annotations

import livskrydstjek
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


def _aar(praedikat, tekst, vaerdi):
    return livskrydstjek._gammel_post_aar(praedikat, tekst, vaerdi)


def test_en_navngiven_andens_doed_bekraeftes_ikke():
    for tekst, vaerdi in (
        ("3. Ole Prøve, overtog Gaarden, da Per Fiktiv døde 1651.", "døde 1651"),
        ("3. Ole Prøve, dræbte 1650 Per Fiktiv, der døde 1651.", "døde 1651"),
        ("3. Ole Prøve, bor paa Prøvegaard, hvor Oberst Per Fiktiv faldt 1650.", "faldt 1650"),
        ("3. Ole Prøve, tjente Per Fiktiv, der † 1651.", "† 1651"),
        ("3. Ole Prøve, Broder til Per Fiktiv † 1651.", "† 1651"),
        ("3. Ole Prøve, vel den Ole Prøve, der ejede Gaarden † 1651.", "† 1651"),
        ("3. Ole Prøve, faldt 1651 i Unaade.", "faldt 1651"),
        ("3. Ole Prøve, var død før 1651.", "død før 1651"),
        ("3. Ole Prøve, nævnes ikke som død 1651.", "død 1651"),
        ("3. Ole Prøve, Arving efter Per Fiktiv, falden 1651.", "falden 1651"),
        ("3. Ole Prøve, arvede Gaarden efter Per Fiktiv † her 1629.", "† her 1629"),
        ("3. Ole Prøve, arvede Gaarden efter Per † her 1629.", "† her 1629"),
        ("3. Ole Prøve, efterfulgte Per Fiktiv, død 1650.", "død 1650"),
        ("3. Ole Prøve, hvis Ven Per Fiktiv, henrettet 1650, var Ejer.", "henrettet 1650"),
        ("3. Ole Prøve, solgt til Per von Fiktiv, dræbt 1651 ved Testby.", "dræbt 1651 ved Testby"),
        ("3. Ole Prøve, ihjelslog 1650 Per Fiktiv.", "ihjelslog 1650"),
        ("3. Ole Prøve, falden i Unaade 1651.", "falden i Unaade 1651"),
    ):
        assert _aar("person.death", tekst, vaerdi) is None, tekst
    assert _aar("person.death", "3. Else Prøve, indskr. i Testby Kloster † her 1712.", "† her 1712") == 1712      # et sted er ikke en person
    assert _aar("person.death", "3. Ole Prøve, ihjelslagen 1650.", "ihjelslagen 1650") == 1650
    assert _aar("person.death", "3. Ole Prøve, falden 1651 ved Prøveby.", "falden 1651") == 1651
    assert _aar("person.death", "3. Ole Prøve, var Major og døde 1651.", "døde 1651") is None          # koster lidt, men er sikkert
    assert _aar("person.death", "3. Ole Prøve (Broder til Per Fiktiv) † 1651.", "† 1651") == 1651       # parentesen er ikke afsnittets


def test_tvivl_og_intervaller_bekraeftes_ikke():
    for hale in ("maaske † 1651", "vist † 1651", "† vist 1651", "† siges 1651", "† 1651 el. 52", "† 1651/52", "† 1651—52", "† mellem 1651 og 60", "† m. 1651 og 60",
                 "† 1651 (efter andre 52)", "† 1651 (1652)", "† 1651, efter andre 1649", "† 1651, rettere 1652", "† 1651 1652"):
        tekst = f"3. Ole Prøve, {hale}."
        assert _aar("person.death", tekst, hale) is None and _aar("person.death", tekst, "† 1651") is None, tekst
    assert _aar("person.birth", "3. Ole Prøve, vistnok f. 1651, Major.", "f. 1651") is None


def test_et_aar_der_ikke_kan_laeses_kan_vaere_sent():
    for sent in ("f. 12/3 98", "Løjtnant 19I4", "Løjtnant 1 914", "Student 16..", "Student '98"):
        assert _aar("person.death", f"3. Ole Prøve, {sent}; Major † her 1650.", "† her 1650") is None, sent
    assert _aar("person.death", "3. Ole Prøve, Major † her 1850.", "† her 1850") == 1850
    assert _aar("person.death", "3. Ole Prøve, Major † her 1850; Gaarden solgt 1851.", "† her 1850") is None


def test_modellens_vaerdi_skal_staa_ved_maerket_med_sit_forbehold():
    assert _aar("person.death", "3. Ole Prøve † før 1651.", "† 1651") is None
    assert _aar("person.death", "3. Ole Prøve † her 12 Maj 1651.", "† 3 Juni 1651") is None
    assert _aar("person.death", "3. Ole Prøve, Major 1651 † her 1651.", "Major 1651") is None
    assert _aar("person.death", "3. Ole Prøve † før 1651.", "† før 1651") == 1651


def test_tvivl_lige_efter_aaret_og_aarstal_med_to_cifre_stopper():
    for praedikat, tekst, vaerdi in (
        ("person.death", "3. Ole Prøve, f. 1622 † 1680, efter Gravstenen 1681.", "† 1680"),
        ("person.birth", "3. Ole Prøve, f. 1622; ifølge Kirkebogen 1623.", "f. 1622"),
        ("person.death", "3. Else Prøve, Stiftsdame i Testby 1 Maj 14, opkaldt efter Else Fiktiv † her 1850.", "† her 1850"),
        ("person.death", "3. Ole Prøve, Fændrik 12 Marts 98 † her 1700.", "† her 1700"),
    ):
        assert _aar(praedikat, tekst, vaerdi) is None, tekst
    assert _aar("person.birth", "3. Ole Prøve, f. 1622 i Testby † 1680, bis. i Prøveby(?).", "f. 1622 i Testby") == 1622      # tvivlen er om begravelsen


def test_en_andens_aar_bekraeftes_ikke_ad_nogen_af_de_to_veje():
    """Gennem `uafklarede`: siger den ene læsning nej, må den anden ikke sige ja til det samme."""
    for praedikat, tekst, vaerdi in (
        ("person.death", "3. Ole Prøve, arvede Gaarden efter Per Fiktiv † her 1629.", "† her 1629"),
        ("person.death", "3. Ole Prøve, arvede Gaarden efter Per Fiktiv † 1629.", "† 1629"),
        ("person.death", "3. Else, opkaldt efter Ida Fiktiv † 1890.", "† 1890"),
        ("person.death", "3. Else Prøve opkaldt efter Ida Fiktiv † her 1820.", "† her 1820"),
        ("person.death", "3. Else, 1901 opkaldt efter Ida Fiktiv † 1890.", "† 1890"),                   # navnet står i det sidste daterede led
        ("person.death", "3. Else, f. 12 Maj 30, opkaldt efter Ida Fiktiv † 1890.", "† 1890"),
        ("person.death", "3. Else, f. 12/3 30 † 1890.", "† 1890"),
        ("person.death", "3. Else, f. 12.3.30 † 1890.", "† 1890"),
        ("person.death", "3. Ole, Student 48 † 1890.", "† 1890"),
        ("person.death", "3. Ole, f. 12 maj 30, arvede Maleriet af P. Fiktiv † 1820.", "† 1820"),
        ("person.death", "3. Ole, ejer Portrættet af Oberst P. Fiktiv, falden 1629.", "falden 1629"),
        ("person.death", "3. Ole, ejer Portrættet af Per Fiktiv, Oberst, Ridder, falden 1629.", "falden 1629"),
        ("person.death", "3. Ole Prøve † 1890; Kammerherre 1931.", "† 1890"),                              # et senere årstal modsiger døden
        ("person.death", "3. Ole Prøve † her 1680, begr. sst., efter Gravstenen 1690.", "† her 1680"),
        ("person.death", "3. Ole Prøve † 1650, levede 1670.", "† 1650"),
        ("person.death", "3. Else, opkaldt efter Ida Fiktiv, f. 1820 † 1890.", "† 1890"),                 # den andens fødselsår begynder ikke et nyt led
        ("person.death", "3. Else, opkaldt efter Ida Fiktiv, 1840 Stiftsdame i Testby, † 1890.", "† 1890"),
        ("person.death", "3. Ole, ejer Portrættet af Oberst Per Fiktiv, 1848 Kommandant i Testby, falden 1849.", "falden 1849"),
        ("person.death", "3. Ole, hos Prins Per Fiktiv, 1850 Major † 1890.", "† 1890"),                   # uden eget fødselsår er karrieren ikke nok
        ("person.death", "3. Else, opkaldt efter Ida Fiktiv † 1890.", "†"),                                # modellen udelod året
        ("person.death", "3. Else, opkaldt efter Ida Fiktiv † i Testby 1890.", "† i Testby"),
        ("person.death", "3. Ole Prøve, 1864 Major † 1890; g. 1945 m. Eva Digt.", "† 1890"),
        ("person.death", "3. Ole Prøve, 1864 Major † 1890; g. 1945 m. Eva Digt.", "†"),
        ("person.death", "3. Ole Prøve † 1890; Kammerherre 1931.", "†"),
        ("person.death", "3. Ole Prøve † i Testby; g. 1945 m. Eva Digt.", "† i Testby"),
        ("person.death", "3. Else Prøve (f. 1930) † 1890.", "† 1890"),
        ("person.death", "3. Ole, ejer Maleriet af Chr. Fiktiv † 1890.", "† 1890"),
        ("person.death", "3. Ole, ejer Maleriet af Fiktiv † 1890.", "† 1890"),
        ("person.death", "3. Ole Prøve ejer Maleriet af Per Fiktiv † 1890.", "† 1890"),
        ("person.death", "3. Ole, faldt i Vandet, reddet af Per Fiktiv † 1890.", "† 1890"),
        ("person.birth", "3. Else, opkaldt efter Ida Fiktiv, f. 1820.", "f. 1820"),
        ("person.burial", "3. Ole, arvede Gaarden efter Per Fiktiv, begr. 1629.", "begr. 1629"),
    ):
        assert uafklarede([c(praedikat, vaerdi)], post(tekst)) == {0}, tekst


def test_en_karriere_med_navne_koster_ikke_et_kort():
    for tekst, vaerdi in (
        ("3. Ole Prøve, f. 1822 i Testby, Adjutant hos Prins Per Fiktiv, 1850 Major, 5 Okt. 1857 Oberst † 1880 i Testby.", "† 1880 i Testby"),
        ("3. Ole Prøve, f. 1822 i Testby † 1880 i Testby, bis. 1881.", "† 1880 i Testby"),
    ):
        assert uafklarede([c("person.death", vaerdi)], post(tekst)) == set(), tekst

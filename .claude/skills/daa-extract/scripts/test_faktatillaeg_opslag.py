"""Opslag af godser, organisationer og steder (7b L2/L3, opgave 4). Alle navne og steder er opdigtede."""
from __future__ import annotations

import json
import random
from pathlib import Path

import pytest

import faktatillaeg_opslag as o


def gods(id_, navn, slags="gård", sted=None, sammenlagt_i=None):
    return {"id": id_, "navn": navn, "slags": slags, "sted": sted, "sammenlagt_i": sammenlagt_i}


def org(id_, navn, slags=None):
    return {"id": id_, "navn": navn, "slags": slags}


def sted(id_, *former):
    return {"id": id_, "former": list(former)}


def udtraek(godser=(), organisationer=(), steder=()):
    return {"godser": list(godser), "organisationer": list(organisationer), "steder": list(steder)}


def svar(udfald, ids=(), ligner=(), modstrid=None):
    return {"udfald": udfald, "ids": list(ids), "ligner": list(ligner), "modstrid": modstrid}


def slaa_gods(navn, *godser, bogsted=None):
    return o.slaa_gods_op(navn, bogsted, udtraek(godser=godser))


# ---------------------------------------------------------------- gods: navnet


@pytest.mark.parametrize("bog, db", [
    ("Prøvegaard", "Prøvegaard"),
    ("PRØVEGAARD", "prøvegaard"),
    ("Prøvegaard (Testø)", "Prøvegaard"),
    ("Prøvegaard", "Prøvegaard (Opdigt S.)"),  # stedet står i en parentes i databasen
    ("til Prøvegaard", "Prøvegaard"),
    ("Prøvegaard", "til Prøvegaard"),
    ("Prøvegaard", "Prøvegaard 1700-10"),
    ("Prøvegaard", "Prøve\u00adgaard"),  # blød bindestreg
    ("Prøve\u2011Holm", "Prøve-Holm"),  # to slags bindestreg
])
def test_samme_navn_er_et_hit(bog, db):
    assert slaa_gods(bog, gods(4, db)) == svar("et_hit", [4])


def test_kombinerede_tegn_er_samme_navn():
    assert slaa_gods("Prøvegård", gods(4, "Prøvega\u030ard")) == svar("et_hit", [4])


def test_intet_gods():
    assert slaa_gods("Prøvegaard", gods(4, "Opdigtsholm")) == svar("ingen")
    assert slaa_gods("Prøvegaard") == svar("ingen")


def test_raekke_uden_navn_og_tomt_navn_rammer_aldrig():
    assert slaa_gods("Prøvegaard", gods(4, None), gods(5, "")) == svar("ingen")
    assert slaa_gods("", gods(4, None), gods(5, "")) == svar("ingen")


# ---------------------------------------------------------------- gods: to muligheder


def test_to_gaarde_med_samme_navn_er_flere_ogsaa_naar_stedet_passer_paa_den_ene():
    godser = [gods(4, "Prøvegaard", sted="Opdigt S."), gods(5, "Prøvegaard", sted="Tænkt S.")]
    assert slaa_gods("Prøvegaard", *godser, bogsted="Opdigt S.") == svar("flere", [4, 5])


def test_parentes_i_bogen_vaelger_ikke_mellem_to_gaarde():
    godser = [gods(4, "Prøvegaard (Testø)"), gods(5, "Prøvegaard (Opdigtland)")]
    assert slaa_gods("Prøvegaard (Testø)", *godser) == svar("flere", [4, 5])


def test_gaard_og_grevskab_med_samme_navn_er_flere():
    godser = [gods(4, "Prøve"), gods(5, "Grevskabet Prøve", slags="grevskab")]
    assert slaa_gods("Prøve", *godser) == svar("flere", [4, 5])
    assert slaa_gods("Grevskabet Prøve", *godser) == svar("flere", [4, 5])


@pytest.mark.parametrize("anden", [
    "Prøvegaard, Opdigt H.",
    "Prøvegaard ved Søen",
    "Prøvegaard med Opdigtsholm",
    "Prøvegaard sammen med Opdigtsholm",
])
def test_samme_navn_med_tilfoejelse_er_en_anden_mulighed(anden):
    assert slaa_gods("Prøvegaard", gods(4, "Prøvegaard"), gods(5, anden)) == svar("flere", [4, 5])


@pytest.mark.parametrize("db", [
    "Prøvegaard, Opdigt H.",
    "Prøvegaard ved Søen",
    "Prøvegaard med Opdigtsholm",
    "Grevskaberne Prøvegaard og Opdigtsholm",
])
def test_navn_med_tilfoejelse_alene_ligner_kun(db):
    assert slaa_gods("Prøvegaard", gods(4, db)) == svar("ingen", ligner=[4])


def test_bogens_tilfoejelse_ligner_kun():
    assert slaa_gods("Prøvegaard ved Søen", gods(4, "Prøvegaard")) == svar("ingen", ligner=[4])


def test_led_i_en_liste_ligner_kun():
    assert slaa_gods("Opdigtsholm", gods(4, "Prøvegaard og Opdigtsholm")) == svar("ingen", ligner=[4])
    assert slaa_gods("Opdigtsholm", gods(4, "Prøvegaard med Opdigtsholm")) == svar("ingen", ligner=[4])


# ---------------------------------------------------------------- gods: næsten ens


@pytest.mark.parametrize("bog, db", [
    ("Prøvegård", "Prøvegaard"),
    ("Prøvegaard", "Prøwegaard"),
    ("Opdigtsholm", "Opdigtholm"),
])
def test_naesten_ens_navne_ligner_men_rammer_ikke(bog, db):
    assert slaa_gods(bog, gods(4, db)) == svar("ingen", ligner=[4])


@pytest.mark.parametrize("bog, db", [
    ("Øster Prøvegaard", "Vester Prøvegaard"),
    ("Nørre Prøvegaard", "Sønder Prøvegaard"),
    ("Øster Prøvegaard", "Prøvegaard"),
    ("Prøvegaard", "Øster Prøvegaard"),
])
def test_oester_vester_noerre_soender_er_ikke_samme_gaard(bog, db):
    assert slaa_gods(bog, gods(4, db))["udfald"] == "ingen"


def test_to_gaarde_i_et_retningspar_rammer_hver_sin():
    godser = [gods(4, "Øster Prøvegaard"), gods(5, "Vester Prøvegaard")]
    assert slaa_gods("Øster Prøvegaard", *godser) == svar("et_hit", [4])
    assert slaa_gods("Vester Prøvegaard", *godser) == svar("et_hit", [5])


@pytest.mark.parametrize("bog, db", [
    ("Prøvegaard Gods", "Prøvegaard"),
    ("Lensgrevskabet Prøve", "Prøve"),
    ("Prøve Grevskab", "Grevskabet Prøve"),
    ("Prøve", "Hovedgården Prøve"),
    ("Prøve Slot", "Prøve Gods"),
    ("Herregaarden Prøve", "Prøve Len"),
    ("Prøve", "Prøve Gods ved Søen"),
])
def test_ens_uden_art_ord_ligner_men_rammer_ikke(bog, db):
    assert slaa_gods(bog, gods(4, db)) == svar("ingen", ligner=[4])


@pytest.mark.parametrize("bog, db", [
    ("Hovedgården", "Prøvegaard"),
    ("Hovedgården", "Gården"),
    ("Slottet", "Godset"),
    ("Prøve", "Grevskabet"),
    ("Øster Gård", "Vester Gård"),
    ("Prøve Gods", "Opdigt Gods"),
])
def test_art_ord_alene_ligner_ingenting(bog, db):
    assert slaa_gods(bog, gods(4, db)) == svar("ingen")


# ---------------------------------------------------------------- gods: sammenlagt og ikke_gods


def test_sammenlagt_gods_giver_den_overlevende():
    godser = [gods(4, "Gammel Prøvegaard", sammenlagt_i=9), gods(9, "Opdigtsholm")]
    assert slaa_gods("Gammel Prøvegaard", *godser) == svar("et_hit", [9])


def test_sammenlagt_og_overlevende_med_samme_navn_er_et_hit():
    godser = [gods(4, "Prøvegaard", sammenlagt_i=9), gods(9, "Prøvegaard")]
    assert slaa_gods("Prøvegaard", *godser) == svar("et_hit", [9])


def test_ligner_peger_paa_den_overlevende():
    godser = [gods(4, "Prøvegaard", sammenlagt_i=9), gods(9, "Opdigtsholm")]
    assert slaa_gods("Prøvegård", *godser) == svar("ingen", ligner=[9])


def test_ikke_gods():
    assert slaa_gods("Prøvepalæ", gods(4, "Prøvepalæ", slags="ikke_gods")) == svar("ikke_gods", ligner=[4])
    to = [gods(4, "Prøvepalæ", slags="ikke_gods"), gods(5, "Prøvepalæ", slags="ikke_gods")]
    assert slaa_gods("Prøvepalæ", *to) == svar("ikke_gods", ligner=[4, 5])


def test_ikke_gods_og_en_gaard_med_samme_navn_er_flere():
    godser = [gods(4, "Prøvegaard", slags="ikke_gods"), gods(5, "Prøvegaard")]
    assert slaa_gods("Prøvegaard", *godser) == svar("flere", [5], ligner=[4])
    godser.append(gods(6, "Prøvegaard"))
    assert slaa_gods("Prøvegaard", *godser) == svar("flere", [5, 6], ligner=[4])


def test_ikke_gods_foreslaas_aldrig_som_lignende():
    assert slaa_gods("Prøvegård", gods(4, "Prøvegaard", slags="ikke_gods")) == svar("ingen")


# ---------------------------------------------------------------- gods: sted


@pytest.mark.parametrize("bogsted, dbsted", [
    ("Øster Prøve S.", "Vester Prøve S."),
    ("Vester Prøve S.", "Øster Prøve S."),
    ("Nørre Prøve S.", "Sønder Prøve S."),
    ("Sønder Prøve H.", "Nørre Prøve H."),
    ("Øster Prøve S.", "Prøve S."),
    ("Prøve S.", "Nørre Prøve S."),
    ("i Øster Prøve S.", "Vester Prøve S., Opdigt H."),
    ("Øster Prøve Sogn", "Vester Prøve S."),
    ("Øster Prøve sogn", "Vester Prøve S."),
    ("Prøve S., Øster Opdigt H.", "Prøve S., Vester Opdigt H."),
    ("Prøve S. i Øster Opdigt H.", "Prøve S., Vester Opdigt H."),
    ("Opdigt H.", "Prøve S."),  # hvert sit led: kan ikke sammenlignes, så det bliver et spørgsmål
])
def test_andet_sogn_eller_herred_er_modstrid(bogsted, dbsted):
    g = gods(4, "Prøvegaard", sted=dbsted)
    assert slaa_gods("Prøvegaard", g, bogsted=bogsted) == svar("et_hit", [4], modstrid="sted")


@pytest.mark.parametrize("bogsted, dbsted", [
    ("Øster Prøve S.", "Øster Prøve S."),
    ("øster Prøve S.", "Øster Prøve S."),
    ("i Øster Prøve Sogn", "Øster Prøve S., Opdigt H."),
    ("Prøve S., Opdigt H.", "Prøve S."),
    ("Prøve S. i Opdigt H.", "Prøve S., Opdigt H."),
    ("Prøve S. og Opdigt H.", "Prøve S., Opdigt H."),
    ("Øster Prøve S.", None),  # kun bogen nævner et sted
    (None, "Vester Prøve S."),  # kun databasen nævner et sted
    ("s.st.", "Vester Prøve S."),
    ("Testø", "Vester Prøve S."),  # hverken sogn eller herred
])
def test_ingen_modstrid_naar_stederne_er_ens_eller_kun_den_ene_naevner_et(bogsted, dbsted):
    g = gods(4, "Prøvegaard", sted=dbsted)
    assert slaa_gods("Prøvegaard", g, bogsted=bogsted) == svar("et_hit", [4])


def test_sogn_i_databasens_navn_taeller():
    g = gods(4, "Prøvegaard (Vester Prøve Sogn)")
    assert slaa_gods("Prøvegaard", g, bogsted="Øster Prøve S.") == svar("et_hit", [4], modstrid="sted")


def test_sogn_i_bogens_navn_taeller():
    g = gods(4, "Prøvegaard", sted="Vester Prøve S.")
    assert slaa_gods("Prøvegaard (Øster Prøve S.)", g) == svar("et_hit", [4], modstrid="sted")


def test_forskellige_steder_i_parentes_er_modstrid():
    assert slaa_gods("Prøvegaard (Testø)", gods(4, "Prøvegaard (Opdigtland)")) == svar("et_hit", [4], modstrid="sted")
    assert slaa_gods("Prøvegaard (Testø)", gods(4, "Prøvegaard (testø)")) == svar("et_hit", [4])


@pytest.mark.parametrize("bogsted, db, dbsted", [
    ("Testø", "Prøvegaard (Opdigtland)", None),
    ("paa Testø", "Prøvegaard (Opdigtland)", None),
    ("Testø", "Prøvegaard (Prøve Sogn, Opdigtland)", None),
    ("Testø", "Prøvegaard", "Prøve S., Opdigt Amt"),
    ("Prøve S.", "Prøvegaard (Opdigtland)", None),  # sognet kan ikke holdes op mod egnen
    ("Prøve S., Testø", "Prøvegaard (Opdigtland)", "Prøve S."),
    ("Prøve S. Testø", "Prøvegaard (Opdigtland)", "Prøve S."),
    ("Prøve S. paa Testø", "Prøvegaard (Opdigtland)", "Prøve S."),
])
def test_en_anden_egn_er_modstrid(bogsted, db, dbsted):
    g = gods(4, db, sted=dbsted)
    assert slaa_gods("Prøvegaard", g, bogsted=bogsted) == svar("et_hit", [4], modstrid="sted")


@pytest.mark.parametrize("bogsted, db, dbsted", [
    ("Testø", "Prøvegaard (Testø)", None),
    ("paa testø", "Prøvegaard (Testø)", None),
    ("Opdigt Amt", "Prøvegaard", "Prøve S., Opdigt Amt"),
    ("Testø", "Prøvegaard", None),
    ("Prøve S.", "Prøvegaard (Opdigtland)", "Prøve S."),  # sognet bekræfter stedet
    ("Prøve S., Testø", "Prøvegaard (Testø)", "Prøve S."),
    ("s.st.", "Prøvegaard (Opdigtland)", None),  # aldrig et sted
    (None, "Prøvegaard (Opdigtland)", None),
])
def test_samme_egn_eller_ingen_egn_at_sammenligne_er_ikke_modstrid(bogsted, db, dbsted):
    g = gods(4, db, sted=dbsted)
    assert slaa_gods("Prøvegaard", g, bogsted=bogsted) == svar("et_hit", [4])


def test_egn_i_bogens_navneparentes_taeller_som_i_sted_delen():
    andet = gods(4, "Prøvegaard", sted="Prøve S., Opdigt Amt")
    assert slaa_gods("Prøvegaard (Testø)", andet) == svar("et_hit", [4], modstrid="sted")
    samme = gods(4, "Prøvegaard", sted="Prøve S., Testø")
    assert slaa_gods("Prøvegaard (Testø)", samme) == svar("et_hit", [4])


def test_den_sammenlagtes_egn_taeller_naar_den_overlevende_intet_har():
    godser = [gods(4, "Prøvegaard (Opdigtland)", sammenlagt_i=9), gods(9, "Opdigtsholm")]
    assert slaa_gods("Prøvegaard", *godser, bogsted="Testø") == svar("et_hit", [9], modstrid="sted")


def test_sammenlagt_sammenlignes_med_den_overlevendes_sted():
    godser = [gods(4, "Prøvegaard", sted="Øster Prøve S.", sammenlagt_i=9),
              gods(9, "Opdigtsholm", sted="Vester Prøve S.")]
    assert slaa_gods("Prøvegaard", *godser, bogsted="Øster Prøve S.") == svar("et_hit", [9], modstrid="sted")


def test_den_sammenlagtes_sted_taeller_naar_den_overlevende_intet_har():
    godser = [gods(4, "Prøvegaard", sted="Vester Prøve S.", sammenlagt_i=9), gods(9, "Opdigtsholm")]
    assert slaa_gods("Prøvegaard", *godser, bogsted="Øster Prøve S.") == svar("et_hit", [9], modstrid="sted")


# ---------------------------------------------------------------- gods: art


@pytest.mark.parametrize("bog, slags", [
    ("Grevskabet Prøve", "gård"),
    ("Baroniet Prøve", "byejendom"),
    ("Stamhuset Prøve", "gård"),
    ("Prøve", "grevskab"),
    ("Prøve", "baroni"),
    ("Prøve", "stamhus"),
])
def test_majorat_mod_ikke_majorat_er_modstrid(bog, slags):
    assert slaa_gods(bog, gods(4, "Prøve", slags=slags)) == svar("et_hit", [4], modstrid="art")


@pytest.mark.parametrize("bog, slags", [
    ("Grevskabet Prøve", "grevskab"),
    ("Grevskabet Prøve", None),  # ukendt art i databasen
    ("Prøve", None),
    ("Prøve", "byejendom"),
    ("Baroniet Prøve", "stamhus"),  # begge er majorater (planens regel)
])
def test_ingen_artsmodstrid(bog, slags):
    assert slaa_gods(bog, gods(4, "Prøve", slags=slags)) == svar("et_hit", [4])


def test_stedet_gaar_forud_for_arten():
    g = gods(4, "Prøve", sted="Vester Prøve S.")
    assert slaa_gods("Grevskabet Prøve", g, bogsted="Øster Prøve S.") == svar("et_hit", [4], modstrid="sted")


# ---------------------------------------------------------------- organisation


def slaa_org(rolle, navn, *organisationer):
    return o.slaa_organisation_op(rolle, navn, udtraek(organisationer=organisationer))


def test_organisation_med_navn():
    assert slaa_org("kaptajn", "Prøve Regiment", org(6, "prøve regiment")) == svar("et_hit", [6])


def test_med_navn_slaas_rollen_aldrig_op():
    assert slaa_org("kaptajn", "Prøve Regiment", org(6, "kaptajn")) == svar("ingen")


def test_uden_navn_bruges_rollens_navn():
    assert slaa_org("oberst", None, org(6, "Oberst")) == svar("et_hit", [6])
    assert slaa_org("oberst", None, org(6, "Prøve Regiment")) == svar("ingen")


def test_to_organisationer_med_samme_navn_er_flere():
    assert slaa_org("kaptajn", "Prøve Regiment", org(7, "Prøve Regiment"), org(6, "Prøve Regiment")) \
        == svar("flere", [6, 7])


def test_parentes_vaelger_ikke_mellem_to_organisationer():
    to = [org(6, "Prøve Regiment (Testø)"), org(7, "Prøve Regiment (Opdigtland)")]
    assert slaa_org("kaptajn", "Prøve Regiment (Testø)", *to) == svar("flere", [6, 7])


def test_organisation_med_forskellige_parenteser_ligner_kun():
    assert slaa_org("kaptajn", "Prøve Regiment (Testø)", org(6, "Prøve Regiment (Opdigtland)")) \
        == svar("ingen", ligner=[6])


@pytest.mark.parametrize("bog, db", [
    ("1. Prøve Regiment", "2. Prøve Regiment"),
    ("Prøve Regimente", "Prøve Regiment"),
])
def test_naesten_ens_organisationer_ligner_men_rammer_ikke(bog, db):
    assert slaa_org("kaptajn", bog, org(6, db)) == svar("ingen", ligner=[6])


@pytest.mark.parametrize("bog, db", [
    ("Øster Prøve Amt", "Vester Prøve Amt"),
    ("Nørre Prøve Amt", "Sønder Prøve Amt"),
])
def test_retningspar_er_to_organisationer(bog, db):
    assert slaa_org("amtmand", bog, org(6, db))["udfald"] == "ingen"
    assert slaa_org("amtmand", bog, org(6, db), org(7, bog)) == svar("et_hit", [7])


# ---------------------------------------------------------------- sted


def slaa_sted(tekst, *steder):
    return o.slaa_sted_op(tekst, udtraek(steder=steder))


def test_sted_et_hit():
    assert slaa_sted("prøvekøbing", sted(8, "Prøvekøbing"), sted(9, "Opdigtby")) == svar("et_hit", [8])


def test_sted_findes_paa_alle_sine_former():
    s = sted(8, "Prøvekøbing", "Prøve  Købing")
    assert slaa_sted("Prøve Købing", s) == svar("et_hit", [8])
    assert slaa_sted("Prøve-\nkøbing", s) == svar("et_hit", [8])


def test_to_former_paa_samme_sted_er_ikke_flere():
    assert slaa_sted("Prøvekirke", sted(8, "Prøvekirke", "Prøvekirke (Testø)")) == svar("et_hit", [8])


@pytest.mark.parametrize("bog, db", [
    ("Prøveby", "Prøveby (Testø)"),
    ("Prøveby (Testø)", "Prøveby"),
    ("Prøveby (Testø)", "Prøveby (Opdigtland)"),
])
def test_sted_med_parentes_paa_kun_den_ene_side_eller_en_anden_parentes_rammer_ikke(bog, db):
    assert slaa_sted(bog, sted(8, db)) == svar("ingen")


def test_sted_med_samme_parentes_er_et_hit():
    assert slaa_sted("prøveby (testø)", sted(8, "Prøveby (Testø)")) == svar("et_hit", [8])


def test_en_form_uden_parentes_vaelger_ikke_mellem_to_steder():
    assert slaa_sted("Prøveby", sted(8, "Prøveby"), sted(9, "Prøveby (Testø)")) == svar("flere", [8, 9])


def test_to_steder_med_samme_form_er_flere():
    assert slaa_sted("Prøveby", sted(9, "Prøveby"), sted(8, "prøveby")) == svar("flere", [8, 9])


def test_parentes_vaelger_ikke_mellem_to_steder():
    to = [sted(8, "Prøveby (Testø)"), sted(9, "Prøveby (Opdigtland)")]
    assert slaa_sted("Prøveby (Testø)", *to) == svar("flere", [8, 9])


@pytest.mark.parametrize("bog", ["ved Prøveby", "Øster Prøveby", "Prøveby Kirke", "Prøvby", ""])
def test_sted_kun_samme_form(bog):
    assert slaa_sted(bog, sted(8, "Prøveby")) == svar("ingen")


@pytest.mark.parametrize("tekst", [
    "s.st.", "s. st.", "S.St.", "smst.", "Smst.", "s.m.", "s. m.", "s.å.", "s.Å.",
    "Kirken smst.", "(s.st.)", "Prøveby, s.å.", "s.st.;",
])
def test_relative_ordlyde(tekst):
    assert slaa_sted(tekst, sted(8, "s.st.", "Prøveby")) == svar("relativ")


@pytest.mark.parametrize("tekst", ["smst", "s.st", "Husmst.", "s.stad", "Prøveby S."])
def test_ikke_relative_ordlyde(tekst):
    assert slaa_sted(tekst) == svar("ingen")


# ---------------------------------------------------------------- rækkefølgen i udtrækket


def test_svaret_afhaenger_ikke_af_raekkefoelgen():
    godser = [gods(4, "Prøvegaard", sted="Vester Prøve S."), gods(5, "Prøvegaard ved Søen"),
              gods(6, "Prøvegård", sammenlagt_i=7), gods(7, "Opdigtsholm"), gods(8, "Prøvepalæ", slags="ikke_gods"),
              gods(10, "Tænktholm", sted="Vester Prøve S.", sammenlagt_i=11), gods(11, "Tænktgaard"),
              gods(12, "Tænktholm", sted="Øster Prøve S.", sammenlagt_i=11)]
    organisationer = [org(6, "Prøve Regiment"), org(7, "Prøve Regiment"), org(9, "2. Prøve Regiment")]
    steder = [sted(8, "Prøveby", "Prøveby (Testø)"), sted(9, "Prøveby")]

    def alle(u):
        return ([o.slaa_gods_op(n, "Øster Prøve S.", u)
                 for n in ("Prøvegaard", "Prøvegård", "Opdigtsholm", "Tænktholm", "Prøvepalæ")],
                [o.slaa_organisation_op("kaptajn", n, u) for n in ("Prøve Regiment", "1. Prøve Regiment")],
                o.slaa_sted_op("Prøveby", u))

    foer = alle(udtraek(godser, organisationer, steder))
    for seed in range(20):
        r = random.Random(seed)
        blandet = udtraek(r.sample(godser, len(godser)), r.sample(organisationer, len(organisationer)),
                          [sted(s["id"], *r.sample(s["former"], len(s["former"])))
                           for s in r.sample(steder, len(steder))])
        assert alle(blandet) == foer


FORMER = json.loads((Path(__file__).resolve().parents[4] / "tests/fixtures/maal-navneform-cases.json").read_text(encoding="utf-8"))


@pytest.mark.parametrize("c", FORMER["navne"], ids=lambda c: ascii(c["navn"]))
def test_navneform_ens_med_sql(c):
    """Samme fil læses af gruppen l3_navneform i tests/sql/test-tillaeg-l3.sql (private.tillaeg_maal_navneform)."""
    assert o.maal_navneform(c["navn"]) == c["form"]


@pytest.mark.parametrize("c", FORMER["skrives"], ids=lambda c: ascii(c["navn"]))
def test_navn_ok_ens_med_sql(c):
    """Samme regel som private.tillaeg_kort_tekst_ok."""
    assert o.maal_navn_ok(c["navn"]) is c["ok"]


def test_navn_ok_tegn_og_laengde():
    tegn = [*range(1, 32), *range(127, 161), *range(8192, 8208), *range(8232, 8240), *range(8287, 8304), 173, 5760, 9608, 12288, 65279]
    assert [c for c in tegn if o.maal_navn_ok(f"Prøve{chr(c)}lund")] == []
    assert o.maal_navn_ok("ø" * 200) and not o.maal_navn_ok("ø" * 201)
    assert not o.maal_navn_ok("Prøvelund\n")


@pytest.mark.parametrize("c", FORMER["noegler"], ids=lambda c: f"{c['art']}-{ascii(c['navn'])}")
def test_maal_noegle_ens_med_sql(c):
    assert o.maal_noegle(c["art"], c["navn"]) == c["noegle"]

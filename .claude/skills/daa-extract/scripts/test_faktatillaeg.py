"""Tests for 7b L2/L3 opgave 5: faktatillaeg (sammenligning, dækning og kommandoen). Alle navne, steder og godser er
opdigtede."""
from __future__ import annotations

import copy
import json
import random
import re
import stat
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import faktatillaeg as ft  # noqa: E402

CORE = HER.parents[3] / "packages" / "core" / "src"

BOG = 7  # udtrækkets source_id: udgaven, forslagene kommer fra
ANDEN = 8  # en anden kilde


# ---------------------------------------------------------------- opdigtet udtræk


def f(noegle, praedikat, tekst, person_id=1, status="proposed", har_binding=False, fra_importen=True):
    return {"noegle": noegle, "version": 1, "praedikat": praedikat, "tekst": tekst, "status": status,
            "person_id": person_id, "fra_importen": fra_importen, "post": "rk-1", "observationer": ["o-1"],
            "har_binding": har_binding}


def person(pid, gruppe=None, doed=True, kanonisk=True, staged=False):
    return {"id": pid, "gruppe": sorted(gruppe or [pid]), "gruppe_doed": doed, "kanonisk": kanonisk, "staged": staged}


def paastand(pid, tekst=None, dato=None, valgt=True, kilder=(ANDEN,)):
    return {"id": pid, "tekst": tekst, "dato": dato, "valgt": valgt, "kilder": list(kilder)}


def faktum(fid, type_, tekst=None, dato=None, konklusion="afklaret", subjekt=("person", 1), kilder=(ANDEN,),
           sted_id=None, paastande=None):
    return {"id": fid, "subjekt": list(subjekt), "type": type_, "konklusion": konklusion, "sted_id": sted_id,
            "paastande": paastande or [paastand(fid * 10, tekst, dato, True, kilder)]}


def forhold(rid, maal, rolle, periode=None, person_id=1, kilder=(ANDEN,)):
    return {"id": rid, "person_id": person_id, "maal": list(maal), "rolle": rolle, "periode": periode,
            "kilder": list(kilder)}


def partner(pid, navn, doed=True):
    return {"id": pid, "doed": doed, "navn": navn if doed else None}


def familie(fid, *partnere):
    return {"id": fid, "partnere": list(partnere)}


def gods(gid, navn, slags="gård", sted=None, sammenlagt_i=None):
    return {"id": gid, "navn": navn, "slags": slags, "sted": sted, "sammenlagt_i": sammenlagt_i}


def org(oid, navn, slags=None):
    return {"id": oid, "navn": navn, "slags": slags}


def sted(sid, *former):
    return {"id": sid, "former": list(former)}


def udtraek(*forslag, personer=None, fakta=(), forhold=(), familier=(), godser=(), organisationer=(), steder=()):
    if personer is None:
        personer = [person(i) for i in sorted({x["person_id"] for x in forslag
                                               if x["person_id"] is not None and x["fra_importen"]})]
    return {"format": "daa-faktatillaeg-udtraek/1", "import_key": "proeve-l1a", "source_id": BOG, "udeladt_ikke_doed": 0,
            "forslag": list(forslag), "personer": list(personer), "fakta": list(fakta), "forhold": list(forhold),
            "familier": list(familier), "godser": list(godser), "organisationer": list(organisationer),
            "steder": list(steder)}


def laeg(u, udsnit=None):
    """Svarene får forslagets version, hvis prøven ikke selv giver en."""
    versioner = {x["noegle"]: x["version"] for x in u["forslag"]}
    return ft.laeg_plan(u, {n: {"version": versioner[n], **svar} if isinstance(svar, dict) and n in versioner else svar
                            for n, svar in (udsnit or {}).items()})


def raekke(plan, noegle):
    (r,) = [r for r in plan["raekker"] if r["noegle"] == noegle]
    return r


def udfald(plan, noegle):
    r = raekke(plan, noegle)
    return r["udfald"], r["kode"]


def et(*forslag, udsnit=None, **db):
    """Udfaldet for det første forslag."""
    return udfald(laeg(udtraek(*forslag, **db), udsnit), forslag[0]["noegle"])


NY = ("skriv", "NY")
BEKRAEFTER = ("skriv", "BEKRAEFTER")
FINDES = ("grund", "findes_i_forvejen")
SAMME = ("grund", "samme_som_andet_forslag")


def kort(kode):
    return ("kort", kode)


def grund(kode):
    return ("grund", kode)


TITEL = f("i-1", "person.title", "greve")


# ---------------------------------------------------------------- designets tabel 6.1


def test_intet_af_typen_er_ny():
    r = raekke(laeg(udtraek(TITEL)), "i-1")
    assert r == {"noegle": "i-1", "slags": "titel", "leverance": "L2", "udfald": "skriv", "kode": "NY",
                 "maal": ["person", 1], "dele": {}, "laest": {}, "form": None, "findes": None, "sted_id": None, "sted_mangler": False}


def test_planens_format():
    plan = laeg(udtraek(TITEL, f("i-2", "person.name", None), f("i-3", "mention.place", None)))
    assert set(plan) == {"format", "raekker", "nye_godser", "nye_organisationer", "uden_for_planen",
                         "navne_uden_binding"}
    assert plan["format"] == "daa-faktatillaeg-plan/1"
    assert plan["uden_for_planen"] == {"person.name": 1, "mention.place": 1}
    assert plan["navne_uden_binding"] == 1


def test_samme_oplysning_fra_samme_kilde_findes_i_forvejen():
    r = raekke(laeg(udtraek(TITEL, fakta=[faktum(5, "titel", "Greve", kilder=(BOG,))])), "i-1")
    assert (r["udfald"], r["kode"], r["findes"]) == ("grund", "findes_i_forvejen", 5)


def test_samme_oplysning_fra_en_anden_kilde_bekraefter():
    r = raekke(laeg(udtraek(TITEL, fakta=[faktum(5, "titel", "Greve")])), "i-1")
    assert (r["udfald"], r["kode"], r["findes"], r["maal"]) == ("skriv", "BEKRAEFTER", 5, ["person", 1])


@pytest.mark.parametrize("konklusion, kode", [
    ("tilbagetrukket", "TRUKKET_TILBAGE"), (None, "UDEN_KONKLUSION"), ("omstridt", "UDEN_KONKLUSION"),
    ("forældet", "UDEN_KONKLUSION"),
])
def test_trukket_eller_uden_konklusion_er_et_kort_ogsaa_med_samme_vaerdi(konklusion, kode):
    assert et(TITEL, fakta=[faktum(5, "titel", "greve", konklusion=konklusion, kilder=(BOG,))]) == kort(kode)


def test_trukket_faktum_med_anden_vaerdi_af_samme_type_er_ogsaa_et_kort():
    assert et(TITEL, fakta=[faktum(5, "titel", "Baron", konklusion="tilbagetrukket")]) == kort("TRUKKET_TILBAGE")


def test_anden_begravelse_er_anden_vaerdi():
    x = f("i-1", "person.burial", "begr. 3. maj 1700")
    assert et(x, fakta=[faktum(5, "begravelse", dato="4. maj 1700")]) == kort("ANDEN_VAERDI")


def test_anden_floruit_er_anden_vaerdi():
    assert et(f("i-1", "person.floruit", "1700-30"), fakta=[faktum(5, "floruit", "1710-30")]) == kort("ANDEN_VAERDI")


def test_anden_titel_er_ny():
    assert et(TITEL, fakta=[faktum(5, "titel", "Kammerjunker")]) == NY


@pytest.mark.parametrize("ny, kendt", [("greve", "lensgreve"), ("greve til Prøve", "greve")])
def test_titel_der_er_en_del_af_den_kendte_er_delvis_ens(ny, kendt):
    assert et(f("i-1", "person.title", ny), fakta=[faktum(5, "titel", kendt)]) == kort("DELVIS_ENS")


def test_to_fakta_der_kunne_passe():
    fakta = [faktum(5, "titel", "greve"), faktum(6, "titel", "Greve", kilder=(BOG,))]
    r = raekke(laeg(udtraek(TITEL, fakta=fakta)), "i-1")
    assert (r["udfald"], r["kode"], r["findes"]) == ("kort", "FLERE_FAKTA", None)


def test_oplysningen_paa_en_anden_raekke_i_samme_som_gruppen():
    fakta = [faktum(5, "titel", "greve", subjekt=("person", 90), kilder=(BOG,))]
    assert et(TITEL, personer=[person(1, gruppe=[1, 90])], fakta=fakta) == FINDES


def test_en_anden_persons_fakta_taeller_ikke():
    assert et(TITEL, fakta=[faktum(5, "titel", "greve", subjekt=("person", 2))]) == NY


def test_samme_vaerdi_kun_paa_en_ikke_valgt_paastand():
    paa = [paastand(1, "Baron", valgt=True), paastand(2, "greve", valgt=False)]
    assert et(TITEL, fakta=[faktum(5, "titel", paastande=paa)]) == kort("ANDEN_VAERDI")
    paa[1]["kilder"] = [BOG]
    assert et(TITEL, fakta=[faktum(5, "titel", paastande=paa)]) == FINDES


# ---------------------------------------------------------------- levende og sorteringens grunde


def test_gruppe_der_ikke_er_doed_er_et_kort_ogsaa_uden_tekst():
    personer = [person(1, doed=False)]
    for praedikat in ("person.title", "person.estate", "event.marriage", "person.death"):
        assert et(f("i-1", praedikat, None), personer=personer) == kort("GRUPPEMEDLEM_IKKE_DOEDT")


def test_uafklaret_er_et_kort():
    assert et(f("i-1", "person.title", "greve", status="unresolved")) == kort("UAFKLARET")


@pytest.mark.parametrize("felter, kode", [
    ({"status": "rejected"}, "afvist"),
    ({"har_binding": True}, "findes_i_forvejen"),
    ({"person_id": None, "fra_importen": False}, "person_ukendt"),
    ({"person_id": 40, "fra_importen": False}, "person_findes_i_forvejen"),
])
def test_sorteringens_grund_foelges(felter, kode):
    assert et(f("i-1", "person.title", None, **felter)) == grund(kode)


def test_manglende_tekst_uden_forklaring_stopper():
    with pytest.raises(ft.PlanFejl, match="^FAKTATILLAEG_TEKST_MANGLER$"):
        laeg(udtraek(f("i-1", "person.title", None)))


def test_person_uden_raekke_i_personer_stopper():
    with pytest.raises(ft.PlanFejl, match="^FAKTATILLAEG_UDTRAEK_UGYLDIGT$"):
        laeg(udtraek(TITEL, personer=[]))


@pytest.mark.parametrize("felter", [{"staged": True}, {"kanonisk": False}])
def test_kladde_og_alias_giver_et_kort_paa_raekken_ikke_et_stop(felter):
    personer = [person(1, **felter), person(2)]
    plan = laeg(udtraek(TITEL, f("i-2", "person.title", "baron", person_id=2), personer=personer))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("PERSON_KLADDE_ELLER_ALIAS"), NY)
    assert et(TITEL, personer=personer, fakta=[faktum(5, "titel", "greve", kilder=(BOG,))]) == FINDES


def test_et_kort_paa_et_alias_tager_ikke_den_kanoniskes_oplysning_med():
    personer = [person(1, gruppe=[1, 2], kanonisk=False), person(2, gruppe=[1, 2])]
    plan = laeg(udtraek(TITEL, f("i-2", "person.title", "greve", person_id=2), personer=personer))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("PERSON_KLADDE_ELLER_ALIAS"), NY)


@pytest.mark.parametrize("felter, kode", [
    ({"staged": True}, "FAKTATILLAEG_PERSON_KLADDE"), ({"kanonisk": False}, "FAKTATILLAEG_PERSON_ALIAS"),
])
def test_vaernet_stopper_stadig_et_skriv_paa_kladde_og_alias(felter, kode):
    u = udtraek(TITEL, personer=[person(1, **felter)])
    plan = laeg(u)
    plan["raekker"][0].update(udfald="skriv", kode="NY")
    with pytest.raises(ft.PlanFejl, match=f"^{kode}$"):
        ft.tjek_daekning(u, plan)


# ---------------------------------------------------------------- dato med sted


BEGR = f("i-1", "person.burial", "begr. 3. maj 1700 i Prøvekirke")
KIRKE = [sted(30, "Prøvekirke")]


def test_kun_datoen_sammenlignes_og_manglende_sted_meldes():
    fakta = [faktum(5, "begravelse", dato="3/5 1700", kilder=(BOG,))]
    r = raekke(laeg(udtraek(BEGR, fakta=fakta, steder=KIRKE)), "i-1")
    assert (r["udfald"], r["kode"], r["findes"], r["sted_id"], r["sted_mangler"]) == \
        ("grund", "findes_i_forvejen", 5, 30, True)
    assert set(r["dele"]) == {"dato", "sted"}
    fakta[0]["sted_id"] = 30
    assert raekke(laeg(udtraek(BEGR, fakta=fakta, steder=KIRKE)), "i-1")["sted_mangler"] is False


def test_nyt_faktum_med_og_uden_kendt_sted():
    r = raekke(laeg(udtraek(BEGR, steder=KIRKE)), "i-1")
    assert (r["kode"], r["sted_id"], r["sted_mangler"]) == ("NY", 30, False)
    r = raekke(laeg(udtraek(BEGR)), "i-1")
    assert (r["kode"], r["sted_id"], r["sted_mangler"]) == ("NY", None, True)


def test_stedet_slaas_op_ogsaa_naar_vielsen_bliver_et_kort():
    x = f("i-1", "event.marriage", "g. 1720 i Prøvekirke m. Karen Opdigtsdatter")
    r = raekke(laeg(udtraek(x, familier=[familie(50, partner(1, "Ib"), partner(2, "Else Prøvedatter"))],
                            steder=[sted(30, "Prøvekirke")])), "i-1")
    assert (r["kode"], r["sted_id"], r["sted_mangler"]) == ("AEGTEFAELLE_ANDET_NAVN", 30, False)


def test_sted_uden_opslag_er_aldrig_et_kort():
    steder = [sted(30, "Prøvekirke"), sted(31, "Prøvekirke")]
    r = raekke(laeg(udtraek(BEGR, steder=steder)), "i-1")
    assert (r["udfald"], r["sted_id"], r["sted_mangler"]) == ("skriv", None, True)


def test_kun_sted_mod_et_kendt_faktum_er_anden_vaerdi():
    x = f("i-1", "person.burial", "begr. i Prøvekirke")
    assert et(x) == NY
    assert et(x, fakta=[faktum(5, "begravelse", dato="1700")]) == kort("ANDEN_VAERDI")
    assert et(x, fakta=[faktum(5, "begravelse", "begr. i Prøvekirke", kilder=(BOG,))]) == FINDES


# ---------------------------------------------------------------- fødsel og død


DOED = f("i-1", "person.death", "† 3. maj 1700")


@pytest.mark.parametrize("kilde", [BOG, ANDEN])
def test_doed_uden_binding_mod_samme_dato_findes_i_forvejen(kilde):
    assert et(DOED, fakta=[faktum(5, "død", dato="3/5 1700", kilder=(kilde,))]) == FINDES


def test_doed_mod_anden_dato_og_uden_faktum():
    assert et(DOED, fakta=[faktum(5, "død", dato="4/5 1700")]) == kort("ANDEN_VAERDI")
    assert et(DOED) == kort("DATO_MANGLER")
    assert et(f("i-1", "person.birth", "f. 1700")) == kort("DATO_MANGLER")


def test_doed_mod_trukket_faktum():
    fakta = [faktum(5, "død", dato="3/5 1700", konklusion="tilbagetrukket")]
    assert et(DOED, fakta=fakta) == kort("TRUKKET_TILBAGE")


# ---------------------------------------------------------------- gentagelser inden for planen (fakta)


def test_samme_titel_to_gange():
    plan = laeg(udtraek(f("i-2", "person.title", "Greve"), TITEL))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (NY, SAMME)


def test_to_nye_titler_hvor_den_ene_er_en_del_af_den_anden():
    plan = laeg(udtraek(TITEL, f("i-2", "person.title", "lensgreve")))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("DELVIS_ENS"),) * 2


def test_to_ens_begravelser_og_den_med_sted_vinder():
    plan = laeg(udtraek(f("i-1", "person.burial", "begr. 3. maj 1700"), {**BEGR, "noegle": "i-2"}))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (SAMME, NY)


@pytest.mark.parametrize("anden", ["begr. 4. maj 1700", "begr. 3. maj 1700 i Opdigtkirke"])
def test_to_forskellige_nye_begravelser_bliver_kort(anden):
    plan = laeg(udtraek(BEGR, f("i-2", "person.burial", anden)))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("ANDEN_VAERDI"),) * 2


def test_samme_ord_paa_to_personer_roerer_ikke_hinanden():
    plan = laeg(udtraek(TITEL, f("i-2", "person.title", "greve", person_id=2),
                        f("i-3", "person.rank", "oberst 1700"), f("i-4", "person.title", "Oberst", person_id=2),
                        organisationer=[org(6, "oberst")]))
    assert [udfald(plan, n) for n in ("i-1", "i-2", "i-3", "i-4")] == [NY] * 4


# ---------------------------------------------------------------- titel eller embede


OBERST_TITEL = f("i-1", "person.title", "Oberst")
OBERST_GRAD = f("i-2", "person.rank", "oberst 1700")
ORG_OBERST = [org(6, "oberst")]
GREVE_SOM_EMBEDE = {"dele": {"rolle": [0, 5], "periode": [6, 10]}}  # reglerne kender ikke »greve« som rolle


def test_graden_skrives_og_titlen_er_samme_som():
    plan = laeg(udtraek(OBERST_TITEL, OBERST_GRAD, organisationer=ORG_OBERST))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (SAMME, NY)


def test_adelstitlen_bliver_titel_og_embedet_er_samme_som():
    plan = laeg(udtraek(TITEL, f("i-2", "person.court_office", "greve 1700")), {"i-2": GREVE_SOM_EMBEDE})
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (NY, SAMME)


def test_adelstitlen_skrives_ogsaa_foer_embedet_har_faaet_et_svar():
    """Reglerne kender ikke »greve« som rolle, så udsnittet er åbent; titlen er en titel uanset svaret."""
    plan = laeg(udtraek(TITEL, f("i-2", "person.court_office", "greve 1700")))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (NY, kort("AABENT_UDSNIT"))


def test_adelstitel_som_embede_uden_titel_er_et_kort():
    x = f("i-1", "person.court_office", "greve 1700")
    assert et(x, udsnit={"i-1": GREVE_SOM_EMBEDE}) == kort("TITEL_ELLER_EMBEDE")


def test_graden_staar_allerede_som_titel_i_databasen():
    assert et(OBERST_GRAD, fakta=[faktum(5, "titel", "Oberst")], organisationer=ORG_OBERST) == kort("TITEL_ELLER_EMBEDE")


def test_titlen_staar_allerede_som_embede_i_databasen():
    db = [forhold(9, ("organisation", 6), "Oberst")]
    assert et(OBERST_TITEL, forhold=db, organisationer=ORG_OBERST) == kort("TITEL_ELLER_EMBEDE")


def test_titlen_findes_og_graden_ville_blive_skrevet():
    plan = laeg(udtraek(OBERST_TITEL, OBERST_GRAD, fakta=[faktum(5, "titel", "Oberst", kilder=(BOG,))],
                        organisationer=ORG_OBERST))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (FINDES, kort("TITEL_ELLER_EMBEDE"))


@pytest.mark.parametrize("felter", [{"status": "rejected"}, {"status": "unresolved"}])
def test_titlen_droppes_ikke_for_en_afvist_eller_uafklaret_grad(felter):
    plan = laeg(udtraek(OBERST_TITEL, {**OBERST_GRAD, **felter}, organisationer=ORG_OBERST))
    assert udfald(plan, "i-1") == NY


def test_titlen_droppes_ikke_for_en_grad_om_en_anden():
    plan = laeg(udtraek(OBERST_TITEL, f("i-2", "person.rank", "oberst hos en anden"), organisationer=ORG_OBERST),
                {"i-2": {"grund": "om_en_anden", "hvorfor": "opdigtet"}})
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (NY, grund("om_en_anden"))


def test_titlen_bliver_et_kort_naar_graden_er_et_kort():
    plan = laeg(udtraek(OBERST_TITEL, OBERST_GRAD, f("i-3", "event.appointment", "udnævnt til oberst 1710"),
                        organisationer=ORG_OBERST))
    assert [udfald(plan, n) for n in ("i-1", "i-2", "i-3")] == \
        [kort("TITEL_ELLER_EMBEDE"), kort("ANDEN_PERIODE"), kort("ANDEN_PERIODE")]


def test_titlen_bliver_et_kort_naar_ordet_staar_i_et_aabent_embede():
    plan = laeg(udtraek(f("i-1", "person.title", "Kammerherre"),
                        f("i-2", "person.rank", "amtmand og kammerherre 1700")))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("TITEL_ELLER_EMBEDE"), kort("AABENT_UDSNIT"))


def test_titel_der_rummer_embedets_ord_er_et_kort():
    plan = laeg(udtraek(f("i-1", "person.title", "Oberst og ridder"), OBERST_GRAD, organisationer=ORG_OBERST))
    assert udfald(plan, "i-1") == kort("TITEL_ELLER_EMBEDE")


def test_et_aabent_afskedsforslag_holder_ikke_titlen_tilbage():
    """En afsked opretter intet, så den kan ikke give en dublet af titlen."""
    afsked = f("i-2", "event.dismissal", "afsked som oberst og kammerherre 1710")
    plan = laeg(udtraek(OBERST_TITEL, afsked))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (NY, kort("AABENT_UDSNIT"))


# ---------------------------------------------------------------- embede og udnævnelse


AMT = [org(6, "Prøveamt", "amt")]


@pytest.mark.parametrize("embede, udnaevnelse, vundet", [
    ("amtmand i Prøveamt 1700", "udnævnt til amtmand i Prøveamt 1700", "i-1"),
    ("amtmand i Prøveamt", "udnævnt til amtmand i Prøveamt 1700", "i-2"),
    ("amtmand i Prøveamt 1700-10", "udnævnt til amtmand i Prøveamt", "i-1"),
])
def test_embede_og_udnaevnelse_bliver_til_en(embede, udnaevnelse, vundet):
    plan = laeg(udtraek(f("i-1", "person.office", embede), f("i-2", "event.appointment", udnaevnelse),
                        organisationer=AMT))
    taber = {"i-1": "i-2", "i-2": "i-1"}[vundet]
    assert udfald(plan, vundet) == NY
    assert udfald(plan, taber) == SAMME
    assert raekke(plan, vundet)["maal"] == ["organisation", 6]
    assert "periode" in raekke(plan, vundet)["dele"]


def test_udnaevnelsens_dato_gaar_forud_for_naevnt():
    plan = laeg(udtraek(f("i-1", "person.office", "nævnt som amtmand 1700"),
                        f("i-2", "event.appointment", "udnævnt til amtmand 1700"),
                        organisationer=[org(6, "amtmand")]))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (SAMME, NY)


def test_hver_sin_periode_er_anden_periode():
    plan = laeg(udtraek(f("i-1", "person.office", "amtmand i Prøveamt 1700-10"),
                        f("i-2", "event.appointment", "udnævnt til amtmand i Prøveamt 1699"), organisationer=AMT))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("ANDEN_PERIODE"),) * 2


def test_uden_institution_ved_siden_af_med_institution_er_delvis_ens():
    plan = laeg(udtraek(f("i-1", "person.office", "amtmand i Prøveamt 1700"),
                        f("i-2", "event.appointment", "udnævnt til amtmand 1700"),
                        organisationer=[*AMT, org(7, "amtmand")]))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (NY, kort("DELVIS_ENS"))


@pytest.mark.parametrize("tekst, kendt", [
    ("amtmand 1700", ("organisation", 6)),                # databasen har embedet ved en institution
    ("amtmand i Prøveamt 1700", ("organisation", 7)),     # databasen har det uden institution
])
def test_samme_rolle_i_databasen_paa_den_anden_slags_organisation(tekst, kendt):
    assert et(f("i-1", "person.office", tekst), forhold=[forhold(9, kendt, "amtmand", "1700")],
              organisationer=[*AMT, org(7, "amtmand")]) == kort("DELVIS_ENS")


def test_embede_i_databasen():
    x = f("i-1", "person.office", "amtmand i Prøveamt 1700-10")
    kendt = forhold(9, ("organisation", 6), "Amtmand", "1700-10", kilder=(BOG,))
    r = raekke(laeg(udtraek(x, forhold=[kendt], organisationer=AMT)), "i-1")
    assert (r["udfald"], r["kode"], r["findes"], r["maal"]) == ("grund", "findes_i_forvejen", 9, ["organisation", 6])

    def med(*db):
        return et(x, forhold=list(db), organisationer=AMT)

    assert med({**kendt, "kilder": [ANDEN]}) == BEKRAEFTER
    assert med({**kendt, "periode": "1699-1710"}) == kort("ANDEN_PERIODE")
    assert med({**kendt, "periode": None}) == kort("ANDEN_PERIODE")
    assert med({**kendt, "rolle": "skriver"}) == kort("ANDEN_VAERDI")
    assert med(kendt, {**kendt, "id": 10}) == kort("FLERE_FAKTA")
    assert med(kendt, {**kendt, "id": 10, "periode": "1720"}) == FINDES


# ---------------------------------------------------------------- afsked


AFSKED = f("i-1", "event.dismissal", "afsked som oberst 1710")


@pytest.mark.parametrize("periode, ens", [
    ("1700-10", True), ("1700-1710", True), ("-1710", True), ("til 1710", True), ("1700-11", False), ("1710", False),
    ("1710-", False), ("1700-†", False), (None, False),
])
def test_afsked_mod_databasen(periode, ens):
    db = [forhold(9, ("organisation", 6), "oberst", periode)]
    assert et(AFSKED, forhold=db, organisationer=ORG_OBERST) == (SAMME if ens else kort("AFSKED_ALENE"))


def test_afsked_opretter_aldrig_noget():
    plan = laeg(udtraek(AFSKED))
    assert udfald(plan, "i-1") == kort("AFSKED_ALENE")
    assert (plan["nye_organisationer"], raekke(plan, "i-1")["maal"]) == ([], None)


def test_afsked_mod_et_forslag_i_planen():
    plan = laeg(udtraek(AFSKED, f("i-2", "person.rank", "oberst 1700-10"), organisationer=ORG_OBERST))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (SAMME, NY)


@pytest.mark.parametrize("andet", [{"person_id": 2}, {"status": "rejected"}])
def test_afsked_mod_en_anden_persons_eller_en_afvist_grad(andet):
    grad = f("i-2", "person.rank", "oberst 1700-10", **andet)
    assert et(AFSKED, grad, organisationer=ORG_OBERST) == kort("AFSKED_ALENE")


def test_afsked_med_institution_kraever_samme_organisation():
    x = f("i-1", "event.dismissal", "afsked som amtmand i Prøveamt 1710")
    orgs = [*AMT, org(7, "Opdigtamt")]
    assert et(x, forhold=[forhold(9, ("organisation", 6), "amtmand", "1700-10")], organisationer=orgs) == SAMME
    assert et(x, forhold=[forhold(9, ("organisation", 7), "amtmand", "1700-10")], organisationer=orgs) \
        == kort("AFSKED_ALENE")


def test_afsked_uden_aar_er_alene():
    x = f("i-1", "event.dismissal", "afsked som oberst")
    db = [forhold(9, ("organisation", 6), "oberst", "1700-10")]
    assert et(x, forhold=db, organisationer=ORG_OBERST) == kort("AFSKED_ALENE")


# ---------------------------------------------------------------- godser


GODS = f("i-1", "person.estate", "Prøvegaard 1700-10")
GAARD = [gods(4, "Prøvegaard")]


def test_gods_uden_forhold_er_ny():
    r = raekke(laeg(udtraek(GODS, godser=GAARD)), "i-1")
    assert (r["udfald"], r["kode"], r["maal"], r["sted_id"], r["sted_mangler"]) == \
        ("skriv", "NY", ["estate", 4], None, False)


def test_gods_i_databasen():
    kendt = forhold(9, ("estate", 4), "ejer", "1700-10", kilder=(BOG,))

    def med(**felter):
        return et(GODS, forhold=[{**kendt, **felter}], godser=GAARD)

    assert med() == FINDES
    assert med(kilder=[ANDEN]) == BEKRAEFTER
    assert med(periode="1720-30") == kort("ANDEN_PERIODE")
    assert med(rolle="panthaver") == kort("ANDEN_VAERDI")


def test_forhold_til_en_sammenlagt_raekke_taeller_paa_den_overlevende():
    godser = [*GAARD, gods(5, "Gammel Prøvegaard", sammenlagt_i=4)]
    kendt = forhold(9, ("estate", 5), "ejer", "1700-10", kilder=(BOG,))
    assert et(GODS, forhold=[kendt], godser=godser) == FINDES


@pytest.mark.parametrize("godser, forventet", [
    ([gods(4, "Prøvegaard"), gods(5, "Prøvegaard")], ("kort", "GODS_FLERE")),
    ([gods(4, "Prøvegaard", slags="grevskab")], ("kort", "GODS_MODSTRID")),
    ([gods(4, "Prøvegaard", slags="ikke_gods")], ("grund", "ikke_et_gods")),
])
def test_gods_udfald_fra_opslaget(godser, forventet):
    assert et(GODS, godser=godser) == forventet


def test_ikke_gods_bindes_aldrig():
    r = raekke(laeg(udtraek(GODS, godser=[gods(4, "Prøvegaard", slags="ikke_gods")])), "i-1")
    assert r["maal"] is None


def test_flere_med_et_id_er_stadig_flere():
    """Opslagets udfald afgør, ikke antallet af id'er: navnet bæres også af en ikke_gods-række."""
    godser = [gods(4, "Prøvegaard"), gods(5, "Prøvegaard", slags="ikke_gods")]
    assert ft.faktatillaeg_opslag.slaa_gods_op("Prøvegaard", None, {"godser": godser})["ids"] == [4]
    assert et(GODS, godser=godser) == kort("GODS_FLERE")


def test_to_forslag_til_samme_ukendte_gods_giver_en_linje():
    plan = laeg(udtraek(GODS, f("i-2", "person.estate", "Prøvegaard 1700-10", person_id=2),
                        godser=[gods(4, "Prøvegård")]))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (("skriv", "NYT_GODS"),) * 2
    assert plan["nye_godser"] == [{"navn": "Prøvegaard", "art": "gård", "sted": None, "ligner": [4],
                                   "noegler": ["i-1", "i-2"]}]
    assert raekke(plan, "i-1")["maal"] is None


@pytest.mark.parametrize("anden", ["Grevskabet Prøveholm 1700", "Prøveholm, Tænkt S., 1700"])
def test_nyt_gods_med_forskellig_art_eller_sted_er_modstrid(anden):
    plan = laeg(udtraek(f("i-1", "person.estate", "Prøveholm, Opdigt S., 1700"),
                        f("i-2", "person.estate", anden, person_id=2)))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("GODS_MODSTRID"),) * 2
    assert [x["noegler"] for x in plan["nye_godser"]] == [["i-1", "i-2"]]


def test_to_naesten_ens_nye_godser_er_kort():
    plan = laeg(udtraek(GODS, f("i-2", "person.estate", "Prøvegård 1700-10", person_id=2)))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("GODS_MODSTRID"),) * 2


def test_naesten_ens_prover_alle_i_gruppen_ikke_kun_den_foerste():
    """i-1 og i-2 er samme gruppe (art afviger); i-3 ligner kun i-2's navn."""
    navne = {"a": "Prøveholm", "b": "Grevskabet Prøveholm"}
    assert ft.faktatillaeg_opslag._gods_navn(navne["a"]).noegle == ft.faktatillaeg_opslag._gods_navn(navne["b"]).noegle
    p = [ft._Post(n, 0, "ejerskab", "L3", None, None, udfald="skriv", kode="NYT_GODS",
                  nyt={"art_liste": "nye_godser", "gruppering": g, "noegle": k, "art": "gård", "sted": None})
         for n, g, k in (("i-1", "x", "opdigtby"), ("i-2", "x", "prøveholm"), ("i-3", "y", "prøveholmen"))]
    ft._nye_navne(p)
    assert [x.kode for x in p] == ["GODS_MODSTRID"] * 3


def test_nyt_gods_naar_personen_allerede_har_et_der_ligner():
    plan = laeg(udtraek(GODS, forhold=[forhold(9, ("estate", 4), "ejer", "1700-10")], godser=[gods(4, "Prøvegård")]))
    assert udfald(plan, "i-1") == kort("DELVIS_ENS")
    assert [x["ligner"] for x in plan["nye_godser"]] == [[4]]


def test_ejerskab_og_erhvervelse_af_samme_gods():
    erhv = f("i-2", "event.acquisition", "købte 1700 Prøvegaard")
    plan = laeg(udtraek(f("i-1", "person.estate", "Prøvegaard"), erhv, godser=GAARD))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (SAMME, NY)
    plan = laeg(udtraek(GODS, erhv, godser=GAARD))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("ANDEN_PERIODE"),) * 2


def test_nyt_gods_der_kun_er_en_gentagelse_giver_en_linje_og_en_raekke():
    plan = laeg(udtraek(GODS, {**GODS, "noegle": "i-2"}))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (("skriv", "NYT_GODS"), SAMME)
    assert [x["noegler"] for x in plan["nye_godser"]] == [["i-1", "i-2"]]


# ---------------------------------------------------------------- organisationer


def test_ny_organisation_efter_bogen_og_efter_rollen():
    plan = laeg(udtraek(f("i-1", "person.office", "amtmand i Prøveamt 1700"),
                        f("i-2", "person.rank", "oberst 1700")))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (("skriv", "NY_ORGANISATION"),) * 2
    assert plan["nye_organisationer"] == [
        {"navn": "Prøveamt", "efter_rolle": False, "ligner": [], "noegler": ["i-1"]},
        {"navn": "oberst", "efter_rolle": True, "ligner": [], "noegler": ["i-2"]}]


def test_to_forslag_til_samme_ukendte_organisation_giver_en_linje():
    plan = laeg(udtraek(f("i-1", "person.rank", "oberst 1700"), f("i-2", "person.rank", "oberst 1720", person_id=2)))
    assert [x["noegler"] for x in plan["nye_organisationer"]] == [["i-1", "i-2"]]


def test_flere_organisationer():
    orgs = [org(6, "oberst"), org(7, "Oberst")]
    assert et(f("i-1", "person.rank", "oberst 1700"), organisationer=orgs) == kort("ORGANISATION_FLERE")


def test_to_naesten_ens_nye_organisationer_er_kort():
    plan = laeg(udtraek(f("i-1", "person.office", "amtmand i Prøveamt 1700"),
                        f("i-2", "person.office", "amtmand i Prøveamtet 1700", person_id=2)))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("ORGANISATION_FLERE"),) * 2


# ---------------------------------------------------------------- vielse


VIELSE = f("i-1", "event.marriage", "g. 3. maj 1720 i Prøvekirke m. Else Prøvedatter")
ELSE = partner(2, "Else Prøvedatter")
IB = partner(1, "Ib Opdigtsen")
FAM = [familie(50, IB, ELSE)]


def vielse(tekst=VIELSE["tekst"], **felter):
    return {**VIELSE, "tekst": tekst, **felter}


def test_en_familie_og_samme_navn():
    r = raekke(laeg(udtraek(VIELSE, familier=FAM, steder=KIRKE)), "i-1")
    assert (r["udfald"], r["kode"], r["maal"], r["sted_id"]) == ("skriv", "NY", ["family", 50], 30)
    assert set(r["dele"]) == {"dato", "sted", "aegtefaelle"}


def test_vielsen_findes_paa_familien():
    fakta = [faktum(5, "vielse", dato="3/5 1720", subjekt=("family", 50), kilder=(BOG,))]

    def med():
        return et(VIELSE, familier=FAM, fakta=fakta)

    assert med() == FINDES
    fakta[0]["paastande"][0]["kilder"] = [ANDEN]
    assert med() == BEKRAEFTER
    fakta[0]["paastande"][0]["dato"] = "1721"
    assert med() == kort("ANDEN_VAERDI")
    fakta[0]["konklusion"] = "tilbagetrukket"
    assert med() == kort("TRUKKET_TILBAGE")


def test_partner_der_ikke_er_doed():
    fam = [familie(50, IB, partner(2, "Else Prøvedatter", doed=False))]
    assert et(VIELSE, familier=fam) == kort("PARTNER_IKKE_DOED")


def test_ingen_dato_eller_sted_gaar_forud_for_familien():
    assert et(vielse("Gift m. Else Prøvedatter")) == grund("ingen_dato_eller_sted")
    assert et(vielse("g."), familier=FAM) == grund("ingen_dato_eller_sted")


@pytest.mark.parametrize("familier", [[], [familie(50, IB)]])
def test_ingen_familie_med_to_partnere(familier):
    assert et(VIELSE, familier=familier) == grund("ingen_familie_med_begge")


def test_et_andet_navn_end_partnerens():
    assert et(vielse("g. 1720 m. Karen Opdigtsdatter"), familier=FAM) == kort("AEGTEFAELLE_ANDET_NAVN")


@pytest.mark.parametrize("db_navn", ["Else Prøvedatter", "ELSE PRØVEDATTER", "Else Marie Prøvedatter", "Else"])
def test_navne_der_er_ens(db_navn):
    assert et(VIELSE, familier=[familie(50, partner(1, "Ib"), partner(2, db_navn))]) == NY


def test_flere_familier():
    karen = familie(51, IB, partner(3, "Karen Opdigtsdatter"))
    assert raekke(laeg(udtraek(VIELSE, familier=[*FAM, karen])), "i-1")["maal"] == ["family", 50]
    assert et(vielse("g. 1720 m. Mette Opdigtsdatter"), familier=[*FAM, karen]) == kort("FLERE_FAMILIER")
    assert et(vielse("g. 1720"), familier=[*FAM, karen]) == kort("FLERE_FAMILIER")
    to_else = familie(51, IB, partner(3, "Else Prøvedatter"))
    assert et(VIELSE, familier=[*FAM, to_else]) == kort("FLERE_FAMILIER")


def test_uden_navn_i_teksten_bruges_den_eneste_familie():
    assert et(vielse("g. 1720"), familier=FAM) == NY


def test_uden_navn_i_teksten_og_endnu_en_familie_uden_kendt_partner():
    """Vielsen kan være med den ukendte; så vælges der ikke."""
    fam = [*FAM, familie(51, IB)]
    assert et(vielse("g. 1720"), familier=fam) == kort("FLERE_FAMILIER")
    assert et(VIELSE, familier=fam) == NY


def test_partner_uden_navn_i_databasen():
    fam = [familie(50, IB, {"id": 2, "doed": True, "navn": None})]
    assert et(VIELSE, familier=fam) == kort("AEGTEFAELLE_UDEN_NAVN")


def test_familien_findes_gennem_hele_gruppen():
    personer = [person(1, gruppe=[1, 90])]
    fam = [familie(50, partner(90, "Ib Opdigtsen"), ELSE)]
    assert et(VIELSE, personer=personer, familier=fam) == NY
    levende = familie(51, partner(90, "Ib Opdigtsen"), partner(3, "Karen Opdigtsdatter", doed=False))
    assert et(VIELSE, personer=personer, familier=[*fam, levende]) == kort("PARTNER_IKKE_DOED")


def test_begge_aegtefaellers_forslag_bliver_til_en_vielse():
    hendes = f("i-2", "event.marriage", "g. 3. maj 1720 m. Ib Opdigtsen", person_id=2)
    plan = laeg(udtraek(VIELSE, hendes, familier=FAM, steder=KIRKE))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (NY, SAMME)
    plan = laeg(udtraek(VIELSE, {**hendes, "tekst": "g. 4. maj 1720 m. Ib Opdigtsen"}, familier=FAM))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("ANDEN_VAERDI"),) * 2


@pytest.mark.parametrize("familier, forventet", [
    ([], grund("ingen_familie_med_begge")),
    ([familie(50, IB)], grund("ingen_familie_med_begge")),
    ([*FAM, familie(51, IB, partner(3, None, doed=False))], kort("PARTNER_IKKE_DOED")),
    ([familie(50, IB, partner(2, None, doed=False))], kort("PARTNER_IKKE_DOED")),
    (FAM, kort("FLERE_FAMILIER")),  # flere vielsesforslag end døde ægtefæller: uden tekst skrives der aldrig
    ([*FAM, familie(51, IB, partner(3, "Karen Opdigtsdatter"))], kort("FLERE_FAMILIER")),
])
def test_vielse_uden_tekst_afgoeres_uden_tekst(familier, forventet):
    assert et(vielse(None), familier=familier) == forventet


def test_vielse_uden_tekst_tager_ikke_imod_et_svar():
    with pytest.raises(ft.PlanFejl, match="^FAKTATILLAEG_UDSNIT_IKKE_AABEN$"):
        laeg(udtraek(vielse(None), familier=FAM), {"i-1": {"dele": {}}})


# ---------------------------------------------------------------- åbne udsnit og Claudes svar


AABEN = f("i-1", "person.estate", "Prøvegaard og Opdigtsholm 1700")


def test_aabent_udsnit_uden_svar():
    r = raekke(laeg(udtraek(AABEN)), "i-1")
    assert (r["udfald"], r["kode"], r["dele"], r["form"], r["maal"]) == ("kort", "AABENT_UDSNIT", {}, None, None)


@pytest.mark.parametrize("svar", [
    {"dele": {}, "form": None, "hvorfor": "opdigtet"},
    {"dele": {"periode": [26, 30]}},
    {"dele": {}, "aaben": "FLERE_NAVNE"},
])
def test_svar_uden_navn_er_stadig_aabent(svar):
    assert et(AABEN, udsnit={"i-1": svar}) == kort("AABENT_UDSNIT")


def test_svar_uden_rolle_er_stadig_aabent():
    x = f("i-1", "person.rank", "amtmand og kammerherre 1700")
    assert et(x, udsnit={"i-1": {"dele": {}}}) == kort("AABENT_UDSNIT")


def test_claudes_tomme_udsnit_paa_en_begravelse_er_et_svar():
    """Kun gods uden navn og embede uden rolle er stadig åbne; en begravelse uden dato og sted skrives med bogens ord."""
    x = f("i-1", "person.burial", "begr. i Stilhed")
    assert et(x) == kort("AABENT_UDSNIT")
    assert et(x, udsnit={"i-1": {"dele": {}}}) == NY


@pytest.mark.parametrize("kode", ["om_en_anden", "ikke_et_gods"])
def test_claudes_grund_foelger_med(kode):
    assert et(AABEN, udsnit={"i-1": {"grund": kode, "hvorfor": "opdigtet"}}) == grund(kode)


def test_claudes_udsnit_bruges():
    r = raekke(laeg(udtraek(AABEN, godser=GAARD), {"i-1": {"dele": {"navn": [0, 10], "periode": [26, 30]}}}), "i-1")
    assert (r["kode"], r["maal"], r["dele"]) == ("NY", ["estate", 4], {"navn": [0, 10], "periode": [26, 30]})


TO_SAET = {"flere": [{"dele": {"navn": [0, 10], "periode": [26, 30]}},
                     {"dele": {"navn": [14, 25], "periode": [26, 30]}, "form": None}], "hvorfor": "opdigtet"}


def test_flere_saet_afgoeres_hver_for_sig_men_noeglen_er_en_raekke():
    plan = laeg(udtraek(AABEN, godser=GAARD), {"i-1": TO_SAET})
    assert [r["noegle"] for r in plan["raekker"]] == ["i-1"]
    r = raekke(plan, "i-1")
    assert (r["udfald"], r["kode"], r["maal"], r["dele"], r["findes"]) == ("skriv", "NY", None, None, None)
    assert [(d["udfald"], d["kode"], d["maal"]) for d in r["delresultater"]] == \
        [("skriv", "NY", ["estate", 4]), ("skriv", "NYT_GODS", None)]
    assert [x["navn"] for x in plan["nye_godser"]] == ["Opdigtsholm"]


def test_det_vaerste_delresultat_bestemmer_raekken():
    db = [forhold(9, ("estate", 4), "ejer", "1720")]
    plan = laeg(udtraek(AABEN, forhold=db, godser=GAARD), {"i-1": TO_SAET})
    assert udfald(plan, "i-1") == kort("ANDEN_PERIODE")


def test_to_ens_saet_i_samme_svar():
    saet = {"dele": {"navn": [0, 10], "periode": [26, 30]}}
    r = raekke(laeg(udtraek(AABEN, godser=GAARD), {"i-1": {"flere": [saet, saet]}}), "i-1")
    assert [d["kode"] for d in r["delresultater"]] == ["NY", "samme_som_andet_forslag"]


@pytest.mark.parametrize("udsnit, kode", [
    ({"i-9": {"dele": {}}}, "FAKTATILLAEG_UDSNIT_UKENDT_NOEGLE"),
    ({"i-2": {"grund": "om_en_anden"}}, "FAKTATILLAEG_UDSNIT_IKKE_AABEN"),
])
def test_svar_til_noget_der_ikke_er_aabent_stopper(udsnit, kode):
    with pytest.raises(ft.PlanFejl, match=f"^{kode}$"):
        laeg(udtraek(AABEN, f("i-2", "person.title", "greve")), udsnit)


def test_ugyldige_positioner_afvises():
    with pytest.raises(ft.faktatillaeg_udsnit.UdsnitFejl, match="^FAKTATILLAEG_UDSNIT_UGYLDIGT$"):
        laeg(udtraek(AABEN), {"i-1": {"dele": {"navn": [0, 99]}}})


# ---------------------------------------------------------------- dækning


def proeve_udtraek():
    return udtraek(TITEL, {**BEGR, "noegle": "i-2"}, {**GODS, "noegle": "i-3"}, {**OBERST_GRAD, "noegle": "i-4"},
                   f("i-5", "person.name", None), f("i-6", "person.education", "Prøveskole"), steder=KIRKE)


def test_daekning_naar_en_raekke_mangler():
    u = proeve_udtraek()
    plan = laeg(u)
    ft.tjek_daekning(u, plan)
    assert len(plan["raekker"]) == 5
    for i in range(len(plan["raekker"])):
        uden = copy.deepcopy(plan)
        del uden["raekker"][i]
        with pytest.raises(ft.PlanFejl, match="^FAKTATILLAEG_DAEKNING$"):
            ft.tjek_daekning(u, uden)


@pytest.mark.parametrize("skade", [
    lambda p: p["raekker"].append(p["raekker"][0]),
    lambda p: p["uden_for_planen"].update({"person.name": 2}),
    lambda p: p["raekker"][0].update(noegle="i-99"),
])
def test_daekning_ved_dublet_og_forkert_optaelling(skade):
    u = proeve_udtraek()
    plan = laeg(u)
    skade(plan)
    with pytest.raises(ft.PlanFejl, match="^FAKTATILLAEG_DAEKNING$"):
        ft.tjek_daekning(u, plan)


@pytest.mark.parametrize("udfald_, kode", [("skriv", "UAFKLARET"), ("kort", "noget_andet"), ("andet", "NY")])
def test_kode_uden_for_listen_stopper(udfald_, kode):
    u = proeve_udtraek()
    plan = laeg(u)
    plan["raekker"][0].update(udfald=udfald_, kode=kode)
    with pytest.raises(ft.PlanFejl, match="^FAKTATILLAEG_KODE_UKENDT$"):
        ft.tjek_daekning(u, plan)


@pytest.mark.parametrize("forslag, fakta", [
    (DOED, []),                                                     # fødsel og død skrives aldrig
    (BEGR, [faktum(5, "begravelse", dato="1699")]),                 # én værdi pr. person: ikke NY ved siden af
])
def test_vaernet_paa_den_faerdige_plan(forslag, fakta):
    u = udtraek(forslag, fakta=fakta)
    plan = laeg(u)
    plan["raekker"][0].update(udfald="skriv", kode="NY", maal=["person", 1])
    with pytest.raises(ft.PlanFejl, match="^FAKTATILLAEG_VAERN$"):
        ft.tjek_daekning(u, plan)


def test_listen_over_koder():
    assert ft.KODER["skriv"] == ("NY", "BEKRAEFTER", "NYT_GODS", "NY_ORGANISATION")
    assert set(ft.KODER["kort"]) == {
        "AABENT_UDSNIT", "UAFKLARET", "TRUKKET_TILBAGE", "UDEN_KONKLUSION", "ANDEN_VAERDI", "DELVIS_ENS", "FLERE_FAKTA",
        "TITEL_ELLER_EMBEDE", "ANDEN_PERIODE", "AFSKED_ALENE", "FLERE_FAMILIER", "AEGTEFAELLE_ANDET_NAVN",
        "AEGTEFAELLE_UDEN_NAVN", "PARTNER_IKKE_DOED", "GRUPPEMEDLEM_IKKE_DOEDT", "DATO_MANGLER", "GODS_FLERE",
        "GODS_MODSTRID", "ORGANISATION_FLERE", "PERSON_KLADDE_ELLER_ALIAS"}
    assert set(ft.KODER["grund"]) == {
        "findes_i_forvejen", "samme_som_andet_forslag", "bliver_i_biografien", "indtastet_i_redaktionen",
        "person_findes_i_forvejen", "person_ukendt", "ingen_familie_med_begge", "ingen_dato_eller_sted", "om_en_anden",
        "ikke_et_gods", "intet_embede", "ikke_bygget", "afvist"}


# ---------------------------------------------------------------- rækkefølgen i udtrækket


def stor_udtraek():
    forslag = [
        TITEL, f("i-2", "person.title", "Oberst"), f("i-3", "person.rank", "oberst 1700"),
        f("i-4", "event.dismissal", "afsked som oberst 1710"), f("i-5", "person.estate", "Prøvegaard 1700-10"),
        f("i-6", "event.acquisition", "købte 1700 Opdigtsholm"), f("i-7", "person.estate", "Opdigtsholm"),
        f("i-8", "event.marriage", "g. 3. maj 1720 i Prøvekirke m. Else Prøvedatter"),
        f("i-9", "event.marriage", "g. 3. maj 1720 m. Ib Opdigtsen", person_id=2),
        f("j-1", "person.burial", "begr. 3. maj 1700 i Prøvekirke"), f("j-2", "person.name", None),
    ]
    return udtraek(
        *forslag,
        personer=[person(1, gruppe=[1, 90, 91]), person(2)],
        fakta=[faktum(5, "titel", paastande=[paastand(1, "greve", valgt=False), paastand(2, "Baron")]),
               faktum(6, "begravelse", dato="3/5 1700", subjekt=("person", 90))],
        forhold=[forhold(9, ("estate", 4), "ejer", "1700-10"), forhold(10, ("estate", 4), "ejer", "1720")],
        familier=[familie(50, IB, ELSE), familie(51, partner(91, "Ib Opdigtsen"), partner(3, "Karen Opdigtsdatter"))],
        godser=[gods(4, "Prøvegaard"), gods(5, "Opdigtholm"), gods(6, "Opdigtsholmen")],
        organisationer=[org(6, "oberst"), org(7, "Prøveamt")],
        steder=[sted(30, "Prøvekirke"), sted(31, "Prøvekøbing", "Prøvekøbing By")])


def bland(x, rng):
    if isinstance(x, dict):
        return {k: bland(v, rng) for k, v in x.items()}
    if isinstance(x, list):
        ud = [bland(v, rng) for v in x]
        if not (len(ud) == 2 and isinstance(ud[0], str) and isinstance(ud[1], int)):  # subjekt og maal er par
            rng.shuffle(ud)
        return ud
    return x


def test_samme_udtraek_giver_samme_plan():
    facit = json.dumps(laeg(stor_udtraek()), ensure_ascii=False, sort_keys=True)
    rng = random.Random(5)
    for _ in range(25):
        assert json.dumps(laeg(bland(stor_udtraek(), rng)), ensure_ascii=False, sort_keys=True) == facit


# ---------------------------------------------------------------- lighedsreglen og adelstitlerne mod TypeScript


def test_lighedsreglen_har_samme_eksempler_som_typescript():
    ts = (CORE / "__tests__" / "factEquality.test.ts").read_text(encoding="utf-8")
    eksempler = re.findall(r"ens\('([^']*)', '([^']*)', '([^']*)'\)\)\.toBe\((true|false)\)", ts)
    assert len(eksempler) >= 14
    for type_, a, b, svar in eksempler:
        assert ft.faktavaerdier_ens(type_, a, b) is (svar == "true"), (type_, a, b)


def test_maanederne_og_datotyperne_er_typescripts():
    ts = (CORE / "factEquality.ts").read_text(encoding="utf-8")
    blok = re.search(r"const MAANEDER[^{]*\{(.*?)\n\};", ts, re.S)[1]
    assert dict(re.findall(r"(\w+): '(\d+)'", blok)) == ft.MAANEDER
    typer = re.search(r"DATO_TYPER[^\[]*\[(.*?)\]", ts, re.S)[1]
    assert set(re.findall(r"'([^']+)'", typer)) == ft.DATO_TYPER
    ca = re.search(r"const CA = new Set\(\[(.*?)\]\)", ts)[1]
    assert set(re.findall(r"'([^']+)'", ca)) == ft.CA


def test_dekomponerede_bogstaver_taber_ikke_ringen():
    assert ft.faktavaerdier_ens("titel", "Pra\u030ast", "Pr\u00e5st")
    assert not ft.faktavaerdier_ens("titel", "Pra\u030ast", "Prast")


def test_adelstitlerne_rummer_typescripts_og_de_fyrstelige():
    ts = (CORE / "adelsTitler.ts").read_text(encoding="utf-8")
    blok = re.search(r"ADELS_TITLER = new Set\(\[(.*?)\]\)", ts, re.S)[1]
    i_ts = set(re.findall(r"'([^']+)'", blok))
    assert len(i_ts) >= 10
    assert i_ts | {"hertug", "hertuginde", "fyrste", "fyrstinde", "prins", "prinsesse"} == ft.ADELS_TITLER


# ---------------------------------------------------------------- kommandoen


HEMMELIGE = ("Prøvegaard", "Opdigtsen", "Prøvedatter", "Prøveskole", "Prøvekirke")


def falsk_psql(stdout="", stderr="", kode=0, kald=None):
    def psql(fil, variabler):
        if kald is not None:
            kald.append((fil, variabler))
        return kode, stdout, stderr
    return psql


def ingen_psql(fil, variabler):
    raise AssertionError("plan må ikke åbne en forbindelse")


def koer(capsys, *argv, psql=ingen_psql):
    kode = ft.main([str(a) for a in argv], psql=psql)
    ud, fejl = capsys.readouterr()
    for hemmelig in HEMMELIGE:
        assert hemmelig not in ud + fejl
    assert "Traceback" not in ud + fejl
    return kode, ud, fejl


def privat(sti):
    return stat.S_IMODE(sti.stat().st_mode)


def test_udtraek_skriver_en_privat_fil_og_kun_antal(tmp_path, capsys):
    kald = []
    dok = json.dumps(stor_udtraek(), ensure_ascii=False) + "\n"
    kode, ud, _ = koer(capsys, "udtraek", "--mappe", tmp_path, "--import-key", "proeve-l1a",
                       psql=falsk_psql(dok, kald=kald))
    assert kode == 0
    sti = tmp_path / "udtraek.json"
    assert json.loads(sti.read_text(encoding="utf-8")) == stor_udtraek() and privat(sti) == 0o600
    assert json.loads(ud) == {"forslag": 11, "personer": 2, "udeladt_ikke_doed": 0}
    (fil, variabler), = kald
    assert fil == HER / "faktatillaeg_udtraek.sql" and variabler["import_key"] == "proeve-l1a"
    i_planen = variabler["i_planen"].split(",")
    assert {"person.birth", "person.death", "lineage.adelsnavn", "person.education"} <= set(i_planen)
    assert not {"person.name", "mention.person"} & set(i_planen)
    fs = ft.faktatillaeg_sorter
    assert sorted(i_planen) == sorted(p for p, v in fs.PRAEDIKATER.items() if v["behandling"] != fs.UDEN_FOR_PLANEN)


def test_plan_laeser_udtraek_og_udsnit_og_skriver_kun_antal(tmp_path, capsys):
    u = stor_udtraek()
    u["forslag"].append({**AABEN, "noegle": "j-3"})
    (tmp_path / "udtraek.json").write_text(json.dumps(u, ensure_ascii=False), encoding="utf-8")
    kode, ud, _ = koer(capsys, "plan", "--mappe", tmp_path)
    assert kode == 0
    sti = tmp_path / "plan.json"
    plan = json.loads(sti.read_text(encoding="utf-8"))
    assert plan == laeg(u) and privat(sti) == 0o600
    tal = json.loads(ud)
    assert tal["raekker"] == len(plan["raekker"])
    assert sum(sum(v.values()) for v in tal["pr_slags"].values()) == len(plan["raekker"])
    assert sum(sum(v.values()) for v in tal["pr_kode"].values()) == len(plan["raekker"])
    assert tal["pr_kode"]["kort"]["AABENT_UDSNIT"] == 1 and tal["aabne_udsnit"] == {"FLERE_NAVNE": 1}
    assert tal["uden_for_planen"] == {"person.name": 1} and tal["navne_uden_binding"] == 1
    assert tal["nye_godser"] == len(plan["nye_godser"])
    assert tal["nye_organisationer"] == len(plan["nye_organisationer"])
    assert "kort_pr_leverance" in tal and "steder_uden_opslag" in tal

    (tmp_path / "udsnit.json").write_text(
        json.dumps({"j-3": {"version": 1, "grund": "om_en_anden", "hvorfor": "Opdigtsen"}}), encoding="utf-8")
    kode, ud, _ = koer(capsys, "plan", "--mappe", tmp_path)
    assert kode == 0 and json.loads(ud)["aabne_udsnit"] == {}
    assert raekke(json.loads(sti.read_text(encoding="utf-8")), "j-3")["kode"] == "om_en_anden"


@pytest.mark.parametrize("psql, kode", [
    (falsk_psql(stderr="psql: FEJL ved Opdigtsen", kode=3), "FAKTATILLAEG_PSQL_FEJL"),
    (falsk_psql(stderr="ERROR: P0001: FAKTATILLAEG_IMPORT_UKENDT Opdigtsen", kode=3), "FAKTATILLAEG_IMPORT_UKENDT"),
    (falsk_psql("Opdigtsen er ikke JSON"), "FAKTATILLAEG_UDTRAEK_UGYLDIGT"),
    (falsk_psql('{"format": "noget andet", "navn": "Opdigtsen"}'), "FAKTATILLAEG_UDTRAEK_UGYLDIGT"),
    (falsk_psql(""), "FAKTATILLAEG_UDTRAEK_UGYLDIGT"),
])
def test_udtraek_melder_kun_en_kode(tmp_path, capsys, psql, kode):
    exitkode, ud, fejl = koer(capsys, "udtraek", "--mappe", tmp_path, "--import-key", "x", psql=psql)
    assert (exitkode, ud, fejl) == (2, "", kode + "\n")
    assert list(tmp_path.iterdir()) == []


def test_psql_der_ikke_findes(tmp_path, capsys):
    def psql(fil, variabler):
        raise FileNotFoundError("Opdigtsen")

    assert koer(capsys, "udtraek", "--mappe", tmp_path, "--import-key", "x", psql=psql)[2] == \
        "FAKTATILLAEG_PSQL_FEJL\n"


def test_miljoe_der_peger_paa_supabase_afvises(tmp_path, capsys, monkeypatch):
    monkeypatch.setenv("PGHOST", "db.opdigtet.supabase.co")
    kode, ud, fejl = koer(capsys, "udtraek", "--mappe", tmp_path, "--import-key", "x", psql=None)
    assert (kode, ud, fejl) == (2, "", "KAEDE_LOKAL_KOPI_AFVIST\n")


@pytest.mark.parametrize("udtraek_json, udsnit_json, kode", [
    ("Opdigtsen", None, "FAKTATILLAEG_UDTRAEK_UGYLDIGT"),
    ('{"format": "daa-faktatillaeg-udtraek/1", "forslag": "Opdigtsen"}', None, "FAKTATILLAEG_UDTRAEK_UGYLDIGT"),
    ('{"format": "daa-faktatillaeg-udtraek/1", "source_id": 7, "udeladt_ikke_doed": "Opdigtsen", "forslag": [], '
     '"personer": [], "fakta": [], "familier": [], "forhold": [], "godser": [], "organisationer": [], "steder": []}',
     None, "FAKTATILLAEG_UDTRAEK_UGYLDIGT"),
    ("GYLDIG", "Opdigtsen", "FAKTATILLAEG_UDSNIT_UGYLDIGT"),
    ("GYLDIG", '["Opdigtsen"]', "FAKTATILLAEG_UDSNIT_UGYLDIGT"),
    ("GYLDIG", '{"i-1": "Opdigtsen"}', "FAKTATILLAEG_UDSNIT_UGYLDIGT"),
    ("GYLDIG", '{"i-1": {"grund": "om_en_anden"}, "i-1": {"grund": "om_en_anden"}}', "FAKTATILLAEG_UDSNIT_UGYLDIGT"),
    ("SKAEV", '{"i-1": {"version": 1, "dele": {"navn": [0, 10]}}}', "FAKTATILLAEG_INTERN_FEJL"),
    ("GYLDIG", '{"i-1": {"version": 1, "dele": {"navn": [0, 99]}}}', "FAKTATILLAEG_UDSNIT_UGYLDIGT"),
    ("GYLDIG", '{"i-1": {"version": 1, "grund": "Opdigtsen"}}', "FAKTATILLAEG_UDSNIT_UGYLDIGT"),
])
def test_ugyldige_filer_melder_kun_en_kode(tmp_path, capsys, udtraek_json, udsnit_json, kode):
    if udtraek_json == "GYLDIG":
        udtraek_json = json.dumps(udtraek(AABEN), ensure_ascii=False)
    elif udtraek_json == "SKAEV":  # rigtige topnøgler, men en række mangler sine felter
        udtraek_json = json.dumps(udtraek(AABEN, godser=[{"Opdigtsen": 1}]), ensure_ascii=False)
    (tmp_path / "udtraek.json").write_text(udtraek_json, encoding="utf-8")
    if udsnit_json is not None:
        (tmp_path / "udsnit.json").write_text(udsnit_json, encoding="utf-8")
    exitkode, ud, fejl = koer(capsys, "plan", "--mappe", tmp_path)
    assert (exitkode, ud, fejl) == (2, "", kode + "\n")
    assert not (tmp_path / "plan.json").exists()


def test_uden_udtraek(tmp_path, capsys):
    assert koer(capsys, "plan", "--mappe", tmp_path)[2] == "FAKTATILLAEG_FIL_FEJL\n"


@pytest.mark.parametrize("hvad", [["plan"], ["udtraek", "--import-key", "x"]])
def test_sti_inde_i_et_git_trae_afvises(tmp_path, capsys, hvad):
    (tmp_path / ".git").mkdir()
    mappe = tmp_path / "privat"
    mappe.mkdir()
    (mappe / "udtraek.json").write_text(json.dumps(udtraek(TITEL)), encoding="utf-8")
    exitkode, ud, fejl = koer(capsys, hvad[0], "--mappe", mappe, *hvad[1:])
    assert (exitkode, ud, fejl) == (2, "", "SHEET_PATH_IN_GIT\n")
    assert sorted(p.name for p in mappe.iterdir()) == ["udtraek.json"]


# ---------------------------------------------------------------- efter kontrollen af opgave 5


NORDGAARD = [gods(4, "Prøvegaard", sted="Anden S.")]


def test_modstrid_paa_et_gods_smitter_alle_skriv_til_godset():
    plan = laeg(udtraek(f("i-1", "person.estate", "Prøvegaard, Opdigt S.", person_id=2),
                        f("i-2", "person.estate", "Prøvegaard 1700"), f("i-3", "person.estate", "Prøvegaard 1700"),
                        f("i-4", "event.acquisition", "købte 1700 Prøvegaard", person_id=3),
                        godser=NORDGAARD))
    assert [udfald(plan, n) for n in ("i-1", "i-2", "i-3", "i-4")] == [kort("GODS_MODSTRID")] * 4


def test_modstriden_smitter_hverken_andre_godser_eller_det_der_findes():
    plan = laeg(udtraek(f("i-1", "person.estate", "Prøvegaard, Opdigt S.", person_id=2),
                        f("i-2", "person.estate", "Prøvegaard 1700"), f("i-3", "person.estate", "Opdigtsholm"),
                        godser=[*NORDGAARD, gods(5, "Opdigtsholm")],
                        forhold=[forhold(9, ("estate", 4), "ejer", "1700", kilder=(BOG,))]))
    assert (udfald(plan, "i-2"), udfald(plan, "i-3")) == (FINDES, NY)


@pytest.mark.parametrize("tekst", [
    "Gift 1° 1710", "Gift 2° 1710", "g. 2º 1710", "g. 2. Gang 1710", "Gift 2° 1710 i Prøvekirke",
])
def test_vielse_uden_navn_med_ordenstal_er_flere_familier(tekst):
    assert et(vielse(tekst), familier=FAM) == kort("FLERE_FAMILIER")


@pytest.mark.parametrize("tekst", [
    "gift anden Gang 1710", "gift andet Ægteskab 1710", "g. tredje Gang 1710", "gift 2den Gang 1710",
    "gift i 2det Ægteskab 1710", "gift sidste Gang 1710",
])
def test_ordenstal_i_ord_gaelder_ogsaa_efter_claudes_udsnit(tekst):
    a = tekst.index("1710")
    svar = {"i-1": {"dele": {"dato": [a, a + 4]}}}
    assert et(vielse(tekst), familier=FAM, udsnit=svar) == kort("FLERE_FAMILIER")


@pytest.mark.parametrize("tekst", ["g. 2. maj 1710", "Gift 2° 1710 m. Else Prøvedatter"])
def test_en_dato_eller_et_navn_goer_ikke_vielsen_til_et_kort(tekst):
    assert et(vielse(tekst), familier=FAM) == NY


@pytest.mark.parametrize("bog, kendt", [
    ("1700-", "1700"), ("-1710", "1710"), ("1700-†", "1700"), ("1700-", "-1700"), ("nævnt 1700-", "nævnt 1700"),
])
@pytest.mark.parametrize("felt", ["tekst", "dato"])
def test_floruit_holder_paa_streg_og_kors(bog, kendt, felt):
    fakta = [faktum(5, "floruit", kilder=(BOG,), **{felt: kendt})]
    assert et(f("i-1", "person.floruit", bog), fakta=fakta) == kort("ANDEN_VAERDI")


def test_floruit_med_mellemrum_om_stregen_er_den_samme():
    assert et(f("i-1", "person.floruit", "1700 - 1730"),
              fakta=[faktum(5, "floruit", "1700-1730", kilder=(BOG,))]) == FINDES


def test_to_nye_floruit_med_hver_sin_streg_er_to_kort():
    plan = laeg(udtraek(f("i-1", "person.floruit", "1700-"), f("i-2", "person.floruit", "-1700")))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("ANDEN_VAERDI"),) * 2


@pytest.mark.parametrize("praedikat, faktatype, tekst", [
    ("person.burial", "begravelse", "begr. 1700"), ("person.baptism", "dåb", "døbt 1700"),
    ("person.birth", "fødsel", "født 1700"), ("person.death", "død", "død 1700"),
])
@pytest.mark.parametrize("kendt", ["1700-", "-1700", "1700-†"])
def test_en_dato_med_streg_er_ikke_den_uden(praedikat, faktatype, tekst, kendt):
    x = f("i-1", praedikat, tekst)
    assert et(x, fakta=[faktum(5, faktatype, dato=kendt, kilder=(BOG,))]) == kort("ANDEN_VAERDI")
    assert et(x, fakta=[faktum(5, faktatype, f"{tekst[:-4]}{kendt}", kilder=(BOG,))]) == kort("ANDEN_VAERDI")


OBERST_VED = f("i-1", "person.rank", "oberst ved Prøve Regiment 1700")
HAEREN = [org(6, "Hæren")]


def oberst_i_haeren(periode="1700", rid=9, maal=6):
    return forhold(rid, ("organisation", maal), "oberst", periode)


@pytest.mark.parametrize("organisationer", [HAEREN, [*HAEREN, org(7, "Prøve Regiment")]])
def test_samme_rolle_og_periode_et_andet_sted_er_delvis_ens(organisationer):
    assert et(OBERST_VED, organisationer=organisationer, forhold=[oberst_i_haeren()]) == kort("DELVIS_ENS")


def test_en_anden_eller_tom_periode_et_andet_sted_er_ikke_delvis_ens():
    assert et(OBERST_VED, organisationer=HAEREN, forhold=[oberst_i_haeren("1710")]) == ("skriv", "NY_ORGANISATION")
    assert et(f("i-1", "person.rank", "oberst ved Prøve Regiment"), organisationer=HAEREN,
              forhold=[oberst_i_haeren(None)]) == ("skriv", "NY_ORGANISATION")


def test_samme_forhold_paa_maalet_bekraefter_selv_om_et_andet_maal_har_det_samme():
    orgs = [*HAEREN, org(7, "Prøve Regiment")]
    assert et(OBERST_VED, organisationer=orgs, forhold=[oberst_i_haeren(), oberst_i_haeren(rid=10, maal=7)]) \
        == BEKRAEFTER


def test_to_forslag_med_samme_rolle_og_periode_hver_sit_sted():
    plan = laeg(udtraek(OBERST_VED, f("i-2", "event.appointment", "udnævnt til oberst ved Opdigt Regiment 1700")))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("DELVIS_ENS"),) * 2


def test_forslaget_uden_periode_skrives_ikke_i_stedet_for_det_tvivlsomme():
    plan = laeg(udtraek(OBERST_VED, f("i-2", "person.rank", "oberst ved Prøve Regiment"),
                        organisationer=HAEREN, forhold=[oberst_i_haeren()]))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("DELVIS_ENS"),) * 2


KIRKER = [sted(30, "Prøvekirke"), sted(31, "Andenkirke")]


@pytest.mark.parametrize("kilde, ens", [(BOG, FINDES), (ANDEN, BEKRAEFTER)])
def test_to_kendte_steder_der_er_forskellige_er_anden_vaerdi(kilde, ens):
    fakta = [faktum(5, "begravelse", dato="3/5 1700", sted_id=31, kilder=(kilde,))]
    assert et(BEGR, fakta=fakta, steder=KIRKER) == kort("ANDEN_VAERDI")
    fakta[0]["sted_id"] = 30
    assert et(BEGR, fakta=fakta, steder=KIRKER) == ens
    fakta[0]["sted_id"] = None
    assert et(BEGR, fakta=fakta, steder=KIRKER) == ens
    fakta[0]["sted_id"] = 31
    assert et(BEGR, fakta=fakta) == ens  # bogens sted har intet opslag


def test_doed_og_vielse_med_et_andet_sted():
    doed = f("i-1", "person.death", "† 3. maj 1700 i Prøvekirke")
    fakta = [faktum(5, "død", dato="3/5 1700", sted_id=31)]
    assert et(doed, fakta=fakta, steder=KIRKER) == kort("ANDEN_VAERDI")
    x = f("i-1", "event.marriage", "g. 1720 i Prøvekirke m. Else Prøvedatter")
    fakta = [faktum(5, "vielse", dato="1720", sted_id=31, subjekt=("family", 50))]
    assert et(x, familier=FAM, fakta=fakta, steder=KIRKER) == kort("ANDEN_VAERDI")


@pytest.mark.parametrize("tekst", [
    "kammer\u00adherre", "kammer-\nherre", "kammer-\r\nherre", "kammer\u00ad\nherre",
])
def test_bloed_bindestreg_og_orddeling_ved_linjeskift_fjernes(tekst):
    assert et(f("i-1", "person.title", tekst), fakta=[faktum(5, "titel", "kammerherre", kilder=(BOG,))]) == FINDES


def test_orddeling_i_en_rolle_og_en_periode_over_to_linjer():
    x = f("i-1", "person.office", "amt\u00admand i Prøveamt 1700")
    assert et(x, organisationer=[org(6, "Prøveamt")],
              forhold=[forhold(9, ("organisation", 6), "amtmand", "1700", kilder=(BOG,))]) == FINDES
    assert ft._norm_periode("1700-\n1710") == ft._norm_periode("1700-1710")


def test_nyt_gods_samler_sted_og_noegler_ogsaa_fra_gentagelserne():
    plan = laeg(udtraek(f("i-1", "person.estate", "Prøvegaard, Opdigt S."),
                        f("i-2", "person.estate", "Prøvegaard 1700")))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (SAMME, ("skriv", "NYT_GODS"))
    (linje,) = plan["nye_godser"]
    assert (linje["sted"], linje["noegler"]) == ("Opdigt S.", ["i-1", "i-2"])


def test_nyt_gods_med_to_steder_er_kort_og_linjen_vaelger_ikke():
    plan = laeg(udtraek(f("i-1", "person.estate", "Prøvegaard, Opdigt S."),
                        f("i-2", "person.estate", "Prøvegaard, Tænkt S."),
                        f("i-3", "person.estate", "Prøvegaard 1700")))
    assert [udfald(plan, n) for n in ("i-1", "i-2", "i-3")] == [kort("GODS_MODSTRID")] * 3
    (linje,) = plan["nye_godser"]
    assert (linje["sted"], linje["noegler"]) == (None, ["i-1", "i-2", "i-3"])


def test_en_adelstitel_der_tabte_til_titlen_bliver_ingen_ny_organisation():
    plan = laeg(udtraek(TITEL, f("i-2", "person.court_office", "greve")), {"i-2": {"dele": {"rolle": [0, 5]}}})
    assert udfald(plan, "i-2") == SAMME and plan["nye_organisationer"] == []


AMTMAND = "amtmand i Prøveamt "
UDNAEVNT = "udnævnt til amtmand i Prøveamt "


@pytest.mark.parametrize("periode, aar", [
    ("1700-10", "1700"), ("1700-", "1700"), ("1700-10", "3. maj 1700"),
])
def test_embedet_med_periode_vinder_over_udnaevnelsen_i_startaaret(periode, aar):
    plan = laeg(udtraek(f("i-1", "person.office", AMTMAND + periode), f("i-2", "event.appointment", UDNAEVNT + aar),
                        organisationer=AMT))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (NY, SAMME)


@pytest.mark.parametrize("embede, udnaevnelse", [
    (AMTMAND + "1700-10", UDNAEVNT + "1699"), (AMTMAND + "1700-10", UDNAEVNT + "1701"),
    (AMTMAND + "ca. 1700-10", UDNAEVNT + "1700"), (AMTMAND + "1700-10", UDNAEVNT + "ca. 1700"),
    (AMTMAND + "-1700", UDNAEVNT + "1700"), (AMTMAND + "1700-10", UDNAEVNT + "1700-20"),
    ("nævnt som amtmand i Prøveamt 1700-10", UDNAEVNT + "1700"),
])
def test_uden_praecist_startaar_er_de_to_perioder_stadig_et_kort(embede, udnaevnelse):
    plan = laeg(udtraek(f("i-1", "person.office", embede), f("i-2", "event.appointment", udnaevnelse),
                        organisationer=AMT))
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("ANDEN_PERIODE"),) * 2


def test_to_embedsperioder_er_stadig_et_kort_med_en_udnaevnelse_ved_siden_af():
    plan = laeg(udtraek(f("i-1", "person.office", AMTMAND + "1700-10"), f("i-2", "person.office", AMTMAND + "1720-30"),
                        f("i-3", "event.appointment", UDNAEVNT + "1700"), organisationer=AMT))
    assert [udfald(plan, n) for n in ("i-1", "i-2", "i-3")] == [kort("ANDEN_PERIODE")] * 3


@pytest.mark.parametrize("praedikat, tekst", [
    ("person.burial", "begr. 1700 el. 1701"), ("person.burial", "begr. s.å. i Stilhed"),
    ("person.burial", "begr. i Stilhed i Maj Maaned"), ("person.burial", "begr. Dagen efter Juul i Stilhed"),
    ("event.marriage", "g. 1700 el. 1701 m. Else Prøvedatter"),
])
def test_tomt_udsnit_paa_en_tekst_med_tid_er_stadig_aabent(praedikat, tekst):
    assert et(f("i-1", praedikat, tekst), familier=FAM, udsnit={"i-1": {"dele": {}}}) == kort("AABENT_UDSNIT")


def test_naesten_ens_gods_maerket_ikke_gods_vises_men_binder_ikke():
    ikke = [gods(4, "Prøwegaard", slags="ikke_gods")]
    plan = laeg(udtraek(f("i-1", "person.estate", "Prøvegaard 1700"), godser=ikke,
                        forhold=[forhold(9, ("estate", 4), "ejer", "1700")]))
    r = raekke(plan, "i-1")
    assert (r["kode"], r["maal"]) == ("NYT_GODS", None)
    assert plan["nye_godser"][0]["ligner"] == [4]


@pytest.mark.parametrize("andet", [
    faktum(6, "titel", "lensgreve"), faktum(6, "titel", "Baron", konklusion="tilbagetrukket"),
])
def test_et_praecist_afklaret_hit_fra_samme_kilde_vinder_over_flere_fakta(andet):
    fakta = [faktum(5, "titel", "greve", kilder=(BOG,)), andet]
    r = raekke(laeg(udtraek(TITEL, fakta=fakta)), "i-1")
    assert (r["udfald"], r["kode"], r["findes"]) == ("grund", "findes_i_forvejen", 5)


@pytest.mark.parametrize("foerste", [
    faktum(5, "titel", "greve"), faktum(5, "titel", "greve", konklusion="tilbagetrukket", kilder=(BOG,)),
])
def test_fra_en_anden_kilde_eller_trukket_vinder_hittet_ikke(foerste):
    assert et(TITEL, fakta=[foerste, faktum(6, "titel", "lensgreve")]) == kort("FLERE_FAKTA")


@pytest.mark.parametrize("praedikat, tekst", [
    ("person.title", "–"), ("person.title", "?"), ("person.byname", "—"), ("person.floruit", "?"),
    ("person.decoration", "( )"), ("person.burial", "†"),
])
def test_en_vaerdi_af_kun_tegn_er_et_kort(praedikat, tekst):
    assert et(f("i-1", praedikat, tekst)) == kort("UAFKLARET")


def test_et_svar_til_en_tekst_af_kun_tegn_skriver_heller_ikke():
    assert et(f("i-1", "person.burial", "†"), udsnit={"i-1": {"dele": {}}}) == kort("UAFKLARET")


EJEDE = "ejede Prøvegaard 1700-10 og 1720-30"
TO_PERIODER = {"flere": [{"dele": {"navn": [6, 16], "periode": [17, 24]}},
                         {"dele": {"navn": [6, 16], "periode": [28, 35]}}]}


@pytest.mark.parametrize("godser, kode", [([gods(4, "Prøvegaard")], "NY"), ([], "NYT_GODS")])
def test_claudes_to_perioder_paa_samme_gods_giver_to_skriv(godser, kode):
    x = f("i-1", "person.estate", EJEDE)
    plan = laeg(udtraek(x, f("i-2", "person.estate", "Prøvegaard 1700-10"), godser=godser), {"i-1": TO_PERIODER})
    assert [(d["udfald"], d["kode"]) for d in raekke(plan, "i-1")["delresultater"]] == [("skriv", kode)] * 2
    assert udfald(plan, "i-2") == SAMME


def test_en_tredje_periode_fra_et_andet_forslag_er_stadig_et_kort():
    plan = laeg(udtraek(f("i-1", "person.estate", EJEDE), f("i-2", "person.estate", "Prøvegaard 1750")),
                {"i-1": TO_PERIODER})
    assert (udfald(plan, "i-1"), udfald(plan, "i-2")) == (kort("ANDEN_PERIODE"),) * 2


SVAR = [{"dele": {"navn": [0, 10]}}, {"grund": "om_en_anden"}, {"flere": TO_SAET["flere"]}]


@pytest.mark.parametrize("svar", SVAR)
@pytest.mark.parametrize("version", [None, 2, "1", True])
def test_et_svar_til_en_anden_version_stopper(svar, version):
    svar = svar if version is None else {**svar, "version": version}
    with pytest.raises(ft.PlanFejl, match="^FAKTATILLAEG_UDSNIT_FORAELDET$"):
        ft.laeg_plan(udtraek(AABEN), {"i-1": svar})


@pytest.mark.parametrize("svar", SVAR)
def test_et_svar_til_den_rigtige_version_bruges(svar):
    plan = ft.laeg_plan(udtraek({**AABEN, "version": 3}), {"i-1": {**svar, "version": 3}})
    assert raekke(plan, "i-1")["kode"] != "AABENT_UDSNIT"


def test_versionen_hoerer_til_svarets_yderste_niveau():
    saet = {"dele": {"navn": [0, 10]}, "version": 1}
    with pytest.raises(ft.faktatillaeg_udsnit.UdsnitFejl, match="^FAKTATILLAEG_UDSNIT_UGYLDIGT$"):
        ft.laeg_plan(udtraek(AABEN), {"i-1": {"flere": [saet, saet], "version": 1}})


@pytest.mark.parametrize("fil, indhold", [
    ("udtraek.json", "Opdigtsen"), ("udsnit.json", "Opdigtsen"), ("udsnit.json", '{"i-9": {"version": 1}}'),
])
def test_en_fejlet_koersel_efterlader_ikke_den_gamle_plan(tmp_path, capsys, fil, indhold):
    (tmp_path / "udtraek.json").write_text(json.dumps(udtraek(TITEL)), encoding="utf-8")
    assert koer(capsys, "plan", "--mappe", tmp_path)[0] == 0
    (tmp_path / fil).write_text(indhold, encoding="utf-8")
    assert koer(capsys, "plan", "--mappe", tmp_path)[0] == 2
    sti = tmp_path / "plan.json"
    assert privat(sti) == 0o600
    with pytest.raises(ValueError):
        json.loads(sti.read_text(encoding="utf-8"))


@pytest.mark.parametrize("tekst, kendt", [
    ("Premier-\nLieutenant", "Premier-Lieutenant"), ("Premier-\r\nLieutenant", "Premier-Lieutenant"),
])
def test_en_streg_foran_stort_ved_linjeskift_er_ikke_orddeling(tekst, kendt):
    assert et(f("i-1", "person.title", tekst), fakta=[faktum(5, "titel", kendt, kilder=(BOG,))]) == FINDES


REGIMENT = "Prøve Dragonreg."
FELT_A = f("i-1", "person.rank", f"oberst ved {REGIMENT} i Felten")


def _felt_svar(tekst, navn=REGIMENT):
    return {"dele": {"rolle": [0, 6], "navn": [11, 11 + len(navn)]}}


@pytest.mark.parametrize("db_navn", ["Prøve Dragonreg", "Prøve Dragonreg."])
def test_et_navn_med_forkortelsespunktum_slaas_op_som_uden(db_navn):
    plan = laeg(udtraek(FELT_A, organisationer=[org(6, db_navn)]), {"i-1": _felt_svar(FELT_A["tekst"])})
    r = raekke(plan, "i-1")
    assert (r["kode"], r["maal"]) == ("NY", ["organisation", 6])


def test_med_og_uden_punktum_er_samme_nye_organisation():
    b = f("i-2", "person.rank", "oberst ved Prøve Dragonreg i Felten", person_id=2)
    plan = laeg(udtraek(FELT_A, b), {"i-1": _felt_svar(FELT_A["tekst"]),
                                     "i-2": _felt_svar(b["tekst"], "Prøve Dragonreg")})
    (linje,) = plan["nye_organisationer"]
    assert (linje["navn"], linje["noegler"]) == (REGIMENT, ["i-1", "i-2"])


SAMME_AAR = f("i-1", "person.office", "amtmand s.å.")


def _laest_svar(**laest):
    return {"dele": {"rolle": [0, 7]}, "laest": laest, "hvorfor": "året står før"}


def test_den_laeste_periode_sammenlignes_og_vises():
    db = [forhold(9, ("organisation", 6), "amtmand", "1700")]
    svar = {"i-1": _laest_svar(periode="1700")}
    r = raekke(laeg(udtraek(SAMME_AAR, organisationer=[org(6, "amtmand")], forhold=db), svar), "i-1")
    assert (r["kode"], r["findes"], r["laest"], r["dele"]) == \
        ("BEKRAEFTER", 9, {"periode": "1700"}, {"rolle": [0, 7]})
    svar = {"i-1": _laest_svar(periode="1710")}
    assert et(SAMME_AAR, udsnit=svar, organisationer=[org(6, "amtmand")], forhold=db) == kort("ANDEN_PERIODE")


def test_en_laest_rolle_opfylder_kravet_om_rolle():
    x = f("i-1", "person.rank", "Obersters Rang")
    svar = {"i-1": {"dele": {}, "laest": {"rolle": "oberst"}, "hvorfor": "ejefald"}}
    r = raekke(laeg(udtraek(x, organisationer=[org(6, "oberst")]), svar), "i-1")
    assert (r["kode"], r["maal"], r["laest"]) == ("NY", ["organisation", 6], {"rolle": "oberst"})


def test_en_laest_dato_er_et_svar_og_sammenlignes():
    x = f("i-1", "person.burial", "begr. s.å.")
    svar = {"i-1": {"dele": {}, "laest": {"dato": "1700"}, "hvorfor": "året står før"}}
    assert et(x, udsnit=svar) == NY
    assert et(x, udsnit=svar, fakta=[faktum(5, "begravelse", dato="1700", kilder=(BOG,))]) == FINDES


def test_laest_i_flere_saet():
    svar = {"i-1": {"flere": [_laest_svar(periode="1700"), _laest_svar(periode="1720")]}}
    r = raekke(laeg(udtraek(SAMME_AAR), svar), "i-1")
    assert r["laest"] is None
    assert [d["laest"] for d in r["delresultater"]] == [{"periode": "1700"}, {"periode": "1720"}]


def test_intet_embede_er_en_grund():
    x = f("i-1", "person.military_service", "i Felten")
    assert et(x, udsnit={"i-1": {"grund": "intet_embede", "hvorfor": "ingen rolle"}}) == grund("intet_embede")


@pytest.mark.parametrize("tekst", ["karakt. Major 1700", "virkl. Major 1700"])
def test_et_forbehold_foran_rollen_goer_teksten_aaben(tekst):
    """En karakteriseret major er ikke major: rangen må aldrig stille blive den almindelige."""
    assert et(f("i-1", "person.rank", tekst)) == kort("AABENT_UDSNIT")


def test_den_dagfaestede_udnaevnelse_vinder_over_embedets_bare_aar():
    plan = laeg(udtraek(f("i-1", "person.office", "amtmand 1700"), f("i-2", "event.appointment", "udnævnt til amtmand 3. maj 1700")))
    assert raekke(plan, "i-1")["kode"] == "samme_som_andet_forslag"
    assert raekke(plan, "i-2")["udfald"] == "skriv"


def test_et_svar_med_kun_stedet_er_aabent_naar_teksten_har_en_tid():
    """Ellers ville datoen forsvinde stille."""
    tekst = "begr. 1700 el. 1701 i Prøvekirke"
    a = tekst.index("Prøvekirke")
    assert et(f("i-1", "person.burial", tekst), udsnit={"i-1": {"dele": {"sted": [a, len(tekst)]}}}) == kort("AABENT_UDSNIT")

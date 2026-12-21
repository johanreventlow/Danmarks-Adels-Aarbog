"""Tests for kort spor 2's Wikidata-matcher (match.py, typer.py, wikidata.py).

Ingen database og intet netværk: SPARQL-laget testes med en injiceret `run`. Stednavne er opdigtede eller spec'ens
egne eksempler; koordinater er omtrentlige; QID'erne Q1000xx og typerne Q90xx er opdigtede. Ingen personer.
"""
from __future__ import annotations

import importlib.util
import json
import re
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent


def _laes_modul(navn: str, fil: str):
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


typer = _laes_modul("kort_typer", "typer.py")
match = _laes_modul("kort_match", "match.py")
wikidata = _laes_modul("kort_wikidata", "wikidata.py")

ALLE = json.loads((HER / "fixtures" / "kandidater.json").read_text(encoding="utf-8"))
TYPER = json.loads((HER / "fixtures" / "typer.json").read_text(encoding="utf-8"))
E = {e["qid"]: e for e in ALLE}


def kontekst(entiteter=None, fejl=None, typer_=None):
    ents = ALLE if entiteter is None else entiteter
    return match.byg_kontekst(ents, [e for e in ents if e.get("befolkning")], TYPER if typer_ is None else typer_,
                              fejl)


def sted(navn, id_=1, punkt=None):
    return {"art": "sted", "id": id_, "navn": navn, "foraelderpunkt": punkt}


def gods(navn, id_=1, punkt=None, slags="gård"):
    return {"art": "gods", "id": id_, "navn": navn, "foraelderpunkt": punkt, "slags": slags}


def klassificer(raekke, k=None):
    k = k or kontekst()
    return match.klassificer(raekke, match.slaa_op(raekke["navn"], k), k)


# --- normalisering (målingens regler, uændret) -------------------------------------------------------------------

def test_norm_som_maalingen():
    assert match.norm("Gut Tresdorf") == "tresdorf"
    assert match.norm("Aarhus") == "arhus"
    assert match.norm("København") == "kobenhavn"
    assert match.norm("Frisenvold Herregård") == "frisenvold"


def test_varianter_som_maalingen():
    assert match.varianter("Selent Kirke") == [("Selent Kirke", "fuld"), ("Selent", "by")]
    assert match.varianter("Skovridergården ved Støvring") == [("Skovridergården", "fuld")]
    assert match.varianter("") == []


def test_godsnavn_uden_tilfoejelser():
    assert match.varianter("Stamhuset Frisenvold (1731)")[0][0] == "Frisenvold"


# --- forkortelser og henvisninger ---------------------------------------------------------------------------------

def test_foldud():
    assert match.foldud("Kbhvn.") == "København"
    assert match.foldud("Jordløse K.") == "Jordløse Kirke"
    assert match.foldud("Vesterby S.") == "Vesterby Sogn"
    assert match.foldud("Nørre H.") == "Nørre Herred"
    # Et forbogstav forrest er ikke en forkortelse af Kirke/Sogn (»S. Nicolai« = Sankt).
    assert match.foldud("S. Nicolai") == "S. Nicolai"


def test_forkortelse_matcher_efter_foldning():
    r = klassificer(sted("Kbhvn."))
    assert (r["niveau"], r["qid"], r["type"], r["sikkerhed"]) == (1, "Q100010", "by", "sikker")
    r = klassificer(sted("Jordløse K."))
    assert (r["niveau"], r["qid"], r["type"]) == (1, "Q100011", "kirke")


def test_smst_er_niveau_4():
    for navn in ("smst.", "Smst.", "sammesteds"):
        r = klassificer(sted(navn))
        assert r["niveau"] == 4 and r["qid"] is None, navn


# --- typetabel ---------------------------------------------------------------------------------------------------

def test_typetabel():
    assert typer.p31_til_type(["palace"]) == "bygning"
    assert typer.p31_til_type(["manor house"]) == "gods"
    assert typer.p31_til_type(["Ortsteil"]) == "bydel"
    assert typer.p31_til_type(["street"]) == "gade"
    assert typer.p31_til_type(["country"]) == "land"
    assert typer.p31_til_type(["manor house", "castle"]) == "gods"
    assert typer.p31_til_type(["city", "urban district of Germany"]) == "by"
    # Eksakt, ikke delstreng: valgkredsen er ikke en bydel, og en boligbebyggelse er ikke et gods.
    assert typer.p31_til_type(["electoral district"]) is None
    assert typer.er_administrativ(["Bundestag constituency"])
    assert typer.p31_til_type(["housing estate"]) is None
    assert typer.p31_til_type(["helt ukendt type"]) is None


def test_palae_bliver_bygning_og_gade_bliver_gade():
    r = klassificer(sted("Amalieholm Palæ"))
    assert (r["niveau"], r["type"], r["sikkerhed"]) == (1, "bygning", "sikker")
    r = klassificer(sted("Lærkegade"))
    assert (r["niveau"], r["type"]) == (1, "gade")


def test_land_faar_type_men_ingen_koordinat():
    r = klassificer(sted("Danmark"))
    assert r["niveau"] == 1 and r["type"] == "land" and r["qid"] == "Q100015"
    assert r["lat"] is None and r["lon"] is None and r["sikkerhed"] is None


def test_valgkreds_viger_for_by_emnet():
    r = klassificer(sted("Kiel"))
    assert (r["niveau"], r["qid"], r["type"], r["sikkerhed"]) == (1, "Q100008", "by", "sikker")


def test_ortsteil_bliver_bydel():
    r = klassificer(sted("Nørrevig"))
    assert (r["niveau"], r["type"]) == (1, "bydel")


def test_skibsvrag_er_ingen_kandidat():
    r = klassificer(sted("Tornekær"))
    assert r["niveau"] == 4


def test_kun_ukendt_type_er_niveau_3():
    r = klassificer(sted("Bøgely"))
    assert r["niveau"] == 3 and r["qid"] is None


# --- navnefælle -------------------------------------------------------------------------------------------------

def test_navnefaelle_storby_sender_kernematch_til_niveau_3():
    r = klassificer(sted("Paris"))
    assert r["niveau"] == 3 and r["qid"] is None
    assert "navnefælle" in r["grund"]


def test_uden_navnefaelle_er_landsbyen_sikker():
    uden_storby = [e for e in ALLE if e["qid"] != "Q100002"]
    r = klassificer(sted("Paris"), kontekst(uden_storby))
    assert (r["niveau"], r["qid"]) == (1, "Q100001")


def test_storbyen_selv_i_kernen_er_ikke_navnefaelle():
    # Kiel står både i kernen og på bylisten (samme QID): ingen navnefælle.
    assert klassificer(sted("Kiel"))["niveau"] == 1


def test_kun_fundet_uden_for_kernen_er_hoejst_niveau_2():
    uden_landsby = [e for e in ALLE if e["qid"] != "Q100001"]
    k = kontekst(uden_landsby)
    r = klassificer(sted("Paris"), k)
    assert (r["niveau"], r["qid"]) == (2, "Q100002")
    assert r["sikkerhed"] == "omtrentlig"  # spec D.1: niveau 2 er omtrentlig (fix-runde 1, Important 2)
    vist =match.vis_kandidater(sted("Paris"), match.slaa_op("Paris", k), k, r)
    assert vist[0]["qid"] == "Q100002" and vist[0]["kerne"] is False


def test_klassificer_giver_praecis_briefens_felter():
    assert set(klassificer(sted("Kiel"))) == {"niveau", "sikkerhed", "qid", "lat", "lon", "type", "grund", "qid_rolle"}


def test_navnefaellen_vises_blandt_kandidaterne():
    k = kontekst()
    r = klassificer(sted("Paris"), k)
    assert {"Q100001", "Q100002"} <= {x["qid"] for x in match.vis_kandidater(sted("Paris"), match.slaa_op("Paris", k),
                                                                            k, r)}


# --- kontekst ---------------------------------------------------------------------------------------------------

def test_kontekst_osterhof_ved_itzehoe_300_km_er_niveau_3():
    r = klassificer(sted("Osterhof ved Itzehoe"))
    assert r["niveau"] == 3 and r["qid"] is None
    assert "kontekst" in r["grund"]


def test_kontekst_skovridergaarden_ved_stoevring_ved_klampenborg_er_niveau_3():
    r = klassificer(sted("Skovridergården ved Støvring"))
    assert r["niveau"] == 3 and r["qid"] is None


def test_kontekst_overholdt_giver_match():
    naer = dict(E["Q100006"], qid="Q100099", lat=56.87, lon=9.86)
    ents = [e for e in ALLE if e["qid"] != "Q100006"] + [naer]
    r = klassificer(sted("Skovridergården ved Støvring"), kontekst(ents))
    assert (r["niveau"], r["qid"]) == (1, "Q100099")


def test_overordnet_steds_punkt_vaelger_blandt_navnefaeller():
    assert klassificer(sted("Sankt Marien Kirke"))["niveau"] == 3
    r = klassificer(sted("Sankt Marien Kirke", punkt={"lat": 54.52, "lon": 9.55}))
    assert (r["niveau"], r["qid"], r["type"]) == (1, "Q100013", "kirke")


def test_kontekst_med_ukendt_type_staar_stadig_som_krav():
    # Fejl lukket: Støvring med et typenavn, tabellen ikke kender, er stadig et punkt — ellers forsvandt kravet, og
    # Skovridergården ved Klampenborg blev niveau 1.
    ents = [dict(e, p31=["Q9017"]) if e["qid"] == "Q100005" else e for e in ALLE]
    assert klassificer(sted("Skovridergården ved Støvring"), kontekst(ents))["niveau"] == 3


def test_kontekst_med_fejlede_typenavne_er_fejl():
    k = kontekst(fejl={"fliser": [], "lande": [], "typer": ["Q9003"]})  # Støvrings type
    assert klassificer(sted("Skovridergården ved Støvring"), k)["niveau"] == "fejl"


def test_ufundet_kontekst_med_ufuldstaendig_byliste_er_fejl():
    # En kirke med eget emne går fri af navnefælletjekket; kun den ufundne tilføjelse kan gøre den til `fejl`.
    k = kontekst(fejl={"fliser": [], "lande": ["Q183"], "typer": []})
    assert klassificer(sted("Jordløse Kirke ved Ukendtrup"), k)["niveau"] == "fejl"


def test_ufundet_punkttilfoejelse_er_niveau_3():
    # Fix-runde 1, Important 4: »ved Ukendtrup« burde være et punkt, men findes ikke → identiteten er usikker.
    r = klassificer(sted("Jordløse Kirke ved Ukendtrup"))
    assert r["niveau"] == 3 and r["qid"] is None and "kontekst ikke fundet" in r["grund"]


def test_tilfoejelse_der_er_et_omraade_giver_intet_krav():
    # Et områdenavn (herred) giver hverken krav eller bekræftelse, og grunden siger ikke »ikke fundet«.
    r = klassificer(sted("Jordløse Kirke, Vesterby Herred"))
    assert r["niveau"] == 1 and "ikke fundet" not in r["grund"] and "område" in r["grund"]
    # Et område, der findes som område (Holsten = historisk region), giver heller intet krav.
    r = klassificer(sted("Jordløse Kirke, Holsten"))
    assert r["niveau"] == 1 and "ikke fundet" not in r["grund"]


def test_noegent_stednavn_er_byen_ikke_slottet_ved_den():
    # »Schloss Brombøl« normaliseres til »brombol« og ligger 1 km fra byen: ét sted, men stedet er byen.
    r = klassificer(sted("Brombøl"))
    assert (r["niveau"], r["qid"], r["type"]) == (1, "Q100024", "by")


def test_gods_vaelger_slottet_ved_byen():
    r = klassificer(gods("Brombøl"))
    assert (r["niveau"], r["qid"], r["type"], r["sikkerhed"]) == (1, "Q100025", "gods", "sikker")


def test_gods_paa_generisk_bygning_er_niveau_3():
    r = klassificer(gods("Vindelhus"))
    assert r["niveau"] == 3 and r["qid"] is None


def test_ufundet_sogn_er_en_ufundet_punkttilfoejelse():
    # Fix-runde 2, Open 1: »Vesterby S.« (sogn) findes ikke; et sogn er et punkt, ikke et område → niveau 3, selv om
    # der kun findes én »Lunde«.
    r = klassificer(sted("Lunde, Vesterby S."))
    assert r["niveau"] == 3 and r["qid"] is None and "kontekst ikke fundet" in r["grund"]


def test_omraadetilfoejelse_med_ufuldstaendig_byliste_er_fejl():
    # Fix-runde 2, B2: et område (fundet eller efter navnet) kan dække over en by, bylisten mangler.
    k = kontekst(fejl={"fliser": [], "lande": ["Q183"], "typer": []})
    assert klassificer(sted("Jordløse Kirke, Holsten"), k)["niveau"] == "fejl"
    assert klassificer(sted("Jordløse Kirke, Vesterby Herred"), k)["niveau"] == "fejl"


def test_bygningsnavn_paa_generisk_bygning_er_niveau_3():
    # Fix-runde 2, B3: »Vindelhus Slot« med kun et »house« får samme filter som et gods.
    r = klassificer(sted("Vindelhus Slot"))
    assert r["niveau"] == 3 and r["qid"] is None


def test_bygningsnavn_gaar_ikke_fri_af_navnefaelletjekket():
    # Fix-runde 2, B3: »Hannover Slot« → slottet ved landsbyen Hannover, men storbyen Hannover hedder det samme.
    r = klassificer(sted("Hannover Slot"))
    assert r["niveau"] == 3 and "navnefælle" in r["grund"]


def test_omraadetilfoejelse_bekraefter_intet():
    # »Vesterby Herred« er et område: intet afstandskrav, men heller ingen bekræftelse — navnefællereglen gælder stadig.
    r = klassificer(sted("Paris, Vesterby Herred"))
    assert r["niveau"] == 3 and "navnefælle" in r["grund"]


def test_husum_kommaform_med_kirke_i_luebeck_er_ikke_niveau_1():
    # Spec D.3: »Sankt Marien Kirke, Husum« må ikke blive kirken i Lübeck (~150 km fra Husum).
    luebeck = {"qid": "Q100040", "names": ["Sankt Marien Kirke"], "p31": ["Q9006"], "lat": 53.87, "lon": 10.69}
    ents = [e for e in ALLE if e["qid"] not in ("Q100013", "Q100014")] + [luebeck]
    r = klassificer(sted("Sankt Marien Kirke, Husum"), kontekst(ents))
    assert r["niveau"] == 3 and r["qid"] is None and "kontekstbrud" in r["grund"]


@pytest.mark.parametrize("navn", ["Wittenberg", "Hannover"])
def test_navnefaelle_wittenberg_og_hannover(navn):
    # Spec D.2: landsbyen i kernen må ikke vinde over storbyen uden for kernen.
    r = klassificer(sted(navn))
    assert r["niveau"] == 3 and r["qid"] is None and "navnefælle" in r["grund"]


# --- kirke → by -------------------------------------------------------------------------------------------------

def test_kirke_uden_eget_emne_faar_byen_omtrentligt():
    r = klassificer(sted("Selent Kirke"))
    assert (r["niveau"], r["sikkerhed"], r["qid"]) == (2, "omtrentlig", "Q100007")
    assert r["type"] == "kirke"  # stedet er en kirke; punktet er byens


# --- godser -----------------------------------------------------------------------------------------------------

def test_gods_paa_herregaard_er_sikkert():
    r = klassificer(gods("Stamhuset Frisenvold (1731)"))
    assert (r["niveau"], r["qid"], r["type"], r["sikkerhed"]) == (1, "Q100012", "gods", "sikker")


def test_gods_paa_landsby_er_omtrentligt():
    landsby_alene = [e for e in ALLE if e["qid"] != "Q100017"]
    r = klassificer(gods("Ravnsholt"), kontekst(landsby_alene))
    assert (r["niveau"], r["qid"], r["type"], r["sikkerhed"]) == (2, "Q100018", "gods", "omtrentlig")


def test_gods_foretraekker_herregaarden_for_landsbyen():
    r = klassificer(gods("Ravnsholt"))
    assert (r["niveau"], r["qid"]) == (1, "Q100017")


def test_majorat_med_omraade_er_region_uden_koordinat():
    r = klassificer(gods("Grevskabet Lindeborg", slags="grevskab"))
    assert (r["niveau"], r["type"], r["lat"], r["lon"], r["sikkerhed"]) == (1, "region", None, None, None)


@pytest.mark.parametrize("slags", ["gård", None])
def test_kun_majorater_kan_matche_et_omraade(slags):
    # Fix-runde 1 (minor): et almindeligt gods (eller ukendt art) med kun et område som kandidat er usikkert.
    r = klassificer(gods("Grevskabet Lindeborg", slags=slags))
    assert r["niveau"] == 3 and r["qid"] is None


def test_slot_i_navnet_vaelger_slottet():
    r = klassificer(sted("Brombøl Slot"))
    assert (r["niveau"], r["qid"], r["type"]) == (1, "Q100025", "bygning")


def test_slot_i_navnet_uden_bygningskandidat_er_niveau_3():
    # »Selent Slot«: kun byen Selent findes; navnet siger bygning, så byens punkt skrives ikke som sikkert.
    for navn in ("Selent Slot", "Schloss Selent"):
        r = klassificer(sted(navn))
        assert r["niveau"] == 3 and r["qid"] is None, navn


# --- fejl -------------------------------------------------------------------------------------------------------

def test_fejlet_flise_giver_fejl_aldrig_4():
    k = kontekst(fejl={"fliser": ["t_8.0_53.0_8.25_53.25"], "lande": [], "typer": []})
    r = klassificer(sted("Ukendtrup"), k)
    assert r["niveau"] == "fejl"
    assert klassificer(sted("Paris"), k)["niveau"] == "fejl"


def test_fejlet_byliste_giver_fejl_for_niveau_4_og_navnefaelletjek():
    k = kontekst(fejl={"fliser": [], "lande": ["Q142"], "typer": []})
    assert klassificer(sted("Ukendtrup"), k)["niveau"] == "fejl"
    uden_storby = [e for e in ALLE if e["qid"] != "Q100002"]
    k2 = kontekst(uden_storby, fejl={"fliser": [], "lande": ["Q142"], "typer": []})
    assert klassificer(sted("Paris"), k2)["niveau"] == "fejl"
    # En kirke med eget emne afhænger ikke af bylisten.
    assert klassificer(sted("Jordløse K."), k)["niveau"] == 1


def test_fejlet_typenavn_giver_fejl():
    k = kontekst(fejl={"fliser": [], "lande": [], "typer": ["Q9004"]})
    assert klassificer(gods("Frisenvold"), k)["niveau"] == "fejl"
    assert klassificer(sted("smst."), k)["niveau"] == 4


# --- godshandling (spec B) --------------------------------------------------------------------------------------

def res(qid, niveau=1, type_="gods", lat=56.0, lon=10.0, sikkerhed="sikker", rolle="identitet"):
    return {"niveau": niveau, "sikkerhed": sikkerhed, "qid": qid, "lat": lat, "lon": lon, "type": type_, "grund": "",
            "qid_rolle": rolle if qid else None}


INGEN = {"niveau": 4, "sikkerhed": None, "qid": None, "lat": None, "lon": None, "type": None, "grund": "intet"}


def est(id_, navn, sted_id=None, slags="gods"):
    return {"id": id_, "navn": navn, "slags": slags, "sted_id": sted_id}


def pl(id_, navn, type_=None, parent_id=None, m=None):
    return {"id": id_, "navn": navn, "type": type_, "parent_id": parent_id, "match": m}


def test_godser_med_samme_qid_deler_sted():
    h = match.godshandlinger([est(1, "Stamhuset Frisenvold (1731)"), est(2, "Frisenvold")], [],
                             {1: res("Q100012"), 2: res("Q100012")})
    assert len(h) == 1
    assert h[0]["estate_ids"] == [1, 2] and h[0]["genbrug_place_id"] is None
    assert h[0]["navn"] == "Frisenvold" and h[0]["qid"] == "Q100012" and h[0]["type"] == "gods"


def test_eksisterende_sted_med_samme_navn_og_qid_genbruges():
    h = match.godshandlinger([est(1, "Frisenvold")], [pl(50, "Frisenvold", m=res("Q100012"))], {1: res("Q100012")})
    assert h[0]["genbrug_place_id"] == 50


def test_navneregel_sted_med_landsbyens_qid_matches_til_godset():
    h = match.godshandlinger([est(1, "Ravnsholt")], [pl(51, "Ravnsholt", m=res("Q100018", type_="by"))],
                             {1: res("Q100017")})
    assert h[0]["genbrug_place_id"] == 51 and h[0]["qid"] == "Q100017"
    assert 51 in h[0]["omklassificer"]


def test_gods_i_sogn_faar_sognet_som_overordnet():
    for sognenavn, type_ in (("Vesterby Sogn", None), ("Vesterby S.", None), ("Vesterby", "sogn")):
        h = match.godshandlinger([est(1, "Ravnsholt", sted_id=60)], [pl(60, sognenavn, type_=type_)],
                                 {1: res("Q100017")})
        assert h[0]["parent_id"] == 60 and h[0]["genbrug_place_id"] is None, sognenavn


def test_gods_hvis_sted_er_samme_navn_ikke_sogn_genbruger_det():
    h = match.godshandlinger([est(1, "Ravnsholt", sted_id=61)], [pl(61, "Ravnsholt", type_=None)],
                             {1: res("Q100017")})
    assert h[0]["genbrug_place_id"] == 61 and h[0]["parent_id"] is None


def test_majorat_med_omraadematch_er_region_uden_koordinat():
    h = match.godshandlinger([est(1, "Grevskabet Lindeborg", slags="grevskab")], [],
                             {1: res("Q100016", type_="region", lat=None, lon=None, sikkerhed=None)})
    assert h[0]["type"] == "region" and h[0]["lat"] is None and h[0]["lon"] is None


def test_gods_uden_match_faar_nyt_sted_uden_koordinat():
    h = match.godshandlinger([est(1, "Tornekær", sted_id=60)], [pl(60, "Vesterby Sogn")], {1: INGEN})
    assert h[0]["genbrug_place_id"] is None and h[0]["lat"] is None and h[0]["qid"] is None
    assert h[0]["type"] == "gods" and h[0]["parent_id"] == 60 and h[0]["navn"] == "Tornekær"


def test_genbrugt_sted_med_anden_foraelder_beholder_den():
    h = match.godshandlinger([est(1, "Ravnsholt", sted_id=60)],
                             [pl(60, "Vesterby Sogn"), pl(61, "Ravnsholt", parent_id=70)], {1: res("Q100017")})
    assert h[0]["genbrug_place_id"] == 61 and h[0]["parent_id"] is None


def test_navneregel_matcher_paa_stedets_hele_navn():
    # Fix-runde 1, Important 1: »Ravnsholt ved Kiel« (niveau 3, kontekstbrud) er ikke den danske herregård Ravnsholt.
    m = {"niveau": 3, "sikkerhed": None, "qid": None, "lat": None, "lon": None, "type": None,
         "grund": "kontekstbrud: ingen kandidat inden for 25 km af konteksten"}
    h = match.godshandlinger([est(1, "Ravnsholt")], [pl(51, "Ravnsholt ved Kiel", m=m)], {1: res("Q100017")})
    assert h[0]["genbrug_place_id"] is None and h[0]["omklassificer"] == []


def test_navneregel_kraever_at_stedets_kontekst_holder_for_godsets_punkt():
    # Stedet hedder blot »Ravnsholt«, men dets overordnede sted ligger ved Kiel; godset ligger på Sjælland.
    sted_ = dict(pl(52, "Ravnsholt", m=res("Q100018", type_="by", lat=55.51, lon=11.52)),
                 kontekstkrav=[[{"lat": 54.32, "lon": 10.14}]])
    h = match.godshandlinger([est(1, "Ravnsholt")], [sted_], {1: res("Q100017", lat=55.5, lon=11.5)})
    assert h[0]["genbrug_place_id"] is None and h[0]["omklassificer"] == []
    # Holder konteksten (overordnet sted nær godset), gælder navnereglen.
    sted_["kontekstkrav"] = [[{"lat": 55.45, "lon": 11.45}]]
    h = match.godshandlinger([est(1, "Ravnsholt")], [sted_], {1: res("Q100017", lat=55.5, lon=11.5)})
    assert h[0]["genbrug_place_id"] == 52


def test_navneregel_loefter_ikke_navnefaelle_eller_fejl():
    navnefaelle = {"niveau": 3, "sikkerhed": None, "qid": None, "lat": None, "lon": None, "type": None,
                   "grund": "navnefælle: Lutherstadt Wittenberg (Q100032, 45000 indb.) uden for kernen"}
    fejl = {"niveau": "fejl", "sikkerhed": None, "qid": None, "lat": None, "lon": None, "type": None, "grund": "x"}
    for m in (navnefaelle, fejl):
        h = match.godshandlinger([est(1, "Wittenberg")], [pl(53, "Wittenberg", m=m)], {1: res("Q100077")})
        assert h[0]["genbrug_place_id"] is None and h[0]["omklassificer"] == [], m["grund"]


def test_sted_uden_for_d0_genbruges_men_slaas_ikke_op():
    # Fix-runde 1, Important 6: stedet findes kun i alle_steder.json (match None) — det bliver godsstedet.
    h = match.godshandlinger([est(1, "Ravnsholt")], [pl(80, "Ravnsholt", m=None)], {1: res("Q100017")})
    assert h[0]["genbrug_place_id"] == 80


def test_to_godser_med_forskellig_qid_om_samme_stednavn_genbruger_ikke():
    h = match.godshandlinger([est(1, "Ravnsholt"), est(2, "Ravnsholt")], [pl(61, "Ravnsholt")],
                             {1: res("Q100017"), 2: res("Q100088")})
    assert [x["genbrug_place_id"] for x in h] == [None, None]
    assert all(x["konflikt"] == [61] for x in h)


# --- SPARQL-laget og hele kæden (injiceret run, intet netværk) -----------------------------------------------------

BOKS = (8.0, 53.0, 15.5, 58.0)
TRIN = 2.5


def _binding(e, flise=False):
    # Flise-forespørgslen returnerer også P17 (land) som ?land; byforespørgslen gør det ikke (landet er dens parameter).
    return {"item": {"value": "http://www.wikidata.org/entity/" + e["qid"]},
            "c": {"value": f"Point({e['lon']} {e['lat']})"},
            "p31": {"value": "|".join("http://www.wikidata.org/entity/" + t for t in e["p31"])},
            "names": {"value": "|".join(e["names"])},
            **({"land": {"value": "http://www.wikidata.org/entity/" + e["land"] if e.get("land") else ""}}
               if flise else {}),
            **({"befolkning": {"value": str(e["befolkning"])}} if e.get("befolkning") else {})}


LANDENAVNE = {"Q183": "Tyskland", "Q35": "Danmark", "Q142": "Frankrig"}  # da-labels; andre lande: ingen label (→ kode)
FLISE_FORM = ('(GROUP_CONCAT(DISTINCT ?l;separator="|") AS ?land)', "OPTIONAL { ?item wdt:P17 ?l }")


# Landelisten, som den falske tjeneste svarer med: de fem ankerlande (rigtige QID'er: DK, DE, FR, PL, SE) og opdigtede
# fyldlande, så gulvet (MIN_LANDE) nås. Byerne i fiksturerne hører til ankerlandene.
ANKER = ("Q35", "Q183", "Q142", "Q36", "Q34")
FYLD = tuple(f"Q91{n:03d}" for n in range(40))
BY_FORM = re.compile(r"\?item wdt:P17 wd:(Q\d+) ; wdt:P1082 \?pop ; wdt:P625 \?c \.\n FILTER\(\?pop >= (\d+)")


class FalskWikidata:
    """Svarer kun på forespørgsler af præcis den form, wikidata.py skal sende, ud fra fiksturerne; alt andet er en
    AssertionError. `fejl_ved` er et regex; matcher forespørgslen, rejses en fejl (som et opgivet kald). `lande`
    erstatter landelisten; `tomme_byer` svarer »ok« med en tom byliste."""

    def __init__(self, fejl_ved=None, lande=None, tomme_byer=False):
        self.fejl_ved = fejl_ved
        self.lande = ANKER + FYLD if lande is None else lande
        self.tomme_byer = tomme_byer
        self.kald = []

    def __call__(self, q):
        self.kald.append(q)
        if self.fejl_ved and re.search(self.fejl_ved, q, re.S):
            raise wikidata.HentFejl("falsk fejl")
        m = re.search(r'cornerSouthWest "Point\(([-0-9.]+) ([-0-9.]+)\)".*cornerNorthEast "Point\(([-0-9.]+) '
                      r'([-0-9.]+)\)"', q, re.S)
        if m:
            assert all(d in q for d in FLISE_FORM), "flise-forespørgslen skal hente P17 som ?land: " + q[:300]
            w, s, e_, n = map(float, m.groups())
            return [_binding(e, flise=True) for e in ALLE if w <= e["lon"] < e_ and s <= e["lat"] < n]
        if all(d in q for d in ("{ ?land wdt:P31 wd:Q6256 }", "{ ?land wdt:P31 wd:Q3624078 }",
                                "?land wdt:P30 wd:Q46 .")):
            return [{"land": {"value": "http://www.wikidata.org/entity/" + q_}} for q_ in self.lande]
        m = BY_FORM.search(q)
        if m:
            if self.tomme_byer:
                return []
            return [_binding(e) for e in ALLE if e.get("land") == m.group(1)
                    and e.get("befolkning", 0) >= int(m.group(2))]
        m = re.search(r"VALUES \?t \{([^}]*)\}", q)
        if m:
            qids = [t.split(":")[1] for t in m.group(1).split()]
            return [{"t": {"value": "http://www.wikidata.org/entity/" + t}, "l": {"value": TYPER[t]},
                     "sprog": {"value": "en"}} for t in qids if t in TYPER] + \
                   [{"t": {"value": "http://www.wikidata.org/entity/" + t}, "l": {"value": LANDENAVNE[t]},
                     "sprog": {"value": "da"}} for t in qids if t in LANDENAVNE]
        raise AssertionError("ukendt forespørgsel: " + q[:200])


def falsk_etiket_api(ids):
    """wbgetentities-svaret for fiksturerne: første navn er labelen, resten aliaser; ukendte QID'er er `missing`."""
    ud = {}
    for q in ids:
        e = E.get(q)
        if e is None:
            ud[q] = {"id": q, "missing": ""}
            continue
        ud[q] = {"id": q, "labels": {"en": {"language": "en", "value": e["names"][0]}},
                 "aliases": {"en": [{"language": "en", "value": n} for n in e["names"][1:]]}}
    return ud


def _koer(mappe):
    """match.koer som operatøren kører den: mangler etiketter, hentes de (falsk API), og match køres igen."""
    ud = match.koer(mappe, BOKS, TRIN)
    if ud.get("mangler_etiketter"):
        wikidata.hent_etiketter(mappe, api=falsk_etiket_api, sov=lambda s: None)
        ud = match.koer(mappe, BOKS, TRIN)
    return ud


def _skriv_udtraek(mappe, frisenvold=None, ekstra_steder=()):
    steder = [
        {"id": 1, "navn": "Paris", "type": None, "parent_id": None, "lat": None, "lon": None, "koord_kilde": None,
         "koord_sikkerhed": None, "wikidata_qid": None, "n_offentlige": 3, "n_godser": 0},
        {"id": 2, "navn": "smst.", "type": None, "parent_id": None, "lat": None, "lon": None, "koord_kilde": None,
         "koord_sikkerhed": None, "wikidata_qid": None, "n_offentlige": 2, "n_godser": 0},
        {"id": 3, "navn": "Vesterby S.", "type": None, "parent_id": None, "lat": None, "lon": None,
         "koord_kilde": None, "koord_sikkerhed": None, "wikidata_qid": None, "n_offentlige": 0, "n_godser": 1},
        {"id": 4, "navn": "Ravnsholt", "type": None, "parent_id": None, "lat": None, "lon": None,
         "koord_kilde": None, "koord_sikkerhed": None, "wikidata_qid": None, "n_offentlige": 1, "n_godser": 0},
        {"id": 5, "navn": "Kbhvn.", "type": None, "parent_id": None, "lat": None, "lon": None,
         "koord_kilde": None, "koord_sikkerhed": None, "wikidata_qid": None, "n_offentlige": 4, "n_godser": 0},
    ]
    godser = [
        {"id": 10, "navn": "Stamhuset Frisenvold (1731)", "slags": "stamhus", "sted_id": 3, "godssted_id": None},
        {"id": 11, "navn": "Frisenvold", "slags": "gods", "sted_id": None, "godssted_id": None},
        {"id": 12, "navn": "Ravnsholt", "slags": "gård", "sted_id": None, "godssted_id": None},
    ]
    # alle_steder.json: alle steder (kun genbrug). Sted 9 »Frisenvold« bruges ikke af offentlige fakta (ikke i D.0).
    felter = ("id", "navn", "type", "parent_id", "lat", "lon")
    alle = [{f: s[f] for f in felter} for s in steder] + [
        {"id": 9, "navn": "Frisenvold", "type": None, "parent_id": None, "lat": None, "lon": None,
         **(frisenvold or {})}, *ekstra_steder]
    (mappe / "steder.json").write_text(json.dumps(steder), encoding="utf-8")
    (mappe / "godser.json").write_text(json.dumps(godser), encoding="utf-8")
    (mappe / "alle_steder.json").write_text(json.dumps(alle), encoding="utf-8")


def _laes_jsonl(sti):
    return [json.loads(l) for l in sti.read_text(encoding="utf-8").splitlines() if l.strip()]


def test_hele_kaeden(tmp_path):
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(), boks=BOKS, trin=TRIN, sov=lambda s: None)
    _koer(tmp_path)
    linjer = _laes_jsonl(tmp_path / "match.jsonl")
    nøgler = {"art", "id", "navn", "niveau", "sikkerhed", "qid", "qid_rolle", "lat", "lon", "type", "godshandling", "foer",
              "kandidater"}
    assert all(set(l) == nøgler for l in linjer)
    r = {(l["art"], l["id"]): l for l in linjer}
    assert r[("sted", 1)]["niveau"] == 3  # Paris: navnefælle
    assert r[("sted", 2)]["niveau"] == 4  # smst.
    assert (r[("sted", 5)]["niveau"], r[("sted", 5)]["qid"]) == (1, "Q100010")
    assert set(r[("sted", 5)]["foer"]) == {"navn", "lat", "lon", "type", "parent_id", "koord_kilde",
                                           "koord_sikkerhed", "wikidata_qid"}
    # Godserne 10 og 11 deler Frisenvold; sognet (Vesterby S.) er overordnet sted. Stedet Frisenvold (9) findes kun i
    # alle_steder.json: det genbruges, men slås ikke op og får ingen linje (fix-runde 1, Important 6).
    g10, g11 = r[("gods", 10)], r[("gods", 11)]
    assert g10["godshandling"] == g11["godshandling"] == {"estate_ids": [10, 11], "genbrug_place_id": 9,
                                                          "parent_id": 3, "foelger_steder": [9]}
    assert ("sted", 9) not in r
    assert set(g10["foer"]) == {"navn", "slags", "sted_id", "godssted_id"}
    # Navneregel: stedet Ravnsholt følger godset (herregården), ikke landsbyen, og sted- og godslinje er enige.
    g12, s4 = r[("gods", 12)], r[("sted", 4)]
    assert g12["godshandling"]["genbrug_place_id"] == 4
    assert (s4["qid"], s4["type"], s4["lat"], s4["lon"]) == (g12["qid"], g12["type"], g12["lat"], g12["lon"])
    assert s4["qid"] == "Q100017" and s4["type"] == "gods"
    assert (tmp_path / "match.jsonl.sha256").read_text().split()[0]
    grunde = _laes_jsonl(tmp_path / "match-grunde.jsonl")
    assert {(g["art"], g["id"]) for g in grunde} == set(r)


def test_fejlet_flise_i_kaeden_giver_fejl_og_genoptages(tmp_path):
    _skriv_udtraek(tmp_path)
    # Flisen med København (lon 10.5-13, lat 55.5-58) fejler.
    wikidata.hent_alt(tmp_path, run=FalskWikidata(fejl_ved=r'cornerSouthWest "Point\(10\.5 55\.5\)'), boks=BOKS,
                      trin=TRIN, sov=lambda s: None)
    data = wikidata.indlaes(tmp_path, boks=BOKS, trin=TRIN)
    assert data["fejl"]["fliser"]
    ud = _koer(tmp_path)
    linjer = _laes_jsonl(tmp_path / "match.jsonl")
    assert {l["niveau"] for l in linjer if l["navn"] != "smst."} == {"fejl"}
    assert 4 not in {l["niveau"] for l in linjer if l["navn"] != "smst."}
    # Fix-runde 1, Important 5: ingen frossen fil, så længe en række er 'fejl'.
    assert ud["fejl"] > 0 and ud["sha256"] is None
    assert not (tmp_path / "match.jsonl.sha256").exists()
    # Genkørsel henter kun den fejlede flise igen og retter rækkerne.
    falsk = FalskWikidata()
    wikidata.hent_alt(tmp_path, run=falsk, boks=BOKS, trin=TRIN, sov=lambda s: None)
    assert sum("cornerSouthWest" in q for q in falsk.kald) == 1
    assert wikidata.indlaes(tmp_path, boks=BOKS, trin=TRIN)["fejl"]["fliser"] == []
    _koer(tmp_path)
    assert "fejl" not in {l["niveau"] for l in _laes_jsonl(tmp_path / "match.jsonl")}


@pytest.mark.parametrize("frisenvold,ekstra,genbrug", [
    # Forælderen (kun i alle_steder.json) ligger ved Kiel, ~240 km fra herregården Frisenvold → ikke genbrug.
    ({"parent_id": 20}, [{"id": 20, "navn": "Opdigtet Amt", "type": None, "parent_id": None, "lat": 54.32,
                          "lon": 10.14}], None),
    # Stedets egen gemte koordinat ligger langt væk → ikke genbrug.
    ({"lat": 54.0, "lon": 12.0}, [], None),
    # Stedets egen gemte koordinat ligger ved herregården → genbrug.
    ({"lat": 56.46, "lon": 10.21}, [], 9),
])
def test_genbrugsmaal_uden_for_d0_skal_overholde_gemte_punkter(tmp_path, frisenvold, ekstra, genbrug):
    # Fix-runde 2, Open 2: et sted fra alle_steder.json får krav fra forælderens og sit eget gemte punkt.
    _skriv_udtraek(tmp_path, frisenvold=frisenvold, ekstra_steder=ekstra)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(), boks=BOKS, trin=TRIN, sov=lambda s: None)
    _koer(tmp_path)
    r = {(l["art"], l["id"]): l for l in _laes_jsonl(tmp_path / "match.jsonl")}
    assert r[("gods", 10)]["godshandling"]["genbrug_place_id"] == genbrug
    assert ("sted", 9) not in r


def test_sha_udskrives_ikke_ved_fejl(tmp_path, capsys):
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(fejl_ved=r'cornerSouthWest "Point\(10\.5 55\.5\)'), boks=BOKS,
                      trin=TRIN, sov=lambda s: None)
    capsys.readouterr()
    _koer(tmp_path)
    ud = capsys.readouterr().out
    assert re.search(r"sha256 [0-9a-f]{64}", ud) is None and "TILBAGEHOLDT" in ud


def test_gammel_sha_fjernes_og_main_giver_1_ved_fejl(tmp_path):
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(), boks=BOKS, trin=TRIN, sov=lambda s: None)
    assert _koer(tmp_path)["fejl"] == 0
    assert (tmp_path / "match.jsonl.sha256").exists()
    # main bruger det rigtige net (0,25°), som denne cache ikke dækker: alle rækker er 'fejl'.
    assert match.main([str(tmp_path)]) == 1
    assert not (tmp_path / "match.jsonl.sha256").exists()


def _koer_med(tmp_path, falsk):
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=falsk, boks=BOKS, trin=TRIN, sov=lambda s: None)
    _koer(tmp_path)
    return (wikidata.indlaes(tmp_path, boks=BOKS, trin=TRIN)["fejl"]["lande"],
            {(l["art"], l["id"]): l for l in _laes_jsonl(tmp_path / "match.jsonl")})


def test_landeliste_uden_ankerland_er_fejl(tmp_path):
    # Fix-runde 1, Important 3: landelisten kommer »ok« tilbage, men Polen mangler → bylisten er ikke komplet.
    lande, r = _koer_med(tmp_path, FalskWikidata(lande=tuple(q for q in ANKER + FYLD if q != "Q36")))
    assert any("PL" in x for x in lande)
    assert r[("sted", 1)]["niveau"] == "fejl"   # Paris: navnefælletjekket kræver bylisten
    assert r[("sted", 5)]["niveau"] == "fejl"   # Kbhvn.: også et nøgent stednavn
    assert r[("sted", 2)]["niveau"] == 4        # smst.


def test_tom_byliste_er_fejl(tmp_path):
    # Bylisterne kommer »ok« tilbage, men tomme (fx forkert landekode): ankerbyerne mangler.
    lande, r = _koer_med(tmp_path, FalskWikidata(tomme_byer=True))
    assert {"ankerby paris mangler", "ankerby hannover mangler", "ankerby wittenberg mangler"} <= set(lande)
    assert r[("sted", 1)]["niveau"] == "fejl"


def test_for_faa_lande_er_fejl(tmp_path):
    lande, _ = _koer_med(tmp_path, FalskWikidata(lande=ANKER))
    assert any("gulv" in x for x in lande)


def test_falsk_tjeneste_svarer_kun_paa_den_rigtige_form():
    # Sendte wikidata.py en anden landekode-egenskab (fx P27 i stedet for P17), ville den falske tjeneste afvise den.
    rigtig = wikidata.by_q("Q183", 20000, None)
    assert {_binding(e)["item"]["value"].rsplit("/", 1)[1] for e in ALLE if e.get("land") == "Q183"} == {
        b["item"]["value"].rsplit("/", 1)[1] for b in FalskWikidata()(rigtig)}
    with pytest.raises(AssertionError):
        FalskWikidata()(rigtig.replace("wdt:P17", "wdt:P27"))
    with pytest.raises(AssertionError):
        FalskWikidata()(wikidata.LANDE_Q.replace("wd:Q46", "wd:Q15"))


def test_kandidater_baerer_land_fra_flise_og_by_og_landenavne_fra_labels(tmp_path):
    _, r = _koer_med(tmp_path, FalskWikidata())
    lande = {c["qid"]: c["land"] for l in r.values() for c in l["kandidater"]}
    assert lande["Q100002"] == "Frankrig"      # Paris (by): landet fra P17, navnet fra da-label
    assert lande["Q100001"] is None            # Paris (landsby) uden P17: intet land


def test_landetekst_bruger_koden_naar_labelen_mangler():
    k = {"landenavne": {"Q183": "Tyskland"}}
    assert match.landetekst({"land": ["Q183", "Q999"]}, k) == "Tyskland, Q999"
    assert match.landetekst({"land": []}, k) is None and match.landetekst({}, k) is None
    assert match.landetekst({"land": "Q183"}, k) == "Tyskland"


def test_flise_uden_land_i_cachen_er_manglende_og_hentes_igen(tmp_path):
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(), boks=BOKS, trin=TRIN, sov=lambda s: None)
    assert wikidata.indlaes(tmp_path, boks=BOKS, trin=TRIN)["fejl"]["fliser"] == []
    sti = tmp_path / "cache" / "fliser.jsonl"
    recs = [json.loads(l) for l in sti.read_text(encoding="utf-8").splitlines() if l.strip()]
    assert all(r.get("v") == 2 for r in recs if r["status"] == "ok")
    for r in recs:
        r.pop("v", None)  # ældre cacheformat: ingen land-felt
    sti.write_text("".join(json.dumps(r) + "\n" for r in recs), encoding="utf-8")
    f = wikidata.indlaes(tmp_path, boks=BOKS, trin=TRIN)["fejl"]["fliser"]
    assert f, "en flise uden land skal tælle som manglende"
    ny = FalskWikidata()
    wikidata.hent_alt(tmp_path, run=ny, boks=BOKS, trin=TRIN, sov=lambda s: None)
    assert sum("cornerSouthWest" in q for q in ny.kald) == len(f)  # kun de gamle fliser genhentes
    assert wikidata.indlaes(tmp_path, boks=BOKS, trin=TRIN)["fejl"]["fliser"] == []


def test_flise_forespoergslen_med_forkert_landeegenskab_afvises_af_den_falske_tjeneste():
    q = wikidata.flise_q(8.0, 53.0, 10.5, 55.5)
    with pytest.raises(AssertionError):
        FalskWikidata()(q.replace("wdt:P17", "wdt:P27"))


def test_fejlede_typenavne_i_kaeden_giver_fejl(tmp_path):
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(fejl_ved=r"VALUES \?t"), boks=BOKS, trin=TRIN, sov=lambda s: None)
    _koer(tmp_path)
    r = {(l["art"], l["id"]): l for l in _laes_jsonl(tmp_path / "match.jsonl")}
    assert r[("sted", 5)]["niveau"] == "fejl"
    assert r[("sted", 2)]["niveau"] == 4


def test_timeout_deler_flisen_og_fejlet_landeliste_er_fejl(tmp_path):
    class Timeout(FalskWikidata):
        def __call__(self, q):
            if 'cornerSouthWest "Point(8.0 53.0)"' in q and 'cornerNorthEast "Point(10.5 55.5)"' in q:
                self.kald.append(q)
                return None  # serverens timeout: flisen deles i fire
            return super().__call__(q)

    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=Timeout(fejl_ved=r"wd:Q6256"), boks=BOKS, trin=TRIN, sov=lambda s: None)
    data = wikidata.indlaes(tmp_path, boks=BOKS, trin=TRIN)
    assert data["fejl"]["fliser"] == []
    assert data["fejl"]["lande"]  # landelisten fejlede
    assert "Q100003" in {e["qid"] for e in data["kerne"]}  # Itzehoe fra en af de fire delfliser


def test_hent_behandler_afkortet_json_som_fejl():
    class Svar:
        def __init__(self, tekst):
            self.tekst = tekst

        def read(self):
            return self.tekst

        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

    kald = []

    def opener(req, timeout=None):
        kald.append(req)
        return Svar(b'{"results": {"bindings": [')

    with pytest.raises(wikidata.HentFejl):
        wikidata.hent("SELECT 1", opener=opener, sov=lambda s: None)
    assert len(kald) == wikidata.FORSOEG


def test_cache_taaler_afkortet_sidste_linje(tmp_path):
    c = tmp_path / "x.jsonl"
    c.write_text('{"noegle": "a", "status": "ok", "data": []}\n{"noegle": "b", "sta', encoding="utf-8")
    assert set(wikidata.laes_cache(c)) == {"a"}


# --- runde 2 ----------------------------------------------------------------------------------------------------------
# Opdigtede emner (Q3000xx) og navne; typerne er fiksturens (Q9001 landsby, Q9003 by, Q9004 herregård, Q9005 hus, Q9006
# kirke). Etiketter sættes direkte på konteksten.

def ent(qid, navne, p31, lat, lon, **kw):
    return {"qid": qid, "names": navne, "p31": [p31], "lat": lat, "lon": lon, **kw}


def ctx(ents, etiketter=None):
    k = kontekst(ents)
    k["etiketter"] = etiketter
    return k


def et(labels, aliases):
    return {"labels": labels, "aliases": aliases}


# R1a: godser grupperes kun på fælles QID ved niveau 1.

def test_r1a_to_godser_paa_niveau_2_med_samme_qid_faar_hver_sit_godssted():
    m = res("Q300001", niveau=2, type_="gods", lat=55.5, lon=10.0, sikkerhed="omtrentlig", rolle="laant")
    h = match.godshandlinger([est(1, "Nordhof"), est(2, "Sydhof")], [], {1: m, 2: m})
    assert [x["estate_ids"] for x in h] == [[1], [2]]
    # begge bærer stadig det lånte punkt og QID'en
    assert all((x["niveau"], x["qid"], x["lat"], x["lon"], x["type"]) == (2, "Q300001", 55.5, 10.0, "gods") for x in h)


def test_fund1_identitet_paa_niveau_2_deler_godssted_og_lante_gør_ikke():
    # Identitet afgøres af rollen, ikke af niveauet (R3 og søgefund giver niveau 2 med identitet).
    m = res("Q300001", niveau=2, type_="gods", lat=55.5, lon=10.0, sikkerhed="omtrentlig", rolle="identitet")
    h = match.godshandlinger([est(1, "Nordhof"), est(2, "Nordhof")], [], {1: m, 2: m})
    assert [x["estate_ids"] for x in h] == [[1, 2]] and h[0]["qid_rolle"] == "identitet"


def test_r1a_to_godser_paa_niveau_1_med_samme_qid_deler_stadig_godssted():
    m = res("Q300001", niveau=1)
    h = match.godshandlinger([est(1, "Nordhof"), est(2, "Nordhof")], [], {1: m, 2: m})
    assert [x["estate_ids"] for x in h] == [[1, 2]]


# R2: alias uden slægtskab med label → niveau 2.

NORDHOF_KOMMUNE = [ent("Q300001", ["Kommune Vesterby", "Nordhof"], "Q9003", 55.5, 10.0)]
ET_KOMMUNE = {"Q300001": et(["Kommune Vesterby"], ["Nordhof"])}


def test_r2_alias_uden_slaegtskab_med_label_giver_niveau_2_for_sted_og_gods():
    r = klassificer(sted("Nordhof"), ctx(NORDHOF_KOMMUNE, ET_KOMMUNE))
    assert (r["niveau"], r["sikkerhed"], r["qid"], r["type"]) == (2, "omtrentlig", "Q300001", None)
    assert (r["lat"], r["lon"]) == (55.5, 10.0) and "alias på større sted" in r["grund"]
    assert klassificer(sted("Nordhof Kirke"), ctx(NORDHOF_KOMMUNE, ET_KOMMUNE))["type"] == "kirke"
    # et gods på en herregård med samme alias-forhold: type gods
    herregaard = [ent("Q300002", ["Vesterby Slot", "Nordhof"], "Q9004", 55.6, 10.1)]
    r = klassificer(gods("Nordhof"), ctx(herregaard, {"Q300002": et(["Vesterby Slot"], ["Nordhof"])}))
    assert (r["niveau"], r["qid"], r["type"], r["sikkerhed"]) == (2, "Q300002", "gods", "omtrentlig")


def test_r2_uden_etiketter_er_reglen_inaktiv():
    assert klassificer(sted("Nordhof"), ctx(NORDHOF_KOMMUNE, None))["niveau"] == 1
    assert klassificer(sted("Nordhof"), ctx(NORDHOF_KOMMUNE, {}))["niveau"] == 1  # QID'en kendes ikke: forbliver


@pytest.mark.parametrize("labels,aliaser,navn", [
    (["Nordhoff"], ["Nordhof"], "Nordhof"),                      # historisk stavevariant: Levenshtein 1
    (["Nordhof"], ["Sydby"], "Nordhof"),                         # navnet rammer labelen: ikke kun alias
    (["Nordhof"], ["Nordhof"], "Nordhof"),                       # både label og alias
])
def test_r2_stavevarianter_og_labelramte_forbliver_niveau_1(labels, aliaser, navn):
    e = [ent("Q300003", [*(labels or ["x"]), *aliaser], "Q9003", 55.5, 10.0)]
    r = klassificer(sted(navn), ctx(e, {"Q300003": et(labels, aliaser)}))
    assert (r["niveau"], r["sikkerhed"]) == (1, "sikker")


def test_fund6_administrative_ord_goer_ikke_et_alias_beslaegtet_med_labelen():
    # Labelen »Nordhof Kommune« indeholder ordet »kommune«; aliaset »Kommune« er ikke slægt med »Nordhof«.
    e = [ent("Q300004", ["Nordhof Kommune", "Kommune"], "Q9003", 55.5, 10.0)]
    k = ctx(e, {"Q300004": et(["Nordhof Kommune"], ["Kommune"])})
    r = klassificer(sted("Kommune"), k)
    assert (r["niveau"], r["qid_rolle"]) == (2, "laant")
    # administrativt ord i labelen, som rækkens navn ikke bærer: aliaset »Nordhof« er stadig kun et alias på kommunen
    e = [ent("Q300004", ["Nordhof Kommune", "Nordhof"], "Q9003", 55.5, 10.0)]
    r = klassificer(sted("Nordhof"), ctx(e, {"Q300004": et(["Nordhof Kommune"], ["Nordhof"])}))
    assert (r["niveau"], r["qid_rolle"]) == (2, "laant")
    e = [ent("Q300004", ["Nordhof Sogn", "Nordhof"], "Q9003", 55.5, 10.0)]
    r = klassificer(sted("Nordhof"), ctx(e, {"Q300004": et(["Nordhof Sogn"], ["Nordhof"])}))
    assert (r["niveau"], r["qid_rolle"]) == (2, "laant")
    # rækken bærer selv ordet: uændret identitet
    e = [ent("Q300004", ["Nordhof Sogn"], "Q9003", 55.5, 10.0)]
    r = klassificer(sted("Nordhof Sogn"), ctx(e, {"Q300004": et(["Nordhof Sogn"], [])}))
    assert (r["niveau"], r["qid_rolle"]) == (1, "identitet")


def test_fund6_emne_uden_labels_eller_slettet_er_niveau_3_fail_closed():
    e = [ent("Q300005", ["Nordhof"], "Q9003", 55.5, 10.0)]
    for post in ({"labels": [], "aliases": ["Nordhof"]}, {"labels": [], "aliases": [], "findes_ikke": True}):
        r = klassificer(sted("Nordhof"), ctx(e, {"Q300005": post}))
        assert r["niveau"] == 3 and r["qid"] is None and "etiketter mangler indhold" in r["grund"]


def test_fund7_lånt_vinder_over_delt_koordinat():
    # herregård med alias uden slægtskab OG landsby på samme punkt: lånt (R2), ikke identitet (R3)
    e = [ent("Q300010", ["Vesterby Slot", "Nordhof"], "Q9004", 55.5, 10.0), ent("Q300011", ["Nordhof"], "Q9001", 55.5, 10.0)]
    r = klassificer(gods("Nordhof"), ctx(e, {"Q300010": et(["Vesterby Slot"], ["Nordhof"])}))
    assert (r["niveau"], r["qid_rolle"]) == (2, "laant") and "alias" in r["grund"]


def test_fund4_r2_og_r4_gaelder_ogsaa_soegefund_og_niveau_2():
    # søgefund uden for kernen (Paris-fixturen uden landsby) med alias uden slægtskab → lånt
    byen = [ent("Q300030", ["Kommune Vesterby", "Nordby"], "Q9002", 48.857, 2.352, befolkning=2100000, land="Q142")]
    r = klassificer(sted("Nordby"), ctx(byen, {"Q300030": et(["Kommune Vesterby"], ["Nordby"])}))
    assert (r["niveau"], r["qid_rolle"]) == (2, "laant")
    # uden alias-forhold forbliver søgefundet identitet
    r = klassificer(sted("Nordby"), ctx(byen, {"Q300030": et(["Nordby"], [])}))
    assert (r["niveau"], r["qid_rolle"]) == (2, "identitet")
    # R4 på et gods på by-niveau (niveau 2): eneste kandidat er nærnavn-landsby, og der findes et nærnavn-gods
    e = [PAR[0], PAR[1]]
    r = klassificer(gods("Pontenhagen"), ctx(e))
    assert r["niveau"] == 3 and "nærnavn-gods" in r["grund"]
    # et gods på en herregård (valgtes type gods) er stadig specifikt nok
    e = [ent("Q300026", ["Pontenhagen"], "Q9004", 56.0, 13.0), PAR[1]]
    assert klassificer(gods("Pontenhagen"), ctx(e))["niveau"] == 1


# R3: koordinat delt med en landsby.

def test_r3_gods_med_landsby_inden_for_50_m_er_niveau_2():
    e = [ent("Q300010", ["Nordhof"], "Q9004", 55.5, 10.0), ent("Q300011", ["Nordhof"], "Q9001", 55.5001, 10.0001)]
    r = klassificer(gods("Nordhof"), ctx(e))
    assert (r["niveau"], r["sikkerhed"], r["qid"], r["type"]) == (2, "omtrentlig", "Q300010", "gods")
    assert "koordinat delt med landsby" in r["grund"] and "Q300011" in r["grund"]
    # et slot (bygning af herregårdsart) rammes også; et sted får navnets type (her ingen)
    slot = [ent("Q300012", ["Schloss Nordhof"], "Q9018", 55.5, 10.0), ent("Q300011", ["Schloss Nordhof"], "Q9001",
                                                                              55.5, 10.0003)]
    r = klassificer(sted("Schloss Nordhof"), ctx(slot))
    assert (r["niveau"], r["qid"], r["type"]) == (2, "Q300012", None)


def test_r3_negative_tilfaelde_forbliver_niveau_1():
    # landsbyen ligger 220 m væk
    e = [ent("Q300010", ["Nordhof"], "Q9004", 55.5, 10.0), ent("Q300011", ["Nordhof"], "Q9001", 55.502, 10.0)]
    assert klassificer(gods("Nordhof"), ctx(e))["niveau"] == 1
    # det andet emne er ikke en landsby
    e = [ent("Q300010", ["Nordhof"], "Q9004", 55.5, 10.0), ent("Q300011", ["Nordhof"], "Q9005", 55.5, 10.0)]
    assert klassificer(gods("Nordhof"), ctx(e))["niveau"] == 1
    # en kirke bærer sognets punkt, og landsbyen med samme punkt er korrekt (danske sogne)
    e = [ent("Q300013", ["Nordhof Kirke"], "Q9006", 55.5, 10.0), ent("Q300011", ["Nordhof"], "Q9001", 55.5, 10.0)]
    r = klassificer(sted("Nordhof Kirke"), ctx(e))
    assert (r["niveau"], r["type"]) == (1, "kirke")
    # et almindeligt stednavn (landsbyen selv) er upåvirket
    e = [ent("Q300011", ["Nordhof"], "Q9001", 55.5, 10.0)]
    assert klassificer(sted("Nordhof"), ctx(e))["niveau"] == 1


# R4: nærnavn-gods.

PAR = [ent("Q300020", ["Pontenhagen"], "Q9001", 56.0, 13.0), ent("Q300021", ["Gut Fontenhagen"], "Q9004", 54.2, 10.5)]


def test_r4_nearnavn_gods_med_levenshtein_1_giver_niveau_3_med_begge_kandidater():
    k = ctx(PAR)
    r = klassificer(sted("Pontenhagen"), k)
    assert r["niveau"] == 3 and r["qid"] is None and "nærnavn-gods" in r["grund"]
    vist = match.vis_kandidater(sted("Pontenhagen"), match.slaa_op("Pontenhagen", k), k, r)
    assert {"Q300020", "Q300021"} <= {x["qid"] for x in vist}


def test_r4_gut_praefiks_uden_godstype_taeller_ogsaa():
    e = [PAR[0], ent("Q300022", ["Gut Fontenhagen"], "Q9005", 54.2, 10.5)]   # kun navnet siger gods
    assert klassificer(sted("Pontenhagen"), ctx(e))["niveau"] == 3


def test_r4_negative_tilfaelde_forbliver_niveau_1():
    # samme navn (Levenshtein 0) er ikke et nærnavn
    e = [PAR[0], ent("Q300021", ["Gut Pontenhagen"], "Q9004", 56.001, 13.001)]
    assert klassificer(sted("Pontenhagen"), ctx(e))["niveau"] == 1
    # Levenshtein 2
    e = [PAR[0], ent("Q300021", ["Gut Fontenhagan"], "Q9004", 54.2, 10.5)]
    assert klassificer(sted("Pontenhagen"), ctx(e))["niveau"] == 1
    # under 5 tegn
    e = [ent("Q300023", ["Wiek"], "Q9001", 56.0, 13.0), ent("Q300024", ["Gut Wick"], "Q9004", 54.2, 10.5)]
    assert klassificer(sted("Wiek"), ctx(e))["niveau"] == 1
    # det andet emne er hverken et gods eller »Gut …«
    e = [PAR[0], ent("Q300025", ["Fontenhagen"], "Q9001", 54.2, 10.5)]
    assert klassificer(sted("Pontenhagen"), ctx(e))["niveau"] == 1
    # rækkens egen type er gods (herregård) eller kirke: specifik nok
    e = [ent("Q300026", ["Pontenhagen"], "Q9004", 56.0, 13.0), PAR[1]]
    assert klassificer(sted("Pontenhagen"), ctx(e))["type"] == "gods"
    e = [ent("Q300027", ["Pontenhagen Kirke"], "Q9006", 56.0, 13.0), PAR[1]]
    assert klassificer(sted("Pontenhagen Kirke"), ctx(e))["type"] == "kirke"


# QID-rollen: »identitet« (stedet ER emnet) eller »laant« (punktet er lånt fra et større sted).

def test_rolle_gods_paa_landsby_og_kirke_paa_kirkeby_er_laant():
    landsby = [ent("Q300040", ["Nordhof"], "Q9001", 55.5, 10.0)]
    r = klassificer(gods("Nordhof"), ctx(landsby))
    assert (r["niveau"], r["qid"], r["qid_rolle"]) == (2, "Q300040", "laant")
    r = klassificer(sted("Nordhof Kirke"), ctx(landsby))
    assert (r["niveau"], r["type"], r["qid_rolle"]) == (2, "kirke", "laant")


def test_rolle_r2_alias_er_laant_og_r3_er_identitet():
    assert klassificer(sted("Nordhof"), ctx(NORDHOF_KOMMUNE, ET_KOMMUNE))["qid_rolle"] == "laant"
    e = [ent("Q300010", ["Nordhof"], "Q9004", 55.5, 10.0), ent("Q300011", ["Nordhof"], "Q9001", 55.5001, 10.0001)]
    r = klassificer(gods("Nordhof"), ctx(e))
    assert (r["niveau"], r["qid_rolle"]) == (2, "identitet")      # emnet er selve godset; kun punktet er delt


def test_rolle_niveau_1_og_soegefund_uden_for_kernen_er_identitet():
    assert klassificer(sted("Kbhvn."))["qid_rolle"] == "identitet"
    assert klassificer(gods("Frisenvold"))["qid_rolle"] == "identitet"                  # herregård
    uden_landsby = [e for e in ALLE if e["qid"] != "Q100001"]
    r = klassificer(sted("Paris"), kontekst(uden_landsby))                              # søgefund: byen selv
    assert (r["niveau"], r["qid_rolle"]) == (2, "identitet")
    assert klassificer(sted("Danmark"))["qid_rolle"] == "identitet"                     # område


def test_rolle_er_none_uden_qid():
    for r in (klassificer(sted("Paris")), klassificer(sted("smst.")), klassificer(sted("Tornekær"))):
        assert r["qid"] is None and r["qid_rolle"] is None
    assert klassificer(sted("Pontenhagen"), ctx(PAR))["qid_rolle"] is None            # R4: niveau 3


def test_rolle_foelger_godshandlingen_og_matchfilen(tmp_path):
    m = res("Q300001", niveau=2, type_="gods", lat=55.5, lon=10.0, sikkerhed="omtrentlig")
    m["qid_rolle"] = "laant"
    assert match.godshandlinger([est(1, "Nordhof")], [], {1: m})[0]["qid_rolle"] == "laant"
    assert match.godshandlinger([est(1, "Nordhof")], [], {1: INGEN})[0]["qid_rolle"] is None
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(), boks=BOKS, trin=TRIN, sov=lambda s: None)
    _koer(tmp_path)
    r = {(l["art"], l["id"]): l for l in _laes_jsonl(tmp_path / "match.jsonl")}
    assert r[("sted", 5)]["qid_rolle"] == "identitet" and r[("sted", 1)]["qid_rolle"] is None
    assert r[("sted", 4)]["qid_rolle"] == r[("gods", 12)]["qid_rolle"] == "identitet"   # navnereglen: stedet følger godset


# etiketter i kæden: match.py kræver dem, wikidata.py henter dem.

def test_match_afbryder_uden_etiketter_skriver_mangler_og_ingen_output(tmp_path, capsys):
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(), boks=BOKS, trin=TRIN, sov=lambda s: None)
    ud = match.koer(tmp_path, BOKS, TRIN)
    assert ud["mangler_etiketter"] > 0 and ud["linjer"] == 0
    assert not (tmp_path / "match.jsonl").exists() and not (tmp_path / "match.jsonl.sha256").exists()
    mangler = json.loads((tmp_path / "mangler-etiketter.json").read_text(encoding="utf-8"))
    assert "Q100010" in mangler and mangler == sorted(mangler)       # København (Kbhvn.)
    assert "wikidata.py --etiketter" in capsys.readouterr().out
    # hentes de, kan match køre
    wikidata.hent_etiketter(tmp_path, api=falsk_etiket_api, sov=lambda s: None)
    assert match.koer(tmp_path, BOKS, TRIN)["linjer"] > 0 and (tmp_path / "match.jsonl").exists()


def test_main_giver_exit_1_naar_etiketter_mangler(tmp_path, monkeypatch):
    monkeypatch.setattr(match, "koer", lambda mappe: {"fejl": 0, "mangler_etiketter": 3})
    assert match.main([str(tmp_path)]) == 1
    monkeypatch.setattr(match, "koer", lambda mappe: {"fejl": 0})
    assert match.main([str(tmp_path)]) == 0


def test_hent_etiketter_skriver_atomisk_markerer_fejlede_blokke_og_genoptages(tmp_path):
    ids = [f"Q{n}" for n in range(1, 121)]   # 3 blokke à 50/50/20 (sorteret som tekst: bloktilhørsforhold er ligegyldigt)
    (tmp_path / "mangler-etiketter.json").write_text(json.dumps(ids), encoding="utf-8")
    kald = []

    def api(blok):
        kald.append(list(blok))
        assert len(blok) <= 50
        if len(kald) == 2:
            raise wikidata.HentFejl("falsk fejl")
        return {q: {"id": q, "labels": {"da": {"language": "da", "value": f"L{q}"}},
                    "aliases": {"en": [{"language": "en", "value": f"A{q}"}]}} if q != "Q1" else
                {"id": q, "missing": ""} for q in blok}

    r = wikidata.hent_etiketter(tmp_path, api=api, sov=lambda s: None)
    assert (r["hentet"], r["fejlet"]) == (70, 50) and len(kald) == 3
    cache = json.loads((tmp_path / "cache" / "etiketter.json").read_text(encoding="utf-8"))
    assert len(cache) == 70 and not any(q for b in kald[1:2] for q in b if q in cache)   # den fejlede blok er ikke tom
    assert cache["Q10"] == {"labels": ["LQ10"], "aliases": ["AQ10"]}
    assert cache["Q1"] == {"labels": [], "aliases": [], "findes_ikke": True}
    fejl = json.loads((tmp_path / "etiketter-fejl.json").read_text(encoding="utf-8"))
    assert sum(len(f["qids"]) for f in fejl) == 50
    # genkørsel henter kun de manglende og fjerner fejlfilen
    kald.clear()
    r = wikidata.hent_etiketter(tmp_path, api=lambda b: api(b), sov=lambda s: None)
    assert r["fejlet"] == 0 and sum(len(b) for b in kald) == 50 and not (tmp_path / "etiketter-fejl.json").exists()
    assert len(json.loads((tmp_path / "cache" / "etiketter.json").read_text(encoding="utf-8"))) == 120


def test_hent_etiketter_uden_liste_afviser(tmp_path):
    with pytest.raises(SystemExit, match="mangler-etiketter.json"):
        wikidata.hent_etiketter(tmp_path, api=falsk_etiket_api, sov=lambda s: None)


def test_hent_api_sender_wbgetentities_med_ua_og_afviser_fejlsvar():
    set_ = {}

    class Svar:
        def __init__(self, tekst):
            self.tekst = tekst

        def read(self):
            return self.tekst

        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

    def opener(req, timeout=None):
        set_["url"], set_["ua"] = req.full_url, req.get_header("User-agent")
        return Svar(b'{"entities": {"Q1": {"id": "Q1", "labels": {}}}}')

    assert wikidata.hent_api(["Q1", "Q2"], opener=opener, sov=lambda s: None) == {"Q1": {"id": "Q1", "labels": {}}}
    assert "action=wbgetentities" in set_["url"] and "ids=Q1%7CQ2" in set_["url"] and "props=labels%7Caliases" in set_["url"]
    assert set_["ua"] == wikidata.UA

    def opener_fejl(req, timeout=None):
        return Svar(b'{"error": {"code": "no-such-entity"}}')

    with pytest.raises(wikidata.HentFejl):
        wikidata.hent_api(["Q1"], opener=opener_fejl, sov=lambda s: None)


def test_fund_c_r4_undtager_herregaard_og_slot_men_ikke_en_generisk_bygning():
    typer_ = {**TYPER, "Q9010": "castle", "Q9011": "house"}
    naer = ent("Q300041", ["Gut Fontenhagen"], "Q9004", 54.2, 10.5)
    slot = ent("Q300040", ["Pontenhagen"], "Q9010", 56.0, 13.0)
    k = kontekst([slot, naer], typer_=typer_)
    k["etiketter"] = None
    r = match.klassificer(gods("Pontenhagen"), match.slaa_op("Pontenhagen", k), k)
    assert r["niveau"] == 1 and r["qid"] == "Q300040"          # herregård/slot: specifik nok, ikke R4
    hus = ent("Q300042", ["Pontenhagen"], "Q9011", 56.0, 13.0)
    k = kontekst([hus, naer], typer_=typer_)
    k["etiketter"] = None
    r = match.klassificer(gods("Pontenhagen"), match.slaa_op("Pontenhagen", k), k)
    assert r["niveau"] == 3                                      # generisk bygning: niveau 3 (som før)
    # Undtagelsen gælder kun godser: et almindeligt sted, hvis kandidat er et slot, rammes stadig af R4.
    k = kontekst([slot, naer], typer_=typer_)
    k["etiketter"] = None
    r = match.klassificer(sted("Pontenhagen Slot"), match.slaa_op("Pontenhagen Slot", k), k)
    assert r["niveau"] != 1 or r.get("qid") != "Q300040"


def test_fund_d_etiketter_beregnes_efter_sidste_gennemloeb(tmp_path):
    _skriv_udtraek(tmp_path)
    wikidata.hent_alt(tmp_path, run=FalskWikidata(), boks=BOKS, trin=TRIN, sov=lambda s: None)
    _koer(tmp_path)
    # en cache, der mangler en QID, som kun et senere gennemløb ender på, skal stoppe (ikke tavst slå R2 fra)
    k_sti = tmp_path / "cache" / "etiketter.json"
    ind = json.loads(k_sti.read_text(encoding="utf-8"))
    mangler = next(iter(ind))
    del ind[mangler]
    k_sti.write_text(json.dumps(ind), encoding="utf-8")
    ud = match.koer(tmp_path, BOKS, TRIN)
    assert ud.get("mangler_etiketter") and mangler in json.loads((tmp_path / "mangler-etiketter.json").read_text())


# --- #659: rester efter første kørsel (opdigtede navne og QID'er; mønstrene er fra den rigtige kørsel) -------------

def test_garnisonskirke_er_en_kirke():
    # Wikidata-klassen »garrison church« (rigtig kørsel: Garnisons Kirke kunne ikke vælges i arket).
    assert typer.label_type("garrison church") == "kirke"
    ents = [{"qid": "Q100140", "names": ["Garnisons Kirke"], "p31": ["Q9020"], "lat": 55.68, "lon": 12.59}]
    k = kontekst(ents, typer_={**TYPER, "Q9020": "garrison church"})
    r = klassificer(sted("Garnisons Kirke"), k)
    assert (r["niveau"], r["qid"], r["type"]) == (1, "Q100140", "kirke")


# Et bart godsnavn, som også er en landsby på samme punkt, en bydel langt væk og tre bakker uden kendt type.
# Herregårdens QID sorterer som tekst EFTER de andre (»Q100150« > »Q100145«).
LINDBJERG = [
    {"qid": "Q100141", "names": ["Lindbjerg"], "p31": ["Q9001"], "lat": 55.0003, "lon": 9.7},   # landsby
    {"qid": "Q100142", "names": ["Lindbjerg"], "p31": ["Q9012"], "lat": 55.85, "lon": 12.5},    # bydel
    {"qid": "Q100143", "names": ["Lindbjerg"], "p31": ["Q9017"], "lat": 55.5, "lon": 10.7},     # bakke (ukendt type)
    {"qid": "Q100144", "names": ["Lindbjerg"], "p31": ["Q9017"], "lat": 55.6, "lon": 11.2},     # bakke (ukendt type)
    {"qid": "Q100145", "names": ["Lindbjerg"], "p31": ["Q9017"], "lat": 56.1, "lon": 8.4},      # bakke (ukendt type)
    {"qid": "Q100150", "names": ["Lindbjerg Gods", "Schloss Lindbjerg", "Lindbjerg"], "p31": ["Q9004"],
     "lat": 55.0, "lon": 9.7},                                                                  # herregården
]


def test_herregaarden_vises_blandt_kandidaterne_for_et_bart_navn():
    # Rigtig kørsel (sted Sandbjerg): rækken blev niveau 3, og uden referencepunkt sorteredes kandidaterne efter QID
    # som tekst, så herregården faldt uden for de 5 viste. Kandidater med kendt stedtype vises nu før dem uden.
    k = kontekst(LINDBJERG)
    r = klassificer(sted("Lindbjerg"), k)
    assert r["niveau"] == 3 and r["qid"] is None
    vist = match.vis_kandidater(sted("Lindbjerg"), match.slaa_op("Lindbjerg", k), k, r)
    assert len(vist) == 5
    assert {x["qid"] for x in vist[:3]} == {"Q100141", "Q100142", "Q100150"}
    assert [x["type"] for x in vist[3:]] == [None, None]


def test_med_referencepunkt_afgoer_afstanden_foer_typen():
    # Typetabellen har huller (garnisonskirken var utypet): en utypet kandidat ved konteksten vises før en typet
    # 300 km væk. Typen afgør kun, hvor afstanden er lige (intet referencepunkt).
    k = kontekst(LINDBJERG)
    raekke = sted("Lindbjerg", punkt={"lat": 55.5, "lon": 10.7})
    r = klassificer(raekke, k)
    vist = match.vis_kandidater(raekke, match.slaa_op("Lindbjerg", k), k, r)
    assert vist[0]["qid"] == "Q100143" and vist[0]["type"] is None


def test_kolonnavn_vises_som_kandidat_men_vaelges_aldrig():
    # Rigtig kørsel (sted Wittenberg): herregården hedder »Gut X: Herrenhaus« i Wikidata; kolon overlever `norm`, så
    # den var ingen kandidat for det bare »X«. Den vises nu i arket, men matcheren vælger den aldrig selv.
    ents = [{"qid": "Q100160", "names": ["Gut Ravnhagen: Herrenhaus"], "p31": ["Q9004"], "lat": 54.3, "lon": 10.4}]
    k = kontekst(ents)
    for raekke in (sted("Ravnhagen"), gods("Ravnhagen")):
        r = klassificer(raekke, k)
        assert (r["niveau"], r["qid"]) == (4, None), raekke["art"]
        vist = match.vis_kandidater(raekke, match.slaa_op("Ravnhagen", k), k, r)
        assert [x["qid"] for x in vist] == ["Q100160"], raekke["art"]


def test_kolonnavn_vises_ved_siden_af_flere_mulige_steder():
    ents = [*LINDBJERG[:2], {"qid": "Q100161", "names": ["Gut Lindbjerg: Herrenhaus"], "p31": ["Q9004"],
                             "lat": 54.3, "lon": 10.4}]
    k = kontekst(ents)
    r = klassificer(sted("Lindbjerg"), k)
    assert r["niveau"] == 3 and r["qid"] is None
    assert "Q100161" in [x["qid"] for x in match.vis_kandidater(sted("Lindbjerg"), match.slaa_op("Lindbjerg", k), k, r)]


@pytest.mark.parametrize("gemt_type", [None, "by"])
@pytest.mark.parametrize("gods_match", [False, True])
@pytest.mark.parametrize("gods_navn", ["Nordborg Slot, Herreder og Fogderi", "Nordborg Slot", "Schloss Nordborg",
                                       "Nordborg, Herreder og Fogderi", "Nordborg Amt"])
def test_byen_bliver_ikke_godssted_for_slottet_eller_herredet(gemt_type, gods_match, gods_navn):
    # Rigtig kørsel (Tønder): byen med egne fakta blev godssted for »Tønder Slot, Herreder og Fogderi«.
    by = pl(70, "Nordborg", type_=gemt_type, m=res("Q100170", type_="by", lat=54.94, lon=8.86))
    m = res("Q100171", lat=54.94, lon=8.87) if gods_match else INGEN
    h = match.godshandlinger([est(1, gods_navn, slags=None)], [by], {1: m})
    assert h[0]["genbrug_place_id"] is None and 70 not in h[0]["omklassificer"]


@pytest.mark.parametrize("gods_navn", ["Ravnsholt, Vesterby Herred (1692)", "Ravnsholt (Vesterby Herred)",
                                       "til Ravnsholt, Nordby Amt (1891)", "Ravnsholt, Vesterby H."])
def test_stedsangivelse_med_herred_eller_amt_spaerrer_ikke_genbrug(gods_navn):
    # Målt i prod 10/12: »Kollerup, Galten Herred (1692)«, »Gottesgabe (Kappel Herred)«, »til Rudbjerggaard, Maribo
    # Amt (1891)« er almindelige godser med stedsangivelse, ikke forvaltningsenheder.
    assert not match.er_omraadegods(gods_navn)
    h = match.godshandlinger([est(1, gods_navn)], [pl(61, "Ravnsholt")], {1: res("Q100017")})
    assert h[0]["genbrug_place_id"] == 61, gods_navn


def test_omraadegods_er_hovednavn_eller_ren_omraadedel():
    for navn in ("Lille Nordborg Len", "Vesterby Sønder Herred (1752)", "Nordborg Slot, Herreder og Fogderi (i Pant)",
                 "Nordborg, Amt"):
        assert match.er_omraadegods(navn), navn


def test_slottet_genbruger_et_sted_der_selv_er_godset():
    # Et sted, der selv er godset/bygningen (gemt eller matchet type gods/bygning), må stadig genbruges.
    for st in (pl(71, "Lindbjerg", type_="gods"), pl(71, "Lindbjerg", m=res("Q100150")),
               pl(71, "Lindbjerg Slot", m=res("Q100170", type_="by"))):
        h = match.godshandlinger([est(1, "Lindbjerg Slot")], [st], {1: res("Q100150")})
        assert h[0]["genbrug_place_id"] == 71, st

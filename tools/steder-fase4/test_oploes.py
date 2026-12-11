"""Tests af oploes.py og simuler.py. Kun opdigtede data: negative id'er og navne som »Testrup Kirke«."""
import copy
import importlib.util
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent


def _laes(navn, fil):
    if navn in sys.modules:
        return sys.modules[navn]
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


ind = _laes("steder_fase4_indlaes", "indlaes.py")
opl = _laes("steder_fase4_oploes", "oploes.py")
sim = _laes("steder_fase4_simuler", "simuler.py")

UID = "0000000a-0000-4000-8000-00000000000b"


def _sted(i, navn, typ, parent):
    return {"id": i, "navn": navn, "type": typ, "parent_id": parent, "lat": None, "lon": None,
            "wikidata_qid": None, "norm": ind.stedform_norm(navn)}


def verden():
    """Steder -1…-20, fakta -101…-140 (lige id'er offentlige), to godser og et par navneformer."""
    steder = [
        _sted(-1, "Testland", "land", None),
        _sted(-2, "Testamt", "amt", -1),
        _sted(-3, "Testby", "by", -2),
        _sted(-4, "Testrup Kirke", "kirke", -3),
        _sted(-5, "koret i Testrup Kirke", "kirke", -3),
        _sted(-6, "Testrup Kirke s.st.", "andet", -3),
        _sted(-7, "Testgaard", "gods", -3),
        _sted(-8, "Testgaard Hovedgaard", "gods", -3),
        _sted(-9, "Testhus", "bygning", -3),
        _sted(-10, "muret gravhvælving i Testvig Kirke", "kirke", -3),
        _sted(-11, "Testvig", "by", -2),
        _sted(-12, "Testsogn", "sogn", -2),
        _sted(-13, "Testholm", "gods", -3),
        _sted(-14, "Testholm Slot", "bygning", -3),
        _sted(-15, "Testmose", "andet", -3),
        _sted(-16, "Testby s.st.", "andet", -3),
        _sted(-17, "Testrup Kirkegaard", "andet", -3),
        _sted(-18, "koret i Testrup Kirke s.st.", "andet", -3),
        _sted(-19, "Testskov", "andet", -3),
        _sted(-20, "Testmark", "andet", -3),
    ]
    paa = {-101: -4, -102: -4, -103: -5, -104: -5, -105: -6, -106: -6, -107: -7, -108: -8, -109: -10, -110: -10,
           -111: -10, -112: -13, -113: -14, -114: -16, -115: -16, -116: -17, -117: -18}
    for fid in range(-118, -141, -1):
        paa[fid] = -20
    fakta = [{"id": fid, "sted_id": s, "subjekt_type": "person", "subjekt_id": fid - 1000,
              "offentlig": fid % 2 == 0} for fid, s in sorted(paa.items(), reverse=True)]
    navneformer = [
        {"id": -501, "place_id": -7, "navneform": "Testgaarden", "detalje": None, "opslag": True,
         "norm": "testgaarden"},
        {"id": -502, "place_id": -8, "navneform": "Testgaarden", "detalje": None, "opslag": False,
         "norm": "testgaarden"},
        {"id": -503, "place_id": -4, "navneform": "Testrupkirke", "detalje": None, "opslag": True,
         "norm": "testrupkirke"},
    ]
    return {"taget": "2026-01-01T00:00:00Z", "steder": steder, "fakta": fakta,
            "godser": [{"id": -201, "sted_id": -7, "godssted_id": -7}, {"id": -202, "sted_id": -8, "godssted_id": -8}],
            "navneformer": navneformer, "koblinger": [{"fact_id": -101, "navneform_id": -503}]}


def afg(foer, pid, handling, valg="godkend", **forslag):
    navn = next(s["navn"] for s in foer["steder"] if s["id"] == pid)
    fs = {"handling": handling, "rent_navn": None, "sammenlaeg_med": None, "type": None,
          "foraelder": {"id": None, "navn": None}, "nye_steder": [], "fakta": [], "opgaver": []}
    fs.update(forslag)
    return {"place_id": pid, "navn": navn, "forslag": fs, "afgoerelse": {"valg": valg, "tid": "x"}}


def inp(foer, afgoerelser, afvigelser=None, samlet=None):
    saml = {}
    for pid, ds in (samlet or {}).items():
        saml[pid] = {"place_id": pid, "navn": "", "detaljer": [{"fact_id": f, "detalje": d} for f, d in ds]}
    return ind.Input(afgoerelser, saml, afvigelser or {}, foer, UID, {})


def koer(i):
    kald, poster = opl.oploes(i)
    return kald, poster, sim.simuler(i, kald)


def ny(navn, typ, fid=None, fnavn=None):
    return {"navn": navn, "type": typ, "foraelder_id": fid, "foraelder_navn": fnavn}


def kald_af(kald, fn):
    return [k for k in kald if k.fn == fn]


# ---------- regel 0 ----------

def test_regel0_ikke_godkendt_stopper():
    v = verden()
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 0"):
        opl.oploes(inp(v, [afg(v, -9, "behold"), afg(v, -15, "behold", valg="afvis")]))


# ---------- regel 1 og 1b ----------

def test_regel1_samme_noegle_eet_sted():
    v = verden()
    i = inp(v, [afg(v, -9, "behold", nye_steder=[ny("Testshire", "region", -1)]),
                afg(v, -15, "behold", nye_steder=[ny("TESTSHIRE ", "region", -1)])])
    kald, poster, fv = koer(i)
    opret = kald_af(kald, "red_opret_sted")
    assert len(opret) == 1
    k = opret[0]
    assert k.noegle_ud == "ny:testshire|region|-1" and k.args["p_parent_id"] == -1
    assert fv.saet[k.nr] is True and fv.retur[k.nr] == {"id": k.noegle_ud, "ny": True}
    assert fv.steder[k.noegle_ud] == {"navn": "Testshire", "type": "region", "parent": "-1"}
    assert "1" in poster[-9]["regler"] and "1" in poster[-15]["regler"]


def test_regel1_anden_type_stopper():
    v = verden()
    # To nye steder med samme navn og forælder, men forskellig type.
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 1:"):
        opl.oploes(inp(v, [afg(v, -9, "behold", nye_steder=[ny("Testshire", "region", -1),
                                                             ny("Testshire", "amt", -1)])]))
    # Et nyt sted med samme navn og forælder som et eksisterende af en anden type (PLACE_TYPE_KONFLIKT).
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 1: PLACE_TYPE_KONFLIKT"):
        koer(inp(v, [afg(v, -15, "behold", nye_steder=[ny("Testhus", "kirke", -3)])]))


def test_regel1b_omdoebt_til_samme_noegle_binder():
    v = verden()
    i = inp(v, [afg(v, -11, "omdoeb", rent_navn="Testshire", type="region", foraelder={"id": -1, "navn": None}),
                afg(v, -15, "behold", nye_steder=[ny("Testshire", "region", -1)]),
                afg(v, -9, "behold", foraelder={"id": None, "navn": "Testshire"})])
    kald, poster, fv = koer(i)
    assert kald_af(kald, "red_opret_sted") == []
    assert "1b" in poster[-15]["regler"]
    ret9 = next(k for k in kald if k.fn == "red_ret_sted" and k.args["p_id"] == -9)
    assert ret9.args["p_parent_id"] == -11
    assert fv.steder["-9"]["parent"] == "-11"
    assert fv.steder["-11"] == {"navn": "Testshire", "type": "region", "parent": "-1"}


def test_regel1b_anden_foraelder_binder_ikke():
    v = verden()
    i = inp(v, [afg(v, -11, "omdoeb", rent_navn="Testshire", type="region", foraelder={"id": -1, "navn": None}),
                afg(v, -15, "behold", nye_steder=[ny("Testshire", "region", -2)])])
    kald, poster, fv = koer(i)
    opret = kald_af(kald, "red_opret_sted")
    assert [k.noegle_ud for k in opret] == ["ny:testshire|region|-2"]
    assert "1b" not in poster[-15]["regler"]
    assert fv.steder["ny:testshire|region|-2"]["parent"] == "-2"
    assert fv.steder["-11"]["parent"] == "-1"


# ---------- regel 2 ----------

def test_regel2_entydig_flertydig_cyklus():
    v = verden()
    kald, poster, fv = koer(inp(v, [afg(v, -9, "behold", foraelder={"id": None, "navn": "testamt"})]))
    assert kald[0].args["p_parent_id"] == -2 and "2" in poster[-9]["regler"]
    assert fv.steder["-9"]["parent"] == "-2"

    v2 = copy.deepcopy(v)
    v2["steder"][14] = _sted(-15, "Testamt", "amt", -1)
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 2:"):
        opl.oploes(inp(v2, [afg(v2, -9, "behold", foraelder={"id": None, "navn": "Testamt"})]))

    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 2:.*cyklus"):
        opl.oploes(inp(v, [afg(v, -9, "behold", nye_steder=[ny("Testa", "region", None, "Testb"),
                                                             ny("Testb", "region", None, "Testa")])]))


def test_regel2_navneopslag_med_foraelder_som_tillaeg():
    v = verden()
    # »Testby, Testamt« er Testby under Testamt (_navne_for): entydigt.
    kald, poster, fv = koer(inp(v, [afg(v, -9, "behold", foraelder={"id": None, "navn": "Testby, Testamt"})]))
    assert kald[0].args["p_parent_id"] == -3
    # Et sted, der bogstaveligt hedder »Testby, Testamt«, og Testby under Testamt matcher begge: flertydigt.
    v2 = copy.deepcopy(v)
    v2["steder"].append(_sted(-21, "Testby, Testamt", "andet", -3))
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 2:"):
        opl.oploes(inp(v2, [afg(v2, -9, "behold", foraelder={"id": None, "navn": "Testby, Testamt"})]))


# ---------- regel 3 ----------

def test_regel3_kaede_dybeste_foerst():
    v = verden()
    i = inp(v, [afg(v, -13, "sammenlaeg", sammenlaeg_med=-7),
                afg(v, -14, "sammenlaeg", sammenlaeg_med=-13),
                afg(v, -6, "pr_faktum", type="relativ_henvisning", fakta=[
                    {"fact_id": -105, "til_id": -14, "til_navn": "Testholm Slot", "status": "afklaret"},
                    {"fact_id": -106, "til_id": -4, "til_navn": "Testrup Kirke", "status": "afklaret"}])])
    kald, poster, fv = koer(i)
    saml = kald_af(kald, "red_sammenlaeg_sted")
    assert [(k.args["p_fra"], k.args["p_til"]) for k in saml] == [(-14, -13), (-13, -7)]
    flyt = kald_af(kald, "red_flyt_fakta_sted")
    assert {k.args["p_til"]: k.args["p_fact_ids"] for k in flyt} == {-7: [-105], -4: [-106]}
    assert "3" in poster[-6]["regler"] and "3" in poster[-14]["regler"]
    assert fv.fakta[-105] == "-7" and fv.fakta[-113] == "-7" and fv.fakta[-112] == "-7"
    assert fv.steder["-13"] is None and fv.steder["-14"] is None
    # Hver kilde beholder sin egen navneform: begge navne ender som former på slutmålet.
    assert ("-7", "testholm slot") in fv.navneformer and ("-7", "testholm") in fv.navneformer


# ---------- regel 4 og 4b ----------

def test_regel4_behold_med_nyt_navn_er_omdoebning():
    v = verden()
    kald, poster, fv = koer(inp(v, [afg(v, -9, "behold", rent_navn="Testhuset")]))
    assert len(kald) == 1 and kald[0].fn == "red_ret_sted" and kald[0].args["p_navn"] == "Testhuset"
    assert kald[0].args["p_type"] == "bygning" and kald[0].args["p_parent_id"] == -3
    assert "4" in poster[-9]["regler"]
    assert fv.saet[1] is True
    assert fv.retur[1] == {"id": "-9", "gammel_navneform_id": "nf:-9|testhus"}
    assert fv.navneformer[("-9", "testhus")] == {"id": "nf:-9|testhus", "navneform": "Testhus", "detalje": None,
                                                 "opslag": True}


def test_regel4b_opslag_false():
    v = verden()
    i = inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-7),
                afg(v, -14, "sammenlaeg", sammenlaeg_med=-13,
                    opgaver=[{"fact_id": -113, "hvad": "flere steder: to i ét"}]),
                afg(v, -15, "sammenlaeg", sammenlaeg_med=-19)],
            afvigelser={"opslag_false": [-8]})
    kald, poster, fv = koer(i)
    opslag = {k.args["p_fra"]: k.args["p_opslag"] for k in kald_af(kald, "red_sammenlaeg_sted")}
    assert opslag == {-8: False, -14: False, -15: True}
    assert "4b" in poster[-8]["regler"] and "4b" in poster[-14]["regler"] and "4b" not in poster[-15]["regler"]
    assert fv.navneformer[("-13", "testholm slot")]["opslag"] is False
    assert fv.navneformer[("-19", "testmose")]["opslag"] is True


# ---------- regel 5 ----------

def test_regel5_omdoeb_med_detalje():
    v = verden()
    i = inp(v, [afg(v, -10, "omdoeb", rent_navn="Testvig Kirke")],
            samlet={-10: [(-109, "muret gravhvælving")]})
    kald, poster, fv = koer(i)
    assert [k.fn for k in kald] == ["red_ret_sted", "red_flyt_fakta_sted"]
    ret, flyt = kald
    assert flyt.args == {"p_fact_ids": [-111, -110, -109], "p_til": -10,
                         "p_navneform": "muret gravhvælving i Testvig Kirke", "p_detalje": "muret gravhvælving"}
    assert fv.saet == {1: True, 2: True}
    assert fv.retur[2]["flyttet"] == 0
    assert fv.retur[2]["navneform_id"] == fv.retur[1]["gammel_navneform_id"] == "nf:-10|muret gravhvælving i testvig kirke"
    assert {(f, "muret gravhvælving") for f in (-109, -110, -111)} <= fv.detaljer
    assert "5" in poster[-10]["regler"]


def test_regel5_faktum_koblet_til_anden_form_stopper():
    v = verden()
    v["navneformer"].append({"id": -504, "place_id": -10, "navneform": "Testvig Kirkegaard", "detalje": None,
                             "opslag": True, "norm": "testvig kirkegaard"})
    v["koblinger"].append({"fact_id": -110, "navneform_id": -504})
    i = inp(v, [afg(v, -10, "omdoeb", rent_navn="Testvig Kirke")], samlet={-10: [(-109, "muret gravhvælving")]})
    kald, _ = opl.oploes(i)
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 5:"):
        sim.simuler(i, kald)


# ---------- regel 6 ----------

def test_regel6_pr_faktum():
    v = verden()
    i = inp(v, [afg(v, -6, "pr_faktum", type="relativ_henvisning", fakta=[
                    {"fact_id": -105, "til_id": -4, "til_navn": "Testrup Kirke", "status": "afklaret"},
                    {"fact_id": -106, "til_id": -4, "til_navn": None, "status": "afklaret"}]),
                afg(v, -16, "pr_faktum", type="relativ_henvisning", fakta=[
                    {"fact_id": -114, "til_id": -3, "til_navn": "Testby", "status": "afklaret"},
                    {"fact_id": -115, "til_id": None, "til_navn": None, "status": "uafklaret"}])])
    kald, poster, fv = koer(i)
    assert [k.fn for k in kald] == ["red_ret_sted", "red_flyt_fakta_sted", "red_ret_sted", "red_flyt_fakta_sted"]
    assert kald[0].args == {"p_id": -6, "p_navn": "Testrup Kirke s.st.", "p_type": "relativ_henvisning",
                            "p_parent_id": -3}
    assert fv.retur[2] == {"flyttet": 2, "navneform_id": None, "slettet_relativt": ["-6"]}
    assert fv.steder["-6"] is None
    assert fv.retur[4]["slettet_relativt"] == []
    assert fv.steder["-16"] == {"navn": "Testby s.st.", "type": "relativ_henvisning", "parent": "-3"}
    assert fv.fakta[-115] == "-16" and fv.fakta[-114] == "-3" and fv.fakta[-105] == "-4"


def test_regel6_kilde_med_boern_stopper():
    v = verden()
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 6:"):
        opl.oploes(inp(v, [afg(v, -3, "pr_faktum", type="relativ_henvisning")]))
    # En navneform, der først kommer til ved en sammenlægning i kørslen, fanges i simuleringen.
    i = inp(v, [afg(v, -15, "sammenlaeg", sammenlaeg_med=-19), afg(v, -19, "pr_faktum")])
    kald, _ = opl.oploes(i)
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 6: PLACE_RELATIV"):
        sim.simuler(i, kald)


# ---------- regel 7 ----------

def _koret_merge(v):
    return afg(v, -5, "sammenlaeg", sammenlaeg_med=-4)


def test_regel7_detalje_ikke_i_egen_ordlyd_stopper():
    v = verden()
    i = inp(v, [_koret_merge(v), afg(v, -6, "pr_faktum", fakta=[
                {"fact_id": -105, "til_id": -4, "til_navn": "Testrup Kirke", "status": "afklaret",
                 "detalje": "koret"}])],
            samlet={-5: [(-103, "koret")]})
    kald, _ = opl.oploes(i)
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 7:"):
        sim.simuler(i, kald)


def test_regel7_kaede_A_uden_B_med_detalje_stopper():
    v = verden()
    i = inp(v, [afg(v, -17, "sammenlaeg", sammenlaeg_med=-5), _koret_merge(v)], samlet={-5: [(-103, "koret")]})
    kald, _ = opl.oploes(i)
    assert [(k.args["p_fra"], k.args["p_til"]) for k in kald] == [(-17, -5), (-5, -4)]
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 7:.*faktum -116"):
        sim.simuler(i, kald)


def test_regel7_laant_form_med_egen_detalje_ok():
    v = verden()
    i = inp(v, [_koret_merge(v), afg(v, -18, "pr_faktum", fakta=[
                {"fact_id": -117, "til_id": -4, "til_navn": "Testrup Kirke", "status": "afklaret",
                 "detalje": "koret"}])],
            samlet={-5: [(-103, "koret"), (-104, "koret")]})
    kald, poster, fv = koer(i)
    flyt = kald_af(kald, "red_flyt_fakta_sted")[0]
    assert flyt.args["p_navneform"] == "koret i Testrup Kirke" and flyt.args["p_detalje"] == "koret"
    assert fv.koblinger[-117] == ("-4", "koret i testrup kirke")
    assert {(-103, "koret"), (-104, "koret"), (-117, "koret")} <= fv.detaljer
    assert fv.retur[flyt.nr]["navneform_id"] == fv.retur[1]["navneform_id"]
    assert fv.steder["-18"] is None


# ---------- regel 8 ----------

def test_regel8_navn_passer_ikke_til_id_stopper():
    v = verden()
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 8:"):
        opl.oploes(inp(v, [afg(v, -9, "behold", foraelder={"id": -3, "navn": "Teststed"})]))
    # Navnet passer efter stedform_norm: ok.
    opl.oploes(inp(v, [afg(v, -9, "behold", foraelder={"id": -3, "navn": " TESTBY"})]))
    # Visningsnavn med forælderen som tillæg: ok; med en anden forælder: stop.
    opl.oploes(inp(v, [afg(v, -9, "behold", foraelder={"id": -3, "navn": "Testby, Testamt"})]))
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 8:"):
        opl.oploes(inp(v, [afg(v, -9, "behold", foraelder={"id": -3, "navn": "Testby, Testland"})]))
    # Tillægget kan også være den forælder, stedets egen afgørelse giver det.
    opl.oploes(inp(v, [afg(v, -19, "behold", foraelder={"id": -11, "navn": None}),
                       afg(v, -9, "behold", foraelder={"id": -19, "navn": "Testskov, Testvig"})]))
    forkert = afg(v, -9, "behold")
    forkert["navn"] = "Testhuse"
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 8:"):
        opl.oploes(inp(v, [forkert]))


# ---------- writer-semantik ----------

def test_ret_sted_gammelt_navn_relativt_giver_ingen_form():
    v = verden()
    kald, _, fv = koer(inp(v, [afg(v, -6, "omdoeb", rent_navn="Testrup Kirke Nord")]))
    assert fv.saet[1] is True
    assert fv.retur[1] == {"id": "-6", "gammel_navneform_id": None}
    assert not any(ejer == "-6" for ejer, _ in fv.navneformer)


def test_sammenlaeg_former_slaas_sammen_opslag_false_vinder():
    v = verden()
    kald, _, fv = koer(inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-7)]))
    r = fv.retur[1]
    assert r["navneformer"] == 1 and r["opslag_aendret"] is True
    assert r["flyttet_fakta"] == 1 and r["flyttet_godser"] == 1 and r["flyttet_boern"] == 0
    assert fv.navneformer[("-7", "testgaarden")] == {"id": "-501", "navneform": "Testgaarden", "detalje": None,
                                                     "opslag": False}
    assert fv.navneformer[("-7", "testgaard hovedgaard")]["opslag"] is True
    assert r["navneform_id"] == "nf:-7|testgaard hovedgaard"
    assert fv.steder["-8"] is None and fv.fakta[-108] == "-7"


def test_flyt_over_200_deles_i_bidder():
    v = verden()
    for fid in range(-1001, -1451, -1):
        v["fakta"].append({"id": fid, "sted_id": -10, "subjekt_type": "person", "subjekt_id": fid,
                           "offentlig": False})
    i = inp(v, [afg(v, -10, "omdoeb", rent_navn="Testvig Kirke")], samlet={-10: [(-109, "muret gravhvælving")]})
    kald, _, fv = koer(i)
    flyt = kald_af(kald, "red_flyt_fakta_sted")
    assert [len(k.args["p_fact_ids"]) for k in flyt] == [200, 200, 53]
    assert all(fv.saet[k.nr] and fv.retur[k.nr]["flyttet"] == 0 for k in flyt)
    assert len([d for d in fv.detaljer if d[1] == "muret gravhvælving"]) == 453


def test_noop_aabner_intet_saet():
    v = verden()
    kald, poster, fv = koer(inp(v, [afg(v, -9, "behold", nye_steder=[ny("Testby", "by", -2)])]))
    opret, ret = kald
    assert opret.fn == "red_opret_sted" and fv.saet[opret.nr] is False
    assert fv.retur[opret.nr] == {"id": "-3", "ny": False}
    assert ret.fn == "red_ret_sted" and fv.saet[ret.nr] is False
    assert fv.retur[ret.nr] == {"id": "-9", "gammel_navneform_id": None}
    assert poster[-9]["kald"] == [1, 2]


def test_afvigelser_anvendes():
    v = verden()
    i = inp(v, [afg(v, -5, "sammenlaeg", sammenlaeg_med=-4),
                afg(v, -13, "behold", rent_navn="Testholm Gods", nye_steder=[ny("Testkreds", "region", -1)]),
                afg(v, -8, "sammenlaeg", sammenlaeg_med=-7),
                afg(v, -9, "behold", foraelder={"id": None, "navn": "Testshire"})],
            afvigelser={"detalje_ret": {"-5": "Kor"}, "sammenlaeg": {"-13": -7},
                        "nye_foraeldre": [{"navn": "Testshire", "type": "region", "foraelder_id": -1,
                                           "foraelder_navn": "Testland"}],
                        "opslag_false": [-8]},
            samlet={-5: [(-103, "koret")]})
    kald, poster, fv = koer(i)
    opret = kald_af(kald, "red_opret_sted")
    assert [(k.afgoerelse, k.noegle_ud) for k in opret] == [(opl.NYE_FORAELDRE, "ny:testshire|region|-1")]
    assert poster[opl.NYE_FORAELDRE]["kald"] == [opret[0].nr]
    assert poster[-13]["handling"] == "sammenlaeg" and "afvigelse:sammenlaeg" in poster[-13]["regler"]
    saml = {k.args["p_fra"]: k.args for k in kald_af(kald, "red_sammenlaeg_sted")}
    assert saml[-13]["p_til"] == -7 and saml[-5]["p_detalje"] == "Kor" and saml[-8]["p_opslag"] is False
    assert not any(k.fn == "red_ret_sted" and k.args["p_id"] == -13 for k in kald)
    assert fv.steder["-9"]["parent"] == "ny:testshire|region|-1"
    assert (-103, "Kor") in fv.detaljer


def test_alle_afgoerelser_regnskab():
    v = verden()
    afgs = [afg(v, -9, "behold"), afg(v, -12, "behold"), afg(v, -8, "sammenlaeg", sammenlaeg_med=-7),
            afg(v, -10, "omdoeb", rent_navn="Testvig Kirke"),
            afg(v, -6, "pr_faktum", fakta=[{"fact_id": -105, "til_id": -4, "status": "afklaret"},
                                           {"fact_id": -106, "status": "uafklaret"}])]
    kald, poster, fv = koer(inp(v, afgs))
    assert set(poster) == {-9, -12, -8, -10, -6}
    for pid, p in poster.items():
        assert set(p) == {"handling", "regler", "kald"}
        assert p["handling"] == next(a["forslag"]["handling"] for a in afgs if a["place_id"] == pid)
    alle = sorted(nr for p in poster.values() for nr in p["kald"])
    assert alle == [k.nr for k in kald] == list(range(1, len(kald) + 1))
    assert set(fv.saet) == set(fv.retur) == set(alle)
    assert fv.saet[poster[-9]["kald"][0]] is False and fv.saet[poster[-12]["kald"][0]] is False
    assert [k.nr for k in kald] == sorted(k.nr for k in kald)


def test_offentlige_er_delmaengde():
    v = verden()
    i = inp(v, [afg(v, -10, "omdoeb", rent_navn="Testvig Kirke"), _koret_merge(v)],
            samlet={-10: [(-109, "muret gravhvælving")], -5: [(-103, "koret")]})
    _, _, fv = koer(i)
    offentlig = {f["id"] for f in v["fakta"] if f["offentlig"]}
    assert fv.offentlige <= fv.detaljer
    assert fv.offentlige == {(f, d) for f, d in fv.detaljer if f in offentlig}
    assert {f for f, _ in fv.offentlige} == {-110, -104}


# ---------- fix-runde 1: regel 1 med opløste forældre ----------

def _foraelder(v, pid, parent):
    next(s for s in v["steder"] if s["id"] == pid)["parent_id"] = parent


def _form(v, fid, pid, tekst, detalje=None, opslag=True):
    v["navneformer"].append({"id": fid, "place_id": pid, "navneform": tekst, "detalje": detalje, "opslag": opslag,
                             "norm": ind.stedform_norm(tekst)})


def test_regel1_eksisterende_under_sammenlagt_kilde_stopper():
    v = verden()
    _foraelder(v, -19, -13)  # »Testskov« under kilden -13, som lægges sammen i -7
    i = inp(v, [afg(v, -13, "sammenlaeg", sammenlaeg_med=-7),
                afg(v, -15, "behold", nye_steder=[ny("Testskov", "andet", -7)])])
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 1b: .*sted -19 ender under samme forælder"):
        opl.oploes(i)


def test_regel1_omdoebning_bliver_dublet_efter_sammenlaegning():
    v = verden()
    _foraelder(v, -19, -13)
    _foraelder(v, -20, -7)
    i = inp(v, [afg(v, -19, "omdoeb", rent_navn="Testmark"), afg(v, -13, "sammenlaeg", sammenlaeg_med=-7)])
    kald, _ = opl.oploes(i)
    assert [k.fn for k in kald] == ["red_ret_sted", "red_sammenlaeg_sted"]
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 1: steder -20, -19 ender med samme"):
        sim.simuler(i, kald)


# ---------- fix-runde 1: flere writer-tests ----------

def test_sammenlaeg_detaljekonflikt_forskellige_detaljer():
    v = verden()
    v["navneformer"][0]["detalje"] = "Testgaard"
    v["navneformer"][1]["detalje"] = "gaarden"
    i = inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-7)])
    kald, _ = opl.oploes(i)
    with pytest.raises(SystemExit, match=r"STEDER_FASE4_REGEL 3: PLACE_DETALJE_KONFLIKT: form -502 og -501 har "
                                         "forskellige detaljer"):
        sim.simuler(i, kald)


def test_sammenlaeg_detaljekonflikt_tom_side_med_koblinger():
    v = verden()
    v["navneformer"][1]["detalje"] = "gaarden"
    v["koblinger"].append({"fact_id": -107, "navneform_id": -501})  # målets tomme form er koblet
    i = inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-7)])
    kald, _ = opl.oploes(i)
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 3: PLACE_DETALJE_KONFLIKT: form -502/-501 er delt"):
        sim.simuler(i, kald)


def test_sammenlaeg_detaljekonflikt_delt_navneform():
    v = verden()
    _form(v, -505, -7, "Testgaard Hovedgaard")
    v["koblinger"].append({"fact_id": -107, "navneform_id": -505})  # et faktum på målet bruger formen
    i = inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-7)], samlet={-8: [(-108, "Hovedgaard")]})
    kald, _ = opl.oploes(i)
    assert kald[0].args["p_detalje"] == "Hovedgaard"
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 3: PLACE_DETALJE_KONFLIKT: form -505 er delt"):
        sim.simuler(i, kald)


def test_sammenlaeg_kobler_til_maalform_med_detalje_uden_p_detalje():
    v = verden()
    _form(v, -505, -7, "Testgaard Hovedgaard", detalje="Hovedgaard")
    kald, _, fv = koer(inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-7)]))
    assert kald[0].args["p_detalje"] is None
    assert fv.retur[1]["navneform_id"] == "-505"
    assert fv.koblinger[-108] == ("-7", "testgaard hovedgaard")
    assert (-108, "Hovedgaard") in fv.detaljer and (-108, "Hovedgaard") in fv.offentlige
    assert -107 not in fv.koblinger  # målets egne fakta røres ikke


def test_ret_sted_genbruger_eksisterende_form():
    v = verden()
    _form(v, -506, -9, "TESTHUS")
    kald, _, fv = koer(inp(v, [afg(v, -9, "omdoeb", rent_navn="Testhuset")]))
    assert fv.retur[1] == {"id": "-9", "gammel_navneform_id": "-506"}
    assert [k for k in fv.navneformer if k[0] == "-9"] == [("-9", "testhus")]
    assert fv.navneformer[("-9", "testhus")]["id"] == "-506"


def test_sammenlaeg_flytter_boern():
    v = verden()
    _foraelder(v, -19, -13)
    _foraelder(v, -14, -13)
    kald, _, fv = koer(inp(v, [afg(v, -13, "sammenlaeg", sammenlaeg_med=-7)]))
    assert fv.retur[1]["flyttet_boern"] == 2 and fv.retur[1]["flyttet_fakta"] == 1
    assert fv.steder["-19"]["parent"] == "-7" and fv.steder["-14"]["parent"] == "-7"
    assert fv.retur[1]["koordinat"] is None


def test_sammenlaeg_flytter_godssted_og_omraade_afvises():
    v = verden()
    kald, _, fv = koer(inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-7)]))
    assert fv.godser == {-201: ("-7", "-7"), -202: ("-7", "-7")}
    i = inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-12)])  # -12 er et sogn
    kald, _ = opl.oploes(i)
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 3: ESTATE_GODSSTED_ART: sted -12"):
        sim.simuler(i, kald)


def test_sammenlaeg_koordinat_haversine():
    v = verden()
    for s in v["steder"]:
        if s["id"] == -8:
            s.update(lat=55.6, lon=12.5)
        if s["id"] == -7:
            s.update(lat=55.7, lon=12.6)
    kald, _, fv = koer(inp(v, [afg(v, -8, "sammenlaeg", sammenlaeg_med=-7)]))
    assert fv.retur[1]["koordinat"] == {"afstand_km": 12.767}


def test_flyt_sletter_ikke_relativ_kilde_med_boern_eller_fremmede_fakta():
    v = verden()
    for s in v["steder"]:
        if s["id"] == -16:
            s["type"] = "relativ_henvisning"
    _foraelder(v, -15, -16)  # i strid med trg_place_domaene, men simuleringen må ikke slette stedet
    i = inp(v, [])
    k = opl.Kald(1, -16, "red_flyt_fakta_sted",
                 {"p_fact_ids": [-114, -115], "p_til": -3, "p_navneform": None, "p_detalje": None})
    fv = sim.simuler(i, [k])
    assert fv.retur[1] == {"flyttet": 2, "navneform_id": None, "slettet_relativt": []}
    assert fv.steder["-16"] is not None
    _foraelder(v, -15, -3)
    k = opl.Kald(1, -16, "red_flyt_fakta_sted",
                 {"p_fact_ids": [-114], "p_til": -3, "p_navneform": None, "p_detalje": None})
    fv = sim.simuler(inp(v, []), [k])
    assert fv.retur[1] == {"flyttet": 1, "navneform_id": None, "slettet_relativt": []}
    assert fv.fakta[-115] == "-16" and fv.steder["-16"] is not None


def test_flyt_delt_form_faar_ikke_detalje():
    v = verden()
    k = opl.Kald(1, -6, "red_flyt_fakta_sted",
                 {"p_fact_ids": [-105], "p_til": -4, "p_navneform": "Testrupkirke", "p_detalje": "kirke"})
    with pytest.raises(SystemExit, match="STEDER_FASE4_REGEL 6: PLACE_DETALJE_KONFLIKT: form -503 er delt"):
        sim.simuler(inp(v, []), [k])

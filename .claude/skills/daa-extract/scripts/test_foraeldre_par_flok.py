"""Børnehenvisninger, der peger på en hel flok, og redaktørens erklærede par. Opdigtede data."""
from __future__ import annotations

import re
from pathlib import Path

import pytest

import foraeldre_par as fp
import krydstjek_placering as kt
import run_import_chain as rc
import segment_flok as sf
from klassiske_regler import barneref_flok
from test_foraeldre_par import _navn, _pl
from test_segment_flok import TEKST

SHA = "a" * 64


def _p(key, led, flok=None, nr="1", linje="A"):
    return _pl(key, nr, linje=linje, gen=led, kuld=flok)


def _g(p):
    return {"source_record_key": p["record_key"], **{k: v for k, v in p.items() if k != "record_key"}}


def _k(key, tekst, fra=0):
    return {"record_key": key, "occurrence_id": "occ-" + key, "char_from": fra, "char_to": fra + len(tekst), "ref": barneref_flok(tekst)}


def _eksport(placeringer, klausuler):
    return {"form": "flok", "klausuler": klausuler, "s3_navne": [_navn(p["record_key"], "Ole") for p in placeringer],
            "records": [{"record_key": p["record_key"], "occurrence_id": "occ-" + p["record_key"], "occurrence_key": "ok-" + p["record_key"],
                         "laengde": 100, "tekst_sha256": SHA} for p in placeringer]}


def _pakke(*afgoerelser):
    return {"schema_version": "creation-import-decision-package-v1", "import_key": "px", "profiles": [{"profile_id": "p", "profile_sha256": SHA}],
            "runner_output": [], "afgoerelser": [{"art": "kort", "profile_id": "p", "begrundelse": "Bogen", **a} for a in afgoerelser]}


def _erklaer(barn, foraelder, konfidens="sikker", klausuler=((0, 9),), sha=None):
    return {"noegle": {"record_key": barn, "klasse": "record_placement", "praedikat": "foraelder"},
            "input_sha256": sha or kt.erklaering_input_sha256(barn, foraelder, SHA),
            "valg": {"foraelder": foraelder, "konfidens": konfidens, "klausuler": [list(k) for k in klausuler]}}


def _port(placeringer, klausuler, *afgoerelser):
    data, pakke = kt.krydstjek_data(_eksport(placeringer, klausuler), _pakke(*afgoerelser))
    g = [_g(p) for p in placeringer]
    noegler = {"occ-" + p["record_key"]: "ok-" + p["record_key"] for p in placeringer}
    return kt.krydstjek_port(data, g, pakke), kt.foraeldre_par_dispositioner(data, g, pakke, occurrence_noegler=noegler)


#: Stamfar med to flokke børnebørn og en flok uden nummer.
TRAE = [_p("far", 1), _p("b1", 2, nr="1"), _p("b2", 2, nr="2"), _p("c1", 3, "I", "1"), _p("c2", 3, "I", "2"), _p("d1", 3, "II", "1")]
REFS = [_k("far", "Børn:"), _k("b1", "Sønner: Tredje Slægtled I"), _k("b2", "Datter (?): Tredje Slægtled II")]


def _forskelle(res):
    return sorted((a["record_key"], a["foraelder"], a["forskel"]) for a in res["afviger"])


def test_hele_flokken_er_boern_af_den_der_henviser():
    res, par = _port(TRAE, REFS)
    assert res["afviger"] == [] and res["ok"] == 5
    assert {p["noegle"]: p["vaerdi"]["konfidens"] for p in par} == {
        "b1:far": "sikker", "b2:far": "sikker", "c1:b1": "sikker", "c2:b1": "sikker", "d1:b2": "formodet"}
    ref = next(p for p in par if p["noegle"] == "c1:b1")["vaerdi"]
    assert ref["kuld"] == "I" and ref["klausuler"][0]["ref"] == {**barneref_flok("Sønner: Tredje Slægtled I")} and ref["klausuler"][0]["ref"]["count"] is None


def test_navne_bruges_ikke_naar_flokken_mangler_en_foraelder():
    res, par = _port(TRAE, REFS[:2])
    assert _forskelle(res) == [("d1", None, "flok_uden_foraelder")] and all(not p["noegle"].startswith("d1:") for p in par)


def test_en_flok_med_to_foraeldre_er_et_kort():
    res, par = _port(TRAE, [*REFS, _k("b2", "Børn: Tredje Slægtled I", 50)])
    assert _forskelle(res) == [("c1", "b1", "flok_to_foraeldre"), ("c2", "b1", "flok_to_foraeldre")]
    assert {p["noegle"] for p in par} == {"b1:far", "b2:far", "d1:b2"}


@pytest.mark.parametrize("tekst", ["Børn: Fjerde Slægtled I", "Børn: Tredje Slægtled IV", "Børn: ? Tredje Slægtled I", "Børn: Tredje Slægtled I, nr"])
def test_en_henvisning_der_ikke_passer_er_et_kort_paa_foraelderen(tekst):
    res, _ = _port(TRAE, [REFS[0], _k("b1", tekst), REFS[2]])
    assert _forskelle(res) == [("b1", "b1", "henvisning_ulaest"), ("c1", None, "flok_uden_foraelder"), ("c2", None, "flok_uden_foraelder")]


def test_bogens_numre_skal_vaere_flokkens():
    assert _port(TRAE, [_k("far", "Børn: 1—2."), *REFS[1:]])[0]["afviger"] == []
    for tekst in ("Børn: 1—3.", "Børn: 1."):
        assert ("far", "far", "henvisning_ulaest") in _forskelle(_port(TRAE, [_k("far", tekst), *REFS[1:]])[0])


def test_afvigelserne_lukkes_een_for_een():
    res, _ = _port(TRAE, REFS[:2])
    svar = {"noegle": {"record_key": "d1", "klasse": "record_placement"}, "valg": "par_forkert", "input_sha256": res["afviger"][0]["input_sha256"]}
    res, par = _port(TRAE, REFS[:2], svar)
    assert res["afviger"] == [] and res["par_forkert"] == ["d1"] and len(par) == 4


def test_et_erklaeret_par_gaar_paa_tvaers_af_linjer_og_foran_reglen():
    trae = [*TRAE, _p("s", 1, linje="B")]
    _, par = _port(trae, REFS, _erklaer("s", "b1", "sandsynlig", [(20, 30), (0, 9)]))
    r = next(p for p in par if p["noegle"] == "s:b1")["vaerdi"]
    assert r["konfidens"] == "sandsynlig" and [(k["occurrence_key"], k["char_from"], k["char_to"]) for k in r["klausuler"]] == [("ok-b1", 0, 9), ("ok-b1", 20, 30)]
    # Flokken med to forældre: svaret vælger den ene for netop den post.
    res, par = _port(TRAE, [*REFS, _k("b2", "Børn: Tredje Slægtled I", 50)], _erklaer("c1", "b2"), _erklaer("c2", "b1"))
    assert res["afviger"] == [] and {"c1:b2", "c2:b1"} <= {p["noegle"] for p in par}


@pytest.mark.parametrize("svar, kode", [
    (_erklaer("c1", "b1", "omstridt"), "UGYLDIG"), (_erklaer("c1", "c1"), "UGYLDIG"), (_erklaer("c1", "x"), "UGYLDIG"), (_erklaer("c1", "b1", klausuler=[]), "UGYLDIG"),
    (_erklaer("c1", "b1", klausuler=[(0, 101)]), "UGYLDIG"), (_erklaer("c1", "b1", klausuler=[(5, 5)]), "UGYLDIG"),
    (_erklaer("c1", "b1", klausuler=[(0, 5), (0, 5)]), "UGYLDIG"), (_erklaer("c1", "b1", klausuler=[(i, i + 1) for i in range(21)]), "UGYLDIG"),
    (_erklaer("c1", "b1", sha="b" * 64), "FORAELDET")])
def test_et_ugyldigt_erklaeret_par_stopper(svar, kode):
    with pytest.raises(kt.ParEksportFejl, match=f"ERKLAERET_PAR_{kode}"):
        _port(TRAE, REFS, svar)


def test_uden_flokformen_er_data_og_pakke_som_foer():
    eks = {"klausuler": [1], "s3_navne": [2], "records": []}
    pakke = _pakke()
    data, samme = kt.krydstjek_data(eks, pakke)
    assert data == {"klausuler": [1], "s3_navne": [2]} and samme is pakke


def test_eksportens_form_skal_vaere_profilens():
    kaede = {"import_id": "i"}
    elementer = [{"dependency_class": "source_evidence", "noegle": {"record_key": "far"}}]
    eks = {**_eksport([TRAE[0]], []), "import_id": "i", "placerede": []}
    rc._tjek_eksport(eks, kaede, elementer, True)
    for daarlig, flok in ((eks, False), ({k: v for k, v in eks.items() if k != "form"}, True), ({**eks, "records": [{**eks["records"][0], "laengde": None}]}, True)):
        with pytest.raises(rc.KaedeFejl, match="KAEDE_KRYDSTJEK_EKSPORT_UGYLDIG"):
            rc._tjek_eksport(daarlig, kaede, elementer, flok)


def eksportens_moenster():
    """Mønstret, som eksporten finder henvisningerne med, læst af SQL-filen og skrevet om til Python."""
    sql = (Path(__file__).parent / "foraeldre_par_eksport.sql").read_text(encoding="utf-8")
    raa = re.search(r"\\if :flok\n\s+'(.+)',\n\s+'g'\)", sql)[1]
    return re.compile(raa.replace("[[:alnum:]]", r"[^\W_]").replace("[:space:]", r"\s"))


def par_af_opdelingen(poster):
    """Parrene efter reglen, regnet af opdelingens poster: ({barn: forælder}, de kort, der er tilbage)."""
    pl = [_pl(p["adresse"], None if p["nr"] is None else str(p["nr"]), linje=p["linje"], gen=p["slaegtled"], kuld=p["flok"]) for p in poster]
    kl = [_k(p["adresse"], m[1], m.start(1)) for p in poster for m in eksportens_moenster().finditer(p["tekst"])]
    ud = fp.udled_par({"form": "flok", "klausuler": kl, "placeringer": pl})
    return {p["child"]: p["parent"] for p in ud["par"]}, ud["uparret"]


def test_foraeldrene_er_opdelingens_egne():
    poster = sf.segmenter(TEKST)["poster"]
    par, kort = par_af_opdelingen(poster)
    assert kort == [] and len(par) >= 5 and par == {p["adresse"]: p["foraelder"] for p in poster if p["foraelder"]}


@pytest.mark.parametrize("tekst, fragmenter", [
    ("Ole. Børn: Tredje Slægtled I.", ["Børn: Tredje Slægtled I"]), ("Ole. Søn:", ["Søn:"]), ("Børn: 1—4.", ["Børn: 1—4"]),
    ("Børn (?): Tredje Slægtled I (?).", ["Børn (?): Tredje Slægtled I (?)"]), ("Stedbørn: Ole", []), ("SønderBørn: Ole", []), ("hans børn: Ole", []),
    ("Børn: Tredje Slægtled I, nr. 3", ["Børn: Tredje Slægtled I, nr"]), ("Datter: Ida Prøve, f. 1700", ["Datter: Ida Prøve, f"])])
def test_eksporten_tager_hele_saetningen_med(tekst, fragmenter):
    assert [m[1] for m in eksportens_moenster().finditer(tekst)] == fragmenter

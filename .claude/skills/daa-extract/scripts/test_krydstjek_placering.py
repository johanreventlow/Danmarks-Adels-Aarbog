"""Tests for krydstjek_placering (7b L1b, PR 1, Task 2). Alle data er opdigtede (opdigtede nøgler og numre)."""
from __future__ import annotations

import sys
from pathlib import Path

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import foraeldre_par as fp  # noqa: E402
import krydstjek_placering as kt  # noqa: E402

SLAEGT = "testslaegt-a"


def _pl(key, nr, gen, *, linje="I", slaegt=SLAEGT, kuld=None):
    return {"record_key": key, "slaegt_slug": slaegt, "entry_code": linje, "printed_number": str(nr),
            "generation_local": gen, "kuld_label": kuld}


def _par(child, parent):
    return {"child": child, "parent": parent, "kilde": "klausul", "koen": None, "konfidens": "sikker", "kuld": None}


def test_plus1_ok():
    res = kt.krydstjek([_par("b", "a")], [_pl("a", 1, 1), _pl("b", 2, 2)])
    assert res == {"ok": 1, "afviger": [], "utestet": ["a"], "sprunget": {"uden_slaegtled": 0}}


def test_samme_slaegtled_afviger():
    res = kt.krydstjek([_par("b", "a")], [_pl("a", 1, 1), _pl("b", 2, 1)])
    assert res["ok"] == 0
    assert res["afviger"] == [{"record_key": "b", "foraelder": "a", "forskel": "0"}]


def test_spring_over_to_afviger():
    res = kt.krydstjek([_par("c", "a")], [_pl("a", 1, 1), _pl("c", 3, 3)])
    assert res["afviger"] == [{"record_key": "c", "foraelder": "a", "forskel": "2"}]
    # Kun barnet flagges, og en tidligere generation er også en afvigelse.
    res = kt.krydstjek([_par("b", "a")], [_pl("a", 1, 3), _pl("b", 2, 1)])
    assert res["afviger"] == [{"record_key": "b", "foraelder": "a", "forskel": "-2"}]


def test_barn_flagges_kun_en_gang():
    res = kt.krydstjek([_par("c", "a"), _par("c", "b")], [_pl("a", 1, 1), _pl("b", 2, 1), _pl("c", 3, 3)])
    assert [a["record_key"] for a in res["afviger"]] == ["c"]


def _to_foraeldre():
    """To forældre født i samme linje, ét slægtled fra hinanden (gift med sin brordatter); børnene står under faren."""
    return [_par("b", "far"), _par("b", "mor")], [_pl("far", 1, 5), _pl("mor", 2, 6), _pl("b", 3, 6)]


def test_en_passer_frikender_barnet_naar_en_foraelder_passer():
    par, pl = _to_foraeldre()
    for raekke in (par, par[::-1]):
        res = kt.krydstjek(raekke, pl, en_passer=True)
        assert res["afviger"] == [] and res["ok"] == 1


def test_en_passer_er_et_tilvalg():
    """Standarden (importkædens port) er uændret: hver forælder i linjen skal passe."""
    par, pl = _to_foraeldre()
    forventet = [{"record_key": "b", "foraelder": "mor", "forskel": "0"}]
    assert kt.krydstjek(par, pl)["afviger"] == forventet
    assert kt.krydstjek(par, pl, alle=True)["afviger"] == [{**forventet[0], "klausul": None}]


def test_en_passer_kraever_en_passende_foraelder_i_samme_linje():
    par = [_par("b", "far"), _par("b", "mor")]
    # Ingen af de to passer.
    res = kt.krydstjek(par, [_pl("far", 1, 6), _pl("mor", 2, 6), _pl("b", 3, 6)], en_passer=True)
    assert res["afviger"] == [{"record_key": "b", "foraelder": "far", "forskel": "0"}] and res["ok"] == 0
    # Den passende står i en anden linje eller i en anden slægt, eller har intet slægtled.
    for far in (_pl("far", 1, 5, linje="II"), _pl("far", 1, 5, slaegt="testslaegt-b"), _pl("far", 1, None)):
        res = kt.krydstjek(par, [far, _pl("mor", 2, 6), _pl("b", 3, 6)], en_passer=True)
        assert res["afviger"] == [{"record_key": "b", "foraelder": "mor", "forskel": "0"}]
    # En søskendes passende forælder frikender ikke barnet.
    res = kt.krydstjek([_par("c", "far"), _par("b", "mor")],
                       [_pl("far", 1, 5), _pl("mor", 2, 6), _pl("b", 3, 6), _pl("c", 4, 6)], en_passer=True)
    assert [x["record_key"] for x in res["afviger"]] == ["b"]


def test_en_passer_frikender_ikke_en_afvist_klausul():
    par, pl = _to_foraeldre()
    for grund in kt.KLAUSUL_AFVIGERE:
        uparret = [{"noegle": {"record_key": "far", "boern": ["b"]}, "grund": grund}]
        res = kt.krydstjek(par, pl, uparret, en_passer=True)
        assert res["afviger"] == [{"record_key": "b", "foraelder": "far", "forskel": grund}]


def test_porten_bruger_ikke_en_passer(monkeypatch):
    """Porten og de to eksporter kalder krydstjek uden tilvalget (reglen dér er en særskilt beslutning)."""
    kald, rigtig = [], kt.krydstjek

    def spion(*a, **k):
        kald.append(k)
        return rigtig(*a, **k)
    monkeypatch.setattr(kt, "krydstjek", spion)
    udledt = {"par": [{**p, "kilde": "navn"} for p in _to_foraeldre()[0]], "uparret": []}
    res = kt._udfald(udledt, _to_foraeldre()[1], set(), set())
    assert kald == [{"alle": True}]
    assert [x["foraelder"] for x in res["afviger"]] == ["mor"]


def test_klausul_antal_afviger_kort():
    """Alle børn i en klausul, hvis antal afviger fra de fundne, er afvigere (de står kun i uparret, ikke i par)."""
    uparret = [{"noegle": {"record_key": "a", "occurrence_id": "o", "char_from": 1, "char_to": 9,
                           "boern": ["b", "c"]}, "grund": "antal_afviger"},
               {"noegle": {"record_key": "z"}, "grund": "ingen_match"},
               {"noegle": {"record_key": "a", "boern": ["d"]}, "grund": "sektion_uenig"}]
    pl = [_pl("a", 1, 1), _pl("b", 2, 2), _pl("c", 3, 2), _pl("d", 4, 2)]
    res = kt.krydstjek([], pl, uparret)
    assert res["afviger"] == [{"record_key": "b", "foraelder": "a", "forskel": "antal_afviger"},
                              {"record_key": "c", "foraelder": "a", "forskel": "antal_afviger"},
                              {"record_key": "d", "foraelder": "a", "forskel": "sektion_uenig"}]
    # Andre uparret-grunde (ingen_match) skaber ingen afvigere; et sektionsbrud gør (d er ikke utestet).
    assert res["utestet"] == ["a"]


def test_klausul_afvisning_giver_afvigere():
    """En klausul afvist for interval_hul, slaegtled_uenig eller sektion_uenig gør alle dens fundne børn til afvigere,
    som antal_afviger."""
    pl = [_pl("a", 1, 1), _pl("b", 2, 2), _pl("d", 4, 2)]
    hul = {"klausuler": [_kl("a", 2, 4, count=2)], "s3_navne": []}
    res = kt.krydstjek_port(hul, _grundlag(_preview(pl)), INGEN)
    assert [(a["record_key"], a["forskel"], a["par_kilde"]) for a in res["afviger"]] == [
        ("b", "interval_hul", "klausul"), ("d", "interval_hul", "klausul")]
    led = _kl("a", 2)
    led["ref"]["gen_local"] = 4
    res = kt.krydstjek_port({"klausuler": [led], "s3_navne": []}, _grundlag(_preview(pl)), INGEN)
    assert [(a["record_key"], a["forskel"]) for a in res["afviger"]] == [("b", "slaegtled_uenig")]
    sek = _kl("a", 2)
    sek["ref"]["section"] = "IX"
    res = kt.krydstjek_port({"klausuler": [sek], "s3_navne": []}, _grundlag(_preview(pl)), INGEN)
    assert [(a["record_key"], a["forskel"]) for a in res["afviger"]] == [("b", "sektion_uenig")]
    assert "b" not in res["utestet"]


def test_sektionsbrud_stopper_porten():
    """Codex' scenarie: A, B og C står alle i slægtled 1; A's klausul (nr. 2-3) siger kuld I, men C står i kuld II.
    Hele klausulen afvises (sektion_uenig), og begge børn går til porten som afvigere, ikke som utestet."""
    pl = [_pl("A", 1, 1, linje="X"), _pl("B", 2, 1, linje="X", kuld="I"), _pl("C", 3, 1, linje="X", kuld="II")]
    kl = _kl("A", 2, 3)
    kl["ref"]["section"] = "I"
    res = _port({"klausuler": [kl], "s3_navne": []}, _preview(pl))
    assert [(a["record_key"], a["foraelder"], a["forskel"], a["par_kilde"]) for a in res["afviger"]] == [
        ("B", "A", "sektion_uenig", "klausul"), ("C", "A", "sektion_uenig", "klausul")]
    assert res["utestet"] == ["A"] and res["ok"] == 0


def test_to_klausuler_fra_samme_foraelder_afgoeres_hver_for_sig():
    """Codex' scenarie: to klausuler fra A placerer B i slægtled 2 og 3, men B står i 1 (begge slaegtled_uenig). Det
    er to afvigelser; par_forkert på klausul 1 lukker ikke klausul 2, og en eksport med kun klausul 2 gør afgørelsen
    om klausul 1 forældet."""
    pl = [_pl("A", 1, 1), _pl("B", 2, 1)]
    k1, k2 = _kl("A", 2), _kl("A", 2)
    k1["ref"]["gen_local"], k2["ref"]["gen_local"] = 2, 3
    k2.update(occurrence_id="occ-A-2", char_from=60, char_to=90)
    preview = _preview(pl)
    begge = {"klausuler": [k1, k2], "s3_navne": []}
    stoppet = _port(begge, preview)
    assert [(a["record_key"], a["forskel"], a["klausul"][0]["occurrence_id"]) for a in stoppet["afviger"]] == [
        ("B", "slaegtled_uenig", "occ-A"), ("B", "slaegtled_uenig", "occ-A-2")]
    sha1 = stoppet["afviger"][0]["input_sha256"]
    assert sha1 != stoppet["afviger"][1]["input_sha256"]
    afg = _afg(stoppet, {"B": "par_forkert"}, sha=sha1)
    res = _port(begge, preview, afg)
    assert [(a["record_key"], a["klausul"][0]["occurrence_id"]) for a in res["afviger"]] == [("B", "occ-A-2")]
    assert res["forældede_afgoerelser"] == []
    kun2 = _port({"klausuler": [k2], "s3_navne": []}, preview, afg)
    assert [a["klausul"][0]["occurrence_id"] for a in kun2["afviger"]] == ["occ-A-2"]
    assert kun2["forældede_afgoerelser"] == ["B"] and kun2["par_forkert"] == []


def test_antal_afviger_og_par_flagger_barnet_en_gang():
    uparret = [{"noegle": {"record_key": "a", "boern": ["b"]}, "grund": "antal_afviger"}]
    res = kt.krydstjek([_par("b", "a")], [_pl("a", 1, 1), _pl("b", 2, 1)], uparret)
    assert [a["record_key"] for a in res["afviger"]] == ["b"]


def test_utestet_listes_stopper_ikke():
    pl = [_pl("a", 1, 1), _pl("b", 2, 2), _pl("x", 3, 2), _pl("u", 4, None)]
    res = kt.krydstjek([_par("b", "a")], pl)
    assert res["ok"] == 1 and res["afviger"] == []
    assert res["utestet"] == ["a", "x"]
    assert res["sprunget"] == {"uden_slaegtled": 1}


def test_par_paa_tvaers_af_linjer_er_utestet():
    pl = [_pl("a", 1, 1, linje="I"), _pl("b", 2, 5, linje="II"), _pl("c", 3, 5, slaegt="testslaegt-b", linje="I")]
    res = kt.krydstjek([_par("b", "a"), _par("c", "a")], pl)
    assert res["afviger"] == [] and res["ok"] == 0
    assert {"b", "c"} <= set(res["utestet"])


def test_forælder_uden_slaegtled_springes():
    res = kt.krydstjek([_par("b", "a")], [_pl("a", 1, None), _pl("b", 2, 2)])
    assert res["afviger"] == [] and res["sprunget"] == {"uden_slaegtled": 1} and "b" in res["utestet"]


# --- porten: placeringer fra S4-previewen, afgørelser fra pakken --------------------------------------------------------

def _preview(placeringer):
    elementer = []
    for p in placeringer:
        elementer.append({"noegle": {"record_key": p["record_key"], "klasse": "record_placement"}, "art": "gennemsyn",
                          "dependency_class": "record_placement",
                          "grundlag": {"source_record_key": p["record_key"], "slaegt_slug": p["slaegt_slug"],
                                       "entry_code": p["entry_code"], "printed_number": p["printed_number"],
                                       "generation_local": p["generation_local"], "kuld_label": p["kuld_label"],
                                       "generation_global": None, "generation_label_raw": "Første",
                                       "section_path": ["header:120"], "header_run_key": "testregel-v1",
                                       "header_char_from": 120}})
    return {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}


def _kl(key, nr_from, nr_to=None, count=None):
    nr_to = nr_from if nr_to is None else nr_to
    ref = {"count": nr_to - nr_from + 1 if count is None else count, "sex": None, "uncertain": False,
           "gen_local": None, "gen_through": None, "section": None, "nr_from": nr_from, "nr_to": nr_to}
    return {"record_key": key, "occurrence_id": "occ-" + key, "char_from": 1, "char_to": 50, "ref": ref}


PL3 = [_pl("a", 1, 1), _pl("b", 2, 1), _pl("c", 3, 2)]   # b afviger (samme led som forælderen), c er ok
EKSPORT = {"klausuler": [_kl("a", 2, 3)], "s3_navne": []}


def _pakke(preview, valg):
    """En fase 1-pakke med en afgørelse pr. placering (til manifestbyggeren); `valg` er {record_key: valg}, resten 'ja'."""
    profil = {"profile_id": "testprofil-placering", "profile_sha256": "a" * 64}
    afg = [{"noegle": e["noegle"], "art": e["art"], "valg": valg.get(e["noegle"]["record_key"], "ja"),
            "input_sha256": ap.input_sha256(e["art"], e["grundlag"]), "profile_id": profil["profile_id"],
            "begrundelse": "opdigtet"} for e in preview["elementer"]]
    return {"schema_version": ap.SCHEMA_VERSION, "import_key": "testimport", "profiles": [profil],
            "runner_output": [], "afgoerelser": afg}


PROFIL = {"profile_id": "testprofil-placering", "profile_sha256": "a" * 64}
INGEN = {"schema_version": ap.SCHEMA_VERSION, "import_key": "krydstjek-test", "profiles": [PROFIL],
         "runner_output": [], "afgoerelser": []}


def _afg(stoppet, valg, sha=None, foraelder=None):
    """Krydstjekkets afgørelsesfil: `valg` er {record_key: valg}; input_sha256 er afvigelsens fra den stoppede kørsel
    (recordens første afvigelse, eller den med forælderen i `foraelder` = {record_key: forælder}; `sha` fx for en
    record uden afvigelse)."""
    foraelder = foraelder or {}
    shaer = {}
    for a in stoppet["afviger"]:
        if a["record_key"] not in shaer and foraelder.get(a["record_key"], a["foraelder"]) == a["foraelder"]:
            shaer[a["record_key"]] = a["input_sha256"]
    afg = [{"noegle": {"record_key": rk, "klasse": "record_placement"}, "art": "gennemsyn", "valg": v,
            "input_sha256": sha or shaer.get(rk, "0" * 64), "profile_id": PROFIL["profile_id"],
            "begrundelse": "opdigtet"} for rk, v in sorted(valg.items())]
    pakke = {**INGEN, "afgoerelser": afg}
    ap.validate_package(pakke)
    return pakke


def _grundlag(preview):
    return [e["grundlag"] for e in preview["elementer"] if e["dependency_class"] == "record_placement"]


def _port(eksport, preview, pakke=INGEN):
    """Porten med S4-operationernes grundlag (her: previewets, som kæden kræver er ens) og afgørelsesfilen."""
    return kt.krydstjek_port(eksport, _grundlag(preview), pakke)


def test_kaede_stopper_ved_afvigelse():
    preview = _preview(PL3)
    res = _port(EKSPORT, preview)
    assert [(a["record_key"], a["foraelder"], a["forskel"], a["par_kilde"]) for a in res["afviger"]] == [
        ("b", "a", "0", "klausul")]
    g_b = _grundlag(preview)[1]
    kl = EKSPORT["klausuler"][0]
    identitet = [{"occurrence_id": kl["occurrence_id"], "char_from": kl["char_from"], "char_to": kl["char_to"],
                  "ref": kl["ref"]}]
    assert res["afviger"][0]["klausul"] == identitet
    assert res["afviger"][0]["input_sha256"] == kt.afvigelse_input_sha256(
        {"foraelder": "a", "forskel": "0", "par_kilde": "klausul", "klausul": identitet}, g_b)
    assert res["ok"] == 1 and res["forældede_afgoerelser"] == []


def test_hold_tilbage_fjerner_element():
    """hold_tilbage gør afvigelsen afgjort, og manifestbyggeren udelader placeringen."""
    preview = _preview(PL3)
    res = _port(EKSPORT, preview, _afg(_port(EKSPORT, preview), {"b": "hold_tilbage"}))
    assert res["afviger"] == [] and res["hold_tilbage"] == ["b"] and res["forældede_afgoerelser"] == []
    profil = {"source_id": 77, "profile_id": "testprofil-placering", "profile_sha256": "a" * 64,
              "klasser": ["record_placement"]}
    pakke = _pakke(preview, {"b": "hold_tilbage"})
    ops = bim.build_manifest(pakke, profil, preview, import_id="0b9c7a52-5d1e-4c1a-9f00-000000000011")["operations"]
    assert sorted(o["source_record_key"] for o in ops) == ["a", "c"]


def test_par_forkert_giver_utestet():
    """par_forkert afviser parret: placeringen er utestet, går videre og skrives."""
    preview = _preview(PL3)
    res = _port(EKSPORT, preview, _afg(_port(EKSPORT, preview), {"b": "par_forkert"}))
    assert res["afviger"] == [] and res["par_forkert"] == ["b"]
    assert "b" in res["utestet"]
    profil = {"source_id": 77, "profile_id": "testprofil-placering", "profile_sha256": "a" * 64,
              "klasser": ["record_placement"]}
    pakke = _pakke(preview, {"b": "par_forkert"})
    ops = bim.build_manifest(pakke, profil, preview, import_id="0b9c7a52-5d1e-4c1a-9f00-000000000011")["operations"]
    assert sorted(o["source_record_key"] for o in ops) == ["a", "b", "c"]


def test_par_forkert_gaelder_ogsaa_antal_afviger():
    pl = [_pl("a", 1, 1), _pl("b", 2, 1), _pl("c", 3, 2)]
    eksport = {"klausuler": [_kl("a", 2, 3, count=5)], "s3_navne": []}
    preview = _preview(pl)
    stoppet = _port(eksport, preview)
    assert [(a["record_key"], a["par_kilde"]) for a in stoppet["afviger"]] == [("b", "klausul"), ("c", "klausul")]
    res = _port(eksport, preview, _afg(stoppet, {"b": "par_forkert", "c": "hold_tilbage"}))
    assert res["afviger"] == []


def test_forældet_afgoerelse_gaelder_ikke():
    """En afgørelse med et input, der ikke passer til den aktuelle afvigelse, løser den ikke."""
    preview = _preview(PL3)
    res = _port(EKSPORT, preview, _afg(_port(EKSPORT, preview), {"b": "hold_tilbage"}, sha="0" * 64))
    assert [a["record_key"] for a in res["afviger"]] == ["b"] and res["forældede_afgoerelser"] == ["b"]


def test_forældet_afgoerelse_rapporteres():
    """Barnets placering ændres mellem to kørsler (slægtled 1 -> 3): den gamle afgørelse passer ikke til den nye
    afvigelse; den står i forældede_afgoerelser, og afvigelsen er stadig åben."""
    foer = _preview(PL3)
    afg = _afg(_port(EKSPORT, foer), {"b": "hold_tilbage"})
    efter = _preview([_pl("a", 1, 1), _pl("b", 2, 3), _pl("c", 3, 2)])
    res = _port(EKSPORT, efter, afg)
    assert [(a["record_key"], a["forskel"]) for a in res["afviger"]] == [("b", "2")]
    assert res["forældede_afgoerelser"] == ["b"] and res["hold_tilbage"] == []


def test_par_forkert_ab_lukker_ikke_cb():
    """Codex' scenarie: parret A-B afvises (par_forkert). En ny eksport giver C-B med samme placering for B og samme
    forskel; den gamle afgørelse lukker ikke den nye afvigelse."""
    pl = [_pl("A", 1, 1), _pl("C", 2, 1), _pl("B", 3, 1)]
    preview = _preview(pl)
    foer = _port({"klausuler": [_kl("A", 3)], "s3_navne": []}, preview)
    assert [(a["record_key"], a["foraelder"], a["forskel"]) for a in foer["afviger"]] == [("B", "A", "0")]
    afg = _afg(foer, {"B": "par_forkert"})
    assert _port({"klausuler": [_kl("A", 3)], "s3_navne": []}, preview, afg)["afviger"] == []
    efter = _port({"klausuler": [_kl("C", 3)], "s3_navne": []}, preview, afg)
    assert [(a["record_key"], a["foraelder"], a["forskel"]) for a in efter["afviger"]] == [("B", "C", "0")]
    assert efter["par_forkert"] == [] and efter["forældede_afgoerelser"] == ["B"]
    assert efter["afviger"][0]["input_sha256"] != foer["afviger"][0]["input_sha256"]


def test_par_forkert_ab_lukker_ikke_c_klausul():
    """B er barn i A's klausul (parret A-B afviger: samme led) og i C's klausul, der afvises (antal 3, kun B og D
    fundet). Porten viser hver afvigelse for sig; par_forkert på A-B og på D's plads i C's klausul lukker kun de to:
    B's plads i C's klausul (antal_afviger) står stadig, og kæden stopper."""
    pl = [_pl("A", 1, 1), _pl("C", 2, 1), _pl("B", 3, 1), _pl("D", 4, 2)]
    eksport = {"klausuler": [_kl("A", 3), _kl("C", 3, 4, count=3)], "s3_navne": []}
    preview = _preview(pl)
    stoppet = _port(eksport, preview)
    assert sorted((a["record_key"], a["foraelder"], a["forskel"]) for a in stoppet["afviger"]) == [
        ("B", "A", "0"), ("B", "C", "antal_afviger"), ("D", "C", "antal_afviger")]
    afg = _afg(stoppet, {"B": "par_forkert", "D": "par_forkert"}, foraelder={"B": "A"})
    res = _port(eksport, preview, afg)
    assert [(a["record_key"], a["foraelder"], a["forskel"], a["par_kilde"]) for a in res["afviger"]] == [
        ("B", "C", "antal_afviger", "klausul")]
    assert res["par_forkert"] == ["B", "D"] and res["forældede_afgoerelser"] == []
    # hold_tilbage tager stadig hele recorden ud: alle B's afvigelser er væk.
    res = _port(eksport, preview, _afg(stoppet, {"B": "hold_tilbage", "D": "par_forkert"}))
    assert res["afviger"] == [] and res["hold_tilbage"] == ["B"]


def test_frisk_koersel_bruger_preview():
    """Databasen har ingen placeringer: eksporten rummer kun klausuler og navne, og placeringerne er S4's. En afviger,
    der holdes tilbage, ender uden S4-element i manifestet."""
    assert set(EKSPORT) == {"klausuler", "s3_navne"}
    preview = _preview(PL3)
    assert [p["record_key"] for p in fp.placeringer_fra_preview(preview)] == ["a", "b", "c"]
    res = _port(EKSPORT, preview, _afg(_port(EKSPORT, preview), {"b": "hold_tilbage"}))
    assert res["afviger"] == []
    profil = {"source_id": 77, "profile_id": "testprofil-placering", "profile_sha256": "a" * 64,
              "klasser": ["record_placement"]}
    pakke = _pakke(preview, {"b": "hold_tilbage"})
    ops = bim.build_manifest(pakke, profil, preview, import_id="0b9c7a52-5d1e-4c1a-9f00-000000000011")["operations"]
    assert "b" not in {o["source_record_key"] for o in ops}


def test_afgoerelse_afspilles_ens():
    """Samme afgørelsesfil og placeringer giver samme udfald (kopi og prod), uanset rækkefølgen."""
    preview = _preview(PL3)
    afg = _afg(_port(EKSPORT, preview), {"b": "hold_tilbage"})
    forste = _port(EKSPORT, preview, afg)
    anden = _port(EKSPORT, _preview(list(reversed(PL3))), afg)
    assert forste == anden and forste["hold_tilbage"] == ["b"] and forste["forældede_afgoerelser"] == []


def test_held_foraelder_giver_utestet_barn():
    """En afgørelse på en post uden aktuel afvigelse (forælderen a afviger ikke) er forældet: den gælder ikke, står i
    forældede_afgoerelser, og barnet b afviger stadig."""
    preview = _preview(PL3)
    res = _port(EKSPORT, preview, _afg(_port(EKSPORT, preview), {"a": "hold_tilbage"}))
    assert res["hold_tilbage"] == [] and res["forældede_afgoerelser"] == ["a"]
    assert [a["record_key"] for a in res["afviger"]] == ["b"]


# --- afgørelsespakkens nye valg -----------------------------------------------------------------------------------------

def test_pakken_afviser_krydstjekvalg_paa_andre_klasser():
    import pytest
    preview = _preview(PL3)
    pakke = _pakke(preview, {"b": "hold_tilbage"})
    pakke["afgoerelser"][1]["noegle"] = {"record_key": "b", "klasse": "clause_evidence"}
    with pytest.raises(ap.PakkeFejl):
        ap.validate_package(pakke)


# --- Reventlow-regression: 5c-1's format og samme funktion --------------------------------------------------------------

def _legacy():
    """Opdigtet eksport i fix_150_eksport.sql's format: 12 placerede poster, to linjer, 3 afvigende børn."""
    rows = []
    for i in range(1, 7):
        rows.append({"record_key": f"v-{i}", "linje": "I", "nr": str(i), "slaegtled_lokal": 1 + (i - 1) // 2,
                     "slaegtled_gennem": None, "kuld": None})
    for i in range(7, 13):
        rows.append({"record_key": f"v-{i}", "linje": "II", "nr": str(i), "slaegtled_lokal": 1 + (i - 7) // 2,
                     "slaegtled_gennem": None, "kuld": None})
    rows.append({"record_key": "v-13", "linje": "II", "nr": "13", "slaegtled_lokal": None, "slaegtled_gennem": None,
                 "kuld": None})
    parents = [{"child": "v-3", "parent": "v-1"},    # led 2 under led 1: ok
               {"child": "v-5", "parent": "v-1"},    # led 3 under led 1: afviger (+2)
               {"child": "v-4", "parent": "v-3"},    # led 2 under led 2: afviger (0)
               {"child": "v-9", "parent": "v-7"},    # ok
               {"child": "v-11", "parent": "v-7"},   # led 3 under led 1: afviger
               {"child": "v-2", "parent": "v-99"}]   # forælder uden placering: utestet
    return {"entries": ["I", "II"], "rows": rows, "parents": parents}


def test_reventlow_krydstjek_lig_5c1():
    """Adapteren giver krydstjek 5c-1's input; udfaldet er det samme som 5c-1's egen regel (barn = forælder + 1)."""
    legacy = _legacy()
    par, pl = kt.fra_5c1(legacy)
    res = kt.krydstjek(par, pl)
    forventet = []
    gen = {r["record_key"]: (r["linje"], r["slaegtled_lokal"]) for r in legacy["rows"]}
    for p in legacy["parents"]:
        c, f = gen.get(p["child"]), gen.get(p["parent"])
        if c and f and c[0] == f[0] and None not in (c[1], f[1]) and c[1] != f[1] + 1:
            forventet.append(p["child"])
    assert [a["record_key"] for a in res["afviger"]] == forventet == ["v-5", "v-4", "v-11"]
    assert res["ok"] == 2 and res["sprunget"] == {"uden_slaegtled": 1}
    assert "v-2" in res["utestet"] and "v-13" not in res["utestet"]


def test_5c1_bruger_krydstjekket(monkeypatch):
    """build_header_manifest's tjek er krydstjekket (samme funktion), ikke en kopi af reglen."""
    import build_header_manifest as bhm
    assert bhm.krydstjek_placering is kt


def test_reventlow_overlap_med_gamle_par():
    legacy = _legacy()
    _, pl = kt.fra_5c1(legacy)
    eksport = {"klausuler": [_kl("v-1", 3, 3)], "s3_navne": []}
    nye = fp.udled_par({**eksport, "placeringer": pl})
    res = kt.overlap(legacy["parents"], nye)
    assert res == {"genfundet": 1, "forkert": 0, "tvetydig": 0, "nye": 0, "gamle": 6}
    eksport = {"klausuler": [_kl("v-3", 5, 5)], "s3_navne": []}
    nye = fp.udled_par({**eksport, "placeringer": pl})
    res = kt.overlap(legacy["parents"], nye)
    # v-5 har gammelt par til v-1, men det nye par peger på v-3: forkert; v-3 er også gammelt barn af v-1 (ikke fundet).
    assert res["forkert"] == 1 and res["genfundet"] == 0


# --- fix-runde 1 ------------------------------------------------------------------------------------------------


def test_none_record_key_ignoreres():
    res = kt.krydstjek([], [{"record_key": None, "entry_code": None, "generation_local": 1}, _pl("I-1", 1, 1)])
    assert res["utestet"] == ["I-1"] and res["sprunget"] == {"uden_slaegtled": 0}
    res = kt.krydstjek([_par("I-2", "I-1")], [{"record_key": None, "entry_code": None, "generation_local": None},
                                              _pl("I-1", 1, 1), _pl("I-2", 2, 2)])
    assert res["ok"] == 1 and res["sprunget"] == {"uden_slaegtled": 0}


def test_nej_er_inaktiv():
    """`nej` (fase 1) udelader placeringen i S4-manifestet: b skrives ikke og testes ikke (ingen åben afvigelse, ikke
    utestet). Men klausulen (nr. 2-3, antal 2) taler stadig om b: parrene udledes af ALLE placeringer (operationerne +
    previewets øvrige), så den fravalgte søster gør ikke c til antal_afviger."""
    preview = _preview(PL3)
    profil = {"source_id": 77, "profile_id": "testprofil-placering", "profile_sha256": "a" * 64,
              "klasser": ["record_placement"]}
    ops = bim.build_manifest(_pakke(preview, {"b": "nej"}), profil, preview,
                             import_id="0b9c7a52-5d1e-4c1a-9f00-000000000011")["operations"]
    grundlag = [{k: o[k] for k in bim.PLACERING_NOEGLER} for o in ops]
    assert sorted(g["source_record_key"] for g in grundlag) == ["a", "c"]
    oevrige = [g for g in _grundlag(preview) if g["source_record_key"] == "b"]
    res = kt.krydstjek_port(EKSPORT, grundlag, INGEN, oevrige)
    assert res["afviger"] == [] and res["ok"] == 1 and "b" not in res["utestet"]
    assert res["uparret"] == {}
    # Uden previewets øvrige placeringer ville klausulen kun finde c (antal_afviger): det er den fejl, udledningen undgår.
    uden = kt.krydstjek_port(EKSPORT, grundlag, INGEN)
    assert [(a["record_key"], a["forskel"]) for a in uden["afviger"]] == [("c", "antal_afviger")]
    res = kt.krydstjek_port({"klausuler": [_kl("a", 3)], "s3_navne": []}, grundlag, INGEN, oevrige)
    assert res["afviger"] == [] and res["ok"] == 1 and "b" not in res["utestet"]


def test_kaedens_placeringer_deler_skrevne_og_oevrige():
    """Kædens _placeringer_i_s4: operationerne (testes) og previewets placeringer uden operation (kun udledning)."""
    import run_import_chain as ric
    preview = _preview(PL3)
    profil = {"source_id": 77, "profile_id": "testprofil-placering", "profile_sha256": "a" * 64,
              "klasser": ["record_placement"]}
    manifest = bim.build_manifest(_pakke(preview, {"b": "nej"}), profil, preview,
                                  import_id="0b9c7a52-5d1e-4c1a-9f00-000000000011")
    skrevne, oevrige = ric._placeringer_i_s4({"08": ("0" * 64, manifest)}, preview["elementer"])
    assert [g["source_record_key"] for g in skrevne] == ["a", "c"]
    assert [g["source_record_key"] for g in oevrige] == ["b"]
    res = kt.krydstjek_port(EKSPORT, skrevne, INGEN, oevrige)
    assert res["afviger"] == [] and res["ok"] == 1
    # En previewplacering uden operation og uden fuldt grundlag giver en kædefejl, ikke en KeyError.
    import pytest
    del next(e for e in preview["elementer"] if e["grundlag"]["source_record_key"] == "b")["grundlag"]["entry_code"]
    with pytest.raises(ric.KaedeFejl) as fejl:
        ric._placeringer_i_s4({"08": ("0" * 64, manifest)}, preview["elementer"])
    assert ric.GRUNDLAG_AFVIGER in str(fejl.value)


def test_tilbageholdt_soester_taeller_i_klausulen():
    """En tilbageholdt søster (hold_tilbage) testes ikke, men tæller stadig i klausulen: c er ok, ikke antal_afviger."""
    preview = _preview(PL3)
    stoppet = _port(EKSPORT, preview)
    res = _port(EKSPORT, preview, _afg(stoppet, {"b": "hold_tilbage"}))
    assert res["afviger"] == [] and res["ok"] == 1 and res["hold_tilbage"] == ["b"] and "b" not in res["utestet"]


def test_reventlow_afviger_blandt_placerede_taelles():
    res = kt.afviger_fordeling([{"record_key": "v-5"}, {"record_key": "v-4"}, {"record_key": "v-11"}], ["v-1", "v-5"])
    assert res == {"afviger_blandt_placerede": 1, "afviger_blandt_uplacerede": 2}


def test_reventlow_afvigersaet_sammenlignes(tmp_path, capsys):
    """Afvigersættet sammenlignes med de uplacerede 5c-1-records (ikke kun antallet); ud kommer kun bool og tal."""
    import json
    legacy = _legacy()
    alle = [r["record_key"] for r in legacy["rows"]]
    afvigere = ["v-4", "v-5", "v-11"]
    placerede = [k for k in alle if k not in afvigere]
    res = kt.afvigersaet_sammenlign([{"record_key": k} for k in afvigere], legacy["rows"], placerede)
    assert res == {"afvigersaet_lig_uplacerede": True, "uplacerede": 3}
    # Tre ANDRE uplacerede records: samme antal, men ikke samme sæt.
    andre = [k for k in alle if k not in ("v-1", "v-2", "v-3")]
    res = kt.afvigersaet_sammenlign([{"record_key": k} for k in afvigere], legacy["rows"], andre)
    assert res == {"afvigersaet_lig_uplacerede": False, "uplacerede": 3}

    # CLI'en: kun tal og bools på stdout, ingen record_keys.
    (tmp_path / "legacy.json").write_text(json.dumps(legacy), encoding="utf-8")
    (tmp_path / "placerede.json").write_text(json.dumps(placerede), encoding="utf-8")
    assert kt.main(["reventlow", "--legacy", str(tmp_path / "legacy.json"),
                    "--placerede", str(tmp_path / "placerede.json")]) == 0
    ud = capsys.readouterr().out
    rapport = json.loads(ud)
    assert rapport["placerede_population"] == len(placerede) == 10
    assert rapport["afvigersaet_lig_uplacerede"] is True and rapport["uplacerede"] == 3
    assert rapport["afviger_blandt_placerede"] == 0 and rapport["afviger_blandt_uplacerede"] == 3
    assert "v-" not in ud


def test_fra_5c1_nr_som_tekst():
    legacy = {"entries": ["I"], "parents": [], "rows": [
        {"record_key": "v-1", "linje": "I", "nr": 1, "slaegtled_lokal": 1, "slaegtled_gennem": None, "kuld": None},
        {"record_key": "v-2", "linje": "I", "nr": 2, "slaegtled_lokal": 2, "slaegtled_gennem": None, "kuld": None}]}
    _, pl = kt.fra_5c1(legacy)
    assert [p["printed_number"] for p in pl] == ["1", "2"]
    res = fp.udled_par({"klausuler": [_kl("v-1", 2)], "s3_navne": [], "placeringer": pl})
    assert [(p["child"], p["parent"]) for p in res["par"]] == [("v-2", "v-1")]


# --- B37r: navneparrene (børn, hvis eneste par er et par af S3-navne) --------------------------------------------------------

def _navn_eksport(klausuler=()):
    return {"klausuler": list(klausuler), "s3_navne": [
        {"predicate": "person.name", "interpretation_key": None, "record_key": "c", "fornavn": "anna"},
        {"predicate": "relation.child", "interpretation_key": "i-1", "record_key": "a", "fornavn": "anna", "usikker": False}]}


def test_navnepar_er_boern_med_kun_et_navnepar():
    pre = _preview([_pl("a", 1, 1), _pl("c", 3, 2)])
    assert kt.foraeldre_navnepar(_navn_eksport(), _grundlag(pre), INGEN) == [{"barn": "c", "foraelder": "a"}]
    # navneparret er ingen dispositionsrække (serveren kender ingen navnepar)
    assert kt.foraeldre_par_dispositioner(_navn_eksport(), _grundlag(pre), INGEN, occurrence_noegler={}) == []


def test_navnepar_udelades_ved_klausulpar_tilbageholdt_record_og_afgjort_par_forkert():
    pre = _preview([_pl("a", 1, 1), _pl("c", 3, 2)])
    # samme par findes også som klausulpar: det er ikke et navnepar
    assert kt.foraeldre_navnepar(_navn_eksport([_kl("a", 3)]), _grundlag(pre), INGEN) == []
    # barnet i samme led som forælderen er en afvigelse; uafgjort er parret ikke godkendt, afgjort par_forkert er det heller ikke
    bad = _preview([_pl("a", 1, 1), _pl("c", 3, 1)])
    eks = _navn_eksport()
    stoppet = kt.krydstjek_port(eks, _grundlag(bad), INGEN)
    assert [a["record_key"] for a in stoppet["afviger"]] == ["c"]
    assert kt.foraeldre_navnepar(eks, _grundlag(bad), INGEN) == []
    for valg in ("par_forkert", "hold_tilbage"):
        pakke = _afg(stoppet, {"c": valg})
        assert kt.foraeldre_navnepar(eks, _grundlag(bad), pakke) == [], valg

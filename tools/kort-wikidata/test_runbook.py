"""Tests for kort spor 2's datablok-generator (runbook.py, Task 7).

Ingen database, intet netværk. Alle stednavne, godsnavne og QID'er (Q21000xx) er opdigtede; ingen virkelige personer.
Filerne ligger i pytest's tmp_path (uden for repoet). Den genererede SQL prøves mod en rigtig base i
tests/sql/test-kort-spor2-datablok.sh.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import re
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent


def _laes(navn: str, fil: str):
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


runbook = _laes("kort_runbook", "runbook.py")

PERSON = "Fiktiva Personsdatter"  # opdigtet personnavn, der aldrig må nå datablokken


# --- fiksturer ----------------------------------------------------------------------------------------------------

def sted(id_, navn, niveau=1, sikkerhed="sikker", qid="auto", lat="auto", lon="auto", typ="by", foer=None,
         rolle="identitet"):
    punkt = niveau in (1, 2) and typ not in ("land", "region")
    if qid == "auto":
        qid = f"Q{2100000 + id_}" if niveau in (1, 2) else None
    if lat == "auto":
        lat = 55.0 + id_ / 1000 if punkt else None
    if lon == "auto":
        lon = 10.0 + id_ / 1000 if punkt else None
    f = {"navn": navn, "lat": None, "lon": None, "type": None, "parent_id": None, "koord_kilde": None,
         "koord_sikkerhed": None, "wikidata_qid": None}
    f.update(foer or {})
    return {"art": "sted", "id": id_, "navn": navn, "niveau": niveau,
            "sikkerhed": sikkerhed if lat is not None else None,
            "qid": qid, "qid_rolle": rolle if qid else None, "lat": lat, "lon": lon,
            "type": typ if niveau in (1, 2) else None, "godshandling": None,
            "foer": f, "kandidater": [{"qid": qid, "label": navn, "type": typ, "lat": lat, "lon": lon, "km": 0.0,
                                       "kerne": True}] if qid else []}


def gods(id_, navn, gruppe, niveau=1, sikkerhed="sikker", qid="Q2100500", lat=56.5, lon=9.5, typ="gods",
         genbrug=None, parent=None, sted_id=None, slags="gård", foer=None, rolle="identitet"):
    if niveau in (3, 4):
        qid = lat = lon = sikkerhed = None
    f = {"navn": navn, "slags": slags, "sted_id": sted_id, "godssted_id": None}
    f.update(foer or {})
    return {"art": "gods", "id": id_, "navn": navn, "niveau": niveau, "sikkerhed": sikkerhed, "qid": qid,
            "qid_rolle": rolle if qid else None, "lat": lat, "lon": lon, "type": typ,
            "godshandling": {"estate_ids": list(gruppe), "genbrug_place_id": genbrug, "parent_id": parent},
            "foer": f, "kandidater": []}


ALLE = [
    {"id": 1, "navn": "Vesterby Sogn", "type": None, "parent_id": None, "lat": None, "lon": None},
    {"id": 2, "navn": "Lindeby", "type": None, "parent_id": None, "lat": None, "lon": None},
    {"id": 3, "navn": "Tornekær", "type": None, "parent_id": 1, "lat": None, "lon": None},
    {"id": 4, "navn": "Bøgely", "type": None, "parent_id": 1, "lat": None, "lon": None},
    {"id": 21, "navn": "Ravnsby", "type": None, "parent_id": None, "lat": None, "lon": None},
    {"id": 22, "navn": "Nordland", "type": None, "parent_id": None, "lat": None, "lon": None},
    {"id": 23, "navn": "Ukendtrup", "type": None, "parent_id": None, "lat": None, "lon": None},
]


def standard():
    """To godser i én gruppe med nyt sted; et gods, der genbruger sted 3 (uden egen linje); et umatchet gods; et sted
    med koordinat; et land; et niveau-3-sted."""
    return [
        gods(11, "Lindholm", [11, 12], qid="Q2100500", parent=1, sted_id=1),
        gods(12, "Stamhuset Lindholm", [11, 12], qid="Q2100500", parent=1, sted_id=1),
        gods(13, "Tornekær", [13], qid="Q2100501", lat=56.6, lon=9.6, genbrug=3, sted_id=3),
        gods(14, "Ukendtgård", [14], niveau=4, sted_id=2),
        sted(21, "Ravnsby"),
        sted(22, "Nordland", typ="land"),
        sted(23, "Ukendtrup", niveau=3),
    ]


def skriv(mappe: Path, rækker, alle=ALLE, maerke=True, navn="match-godkendt.jsonl", **maerke_ret) -> Path:
    mappe.mkdir(parents=True, exist_ok=True)
    p = mappe / navn
    tekst = "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rækker)
    p.write_text(tekst, encoding="utf-8")
    sha = hashlib.sha256(tekst.encode("utf-8")).hexdigest()
    (mappe / (navn + ".sha256")).write_text(f"{sha}  {navn}\n", encoding="utf-8")
    if maerke:
        m = {"godkendt": True, "stop": False, "input_sha256": "a" * 64, "html_sha256": "b" * 64,
             "svar_sha256": "c" * 64, "output_sha256": sha, "afvist_identitet": {}, "antal": {}}
        m.update(maerke_ret)
        (mappe / (navn + ".godkendt.json")).write_text(json.dumps(m), encoding="utf-8")
    if alle is not None:
        (mappe / "alle_steder.json").write_text(json.dumps(alle, ensure_ascii=False), encoding="utf-8")
    return p


def generer(tmp_path, rækker, ud="blok.sql", **kw):
    p = skriv(tmp_path / "in", rækker, **kw)
    ud_sti = tmp_path / "ud" / ud
    sha = runbook.generer(p, ud_sti)
    return ud_sti.read_text(encoding="utf-8"), sha, ud_sti


KLYNGE = re.compile(r"^-- KLYNGE (\d+)/(\d+) (gods|sted) steder=(\S+) godser=(\S*) parent=(\S+)$", re.M)


def klynger(sql: str) -> list[dict]:
    ud = []
    for m in KLYNGE.finditer(sql):
        ud.append({"nr": int(m[1]), "af": int(m[2]), "art": m[3], "steder": m[4],
                   "godser": [int(x) for x in m[5].split(",") if x], "parent": m[6]})
    return ud


def blok(sql: str, nr: int) -> str:
    """Teksten fra klynge-mærket nr til næste mærke (eller slutkontrollen)."""
    start = sql.index(f"-- KLYNGE {nr}/")
    slut = sql.find("-- KLYNGE ", start + 5)
    if slut < 0:
        slut = sql.index("-- SLUTKONTROL", start)
    return sql[start:slut]


# --- briefens tilfælde ----------------------------------------------------------------------------------------------

def test_klynge_med_to_godser_og_nyt_sted_giver_en_blok(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    k = [x for x in klynger(sql) if 11 in x["godser"] or 12 in x["godser"]]
    assert len(k) == 1
    assert k[0]["godser"] == [11, 12] and k[0]["steder"] == "ny" and k[0]["art"] == "gods"
    b = blok(sql, k[0]["nr"])
    assert b.count("DO $kortspor2$") == 1
    assert b.count("private.opret_godssted(") == 1
    assert "ARRAY[11,12]::bigint[]" in b
    assert b.count("public.begin_change_set(") == 1


def test_oevrigt_sted_giver_en_blok(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    k = [x for x in klynger(sql) if x["steder"] == "21"]
    assert len(k) == 1 and k[0]["art"] == "sted" and k[0]["godser"] == []
    b = blok(sql, k[0]["nr"])
    assert b.count("DO $kortspor2$") == 1 and b.count("private.saet_stedkoordinat(") == 1
    assert "'kort-spor2: sted 21'" in b


def test_ingen_raekke_i_to_blokke(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    ks = klynger(sql)
    assert [k["nr"] for k in ks] == list(range(1, len(ks) + 1)) and all(k["af"] == len(ks) for k in ks)
    godser = [g for k in ks for g in k["godser"]]
    steder = [k["steder"] for k in ks if k["steder"] != "ny"]
    assert len(godser) == len(set(godser)) and sorted(godser) == [11, 12, 13, 14]
    assert len(steder) == len(set(steder)) and sorted(steder) == ["21", "22", "3"]
    # niveau 3 (sted 23) skrives ikke; antal DO-blokke = antal klynger + de faste kontrolblokke.
    assert "23" not in steder
    assert sql.count("public.begin_change_set(") == len(ks)


def test_sha256_er_deterministisk(tmp_path):
    p = skriv(tmp_path / "in", standard())
    a, b = tmp_path / "a" / "x.sql", tmp_path / "b" / "y.sql"
    sha_a, sha_b = runbook.generer(p, a), runbook.generer(p, b)
    assert sha_a == sha_b == hashlib.sha256(a.read_bytes()).hexdigest() == hashlib.sha256(b.read_bytes()).hexdigest()
    assert a.read_bytes() == b.read_bytes()
    andre = standard()
    andre[4]["lat"] = 55.5
    sha_c = runbook.generer(skriv(tmp_path / "in2", andre), tmp_path / "c" / "z.sql")
    assert sha_c != sha_a


def test_ingen_personnavne_i_output(tmp_path):
    rækker = standard()
    for r in rækker:
        r["kandidater"] = r["kandidater"] + [{"qid": "Q2109999", "label": PERSON, "type": "by", "lat": 55.0,
                                              "lon": 10.0, "km": 1.0, "kerne": True}]
        r["personer"] = [PERSON]
        r["foer"]["noter"] = PERSON
    sql, _, _ = generer(tmp_path, rækker)
    assert PERSON not in sql
    assert "Personsdatter" not in sql and "Q2109999" not in sql


# --- godkendelsen (Task 6's mærke) ----------------------------------------------------------------------------------

def test_afviser_input_uden_godkendelsesmaerke(tmp_path):
    p = skriv(tmp_path / "in", standard(), maerke=False)
    with pytest.raises(SystemExit, match="godkendt"):
        runbook.generer(p, tmp_path / "ud" / "x.sql")
    assert not (tmp_path / "ud" / "x.sql").exists()


@pytest.mark.parametrize("ret", [{"output_sha256": "d" * 64}, {"stop": True}, {"godkendt": False}])
def test_afviser_maerke_der_ikke_passer(tmp_path, ret):
    p = skriv(tmp_path / "in", standard(), **ret)
    with pytest.raises(SystemExit):
        runbook.generer(p, tmp_path / "ud" / "x.sql")
    assert not (tmp_path / "ud" / "x.sql").exists()


def test_afviser_ufrosset_input(tmp_path):
    p = skriv(tmp_path / "in", standard())
    p.write_text(p.read_text(encoding="utf-8") + "\n", encoding="utf-8")  # ændret efter frysning
    with pytest.raises(SystemExit):
        runbook.generer(p, tmp_path / "ud" / "x.sql")


def test_hovedet_baerer_shaerne(tmp_path):
    sql, sha, ud = generer(tmp_path, standard())
    p = tmp_path / "in" / "match-godkendt.jsonl"
    input_sha = hashlib.sha256(p.read_bytes()).hexdigest()
    maerke_sha = hashlib.sha256((tmp_path / "in" / "match-godkendt.jsonl.godkendt.json").read_bytes()).hexdigest()
    alle_sha = hashlib.sha256((tmp_path / "in" / "alle_steder.json").read_bytes()).hexdigest()
    hoved = sql[:sql.index("DO $kortspor2$")]  # fix-runde 1: filen har ingen BEGIN
    for s in (input_sha, "a" * 64, "b" * 64, "c" * 64, maerke_sha, alle_sha):
        assert s in hoved
    assert sha not in sql  # filen kan ikke bære sin egen sha


# --- gruppekonsistens (krav 2) --------------------------------------------------------------------------------------

@pytest.mark.parametrize("felt,vaerdi", [("qid", "Q2100777"), ("lat", 57.0), ("lon", 8.0), ("type", "region"),
                                         ("sikkerhed", "omtrentlig")])
def test_uenig_gruppe_afvises(tmp_path, felt, vaerdi):
    rækker = standard()
    rækker[1][felt] = vaerdi
    if felt == "type":
        rækker[1]["lat"] = rækker[1]["lon"] = rækker[1]["sikkerhed"] = None
    with pytest.raises(SystemExit, match="uenige"):
        generer(tmp_path, rækker)


@pytest.mark.parametrize("felt,vaerdi", [("genbrug_place_id", 3), ("parent_id", 2)])
def test_uenig_godshandling_afvises(tmp_path, felt, vaerdi):
    rækker = standard()
    rækker[1]["godshandling"][felt] = vaerdi
    with pytest.raises(SystemExit, match="uenige"):
        generer(tmp_path, rækker)


def test_gruppemedlem_uden_egen_raekke_afvises(tmp_path):
    rækker = standard()
    del rækker[1]
    with pytest.raises(SystemExit, match="12"):
        generer(tmp_path, rækker)


def test_samme_qid_i_to_godshandlinger_afvises(tmp_path):
    rækker = standard()
    rækker[2]["qid"] = "Q2100500"
    with pytest.raises(SystemExit, match="Q2100500"):
        generer(tmp_path, rækker)


def test_samme_genbrugssted_i_to_godshandlinger_afvises(tmp_path):
    rækker = standard()
    rækker[3]["godshandling"]["genbrug_place_id"] = 3
    with pytest.raises(SystemExit, match="sted 3"):
        generer(tmp_path, rækker)


def test_godssted_skal_vaere_gods_eller_region(tmp_path):
    rækker = standard()
    rækker[2]["type"] = "by"
    with pytest.raises(SystemExit, match="gods eller region"):
        generer(tmp_path, rækker)


# --- parent_id (krav 3) ---------------------------------------------------------------------------------------------

def test_parent_fra_filen_bruges_naar_den_er_sat(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    k = next(x for x in klynger(sql) if x["godser"] == [11, 12])
    assert k["parent"] == "fil:1"


def ryddet(*rækker):
    """Markerer, som flet.py gør, at godshandlingens genbrug er ryddet (Task 7 må da genberegne forælderen)."""
    for r in rækker:
        r["godshandling"]["genbrug_ryddet"] = True


def test_parent_genberegnes_fra_sted_id_naar_genbrug_er_ryddet_og_parent_mangler(tmp_path):
    rækker = standard()
    ryddet(rækker[3])
    sql, _, _ = generer(tmp_path, rækker)
    k = next(x for x in klynger(sql) if x["godser"] == [14])
    assert k["parent"] == "sted:2"
    b = blok(sql, k["nr"])
    assert "'Lindeby'" in b  # stedets navn som forudsætning under lås
    assert "Reglen" in sql  # reglen står i filen


def test_parent_null_fra_matcheren_forbliver_null_uden_markering(tmp_path):
    rækker = standard()  # gods 14: parent_id None, sted_id 2, ingen genbrug_ryddet
    assert "genbrug_ryddet" not in rækker[3]["godshandling"]
    sql, _, _ = generer(tmp_path, rækker)
    assert next(x for x in klynger(sql) if x["godser"] == [14])["parent"] == "ingen"
    rækker = standard() + [gods(15, "Bøgely", [15], qid="Q2100502", lat=56.7, lon=9.7, sted_id=4)]
    sql, _, _ = generer(tmp_path / "b", rækker)  # også når navnene ville give »foraelder«
    assert next(x for x in klynger(sql) if x["godser"] == [15])["parent"] == "ingen"


def test_parent_er_stedets_foraelder_naar_stedet_har_godsstedets_navn(tmp_path):
    rækker = standard() + [gods(15, "Bøgely", [15], qid="Q2100502", lat=56.7, lon=9.7, sted_id=4)]
    ryddet(rækker[-1])
    sql, _, _ = generer(tmp_path, rækker)
    k = next(x for x in klynger(sql) if x["godser"] == [15])
    assert k["parent"] == "foraelder:4"
    assert "'Bøgely'" in blok(sql, k["nr"])


def test_parent_er_ingen_ved_forskellige_sted_ider_i_gruppen(tmp_path):
    rækker = standard()
    rækker[0]["godshandling"]["parent_id"] = rækker[1]["godshandling"]["parent_id"] = None
    rækker[1]["foer"]["sted_id"] = 2
    ryddet(rækker[0], rækker[1])
    sql, _, _ = generer(tmp_path, rækker)
    k = next(x for x in klynger(sql) if x["godser"] == [11, 12])
    assert k["parent"] == "ingen"


def test_parent_sted_uden_foertilstand_afvises(tmp_path):
    rækker = standard()
    rækker[3]["foer"]["sted_id"] = 99
    ryddet(rækker[3])
    with pytest.raises(SystemExit, match="99"):
        generer(tmp_path, rækker)


# --- genbrug og førtilstand (krav 6) -------------------------------------------------------------------------------

def test_genbrugt_sted_uden_egen_linje_faar_foertilstand_fra_alle_steder(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    k = next(x for x in klynger(sql) if x["godser"] == [13])
    assert k["steder"] == "3"
    b = blok(sql, k["nr"])
    assert "'Tornekær'" in b and "private.opret_godssted(ARRAY[13]::bigint[]" in b
    assert b.count("private.saet_stedkoordinat(") == 1


def test_genbrugt_sted_uden_foertilstand_afvises(tmp_path):
    alle = [s for s in ALLE if s["id"] != 3]
    with pytest.raises(SystemExit, match="sted 3"):
        generer(tmp_path, standard(), alle=alle)


def test_genbrugt_sted_med_egen_linje_bruger_linjens_foertilstand(tmp_path):
    rækker = standard()
    linje = sted(3, "Tornekær", qid="Q2100501", lat=56.6, lon=9.6, typ="gods", foer={"parent_id": 1})
    rækker.append(linje)
    sql, _, _ = generer(tmp_path, rækker)
    ks = klynger(sql)
    assert [k["steder"] for k in ks].count("3") == 1  # stedet skrives kun i godsets klynge
    assert next(k for k in ks if k["steder"] == "3")["art"] == "gods"


def test_genbrugt_sted_uenig_med_egen_linje_afvises(tmp_path):
    rækker = standard()
    rækker.append(sted(3, "Tornekær", qid="Q2100999", lat=56.6, lon=9.6, typ="by", foer={"parent_id": 1}))
    with pytest.raises(SystemExit, match="sted 3"):
        generer(tmp_path, rækker)


# --- hvad der skrives (krav 7) --------------------------------------------------------------------------------------

def test_land_faar_type_men_ingen_koordinat(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    b = blok(sql, next(x for x in klynger(sql) if x["steder"] == "22")["nr"])
    assert re.search(r"private\.saet_stedkoordinat\(22, NULL::double precision, NULL::double precision, 'wikidata', "
                     r"'Q2100022', NULL::text, 'land'\)", b)


def test_umatchet_gods_faar_godssted_uden_koordinat(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    b = blok(sql, next(x for x in klynger(sql) if x["godser"] == [14])["nr"])
    assert "private.opret_godssted(ARRAY[14]::bigint[], 'Ukendtgård', NULL, 'gods'" in b
    assert "private.saet_stedkoordinat(" not in b


def test_nyt_godssted_hedder_godsets_navn_uden_tilfoejelser(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    b = blok(sql, next(x for x in klynger(sql) if x["godser"] == [11, 12])["nr"])
    assert "private.opret_godssted(ARRAY[11,12]::bigint[], 'Lindholm', NULL, 'gods'" in b


def test_omraademajorat_faar_region_uden_koordinat(tmp_path):
    rækker = standard() + [gods(16, "Grevskabet Nørrevig", [16], qid="Q2100503", lat=None, lon=None,
                                sikkerhed=None, typ="region", slags="grevskab")]
    sql, _, _ = generer(tmp_path, rækker)
    b = blok(sql, next(x for x in klynger(sql) if x["godser"] == [16])["nr"])
    assert "'region'" in b
    assert re.search(r"private\.saet_stedkoordinat\(v_sted, NULL::double precision, NULL::double precision, "
                     r"'wikidata', 'Q2100503', NULL::text, 'region'\)", b)


def test_land_med_eksisterende_koordinat_afvises(tmp_path):
    rækker = standard()
    rækker[5]["foer"]["lat"], rækker[5]["foer"]["lon"] = 60.0, 10.0
    with pytest.raises(SystemExit, match="sted 22"):
        generer(tmp_path, rækker)


def test_region_paa_genbrugt_sted_med_koordinat_afvises(tmp_path):
    rækker = standard()
    for f, v in (("type", "region"), ("lat", None), ("lon", None), ("sikkerhed", None)):
        rækker[2][f] = v
    alle = [dict(s, lat=56.6, lon=9.6) if s["id"] == 3 else s for s in ALLE]
    with pytest.raises(SystemExit, match="sted 3"):
        generer(tmp_path, rækker, alle=alle)


def test_koordinat_uden_sikkerhed_afvises(tmp_path):
    rækker = standard()
    rækker[4]["sikkerhed"] = None
    with pytest.raises(SystemExit, match="sted 21"):
        generer(tmp_path, rækker)


# --- stier og fritekst ----------------------------------------------------------------------------------------------

def test_ud_i_repoet_afvises(tmp_path):
    p = skriv(tmp_path / "in", standard())
    with pytest.raises(SystemExit, match="repo|git"):
        runbook.generer(p, HER / "blok-test.sql")
    assert not (HER / "blok-test.sql").exists()


def test_eksisterende_ud_overskrives_aldrig(tmp_path):
    p = skriv(tmp_path / "in", standard())
    ud = tmp_path / "ud.sql"
    ud.write_text("gammel", encoding="utf-8")
    with pytest.raises(SystemExit, match="findes"):
        runbook.generer(p, ud)
    assert ud.read_text(encoding="utf-8") == "gammel"


def test_dollartag_i_et_navn_afvises(tmp_path):
    rækker = standard()
    rækker[4]["foer"]["navn"] = "Ravns$kortspor2$by"
    with pytest.raises(SystemExit, match="kortspor2"):
        generer(tmp_path, rækker)


def test_navn_med_apostrof_citeres(tmp_path):
    rækker = standard()
    rækker[4]["foer"]["navn"] = "Ravns'by"
    sql, _, _ = generer(tmp_path, rækker)
    assert "'Ravns''by'" in sql


# --- hele kæden: rigtig matcher- og flet-output (ingen håndbyggede rækker) ----------------------------------------

def test_generer_paa_matcherens_og_flets_output(tmp_path):
    """udtræk (test_match's fixtur) → match.koer → byg_ark.byg → svar (alt ok, arket sprunget over) → flet.flet →
    runbook.generer. Generatoren må ikke afvise rigtigt producent-output, og Task 5's genbrug uden sted-linje (sted 9)
    bliver en godsklynge med førtilstand fra alle_steder.json."""
    tm = _laes("kort_test_match", "test_match.py")
    ta = _laes("kort_test_ark", "test_ark.py")
    mappe = tmp_path / "run"
    mappe.mkdir()
    tm._skriv_udtraek(mappe)
    tm.wikidata.hent_alt(mappe, run=tm.FalskWikidata(), boks=tm.BOKS, trin=tm.TRIN, sov=lambda s: None)
    assert tm._koer(mappe)["fejl"] == 0
    inp = mappe / "match.jsonl"
    rækker = [json.loads(l) for l in inp.read_text(encoding="utf-8").splitlines() if l.strip()]
    ktx = ta.skriv_kontekst(mappe, rækker)
    html = tmp_path / "ud" / "ark.html"
    res = ta.byg_ark.byg(inp, ktx, html, 3)
    sv = ta.svarfil(tmp_path, html, res)
    r = ta.flet.flet(inp, sv, mappe / "match-godkendt.jsonl")
    assert r["stop"] is False and r["skrevet"] is True
    ud = tmp_path / "blok" / "blok.sql"
    sha = runbook.generer(mappe / "match-godkendt.jsonl", ud)
    sql = ud.read_text(encoding="utf-8")
    assert sha == hashlib.sha256(sql.encode("utf-8")).hexdigest()
    ks = klynger(sql)
    frisenvold = next(k for k in ks if k["godser"] == [10, 11])
    assert frisenvold["steder"] == "9" and frisenvold["parent"] == "fil:3"
    assert "'Frisenvold'" in blok(sql, frisenvold["nr"])  # førtilstand fra alle_steder.json
    ravnsholt = next(k for k in ks if k["godser"] == [12])
    assert ravnsholt["steder"] == "4"  # navnereglen: stedet skrives kun i godsklyngen
    assert [k["steder"] for k in ks].count("4") == 1
    assert any(k["art"] == "sted" and k["steder"] == "5" for k in ks)  # Kbhvn. (niveau 1)
    assert not any(k["steder"] in ("1", "2") for k in ks)  # Paris (navnefælle, 3) og smst. (4) skrives ikke
    assert "Opdigtet Person" not in sql  # arkets kontekst når aldrig datablokken


def test_navne_staar_aldrig_i_kommentarer(tmp_path):
    rækker = standard()
    rækker[4]["foer"]["navn"] = "Ravnsby\nDROP TABLE x;"
    sql, _, _ = generer(tmp_path, rækker)
    for linje in sql.splitlines():
        if linje.lstrip().startswith("--"):
            assert "Ravnsby" not in linje and "Lindholm" not in linje and "Tornekær" not in linje


# --- fix-runde 1 ----------------------------------------------------------------------------------------------------

REPO = HER.parents[1]
FORTRYD = REPO / "docs" / "runbooks" / "2026-12-03-kort-spor2-fortryd.sql"


def test_i1_genbrug_uden_koordinat_paa_sted_med_koordinat_afvises(tmp_path):
    """I1: en godshandling med QID, men uden koordinat, må ikke nulstille et genbrugt steds koordinat."""
    rækker = standard()
    for f, v in (("lat", None), ("lon", None), ("sikkerhed", None)):
        rækker[2][f] = v
    alle = [dict(s, lat=56.6, lon=9.6) if s["id"] == 3 else s for s in ALLE]
    with pytest.raises(SystemExit, match="sted 3.*koordinat"):
        generer(tmp_path, rækker, alle=alle)


def test_i1_genbrug_uden_qid_beholder_koordinaten(tmp_path):
    """Kontrol: et umatchet gods (ingen QID) på et sted med koordinat kalder ikke saet_stedkoordinat og afvises ikke."""
    rækker = standard()
    rækker[3]["godshandling"]["genbrug_place_id"] = 23
    alle = [dict(s, lat=56.0, lon=9.0) if s["id"] == 23 else s for s in ALLE]
    rækker = [r for r in rækker if not (r["art"] == "sted" and r["id"] == 23)]
    sql, _, _ = generer(tmp_path, rækker, alle=alle)
    b = blok(sql, next(x for x in klynger(sql) if x["godser"] == [14])["nr"])
    assert "private.saet_stedkoordinat(" not in b


def test_i3_foertilstand_daekker_kilde_og_sikkerhed(tmp_path):
    rækker = standard()
    rækker[4]["foer"].update({"lat": 55.9, "lon": 9.9, "koord_kilde": "redaktoer", "koord_sikkerhed": "omtrentlig"})
    sql, _, _ = generer(tmp_path, rækker)
    b = blok(sql, next(x for x in klynger(sql) if x["steder"] == "21")["nr"])
    foer = b[:b.index("står ikke som i filen")]
    assert "p.koord_kilde IS NOT DISTINCT FROM 'redaktoer'" in foer
    assert "p.koord_sikkerhed IS NOT DISTINCT FROM 'omtrentlig'" in foer


def test_i3_udtraek_foer_ddl_forventer_backfill(tmp_path):
    """Et udtræk fra før DDL'en har koordinat uden kilde; DDL'en backfiller præcis dem til 'ukendt'/'sikker'."""
    rækker = standard()
    rækker[4]["foer"].update({"lat": 55.9, "lon": 9.9})
    sql, _, _ = generer(tmp_path, rækker)
    b = blok(sql, next(x for x in klynger(sql) if x["steder"] == "21")["nr"])
    foer = b[:b.index("står ikke som i filen")]
    assert "p.koord_kilde IS NOT DISTINCT FROM 'ukendt'" in foer
    assert "p.koord_sikkerhed IS NOT DISTINCT FROM 'sikker'" in foer


def test_i3_uden_koordinat_forventes_ingen_kilde(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    b = blok(sql, next(x for x in klynger(sql) if x["steder"] == "21")["nr"])
    foer = b[:b.index("står ikke som i filen")]
    assert "p.koord_kilde IS NOT DISTINCT FROM NULL::text" in foer
    assert "p.koord_sikkerhed IS NOT DISTINCT FROM NULL::text" in foer


def test_i3_sted_linje_uden_kildefelt_afvises(tmp_path):
    rækker = standard()
    del rækker[4]["foer"]["koord_kilde"]
    with pytest.raises(SystemExit, match="koord_kilde"):
        generer(tmp_path, rækker)


def test_i2_sha_fil_skrives_ved_siden_af(tmp_path):
    _, sha, ud = generer(tmp_path, standard())
    side = ud.with_name(ud.name + ".sha256")
    assert side.read_text(encoding="utf-8") == f"{sha}  {ud.name}\n"


def test_i2_eksisterende_sha_fil_afvises_og_intet_skrives(tmp_path):
    p = skriv(tmp_path / "in", standard())
    ud = tmp_path / "ud" / "x.sql"
    ud.parent.mkdir()
    ud.with_name("x.sql.sha256").write_text("gammel", encoding="utf-8")
    with pytest.raises(SystemExit, match="findes"):
        runbook.generer(p, ud)
    assert not ud.exists() and ud.with_name("x.sql.sha256").read_text(encoding="utf-8") == "gammel"


def test_i2_hoved_peger_paa_runbooken_og_slut_bevis(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    p = tmp_path / "in" / "match-godkendt.jsonl"
    input_sha = hashlib.sha256(p.read_bytes()).hexdigest()
    maerke_sha = hashlib.sha256((tmp_path / "in" / "match-godkendt.jsonl.godkendt.json").read_bytes()).hexdigest()
    hoved = sql[:sql.index("DO $kortspor2$")]
    assert "docs/runbooks/2026-12-03-kort-spor2-datablok.md" in hoved
    assert "shasum -a 256 -c" in hoved
    bevis = sql[sql.index("KORT_SPOR2_BEVIS"):]
    for s in (input_sha, maerke_sha, "a" * 64, "b" * 64, "c" * 64):
        assert s in bevis
    assert "klynger=5" in bevis and "godsklynger=3" in bevis and "stedklynger=2" in bevis and "godser=4" in bevis
    assert "docs/runbooks/2026-12-03-kort-spor2-datablok.md" in runbook.__doc__
    assert (REPO / "docs" / "runbooks" / "2026-12-03-kort-spor2-datablok.md").is_file()


def _meta_og_transaktion(tekst: str):
    linjer = tekst.splitlines()
    assert not [l for l in linjer if l.lstrip().startswith("\\")], "psql-metakommandoer i filen"
    assert not [l for l in linjer if l.strip().upper() in ("BEGIN;", "COMMIT;", "ROLLBACK;")], "egen BEGIN/COMMIT"
    assert "KORT_SPOR2_IKKE_EN_TRANSAKTION" in tekst


def test_minor3_datablok_uden_psql_metakommandoer(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    _meta_og_transaktion(sql)


def test_minor3_fortryd_uden_psql_metakommandoer():
    _meta_og_transaktion(FORTRYD.read_text(encoding="utf-8"))


def test_i4_fortryd_har_eget_tidsloft():
    tekst = FORTRYD.read_text(encoding="utf-8")
    assert "SET LOCAL statement_timeout = '15min';" in tekst and "SET LOCAL lock_timeout = '5s';" in tekst


def test_minor5_og_7_tekst_og_standard_strings(tmp_path):
    sql, _, _ = generer(tmp_path, standard())
    assert "redigeret efter spor 2''s DDL" in sql
    assert "current_setting('standard_conforming_strings') IS DISTINCT FROM 'on'" in sql
    assert "KORT_SPOR2_STANDARD_STRINGS" in sql


# --- QID-rollen: wikidata_qid er altid identitet ----------------------------------------------------------------------

def test_laant_sted_skriver_null_qid_men_koordinat_og_beskrivelse_med_qid(tmp_path):
    laant = sted(31, "Nordlund", niveau=2, sikkerhed="omtrentlig", rolle="laant")
    ident = sted(32, "Sydlund")
    sql, _, _ = generer(tmp_path, [laant, ident])
    bl = blok(sql, next(x for x in klynger(sql) if x["steder"] == "31")["nr"])
    bi = blok(sql, next(x for x in klynger(sql) if x["steder"] == "32")["nr"])
    assert re.search(r"private\.saet_stedkoordinat\(31, 55\.031::double precision, 10\.031::double precision, 'wikidata', NULL::text, 'omtrentlig', 'by'\)", bl)
    assert "'kort-spor2: sted 31 · punkt lånt fra Q2100031'" in bl
    assert "p.wikidata_qid IS NOT DISTINCT FROM NULL::text" in bl.split("saet_stedkoordinat")[-1]   # målkontrollen
    assert re.search(r"private\.saet_stedkoordinat\(32, 55\.032::double precision, 10\.032::double precision, 'wikidata', 'Q2100032', 'sikker', 'by'\)", bi)
    assert "punkt lånt" not in bi and "'kort-spor2: sted 32'" in bi


def test_laant_godssted_skriver_null_qid_og_beskrivelsen_nævner_emnet(tmp_path):
    g = gods(41, "Nordgård", [41], niveau=2, sikkerhed="omtrentlig", qid="Q2100541", rolle="laant")
    sql, _, _ = generer(tmp_path, [g])
    b = blok(sql, klynger(sql)[0]["nr"])
    assert re.search(r"private\.saet_stedkoordinat\(v_sted, 56\.5::double precision, 9\.5::double precision, 'wikidata', NULL::text, 'omtrentlig', 'gods'\)", b)
    assert "'kort-spor2: gods 41 · punkt lånt fra Q2100541'" in b


def test_fund1_unikt_qid_gaelder_identitet_uanset_niveau_men_ikke_lante(tmp_path):
    def to(rolle, niveau=2):
        return [gods(61, "Nordgård", [61], niveau=niveau, sikkerhed="omtrentlig", qid="Q2100600", rolle=rolle),
                gods(62, "Sydgård", [62], niveau=niveau, sikkerhed="omtrentlig", qid="Q2100600", rolle=rolle)]
    sql, _, _ = generer(tmp_path, to("laant"))
    assert len(klynger(sql)) == 2
    with pytest.raises(SystemExit, match="står på to godshandlinger"):
        generer(tmp_path / "i", to("identitet"))           # identitet på niveau 2 (R3/søgefund) er stadig en identitet
    with pytest.raises(SystemExit, match="står på to godshandlinger"):
        generer(tmp_path / "j", to("identitet", niveau=1))


def test_identitets_godssted_skriver_qid(tmp_path):
    sql, _, _ = generer(tmp_path, [gods(42, "Sydgård", [42], qid="Q2100542")])
    b = blok(sql, klynger(sql)[0]["nr"])
    assert "'wikidata', 'Q2100542', 'sikker', 'gods')" in b and "punkt lånt" not in b


@pytest.mark.parametrize("raekke_", [lambda: sted(51, "Uden Rolle"), lambda: gods(52, "Uden Rolle", [52])])
def test_raekke_uden_qid_rolle_afvises(tmp_path, raekke_):
    r = raekke_()
    del r["qid_rolle"]
    with pytest.raises(SystemExit, match="qid_rolle"):
        generer(tmp_path, [r])


def test_ugyldig_qid_rolle_og_rolle_paa_niveau_3_afvises(tmp_path):
    r = sted(53, "Underlig")
    r["qid_rolle"] = "maaske"
    with pytest.raises(SystemExit, match="qid_rolle"):
        generer(tmp_path, [r])
    r = sted(54, "Ukendt", niveau=3)
    r["qid_rolle"] = "identitet"
    with pytest.raises(SystemExit, match="qid_rolle"):
        generer(tmp_path / "x", [r])

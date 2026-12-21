"""Tests for kort spor 2's stikprøve og valgark (byg_ark.py, flet.py).

Ingen database, intet netværk. Alle stednavne, QID'er (Q2000xx) og personer er opdigtede; ingen virkelige personer.
Filerne ligger i pytest's tmp_path (uden for repoet).
"""
from __future__ import annotations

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


byg_ark = _laes("kort_byg_ark", "byg_ark.py")
flet = _laes("kort_flet", "flet.py")


def kand(qid, label, typ="by", lat=55.0, lon=10.0, kerne=True, km=0.0):
    return {"qid": qid, "label": label, "type": typ, "lat": lat, "lon": lon, "km": km, "kerne": kerne}


def raekke(art, id_, niveau, sikkerhed=None, kerne=True, qid="auto", lat="auto", typ="by", kandidater="auto", n_gods=None,
          sted_id=None, parent_id=None):
    punkt = niveau in (1, 2)
    if qid == "auto":
        qid = f"Q{2000000 + id_}" if punkt else None
    if lat == "auto":
        lat = 55.0 + id_ / 1000 if punkt else None
    if kandidater == "auto":
        kandidater = [kand(qid, f"Fund {id_}", typ, lat, 10.0 + id_ / 1000, kerne, 0.0)] if punkt else []
    gh = {"estate_ids": [id_], "genbrug_place_id": None, "parent_id": parent_id} if art == "gods" else None
    foer = ({"navn": f"Gods {id_}", "slags": None, "sted_id": sted_id, "godssted_id": None} if art == "gods" else
            {"navn": f"Sted {id_}", "lat": None, "lon": None, "type": None, "parent_id": parent_id,
             "koord_kilde": None, "koord_sikkerhed": None, "wikidata_qid": None})
    return {"art": art, "id": id_, "navn": f"{'Gods' if art == 'gods' else 'Sted'} {id_}", "niveau": niveau,
            "sikkerhed": sikkerhed, "qid": qid, "qid_rolle": "identitet" if qid else None, "lat": lat,
            "lon": 10.0 + id_ / 1000 if punkt else None,
            "type": typ if punkt else None, "godshandling": gh, "foer": foer, "kandidater": kandidater}


def tre(id_, n_kand=2, art="sted", sted_id=None):
    ks = [kand(f"Q{3000000 + id_ * 10 + i}", f"Kandidat {id_}-{i}", "by", 55.1 + i / 100, 10.1, i % 2 == 0, 3.5 * i)
          for i in range(n_kand)]
    return raekke(art, id_, 3, kandidater=ks, sted_id=sted_id)


def bygg_data(antal=(14, 10, 8, 8), tre_n=50):
    """Rækker: sikre steder 1.., sikre godser 101.., omtrentlige 201.., uden for kernen 301.., niveau 3 fra 401.."""
    r = []
    r += [raekke("sted", 1 + i, 1, "sikker") for i in range(antal[0])]
    r += [raekke("gods", 101 + i, 1, "sikker", typ="gods", sted_id=1) for i in range(antal[1])]
    r += [raekke("sted", 201 + i, 2, "omtrentlig", kerne=True) for i in range(antal[2])]
    r += [raekke("sted", 301 + i, 2, "omtrentlig", kerne=False) for i in range(antal[3])]
    r += [tre(401 + i) for i in range(tre_n)]
    r += [raekke("sted", 500, 4), tre(501, n_kand=0), raekke("sted", 502, 1, qid=None, lat=None, typ="land", kandidater=[])]
    r[-1]["sikkerhed"] = None
    return r


def skriv_input(mappe: Path, rækker, navn="match.jsonl", frosset=True) -> Path:
    mappe.mkdir(parents=True, exist_ok=True)
    p = mappe / navn
    tekst = "".join(json.dumps(x, ensure_ascii=False) + "\n" for x in rækker)
    p.write_text(tekst, encoding="utf-8")
    if frosset:
        import hashlib
        (mappe / (navn + ".sha256")).write_text(f"{hashlib.sha256(tekst.encode()).hexdigest()}  {navn}\n")
    return p


def skriv_kontekst(mappe: Path, rækker, gate=byg_ark.GATE) -> Path:
    steder = {}
    for r in rækker:
        if r["art"] == "sted":
            n = 1000 - r["id"] if r["id"] >= 400 else 3
            steder[str(r["id"])] = {"n": n, "fakta": [{"person": "Opdigtet Person", "faktum": "fødsel", "aar": 1650},
                                                        {"person": None, "faktum": "vielse", "aar": None}]}
    p = mappe / "kontekst.json"
    p.write_text(json.dumps({"version": 1, "gate": gate, "n_fakta_max": 8, "steder": steder}), encoding="utf-8")
    return p


@pytest.fixture
def miljo(tmp_path):
    rækker = bygg_data()
    inp = skriv_input(tmp_path / "ind", rækker)
    ktx = skriv_kontekst(tmp_path / "ind", rækker)
    return tmp_path, rækker, inp, ktx


def bygge(miljo, frø=7):
    tmp, _, inp, ktx = miljo
    html = tmp / "ud" / "ark.html"
    return byg_ark.byg(inp, ktx, html, frø), html


def svarfil(tmp, html, res, valg=None, ark=None, **extra):
    """Svarfil for alle kort; `valg` overstyrer stikprøvekort ('art:id' → valg), `ark` arkkort ('art:id' → dict)."""
    data, sha, _ = byg_ark.laes_side(html)
    s = []
    for k in data["kort"]:
        nøgle = f"{k['art']}:{k['id']}"
        if k["kort"] == "stikproeve":
            s.append({"kort": "stikproeve", "art": k["art"], "id": k["id"], "valg": (valg or {}).get(nøgle, "ok"),
                      "qid": None, "praecision": None})
        else:
            a = (ark or {}).get(nøgle, {"valg": "spring"})
            s.append({"kort": "ark", "art": k["art"], "id": k["id"], "qid": None, "praecision": None, **a})
    d = {"ark": "kort-spor2-stikproeve-og-valg", "html_sha256": sha, "input_sha256": res["input_sha256"],
         "html_fil": html.name, "svar": s}
    d.update(extra)
    p = tmp / "ud" / "svar.json"
    p.write_text(json.dumps(d), encoding="utf-8")
    return p


# --- byg_ark ------------------------------------------------------------------------------------------------------

def test_lagstoerrelser_er_praecis_10_8_6_6(miljo):
    res, html = bygge(miljo)
    assert res["antal"] == {"sikre_steder": 10, "sikre_godser": 8, "omtrentlige": 6, "uden_for_kernen": 6}
    assert res["mangler_lag"] == {}
    data, _, _ = byg_ark.laes_side(html)
    lag = [k["lag"] for k in data["kort"] if k["kort"] == "stikproeve"]
    assert lag.count("sikre_steder") == 10 and lag.count("sikre_godser") == 8
    assert lag.count("omtrentlige") == 6 and lag.count("uden_for_kernen") == 6


def test_lagene_udtages_efter_kerneflag_og_niveau(miljo):
    res, _ = bygge(miljo)
    assert all(1 <= int(x.split(":")[1]) <= 14 for x in res["stikproeve"]["sikre_steder"])
    assert all(x.startswith("gods:") for x in res["stikproeve"]["sikre_godser"])
    assert all(201 <= int(x.split(":")[1]) < 300 for x in res["stikproeve"]["omtrentlige"])
    assert all(301 <= int(x.split(":")[1]) < 400 for x in res["stikproeve"]["uden_for_kernen"])


def test_froe_er_deterministisk_og_styrer_udtrækket(miljo):
    a, _ = bygge(miljo, 1)
    b, _ = bygge(miljo, 1)
    c, _ = bygge(miljo, 2)
    assert a["stikproeve"] == b["stikproeve"] and a["sha256"] == b["sha256"]
    assert a["stikproeve"] != c["stikproeve"]


def test_faerre_end_kvoten_tager_alle_og_melder_det(tmp_path):
    rækker = bygg_data(antal=(4, 10, 8, 2))
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "o" / "a.html", 1)
    assert res["antal"]["sikre_steder"] == 4 and res["antal"]["uden_for_kernen"] == 2
    assert res["mangler_lag"] == {"sikre_steder": {"fandtes": 4, "kvote": 10},
                                  "uden_for_kernen": {"fandtes": 2, "kvote": 6}}
    assert res["antal"]["sikre_godser"] == 8  # intet lånt fra andre lag


def _med_navneregel(tmp_path, ids, frø=1):
    """Bygger med de givne sikre steder markeret som navneregel-rækker (match-grunde.jsonl)."""
    rækker = bygg_data(antal=(60, 10, 8, 8))
    inp = skriv_input(tmp_path / "i", rækker)
    linjer = [{"art": "sted", "id": i, "grund": "navneregel: følger godset (opdigtet)"} for i in ids]
    linjer.append({"art": "sted", "id": 59, "grund": "sikker: unik kerne-kandidat"})
    (tmp_path / "i" / "match-grunde.jsonl").write_text(
        "".join(json.dumps(g, ensure_ascii=False) + "\n" for g in linjer), encoding="utf-8")
    return byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "o" / "a.html", frø)


def test_navneregel_faar_mindst_tre_pladser_blandt_de_sikre_steder(tmp_path):
    ids = [4, 17, 29, 33, 41, 50]  # 6 af 60 sikre steder: tilfældigt ville stikprøven ofte ramme 0-1
    for frø in (1, 2, 3, 4, 5):
        res = _med_navneregel(tmp_path / str(frø), ids, frø)
        valgte = {int(x.split(":")[1]) for x in res["stikproeve"]["sikre_steder"]}
        assert len(valgte & set(ids)) >= 3
        assert res["antal"]["sikre_steder"] == 10 and len(res["stikproeve"]["sikre_steder"]) == 10
        assert res["navneregel_daekning"] == {"fandtes": 6, "reserveret": 3, "kvote": 3}
    a = _med_navneregel(tmp_path / "a", ids, 9)
    b = _med_navneregel(tmp_path / "b", ids, 9)
    assert a["stikproeve"] == b["stikproeve"] and a["sha256"] == b["sha256"]


def test_en_navneregelraekke_tages_med_og_underskuddet_meldes(tmp_path):
    res = _med_navneregel(tmp_path, [22])
    assert 22 in {int(x.split(":")[1]) for x in res["stikproeve"]["sikre_steder"]}
    assert res["antal"]["sikre_steder"] == 10
    assert res["navneregel_daekning"] == {"fandtes": 1, "reserveret": 1, "kvote": 3}


def test_uden_navneregelraekker_fyldes_laget_tilfaeldigt_og_meldes_nul(miljo):
    res, _ = bygge(miljo)
    assert res["antal"]["sikre_steder"] == 10
    assert res["navneregel_daekning"] == {"fandtes": 0, "reserveret": 0, "kvote": 3}


def test_arket_er_hoejst_40_og_sorteret_efter_offentlige_fakta(miljo):
    res, html = bygge(miljo)
    data, _, _ = byg_ark.laes_side(html)
    ark = [k for k in data["kort"] if k["kort"] == "ark"]
    assert len(ark) == 40 == res["ark_antal"]
    ns = [k["n"] for k in ark]
    assert ns == sorted(ns, reverse=True)
    assert all(k["niveau"] == 3 and k["kandidater"] for k in ark)
    assert 501 not in [k["id"] for k in ark] and 500 not in [k["id"] for k in ark]  # uden kandidater / niveau 4


def test_gods_der_deler_gruppe_taeller_een_gang_i_stikproeven(tmp_path):
    rækker = bygg_data(antal=(10, 0, 6, 6))
    for i in (101, 102, 103):
        g = raekke("gods", i, 1, "sikker", typ="gods", qid="Q2999999")
        g["godshandling"]["estate_ids"] = [101, 102, 103]
        rækker.append(g)
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "o" / "a.html", 1)
    assert res["antal"]["sikre_godser"] == 1


def test_html_har_ingen_ekstern_ressource_og_ingen_forvalg(miljo):
    _, html = bygge(miljo)
    t = html.read_text(encoding="utf-8")
    assert not re.search(r"<script[^>]*\ssrc\s*=", t, re.I)
    assert not re.search(r"<link\b", t, re.I)
    assert "@import" not in t and not re.search(r"url\(\s*['\"]?https?:", t)
    assert not re.search(r"<(?:iframe|img|source|embed)\b[^>]*\b(?:src|href)=", t, re.I)
    data, _, _ = byg_ark.laes_side(html)
    assert all(k["kort"] in ("stikproeve", "ark") for k in data["kort"])
    assert not any(k in ("valgt_svar", "forvalg", "svar") for kort in data["kort"] for k in kort)
    for tegn in ("localStorage", "keydown", "Blob", "navigator.clipboard", "ark-sha256", "input_sha256"):
        assert tegn in t
    assert "https://www.wikidata.org/wiki/" in t and "https://www.openstreetmap.org/" in t


def test_html_viser_kontekst_og_kandidater_til_arket(miljo):
    _, html = bygge(miljo)
    data, _, _ = byg_ark.laes_side(html)
    ark = next(k for k in data["kort"] if k["kort"] == "ark")
    assert ark["fakta"] and ark["kandidater"][0]["qid"].startswith("Q")
    assert "afstand_foraelder" in ark["kandidater"][0]
    assert {"stikproeve", "ark"} == {k["kort"] for k in data["kort"]}


def test_afstand_til_overordnet_og_navne(tmp_path):
    rækker = bygg_data()
    rækker.append(raekke("sted", 900, 1, "sikker", qid="Q2900000", lat=55.0))
    barn = tre(400)
    barn["foer"]["parent_id"] = 900
    rækker.append(barn)
    inp = skriv_input(tmp_path / "i", rækker)
    ktx = skriv_kontekst(tmp_path / "i", rækker)
    byg_ark.byg(inp, ktx, tmp_path / "o" / "a.html", 3)
    data, _, _ = byg_ark.laes_side(tmp_path / "o" / "a.html")
    k = next(k for k in data["kort"] if k["id"] == 400)
    assert k["foraelder"]["navn"] == "Sted 900"
    assert all(c["afstand_foraelder"] is not None for c in k["kandidater"])


def test_byg_afviser_ufrosset_input_og_kontekst_uden_gate_og_repo_sti(tmp_path):
    rækker = bygg_data()
    inp = skriv_input(tmp_path / "i", rækker, frosset=False)
    ktx = skriv_kontekst(tmp_path / "i", rækker)
    with pytest.raises(SystemExit, match="ikke frosset"):
        byg_ark.byg(inp, ktx, tmp_path / "o" / "a.html", 1)
    inp = skriv_input(tmp_path / "i2", rækker)
    uden = skriv_kontekst(tmp_path / "i2", rækker, gate="ingen")
    with pytest.raises(SystemExit, match="gate"):
        byg_ark.byg(inp, uden, tmp_path / "o" / "a.html", 1)
    ktx2 = skriv_kontekst(tmp_path / "i2", rækker)
    with pytest.raises(SystemExit, match="i repoet"):
        byg_ark.byg(inp, ktx2, HER / "forbudt.html", 1)
    assert not (HER / "forbudt.html").exists()


def test_input_med_fejlraekke_afvises(tmp_path):
    rækker = bygg_data()
    rækker[0]["niveau"] = "fejl"
    inp = skriv_input(tmp_path / "i", rækker)
    with pytest.raises(SystemExit, match="fejl"):
        byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "o" / "a.html", 1)


def test_html_sha_er_genberegnelig(miljo):
    res, html = bygge(miljo)
    _, angivet, genberegnet = byg_ark.laes_side(html)
    assert angivet == genberegnet == res["sha256"]


# --- flet: stopregel ---------------------------------------------------------------------------------------------

def kor(miljo, valg=None, ark=None, ud="ud.jsonl", **extra):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, valg, ark, **extra)
    return res, html, flet.flet(inp, sv, tmp / "ud" / ud)


def lagkort(res, lag, i=0):
    return res["stikproeve"][lag][i]


def test_alt_ok_skriver_uaendret_fil(miljo):
    tmp, rækker, inp, _ = miljo
    _, _, r = kor(miljo)
    assert r["stop"] is False and r["skrevet"] is True
    ud = [json.loads(l) for l in (tmp / "ud" / "ud.jsonl").read_text(encoding="utf-8").splitlines()]
    assert ud == rækker
    import hashlib
    assert r["sha256"] == hashlib.sha256((tmp / "ud" / "ud.jsonl").read_bytes()).hexdigest()
    assert r["afvist_identitet"] == {"sikre_steder": 0, "sikre_godser": 0, "omtrentlige": 0, "uden_for_kernen": 0}


def test_en_identitetsfejl_blandt_sikre_steder_stopper_og_skriver_intet(miljo):
    tmp = miljo[0]
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, {lagkort(res, "sikre_steder"): "forkert_identitet"})
    r = flet.flet(miljo[2], sv, tmp / "ud" / "x.jsonl")
    assert r["stop"] is True and "sikre_steder" in r["grund"]
    assert r["afvist_identitet"]["sikre_steder"] == 1
    assert r["skrevet"] is False and not (tmp / "ud" / "x.jsonl").exists()
    assert not (tmp / "ud" / "x.jsonl.sha256").exists()


def test_tilsidesat_stop_gaelder_kun_de_navngivne_afviste_kort(miljo):
    tmp = miljo[0]
    res, html = bygge(miljo)
    kort = lagkort(res, "sikre_steder")
    sv = svarfil(tmp, html, res, {kort: "forkert_identitet"})
    # uden begrundelse, med et forkert kort, eller med et ekstra kort: afvist (fail closed), intet skrevet
    for tils in [("", [kort]), ("PE", ["sted:999999"]), ("PE", [kort, "sted:999999"])]:
        with pytest.raises(SystemExit):
            flet.flet(miljo[2], sv, tmp / "ud" / "t.jsonl", None, tils)
        assert not (tmp / "ud" / "t.jsonl").exists()
    r = flet.flet(miljo[2], sv, tmp / "ud" / "t.jsonl", None, ("PE 4/12: smal regel, kendt rest", [kort]))
    assert r["stop"] is False and r["skrevet"] is True and r["stop_tilsidesat"]["kort"] == [kort]
    m = json.loads((tmp / "ud" / "t.jsonl.godkendt.json").read_text(encoding="utf-8"))
    assert m["stop"] is False and m["stop_tilsidesat"]["begrundelse"].startswith("PE 4/12")
    ud = {(x["art"], x["id"]): x for x in map(json.loads, (tmp / "ud" / "t.jsonl").read_text(encoding="utf-8").splitlines())}
    art, rid = kort.split(":")
    assert ud[(art, int(rid))]["niveau"] == 3                    # det afviste kort skrives stadig ikke


def test_en_identitetsfejl_blandt_sikre_godser_stopper(miljo):
    tmp = miljo[0]
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, {lagkort(res, "sikre_godser"): "forkert_identitet"})
    r = flet.flet(miljo[2], sv, tmp / "ud" / "x.jsonl")
    assert r["stop"] is True and r["afvist_identitet"]["sikre_godser"] == 1


def test_en_fejl_i_omtrentlige_stopper_ikke(miljo):
    tmp, rækker, inp, _ = miljo
    res, html = bygge(miljo)
    nøgle = lagkort(res, "omtrentlige")
    sv = svarfil(tmp, html, res, {nøgle: "forkert_identitet"})
    r = flet.flet(inp, sv, tmp / "ud" / "x.jsonl")
    assert r["stop"] is False and r["afvist_identitet"]["omtrentlige"] == 1
    ud = {(x["art"], x["id"]): x for x in map(json.loads, (tmp / "ud" / "x.jsonl").read_text().splitlines())}
    art, id_ = nøgle.split(":")
    x = ud[(art, int(id_))]
    assert x["niveau"] == 3 and x["qid"] is None and x["lat"] is None and x["sikkerhed"] is None and x["type"] is None


def test_to_fejl_i_omtrentlige_stopper(miljo):
    tmp = miljo[0]
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, {lagkort(res, "omtrentlige", 0): "forkert_identitet",
                                  lagkort(res, "omtrentlige", 1): "forkert_identitet"})
    r = flet.flet(miljo[2], sv, tmp / "ud" / "x.jsonl")
    assert r["stop"] is True and r["afvist_identitet"]["omtrentlige"] == 2 and not (tmp / "ud" / "x.jsonl").exists()


def test_uden_for_kernen_samme_graense_som_omtrentlige(miljo):
    tmp = miljo[0]
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, {lagkort(res, "uden_for_kernen", 0): "forkert_identitet"})
    assert flet.flet(miljo[2], sv, tmp / "ud" / "a.jsonl")["stop"] is False
    sv = svarfil(tmp, html, res, {lagkort(res, "uden_for_kernen", 0): "forkert_identitet",
                                  lagkort(res, "uden_for_kernen", 1): "forkert_identitet"})
    assert flet.flet(miljo[2], sv, tmp / "ud" / "b.jsonl")["stop"] is True


def test_for_upraecist_flytter_til_omtrentlig_og_stopper_aldrig(miljo):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    nøgle = lagkort(res, "sikre_steder")
    sv = svarfil(tmp, html, res, {nøgle: "for_upraecist"})
    r = flet.flet(inp, sv, tmp / "ud" / "x.jsonl")
    assert r["stop"] is False and r["afvist_identitet"]["sikre_steder"] == 0 and r["for_upraecist"] == 1
    ud = {(x["art"], x["id"]): x for x in map(json.loads, (tmp / "ud" / "x.jsonl").read_text().splitlines())}
    art, id_ = nøgle.split(":")
    x = ud[(art, int(id_))]
    assert x["niveau"] == 2 and x["sikkerhed"] == "omtrentlig" and x["qid"] and x["lat"] is not None


def _flet_stikproeve(tmp_path, rækker, valg, frø=5):
    """Bygger arket af `rækker`, besvarer stikprøvekortene som i `valg` ('art:id' → valg; resten ok), fletter."""
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", frø)
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, valg)
    r = flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    return {f"{x['art']}:{x['id']}": x for x in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines())}, r


def _to_med_samme_qid(niveauer):
    """Sted 1, 2 (id'er 1 og 201) med samme QID og de givne niveauer (1 = sikker, 2 = omtrentlig)."""
    a = raekke("sted", 1, niveauer[0], "sikker" if niveauer[0] == 1 else "omtrentlig")
    b = raekke("sted", 201, niveauer[1], "sikker" if niveauer[1] == 1 else "omtrentlig")
    b["qid"] = a["qid"]
    b["kandidater"][0]["qid"] = a["qid"]
    for x, n in ((a, niveauer[0]), (b, niveauer[1])):
        x["qid_rolle"] = "identitet" if n == 1 else "laant"   # niveau 2 = lånt punkt (R3/søgefund-identitet: se fund 2)
    a["navn"], b["navn"] = "Nordhof Kirke", "Nordhof"
    return a, b


def test_r1b_forkert_identitet_paa_niveau_2_rammer_kun_kortets_egen_raekke(tmp_path):
    # Runde 2 (R1b): på niveau 2 er QID'en et lånt punkt, ikke en identitet; to omtrentlige rækker med samme QID er
    # to forskellige steder, og en fejl på det ene siger intet om det andet.
    a, b = _to_med_samme_qid((2, 2))
    ud, r = _flet_stikproeve(tmp_path, [a, b], {"sted:1": "forkert_identitet"})
    assert r["stop"] is False and r["afvist_identitet"]["omtrentlige"] == 1
    assert ud["sted:1"]["niveau"] == 3 and ud["sted:201"]["niveau"] == 2 and ud["sted:201"]["qid"] == b["qid"]


def test_r1b_udfald_paa_niveau_1_spreder_til_niveau_1_og_2_med_samme_qid(tmp_path):
    a, b = _to_med_samme_qid((1, 2))
    ud, r = _flet_stikproeve(tmp_path, [a, b], {"sted:1": "for_upraecist"})
    assert r["stop"] is False
    assert (ud["sted:1"]["niveau"], ud["sted:1"]["sikkerhed"]) == (2, "omtrentlig")
    # b er lånt og allerede niveau 2; udfaldet nåede den (lånte følger navnets art, ikke kandidatens »by«), mens
    # identitetsrækken a beholder emnets type (fund 8)
    assert ud["sted:201"]["niveau"] == 2 and ud["sted:201"]["type"] is None and ud["sted:1"]["type"] == "by"


def test_r1b_udfald_paa_niveau_2_roerer_ikke_niveau_1_med_samme_qid(tmp_path):
    a, b = _to_med_samme_qid((1, 2))
    ud, _ = _flet_stikproeve(tmp_path, [a, b], {"sted:201": "for_upraecist"})
    assert ud["sted:1"] == a  # den sikre række med samme QID er uændret
    assert ud["sted:201"]["niveau"] == 2


def test_r1c_for_upraecist_giver_stedet_navnets_type_og_godset_sin_gods_type(tmp_path):
    a, b = _to_med_samme_qid((1, 2))
    g = raekke("gods", 101, 1, "sikker", typ="gods", sted_id=None)
    ud, r = _flet_stikproeve(tmp_path, [a, b, g], {"sted:1": "for_upraecist", "sted:201": "for_upraecist",
                                                     "gods:101": "for_upraecist"})
    assert ud["sted:1"]["type"] == "by"        # identitetsrække: emnets type bevares (fund 8)
    assert ud["sted:201"]["type"] is None      # lånt: navnets art; intet i navnet: ingen type
    assert ud["gods:101"]["type"] == "gods" and ud["gods:101"]["niveau"] == 2
    b["navn"] = "Nordhof Kirke"
    ud, _ = _flet_stikproeve(tmp_path / "k", [a, b], {"sted:201": "for_upraecist"})
    assert ud["sted:201"]["type"] == "kirke"   # lånt kirke: kirke, ikke kandidatens by


def test_r1b_niveau_2_udfald_foelger_genbrugspartneren_men_ikke_andre_med_samme_qid(tmp_path):
    # Sted 801 og dets gods 802 (genbrug) er et par; kun stedet skal være i stikprøven, så gods 802 må ikke have eget kort.
    s = raekke("sted", 801, 2, "omtrentlig")
    g = raekke("gods", 802, 2, "omtrentlig", typ="gods", sted_id=801)
    g["godshandling"] = {"estate_ids": [802], "genbrug_place_id": 801, "parent_id": None}
    g["qid"], g["kandidater"][0]["qid"] = s["qid"], s["qid"]
    g["lat"], g["lon"] = s["lat"], s["lon"]
    andre = [raekke("sted", 210 + i, 2, "omtrentlig") for i in range(10)]
    ellers = raekke("sted", 299, 2, "omtrentlig")
    for x in (s, g, ellers, *andre):
        x["qid_rolle"] = "laant"
    ellers["qid"], ellers["kandidater"][0]["qid"] = s["qid"], s["qid"]
    rækker = [s, g, ellers, *andre]
    inp = skriv_input(tmp_path / "i", rækker)
    kontekst = skriv_kontekst(tmp_path / "i", rækker)
    for frø in range(200):
        res = byg_ark.byg(inp, kontekst, tmp_path / "ud" / "a.html", frø)
        if "sted:801" in res["stikproeve"]["omtrentlige"] and "gods:802" not in res["stikproeve"]["omtrentlige"] \
                and "sted:299" not in res["stikproeve"]["omtrentlige"]:
            break
    else:
        pytest.fail("fandt intet frø med sted 801 men hverken gods 802 eller sted 299 i stikprøven")
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, {"sted:801": "forkert_identitet"})
    flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    ud = {f"{x['art']}:{x['id']}": x for x in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines())}
    assert ud["sted:801"]["niveau"] == 3 and ud["gods:802"]["niveau"] == 3   # genbrugsparret følger
    assert ud["sted:299"]["niveau"] == 2                                       # samme QID, men ikke partner


# --- flet: arkvalg -------------------------------------------------------------------------------------------------

def _ark_nøgler(miljo):
    res, html = bygge(miljo)
    return res, html, res["ark"]


def test_arkvalg_skriver_qid_lat_lon_type_og_niveau(miljo):
    tmp, rækker, inp, _ = miljo
    res, html, ark = _ark_nøgler(miljo)
    ved = {f"{r['art']}:{r['id']}": r for r in rækker}
    a, b, c, d = ark[0], ark[1], ark[2], ark[3]
    valg = {a: {"valg": "kandidat", "qid": ved[a]["kandidater"][1]["qid"], "praecision": "praecis"},
            b: {"valg": "kandidat", "qid": ved[b]["kandidater"][0]["qid"], "praecision": "omtrentlig"},
            c: {"valg": "ingen"}, d: {"valg": "spring"}}
    sv = svarfil(tmp, html, res, None, valg)
    r = flet.flet(inp, sv, tmp / "ud" / "x.jsonl")
    assert r["stop"] is False and r["ark_valg"] == {"kandidat": 2, "ingen": 1, "spring": len(ark) - 3}
    ud = {f"{x['art']}:{x['id']}": x for x in map(json.loads, (tmp / "ud" / "x.jsonl").read_text().splitlines())}
    k1 = ved[a]["kandidater"][1]
    assert (ud[a]["qid"], ud[a]["lat"], ud[a]["lon"], ud[a]["type"], ud[a]["niveau"], ud[a]["sikkerhed"]) == \
        (k1["qid"], k1["lat"], k1["lon"], k1["type"], 1, "sikker")
    assert ud[b]["niveau"] == 2 and ud[b]["sikkerhed"] == "omtrentlig"
    assert ud[c]["niveau"] == 4 and ud[c]["qid"] is None and ud[c]["lat"] is None
    assert ud[d] == ved[d]  # spring over: uændret


def test_arkvalg_paa_omraade_giver_ingen_koordinat(miljo):
    tmp, rækker, inp, _ = miljo
    res, html, ark = _ark_nøgler(miljo)
    n = ark[0]
    ved = next(r for r in rækker if f"{r['art']}:{r['id']}" == n)
    ved["kandidater"][0]["type"] = "region"
    inp2 = skriv_input(tmp / "ind2", rækker)
    res2 = byg_ark.byg(inp2, skriv_kontekst(tmp / "ind2", rækker), tmp / "ud" / "a2.html", 7)
    sv = svarfil(tmp, tmp / "ud" / "a2.html", res2, None, {n: {"valg": "kandidat", "qid": ved["kandidater"][0]["qid"],
                                                              "praecision": "praecis"}})
    flet.flet(inp2, sv, tmp / "ud" / "r.jsonl", tmp / "ud" / "a2.html")
    ud = {f"{x['art']}:{x['id']}": x for x in map(json.loads, (tmp / "ud" / "r.jsonl").read_text().splitlines())}
    assert ud[n]["lat"] is None and ud[n]["sikkerhed"] is None and ud[n]["type"] == "region" and ud[n]["niveau"] == 1


# --- flet: nægtelser -----------------------------------------------------------------------------------------------

def _afvis(miljo, match, mod=None, **extra):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, **extra)
    if mod:
        d = json.loads(sv.read_text())
        mod(d)
        sv.write_text(json.dumps(d))
    with pytest.raises(SystemExit, match=match):
        flet.flet(inp, sv, tmp / "ud" / "x.jsonl")
    assert not (tmp / "ud" / "x.jsonl").exists()


def test_afviser_forkert_html_sha(miljo):
    _afvis(miljo, "anden HTML", lambda d: d.update(html_sha256="0" * 64))


def test_afviser_forkert_input_sha(miljo):
    _afvis(miljo, "anden inputfil", lambda d: d.update(input_sha256="0" * 64))


def test_afviser_html_der_er_aendret_efter_byggeriet(miljo):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res)
    html.write_text(html.read_text(encoding="utf-8").replace("Del 1", "Del Et"), encoding="utf-8")
    with pytest.raises(SystemExit, match="ændret"):
        flet.flet(inp, sv, tmp / "ud" / "x.jsonl")


def test_afviser_aendret_inputfil(miljo):
    tmp, rækker, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res)
    inp.write_text(inp.read_text(encoding="utf-8") + "\n", encoding="utf-8")
    with pytest.raises(SystemExit, match="passer ikke"):
        flet.flet(inp, sv, tmp / "ud" / "x.jsonl")


def test_afviser_ukendt_id(miljo):
    def mod(d):
        d["svar"].append({"kort": "stikproeve", "art": "sted", "id": 99999, "valg": "ok"})
    _afvis(miljo, "ukendt id", mod)


def test_afviser_manglende_svar(miljo):
    _afvis(miljo, "mangler et svar", lambda d: d["svar"].pop(0))


def test_afviser_ubesvaret_stikproevekort(miljo):
    def mod(d):
        k = next(s for s in d["svar"] if s["kort"] == "stikproeve")
        k["valg"] = None
    _afvis(miljo, "mangler et gyldigt svar", mod)


def test_afviser_ubesvaret_arkkort_kun_spring_er_eksplicit(miljo):
    def mod(d):
        k = next(s for s in d["svar"] if s["kort"] == "ark")
        k["valg"] = None
    _afvis(miljo, "mangler et svar", mod)


def test_afviser_kandidat_uden_praecision_og_ukendt_qid(miljo):
    def uden(d):
        k = next(s for s in d["svar"] if s["kort"] == "ark")
        k.update(valg="kandidat", qid="Q3004010", praecision=None)
    _afvis(miljo, "uden præcision", uden)

    def ukendt(d):
        k = next(s for s in d["svar"] if s["kort"] == "ark")
        k.update(valg="kandidat", qid="Q1", praecision="praecis")
    _afvis(miljo, "ikke blandt", ukendt)


def test_afviser_dobbeltsvar(miljo):
    _afvis(miljo, "to gange", lambda d: d["svar"].append(dict(d["svar"][0])))


def test_afviser_overskrivning_og_repo_sti(miljo):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res)
    (tmp / "ud" / "findes.jsonl").write_text("x")
    with pytest.raises(SystemExit, match="findes allerede"):
        flet.flet(inp, sv, tmp / "ud" / "findes.jsonl")
    with pytest.raises(SystemExit, match="i repoet"):
        flet.flet(inp, sv, HER / "ud.jsonl")
    assert not (HER / "ud.jsonl").exists()


# --- fix-runde 1 ---------------------------------------------------------------------------------------------------

import hashlib
import shutil
import subprocess

HARNESS = r"""
const fs=require('fs');
const [,, htmlPath, savedJson] = process.argv;
const html=fs.readFileSync(htmlPath,'utf8');
const dm=html.match(/<script id="data" type="application\/json">([\s\S]*?)<\/script>/);
const sm=html.match(/<script>([\s\S]*?)<\/script>/);
const sha=html.match(/name="ark-sha256" content="([0-9a-f]{64})"/)[1];
const made=[]; const keys=[];
const stub=()=>({classList:{toggle(){},add(){},remove(){},contains(){return false}},addEventListener(){},
  querySelectorAll(){return[]},querySelector(){return stub()},replaceWith(){},scrollIntoView(){},appendChild(){},
  set innerHTML(v){made.push(v)},get innerHTML(){return''},dataset:{},checked:true,textContent:'',content:sha});
const document={getElementById:(id)=>id==='data'?{textContent:dm[1]}:stub(),createElement:()=>stub(),
  querySelector:()=>stub(),querySelectorAll:()=>[],addEventListener(){}};
const localStorage={getItem:(k)=>{keys.push(k);return savedJson},setItem(){}};
new Function('document','localStorage','location','URL','Blob','navigator','confirm','alert',sm[1])(
  document,localStorage,{pathname:'/x.html'},{},function(){},{},()=>true,()=>{});
console.log(JSON.stringify({made:made.filter(x=>x!==''),keys,sha}));
"""


def render(tmp: Path, html: Path, gemt: dict | None = None) -> dict:
    """Kører sidens egen JS i node med en DOM-stub og returnerer de tegnede korts HTML (i kortrækkefølge)."""
    if shutil.which("node") is None:
        pytest.skip("node mangler")
    h = tmp / "harness.js"
    h.write_text(HARNESS, encoding="utf-8")
    ud = subprocess.run(["node", str(h), str(html), json.dumps(gemt or {})], capture_output=True, text=True, check=True)
    return json.loads(ud.stdout)


def test_ingen_radio_er_forvalgt_i_det_tegnede_ark(miljo):
    tmp = miljo[0]
    _, html = bygge(miljo)
    r = render(tmp, html)
    data, _, _ = byg_ark.laes_side(html)
    assert len(r["made"]) == len(data["kort"]) > 0
    assert all("checked" not in kort for kort in r["made"])
    assert sum(kort.count('type="radio"') for kort in r["made"]) > 100  # radioerne findes: testen er ikke tom


def test_gemt_svar_foerer_til_praecis_et_checked(miljo):
    tmp = miljo[0]
    _, html = bygge(miljo)
    data, _, _ = byg_ark.laes_side(html)
    k = data["kort"][0]
    r = render(tmp, html, {f"{k['art']}:{k['id']}": {"valg": "ok"}})
    assert r["made"][0].count("checked") == 1 and all("checked" not in x for x in r["made"][1:])


def test_autosave_noegle_bindes_til_input_og_html_sha(miljo):
    tmp = miljo[0]
    res, html = bygge(miljo)
    r = render(tmp, html)
    assert any(res["input_sha256"][:16] in k and res["sha256"][:16] in k for k in r["keys"])


def _raekke_med_egen_vaerdi(qid_i_kandidater: bool):
    r = raekke("sted", 201, 2, "omtrentlig", kerne=True, qid="Q2999001", lat=55.5)
    r["lon"] = 10.5
    r["kandidater"] = [kand("Q2000999", "Anden by", "by", 55.0, 10.0, True, 1.0)]
    if qid_i_kandidater:
        r["kandidater"].append(kand("Q2999001", "Rigtig Ravnsholt", "by", 55.5, 10.5, True, 2.0))
    return r


def test_stikproevekortet_viser_raekkens_egen_vaerdi_ikke_foerste_kandidat(tmp_path):
    rækker = [_raekke_med_egen_vaerdi(False)]
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    data, _, _ = byg_ark.laes_side(tmp_path / "ud" / "a.html")
    k = data["kort"][0]
    assert k["eget"]["qid"] == "Q2999001" and k["eget"]["i_kandidater"] is False
    assert (k["eget"]["lat"], k["eget"]["lon"], k["eget"]["type"], k["eget"]["sikkerhed"]) == (55.5, 10.5, "by", "omtrentlig")
    ud = render(tmp_path, tmp_path / "ud" / "a.html")["made"][0]
    assert "Q2999001" in ud and "55.5000, 10.5000" in ud and "wikidata.org/wiki/Q2999001" in ud
    assert "QID ikke blandt kandidaterne" in ud
    assert "valgt" not in ud and "= rækkens" not in ud  # den første kandidat udgives ikke som rækkens værdi


def test_stikproevekortet_finder_label_og_markerer_raekkens_kandidat(tmp_path):
    rækker = [_raekke_med_egen_vaerdi(True)]
    inp = skriv_input(tmp_path / "i", rækker)
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    data, _, _ = byg_ark.laes_side(tmp_path / "ud" / "a.html")
    k = data["kort"][0]
    assert k["eget"]["label"] == "Rigtig Ravnsholt" and k["eget"]["i_kandidater"] is True
    assert [c["er_raekkens"] for c in k["kandidater"]] == [False, True]
    ud = render(tmp_path, tmp_path / "ud" / "a.html")["made"][0]
    assert "QID ikke blandt kandidaterne" not in ud and ud.count("= rækkens") == 1


def test_raekke_uden_kandidater_viser_stadig_sin_egen_vaerdi_og_er_omtrentlig_lag(tmp_path):
    r = raekke("sted", 201, 2, "omtrentlig", qid="Q2999002", lat=55.6, kandidater=[])
    r["lon"] = 10.6
    rækker = [r]
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    assert res["antal"]["omtrentlige"] == 1 and res["antal"]["uden_for_kernen"] == 0 and res["kerne_ukendt"] == 1
    ud = render(tmp_path, tmp_path / "ud" / "a.html")["made"][0]
    assert "Q2999002" in ud and "55.6000, 10.6000" in ud and "wikidata.org/wiki/Q2999002" in ud


def test_kandidatliste_viser_koordinat_og_ukendt_type_og_land_naar_det_findes(tmp_path):
    r = _raekke_med_egen_vaerdi(True)
    r["kandidater"][0]["type"] = None
    r["kandidater"][0]["land"] = "Opdigtia"
    inp = skriv_input(tmp_path / "i", [r])
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", [r]), tmp_path / "ud" / "a.html", 1)
    ud = render(tmp_path, tmp_path / "ud" / "a.html")["made"][0]
    assert "type ukendt" in ud and "Opdigtia" in ud and "55.0000, 10.0000" in ud and "land ukendt" in ud


def test_stikproeverække_uden_gyldig_qid_afvises(tmp_path):
    r = raekke("sted", 201, 2, "omtrentlig", qid=None, lat=55.6)
    r["lon"] = 10.6
    inp = skriv_input(tmp_path / "i", [r])
    with pytest.raises(SystemExit, match="gyldig QID"):
        byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", [r]), tmp_path / "ud" / "a.html", 1)


def test_flet_afviser_kandidat_uden_kendt_type(tmp_path):
    rækker = bygg_data(antal=(0, 0, 0, 0), tre_n=3)
    rækker[0]["kandidater"][0]["type"] = None
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    q = rækker[0]["kandidater"][0]["qid"]
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, None,
                 {"sted:401": {"valg": "kandidat", "qid": q, "praecision": "praecis"}})
    with pytest.raises(SystemExit, match="ukendt type"):
        flet.flet(inp, sv, tmp_path / "ud" / "x.jsonl")


def test_uden_for_ethvert_git_trae(tmp_path):
    (tmp_path / "fake" / ".git").mkdir(parents=True)
    rækker = bygg_data()
    inp = skriv_input(tmp_path / "i", rækker)
    with pytest.raises(SystemExit, match="git-træ"):
        byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "fake" / "sub" / "a.html", 1)


# Stopreglens mutanter (M1, M2) og hash-bindingens (M3)

def test_en_fejl_i_omtrentlige_plus_en_i_uden_for_kernen_stopper_ikke(miljo):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, {lagkort(res, "omtrentlige"): "forkert_identitet",
                                  lagkort(res, "uden_for_kernen"): "forkert_identitet"})
    r = flet.flet(inp, sv, tmp / "ud" / "x.jsonl")
    assert r["stop"] is False and r["afvist_identitet"] == {"sikre_steder": 0, "sikre_godser": 0, "omtrentlige": 1,
                                                              "uden_for_kernen": 1}
    assert r["skrevet"] is True


def test_for_upraecist_overalt_stopper_aldrig_og_alle_raekker_bliver_omtrentlige(miljo):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    alle = [n for lag in res["stikproeve"].values() for n in lag]
    sv = svarfil(tmp, html, res, {n: "for_upraecist" for n in alle})
    r = flet.flet(inp, sv, tmp / "ud" / "x.jsonl")
    assert r["stop"] is False and set(r["afvist_identitet"].values()) == {0} and r["for_upraecist"] == len(alle) == 30
    ud = {f"{x['art']}:{x['id']}": x for x in map(json.loads, (tmp / "ud" / "x.jsonl").read_text().splitlines())}
    for n in alle:
        assert ud[n]["niveau"] == 2 and ud[n]["sikkerhed"] == "omtrentlig" and ud[n]["qid"] and ud[n]["lat"] is not None


def test_genfrosset_input_med_gammelt_ark_afvises_ogsaa_naar_svarene_peger_paa_det_nye(miljo):
    tmp, rækker, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res)
    ny = [dict(r) for r in rækker]
    ny[0] = {**ny[0], "navn": "Omdøbt"}
    skriv_input(inp.parent, ny)  # samme filnavn, ny gyldig .sha256
    nysha = hashlib.sha256(inp.read_bytes()).hexdigest()
    with pytest.raises(SystemExit, match="anden inputfil"):
        flet.flet(inp, sv, tmp / "ud" / "x.jsonl")  # svarene bærer den gamle sha
    d = json.loads(sv.read_text())
    d["input_sha256"] = nysha  # nu er det kun HTML-siden, der kan afsløre det
    sv.write_text(json.dumps(d))
    with pytest.raises(SystemExit, match="anden inputfil"):
        flet.flet(inp, sv, tmp / "ud" / "y.jsonl")
    assert not (tmp / "ud" / "y.jsonl").exists()


# Godstype, godshandling-splittelse og godkendelsesmærke

def _omtrentlig_gruppe(ids=(601, 602, 603), qid="Q2888001", genbrug=55, parent=77):
    ud = []
    for i in ids:
        r = raekke("gods", i, 2, "omtrentlig", typ="gods", qid=qid, lat=55.2)
        r["lon"] = 10.2
        r["godshandling"] = {"estate_ids": list(ids), "genbrug_place_id": genbrug, "parent_id": parent}
        ud.append(r)
    return ud


def test_forkert_gods_bevarer_type_og_splitter_gruppen(tmp_path):
    rækker = _omtrentlig_gruppe()
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, {"gods:601": "forkert_identitet"})
    r = flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    assert r["stop"] is False
    ud = {x["id"]: x for x in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines())}
    for i in (601, 602, 603):
        x = ud[i]
        assert x["niveau"] == 3 and x["qid"] is None and x["lat"] is None and x["type"] == "gods"
        assert x["godshandling"] == {"estate_ids": [i], "genbrug_place_id": None, "parent_id": 77,
                                    "genbrug_ryddet": True}


def test_ingen_paa_qid_loes_gods_bevarer_type_gods_og_genbrug(tmp_path):
    g = tre(701, art="gods", sted_id=1)
    g["godshandling"] = {"estate_ids": [701], "genbrug_place_id": 55, "parent_id": 77}
    s1 = raekke("sted", 1, 1, "sikker")
    rækker = [s1, g]
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    assert "gods:701" in res["ark"]
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, {"sted:1": "ok"}, {"gods:701": {"valg": "ingen"}})
    flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    x = next(y for y in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines()) if y["art"] == "gods")
    assert x["niveau"] == 4 and x["type"] == "gods" and x["qid"] is None and x["lat"] is None
    assert x["godshandling"] == {"estate_ids": [701], "genbrug_place_id": 55, "parent_id": 77}


def _gods_ark(tmp_path, g, valg):
    rækker = [raekke("sted", 1, 1, "sikker"), g]
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, {"sted:1": "ok"}, {f"gods:{g['id']}": valg})
    r = flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    x = next(y for y in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines()) if y["art"] == "gods")
    g2 = json.loads((tmp_path / "ud" / "u.jsonl.godkendt.json").read_text())
    return x, g2["antal"]["genbrug_ryddet"], r


def test_ingen_paa_gods_med_qid_rydder_genbrug_taeller_det_og_bevarer_parent(tmp_path):
    g = tre(702, art="gods", sted_id=1)
    g["qid"] = "Q2666666"  # en række med en QID, som nu ryddes
    g["godshandling"] = {"estate_ids": [702], "genbrug_place_id": 55, "parent_id": 77}
    x, ryddet, r = _gods_ark(tmp_path, g, {"valg": "ingen"})
    assert x["godshandling"] == {"estate_ids": [702], "genbrug_place_id": None, "parent_id": 77,
                                    "genbrug_ryddet": True}
    assert ryddet == 1 and r["genbrug_ryddet"] == 1


def test_arkvalg_paa_qid_loes_gods_bevarer_genbrug_men_skiftet_qid_rydder_det(tmp_path):
    g = tre(703, art="gods", sted_id=1)
    g["godshandling"] = {"estate_ids": [703], "genbrug_place_id": 55, "parent_id": 77}
    q = g["kandidater"][0]["qid"]
    x, ryddet, _ = _gods_ark(tmp_path, g, {"valg": "kandidat", "qid": q, "praecision": "praecis"})
    assert x["qid"] == q and x["godshandling"]["genbrug_place_id"] == 55 and ryddet == 0
    g2 = tre(704, art="gods", sted_id=1)
    g2["qid"] = "Q2666667"
    g2["godshandling"] = {"estate_ids": [704], "genbrug_place_id": 56, "parent_id": 77}
    q2 = g2["kandidater"][0]["qid"]
    tmp2 = tmp_path / "andet"
    tmp2.mkdir()
    x2, ryddet2, _ = _gods_ark(tmp2, g2, {"valg": "kandidat", "qid": q2, "praecision": "omtrentlig"})
    assert x2["qid"] == q2 and x2["godshandling"]["genbrug_place_id"] is None and ryddet2 == 1
    assert x2["godshandling"]["parent_id"] == 77


def test_omraademajorat_beholder_type_region_ved_ingen(tmp_path):
    g = tre(705, art="gods", sted_id=1)
    g["type"] = "region"
    g["godshandling"] = {"estate_ids": [705], "genbrug_place_id": None, "parent_id": None}
    x, _, _ = _gods_ark(tmp_path, g, {"valg": "ingen"})
    assert x["type"] == "region" and x["niveau"] == 4


def _flet_raekker(tmp_path, rækker, ark):
    """Bygger arket af `rækker`, besvarer alle stikprøvekort `ok` og arkkortene som i `ark`, fletter. Returnerer {nøgle: række}."""
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, None, ark)
    flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    return {f"{x['art']}:{x['id']}": x for x in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines())}


def test_omtrentligt_arkvalg_beholder_stedets_egen_type_ikke_kandidatens(tmp_path):
    s = tre(410)
    s["navn"] = "Jordløse Kirke"
    q = s["kandidater"][0]["qid"]  # kandidaten er en by
    assert s["kandidater"][0]["type"] == "by"
    ud = _flet_raekker(tmp_path, [s], {"sted:410": {"valg": "kandidat", "qid": q, "praecision": "omtrentlig"}})
    assert ud["sted:410"]["type"] == "kirke" and ud["sted:410"]["sikkerhed"] == "omtrentlig" and ud["sted:410"]["niveau"] == 2
    t = tre(411)
    t["navn"] = "Opdigtet Skovridergaard"  # ingen art i navnet → ingen type, aldrig kandidatens »by«
    ud = _flet_raekker(tmp_path / "t", [t], {"sted:411": {"valg": "kandidat", "qid": t["kandidater"][0]["qid"],
                                                          "praecision": "omtrentlig"}})
    assert ud["sted:411"]["type"] is None
    u = tre(412)
    ud = _flet_raekker(tmp_path / "u", [u], {"sted:412": {"valg": "kandidat", "qid": u["kandidater"][0]["qid"],
                                                          "praecision": "praecis"}})
    assert ud["sted:412"]["type"] == "by"  # præcist valg bruger fortsat kandidatens type


def _genbrugspar(sted_typ="gods"):
    """Sted 801 og dets gods 802 (genbrug), begge niveau 3 med samme kandidat (typen er sat på kandidaten)."""
    s = tre(801)
    g = tre(802, art="gods", sted_id=801)
    g["godshandling"] = {"estate_ids": [802], "genbrug_place_id": 801, "parent_id": None}
    for r in (s, g):
        r["kandidater"][0]["type"] = sted_typ
        r["type"] = "gods"  # som match.py: genbrugsmålet og godset står begge som gods (spec B.4)
    return s, g, s["kandidater"][0]["qid"]


def test_flet_godtager_omtrentligt_faelles_valg_paa_genbrugspar(tmp_path):
    s, g, q = _genbrugspar()
    g["kandidater"][0] = dict(s["kandidater"][0])
    v = {"valg": "kandidat", "qid": q, "praecision": "omtrentlig"}
    ud = _flet_raekker(tmp_path, [s, g], {"gods:802": v, "sted:801": v})
    assert ud["sted:801"]["type"] == ud["gods:802"]["type"] == "gods"
    assert ud["sted:801"]["niveau"] == ud["gods:802"]["niveau"] == 2


def test_flet_godtager_ingen_paa_begge_kort_af_genbrugspar(tmp_path):
    s, g, _ = _genbrugspar()
    ud = _flet_raekker(tmp_path, [s, g], {"gods:802": {"valg": "ingen"}, "sted:801": {"valg": "ingen"}})
    assert ud["sted:801"]["niveau"] == ud["gods:802"]["niveau"] == 4
    assert ud["sted:801"]["type"] == ud["gods:802"]["type"] == "gods"


def test_flet_godtager_praecist_faelles_valg_af_ikke_gods_kandidat(tmp_path):
    s, g, q = _genbrugspar(sted_typ="by")
    g["kandidater"][0] = dict(s["kandidater"][0])
    v = {"valg": "kandidat", "qid": q, "praecision": "praecis"}
    ud = _flet_raekker(tmp_path, [s, g], {"gods:802": v, "sted:801": v})
    assert ud["sted:801"]["type"] == ud["gods:802"]["type"] == "gods"


def test_flet_afviser_arkvalg_paa_kun_det_ene_af_genbrugt_sted_og_gods(tmp_path):
    s, g, q = _genbrugspar()
    g["kandidater"][0] = dict(s["kandidater"][0])
    with pytest.raises(SystemExit, match=r"sted 801 er genbrugt af godserne \[802\].*uenig med godslinjen om niveau"):
        _flet_raekker(tmp_path, [s, g], {"gods:802": {"valg": "kandidat", "qid": q, "praecision": "praecis"}})
    assert not (tmp_path / "ud" / "u.jsonl").exists()


def test_flet_godtager_samme_valg_paa_genbrugt_sted_og_gods(tmp_path):
    s, g, q = _genbrugspar()
    g["kandidater"][0] = dict(s["kandidater"][0])
    v = {"valg": "kandidat", "qid": q, "praecision": "praecis"}
    ud = _flet_raekker(tmp_path, [s, g], {"gods:802": v, "sted:801": v})
    assert ud["gods:802"]["qid"] == ud["sted:801"]["qid"] == q


def _halvt_par(kort_er="sted"):
    """Genbrugspar 801 (sted) / 802 (gods), hvor kun `kort_er` har kandidater og dermed et arkkort."""
    s, g, q = _genbrugspar()
    (g if kort_er == "sted" else s)["kandidater"] = []
    return s, g, q


def _flet_halvt(tmp_path, rækker, ark):
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, None, ark)
    r = flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    ud = {f"{x['art']}:{x['id']}": x for x in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines())}
    return ud, r, json.loads((tmp_path / "ud" / "u.jsonl.godkendt.json").read_text())


@pytest.mark.parametrize("praec,niveau,sikk", [("praecis", 1, "sikker"), ("omtrentlig", 2, "omtrentlig")])
def test_arkvalg_paa_sted_arves_af_gods_uden_eget_kort(tmp_path, praec, niveau, sikk):
    s, g, q = _halvt_par("sted")
    ud, r, maerke = _flet_halvt(tmp_path, [s, g], {"sted:801": {"valg": "kandidat", "qid": q, "praecision": praec}})
    assert r["arvet"] == 1 and maerke["antal"]["arvet"] == 1
    for k in ("sted:801", "gods:802"):
        assert (ud[k]["qid"], ud[k]["niveau"], ud[k]["sikkerhed"], ud[k]["type"]) == (q, niveau, sikk, "gods")
    assert (ud["gods:802"]["lat"], ud["gods:802"]["lon"]) == (ud["sted:801"]["lat"], ud["sted:801"]["lon"]) != (None, None)


def test_ingen_paa_sted_arves_af_gods_uden_eget_kort(tmp_path):
    s, g, _ = _halvt_par("sted")
    ud, r, _ = _flet_halvt(tmp_path, [s, g], {"sted:801": {"valg": "ingen"}})
    assert r["arvet"] == 1
    assert ud["sted:801"]["niveau"] == ud["gods:802"]["niveau"] == 4
    assert ud["gods:802"]["type"] == ud["sted:801"]["type"] == "gods" and ud["gods:802"]["qid"] is None


def test_spring_paa_sted_aendrer_intet_hos_gods_uden_kort(tmp_path):
    s, g, _ = _halvt_par("sted")
    ud, r, _ = _flet_halvt(tmp_path, [s, g], {"sted:801": {"valg": "spring"}})
    assert r["arvet"] == 0
    assert ud["sted:801"] == s and ud["gods:802"] == g


def test_arkvalg_paa_gods_arves_af_sted_uden_eget_kort(tmp_path):
    s, g, _ = _halvt_par("gods")
    q = g["kandidater"][0]["qid"]
    ud, r, _ = _flet_halvt(tmp_path, [s, g], {"gods:802": {"valg": "kandidat", "qid": q, "praecision": "praecis"}})
    assert r["arvet"] == 1
    for k in ("sted:801", "gods:802"):
        assert (ud[k]["qid"], ud[k]["niveau"], ud[k]["sikkerhed"], ud[k]["type"]) == (q, 1, "sikker", "gods")


def test_partner_med_egen_kandidatliste_bruger_sin_egen_kandidat(tmp_path):
    s, g, q = _halvt_par("sted")
    g["foer"]["sted_id"] = None  # intet brugstal → godset er ikke et arkkort, selv med kandidater
    k = s["kandidater"][0]
    g["kandidater"] = [kand("Q9999999", "Andet", "by"), kand(q, "Godsets eget fund", "gods", k["lat"], k["lon"])]
    ud, r, _ = _flet_halvt(tmp_path, [s, g], {"sted:801": {"valg": "kandidat", "qid": q, "praecision": "praecis"}})
    assert r["arvet"] == 1 and ud["gods:802"]["qid"] == ud["sted:801"]["qid"] == q


def test_html_viser_partnerlinjen_paa_arkkortet(tmp_path):
    s, g, _ = _halvt_par("sted")
    g["navn"] = "Opdigtet Gods <b>"
    inp = skriv_input(tmp_path / "i", [s, g])
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", [s, g]), tmp_path / "ud" / "a.html", 1)
    data, _, _ = byg_ark.laes_side(tmp_path / "ud" / "a.html")
    assert [k["partnere"] for k in data["kort"]] == [[{"art": "gods", "id": 802, "navn": "Opdigtet Gods <b>"}]]
    r = render(tmp_path, tmp_path / "ud" / "a.html")
    assert "Valget gælder også" in r["made"][0] and "Opdigtet Gods &lt;b&gt;" in r["made"][0]


def test_flet_afviser_to_godshandlinger_med_samme_qid(tmp_path):
    hjem = raekke("sted", 900, 1, "sikker")
    a, b = tre(811, art="gods", sted_id=900), tre(812, art="gods", sted_id=900)
    for r in (a, b):
        r["godshandling"] = {"estate_ids": [r["id"]], "genbrug_place_id": None, "parent_id": None}
    q = a["kandidater"][0]["qid"]
    a["kandidater"][0]["type"] = "gods"   # et præcist valg af et gods' eget emne (ikke en by) er en identitet
    b["kandidater"][0] = dict(a["kandidater"][0])
    v = {"valg": "kandidat", "qid": q, "praecision": "praecis"}
    with pytest.raises(SystemExit, match=rf"QID {q} står på to godshandlinger"):
        _flet_raekker(tmp_path, [hjem, a, b], {"gods:811": v, "gods:812": v})
    assert not (tmp_path / "ud" / "u.jsonl").exists()


def test_skriv_atomisk_overskriver_aldrig_og_efterlader_ingen_tmp(tmp_path):
    mål = tmp_path / "x.json"
    mål.write_text("gammel")
    with pytest.raises(SystemExit, match="findes allerede"):
        flet._skriv_atomisk(mål, "ny")
    assert mål.read_text() == "gammel" and sorted(p.name for p in tmp_path.iterdir()) == ["x.json"]
    ny = tmp_path / "y.json"
    flet._skriv_atomisk(ny, "ny")
    assert ny.read_text() == "ny" and sorted(p.name for p in tmp_path.iterdir()) == ["x.json", "y.json"]


def test_kerneflaget_laeses_paa_kandidaten_med_raekkens_egen_qid():
    r = raekke("sted", 201, 2, "omtrentlig", qid="Q2999010", lat=55.5, kandidater=[
        kand("Q2000001", "Anden", "by", 55.0, 10.0, True), kand("Q2999010", "Egen", "by", 55.5, 10.5, False)])
    assert byg_ark._kerne(r) is False
    r["kandidater"].reverse()
    assert byg_ark._kerne(r) is False
    r["qid"] = "Q2999999"  # ikke blandt kandidaterne: reserve = kandidater[0]
    assert byg_ark._kerne(r) is False
    r["kandidater"][0]["kerne"] = True
    assert byg_ark._kerne(r) is True


def test_raekke_hvis_egen_qid_er_uden_for_kernen_havner_i_det_lag(tmp_path):
    r = raekke("sted", 201, 2, "omtrentlig", qid="Q2999010", lat=55.5, kandidater=[
        kand("Q2000001", "Anden", "by", 55.0, 10.0, True), kand("Q2999010", "Egen", "by", 55.5, 10.5, False)])
    r["lon"] = 10.5
    assert [len(v) for v in byg_ark.lag_af([r]).values()] == [0, 0, 0, 1]


def test_type_ukendt_kandidat_har_deaktiveret_radio_paa_siden(tmp_path):
    rækker = bygg_data(antal=(0, 0, 0, 0), tre_n=3)
    rækker[0]["kandidater"][0]["type"] = None
    inp = skriv_input(tmp_path / "i", rækker)
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    ud = render(tmp_path, tmp_path / "ud" / "a.html")["made"]
    kort0 = ud[0]
    assert "kan ikke vælges" in kort0 and kort0.count(" disabled>") == 1
    assert all(" disabled>" not in k for k in ud[1:])


def test_label_og_land_hentes_fra_anden_raekke_med_samme_qid(tmp_path):
    gods = raekke("gods", 101, 1, "sikker", typ="gods", qid="Q2555555", lat=55.5,
                  kandidater=[{**kand("Q2555555", "Ravnsholt Gods", "gods", 55.5, 10.5, True), "land": "Opdigtia"}])
    gods["lon"] = 10.5
    sted = raekke("sted", 201, 2, "omtrentlig", qid="Q2555555", lat=55.5,
                  kandidater=[kand("Q2000777", "Anden by", "by", 55.0, 10.0, True)])
    sted["lon"] = 10.5
    rækker = [gods, sted]
    inp = skriv_input(tmp_path / "i", rækker)
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    data, _, _ = byg_ark.laes_side(tmp_path / "ud" / "a.html")
    k = next(k for k in data["kort"] if k["art"] == "sted")
    assert k["eget"]["i_kandidater"] is False
    assert k["eget"]["label"] == "Ravnsholt Gods" and k["eget"]["land"] == "Opdigtia"


def test_ingen_paa_stedet_giver_stadig_type_none(tmp_path):
    rækker = [raekke("sted", 1, 1, "sikker"), tre(401)]
    rækker[1]["type"] = "by"
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, None, {"sted:401": {"valg": "ingen"}})
    flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    x = next(y for y in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines()) if y["id"] == 401)
    assert x["niveau"] == 4 and x["type"] is None


def test_arkvalg_paa_en_gruppes_gods_splitter_gruppen_og_beholder_uaendrede_medlemmers_genbrug(tmp_path):
    ids = (801, 802)
    rækker = [raekke("sted", 1, 1, "sikker")]
    for i in ids:
        g = tre(i, art="gods", sted_id=1)
        g["qid"] = "Q2777777"  # to niveau-3-rækker på samme (ikke godkendte) QID i én gruppe
        g["kandidater"][0]["type"] = "gods"
        g["godshandling"] = {"estate_ids": list(ids), "genbrug_place_id": 55, "parent_id": 77}
        rækker.append(g)
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    q = rækker[1]["kandidater"][0]["qid"]
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, {"sted:1": "ok"},
                 {"gods:801": {"valg": "kandidat", "qid": q, "praecision": "praecis"}, "gods:802": {"valg": "spring"}})
    flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    ud = {y["id"]: y for y in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines()) if y["art"] == "gods"}
    assert ud[801]["qid"] == q and ud[801]["type"] == "gods" and ud[801]["niveau"] == 1
    assert ud[801]["godshandling"] == {"estate_ids": [801], "genbrug_place_id": None, "parent_id": 77,
                                    "genbrug_ryddet": True}
    assert ud[802]["godshandling"] == {"estate_ids": [802], "genbrug_place_id": 55, "parent_id": 77}
    assert ud[802]["qid"] == "Q2777777"


def test_godkendelsesmaerke_skrives_sidst_med_alle_sha(miljo):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res)
    r = flet.flet(inp, sv, tmp / "ud" / "x.jsonl")
    side = tmp / "ud" / "x.jsonl.godkendt.json"
    g = json.loads(side.read_text(encoding="utf-8"))
    sha = lambda p: hashlib.sha256(Path(p).read_bytes()).hexdigest()
    assert g["stop"] is False and g["godkendt"] is True
    assert g["input_sha256"] == sha(inp) == r["input_sha256"]
    assert g["html_sha256"] == res["sha256"] == r["html_sha256"]
    assert g["svar_sha256"] == sha(sv) == r["svar_sha256"]
    assert g["output_sha256"] == sha(tmp / "ud" / "x.jsonl") == r["sha256"]
    assert g["afvist_identitet"] == r["afvist_identitet"] and g["antal"]["stikproevekort"] == 30
    assert not list((tmp / "ud").glob("*.tmp"))


def test_stop_skriver_hverken_fil_sha_eller_godkendelsesmaerke(miljo):
    tmp = miljo[0]
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, {lagkort(res, "sikre_steder"): "forkert_identitet"})
    flet.flet(miljo[2], sv, tmp / "ud" / "x.jsonl")
    assert not list((tmp / "ud").glob("x.jsonl*"))


@pytest.mark.parametrize("endelse", [".sha256", ".godkendt.json"])
def test_flet_overskriver_aldrig_sha_eller_maerke(miljo, endelse):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res)
    (tmp / "ud" / ("x.jsonl" + endelse)).write_text("gammel")
    with pytest.raises(SystemExit, match="findes allerede"):
        flet.flet(inp, sv, tmp / "ud" / "x.jsonl")
    assert not (tmp / "ud" / "x.jsonl").exists()
    assert (tmp / "ud" / ("x.jsonl" + endelse)).read_text() == "gammel"


def test_html_fil_findes_via_svarenes_filnavn_eller_afvises(miljo):
    tmp, _, inp, _ = miljo
    res, html = bygge(miljo)
    sv = svarfil(tmp, html, res, html_fil="findes-ikke.html")
    with pytest.raises(SystemExit, match="findes ikke"):
        flet.flet(inp, sv, tmp / "ud" / "x.jsonl")


# --- QID-rollen i flet ---------------------------------------------------------------------------------------------

def test_rolle_for_upraecist_beholder_rollen_og_forkert_identitet_rydder_den(tmp_path):
    a, b = _to_med_samme_qid((1, 2))
    b["qid_rolle"] = "laant"
    ud, _ = _flet_stikproeve(tmp_path, [a, b], {"sted:1": "for_upraecist", "sted:201": "for_upraecist"})
    assert ud["sted:1"]["qid_rolle"] == "identitet" and ud["sted:201"]["qid_rolle"] == "laant"
    c = raekke("sted", 5, 2, "omtrentlig")
    c["qid_rolle"] = "laant"
    ud, _ = _flet_stikproeve(tmp_path / "f", [c], {"sted:5": "forkert_identitet"})
    assert (ud["sted:5"]["niveau"], ud["sted:5"]["qid"], ud["sted:5"]["qid_rolle"]) == (3, None, None)


@pytest.mark.parametrize("praec,rolle", [("praecis", "identitet"), ("omtrentlig", "laant")])
def test_rolle_arkvalg_praecis_er_identitet_omtrentlig_er_laant_og_arves_af_partneren(tmp_path, praec, rolle):
    s, g, q = _halvt_par("sted")
    ud, _, _ = _flet_halvt(tmp_path, [s, g], {"sted:801": {"valg": "kandidat", "qid": q, "praecision": praec}})
    assert ud["sted:801"]["qid_rolle"] == ud["gods:802"]["qid_rolle"] == rolle


def test_rolle_ingen_giver_ingen_rolle_og_spring_beholder_raekken(tmp_path):
    s, g, _ = _halvt_par("sted")
    ud, _, _ = _flet_halvt(tmp_path, [s, g], {"sted:801": {"valg": "ingen"}})
    assert ud["sted:801"]["qid_rolle"] is None and ud["gods:802"]["qid_rolle"] is None
    t = tre(410)
    ud = _flet_raekker(tmp_path / "s", [t], {"sted:410": {"valg": "spring"}})
    assert ud["sted:410"]["qid_rolle"] is None


def test_rolle_vises_paa_vaerdilinjen(tmp_path):
    r = _laant_raekke(2)
    r["qid_rolle"] = "laant"
    inp = skriv_input(tmp_path / "i", [r])
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", [r]), tmp_path / "ud" / "a.html", 1)
    assert "lånt" in render(tmp_path, tmp_path / "ud" / "a.html")["made"][0]
    r["qid_rolle"] = "identitet"
    inp = skriv_input(tmp_path / "j", [r])
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "j", [r]), tmp_path / "ud" / "b.html", 1)
    kort = render(tmp_path, tmp_path / "ud" / "b.html")["made"][0]
    # fund 3: en identitetsrække på niveau 2 er stedet selv med et groft punkt, ikke »lånt«
    assert "stedet selv" in kort and "groft/omtrentligt punkt" in kort
    assert "Punkt lånt fra" not in kort and "Rækkens værdi" in kort
    data, _, _ = byg_ark.laes_side(tmp_path / "ud" / "b.html")
    assert data["kort"][0]["eget"]["laant"] is False


# --- reviewfund: identitet afgøres af rollen, ikke af niveauet ---------------------------------------------------------

def _flet_ark(tmp_path, rækker, ark):
    inp = skriv_input(tmp_path / "i", rækker)
    res = byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", rækker), tmp_path / "ud" / "a.html", 1)
    sv = svarfil(tmp_path, tmp_path / "ud" / "a.html", res, None, ark)
    r = flet.flet(inp, sv, tmp_path / "ud" / "u.jsonl")
    return {f"{x['art']}:{x['id']}": x for x in map(json.loads, (tmp_path / "ud" / "u.jsonl").read_text().splitlines())}, r


def test_fund2_udfald_paa_identitetskort_paa_niveau_2_spredes_til_alle_med_samme_qid(tmp_path):
    a, b = _to_med_samme_qid((2, 2))
    a["qid_rolle"] = "identitet"      # som R3 og søgefund: identitet med et groft punkt
    ud, _ = _flet_stikproeve(tmp_path, [a, b], {"sted:1": "forkert_identitet"})
    assert ud["sted:1"]["niveau"] == 3 and ud["sted:201"]["niveau"] == 3 and ud["sted:201"]["qid_rolle"] is None
    # omvendt: et lånt kort rammer kun sig selv
    a["qid_rolle"], b["qid_rolle"] = "laant", "identitet"
    ud, _ = _flet_stikproeve(tmp_path / "x", [a, b], {"sted:1": "forkert_identitet"})
    assert ud["sted:1"]["niveau"] == 3 and ud["sted:201"]["niveau"] == 2


@pytest.mark.parametrize("foelger,steds_niveau", [(True, 3), (False, 2)])
def test_fund2_navnereglens_foelgesteder_rammes_af_et_udfald_paa_godset(tmp_path, foelger, steds_niveau):
    g = raekke("gods", 802, 2, "omtrentlig", typ="gods", sted_id=None)
    g["qid_rolle"] = "laant"
    s = raekke("sted", 901, 2, "omtrentlig")
    s["qid_rolle"], s["qid"] = "laant", "Q2999999"           # eget QID: kun godshandlingen forbinder dem
    if foelger:
        g["godshandling"]["foelger_steder"] = [901]
    ud, _ = _flet_stikproeve(tmp_path, [g, s], {"gods:802": "forkert_identitet"})
    assert ud["gods:802"]["niveau"] == 3 and ud["sted:901"]["niveau"] == steds_niveau


@pytest.mark.parametrize("kandidat_type,rolle,niveau", [("by", "laant", 2), ("sogn", "laant", 2), ("gods", "identitet", 1)])
def test_fund5_praecist_valg_af_et_stoerre_sted_for_et_gods_bliver_laant_og_logges(tmp_path, kandidat_type, rolle, niveau):
    g = tre(801, art="gods", sted_id=1)
    g["kandidater"][0]["type"] = kandidat_type
    q = g["kandidater"][0]["qid"]
    ud, r = _flet_ark(tmp_path, [raekke("sted", 1, 1, "sikker"), g], {"gods:801": {"valg": "kandidat", "qid": q, "praecision": "praecis"}})
    x = ud["gods:801"]
    assert (x["qid_rolle"], x["niveau"], x["type"]) == (rolle, niveau, "gods")
    assert x["sikkerhed"] == ("sikker" if niveau == 1 else "omtrentlig")
    assert r["praecis_nedgraderet"] == ([] if niveau == 1 else ["gods:801"])
    maerke = json.loads((tmp_path / "ud" / "u.jsonl.godkendt.json").read_text())
    assert maerke["antal"]["praecis_nedgraderet"] == r["praecis_nedgraderet"]


def test_fund5_praecist_valg_af_kirkeby_for_en_kirke_er_lant_og_kirken_beholder_sin_type(tmp_path):
    s = tre(410)
    s["navn"] = "Jordløse Kirke"
    q = s["kandidater"][0]["qid"]                             # kandidaten er en by
    ud, r = _flet_ark(tmp_path, [s], {"sted:410": {"valg": "kandidat", "qid": q, "praecision": "praecis"}})
    assert (ud["sted:410"]["qid_rolle"], ud["sted:410"]["niveau"], ud["sted:410"]["type"]) == ("laant", 2, "kirke")
    assert r["praecis_nedgraderet"] == ["sted:410"]
    # et almindeligt sted med en by som kandidat er stadig en identitet ved et præcist valg
    t = tre(411)
    ud, r = _flet_ark(tmp_path / "t", [t], {"sted:411": {"valg": "kandidat", "qid": t["kandidater"][0]["qid"],
                                                          "praecision": "praecis"}})
    assert (ud["sted:411"]["qid_rolle"], ud["sted:411"]["niveau"]) == ("identitet", 1) and r["praecis_nedgraderet"] == []


def test_fund5_genbrugspar_ender_enigt_efter_godsreglen(tmp_path):
    # godset vælges »præcist« på en by: begge (gods og dets genbrugte sted) bliver lånt — ellers afviser flet uenigheden
    s, g, q = _halvt_par("sted")
    s["kandidater"][0]["type"] = "by"
    ud, r, _ = _flet_halvt(tmp_path, [s, g], {"sted:801": {"valg": "kandidat", "qid": q, "praecision": "praecis"}})
    assert ud["sted:801"]["qid_rolle"] == ud["gods:802"]["qid_rolle"] == "laant"
    assert ud["sted:801"]["niveau"] == ud["gods:802"]["niveau"] == 2 and ud["sted:801"]["type"] == "gods"


def test_fund5_omtrentligt_valg_paa_et_omraade_afvises(tmp_path):
    g = tre(801, art="gods", sted_id=1)
    g["kandidater"][0]["type"] = "region"
    with pytest.raises(SystemExit, match="aldrig en koordinat"):
        _flet_ark(tmp_path, [raekke("sted", 1, 1, "sikker"), g], {"gods:801": {"valg": "kandidat", "qid": g["kandidater"][0]["qid"],
                                                "praecision": "omtrentlig"}})


# --- runde 2, R5: kortteksten for et lånt punkt (niveau 2) ---------------------------------------------------------

def _laant_raekke(niveau):
    r = raekke("sted", 201, niveau, "omtrentlig" if niveau == 2 else "sikker", kerne=True)
    r["navn"] = "Nordhof"
    r["kandidater"] = [kand(r["qid"], "Kommune <Vesterby>", "by", r["lat"], r["lon"], True, 0.0)]
    r["qid_rolle"] = "laant" if niveau == 2 else "identitet"
    return r


def test_r5_niveau_2_kort_siger_punkt_laant_fra_emnet_med_type_qid_og_grund(tmp_path):
    r = _laant_raekke(2)
    inp = skriv_input(tmp_path / "i", [r])
    (tmp_path / "i" / "match-grunde.jsonl").write_text(
        json.dumps({"art": "sted", "id": 201, "grund": "alias på større sted (Q1)"}) + "\n", encoding="utf-8")
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", [r]), tmp_path / "ud" / "a.html", 1)
    data, _, _ = byg_ark.laes_side(tmp_path / "ud" / "a.html")
    e = data["kort"][0]["eget"]
    assert e["laant"] is True and e["kilde_type"] == "by" and e["grund"] == "alias på større sted (Q1)"
    kort = render(tmp_path, tmp_path / "ud" / "a.html")["made"][0]
    assert "Punkt lånt fra:" in kort and "Rækkens værdi" not in kort
    assert "Kommune &lt;Vesterby&gt;" in kort and "(by)" in kort and r["qid"] in kort   # alt gennem esc()
    assert "<Vesterby>" not in kort
    assert "Grund: alias på større sted (Q1)" in kort
    assert '<span class="navn">Nordhof</span>' in kort                                   # overskriften er vores sted


def test_r5_niveau_1_kort_viser_stadig_raekkens_vaerdi(tmp_path):
    r = _laant_raekke(1)
    inp = skriv_input(tmp_path / "i", [r])
    byg_ark.byg(inp, skriv_kontekst(tmp_path / "i", [r]), tmp_path / "ud" / "a.html", 1)
    data, _, _ = byg_ark.laes_side(tmp_path / "ud" / "a.html")
    assert data["kort"][0]["eget"]["laant"] is False
    kort = render(tmp_path, tmp_path / "ud" / "a.html")["made"][0]
    assert "Rækkens værdi" in kort and "Punkt lånt fra" not in kort


@pytest.mark.parametrize("foer_type,rolle,niveau", [("gods", "laant", 2), ("by", "identitet", 1)])
def test_fund_a_stedets_type_i_databasen_afgoer_godsreglen(tmp_path, foer_type, rolle, niveau):
    s = tre(412)
    s["navn"] = "Nordholm"
    s["foer"]["type"] = foer_type
    q = s["kandidater"][0]["qid"]                              # kandidaten er en by
    ud, r = _flet_ark(tmp_path, [s], {"sted:412": {"valg": "kandidat", "qid": q, "praecision": "praecis"}})
    assert (ud["sted:412"]["qid_rolle"], ud["sted:412"]["niveau"]) == (rolle, niveau)
    assert r["praecis_nedgraderet"] == ([] if niveau == 1 else ["sted:412"])

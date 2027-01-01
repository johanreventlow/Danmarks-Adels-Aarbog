"""Alle personer her er opdigtede (repoet er offentligt)."""
import ast
import json
import re
import stat

import pytest

import presens_basis as pb
import presens_eksport as pe
import presens_sammenlign as ps
import presens_tillaeg as pt
import presens_tillaeg_ark as pa
from test_presens_tillaeg import (FAR, G1, G2, LISTER, PAR, SVAR, TO, _besvar, _fil, _forbered, _godkend, _koer, _person, _sammenlign, aegte, basis,
                                  hustru, kort, laeg, liste, opdeling, person, plan, post, stamtavle)


def alt(res, b, svar=None, samme=()):
    e, noder, s = opdeling(b, res, {"samme": [{"a": x, "b": y} for x, y in samme]})
    return laeg(e, noder, s, b, svar or {}), e


def svarfil(p, valg):
    """Det, arket henter: hvert kort med samme grund får samme valg."""
    return {"plan_sha256": p["plan_sha256"], "kort": {k["id"]: valg[k["grund"]] for k in p["kort"]}}


def _om(p, **nyt):
    """Planen med andre felter og sin rigtige kontrolsum."""
    p = {k: v for k, v in (p | nyt).items() if k != "plan_sha256"}
    return p | {"plan_sha256": pt.kontrolsum(p)}


B = basis(person("far", foedt="1920-01-01", sted="Prøveby", gift=[hustru("Mor")], boern=(2, 2)),
          person("anton", foedt="1950-01-02", titler=["kammerherre"]))
L = liste(post("far", foedt="1920-01-01", sted="Fjernby"),
          post("a", "Børge", foedt="1950-01-02", foraelder="far", stilling=["<script>smed</script>"], bopael="Hemmelig Allé 7"), post("x", tekst="Teksten om X."))


def test_hvert_kort_findes_netop_en_gang_med_tekst_side_og_valg():
    p, e = alt(L, B)
    h = pa.byg_ark(p, e, B)
    assert {k["grund"] for k in p["kort"]} == {"MODSTRID_FOEDSEL", "MULIGT_TRAEF", "UDEN_BAAND"}
    assert sorted(re.findall(r'data-kort="([^"]+)"', h)) == sorted(k["id"] for k in p["kort"])
    assert "Teksten om X." in h and "PDF-side 1" in h
    assert 'value="kobling|S#I-2"> Samme person som: Anton (1950-01-02)' in h
    assert "<td>1920-01-01, Fjernby</td><td>1920-01-01, Prøveby</td>" in h        # bogen og os ved siden af hinanden
    assert "Vi har: Anton (1950-01-02); født 1950-01-02; barn af Far (1920-01-01) og Mor (" in h
    assert "checked" not in h.split("<script>")[0] and "data-del" not in h      # intet er valgt, og delene kan ikke godkendes endnu


def test_bogens_ord_er_tekst_og_bopael_er_ude():
    p, e = alt(L, B)
    h = pa.byg_ark(p, e, B)
    assert h.count("<script>") == 1 and "&lt;script&gt;smed" in h and "Hemmelig" not in h


def test_alle_grunde_og_valg_har_en_dansk_tekst():
    kilde = open(pt.__file__, encoding="utf-8").read()
    grunde = set(re.findall(r'svar, "([A-Z_]+)", |\(\("([A-Z_]+)", ', kilde))
    grunde = {x for t in grunde for x in t if x} | {"MULIGT_TRAEF", "FORAELDER_UDEN_POST", "IKKE_ALMINDELIGT_BARN"}
    assert len(grunde) >= 11 and all(pa.spoergsmaal(g) for g in grunde)
    for n in ("FOEDSEL", "DOED", "NAVN", "VIELSE", "TITEL", "STILLING"):
        assert pa.spoergsmaal(f"MODSTRID_{n}") and pa.spoergsmaal(f"POSTERNE_ER_UENIGE_{n}")
    assert pa.spoergsmaal("DATO_KAN_IKKE_LAESES") and pa.spoergsmaal("NAVN_KAN_IKKE_SAMMENLIGNES")


def test_svar_deles_i_svar_og_kobling():
    p, e = alt(L, B)
    s, samme = pa.laes_svar(p, svarfil(p, {"MODSTRID_FOEDSEL": "modstrid", "MULIGT_TRAEF": "kobling|S#I-2", "UDEN_BAAND": "ikke_oprettet"}))
    assert samme == [{"a": "L1#a", "b": "S#I-2"}]
    assert (s["basis_sha256"], sorted(v["valg"] for v in s["kort"].values())) == (p["basis_sha256"], ["ikke_oprettet", "modstrid"])
    q, _ = alt(L, B, s["kort"], [("L1#a", "S#I-2")])       # koblingen fjerner kortet, og de øvrige svar rammer stadig
    assert not [k for k in q["kort"] if k["grund"] == "MULIGT_TRAEF"]
    assert {r["grund"] for r in q["personer"] if r["udfald"] == "ikke_oprettet"} <= {None, "UDEN_BAAND"}


def test_tidligere_svar_foelger_med_men_ikke_om_en_koblet():
    b = basis(person("far"), person("anton", foedt="1950-01-02"))
    l = liste(post("a", "Børge", foedt="1950-01-02", foraelder="far"), post("x"))
    p, _ = alt(l, b)
    p, _ = alt(l, b, {k["id"]: {"valg": "ikke_oprettet"} for k in kort(p, "UDEN_BAAND")})
    s, _ = pa.laes_svar(p, svarfil(p, {"MULIGT_TRAEF": "ny"}))
    assert sorted(v["valg"] for v in s["kort"].values()) == ["ikke_oprettet", "ny"]
    p = _om(p, svar=p["svar"] | {"MODSTRID_NAVN:L1#a": {"valg": "modstrid"}})
    s, samme = pa.laes_svar(p, svarfil(p, {"MULIGT_TRAEF": "kobling|S#I-2"}))
    assert s["kort"] == {"UDEN_BAAND:L1#x": {"valg": "ikke_oprettet"}, "MODSTRID_NAVN:L1#a": {"valg": "modstrid", "udgaaet": True}}
    q, _ = alt(l, b, s["kort"], [(x["a"], x["b"]) for x in samme])
    assert (list(q["svar"]), list(q["overfloedige_svar"])) == (["UDEN_BAAND:L1#x"], ["MODSTRID_NAVN:L1#a"])


def test_en_blindgyde_kan_besvares_gennem_arket():
    """Svaret »kun en oplysning« tager det eneste bånd; begge svar skal følge med gennem alle runder."""
    l = liste(post("far", gift=[G1, G2]), post("a", foraelder="far"))
    p, _ = alt(l, TO)
    for valg in ("kun_oplysning", "ny"):
        s, _ = pa.laes_svar(p, svarfil(p, dict.fromkeys(("ANDEN_FORAELDER_UVIS", "UDEN_BAAND"), valg)))
        p, _ = alt(l, TO, s["kort"])
    assert (p["kort"], p["overfloedige_svar"], len(p["svar"])) == ([], {}, 2)


@pytest.mark.parametrize("ret", [lambda p: p["personer"][0].update(levende=False), lambda p: p.update(svar={"X:y": {"valg": "ny"}}), lambda p: p.update(kort=[])])
def test_en_aendret_plan_stopper(ret):
    p, e = alt(L, B)
    f = svarfil(p, {"MODSTRID_FOEDSEL": "modstrid", "MULIGT_TRAEF": "ny", "UDEN_BAAND": "ny"})
    q = json.loads(json.dumps(p, ensure_ascii=False))
    assert pa.laes_svar(q, f)
    ret(q)
    for kald in (lambda: pa.byg_ark(q, e, B), lambda: pa.laes_svar(q, f), lambda: pa.laes_godkendelse(q, f)):
        with pytest.raises(pb.TillaegFejl, match="PLAN_AENDRET"):
            kald()


@pytest.mark.parametrize("ret, fejl", [
    (lambda f: f["kort"].popitem(), "KORT_UBESVARET"),
    (lambda f: f.update(plan_sha256="0"), "ARK_FORAELDET"),
    (lambda f: f["kort"].update({"X:y": "ny"}), "SVAR_RAMMER_IKKE"),
    (lambda f: f["kort"].update({k: "kobling|S#I-1" for k in f["kort"] if k.startswith("MULIGT")}), "SVAR_UGYLDIGT"),
    (lambda f: f["kort"].update({k: "kobling" for k in f["kort"] if k.startswith("MULIGT")}), "SVAR_UGYLDIGT"),
])
def test_forkerte_svar_stopper(ret, fejl):
    p, _ = alt(L, B)
    f = svarfil(p, {"MODSTRID_FOEDSEL": "modstrid", "MULIGT_TRAEF": "ny", "UDEN_BAAND": "ny"})
    pa.laes_svar(p, f)
    ret(f)
    with pytest.raises(pb.TillaegFejl, match=fejl):
        pa.laes_svar(p, f)


def test_godkendelsen_gaelder_kun_netop_den_plan():
    l = liste(post("anton", foedt="1950-01-02", stilling=["smed"]), post("x"))
    p, e = alt(l, B)
    k, = p["kort"]
    with pytest.raises(pb.TillaegFejl, match="KORT_UBESVARET"):
        pa.laes_godkendelse(p, {"plan_sha256": p["plan_sha256"], "dele": {}})
    q, _ = alt(l, B, {k["id"]: {"valg": "ny"}})
    h = pa.byg_ark(q, e, B)
    dele = dict.fromkeys(re.findall(r'data-del="(\w+)"', h), "godkendt")
    assert list(dele) == ["bekraeftet", "nyt", "nye"] and "levende, skjult" in h
    f = {"plan_sha256": q["plan_sha256"], "dele": dele}
    assert pa.laes_godkendelse(q, f) == dele
    z, _ = alt(l, B, {k["id"]: {"valg": "ikke_oprettet"}})
    with pytest.raises(pb.TillaegFejl, match="ARK_FORAELDET"):
        pa.laes_godkendelse(z, f)
    for forkert in (dele | {"nyt": "måske"}, {k: v for k, v in dele.items() if k != "nyt"}, dele | {"doedsfald": "godkendt"}):
        with pytest.raises(pb.TillaegFejl, match="GODKENDELSE_UGYLDIG"):
            pa.laes_godkendelse(q, f | {"dele": forkert})


def test_doedsfald_uden_dato_og_virkning_for_gaester_staar_i_arket():
    p, e = alt(liste(post("far", foedt="1920-01-01", afdoed=True, gift=[aegte("Mor")]), post("a", "Ny", foraelder="far")), B)
    h = pa.byg_ark(p, e, B)
    assert "Dødsfald: 1" in h and "skjult for gæster og medlemmer" in h and "Far (1920-01-01) og Mor" in h


def test_en_ny_families_vielse_godkendes_med_familien_og_svaret_vises():
    l = liste(post("far", foedt="1920-01-01", sted="Fjernby", gift=[aegte("Ny Hustru", "1960-06-06")]))
    p, _ = alt(l, B)
    p, e = alt(l, B, {k["id"]: {"valg": "modstrid_vaelg_om"} for k in p["kort"]})
    assert list(pa.dele_i(p)) == ["bekraeftet", "besvaret", "nye"]
    h = pa.byg_ark(p, e, B)
    assert "<td>1960-06-06</td>" in h and "Dit svar: Gem den, og bed redaktøren" in h


def test_gammelt_ark_kan_ikke_bygges_af_en_anden_basis():
    p, e = alt(L, B)
    with pytest.raises(pb.TillaegFejl, match="ARK_FORAELDET"):
        pa.byg_ark(p, e, basis(person("far")))


def test_hele_vejen_fra_kommandolinjen(tmp_path, capsys):
    _forbered(tmp_path)
    _koer(tmp_path, "L1", "S")
    def ark(*x):
        return pa.main([str(y) for y in x])
    t = tmp_path
    assert ark("byg", t / "L1.plan", "--eksport", t / "L1.eks", "--basis", t / "S.basis", "--ud", t / "ark.html") == 0
    assert stat.S_IMODE((t / "ark.html").stat().st_mode) == 0o600
    p = json.loads((t / "L1.plan").read_text(encoding="utf-8"))
    _fil(t / "ark.json", svarfil(p, SVAR))
    _fil(t / "k", {"forklaret": []})
    assert ark("svar", t / "L1.plan", t / "ark.json", "--kobling", t / "k", "--ud-svar", t / "sv", "--ud-kobling", t / "k2") == 0
    assert json.loads((t / "k2").read_text(encoding="utf-8")) == {"forklaret": [], "samme": []}
    p = _besvar(tmp_path, "L1", "S")
    assert ark("byg", t / "L1.plan", "--eksport", t / "L1.eks", "--basis", t / "S.basis", "--ud", t / "ark.html") == 0
    dele = dict.fromkeys(re.findall(r'data-del="(\w+)"', (t / "ark.html").read_text(encoding="utf-8")), "godkendt")
    assert dele == dict.fromkeys(pa.dele_i(p), "godkendt") and _godkend(tmp_path, "L1", "S", p) == 0
    ude = "".join(capsys.readouterr())
    assert not any(x in ude for x in ("Eva", "Dora", "Hemmelig")) and LISTER


def test_en_kobling_valgt_i_arket_gaar_hele_vejen_til_naeste_liste(tmp_path):
    """byg → svar → presens_sammenlign igen → plan → byg → godkend → ny basis → næste liste, alt fra kommandolinjen."""
    t = tmp_path
    lister = [liste(post("far", gift=[G1]), post("bo", "Børge", foedt="1950-01-02", foraelder="far"), post("x"), udgave=u) for u in ("L1", "L2")]
    _forbered(t, lister, stamtavle(person("far", gift=[hustru("Mor")]), person("anton", foedt="1950-01-02")))
    _fil(t / "k", {"forklaret": []})

    def byg(u, b):
        assert pa.main(["byg", str(t / f"{u}.plan"), "--eksport", str(t / f"{u}.eks"), "--basis", str(t / f"{b}.basis"), "--ud", str(t / "ark")]) == 0
        return json.loads((t / f"{u}.plan").read_text(encoding="utf-8")), (t / "ark").read_text(encoding="utf-8")

    def svar(p, valg):
        _fil(t / "arksvar", svarfil(p, valg))
        assert pa.main(["svar", str(t / "L1.plan"), str(t / "arksvar"), "--kobling", str(t / "k"), "--ud-svar", str(t / "sv"), "--ud-kobling", str(t / "k")]) == 0
        _sammenlign(t, lister, "--rettelser", str(t / "k"))
        return _koer(t, "L1", "S", json.loads((t / "sv").read_text(encoding="utf-8"))["kort"])
    _koer(t, "L1", "S")
    p, h = byg("L1", "S")
    assert 'value="kobling|S#I-2"' in h
    p = svar(p, {"MULIGT_TRAEF": "kobling|S#I-2", "UDEN_BAAND": "ikke_oprettet"})
    assert [k["grund"] for k in p["kort"]] == ["MODSTRID_NAVN", "NYT_BAAND_TIL_KENDT"] and list(p["svar"]) == ["UDEN_BAAND:L1#x"]
    p = svar(p, {"NYT_BAAND_TIL_KENDT": "kun_oplysning", "MODSTRID_NAVN": "modstrid"})
    assert p["kort"] == [] and len(p["svar"]) == 3
    byg("L1", "S")
    assert _godkend(t, "L1", "S", p) == 0
    q = _koer(t, "L2", "L1")
    assert [k["grund"] for k in q["kort"]] == ["NYT_BAAND_TIL_KENDT"]
    assert {r["id"]: r["udfald"] for r in q["personer"]} == {
        "S#I-1": "kendt", "S#I-1/v1": "kendt", "S#I-2": "kendt", "L1#x": "ikke_oprettet"}
    assert "Oprettes ikke: 1" in byg("L2", "L1")[1]


# --- den næste basis er kun det, der bliver skrevet (#883)

def kaede(b, l1, l2, svar=None, dele=None, samme=()):
    """To lister i træk: (første plan, basis efter godkendelsen, næste plan).  `dele`: dem, der ikke er godkendt."""
    svar, l2 = svar or {}, json.loads(json.dumps(l2, ensure_ascii=False).replace("L1", "L2"))
    n1, n2 = ps.noder_af_liste(l1), ps.noder_af_liste(l2)
    i, _, m = ps.kobl([[n for q in b["personer"] for n in q["noder"]], n1, n2], {"samme": [{"a": x, "b": y} for x, y in samme]})
    s = {"identitet": i, "mulige": m}
    def besvaret(e, n, b):
        p = laeg(e, n, s, b, {})
        while p["kort"] and all(k["grund"] in svar for k in p["kort"]):
            p = laeg(e, n, s, b, p["svar"] | {k["id"]: svar[k["grund"]] if isinstance(svar[k["grund"]], dict) else {"valg": svar[k["grund"]]}
                                              for k in p["kort"]})
        return p
    p1 = besvaret(pe.eksport(l1), n1, b)
    d = pa.laes_godkendelse(p1, {"plan_sha256": p1["plan_sha256"], "dele": dict.fromkeys(pa.dele_i(p1), "godkendt") | (dele or {})})
    b1 = pb.laeg_til(b, pa.det_godkendte(p1, d), n1, i)
    return p1, b1, laeg(pe.eksport(l2), n2, s, b1, {})


def ud(p, noegle="far"):
    return {r["type"]: (r["udfald"], r["nuance"]) for r in p["paastande"] if r["noegle"].endswith(f"#{noegle}")}


@pytest.mark.parametrize("ny,gammel,grund", [
    ({"titel": "greve"}, {}, "NY_ADELSTITEL"), ({"stilling_foran": "smed, greve"}, {}, "NY_ADELSTITEL"),
    ({"sted": "Andenstad"}, {"sted": "Prøveby"}, "MODSTRID_FOEDSEL"),
    ({"doed": "1999-01-02"}, {"doed": "1999-05-06"}, "MODSTRID_DOED")])
def test_det_afviste_svar_huskes_ikke_og_naeste_liste_spoerger_igen(ny, gammel, grund):
    b, l = basis(person("far", **gammel)), liste(post("far", **ny))
    p1, b1, p2 = kaede(b, l, l, {grund: "kun_i_teksten"})
    assert (p1["kort"], [k["grund"] for k in p2["kort"]]) == ([], [grund])
    n = b1["personer"][0]["noder"][-1]
    assert (n["titel"], b1["personer"][0]["titler"], n["stilling"]) == (None, [], [])
    ja = {"NY_ADELSTITEL": "nyt_faktum"}.get(grund, "modstrid")
    p1, b1, p2 = kaede(b, l, l, {grund: ja})
    assert p2["kort"] == []             # sagt ja: så har vi den nu


def test_afvist_navn_giver_basis_navnet_men_kaldenavnet_bliver():
    b = basis(person("anton", foedt="1950-01-02"))
    l = liste(post("anton", "Anton Carl", foedt="1950-01-02", kaldenavn="Anton"))
    b = {**b, "personer": [b["personer"][0] | {"noder": [b["personer"][0]["noder"][0] | {"navn": "Anton Bo"}]}]}
    p1, b1, p2 = kaede(b, l, l, {"MODSTRID_NAVN": "kun_i_teksten"})
    n = b1["personer"][0]["noder"][-1]
    assert (n["navn"], n["kaldenavn"], n["foedsel"]["min"], [k["grund"] for k in p2["kort"]]) == ("Anton Bo", "Anton", "1950-01-02", ["MODSTRID_NAVN"])


def test_svaret_levende_holder_doedsdatoen_ude_af_den_naeste_basis():
    for b, l, i in ((FAR, liste(post("far", gift=[aegte("Eva", doed="1999-01-01")]), post("e", "Eva", koen="kvinde", gift=[aegte("Far")])), "L1#far/v1"),
                    (PAR, liste(post("far", gift=[aegte("Mor", doed="1999-01-01")]), post("mor", koen="kvinde", gift=[aegte("Far")])), "S#I-1/v1")):
        kob = [("L1#far/v1", "L1#e"), ("L2#far/v1", "L2#e")] if b is FAR else []
        for valg, doed in (("levende", False), ("doed", True)):
            _, b1, p2 = kaede(b, l, l, {"LEVENDE_ELLER_DOED": valg}, samme=kob)
            q = next(q for q in b1["personer"] if q["id"] == i)
            assert q["doed"] is doed and any(n["doed"] and n["doed"]["min"] for n in q["noder"]) is doed
            assert [k["grund"] for k in p2["kort"]] == ([] if doed else ["LEVENDE_ELLER_DOED"])


def test_et_aabent_kort_om_en_kendt_stopper_den_naeste_basis():
    l = liste(post("far", gift=[aegte("Mor", doed="1999-01-01")]), post("mor", koen="kvinde", gift=[aegte("Far")]))
    e, n, s = opdeling(PAR, l)
    p = laeg(e, n, s, PAR, {})
    assert {r["udfald"] for r in p["personer"]} == {"kendt"} and len(p["kort"]) == 1
    with pytest.raises(pb.TillaegFejl, match="KORT_UBESVARET"):
        pb.laeg_til(PAR, p, n, s["identitet"])


def test_afviste_nye_findes_slet_ikke_i_den_naeste_basis():
    b, l = basis(person("far")), liste(post("far", gift=[aegte("Eva")], stilling=["smed"]), post("a", foraelder="far"), post("x"))
    p1, b1, p2 = kaede(b, l, l, {"UDEN_BAAND": "ikke_oprettet"}, {"nye": "afvist"})
    assert ([q["id"] for q in b1["personer"]], b1["familier"], [q["id"] for q in b1["fravalgte"]]) == (["S#I-1"], [], ["L1#x"])
    n = b1["personer"][0]["noder"][-1]
    assert "Eva" not in json.dumps(b1["personer"]) and (n["vielser"], n["stilling"]) == ([], ["smed"])
    assert {r["noegler"][0]: r["udfald"] for r in p2["personer"]} == {"L2#far": "kendt", "L2#far/v1": "ny", "L2#a": "ny", "L2#x": "ikke_oprettet"}


@pytest.mark.parametrize("del_,ny,gammel,type_", [
    ("nyt", {"stilling": ["smed"]}, {}, "stilling"),
    ("aendret", {"titel": "greve", "stilling": ["smed"]}, {"titler": ["greve"], "vores": ["bager"]}, "stilling"),
    ("mere_praecis", {"foedt": "1950-01-02"}, {"foedt": "1950"}, "fødsel"), ("doedsfald", {"doed": "1999-01-02"}, {}, "død"),
    ("besvaret", {"sted": "Andenstad"}, {"sted": "Prøveby"}, "fødsel")])
def test_en_afvist_del_kommer_ikke_med_og_naeste_liste_siger_det_samme_igen(del_, ny, gammel, type_):
    b, l = basis(person("far", **{k: v for k, v in gammel.items() if k != "vores"})), liste(post("far", **ny))
    b["personer"][0]["noder"][0]["stilling"] = gammel.get("vores", [])
    kob = [("L1#far", "S#I-1"), ("L2#far", "S#I-1")]
    p1, b1, p2 = kaede(b, l, l, {"MODSTRID_FOEDSEL": "modstrid"}, {del_: "afvist"}, kob)
    assert del_ in pa.dele_i(p1) and b1["personer"][0]["doed"] is False
    assert ud(p2)[type_] == (("kort", "sted") if del_ == "besvaret" else ud(p1)[type_])
    p1, b1, p2 = kaede(b, l, l, {"MODSTRID_FOEDSEL": "modstrid"}, {}, kob)
    assert ud(p2)[type_][0] == "bekraeftet"


def test_post_nummer_to_foelger_den_del_oplysningen_hoerer_til():
    l = liste(post("far", doed="1999-01-01", stilling=["smed"]), post("a", noter=[_person("Far", doed="1999-01-01", stilling=["smed"]), _person("Mor")]))
    b = basis(person("far", gift=[hustru("Mor")], boern=(2, 2)), person("a"))
    for afvist, doed, smed in (("doedsfald", "doedsfald", "bekraeftet"), ("nyt", "bekraeftet", "nyt_faktum")):
        p1, b1, p2 = kaede(b, l, l, {}, {afvist: "afvist"})
        assert {r["type"] for r in pa.dele_i(p1)["bekraeftet"]} == {"navn", "fødsel"}
        assert (ud(p2)["død"][0], ud(p2)["stilling"][0], b1["personer"][0]["doed"]) == (doed, smed, afvist == "nyt")


def test_en_afvist_vielse_er_ude_af_begges_noder():
    l = liste(post("far", gift=[aegte("Mor", "1976-07-07")]), post("mor", koen="kvinde", gift=[aegte("Far", "1976-07-07")]))
    for valg, med in (("kun_i_teksten", False), ("modstrid", True)):
        _, b1, p2 = kaede(PAR, l, l, {"MODSTRID_VIELSE": valg})
        assert ("1976" in json.dumps(b1), len(p2["kort"])) == (med, 0 if med else 1)


def test_en_fravalgt_aegtefaelle_genkendes_paa_vielsen_under_et_andet_navn():
    l1, l2 = (liste(post("far", gift=[aegte(n, foedt=None)])) for n in ("Kis Holm", "Kirsten Holm"))
    b = basis(person("far"), person("anton", foedt="1950-01-02"))
    l1["poster"][0]["aegteskaber"][0]["partner"]["foedsel"] = {"raa": "1950-01-02", "min": "1950-01-02", "max": "1950-01-02"}
    _, b1, p2 = kaede(b, l1, l2, {"MULIGT_TRAEF": "ikke_oprettet"})
    assert ([f["id"] for f in b1["fravalgte"]], [(k["grund"], k["mod"]) for k in p2["kort"]]) == (["L1#far/v1"], [("MULIG_DUBLET", ["L1#far/v1"])])


def test_alle_paastande_om_en_ny_hoerer_til_delen_nye():
    l = liste(post("far", gift=[aegte("Eva", sted="Prøveby")]), post("e", "Eva", sted="Andenstad", koen="kvinde", gift=[aegte("Far")]))
    p1, b1, _ = kaede(FAR, l, l, {"POSTERNE_ER_UENIGE_FOEDSEL": "modstrid"}, {}, [("L1#far/v1", "L1#e"), ("L2#far/v1", "L2#e")])
    assert {d: {r.get("noegle") for r in v} for d, v in pa.dele_i(p1).items()} == {"bekraeftet": {"L1#far", "L1#e/v1"}, "nye": {None}}


# --- det, arket viser (#883)

def celler(h, art):
    """(bogen, vi har) i rækkerne om én slags oplysning."""
    return re.findall(rf"<td>{art}</td><td>([^<]*)</td><td>([^<]*)", h)


def test_den_vielse_der_er_i_modstrid_er_den_der_vises():
    l = liste(post("far", gift=[aegte("Ida", "1960-06-06"), aegte("Eva", "1975-05-05")]), post("e", "Eva", koen="kvinde", gift=[aegte("Far", "1976-07-07")]))
    p, e = alt(l, FAR, samme=[("L1#far/v2", "L1#e")])
    assert [k["grund"] for k in p["kort"]] == ["POSTERNE_ER_UENIGE_VIELSE"]
    assert ("1976-07-07", "1975-05-05") in celler(pa.byg_ark(p, e, FAR), "Vielse")
    p, e = alt(liste(post("far", gift=[G1, aegte("Ny", "1986-01-01")])), TO)
    h = pa.byg_ark(p, e, TO)
    assert ("1986-01-01", "1985-01-01") in celler(h, "Vielse") and "<p>Far (" in h and ") og Ny (" in h


def test_sognet_vises_paa_begge_sider():
    b = basis(person("far", sted="Prøveby"))
    b["personer"][0]["noder"][0]["foedsel"]["sogn"] = "Nørre Prøve"
    p, e = alt(liste(post("far", sted="Prøveby", sogn="Vester Anden")), b)
    d = b["personer"][0]["noder"][0]["foedsel"]["raa"]
    assert celler(pa.byg_ark(p, e, b), "Fødsel") == [(f"{d}, Prøveby, sogn: Vester Anden", f"{d}, Prøveby, sogn: Nørre Prøve")]


def test_et_sted_der_er_trykt_som_sst_vises_med_sin_betydning():
    l = liste(post("far", sted="sst."))
    l["poster"][0]["foedsel"]["sted_udledt"] = "Andenstad"
    b = basis(person("far", sted="Prøveby"))
    p, e = alt(l, b)
    assert "sst. (dvs. Andenstad)" in pa.byg_ark(p, e, b)


@pytest.mark.parametrize("foerst,saa", [("1975-05-05", "1976-07-07"), ("1975", "1975-05-05")])
def test_begge_posters_vielse_staar_i_delen_nye_naar_begge_skrives(foerst, saa):
    l = liste(post("far", gift=[aegte("Eva", foerst)]), post("e", "Eva", koen="kvinde", gift=[aegte("Far", saa)]))
    kob = [("L1#far/v1", "L1#e")]
    p, _ = alt(l, FAR, samme=kob)
    p, e = alt(l, FAR, {k["id"]: {"valg": "modstrid"} for k in p["kort"]}, kob)
    assert [d for u, d in zip(p["paastande"], pa.oplysningernes_dele(p)) if u["type"] == "vielse"] == ["nye", "nye"]
    assert f"<td>{foerst}; {saa}</td>" in pa.byg_ark(p, e, FAR)


def test_listens_egen_anden_post_ligner_ikke_vores():
    l = liste(post("far", stilling=["smed"]), post("a", noter=[_person("Far", stilling=["smed"]), _person("Mor")]))
    p, e = alt(l, basis(person("far", gift=[hustru("Mor")], boern=(2, 2)), person("a")))
    h = pa.byg_ark(p, e, basis(person("far", gift=[hustru("Mor")], boern=(2, 2)), person("a")))
    assert re.findall(r"<td>Stilling</td><td>smed</td><td>(.*?)</td>", h) == ["", "smed<br><small>Listens anden post</small>"]
    assert h.count("Listens anden post") == 1


def test_et_kort_om_en_kendt_naevner_personen_en_gang():
    b, l = basis(person("anton carl", foedt="1950-01-02")), liste(post("c", "Anton", foedt="1955-05-05"))
    kob = [("L1#c", "S#I-1")]
    p, e = alt(l, b, samme=kob)
    assert "<p>Anton carl (1950-01-02)</p>" in pa.byg_ark(p, e, b)
    # et gammelt svar om en anden kobling nævner både posten og den, svaret gjaldt
    b = basis(person("anton", foedt="1950-01-02"), person("bo", foedt="1955-05-05"))
    p, e = alt(liste(post("c", "Carl", foedt="1955-05-05")), b, {"MODSTRID_NAVN:L1#c+S#I-1": {"valg": "modstrid"}}, [("L1#c", "S#I-2")])
    assert "<td>Carl (1955-05-05) · Anton (1950-01-02)</td>" in pa.byg_ark(p, e, b)


def test_de_fravalgte_staar_i_arket_uden_godkendelse():
    b = basis(person("far"), person("anton"))
    b["fravalgte"] = [b["personer"].pop(1)]
    p, e = alt(liste(post("far"), post("anton", foraelder="far"), post("x")), b, {"UDEN_BAAND:L1#x": {"valg": "ikke_oprettet"}})
    h = pa.byg_ark(p, e, b)
    afsnit = h.split("<h2>Oprettes ikke: 2</h2>")[1].split("<h2>")[0]
    assert "Anton (" in afsnit and "tidligere liste" in afsnit and "X (" in afsnit and "data-del" not in afsnit


@pytest.mark.parametrize("valg,ord_", [("uden_slaegt", "Nej, uden slægt"), ("kun_oplysning", "Nej, lad det blive i bogens tekst")])
def test_alle_svar_vises_med_spoergsmaal_og_svar_i_ord(valg, ord_):
    b = basis(person("mor", koen="kvinde"))
    l = liste(post("mor", koen="kvinde", gift=[aegte("Eva Fremmed")]), post("a", "Anton", foraelder="mor"))
    k, = alt(l, b)[0]["kort"]
    p, e = alt(l, b, {k["id"]: {"valg": valg}})
    h = pa.byg_ark(p, e, b)
    afsnit = h.split("<h2>Dine svar: 1</h2>")[1].split("<h2>")[0]
    assert pa.spoergsmaal("SLAEGT_IKKE_GENNEM_FAREN") in afsnit and "Anton (" in afsnit and "Mor (" in afsnit and ord_ in afsnit
    assert 'data-del="besvaret"' not in h       # svar om personer og familier godkendes under de nye


def test_svar_der_peger_paa_en_familie_naevner_parret():
    p, _ = alt(liste(post("far", gift=[G1, G2]), post("a", foraelder="far")), TO)
    p, e = alt(liste(post("far", gift=[G1, G2]), post("a", foraelder="far")), TO, {p["kort"][0]["id"]: {"valg": "familie", "vaerdi": "S#I-1/v2"}})
    assert re.search(r"Familien: Far \([^)]*\) og Ny \(", pa.byg_ark(p, e, TO).split("<h2>Dine svar")[1])


def test_overfloedige_svar_staar_oeverst_med_tekst():
    svar = {"UDEN_BAAND:L1#a": {"valg": "ikke_oprettet"}, "NYT_BAAND_TIL_KENDT:L9#væk+S#I-1": {"valg": "godkend"},
            "MODSTRID_VIELSE:S#I-1/v1": {"valg": "modstrid"}, "GAMMEL_GRUND:L1#a": {"valg": "noget"}}
    p, e = alt(liste(post("far", gift=[G1]), post("a", "Anton", foraelder="far")), PAR, svar)
    h = pa.byg_ark(p, e, PAR)
    afsnit = h.split("4 tidligere svar gælder ikke længere")[1].split("<h2>")[0]
    assert "Anton (" in afsnit and "Opret ikke personen" in afsnit and "Far (" in afsnit and "Mor (" in afsnit
    assert h.index("4 tidligere svar") < h.index("<ul>")


def test_alt_fra_bogen_og_basis_er_tekst():
    b = basis(person("far", foedt="1950-01-02"), person("anton", foedt="1960-01-02", titler=["<b>titel"], gift=[hustru("<b>Kone")]))
    b["personer"][0]["noder"][0]["navn"], b["personer"][1]["noder"][0]["navn"] = "Far <b>Vores", "Anton <b>"
    b["fravalgte"] = [{"id": "S#I-9", "noder": [b["personer"][0]["noder"][0] | {"id": "S#I-9", "navn": "<b>Fravalgt", "foedsel": {}, "vielser": []}]}]
    l = liste(post("far", "Far <b>Bogens", foedt="1950-01-03", sted="<b>by", sogn="<b>sogn", gift=[aegte("Eva <b>Ny", viet_sted="<b>by")], tekst="<b>tekst"),
              post("a", "Børge <b>", foedt="1960-01-02", foraelder="far", stilling=["<b>smed"]), post("x", "X <b>x", stilling=["%SUM%", "%KROP%"]))
    kob = [("L1#far", "S#I-1")]
    p, e = alt(l, b, samme=kob)
    h = pa.byg_ark(p, e, b)
    assert "Vi har: Anton" in h and "&lt;b&gt;titel" in h and "&lt;b&gt;Kone" in h and "<b>" not in h
    assert "Samme person som: Anton &lt;b&gt;" in h
    valg = {"UDEN_BAAND": "ikke_oprettet", "MULIGT_TRAEF": "ny"}
    svar = {k["id"]: {"valg": valg.get(k["grund"], "modstrid")} for k in p["kort"]} | {"<b>:L1#far+<b>": {"valg": "<b>"}}
    p, _ = alt(l, b, svar, kob)
    h = pa.byg_ark(p, e, b)
    assert p["kort"] == [] and "Stilling: &lt;b&gt;smed" in h and h.count("Børge &lt;b&gt;") == 3      # svaret, personen og barnet
    assert "<b>" not in h and "Oprettes ikke" in h and h.count(p["plan_sha256"]) == 1
    p, _ = alt(l, b, {"UDEN_BAAND:L1#x": {"valg": "ny"}}, kob)
    assert "%SUM%; Stilling: %KROP%" in pa.byg_ark(p, e, b)


def test_hvert_valg_har_en_tekst():
    kald = [n for n in ast.walk(ast.parse(open(pt.__file__, encoding="utf-8").read()))
            if isinstance(n, ast.Call) and getattr(n.func, "id", "") == "_spoerg"]
    valg = {x.value for n in kald for x in ast.walk(n.args[4]) if isinstance(x, ast.Constant) and isinstance(x.value, str) and not x.value.isupper()}
    valg.update(pt.tillaegsvalg("FAMILIE_MED_EN_PARTNER"))
    assert len(kald) > 10 and len(valg) > 12 and valg <= set(pa._VALG)

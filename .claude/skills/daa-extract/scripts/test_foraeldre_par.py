from __future__ import annotations

import foraeldre_par as fp


def _pl(key, nr, *, slaegt="testslaegt-a", linje="I", gen=1, kuld=None, gennem=None):
    return {"record_key": key, "slaegt_slug": slaegt, "entry_code": linje,
            "printed_number": nr, "generation_local": gen, "generation_global": gennem, "kuld_label": kuld}


def _ref(**kw):
    ref = {"count": None, "sex": None, "uncertain": False, "gen_local": None, "gen_through": None,
           "section": None, "nr_from": 5, "nr_to": 5}
    ref.update(kw)
    if "count" not in kw and ref["nr_from"] is not None:
        # relation_child_ref returnerer altid count; realistisk standard = intervallets længde
        ref["count"] = ref["nr_to"] - ref["nr_from"] + 1
    return ref


def _kl(key, ref):
    return {"record_key": key, "occurrence_id": "occ-" + key, "char_from": 10, "char_to": 60, "ref": ref}


def _eksport(*, klausuler=(), placeringer=(), s3_navne=()):
    return {"klausuler": list(klausuler), "placeringer": list(placeringer), "s3_navne": list(s3_navne)}


def _navn(key, fornavn):
    return {"predicate": "person.name", "interpretation_key": None, "record_key": key, "fornavn": fornavn}


def _rel(pred, key, fornavn, usikker=False):
    return {"predicate": pred, "interpretation_key": "i-" + key + fornavn, "record_key": key,
            "fornavn": fornavn, "usikker": usikker}


def _par_set(res):
    return {(p["child"], p["parent"]) for p in res["par"]}


def _grunde(res):
    return sorted(u["grund"] for u in res["uparret"])


def test_klausul_interval_giver_par():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=6, count=2))],
        placeringer=[_pl("far", "4", gen=1), _pl("b5", "5", gen=2), _pl("b6", "6", gen=2), _pl("b7", "7", gen=2)])
    res = fp.udled_par(e)
    assert _par_set(res) == {("b5", "far"), ("b6", "far")}
    assert all(p["kilde"] == "klausul" and p["konfidens"] == "sikker" for p in res["par"])
    assert res["uparret"] == []


def test_klausul_kuld_romertal():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5, section="II"))],
        placeringer=[_pl("far", "4"), _pl("b5", "5", kuld="II")])
    res = fp.udled_par(e)
    assert _par_set(res) == {("b5", "far")}
    assert res["par"][0]["kuld"] == "II"


def test_klausul_linjeromertal_accepteres():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5, section="III"))],
        placeringer=[_pl("far", "4", linje="III"), _pl("b5", "5", linje="III", kuld=None)])
    res = fp.udled_par(e)
    assert _par_set(res) == {("b5", "far")}
    assert res["par"][0]["kuld"] is None


def test_klausul_sektion_uenig_uparret():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5, section="IX"))],
        placeringer=[_pl("far", "4", linje="I"), _pl("b5", "5", linje="I", kuld="II")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["sektion_uenig"]


def test_klausul_antal_afviger_uparret():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=6, count=3))],
        placeringer=[_pl("far", "4"), _pl("b5", "5"), _pl("b6", "6")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["antal_afviger"]
    n = res["uparret"][0]["noegle"]
    assert n["record_key"] == "far" and sorted(n["boern"]) == ["b5", "b6"]


def test_klausul_ulaeselig():
    e = _eksport(klausuler=[_kl("far", _ref(nr_from=None, nr_to=None))], placeringer=[_pl("far", "4")])
    res = fp.udled_par(e)
    assert _grunde(res) == ["klausul_ulaeselig"]
    e2 = _eksport(klausuler=[_kl("far", None)], placeringer=[_pl("far", "4")])
    assert _grunde(fp.udled_par(e2)) == ["klausul_ulaeselig"]


def test_klausul_ingen_boern_i_linjen_er_ingen_match():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5))],
        placeringer=[_pl("far", "4", linje="I"), _pl("b5", "5", linje="II")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["ingen_match"]


def test_linjer_adskilles_paa_slaegt():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5))],
        placeringer=[_pl("far", "4"), _pl("b5", "5"), _pl("x5", "5", slaegt="testslaegt-b")])
    assert _par_set(fp.udled_par(e)) == {("b5", "far")}


def test_foraelder_uden_placering_uparret():
    e = _eksport(klausuler=[_kl("far", _ref(nr_from=5, nr_to=5))], placeringer=[_pl("b5", "5")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["foraelder_uden_placering"]


def test_ikke_numerisk_label_springes_over():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=6))],
        placeringer=[_pl("far", "4"), _pl("bx", "5a"), _pl("b6", "6")])
    res = fp.udled_par(e)
    # count = 2, men kun ét numerisk barn i intervallet -> antal_afviger, ingen par, ingen undtagelse
    assert res["par"] == []
    assert _grunde(res) == ["antal_afviger"]
    # ikke-numerisk forælderlabel giver heller ingen fejl i navnematch
    e2 = _eksport(
        placeringer=[_pl("far", "a"), _pl("b", "7")],
        s3_navne=[_navn("b", "karl"), _rel("relation.child", "far", "karl")])
    assert fp.udled_par(e2)["par"] == []


def test_uncertain_giver_sandsynlig():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5, uncertain=True))],
        placeringer=[_pl("far", "4"), _pl("b5", "5")])
    assert fp.udled_par(e)["par"][0]["konfidens"] == "sandsynlig"


def test_koen_fra_klausul():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=6, sex="kvinde"))],
        placeringer=[_pl("far", "4"), _pl("b5", "5"), _pl("b6", "6")])
    assert {p["koen"] for p in fp.udled_par(e)["par"]} == {"kvinde"}
    e2 = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5))],
        placeringer=[_pl("far", "4"), _pl("b5", "5")])
    assert fp.udled_par(e2)["par"][0]["koen"] is None


def test_navnematch_et_par():
    e = _eksport(
        placeringer=[_pl("far", "4"), _pl("b5", "5"), _pl("b6", "6")],
        s3_navne=[_navn("b5", "anna"), _navn("b6", "bo"), _rel("relation.child", "far", "anna")])
    res = fp.udled_par(e)
    assert res["par"] == [{"child": "b5", "parent": "far", "kilde": "navn", "koen": None,
                           "konfidens": "sikker", "kuld": None}]


def test_navnematch_tvetydig_intet_par():
    e = _eksport(
        placeringer=[_pl("far", "4"), _pl("b5", "5"), _pl("b6", "6")],
        s3_navne=[_navn("b5", "anna"), _navn("b6", "anna"), _rel("relation.child", "far", "anna")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["flere_match"]


def test_navnematch_ingen_match():
    e = _eksport(
        placeringer=[_pl("far", "4"), _pl("b5", "5")],
        s3_navne=[_navn("b5", "anna"), _rel("relation.child", "far", "zed")])
    assert _grunde(fp.udled_par(e)) == ["ingen_match"]


def test_navnematch_kun_senere_numre():
    # barnet (anna) staar paa et tidligere nummer end »forælderen« -> intet par
    e = _eksport(
        placeringer=[_pl("far", "4"), _pl("tidlig", "2")],
        s3_navne=[_navn("tidlig", "anna"), _rel("relation.child", "far", "anna")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["ingen_match"]


def test_parent_navnematch_kun_tidligere_numre():
    e = _eksport(
        placeringer=[_pl("barn", "6"), _pl("far", "4"), _pl("senere", "9")],
        s3_navne=[_navn("far", "karl"), _navn("senere", "karl"), _rel("relation.parent", "barn", "karl")])
    res = fp.udled_par(e)
    assert res["par"] == [{"child": "barn", "parent": "far", "kilde": "navn", "koen": None,
                           "konfidens": "sikker", "kuld": None}]


def test_navnematch_foldning():
    e = _eksport(
        placeringer=[_pl("far", "4"), _pl("b5", "5")],
        s3_navne=[_navn("b5", "Åse Marie"), _rel("relation.child", "far", " åSE ")])
    assert _par_set(fp.udled_par(e)) == {("b5", "far")}


def test_klausul_og_navn_dedupliceres():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5, sex="mand"))],
        placeringer=[_pl("far", "4"), _pl("b5", "5")],
        s3_navne=[_navn("b5", "anna"), _rel("relation.child", "far", "anna")])
    res = fp.udled_par(e)
    assert len(res["par"]) == 1
    assert res["par"][0]["kilde"] == "klausul" and res["par"][0]["koen"] == "mand"


def test_navnepar_afvist_af_klausul():
    # klausulen afviser (sektion_uenig); barnets relation.parent-navn peger paa samme forælder -> intet par
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5, section="IX"))],
        placeringer=[_pl("far", "4"), _pl("b5", "5", kuld="II")],
        s3_navne=[_navn("far", "karl"), _rel("relation.parent", "b5", "karl")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["klausul_afviste", "sektion_uenig"]


def test_barn_med_to_foraeldre_uparret():
    # A's klausul giver K; søskende B's relation.child-navn finder også K
    e = _eksport(
        klausuler=[_kl("a", _ref(nr_from=7, nr_to=7))],
        placeringer=[_pl("a", "4"), _pl("b", "5"), _pl("k", "7")],
        s3_navne=[_navn("k", "anna"), _rel("relation.child", "b", "anna")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["flere_foraeldre"]
    assert res["uparret"][0]["noegle"] == {"barn": "k", "foraeldre": ["a", "b"]}


def test_navnepar_usikker_sandsynlig():
    e = _eksport(
        placeringer=[_pl("far", "4"), _pl("b5", "5")],
        s3_navne=[_navn("b5", "anna"), _rel("relation.child", "far", "anna", usikker=True)])
    assert fp.udled_par(e)["par"][0]["konfidens"] == "sandsynlig"


def test_relationsord_ignoreres():
    e = _eksport(
        placeringer=[_pl("far", "4"), _pl("b5", "5")],
        s3_navne=[_navn("b5", "Datter"), _rel("relation.child", "far", "Døtre"),
                  _rel("relation.parent", "b5", "sønnen")])
    res = fp.udled_par(e)
    assert res["par"] == [] and res["uparret"] == []


def test_foldning_uafhaengig_af_locale():
    assert fp.fold_fornavn("(Åse,") == "åse"
    assert fp.fold_fornavn("ÅSE") == fp.fold_fornavn("åse")
    assert fp.fold_fornavn("123") is None


def test_barn_uden_placering_navnesti():
    e = _eksport(placeringer=[_pl("far", "4")],
                 s3_navne=[_rel("relation.parent", "barn", "karl")])
    assert _grunde(fp.udled_par(e)) == ["barn_uden_placering"]


def test_relation_parent_flere_match():
    e = _eksport(
        placeringer=[_pl("f1", "3"), _pl("f2", "4"), _pl("barn", "6")],
        s3_navne=[_navn("f1", "karl"), _navn("f2", "karl"), _rel("relation.parent", "barn", "karl")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["flere_match"]


def test_sektion_lig_linje_barn_med_andet_kuld():
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5, section="III"))],
        placeringer=[_pl("far", "4", linje="III"), _pl("b5", "5", linje="III", kuld="II")])
    res = fp.udled_par(e)
    assert _par_set(res) == {("b5", "far")}
    assert res["par"][0]["kuld"] is None


def test_foraelderens_eget_nummer_i_interval():
    # far (nr 4) staar i intervallet 4-5, men er aldrig sit eget barn. Som relation_child_rule's H5_nr (schema.sql:
    # børnenes numre i linjen = intervallet) mangler nummer 4 blandt børnene: hele klausulen afvises.
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=4, nr_to=5, count=1))],
        placeringer=[_pl("far", "4"), _pl("b5", "5")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["interval_hul"]
    assert res["uparret"][0]["noegle"]["boern"] == ["b5"]


def test_blandet_kuld_ingen_delpar():
    # Klausulen siger kuld II; b5 er i kuld II, b6 i kuld III: ingen delpar, hele klausulen er sektion_uenig.
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=6, section="II"))],
        placeringer=[_pl("far", "4"), _pl("b5", "5", kuld="II"), _pl("b6", "6", kuld="III")],
        s3_navne=[_navn("far", "karl"), _rel("relation.parent", "b5", "karl")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["klausul_afviste", "sektion_uenig"]
    assert next(u for u in res["uparret"] if u["grund"] == "sektion_uenig")["noegle"]["boern"] == ["b5", "b6"]


def test_interval_hul_ingen_par():
    # Intervallet 2-4 med antal 2: posterne 2 og 4 findes, 3 mangler. Antallet passer, men intervallet har et hul.
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=2, nr_to=4, count=2))],
        placeringer=[_pl("far", "1"), _pl("b2", "2", gen=2), _pl("b4", "4", gen=2)],
        s3_navne=[_navn("far", "karl"), _rel("relation.parent", "b4", "karl")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["interval_hul", "klausul_afviste"]
    assert next(u for u in res["uparret"] if u["grund"] == "interval_hul")["noegle"]["boern"] == ["b2", "b4"]


def test_interval_dublet_ingen_par():
    # To poster med samme nummer i intervallet er heller ikke intervallet (H5_nr sammenligner listen af numre).
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=2, nr_to=3, count=None))],
        placeringer=[_pl("far", "1"), _pl("b2", "2"), _pl("x2", "2"), _pl("b3", "3")])
    res = fp.udled_par(e)
    assert res["par"] == [] and _grunde(res) == ["interval_hul"]


def test_klausul_slaegtled_uenig_ingen_par():
    # Klausulen siger fjerde slægtled; forælderen står i første, barnet i andet: ingen par.
    e = _eksport(
        klausuler=[_kl("far", _ref(nr_from=5, nr_to=5, gen_local=4))],
        placeringer=[_pl("far", "4", gen=1), _pl("b5", "5", gen=2)],
        s3_navne=[_navn("far", "karl"), _rel("relation.parent", "b5", "karl")])
    res = fp.udled_par(e)
    assert res["par"] == []
    assert _grunde(res) == ["klausul_afviste", "slaegtled_uenig"]
    # Siger klausulen andet slægtled, er parret i orden.
    e["klausuler"] = [_kl("far", _ref(nr_from=5, nr_to=5, gen_local=2))]
    assert _par_set(fp.udled_par(e)) == {("b5", "far")}


def test_gennem_slaegtled_uenig_ingen_par():
    # Klausulen siger gennemgående femte slægtled; barnet står i gennemgående tredje (og et andet uden angivelse).
    for gennem in (3, None):
        e = _eksport(
            klausuler=[_kl("far", _ref(nr_from=5, nr_to=6, gen_local=2, gen_through=5))],
            placeringer=[_pl("far", "4", gen=1, gennem=4), _pl("b5", "5", gen=2, gennem=5),
                         _pl("b6", "6", gen=2, gennem=gennem)])
        res = fp.udled_par(e)
        assert res["par"] == [] and _grunde(res) == ["slaegtled_uenig"], gennem
    e["placeringer"][2]["generation_global"] = 5
    assert _par_set(fp.udled_par(e)) == {("b5", "far"), ("b6", "far")}


def test_placeringer_fra_preview():
    prev = {"elementer": [
        {"dependency_class": "header", "grundlag": {"x": 1}},
        {"dependency_class": "record_placement",
         "grundlag": {"source_record_key": "r1", "slaegt_slug": "s", "entry_code": "I",
                      "printed_number": "12", "generation_local": 3, "generation_global": 4,
                      "kuld_label": "II", "section_path": []}}]}
    assert fp.placeringer_fra_preview(prev) == [
        {"record_key": "r1", "slaegt_slug": "s", "entry_code": "I", "printed_number": "12",
         "generation_local": 3, "generation_global": 4, "kuld_label": "II"}]


def test_heltal_label_regnes_numerisk():
    assert fp._tal(7) == 7 and fp._tal(0) == 0
    assert fp._tal(True) is None and fp._tal(-1) is None and fp._tal("x") is None
    res = fp.udled_par(_eksport(klausuler=[_kl("a", _ref(nr_from=2, nr_to=2))],
                                placeringer=[_pl("a", 1, gen=1), _pl("b", 2, gen=2)]))
    assert res["par"][0]["child"] == "b"

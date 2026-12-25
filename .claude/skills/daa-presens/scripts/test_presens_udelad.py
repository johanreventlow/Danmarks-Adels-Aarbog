"""Alle personer her er opdigtede (repoet er offentligt)."""
import json
import re
import unicodedata

import pytest

import presens_basis as pb
import presens_eksport as pe
import presens_tillaeg as pt
import presens_tillaeg_ark as pa
import presens_udelad as pu
from test_presens_tillaeg import (FAR, G1, NAVNE, PAR, TO, _fil, _godkend, _koer, _sammenlign, aegte, af, hustru, kort, liste,
                                  opdeling, person, plan, post, stamtavle)

VIELSE = "g. 1976-03-04 m. Mor Prøvine, f. 1955-09-09."
MOR = aegte("Mor Prøvine", "1976-03-04", foedt="1955-09-09")
LISTE = liste(post("a", "Annine Oda", foraelder="far", foedt="1981-02-03", tekst="f. 1981-02-03.", bopael="Hemmelig Allé 7"),
              post("far", foedt="1950-01-01", gift=[MOR], tekst=f"f. 1950-01-01, {VIELSE}"),
              post("b", "Bodil", foraelder="far", foedt="1983-05-06", tekst="f. 1983-05-06."))
A, FARP, BODIL, MORN = "L1#a", "L1#far", "L1#b", "L1#far/v1"


def eksport_af(res=LISTE):
    return pe.eksport(res) | {"pdf_sha256": "0"}


def valg(ud=None, **kw):
    ud = ud or eksport_af()
    return {"format": pu.FORMAT, "udgave": ud["udgave"], "tekst_sha256": ud["tekst_sha256"], "poster": [], "personer": [],
            "stykker": {}, "daekkede": {}} | kw


def fjern(res=LISTE, set_efter=(), **kw):
    ud = eksport_af(res)
    return pu.udelad(ud, valg(ud, **kw), set_efter, NAVNE)


def post_i(ud, noegle):
    return next(p for p in ud["poster"] if p["record_key"] == noegle)


def stykke(ud, noegle, del_):
    fra = post_i(ud, noegle)["tekst"].index(del_)
    return [fra, fra + len(del_)]


def uden_vielsen(**kw):
    return {"personer": [MORN], "stykker": {FARP: [stykke(eksport_af(), FARP, VIELSE)]}} | kw


def test_posten_og_dens_relationer_er_vaek():
    ud = fjern(poster=[A])
    assert [p["record_key"] for p in ud["poster"]] == [FARP, BODIL]
    assert not [r for r in ud["relationer"] if A in (r["fra"], r["til"])]
    assert "Annine" not in json.dumps(ud, ensure_ascii=False)
    assert ud["udeladt"] == {"poster": [A], "personer": [A], "valgte": [A], "foer_sha256": pt.kontrolsum(eksport_af())}
    assert fjern(personer=[A]) == ud                    # en person med egen post: hele posten
    assert fjern() == eksport_af()                      # intet valgt: intet ændret


def test_omtale_i_andens_post_fjernes_og_posten_bliver():
    with pytest.raises(pe.EksportFejl, match=f"GENNEMSYN:{FARP}$"):      # teksten skal altid ses, når der er klippet i den
        fjern(**uden_vielsen())
    ud = fjern(set_efter=[FARP], **uden_vielsen())
    assert "[udeladt]" in post_i(ud, FARP)["tekst"]
    assert [q["noegle"] for q in post_i(ud, FARP)["personer"]] == [FARP]
    tekst = json.dumps(ud, ensure_ascii=False)
    assert not any(x in tekst for x in ("Prøvine", "1976", "1955"))


def test_udeladt_foraelder_og_egen_post_tager_de_kun_naevnte_med():
    res = liste(post("a", gift=[aegte("Eva Nord")]), post("far"))
    ud = fjern(res, poster=["L1#a"])
    assert ud["udeladt"]["personer"] == ["L1#a", "L1#a/v1"] and ud["relationer"] == []


def test_person_hvis_ord_staar_tilbage_standser():      # stykket er for kort
    kort_ = stykke(eksport_af(), FARP, "g. 1976-03-04")
    with pytest.raises(pe.EksportFejl, match=f"UDELADT_STAAR_STADIG:FULDT_NAVN:{FARP}"):
        fjern(personer=[MORN], stykker={FARP: [kort_]})
    for del_ in ("Mor Prøvine", "g. 1976-03-04 m. Mor Prøvine"):       # vielsesdatoen eller fødselsdatoen står tilbage
        with pytest.raises(pe.EksportFejl, match=f"UDELADT_STAAR_STADIG:DATO:{FARP}"):
            fjern(set_efter=[FARP], personer=[MORN], stykker={FARP: [stykke(eksport_af(), FARP, del_)]})


def test_begges_faelles_dato_skal_tages_med_i_stykket():
    res = liste(post("far", foedt="1955-09-09", gift=[MOR], tekst=f"f. 1955-09-09, {VIELSE}"))
    kw = {"personer": [MORN], "stykker": {FARP: [stykke(eksport_af(res), FARP, "g. 1976-03-04 m. Mor Prøvine")]}}
    with pytest.raises(pe.EksportFejl, match="STYKKE:L1#far"):       # hendes egen dato står halvt tilbage
        fjern(res, [FARP], **kw)
    hele = {"personer": [MORN], "stykker": {FARP: [stykke(eksport_af(res), FARP, VIELSE)]}}
    assert fjern(res, [FARP], **hele)


def test_find_stykker_afviser_en_eksport_hvor_nogen_er_ude():
    with pytest.raises(pe.EksportFejl, match="UDELAD_ALLEREDE_UDELADT"):
        pu.find_stykker(fjern(poster=[A]), MORN)


def test_faelles_fornavn_kan_godkendes_men_ikke_det_fulde_navn():
    res = liste(post("a", "Anna Oda", foraelder="far"), post("b", "Bo", foraelder="far", tekst="Bo. Boede hos Anna."))
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        fjern(res, poster=["L1#a"])
    assert fjern(res, ["L1#b"], poster=["L1#a"])
    for anden in ("Anna Oda", "Anna\nOda Prøve", "Anna Odas"):
        res = liste(post("a", "Anna Oda", foraelder="far"), post("b", "Bo", foraelder="far", tekst=f"Hos {anden}."))
        with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:L1#b"):
            fjern(res, ["L1#b"], poster=["L1#a"])


def test_det_andre_med_egen_post_selv_hedder_er_intet_fund():
    # c har fornavnet, og b er en navnebror; hans fulde navn skal der siges god for
    res = liste(post("a", "Anna Oda", foraelder="far", foedt="1981-02-03"), post("b", "Anna Oda", foraelder="far", foedt="1983-05-06"),
                post("c", "Anna", foraelder="far", foedt="1985-06-07"))
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:L1#b$"):
        fjern(res, poster=["L1#a"])
    ud = eksport_af(res)
    assert len(pu.udelad(ud, valg(ud, poster=["L1#a"]), (), NAVNE, ["L1#b"])["poster"]) == 3


@pytest.mark.parametrize("hvor", ["foraelder", "aegtefaelle"])
def test_den_slettede_i_en_andens_post_forklarer_ikke_sig_selv(hvor):
    nord = aegte("Eva Nord", foedt="1957-07-07")
    res = liste(post("eva", "Eva Nord", foedt="1957-07-07"), post("far", gift=[nord] if hvor == "aegtefaelle" else []),
                post("b", "Bo", tekst="Søn af Eva Nord."))
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:L1#b" + (",L1#far" if hvor == "aegtefaelle" else "")):
        fjern(res, ["L1#b", "L1#far"], poster=["L1#eva"])


def test_et_fornavn_hos_en_kun_naevnt_skal_ses_efter():      # hun kan være den slettede under et kortere navn
    res = liste(post("eva", "Eva Marie", foraelder="b"), post("b", "Bo"), post("c", "Carl", gift=[aegte("Eva Nord")]))
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#c$"):
        fjern(res, poster=["L1#eva"])


@pytest.mark.parametrize("type_", ["til", "orden", "stilling", "fødsel"])
def test_et_fuldt_navn_i_et_andet_felt_standser_altid(type_):
    ud = eksport_af(liste(post("a", "Anna Oda", foraelder="far"), post("b", "Anna Oda", foraelder="far")))
    b = post_i(ud, "L1#b")
    b["personer"][0]["paastande"].append({"type": type_, "trykt": "med Anna Oda", "vaerdi": "med Anna Oda", "sted": "Anna Oda", "grundlag": "ordret"})
    b["tekst"] = "Bo."
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:L1#b"):
        pu.udelad(ud, valg(ud, poster=["L1#a"]), ["L1#b"], NAVNE)


def test_et_navn_skjuler_ikke_en_dato():
    ud = eksport_af(liste(post("far", foedt="1950-01-01", gift=[MOR], tekst=f"f. 1950-01-01, {VIELSE}")))
    fra, til = stykke(ud, FARP, VIELSE)
    ud["poster"][-1]["tekst"] += " Mor Prøvine, f. 1955-09-09"
    with pytest.raises(pe.EksportFejl, match=f"DATO:{FARP}"):
        pu.udelad(ud, valg(ud, personer=[MORN], stykker={FARP: [[fra, til]]}), [FARP], NAVNE, [FARP])


def test_et_halvt_stykke_standser():
    ud = eksport_af()
    fra, til = stykke(ud, FARP, VIELSE)
    halvt = post_i(ud, FARP)["tekst"].index("1955-09-09") + 4
    assert fra < halvt < til
    with pytest.raises(pe.EksportFejl, match=f"STYKKE:{FARP}"):
        pu.udelad(ud, valg(ud, personer=[MORN], stykker={FARP: [[fra, halvt]]}), [FARP], NAVNE)


@pytest.mark.parametrize("navn,skrevet", [("Annemarie Oda", "Anne-Marie Oda"), ("Anne-Marie Oda", "Annemarie Oda"),
                                          ("Anna Oda", "A n n a  O d a")])
def test_bindestreg_og_spatiering_skjuler_ikke_navnet(navn, skrevet):
    res = liste(post("a", navn, foraelder="far"), post("b", "Bo", foraelder="far", tekst=f"Hos {skrevet}."))
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:L1#b"):
        fjern(res, ["L1#b"], poster=["L1#a"])


@pytest.mark.parametrize("res,ude,hvor", [
    # en, der kun er nævnt, kan være den slettede; hendes navn står også i postens tekst
    (liste(post("a", "Eva Marie", foedt="1981-02-03"), post("c", "Carl", foedt="1983-05-06", gift=[aegte("Eva Nord")], tekst="g. m. Eva Nord.")), "L1#a", "L1#c"),
    # navnet står en gang mere, end ejeren selv hedder det
    (liste(post("a", "Annine Oda", foedt="1981-02-03"), post("b", "Annine", foedt="1983-05-06", tekst="Opkaldt efter Annine.")), "L1#a", "L1#b"),
    # to poster kan være den samme, når de er født samme dag
    (liste(post("a", "Annine", foedt="1981-02-03"), post("b", "Annine", foedt="1981-02-03", tekst="f. 1981-02-03.")), "L1#a", "L1#b"),
    (liste(post("a", "Annine", foedt="1981-02-03"), post("b", "Annine", foedt="1981", tekst="f. 1981.")), "L1#a", "L1#b")])
def test_det_ejeren_ikke_selv_forklarer_skal_ses_efter(res, ude, hvor):
    with pytest.raises(pe.EksportFejl, match=f"GENNEMSYN:{hvor}$"):
        fjern(res, poster=[ude])
    assert fjern(res, [hvor], poster=[ude])


@pytest.mark.parametrize("a,b", [("1981-02-03", None), (None, "1983-05-06"), (None, None)])
def test_en_ukendt_foedselsdato_viser_ikke_at_det_er_en_anden(a, b):
    ud = eksport_af(liste(post("a", "Annine", foedt="1981-02-03"), post("b", "Annine", foedt="1983-05-06")))
    v = valg(ud, poster=["L1#a"])
    assert pu.udelad(ud, v, (), NAVNE)          # to kendte, forskellige datoer: to mennesker
    for k, dato in (("L1#a", a), ("L1#b", b)):
        q = post_i(ud, k)["personer"][0]
        q["paastande"] = [x | {"date_min": x["date_min"] if dato else None, "date_max": x["date_max"] if dato else None}
                          if x["type"] == "fødsel" else x for x in q["paastande"]]
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        pu.udelad(ud, v, (), NAVNE)


def test_et_klip_i_prosa_skal_altid_ses_efter():
    res = liste(post("a", "Annine Oda", foedt="1981-02-03"), post("b", "Bo", foedt="1983-05-06", tekst="Tvilling: Annine Oda, skilt 3. okt."))
    kw = {"poster": ["L1#a"], "stykker": {"L1#b": [stykke(eksport_af(res), "L1#b", "Annine Oda")]}}
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        fjern(res, **kw)
    assert fjern(res, ["L1#b"], **kw)


def test_en_kun_naevnt_kan_ogsaa_have_sin_egen_post():
    res = liste(post("far", foedt="1950-01-01", gift=[aegte("Eva Nord")], tekst="g. m. Eva Nord."), post("b", "Eva", foedt="1957-07-07"))
    kw = {"personer": [MORN], "stykker": {FARP: [stykke(eksport_af(res), FARP, "g. m. Eva Nord")]}}
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        fjern(res, [FARP], **kw)


def test_skilsmissedatoen_hoerer_med_til_stykket_og_maa_ikke_staa_halvt():
    eva = aegte("Eva Nord", "1980-02-02", foedt="1957-07-07")
    res = liste(post("far", foedt="1950-01-01", gift=[eva], tekst="g. 1980-02-02 m. Eva Nord, f. 1957-07-07 (skilt 3. okt. 1990)."))
    ud = eksport_af(res)
    ud["relationer"] = [x | {"skilt_trykt": "3. okt. 1990"} if x["type"] == "ægteskab" else x for x in ud["relationer"]]
    tekst = post_i(ud, FARP)["tekst"]
    assert "3. okt. 1990" in [tekst[a:b] for a, b in pu.find_stykker(ud, MORN)[FARP]]
    fra, _ = stykke(ud, FARP, "g. 1980-02-02 m. Eva")
    _, til = stykke(ud, FARP, "skilt 3.")
    with pytest.raises(pe.EksportFejl, match=f"STYKKE:{FARP}"):
        pu.udelad(ud, valg(ud, personer=[MORN], stykker={FARP: [[fra, til]]}), [FARP], NAVNE)


def test_en_note_forklares_ikke_af_ejerens_navn():
    ud = eksport_af(liste(post("a", "Annine Oda", foedt="1981-02-03"), post("b", "Annine", foedt="1983-05-06")))
    v = valg(ud, poster=["L1#a"])
    assert pu.udelad(ud, v, (), NAVNE)
    post_i(ud, "L1#b")["rettelser"] = [{"felt": "x", "grund": "forvekslet med Annine"}]
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        pu.udelad(ud, v, (), NAVNE)


def test_en_skilsmissedato_fra_den_udeladte_skal_ses_efter():
    ud = eksport_af(liste(post("a", "Annine", foedt="1981-02-03", gift=[aegte("Hans Sønder")]),
                          post("b", "Bo", foedt="1983-05-06", tekst="Samme dag, 3. okt. 1990.")))
    v = valg(ud, poster=["L1#a"])
    assert pu.udelad(ud, v, (), NAVNE)
    ud["relationer"] = [r | {"skilt_trykt": "3. okt. 1990"} if r["type"] == "ægteskab" else r for r in ud["relationer"]]
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        pu.udelad(ud, v, (), NAVNE)


def test_mange_parenteser_goer_ikke_proeven_langsom():
    res = liste(post("a", "Anna Oda", foedt="1981-02-03", kaldenavn="Ninne"), post("b", "Bo", foedt="1983-05-06", tekst="Anna " + "(x) " * 200))
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        fjern(res, poster=["L1#a"])


@pytest.mark.parametrize("navn,skrevet", [("Annemarie", "Anne-Marie"), ("Anne-Marie", "Annemarie")])
def test_et_fornavn_med_eller_uden_bindestreg_skal_ses_efter(navn, skrevet):
    res = liste(post("a", navn, foraelder="far", foedt="1981-02-03"), post("b", "Bo", foraelder="far", foedt="1983-05-06", tekst=f"Hos {skrevet}."))
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        fjern(res, poster=["L1#a"])


def test_en_omtale_ud_over_navnebroderens_eget_navn_standser():
    res = liste(post("a", "Anna Oda", foraelder="far"),
                post("b", "Anna Oda", foraelder="far", tekst="Anna Oda, opkaldt efter Anna Oda."))
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:L1#b"):
        fjern(res, ["L1#b"], poster=["L1#a"])


def test_navnebror_er_et_udtrykkeligt_valg_og_resten_skal_stadig_ses():
    res = liste(post("a", "Anna Oda", foraelder="far"), post("b", "Bo", foraelder="far", tekst="Hos Anna Oda."))
    ud = eksport_af(res)
    v = valg(ud, poster=["L1#a"])
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:L1#b$"):
        pu.udelad(ud, v, (), NAVNE, ["L1#b"])
    assert pu.udelad(ud, v, ["L1#b"], NAVNE, ["L1#b"])


def test_et_fornavn_med_slaegtsnavn_er_det_fulde_navn():
    res = liste(post("a", "Anna", foraelder="far"), post("b", "Bo", foraelder="far", tekst="Søster til Anna Prøve."))
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:L1#b"):
        fjern(res, ["L1#b"], poster=["L1#a"])


@pytest.mark.parametrize("kw,kode", [
    ({"poster": ["L1#x"]}, "UDELAD_UKENDT"), ({"personer": ["L1#far/v9"]}, "UDELAD_UKENDT"),
    ({"stykker": {"L1#x": [[0, 1]]}}, "UDELAD_UKENDT"), ({"stykker": {FARP: [[0, 999]]}}, "UDELAD_STYKKE"),
    ({"stykker": {FARP: [[3, 3]]}}, "UDELAD_STYKKE"), ({"stykker": {FARP: [[0, 5]]}, "daekkede": {FARP: [[4, 6]]}}, "UDELAD_STYKKE"),
    ({"personer": [MORN]}, "UDELAD_MANGLER_STYKKE"), ({"udgave": "L9"}, "UDELAD_UDGAVE"), ({"tekst_sha256": "9"}, "UDELAD_TEKST"),
    ({"format": "noget"}, "UDELAD_FORMAT")])
def test_ugyldigt_valg_standser(kw, kode):
    with pytest.raises(pe.EksportFejl, match=kode):
        fjern(**kw)


def test_et_stykke_maa_ikke_skaere_bopaelsmaerket_over():
    t = post_i(eksport_af(), A)["tekst"]
    with pytest.raises(pe.EksportFejl, match="UDELAD_STYKKE"):
        fjern(daekkede={A: [[0, t.index("[") + 3]]})


def test_daekkede_stykker_har_samme_laengde():          # også med "é" som to tegn og \n i stykket
    del_ = unicodedata.normalize("NFD", "Ren\u00e9\nx")
    res = liste(post("far", tekst=f"Hos {del_} her."))
    foer = post_i(eksport_af(res), "L1#far")["tekst"]
    fra, til = stykke(eksport_af(res), "L1#far", del_)
    ny = post_i(fjern(res, [FARP], daekkede={"L1#far": [[fra, til]]}), "L1#far")["tekst"]
    assert len(ny) == len(foer) and ny == foer[:fra] + "█" * len(del_) + foer[til:] and len(del_) == 7


def test_find_stykker_finder_de_trykte_ord():
    ud = eksport_af()
    fundet = pu.find_stykker(ud, MORN)
    t = post_i(ud, FARP)["tekst"]
    assert [t[a:b] for a, b in fundet[FARP]] == ["1976-03-04", "Mor Prøvine", "1955-09-09"]


def test_flertydigt_stykke_standser():                  # fornavnet står to gange i posten
    res = liste(post("far", gift=[aegte("Eva")], tekst=f"g. m. Eva, f. {aegte('Eva')['partner']['foedsel']['raa']}. Eva."))
    with pytest.raises(pe.EksportFejl, match="UDELAD_FLERTYDIG:L1#far/v1"):
        pu.find_stykker(eksport_af(res), "L1#far/v1")


def test_rettelser_i_en_beroert_post_foelger_ikke_med():
    ud = eksport_af()
    for p in ud["poster"]:
        p["rettelser"] = [{"felt": "x", "grund": "Mor Prøvine" if p["record_key"] == FARP else "trykfejl"}]
    ny = pu.udelad(ud, valg(ud, **uden_vielsen()), [FARP], NAVNE)
    assert [(p["record_key"], bool(p["rettelser"])) for p in ny["poster"]] == [(A, True), (FARP, False), (BODIL, True)]


def test_efterproev_proever_en_faerdig_fil(tmp_path):
    foer, ud = eksport_af(), fjern(poster=[A])
    fil = tmp_path / "manifest.json"
    _fil(fil, {"raekker": [{"record_key": BODIL, "tekst": "Bodil"}]})
    pu.efterproev(foer, ud, fil, slaegtsnavne=NAVNE)
    _fil(fil, {"raekker": [{"record_key": BODIL, "tekst": "Annine Oda"}]})
    with pytest.raises(pe.EksportFejl, match=f"FULDT_NAVN:{BODIL}"):
        pu.efterproev(foer, ud, fil, [BODIL], NAVNE)
    fil.write_text("<p>Annine</p>", encoding="utf-8")
    with pytest.raises(pe.EksportFejl, match="UDELAD_FIL_IKKE_JSON"):
        pu.efterproev(foer, ud, fil, slaegtsnavne=NAVNE)
    _fil(fil, ["Annine"])
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:fil"):
        pu.efterproev(foer, ud, fil, slaegtsnavne=NAVNE)
    with pytest.raises(pe.EksportFejl, match="UDELAD_UKENDT"):
        pu.efterproev(foer, ud, fil, ["fil"], NAVNE, ["fil"])


@pytest.mark.parametrize("indhold,kode", [
    ({"raekker": [{"record_key": A}]}, f"NOEGLE:{A}"), ({"svar": {f"NY:{A}+x": 1}}, f"NOEGLE:{A}"),
    ({"poster": [{"id": BODIL, "x": "Annine Oda"}]}, f"FULDT_NAVN:{BODIL}"), ({"Annine Oda": 1}, "FULDT_NAVN:fil"),
    ({"grundlag": "hos Annine Oda"}, "FULDT_NAVN:fil"),  ({"udeladt": {"poster": [], "note": "Annine Oda"}}, "FULDT_NAVN:fil")])
def test_efterproev_ser_ogsaa_noegler_og_maskinfelter(tmp_path, indhold, kode):
    fil = tmp_path / "manifest.json"
    _fil(fil, indhold)
    with pytest.raises(pe.EksportFejl, match=kode):
        pu.efterproev(eksport_af(), fjern(poster=[A]), fil, ["fil", BODIL], NAVNE)


def test_efterproev_ser_et_navn_paa_en_maskinvaerdis_plads(tmp_path):
    fil = tmp_path / "manifest.json"
    _fil(fil, {"fra": "Oda", "til": BODIL, "koen": "kvinde"})
    with pytest.raises(pe.EksportFejl, match="GENNEMSYN:fil$"):
        pu.efterproev(eksport_af(), fjern(poster=[A]), fil, (), NAVNE)


def test_efterproev_laeser_jsonl_og_datoer_uden_post(tmp_path):
    fil = tmp_path / "m.jsonl"
    fil.write_text(json.dumps({"t": "ok"}) + "\n" + json.dumps({"t": "Hos\nAnnine\nOda"}) + "\n", encoding="utf-8")
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:fil"):
        pu.efterproev(eksport_af(), fjern(poster=[A]), fil, ["fil"], NAVNE)
    _fil(fil, ["f. 1955-09-09"])
    with pytest.raises(pe.EksportFejl, match="DATO:fil"):
        pu.efterproev(eksport_af(), fjern(set_efter=[FARP], **uden_vielsen()), fil, ["fil"], NAVNE)


# --- hele vejen gennem kommandoerne

STAM = stamtavle(person("far", foedt="1950-01-01", gift=[hustru("Mor Prøvine", "1976-03-04", foedt="1955-09-09")]))


def _forbered(tmp, res=LISTE, stam=STAM):
    (tmp / "stam").write_text(json.dumps(stam, ensure_ascii=False), encoding="utf-8")
    _fil(tmp / "L1.json", res)
    _sammenlign(tmp, [res])
    assert _eksporter(tmp) == 0
    assert pb.main([str(tmp / "stam"), "--udgave", "S", "--sammenligning", str(tmp / "s"), "--slaegtsnavn", "Prøve", "--ud",
                    str(tmp / "S.basis")]) == 0


def _eksporter(tmp, valg_=None, *mere):
    arg = [str(tmp / "L1.json"), "--pdf-sha256", "0", "--ud", str(tmp / "L1.eks")]
    if valg_:
        arg += ["--udelad", _fil(tmp / "udelad.json", valg_), "--slaegtsnavn", "Prøve"]
    return pe.main([*arg, *mere])


def _laes(tmp, f):
    return json.loads((tmp / f).read_text(encoding="utf-8"))


def _med_svar(tmp, kort_, sum_=None):
    """Planen lavet igen med et `svar.json`, bundet til eksporten uden udeladte."""
    e, b = _laes(tmp, "L1.eks"), _laes(tmp, "S.basis")
    svar = _fil(tmp / "svar", {"basis_sha256": pt.kontrolsum(b), "eksport_sha256": sum_ or pt.svar_sum(e), "kort": kort_})
    assert pt.main([str(tmp / "L1.eks"), "--poster", str(tmp / "L1.json"), "--basis", str(tmp / "S.basis"),
                    "--sammenligning", str(tmp / "s"), "--ud", str(tmp / "L1.plan"), "--svar", svar]) == 0
    return _laes(tmp, "L1.plan")


def _ark(tmp):
    assert pa.main(["byg", str(tmp / "L1.plan"), "--eksport", str(tmp / "L1.eks"), "--basis", str(tmp / "S.basis"),
                    "--ud", str(tmp / "ark.html")]) == 0
    return (tmp / "ark.html").read_text(encoding="utf-8")


def test_hele_vejen_er_personen_vaek(tmp_path, capsys):
    _forbered(tmp_path)
    gamle = {f"UDEN_BAAND:{A}": {"valg": "ny"}, f"NYT_BAAND_TIL_KENDT:{BODIL}+S#I-1": {"valg": "godkend", "vaerdi": A}}
    assert _eksporter(tmp_path, valg(poster=[A])) == 0
    p = _koer(tmp_path, "L1", "S")
    capsys.readouterr()
    p = _med_svar(tmp_path, gamle)
    assert '"udeladte_svar": 2' in capsys.readouterr().out
    ark = _ark(tmp_path)
    assert p["kort"] == [] and _godkend(tmp_path, "L1", "S", p) == 0
    for led in (json.dumps(p, ensure_ascii=False), ark, (tmp_path / "L1.basis").read_text(encoding="utf-8")):
        assert not re.search(rf"{A}(?!\w)|Annine|1981-02-03|Hemmelig", led)
    assert _laes(tmp_path, "L1.basis")["fravalgte"] == []


def test_andre_svar_overlever_og_bopael_vaernes_stadig(tmp_path, capsys):
    res = liste(post("x", "Xenia"), post("y", "Yrsa", foedt="1990-04-04", bopael="Hemmelig Allé 7"), *[
        post("far", foedt="1950-01-01", gift=[MOR], tekst=f"f. 1950-01-01, {VIELSE}")])
    _forbered(tmp_path, res)
    p = _koer(tmp_path, "L1", "S")
    svar = {k["id"]: {"valg": "ny"} for k in p["kort"]}
    assert sorted(svar) == ["UDEN_BAAND:L1#x", "UDEN_BAAND:L1#y"]
    _koer(tmp_path, "L1", "S", svar)
    gammel = _laes(tmp_path, "L1.svar")
    assert _eksporter(tmp_path, valg(_laes(tmp_path, "L1.eks"), poster=["L1#x"])) == 0     # den FØRSTE post
    p = _med_svar(tmp_path, gammel["kort"], gammel["eksport_sha256"])
    assert p["kort"] == [] and list(p["svar"]) == ["UDEN_BAAND:L1#y"] and p["svar_sum"] == gammel["eksport_sha256"]
    assert p["eksport_sha256"] == pt.kontrolsum(_laes(tmp_path, "L1.eks")) != p["svar_sum"]
    assert pa.laes_svar(p, {"plan_sha256": p["plan_sha256"], "kort": {}})[0]["eksport_sha256"] == p["svar_sum"]
    assert _godkend(tmp_path, "L1", "S", p) == 0
    e = _laes(tmp_path, "L1.eks")
    res = _laes(tmp_path, "L1.json")
    assert [n["id"] for n in pt.laes_noder(res, e)][0] == "L1#y"
    with pytest.raises(pb.TillaegFejl, match="BOPAEL_I_TILLAEG:L1#y"):
        pt.kontrol_bopael(res, e, {"paastande": [{"noegle": "L1#y", "trykt": "Hemmelig Allé"}]}, [])


def test_eksporten_uden_udelad_er_uaendret(tmp_path):
    _forbered(tmp_path)
    assert _laes(tmp_path, "L1.eks") == eksport_af()


def test_hele_vejen_er_en_kun_naevnt_aegtefaelle_vaek(tmp_path):
    eva = aegte("Eva Nord", "1980-02-02", foedt="1957-07-07")
    res = liste(post("far", foedt="1950-01-01", gift=[eva], tekst="f. 1950-01-01, g. 1980-02-02 m. Eva Nord, f. 1957-07-07."))
    _forbered(tmp_path, res, stamtavle(person("far", foedt="1950-01-01")))
    ud = _laes(tmp_path, "L1.eks")
    fundet = pu.find_stykker(ud, MORN)[FARP]
    v = valg(ud, personer=[MORN], stykker={FARP: [[fundet[0][0], fundet[-1][1]]]})
    assert _eksporter(tmp_path, v, "--gennemsyn", str(tmp_path / "se.json")) == 2
    assert list(_laes(tmp_path, "se.json")) == [FARP] and "Eva" not in (tmp_path / "se.json").read_text(encoding="utf-8")
    assert _eksporter(tmp_path, v, "--set-efter", FARP) == 0
    p = _koer(tmp_path, "L1", "S")
    ark = _ark(tmp_path)
    assert p["kort"] == [] and _godkend(tmp_path, "L1", "S", p) == 0
    for led in (json.dumps(p, ensure_ascii=False), ark, (tmp_path / "L1.basis").read_text(encoding="utf-8")):
        assert not re.search(rf"{MORN}(?!\w)|Eva|Nord|1980-02-02|1957-07-07", led)


# --- planlæggeren, når nogen er ude

def test_noderne_mister_alle_henvisninger():
    res = liste(post("h", foraelder="far"), post("s", afsnit=("søskende", 1, "h")), post("far", gift=[G1, aegte(None, enke="enke 2. jan. 1990")]))
    e = fjern(res, ["L1#far"], poster=["L1#h"])
    n = {x["id"]: x for x in pt.laes_noder(res, e)}
    assert "L1#h" not in n and n["L1#s"]["foraelder"] is None
    for v in ("L1#far/v1", "L1#far/v2"):
        t = post_i(eksport_af(res), "L1#far")["tekst"]
        e = fjern(res, ["L1#far"], personer=[v], daekkede={"L1#far": [[len(t) - 1, len(t)]]})
        n = {x["id"]: x for x in pt.laes_noder(res, e)}
        assert v not in n and len(n["L1#far"]["vielser"]) == 1 and v not in json.dumps(n)
    e["udeladt"]["poster"] = ["L1#h"]
    with pytest.raises(pb.TillaegFejl, match="LISTE_OG_EKSPORT_PASSER_IKKE"):
        pt.laes_noder(res, e)


def _plan_af(res, b, **kw):
    e = fjern(res, **kw)
    _, _, s = opdeling(b, res)
    return pt.laeg_plan(e, pt.laes_noder(res, e), s, b, {})


def test_en_udeladt_aegtefaelle_giver_ikke_barnet_til_den_anden():
    res = liste(post("far", gift=[G1, aegte("Ny Vest", "1985-01-01")], tekst="Gift to gange."), post("a", foraelder="far"))
    t = post_i(eksport_af(res), "L1#far")["tekst"]
    p = _plan_af(res, TO, set_efter=["L1#far", "L1#a"], personer=["L1#far/v2"], daekkede={"L1#far": [[len(t) - 1, len(t)]]})
    assert [k["grund"] for k in kort(p, "ANDEN_FORAELDER_UVIS")] == ["ANDEN_FORAELDER_UVIS"]


def test_samme_person_som_en_udeladt_standser_planen():
    nord = aegte("Eva Nord", foedt="1957-07-07")
    res = liste(post("far", gift=[nord]), post("eva", "Eva", foedt="1957-07-07"))
    ud = eksport_af(res)
    e = pu.udelad(ud, valg(ud, poster=["L1#eva"]), ["L1#far"], NAVNE)
    _, _, s = opdeling(FAR, res)
    s["identitet"]["L1#eva"] = s["identitet"]["L1#far/v1"]
    with pytest.raises(pt.TillaegFejl, match="UDELADT_ANDEN_NODE:L1#far/v1"):
        pt.laeg_plan(e, pt.laes_noder(res, e), s, FAR, {})


def test_et_muligt_traef_paa_en_udeladt_giver_intet_kort():
    res = liste(post("far"), post("a", "Anna", foraelder="far"), post("b", "Bo", foraelder="far"))
    e = fjern(res, ["L1#b", "L1#far"], poster=["L1#a"])
    _, _, s = opdeling(FAR, res)
    s["mulige"] = [{"node": "L1#b", "identitet": s["identitet"]["L1#a"]}]
    p = pt.laeg_plan(e, pt.laes_noder(res, e), s, FAR, {})
    assert kort(p, "MULIGT_TRAEF") == []


# --- tidligere slettet

SLETTET = {"slettede": [{"kendt": "S#I-1/v1", "rolle": "barn", "udgave": "2098"}]}
NYT_BARN = liste(post("far", gift=[G1]), post("a", foraelder="far"))


def test_ny_i_samme_rolle_giver_kort_og_andre_goer_ikke():
    k, = plan(NYT_BARN, PAR | SLETTET)["kort"]
    assert (k["grund"], k["valg"], k["egne"], k["udgaver"], k["kendt"], k["rolle"]) == (
        "TIDLIGERE_SLETTET", ["ny", "udelad"], ["L1#a"], ["2098"], ["S#I-1/v1"], "barn")
    p = plan(NYT_BARN, PAR | SLETTET, {k["id"]: "ny"})
    assert (p["kort"], af(p, "a")["udfald"], af(p, "a")["levende"]) == ([], "ny", True)
    with pytest.raises(pb.TillaegFejl, match="SVAR_UGYLDIGT"):
        plan(NYT_BARN, PAR | SLETTET, {k["id"]: "udelad"})
    # ny ægtefælle til samme person: intet kort
    assert plan(liste(post("far", gift=[G1, aegte("Eva", "1990-01-01")])), PAR | SLETTET)["kort"] == []
    # samme kendte, anden rolle: far har en slettet tekst om et barn, ikke om en ægtefælle
    barn = {"slettede": [{"kendt": "S#I-1", "rolle": "barn", "udgave": "2098"}]}
    assert plan(liste(post("far", gift=[G1, aegte("Eva", "1990-01-01")])), PAR | barn)["kort"] == []
    # uden feltet, og med et tomt, er planen den samme som før
    uden, tom = plan(NYT_BARN, PAR), plan(NYT_BARN, PAR | {"slettede": []})
    assert uden["kort"] == [] and "svar_sum" not in uden
    assert {k: v for k, v in tom.items() if k not in ("basis_sha256", "plan_sha256")} == {
        k: v for k, v in uden.items() if k not in ("basis_sha256", "plan_sha256")}


@pytest.mark.parametrize("rolle,res,ny", [
    ("ægtefælle", liste(post("far", gift=[aegte("Eva")])), "far/v1"),
    ("forælder", liste(post("far", noter=[aegte("Gamle")["partner"]])), "far/f1")])
def test_aegtefaelle_og_foraelder_til_en_kendt_giver_ogsaa_kort(rolle, res, ny):
    b = FAR | {"slettede": [{"kendt": "S#I-1", "rolle": rolle, "udgave": "2098"}]}
    k, = kort(plan(res, b), "TIDLIGERE_SLETTET")
    assert (k["egne"], k["rolle"]) == ([f"L1#{ny}"], rolle)


def test_uden_baand_faar_valget_kun_naar_noget_er_slettet():
    res = liste(post("x"))
    assert plan(res, FAR)["kort"][0]["valg"] == ["ny", "ikke_oprettet", "kobling"]
    b = FAR | {"slettede": [{"kendt": "S#I-1", "rolle": "barn", "udgave": "2098"}]}
    assert plan(res, b)["kort"][0]["valg"] == ["ny", "ikke_oprettet", "kobling", "udelad"]


@pytest.mark.parametrize("fejl", [{"rolle": "nabo"}, {"kendt": "S#I-9"}, {"udgave": None}])
def test_basis_kontrollerer_de_slettede(fejl):
    b = FAR | {"slettede": [{"kendt": "S#I-1", "rolle": "barn", "udgave": "2098"} | fejl]}
    with pytest.raises(pb.TillaegFejl, match="BASIS_SLETTET_UGYLDIG"):
        pb.kontrol(b)


def test_de_slettede_foelger_med_til_naeste_basis():
    b = FAR | {"slettede": [{"kendt": "S#I-1", "rolle": "barn", "udgave": "2098"}]}
    tom = {"kort": [], "personer": [], "familier": [], "relationer": [], "paastande": []}
    assert pb.laeg_til(b, tom, [], {})["slettede"] == b["slettede"]


def test_arket_viser_valget_og_skriver_udelad_json(tmp_path, capsys):
    res = liste(post("far", gift=[MOR], foedt="1950-01-01", tekst=VIELSE), post("a", "Annine", foraelder="far", foedt="1981-02-03"))
    _forbered(tmp_path, res)
    _fil(tmp_path / "S.basis", _laes(tmp_path, "S.basis") | SLETTET)
    p = _koer(tmp_path, "L1", "S")
    ark = _ark(tmp_path)
    k, = p["kort"]
    assert "Her er tidligere slettet en tekst om et barn af Mor Prøvine (1955-09-09) (listen 2098). Skal personen med?" in ark
    assert 'value="ny"> Ja, opret<' in ark and 'value="udelad"> Nej, hold personen helt ude<' in ark
    fil = _fil(tmp_path / "arksvar", {"plan_sha256": p["plan_sha256"], "kort": {k["id"]: "udelad"}})
    arg = ["svar", str(tmp_path / "L1.plan"), fil, "--kobling", _fil(tmp_path / "kobling", {}), "--ud-svar", str(tmp_path / "svar.ud"),
           "--ud-kobling", str(tmp_path / "kobling.ud")]
    capsys.readouterr()
    assert pa.main(arg) == 2 and "UDELAD_FIL_MANGLER" in capsys.readouterr().err and not (tmp_path / "svar.ud").exists()
    arg += ["--eksport", str(tmp_path / "L1.eks"), "--udelad", str(tmp_path / "udelad.ud")]
    assert pa.main(arg) == 0
    assert json.loads(capsys.readouterr().out) == {"svar": 0, "koblinger": 0, "udelad": 1}
    u = _laes(tmp_path, "udelad.ud")
    assert (u["poster"], u["personer"], u["udgave"], u["stykker"]) == (["L1#a"], [], "L1", {})
    assert _laes(tmp_path, "svar.ud")["kort"] == {}
    assert _eksporter(tmp_path, u) == 0 and _koer(tmp_path, "L1", "S")["kort"] == []
    assert pa.main(arg) == 2                # planen er en anden nu
    u["daekkede"] = {"L1#far": [[0, 1]]}
    _fil(tmp_path / "udelad.ud", u)
    pa.skriv_udelad(tmp_path / "udelad.ud", _laes(tmp_path, "L1.eks"), ["L1#far/v1"])
    assert _laes(tmp_path, "udelad.ud") == u | {"personer": ["L1#far/v1"]}      # det, der står, bliver


def test_kommandolinjen_viser_kun_noegler_og_antal(tmp_path, capsys):
    _forbered(tmp_path)
    capsys.readouterr()
    assert _eksporter(tmp_path, valg(personer=[MORN], stykker={FARP: [[0, 1]]})) == 2
    assert capsys.readouterr().err.strip() == f"FEJL UDELADT_STAAR_STADIG:FULDT_NAVN:{FARP}"
    assert pu.main([str(tmp_path / "L1.eks"), "--find", MORN]) == 0
    ud = capsys.readouterr().out
    assert list(json.loads(ud)) == [FARP] and "Prøvine" not in ud
    u = _fil(tmp_path / "u", valg(poster=[A]))
    _fil(tmp_path / "manifest", [{"record_key": BODIL, "tekst": "Annine"}])
    arg = [str(tmp_path / "L1.eks"), "--udelad", u, "--efterproev", str(tmp_path / "manifest"), "--slaegtsnavn", "Prøve"]
    assert pu.main(arg) == 2 and capsys.readouterr().err.strip() == f"FEJL UDELADT_STAAR_STADIG:GENNEMSYN:{BODIL}"
    assert pu.main([*arg, "--set-efter", BODIL]) == 0
    assert "Annine" not in capsys.readouterr().out


@pytest.mark.parametrize("skrevet", ["Anna (Ninne) Oda", "Anna komtesse Oda", "Anna Ninne Oda", "{spk:Anna}{k: Oda}", "An-\nna Oda",
                                     "Anna° Oda", "An⟨?n⟩a Oda"])
def test_det_fulde_navn_findes_med_kaldenavn_titel_maerker_og_orddeling(tmp_path, skrevet):
    res = liste(post("a", "Anna Oda", foraelder="far", kaldenavn="Ninne"), post("b", "Bo", foraelder="far", tekst=f"Hos {skrevet}."))
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:L1#b"):
        fjern(res, ["L1#b"], poster=["L1#a"])
    fil = tmp_path / "raa.json"
    _fil(fil, [f"Hos {skrevet}."])
    ren = liste(post("a", "Anna Oda", foraelder="far", kaldenavn="Ninne"), post("b", "Bo", foraelder="far"))
    with pytest.raises(pe.EksportFejl, match="FULDT_NAVN:fil"):
        pu.efterproev(eksport_af(ren), fjern(ren, poster=["L1#a"]), fil, ["fil"], NAVNE)


def test_to_personer_i_samme_saetning_er_ikke_et_fuldt_navn():
    res = liste(post("a", "Anna Oda", foraelder="far"), post("b", "Bo", foraelder="far", tekst="Anna og Oda var der."))
    assert fjern(res, ["L1#b"], poster=["L1#a"])


def test_tekst_og_navn_hver_for_sig_bliver_ikke_til_et_fuldt_navn():
    res = liste(post("a", "Anna Oda", foraelder="far"), post("b", "Oda", foraelder="far", tekst="Søster til Anna"))
    assert fjern(res, ["L1#b"], poster=["L1#a"])

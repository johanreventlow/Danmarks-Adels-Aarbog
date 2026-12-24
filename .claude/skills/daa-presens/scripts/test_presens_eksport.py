"""Alle personer her er opdigtede (repoet er offentligt)."""
import json
import stat

import pytest

import presens_eksport as pe

D = {"raa": "2. jan. 1950", "min": "1950-01-02", "max": "1950-01-02", "sted": "Prøveby", "sogn": None}


def person(navn, **kw):
    return {"navn": navn, "kaldenavn": None, "titel": None, "foedenavn": None, "stilling_foran": None, "oevrigt": [],
            "foedsel": None, "doed": None, "afdoed": False} | kw


def post(nr=1, tekst="Anton Prøve, * 2. jan. 1950 i Prøveby, smed. [Hemmelig Allé, Andenstad].", **kw):
    return person("Anton Prøve", foedsel=D, oevrigt=["smed"], koen="mand") | {
        "id": f"X#{nr:03}", "adresse": {}, "pdfside": 1, "tekstlinje": nr, "tekst": tekst, "foraelder": None, "kuld": None,
        "slaegtskab": None, "aegteskaber": [], "foraeldre": [], "bopael": ["Hemmelig Allé, Andenstad"]} | kw


def liste(*poster, **kw):
    return {"udgave": "X", "tekst_sha256": "0", "ulaeste_linjer": [], "afvigelser": [], "poster": list(poster)} | kw


def test_bopael_er_ude_af_baade_felt_og_ordret_tekst():
    ud = json.dumps(pe.eksport(liste(post())), ensure_ascii=False)
    assert "Hemmelig" not in ud and "Andenstad" not in ud and pe.UDELADT in ud


def test_halv_klamme_stopper():
    with pytest.raises(pe.EksportFejl, match="KLAMME_UDEN_MAKKER"):
        pe.eksport(liste(post(tekst="Anton Prøve. [Hemmelig Allé, Andenstad")))


def test_bopael_i_en_paastand_stopper():
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(liste(post(oevrigt=["smed", "Hemmelig Allé, Andenstad"])))


def test_bopael_uden_komma_stopper_ogsaa():
    p = post(tekst="Anton Prøve, smed. [Andenstad].", bopael=["Andenstad"], foedsel=None, oevrigt=["Andenstad"])
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(liste(p))


def test_foedested_der_ogsaa_er_bopael_er_tilladt():
    p = post(tekst="Anton Prøve, * 2. jan. 1950 i Prøveby. [Prøveby].", bopael=["Prøveby"], oevrigt=[])
    assert pe.eksport(liste(p))["poster"][0]["tekst"].endswith("i Prøveby. [bopæl udeladt].")


def test_bopael_i_en_relation_stopper():
    v = {"nr": 1, "partner": None, "vielse": D | {"sted": "Andenstad"}, "skilt": False}
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(liste(post(tekst="Anton Prøve, smed. [Andenstad].", bopael=["Andenstad"], foedsel=None, aegteskaber=[v])))


def test_rettelser_der_roerer_bopaelen_udelades():
    f = [{"trykt": "Hemmelg Allé, Andenstad", "rettet": "Hemmelig Allé, Andenstad", "grund": "x"},
         {"trykt": "smd", "rettet": "smed", "grund": "x"}]
    g = [{"felt": "bopael.0", "vaerdi": "y", "grund": "x"}]
    ud, = pe.eksport(liste(post(trykfejl=f, feltrettelser=g)))["poster"]
    assert [x["trykt"] for x in ud["trykfejl"]] == ["smd"] and ud["rettelser"] == []


@pytest.mark.parametrize("trykt,rettet", [("Hemmelg Allé", "Hemmelig Allé"), ("Alle", "Allé"), ("Andnstad", "Andenstad")])
def test_rettelse_af_en_del_af_adressen_udelades(trykt, rettet):
    ud, = pe.eksport(liste(post(trykfejl=[{"trykt": trykt, "rettet": rettet, "grund": "x"}])))["poster"]
    assert ud["trykfejl"] == []


def test_vejnavn_i_en_paastand_stopper():
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(liste(post(oevrigt=["Hemmelig Allé"])))


def test_sst_maa_pege_paa_et_foedested_der_ogsaa_er_bopael():
    f = D | {"sted": "sst.", "sted_udledt": "Andenstad"}
    pe.eksport(liste(post(tekst="Anton Prøve, * 2. jan. 1950 sst., smed. [Andenstad].", bopael=["Andenstad"], foedsel=f)))


def test_levende_saettes_kun_hvor_listen_siger_det():
    v = {"nr": 1, "partner": person("Clara Smed"), "vielse": D, "skilt": False}
    ud = pe.eksport(liste(post(aegteskaber=[v]), post(2, afdoed=True)))
    assert [q["levende_pr_udgave"] for p in ud["poster"] for q in p["personer"]] == [True, None, False]


def test_vaerdi_der_ikke_staar_ordret_er_udledt():
    p, = pe.eksport(liste(post(titel="greve")))["poster"]
    grund = {x["type"]: x["grundlag"] for x in p["personer"][0]["paastande"]}
    assert grund == {"navn": "ordret", "titel": "udledt", "fødsel": "ordret", "stilling": "ordret"}


def test_relation_til_ukendt_person_stopper():
    with pytest.raises(pe.EksportFejl, match="RELATION_UDEN_PERSON"):
        pe.eksport(liste(post(foraelder="X#099")))


def test_uren_liste_afvises():
    with pytest.raises(pe.EksportFejl, match="LISTEN_ER_IKKE_REN"):
        pe.eksport(liste(post(), afvigelser=[1]))


def test_cli_viser_kun_antal_og_skriver_privat(tmp_path, capsys):
    (tmp_path / "p.json").write_text(json.dumps(liste(post())), encoding="utf-8")
    (tmp_path / "s.json").write_text(json.dumps({"identitet": {"X#001": 4, "daa:2018-20#I-1": 4}}), encoding="utf-8")
    ud = tmp_path / "ud.json"
    assert pe.main([str(tmp_path / "p.json"), "--sammenligning", str(tmp_path / "s.json"), "--pdf-sha256", "0", "--ud", str(ud)]) == 0
    ude = capsys.readouterr().out
    assert "Anton" not in ude and json.loads(ude)["genfundet_i_stamtavlen"] == 1
    assert stat.S_IMODE(ud.stat().st_mode) == 0o600


@pytest.mark.parametrize("rettelse", [
    {"trykt": "x", "rettet": "y", "grund": "bogen skriver Hemmelig forkert"},       # vejnavn i begrundelsen
    {"trykt": "Alle, Andenstad]", "rettet": "Alle]", "grund": "x"},                 # klammens slutning
    {"trykt": "1234", "rettet": "4321", "grund": "x"}])
def test_rettelse_med_et_enkelt_ord_fra_adressen_udelades(rettelse):
    p = post(tekst="Anton Prøve, * 2. jan. 1950 i Prøveby, smed. [Hemmelig Allé 7, 4321 Andenstad].",
             bopael=["Hemmelig Allé 7, 4321 Andenstad"], trykfejl=[rettelse])
    assert pe.eksport(liste(p))["poster"][0]["trykfejl"] == []


def test_bynavn_uden_postnummer_i_en_paastand_stopper():
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(liste(post(tekst="Anton Prøve, smed. [Hemmelig Allé 7, 4321 Andenstad].", foedsel=None,
                              bopael=["Hemmelig Allé 7, 4321 Andenstad"], oevrigt=["smed i Andenstad"])))


def test_enkens_mand_eksporteres_med_sin_doedsdato():
    v = {"nr": 1, "partner": None, "vielse": D, "skilt": False, "enke_raa": "enke 3. marts 1990"}
    p = post(tekst="Clara, g. 2. jan. 1950 i Prøveby, enke 3. marts 1990.", koen="kvinde", bopael=[], aegteskaber=[v],
             oevrigt=[], navn="Clara", foedsel=None)
    ud = pe.eksport(liste(p))
    mand = ud["poster"][0]["personer"][1]
    assert mand["uden_navn"] and mand["levende_pr_udgave"] is False and mand["koen"] == "mand"
    assert [(x["type"], x["date_min"], x["grundlag"]) for x in mand["paastande"]] == [("død", "1990-03-03", "ordret")]
    assert ud["relationer"][0]["til"] == mand["noegle"]


@pytest.mark.parametrize("tekst", ["flyttede fra Hemmeligs hus", "nu Andenstads borger", "bor i A n d e n s t a d"])
def test_bopael_i_boejet_eller_spatieret_form_fanges(tekst):
    ud, = pe.eksport(liste(post(trykfejl=[{"trykt": tekst, "rettet": "x", "grund": "x"}])))["poster"]
    assert ud["trykfejl"] == []
    ud, = pe.eksport(liste(post(feltrettelser=[{"felt": "navn", "vaerdi": "x", "grund": tekst}])))["poster"]
    assert ud["rettelser"] == []
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(liste(post(oevrigt=[tekst])))


def test_nabopostens_adresse_i_en_rettelse_udelades():
    nabo = post(2, tekst="Børge Prøve, * 2. jan. 1950 i Prøveby, smed. [Fjernager 7, Prøveby].", bopael=["Fjernager 7", "Prøveby"])
    f = [{"trykt": "Fjernagr", "rettet": "Fjernager", "grund": "x"}, {"trykt": "Prøvby", "rettet": "Prøveby", "grund": "x"}]
    ud = pe.eksport(liste(post(trykfejl=f), nabo))["poster"][0]
    assert [x["rettet"] for x in ud["trykfejl"]] == ["Prøveby"]      # et sted, der også er trykt åbent, er ikke en adresse


def test_adressevaernet_stopper_ikke_uskyldige_ord_og_tal():
    p = post(tekst="Anton Prøve, * 2. jan. 1950 i Prøveby, brigadegeneral. [Store Gade 3, 9500 Andenstad].",
             bopael=["Store Gade 3", "9500 Andenstad"], oevrigt=["brigadegeneral"],
             trykfejl=[{"trykt": "brigadgeneral", "rettet": "brigadegeneral", "grund": "x"}])
    ud, = pe.eksport(liste(p))["poster"]            # 1950-01-02 rummer cifrene 9500, og »brigadegeneral« rummer »gade«
    assert len(ud["trykfejl"]) == 1


def test_nabopostens_adresse_i_en_paastand_stopper():
    nabo = post(2, tekst="Børge Prøve, * 2. jan. 1950 i Prøveby, smed. [Fjernager 7].", bopael=["Fjernager 7"])
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(liste(post(oevrigt=["smed i Fjernager"]), nabo))


@pytest.mark.parametrize("vaerdi", ["smed i Fjern-ager", "smed i Fjern-\nager", "smed i Fjern\u00adager", "smed i Fjern ager",
                                    "b o r i F j e r n a g e r", "nr. 4 3 2 1", "Fjernagergård"])
@pytest.mark.parametrize("egen", [True, False])
def test_delt_spatieret_og_sammensat_adresse_stopper(vaerdi, egen):
    adresse = {"tekst": "Børge Prøve, * 2. jan. 1950 i Prøveby, smed. [Fjernager 7, 4321 Andenstad].",
               "bopael": ["Fjernager 7", "4321 Andenstad"]}
    l = liste(post(oevrigt=[vaerdi], **adresse)) if egen else liste(post(oevrigt=[vaerdi]), post(2, **adresse))
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(l)


@pytest.mark.parametrize("adresse, aabent", [
    ("Sønder Allé 3", "født i Sønderborg"), ("Klostergade Kloster 3", "klosterfrøken"),
    ("Sten 3", "1. st. en datter"), ("Sand 3", "s. and. af 1. gren")])
@pytest.mark.parametrize("egen", [True, False])
def test_aabent_trykte_ord_stopper_ikke(adresse, aabent, egen):
    tekst = f"Anton Prøve, * 2. jan. 1950 i Prøveby, {aabent}."
    if egen:
        l = liste(post(tekst=f"{tekst} [{adresse}].", bopael=[adresse], oevrigt=[aabent]))
    else:
        l = liste(post(tekst=tekst, bopael=None, oevrigt=[aabent]),
                  post(2, tekst=f"Børge Prøve, * 2. jan. 1950 i Prøveby. [{adresse}].", bopael=[adresse]))
    pe.eksport(l)


def test_ord_der_kun_begynder_som_adressen_og_ikke_er_trykt_aabent_stopper_stadig():
    with pytest.raises(pe.EksportFejl, match="BOPAEL_I_EKSPORTEN"):
        pe.eksport(liste(post(tekst="Anton Prøve, * 2. jan. 1950 i Prøveby. [Sønder Allé 3].", bopael=["Sønder Allé 3"],
                              oevrigt=["født i Sønderborg"])))

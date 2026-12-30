"""Opdigtede lister. SQL-svarene her prøver arket, ikke søgningens regler."""
import pytest

import presens_kernark as pk
import presens_tillaeg as pt
from test_presens_kernark import v, svar, raa, kode, HANS, KAREN, EMIL, FREDE, IMPORT
from test_presens_tillaeg import liste, post, plan, PAR, G1, af

BARN = "daa:test#004"
NY = "proeve:" + BARN


@pytest.mark.parametrize("ordet", [
    "adoptivbarn", "adoptivsøn", "adopterede", "adopt.datter", "adoptiv-døtre", "adopt. søn",
    "plejebarn", "plejebørnene", "plejesønner", "pleje-datter", "pl.barn", "plejedøtre",
    "stedbarn", "stedbørn", "steddatter", "stedsøn", "sted-sønner", "stedb.", "stedøtre",
])
def test_adoptivbarn_oprettes_ikke(ordet):
    assert pt.ikke_barn(ordet)


@pytest.mark.parametrize("tekst", ["bortadopteret", "Adoptivb.", "pleje-datter", "sted-\nsøn", "stedd.", "stifdatter", "papsøn", "pl.datter", "pl. d.", "st.søn"])
def test_flere_ord_for_ikke_almindelige_boern(tekst):
    assert pt.ikke_barn(tekst)


@pytest.mark.parametrize("tekst", ["gift samme sted d. 4. maj 1980", "født samme sted s. d.", "døde samme sted. Datter: Åse", "samme sted datter af", "samme sted b. 3. juni",
                                   "St. D. 1980", "pl. b. 12", "pleje d. 1990", "sygeplejerske", "stedfortræder", "arbejdssted. Søn: Ib"])
def test_almindelige_ord_er_ikke_et_stedbarn(tekst):
    assert not pt.ikke_barn(tekst)


def test_plejebarn_og_stedbarn_oprettes_ikke():
    for ordet in ("Plejesøn", "Steddatter"):
        l = liste(post("far", gift=[G1]), post("a", foraelder="far", tekst=ordet))
        p = plan(l, PAR)
        assert not any(f["boern"] for f in p["familier"])
        assert af(p, "a")["udfald"] == "ikke_oprettet"


def test_kun_oplysning_mellem_kendte():
    l = liste(post("far", gift=[G1]), post("a", foraelder="far"))
    assert pt.familienoegle("L1#a") == "L1#a"
    assert pt.tillaegsvalg("IKKE_ET_PAR") == pt.tillaegsvalg("NYT_BAAND_TIL_KENDT") == ["kun_oplysning"]


def test_familienoegle_har_gyldig_form():
    assert pt.familienoegle(NY) == NY


def grund(v):
    vis = v.visning()
    ids = set(vis["maal"]["personer"]) | {b["id"] for f in vis["familier"] for b in f["boern"]}
    return {"import_id": IMPORT, "maal": vis["maal"] | {"personer": sorted(ids)}, "foer": vis["tilstand"], "tilstand": vis["tilstand"],
            "personer": {str(i): {"koen": "mand" if i in (HANS, EMIL, FREDE) else "kvinde",
             "slaegt_id": 13 if i == HANS else None, "lineage_id": 17 if i == HANS else None,
             "flere": False, "dublet": False} for i in v.id.values()},
            "familier": {str(f["family_id"]): {"type": "vielse", "ordinaler": [1, 1], "boern": [p["id"] for p in f["boern"]],
                        "offentlig": True, "kilder": []} for f in vis["familier"]}}


def sag(v, traef=(), **valg):
    args = [v.plan, v.profiler, v.forslag(), v.visning(), v.personer(), v.eksport]
    g = grund(v)
    g.update(valg)
    foer = pk.Sag(*args, g)
    opslag = g | {"nye": foer.soegning(), "traef": list(traef),
                  "summer": {n["persona_key"]: "a"*64 for n in foer.soegning()}}
    return pk.Sag(*args, opslag)


def svarfil(s, **valg):
    f = svar(s)
    f["svar"].update({i: "opret" for i in s.nye.spoergsmaal})
    f["svar"].update(valg)
    return raa(f)


def test_ny_til_ark(v):
    s = sag(v)
    a = s.ark(svarfil(s), s.nye.opslag)
    n, = a["nye"]
    assert n["persona_key"] == NY and n["kandidater_sha256"] == "a"*64
    assert n["foraeldre"] == {"personer": [{"person_id": HANS}, {"person_id": KAREN}], "family_id": 21,
                             "slaegt_id": 13, "lineage_id": 17}
    assert EMIL in a["maal"]["personer"]
    assert all(f["person_id"] is None for f in a["fakta"] if f["noegle"] in s.oplysning and s.oplysning[f["noegle"]]["liste"] == BARN)
    assert "slettet helt" in pk._Html(s).side()


def hit(grund="navn_og_aar", stopper=True):
    return {"persona_key": NY, "person_id": 7, "ny_persona_key": None, "grund": grund, "stopper": stopper, "navn": "Rosa Krat"}


def test_kandidat_uden_svar_er_kort(v):
    s = sag(v, [hit(), hit("partner")])
    assert len(s.nye.spoergsmaal) == 3
    for i in s.nye.spoergsmaal:
        assert kode(s.ark, svarfil(s, **{i: ""}), s.nye.opslag) == "KORT_UBESVARET"


@pytest.mark.parametrize("grund", ["kun_dato", "navn_delvist"])
def test_kun_dato_vises(v, grund):
    s = sag(v, [hit(grund, False)])
    assert grund in pk.Ord(s).liste() and "Rosa Krat" in pk._Html(s).side()
    assert len(s.nye.spoergsmaal) == 1


def test_ark_uden_svar_kan_ikke_godkendes(v):
    s = sag(v)
    assert kode(s.ark, raa(svar(s)), s.nye.opslag) == "KORT_UBESVARET"
    assert kode(s.ark, svarfil(s), s.nye.opslag | {"traef": [hit()]}) == "NYT_TRAEF"
    assert kode(s.ark, svarfil(s), s.nye.opslag | {"summer": {}}) == "NYE_OPSLAG"
    assert kode(s.ark, svarfil(s), s.nye.opslag | {"summer": {NY: "b"*64}}) == "NYT_TRAEF"
    assert kode(s.ark, svarfil(s), s.nye.opslag | {"maal": {}}) == "NYE_OPSLAG"


def test_ingen_uforklaret_virkning(v):
    s = sag(v)
    with pytest.raises(pk.TillaegFejl, match="NYE_VIRKNING"):
        pk.Sag(v.plan, v.profiler, v.forslag(), v.visning(), v.personer(), v.eksport, s.nye.opslag, [{"familie": {"family_id": 91}}])


def test_ingen_anden_vielse_med_samme_bevis(v):
    for k in ("#002", "#002/v1", "#002/v2"):
        del v.id[k]
    s = sag(v)
    a = s.ark(svarfil(s), s.nye.opslag)
    for o in s.oplysning.values():
        if o["f"]["praedikat"] == "event.marriage" and o["liste"].endswith("#002"):
            r = next(x for x in a["vielser"] if x["noegle"] == o["f"]["noegle"])
            assert r["dato"] == o["c"]["dato"]
            assert r["bevis"]["persona_id"] == pk.bim.import_persona_id(990071, "proeve:" + o["c"]["partner"])


def test_note_foraelder_oprettes_ikke(v):
    v.eksport["poster"][-1]["personer"].append({"noegle": BARN+"/f1", "rolle": "forælder"})
    v.eksport["relationer"].append({"type": "barn_af", "fra": BARN, "til": BARN+"/f1", "grundlag": "forældrenote"})
    v.plan["eksport_sha256"] = pt.kontrolsum(v.eksport)
    v.plan["plan_sha256"] = pt.kontrolsum({k: x for k,x in v.plan.items() if k != "plan_sha256"})
    v.profiler["plan_sha256"] = v.plan["plan_sha256"]
    s = sag(v)
    assert not s.soegning() and "note" in pk.Ord(s).liste()


def test_doed_kommer_paa_listen(v):
    del v.id["#003"]
    s = sag(v)
    assert "Frede" in pk.Ord(s).liste().split("Dødsfald")[-1]
    assert any(f["person_id"] is None and f["maa_aendre_visning"] for f in s.ark(svarfil(s), s.nye.opslag)["fakta"])


def test_to_aegteskaber_mellem_samme_par_er_et_valg(v):
    v.familier[24] = ([HANS, KAREN], [], [])
    s = sag(v)
    assert "24" in pk.Ord(s).liste() and "21" in pk.Ord(s).liste()
    assert not s.soegning()
    s = sag(v, valg={BARN: 24})
    assert s.soegning()[0]["foraeldre"]["family_id"] == 24


def test_barn_uden_slaegt_siger_hvorfor(v):
    g = grund(v)
    g["personer"][str(HANS)].update(slaegt_id=None, lineage_id=None, flere=True)
    s = sag(v, **g)
    assert "flere slægter" in pk.Ord(s).liste()


def test_vielse_viser_dato_og_aegtefaelle_sammen(v):
    for k in ("#002", "#002/v1", "#002/v2"):
        del v.id[k]
    s = sag(v)
    for tekst in (pk.Ord(s).liste(), pk._Html(s).side()):
        for dato, navn in (("7. nov. 2004", "Ida Lund"), ("9. jan. 2012", "Lise Vang")):
            assert any(dato in linje and navn in linje for linje in tekst.splitlines())
    a = s.ark(svarfil(s), s.nye.opslag)
    assert len([r for r in a["vielser"] if r["family_id"] is None]) == 2


def test_kendt_fra_tidligere_liste(v):
    q = v.eksport["poster"][-1]["personer"][0]
    q["foreslaaet_samme_som"] = "daa:tidlig#009"
    assert pk.noder(v.plan, v.eksport, tidligere=True)[BARN] == "daa:tidlig#009"


def test_tidligere_liste_fra_sammenligning(v):
    p = "daa:test#002/v1"
    ident = {"daa:tidlig#009": 1, "daa:tidlig#003/v1": 2, BARN: 1, p: 2}
    assert pk.noder(v.plan, v.eksport, tidligere=True, identitet=ident) == {BARN: ["daa:tidlig#009"], p: ["daa:tidlig#003/v1"]}


def test_valg_af_familie_kan_ikke_springes_over(v):
    v.familier[24] = ([HANS, KAREN], [], [])
    s = sag(v)
    assert kode(s.ark, svarfil(s), s.nye.opslag) == "NYE_FAMILIEVALG"


def test_opslag_uden_traef_er_ikke_et_svar(v):
    s = sag(v)
    assert kode(s.ark, svarfil(s), s.nye.opslag | {"nye": []}) == "NYE_OPSLAG"


def test_opret_ikke_fjerner_ogsaa_svar_om_den_nye(v):
    s = sag(v, [hit()])
    i, = s.nye.kandidater
    data = svarfil(s, **{i: "opret ikke"})
    assert s.soegning_efter(data) == []
    assert "nye" not in s.ark(data, s.nye.opslag | {"nye": [], "traef": [], "summer": {}})
    assert "opret ikke" in pk.Ord(s).liste(fil=pk.json_af(data, "svar"))


def test_nej_til_kendt_tager_alle_afhaengige_med(v):
    del v.id["#001/v1"]
    v.familier.pop(21)
    v.fakta = [f for f in v.fakta if f["person_id"] != HANS]
    s = sag(v)
    data = svarfil(s, **{"person:daa:test#001": "nej"})
    assert not s.soegning_efter(data)
    a = s.ark(data, s.nye.opslag | {"nye": [], "traef": [], "summer": {}})
    assert "nye" not in a and not any(x["family_id"] is None for x in a["vielser"])


def test_familien_lukkes_og_kilden_falder_vaek(v):
    g = grund(v)
    g["familier"]["21"]["kilder"] = [91]
    s = sag(v, **g)
    tekst = pk.Ord(s).liste()
    assert "Familie 21 lukkes" in tekst and "kilde 91" in tekst


def test_ingen_ukendt_slaegt_fra_eksporten(v):
    g = grund(v)
    g["personer"][str(HANS)].update(koen=None, slaegt_id=13)
    s = sag(v, **g)
    assert s.soegning()[0]["foraeldre"]["slaegt_id"] is None
    assert "køn er ukendt" in pk.Ord(s).liste()


def test_ny_navnloes_eller_forkert_persona_stopper(v):
    v.ret_forslag = lambda d: d["personaer"].pop()
    with pytest.raises(pk.TillaegFejl, match="NYE_PERSONA"):
        sag(v)


def test_kendt_aegtefaelle_fra_tidligere_liste(v):
    p = "daa:test#001/v1"
    kendte = {"kendte": {p: {"person_id": KAREN, "aegtefaeller": []}}, "ikke_fundet": []}
    pers = pk.kobl(v.plan, v.eksport, kendte)
    assert pers["personer"][p]["person_id"] == KAREN


def test_ingen_nye_samme_bytes(v):
    v.id["#004"] = 7
    u = v.sag()
    s = sag(v)
    assert u.sum == s.sum and pk._Html(s).side() == pk._Html(u).side()
    assert pk.Ord(s).liste() == pk.Ord(u).liste()
    assert pk._json(s.ark(raa(svar(s)))) == pk._json(u.ark(raa(svar(u))))


def test_her_er_to_nye_uden_kobling(v):
    del v.id["#003"]
    t = hit() | {"person_id": None, "ny_persona_key": "proeve:daa:test#003"}
    s = sag(v, [t])
    i, = s.nye.kandidater
    f = svarfil(s, **{i: "det er denne person"})
    assert kode(s.ark, f, s.nye.opslag) == "NYE_KOBLING_KRAEVER_NYT_ARK"
    assert s.kobl_nye(f)["samme_nye"] == {BARN: "daa:test#003"}


def test_barn_af_kendt_med_ny_aegtefaelle_falder_ved_optaget_nummer(v):
    del v.id["#001/v1"]
    g = grund(v)
    g["familier"]["21"]["ordinaler"] = [1, 1]
    s = sag(v, **g)
    assert not s.soegning() and "nummer" in pk.Ord(s).liste()


def test_familien_kan_ikke_faa_en_kendt_som_ny_mor(v):
    del v.id["#001/v1"]
    v.familier[21] = ([HANS], [EMIL], [])
    g = grund(v)
    g["familier"]["21"]["ordinaler"] = [None]
    s = sag(v, **g)
    assert not s.soegning() and "kendt barn" in pk.Ord(s).liste()


def test_svar_om_en_anden_kandidat_gaelder_ikke(v):
    s = sag(v, [hit()])
    i, = s.nye.kandidater
    f = svarfil(s, **{i: "det er denne person"})
    assert kode(s.ark, f, s.nye.opslag) == "NYE_KOBLING_KRAEVER_NYT_ARK"
    assert s.kobl_nye(f)["personer"][BARN]["person_id"] == 7
    assert kode(sag(v, [hit() | {"person_id": 8}]).ark, f, s.nye.opslag) == "SVAR_ANDEN_VERSION"


def test_samme_kandidat_kan_have_flere_grunde(v):
    s = sag(v, [hit(), hit("soeskende")])
    f = svarfil(s, **dict.fromkeys(s.nye.kandidater, "det er denne person"))
    assert s.kobl_nye(f)["personer"][BARN]["person_id"] == 7
    assert kode(s.ark, f, s.nye.opslag) == "NYE_KOBLING_KRAEVER_NYT_ARK"


def test_nej_aendrer_ikke_en_andens_grundlag(v):
    del v.id["#003"]
    s = sag(v)
    f = svarfil(s, **{"ny:daa:test#003": "opret ikke"})
    nye = s.soegning_efter(f)
    kontrol = s.nye.opslag | {"nye": nye, "summer": {NY: "a"*64}, "traef": [hit()]}
    assert kode(s.ark, f, kontrol) == "NYT_TRAEF"


def test_barn_uden_entydig_foraelder_skrives_ikke(v):
    del v.id["#001/v1"]
    v.familier.pop(21)
    v.eksport["relationer"].append({"type": "barn_af", "fra": BARN, "til": "daa:test#003", "grundlag": "bogens opstilling"})
    v.plan["eksport_sha256"] = pt.kontrolsum(v.eksport)
    v.plan["plan_sha256"] = pt.kontrolsum({k: x for k,x in v.plan.items() if k != "plan_sha256"})
    v.profiler["plan_sha256"] = v.plan["plan_sha256"]
    s = sag(v)
    assert NY not in [r["persona_key"] for r in s.soegning()]


def test_nej_til_aegtefaellen_tager_boern_og_vielse_med(v):
    del v.id["#001/v1"]
    v.familier.pop(21)
    s = sag(v)
    f = svarfil(s, **{"ny:daa:test#001/v1": "opret ikke"})
    assert s.soegning_efter(f) == []
    assert "nye" not in s.ark(f, s.nye.opslag | {"nye": [], "summer": {}})


def test_ingen_navne_i_fejl(v, capsys, tmp_path, monkeypatch):
    import io
    import sys
    sti = tmp_path / "input"
    sti.write_text('{"Opdigtet":1,"Opdigtet":2}')
    monkeypatch.setattr(sys, "stdin", io.TextIOWrapper(io.BytesIO(sti.read_bytes())))
    assert pk.main(["gem", "--ud", str(tmp_path / "Opdigtet")]) == 2
    assert "Opdigtet" not in capsys.readouterr().err


def test_ark_med_nye_uden_virkning_kan_kun_bruges_til_maaling(v, tmp_path, capsys):
    s = sag(v)
    args = ["ark", str(tmp_path / "plan"), "--ud", str(tmp_path / "ark")]
    (tmp_path / "plan").write_bytes(raa(v.plan))
    for navn, d in (("profiler", v.profiler), ("forslag", v.forslag()), ("visning", v.visning()), ("personer", v.personer()),
                    ("nye", v.eksport), ("opslag", s.nye.opslag), ("kontrol", s.nye.opslag)):
        (tmp_path / navn).write_bytes(raa(d))
        args += ["--" + navn, str(tmp_path / navn)]
    (tmp_path / "svar").write_bytes(svarfil(s))
    args += ["--svar", str(tmp_path / "svar")]
    assert pk.main(args) == 2 and "NYE_VIRKNING_MANGLER" in capsys.readouterr().err
    assert not (tmp_path / "ark").exists()
    assert pk.main(args + ["--til-maaling"]) == 0
    assert (tmp_path / "ark").stat().st_mode & 0o777 == 0o600


def test_barn_falder_ikke_ud_af_regnskabet(v):
    s = sag(v)
    tekst = pk.Ord(s).liste()
    assert "Bogens tekst gemmes, men intet skrives om dem" not in tekst
    assert "Intet skrives om personen" not in pk._Html(s).side()
    assert "localStorage" not in pk._Html(s).side()
    assert ".download=" not in pk._Html(s).side()


def test_vielsesforslag_fra_en_andens_post_kan_ikke_bruges(v):
    v.id.pop("#001/v1")
    v.familier.pop(21)
    v.ret_forslag = lambda d: next(x for x in d["forslag"] if x["praedikat"] == "event.marriage"
                                   and x["persona_key"].endswith("#001")).update(persona_id=d["personaer"][-1]["persona_id"])
    with pytest.raises(pk.TillaegFejl, match="NYE_PERSONA"):
        sag(v)


def test_ny_slaegt_gennem_moren(v):
    g = grund(v)
    g["personer"][str(HANS)].update(koen="kvinde", slaegt_id=13)
    g["personer"][str(KAREN)].update(koen="mand")
    s = sag(v, **g)
    assert "gennem moren" in pk.Ord(s).liste()
    assert not s.soegning()[0]["foraeldre"]["slaegt_id"]


def test_tekst_hos_foraelder_er_et_spoergsmaal(v):
    v.eksport["poster"][0]["tekst"] += " Stedbørn."
    v.plan["eksport_sha256"] = pt.kontrolsum(v.eksport)
    v.plan["plan_sha256"] = pt.kontrolsum({k: x for k,x in v.plan.items() if k != "plan_sha256"})
    v.profiler["plan_sha256"] = v.plan["plan_sha256"]
    s = sag(v)
    assert "almindeligt barn?" in s.nye.spoergsmaal["ny:" + BARN]


def test_stoppende_grund_kan_ikke_skiftes_til_vejledning(v):
    with pytest.raises(pk.TillaegFejl, match="NYE_OPSLAG"):
        sag(v, [hit("navn_og_aar", False)])

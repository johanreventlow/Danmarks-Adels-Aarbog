"""Alle personer her er opdigtede (repoet er offentligt)."""
import copy
import hashlib
import json
import stat

import pytest

import presens_basis as pb
import presens_eksport as pe
import presens_sammenlign as ps
import presens_tillaeg as pt
import presens_tillaeg_ark as pa

NAVNE = ("Prøve", "Prøwe")


# --- opdigtede slægter: listen er parserens format, så eksport, noder og kobling er de rigtige

def _foedt(navn):
    """En fast, opdigtet fødselsdag pr. navn, så den samme person genkendes på tværs af kilder."""
    h = int(hashlib.sha256(navn.encode()).hexdigest(), 16)
    return f"{1900 + h % 90}-{1 + h // 90 % 12:02}-{1 + h // 1080 % 28:02}"


def dato(d, sted=None, sogn=None):
    if not d and not sted:
        return None
    aar = bool(d) and len(d) == 4
    return {"raa": d or "", "min": f"{d}-01-01" if aar else d, "max": f"{d}-12-31" if aar else d, "sted": sted, "sogn": sogn}


def _person(navn, foedt="", doed=None, sted=None, sogn=None, stilling=(), **kw):
    """`foedt=None` er en person uden fødselsdato."""
    return {"navn": navn, "kaldenavn": None, "andet_kaldenavn": None, "titel": None, "til": None, "ordener": [], "foedenavn": None,
            "stilling_foran": None, "navn_usikkert": False, "oevrigt": list(stilling),
            "foedsel": dato(_foedt(navn) if foedt == "" else foedt, sted, sogn), "doed": dato(doed), "afdoed": bool(doed)} | kw


def aegte(navn, viet="1975-05-05", viet_sted=None, skilt=False, **kw):
    """`navn=None`: ægtefællen er ikke nævnt; `enke` er listens »enke <dato>«."""
    enke = kw.pop("enke", None)
    return {"partner": _person(navn, **kw) if navn else None, "vielse": dato(viet, viet_sted) or {"raa": ""}, "skilt": skilt,
            "skilt_raa": "skilt" if skilt else None, "borgerlig": False, "enke_raa": enke}


def post(nid, navn=None, gift=(), noter=(), foraelder=None, kuld=None, afsnit=None, bopael=None, tekst="", koen="mand", **kw):
    """`afsnit` er (art, led op, overhoved)."""
    p = _person(navn or nid.capitalize(), **kw) | {
        "id": nid, "koen": koen, "adresse": {"afsnit": None}, "pdfside": 1, "tekstlinje": 1, "overhoved": False,
        "foraelder": foraelder, "kuld": kuld, "slaegtskab": {"art": afsnit[0], "led_op": afsnit[1]} if afsnit else None,
        "overhoved_id": afsnit[2] if afsnit else None, "foraeldre": list(noter), "bopael": [bopael] if bopael else [],
        "aegteskaber": [a | {"nr": i} for i, a in enumerate(gift, 1)]}
    p["tekst"] = f"{p['navn']}, {', '.join(p['oevrigt'])}. {tekst}" + (f" [{bopael}]." if bopael else "")
    return p


def liste(*poster, udgave="L1"):
    """Korte id'er bliver til »L1#a«.  En forælder, der kun er nævnt ved sit korte id, får sin egen post."""
    poster = copy.deepcopy(list(poster))
    findes = {p["id"] for p in poster}
    for x in [y for p in poster for y in (p["foraelder"], p["overhoved_id"])]:
        if x and x not in findes:
            findes.add(x)
            poster.append(post(x))
    for p in poster:
        for k in ("id", "foraelder", "overhoved_id"):
            p[k] = p[k] and f"{udgave}#{p[k]}"
    return {"udgave": udgave, "tekst_sha256": "0", "ulaeste_linjer": [], "afvigelser": [], "poster": poster}


def person(navn, foedt="", doed=None, sted=None, titler=(), gift=(), boern=None, prosa="", koen="mand", **kw):
    """En post i stamtavlen.  `boern` er (første, sidste) nummer."""
    def fakta(k, d, s=None):
        return [{"faktatype": k, "date_raw": d["raa"], "date_min": d["min"], "date_max": d["max"], "sted": s}] if d else []
    f = _foedt(navn.capitalize()) if foedt == "" else foedt
    return {"linje": "I", "navn": navn.capitalize(), "koen": koen, "narrative": prosa, "aegteskaber": [
        {"ordinal": i} | a for i, a in enumerate(gift, 1)], "boern": {"nr_range": list(boern), "linje": None} if boern else None,
        "facts": fakta("fødsel", dato(f, sted), sted) + fakta("død", dato(doed)) +
        [{"faktatype": "titel", "vaerdi": t} for t in titler]} | kw


def hustru(navn, viet="1975-05-05", foedt="", doed=None, **kw):
    def d(x):
        return {"date_raw": x, "date_min": dato(x)["min"], "date_max": dato(x)["max"]} if x else None
    return {"partner_navn": navn, "partner_foedsel": d(_foedt(navn) if foedt == "" else foedt), "partner_doed": d(doed),
            "dato_raw": viet, "date_min": viet, "date_max": viet, "sted": None} | kw


def stamtavle(*personer):
    return [p | {"nr": i, "nr_label": str(i)} for i, p in enumerate(personer, 1)]


def ident(*noder, rettelser=None):
    return ps.kobl(list(noder), rettelser)[0]


def basis(*personer, samme=()):
    """`samme`: par af noder, et menneske har koblet; `kobl()` samler ikke selv to nye i den samme bog."""
    s = stamtavle(*personer)
    return pb.basis_af_stamtavle(s, "S", ident(ps.noder_af_stamtavle(s, "S"), rettelser={
        "samme": [{"a": a, "b": b} for a, b in samme]}), NAVNE)


def paa_id(raekker):
    return {r["id"]: r for r in raekker}


# --- A1: basis

def test_egen_post_og_aegtefaelle_er_en_person_med_to_noder():
    b = basis(person("anton", gift=[hustru("Clara")]), person("clara", koen="kvinde"), samme=[("S#I-1/v1", "S#I-2")])
    assert [(p["id"], [n["id"] for n in p["noder"]]) for p in b["personer"]] == [("S#I-1", ["S#I-1"]), ("S#I-1/v1", ["S#I-1/v1", "S#I-2"])]
    assert [p["slaegt"] for p in b["personer"]] == ["Prøve", "Prøve"]       # Clara har også sin egen post


def test_aegtefaelle_uden_post_hoerer_ikke_til_slaegten():
    assert [p["slaegt"] for p in basis(person("anton", gift=[hustru("Clara")]))["personer"]] == ["Prøve", None]


def test_boern_af_en_med_to_aegteskaber_er_uvist():
    et, = basis(person("anton", gift=[hustru("Clara")], boern=(2, 2)), person("ole"))["familier"]
    assert (et["partnere"], et["boern"], et["boern_uvist"]) == (["S#I-1", "S#I-1/v1"], ["S#I-2"], [])
    to = basis(person("anton", gift=[hustru("Clara"), hustru("Dora", "1980-01-01")], boern=(2, 2)), person("ole"))["familier"]
    assert [(f["boern"], f["boern_uvist"]) for f in to] == [([], ["S#I-2"])] * 2


def test_foraelder_uden_kendt_aegteskab_faar_en_familie_med_en_partner():
    f, = basis(person("anton", boern=(2, 2)), person("ole"))["familier"]
    assert (f["partnere"], f["boern"]) == (["S#I-1"], ["S#I-2"])


def test_alle_titler_og_doed_kommer_med():
    a, c = basis(person("anton", doed="1999-01-01", titler=["greve", "kammerherre"], gift=[hustru("Clara", partner_titel="baronesse")]))["personer"]
    assert (a["titler"], a["doed"], c["titler"], c["doed"]) == (["greve", "kammerherre"], True, ["baronesse"], False)


def _plan(res, personer=(), familier=()):
    """En færdig plan, skrevet i hånden, hvor alt i listen er godkendt som nyt."""
    e = pe.eksport(res)
    return {"kort": [], "personer": [{"udfald": "ny", "levende": True, "noegler": [p["id"]]} | p for p in personer],
            "familier": [{"boern": []} | f for f in familier],
            "relationer": [{"udfald": "opret", "fra": r["fra"], "til": r["til"]} for r in e["relationer"]],
            "paastande": [{"noegle": q["noegle"], "type": a["type"], "trykt": a["trykt"], "udfald": "nyt_faktum"}
                          for p in e["poster"] for q in p["personer"] for a in q["paastande"]]}


def test_laeg_til_bygger_videre_uden_at_aendre_sit_input():
    b = basis(person("anton", gift=[hustru("Clara")]), person("børge"))
    l = liste(post("anton", titel="greve", stilling=["smed"]), post("ole", foraelder="anton"), post("eva"),
              post("ida", gift=[aegte("Finn")], foraelder="anton"))
    n = ps.noder_af_liste(l)
    i = ident(ps.noder_af_stamtavle(stamtavle(person("anton", gift=[hustru("Clara")]), person("børge")), "S"), n)
    foer = copy.deepcopy(b)
    c = pb.laeg_til(b, _plan(l, [{"udfald": "kendt", "id": "S#I-1", "noegler": ["L1#anton"], "levende": None}, {"id": "L1#ole"},
                              {"udfald": "ikke_oprettet", "id": "L1#eva", "levende": None}, {"id": "L1#ida"}, {"id": "L1#ida/v1", "levende": False}], [
        {"udfald": "udvid", "familie_id": "S#I-1/v1", "partnere": ["S#I-1", "S#I-1/v1"], "boern": [{"id": "L1#ole", "slaegt": "Prøve"}]},
        {"udfald": "opret", "familie_id": "L1#ida/v1", "partnere": ["L1#ida", "L1#ida/v1"]}]), n, i)
    assert b == foer
    p = paa_id(c["personer"])
    assert [x["id"] for x in p["S#I-1"]["noder"]] == ["S#I-1", "L1#anton"] and p["S#I-1"]["titler"] == ["greve"]
    assert (p["L1#ole"]["slaegt"], p["L1#ida/v1"]["doed"], p["L1#ole"]["doed"]) == ("Prøve", True, False)
    assert [f["id"] for f in c["fravalgte"]] == ["L1#eva"] and "L1#eva" not in p
    assert paa_id(c["familier"])["S#I-1/v1"]["boern"] == ["L1#ole"] and paa_id(c["familier"])["L1#ida/v1"]["boern"] == []
    with pytest.raises(pb.TillaegFejl, match="BASIS_DOBBELT_PERSON"):       # samme liste to gange
        pb.laeg_til(c, _plan(l, [{"udfald": "kendt", "id": "S#I-1", "noegler": ["L1#anton"], "levende": None}]), n, i)


def test_doedstegn_uden_dato_huskes_til_den_naeste_liste():
    b = basis(person("anton"))
    l = liste(post("anton", afdoed=True))
    n = ps.noder_af_liste(l)
    i = ident(ps.noder_af_stamtavle(stamtavle(person("anton")), "S"), n)
    c = pb.laeg_til(b, _plan(l, [{"udfald": "kendt", "id": "S#I-1", "noegler": ["L1#anton"], "levende": None, "doedsfald": True}]), n, i)
    assert c["personer"][0]["doed"] is True


def test_ukendt_id_i_en_familie_stopper():
    b = basis(person("anton"))
    b["familier"].append({"id": "x", "partnere": ["S#I-9"], "boern": [], "boern_uvist": []})
    with pytest.raises(pb.TillaegFejl, match="BASIS_UKENDT_PERSON"):
        pb.laeg_til(b, _plan(liste()), [], {})


@pytest.mark.parametrize("del_", ["personer", "familier", "relationer", "paastande", "kort"])
def test_ubesvaret_kort_stopper_den_naeste_basis(del_):
    with pytest.raises(pb.TillaegFejl, match="KORT_UBESVARET"):
        pb.laeg_til(basis(person("anton")), _plan(liste()) | {del_: [{"udfald": "kort"}]}, [], {})


def test_en_plan_der_ikke_passer_til_sammenligningen_stopper():
    l = liste(post("anton", foraelder="far"), post("ole", foraelder="far"))
    n = ps.noder_af_liste(l)
    with pytest.raises(pb.TillaegFejl, match="PLAN_PASSER_IKKE:L1#anton"):
        pb.laeg_til(FAR, _plan(l, [{"id": "L1#anton", "noegler": ["L1#anton", "L1#ole"]}]), n, ident(n))


def test_basis_fra_kommandolinjen_er_privat_og_viser_kun_antal(tmp_path, capsys):
    s = stamtavle(person("anton", gift=[hustru("Clara")]))
    (tmp_path / "c").write_text(json.dumps(s), encoding="utf-8")
    (tmp_path / "s").write_text(json.dumps({"identitet": ident(ps.noder_af_stamtavle(s, "S"))}), encoding="utf-8")
    assert pb.main([str(tmp_path / "c"), "--udgave", "S", "--sammenligning", str(tmp_path / "s"), "--ud", str(tmp_path / "b")]) == 0
    assert json.loads(capsys.readouterr().out) == {"personer": 2, "familier": 1, "fravalgte": 0}
    assert stat.S_IMODE((tmp_path / "b").stat().st_mode) == 0o600


# --- A2: kendt, ny eller kort

def opdeling(b, res, rettelser=None):
    """Kobler listen til alt, basis har, udgave for udgave, som `presens_sammenlign.py` gør."""
    udg = {}
    for n in [n for p in b["personer"] + b["fravalgte"] for n in p["noder"]]:
        udg.setdefault(n["udgave"], []).append(n)
    noder = ps.noder_af_liste(res)
    identitet, _, mulige = ps.kobl([*udg.values(), noder], rettelser)
    return pe.eksport(res), noder, {"identitet": identitet, "mulige": mulige}


def plan(res, b, svar=None, samme=()):
    """`svar` er {kort-id: valg} eller {kort-id: {valg, vaerdi}}."""
    e, noder, s = opdeling(b, res, {"samme": [{"a": x, "b": y} for x, y in samme]})
    return laeg(e, noder, s, b, {k: v if isinstance(v, dict) else {"valg": v} for k, v in (svar or {}).items()})


def laeg(e, noder, s, b, svar):
    return pt.laeg_plan(e, noder, s, b, svar)


def af(p, noegle):
    return next(r for r in p["personer"] if f"L1#{noegle}" in r["noegler"])


def kort(p, grund):
    return [k for k in p["kort"] if k["grund"] == grund]


FAR = basis(person("far"))


def test_kendt_og_ny():
    p = plan(liste(post("a", foraelder="far")), FAR)
    assert (af(p, "far")["udfald"], af(p, "far")["basis_id"], af(p, "far")["levende"]) == ("kendt", "S#I-1", None)
    assert (af(p, "a")["udfald"], af(p, "a")["id"], af(p, "a")["basis_id"], af(p, "a")["grund"]) == ("ny", "L1#a", None, None)


def test_ny_uden_doedstegn_er_levende_uanset_alder():
    p = plan(liste(post("a", foedt="1890-01-01", foraelder="far")), FAR)
    assert [(x["udfald"], x["levende"]) for x in p["personer"] if "L1#a" in x["noegler"]] == [("ny", True)]


def test_aegtefaelle_uden_doedstegn_er_levende_og_med_doedstegn_doed():
    p = plan(liste(post("far", gift=[aegte("Eva"), aegte("Ida", "1980-01-01", doed="1990-01-01")])), FAR)
    assert (af(p, "far/v1")["levende"], af(p, "far/v2")["levende"]) == (True, False)


def test_doedstegn_paa_en_kendt_er_et_doedsfald_og_aendrer_ikke_levende():
    p = plan(liste(post("far", doed="1999-01-01")), FAR)
    assert (af(p, "far")["udfald"], af(p, "far")["levende"], af(p, "far")["doedsfald"]) == ("kendt", None, True)
    p = plan(liste(post("far", doed="1999-01-01")), basis(person("far", doed="1999-01-01")))
    assert af(p, "far")["doedsfald"] is False


def test_naesten_traef_er_et_kort_og_kan_besvares():
    b = basis(person("far"), person("anton", foedt="1950-01-02"))
    l = liste(post("a", "Børge", foedt="1950-01-02", foraelder="far"))       # samme dag, intet fælles navn
    k, = kort(plan(l, b), "MULIGT_TRAEF")
    assert (k["noegler"], k["mod"], k["valg"]) == (["L1#a", "S#I-2"], ["S#I-2"], ["ny", "ikke_oprettet", "kobling"])
    assert af(plan(l, b, {k["id"]: "ny"}), "a")["udfald"] == "ny"
    assert af(plan(l, b, {k["id"]: "ikke_oprettet"}), "a")["udfald"] == "ikke_oprettet"
    p = plan(l, b, samme=[("L1#a", "S#I-2")])
    assert (af(p, "a")["basis_id"], kort(p, "MULIGT_TRAEF")) == ("S#I-2", [])
    for valg in ("kobling", "andet"):
        with pytest.raises(pb.TillaegFejl, match="SVAR_UGYLDIGT"):
            plan(l, b, {k["id"]: valg})


def test_naesten_traef_fra_en_nyere_stamtavle_er_ogsaa_et_kort():
    l = liste(post("a", "Børge", foedt="1950-01-02", foraelder="far"))
    b = basis(person("far"), person("anton", foedt="1950-01-02"))
    e, noder, _ = opdeling(b, l)
    i, _, mulige = ps.kobl([noder, [n for p in b["personer"] for n in p["noder"]]])     # listen først
    assert [m["node"] for m in mulige] == ["S#I-2"]
    assert kort(laeg(e, noder, {"identitet": i, "mulige": mulige}, b, {}), "MULIGT_TRAEF")


def test_en_person_der_passer_paa_to_i_basis_er_et_kort():
    b = basis(person("far"), person("anton"))
    e, noder, s = opdeling(b, liste(post("far")))
    s["identitet"]["S#I-2"] = s["identitet"]["S#I-1"]
    k, = laeg(e, noder, s, b, {})["kort"]
    assert (k["grund"], k["mod"], k["valg"]) == ("MULIGT_TRAEF", ["S#I-1", "S#I-2"], ["kendt"])     # de er koblet i forvejen
    assert af(laeg(e, noder, s, b, {k["id"]: {"valg": "kendt", "vaerdi": "S#I-2"}}), "far")["basis_id"] == "S#I-2"
    for svar in ({"valg": "kendt"}, {"valg": "kendt", "vaerdi": "S#I-9"}):
        p = laeg(e, noder, s, b, {k["id"]: svar})
        assert (p["kort"], p["svar"], p["overfloedige_svar"]) == ([k], {}, {k["id"]: svar})


def test_samme_nye_person_i_to_poster_uden_kobling_er_et_kort():
    l = liste(post("a", gift=[aegte("Eva Prøve", foedt="1950-02-03")]), post("e", "Eva Prøve", foedt="1950-02-03", foraelder="far"))
    b = basis(person("a"), person("far"))
    k, = kort(plan(l, b), "MULIG_DUBLET")            # ét kort for parret, og det kan ikke fravælge dem begge
    assert (k["noegler"], k["valg"]) == (["L1#a/v1", "L1#e"], ["ny", "kobling"])
    assert {r["udfald"] for r in plan(l, b)["personer"] if r["udfald"] != "kendt"} == {"kort"}
    assert [af(plan(l, b, {k["id"]: "ny"}), x)["udfald"] for x in ("e", "a/v1")] == ["ny", "ny"]
    p = plan(l, b, samme=[("L1#e", "L1#a/v1")])
    assert (af(p, "e")["noegler"], kort(p, "MULIG_DUBLET")) == (["L1#a/v1", "L1#e"], [])


def test_samme_foedselsdag_og_navn_i_basis_er_et_kort_ogsaa_for_en_fravalgt():
    l = liste(post("a", "Anton Emil", foedt="1950-01-02", foraelder="far"))
    b = basis(person("far"), person("anton emil", foedt="1950-01-02"))
    e, noder, s = opdeling(b, l)
    s["identitet"]["L1#a"] = 99                     # et menneske har sagt »forskellige«
    assert kort(laeg(e, noder, s, b, {}), "MULIG_DUBLET")[0]["mod"] == ["S#I-2"]
    b["fravalgte"] = [b["personer"].pop(1)]
    assert kort(laeg(e, noder, s, b, {}), "MULIG_DUBLET")[0]["mod"] == ["S#I-2"]


@pytest.mark.parametrize("ny,gammel,svar", [
    ({"foedt": None}, {}, True), ({}, {"foedt": None}, True), ({"foedt": "1950"}, {"foedt": "1951"}, True),
    ({"foedt": "1950"}, {"foedt": "1953"}, False), ({"foedt": "1950"}, {"foedt": None, "doed": "1900-01-01"}, False)])
def test_uden_foedselsdato_er_samme_navn_nok(ny, gammel, svar):
    b = basis(person("far"), person("anton emil", **gammel))
    e, noder, s = opdeling(b, liste(post("a", "Anton Emil Prøve", foraelder="far", **ny)))
    s["identitet"]["L1#a"], s["mulige"] = 99, []
    assert bool(kort(laeg(e, noder, s, b, {}), "MULIG_DUBLET")) is svar


def test_loes_person_gennem_en_anden_loes_er_stadig_loes():
    l = liste(post("x"), post("y", foraelder="x"))
    p = plan(l, FAR)
    assert {x["grund"] for x in p["personer"] if x["udfald"] == "kort"} == {"UDEN_BAAND"} and len(p["kort"]) == 2
    p = plan(l, FAR, {"UDEN_BAAND:L1#x": "ny"})
    assert (af(p, "x")["udfald"], af(p, "x")["levende"], af(p, "y")["udfald"]) == ("ny", True, "kort")


@pytest.mark.parametrize("afsnit,loes", [(("søskende", 1, "h"), False), (("mor", 1, "h"), False), (("søskende", 2, "h"), True)])
def test_baand_fra_en_overskrift(afsnit, loes):
    p = plan(liste(post("h", foraelder="far"), post("x", afsnit=afsnit)), FAR)
    assert (af(p, "x")["grund"] == "UDEN_BAAND") is loes


def test_et_baand_gennem_en_der_ikke_oprettes_taeller_ikke():
    b = basis(person("far"), person("anton", foedt="1950-01-02"))
    l = liste(post("a", "Børge", foedt="1950-01-02", foraelder="far"), post("y", foraelder="a"))
    k, = plan(l, b)["kort"]
    p = plan(l, b, {k["id"]: "ikke_oprettet"})
    assert (af(p, "y")["udfald"], af(p, "y")["grund"]) == ("kort", "UDEN_BAAND")


def test_fravalgt_i_en_tidligere_liste_oprettes_ikke_nu():
    b = basis(person("far"), person("anton"))
    b["fravalgte"] = [b["personer"].pop(1)]
    assert af(plan(liste(post("anton", foraelder="far")), b), "anton")["udfald"] == "ikke_oprettet"


def test_aegtefaelle_uden_navn_oprettes_ikke():
    p = plan(liste(post("far", gift=[aegte(None, enke="enke 2. jan. 1990")])), FAR)
    assert (af(p, "far/v1")["udfald"], p["kort"]) == ("kun_oplysning", [])


def test_planen_har_sine_svar_og_viser_dem_der_ikke_rammer_et_kort():
    p = plan(liste(post("far"), post("x")), FAR, {"UDEN_BAAND:L1#far": "ny", "UDEN_BAAND:L1#x": "ny"})
    assert p["svar"] == {"UDEN_BAAND:L1#x": {"valg": "ny"}} and p["overfloedige_svar"] == {"UDEN_BAAND:L1#far": {"valg": "ny"}}
    uden = plan(liste(post("far"), post("x")), FAR, {"UDEN_BAAND:L1#x": "ny"})
    assert uden["plan_sha256"] != p["plan_sha256"] and uden["personer"] == p["personer"]
    # et svar, der tog det eneste bånd fra en ny person, bliver i planen, selv om rækken nu siger noget andet
    l = liste(post("far", gift=[G1, G2]), post("a", foraelder="far"))
    ud = {"ANDEN_FORAELDER_UVIS:L1#a+L1#far+S#I-1": "kun_oplysning", "UDEN_BAAND:L1#a": "ikke_oprettet"}
    assert set(plan(l, TO, ud)["svar"]) == set(ud) and plan(l, TO, ud)["overfloedige_svar"] == {}


# --- A3: familier

PAR = basis(person("far", gift=[hustru("Mor")]))                                                    # S#I-1 og S#I-1/v1
TO = basis(person("far", gift=[hustru("Mor"), hustru("Ny", "1985-01-01")]))
G1, G2 = aegte("Mor"), aegte("Ny", "1985-01-01")


def fam(p, udfald):
    return [f for f in p["familier"] if f["udfald"] == udfald]


def boern(f):
    return [b["id"] for b in f["boern"]]


def rel(p, fra, til=None):
    return next(r for r in p["relationer"] if r["fra"] == f"L1#{fra}" and til in (None, r["til"] and r["til"][3:]))


def test_barn_af_et_kendt_par_foejes_til_familien():
    p = plan(liste(post("far", gift=[G1]), post("a", foraelder="far")), PAR)
    f, = fam(p, "udvid")
    assert (f["familie_id"], f["boern"], p["kort"]) == ("S#I-1/v1", [{"id": "L1#a", "rolle": "barn", "slaegt": "Prøve"}], [])
    assert f["bevis"] == [{"noegle": "L1#a", "regel": "eneste ægteskab", "grundlag": ["bogens opstilling"]}]
    assert (rel(p, "far")["udfald"], rel(p, "a")["udfald"], rel(p, "a")["familie_id"]) == ("findes", "udvid", "S#I-1/v1")
    assert f["relationer"] == [0, 1] and f["virkning"] == ["ny_levende_i_familien"]


def test_kuld_vaelger_aegteskabet():
    p = plan(liste(post("far", gift=[G1, G2]), post("a", foraelder="far", kuld=2)), TO)
    f, = fam(p, "udvid")
    assert (f["familie_id"], f["bevis"][0]["regel"]) == ("S#I-1/v2", "kuld")


def test_foraeldrenote_med_begge_gaar_forud():
    noter = [_person("Far"), _person("Ny")]
    p = plan(liste(post("far", gift=[G1, G2]), post("a", noter=noter)), TO)
    f, = fam(p, "udvid")
    assert (f["familie_id"], f["bevis"][0]["regel"], f["relationer"]) == ("S#I-1/v2", "forældrenote", [1, 2, 3])


def test_flere_aegteskaber_uden_kuld_er_et_kort():
    l = liste(post("far", gift=[G1, G2]), post("a", foraelder="far"))
    k, = plan(l, TO)["kort"]
    assert (k["grund"], k["noegler"], k["mod"]) == ("ANDEN_FORAELDER_UVIS", ["L1#a", "L1#far", "S#I-1"], ["S#I-1/v1", "S#I-1/v2"])
    f, = fam(plan(l, TO, {k["id"]: {"valg": "familie", "vaerdi": "S#I-1/v2"}}), "udvid")
    assert (f["familie_id"], boern(f), f["boern"][0]["slaegt"]) == ("S#I-1/v2", ["L1#a"], "Prøve")
    p = plan(l, TO, {k["id"]: "kun_oplysning"})
    assert ([x["grund"] for x in p["kort"]], fam(p, "udvid")) == (["UDEN_BAAND"], [])      # svaret tog det eneste bånd
    ud = {k["id"]: "kun_oplysning", "UDEN_BAAND:L1#a": "ikke_oprettet"}
    assert (af(plan(l, TO, ud), "a")["udfald"], plan(l, TO, ud)["kort"]) == ("ikke_oprettet", [])
    p = plan(l, TO, ud | {"UDEN_BAAND:L1#a": "ny"})
    assert (af(p, "a")["udfald"], rel(p, "a")["udfald"], p["kort"]) == ("ny", "kun_oplysning", [])
    # familien findes ikke længere: kortet stilles igen, og det gamle svar vises
    svar = {k["id"]: {"valg": "familie", "vaerdi": "S#I-9"}}
    p = plan(l, TO, svar)
    assert (p["kort"], p["svar"], p["overfloedige_svar"]) == ([k], {}, svar)
    with pytest.raises(pb.TillaegFejl, match="SVAR_UGYLDIGT"):
        plan(l, TO, {k["id"]: "opret"})


def test_en_ny_familie_uden_forbindelse_til_en_kendt_er_ogsaa_loes():
    l = liste(post("far", gift=[G1, G2]), post("a", foraelder="far", gift=[aegte("Eva")]), post("b", foraelder="a"))
    k, = plan(l, TO)["kort"]                    # b venter på sin fars kort, for slægten går gennem ham
    assert rel(plan(l, TO), "b")["grund"] == "VENTER_PAA_KORT"
    p = plan(l, TO, {k["id"]: "kun_oplysning"})
    assert sorted(x["id"] for x in p["kort"]) == ["UDEN_BAAND:L1#a", "UDEN_BAAND:L1#a/v1", "UDEN_BAAND:L1#b"]


def test_ny_aegtefaelle_og_to_nye_soeskende_giver_en_ny_familie():
    p = plan(liste(post("far", gift=[aegte("Eva")]), post("a", foraelder="far"), post("b", foraelder="far")), FAR)
    f, = p["familier"]
    assert (f["udfald"], f["familie_id"], f["partnere"], boern(f)) == ("opret", "L1#far/v1", ["S#I-1", "L1#far/v1"], ["L1#a", "L1#b"])
    assert f["virkning"] == ["ny_levende_i_familien", "ny_familie_hos_kendt"] and {r["udfald"] for r in p["relationer"]} == {"opret"}


def test_barn_i_et_nyt_aegteskab_ved_siden_af_et_med_boern():
    b = basis(person("far", gift=[hustru("Mor")], boern=(2, 2)), person("ole"))
    p = plan(liste(post("far", gift=[G1, G2]), post("a", foraelder="far", kuld=2)), b)
    assert "foraelder_faar_flere_familier_med_boern" in fam(p, "opret")[0]["virkning"]
    p = plan(liste(post("far", gift=[G1]), post("a", foraelder="far")), b)
    assert fam(p, "udvid")[0]["virkning"] == ["ny_levende_i_familien"]


def test_begge_kendt_men_ikke_et_par_er_et_kort():
    b = basis(person("far"), person("mor", koen="kvinde"))
    l = liste(post("far", gift=[G1]), post("a", foraelder="far"))
    p = plan(l, b)
    k, = p["kort"]                                  # vielsen og barnet deler kortet
    assert (k["grund"], [r["udfald"] for r in p["relationer"]]) == ("IKKE_ET_PAR", ["kort", "kort"])
    f, = plan(l, b, {k["id"]: "opret"})["familier"]
    assert (f["udfald"], boern(f)) == ("opret", ["L1#a"])


def test_barnebarn_faar_slaegten_gennem_en_ny_far():
    p = plan(liste(post("far", gift=[G1]), post("a", foraelder="far", gift=[aegte("Eva")]), post("b", foraelder="a")), PAR)
    assert [(boern(f), f["boern"][0]["slaegt"]) for f in p["familier"]] == [(["L1#a"], "Prøve"), (["L1#b"], "Prøve")]
    assert p["kort"] == []


def test_baand_gennem_moren_er_et_kort():
    b = basis(person("mor", koen="kvinde"))
    l = liste(post("mor", koen="kvinde", gift=[aegte("Eva Fremmed")]), post("a", foraelder="mor"))
    k, = plan(l, b)["kort"]
    assert k["grund"] == "SLAEGT_IKKE_GENNEM_FAREN"
    for valg, slaegt in (("med_slaegt", "Prøve"), ("uden_slaegt", None)):
        assert fam(plan(l, b, {k["id"]: valg}), "opret")[0]["boern"][0]["slaegt"] == slaegt


def test_faderens_koen_kan_komme_fra_listen():
    p = plan(liste(post("far", gift=[aegte("Eva Fremmed")]), post("a", foraelder="far")), basis(person("far", koen="ukendt")))
    assert p["kort"] == [] and fam(p, "opret")[0]["boern"][0]["slaegt"] == "Prøve"


def test_foraelder_uden_egen_post_kan_ikke_baere_beviset():
    p = plan(liste(post("a", noter=[_person("Far"), _person("Mor")])), PAR)
    assert [k["grund"] for k in p["kort"]] == ["FORAELDER_UDEN_POST"]
    p = plan(liste(post("a", noter=[_person("Far"), _person("Mor")])), PAR, {p["kort"][0]["id"]: "godkend"})
    assert boern(fam(p, "udvid")[0]) == ["L1#a"]


def test_adoptivbarn_er_et_kort_og_faar_sin_egen_rolle():
    l = liste(post("far", gift=[G1]), post("a", foraelder="far", tekst="Adoptivsøn."))
    k, = plan(l, PAR)["kort"]
    assert k["grund"] == "IKKE_ALMINDELIGT_BARN"
    for rolle, slaegt in (("adoptivbarn", "Prøve"), ("plejebarn", None)):
        assert fam(plan(l, PAR, {k["id"]: rolle}), "udvid")[0]["boern"] == [{"id": "L1#a", "rolle": rolle, "slaegt": slaegt}]


@pytest.mark.parametrize("a,grund", [(aegte(None), "AEGTEFAELLE_IKKE_NAEVNT"), (aegte(None, enke="enke 2. jan. 1990"), "AEGTEFAELLE_UDEN_NAVN")])
def test_aegteskab_uden_navn_er_kun_en_oplysning(a, grund):
    p = plan(liste(post("far", gift=[a])), FAR)
    assert (rel(p, "far")["udfald"], rel(p, "far")["grund"], p["familier"]) == ("kun_oplysning", grund, [])


def test_kendt_barn_findes_ogsaa_naar_aegteskabet_er_uvist():
    def b(*koner):
        return basis(person("far", gift=koner, boern=(2, 2)), person("a"))
    l = liste(post("far", gift=[G1, G2]), post("a", foraelder="far"))
    p = plan(l, b(hustru("Mor"), hustru("Ny", "1985-01-01")))
    assert (rel(p, "a")["udfald"], rel(p, "a")["grund"], p["kort"]) == ("findes", "AEGTESKAB_UVIST", [])
    p = plan(liste(post("far", gift=[G1, G2]), post("a", foraelder="far", kuld=2)), b(hustru("Mor"), hustru("Ny", "1985-01-01")))
    assert (rel(p, "a")["udfald"], rel(p, "a")["familie_id"]) == ("findes", "S#I-1/v2")
    # basis har barnet hos den første hustru, og listen siger den anden
    p = plan(liste(post("far", gift=[G1, G2]), post("a", foraelder="far", kuld=2)), b(hustru("Mor")))
    assert [k["grund"] for k in p["kort"]] == ["NYT_BAAND_TIL_KENDT"]


def test_nyt_baand_mellem_to_kendte_er_et_kort():
    l, b = liste(post("far", gift=[G1]), post("a", foraelder="far")), basis(person("far", gift=[hustru("Mor")]), person("a"))
    k, = plan(l, b)["kort"]
    assert k["grund"] == "NYT_BAAND_TIL_KENDT"
    assert boern(fam(plan(l, b, {k["id"]: "godkend"}), "udvid")[0]) == ["S#I-2"]


def test_overhovedets_mor_og_soeskende_giver_baand_og_resten_er_oplysninger():
    l = liste(post("h", foraelder="far"), post("m", "Mor", afsnit=("mor", 1, "h"), koen="kvinde"),
              post("s", afsnit=("søskende", 1, "h")), post("far", gift=[G1]), post("k", "Far bror", afsnit=("søskende", 2, "h")))
    p = plan(l, PAR, {"UDEN_BAAND:L1#k": "ny"})
    assert boern(fam(p, "udvid")[0]) == ["L1#h", "L1#s"] and fam(p, "udvid")[0]["bevis"][0]["regel"] == "flere bånd"
    assert [(rel(p, x)["udfald"], rel(p, x)["grund"]) for x in "msk"] == [("udvid", None), ("udvid", None), ("kun_oplysning", "FJERNT_SLAEGTSKAB")]


def test_loes_person_kan_saettes_ind_i_en_familie():
    p = plan(liste(post("far"), post("x")), PAR, {"UDEN_BAAND:L1#x": {"valg": "ny", "vaerdi": "S#I-1/v1"}})
    assert fam(p, "udvid")[0]["boern"] == [{"id": "L1#x", "rolle": "barn", "slaegt": "Prøve"}]
    svar = {"UDEN_BAAND:L1#x": {"valg": "ny", "vaerdi": "S#I-7"}}
    p = plan(liste(post("far"), post("x")), PAR, svar)
    assert ([k["id"] for k in p["kort"]], p["svar"], p["overfloedige_svar"]) == (list(svar), {}, svar)


def test_familien_venter_paa_kortet_om_personen():
    b = basis(person("far"), person("anton", foedt="1950-01-02"))
    l = liste(post("far", gift=[aegte("Børge", foedt="1950-01-02")]), post("a", foraelder="far"))
    p = plan(l, b)
    assert [k["grund"] for k in p["kort"]] == ["MULIGT_TRAEF"]
    assert [(f["udfald"], f["grund"], f["partnere"], boern(f)) for f in p["familier"]] == [
        ("kort", "VENTER_PAA_KORT", ["S#I-1", "L1#far/v1"], []), ("kort", "VENTER_PAA_KORT", ["S#I-1"], ["L1#a"])]
    p = plan(l, b, {p["kort"][0]["id"]: "ikke_oprettet"})
    assert rel(p, "far")["udfald"] == "ikke_oprettet" and [k["grund"] for k in p["kort"]] == ["ANDEN_FORAELDER_UVIS"]


def test_vi_har_boernene_men_ikke_den_anden_foraelder():
    b = basis(person("far", boern=(2, 2)), person("a"))
    assert [k["grund"] for k in plan(liste(post("far", gift=[G1])), b)["kort"]] == ["FAMILIE_MED_EN_PARTNER"]


# --- A4: oplysninger

def opl(p, type_, noegle="far"):
    return [r for r in p["paastande"] if r["type"] == type_ and r["noegle"] == f"L1#{noegle}"]


def en(p, type_, noegle="far"):
    r, = opl(p, type_, noegle)
    return r["udfald"], r["nuance"], r["mod"]


def far(**kw):
    return plan(liste(post("far", **kw)), FAR)


def med_node(b, pid="S#I-1", nid="L0#far", **kw):
    """Basis med endnu en node på personen, som en tidligere liste ville have givet den."""
    b = copy.deepcopy(b)
    p = paa_id(b["personer"])[pid]
    p["noder"].append(p["noder"][0] | {"id": nid, "udgave": "L0", "prosa": "", "vielser": []} | kw)
    return b


def test_bekraeftet_mere_praecis_og_modstrid():
    p = plan(liste(post("far", foedt="1950-01-02")), basis(person("far", foedt="1950-01-02")))
    assert (en(p, "navn"), en(p, "fødsel"), p["kort"]) == (("bekraeftet", None, "S#I-1"),) * 2 + ([],)
    b = basis(person("far", foedt="1950"))
    assert en(plan(liste(post("far", foedt="1950-01-02")), b, samme=[("L1#far", "S#I-1")]), "fødsel") == ("mere_praecis", "mere præcis", "S#I-1")
    l, b = liste(post("far", foedt="1950-01-02")), basis(person("far", foedt="1950-01-03"))
    p = plan(l, b, samme=[("L1#far", "S#I-1")])
    k, = p["kort"]
    assert (en(p, "fødsel"), k["grund"]) == (("kort", None, "S#I-1"), "MODSTRID_FOEDSEL")
    for valg, udfald in (("modstrid", "modstrid"), ("modstrid_vaelg_om", "modstrid"), ("kun_i_teksten", "kun_i_teksten")):
        assert en(plan(l, b, {k["id"]: valg}, samme=[("L1#far", "S#I-1")]), "fødsel")[0] == udfald


def test_to_noder_hvor_den_ene_har_vaerdien_er_bekraeftet():
    b = med_node(basis(person("far", foedt="1950-01-03")), foedsel=dato("1950-01-02"))
    p = plan(liste(post("far", foedt="1950-01-02")), b, samme=[("L0#far", "S#I-1")])
    assert (en(p, "fødsel"), p["kort"]) == (("bekraeftet", None, "L0#far"), [])


def test_en_foedsel_vi_kun_har_stedet_paa_bliver_mere_praecis_og_ikke_et_nyt_faktum():
    b = basis(person("far", foedt=None))
    b["personer"][0]["noder"][0]["foedsel"] = dato(None, "Prøveby")
    p = plan(liste(post("far", foedt="1950-01-02", sted="Prøveby")), b, samme=[("L1#far", "S#I-1")])
    assert en(p, "fødsel") == ("mere_praecis", "dato", "S#I-1")


@pytest.mark.parametrize("sted,udfald", [("Prøveby", ("bekraeftet", None)), ("Andenstad", ("kort", "sted")), (None, ("bekraeftet", None))])
def test_stedet_foelger_datoen_men_modstrid_er_et_kort(sted, udfald):
    b = basis(person("far", sted="Prøveby"))
    assert en(plan(liste(post("far", sted=sted)), b), "fødsel")[:2] == udfald


def test_nyt_sted_paa_en_kendt_dato_er_kun_en_note():
    r, = opl(far(sted="Prøveby"), "fødsel")
    assert (r["udfald"], r["nuance"], r["trykt"]) == ("bekraeftet", "nyt sted", _foedt("Far"))


def test_uden_dato_afgoer_stedet():
    b = basis(person("far", sted="Prøveby"))
    for sted, udfald in (("Prøveby", "bekraeftet"), ("Andenstad", "kort")):
        assert en(plan(liste(post("far", foedt=None, sted=sted)), b, samme=[("L1#far", "S#I-1")]), "fødsel")[0] == udfald


def test_ulaeselig_dato_er_et_kort_medmindre_den_er_trykt_ens():
    b = basis(person("far"))
    b["personer"][0]["noder"][0]["doed"] = {"raa": "31. febr. 1990", "min": None, "max": None}
    b["personer"][0]["doed"] = True
    assert [k["grund"] for k in plan(liste(post("far", doed="1990-02-28")), b)["kort"]] == ["DATO_KAN_IKKE_LAESES"]
    l = liste(post("far", doed="1990-02-28"))
    l["poster"][0]["doed"] = {"raa": "31. febr. 1990", "min": None, "max": None, "sted": None, "sogn": None}
    assert en(plan(l, b), "død")[0] == "bekraeftet"
    l["poster"][0]["doed"]["raa"] = "..."           # bogen ved det ikke
    assert opl(plan(l, b), "død")[0]["grund"] == "UDEN_DATO_OG_STED"


def test_foedenavn_giver_ikke_falsk_modstrid():
    b = basis(person("clara mølleby", koen="kvinde", foedt="1950-01-02"))
    p = plan(liste(post("clara", "Clara Smed", foedt="1950-01-02", foedenavn="Mølleby", koen="kvinde")), b)
    assert en(p, "navn", "clara") == ("bekraeftet", "fødenavn", "S#I-1")
    assert (opl(p, "foedenavn", "clara")[0]["udfald"], opl(p, "foedenavn", "clara")[0]["grund"]) == ("kun_i_teksten", "INGEN_PLADS_I_MODELLEN")


def test_stillinger_afgoeres_hver_for_sig():
    b = med_node(FAR, stilling=["smed", "møller"])
    p = plan(liste(post("far", stilling=["møller", "bager"])), b)
    assert [(r["trykt"], r["udfald"], r["mod"]) for r in opl(p, "stilling")] == [("møller", "bekraeftet", "L0#far"), ("bager", "aendret", "L0#far")]


def test_stilling_foran_navnet_med_komma_er_en_paastand_med_to_dele():
    b = med_node(FAR, stilling=["smed"])
    r, = opl(plan(liste(post("far", stilling_foran="smed, bager")), b), "stilling")
    assert (r["udfald"], r["nuance"]) == ("aendret", "delvis bekræftet (1 af 2)")


def test_stilling_genkendes_i_titlerne_og_i_prosaen():
    b = basis(person("far", titler=["greve", "kammerherre"], prosa="Var i mange år smed i Prøveby."))
    p = plan(liste(post("far", titel="greve", stilling=["Kammerherre", "smed", "bager"])), b)
    assert [(r["udfald"], r["nuance"], r["mod"]) for r in opl(p, "stilling")] == [
        ("bekraeftet", None, "S#I-1"), ("nyt_faktum", "i prosaen", None), ("nyt_faktum", None, None)]
    assert en(p, "titel") == ("bekraeftet", None, "S#I-1")


def test_ny_adelstitel_er_et_kort():
    l = liste(post("far", titel="grevinde"))
    for b, udfald in ((basis(person("far", titler=["Comtesse"])), "aendret"), (FAR, "nyt_faktum")):
        k, = plan(l, b)["kort"]
        assert (k["grund"], k["valg"]) == ("NY_ADELSTITEL", [udfald, "kun_i_teksten"])
        assert en(plan(l, b, {k["id"]: udfald}), "titel")[0] == udfald
    assert en(plan(liste(post("far", titel="komtesse")), basis(person("far", titler=["Comtesse"]))), "titel")[0] == "bekraeftet"


def test_doedsdato_paa_en_vi_ikke_har_som_doed_er_et_doedsfald():
    p = far(doed="1999-01-01")
    assert en(p, "død") == ("doedsfald", None, None) and af(p, "far")["levende"] is None
    p = plan(liste(post("far", doed="1999-01-01")), basis(person("far", doed="1999")))
    assert en(p, "død")[0] == "mere_praecis"


def test_en_ny_persons_oplysninger_er_nye_fakta():
    p = plan(liste(post("far", gift=[G1]), post("a", foraelder="far", titel="greve", stilling=["smed"], sted="Prøveby", doed="1999-01-01")), PAR)
    assert {(r["type"], r["udfald"]) for r in p["paastande"] if r["noegle"] == "L1#a"} == {
        (t, "nyt_faktum") for t in ("navn", "fødsel", "død", "titel", "stilling")}


def test_vielse_holdes_op_mod_begge_aegtefaellers_noder():
    # listen har hustruens post; i basis er det mandens post, der bærer vielsen
    p = plan(liste(post("mor", koen="kvinde", gift=[aegte("Far", viet_sted="Prøveby")])), PAR)
    r, = opl(p, "vielse", "mor")
    assert (r["udfald"], r["nuance"], r["mod"], r["relation"]) == ("bekraeftet", "nyt sted", "S#I-1", 0)
    p = plan(liste(post("far", gift=[aegte("Mor", "1975-05-06")])), PAR)
    assert [k["grund"] for k in p["kort"]] == ["MODSTRID_VIELSE"]


@pytest.mark.parametrize("trykt,udfald", [("5. maj 1975", "bekraeftet"), ("6. maj 1975", "kort"), ("1975", "mere_praecis")])
def test_stamtavlens_trykte_dato_gaelder_naar_graenserne_kun_er_aaret(trykt, udfald):
    b = basis(person("far", gift=[hustru("Mor", dato_raw=trykt, date_min="1975-01-01", date_max="1975-12-31")]))
    assert en(plan(liste(post("far", gift=[G1])), b), "vielse")[0] == udfald


def test_samme_vielse_i_begge_poster_er_kun_ny_en_gang():
    l = liste(post("far", gift=[aegte("Eva")]), post("e", "Eva", koen="kvinde", gift=[aegte("Far")]))
    p = plan(l, FAR, samme=[("L1#far/v1", "L1#e")])
    assert [(r["noegle"], r["udfald"], r["mod"]) for r in p["paastande"] if r["type"] == "vielse"] == [
        ("L1#far", "nyt_faktum", None), ("L1#e", "bekraeftet", "L1#far")]
    assert [f["udfald"] for f in p["familier"]] == ["opret"]


def test_vielse_uden_netop_en_familie_foelger_familiens_kort():
    p = plan(liste(post("far", gift=[G1])), basis(person("far"), person("mor", koen="kvinde")))
    r, = opl(p, "vielse")
    assert (r["udfald"], r["kort_id"], len(p["kort"])) == ("kort", p["kort"][0]["id"], 1)
    r, = opl(far(gift=[aegte(None)]), "vielse")
    assert (r["udfald"], r["grund"]) == ("kun_i_teksten", "INGEN_FAMILIE")


def test_skilsmisse_kaldenavn_og_orden_bliver_i_teksten():
    p = plan(liste(post("far", kaldenavn="Far", ordener=["P*"], til="Prøvegård", gift=[aegte("Mor", skilt=True)])), PAR)
    assert {t: opl(p, t)[0]["udfald"] for t in ("kaldenavn", "orden", "til", "skilsmisse")} == dict.fromkeys(
        ("kaldenavn", "orden", "til", "skilsmisse"), "kun_i_teksten")


def test_to_poster_om_samme_person_holdes_op_mod_hinanden():
    def l(**kw):
        return liste(post("far", doed="1999-01-01"), post("a", noter=[_person("Far", **kw)]))
    p = plan(l(doed="1999-01-01"), FAR)
    assert (en(p, "død")[0], en(p, "død", "a/f1")) == ("doedsfald", ("bekraeftet", None, "L1#far"))
    p = plan(l(doed="1999-01-02"), FAR)
    assert "POSTERNE_ER_UENIGE_DOED" in [k["grund"] for k in p["kort"]]


def test_oplysninger_om_en_der_venter_eller_ikke_oprettes_foelger_personen():
    l = liste(post("x", stilling=["smed"]))
    assert {(r["udfald"], r["grund"]) for r in plan(l, FAR)["paastande"]} == {("kort", "VENTER_PAA_KORT")}
    assert {r["udfald"] for r in plan(l, FAR, {"UDEN_BAAND:L1#x": "ikke_oprettet"})["paastande"]} == {"ikke_oprettet"}


def test_regnskabet_stopper_naar_noget_mangler():
    l = liste(post("far", stilling=["smed", "smed"]), post("a", foraelder="far"))
    e, noder, s = opdeling(FAR, l)
    p = laeg(e, noder, s, FAR, {})
    assert sum(p["optaelling"]["paastande"].values()) == sum(len(q["paastande"]) for x in e["poster"] for q in x["personer"])
    for del_ in ("personer", "relationer", "paastande"):
        with pytest.raises(pb.TillaegFejl, match="TILLAEG_REGNSKAB"):
            pt.regnskab(e, p | {del_: p[del_][1:]})


# --- A5: hele kæden fra kommandolinjen

STAM = stamtavle(person("far", gift=[hustru("Mor")], boern=(2, 2), prosa="Født i Prøveby."), person("søn", gift=[hustru("Ida")]),
                 person("onkel"), person("clara", koen="kvinde"))


def _slaegten(udgave, **extra):
    """Barn af kendte (a), af en ny (c), ægtefæller til en kendt og en ny, et nyt ægteskab (sønnens andet), et adoptivbarn, en mulig
    dublet (onklens Clara uden fødselsdag) og en løs person (x)."""
    return liste(post("far", gift=[G1], bopael="Hemmelig Allé 7, 4321 Fjernby"), post("son", "Søn", foraelder="far", gift=[
        aegte("Ida"), aegte("Eva", "1990-01-01")]), post("a", foraelder="far", gift=[aegte("Dora")], **extra),
        post("b", foraelder="son", kuld=2), post("c", foraelder="a", sted="Prøveby"), post("d", foraelder="a", tekst="Adoptivsøn."),
        post("onkel", gift=[aegte("Clara", foedt=None)]), post("x"), udgave=udgave)


LISTER = [_slaegten("L1"), _slaegten("L2", stilling=["smed"]), _slaegten("L3", stilling=["smed"], doed="2010-01-01")]


def _fil(sti, v):
    sti.write_text(json.dumps(v, ensure_ascii=False), encoding="utf-8")
    return str(sti)


def _sammenlign(tmp, lister, *rettelser):
    assert ps.main([*(str(tmp / f"{x['udgave']}.json") for x in lister), "--gammel-stamtavle", str(tmp / "stam"), "--gammel-udgave", "S",
                    "--slaegtsnavn", "Prøve", "--ud", str(tmp / "s"), *rettelser]) == 0


def _forbered(tmp, lister=LISTER, stam=STAM):
    """Stamtavle, lister, sammenligning, eksport og den første basis, lavet af de rigtige kommandoer."""
    stam, l = _fil(tmp / "stam", stam), [_fil(tmp / f"{x['udgave']}.json", x) for x in lister]
    _sammenlign(tmp, lister)
    for x, f in zip(lister, l):
        assert pe.main([f, "--pdf-sha256", "0", "--ud", str(tmp / f"{x['udgave']}.eks")]) == 0
    assert pb.main([stam, "--udgave", "S", "--sammenligning", str(tmp / "s"), "--slaegtsnavn", "Prøve", "--ud", str(tmp / "S.basis")]) == 0


def _koer(tmp, u, basis_, svar=None):
    arg = [str(tmp / f"{u}.eks"), "--poster", str(tmp / f"{u}.json"), "--basis", str(tmp / f"{basis_}.basis"),
           "--sammenligning", str(tmp / "s"), "--ud", str(tmp / f"{u}.plan")]
    if svar is not None:
        p = json.loads((tmp / f"{u}.plan").read_text(encoding="utf-8"))
        arg += ["--svar", _fil(tmp / f"{u}.svar", {k: p[k] for k in ("basis_sha256", "eksport_sha256")} | {"kort": svar})]
    assert pt.main(arg) == 0
    return json.loads((tmp / f"{u}.plan").read_text(encoding="utf-8"))


def _godkend(tmp, u, basis_, p, **valg):
    """Godkender alle dele, undtagen dem i `valg`, og skriver det, næste liste holdes op mod."""
    fil = _fil(tmp / f"{u}.godkendt", {"plan_sha256": p["plan_sha256"], "dele": dict.fromkeys(pa.dele_i(p), "godkendt") | valg})
    return pa.main(["godkend", str(tmp / f"{u}.plan"), fil, "--eksport", str(tmp / f"{u}.eks"), "--poster", str(tmp / f"{u}.json"),
                    "--basis", str(tmp / f"{basis_}.basis"), "--sammenligning", str(tmp / "s"), "--ny-basis", str(tmp / f"{u}.basis")])


SVAR = {"MULIG_DUBLET": "ny", "UDEN_BAAND": "ikke_oprettet", "IKKE_ALMINDELIGT_BARN": "adoptivbarn"}


def _besvar(tmp, u, basis_):
    """Svarer på kortene i runder, som et menneske ville."""
    svar, p = {}, _koer(tmp, u, basis_)
    while nye := {k["id"]: {"valg": SVAR[k["grund"]]} for k in p["kort"]}:
        svar |= nye
        p = _koer(tmp, u, basis_, svar)
    assert _godkend(tmp, u, basis_, p) == 0
    return p


def test_en_slaegt_gennem_tre_lister(tmp_path, capsys):
    _forbered(tmp_path)
    p1, p2, p3 = (_besvar(tmp_path, *x) for x in (("L1", "S"), ("L2", "L1"), ("L3", "L2")))
    def a(p, u):
        return next(r for r in p["personer"] if f"{u}#a" in r["noegler"])
    assert [(a(p, u)["udfald"], a(p, u)["id"], a(p, u)["doedsfald"]) for p, u in ((p1, "L1"), (p2, "L2"), (p3, "L3"))] == [
        ("ny", "L1#a", False), ("kendt", "L1#a", False), ("kendt", "L1#a", True)]
    assert {f["familie_id"]: boern(f) for f in fam(p1, "opret")} == {
        "L1#son/v2": ["L1#b"], "L1#a/v1": ["L1#c", "L1#d"], "L1#onkel/v1": []}
    assert boern(fam(p1, "udvid")[0]) == ["L1#a"]
    for p in (p2, p3):      # ingen ny, ingen kort, og den fravalgte bliver ikke spurgt igen
        assert p["optaelling"]["personer"] == {"kendt": 12, "ikke_oprettet": 1} and p["kort"] == []
    smed = [next(r for r in p["paastande"] if r["type"] == "stilling") for p in (p2, p3)]
    assert [(r["udfald"], r["mod"]) for r in smed] == [("nyt_faktum", None), ("bekraeftet", "L2#a")]
    b = json.loads((tmp_path / "L3.basis").read_text(encoding="utf-8"))
    assert len(b["personer"]) == 13 and [x["id"] for x in b["fravalgte"]] == ["L1#x"]
    ens = pb.paa_identitet(b["personer"] + b["fravalgte"], json.loads((tmp_path / "s").read_text(encoding="utf-8"))["identitet"])
    assert {len(v) for v in ens.values()} == {1} and len(ens) == 14             # ingen findes to gange
    assert paa_id(b["personer"])["L1#a"]["doed"]
    ude = "".join(capsys.readouterr())
    assert not any(x in ude for x in ("Eva", "Dora", "Hemmelig", "2010"))
    assert {stat.S_IMODE((tmp_path / f).stat().st_mode) for f in ("L1.plan", "L1.basis")} == {0o600}


def test_bopael_naar_hverken_planen_eller_basis(tmp_path):
    _forbered(tmp_path)
    _besvar(tmp_path, "L1", "S")
    for f in ("L1.plan", "L1.basis"):
        ud = (tmp_path / f).read_text(encoding="utf-8")
        assert not any(x in ud for x in ("Hemmelig", "Allé", "4321", "Fjernby")) and "Far" in ud


@pytest.mark.parametrize("sted", ["plan", "node"])
def test_bopael_i_en_uddata_stopper(sted):
    res = _slaegten("L1")
    e, noder = pe.eksport(res), ps.noder_af_liste(res)
    p = {"paastande": [{"noegle": "L1#a", "trykt": "smed"}]}
    pt.kontrol_bopael(res, e, p, noder)
    if sted == "plan":
        p["paastande"][0]["trykt"] = "smed i Fjernby"
    else:
        noder[0]["stilling"] = ["ejer af Hemmelig Allé"]
    with pytest.raises(pb.TillaegFejl, match="BOPAEL_I_TILLAEG:L1#(a|far)"):
        pt.kontrol_bopael(res, e, p, noder)


def test_foraeldet_svar_og_forkerte_filer_stopper(tmp_path, capsys):
    _forbered(tmp_path)
    p = _koer(tmp_path, "L1", "S")
    assert _godkend(tmp_path, "L1", "S", p) == 2 and "KORT_UBESVARET" in capsys.readouterr().err
    assert not (tmp_path / "L1.basis").exists()
    arg = [str(tmp_path / "L1.eks"), "--poster", str(tmp_path / "L1.json"), "--basis", str(tmp_path / "S.basis"),
           "--sammenligning", str(tmp_path / "s"), "--ud", str(tmp_path / "L1.plan")]
    svar = _fil(tmp_path / "svar", {"basis_sha256": "0", "eksport_sha256": p["eksport_sha256"], "kort": {}})
    assert pt.main([*arg, "--svar", svar]) == 2 and "SVAR_FORAELDET" in capsys.readouterr().err
    arg[2] = str(tmp_path / "L2.json")
    assert pt.main(arg) == 2 and "LISTE_OG_EKSPORT_PASSER_IKKE" in capsys.readouterr().err


@pytest.mark.parametrize("fil,fejl", [("L1.json", "LISTE_OG_EKSPORT_PASSER_IKKE"), ("S.basis", "ARK_FORAELDET"), ("s", "PLAN_PASSER_IKKE")])
def test_godkendelsen_stopper_naar_filerne_er_andre_end_planens(tmp_path, capsys, fil, fejl):
    _forbered(tmp_path)
    p = _besvar(tmp_path, "L1", "S")
    (tmp_path / "L1.basis").unlink()
    v = json.loads((tmp_path / fil).read_text(encoding="utf-8"))
    if fil == "L1.json":
        v["poster"].pop()
    elif fil == "S.basis":
        v["personer"][0]["doed"] = True
    else:
        v["identitet"]["L1#x"] = v["identitet"]["S#I-1"]
    _fil(tmp_path / fil, v)
    assert _godkend(tmp_path, "L1", "S", p) == 2 and fejl in capsys.readouterr().err and not (tmp_path / "L1.basis").exists()


def test_begge_kommandoer_kontrollerer_bopaelen(tmp_path, capsys, monkeypatch):
    _forbered(tmp_path)
    p = _besvar(tmp_path, "L1", "S")
    for f in ("L1.plan", "L1.basis"):
        (tmp_path / f).rename(tmp_path / f"{f}-gammel")

    def stop(*_):
        raise pb.TillaegFejl("BOPAEL_I_TILLAEG:L1#far")
    monkeypatch.setattr(pt, "kontrol_bopael", stop)
    monkeypatch.setattr(pa, "kontrol_bopael", stop)
    arg = [str(tmp_path / "L1.eks"), "--poster", str(tmp_path / "L1.json"), "--basis", str(tmp_path / "S.basis"),
           "--sammenligning", str(tmp_path / "s"), "--ud", str(tmp_path / "L1.plan")]
    assert pt.main(arg) == 2 and not (tmp_path / "L1.plan").exists()
    (tmp_path / "L1.plan-gammel").rename(tmp_path / "L1.plan")
    assert _godkend(tmp_path, "L1", "S", p) == 2 and not (tmp_path / "L1.basis").exists()
    assert capsys.readouterr().err.count("BOPAEL_I_TILLAEG") == 2


def test_planens_kontrolsum_foelger_svarene(tmp_path):
    _forbered(tmp_path)
    foer, igen = _koer(tmp_path, "L1", "S"), _koer(tmp_path, "L1", "S", {})
    k = kort(foer, "UDEN_BAAND")[0]["id"]
    ny, fra = (_koer(tmp_path, "L1", "S", {k: {"valg": v}})["plan_sha256"] for v in ("ny", "ikke_oprettet"))
    assert foer["plan_sha256"] == igen["plan_sha256"] and len({foer["plan_sha256"], ny, fra}) == 3


# --- fund fra gennemgangen (#883)

def test_en_person_i_basis_med_noder_i_to_identiteter_stopper():
    b = basis(person("far"), person("ole"))
    e, noder, s = opdeling(b, liste(post("far")))
    b["personer"][0]["noder"].append(b["personer"].pop(1)["noder"][0])
    with pytest.raises(pb.TillaegFejl, match="BASIS_FLERE_IDENTITETER:S#I-1"):
        laeg(e, noder, s, b, {})


@pytest.mark.parametrize("felt,type_,k", [("foedt", "fødsel", "foedsel"), ("doed", "død", "doed")])
def test_modstrid_med_en_kilde_gaar_forud_for_mere_praecis_mod_en_anden(felt, type_, k):
    b = med_node(basis(person("far", **{felt: "1950"})), **{k: dato("1950-01-02")})
    kob = [("L0#far", "S#I-1"), ("L1#far", "S#I-1")]
    p = plan(liste(post("far", **{felt: "1950-03-04"})), b, samme=kob)
    assert (en(p, type_), len(p["kort"])) == (("kort", None, "L0#far"), 1)
    assert en(plan(liste(post("far", **{felt: "1950-01-02"})), b, samme=kob), type_)[0] == "bekraeftet"


def test_modstrid_gaar_ogsaa_forud_for_navnet():
    b = med_node(basis(person("anton", foedt="1950-01-02")), navn="Anton Bo")
    p = plan(liste(post("far", "Anton Carl", foedt="1950-01-02")), b, samme=[("L0#far", "S#I-1")])
    assert (en(p, "navn")[::2], [k["grund"] for k in p["kort"]]) == (("kort", "L0#far"), ["MODSTRID_NAVN"])


@pytest.mark.parametrize("valg,levende", [("levende", True), ("doed", False)])
def test_poster_der_er_uenige_om_doedstegnet_er_et_kort(valg, levende):
    l = liste(post("far", gift=[aegte("Eva", doed="1999-01-01")]), post("e", "Eva", koen="kvinde", gift=[aegte("Far")]))
    kob = [("L1#far/v1", "L1#e")]
    k, = plan(l, FAR, samme=kob)["kort"]
    assert (k["id"], k["valg"]) == ("LEVENDE_ELLER_DOED:L1#e+L1#far/v1", ["levende", "doed"])
    p = plan(l, FAR, {k["id"]: valg}, samme=kob)
    assert (af(p, "e")["udfald"], af(p, "e")["levende"], p["kort"]) == ("ny", levende, [])
    # den, der er levende, har ingen dødsdato
    assert opl(p, "død", "far/v1")[0]["udfald"] == ("kun_i_teksten" if levende else "nyt_faktum")


def test_uenighed_om_doedstegnet_paa_en_kendt_afgoer_kun_doedsfaldet():
    l = liste(post("far", gift=[aegte("Mor", doed="1999-01-01")]), post("mor", koen="kvinde", gift=[aegte("Far")]))
    k, = plan(l, PAR)["kort"]
    assert k["grund"] == "LEVENDE_ELLER_DOED" and af(plan(l, PAR), "mor")["udfald"] == "kendt"
    for valg, doed in (("levende", False), ("doed", True)):
        r = af(plan(l, PAR, {k["id"]: valg}), "mor")
        assert (r["udfald"], r["levende"], r["doedsfald"]) == ("kendt", None, doed)
    doed = basis(person("far", gift=[hustru("Mor", doed="1999-01-01")]))
    assert plan(l, doed)["kort"] == []              # vi ved det allerede; listens tavshed er ingen modstrid


@pytest.mark.parametrize("ny", [{"titel": "friherre"}, {"titel": "Freiherr"}, {"titel": "lensbaron"}, {"stilling": ["friherre"]},
                                {"stilling_foran": "smed, greve"}, {"stilling": ["smed, greve"]}, {"stilling": ["greve til Prøvegård"]}])
def test_enhver_ny_adelstitel_er_et_kort_ogsaa_som_en_del(ny):
    l = liste(post("far", **ny))
    t = "titel" if "titel" in ny else "stilling"
    for b, udfald in ((FAR, "nyt_faktum"), (basis(person("far", titler=["prins"])), "aendret")):
        k, = plan(l, b)["kort"]
        assert (k["grund"], k["valg"]) == ("NY_ADELSTITEL", [udfald, "kun_i_teksten"])
        assert en(plan(l, b, {k["id"]: "kun_i_teksten"}), t)[0] == "kun_i_teksten"
        assert en(plan(l, b, {k["id"]: udfald}), t)[0] in ("nyt_faktum", "aendret")


def test_en_titel_vi_har_er_ikke_et_kort():
    for ny in ({"stilling_foran": "smed, Greve"}, {"stilling": ["greve til Prøvegård"]}, {"titel": "lensgreve"}):
        assert plan(liste(post("far", **ny)), basis(person("far", titler=["greve"])))["kort"] == []
    assert plan(liste(post("far", stilling=["Grevskabets forvalter", "fotograf"])), FAR)["kort"] == []


def test_ny_adelstitel_i_begge_poster_er_et_kort_med_et_svar():
    l = liste(post("far", titel="greve", gift=[aegte("Mor")]), post("mor", koen="kvinde", gift=[aegte("Far", stilling_foran="smed, greve")]))
    k, = plan(l, PAR)["kort"]
    for valg, udfald in (("kun_i_teksten", {"kun_i_teksten"}), ("nyt_faktum", {"nyt_faktum"})):
        p = plan(l, PAR, {k["id"]: valg})
        assert {r["udfald"] for r in p["paastande"] if r["trykt"] in ("greve", "smed, greve")} == udfald and p["kort"] == []


@pytest.mark.parametrize("mor", [_person("Mor"), _person(None, foedt=None)])
def test_falder_en_foraelder_i_noten_vaek_gaettes_der_ikke_paa_aegteskabet(mor):
    b = basis(person("far"), person("mor", koen="kvinde"))
    b["fravalgte"] = [b["personer"].pop(1)]
    l = liste(post("far", gift=[aegte("Ny", "1985-01-01")]), post("a", noter=[_person("Far"), mor]))
    k, = kort(plan(l, b), "ANDEN_FORAELDER_UVIS")
    assert (k["noegler"], k["mod"]) == (["L1#a", "L1#a/f1", "L1#far", "S#I-1"], ["L1#far/v1"])
    p = plan(l, b, {k["id"]: {"valg": "familie", "vaerdi": "L1#far/v1"}})
    assert boern(fam(p, "opret")[0]) == ["L1#a"]
    kuld = plan(liste(post("far", gift=[aegte("Ny", "1985-01-01")]), post("a", noter=[_person("Far"), mor], foraelder="far", kuld=1)), b)
    assert [k["grund"] for k in kuld["kort"]] == ["ANDEN_FORAELDER_UVIS"]


@pytest.mark.parametrize("navn,foedt,er_kort", [("Anna", "1950-01-03", True), ("Anna Marie", "1960-01-02", True), ("Bodil", "1950-01-03", False)])
def test_faelles_navn_med_et_andet_barn_af_samme_foraelder_er_et_kort(navn, foedt, er_kort):
    b = basis(person("far", gift=[hustru("Mor")], boern=(2, 2)), person("anna marie", foedt="1950-01-02", koen="kvinde"))
    for l in (liste(post("far", gift=[G1]), post("a", navn, foedt=foedt, foraelder="far", koen="kvinde")),
              liste(post("mor", koen="kvinde", gift=[aegte("Far")]), post("a", navn, foedt=foedt, foraelder="mor", koen="kvinde"))):
        assert [k["noegler"] for k in kort(plan(l, b), "MULIG_DUBLET")] == ([["L1#a", "S#I-2"]] if er_kort else [])
    # og inden for listen, også når forælderen selv er ny
    l = liste(post("ny", foraelder="far"), post("x", "Anna Marie", foedt="1950-01-02", foraelder="ny"), post("a", navn, foedt=foedt, foraelder="ny"))
    assert [k["noegler"] for k in kort(plan(l, FAR), "MULIG_DUBLET")] == ([["L1#a", "L1#x"]] if er_kort else [])


def test_faelles_navn_med_et_barn_af_en_anden_er_intet_kort():
    b = basis(person("far"), person("onkel", boern=(3, 3)), person("anna marie", foedt="1950-01-02", koen="kvinde"))
    assert kort(plan(liste(post("a", "Anna", foedt="1960-01-02", foraelder="far")), b), "MULIG_DUBLET") == []


@pytest.mark.parametrize("viet,er_kort", [("1975-05-05", True), ("1975", True), ("1975-09-09", True), ("1976-05-05", False)])
def test_samme_vielse_med_samme_person_er_et_kort(viet, er_kort):
    l = liste(post("far", gift=[aegte("Kis Holm", viet, foedt=None)]))
    assert [k["mod"] for k in kort(plan(l, basis(person("far", gift=[hustru("Kirsten Holm")]))), "MULIG_DUBLET")] == ([["S#I-1/v1"]] if er_kort else [])
    l = liste(post("far", gift=[aegte("Kis Holm", viet, foedt=None)]), post("k", "Kirsten Holm", koen="kvinde", gift=[aegte("Far")]))
    assert [k["noegler"] for k in kort(plan(l, FAR, samme=[("L1#far", "S#I-1"), ("L1#k/v1", "S#I-1")]), "MULIG_DUBLET")] == (
        [["L1#far/v1", "L1#k"]] if er_kort else [])


def test_en_kendts_nye_navn_i_listen_sammenlignes_med_de_nye():
    b = basis(person("b"), person("eva mølleby", foedt="1950-02-03", koen="kvinde"))
    l = liste(post("b", gift=[aegte("Eva Smed", foedt=None)]), post("e", "Eva Smed", foedt="1950-02-03", koen="kvinde"))
    k, = kort(plan(l, b), "MULIG_DUBLET")
    assert (k["noegler"], k["valg"]) == (["L1#b/v1", "S#I-2"], ["ny", "ikke_oprettet", "kobling"])


# --- rester efter efterprøvningen (#883)

@pytest.mark.parametrize("navn,foedt,er_kort", [("Eva Prøve", "1950-02-04", True), ("Eva Prøwe", "1951-12-31", True), ("Eva Prøve", "1952-01-01", False),
                                                ("Eva Dorthea", "1950-02-04", False)])
def test_samme_fulde_navn_med_hoejst_et_aar_imellem_er_et_kort(navn, foedt, er_kort):
    l = liste(post("a", gift=[aegte("Eva Prøve", foedt="1950-02-03")]), post("e", navn, foedt=foedt, foraelder="far", koen="kvinde"))
    assert [k["noegler"] for k in kort(plan(l, basis(person("a"), person("far"))), "MULIG_DUBLET")] == ([["L1#a/v1", "L1#e"]] if er_kort else [])
    # og mod dem, vi har, uden noget fælles bånd
    l, b = liste(post("e", navn, foedt=foedt, foraelder="far", koen="kvinde")), basis(person("far"), person("eva", foedt="1950-02-03", koen="kvinde"))
    e, noder, s = opdeling(b, l)
    s["mulige"] = []
    assert [k["mod"] for k in kort(laeg(e, noder, s, b, {}), "MULIG_DUBLET")] == ([["S#I-2"]] if er_kort else [])


@pytest.mark.parametrize("navn,viet,foedt,er_kort", [
    ("Clara Lund", "1976-01-01", None, True), ("Clara Holm", "1985-05-05", "1952-03-04", True), ("Clara Lund", None, None, True),
    ("Dora Holm", "1976-01-01", None, False)])
def test_faelles_navn_hos_samme_aegtefaelle_er_et_kort_uanset_aaret(navn, viet, foedt, er_kort):
    b = basis(person("far", gift=[hustru("Clara Holm", "1975-12-31", foedt=foedt and "1950-03-04")]))
    l = liste(post("far", gift=[aegte(navn, viet, foedt=foedt)]))
    e, noder, s = opdeling(b, l)
    s["mulige"] = []
    s["identitet"]["L1#far/v1"] = 99
    assert [k["mod"] for k in kort(laeg(e, noder, s, b, {}), "MULIG_DUBLET")] == ([["S#I-1/v1"]] if er_kort else [])


def test_et_svar_om_en_kendt_gaelder_kun_den_person():
    """Rettes koblingen fra Anton til Bo, er spørgsmålet et andet, selv om det er samme post i listen."""
    b = basis(person("anton", foedt="1950-01-02"), person("bo", foedt="1960-06-06"))
    l = liste(post("c", "Carl", foedt="1955-05-05", titel="greve"))
    p = plan(l, b, samme=[("L1#c", "S#I-1")])
    assert [k["id"] for k in p["kort"]] == ["MODSTRID_FOEDSEL:L1#c+S#I-1", "MODSTRID_NAVN:L1#c+S#I-1", "NY_ADELSTITEL:L1#c+S#I-1"]
    svar = {k["id"]: {"valg": k["valg"][0]} for k in p["kort"]}
    igen = plan(l, b, svar, [("L1#c", "S#I-1")])        # en ny kørsel med samme kobling: hvert svar rammer
    assert (igen["kort"], igen["svar"], igen["overfloedige_svar"]) == ([], svar, {})
    q = plan(l, b, svar, [("L1#c", "S#I-2")])
    assert ([k["id"] for k in q["kort"]], q["svar"], q["overfloedige_svar"]) == ([k.replace("I-1", "I-2") for k in svar], {}, svar)


def test_et_svar_om_en_kendts_doed_familie_eller_vielse_gaelder_kun_den_post():
    l = liste(post("far", gift=[aegte("Mor", "1976-06-06", doed="1999-01-01")]), post("mor", koen="kvinde", gift=[aegte("Far", "1976-06-06")]), post("a", foraelder="far"))
    b = basis(person("far", gift=[hustru("Mor")]), person("a"))
    assert [k["id"] for k in plan(l, b)["kort"]] == [
        "LEVENDE_ELLER_DOED:L1#far/v1+L1#mor+S#I-1/v1", "MODSTRID_VIELSE:L1#far+L1#far/v1+L1#mor+L1#mor/v1+S#I-1/v1",
        "NYT_BAAND_TIL_KENDT:L1#a+L1#far+L1#mor/v1+S#I-1+S#I-2"]


def test_et_valg_der_kun_er_forsvundet_for_nu_stiller_kortet_igen():
    l, b = liste(post("far", titel="grevinde")), basis(person("far", titler=["Comtesse"]))
    k, = plan(l, b)["kort"]
    assert k["valg"] == ["aendret", "kun_i_teksten"]
    svar = {k["id"]: {"valg": "nyt_faktum"}}
    p = plan(l, b, svar)
    assert (p["kort"], p["svar"], p["overfloedige_svar"]) == ([k], {}, svar)
    with pytest.raises(pb.TillaegFejl, match="SVAR_UGYLDIGT"):
        plan(l, b, {k["id"]: "ny"})


@pytest.mark.parametrize("l,fejl", [(liste(post("far", gift=[aegte("Far")]), post("a", foraelder="far")), "L1#far"),
                                    (liste(post("far"), post("a", "Far", foraelder="far")), "L1#a")])
def test_en_person_i_familie_med_sig_selv_stopper_med_noeglen(l, fejl):
    e, noder, s = opdeling(FAR, l)
    s["identitet"] = dict.fromkeys(s["identitet"], s["identitet"]["S#I-1"]) | {k: 99 for k in s["identitet"] if k == "L1#a" and fejl != k}
    with pytest.raises(pb.TillaegFejl, match=f"^KOBLET_MED_SIN_EGEN_FAMILIE:{fejl}$"):
        laeg(e, noder, s, FAR, {})


@pytest.mark.parametrize("l", [liste(post("far"), post("a", "Far", foedt=None, foraelder="far")), liste(post("far", gift=[aegte("Far", foedt=None)]))])
def test_ingen_er_en_dublet_af_sin_egen_foraelder_eller_aegtefaelle(l):
    assert kort(plan(l, FAR), "MULIG_DUBLET") == []

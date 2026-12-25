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


def _plan(personer=(), familier=()):
    """En færdig plan, skrevet i hånden."""
    return {"personer": [{"udfald": "ny", "levende": True, "noegler": [p["id"]]} | p for p in personer],
            "familier": [{"boern": []} | f for f in familier]}


def test_laeg_til_bygger_videre_uden_at_aendre_sit_input():
    b = basis(person("anton", gift=[hustru("Clara")]), person("børge"))
    n = ps.noder_af_liste(liste(post("anton", titel="greve", stilling=["smed"]), post("ole", foraelder="anton"),
                                post("eva"), post("ida", gift=[aegte("Finn")], foraelder="anton")))
    i = ident(ps.noder_af_stamtavle(stamtavle(person("anton", gift=[hustru("Clara")]), person("børge")), "S"), n)
    foer = copy.deepcopy(b)
    c = pb.laeg_til(b, _plan([{"udfald": "kendt", "id": "S#I-1", "noegler": ["L1#anton"], "levende": None}, {"id": "L1#ole"},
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
        pb.laeg_til(c, _plan([{"udfald": "kendt", "id": "S#I-1", "noegler": ["L1#anton"], "levende": None}]), n, i)


def test_ukendt_id_i_en_familie_stopper():
    b = basis(person("anton"))
    b["familier"].append({"id": "x", "partnere": ["S#I-9"], "boern": [], "boern_uvist": []})
    with pytest.raises(pb.TillaegFejl, match="BASIS_UKENDT_PERSON"):
        pb.laeg_til(b, _plan(), [], {})


@pytest.mark.parametrize("del_", ["personer", "familier"])
def test_ubesvaret_kort_stopper_den_naeste_basis(del_):
    with pytest.raises(pb.TillaegFejl, match="KORT_UBESVARET"):
        pb.laeg_til(basis(person("anton")), {"personer": [], "familier": []} | {del_: [{"udfald": "kort"}]}, [], {})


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
    return pt.laeg_plan(e, s, b, svar)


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
    assert (k["grund"], k["mod"]) == ("MULIGT_TRAEF", ["S#I-1", "S#I-2"])
    assert af(laeg(e, noder, s, b, {k["id"]: {"valg": "kendt", "vaerdi": "S#I-2"}}), "far")["basis_id"] == "S#I-2"
    with pytest.raises(pb.TillaegFejl, match="SVAR_UGYLDIGT"):
        laeg(e, noder, s, b, {k["id"]: {"valg": "kendt"}})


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


def test_svar_uden_kort_stopper():
    with pytest.raises(pb.TillaegFejl, match="SVAR_RAMMER_IKKE:1"):
        plan(liste(post("far")), FAR, {"UDEN_BAAND:L1#far": "ny"})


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
    assert (k["grund"], k["noegler"], k["mod"]) == ("ANDEN_FORAELDER_UVIS", ["L1#a", "S#I-1"], ["S#I-1/v1", "S#I-1/v2"])
    f, = fam(plan(l, TO, {k["id"]: {"valg": "familie", "vaerdi": "S#I-1/v2"}}), "udvid")
    assert (f["familie_id"], boern(f), f["boern"][0]["slaegt"]) == ("S#I-1/v2", ["L1#a"], "Prøve")
    p = plan(l, TO, {k["id"]: "kun_oplysning"})
    assert (rel(p, "a")["udfald"], p["kort"], fam(p, "udvid")) == ("kun_oplysning", [], [])
    with pytest.raises(pb.TillaegFejl, match="SVAR_UGYLDIGT"):
        plan(l, TO, {k["id"]: {"valg": "familie", "vaerdi": "S#I-9"}})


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
    with pytest.raises(pb.TillaegFejl, match="SVAR_UGYLDIGT"):
        plan(liste(post("far"), post("x")), PAR, {"UDEN_BAAND:L1#x": {"valg": "ny", "vaerdi": "S#I-7"}})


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

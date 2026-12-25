"""Alle personer her er opdigtede (repoet er offentligt)."""
import copy
import hashlib
import json
import stat

import pytest

import presens_basis as pb
import presens_eksport as pe
import presens_sammenlign as ps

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

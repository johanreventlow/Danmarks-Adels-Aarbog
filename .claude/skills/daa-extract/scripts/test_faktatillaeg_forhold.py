"""Tests for 7b L3, opgave 6: planens godser og embeder bliver til ark og pakke. Planen laves af det rigtige planprogram. Alle navne og ord er opdigtede."""
from __future__ import annotations

import copy
import hashlib
import json
import re
import stat
from pathlib import Path

import pytest

import build_import_manifest as bim
import faktatillaeg as ft
import faktatillaeg_ark as fa
import faktatillaeg_binding as fb
import faktatillaeg_forhold as ff
import tillaeg_pakke as tp
from faktatillaeg_opslag import maal_noegle
from test_faktatillaeg import f, gods, org, person, udtraek

IMPORT = "8ab2b212-8479-4c44-a534-8bf9b87cc080"
N = [f"{i:08d}-0000-4000-8000-000000000000" for i in range(20)]
REGLER = {"person.estate": ("person-estate-v1", "gods"), "event.acquisition": ("event-acquisition-v1", "gods"), "person.office": ("person-office-v1", "organisation"),
          "event.appointment": ("event-appointment-v1", "organisation"), "person.court_office": ("person-court-office-v1", "organisation"),
          "person.military_service": ("person-military-service-v1", "organisation")}
TEKSTER = [("person.estate", "til Prøvegaard 1701-1710"), ("person.office", "Amtmand i Prøve Amt 1712-31"), ("person.estate", "til Opdigtsgaard"),
           ("event.acquisition", "køber Kvastegaard 1720 af sin Broder Ib"), ("person.estate", "Bakkegaard 1700-10 og Dalsgaard 1711"),
           ("event.appointment", "de opdigtede Amtmænd over Testø Amt"), ("person.court_office", "nævnes 1702 som Kammerjunker"), ("event.dismissal", "afsked som Oberst 1730"),
           ("person.military_service", "Ritmester ved Kvaste Regiment 1715"), ("person.estate", "til Vrimlegaard i Testby Sogn 1740")]
#: Ord, ingen udskrift må rumme.
HEMMELIGE = ("gaard", "Amt", "Testby", "Broder", "Ib", "Regiment", "Kammerjunker", "Oberst", "Lindholm", "Holm")


def dele(t, **k):
    return {n: [t.index(v), t.index(v) + len(v)] for n, v in k.items()}


class Sag:
    def __init__(self):
        t = [x for _, x in TEKSTER]
        self.u = udtraek(*[f(N[i], p, x, person_id=i + 1) for i, (p, x) in enumerate(TEKSTER)], godser=[gods(31, "Prøvegaard")], organisationer=[org(41, "Prøve Amt")])
        self.udsnit = {
            N[3]: {"dele": dele(t[3], navn="Kvastegaard", periode="1720", maade="køber"), "hvorfor": "x"},
            N[4]: {"flere": [{"dele": dele(t[4], navn="Bakkegaard", periode="1700-10")}, {"dele": dele(t[4], navn="Dalsgaard", periode="1711")}], "hvorfor": "x"},
            N[5]: {"dele": dele(t[5], navn="Testø Amt"), "laest": {"rolle": "Amtmand", "periode": "1725-1730"}, "hvorfor": "x"},
            N[6]: {"dele": dele(t[6], rolle="Kammerjunker", periode="1702"), "form": "naevnt", "hvorfor": "x"},
            N[7]: {"grund": "bliver_i_biografien", "hvorfor": "x"}}
        self.citater = self.steder = None
        self.konflikter, self.linjer = [], []
        self.kald = []

    def tekst(self, i, ny, **svar):
        next(x for x in self.u["forslag"] if x["noegle"] == N[i])["tekst"] = ny
        if svar:
            self.udsnit[N[i]] = {"hvorfor": "x", **svar}

    def forslag(self) -> dict:
        ud = []
        for x in self.u["forslag"]:
            v = {"raw": x["tekst"]} if x["praedikat"].startswith("event.") else x["tekst"]
            ud.append({"noegle": x["noegle"], "version": 1, "praedikat": x["praedikat"], "value": v, "value_sha256": bim._sha(v), "persona_key": f"p-{x['person_id']}",
                       "persona_id": f"{800 + x['person_id']:08d}-0000-4000-8000-000000000000", "person_id": x["person_id"], "hovedposter": 1})
        pr = sorted({*REGLER, "event.dismissal"})
        return {"schema_version": "tillaeg-forslag-v1", "regler": {}, "grunde": ["bliver_i_biografien"], "bindinger": [], "forslag": ud,
                "import": {"id": IMPORT, "import_key": "proeve-l3", "status": "forberedt", "koersel": 1, "source_id": 7, "overgange": 0, "ark_sha256": None,
                           "praedikater": pr, "profiler": [{"profile_id": "a", "profile_sha256": "a" * 64}]},
                "forholdsregler": {p: {"regel": r, "art": a} for p, (r, a) in REGLER.items()},
                "personaer": [{k: x[k] for k in ("persona_key", "persona_id", "person_id")} for x in ud],
                "synlige": {"personer": [1, 2, 3, 5], "par": [], "familier": [], "kredse": []}}

    def psql(self, fil, variabler):
        self.kald.append(json.loads(Path(variabler["fil"]).read_text()))
        return 0, json.dumps({"konflikter": self.konflikter, "linjer": self.linjer}), ""

    def laeg(self, rod: Path) -> list:
        g, m = rod / "godkendt", rod / "mappe"

        def fil(mappe, navn, v):
            mappe.mkdir(mode=0o700, exist_ok=True)
            (mappe / navn).write_bytes(v if isinstance(v, bytes) else json.dumps(v, ensure_ascii=False).encode())
            return hashlib.sha256((mappe / navn).read_bytes()).hexdigest()

        u_sha = [fil(d, "udtraek.json", self.u) for d in (g, m)][0]
        svar = {k: {"version": 1, **v} for k, v in self.udsnit.items()}
        plan = ft.laeg_plan(self.u, svar)
        plan["grundlag"] = {"import_key": "proeve-l1a", "udtraek_sha256": u_sha, "udsnit_sha256": fil(g, "udsnit.json", svar)}
        plan_sha = [fil(d, "plan.json", plan) for d in (g, m)][0]
        ark_sha = fil(g, "ark.html", b"<html>opdigtet</html>")
        fil(g, "godkendelse.json", {"ark_sha256": ark_sha, "plan_sha256": plan_sha, "grundlag": plan["grundlag"], "svar": fb.SVAR_I_ORDEN})
        fil(m, "binding-L3.json", {"format": fb.FORMAT, "leverance": "L3", "import_key": "proeve-l1a", "ark_sha256": ark_sha, "godkendt_plan_sha256": plan_sha,
                                   "plan_sha256": plan_sha, "udtraek_sha256": u_sha, "p_maal": fb.find_maal(self.u, plan, "L3"),
                                   "tilstand": {"samlet": "b" * 64, "dele": {"person": "d" * 64}}, "efter_import": "proeve-l2"})
        fil(m, "forslag.json", self.forslag())
        lister = {n: v for n, v in (("citater", self.citater), ("steder", self.steder)) if v is not None}
        if lister:
            fil(m, "afgoerelser.json", {"format": fa.AFGOERELSE_FORMAT, "ark_sha256": ark_sha, "godkendt_plan_sha256": plan_sha, "besluttet_af": "prøven", "grund": "opdigtet",
                                        **lister})
        return ["--godkendt", str(g), "--mappe", str(m), "--leverance", "L3"]


@pytest.fixture
def sag():
    return Sag()


def koer(sag, tmp_path, capsys, *mere, psql=None):
    kode = fa.main([*sag.laeg(tmp_path), *mere], psql or sag.psql)
    ud = capsys.readouterr()
    assert not [w for w in HEMMELIGE if w in ud.out + ud.err], "bogens ord på skærmen"
    return kode, json.loads(ud.out) if ud.out else None, ud.err.strip()


def laes(tmp_path, navn):
    return json.loads((tmp_path / "mappe" / navn).read_text())


def intet_ark(tmp_path):
    sti = tmp_path / "mappe" / "ark.json"
    return not sti.exists() or sti.read_text() == fb.IKKE_FAERDIG


def byg(sag, tmp_path, capsys):
    assert koer(sag, tmp_path, capsys)[0::2] == (0, "")
    return json.loads((tmp_path / "mappe" / "ark.json").read_text()), *tp.byg((tmp_path / "mappe" / "ark.json").read_bytes(), sag.forslag())


def pos(i, ord_):
    t = TEKSTER[i][1]
    return {"char_from": t.index(ord_), "char_to": t.index(ord_) + len(ord_)}


def test_hver_slags_forhold_faar_serverens_form(sag, tmp_path, capsys):
    ark, _, _ = byg(sag, tmp_path, capsys)
    r = {x["noegle"]: x for x in ark["forhold"]}
    assert set(r) == set(N[:10]) - {N[7]} and all(r[N[i]]["person_id"] == i + 1 for i in range(10) if i != 7)
    ejer = {"kode": "ejer"}
    ny = lambda art, navn: {"ny": maal_noegle(art, navn)}
    assert r[N[0]]["forhold"] == [{"maal": {"id": 31}, "rolle": ejer, "periode": pos(0, "1701-1710"), "naevnt_som": False, "citat": pos(0, "Prøvegaard 1701-1710")}]
    assert r[N[1]]["forhold"] == [{"maal": {"id": 41}, "rolle": pos(1, "Amtmand"), "periode": pos(1, "1712-31"), "naevnt_som": False, "citat": pos(1, TEKSTER[1][1])}]
    # Uden periode; en hændelse, hvor broderen står uden for citatet.
    assert r[N[2]]["forhold"] == [{"maal": ny("gods", "Opdigtsgaard"), "rolle": ejer, "periode": None, "naevnt_som": False, "citat": pos(2, "Opdigtsgaard")}]
    assert r[N[3]]["forhold"][0]["citat"] == pos(3, "køber Kvastegaard 1720")
    # Et delt forslag: to forhold i ét element, hver med sit eget citat.
    assert [(x["maal"], x["periode"], x["citat"]) for x in r[N[4]]["forhold"]] == [
        (ny("gods", "Bakkegaard"), pos(4, "1700-10"), pos(4, "Bakkegaard 1700-10")), (ny("gods", "Dalsgaard"), pos(4, "1711"), pos(4, "Dalsgaard 1711"))]
    # Læste ord, der ikke står i teksten, sendes som tekst; et sammensat navn er ét mål.
    assert r[N[5]]["forhold"] == [{"maal": ny("organisation", "Testø Amt"), "rolle": {"tekst": "Amtmand"}, "periode": {"tekst": "1725-1730"}, "naevnt_som": False, "citat": pos(5, "Testø Amt")}]
    assert r[N[6]]["forhold"][0]["naevnt_som"] is True and r[N[6]]["forhold"][0]["maal"] == ny("organisation", "Kammerjunker")
    assert ark["dispositioner"] == [{"noegle": f"{N[7]}#{bim._sha({'raw': TEKSTER[7][1]})}", "praedikat": "event.dismissal", "grund": "bliver_i_biografien"}]
    assert ark["fakta"] == ark["vielser"] == [] and ark["vielser_i_kilden"] is None
    assert stat.S_IMODE((tmp_path / "mappe" / "ark.json").stat().st_mode) == 0o600


def test_rapporten_kan_holdes_op_mod_planens_antal(sag, tmp_path, capsys):
    _, r, _ = koer(sag, tmp_path, capsys)
    assert {k: r[k] for k in ("leverance", "i_alt", "forhold", "personer", "dispositioner_i_alt", "nye_godser", "nye_organisationer", "nye_godser_med_sted", "uden_periode", "naevnt_som",
                              "laeste_ord", "konflikter", "kort")} == {
        "leverance": "L3", "i_alt": 9, "forhold": 10, "personer": 9, "dispositioner_i_alt": 1, "nye_godser": 5, "nye_organisationer": 3, "nye_godser_med_sted": 1, "uden_periode": 1,
        "naevnt_som": 1, "laeste_ord": {"rolle": 1, "periode": 1}, "konflikter": {}, "kort": {}}


def test_pakken_har_nye_maal_foer_forhold_og_de_ventede_raekker(sag, tmp_path, capsys):
    ark, manifester, pakke = byg(sag, tmp_path, capsys)
    op = [o for m in manifester for o in m["operations"]]
    trin = [o["element_id"].split(":")[1] for o in op if o["element_id"].startswith("tillaeg:")]
    assert trin == ["godkendelse"] + ["accept"] * 9 + ["nyt_maal"] * 8 + ["forhold"] * 9
    g = op[0]
    noegler = sorted(maal_noegle(m["art"], m["navn"]) for m in ark["nye_maal"])
    assert g["nye_maal"] == noegler == sorted(o["element_id"].split(":")[2] for o in op if ":nyt_maal:" in o["element_id"]) and "nye" not in g
    assert g["antal"]["event.dismissal"] == 1 and len(g["dispositioner"]) == 1
    f0 = next(o for o in op if o["element_id"] == f"tillaeg:forhold:{N[0]}")
    assert f0["rule"] == "person-estate-v1" and f0["person_id"] == 1 and len(f0["forhold"]) == 1
    # Personerne 1, 2, 3 og 5 kan ses; den femte har to forhold. De nye mål kan altid ses.
    for laeser in ("anon", "medlem"):
        v = pakke["forventet_vaekst"][laeser]
        assert set(v["nulevende"].values()) == {0} and {k: n for k, n in v["andre"].items() if n} == {
            "forhold": 5, "paastande": 5, "konklusioner": 5, "citationer": 5, "godser": 5, "organisationer": 3}
    assert pakke["skrevne_raekker"] == {"relation": 10, "assertion": 10, "citation": 10, "conclusion": 10, "private.interpretation_promotion": 10, "estate": 5, "organisation": 3}


def test_fortrydelsen_venter_det_modsatte(sag, tmp_path, capsys):
    ark, _, pakke = byg(sag, tmp_path, capsys)
    d = sag.forslag()
    d["import"] |= {"status": "publiceret", "ark_sha256": pakke["ark_sha256"]}
    _, f = tp.byg((tmp_path / "mappe" / "ark.json").read_bytes(), d, "fortryd")
    assert f["forventet_vaekst"]["anon"]["andre"] == {k: -n for k, n in pakke["forventet_vaekst"]["anon"]["andre"].items()} and f["skrevne_raekker"] == pakke["skrevne_raekker"]
    d["import"]["status"] = "delvist skrevet"
    assert "skrevne_raekker" not in tp.byg((tmp_path / "mappe" / "ark.json").read_bytes(), d, "fortryd")[1]


@pytest.mark.parametrize("laest,ventet", [("Amtmænd", pos(5, "Amtmænd")), ("Amtmæn", {"tekst": "Amtmæn"})])
def test_laeste_ord_der_staar_i_teksten_bliver_positioner(sag, tmp_path, capsys, laest, ventet):
    sag.udsnit[N[5]]["laest"]["rolle"] = laest
    ark, _, _ = byg(sag, tmp_path, capsys)
    assert next(x for x in ark["forhold"] if x["noegle"] == N[5])["forhold"][0]["rolle"] == ventet


def steder(t, ord_):
    """Hver forekomst af ordet, uden hensyn til store og små bogstaver, forrest først."""
    return [{"char_from": m.start(), "char_to": m.end()} for m in re.finditer(ord_, t, re.I)]


def med_rolle(sag, t, laest):
    sag.tekst(5, t, dele=dele(t, navn="Testø Amt"), laest={"rolle": laest, "periode": "1725-1730"})


def rolle_i(ark):
    return next(x for x in ark["forhold"] if x["noegle"] == N[5])["forhold"][0]["rolle"]


def test_den_samme_skrivemaade_gaar_forud(sag, tmp_path, capsys):
    t = "amtmænd og siden Amtmænd over Testø Amt"
    med_rolle(sag, t, "Amtmænd")
    assert rolle_i(byg(sag, tmp_path, capsys)[0]) == steder(t, "Amtmænd")[1]


@pytest.mark.parametrize("t,laest", [
    ("Amtmænd og siden Amtmænd over Testø Amt", "Amtmænd"),      # to gange, skrevet ens
    ("Amtmænd over Testø Amt", "AMTMÆND"),                        # kun med en anden skrivemåde
    ("Amtmænd og siden amtmænd over Testø Amt", "AMTMÆND"),
])
def test_er_stedet_i_teksten_ikke_entydigt_bliver_det_et_kort(sag, tmp_path, capsys, t, laest):
    med_rolle(sag, t, laest)
    kode, r, fejl = koer(sag, tmp_path, capsys)
    assert (kode, fejl, r["kort"]) == (2, "FAKTATILLAEG_ARK_KORT", {"sted_i_teksten": 1}) and intet_ark(tmp_path)
    (k,) = laes(tmp_path, "kort.json")
    muligheder = steder(t, "Amtmænd")
    assert k == {"kort": "sted_i_teksten", "noegle": N[5], "nr": 0, "person_id": 6, "felt": "rolle", "tekst": t, "laest": laest, "muligheder": muligheder}
    assert sag.kald[-1]["forhold"][5]["forhold"][0]["rolle"] == muligheder[0]   # kopien spørges med den første, til kortet er besvaret
    sag.citater, sag.steder = [], [{**{a: b for a, b in k.items() if a != "kort"}, "svar": muligheder[-1]}]
    assert rolle_i(byg(sag, tmp_path, capsys)[0]) == muligheder[-1]


@pytest.mark.parametrize("svar", [{"char_from": 0, "char_to": 4}, {"tekst": "Amtmænd"}, "vis", {"char_from": False, "char_to": 7}])
def test_et_forkert_stedsvar_stopper(sag, tmp_path, capsys, svar):
    med_rolle(sag, "Amtmænd og siden Amtmænd over Testø Amt", "Amtmænd")
    koer(sag, tmp_path, capsys)
    (k,) = laes(tmp_path, "kort.json")
    sag.steder = [{**{a: b for a, b in k.items() if a != "kort"}, "svar": svar}]
    assert koer(sag, tmp_path, capsys)[0::2] == (2, "FAKTATILLAEG_ARK_AFGOERELSE_STED") and intet_ark(tmp_path)


def test_baade_rolle_periode_og_citat_kan_besvares_paa_samme_forhold(sag, tmp_path, capsys):
    t = "Amtmænd 1725 og Amtmænd 1725 hos Ib over Testø Amt"
    sag.tekst(5, t, dele={}, laest={"rolle": "Amtmænd", "periode": "1725"})   # intet udpeget: citatet er hele teksten
    assert koer(sag, tmp_path, capsys)[1]["kort"] == {"sted_i_teksten": 2, "citat": 1}
    kort = laes(tmp_path, "kort.json")
    svar = lambda art, vaerdi: [{**{a: b for a, b in k.items() if a != "kort"}, "svar": vaerdi(k)} for k in kort if k["kort"] == art]
    sag.citater = svar("citat", lambda k: {"char_from": 0, "char_to": len(t)})
    sag.steder = svar("sted_i_teksten", lambda k: k["muligheder"][1])
    f_ = next(x for x in byg(sag, tmp_path, capsys)[0]["forhold"] if x["noegle"] == N[5])["forhold"][0]
    assert (f_["rolle"], f_["periode"], f_["citat"]) == (steder(t, "Amtmænd")[1], steder(t, "1725")[1], {"char_from": 0, "char_to": len(t)})


def test_godser_med_sted_staar_i_en_privat_fil(sag, tmp_path, capsys):
    koer(sag, tmp_path, capsys)
    assert laes(tmp_path, "nye-godser-sted.json") == [{"navn": "Vrimlegaard", "sted": "Testby Sogn", "art": None, "noegler": [N[9]]}]
    assert stat.S_IMODE((tmp_path / "mappe" / "nye-godser-sted.json").stat().st_mode) == 0o600


def test_intet_skrives_i_et_git_trae(sag, tmp_path, capsys):
    args = sag.laeg(tmp_path)
    (tmp_path / ".git").mkdir()
    assert fa.main(args, sag.psql) == 2 and "SHEET_PATH_IN_GIT" in capsys.readouterr().err
    assert not (tmp_path / "mappe" / "nye-godser-sted.json").exists()


def test_pakkens_mappe_maa_ikke_ligge_i_et_git_trae(sag, tmp_path, capsys):
    byg(sag, tmp_path, capsys)
    (tmp_path / "repo" / ".git").mkdir(parents=True)
    args = ["--tillaeg", str(tmp_path / "mappe/ark.json"), "--forslag", str(tmp_path / "mappe/forslag.json"), "--ud-mappe"]
    args[:0] = ["--ark-sha256", hashlib.sha256((tmp_path / "mappe/ark.json").read_bytes()).hexdigest()]
    assert tp.cli([*args, str(tmp_path / "repo/pakke")]) == 2 and not (tmp_path / "repo/pakke").exists()
    assert tp.cli([*args, str(tmp_path / "pakke")]) == 0


# ---------------------------------------------------------------- citatet

EN_ANDEN = "ejede Kvastegaard sammen med Grev Holm til 1720"


def andre(tekst, delord):
    d = {str(i): (tekst.index(o), tekst.index(o) + len(o)) for i, o in enumerate(delord)}
    return ff.andre_personer(tekst, ff.citat(tekst, d), list(d.values()))


@pytest.mark.parametrize("tekst,delord,ventet", [
    (EN_ANDEN, ("Kvastegaard", "1720"), ["sammen", "Grev", "Holm"]),
    ("køber Kvastegaard af sin Broder 1720", ("Kvastegaard", "1720"), ["sin", "Broder"]),
    ("køber Kvastegaard af hans hustru 1720", ("Kvastegaard", "1720"), ["hans", "hustru"]),
    ("fik Kvastegaard, ligesom Ib, 1720", ("Kvastegaard", "1720"), ["ligesom", "Ib"]),
    ("til Kvastegaard 1720, gift med Ib Holm", ("Kvastegaard", "1720"), []),     # uden for citatet
    ("Amtmand, Kammerherre og Ritmester 1720", ("Amtmand", "1720"), ["Kammerherre", "Ritmester"]),
    ("til Kvastegaard ved Odense 1720", ("Kvastegaard", "1720"), ["Odense"]),
    ("arvede efter sin Svigerfader", (), ["arvede", "sin", "Svigerfader"]),      # intet udpeget: hele teksten
    ("kom til Gaarden 1720 for egne Midler", (), ["kom", "Gaarden", "egne", "Midler"]),
])
def test_en_anden_person_i_citatet(tekst, delord, ventet):
    assert andre(tekst, delord) == ventet


@pytest.mark.parametrize("midte,ventet", [
    ("af sin brodersøn", ["sin", "brodersøn"]), ("af sin søstersøn", ["sin", "søstersøn"]), ("efter Greven", ["Greven"]), ("efter Lindholm", ["Lindholm"]),
    ("med sin kone", ["sin", "kone"]), ("med søsterdatter", ["søsterdatter"]), ("efter moster", ["moster"]), ("med slægtning", ["slægtning"]), ("for værge", ["værge"]),
    ("fra baronen", ["baronen"]), ("af Oberst Lindholm", ["Oberst", "Lindholm"]), ("af August Lindholm", ["August", "Lindholm"]),
    ("af d. Enke", ["d.", "Enke"]), ("i Maj og", ["Maj"]), ("Sept. Holm", ["Sept", "Holm"]),
])
def test_ord_uden_for_de_udpegede_stykker_giver_et_kort(midte, ventet):
    assert andre(f"Kvastegaard {midte} 1720", ("Kvastegaard", "1720")) == ventet


@pytest.mark.parametrize("midte", [
    "af, at, på, i, til, fra, som og for ved med over under hos der den det de en et", "ca. indtil samt", "s.å.", "den 4. Maj", "den 4 Aug.", "d. 4. Maj",
    "fra Maj 4, og", "(1701-05)", "4. Maj 1720 til 1. Juni",
])
def test_bindeord_og_datoer_giver_intet_kort(midte):
    assert andre(f"Kvastegaard {midte} 1720", ("Kvastegaard", "1720")) == []


def test_et_ord_klistret_til_et_tal_giver_ogsaa_et_kort():
    assert ff.andre_personer("foged Prøvegaard-1700", (0, 21), [(0, 5)]) == ["Prøvegaard"]
    assert ff.andre_personer("foged 4Ib", (0, 9), [(0, 5)]) == ["Ib"]


def med_anden(sag):
    sag.tekst(3, EN_ANDEN, dele=dele(EN_ANDEN, navn="Kvastegaard", periode="1720"), ejerform="medejer")
    return EN_ANDEN


@pytest.mark.parametrize("slut,ventet", [(" til 1720", ["sammen", "Grev", "Holm"]), (" sammen", None)])
def test_ordene_i_et_udpeget_udsnit_staar_i_forhold_json(sag, tmp_path, capsys, slut, ventet):
    """Et menneske har set dem, så de er tilladt; men de står i arkets private forhold.json."""
    t = med_anden(sag)
    koer(sag, tmp_path, capsys)
    (k,) = laes(tmp_path, "kort.json")
    til = len(t) if slut == " til 1720" else t.index(slut)
    sag.citater = [{**{a: b for a, b in k.items() if a != "kort"}, "svar": {"char_from": 0 if ventet is None else 6, "char_to": til}}]
    sag.linjer = [{"noegle": N[3], "nr": 0}, {"noegle": N[0], "nr": 0}]
    assert koer(sag, tmp_path, capsys)[0] == 0
    assert laes(tmp_path, "forhold.json") == [{"noegle": N[3], "nr": 0, **({"andre_ord": ventet} if ventet else {"andre_ord": ["ejede"]})}, {"noegle": N[0], "nr": 0}]


def test_naevner_citatet_en_anden_stopper_pakken_til_et_udsnit_er_udpeget(sag, tmp_path, capsys):
    t = med_anden(sag)
    kode, r, fejl = koer(sag, tmp_path, capsys)
    assert (kode, fejl, r["kort"]) == (2, "FAKTATILLAEG_ARK_KORT", {"citat": 1}) and intet_ark(tmp_path)
    (k,) = laes(tmp_path, "kort.json")
    assert k == {"kort": "citat", "noegle": N[3], "nr": 0, "person_id": 4, "tekst": t, "udsnit": [6, len(t)], "ord": ["sammen", "Grev", "Holm"]}
    svar = {"char_from": 0, "char_to": t.index(" sammen")}
    sag.citater = [{**{a: b for a, b in k.items() if a != "kort"}, "svar": svar}]
    ark, _, _ = byg(sag, tmp_path, capsys)
    assert next(x for x in ark["forhold"] if x["noegle"] == N[3])["forhold"][0]["citat"] == svar and len(ark["afgoerelser_sha256"]) == 64


@pytest.mark.parametrize("ret,kode", [
    (lambda c: c.update(svar={"char_from": 0, "char_to": 8}), "AFGOERELSE_CITAT"),          # midt i et ord
    (lambda c: c.update(svar={"char_from": 5, "char_to": 17}), "AFGOERELSE_CITAT"),         # begynder med et mellemrum
    (lambda c: c.update(svar={"char_from": 0, "char_to": 5}), "AFGOERELSE_CITAT"),          # rammer ingen af delene
    (lambda c: c.update(svar={"char_from": 0, "char_to": 900}), "AFGOERELSE_CITAT"),
    (lambda c: c.update(svar="vis"), "AFGOERELSE_CITAT"),
    (lambda c: c.update(tekst="noget andet"), "AFGOERELSE_ANDET_KORT:1"),
    (lambda c: c.update(nr=1), "AFGOERELSE_UDEN_KORT:1"),
    (lambda c: c.pop("ord"), "AFGOERELSE_FELT"),
    (lambda c: c.update(nr=False), "AFGOERELSE_FORM"),                                      # sand/falsk er ikke en plads, selv om False == 0
    (lambda c: c.update(nr=True), "AFGOERELSE_FORM"),
])
def test_et_forkert_citatsvar_stopper(sag, tmp_path, capsys, ret, kode):
    med_anden(sag)
    koer(sag, tmp_path, capsys)
    (k,) = laes(tmp_path, "kort.json")
    c = {**{a: b for a, b in k.items() if a != "kort"}, "svar": {"char_from": 6, "char_to": 17}}
    ret(c)
    sag.citater = [c]
    assert koer(sag, tmp_path, capsys)[0::2] == (2, "FAKTATILLAEG_ARK_" + kode) and intet_ark(tmp_path)


# ---------------------------------------------------------------- konflikterne (selve reglerne prøves mod en rigtig base i test-tillaeg-l3-pakke.sh)

def test_konflikter_naevnes_samlet_og_intet_ark_skrives(sag, tmp_path, capsys):
    koer(sag, tmp_path, capsys)
    med_anden(sag)
    sag.konflikter = [{"konflikt": "FORHOLD_FINDES", "noegle": N[0], "navn": "Prøvegaard"}, {"konflikt": "NYT_MAAL_FINDES", "navn": "Dalsgaard"}]
    kode, r, fejl = koer(sag, tmp_path, capsys)
    assert kode == 2 and r["konflikter"] == {"FORHOLD_FINDES": 1, "NYT_MAAL_FINDES": 1} and r["kort"] == {"citat": 1}   # begge dele på én gang
    assert laes(tmp_path, "konflikter.json") == sag.konflikter and intet_ark(tmp_path)
    (k,) = laes(tmp_path, "kort.json")
    sag.citater = [{**{a: b for a, b in k.items() if a != "kort"}, "svar": {"char_from": 6, "char_to": 17}}]
    assert koer(sag, tmp_path, capsys)[0::2] == (2, "FAKTATILLAEG_ARK_KONFLIKTER:2") and intet_ark(tmp_path)


def test_kopien_faar_det_planlagte_i_en_privat_fil_der_toemmes(sag, tmp_path, capsys):
    koer(sag, tmp_path, capsys)
    (k,) = sag.kald
    assert set(k) == {"import_key", "maal", "tilstand", "nye_maal", "forhold"} and k["import_key"] == "proeve-l3" and k["tilstand"] == "b" * 64
    assert len(k["forhold"]) == 9 and len(k["nye_maal"]) == 8 and k["forhold"][0]["rule"] == "person-estate-v1"
    assert laes(tmp_path, "forhold-ind.json") == {"format": "ikke-faerdig"}


def test_et_forhold_planen_bekraefter_er_en_konflikt(sag, tmp_path, capsys):
    plan = ft.laeg_plan(sag.u, {k: {"version": 1, **v} for k, v in sag.udsnit.items()})
    r = next(r for r in plan["raekker"] if r["noegle"] == N[0]) | {"kode": "BEKRAEFTER"}
    _, _, k = ff.raekke(r, next(x for x in sag.u["forslag"] if x["noegle"] == N[0]), ff.nye_maal(plan)[1])
    assert k == [{"konflikt": "PLANEN_BEKRAEFTER", "noegle": N[0], "nr": 0, "person_id": 1}]


@pytest.mark.parametrize("stderr,kode", [("ERROR: FAKTATILLAEG_ARK_KOPI_UENIG", "FAKTATILLAEG_ARK_KOPI_UENIG"), ("ERROR: Prøvegaard", "FAKTATILLAEG_PSQL_FEJL")])
def test_svarer_kopien_ikke_skrives_intet_ark(sag, tmp_path, capsys, stderr, kode):
    assert koer(sag, tmp_path, capsys, psql=lambda *_: (3, "", stderr))[0::2] == (2, kode) and intet_ark(tmp_path)


def test_uden_kopi_taeller_kun(sag, tmp_path, capsys):
    def nej(*_):
        raise AssertionError("ingen forbindelse")
    kode, r, _ = koer(sag, tmp_path, capsys, "--uden-kopi", psql=nej)
    assert kode == 0 and r["forhold"] == 10 and not (tmp_path / "mappe" / "ark.json").exists()


def planens_raekke(sag, noegle):
    plan = ft.laeg_plan(sag.u, {k: {"version": 1, **v} for k, v in sag.udsnit.items()})
    return plan, next(r for r in plan["raekker"] if r["noegle"] == noegle), next(x for x in sag.u["forslag"] if x["noegle"] == noegle)


def test_kortets_nr_er_pladsen_blandt_de_skrevne_og_maalet_findes_paa_planens(sag):
    t = "Bakkegaard 1700-10 og Dalsgaard efter Ib 1711"
    sag.tekst(4, t, flere=[{"dele": dele(t, navn="Bakkegaard", periode="1700-10")}, {"dele": dele(t, navn="Dalsgaard", periode="1711")}])
    plan, r, x = planens_raekke(sag, N[4])
    hvor = ff.nye_maal(plan)[1]
    r["delresultater"][0]["udfald"] = "grund"
    o, kort, _ = ff.raekke(r, x, hvor)
    assert [(k["kort"], k["nr"], k["ord"]) for k in kort] == [("citat", 0, ["Ib"])]
    assert [f_["maal"] for f_ in o["forhold"]] == [{"ny": maal_noegle("gods", "Dalsgaard")}]


def test_naevnt_paa_et_gods_giver_ikke_naevnt_som(sag):
    plan, r, x = planens_raekke(sag, N[0])
    assert ff.raekke(r | {"form": "naevnt"}, x, ff.nye_maal(plan)[1])[0]["forhold"][0]["naevnt_som"] is False


def test_pakken_med_forhold_uden_nye_maal_maa_heller_ikke_ligge_i_et_git_trae(sag, tmp_path, capsys):
    sag.u["forslag"], sag.udsnit = sag.u["forslag"][:2], {}   # begge mål findes i forvejen
    ark, _, _ = byg(sag, tmp_path, capsys)
    assert "nye_maal" not in ark and len(ark["forhold"]) == 2
    (tmp_path / "repo" / ".git").mkdir(parents=True)
    args = [*pakke_args(tmp_path, "repo/pakke"), "--ark-sha256", arkets_sum(tmp_path)]
    assert tp.cli(args) == 2 and "SHEET_PATH_IN_GIT" in capsys.readouterr().err and not (tmp_path / "repo/pakke").exists()


# ---------------------------------------------------------------- pakkens egne stop

def _ret(navn, aendr):
    return pytest.param(aendr, navn[0], id=navn[1])


@pytest.mark.parametrize("aendr,kode", [
    _ret(("TILLAEG_MAAL_FINDES", "to nye med samme navneform"), lambda a, d: a["nye_maal"].append({"art": "gods", "navn": "DALSGAARD"})),
    _ret(("TILLAEG_NYE_MAAL_AFVIGER", "nyt mål uden forhold"), lambda a, d: a["nye_maal"].append({"art": "gods", "navn": "Tomgaard"})),
    _ret(("TILLAEG_NYE_MAAL_AFVIGER", "forhold uden sit nye mål"), lambda a, d: a["nye_maal"].pop()),
    _ret(("TILLAEG_ARK_UGYLDIGT", "navn med dobbelt mellemrum"), lambda a, d: a["nye_maal"].append({"art": "gods", "navn": "Tom  gaard"})),
    _ret(("TILLAEG_ARK_UGYLDIGT", "læst ord med usynligt tegn"), lambda a, d: a["forhold"][5]["forhold"][0].update(rolle={"tekst": "Amt\u200bmand"})),
    _ret(("TILLAEG_ARK_UGYLDIGT", "seks forhold"), lambda a, d: a["forhold"][0].update(forhold=a["forhold"][0]["forhold"] * 6)),
    _ret(("TILLAEG_ARK_UGYLDIGT", "citat som tekst"), lambda a, d: a["forhold"][0]["forhold"][0].update(citat={"tekst": "x"})),
    _ret(("TILLAEG_FORHOLD_PAYLOAD_UGYLDIG", "gods nævnt som"), lambda a, d: a["forhold"][0]["forhold"][0].update(naevnt_som=True)),
    _ret(("TILLAEG_FORHOLD_PAYLOAD_UGYLDIG", "embede med ejerform"), lambda a, d: a["forhold"][1]["forhold"][0].update(rolle={"kode": "ejer"})),
    _ret(("TILLAEG_UDSNIT_UGYLDIG", "udsnit uden for teksten"), lambda a, d: a["forhold"][0]["forhold"][0]["citat"].update(char_to=99)),
    _ret(("TILLAEG_UDEN_FOR_MAAL", "gods uden for målet"), lambda a, d: a["forhold"][0]["forhold"][0].update(maal={"id": 99})),
    _ret(("TILLAEG_PERSON_AFVIGER", "anden person"), lambda a, d: a["forhold"][0].update(person_id=2)),
    _ret(("TILLAEG_DAEKNING", "et forslag mangler"), lambda a, d: a["forhold"].pop(0)),
    _ret(("TILLAEG_PRAEDIKAT_UKENDT", "ingen regel"), lambda a, d: d["forholdsregler"].pop("person.estate")),
    _ret(("TILLAEG_FORSLAG_UGYLDIGE", "regel med ukendt art"), lambda a, d: d["forholdsregler"]["person.estate"].update(art="x")),
    _ret(("TILLAEG_ARK_UGYLDIGT", "forhold sammen med fakta"), lambda a, d: a["fakta"].append(
        {"noegle": N[7], "person_id": 8, "faktatype": "titel", "udfald": "nyt", "fakt_id": None, "paastand_id": None, "dato": None, "visning": []})),
    _ret(("TILLAEG_ARK_UGYLDIGT", "samme forslag to gange"), lambda a, d: a["forhold"].append(copy.deepcopy(a["forhold"][0]))),
])
def test_pakken_stopper(sag, tmp_path, capsys, aendr, kode):
    ark, _, _ = byg(sag, tmp_path, capsys)
    d = sag.forslag()
    aendr(ark, d)
    with pytest.raises(bim.ManifestFejl) as fejl:
        tp.byg(json.dumps(ark).encode(), d)
    assert fejl.value.kode == kode
    assert not [w for w in HEMMELIGE if w in str(fejl.value)], "fejlen rummer bogens ord"


# ---------------------------------------------------------------- planen i mappen mod den godkendte

def ret_plan(tmp_path, aendr):
    """Ret kopiens plan og bindingens sum af den, så kun sammenligningen med den godkendte plan står tilbage."""
    m = tmp_path / "mappe"
    plan = laes(tmp_path, "plan.json")
    aendr(plan)
    (m / "plan.json").write_bytes(json.dumps(plan, ensure_ascii=False).encode())
    b = laes(tmp_path, "binding-L3.json")
    b["plan_sha256"] = hashlib.sha256((m / "plan.json").read_bytes()).hexdigest()
    (m / "binding-L3.json").write_text(json.dumps(b))


@pytest.mark.parametrize("aendr,kode", [
    (lambda p: next(r for r in p["raekker"] if r["noegle"] == N[0]).update(ejerform="medejer"), "FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN"),
    (lambda p: p["grundlag"].update(udsnit_sha256="0" * 64), "FAKTATILLAEG_GRUNDLAG_AFVIGER"),
])
def test_en_rettet_plan_med_rettet_sum_stopper(sag, tmp_path, capsys, aendr, kode):
    args = sag.laeg(tmp_path)
    ret_plan(tmp_path, aendr)
    assert fa.main(args, sag.psql) == 2 and capsys.readouterr().err.strip() == kode and intet_ark(tmp_path)


# ---------------------------------------------------------------- arkets sum til pakken

def pakke_args(tmp_path, ud="pakke"):
    return ["--tillaeg", str(tmp_path / "mappe/ark.json"), "--forslag", str(tmp_path / "mappe/forslag.json"), "--ud-mappe", str(tmp_path / ud)]


def arkets_sum(tmp_path):
    return hashlib.sha256((tmp_path / "mappe" / "ark.json").read_bytes()).hexdigest()


def test_arkbyggeren_skriver_arkets_sum_til_skaermen(sag, tmp_path, capsys):
    _, r, _ = koer(sag, tmp_path, capsys)
    assert r["ark_json_sha256"] == arkets_sum(tmp_path)


@pytest.mark.parametrize("formaal", [[], ["--fortryd"]])
def test_pakken_med_forhold_kraever_arkets_sum(sag, tmp_path, capsys, formaal):
    byg(sag, tmp_path, capsys)
    if formaal:
        d = sag.forslag()
        d["import"] |= {"status": "publiceret", "ark_sha256": arkets_sum(tmp_path)}
        (tmp_path / "mappe" / "forslag.json").write_text(json.dumps(d, ensure_ascii=False))
    for mere, kode in (([], "TILLAEG_ARK_SUM_MANGLER"), (["--ark-sha256", "0" * 64], "TILLAEG_ARK_SUM_AFVIGER"), (["--ark-sha256", ""], "TILLAEG_ARK_SUM_AFVIGER")):
        assert tp.cli([*pakke_args(tmp_path), *formaal, *mere]) == 2
        assert json.loads(capsys.readouterr().err)["fejl"] == kode and not (tmp_path / "pakke").exists()
    assert tp.cli([*pakke_args(tmp_path), *formaal, "--ark-sha256", arkets_sum(tmp_path)]) == 0

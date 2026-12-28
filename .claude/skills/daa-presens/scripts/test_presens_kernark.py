"""Prøver af `presens_kernark.py` (#883 opgave 12b): godkendelsesarket til tillægskernen.  Alle navne og datoer er opdigtede, og basens svar er lavet her;
mod en rigtig base prøves det samme i tests/sql/test-tillaeg-ende-til-ende.sh."""
import copy
import hashlib
import json
import re
import subprocess
import uuid
from collections import Counter
from html.parser import HTMLParser

import pytest

import presens_eksport as pe
import presens_forslag as pf
import presens_kernark as pk
import presens_parser as pp
from presens_basis import TillaegFejl
from presens_tillaeg import kontrolsum

import build_import_manifest as bim  # noqa: E402  (stien sættes af presens_eksport)
import tillaeg_pakke  # noqa: E402

LISTE = """#pdfside 10
**TESTSLÆGT**
{k:Opdigtet slægt.}
**I LINJE**
**1. GREN**
{sp:Hans} Peter Testslægt°, * 1. maj 1950 i Prøveby, skovrider, g. 4. aug. 1975 i Prøveby m. {sp:Karen} Holm, * 5. sept. 1952. [Hemmelig Allé 3, Fyn]. Børn:
a. Greve {sp:Emil} Hans, * 6. okt. 1977, g. 1° 7. nov. 2004 m. Ida Lund, * 8. dec. 1978, skilt 2010; 2° 9. jan. 2012 m. {sp:Lise} Vang, * 10. febr. 1980.
b. {spk:Frede}{k:, * 8. aug. 1966, † 9. sept. 2011.}
c. {sp:Søren} Bo, * 3. marts 1983, tømrer.
#side 12
"""
ONDT = """Karen "><script>document.title='kapret'</script> O'Holm"""
IMPORT = "00000000-0000-4000-8000-000000000001"
ALLE = ["person.name", "person.title", "person.occupation", "person.birth", "person.death", "event.marriage"]
TYPER = {"person.name": "navn", "person.title": "titel", "person.occupation": "erhverv", "person.birth": "fødsel", "person.death": "død"}
HANS, KAREN, EMIL, IDA, LISE, FREDE, ROSA, DUBLET = range(1, 9)


def faktum(i, person, slags, tekst=None, raw=None, mn=None, mx=None, afklaret=True):
    return {"fact_id": i, "person_id": person, "faktatype": slags, "tekst": tekst, "date_raw": raw, "date_min": mn, "date_max": mx or mn, "afklaret": afklaret}


class Verden:
    """Planen og basens svar.  Prøverne ændrer felterne, før arket bygges."""

    def __init__(self, tekst=LISTE):
        self.res = pp.parse(tekst, "daa:test", ("TESTSLÆGT",))
        self.eksport = pe.eksport(self.res)
        self.plan = pf.lav_plan(self.eksport, self.res)
        self.profiler = pf.lav_profiler(self.plan, "proeve", "Prøve, s. {page_from}", ALLE)
        self.id = {"#001": HANS, "#001/v1": KAREN, "#002": EMIL, "#002/v1": IDA, "#002/v2": LISE, "#003": FREDE}
        self.navn = {HANS: "Hans Peter Testslægt", KAREN: ONDT, EMIL: "Emil Hans Testslægt", IDA: "Ida Lund", LISE: "Lise Vang", FREDE: "Frede Testslægt", ROSA: "Rosa Krat", DUBLET: "Emil Testslægt"}
        self.titel, self.dublet_af, self.kladde, self.levende = {}, {}, set(), dict.fromkeys(range(1, 7), True)
        self.gruppe = {i: [i] for i in range(1, 9)} | {EMIL: [EMIL, DUBLET], DUBLET: [EMIL, DUBLET]}
        self.fakta = [faktum(11, HANS, "navn", "Hans Peter Testslægt"), faktum(12, HANS, "fødsel", raw="1950", mn="1950-01-01", mx="1950-12-31"), faktum(13, HANS, "erhverv", "Skovrider"),
                      faktum(14, KAREN, "fødsel", raw="5. sept. 1952", mn="1952-09-05"), faktum(15, EMIL, "navn", "Emil Hans Testslægt")]
        # Emils andet ægteskab står på en dublet af ham.
        self.familier = {21: ([HANS, KAREN], [EMIL], []), 22: ([EMIL, IDA], [], []), 23: ([DUBLET, LISE], [], [])}
        self.steder = {"Prøveby": [31]}
        self.ret_forslag = lambda f: None

    def forslag(self):
        ud = []
        for p in self.plan["poster"]:
            for f in p["forslag"]:
                if f["praedikat"] != pf.STED:
                    noegle = f"proeve:{p['record_key']}"
                    ud.append({"noegle": str(uuid.uuid5(uuid.NAMESPACE_OID, f["claim_id"])), "version": 1, "praedikat": f["praedikat"], "value": f["value"], "value_sha256": bim._sha(f["value"]),
                               "persona_key": noegle, "persona_id": bim.import_persona_id(990071, noegle), "person_id": None, "hovedposter": 1})
        d = {"schema_version": "tillaeg-forslag-v1", "import": {"id": IMPORT, "import_key": "proeve-1", "status": "forberedt", "koersel": 1, "source_id": 990071, "overgange": 0, "ark_sha256": None,
             "praedikater": sorted(ALLE), "profiler": [{k: p[k] for k in ("profile_id", "profile_sha256")} for p in self.profiler["profiler"]]},
             "regler": {p: {"regel": p.replace(".", "-") + "-v1", "dato": t in ("fødsel", "død"), "faktatype": t, "flere": t in ("titel", "erhverv")} for p, t in TYPER.items()},
             "grunde": sorted(pk._GRUND), "personaer": [{"persona_key": k, "persona_id": bim.import_persona_id(990071, k), "person_id": None} for k in
                                                         (f"proeve:{p['record_key']}" for p in self.plan["poster"])],
             "forslag": sorted(ud, key=lambda f: f["noegle"]), "bindinger": [], "synlige": {"personer": [], "par": [], "familier": [], "kredse": []}}
        self.ret_forslag(d)
        return d

    def kort(self, i):
        f = [x for x in self.fakta if x["person_id"] == i]
        dato = {t: next((x["date_raw"] for x in f if x["faktatype"] == t), None) for t in ("fødsel", "død")}
        return {"id": i, "navn": self.navn[i], "titel": self.titel.get(i), "foedt": dato["fødsel"], "doed": dato["død"]}

    def visning(self):
        bedt = sorted(set(self.id.values()))
        def af(i):
            return sorted(fid for fid, (par, _, _) in self.familier.items() if set(par) & set(self.gruppe[i]))
        kendte = {fid for i in bedt for fid in af(i)}
        maal = {"personer": sorted({*bedt, *(p for f in kendte for p in self.familier[f][0])}), "familier": sorted(kendte), "godser": [], "organisationer": [],
                "steder": sorted(x[0] for x in self.steder.values() if len(x) == 1), "fortolkninger": [f["noegle"] for f in self.forslag()["forslag"]]}
        return {"schema_version": "daa-presens-visning/1", "import_id": IMPORT, "maal": maal, "tilstand": {"samlet": "a" * 64, "dele": {}}, "faktatyper": TYPER | {"event.marriage": "vielse"},
                "flere_fakta": ["erhverv", "titel"], "steder": self.steder,
                "familier": [{"family_id": f, "partnere": [self.kort(p) | {"gruppe": self.gruppe[p]} for p in par], "boern": [self.kort(b) for b in boern], "haendelser": h}
                             for f, (par, boern, h) in sorted(self.familier.items()) if f in kendte],
                "personer": [self.kort(i) | {"levende": self.levende.get(i, True), "kladde": i in self.kladde, "gaest_ser": False, "dublet_af": self.dublet_af.get(i), "gruppe": self.gruppe[i],
                                             "aegteskaber": af(i), "foraeldre": [self.kort(p) for par, boern, _ in self.familier.values() if i in boern for p in par],
                                             "fakta": [x for x in self.fakta if x["person_id"] in self.gruppe[i]]} for i in bedt]}

    def personer(self):
        return {"format": pk.PERSONER, "plan_sha256": self.plan["plan_sha256"], "personer": {"daa:test" + k: {"person_id": i, "genkendt_paa": []} for k, i in self.id.items()}, "ikke_fundet": []}

    def sag(self):
        return pk.Sag(self.plan, self.profiler, self.forslag(), self.visning(), self.personer())


@pytest.fixture
def v():
    return Verden()


def svar(sag, **andre):
    return {"plan_sha256": sag.sum, "svar": {k: "ja" for k in sag.kort} | {"resten": "ja"}} | andre


def raa(fil):
    return json.dumps(fil).encode()


def kode(f, *a):
    with pytest.raises(TillaegFejl) as e:
        f(*a)
    return str(e.value).split(":")[0]


def udfald(sag, liste, praedikat):
    return [(n, sag.udfald.get(n)) for n, o in sag.oplysning.items() if o["liste"] == "daa:test" + liste and o["f"]["praedikat"] == praedikat]


def kort_af(sag, slags):
    return [k for k in sag.kort.values() if k["slags"] == slags]


# ---- hvad der sker med hver oplysning

def test_kun_reel_tvivl_giver_et_spoergsmaal(v):
    s = v.sag()
    # Emils nye titel og hans to ægteskaber (det andet står på en dublet og kan ikke skrives); alt andet er uden spørgsmål.
    assert Counter(k["slags"] for k in s.kort.values()) == {"titel": 1, "vielse": 1}
    assert set(s.udfald) | {k["noegle"] for k in s.kort.values()} == set(s.oplysning)


def test_en_bekraeftelse_bliver_en_ekstra_kilde_og_aendrer_ikke_visningen(v):
    s = v.sag()
    for praedikat, fact in (("person.birth", 12), ("person.occupation", 13), ("person.name", 11)):
        (_, u), = udfald(s, "#001", praedikat)
        assert (u["skrives"], u["udfald"], u["fact_id"], u["visning"]) == (True, "paastand", fact, False)


def test_en_ny_dato_skrives_og_et_doedsfald_faar_sit_eget_afsnit(v):
    s = v.sag()
    (_, foedt), = udfald(s, "#003", "person.birth")
    (_, doed), = udfald(s, "#003", "person.death")
    assert foedt["udfald"] == doed["udfald"] == "nyt" and doed["doedsfald"] and not foedt.get("doedsfald")
    html = pk._Html(s).side()
    assert "Dødsfald (1)" in html and "En redaktør skal selv registrere personen som død" in html


def test_en_ukendt_person_faar_intet_skrevet(v):
    s = v.sag()
    assert {u["grund"] for p in ("person.name", "person.birth", "person.occupation") for _, u in udfald(s, "#004", p)} == {"person_ukendt"}


def test_et_andet_aegteskab_paa_en_dublet_skrives_ikke(v):
    s = v.sag()
    ude = [u for _, u in udfald(s, "#002", "event.marriage") if u]
    assert [(u["grund"], u["note"]) for u in ude] == [("ingen_familie_med_begge", "ægteskabet står på en dublet; saml det i Redaktion først")]


def test_en_vielse_vi_har_skrives_ikke_igen_og_en_strid_siges(v):
    par, boern, _ = v.familier[21]
    v.familier[21] = (par, boern, [{"fact_id": 41, "faktatype": "vielse", "tekst": None, "date_raw": "1976", "date_min": "1976-01-01", "date_max": "1976-12-31", "sted": None}])
    (_, u), = udfald(v.sag(), "#001", "event.marriage")
    assert u["grund"] == "findes_i_forvejen" and "en anden end vores" in u["note"]


@pytest.mark.parametrize("mn, mx, ventet", [("1975-01-01", "1975-12-31", True), (None, None, True), ("1975-08-04", "1975-08-04", False)])
def test_en_mere_praecis_vielsesdato_siges(v, mn, mx, ventet):
    v.familier[21] = (*v.familier[21][:2], [{"fact_id": 41, "faktatype": "vielse", "tekst": None, "date_raw": "x", "date_min": mn, "date_max": mx, "sted": None}])
    (_, u), = udfald(v.sag(), "#001", "event.marriage")
    assert u["grund"] == "findes_i_forvejen" and ("mere præcis" in (u["note"] or "")) is ventet


def test_en_vielse_mellem_to_med_ét_aegteskab_hver_kraever_intet_spoergsmaal(v):
    (_, u), = udfald(v.sag(), "#001", "event.marriage")
    assert u["skrives"] and u["family_id"] == 21
    html = pk._Html(v.sag()).side()
    assert "Vielsen kommer på dette ægteskab" in html and "Gift med Hans Peter Testslægt" in html


def test_gift_to_gange_giver_et_kort_med_begge_aegteskaber(v):
    v.familier[24] = ([HANS, ROSA], [], [{"fact_id": 42, "faktatype": "vielse", "tekst": None, "date_raw": "1980", "date_min": "1980-01-01", "date_max": "1980-12-31", "sted": "Fjernby"}])
    s = v.sag()
    k = next(k for k in kort_af(s, "vielse") if s.oplysning[k["noegle"]]["liste"] == "daa:test#001")
    html = pk._Html(s).kort(k)
    assert "Gift 2 gange i databasen" in html and "Rosa Krat" in html and "1980 i Fjernby" in html
    assert html.count("Dette ægteskab:</strong>") == 2 and html.count("Et andet ægteskab: ") == 1 and "det forkerte" in html


def test_gift_to_gange_tælles_med_hele_gruppen(v):
    s = v.sag()
    k, = kort_af(s, "vielse")
    html = pk._Html(s).kort(k)
    assert s.antal_aegteskaber(EMIL) == 2 and "Gift 2 gange i databasen" in html and "Ægteskabet står på en dublet af personen." in html
    # Begge ægtefæller med forældre og bogens ord med sidetal.
    assert "Forældre: " in html and "Hans Peter Testslægt" in html and "Ida Lund" in html and "Bogen, side 10" in html and "<mark>" in html


def test_en_dato_der_strider_giver_et_kort_og_en_paastand(v):
    v.fakta[1] = faktum(12, HANS, "fødsel", raw="1949", mn="1949-01-01", mx="1949-12-31")
    s = v.sag()
    k, = kort_af(s, "dato")
    assert k["valg"]["ja"] == {"udfald": "paastand", "fact_id": 12, "visning": False}
    html = pk._Html(s).kort(k)
    assert "Siden viser nu: 1949" in html and "1. maj 1950" in html


def test_et_faktum_paa_en_dublet_eller_uafklaret_faar_ingen_paastand(v):
    v.fakta[4] = faktum(15, EMIL, "navn", "Emil Hans", afklaret=False)
    (_, u), = udfald(v.sag(), "#002", "person.name")
    assert not u["skrives"] and u["grund"] == "findes_i_forvejen"
    v.fakta[4] = faktum(15, DUBLET, "navn", "Emil Hans")
    (_, u), = udfald(v.sag(), "#002", "person.name")
    assert not u["skrives"]


@pytest.mark.parametrize("titler, spoerg", [([], True), (["Kammerjunker"], True), (["Baron"], False), (["greve"], False)])
def test_en_titel_giver_kun_et_kort_naar_den_bliver_den_oeverste(v, titler, spoerg):
    v.fakta += [faktum(50 + i, EMIL, "titel", t) for i, t in enumerate(titler)]
    assert bool(kort_af(v.sag(), "titel")) is spoerg


def test_samme_person_som_egen_post_og_som_aegtefaelle_kobles_kun_én_gang(v):
    v.id["#002/v2"] = FREDE
    v.familier[23] = ([DUBLET, FREDE], [], [])
    s = v.sag()
    ark = s.ark(raa(svar(s)))
    assert [p["persona_key"] for p in ark["personer"] if p["person_id"] == FREDE] == ["proeve:daa:test#003"]
    (_, u), = udfald(s, "#002/v2", "person.birth")
    assert u["grund"] == "bliver_i_biografien"


def test_en_dato_mere_i_samme_post_skrives_ikke(v):
    p = next(p for p in v.plan["poster"] if p["record_key"] == "daa:test#003")
    f = next(f for f in p["forslag"] if f["praedikat"] == "person.birth")
    p["forslag"].append(copy.deepcopy(f) | {"claim_id": "en-mere"})
    v.plan["antal"]["person.birth"] += 1
    v.plan["plan_sha256"] = kontrolsum({k: x for k, x in v.plan.items() if k != "plan_sha256"})
    v.profiler = pf.lav_profiler(v.plan, "proeve", "Prøve, s. {page_from}", ALLE)
    ud = [u for _, u in udfald(v.sag(), "#003", "person.birth")]
    assert Counter(u.get("grund", u.get("udfald")) for u in ud) == {"nyt": 1, "samme_som_andet_forslag": 1}


def test_et_sted_med_flere_af_samme_navn_kommer_ikke_med(v):
    v.steder["Prøveby"] = [31, 32]
    s = v.sag()
    r, = [r for r in s.ark(raa(svar(s)))["vielser"] if r["family_id"] == 21]
    assert r["sted_id"] is None and r["dato"]


def test_en_vielse_uden_dato_og_sted_skrives_ikke():
    v = Verden(LISTE.replace("2° 9. jan. 2012 m.", "2° m."))
    v.familier[23] = ([EMIL, LISE], [], [])
    assert "ingen_dato_eller_sted" in [u["grund"] for _, u in udfald(v.sag(), "#002", "event.marriage") if u]


def test_to_vielser_mellem_de_samme_to_giver_kun_én(v):
    v.id["#002/v2"] = IDA
    s = v.sag()
    assert len([r for r in s.ark(raa(svar(s)))["vielser"] if r["family_id"] == 22]) == 1
    assert "samme_som_andet_forslag" in [u["grund"] for _, u in udfald(s, "#002", "event.marriage") if u]


# ---- arket til kernen

def test_arket_bliver_en_pakke_som_byggeren_tager(v):
    v.familier[23] = ([EMIL, LISE], [], [])
    s, d = v.sag(), v.forslag()
    b = raa(svar(s))
    ark = s.ark(b)
    assert ark["afgoerelse_sha256"] == hashlib.sha256(b).hexdigest() and ark["vielser_i_kilden"] == 3 and len(ark["vielser"]) == 3
    manifester, pakke = tillaeg_pakke.byg(json.dumps(ark).encode(), d)
    assert len(manifester) == 3 and pakke["forventet_vaekst"]["anon"]["nulevende"]["fakta"] == 0
    assert len(ark["fakta"]) + len(ark["vielser"]) + len(ark["dispositioner"]) == len(d["forslag"])


def test_et_nej_bliver_afvist_og_et_ja_til_titlen_maa_aendre_visningen(v):
    s = v.sag()
    titel, = kort_af(s, "titel")
    ja = s.ark(raa(svar(s)))
    f, = [f for f in ja["fakta"] if f["noegle"] == titel["noegle"]]
    assert f["udfald"] == "nyt" and f["maa_aendre_visning"] is True
    fil = svar(s)
    fil["svar"][titel["id"]] = "nej"
    nej = s.ark(raa(fil))
    assert titel["noegle"] not in {f["noegle"] for f in nej["fakta"]}
    assert [d["grund"] for d in nej["dispositioner"] if d["noegle"].startswith(titel["noegle"])] == ["afvist"]


def test_et_nej_til_aegteskabet_bliver_afvist(v):
    s = v.sag()
    k, = kort_af(s, "vielse")
    fil = svar(s)
    fil["svar"][k["id"]] = "nej"
    ark = s.ark(raa(fil))
    assert k["noegle"] not in {r["noegle"] for r in ark["vielser"]}
    assert [d["grund"] for d in ark["dispositioner"] if d["noegle"].startswith(k["noegle"])] == ["afvist"]


def test_vielsens_bevis_er_den_anden_parts_persona(v):
    s = v.sag()
    ark = s.ark(raa(svar(s)))
    r, = [r for r in ark["vielser"] if r["family_id"] == 21]
    assert r["bevis"] == {"art": "persona", "persona_id": bim.import_persona_id(990071, "proeve:daa:test#001/v1")} and r["sted_id"] == 31


# ---- bevidste fejl i svarene

@pytest.mark.parametrize("ret, ventet", [
    (lambda f, s: f["svar"].pop(next(iter(s.kort))), "KORT_UBESVARET"),
    (lambda f, s: f["svar"].update({next(k for k in s.kort if k.startswith("titel")): ""}), "KORT_UBESVARET"),
    (lambda f, s: f["svar"].pop("resten"), "KORT_UBESVARET"),
    (lambda f, s: f["svar"].update(resten="nej"), "ARK_IKKE_GODKENDT"),
    (lambda f, s: f.update(plan_sha256="0" * 64), "SVAR_ANDEN_VERSION"),
    (lambda f, s: f["svar"].update({"titel:findes-ikke": "ja"}), "SVAR_RAMMER_IKKE"),
    (lambda f, s: f["svar"].update({next(iter(s.kort)): "måske"}), "SVAR_UGYLDIGT"),
    (lambda f, s: f.update(note="x"), "SVAR_FORMAT"),
    (lambda f, s: f.update(svar=[]), "SVAR_FORMAT"),
])
def test_et_forkert_svar_giver_intet_ark(v, ret, ventet):
    s = v.sag()
    fil = svar(s)
    ret(fil, s)
    assert kode(s.ark, raa(fil)) == ventet


def test_svar_der_ikke_er_json_afvises(v):
    assert kode(v.sag().ark, b"<html>") == "SVAR_FORMAT"


@pytest.mark.parametrize("ret", [
    lambda v: v.fakta.append(faktum(60, HANS, "titel", "Kammerjunker")),
    lambda v: v.id.pop("#003"),
    lambda v: v.steder.update({"Prøveby": [31, 32]}),
    lambda v: setattr(v, "ret_forslag", lambda d: d["import"].update(koersel=2)),
])
def test_svaret_gaelder_ikke_naar_basen_koblingen_eller_importen_er_en_anden(v, ret):
    gammel = raa(svar(v.sag()))
    ret(v)
    assert kode(v.sag().ark, gammel) == "SVAR_ANDEN_VERSION"


# ---- bevidste fejl i grundlaget

def _byt_vaerdi(d):
    f = next(f for f in d["forslag"] if f["praedikat"] == "person.title")
    f["value"] = "Hertug"


def _byt_sum(d):
    next(f for f in d["forslag"] if f["praedikat"] == "person.title")["value_sha256"] = "0" * 64


@pytest.mark.parametrize("ret, ventet", [
    (lambda v: setattr(v, "ret_forslag", lambda d: d["forslag"].pop()), "ARK_ANTAL_AFVIGER"),
    (lambda v: setattr(v, "ret_forslag", _byt_vaerdi), "ARK_FORSLAG_FREMMED"),
    (lambda v: setattr(v, "ret_forslag", _byt_sum), "ARK_FORSLAG_AENDRET"),
    (lambda v: setattr(v, "ret_forslag", lambda d: d["import"].update(id="x")), "VISNING_PASSER_IKKE"),
    (lambda v: setattr(v, "ret_forslag", lambda d: d["import"]["profiler"].pop()), "FORSLAGSPROFIL_PASSER_IKKE"),
    (lambda v: v.kladde.add(HANS), "PERSON_ER_EN_KLADDE"),
    (lambda v: v.dublet_af.update({HANS: LISE}), "PERSON_ER_EN_DUBLET"),
    (lambda v: v.id.update({"#099": HANS}), "PERSONER_UDEN_POST"),
    (lambda v: v.plan.update(vielser_i_kilden=2), "FORSLAGSPLAN_AENDRET"),
    (lambda v: v.profiler.update(plan_sha256="0" * 64), "FORSLAGSPROFIL_PASSER_IKKE"),
])
def test_et_grundlag_der_ikke_passer_sammen_stopper(v, ret, ventet):
    ret(v)
    assert kode(v.sag) == ventet


def test_den_listen_er_genkendt_paa_skal_staa_i_maalet(v):
    vis, pers = v.visning(), v.personer()
    pers["personer"]["daa:test#001/v1"]["genkendt_paa"] = [HANS]
    pk.Sag(v.plan, v.profiler, v.forslag(), vis, pers)
    vis["maal"]["personer"].remove(HANS)
    assert kode(pk.Sag, v.plan, v.profiler, v.forslag(), vis, pers) == "MAALET_MANGLER_EN"


@pytest.mark.parametrize("ret, ventet", [
    (lambda vis, pers: pers.update(plan_sha256="0" * 64), "PERSONER_PASSER_IKKE"),
    (lambda vis, pers: vis["personer"].pop(), "VISNING_PASSER_IKKE"),
])
def test_personer_og_visning_af_en_anden_kørsel_stopper(v, ret, ventet):
    vis, pers = v.visning(), v.personer()
    ret(vis, pers)
    assert kode(pk.Sag, v.plan, v.profiler, v.forslag(), vis, pers) == ventet


def test_en_import_uden_kendte_personer_og_en_ukendt_grund_stopper(v):
    vis = v.visning() | {"tilstand": None}
    s = pk.Sag(v.plan, v.profiler, v.forslag(), vis, v.personer())
    assert kode(s.ark, raa(svar(s))) == "INGEN_KENDTE_PERSONER"
    assert kode(s._udelad, next(iter(s.oplysning)), "fordi") == "ARK_GRUND"


def test_en_oplysning_uden_udfald_stopper(v, monkeypatch):
    monkeypatch.setattr(pk.Sag, "_dato", lambda self, n, o: None)
    assert kode(v.sag) == "ARK_DAEKNING"


def test_forslag_uden_for_maalet_stopper(v):
    vis = v.visning()
    vis["maal"]["fortolkninger"].pop()
    s = pk.Sag(v.plan, v.profiler, v.forslag(), vis, v.personer())
    assert kode(s.ark, raa(svar(s))) == "MAALET_PASSER_IKKE"


@pytest.mark.parametrize("ret, ventet", [
    (lambda a: a["vielser"][0].update(family_id=22 if a["vielser"][0]["family_id"] == 21 else 21), "TILLAEG_FAKTUM_FINDES"),
    (lambda a: a["dispositioner"].pop(), "TILLAEG_DAEKNING"),
    (lambda a: a["vielser"][0]["bevis"].update(persona_id="00000000-0000-4000-8000-000000000009"), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a: next(f for f in a["fakta"] if f["dato"])["dato"].update(date_max="1999-01-01"), "TILLAEG_DATO_AFVIGER"),
    (lambda a: a["fakta"][0].update(person_id=ROSA), "TILLAEG_PERSON_AFVIGER"),
])
def test_en_rettelse_i_arket_efter_svaret_fanges_af_pakkebyggeren(v, ret, ventet):
    s = v.sag()
    ark = s.ark(raa(svar(s)))
    ret(ark)
    with pytest.raises(bim.ManifestFejl) as e:
        tillaeg_pakke.byg(json.dumps(ark).encode(), v.forslag())
    assert e.value.kode == ventet


# ---- arket som side

class _Laeser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tags, self.scripts, self.i_script, self.attr = Counter(), [], False, []

    def handle_starttag(self, tag, attrs):
        self.tags[tag] += 1
        self.attr += [(tag, *a) for a in attrs]
        self.i_script = tag == "script"

    def handle_data(self, data):
        if self.i_script:
            self.scripts.append(data)

    def handle_endtag(self, tag):
        self.i_script = False


def laes(html):
    p = _Laeser()
    p.feed(html)
    return p


def test_navne_fra_basen_og_bogen_bliver_til_tekst_og_aldrig_til_kode(v):
    p = v.plan["poster"][0]
    html = pk._Html(v.sag()).side()
    assert "<script>document" not in html and "&lt;script&gt;document.title=&#x27;kapret&#x27;" in html
    d = laes(html)
    assert d.tags["script"] == 1 and not any(a[1].startswith("on") for a in d.attr) and p["tekst"]
    # Bogens egne ord med kode og arkets egne pladsholdere: hverken kørt eller udfyldt.
    ondt = v.plan["poster"][0]["tekst"].replace("skovrider", '%SUM%<img src=x onerror=alert(1)>"')
    s = v.sag()
    for q in s.plan["poster"]:
        if q["record_key"] == "daa:test#001":
            q["tekst"] = ondt
    html = pk._Html(s).side()
    assert "%SUM%&lt;img src=x onerror=alert(1)&gt;&quot;" in html and laes(html).tags["img"] == 0


def test_arket_henter_intet_udefra_og_har_intet_forudfyldt_svar(v):
    d = laes(pk._Html(v.sag()).side())
    assert not {"link", "img", "iframe", "form", "object", "a"} & set(d.tags) and not [a for a in d.attr if a[1] in ("src", "href", "action")]
    assert ("meta", "http-equiv", "Content-Security-Policy") in d.attr and any("default-src 'none'" in str(a[2]) for a in d.attr)
    assert not [a for a in d.attr if a[1] == "checked"] and not re.search("https?://", "".join(d.scripts))


def test_arket_viser_ingen_interne_koder_og_ingen_bopael(v):
    html = pk._Html(v.sag()).side()
    synligt = re.sub(r"<(script|style).*?</\1>|<[^>]*>", " ", html, flags=re.S)
    for ord_ in ("person.", "event.", "paastand", "persona", "fact", "samme_som", "findes_i_forvejen", "bliver_i_", "daa:test", "proeve:", "Hemmelig", "None", "null"):
        assert ord_ not in synligt, ord_
    assert "Skrives uden spørgsmål" in synligt and "Siden viser nu" in synligt


# ---- hvem er hvem

def test_en_aegtefaelle_kendes_paa_navn_eller_foedselsdag_men_aldrig_naar_flere_passer(v):
    def m(i, navn, dag=None):
        return {"person_id": i, "navn": navn, "date_min": dag, "date_max": dag}
    kendte = {"daa:test#001": {"person_id": HANS, "aegtefaeller": [m(KAREN, "Noget andet", "1952-09-05")]}, "daa:test#002": {"person_id": EMIL, "aegtefaeller": [m(IDA, "Ida Lund"), m(LISE, "Lise Krat")]}}
    d = pk.kobl(v.plan, v.eksport, {"kendte": kendte, "ikke_fundet": ["daa:test#003"]})
    assert d["personer"]["daa:test#001/v1"] == {"person_id": KAREN, "genkendt_paa": [HANS]} and d["personer"]["daa:test#002/v1"]["person_id"] == IDA
    assert "daa:test#002/v2" not in d["personer"] and d["ikke_fundet"] == ["daa:test#002/v2", "daa:test#003"]
    assert kode(pk.kobl, v.plan, v.eksport, {"kendte": kendte | {"daa:test#099": kendte["daa:test#001"]}, "ikke_fundet": []}) == "KENDT_UDEN_POST"
    kendte["daa:test#002"]["aegtefaeller"].append(m(9, "Ida Lund"))
    assert "daa:test#002/v1" not in pk.kobl(v.plan, v.eksport, {"kendte": kendte, "ikke_fundet": []})["personer"]


# ---- filerne

def skriv_filer(v, mappe):
    for navn, d in (("plan", v.plan), ("profiler", v.profiler), ("forslag", v.forslag()), ("visning", v.visning()), ("personer", v.personer())):
        (mappe / f"{navn}.json").write_text(json.dumps(d))
    return [str(mappe / "plan.json"), *(x for n in ("profiler", "forslag", "visning", "personer") for x in (f"--{n}", str(mappe / f"{n}.json")))]


def test_arket_skrives_med_0600_og_stdout_er_kun_antal(v, tmp_path, capsys):
    arg = skriv_filer(v, tmp_path)
    assert pk.main(["byg", *arg, "--ud", str(tmp_path / "ark.html")]) == 0
    assert (tmp_path / "ark.html").stat().st_mode & 0o777 == 0o600
    vist = capsys.readouterr().out
    assert json.loads(vist)["spoergsmaal"] == 2 and "Hans" not in vist
    s = v.sag()
    (tmp_path / "svar.json").write_bytes(raa(svar(s)))
    assert pk.main(["ark", *arg, "--svar", str(tmp_path / "svar.json"), "--ud", str(tmp_path / "ark.json")]) == 0
    assert json.loads((tmp_path / "ark.json").read_text()) == s.ark(raa(svar(s))) and (tmp_path / "ark.json").stat().st_mode & 0o777 == 0o600


def test_en_mappe_git_foelger_afvises_og_en_ignoreret_tages(v, tmp_path, capsys):
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    (tmp_path / ".gitignore").write_text("privat/\n")
    (tmp_path / "privat").mkdir()
    (tmp_path / "aaben").mkdir()
    arg = skriv_filer(v, tmp_path)
    assert pk.main(["byg", *arg, "--ud", str(tmp_path / "aaben/ark.html")]) == 2
    assert "ARK_MAPPE_I_GIT" in capsys.readouterr().err and not (tmp_path / "aaben/ark.html").exists()
    assert pk.main(["byg", *arg, "--ud", str(tmp_path / "privat/ark.html")]) == 0


def test_kan_git_ikke_svare_er_svaret_nej(v, tmp_path, monkeypatch):
    (tmp_path / ".git").mkdir()
    monkeypatch.setenv("PATH", "")
    assert kode(pk.privat_mappe, tmp_path / "ark.html") == "ARK_MAPPE_I_GIT"
    assert kode(pk.privat_mappe, tmp_path / "findes-ikke/ark.html") == "ARK_MAPPE_FINDES_IKKE"


def test_en_anden_eksport_afvises(v, tmp_path, capsys):
    (tmp_path / "plan.json").write_text(json.dumps(v.plan))
    e = copy.deepcopy(v.eksport)
    e["poster"][0]["personer"][0]["foreslaaet_samme_som"] = "daa:2018-20#1"
    (tmp_path / "e.json").write_text(json.dumps(e))
    assert pk.main(["noder", str(tmp_path / "plan.json"), "--eksport", str(tmp_path / "e.json"), "--ud", str(tmp_path / "n.json")]) == 2
    assert "EKSPORTEN_ER_EN_ANDEN" in capsys.readouterr().err

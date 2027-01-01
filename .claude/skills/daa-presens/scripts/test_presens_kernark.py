"""Prøver af `presens_kernark.py` (#883 opgave 12b): godkendelsesarket til tillægskernen.  Alle navne og datoer er opdigtede, og basens svar er lavet her;
mod en rigtig base prøves det samme i tests/sql/test-tillaeg-ende-til-ende.sh."""
import copy
import hashlib
import io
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
from test_presens_forslag import planen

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
#: private.tillaeg_grunde() i schema.sql: de eneste grunde, basen tager.
GRUNDE = ["afvist", "bliver_i_biografien", "findes_i_forvejen", "ikke_et_gods", "indtastet_i_redaktionen", "ingen_dato_eller_sted", "ingen_familie_med_begge", "intet_embede", "om_en_anden",
          "person_findes_i_forvejen", "person_ukendt", "samme_som_andet_forslag"]
HANS, KAREN, EMIL, IDA, LISE, FREDE, ROSA, DUBLET = range(1, 9)


def faktum(i, person, slags, tekst=None, raw=None, mn=None, mx=None, afklaret=True, ord_foran=None):
    return {"fact_id": i, "person_id": person, "faktatype": slags, "tekst": tekst, "date_raw": raw, "date_min": mn, "date_max": mx or mn, "date_qualifier": ord_foran, "afklaret": afklaret}


class Verden:
    """Planen og basens svar.  Prøverne ændrer felterne, før arket bygges."""

    def __init__(self, tekst=LISTE):
        self.res = pp.parse(tekst, "daa:test", ("TESTSLÆGT",))
        self.eksport = pe.eksport(self.res)
        self.plan = planen(self.eksport, self.res)
        self.profiler = pf.lav_profiler(self.plan, "proeve", "Prøve, s. {page_from}", ALLE)
        self.id = {"#001": HANS, "#001/v1": KAREN, "#002": EMIL, "#002/v1": IDA, "#002/v2": LISE, "#003": FREDE}
        self.navn = {HANS: "Hans Peter Testslægt", KAREN: ONDT, EMIL: "Emil Hans Testslægt", IDA: "Ida Lund", LISE: "Lise Vang", FREDE: "Frede Testslægt", ROSA: "Rosa Krat", DUBLET: "Emil Testslægt"}
        self.titel, self.dublet_af, self.kladde, self.levende = {}, {}, set(), dict.fromkeys(range(1, 7), True)
        self.gruppe = {i: [i] for i in range(1, 9)} | {EMIL: [EMIL, DUBLET], DUBLET: [EMIL, DUBLET]}
        self.fakta = [faktum(11, HANS, "navn", "Hans Peter Testslægt"), faktum(12, HANS, "fødsel", raw="1950", mn="1950-01-01", mx="1950-12-31"), faktum(13, HANS, "erhverv", "Skovrider"),
                      faktum(14, KAREN, "fødsel", raw="5. sept. 1952", mn="1952-09-05"), faktum(15, EMIL, "navn", "Emil Hans Testslægt"),
                      # Alles fødsel er bekræftet på begge sider; ellers spørger arket, om det er dem.
                      faktum(16, EMIL, "fødsel", raw="6. okt. 1977", mn="1977-10-06"), faktum(17, IDA, "fødsel", raw="8. dec. 1978", mn="1978-12-08"),
                      faktum(18, LISE, "fødsel", raw="10. febr. 1980", mn="1980-02-10"), faktum(19, FREDE, "fødsel", raw="8. aug. 1966", mn="1966-08-08")]
        # Emils andet ægteskab står på en dublet af ham.
        self.familier = {21: ([HANS, KAREN], [EMIL], []), 22: ([EMIL, IDA], [], []), 23: ([DUBLET, LISE], [], [])}
        self.steder = {"Prøveby": [31]}
        self.aar, self.embeder, self.slaegtsnavn, self.taeller_ikke = {}, {}, {}, set()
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
             "grunde": GRUNDE, "personaer": [{"persona_key": k, "persona_id": bim.import_persona_id(990071, k), "person_id": None} for k in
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
        return {"schema_version": "daa-presens-visning/2", "import_id": IMPORT, "maal": maal, "tilstand": {"samlet": "a" * 64, "dele": {}}, "faktatyper": TYPER | {"event.marriage": "vielse"},
                "flere_fakta": ["erhverv", "titel"], "steder": self.steder,
                "familier": [{"family_id": f, "partnere": [self.kort(p) | {"gruppe": self.gruppe[p], "taeller_med": f not in self.taeller_ikke} for p in par], "boern": [self.kort(b) for b in boern], "haendelser": h}
                             for f, (par, boern, h) in sorted(self.familier.items()) if f in kendte],
                "personer": [self.kort(i) | {"levende": self.levende.get(i, True), "kladde": i in self.kladde, "gaest_ser": False, "embeder": self.embeder.get(i, []), "slaegtsnavn": self.slaegtsnavn.get(i), "floruit_aar": self.aar.get(i),
                                             "floruit": pk._floruit(self.kort(i)["foedt"], self.kort(i)["doed"], self.aar.get(i)), "dublet_af": self.dublet_af.get(i), "gruppe": self.gruppe[i],
                                             "aegteskaber": af(i), "foraeldre": [self.kort(p) for par, boern, _ in self.familier.values() if i in boern for p in par],
                                             "fakta": [x for x in self.fakta if x["person_id"] in self.gruppe[i]]} for i in bedt]}

    def personer(self):
        # Som `kobl`: en ægtefælle er genkendt på den, hvis post hun står i.
        p = {"daa:test" + k: {"person_id": i, "genkendt_paa": [self.id[k.split("/")[0]]] if "/" in k and k.split("/")[0] in self.id else []} for k, i in self.id.items()}
        return {"format": pk.PERSONER, "plan_sha256": self.plan["plan_sha256"], "personer": p, "fundet": copy.deepcopy(p), "ikke_fundet": []}

    def sag(self):
        return pk.Sag(self.plan, self.profiler, self.forslag(), self.visning(), self.personer())


def uden(v, *hvad):
    """Verden uden de fakta: (person, slags), …"""
    v.fakta = [f for f in v.fakta if (f["person_id"], f["faktatype"]) not in hvad]


@pytest.fixture
def v():
    return Verden()


def svar(sag, **andre):
    return {"plan_sha256": sag.sum, "hvem": "PR", "svar": {i: next(iter(k["valg"])) for i, k in sag.kort.items()} | {f"gruppe:{g}": "ja" for g in sag.grupper},
            "spoergsmaal": pk.Ord(sag).spoergsmaal()} | andre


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


def aendret(sag, kort=None):
    """{(person, felt): (før, efter)} for det, der sker uden spørgsmål, eller ved et svar."""
    return {(a["person"], a["felt"]): (a["foer"], a["efter"]) for a in sag.aendringer() if a["kort"] == kort}


# ---- hvad der sker med hver oplysning

def test_kun_reel_tvivl_giver_et_spoergsmaal(v):
    s = v.sag()
    # Emils nye titel og hans to ægteskaber (det andet står på en dublet og kan ikke skrives); alt andet er uden spørgsmål.
    assert Counter(k["slags"] for k in s.kort.values()) == {"titel": 1, "vielse": 1}
    assert set(s.udfald) | {n for k in s.kort.values() for n in k["noegler"]} == set(s.oplysning)


def test_en_bekraeftelse_bliver_en_ekstra_kilde_og_aendrer_ikke_visningen(v):
    s = v.sag()
    for praedikat, fact in (("person.birth", 12), ("person.occupation", 13), ("person.name", 11)):
        (_, u), = udfald(s, "#001", praedikat)
        assert (u["skrives"], u["udfald"], u["fact_id"], u["visning"]) == (True, "paastand", fact, False)


def test_en_ny_dato_skrives_og_et_doedsfald_faar_sit_eget_afsnit(v):
    uden(v, (FREDE, "fødsel"))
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
    k = next(k for k in kort_af(s, "vielse") if s.oplysning[k["noegler"][0]]["liste"] == "daa:test#001")
    html = pk._Html(s).kort(k)
    assert "Gift 2 gange i databasen" in html and "Rosa Krat" in html and "1980 i Fjernby" in html
    assert html.count("Dette ægteskab:</strong>") == 2 and html.count("<li>Ægteskab: ") == 1 and "det forkerte" in html


def test_gift_to_gange_tælles_med_hele_gruppen(v):
    s = v.sag()
    k, = kort_af(s, "vielse")
    html = pk._Html(s).kort(k)
    assert s.antal_aegteskaber(EMIL) == 2 and "Gift 2 gange i databasen" in html and "Ægteskabet står på en dublet af personen." in html
    # Begge ægtefæller med forældre og bogens ord med sidetal.
    assert "Forældre i bogen: " in html and "Forældre hos os: " in html and "Hans Peter Testslægt" in html and "Ida Lund" in html and "Bogen, side 10" in html and "<mark>" in html


def test_en_dato_der_strider_giver_et_kort_og_en_paastand(v):
    v.fakta[1] = faktum(12, HANS, "fødsel", raw="1949", mn="1949-01-01", mx="1949-12-31")
    s = v.sag()
    k, = kort_af(s, "dato")
    assert k["valg"]["ja"] == {k["noegler"][0]: {"skrives": True, "note": None, "udfald": "paastand", "fact_id": 12, "visning": False}}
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
    uden(v, (FREDE, "fødsel"))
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


def test_gift_to_gange_med_hinanden_er_et_spoergsmaal_med_begge_datoer(v):
    v.id["#002/v2"] = IDA
    s = v.sag()
    k, = kort_af(s, "gentaget")
    html = pk._Html(s).kort(k)
    assert list(k["valg"]) == ["1", "2", "nej"] and "7. nov. 2004" in html and "9. jan. 2012" in html
    for valg, datoer in (("1", 1), ("2", 1), ("nej", 0)):
        fil = svar(s)
        fil["svar"][k["id"]] = valg
        ark = pakke(s, v, fil)
        r = [r["dato"]["date_min"] for r in ark["vielser"] if r["family_id"] == 22]
        assert len(r) == datoer and (not r or r[0] == s.oplysning[k["orden"][int(valg) - 1]]["c"]["dato"]["date_min"])
    fil["svar"][k["id"]] = "ja"
    assert kode(s.ark, raa(fil)) == "SVAR_UGYLDIGT"


def begge_egne(anden):
    """Et par, hvor begge har egen post i listen og nævner den samme vielse."""
    v = Verden(LISTE.replace("b. {spk:Frede}{k:, * 8. aug. 1966, † 9. sept. 2011.}", f"b. {{sp:Vera}}, * 8. aug. 1966, {anden} m. {{sp:Emil}} Hans Testslægt."))
    v.id = {"#001": HANS, "#001/v1": KAREN, "#002": EMIL, "#003": IDA, "#002/v1": IDA, "#003/v1": EMIL}
    v.navn[IDA] = "Vera Ida Lund Testslægt"
    return v


@pytest.mark.parametrize("anden, slags", [("g. 7. nov. 2004", None), ("g. i Prøveby", None), ("g. 8. nov. 2004", "gentaget")])
def test_samme_vielse_i_to_poster_skrives_én_gang_og_en_anden_dato_er_et_spoergsmaal(anden, slags):
    v = begge_egne(anden)
    s = v.sag()
    assert bool(kort_af(s, "gentaget")) is bool(slags)
    if not slags:
        assert len([r for r in pakke(s, v, svar(s))["vielser"] if r["family_id"] == 22]) == 1
        assert "samme_som_andet_forslag" in [u["grund"] for l in ("#002", "#003") for _, u in udfald(s, l, "event.marriage") if u]


# ---- er det samme person?

def pakke(s, v, fil):
    """Hele vejen til pakken: hver oplysning skal være skrevet eller valgt fra med en grund, basen kender."""
    b = raa(fil)
    ark = s.ark(b)
    tillaeg_pakke.byg(json.dumps(ark).encode(), v.forslag())
    return ark


def tvilling(v):
    """Bogens Emil er koblet til hans tvillingebror: samme efternavn og samme fødselsdag, men et andet fornavn."""
    v.navn[EMIL] = "Anders Ole Testslægt"
    v.fakta[4] = faktum(15, EMIL, "navn", "Anders Ole Testslægt")
    v.fakta.append(faktum(70, EMIL, "fødsel", raw="6. okt. 1977", mn="1977-10-06"))


def test_en_tvilling_giver_et_spoergsmaal_foer_personens_andre(v):
    tvilling(v)
    s = v.sag()
    k, = kort_af(s, "person")
    assert (k["liste"], k["grunde"]) == ("daa:test#002", ["navn"])
    html = pk._Html(s).side()
    assert "Bogen: Emil Hans → Hos os: Anders Ole Testslægt" in html and "Er det samme person?" in html
    andre = [html.index(f'data-kort="{x["id"]}"') for x in s.kort.values() if x is not k and s.oplysning[x["noegler"][0]]["person"] == EMIL]
    assert andre and html.index(f'data-kort="{k["id"]}"') < min(andre)


def test_et_nej_til_personen_skriver_intet_om_hende_og_dem_hun_blev_fundet_gennem(v):
    tvilling(v)
    v.familier[23] = ([EMIL, LISE], [], [])
    s = v.sag()
    ja = pakke(s, v, svar(s))
    assert {EMIL, IDA} <= {p["person_id"] for p in ja["personer"]} and {22, 23} <= {r["family_id"] for r in ja["vielser"]}
    fil = svar(s)
    fil["svar"] = {f"gruppe:{g}": "ja" for g in s.grupper} | {k: "nej" for k in s.kort if k.startswith("person:")}      # de andre spørgsmål om Emil er faldet væk
    nej = pakke(s, v, fil)
    assert not {EMIL, IDA, LISE} & ({p["person_id"] for p in nej["personer"]} | {f["person_id"] for f in nej["fakta"]}) and {r["family_id"] for r in nej["vielser"]} == {21}
    assert {HANS, KAREN, FREDE} <= {p["person_id"] for p in nej["personer"]}


def test_uden_svar_om_personen_bliver_der_intet_ark(v):
    tvilling(v)
    s = v.sag()
    fil = svar(s)
    fil["svar"] = {k: x for k, x in fil["svar"].items() if not k.startswith("person:")}
    assert kode(s.ark, raa(fil)) == "KORT_UBESVARET"


@pytest.mark.parametrize("raw, mn, mx, spoerg", [
    ("1951", "1951-01-01", "1951-12-31", "foedsel"), ("1950", "1950-01-01", "1950-12-31", None), ("2. maj 1950", "1950-05-02", "1950-05-02", "foedsel"), ("1. maj 1950", "1950-05-01", "1950-05-01", None),
    ("før 1949", None, "1948-12-31", "foedsel"), ("efter 1940", "1941-01-01", None, "ubekraeftet"), ("1890-1970", "1890-01-01", "1970-12-31", "ubekraeftet"), ("ung", None, None, "ubekraeftet")])
def test_en_foedsel_der_strider_giver_et_spoergsmaal(v, raw, mn, mx, spoerg):
    v.fakta[1] = faktum(12, HANS, "fødsel", raw=raw) | {"date_min": mn, "date_max": mx}
    ks = kort_af(v.sag(), "person")
    assert [k["grunde"] for k in ks] == ([[spoerg]] if spoerg else [])


def grunde(v, liste="#001"):
    return next((k["grunde"] for k in kort_af(v.sag(), "person") if k["liste"] == "daa:test" + liste), [])


def med_foedsel(trykt):
    """Hans med en anden fødsel i bogen (eller ingen).  Parseren melder selv, at den mangler eller er ulæselig; her er det godkendt af et menneske."""
    rigtig = pp.parse
    def parse(*a, **k):
        return rigtig(*a, **k) | {"afvigelser": [], "ulaeste_linjer": []}
    pp.parse = parse
    try:
        return Verden(LISTE.replace("* 1. maj 1950 i Prøveby, ", f"* {trykt} i Prøveby, " if trykt else ""))
    finally:
        pp.parse = rigtig


@pytest.mark.parametrize("bogen, vores, ventet", [
    (None, "1950", ["ubekraeftet"]), (None, None, ["ubekraeftet"]), ("1. maj 1950", None, ["ubekraeftet"]), ("1. maj 1950", "1950", []), ("1950", "1950", []),
    # Bogens fødsel kan ikke læses, men årstallene i den kan.
    ("3. rnaj 1970", "1950", ["foedsel"]), ("3. maj 1970 el. 1971", "1950", ["foedsel"]), ("maj 197O", "1950", ["foedsel"]), ("3. rnaj 1950", "1950", ["ubekraeftet"]), ("ulæselig", "1950", ["ubekraeftet"])])
def test_en_foedsel_der_ikke_er_bekraeftet_paa_begge_sider_giver_et_spoergsmaal(bogen, vores, ventet):
    v = med_foedsel(bogen)
    v.fakta[1] = faktum(12, HANS, "fødsel", raw=vores, mn=f"{vores}-01-01", mx=f"{vores}-12-31") if vores else faktum(12, HANS, "erhverv", "Skovrider")
    assert grunde(v) == ventet
    if ventet:
        html = pk._Html(v.sag()).side()
        assert ("Fødslen strider" if ventet == ["foedsel"] else "Fødslen er ikke bekræftet") in html


@pytest.mark.parametrize("raw, mn, mx, ventet", [("4. juni 1940", "1940-06-04", "1940-06-04", ["doed"]), ("1974", "1974-01-01", "1974-12-31", ["doed"]), ("1976", "1976-01-01", "1976-12-31", []), ("efter 1940", "1941-01-01", None, [])])
def test_vores_doed_foer_bogens_foedsel_eller_vielse_giver_et_spoergsmaal(v, raw, mn, mx, ventet):
    v.fakta.append(faktum(72, HANS, "død", raw=raw) | {"date_min": mn, "date_max": mx})
    v.levende[HANS] = False
    assert grunde(v) == ventet and (not ventet or f"Hos os er personen død {raw}" in pk._Html(v.sag()).side())


@pytest.mark.parametrize("udgave, doed, bogens_doed, ventet", [("daa:2012-14", "2005", False, ["doed"]), ("daa:1984", "2005", False, []), ("daa:2012-14", "2005", True, []), ("daa:test", "2005", False, [])])
def test_vores_doed_foer_udgaven_giver_kun_et_spoergsmaal_naar_bogen_foerer_personen_som_nulevende(v, udgave, doed, bogens_doed, ventet):
    v.plan["udgave"] = udgave
    omregn(v)
    n, person = ("#003", FREDE) if bogens_doed else ("#001", HANS)      # bogen skriver selv, at Frede er død
    v.fakta.append(faktum(72, person, "død", raw=doed, mn=f"{doed}-01-01", mx=f"{doed}-12-31"))
    assert grunde(v, n) == ventet


def test_aegtefaellens_vielse_efter_hendes_doed_hos_os_giver_et_spoergsmaal(v):
    v.fakta.append(faktum(72, LISE, "død", raw="2011", mn="2011-01-01", mx="2011-12-31"))
    assert grunde(v, "#002/v2") == ["doed"] and grunde(v, "#002/v1") == []


@pytest.mark.parametrize("foedt, viet, ventet", [(True, None, []), (False, "2004", []), (False, None, ["kun_navn"]), (False, "1999", ["kun_navn"])])
def test_en_aegtefaelle_skal_bekraeftes_af_mere_end_navnet(v, foedt, viet, ventet):
    if not foedt:
        uden(v, (IDA, "fødsel"))
    if viet:
        v.familier[22] = ([EMIL, IDA], [], [{"fact_id": 41, "faktatype": "vielse", "tekst": None, "date_raw": viet, "date_min": f"{viet}-01-01", "date_max": f"{viet}-12-31", "sted": None}])
    assert grunde(v, "#002/v1") == ventet and (not ventet or "Kun navnet" in pk._Html(v.sag()).side())


def vielse(raw, mn, mx=None, ord_foran=None):
    return {"fact_id": 41, "faktatype": "vielse", "tekst": None, "date_raw": raw, "date_min": mn, "date_max": mx or mn, "date_qualifier": ord_foran, "sted": None}


@pytest.mark.parametrize("foedt, viet, spoerg", [
    (("1952", "1952-01-01", "1952-12-31"), None, True), (("5. sept. 1952", "1952-09-05"), None, False), (("ca. 5. sept. 1952", "1952-09-05", None, True, "about"), None, True),
    # Samme hele vielsesdag er lige så godt; et årstal eller »ca.« er ikke.
    (("1952", "1952-01-01", "1952-12-31"), ("4. aug. 1975", "1975-08-04"), False), (("1952", "1952-01-01", "1952-12-31"), ("1975", "1975-01-01", "1975-12-31"), True),
    (("1952", "1952-01-01", "1952-12-31"), ("ca. 4. aug. 1975", "1975-08-04", None, "about"), True)])
def test_et_andet_antal_aegteskaber_spoerger_kun_naar_ingen_hel_dag_er_ens(v, foedt, viet, spoerg):
    v.fakta[3] = faktum(14, KAREN, "fødsel", None, *foedt)
    v.familier[21] = ([HANS, KAREN], [EMIL], [vielse(*viet)] if viet else [])
    v.familier[24] = ([HANS, ROSA], [], [])
    assert grunde(v, "#001/v1") == (["aegteskaber"] if spoerg else []) and grunde(v) == []
    assert ("Bogen nævner 1 ægteskab, og vi har 2" in pk._Html(v.sag()).side()) is spoerg


@pytest.mark.parametrize("raw, mn, mx, ventet", [
    # Bogen siger 1978 og 2004: et bredt årstal hos os rummer dem, men bekræfter ingen af dem.
    ("1975-80", "1975-01-01", "1980-12-31", []), ("1977-79", "1977-01-01", "1979-12-31", []), ("1978-79", "1978-01-01", "1979-12-31", ["foedsel", "vielse"]),
    ("1978", "1978-01-01", "1978-12-31", ["foedsel", "vielse"])])
def test_kun_et_smalt_aarstal_bekraefter(v, raw, mn, mx, ventet):
    """Højst ét år mellem mindste og største, både ved fødsel og vielse og på begge sider."""
    x = {"date_min": mn, "date_max": mx, "date_qualifier": None}
    smal = {"date_min": "1978-12-08", "date_max": "1978-12-08", "date_qualifier": None}
    assert pk.foedsel_bekraefter(smal, [x]) is pk.foedsel_bekraefter(x, [smal]) is ("foedsel" in ventet)
    assert pk._samme_aar(smal, x) is pk._samme_aar(x, smal) is ("vielse" in ventet)
    assert not pk.foedsel_strider(smal, [x])        # den strider heller ikke, for årene mødes


@pytest.mark.parametrize("raw, mn, mx, ventet", [("1950-90", "1950-01-01", "1990-12-31", ["kun_navn"]), ("2003-04", "2003-01-01", "2004-12-31", []), ("2004", "2004-01-01", "2004-12-31", [])])
def test_en_bred_vielse_hos_os_goer_ikke_kone_nummer_to_til_nummer_et(v, raw, mn, mx, ventet):
    uden(v, (IDA, "fødsel"))
    v.familier[22] = ([EMIL, IDA], [], [vielse(raw, mn, "2010-12-31" if ventet else mx)])
    assert grunde(v, "#002/v1") == ventet


# ---- bogens forældre ved siden af vores

def test_en_anden_foraelder_end_bogens_er_et_spoergsmaal(v):
    """Emil er i bogen søn af Hans.  Hos os er han søn af Rosa: samme navn og fødselsdag, men en anden."""
    v.familier[21] = ([HANS, KAREN], [], [])
    v.familier[25] = ([ROSA], [EMIL], [])
    assert grunde(v, "#002") == ["foraeldre"]
    for tekst in (pk._Html(v.sag()).side(), pk.Ord(v.sag()).liste()):
        assert "Forældrene passer ikke" in tekst and "Rosa Krat" in tekst


def test_en_dublet_af_foraelderen_er_den_samme(v):
    v.gruppe |= {HANS: [HANS, ROSA], ROSA: [HANS, ROSA]}
    v.familier[21] = ([HANS, KAREN], [], [])
    v.familier[25] = ([ROSA], [EMIL], [])
    assert grunde(v, "#002") == []


def test_kendes_en_foraelder_ikke_paa_begge_sider_spoerges_der_ikke_men_det_staar_der(v):
    v.familier[21] = ([HANS, KAREN], [], [])                    # vi kender ikke Emils forældre
    v.navn[EMIL] = "Emil Otto Testslægt"                        # et kort af en anden grund, så teksten kan ses
    v.fakta[4] = faktum(15, EMIL, "navn", "Emil Otto Testslægt")
    assert grunde(v, "#002") == ["navn"]
    t = pk.Ord(v.sag()).liste()
    assert "Forældre i bogen: Hans Peter Testslægt (koblet til vores Hans Peter Testslægt" in t and "Forældre hos os: kendes ikke" in t
    # Bogens far er ikke koblet, og vi har en anden: det siges, men er ikke i sig selv et spørgsmål.
    for n in ("#001", "#001/v1"):
        v.id.pop(n)
    v.familier[25] = ([ROSA], [EMIL], [])
    assert grunde(v, "#002") == ["navn"]
    for t in (pk.Ord(v.sag()).liste(), pk._Html(v.sag()).side()):
        assert "Forældre i bogen: Hans Peter Testslægt (ikke koblet til nogen hos os)" in t and "Forældre hos os: Rosa Krat" in t


# ---- kortet om en ægtefælle

def test_aegtefaellens_kort_viser_hele_posten_hovedpersonen_og_vielsen(v):
    uden(v, (IDA, "fødsel"), (LISE, "fødsel"))
    s = v.sag()
    k = pk.Ord(s).kort(s.kort["person:daa:test#002/v1"])
    assert "Emil Hans" in k["tekst"][0] and "»7. nov. 2004«" in k["tekst"][0]
    hele = next(p["tekst"] for p in v.plan["poster"] if p["record_key"] == "daa:test#002")
    assert pk.Ord(s).bogens_tekst(s.kort["person:daa:test#002/v1"]) == [(hele, 10)] and "Lise" in hele
    assert hele in pk.Ord(s).liste().split("GRUPPE")[0]


def test_uden_vielsesdato_i_bogen_siger_kortet_det():
    v = Verden(LISTE.replace("2° 9. jan. 2012 m.", "2° m."))
    uden(v, (LISE, "fødsel"))
    s = v.sag()
    assert "bogen har ingen vielsesdato" in pk.Ord(s).kort(s.kort["person:daa:test#002/v2"])["tekst"][0]


@pytest.mark.parametrize("bogens, vores, viet, ventet, ikke", [
    ("8. dec. 1978", None, None, "vi har ingen fødsel og ingen vielsesdato", "ikke den samme"), ("8. dec. 1978", None, ("1999", "1999-01-01", "1999-12-31"), "vi har ingen fødsel; vielsen er ikke den samme: bogen skriver »7. nov. 2004«, og vi har »1999«", "ingen vielsesdato"),
    ("8. dec. 1978", ("1950-90", "1950-01-01", "1990-12-31"), None, "vi har ingen vielsesdato; fødslen er ikke nok til at bekræfte det: bogen skriver »8. dec. 1978«, og vi har »1950-90«", "ikke den samme"),
    (None, ("1978", "1978-01-01", "1978-12-31"), None, "vi har ingen vielsesdato; bogen har ingen fødsel", "ikke den samme")])
def test_kortet_siger_hvad_der_mangler_og_hvad_der_er_forskelligt(bogens, vores, viet, ventet, ikke):
    v = Verden(LISTE if bogens else LISTE.replace("Ida Lund, * 8. dec. 1978", "Ida Lund"))
    uden(v, (IDA, "fødsel"))
    if vores:
        v.fakta.append(faktum(17, IDA, "fødsel", None, *vores))
    v.familier[22] = ([EMIL, IDA], [], [vielse(*viet)] if viet else [])
    assert grunde(v, "#002/v1") == ["kun_navn"]
    s = v.sag()
    tekst, = pk.Ord(s).kort(s.kort["person:daa:test#002/v1"])["advarsler"]
    assert tekst == f"Kun navnet peger på denne ægtefælle: {ventet}." and ikke not in tekst


def mange_koner(antal):
    """Én mand med `antal` koner, hvor kun navnet passer."""
    navne = ["Eva Berg", "Ida Holm", "Bodil Vang", "Karen Krat", "Lise Lund"][:antal]
    v = Verden(LISTE.split("{sp:Hans}")[0] + "{sp:Carl} Otto Testslægt, * 3. maj 1940, g. " + "; ".join(f"{i}° 5. juni {1960 + 5 * i} m. {{sp:{n.split()[0]}}} {n.split()[1]}, * {1940 + i}" for i, n in enumerate(navne, 1)) + ".\n#side 12\n")
    v.id = {"#001": 1} | {f"#001/v{i}": i + 1 for i in range(1, antal + 1)}
    v.navn = {1: "Carl Otto Testslægt"} | {i + 1: n for i, n in enumerate(navne, 1)}
    v.levende, v.gruppe = dict.fromkeys(v.navn, True), {i: [i] for i in v.navn}
    v.fakta = [faktum(100 + i, i, "navn", n) for i, n in v.navn.items()] + [faktum(99, 1, "fødsel", raw="3. maj 1940", mn="1940-05-03")]
    v.familier = {20 + i: ([1, i + 1], [], []) for i in range(1, antal + 1)}
    return v


@pytest.mark.parametrize("antal, tabel", [(2, False), (4, True), (5, True)])
def test_mange_spoergsmaal_kun_paa_navnet_staar_i_en_tabel_med_hver_sit_svar(antal, tabel):
    v = mange_koner(antal)
    s = v.sag()
    kort = [k for k in kort_af(s, "person") if k["grunde"] == ["kun_navn"]]
    assert len(kort) == antal
    t = pk.Ord(s).liste()
    assert (f"KUN NAVNET PEGER PÅ ÆGTEFÆLLEN ({antal})" in t) is tabel
    for nr, k in enumerate(kort, 1):
        assert t.count(f"Svar på {k['id']}:") == 1
    if tabel:
        r, = [x for x in t.splitlines() if "Eva Berg" in x and x.count(" | ") > 5]
        assert all(x in r for x in ("1941", "Carl Otto Testslægt", "5. juni 1965", "ingen fødsel", "ingen vielsesdato"))
        assert t[t.index("KUN NAVNET"):t.index("\n\n", t.index("KUN NAVNET"))].count("Bogen, side 10: Carl Otto Testslægt") == 1        # posten står én gang, ikke ved hver linje
    # Svarene er de samme som før: hvert kort har sit eget, og et nej holder kun den ene ude.
    fil = svar(s)
    fil["svar"][kort[0]["id"]] = "nej"
    ark = s.ark(raa(fil))
    assert 2 not in {p["person_id"] for p in ark["personer"]} and len(ark["personer"]) == antal
    efter = pk.Ord(s).liste(fil)
    assert efter.count("Svar: Nej, det er en anden") == 1 and efter.count("Svar: Ja, det er samme person") == antal - 1


# ---- dem, listen ikke er koblet til

def test_de_poster_der_ikke_er_koblet_staar_i_filen_paa_skaermen_og_i_arket(v, tmp_path, capsys):
    kendte = {"kendte": {"daa:test#001": {"person_id": HANS, "aegtefaeller": []}}, "ikke_fundet": ["daa:test#002"]}
    pers = pk.kobl(v.plan, v.eksport, kendte)
    assert pers["ikke_koblet"] == ["daa:test#001/v1", "daa:test#002", "daa:test#002/v1", "daa:test#002/v2", "daa:test#003", "daa:test#004"] and pers["ikke_fundet"] == ["daa:test#002"]
    filer = {n: tmp_path / f"{n}.json" for n in ("plan", "eksport", "kendte")}
    for n, d in (("plan", v.plan), ("eksport", v.eksport), ("kendte", kendte)):
        filer[n].write_text(json.dumps(d))
    assert pk.main(["personer", str(filer["plan"]), "--eksport", str(filer["eksport"]), "--kendte", str(filer["kendte"]), "--ud", str(tmp_path / "personer.json")]) == 0
    assert json.loads(capsys.readouterr().out) == {"koblet": 1, "ikke_fundet": 1, "ikke_koblet": 6}
    # Arket regner selv: Søren er aldrig genfundet, og Frede er taget ud i hånden.
    foer = v.personer()["fundet"]
    v.id.pop("#003")
    rettet = v.personer() | {"fundet": foer}
    s = pk.Sag(v.plan, v.profiler, v.forslag(), v.visning(), rettet)
    assert s.ikke_koblet == ["daa:test#003", "daa:test#004"]
    t = pk.Ord(s).liste()
    afsnittet = t[t.index("IKKE KOBLET (2 af 7)"):].split("\n\n")[0]
    assert "taget ud i hånden" in afsnittet and "ikke genfundet i stamtavlen" in afsnittet
    assert "#003" in afsnittet and "Frede" in afsnittet and "#004" in afsnittet and "Søren Bo" in afsnittet and "3. marts 1983" in afsnittet and "Emil" not in afsnittet
    assert "Ikke koblet (2 af 7)" in pk._Html(s).side() and "IKKE KOBLET (2 af 7)" in pk.Ord(s).liste(svar(s))


def test_er_alle_koblet_siger_arket_det(v):
    v.id["#004"] = ROSA
    v.navn[ROSA] = "Søren Bo Testslægt"
    assert "IKKE KOBLET (0 af 7)" in pk.Ord(v.sag()).liste()


def test_kone_nummer_to_paa_nummer_et_er_et_spoergsmaal():
    """Hele vejen gennem koblingen: bogens Lise Marie Vang er gift 2012, og vi har kun Lise Vang fra 2004."""
    v = Verden(LISTE.replace("{sp:Lise} Vang, * 10. febr. 1980", "{sp:Lise} Marie Vang"))
    aegte = {"person_id": LISE, "navn": "Lise Vang", "navne": ["Lise Vang"], "foedenavne": [], "date_min": None, "date_max": None, "date_qualifier": None}
    pers = pk.kobl(v.plan, v.eksport, {"kendte": {"daa:test#002": {"person_id": EMIL, "aegtefaeller": [aegte]}}, "ikke_fundet": []})
    assert pers["personer"]["daa:test#002/v2"] == {"person_id": LISE, "genkendt_paa": [EMIL]}
    v.id, v.familier = {"#002": EMIL, "#002/v2": LISE}, {23: ([EMIL, LISE], [], [])}
    uden(v, (LISE, "fødsel"))
    s = pk.Sag(v.plan, v.profiler, v.forslag(), v.visning(), pers)
    k = s.kort["person:daa:test#002/v2"]
    assert k["grunde"] == ["aegteskaber", "kun_navn"]
    fil = svar(s)
    fil["svar"] |= {k["id"]: "nej"}
    ark = pakke(s, v, fil)
    assert ark["vielser"] == [] and LISE not in {p["person_id"] for p in ark["personer"]} and EMIL in {p["person_id"] for p in ark["personer"]}


def test_en_aegtefaelle_genkendt_paa_en_anden_end_hovedpersonen_stopper(v):
    """Et menneske har rettet, hvem hovedpersonen er; ellers ville et nej til ham ikke holde hans ægtefælle ude."""
    for ret in (lambda p: p["daa:test#001"].update(person_id=ROSA), lambda p: p["daa:test#001/v1"].update(genkendt_paa=[]), lambda p: p["daa:test#001/v1"].update(genkendt_paa=[HANS, ROSA]),
                lambda p: p.pop("daa:test#001")):
        pers = v.personer()
        ret(pers["personer"])
        v2 = copy.deepcopy(v.id)
        v.id = {n.replace("daa:test", ""): p["person_id"] for n, p in pers["personer"].items()}
        with pytest.raises(TillaegFejl, match="GENKENDT_PAA_EN_ANDEN:daa:test#001/v1"):
            pk.Sag(v.plan, v.profiler, v.forslag(), v.visning(), pers)
        v.id = v2


def test_en_af_vores_foedsler_der_passer_er_nok(v):
    v.fakta.append(faktum(71, HANS, "fødsel", raw="1949", mn="1949-01-01", mx="1949-12-31"))
    assert not kort_af(v.sag(), "person")


@pytest.mark.parametrize("bog, vores, pige, valg, ventet", [
    ("Karen Holm", ["Karen Holm"], [], {}, True), ("Karen Holm", ["Karen Marie Holm"], [], {}, True), ("Carl Holm", ["Karl Holm"], [], {}, True),
    ("Karen Holm", ["Karen Krat"], [], {}, False), ("Karen Holm", ["Bodil Holm"], [], {}, False), ("Karen", ["Karen Holm"], [], {}, False),
    ("Karen Holm", ["Karen Krat"], ["Holm"], {}, True), ("Karen Holm", ["Karen Holm Testslægt"], [], {}, True), ("Karen Holm Krat", ["Karen Holm"], [], {}, True),
    # Mandens navn tæller kun sammen med samme hele fødselsdag; ellers kunne det være en anden af hans koner.
    ("Karen Holm", ["Karen Testslægt"], [], {"gift_med": True}, False), ("Karen Holm", ["Karen Testslægt"], [], {"gift_med": True, "samme_dag": True}, True),
    # I sin egen post står slægtsnavnet i overskriften.
    ("Emil Hans", ["Emil Hans Testslægt"], [], {"egen_post": True}, True), ("Emil", ["Emil Testslægt"], [], {"egen_post": True}, True), ("Emil Krat", ["Emil Testslægt"], [], {"egen_post": True}, False),
    ("Emil Krat", ["Emil Testslægt"], [], {"egen_post": True, "samme_dag": True}, True), ("Emil Hans", ["Anders Testslægt"], [], {"egen_post": True, "samme_dag": True}, False),
    # Brødre og navnebrødre: samme slægtsnavn og et fælles navn mere, men ikke samme fornavne.
    ("Carl Frederik Testslægt", ["Carl Otto Testslægt"], [], {"egen_post": True}, False), ("Carl Frederik", ["Carl Otto Testslægt"], [], {"egen_post": True}, False), ("Carl", ["Carl Otto Testslægt"], [], {"egen_post": True}, True),
    ("Carl Testslægt", ["Carl Otto Testslægt"], [], {"egen_post": True}, True), ("Carl Otto Frederik", ["Carl Otto Testslægt"], [], {"egen_post": True}, False),
    ("Hans Frederik Otto", ["Carl Frederik Otto Testslægt"], [], {"egen_post": True}, False), ("Hans Frederik Otto", ["Carl Frederik Otto Testslægt"], [], {"egen_post": True, "samme_dag": True}, False),
    ("Anna Marie", ["Else Marie Testslægt"], [], {"egen_post": True, "samme_dag": True}, False), ("Eva Marie Berg", ["Eva Sofie Berg"], [], {}, False), ("Eva Marie Berg", ["Eva Berg"], [], {}, True),
    ("Eva Marie Berg", ["Eva Testslægt Berg"], [], {"gift_med": True}, True),
    # Kun et mellemnavn til fælles: to brødre.
    ("Otto Christian", ["Ludvig Christian Testslægt"], [], {"egen_post": True}, False), ("A. Holm", ["A. Holm"], [], {}, False), (None, ["Karen Holm"], [], {}, False), ("Karen Holm", [], [], {}, False)])
def test_et_faelles_fornavn_og_et_faelles_efternavn(bog, vores, pige, valg, ventet):
    b = {"navn": bog, "kaldenavn": None, "foedenavn": None}
    if "gift_med" in valg:
        valg = valg | {"gift_med": set(pk._led("Testslægt"))}
    assert pk.navnet_passer(b, vores, pige, **({"egen_post": False, "samme_dag": False} | valg)) is ventet


def test_kaldenavnet_og_bogens_pigenavn_taeller():
    b = {"navn": "Hans Søren Bo", "kaldenavn": "Søren", "foedenavn": None}
    assert pk.navnet_passer(b, ["Søren Bo"], [], egen_post=False, samme_dag=False) and not pk.navnet_passer(b | {"kaldenavn": None}, ["Søren Bo"], [], egen_post=False, samme_dag=False)
    b = {"navn": "Karen Testslægt", "kaldenavn": None, "foedenavn": "Holm"}
    assert pk.navnet_passer(b, ["Karen Holm"], [], egen_post=False, samme_dag=False) and pk.navnet_passer(b, ["Karen Krat"], ["Holm"], egen_post=False, samme_dag=False)


def test_en_navnebror_giver_et_spoergsmaal_om_personen(v):
    v.navn[EMIL] = "Emil Otto Testslægt"
    v.fakta[4] = faktum(15, EMIL, "navn", "Emil Otto Testslægt")
    assert grunde(v, "#002") == ["navn"]


def test_to_poster_paa_samme_person_stopper(v):
    svaret = {"kendte": {n: {"person_id": HANS, "aegtefaeller": []} for n in ("daa:test#001", "daa:test#003")}, "ikke_fundet": []}
    with pytest.raises(TillaegFejl, match="TO_POSTER_PAA_SAMME_PERSON:daa:test#001,daa:test#003"):
        pk.kobl(v.plan, v.eksport, svaret)
    v.id["#003"] = HANS
    assert kode(v.sag) == "TO_POSTER_PAA_SAMME_PERSON"


# ---- læsefejl, datoer og titler (fund 4, 6, 7 og de fejl, kontrollen kunne lave uden at nogen prøve så det)

def med_vaerdi(v, liste, praedikat, ny):
    """Bogens ord skiftet ud i planen, som var de læst sådan."""
    p = next(p for p in v.plan["poster"] if p["record_key"] == "daa:test" + liste)
    f = next(f for f in p["forslag"] if f["praedikat"] == praedikat)
    f["value"] = ny
    omregn(v)


def omregn(v):
    v.plan["antal"] = dict(sorted(Counter(f["praedikat"] for p in v.plan["poster"] for f in p["forslag"]).items()))
    v.plan["plan_sha256"] = kontrolsum({k: x for k, x in v.plan.items() if k != "plan_sha256"})
    v.profiler = pf.lav_profiler(v.plan, "proeve", "Prøve, s. {page_from}", ALLE)


@pytest.mark.parametrize("ord_, spoerg", [("skovfoged", False), ("smed 1975", True), ("smed, * i Prøveby", True), ("Hans skovfoged", True), ("Testslægt til Prøvegård", True), ("søn af skovfogeden", True)])
def test_en_stilling_der_ligner_en_laesefejl_er_et_spoergsmaal(v, ord_, spoerg):
    med_vaerdi(v, "#001", "person.occupation", ord_)
    s = v.sag()
    ks = kort_af(s, "tekst")
    assert bool(ks) is spoerg
    if spoerg:
        fil = svar(s)
        fil["svar"][ks[0]["id"]] = "nej"
        n = ks[0]["noegler"][0]
        assert n in {f["noegle"] for f in pakke(s, v, svar(s))["fakta"]} and n not in {f["noegle"] for f in pakke(s, v, fil)["fakta"]}
        assert "læsefejl" in pk._Html(s).kort(ks[0])


def test_en_forkortelse_med_stjerne_bliver_et_spoergsmaal_hele_vejen_fra_listen():
    s = Verden(LISTE.replace("skovrider, g. 4.", "major (PQ*), g. 4.")).sag()
    k, = kort_af(s, "tekst")
    assert s.oplysning[k["noegler"][0]]["f"]["value"] == "major (PQ*)" and k["tvivl"] == ["der står et tegn for en dato eller et ægteskab i den"]


def test_arket_spoerger_ikke_om_bopael():
    """Bopælen er afgjort, før bogens tekst blev skrevet i basen; arket kommer for sent til at holde den ude."""
    s = Verden(LISTE.replace("* 6. okt. 1977, g.", "* 6. okt. 1977, smed, Hemmelig, g.")).sag()
    assert kort_af(s, "tekst") == [] and set(s.grupper) <= set(pk.GRUPPER) and "bopæl uden" not in pk._Html(s).side()


def test_en_titel_der_ligner_en_laesefejl_faar_en_advarsel(v):
    med_vaerdi(v, "#002", "person.title", "Greve Emil")
    k, = kort_af(v.sag(), "titel")
    assert k["tvivl"] == ["personens eget navn står i den"] and "læsefejl" in pk._Html(v.sag()).kort(k)


@pytest.mark.parametrize("vores, samme", [("Skovrider", True), ("Skovrider ved Prøvegård", False), ("Skov", False)])
def test_en_stilling_er_kun_den_samme_naar_hele_ordet_er_det(v, vores, samme):
    v.fakta[2] = faktum(13, HANS, "erhverv", vores)
    (_, u), = udfald(v.sag(), "#001", "person.occupation")
    assert (u["udfald"], u.get("samme", False)) == (("paastand", True) if samme else ("nyt", False))


@pytest.mark.parametrize("fakta, ventet", [
    ([("6. okt. 1977", "1977-10-06", "1977-10-06", None)], "samme"), ([("ca. 6. okt. 1977", "1977-10-06", "1977-10-06", "about")], "passer"), ([("1977", "1977-01-01", "1977-12-31", None)], "passer"),
    # Kun et overlap: de to kan ikke begge være rigtige.
    ([("5.-6. okt. 1977", "1977-10-05", "1977-10-06", None), ("7. okt. 1977", "1977-10-07", "1977-10-07", None)], "kort"),
    # Det samme ét sted og noget andet et andet sted er ikke det samme.
    ([("6. okt. 1977", "1977-10-06", "1977-10-06", None), ("1978", "1978-01-01", "1978-12-31", None)], "kort"), ([("6. okt. 1977", "1977-10-06", "1977-10-06", None), ("1977", "1977-01-01", "1977-12-31", None)], "passer")])
def test_det_samme_kraever_samme_graenser_og_samme_ord_foran(v, fakta, ventet):
    uden(v, (EMIL, "fødsel"))
    v.fakta += [faktum(80 + i, EMIL, "fødsel", raw=raw, mn=mn, mx=mx, ord_foran=q) for i, (raw, mn, mx, q) in enumerate(fakta)]
    s = v.sag()
    (_, u), = udfald(s, "#002", "person.birth")
    assert ("kort" if u is None else "samme" if u["samme"] else "passer") == ventet
    if u is None:
        html = pk._Html(s).kort(kort_af(s, "dato")[0])
        assert all(raw in html for raw, *_ in fakta)


def test_to_datoer_der_blot_overlapper_strider():
    v = Verden()
    f = next(f for p in v.plan["poster"] if p["record_key"] == "daa:test#002" for f in p["forslag"] if f["praedikat"] == "person.birth")
    f["dato"] = f["dato"] | {"date_min": "1977-01-01", "date_max": "1979-12-31"}
    omregn(v)
    uden(v, (EMIL, "fødsel"))
    v.fakta.append(faktum(80, EMIL, "fødsel", raw="1978-80", mn="1978-01-01", mx="1980-12-31"))
    assert kort_af(v.sag(), "dato")


def test_doed_uden_dato_siger_hvad_der_er_sandt(v):
    v.fakta.append(faktum(81, FREDE, "død", "ung"))
    v.levende[FREDE] = False
    s = v.sag()
    k, = kort_af(s, "dato")
    html = pk._Html(s).kort(k)
    assert "»ung« uden dato" in html and "Siden viser nu: ingen dato" in html and "Siden viser stadig ingen dato" in html and "en anden dato" not in html
    assert aendret(s, (k["id"], "ja")) == {}


@pytest.mark.parametrize("levende, ventet", [(True, True), (None, True), (False, False)])
def test_et_doedsfald_er_nyt_naar_vi_ikke_ved_at_personen_er_doed(v, levende, ventet):
    v.levende[FREDE] = levende
    s = v.sag()
    (_, u), = udfald(s, "#003", "person.death")
    assert u["doedsfald"] is ventet and ("doedsfald" in s.grupper) is ventet


@pytest.mark.parametrize("titel, kort", [(faktum(50, DUBLET, "titel", "Baron"), True), (faktum(50, EMIL, "titel", "Baron", afklaret=False), True), (faktum(50, EMIL, "titel", "Baron"), False)])
def test_en_titel_paa_en_dublet_eller_uden_afgoerelse_er_ikke_den_oeverste(v, titel, kort):
    v.fakta.append(titel)
    s = v.sag()
    assert bool(kort_af(s, "titel")) is kort
    if kort:
        assert aendret(s, (kort_af(s, "titel")[0]["id"], "ja"))[EMIL, "Titel"] == (None, "Greve")


def test_en_familie_med_tre_partnere_faar_ingen_vielse(v):
    v.familier[21] = ([HANS, KAREN, ROSA], [EMIL], [])
    (_, u), = udfald(v.sag(), "#001", "event.marriage")
    assert u["grund"] == "ingen_familie_med_begge" and "netop to" in u["note"]


def test_begge_parters_aegteskaber_taelles(v):
    v.familier[24] = ([KAREN, ROSA], [], [])      # kun hustruen har flere ægteskaber
    assert [s_ for s_ in kort_af(v.sag(), "vielse") if s_["family_id"] == 21]


def test_antallet_af_vielser_er_eksportens_ikke_planens(v):
    p = next(p for p in v.plan["poster"] if p["record_key"] == "daa:test#002")
    p["forslag"] = [f for f in p["forslag"] if f.get("nr") != 2]
    omregn(v)
    assert v.plan["vielser_i_kilden"] == 3 and kode(v.sag) == "ARK_ANTAL_AFVIGER"


def test_det_der_kun_bliver_i_teksten_kan_ses(v):
    html = pk._Html(v.sag()).side()
    assert "Bliver kun i bogens tekst: kaldenavn »Hans«" in html


def test_en_fremmed_aegtefaelle_vises_som_det(v):
    v.id.pop("#001/v1")
    s = v.sag()
    (_, u), = udfald(s, "#001", "event.marriage")
    assert u["grund"] == "ingen_familie_med_begge" and u["note"].startswith("bogens »Karen Holm« passer ikke med vores »Karen ")
    assert {u["note"] for _, u in udfald(s, "#001/v1", "person.name")} == {u["note"]} and "passer ikke med vores" in pk._Html(s).side()
    v.familier.pop(21)
    (_, u), = udfald(v.sag(), "#001", "event.marriage")
    assert u["note"] == "vi har ingen ægtefælle, der kan være bogens »Karen Holm«"


def test_en_aegtefaelle_uden_navn_spaerrer_ikke_arket():
    v = Verden(LISTE.replace("m. {sp:Karen} Holm, * 5. sept. 1952", ", enke 2. juni 1990"))
    v.id.pop("#001/v1")
    s = v.sag()
    (_, u), = udfald(s, "#001", "event.marriage")
    assert u["grund"] == "ingen_familie_med_begge" and "nævner ikke ægtefællens navn" in u["note"] and pakke(s, v, svar(s))["vielser_i_kilden"] == 3
    assert "nævner ikke ægtefællens navn" in pk._Html(s).side()


# ---- det, siden ændrer

def test_en_vielse_aendrer_aarstallet_for_begge(v):
    v.fakta = [f for f in v.fakta if f["faktatype"] != "fødsel"]
    v.aar = {HANS: [1970, 1980], KAREN: [1980, 1990]}
    v.navn |= {KAREN: "Karen Holm", FREDE: None}
    v.slaegtsnavn = {KAREN: "Holm", FREDE: "Testslægt"}
    s = v.sag()
    # Karens fødsel er ny, så hendes årstal falder væk; Hans' ligger inden for, men han får også sin fødselsdag.
    assert aendret(s) == {(HANS, "Født"): (None, "1. maj 1950"), (HANS, pk.FLORUIT): ("1970–1980", None), (KAREN, "Født"): (None, "5. sept. 1952"), (KAREN, pk.FLORUIT): ("1980–1990", None),
                          (EMIL, "Født"): (None, "6. okt. 1977"), (IDA, "Født"): (None, "8. dec. 1978"), (LISE, "Født"): (None, "10. febr. 1980"), (FREDE, "Født"): (None, "8. aug. 1966"),
                          (FREDE, "Død"): (None, "9. sept. 2011"), (FREDE, "Navn"): (None, "Frede Testslægt")}


@pytest.mark.parametrize("aar, taeller, ventet", [(None, True, (None, "1975")), ([1970, 1970], True, ("1970", "1970–1975")), ([1970, 1980], True, None), ([1970, 1970], False, None)])
def test_aarstallet_foelger_vielsen_naar_foedslen_mangler(aar, taeller, ventet):
    v = Verden(LISTE.replace(", * 5. sept. 1952", ""))
    v.fakta = [f for f in v.fakta if f["fact_id"] != 14]
    v.aar = {KAREN: aar} if aar else {}
    v.taeller_ikke = set() if taeller else {21}
    s = v.sag()
    assert aendret(s).get((KAREN, pk.FLORUIT)) == ventet
    html = pk._Html(s).side()
    assert not ventet or f'data-hoved="Efter">{ventet[1]}<' in html


def test_er_aarstallet_regnet_anderledes_end_serverens_stopper_arket(v):
    vis = v.visning()
    vis["personer"][-1]["floruit"] = "1700"
    assert kode(pk.Sag, v.plan, v.profiler, v.forslag(), vis, v.personer()) == "FLORUIT_REGLEN_ER_EN_ANDEN"


def test_en_titel_staar_som_foer_og_efter_ved_sit_kort(v):
    v.titel[EMIL] = "Kammerjunker"
    v.fakta.append(faktum(50, EMIL, "titel", "Kammerjunker"))
    s = v.sag()
    k, = kort_af(s, "titel")
    assert aendret(s, (k["id"], "ja")) == {(EMIL, "Titel"): ("Kammerjunker", "Greve")} and aendret(s, (k["id"], "nej")) == {}
    html = pk._Html(s).side()
    assert "»Kammerjunker« → »Greve«" in html and html.index("Det, siden ændrer") < html.index("Spørgsmål (") < html.index("Nye oplysninger") < html.index("Samme som før")


def test_en_aendring_der_falder_vaek_ved_et_nej_til_personen_siger_det(v):
    v.navn[FREDE] = "Anders Ole Vang"
    v.fakta = [f for f in v.fakta if (f["person_id"], f["faktatype"]) != (FREDE, "navn")]
    s = v.sag()
    person, = kort_af(s, "person")
    nej = {(a["person"], a["felt"]): a["nej"] for a in s.aendringer() if a["kort"] is None}
    assert nej[FREDE, "Død"] == [person["id"]] and all(not x for (p, _), x in nej.items() if p != FREDE)
    assert "ikke hvis du svarer »nej« på: Er det samme person?" in pk._Html(s).side() and "ikke hvis du svarer »nej« på" in pk.Ord(s).liste()


def test_aegtefaellens_personkort_staar_foer_kortet_om_vielsen(v):
    uden(v, (IDA, "fødsel"))
    v.fakta.append(faktum(95, IDA, "fødsel", raw="1955", mn="1955-01-01", mx="1955-12-31"))
    s = v.sag()
    kort = pk.Ord(s).kort_i_orden()
    person = next(i for i, k in enumerate(kort) if k["id"] == "person:daa:test#002/v1")
    beroert = {k["slags"]: i for i, k in enumerate(kort) if "daa:test#002/v1" in s.beroert(k) and i != person}
    assert "vielse" in beroert and person < min(beroert.values())


def test_hver_overskrift_viser_bogens_navn_og_vores(v):
    v.fakta += [faktum(95, EMIL, "fødsel", raw="7. okt. 1977", mn="1977-10-07")]
    v.id["#002/v2"] = IDA
    s = v.sag()
    o, ud = pk.Ord(s), {}
    for k in s.kort.values():
        ud.setdefault(k["slags"], []).append(o.kort(k)["spoergsmaal"])
    assert {"titel", "dato", "gentaget"} <= set(ud)
    for slags in ("titel", "dato", "gentaget"):
        assert any("Bogen: Emil Hans → Hos os: " in x for x in ud[slags]), slags
    v.id["#002/v2"] = LISE
    s = v.sag()
    assert any("Bogen: Emil Hans → Hos os: " in x["spoergsmaal"] and "Bogen: Emil Hans → Hos os: " in x["parter"][0]["hvem"] for x in map(pk.Ord(s).kort, kort_af(s, "vielse")))
    assert any("Bogen: Emil Hans → Hos os: " in pk.Ord(s).aendring(a)[0] for a in s.aendringer())


def test_listen_uden_browser_viser_ogsaa_bogens_tekst_for_hver_person(v):
    s = v.sag()
    tekst, html = pk.Ord(s).liste(), pk._Html(s).side()
    assert "PERSONERNE OG BOGENS TEKST" in tekst and all(p["tekst"] in tekst for p in s.plan["poster"])
    assert tekst.split("PERSONERNE OG BOGENS TEKST")[1].count("Forældre hos os: ") == len(s.id_af)      # også når der ikke er et spørgsmål
    assert "Bliver kun i bogens tekst: kaldenavn »Hans«" in tekst and "Bliver kun i bogens tekst: kaldenavn »Hans«" in html


def test_et_embede_naevnes_ved_en_ny_stilling(v):
    v.fakta = [f for f in v.fakta if f["fact_id"] != 13]
    v.embeder[HANS] = [{"rolle": "skovrider", "organisation": "Prøvens Skovdistrikt", "periode": "1975-80"}]
    assert "vi har den måske i forvejen som embede: skovrider Prøvens Skovdistrikt (1975-80)" in pk._Html(v.sag()).side()


# ---- svar uden browser

def test_spoergsmaal_og_skabelon_giver_samme_ark_som_siden(v, tmp_path, capsys):
    tvilling(v)
    arg = skriv_filer(v, tmp_path)
    assert pk.main(["spoergsmaal", *arg, "--ud", str(tmp_path / "s.txt"), "--skabelon", str(tmp_path / "svar.json")]) == 0
    tekst, fil = (tmp_path / "s.txt").read_text(), json.loads((tmp_path / "svar.json").read_text())
    s, html = v.sag(), pk._Html(v.sag()).side()
    assert (tmp_path / "s.txt").stat().st_mode & 0o777 == (tmp_path / "svar.json").stat().st_mode & 0o777 == 0o600
    assert set(fil["svar"]) == set(svar(s)["svar"]) == set(re.findall(r'type="radio" name="([^"]+)"', html)) and set(fil["svar"].values()) == {""}
    assert all(f"Svar på {i}:" in tekst for i in fil["svar"]) and "Er det samme person? Bogen: Emil Hans → Hos os: Anders Ole Testslægt" in tekst and "Hemmelig" not in tekst
    ark = ["ark", *arg, "--svar", str(tmp_path / "svar.json"), "--ud", str(tmp_path / "ark.json"), "--begrundelser", str(tmp_path / "b.txt")]
    assert pk.main(ark) == 2 and not (tmp_path / "ark.json").exists() and not (tmp_path / "b.txt").exists()
    person = next(i for i in fil["svar"] if i.startswith("person:"))
    fil |= {"hvem": "CL", "svar": {i: "ja" for i in fil["svar"] if i not in s.kort} | {i: "nej" if i == person else "ja" for i, k in s.kort.items() if person not in k["bort"]}, "begrundelser": {person: "Tvillingebroren."}}
    (tmp_path / "svar.json").write_text(json.dumps(fil))
    assert pk.main(ark) == 0 and (tmp_path / "b.txt").stat().st_mode & 0o777 == 0o600
    b = (tmp_path / "b.txt").read_text()
    assert "Svaret af: CL" in b and "Svar: Nej, det er en anden\n   Begrundelse: Tvillingebroren." in b and "faldt væk, fordi personen er en anden" in b
    vist = capsys.readouterr()
    assert "Testslægt" not in vist.out + vist.err


def afsnit(tekst, navn):
    """Linjerne under en overskrift i listen, til den næste tomme linje."""
    linjer = tekst.splitlines()
    i = next((i for i, l in enumerate(linjer) if l.startswith(navn)), None)
    return [] if i is None else linjer[i + 1:linjer.index("", i)]


SKREVNE = ("NYE OPLYSNINGER", "SAMME SOM FØR", "DØDSFALD")


def test_afgoerelserne_viser_det_der_faktisk_skrives(v):
    """Efter et nej til Emil må intet om ham stå som skrevet, og ændringerne på siden er dem, svarene giver."""
    uden(v, (EMIL, "fødsel"), (IDA, "fødsel"))
    s = v.sag()
    ja, nej = svar(s), svar(s)
    nej["svar"]["person:daa:test#002"] = "nej"
    b_ja, b_nej = (pk.Ord(s).liste(fil=f) for f in (ja, nej))
    assert any("Emil" in l and "| Født |" in l for l in afsnit(b_ja, "NYE OPLYSNINGER")) and any("| Titel | Greve |" in l and "efter dit svar" in l for l in afsnit(b_ja, "NYE OPLYSNINGER"))
    assert any("| Titel | ingenting | Greve |" in l for l in afsnit(b_ja, "DET, SIDEN ÆNDRER"))
    for navn in (*SKREVNE, "DET, SIDEN ÆNDRER"):
        assert not any("Emil" in l or "Ida" in l for l in afsnit(b_nej, navn)), navn
    assert sum("Emil" in l and "du har sagt nej" in l for l in afsnit(b_nej, "SKRIVES IKKE")) >= 3
    for fil, b in ((ja, b_ja), (nej, b_nej)):       # svarene er givet, så intet er betinget, og antallene er dem, kernen får
        assert "hvis du svarer" not in b and "Svarer du" not in b
        ark = s.ark(raa(fil))
        def antal(navn):
            return sum(l.startswith("   - ") for l in afsnit(b, navn))
        assert sum(map(antal, SKREVNE)) == len(ark["fakta"]) + len(ark["vielser"]) and antal("SKRIVES IKKE") == len(ark["dispositioner"])


@pytest.fixture
def to_vielser():
    """Emil med to ægteskaber og hverken fødsel eller død: hans årstal kommer kun fra vielserne."""
    v = Verden()
    p = next(p for p in v.plan["poster"] if p["record_key"] == "daa:test#002")
    p["forslag"] = [f for f in p["forslag"] if f["praedikat"] != "person.birth"]
    omregn(v)
    uden(v, (EMIL, "fødsel"))
    v.familier[23] = ([EMIL, LISE], [], [])
    return v


def test_to_vielser_sammen_viser_paa_forhaand_det_aarstal_de_giver(to_vielser):
    s = to_vielser.sag()
    _, to = sorted(kort_af(s, "vielse"), key=lambda k: s.oplysning[k["noegler"][0]]["c"]["nr"])
    for tekst in (pk.Ord(s).liste(), pk._Html(s).side()):
        assert "»2004«" in tekst and "»2012«" in tekst and tekst.count("kan det også blive »2004–2012«") == 2
    # Titlen har intet med årstallet at gøre, og omvendt.
    o, titel = pk.Ord(s), kort_af(s, "titel")[0]
    assert not any(pk.FLORUIT in x for x in o.virkning(titel)) and not any("Greve" in x for x in o.virkning(to))
    fil = svar(s)
    s.ark(raa(fil))
    assert any(f"| {pk.FLORUIT} | ingenting | 2004–2012 |" in l for l in afsnit(pk.Ord(s).liste(fil=fil), "DET, SIDEN ÆNDRER"))
    fil["svar"][to["id"]] = "nej"
    s.ark(raa(fil))
    assert any(f"| {pk.FLORUIT} | ingenting | 2004 |" in l for l in afsnit(pk.Ord(s).liste(fil=fil), "DET, SIDEN ÆNDRER"))


def test_et_udfald_intet_kort_har_vist_stopper(to_vielser, monkeypatch):
    s = to_vielser.sag()
    fil = svar(s)
    s.ark(raa(fil))
    k = kort_af(s, "vielse")[0]["id"]
    fil["svar"][k] = "nej"
    monkeypatch.setattr(s, "mulige", {i: {felt: ["1700"] for felt in x} for i, x in s.mulige.items()})
    with pytest.raises(TillaegFejl, match="KORT_LOVEDE_ANDET:(titel|vielse):"):
        s.ark(raa(fil))


def test_flere_kombinationer_end_loftet_stopper_hellere_end_at_love_forkert(to_vielser, monkeypatch):
    monkeypatch.setattr(pk, "MAKS_KOMBINATIONER", 1)      # kun »ja« til alt er regnet ud
    s = to_vielser.sag()
    fil = svar(s)
    s.ark(raa(fil))
    fil["svar"][kort_af(s, "vielse")[0]["id"]] = "nej"      # nu bliver årstallet et, intet kort har vist
    assert kode(s.ark, raa(fil)) == "KORT_LOVEDE_ANDET"


def test_to_nye_titler_viser_begge_udfald(v):
    p = next(p for p in v.plan["poster"] if p["record_key"] == "daa:test#002")
    f = next(f for f in p["forslag"] if f["praedikat"] == "person.title")
    p["forslag"].append(f | {"claim_id": f["claim_id"][:-1] + "9", "value": "Baron"})
    omregn(v)
    s = v.sag()
    assert len(kort_af(s, "titel")) == 2 and "kan det også blive" in pk.Ord(s).liste()
    s.ark(raa(svar(s)))


def test_svarfilen_har_spoergsmaalets_tekst_ved_hvert_id(v, tmp_path):
    uden(v, (EMIL, "fødsel"))
    v.fakta.append(faktum(95, EMIL, "fødsel", raw="7. okt. 1977", mn="1977-10-07"))
    arg = skriv_filer(v, tmp_path)
    assert pk.main(["spoergsmaal", *arg, "--ud", str(tmp_path / "s.txt"), "--skabelon", str(tmp_path / "svar.json")]) == 0
    fil, s = json.loads((tmp_path / "svar.json").read_text()), v.sag()
    assert set(fil["spoergsmaal"]) == set(fil["svar"]) and all(fil["spoergsmaal"][i] in (tmp_path / "s.txt").read_text() for i in s.kort)
    dato, = kort_af(s, "dato")
    assert fil["spoergsmaal"][dato["id"]].startswith("Bogen har en anden dato for fødslen: »6. okt. 1977«. Skal den gemmes?")
    html = pk._Html(s).side()
    assert all(f'data-kort="{pk.escape(i)}"' in html and f'data-sp="{pk.escape(t)}"' in html for i, t in fil["spoergsmaal"].items()) and "spoergsmaal:" in html


def test_to_ombyttede_spoergsmaal_stopper(v):
    s = v.sag()
    a, b = list(s.kort)[:2]
    fil = svar(s)
    fil["spoergsmaal"][a], fil["spoergsmaal"][b] = fil["spoergsmaal"][b], fil["spoergsmaal"][a]
    with pytest.raises(TillaegFejl) as e:
        s.ark(raa(fil))
    assert str(e.value) == f"SVAR_ANDET_SPOERGSMAAL:{','.join(sorted((a, b)))}"


def test_et_manglende_svar_naevner_kortets_id_og_intet_navn(v):
    s = v.sag()
    fil, to = svar(s), sorted(s.kort)[:2]
    for i in to:
        fil["svar"][i] = ""
    with pytest.raises(TillaegFejl) as e:
        s.ark(raa(fil))
    assert str(e.value) == f"KORT_UBESVARET:{','.join(to)}"


def test_et_nej_til_aegtefaellen_lader_ikke_vielsen_staa(v):
    uden(v, (KAREN, "fødsel"))
    s = v.sag()
    fil = svar(s)
    assert 21 in {r["family_id"] for r in s.ark(raa(fil))["vielser"]}
    fil["svar"]["person:daa:test#001/v1"] = "nej"
    ark = s.ark(raa(fil))
    personer = {p["person_id"] for p in ark["personer"]}
    assert 21 not in {r["family_id"] for r in ark["vielser"]} and KAREN not in personer | {f["person_id"] for f in ark["fakta"]} and HANS in personer


def test_skilsmissen_naevnes_under_det_der_kun_bliver_i_teksten(v):
    s = v.sag()
    for tekst in (pk._Html(s).side(), pk.Ord(s).liste()):
        assert re.search(r"Bliver kun i bogens tekst: [^\n<]*skilsmisse »[^«]*2010«", tekst)


@pytest.mark.parametrize("navn, spoerg", [
    ("Kammerherre Hans Peter Testslægt", True), ("Hans Peter Testslægt m Karen", True), ("Hans Peter Testslægt 5", True), ("Hans Peter Sørensen Testslægt", False), ("Hans Peter Testslægt", False)])
def test_et_navn_der_ligner_en_laesefejl_er_et_spoergsmaal(v, navn, spoerg):
    med_navn = next(f for p in v.plan["poster"] if p["record_key"] == "daa:test#001" for f in p["forslag"] if f["praedikat"] == "person.name")
    med_navn["value"] = navn
    omregn(v)
    s = v.sag()
    ks = [k for k in kort_af(s, "tekst") if s.oplysning[k["noegler"][0]]["f"]["praedikat"] == "person.name"]
    assert bool(ks) is spoerg
    if spoerg:
        x, n = pk.Ord(s).kort(ks[0]), ks[0]["noegler"][0]
        assert x["spoergsmaal"].startswith(f"Er »{navn}« et rigtigt navn?") and "læsefejl" in x["advarsler"][0]
        fil = svar(s)
        assert n in {f["noegle"] for f in s.ark(raa(fil))["fakta"]}
        fil["svar"][ks[0]["id"]] = "nej"
        assert n not in {f["noegle"] for f in s.ark(raa(fil))["fakta"]}


def test_begrundelserne_kommer_ikke_i_git(v, tmp_path, capsys):
    arg = skriv_filer(v, tmp_path)
    (tmp_path / "svar.json").write_bytes(raa(svar(v.sag())))
    (tmp_path / "repo/.git").mkdir(parents=True)
    assert pk.main(["ark", *arg, "--svar", str(tmp_path / "svar.json"), "--ud", str(tmp_path / "ark.json"), "--begrundelser", str(tmp_path / "repo/b.txt")]) == 2
    assert "ARK_MAPPE_I_GIT" in capsys.readouterr().err and not (tmp_path / "ark.json").exists()


# ---- basens svar og det sidste tjek

@pytest.mark.parametrize("ind, ok", [(b'{"a": 1}', True), (b"", False), (b"null x", False), (b'{"a": 1, "a": 2}', False)])
def test_basens_svar_bliver_en_privat_fil(tmp_path, monkeypatch, capsys, ind, ok):
    class Ind:
        buffer = io.BytesIO(ind)
    monkeypatch.setattr("sys.stdin", Ind)
    assert pk.main(["gem", "--ud", str(tmp_path / "x.json")]) == (0 if ok else 2)
    assert (tmp_path / "x.json").exists() is ok and (not ok or (tmp_path / "x.json").stat().st_mode & 0o777 == 0o600)


def test_en_kobling_flyttet_efter_arket_stopper_foer_udgivelsen(v, tmp_path, capsys):
    kendte = {"kendte": {"daa:test#001": {"person_id": HANS, "aegtefaeller": [{"person_id": KAREN, "navn": "Karen Holm", "date_min": None, "date_max": None}]}, "daa:test#003": {"person_id": FREDE, "aegtefaeller": []}},
              "ikke_fundet": []}
    v.id = {"#001": HANS, "#001/v1": KAREN, "#003": FREDE}
    pers = pk.kobl(v.plan, v.eksport, kendte)
    s = pk.Sag(v.plan, v.profiler, v.forslag(), v.visning(), pers)
    for navn, d in (("plan", v.plan), ("e", v.eksport), ("k", kendte), ("p", pers), ("ark", s.ark(raa(svar(s))))):
        (tmp_path / f"{navn}.json").write_text(json.dumps(d))
    arg = ["efterse", str(tmp_path / "plan.json"), *(x for a, n in (("eksport", "e"), ("kendte", "k"), ("personer", "p"), ("ark", "ark")) for x in (f"--{a}", str(tmp_path / f"{n}.json")))]
    assert pk.main(arg) == 0 and json.loads(capsys.readouterr().out) == {"personer_som_foer": 3}
    kendte["kendte"]["daa:test#003"]["person_id"] = ROSA
    (tmp_path / "k.json").write_text(json.dumps(kendte))
    assert pk.main(arg) == 2 and capsys.readouterr().err == "FEJL KOBLING_FLYTTET:daa:test#003\n"
    pers["personer"]["daa:test#003"]["person_id"] = LISE
    assert kode(pk.efterse, v.plan, v.eksport, kendte, pers, json.loads((tmp_path / "ark.json").read_text())) == "ARKET_HAR_ANDRE_PERSONER"


def test_forkert_filindhold_giver_en_forstaaelig_fejl(v, tmp_path, capsys):
    arg = skriv_filer(v, tmp_path)
    for indhold, ventet in (("{", "FIL_UGYLDIG:visning.json"), ("[1]", "FIL_HAR_FORKERT_INDHOLD:"), ('{"schema_version": "daa-presens-visning/2"}', "FIL_HAR_FORKERT_INDHOLD:")):
        (tmp_path / "visning.json").write_text(indhold)
        assert pk.main(["byg", *arg, "--ud", str(tmp_path / "ark.html")]) == 2 and ventet in capsys.readouterr().err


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


def test_listens_ark_og_pakke_har_kun_de_gamle_former(v):
    """7b L2 gav pakken værdiformen tekst_dato og et sted på et faktum. Præsenslisten bruger ingen af dem."""
    s, d = v.sag(), v.forslag()
    ark = s.ark(raa(svar(s)))
    manifester, _ = tillaeg_pakke.byg(json.dumps(ark).encode(), d)
    fakta = [o for m in manifester for o in m["operations"] if o["element_id"].startswith("tillaeg:faktum:")]
    assert fakta and not any("sted_id" in f for f in ark["fakta"])
    assert {frozenset(o) - bim.RESERVEREDE for o in fakta} == {frozenset({"person_id", "rule", "udfald", "fact_id", "maa_aendre_visning", "date_min", "date_max",
                                                                          "date_qualifier", "date_certainty", "date_regel"})}
    assert {o["date_regel"] for o in fakta} <= {None, "datolaesning-v1"}


def test_et_nej_bliver_afvist_og_et_ja_til_titlen_maa_aendre_visningen(v):
    s = v.sag()
    titel, = kort_af(s, "titel")
    ja = s.ark(raa(svar(s)))
    f, = [f for f in ja["fakta"] if f["noegle"] == titel["noegler"][0]]
    assert f["udfald"] == "nyt" and f["maa_aendre_visning"] is True
    fil = svar(s)
    fil["svar"][titel["id"]] = "nej"
    nej = s.ark(raa(fil))
    assert titel["noegler"][0] not in {f["noegle"] for f in nej["fakta"]}
    assert [d["grund"] for d in nej["dispositioner"] if d["noegle"].startswith(titel["noegler"][0])] == ["afvist"]


def test_et_nej_til_aegteskabet_bliver_afvist(v):
    s = v.sag()
    k, = kort_af(s, "vielse")
    fil = svar(s)
    fil["svar"][k["id"]] = "nej"
    ark = s.ark(raa(fil))
    assert k["noegler"][0] not in {r["noegle"] for r in ark["vielser"]}
    assert [d["grund"] for d in ark["dispositioner"] if d["noegle"].startswith(k["noegler"][0])] == ["afvist"]


def test_vielsens_bevis_er_den_anden_parts_persona(v):
    s = v.sag()
    ark = s.ark(raa(svar(s)))
    r, = [r for r in ark["vielser"] if r["family_id"] == 21]
    assert r["bevis"] == {"art": "persona", "persona_id": bim.import_persona_id(990071, "proeve:daa:test#001/v1")} and r["sted_id"] == 31


# ---- bevidste fejl i svarene

@pytest.mark.parametrize("ret, ventet", [
    (lambda f, s: f["svar"].pop(next(iter(s.kort))), "KORT_UBESVARET"),
    (lambda f, s: f["svar"].update({next(k for k in s.kort if k.startswith("titel")): ""}), "KORT_UBESVARET"),
    (lambda f, s: f["svar"].pop("gruppe:nye"), "KORT_UBESVARET"),
    (lambda f, s: f["svar"].update({"gruppe:samme": "nej"}), "ARK_IKKE_GODKENDT"),
    (lambda f, s: f["svar"].update({"gruppe:samme": "1"}), "SVAR_UGYLDIGT"),
    (lambda f, s: f["svar"].update({next(iter(s.kort)): ["ja"]}), "SVAR_UGYLDIGT"),
    (lambda f, s: f.pop("hvem"), "SVAR_UDEN_HVEM"),
    (lambda f, s: f.update(hvem="  "), "SVAR_UDEN_HVEM"),
    (lambda f, s: f.update(begrundelser={"findes-ikke": "x"}), "SVAR_RAMMER_IKKE"),
    (lambda f, s: f.update(begrundelser={"gruppe:nye": 1}), "SVAR_FORMAT"),
    (lambda f, s: f.update(plan_sha256="0" * 64), "SVAR_ANDEN_VERSION"),
    (lambda f, s: f["svar"].update({"titel:findes-ikke": "ja"}), "SVAR_RAMMER_IKKE"),
    (lambda f, s: f["svar"].update({next(iter(s.kort)): "måske"}), "SVAR_UGYLDIGT"),
    (lambda f, s: f.update(note="x"), "SVAR_FORMAT"),
    (lambda f, s: f.pop("spoergsmaal"), "SVAR_FORMAT"), (lambda f, s: f.update(spoergsmaal=[]), "SVAR_FORMAT"), (lambda f, s: f["spoergsmaal"].update(x="y"), "SVAR_RAMMER_IKKE"),
    (lambda f, s: f["spoergsmaal"].pop(next(iter(s.kort))), "SVAR_ANDET_SPOERGSMAAL"), (lambda f, s: f["spoergsmaal"].update({"gruppe:nye": "Noget andet"}), "SVAR_ANDET_SPOERGSMAAL"),
    (lambda f, s: f.update(svar=[]), "SVAR_FORMAT"),
])
def test_et_forkert_svar_giver_intet_ark(v, ret, ventet):
    s = v.sag()
    fil = svar(s)
    ret(fil, s)
    assert kode(s.ark, raa(fil)) == ventet


def test_svar_der_ikke_er_json_afvises(v):
    assert kode(v.sag().ark, b"<html>") == "FIL_UGYLDIG"


def test_samme_noegle_to_gange_i_svarfilen_afvises(v):
    s = v.sag()
    i = next(iter(s.kort))
    to = raa(svar(s)).replace(f'"{i}": "ja"'.encode(), f'"{i}": "nej", "{i}": "ja"'.encode())
    assert json.loads(to) == svar(s) and kode(s.ark, to) == "FIL_DOBBELT_NOEGLE"


def test_arket_er_bundet_til_filen_byte_for_byte(v):
    s = v.sag()
    a, c = raa(svar(s)), json.dumps(svar(s), indent=1).encode()
    assert s.ark(a)["afgoerelse_sha256"] == hashlib.sha256(a).hexdigest() != s.ark(c)["afgoerelse_sha256"] == hashlib.sha256(c).hexdigest()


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
    assert v.plan["antal"]["person.birth"]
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
    assert "Her er ingen tvivl" not in synligt and "Nye oplysninger" in synligt and "Siden viser nu" in synligt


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


def test_et_aarstal_er_aldrig_genkendelse():
    v = Verden(LISTE.replace("* 5. sept. 1952", "* 1952"))
    def koblet(mn, mx, navn):
        k = {"daa:test#001": {"person_id": HANS, "aegtefaeller": [{"person_id": KAREN, "navn": navn, "date_min": mn, "date_max": mx}]}}
        return "daa:test#001/v1" in pk.kobl(v.plan, v.eksport, {"kendte": k, "ikke_fundet": []})["personer"]
    assert not koblet("1952-01-01", "1952-12-31", "Bodil Krat") and not koblet(None, None, "Bodil Krat") and koblet("1912-01-01", "1912-12-31", "Karen Holm")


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

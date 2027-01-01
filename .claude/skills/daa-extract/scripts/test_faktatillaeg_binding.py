"""Tests for 7b L2/L3 PR 1b: faktatillaeg_binding (godkendelsen bundet til databasens tilstand). Alle navne er opdigtede."""
from __future__ import annotations

import copy
import hashlib
import json
import stat

import pytest

import faktatillaeg as ft
import faktatillaeg_binding as fb
from test_faktatillaeg import f, familie, faktum, forhold, gods, org, partner, person, sted, udtraek

N = [f"{i:08d}-0000-4000-8000-000000000000" for i in range(12)]


def grundlag():
    """L2: en titel, en dåb med kendt sted, en vielse og en titel, basen har fra samme bog. L3: et kendt og et nyt gods og et embede."""
    return udtraek(
        f(N[0], "person.title", "greve"),
        f(N[1], "person.baptism", "3. maj 1700 i Prøvekøbing", person_id=2),
        f(N[2], "event.marriage", "g. 4. maj 1720 i Prøvekirke m. Else Prøvedatter", person_id=3),
        f(N[3], "person.title", "baron", person_id=4),
        f(N[4], "person.estate", "Prøvegaard 1700-10", person_id=5),
        f(N[5], "person.estate", "Nyopdigtgaard 1711-12", person_id=5),
        f(N[6], "person.title", "friherre", person_id=9, fra_importen=False),
        personer=[person(1), person(2), person(3), person(4), person(5)],
        fakta=[faktum(50, "titel", "baron", subjekt=("person", 4), kilder=(7,))],
        familier=[familie(30, partner(3, "Ib Opdigtsen"), partner(8, "Else Prøvedatter"))],
        godser=[gods(40, "Prøvegaard"), gods(41, "Ubrugtgaard")], organisationer=[org(60, "Prøve Regiment")],
        steder=[sted(70, "Prøvekøbing"), sted(71, "Andetsted")])


def laeg(u):
    return ft.laeg_plan(u, {})


def dele(c="a"):
    return {d: c * 64 for d in sorted(fb.DELE)}


def tilstand(samlet="b" * 64):
    return {"tilstand": {"samlet": samlet, "dele": dele()}}


def test_fixturen_giver_de_ventede_udfald():
    # Ændrer reglerne sig, skal det ses her og ikke som en tom liste i prøverne nedenfor.
    plan = laeg(grundlag())
    assert [(r["noegle"], r["udfald"], r["kode"]) for r in sorted(plan["raekker"], key=lambda r: r["noegle"])] == [
        (N[0], "skriv", "NY"), (N[1], "skriv", "NY"), (N[2], "skriv", "NY"), (N[3], "grund", "findes_i_forvejen"),
        (N[4], "skriv", "NY"), (N[5], "skriv", "NYT_GODS"), (N[6], "grund", "person_findes_i_forvejen")]


def test_maalet_for_l2():
    u = grundlag()
    # Ægtefællen (8) og personen, hvis titel findes (4), er med. Personen, importen ikke oprettede (9), og L3's (5) er ikke.
    assert fb.find_maal(u, laeg(u), "L2") == {
        "personer": [1, 2, 3, 4, 8], "familier": [30], "godser": [], "organisationer": [], "steder": [70], "fortolkninger": N[:3]}


def test_maalet_for_l3():
    u = grundlag()
    # Alle godser og organisationer er med, også dem planen ikke nævner. Det nye gods har intet id; det slås op igen, når det skrives.
    assert fb.find_maal(u, laeg(u), "L3") == {
        "personer": [5], "familier": [], "godser": [40, 41], "organisationer": [60], "steder": [], "fortolkninger": N[4:6]}


@pytest.mark.parametrize("kode, leverance", [("findes_i_forvejen", "L2"), ("samme_som_andet_forslag", "L2"),
                                             ("ingen_familie_med_begge", "L2"), ("ikke_et_gods", "L3")])
def test_en_udeladelse_der_bygger_paa_basen_har_personen_med(kode, leverance):
    u = grundlag()
    plan = laeg(u)
    noegle = {"L2": N[0], "L3": N[4]}[leverance]
    (r,) = [r for r in plan["raekker"] if r["noegle"] == noegle]
    if leverance == "L3":
        (r2,) = [r for r in plan["raekker"] if r["noegle"] == N[5]]
        r2.update(udfald="grund", kode="afvist")
        plan["raekker"].append({**r, "noegle": N[9], "udfald": "skriv", "kode": "NY"})
        u["forslag"].append(f(N[9], "person.estate", "Prøvegaard 1701", person_id=1))
    r.update(udfald="grund", kode=kode, maal=None)
    maal = fb.find_maal(u, plan, leverance)
    assert (1 if leverance == "L2" else 5) in maal["personer"] and noegle not in maal["fortolkninger"]


def test_en_udeladelse_paa_teksten_alene_er_ikke_med():
    u = grundlag()
    plan = laeg(u)
    (r,) = [r for r in plan["raekker"] if r["noegle"] == N[0]]
    r.update(udfald="grund", kode="om_en_anden", maal=None)
    assert 1 not in fb.find_maal(u, plan, "L2")["personer"]


def test_alle_personens_aegtefaeller_er_med():
    u = grundlag()
    u["familier"].append(familie(31, partner(3, "Ib Opdigtsen"), partner(13, "Karen Opdigtsdatter")))
    maal = fb.find_maal(u, laeg(u), "L2")
    assert {8, 13} <= set(maal["personer"]) and maal["familier"] == [30]


def test_delresultater_taeller_hver_for_sig():
    u = grundlag()
    plan = laeg(u)
    (r,) = [r for r in plan["raekker"] if r["noegle"] == N[4]]
    r["delresultater"] = [{**r, "maal": ["estate", 41]}, {**r, "maal": ["estate", 40], "sted_id": 71}]
    r["maal"] = None
    maal = fb.find_maal(u, plan, "L3")
    assert (maal["godser"], maal["steder"], maal["fortolkninger"]) == ([40, 41], [71], N[4:6])


def test_et_aabent_kort_kan_ikke_bindes():
    u = grundlag()
    plan = laeg(u)
    plan["raekker"][0].update(udfald="kort", kode="AABENT_UDSNIT")
    with pytest.raises(ft.PlanFejl, match="FAKTATILLAEG_AABNE_KORT"):
        fb.find_maal(u, plan, plan["raekker"][0]["leverance"])


def test_en_leverance_uden_noget_at_skrive():
    u = udtraek(f(N[0], "person.title", "greve"))
    with pytest.raises(ft.PlanFejl, match="FAKTATILLAEG_INTET_AT_SKRIVE"):
        fb.find_maal(u, laeg(u), "L3")


# ---------------------------------------------------------------- er arket stadig det samme?


def aendret(ret):
    a, b = grundlag(), grundlag()
    ret(b)
    return fb.forskelle((a, laeg(a)), (b, laeg(b)))


def test_samme_grundlag_giver_ingen_forskel():
    assert aendret(lambda u: None) == {}


@pytest.mark.parametrize("ret, dele_", [
    (lambda u: u["forslag"][0].update(tekst="baron"), {"forslag"}),
    (lambda u: u["forslag"][0].update(version=2), {"forslag"}),
    (lambda u: u["fakta"].append(faktum(51, "titel", "greve")), {"raekker"}),
    (lambda u: u["fakta"].clear(), {"raekker"}),
    # Rækken er stadig NY, men personen har fået eller mistet noget, arket ikke viste.
    (lambda u: u["fakta"].append(faktum(52, "titel", "ridder")), {"fakta"}),
    (lambda u: u["fakta"].append(faktum(53, "skilsmisse", None, "1730", subjekt=("family", 30))), {"fakta"}),
    (lambda u: u["forhold"].append(forhold(90, ("estate", 41), "ejer", "1650", person_id=5)), {"forhold"}),
    (lambda u: u["godser"][0].update(slags="slot"), {"godser"}),
    (lambda u: u["steder"][0].update(former=["Prøvekøbing", "Prøvekøbing By"]), {"steder"}),
    (lambda u: u["personer"][0].update(gruppe=[1, 11]), {"personer"}),
    (lambda u: u["familier"][0]["partnere"].append(partner(12, "Bo Opdigtsen")), {"familier"}),
    (lambda u: u["forslag"].append(f(N[8], "person.title", "ridder")), {"forslag", "raekker"}),
    (lambda u: u["forslag"].pop(1), {"forslag", "raekker", "steder", "personer"}),
])
def test_en_aendring_i_det_arket_viste_ses(ret, dele_):
    assert dele_ <= set(aendret(ret))


@pytest.mark.parametrize("ret", [
    lambda u: u["godser"][1].update(navn="Andetgaard"),
    lambda u: u["organisationer"].append(org(61, "Opdigtet Kollegium")),
    lambda u: u["fakta"].append(faktum(54, "titel", "ridder", subjekt=("person", 77))),
    lambda u: u["forhold"].append(forhold(91, ("estate", 40), "ejer", "1650", person_id=77)),
    lambda u: u["steder"][1].update(former=["Fjernsted"]),
])
def test_en_aendring_uden_for_arket_stopper_ikke(ret):
    assert aendret(ret) == {}


# ---------------------------------------------------------------- kommandoen


def skriv(mappe, u):
    mappe.mkdir(exist_ok=True)
    raa = json.dumps(u, ensure_ascii=False)
    (mappe / "udtraek.json").write_text(raa, encoding="utf-8")
    (mappe / "udsnit.json").write_text("{}", encoding="utf-8")
    ft._plan(mappe)
    return raa


def godkend(mappe, u):
    skriv(mappe, u)
    (mappe / "ark.html").write_text("<p>Opdigtet ark</p>", encoding="utf-8")
    sha = {n: hashlib.sha256((mappe / n).read_bytes()).hexdigest() for n in ("ark.html", "plan.json")}
    plan = json.loads((mappe / "plan.json").read_text(encoding="utf-8"))
    (mappe / "godkendelse.json").write_text(json.dumps(
        {"svar": fb.SVAR_I_ORDEN, "ark_sha256": sha["ark.html"], "plan_sha256": sha["plan.json"], "grundlag": plan["grundlag"]}), encoding="utf-8")


class Psql:
    """Falsk psql: svarer med udtrækket og kontrolsummen og husker målet."""

    def __init__(self, raa, svar=None, kode=0, stderr=""):
        self.raa, self.svar, self.kode, self.stderr, self.maal = raa, json.dumps(svar or tilstand()), kode, stderr, None

    def __call__(self, fil, variabler):
        if fil != fb.SQL:
            return 0, self.raa, ""
        self.uden = [*getattr(self, "uden", []), variabler["uden_import"]]
        self.maal = json.loads(variabler["maal"])
        return self.kode, self.svar if self.kode == 0 else "", self.stderr


@pytest.fixture
def mapper(tmp_path):
    godkend(tmp_path / "godkendt", grundlag())
    return tmp_path / "ny", tmp_path / "godkendt"


def koer(mapper, psql, leverance="L2"):
    return fb.main(["--mappe", str(mapper[0]), "--godkendt", str(mapper[1]), "--leverance", leverance], psql=psql)


def test_bindingen_skrives(mapper, capsys):
    u = grundlag()
    u["godser"][1]["navn"] = "Andetgaard"  # uden for arket: et andet udtræk, men samme ark
    psql = Psql(skriv(mapper[0], u))
    assert koer(mapper, psql) == 0
    ud = mapper[0] / "binding-L2.json"
    b = json.loads(ud.read_text(encoding="utf-8"))
    assert stat.S_IMODE(ud.stat().st_mode) == 0o600
    assert b["p_maal"] == psql.maal == fb.find_maal(u, laeg(u), "L2")
    assert b["tilstand"] == tilstand()["tilstand"] and b["leverance"] == "L2" and b["import_key"] == "proeve-l1a"
    assert b["ark_sha256"] == hashlib.sha256((mapper[1] / "ark.html").read_bytes()).hexdigest()
    assert b["godkendt_plan_sha256"] == hashlib.sha256((mapper[1] / "plan.json").read_bytes()).hexdigest()
    ud_, err = capsys.readouterr()
    assert json.loads(ud_) == {"leverance": "L2", "samme_udtraek_som_godkendt": False,
                               "maal": {"personer": 5, "familier": 1, "godser": 0, "organisationer": 0, "steder": 1, "fortolkninger": 3}}
    assert err == ""


def fejler(mapper, capsys, psql, kode):
    (mapper[0] / "binding-L2.json").write_text('{"gammel": true}', encoding="utf-8")
    assert koer(mapper, psql) == 2
    ud, err = capsys.readouterr()
    assert (ud, err) == ("", kode + "\n")
    # Den gamle binding må ikke se gyldig ud bagefter.
    assert json.loads((mapper[0] / "binding-L2.json").read_text(encoding="utf-8")) == {"format": "ikke-faerdig"}


def test_en_aendring_stopper_og_staar_i_forskelle(mapper, capsys):
    u = grundlag()
    u["fakta"].append(faktum(51, "titel", "greve"))
    fejler(mapper, capsys, Psql(skriv(mapper[0], u)), "FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN")
    assert json.loads((mapper[0] / "forskelle.json").read_text(encoding="utf-8")) == {"raekker": [N[0]], "fakta": ["51"]}


@pytest.mark.parametrize("fil", ["ark.html", "plan.json"])
def test_et_rettet_ark_eller_en_rettet_plan_er_ikke_godkendt(mapper, capsys, fil):
    raa = skriv(mapper[0], grundlag())
    sti = mapper[1] / fil
    sti.write_bytes(sti.read_bytes() + b"\n")
    fejler(mapper, capsys, Psql(raa), "FAKTATILLAEG_GODKENDELSE_AFVIGER")


def test_en_godkendelse_med_rettelser_kan_ikke_bindes(mapper, capsys):
    raa = skriv(mapper[0], grundlag())
    sti = mapper[1] / "godkendelse.json"
    sti.write_text(json.dumps({**json.loads(sti.read_text(encoding="utf-8")), "svar": "alt i orden undtagen én"}), encoding="utf-8")
    fejler(mapper, capsys, Psql(raa), "FAKTATILLAEG_GODKENDELSE_MED_RETTELSER")


def test_andre_svar_end_de_godkendte(mapper, capsys):
    raa = skriv(mapper[0], grundlag())
    (mapper[0] / "udsnit.json").write_text("{ }", encoding="utf-8")
    ft._plan(mapper[0])
    fejler(mapper, capsys, Psql(raa), "FAKTATILLAEG_GRUNDLAG_AFVIGER")


def test_planen_hoerer_til_et_andet_udtraek(mapper, capsys):
    raa = skriv(mapper[0], grundlag())
    (mapper[0] / "udtraek.json").write_text(raa + "\n", encoding="utf-8")
    fejler(mapper, capsys, Psql(raa), "FAKTATILLAEG_GRUNDLAG_AFVIGER")


def test_databasen_er_en_anden_end_udtraekkets(mapper, capsys):
    skriv(mapper[0], grundlag())
    andet = copy.deepcopy(grundlag())
    andet["source_id"] = 99
    fejler(mapper, capsys, Psql(json.dumps(andet)), "FAKTATILLAEG_UDTRAEK_FORAELDET")


@pytest.mark.parametrize("stderr, kode", [
    ("ERROR: TILLAEG_MAAL_UGYLDIG\nDETAIL: Hemmeligord", "TILLAEG_MAAL_UGYLDIG"),
    ("ERROR: REIMPORT_WRITER_ROLE_FORBIDDEN", "REIMPORT_WRITER_ROLE_FORBIDDEN"),
    ("ERROR: FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN\nDETAIL: Hemmeligord", "FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN"),
    ("ERROR: Hemmeligord", "FAKTATILLAEG_PSQL_FEJL"),
])
def test_databasens_fejl_viser_kun_koden(mapper, capsys, stderr, kode):
    fejler(mapper, capsys, Psql(skriv(mapper[0], grundlag()), kode=3, stderr=stderr), kode)


@pytest.mark.parametrize("svar", [
    {"tilstand": None}, {"tilstand": {"samlet": "b" * 64}}, tilstand("kort"),
    {"tilstand": {"samlet": "b" * 64, "dele": {k: v for k, v in dele().items() if k != "place"}}},
])
def test_en_ufuldstaendig_kontrolsum_afvises(mapper, capsys, svar):
    fejler(mapper, capsys, Psql(skriv(mapper[0], grundlag()), svar=svar), "FAKTATILLAEG_TILSTAND_UGYLDIG")


# ---------------------------------------------------------------- L3, efter at L2 er skrevet


def forny(mapper, svar):
    """Et falsk psql, der svarer forskelligt med og uden L2's egne rækker."""
    kald = []

    def psql(fil, variabler):
        assert fil == fb.SQL
        kald.append((variabler["uden_import"], json.loads(variabler["maal"])))
        return 0, json.dumps(svar[variabler["uden_import"]]), ""

    kode = fb.main(["--mappe", str(mapper[0]), "--leverance", "L3", "--efter-import", "proeve-l2"], psql=psql)
    return kode, kald


@pytest.fixture
def bundet_l3(mapper):
    assert koer(mapper, Psql(skriv(mapper[0], grundlag())), "L3") == 0
    return mapper


def test_l3_fornyes_naar_kun_l2_er_skrevet(bundet_l3):
    sti = bundet_l3[0] / "binding-L3.json"
    foer = json.loads(sti.read_text(encoding="utf-8"))
    kode, kald = forny(bundet_l3, {"proeve-l2": tilstand(), "": tilstand("c" * 64)})
    b = json.loads(sti.read_text(encoding="utf-8"))
    assert kode == 0 and kald == [("proeve-l2", foer["p_maal"]), ("", foer["p_maal"])]
    assert b["tilstand"]["samlet"] == "c" * 64 and b["tilstand_foer"] == foer["tilstand"] and b["efter_import"] == "proeve-l2"
    # Én gang: en fornyet binding kan ikke fornyes oven på en tilstand, arket ikke er holdt op mod.
    assert forny(bundet_l3, {"proeve-l2": tilstand("c" * 64), "": tilstand("d" * 64)})[0] == 2


def test_l3_fornyes_ikke_naar_en_redaktoer_har_rettet_noget(bundet_l3, capsys):
    sti = bundet_l3[0] / "binding-L3.json"
    foer = sti.read_bytes()
    capsys.readouterr()
    assert forny(bundet_l3, {"proeve-l2": tilstand("e" * 64), "": tilstand("c" * 64)})[0] == 2
    assert capsys.readouterr().err == "FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN\n" and sti.read_bytes() == foer


def test_intet_at_forny(mapper, capsys):
    mapper[0].mkdir()
    (mapper[0] / "binding-L3.json").write_text(fb.IKKE_FAERDIG, encoding="utf-8")
    assert forny(mapper, {})[0] == 2
    assert capsys.readouterr().err == "FAKTATILLAEG_BINDING_UGYLDIG\n"

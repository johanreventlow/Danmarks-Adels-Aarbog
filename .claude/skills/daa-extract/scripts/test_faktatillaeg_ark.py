"""Tests for 7b L2: faktatillaeg_ark (den godkendte plan bliver til et ark for tillægskernen). Alle navne, steder, datoer og ord er opdigtede."""
from __future__ import annotations

import copy
import hashlib
import json
import random
import re
import stat
from pathlib import Path

import pytest

import build_import_manifest as bim
import faktatillaeg as ft
import faktatillaeg_ark as fa
import faktatillaeg_binding as fb
import tillaeg_pakke as tp
from test_faktatillaeg import f, familie, faktum, partner, person, sted, udtraek

IMPORT = "8ab2b212-8479-4c44-a534-8bf9b87cc080"
N = [f"{i:08d}-0000-4000-8000-000000000000" for i in range(20)]
PRAEDIKATER = ["event.marriage", "person.baptism", "person.burial", "person.byname", "person.decoration", "person.floruit", "person.title"]
TYPER = {"person.title": ("titel", True), "person.byname": ("tilnavn", True), "person.decoration": ("dekoration", True), "person.floruit": ("floruit", False),
         "person.baptism": ("dåb", False), "person.burial": ("begravelse", False), "person.birth": ("fødsel", False), "person.death": ("død", False)}
VIELSE_TEKST = "g. 4. maj 1625 i Prøvelund"
#: Ord, ingen udskrift fra programmet må indeholde.
HEMMELIGE = ("zimbelridder", "Kvasten", "Stjerne", "Prøvelund", "Nævnes", "begr.", "døbt")


def persona_id(i: int) -> str:
    return f"{800 + i:08d}-0000-4000-8000-000000000000"


def skriv(plan, noegle, **felter):
    (r,) = [r for r in plan["raekker"] if r["noegle"] == noegle]
    r.update(felter)


class Sag:
    """En godkendt mappe, en arbejdsmappe og forslagssvaret. Ret i felterne, før `laeg` skriver filerne."""

    def __init__(self):
        self.u = udtraek(
            f(N[0], "person.title", "zimbelridder", person_id=1), f(N[1], "person.byname", "Kvasten", person_id=1),
            f(N[2], "person.decoration", "Ridder af den opdigtede Stjerne", person_id=1),
            f(N[3], "person.baptism", "døbt 3. maj 1601 i Prøvelund", person_id=2), f(N[4], "person.burial", "begr. 25. s.m.", person_id=2),
            f(N[5], "person.floruit", "Nævnes 1401-1417", person_id=3), f(N[6], "event.marriage", VIELSE_TEKST, person_id=3),
            f(N[7], "person.floruit", "nævnes 1500", person_id=5),
            personer=[person(i) for i in range(1, 6)], fakta=[faktum(50, "titel", "baron", subjekt=("person", 1))],
            familier=[familie(30, partner(3, "Ib Opdigtsen"), partner(4, "Else Prøvedatter"))], steder=[sted(70, "Prøvelund")])
        self.udsnit = {}
        self.plan = ft.laeg_plan(self.u, {})
        ny = dict(udfald="skriv", kode="NY", dele={}, laest={}, sted_id=None, findes=None)
        for n, p in ((N[0], 1), (N[1], 1), (N[2], 1), (N[3], 2), (N[4], 2), (N[5], 3)):
            skriv(self.plan, n, maal=["person", p], **ny)
        skriv(self.plan, N[3], laest={"dato": "3. maj 1601", "sted": "Prøvelund"}, sted_id=70)
        skriv(self.plan, N[4], laest={"dato": "25. juni 1670"})
        skriv(self.plan, N[6], **{**ny, "maal": ["family", 30], "dele": {"dato": [3, 14]}})
        skriv(self.plan, N[7], udfald="grund", kode="om_en_anden", maal=None)
        self.praedikater = list(PRAEDIKATER)
        self.svar = fb.SVAR_I_ORDEN
        self.ret_forslag = lambda d: None
        self.ret_binding = lambda b: None
        #: None: ingen afgoerelser.json. Ellers ({titelsvar}, {datosvar}).
        self.afgoerelser = None
        self.ret_afgoerelser = lambda a: None

    def raekke(self, noegle):
        (r,) = [r for r in self.plan["raekker"] if r["noegle"] == noegle]
        return r

    def nyt_forslag(self, i, praedikat, tekst, person_id, **raekke):
        """Et forslag mere med en skriv-række i planen."""
        self.u["forslag"].append(f(N[i], praedikat, tekst, person_id=person_id))
        self.plan["raekker"].append({**self.raekke(N[0]), "noegle": N[i], "slags": TYPER[praedikat][0], "maal": ["person", person_id], "dele": {}, "laest": {},
                                     "sted_id": None, **raekke})

    def forslag(self) -> dict:
        ud = []
        for x in self.u["forslag"]:
            vaerdi = {"raw": x["tekst"]} if x["praedikat"].startswith("event.") else x["tekst"]
            if x["praedikat"] in self.praedikater:
                ud.append({"noegle": x["noegle"], "version": x["version"], "praedikat": x["praedikat"], "value": vaerdi, "value_sha256": bim._sha(vaerdi),
                           "persona_key": f"p-{x['person_id']}", "persona_id": persona_id(x["person_id"]), "person_id": x["person_id"], "hovedposter": 1})
        d = {"schema_version": "tillaeg-forslag-v1",
             "import": {"id": IMPORT, "import_key": "proeve-l2", "status": "forberedt", "koersel": 1, "source_id": 7, "overgange": 0, "ark_sha256": None,
                        "praedikater": sorted(self.praedikater), "profiler": [{"profile_id": "a", "profile_sha256": "a" * 64}]},
             "regler": {p: {"regel": p.replace(".", "-") + "-v1", "dato": p in ("person.birth", "person.death"), "faktatype": t, "flere": flere,
                            **({"tekst_dato": True} if t in ("floruit", "dåb", "begravelse") else {})} for p, (t, flere) in TYPER.items()},
             "grunde": ["afvist", "om_en_anden", "person_findes_i_forvejen"],
             "personaer": [{"persona_key": f"p-{i}", "persona_id": persona_id(i), "person_id": i} for i in range(1, 6)],
             "forslag": sorted(ud, key=lambda x: x["noegle"]), "bindinger": [], "synlige": {"personer": [], "par": [], "familier": [], "kredse": []}}
        self.ret_forslag(d)
        return d

    def laeg(self, tmp_path: Path) -> list:
        g, m = tmp_path / "godkendt", tmp_path / "mappe"
        for d in (g, m):
            d.mkdir(mode=0o700, exist_ok=True)

        def laeg_fil(mappe, navn, indhold):
            sti = mappe / navn
            sti.write_bytes(indhold if isinstance(indhold, bytes) else json.dumps(indhold, ensure_ascii=False, indent=1, sort_keys=True).encode())
            return hashlib.sha256(sti.read_bytes()).hexdigest()

        u_sha = laeg_fil(g, "udtraek.json", self.u)
        laeg_fil(m, "udtraek.json", self.u)
        plan = copy.deepcopy(self.plan)
        plan["grundlag"] = {"import_key": "proeve-l1a", "udtraek_sha256": u_sha, "udsnit_sha256": laeg_fil(g, "udsnit.json", self.udsnit)}
        plan_sha = laeg_fil(g, "plan.json", plan)
        laeg_fil(m, "plan.json", plan)
        ark_sha = laeg_fil(g, "ark.html", b"<html>opdigtet ark</html>")
        laeg_fil(g, "godkendelse.json", {"ark_sha256": ark_sha, "plan_sha256": plan_sha, "grundlag": plan["grundlag"], "svar": self.svar})
        binding = {"format": fb.FORMAT, "leverance": "L2", "import_key": "proeve-l1a", "ark_sha256": ark_sha, "godkendt_plan_sha256": plan_sha, "plan_sha256": plan_sha,
                   "udtraek_sha256": u_sha, "p_maal": fb.find_maal(self.u, plan, "L2"), "tilstand": {"samlet": "b" * 64, "dele": {"person": "d" * 64}}}
        self.ret_binding(binding)
        laeg_fil(m, "binding-L2.json", binding)
        laeg_fil(m, "forslag.json", self.forslag())
        if self.afgoerelser is not None:
            titler, datoer = copy.deepcopy(self.afgoerelser)
            a = {"format": "faktatillaeg-afgoerelser-v1", "ark_sha256": ark_sha, "godkendt_plan_sha256": plan_sha, "besluttet_af": "den opdigtede prøvedommer",
                 "grund": "opdigtet grund", "titler": titler, "datoer": datoer}
            self.ret_afgoerelser(a)
            laeg_fil(m, "afgoerelser.json", a)
        return ["--godkendt", str(g), "--mappe", str(m)]


@pytest.fixture
def sag():
    return Sag()


def koer(sag, tmp_path, capsys, *mere):
    exitkode = fa.main([*sag.laeg(tmp_path), *mere])
    ud = capsys.readouterr()
    assert not [w for w in HEMMELIGE if w in ud.out + ud.err], "bogens ord på skærmen"
    return exitkode, json.loads(ud.out) if ud.out else None, ud.err.strip()


def arket(tmp_path) -> dict:
    return json.loads((tmp_path / "mappe" / "ark.json").read_bytes())


def kortene(tmp_path) -> list:
    return json.loads((tmp_path / "mappe" / "kort.json").read_bytes())


def stopper(sag, tmp_path, capsys, kode, *mere):
    exitkode, rapport, fejl = koer(sag, tmp_path, capsys, *mere)
    assert (exitkode, fejl) == (2, kode)
    sti = tmp_path / "mappe" / "ark.json"
    assert not sti.exists() or sti.read_text(encoding="utf-8") == fb.IKKE_FAERDIG
    return rapport


# ---------------------------------------------------------------- arket


def test_hver_skriv_raekke_bliver_ét_element_og_resten_en_disposition(sag, tmp_path, capsys):
    exitkode, rapport, fejl = koer(sag, tmp_path, capsys)
    assert (exitkode, fejl) == (0, "")
    assert rapport["antal"] == {"begravelse": 1, "dekoration": 1, "dåb": 1, "floruit": 1, "tilnavn": 1, "titel": 1, "vielse": 1} and rapport["i_alt"] == 7
    assert rapport["dispositioner"] == {"om_en_anden": 1} and rapport["kort"] == {} and rapport["steder"] == 1
    assert rapport["datoer"] == {"datolaesning-sammenhaeng-v1": 1, "datolaesning-v1": 3}
    a = arket(tmp_path)
    assert [x["noegle"] for x in a["fakta"]] == N[:6] and [x["noegle"] for x in a["vielser"]] == [N[6]]
    assert a["dispositioner"] == [{"noegle": f"{N[7]}#{bim._sha('nævnes 1500')}", "praedikat": "person.floruit", "grund": "om_en_anden"}]
    assert not any(x["maa_aendre_visning"] for x in a["fakta"]) and all(x["udfald"] == "nyt" and x["fact_id"] is None for x in a["fakta"])
    assert {x["noegle"]: x.get("sted_id") for x in a["fakta"] if "sted_id" in x} == {N[3]: 70}
    daab, begravelse, floruit = (a["fakta"][i]["dato"] for i in (3, 4, 5))
    assert daab == {"date_min": "1601-05-03", "date_max": "1601-05-03", "date_qualifier": None, "date_certainty": None}
    assert begravelse["date_min"] == "1670-06-25" and (floruit["date_min"], floruit["date_max"]) == ("1401-01-01", "1417-12-31")
    assert a["vielser"][0] == {"noegle": N[6], "family_id": 30, "sted_id": None, "bevis": {"art": "persona", "persona_id": persona_id(4)},
                               "dato": {"char_from": 3, "char_to": 14, "date_min": "1625-05-04", "date_max": "1625-05-04", "date_qualifier": None, "date_certainty": None}}
    assert a["personer"] == [{"persona_key": f"p-{i}", "person_id": i} for i in (1, 2, 3)]
    assert a["maal"] == {"personer": [1, 2, 3, 4], "familier": [30], "godser": [], "organisationer": [], "steder": [70], "fortolkninger": N[:7]}
    assert (a["import_id"], a["import_key"], a["vielser_i_kilden"]) == (IMPORT, "proeve-l2", 1)
    assert stat.S_IMODE((tmp_path / "mappe" / "ark.json").stat().st_mode) == 0o600


def test_pakken_binder_baade_det_godkendte_ark_og_det_kernen_laeser(sag, tmp_path, capsys):
    assert koer(sag, tmp_path, capsys)[0] == 0
    ark = (tmp_path / "mappe" / "ark.json").read_bytes()
    manifester, pakke = tp.byg(ark, sag.forslag())
    g = manifester[0]["operations"][0]
    assert g["ark_sha256"] == pakke["ark_sha256"] == hashlib.sha256(ark).hexdigest()
    assert g["afgoerelse_sha256"] == hashlib.sha256((tmp_path / "godkendt" / "ark.html").read_bytes()).hexdigest()
    # Én byte mere i arket til kernen er et andet ark.
    assert tp.byg(ark + b" ", json.loads((tmp_path / "mappe" / "forslag.json").read_text()))[1]["ark_sha256"] != pakke["ark_sha256"]


def test_samme_bytes_ved_to_koersler_og_i_enhver_raekkefoelge(sag, tmp_path, capsys):
    assert koer(sag, tmp_path, capsys)[0] == 0
    foer = (tmp_path / "mappe" / "ark.json").read_bytes()
    random.Random(7).shuffle(sag.u["forslag"])
    sag.ret_forslag = lambda d: random.Random(8).shuffle(d["forslag"])
    assert koer(sag, tmp_path, capsys)[0] == 0
    efter = json.loads((tmp_path / "mappe" / "ark.json").read_bytes())
    # Udtrækkets rækkefølge står i udtrækkets sum, ikke i arket; resten skal være ens.
    assert efter == json.loads(foer)


def test_en_vielse_med_grundlagets_binding_tager_den_anden_parts_persona_med(sag, tmp_path, capsys):
    parter = [{"persona_id": persona_id(i), "persona_key": f"p-{i}", "person_id": i} for i in (3, 4)]
    sag.ret_forslag = lambda d: d["bindinger"].append({"promotion_id": N[19], "family_id": 30, "parter": parter})
    assert koer(sag, tmp_path, capsys)[0] == 0
    a = arket(tmp_path)
    assert a["vielser"][0]["bevis"] == {"art": "familiebinding", "promotion_id": N[19], "persona_id": persona_id(4)}
    assert {"persona_key": "p-4", "person_id": 4} in a["personer"]


def test_en_bekraeftelse_bliver_en_paastand_paa_faktummet(sag, tmp_path, capsys):
    sag.u["fakta"].append(faktum(51, "tilnavn", "den Lange", subjekt=("person", 1)))
    sag.raekke(N[1]).update(kode="BEKRAEFTER", findes=51)
    assert koer(sag, tmp_path, capsys)[0] == 0
    x = arket(tmp_path)["fakta"][1]
    assert (x["udfald"], x["fact_id"]) == ("paastand", 51)


# ---------------------------------------------------------------- stopreglerne


@pytest.mark.parametrize("fil", ["ark.html", "plan.json", "udsnit.json"])
def test_en_aendret_godkendt_fil_stopper(sag, tmp_path, capsys, fil):
    arg = sag.laeg(tmp_path)
    sti = tmp_path / "godkendt" / fil
    sti.write_bytes(sti.read_bytes() + b" ")
    assert fa.main(arg) == 2 and capsys.readouterr().err.strip() == "FAKTATILLAEG_ARK_GODKENDELSE"


def test_en_godkendelse_med_rettelser_stopper(sag, tmp_path, capsys):
    sag.svar = "rettes"
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_GODKENDELSE")


@pytest.mark.parametrize("felt, vaerdi", [("plan_sha256", "0" * 64), ("udtraek_sha256", "0" * 64), ("ark_sha256", "0" * 64), ("godkendt_plan_sha256", "0" * 64),
                                          ("leverance", "L3"), ("format", "andet"), ("import_key", "andet"), ("p_maal", {})])
def test_en_binding_der_ikke_passer_stopper(sag, tmp_path, capsys, felt, vaerdi):
    sag.ret_binding = lambda b: b.update({felt: vaerdi})
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_BINDING")


@pytest.mark.parametrize("felt, vaerdi", [("value", "noget andet"), ("version", 2), ("praedikat", "person.byname"), ("person_id", 4), ("value_sha256", "0" * 64)])
def test_uenighed_mellem_planen_og_kopien_stopper(sag, tmp_path, capsys, felt, vaerdi):
    sag.ret_forslag = lambda d: d["forslag"][0].update({felt: vaerdi})
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KOPI_UENIG")


@pytest.mark.parametrize("ret", [
    lambda s: s.raekke(N[3]).update(sted_id=99),
    lambda s: s.raekke(N[1]).update(kode="BEKRAEFTER", findes=999),
    lambda s: s.u["familier"].__setitem__(0, familie(30, partner(3, "Ib Opdigtsen"))),
])
def test_det_planen_peger_paa_skal_findes_i_udtraekket(sag, tmp_path, capsys, ret):
    ret(sag)
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KOPI_UENIG")


def test_et_leveaar_nr_to_stopper_allerede_i_planens_eget_vaern(sag, tmp_path, capsys):
    sag.u["fakta"].append(faktum(52, "floruit", "nævnes 1300", subjekt=("person", 3)))
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_VAERN")


def test_en_raekke_der_skal_skrives_men_ikke_er_blandt_forslagene_faar_antallet_til_ikke_at_gaa_op(sag, tmp_path, capsys):
    sag.ret_forslag = lambda d: d["forslag"].pop(1)
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_ANTAL")


def test_et_forslag_uden_grund_i_planen_stopper(sag, tmp_path, capsys):
    """Fx en fødsel, importen selv har skrevet: planen har ingen række til den, og programmet finder ikke på en grund."""
    sag.u["forslag"].append(f(N[8], "person.title", "zimbelmarkis", person_id=1, har_binding=True))
    sag.plan["uden_for_planen"] = {**sag.plan["uden_for_planen"], "person.title": 1}
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_UDEN_GRUND:1")


def test_en_grund_serveren_ikke_kender_stopper(sag, tmp_path, capsys):
    sag.ret_forslag = lambda d: d["grunde"].remove("om_en_anden")
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_UDEN_GRUND:1")


def test_et_aabent_kort_i_planen_stopper(sag, tmp_path, capsys):
    sag.raekke(N[1]).update(udfald="kort", kode="AABENT_UDSNIT")
    sag.ret_binding = lambda b: None
    exitkode = fa.main([*sag_uden_binding(sag, tmp_path), "--uden-kopi"])
    assert exitkode == 2 and capsys.readouterr().err.strip() == "FAKTATILLAEG_ARK_AABNE_KORT"


def sag_uden_binding(sag, tmp_path) -> list:
    """Filerne, når planen ikke kan bindes (et åbent kort)."""
    gammel = fb.find_maal
    fb.find_maal = lambda *a: {}
    try:
        return sag.laeg(tmp_path)
    finally:
        fb.find_maal = gammel


def test_en_skriv_raekke_med_koden_om_en_anden_stopper(sag, tmp_path, capsys):
    sag.raekke(N[5])["kode"] = "om_en_anden"
    exitkode, _, fejl = koer(sag, tmp_path, capsys)
    assert exitkode == 2 and fejl.startswith("FAKTATILLAEG_"), fejl
    assert not (tmp_path / "mappe" / "ark.json").exists()


@pytest.mark.parametrize("svar", [{"grund": "om_en_anden"}, {"dele": [{"grund": "om_en_anden"}]}])
def test_en_tekst_maerket_som_en_andens_skrives_aldrig(sag, tmp_path, capsys, svar):
    sag.udsnit = {N[5]: svar}
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_OM_EN_ANDEN:1")


def test_en_ukendt_kode_paa_en_skriv_raekke_stopper(sag, tmp_path, capsys):
    sag.raekke(N[0]).update(kode="NYT_GODS")
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_UKENDT_SLAGS")


def test_en_vielse_uden_bevis_for_den_anden_part_stopper(sag, tmp_path, capsys):
    sag.ret_forslag = lambda d: d["personaer"].pop(3)
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_BEVIS")


@pytest.mark.parametrize("ret", [lambda s: s.raekke(N[0]).update(sted_id=70), lambda s: s.raekke(N[5]).update(delresultater=[dict(s.raekke(N[5]))])])
def test_en_raekke_programmet_ikke_kan_udtrykke_stopper(sag, tmp_path, capsys, ret):
    ret(sag)
    sag.ret_binding = lambda b: None
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_UKENDT_SLAGS")


def test_en_forslagsfil_der_ikke_er_json_stopper_uden_at_vise_den(sag, tmp_path, capsys):
    arg = sag.laeg(tmp_path)
    (tmp_path / "mappe" / "forslag.json").write_text("Kvasten {", encoding="utf-8")
    assert fa.main(arg) == 2 and capsys.readouterr().err.strip() == "FAKTATILLAEG_ARK_FORSLAG"


def test_pakkens_egne_stopregler_kommer_videre_som_kode(sag, tmp_path, capsys):
    sag.nyt_forslag(8, "person.floruit", "nævnes 1431", 3)
    stopper(sag, tmp_path, capsys, "TILLAEG_FAKTUM_FINDES")


# ---------------------------------------------------------------- kort til et menneske


def test_en_titel_der_bliver_den_viste_bliver_et_kort_og_aldrig_et_ja(sag, tmp_path, capsys):
    sag.u["fakta"] = []
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert rapport["kort"] == {"titel": 1, "titel_personer": 1} and rapport["antal"]["titel"] == 1
    assert kortene(tmp_path) == [{"kort": "titel", "noegle": N[0], "person_id": 1, "ny": "zimbelridder", "vist_nu": None}]
    assert stat.S_IMODE((tmp_path / "mappe" / "kort.json").stat().st_mode) == 0o600


@pytest.mark.parametrize("gammel, konklusion, ny, kort", [
    ("justitsråd", "afklaret", "zimbelridder", False),   # den ældste bliver stående
    ("justitsråd", "afklaret", "Baron", True),           # en adelstitel går forud
    ("greve", "afklaret", "baron", False),
    ("justitsråd", "omstridt", "zimbelridder", True),    # ingen afklaret titel: den nye vises
    ("justitsråd", None, "zimbelridder", True),
])
def test_som_siden_vaelger_den_viste_titel(sag, tmp_path, capsys, gammel, konklusion, ny, kort):
    sag.u["fakta"] = [faktum(50, "titel", gammel, konklusion=konklusion, subjekt=("person", 1))]
    sag.u["forslag"][0]["tekst"] = ny
    exitkode, rapport, _ = koer(sag, tmp_path, capsys)
    assert (exitkode == 2, rapport["kort"].get("titel", 0)) == (kort, int(kort))


def test_adelstitlerne_er_skemaets():
    schema = (Path(__file__).resolve().parents[4] / "schema.sql").read_text(encoding="utf-8")
    krop = schema[schema.index("FUNCTION private.person_visnings_fakt"):]
    liste = re.search(r"IN \(('greve'.*?)\)\)?,\s*false\)", krop, re.S).group(1)
    assert set(re.findall(r"'([a-zæøå]+)'", liste)) == fa.ADEL


def noegle_orden(noegler):
    return sorted(noegler, key=lambda n: bim.deterministisk_noegle_tekst("tillaeg", {"trin": "faktum", "noegle": n}))


def test_to_nye_titler_giver_kort_paa_den_der_skrives_foerst(sag, tmp_path, capsys):
    """Manifestet sorterer efter en sum, ikke efter nøglen: her er de to rækkefølger forskellige, og kortet skal følge manifestet."""
    anden = next(i for i in range(8, 19) if noegle_orden([N[0], N[i]])[0] == N[i])
    sag.u["fakta"] = []
    sag.nyt_forslag(anden, "person.title", "zimbelmarkis", 1)
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert [k["noegle"] for k in kortene(tmp_path)] == [N[anden]]
    foer = (tmp_path / "mappe" / "kort.json").read_bytes()
    sag.u["forslag"].reverse()
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert (tmp_path / "mappe" / "kort.json").read_bytes() == foer


@pytest.mark.parametrize("pr_manifest", [2, 400])
def test_raekkefoelgen_er_manifesternes(sag, tmp_path, capsys, monkeypatch, pr_manifest):
    monkeypatch.setattr(tp, "ELEMENTER_PR_MANIFEST", pr_manifest)
    assert koer(sag, tmp_path, capsys)[0] == 0
    manifester, _ = tp.byg((tmp_path / "mappe" / "ark.json").read_bytes(), sag.forslag())
    skrevet = [o["element_id"].split(":")[2] for m in manifester for o in m["operations"] if o["element_id"].startswith("tillaeg:faktum:")]
    assert fa.raekkefoelge([x["noegle"] for x in arket(tmp_path)["fakta"]]) == skrevet


@pytest.mark.parametrize("praedikat, nr, slags, findes", [
    ("person.byname", 1, "tilnavn", "  KVASTEN "), ("person.decoration", 2, "dekoration", "Ridder af den opdigtede Stjerne"),
    ("person.title", 0, "titel", "Zimbelridder"),
])
def test_en_vaerdi_personen_eller_et_alias_har_bliver_et_kort(sag, tmp_path, capsys, praedikat, nr, slags, findes):
    sag.u["personer"][0] = person(1, gruppe=[1, 9])
    sag.u["fakta"].append(faktum(53, slags, findes, konklusion="tilbagetrukket", subjekt=("person", 9)))
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert rapport["kort"] == {"dublet": 1}
    assert kortene(tmp_path)[0]["kort"] == "dublet" and kortene(tmp_path)[0]["noegle"] == N[nr]


def test_to_ens_nye_vaerdier_i_arket_bliver_et_kort(sag, tmp_path, capsys):
    sag.u["forslag"][1]["tekst"] = "Kvasten fra Å"
    sag.nyt_forslag(8, "person.byname", "kvasten fra A\u030a ", 1)   # samme tegn, skrevet i to dele
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert rapport["kort"] == {"dublet": 2}


def test_samme_ord_hos_to_personer_eller_i_to_slags_er_ingen_dublet(sag, tmp_path, capsys):
    sag.nyt_forslag(8, "person.byname", "Kvasten", 2)
    sag.nyt_forslag(9, "person.decoration", "Kvasten", 1)
    assert koer(sag, tmp_path, capsys)[0] == 0


@pytest.mark.parametrize("tekst, kort", [
    ("Nævnes 1401 (30. juni)", False),
    ("Nævnes 1401, set 7. april, siden 12. okt.", True),   # læseren tager kun den første dag
    ("Nævnes 1401, 7. april, siden 9. s.m.", True),
    ("Nævnes 1401-1417", False),
    ("Nævnes 1401, 1417 og 1433", True),                   # læseren tager ikke alle tre år
    ("Nævnes da", True),                                   # ingen dato at læse
    ("Nævnes 1401, 3.-5. april", True),                    # den første dag i et spænd forstås ikke
    ("Nævnes 1401, 4. Aprilis", True),                     # en måned, reglen ikke kender
    ("Nævnes 1401, 4/11", True),
    ("Nævnes 1401-17", True),                              # et forkortet årstal
])
def test_en_dato_der_ikke_daekker_hele_teksten_bliver_et_kort(sag, tmp_path, capsys, tekst, kort):
    sag.u["forslag"][5]["tekst"] = tekst
    exitkode, rapport, _ = koer(sag, tmp_path, capsys)
    assert (exitkode == 2, rapport["kort"].get("dato", 0)) == (kort, int(kort))


@pytest.mark.parametrize("raekke", [{"laest": {"periode": "1401, set 7. april, siden 12. okt."}},
                                    {"dele": {"dato": [7, 40]}}])
def test_ogsaa_en_laest_vaerdi_og_et_udsnit_skal_daekkes_af_graenserne(sag, tmp_path, capsys, raekke):
    sag.u["forslag"][5]["tekst"] = "Nævnes 1401, set 7. april, siden 12. okt."
    sag.raekke(N[5]).update(raekke)
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert rapport["kort"] == {"dato": 1}


def test_en_vielsesdato_der_ikke_kun_er_en_dato_bliver_et_kort(sag, tmp_path, capsys):
    sag.raekke(N[6])["dele"] = {"dato": [0, len(VIELSE_TEKST)]}
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert rapport["kort"] == {"dato": 1}


# ---------------------------------------------------------------- de læste datoer


def datoerne(tmp_path) -> list:
    sti = tmp_path / "mappe" / "datoer.json"
    assert stat.S_IMODE(sti.stat().st_mode) == 0o600
    linjer = sti.read_text(encoding="utf-8").splitlines()
    raekker = json.loads("\n".join(linjer))
    assert len(linjer) == len(raekker) + 2, "én linje pr. oplysning"
    return raekker


@pytest.mark.parametrize("mere", [(), ("--uden-kopi",)])
def test_de_laeste_datoer_skrives_i_en_privat_fil(sag, tmp_path, capsys, mere):
    exitkode, rapport, fejl = koer(sag, tmp_path, capsys, *mere)
    assert (exitkode, fejl, rapport["vielser_uden_dato"]) == (0, "", 0)
    d = {x["noegle"]: x for x in datoerne(tmp_path)}
    assert sorted(d) == N[3:7]
    assert d[N[3]] == {"noegle": N[3], "slags": "dåb", "tekst": "døbt 3. maj 1601 i Prøvelund", "laest_tekst": "3. maj 1601", "date_min": "1601-05-03",
                       "date_max": "1601-05-03", "kvalifikator": None, "sikkerhed": None, "regel": "datolaesning-v1"}
    assert (d[N[4]]["laest_tekst"], d[N[4]]["date_min"], d[N[4]]["regel"]) == ("25. juni 1670", "1670-06-25", "datolaesning-sammenhaeng-v1")
    assert (d[N[5]]["laest_tekst"], d[N[5]]["date_min"], d[N[5]]["date_max"]) == ("Nævnes 1401-1417", "1401-01-01", "1417-12-31")
    assert (d[N[6]]["slags"], d[N[6]]["tekst"], d[N[6]]["laest_tekst"], d[N[6]]["date_max"]) == ("vielse", VIELSE_TEKST, VIELSE_TEKST[3:14], "1625-05-04")


def test_en_vielse_uden_dato_taelles_og_staar_ikke_i_filen(sag, tmp_path, capsys):
    sag.raekke(N[6]).update(dele={}, sted_id=70)   # pakken kræver dato eller sted
    exitkode, rapport, _ = koer(sag, tmp_path, capsys)
    assert (exitkode, rapport["vielser_uden_dato"]) == (0, 1) and N[6] not in [x["noegle"] for x in datoerne(tmp_path)]


def test_en_gammel_datofil_bliver_ikke_liggende_naar_programmet_stopper(sag, tmp_path, capsys):
    assert koer(sag, tmp_path, capsys)[0] == 0
    sag.raekke(N[5])["kode"] = "BEKRAEFTER"
    assert koer(sag, tmp_path, capsys)[0] == 2
    assert (tmp_path / "mappe" / "datoer.json").read_text(encoding="utf-8") == fb.IKKE_FAERDIG


@pytest.mark.parametrize("tekst", [
    "Nævnes i juli 1401",                                  # måned uden dag
    "Nævnes 1401 og i sept. måned",
    "Nævnes i 1400'erne",                                  # århundrede
    "Nævnes i 1400-tallet",
    "Nævnes i det femtende århundrede, 1401",
    "Nævnes mikkelsdag 1401",                              # mærkedage
    "Nævnes 1401 ved kyndelmisse",
    "Nævnes Olsdag 1401",
    "Nævnes 1401 i julen",
    "Nævnes 1401, faldet i krig",                          # en anden hændelse
    "Nævnes efter faderens død 1401",
    "Nævnes 1401 som gift",
    "g. m. ham 1401",
    "født 1401",
    "døbt 1401",
    "begr. 1401",
    "† 1401",
])
def test_en_usikker_dato_bliver_et_kort(sag, tmp_path, capsys, tekst):
    sag.u["forslag"][5]["tekst"] = tekst
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert rapport["kort"] == {"dato": 1}
    # Siger laest datoen, er der intet at spørge om.
    sag.raekke(N[5])["laest"] = {"dato": "1401"} if "1400" not in tekst else {"periode": "1400-1499"}
    assert koer(sag, tmp_path, capsys)[0] == 0


def saet_dato(sag, i, tekst, laest=None, dele=None):
    sag.u["forslag"][i]["tekst"] = tekst
    sag.raekke(N[i]).update(laest={} if laest is None else {"dato": laest}, dele=dele or {})


def sammenhaengen(tmp_path) -> list:
    sti = tmp_path / "mappe" / "datoer-sammenhaeng.json"
    assert stat.S_IMODE(sti.stat().st_mode) == 0o600
    return json.loads(sti.read_bytes())


@pytest.mark.parametrize("i, tekst, laest", [
    (3, "døbt 1601", "1610"),                                     # byttede cifre
    (3, "døbt 3. maj 1601 i Prøvelund", "3. maj 1610"),
    (3, "døbt 3. maj 1601", "5. juni 1601"),                      # en anden dag
    (5, "Nævnes 1701-05", "1701-1715"),
    (5, "Nævnes 1701, 10. maj", "1710"),                          # en dag er ikke et forkortet årstal
    (5, "Nævnes i 1400'erne", "1500-1599"),
])
def test_en_laest_vaerdi_ordene_modsiger_bliver_et_kort(sag, tmp_path, capsys, i, tekst, laest):
    saet_dato(sag, i, tekst, laest)
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert rapport["kort"] == {"dato": 1} and [k["noegle"] for k in kortene(tmp_path)] == [N[i]]
    assert N[i] not in [x["noegle"] for x in sammenhaengen(tmp_path)]


@pytest.mark.parametrize("i, tekst, laest", [
    (3, "døbt 3. maj 1601 i Prøvelund", "3. maj 1601"),
    (5, "Nævnes 1701-05", "1701-1705"),                           # forkortede årstal
    (5, "Nævnes 1701–5.", "1701-1705"),
    (5, "Nævnes 1701/02", "1701-1702"),
    (5, "Nævnes i 1400'erne", "1400-1499"),
    (5, "Nævnes i 1630erne", "1630-1639"),
    (5, "Nævnes 1401-1417 og i julen", "1401"),                   # en del af ordenes egne årstal
])
def test_en_laest_vaerdi_der_staar_i_ordene_giver_hverken_kort_eller_linje(sag, tmp_path, capsys, i, tekst, laest):
    saet_dato(sag, i, tekst, laest)
    exitkode, rapport, _ = koer(sag, tmp_path, capsys)
    assert (exitkode, rapport["kort"]) == (0, {}) and N[i] not in [x["noegle"] for x in sammenhaengen(tmp_path)]


@pytest.mark.parametrize("i, tekst, laest", [
    (4, "begr. 25. s.m.", "25. juni 1670"),                       # datolaesning-sammenhaeng-v1: året og måneden står før i posten
    (3, "døbt 4. juni s. å.", "4. juni 1601"),
    (3, "døbt samme dag", "4. juni 1601"),
    (5, "Nævnes året efter", "1402"),
    (5, "Nævnes 1401 og s.å. i Prøvelund, igen året efter", "1401-1402"),
    (3, "døbt St. Hansdag 1601", "24. juni 1601"),                # dagen er regnet ud
    (5, "Nævnes 1401, 03 og 05", "1401-1405"),                    # løse tal kan være år, men er det ikke sikkert
    (5, "Nævnes 1401, 4/11", "4. nov. 1401"),
])
def test_en_dato_laest_af_sammenhaengen_staar_paa_sin_egen_liste(sag, tmp_path, capsys, i, tekst, laest):
    saet_dato(sag, i, tekst, laest)
    sag.raekke(N[i])["afgjort"] = "opdigtet grund"
    exitkode, rapport, _ = koer(sag, tmp_path, capsys)
    liste = {x["noegle"]: x for x in sammenhaengen(tmp_path)}
    assert (exitkode, rapport["kort"], rapport["laest_af_sammenhaengen"]) == (0, {}, len(liste)) and len(liste) == (1 if i == 4 else 2)
    assert (liste[N[i]]["tekst"], liste[N[i]]["laest_tekst"], liste[N[i]]["hvorfor"]) == (tekst, laest, "opdigtet grund")
    assert set(liste) <= {x["noegle"] for x in datoerne(tmp_path)}


def test_listen_skrives_ogsaa_uden_en_kopi_og_bliver_ikke_liggende(sag, tmp_path, capsys):
    assert koer(sag, tmp_path, capsys, "--uden-kopi")[1]["laest_af_sammenhaengen"] == 1 and [x["noegle"] for x in sammenhaengen(tmp_path)] == [N[4]]
    sag.raekke(N[5])["kode"] = "BEKRAEFTER"
    assert koer(sag, tmp_path, capsys)[0] == 2
    assert (tmp_path / "mappe" / "datoer-sammenhaeng.json").read_text(encoding="utf-8") == fb.IKKE_FAERDIG


@pytest.mark.parametrize("i, tekst, laest, dele", [
    (5, "Nævnes ikke efter 1402", None, None),
    (5, "Nævnes ikke før 1402", None, None),
    (5, "Nævnes aldrig 1402", None, None),
    (5, "Nævnes ej efter 1402", None, None),
    (5, "Efter 1402 nævnes han ikke", None, None),                # også bagefter
    (5, "Nævnes ikke efter 1402", "1402", None),                  # en læst værdi ophæver den ikke
    (5, "Nævnes ikke efter 1402", "efter 1402", None),
    (4, "begr. ikke før 25. s.m.", "25. juni 1670", None),
    (3, "døbt ikke før 1601 i Prøvelund", None, {"dato": [11, 19]}),   # nægtelsen står uden for udsnittet
])
def test_en_naegtelse_ved_datoen_bliver_et_kort(sag, tmp_path, capsys, i, tekst, laest, dele):
    saet_dato(sag, i, tekst, laest, dele)
    assert stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")["kort"] == {"dato": 1}


def test_en_naegtelse_efter_en_laest_dato_giver_intet_kort(sag, tmp_path, capsys):
    saet_dato(sag, 4, "begr. 25. s.m., ikke i Prøvelund", "25. juni 1670")
    assert koer(sag, tmp_path, capsys)[1]["kort"] == {}


def test_en_naegtelse_foran_en_vielses_udsnit_bliver_et_kort(sag, tmp_path, capsys):
    tekst = "g. ikke før 1625 i Prøvelund"
    sag.u["forslag"][6]["tekst"] = tekst
    sag.raekke(N[6])["dele"] = {"dato": [8, 16]}
    assert stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")["kort"] == {"dato": 1}
    sag.u["forslag"][6]["tekst"] = "ikke gift igen, g. 1625 i Prøvelund"   # nægtelsen hører til et andet led
    sag.raekke(N[6])["dele"] = {"dato": [19, 23]}
    assert koer(sag, tmp_path, capsys)[0] == 0


@pytest.mark.parametrize("i, tekst, dele, kort", [
    (4, "begr. 1601 i Prøvelund Kirke, opført 1590", None, True),
    (4, "begr. 1590 i Prøvelund Kirke, nedrevet 1601", None, True),
    (4, "begr. i Prøvelund Kirke, opført 1590", None, True),       # årstallet er kirkens
    (3, "døbt 1601 (1590)", None, True),                          # to år i forkert orden er intet spænd
    (5, "Nævnes 1401 i Prøvelund og 1417 i Pilelund", None, True),
    (4, "begr. 1601 i Prøvelund, købt 1590", None, True),
    (4, "begr. 1601 i Prøvelund, købt 1590", {"dato": [6, 10]}, True),   # udsnittet er programmets eget valg mellem to årstal
    (4, "begr. 1601 i Prøvelund, købt 1601", {"dato": [6, 10]}, False),
    (5, "Nævnes 1401 og 1417", None, False),
    (5, "Nævnes mellem 1401 og 1417", None, False),
    (5, "Nævnes fra 3. maj 1401 til 5. juni 1417", None, False),
    (4, "begr. 1601 eller 1602", None, False),
    (5, "Nævnes 1401 (30. juni)", None, False),
])
def test_to_aarstal_uden_et_bindeord_imellem_bliver_et_kort(sag, tmp_path, capsys, i, tekst, dele, kort):
    saet_dato(sag, i, tekst, None, dele)
    exitkode, rapport, _ = koer(sag, tmp_path, capsys)
    assert (exitkode == 2, rapport["kort"].get("dato", 0)) == (kort, int(kort))


@pytest.mark.parametrize("i, tekst, laest, kort", [
    (4, "begr. 1601 i Prøvelund Kirke, opført 1590", "1590", True),   # kirkens år
    (4, "begr. 1601 i Prøvelund Kirke, opført 1590", "1601", True),   # det rigtige, men ingen har set det
    (5, "Nævnes 1401 i Prøvelund og 1417 i Pilelund", "1401", True),
    (5, "Nævnes 1401 i Prøvelund og 1417 i Pilelund", "1401-1417", False),   # dækker begge
    (3, "døbt samme sted 1601", "1610", True),                    # »samme sted« peger ikke på en dato
])
def test_en_laest_vaerdi_der_vaelger_mellem_to_aarstal_bliver_et_kort(sag, tmp_path, capsys, i, tekst, laest, kort):
    saet_dato(sag, i, tekst, laest)
    exitkode, rapport, _ = koer(sag, tmp_path, capsys)
    assert (exitkode == 2, rapport["kort"].get("dato", 0)) == (kort, int(kort))


@pytest.mark.parametrize("i, tekst, laest, fra, til, art, kode", [
    (5, "Nævnes ikke efter 1402", "1402", None, "1402-12-31", "before", None),
    (4, "begr. ikke før 25. s.m.", "25. juni 1670", "1670-06-25", None, "after", None),
    (4, "begr. ikke før 25. s.m.", "25. juni 1670", "1670-06-24", None, "after", "FAKTATILLAEG_ARK_AFGOERELSE_DAEKKER"),   # en anden dag end bogens
    (3, "døbt ikke før 4. juni s.å.", "4. juni 1601", "1601-06-04", None, "after", None),
    (3, "døbt ikke før 4. juni s.å.", "4. juni 1601", "1601-07-04", None, "after", "FAKTATILLAEG_ARK_AFGOERELSE_DAEKKER"),   # en anden måned
])
def test_et_kort_med_en_naegtelse_kan_besvares(sag, tmp_path, capsys, i, tekst, laest, fra, til, art, kode):
    saet_dato(sag, i, tekst, laest)
    slags = {3: "dåb", 4: "begravelse", 5: "floruit"}[i]
    sag.afgoerelser = ([], [{"noegle": N[i], "person_id": {3: 2, 4: 2, 5: 3}[i], "slags": slags, "tekst": tekst,
                             "svar": {"date_min": fra, "date_max": til, "date_qualifier": art, "date_certainty": None}}])
    if kode:
        stopper(sag, tmp_path, capsys, kode)
    else:
        assert koer(sag, tmp_path, capsys)[0] == 0 and arket(tmp_path)["fakta"][i]["dato"]["date_qualifier"] == art


@pytest.mark.parametrize("fra, til, kode", [
    ("1601-01-01", "1601-12-31", None),                           # det ene årstal er kirkens
    ("1601-05-03", "1601-05-03", None),
    ("1590-01-01", "1601-12-31", None),
    ("1595-01-01", "1601-12-31", "FAKTATILLAEG_ARK_AFGOERELSE_DAEKKER"),   # 1595 står ikke i ordene
    ("1602-01-01", "1602-12-31", "FAKTATILLAEG_ARK_AFGOERELSE_DAEKKER"),
    ("1601-05-04", "1601-05-04", "FAKTATILLAEG_ARK_AFGOERELSE_DAEKKER"),   # dagen hører til det valgte år
])
def test_et_kort_med_et_fremmed_aarstal_besvares_med_det_rigtige(sag, tmp_path, capsys, fra, til, kode):
    tekst = "begr. 1601 i Prøvelund Kirke, opført 1590" if fra[5:] != "05-04" else "begr. 3. maj 1601 i Prøvelund Kirke, opført 1590"
    if fra == "1601-05-03":
        tekst = "begr. 3. maj 1601 i Prøvelund Kirke, opført 4. juni 1590"   # kirkens egen dag prøves ikke
    saet_dato(sag, 4, tekst)
    sag.afgoerelser = ([], [{"noegle": N[4], "person_id": 2, "slags": "begravelse", "tekst": tekst,
                             "svar": {"date_min": fra, "date_max": til, "date_qualifier": None, "date_certainty": None}}])
    if kode:
        stopper(sag, tmp_path, capsys, kode)
    else:
        assert koer(sag, tmp_path, capsys)[0] == 0 and arket(tmp_path)["fakta"][4]["dato"]["date_min"] == fra


@pytest.mark.parametrize("i, tekst", [
    (3, "døbt 3. maj 1601 i Sct. Peders Kirke"), (3, "hjemmedøbt 3. maj 1601"), (4, "begravet 3. maj 1601"), (4, "bisat 1601"),
    (5, "Nævnes fredag 3. maj 1601"), (5, "Nævnes 1401 som foged i Julianehåb"), (5, "Nævnes 1401 med en dødvande"),
])
def test_egne_ord_og_fulde_datoer_giver_intet_kort(sag, tmp_path, capsys, i, tekst):
    sag.u["forslag"][i]["tekst"] = tekst
    sag.raekke(N[i])["laest"] = {}
    sag.raekke(N[i])["dele"] = {}
    exitkode, rapport, _ = koer(sag, tmp_path, capsys)
    assert (exitkode, rapport["kort"]) == (0, {})


@pytest.mark.parametrize("udsnit", ["juli 1625", "skilt 1625"])
def test_en_upraecis_eller_fremmed_vielsesdato_bliver_et_kort(sag, tmp_path, capsys, udsnit):
    tekst = f"g. {udsnit} i Prøvelund"
    sag.u["forslag"][6]["tekst"] = tekst
    sag.raekke(N[6])["dele"] = {"dato": [3, 3 + len(udsnit)]}
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert rapport["kort"] == {"dato": 1}


def test_et_gammelt_ark_bliver_ikke_liggende_naar_programmet_stopper(sag, tmp_path, capsys):
    assert koer(sag, tmp_path, capsys)[0] == 0
    sag.u["fakta"] = []
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT")
    assert (tmp_path / "mappe" / "ark.json").read_text(encoding="utf-8") == fb.IKKE_FAERDIG


# ---------------------------------------------------------------- svarene på kortene


DATOTEKST = "Nævnes 1401, set 7. april og s.å. [12. okt.]"


def titelsvar(**ret) -> dict:
    return {"noegle": N[0], "person_id": 1, "ny": "zimbelridder", "vist_nu": None, "svar": "vis", **ret}


def datosvar(ret=None, **svar) -> dict:
    return {"noegle": N[5], "person_id": 3, "slags": "floruit", "tekst": DATOTEKST,
            "svar": {"date_min": "1401-04-07", "date_max": "1401-10-12", "date_qualifier": None, "date_certainty": None, **svar}, **(ret or {})}


def to_kort(sag) -> Sag:
    """Et titelkort (N[0]) og et datokort (N[5])."""
    sag.u["fakta"] = []
    sag.u["forslag"][5]["tekst"] = DATOTEKST
    return sag


def test_besvarede_kort_giver_et_ark_med_ja_kun_paa_titlen_og_de_svarede_graenser(sag, tmp_path, capsys):
    to_kort(sag).afgoerelser = ([titelsvar()], [datosvar()])
    exitkode, rapport, fejl = koer(sag, tmp_path, capsys)
    assert (exitkode, fejl) == (0, "")
    assert rapport["kort"] == {} and rapport["besvaret"] == {"titel": 1, "dato": 1} and "den opdigtede prøvedommer" not in json.dumps(rapport, ensure_ascii=False)
    (svaret,) = [x for x in datoerne(tmp_path) if x["noegle"] == N[5]]
    assert (svaret["laest_tekst"], svaret["date_min"], svaret["regel"]) == (DATOTEKST, "1401-04-07", "datolaesning-sammenhaeng-v1")
    assert rapport["datoer"] == {"datolaesning-sammenhaeng-v1": 2, "datolaesning-v1": 2} and rapport["i_alt"] == 7
    a = arket(tmp_path)
    assert {x["noegle"]: x["maa_aendre_visning"] for x in a["fakta"]} == {n: n == N[0] for n in N[:6]}
    assert a["fakta"][5]["dato"] == datosvar()["svar"]
    fil = (tmp_path / "mappe" / "afgoerelser.json").read_bytes()
    assert a["afgoerelser_sha256"] == hashlib.sha256(fil).hexdigest()
    manifester, pakke = tp.byg((tmp_path / "mappe" / "ark.json").read_bytes(), sag.forslag())
    assert pakke["ark_sha256"] == hashlib.sha256((tmp_path / "mappe" / "ark.json").read_bytes()).hexdigest()
    assert "afgoerelser_sha256" not in manifester[0]["operations"][0]   # kernen ser kun arkets sum
    foer = (tmp_path / "mappe" / "ark.json").read_bytes()
    assert koer(sag, tmp_path, capsys)[0] == 0 and (tmp_path / "mappe" / "ark.json").read_bytes() == foer


def test_uden_afgoerelser_har_arket_ingen_sum_for_dem(sag, tmp_path, capsys):
    assert koer(sag, tmp_path, capsys)[0] == 0
    assert "afgoerelser_sha256" not in arket(tmp_path)


def test_pakken_afviser_en_sum_der_ikke_er_en_sum(sag, tmp_path, capsys):
    assert koer(sag, tmp_path, capsys)[0] == 0
    ark = arket(tmp_path) | {"afgoerelser_sha256": "nej"}
    with pytest.raises(Exception, match="TILLAEG_ARK_UGYLDIGT"):
        tp.byg(json.dumps(ark).encode(), sag.forslag())


def test_svarene_virker_ogsaa_uden_en_kopi(sag, tmp_path, capsys):
    to_kort(sag).afgoerelser = ([titelsvar()], [datosvar()])
    exitkode, rapport, fejl = koer(sag, tmp_path, capsys, "--uden-kopi")
    assert (exitkode, fejl, rapport["kort"], rapport["besvaret"]) == (0, "", {}, {"titel": 1, "dato": 1})
    assert not (tmp_path / "mappe" / "ark.json").exists()


@pytest.mark.parametrize("svar", [([titelsvar()], []), ([], [datosvar()])])
def test_et_kort_uden_svar_stopper(sag, tmp_path, capsys, svar):
    to_kort(sag).afgoerelser = svar
    rapport = stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT_UBESVARET:1")
    assert sum(rapport["besvaret"].values()) == 1 and [k["noegle"] for k in kortene(tmp_path)] == [N[5] if svar[0] else N[0]]


@pytest.mark.parametrize("ret, kode", [
    (lambda a: a.update(format="andet"), "FAKTATILLAEG_ARK_AFGOERELSE_FORM"),
    (lambda a: a.update(besluttet_af=" "), "FAKTATILLAEG_ARK_AFGOERELSE_FORM"),
    (lambda a: a.update(grund=None), "FAKTATILLAEG_ARK_AFGOERELSE_FORM"),
    (lambda a: a.update(titler={}), "FAKTATILLAEG_ARK_AFGOERELSE_FORM"),
    (lambda a: a.update(datoer=["ja"]), "FAKTATILLAEG_ARK_AFGOERELSE_FORM"),
    (lambda a: a.update(ekstra=1), "FAKTATILLAEG_ARK_AFGOERELSE_FELT"),
    (lambda a: a.pop("grund"), "FAKTATILLAEG_ARK_AFGOERELSE_FELT"),
    (lambda a: a["titler"][0].update(ekstra=1), "FAKTATILLAEG_ARK_AFGOERELSE_FELT"),
    (lambda a: a["titler"][0].pop("vist_nu"), "FAKTATILLAEG_ARK_AFGOERELSE_FELT"),
    (lambda a: a["datoer"][0].pop("tekst"), "FAKTATILLAEG_ARK_AFGOERELSE_FELT"),
    (lambda a: a.update(ark_sha256="0" * 64), "FAKTATILLAEG_ARK_AFGOERELSE_SUM"),
    (lambda a: a.update(godkendt_plan_sha256="0" * 64), "FAKTATILLAEG_ARK_AFGOERELSE_SUM"),
    (lambda a: a["titler"].append(dict(a["titler"][0])), "FAKTATILLAEG_ARK_AFGOERELSE_DOBBELT:1"),
    (lambda a: a["datoer"][0].update(noegle=N[0]), "FAKTATILLAEG_ARK_AFGOERELSE_DOBBELT:1"),
    (lambda a: a["titler"][0].update(noegle=N[1]), "FAKTATILLAEG_ARK_AFGOERELSE_UDEN_KORT:1"),
    (lambda a: a["titler"][0].update(person_id=2), "FAKTATILLAEG_ARK_AFGOERELSE_ANDET_KORT:1"),
    (lambda a: a["titler"][0].update(person_id=True), "FAKTATILLAEG_ARK_AFGOERELSE_ANDET_KORT:1"),
    (lambda a: a["titler"][0].update(ny="Zimbelridder"), "FAKTATILLAEG_ARK_AFGOERELSE_ANDET_KORT:1"),
    (lambda a: a["titler"][0].update(vist_nu="baron"), "FAKTATILLAEG_ARK_AFGOERELSE_ANDET_KORT:1"),
    (lambda a: a["datoer"][0].update(tekst=DATOTEKST + " "), "FAKTATILLAEG_ARK_AFGOERELSE_ANDET_KORT:1"),
    (lambda a: a["datoer"][0].update(slags="dåb"), "FAKTATILLAEG_ARK_AFGOERELSE_ANDET_KORT:1"),
    (lambda a: a["titler"][0].update(svar="ja"), "FAKTATILLAEG_ARK_AFGOERELSE_SVAR:1"),
    (lambda a: a["titler"][0].update(svar=True), "FAKTATILLAEG_ARK_AFGOERELSE_SVAR:1"),
])
def test_en_forkert_svarfil_stopper(sag, tmp_path, capsys, ret, kode):
    to_kort(sag).afgoerelser = ([titelsvar()], [datosvar()])
    sag.ret_afgoerelser = ret
    stopper(sag, tmp_path, capsys, kode)


def test_en_svarfil_der_ikke_er_json_stopper_uden_at_vise_den(sag, tmp_path, capsys):
    arg = sag.laeg(tmp_path)
    (tmp_path / "mappe" / "afgoerelser.json").write_text("Kvasten {", encoding="utf-8")
    assert fa.main(arg) == 2 and capsys.readouterr().err.strip() == "FAKTATILLAEG_ARK_AFGOERELSE_FORM"


@pytest.mark.parametrize("svar", [
    {"date_min": "1401-10-12", "date_max": "1401-04-07"}, {"date_min": None, "date_max": None}, {"date_min": "1401-02-30"}, {"date_min": "7. april 1401"},
    {"date_qualifier": "omkring"}, {"date_qualifier": "between", "date_min": None}, {"date_certainty": "sikker"}, {"date_regel": "datolaesning-v1"},
])
def test_et_ugyldigt_datosvar_stopper(sag, tmp_path, capsys, svar):
    to_kort(sag).afgoerelser = ([titelsvar()], [datosvar(**svar)])
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_AFGOERELSE_DATO")


@pytest.mark.parametrize("tekst, svar", [
    (DATOTEKST, {"date_max": "1401-10-11"}),                       # »og s.å. [12. okt.]« ligger uden for
    (DATOTEKST, {"date_min": "1401-04-08"}),
    (DATOTEKST, {"date_min": "1402-04-07", "date_max": "1402-10-12"}),
    ("Nævnes 1401, 7. april, siden 9. s.m.", {}),                   # en dag, reglen ikke kan forstå
    ("Nævnes 1401, 7. april og 4/11", {}),
])
def test_et_datosvar_der_ikke_daekker_teksten_stopper(sag, tmp_path, capsys, tekst, svar):
    to_kort(sag).u["forslag"][5]["tekst"] = tekst
    sag.afgoerelser = ([titelsvar()], [datosvar({"tekst": tekst}, **svar)])
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_AFGOERELSE_DAEKKER")


@pytest.mark.parametrize("date_max, daekket", [("1417-05-05", True), ("1417-05-04", False)])
def test_en_dag_lige_foer_sit_aarstal_proeves_i_det_aar(date_max, daekket):
    assert fa._daekker("Nævnes 1401, senest 5. maj. 1417", {"date_min": "1401-01-01", "date_max": date_max}) is daekket


def test_en_vielses_datokort_kan_ikke_besvares_her(sag, tmp_path, capsys):
    sag.raekke(N[6])["dele"] = {"dato": [0, len(VIELSE_TEKST)]}
    sag.afgoerelser = ([], [datosvar({"noegle": N[6], "slags": "vielse", "tekst": VIELSE_TEKST}, date_min="1625-05-04", date_max="1625-05-04")])
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_AFGOERELSE_VIELSE")


def test_en_dublet_kan_ikke_besvares(sag, tmp_path, capsys):
    sag.u["forslag"][0]["tekst"] = "Baron"
    sag.afgoerelser = ([], [])
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT_UBESVARET:1")
    sag.afgoerelser = ([titelsvar(ny="Baron", vist_nu="baron")], [])
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_AFGOERELSE_UDEN_KORT:1")


def efter_den_foerste() -> int:
    """En nøgle, manifestet skriver efter N[0]."""
    return next(i for i in range(8, 19) if noegle_orden([N[0], N[i]])[0] == N[0])


def test_to_titler_der_hver_aendrer_det_viste_skal_have_hver_sit_svar(sag, tmp_path, capsys):
    nr = efter_den_foerste()
    sag.u["fakta"] = []
    sag.nyt_forslag(nr, "person.title", "baron", 1)
    anden = {"noegle": N[nr], "person_id": 1, "ny": "baron", "vist_nu": "zimbelridder", "svar": "vis"}
    sag.afgoerelser = ([titelsvar()], [])
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_KORT_UBESVARET:1")
    sag.afgoerelser = ([titelsvar(), anden], [])
    assert koer(sag, tmp_path, capsys)[0] == 0
    assert {x["noegle"] for x in arket(tmp_path)["fakta"] if x["maa_aendre_visning"]} == {N[0], N[nr]}


def test_en_titel_uden_kort_faar_intet_ja_og_kan_ikke_besvares(sag, tmp_path, capsys):
    nr = efter_den_foerste()
    sag.u["fakta"] = []
    sag.nyt_forslag(nr, "person.title", "zimbelmarkis", 1)
    sag.afgoerelser = ([titelsvar()], [])
    assert koer(sag, tmp_path, capsys)[0] == 0
    assert [x["noegle"] for x in arket(tmp_path)["fakta"] if x["maa_aendre_visning"]] == [N[0]]
    sag.afgoerelser = ([titelsvar(), {"noegle": N[nr], "person_id": 1, "ny": "zimbelmarkis", "vist_nu": "zimbelridder", "svar": "vis"}], [])
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_AFGOERELSE_UDEN_KORT:1")


def anden_persona(d: dict, noegle: str, i: int) -> None:
    """Forslaget får personens anden persona."""
    d["personaer"].append({"persona_key": f"p-{i}b", "persona_id": persona_id(10 + i), "person_id": i})
    next(x for x in d["forslag"] if x["noegle"] == noegle).update(persona_key=f"p-{i}b", persona_id=persona_id(10 + i))


def test_en_godkendt_titels_egen_persona_staar_paa_personlisten(sag, tmp_path, capsys):
    """Serveren slår ja'et op på forslagets persona. Vielsens binding nævner person 4 ved en anden og må vige."""
    sag.nyt_forslag(8, "person.title", "zimbelmarkis", 4)
    sag.afgoerelser = ([{"noegle": N[8], "person_id": 4, "ny": "zimbelmarkis", "vist_nu": None, "svar": "vis"}], [])

    def ret(d):
        d["personaer"].append({"persona_key": "p-4b", "persona_id": persona_id(14), "person_id": 4})
        parter = [{"persona_id": persona_id(3), "persona_key": "p-3", "person_id": 3}, {"persona_id": persona_id(14), "persona_key": "p-4b", "person_id": 4}]
        d["bindinger"].append({"promotion_id": N[19], "family_id": 30, "parter": parter})

    sag.ret_forslag = ret
    assert koer(sag, tmp_path, capsys)[0] == 0
    a = arket(tmp_path)
    assert {"persona_key": "p-4", "person_id": 4} in a["personer"] and a["vielser"][0]["bevis"]["art"] == "persona"


def test_to_godkendte_titler_fra_hver_sin_persona_stopper(sag, tmp_path, capsys):
    nr = efter_den_foerste()
    sag.u["fakta"] = []
    sag.nyt_forslag(nr, "person.title", "baron", 1)
    sag.afgoerelser = ([titelsvar(), {"noegle": N[nr], "person_id": 1, "ny": "baron", "vist_nu": "zimbelridder", "svar": "vis"}], [])
    sag.ret_forslag = lambda d: anden_persona(d, N[nr], 1)
    stopper(sag, tmp_path, capsys, "FAKTATILLAEG_ARK_TITEL_PERSONA")


# ---------------------------------------------------------------- uden en kopi


def test_uden_kopi_taeller_programmet_og_melder_kort_men_skriver_intet_ark(sag, tmp_path, capsys):
    sag.u["fakta"] = []
    arg = sag.laeg(tmp_path)
    for navn in ("binding-L2.json", "forslag.json"):
        (tmp_path / "mappe" / navn).unlink()
    assert fa.main([*arg, "--uden-kopi"]) == 2
    ud = capsys.readouterr()
    rapport = json.loads(ud.out)
    assert ud.err.strip() == "FAKTATILLAEG_ARK_KORT" and rapport["i_alt"] == 7 and rapport["kort"] == {"titel": 1, "titel_personer": 1}
    assert rapport["dispositioner"] == {"om_en_anden": 1} and rapport["uden_grund"] == 0
    assert not (tmp_path / "mappe" / "ark.json").exists()


def test_uden_kopi_og_uden_kort_lykkes(sag, tmp_path, capsys):
    exitkode, rapport, fejl = koer(sag, tmp_path, capsys, "--uden-kopi")
    assert (exitkode, fejl, rapport["kort"]) == (0, "", {}) and not (tmp_path / "mappe" / "ark.json").exists()


def test_en_mappe_i_et_git_trae_afvises(sag, tmp_path, capsys):
    arg = sag.laeg(tmp_path)
    (tmp_path / ".git").mkdir()
    assert fa.main(arg) == 2 and capsys.readouterr().err.strip() == "SHEET_PATH_IN_GIT"

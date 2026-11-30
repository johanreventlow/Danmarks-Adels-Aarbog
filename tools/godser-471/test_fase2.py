"""Tests for årsregel og ejerform (#471 fase 2). Kører uden database.

Kør med `/usr/bin/python3 -m pytest tools/godser-471/test_fase2.py`.
Parenteserne er bogens egne (publicerede udgave om afdøde).
"""
from __future__ import annotations

import importlib.util
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("fase2_regler", HER / "fase2_regler.py")
r = importlib.util.module_from_spec(_spec)
sys.modules["fase2_regler"] = r
_spec.loader.exec_module(r)

SOLGT_MODPART = "solgt 1708 paa hans vegne af Broderen Cai Frederik for 11.333 Rdlr."
KOEBT_SOLGT_MODPART = (
    "købt 1641 af svigermoderen Dorothea v. Ahlefeldt, solgt 1663 til Hans Rantzau"
)

PERIODE_CASES = [
    ("1712–38", "1712–38", True),
    ("1728", "1728", True),
    ("1673–84", "1673–84", True),
    ("-1699", "-1699", True),
    ("til 1780", "til 1780", True),
    ("solgt 1643", "–1643", True),
    ("afhændet 1700", "–1700", True),
    ("afstaaet 1700", "–1700", True),
    ("tiltraadt 1731", "1731–", True),
    ("købt 1755", "1755–", True),
    ("arvet 1755", "1755–", True),
    ("erhvervet 1755", "1755–", True),
    ("fra 1755", "1755–", True),
    ("siden 1755", "1755–", True),
    ("tilskødet 1660, solgt 1672 til Henning Buchwald", "1660–1672", True),
    (KOEBT_SOLGT_MODPART, "1641–1663", False),
    ("solgt 1648 til Ditlev Reventlow", "–1648", False),
    ("solgt til ham 1643", "–1643", False),
    ("købt af Broderen 1755", "1755–", False),
    ("fra 1741 Christianssæde", None, False),
    ("udskilt 1909 af Rudbjerggaard", None, False),
    ("bygget af ham 1688", None, False),
    ("nævnt 1472", None, False),
    ("boede der 1443", None, False),
    (SOLGT_MODPART, "–1708", False),
    ("11.333 Rdlr.", None, False),
    ("købt 1700, købt 1710", None, False),
    ("købt 1700, nævnt 1710", None, False),
    ("solgt 1672, købt 1660", "1660–1672", True),
    ("købt 1700, solgt 1690", "1700–1690", False),
    ("1700–1690", "1700–1690", False),
    ("1790–60", "1790–60", False),
    ("i Pant fra 1431", "1431–", False),
    ("forpagtet 1700", None, False),
    ("forlenet 1397", None, False),
    ("bortpantet 1490", None, False),
    ("1802 Medejer, 1816-1836 Eneejer", "1802–1836", True),
    ("til leje", None, False),
    ("til", None, False),
    ("Strø S.", None, False),
    # runde 1: pronomen overalt
    ("købt 1700, solgt 1710 til ham", "1700–1710", False),
    ("solgt ham 1643", "–1643", False),
    ("arvet 1700 efter ham", "1700–", False),
    ("arvet 1652 efter fasteren Dorothea", "1652–", True),
    ("købt 1700, solgt 1710 af hendes søn", "1700–1710", False),
    # runde 1: beløb og urealistiske tal er ikke år
    ("købt for 3000 Rd.", None, False),
    ("solgt for 1200 Sk.", None, False),
    ("solgt for 1200 Specier", None, False),
    ("købt for 3000 Rd. 1650", None, False),
    ("solgt 1708 for 1500 Rbd.", "–1708", True),
    ("nævnt 1050", None, False),
    # runde 1: tankestreger
    ("—1674", "—1674", True),
    ("1735—50", "1735—50", True),
    ("1735−50", "1735−50", True),
    ("1735—30", "1735—30", False),
    # runde 1: fra/siden kun når året slutter leddet
    ("siden 1741 Christianssæde", None, False),
    ("fra 1741 kaldet Christianssæde", None, False),
    ("fra 1741 christianssæde", None, False),
    ("siden 1741", "1741–", True),
    # runde 1: særrækken er pinnet til de tre år
    ("1803 Medejer, 1816-1836 Eneejer", None, False),
    ("1802 Medejer, 1817-1836 Eneejer", None, False),
]


@pytest.mark.parametrize("parentes,periode,forvalg", PERIODE_CASES)
def test_foreslaa_periode(parentes, periode, forvalg):
    f = r.foreslaa_periode(parentes, None)
    assert (f.periode, f.forvalg) == (periode, forvalg), f.grund
    assert f.grund


def test_grunde_til_kortet():
    assert r.foreslaa_periode("1728", None).grund == "rent årstal"
    assert r.foreslaa_periode("solgt 1643", None).grund == "solgt → slutår"
    assert "modpart — vælg selv" in r.foreslaa_periode("solgt 1648 til Ditlev Reventlow", None).grund


def test_nuvaerende_periode_giver_ingen_aendring():
    f = r.foreslaa_periode("solgt 1643", "1600–1643")
    assert (f.periode, f.forvalg, f.grund) == (None, False, "har allerede periode")


ROLLE_CASES = [
    ("i Pant fra 1431", "panthaver"),
    ("pant fra 1645", "panthaver"),
    ("i Pant, sammen med Hr. Claus", "panthaver"),
    ("panthaver", "panthaver"),
    ("havde i Pant", "panthaver"),
    ("pantegods", "panthaver"),
    ("bortpantet 1490", "ejer"),
    ("pantsat 1490", "ejer"),
    ("udlagt 1490", "ejer"),
    ("halvpart", "medejer"),
    ("andel af", "medejer"),
    ("medejer", "medejer"),
    ("forpagtet 1700", "forpagter"),
    ("til leje", "lejer"),
    ("forlenet 1397", "ejer"),
    ("til", None),
    ("Strø S.", None),
    ("1712–38", None),
    ("solgt 1643", None),
]


@pytest.mark.parametrize("parentes,rolle", ROLLE_CASES)
def test_foreslaa_rolle(parentes, rolle):
    f = r.foreslaa_rolle(parentes)
    assert f.periode == rolle
    assert f.forvalg is False


def test_rolle_grunde():
    assert "pantsatte" in r.foreslaa_rolle("bortpantet 1490").grund
    assert r.foreslaa_rolle("forlenet 1397").grund == "forlenet — ejer eller ingen ændring"


def test_saerraekke_er_pinnet():
    assert r.foreslaa_rolle("1803 Medejer, 1816-1836 Eneejer").forvalg is False
    assert r.foreslaa_rolle("1802 Medejer, 1816–1836 Eneejer").forvalg is True


def test_saerraekke_aakaer_dybvad():
    f = r.foreslaa_rolle("1802 Medejer, 1816-1836 Eneejer")
    assert (f.periode, f.forvalg) == ("ejer", True)


def test_ejerformsord_slaar_forvalg_fra_men_periode_foreslaas():
    f = r.foreslaa_periode("i Pant fra 1431", None)
    assert (f.periode, f.forvalg) == ("1431–", False)


def test_parenteser():
    assert r.parenteser("Wittenberg (1712–38)") == ["1712–38"]
    assert r.parenteser("A (1728) og B (solgt 1643)") == ["1728", "solgt 1643"]
    assert r.parenteser("Strø") == []
    assert r.parenteser("Rud (solgt 1648 til X (Bjørn))") == ["solgt 1648 til X (Bjørn)"]
    assert r.parenteser("Rud (… (Bjørn") == ["… (Bjørn"]
    assert r.parenteser("Rud) (1700)") == ["1700"]


def test_modpart_detektor():
    assert r.har_modpart("solgt 1648 til Ditlev Reventlow")
    assert r.har_modpart("købt af Broderen 1755")
    assert r.har_modpart("solgt til ham 1643")
    assert not r.har_modpart("solgt 1643")
    assert not r.har_modpart("fra 1741")


# ===================================================================== arket og --flet (Task 9)
# Alle tal, navne og tekster herunder er opdigtede.

import hashlib
import json
import re
import subprocess

REPO = HER.parents[1]


@pytest.fixture(scope="module")
def f2():
    spec = importlib.util.spec_from_file_location("fase2", HER / "fase2.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["fase2"] = mod
    spec.loader.exec_module(mod)
    return mod


def _sql(f2) -> dict:
    return {k: v for k, v in vars(f2).items() if k.startswith("SQL_") and isinstance(v, str)}


def test_raekke_sql_har_persongardene(f2):
    s = f2.SQL_RAEKKER
    assert "p.levende IS FALSE" in s
    assert "p.privat IS FALSE" in s
    assert "NOT public.person_gruppe_skjult(p.id)" in s
    assert "e.slags IS DISTINCT FROM 'ikke_gods'" in s


def test_ingen_anden_forespoergsel_laeser_person(f2):
    person = re.compile(r"\b(?:from|join)\s+(?:public\.)?person\b", re.IGNORECASE)
    laeser = [k for k, v in _sql(f2).items() if person.search(v)]
    assert laeser == ["SQL_RAEKKER"]
    # én gang, og aldrig navne eller person-id i svaret
    assert len(person.findall(f2.SQL_RAEKKER)) == 1
    for v in _sql(f2).values():
        assert "visning_" not in v
        assert "'pid'" not in v and "'subjekt_id'" not in v


def test_udelukkede_taelles_uden_citat_og_narrativ(f2):
    del_ = f2._SQL_UDELUKKET
    assert "citation" not in del_ and "narrative" not in del_ and "citat" not in del_
    assert del_ in f2.SQL_RAEKKER


def test_biografi_er_begraenset_til_personens_gruppe(f2):
    s = f2.SQL_RAEKKER
    joins = re.findall(r"(?:from|join)\s+(?:public\.)?narrative\b[^\n]*", s, re.IGNORECASE)
    assert len(joins) == 1, joins
    assert "n.subjekt_type = 'person' AND n.subjekt_id = g.pid" in joins[0]
    assert "g.rid = r.id" in s
    assert "rolle = 'samme_som'" in s
    assert "n.privat IS FALSE" in s
    assert "public.person_daa_narrative_publication_allowed(n.id)" in s
    # gruppen sås kun fra de synlige forhold
    assert re.search(r"SELECT v\.rid, v\.pid FROM synlige v", s)


def test_nulstil_sql(f2):
    s = f2.SQL_NULSTIL
    assert "r.subjekt_type = 'person'" in s and "r.objekt_type = 'estate'" in s
    assert "r.erhvervelsesmaade IS NOT NULL" in s
    for rolle in f2.ROLLER:
        assert f"'{rolle}'" in s


def test_kilde_hash_er_fase_1s_udtryk(f2):
    assert f2.SQL_HASH_ESTATE == sys.modules["forslag"].SQL_HASH_ESTATE
    assert f2.SQL_HASH_RELATION == sys.modules["forslag"].SQL_HASH_RELATION


# --- planen ------------------------------------------------------------------

def _r(rid, citat, periode=None, rolle="ejer", citationer=1, narrativer=(), haendelser=0, estate="Testrup"):
    return {"rid": rid, "estate_id": 900 + rid, "estate": estate, "rolle": rolle, "periode": periode,
            "afklaret": True, "citationer": citationer, "citat": citat, "side": "12", "source_id": 7,
            "udgave": "DAA 1939", "haendelser": haendelser, "narrativer": list(narrativer)}


KH = {"estate": "e" * 32, "relation": "r" * 32}


def _data(raekker, nulstil=(1, 2, 3)):
    return {"gods_relationer": len(raekker) + 3, "udelukket": 2, "ikke_gods": 1, "raekker": raekker,
            "nulstil_erhverv": list(nulstil)}


def _plan(f2, raekker, nulstil=(1, 2, 3)):
    return f2.byg_plan(_data(raekker, nulstil), "g471f2_t9_x", KH)


def test_kategorier(f2):
    p = _plan(f2, [
        _r(1, "Testrup (1712–38)"),
        _r(2, "Testrup (til)"),
        _r(3, "Testrup (i Pant fra 1431)"),
        _r(4, "Testrup (1728) og Prøvegaard (solgt 1643)"),
        _r(5, "Testrup (1712–38)", periode="1712–1738"),
        _r(6, "Testrup uden parentes"),
        _r(7, "Testrup (1712–38)", citationer=2),
        _r(8, "Aakær og Dybvad (1802 Medejer, 1816-1836 Eneejer)"),
        _r(9, "Testrup (fra 1741 Christianssæde)"),
        _r(10, "Testrup (bortpantet 1490)"),
    ])
    po = p["poster"]
    assert set(po) == {"R1", "R2", "R3", "R4", "R5", "R8", "R9", "R10"}
    assert (po["R1"]["kategori"], po["R1"]["forvalg"], po["R1"]["forslag_periode"]) == ("forslag", True, "1712–38")
    assert po["R1"]["standard"] == {"periode": "1712–38", "rolle": "uændret"}
    assert (po["R2"]["kategori"], po["R2"]["forvalg"]) == ("enkle", True)
    assert po["R2"]["standard"] == {"periode": "uændret", "rolle": "uændret"}
    assert (po["R3"]["kategori"], po["R3"]["forvalg"], po["R3"]["forslag_rolle"]) == ("skal", False, "panthaver")
    assert po["R3"]["forslag_periode"] == "1431–" and po["R3"]["standard"] is None
    assert (po["R5"]["kategori"], po["R5"]["forvalg"]) == ("enkle", True)
    assert po["R5"]["nuvaerende"] == {"rolle": "ejer", "periode": "1712–1738"}
    assert (po["R8"]["kategori"], po["R8"]["forvalg"]) == ("forslag", True)
    assert po["R8"]["standard"] == {"periode": "1802–1836", "rolle": "ejer"}
    assert (po["R9"]["kategori"], po["R9"]["forvalg"]) == ("skal", False)
    assert (po["R10"]["kategori"], po["R10"]["forvalg"], po["R10"]["forslag_rolle"]) == ("skal", False, "ejer")
    assert "pantsatte" in po["R10"]["grund"]
    for k in ("citat", "nuvaerende", "forslag_periode", "forslag_rolle", "forvalg", "grund", "biografi"):
        assert k in po["R1"]
    o = p["optaelling"]
    assert o["uden_parentes"] == 1 and o["uden_entydig_kilde"] == 1 and o["udelukket_personfilter"] == 2
    assert o["raekker"] == 8 and o["ikke_gods"] == 1
    assert p["nulstil_erhverv"] == [1, 2, 3]
    assert set(p) >= {"version", "kilde_db", "kilde_hash", "nulstil_erhverv", "poster"}


def test_flere_parenteser_giver_aldrig_forvalg(f2):
    po = _plan(f2, [_r(4, "Testrup (1728) og Prøvegaard (solgt 1643)"),
                    _r(5, "Testrup (1712–38) (i Pant fra 1431)")])["poster"]
    for pid in ("R4", "R5"):
        assert po[pid]["forvalg"] is False and po[pid]["kategori"] == "skal" and po[pid]["standard"] is None
        assert "flere parenteser" in po[pid]["grund"]
    assert po["R5"]["forslag_rolle"] == "panthaver"


NARR_EGEN = {"id": 51, "source_id": 7, "udgave": "DAA 1939", "side": "300",
             "tekst": "Han var Officer. Han købte 1712 Testrup og solgte den 1738 til en Nabo. Død 1740."}
NARR_UDEN_AAR = {"id": 52, "source_id": 8, "udgave": "DAA 2018-20", "side": "41",
                 "tekst": "Han nævnes paa Testrup. Han var gift."}


def test_biografisaetningen_naer_godsnavn_og_aarstal(f2):
    po = _plan(f2, [_r(1, "Testrup (1712–38)", narrativer=[NARR_UDEN_AAR, NARR_EGEN]),
                    _r(2, "Testrup (1712–38)", narrativer=[]),
                    _r(3, "Testrup (1712–38)", narrativer=[NARR_UDEN_AAR])])["poster"]
    b = po["R1"]["biografi"]
    assert b["tekst"] == "Han købte 1712 Testrup og solgte den 1738 til en Nabo."
    assert (b["udgave"], b["side"]) == ("DAA 1939", "300")
    assert po["R2"]["biografi"] is None
    assert po["R3"]["biografi"]["tekst"] == "Han nævnes paa Testrup."


def test_biografi_kraever_hele_ord(f2):
    n = {"id": 1, "source_id": 7, "udgave": "DAA 1939", "side": "1", "tekst": "Han ejede Lundsgaard 1712. Gift."}
    assert _plan(f2, [_r(1, "Lund (1712)", estate="Lund", narrativer=[n])])["poster"]["R1"]["biografi"] is None
    n2 = dict(n, tekst="Han ejede Lundsgaard. Han købte 1712 Lund.")
    b = _plan(f2, [_r(1, "Lund (1712)", estate="Lund", narrativer=[n2])])["poster"]["R1"]["biografi"]
    assert b["tekst"] == "Han købte 1712 Lund."


def test_biografi_klipper_ikke_ved_forkortelser(f2):
    n = {"id": 1, "source_id": 7, "udgave": "DAA 1939", "side": "1",
         "tekst": "Søn af Kapt. Hans T. Han blev f. 12. Maj 1690, cand. jur. og købte 1712 Testrup af R. af D. "
                  "for 300 Rd. Nr. 3 i Rækken. Gift."}
    b = _plan(f2, [_r(1, "Testrup (1712–38)", narrativer=[n])])["poster"]["R1"]["biografi"]
    assert "f. 12. Maj 1690" in b["tekst"] and "købte 1712 Testrup af R. af D." in b["tekst"]


def test_hent_data_koerer_kun_de_kendte_forespoergsler(f2, monkeypatch):
    kaldt = []

    def falsk(db, sql):
        kaldt.append(sql)
        if sql == "show transaction_read_only":
            return "on"
        if sql == f2.SQL_RAEKKER:
            return '{"gods_relationer": 0, "ikke_gods": 0, "udelukket": 0, "raekker": []}'
        if sql == f2.SQL_NULSTIL:
            return "[]"
        return "0" * 32

    monkeypatch.setattr(f2, "_psql", falsk)
    f2.hent_data("g471f2_t9_x")
    assert kaldt == ["show transaction_read_only", f2.SQL_HASH_ESTATE, f2.SQL_HASH_RELATION, f2.SQL_RAEKKER,
                     f2.SQL_NULSTIL]
    kaldt.clear()
    monkeypatch.setattr(f2, "_psql", lambda db, sql: kaldt.append(sql) or "off")
    with pytest.raises(SystemExit):
        f2.hent_data("g471f2_t9_x")
    assert kaldt == ["show transaction_read_only"]


# --- --flet ------------------------------------------------------------------

def _forslag(f2, tmp_path):
    plan = _plan(f2, [
        _r(1, "Testrup (1712–38)"),                         # forslag, forvalg
        _r(2, "Testrup (til)"),                              # enkle
        _r(3, "Testrup (i Pant fra 1431)", haendelser=2),    # skal
        _r(4, "Testrup (forpagtet 1700)"),                   # skal
    ])
    sti = tmp_path / "plan_fase2.forslag.json"
    sti.write_text(f2.plan_tekst(plan), encoding="utf-8")
    return plan, sti, hashlib.sha256(sti.read_bytes()).hexdigest()


def _svar(plan, sha, svar):
    return {"version": 1, "kilde_hash": plan["kilde_hash"], "plan_forslag_sha256": sha, "svar": svar}


GYLDIGE = {"R3": {"periode": "1431–", "rolle": "panthaver"},
           "R4": {"periode": "uændret", "rolle": "uændret"}}


def test_gyldigt_svar_giver_praecis_ret(f2, tmp_path):
    plan, _, sha = _forslag(f2, tmp_path)
    ud = f2.flet(plan, sha, _svar(plan, sha, GYLDIGE), "s" * 64)
    assert ud["ret"] == [{"relation": 1, "rolle": "ejer", "periode": "1712–38"},
                         {"relation": 3, "rolle": "panthaver", "periode": "1431–"}]
    assert ud["nulstil_erhverv"] == [1, 2, 3]
    assert ud["grundlag"] == {"plan_forslag_sha256": sha, "svar_sha256": "s" * 64}
    assert ud["kilde_hash"] == KH


def test_svar_kan_overstyre_forvalg_og_rydde_periode(f2, tmp_path):
    plan, _, sha = _forslag(f2, tmp_path)
    s = dict(GYLDIGE, R1={"periode": None, "rolle": "medejer"}, R2={"periode": "1700", "rolle": "ejer"})
    ud = f2.flet(plan, sha, _svar(plan, sha, s), "s" * 64)
    assert {"relation": 1, "rolle": "medejer", "periode": None} in ud["ret"]
    assert {"relation": 2, "rolle": "ejer", "periode": "1700"} in ud["ret"]


def test_svar_lig_nuvaerende_giver_ingen_ret(f2, tmp_path):
    plan, _, sha = _forslag(f2, tmp_path)
    s = dict(GYLDIGE, R1={"periode": "uændret", "rolle": "ejer"}, R2={"periode": None, "rolle": "uændret"})
    ud = f2.flet(plan, sha, _svar(plan, sha, s), "s" * 64)
    assert [r["relation"] for r in ud["ret"]] == [3]


@pytest.mark.parametrize("aendring,brudstykke", [
    (lambda s: s.update(kilde_hash={"estate": "x", "relation": "y"}), "kilde_hash"),
    (lambda s: s.update(plan_forslag_sha256="0" * 64), "plan_forslag_sha256"),
    (lambda s: s["svar"].update(R99={"periode": "uændret", "rolle": "uændret"}), "R99: ukendt"),
    (lambda s: s["svar"].pop("R4"), "R4: mangler svar"),
    (lambda s: s["svar"].update(R3={"periode": "1431–", "rolle": "forlenet"}), "R3: ukendt rolle"),
    (lambda s: s["svar"].update(R3={"periode": "engang", "rolle": "ejer"}), "R3: perioden »engang« har intet årstal"),
    (lambda s: s["svar"].update(R3={"periode": "1700–1690", "rolle": "ejer"}), "R3: perioden »1700–1690« slutter før"),
    (lambda s: s["svar"].update(R3={"periode": "1790–60", "rolle": "ejer"}), "slutter før"),
    (lambda s: s["svar"].update(R3={"periode": "1735−30", "rolle": "ejer"}), "slutter før"),
    (lambda s: s["svar"].update(R3={"periode": "  ", "rolle": "ejer"}), "R3: tom periode"),
    (lambda s: s["svar"].update(R3={"periode": 1431, "rolle": "ejer"}), "R3: perioden skal være tekst"),
    (lambda s: s["svar"].update(R3={"rolle": "ejer"}), "R3: svaret skal være"),
    (lambda s: s["svar"].update(R1=None), "R1: svaret skal være"),
    (lambda s: s["svar"].update(R3={"periode": "1431–", "rolle": "forpagter"}), "R3"),
    (lambda s: s.update(version=2), "version"),
])
def test_flet_afviser(f2, tmp_path, aendring, brudstykke):
    plan, _, sha = _forslag(f2, tmp_path)
    s = _svar(plan, sha, json.loads(json.dumps(GYLDIGE)))
    aendring(s)
    with pytest.raises(f2.FletFejl) as e:
        f2.flet(plan, sha, s, "s" * 64)
    assert brudstykke in str(e.value)


def test_flet_afviser_haendelse_paa_ikke_besiddelse_og_navngiver(f2, tmp_path):
    plan, _, sha = _forslag(f2, tmp_path)
    for rolle in ("forpagter", "lejer"):
        s = _svar(plan, sha, dict(GYLDIGE, R3={"periode": "1431–", "rolle": rolle}))
        with pytest.raises(f2.FletFejl) as e:
            f2.flet(plan, sha, s, "s" * 64)
        assert "hændelse" in str(e.value) and "R3" in str(e.value)
    # uden hændelse er forpagter tilladt
    s = _svar(plan, sha, dict(GYLDIGE, R4={"periode": "1700–", "rolle": "forpagter"}))
    assert {"relation": 4, "rolle": "forpagter", "periode": "1700–"} in f2.flet(plan, sha, s, "s" * 64)["ret"]


def test_periode_uaendret_uden_aarstal_afvises_ved_rolleskift(f2):
    plan = _plan(f2, [_r(1, "Testrup (pant)", periode="engang")])
    sha = "a" * 64
    with pytest.raises(f2.FletFejl) as e:
        f2.flet(plan, sha, _svar(plan, sha, {"R1": {"periode": "uændret", "rolle": "panthaver"}}), "s" * 64)
    assert "intet årstal" in str(e.value)


def _cli(args):
    return subprocess.run([sys.executable, "-I", str(HER / "fase2.py"), *args], capture_output=True, text=True)


def test_cli_flet_skriver_plan_og_afviser_uden_at_skrive(f2, tmp_path):
    plan, sti, sha = _forslag(f2, tmp_path)
    svarfil = tmp_path / "svar.json"
    svarfil.write_text(json.dumps(_svar(plan, sha, GYLDIGE), ensure_ascii=False), encoding="utf-8")
    ud = tmp_path / "plan_fase2.json"
    k = _cli(["--flet", str(svarfil), "--plan", str(sti), "--plan-ud", str(ud)])
    assert k.returncode == 0, k.stderr
    p = json.loads(ud.read_text(encoding="utf-8"))
    assert [r["relation"] for r in p["ret"]] == [1, 3]
    assert p["grundlag"]["svar_sha256"] == hashlib.sha256(svarfil.read_bytes()).hexdigest()
    # --plan-ud = forslagsfilen
    foer = sti.read_bytes()
    k = _cli(["--flet", str(svarfil), "--plan", str(sti), "--plan-ud", str(sti)])
    assert k.returncode != 0 and "intet skrevet" in k.stderr and sti.read_bytes() == foer
    # forkert svar: intet skrevet
    ud2 = tmp_path / "ny.json"
    svarfil.write_text(json.dumps(_svar(plan, "0" * 64, GYLDIGE)), encoding="utf-8")
    k = _cli(["--flet", str(svarfil), "--plan", str(sti), "--plan-ud", str(ud2)])
    assert k.returncode == 1 and not ud2.exists()


def test_ark_i_repo_afvises_foer_databasen(f2, monkeypatch, tmp_path):
    monkeypatch.setattr(f2, "_psql", lambda *a, **k: pytest.fail("databasen må ikke læses"))
    with pytest.raises(SystemExit):
        f2.main(["--db", "g471f2_t9_x", "--ark", str(REPO / "tools" / "godser-471" / "ark.html"),
                 "--plan", str(tmp_path / "p.json")])


def test_standard_plan_er_fase_2s(f2):
    assert f2.STANDARD_PLAN.name == "plan_fase2.forslag.json"


# --- arket -------------------------------------------------------------------

def _ark(f2):
    plan = _plan(f2, [_r(1, "Testrup (1712–38)", narrativer=[NARR_EGEN]), _r(2, "Testrup (til)"),
                      _r(3, "Testrup <b> (i Pant fra 1431)", haendelser=1)])
    sha = f2.plan_sha(plan)
    return plan, sha, f2.render_html(plan, sha)


def test_ark_er_lokalt_og_interaktivt(f2):
    plan, sha, h = _ark(f2)
    assert "http" not in h and "<link" not in h and "src=" not in h and "@import" not in h
    assert "localStorage" in h and sha in h and json.dumps(plan["kilde_hash"]) in h
    for knap in ("id=gem", "id=kopier", "id=naeste"):
        assert knap in h
    for filt in ("value=skal checked", "value=forslag", "value=enkle", "value=alle"):
        assert filt in h
    assert "Testrup &lt;b&gt;" in h and "<b> (" not in h
    assert "DAA 1939" in h and "s. 12" in h
    assert "Han købte 1712 Testrup og solgte den 1738 til en Nabo." in h
    assert "ikke fundet" in h
    assert "hændelse" in h


def _kort(h, pid):
    m = re.search(rf"<section class='kort[^']*' id={pid} .*?</section>", h, re.S)
    assert m, pid
    return m.group(0)


def test_ark_forvaelger_kun_hvor_der_er_forvalg(f2):
    _, _, h = _ark(f2)
    assert " checked" not in _kort(h, "R3")
    assert "data-kat=skal" in _kort(h, "R3")
    assert _kort(h, "R1").count(" checked") == 2
    assert _kort(h, "R2").count(" checked") == 2

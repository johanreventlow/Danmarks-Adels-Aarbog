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
    ("købt 1700, solgt 1690", None, False),
    ("1700–1690", None, False),
    ("1790–60", None, False),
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
    ("1735—30", None, False),
    # runde 1: fra/siden kun når året slutter leddet
    ("siden 1741 Christianssæde", None, False),
    ("fra 1741 kaldet Christianssæde", None, False),
    ("fra 1741 christianssæde", None, False),
    ("siden 1741", "1741–", True),
    # runde 1: særrækken er pinnet til de tre år
    ("1803 Medejer, 1816-1836 Eneejer", None, False),
    ("1802 Medejer, 1817-1836 Eneejer", None, False),
    # slutreview I1: ejerformsord i alle bøjninger slår forvalg fra
    ("købt 1755 sammen med Broderen", "1755–", False),
    ("købt 1755 Halvparten", "1755–", False),
    ("købt 1755, Andelen", "1755–", False),
    ("arvet 1755, medejere", "1755–", False),
    ("bortpantede 1490", None, False),
    ("forlenede 1397", None, False),
    ("Forlening 1397", None, False),
    ("købt 1755, bortpantede den", "1755–", False),
    ("købt 1755, Forlening", "1755–", False),
    # slutreview I3: et slutår før startåret tilbydes aldrig som forslag
    ("1798-02", None, False),
    ("købt 1755, solgt 1750", None, False),
    # slutreview M3: forholdsordet med stort bogstav er stadig en modpart
    ("solgt 1643 Til Kongen", "–1643", False),
    ("købt 1755 Af Broderen", "1755–", False),
    ("solgt 1643 Fra hende", "–1643", False),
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


@pytest.mark.parametrize("nuv", ["engang", "  ", "før Reformationen"])
def test_nuvaerende_periode_uden_aarstal_undertrykker_ikke_forslaget(nuv):
    """Slutreview I2: kun en periode med et årstal tæller som »har allerede periode«."""
    f = r.foreslaa_periode("solgt 1643", nuv)
    assert f.periode == "–1643" and f.grund != "har allerede periode"


@pytest.mark.parametrize("nuv", ["engang", "før Reformationen"])
def test_forslag_der_erstatter_tekst_uden_aarstal_forvaelges_aldrig(nuv):
    """En ikke-tom periodetekst uden årstal erstattes aldrig automatisk; grunden gentager ikke teksten."""
    f = r.foreslaa_periode("solgt 1643", nuv)
    assert (f.periode, f.forvalg) == ("–1643", False)
    assert nuv not in f.grund and "vælg selv" in f.grund


def test_blank_nuvaerende_periode_beholder_forvalget():
    assert r.foreslaa_periode("solgt 1643", "  ").forvalg is True
    assert r.foreslaa_periode("solgt 1643", None).forvalg is True


@pytest.mark.parametrize("nuv", ["1600–1643", "ca. 1600", "-1699", "1066"])
def test_nuvaerende_periode_med_aarstal_giver_ingen_aendring(nuv):
    assert r.foreslaa_periode("solgt 1643", nuv).grund == "har allerede periode"


@pytest.mark.parametrize("parentes", ["1798-02", "købt 1755, solgt 1750", "1700–1690"])
def test_slutaar_foer_startaar_siger_hvorfor(parentes):
    f = r.foreslaa_periode(parentes, None)
    assert f.periode is None and f.forvalg is False
    assert "slutår før startår" in f.grund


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
    # slutreview I1
    ("Halvparten", "medejer"),
    ("sammen med Broderen", "medejer"),
    ("købt 1755 sammen med Broderen", "medejer"),
    ("Andelen", "medejer"),
    ("andel", "medejer"),
    ("medejere", "medejer"),
    ("bortpantede 1490", "ejer"),
    ("Forlening 1397", "ejer"),
    ("forlenede 1397", "ejer"),
    ("i Pant sammen med Broderen", "panthaver"),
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
    assert r.har_modpart("solgt 1643 Til Kongen")
    assert r.har_modpart("købt Af broderen 1755")
    assert not r.har_modpart("solgt 1643 til ca. 1650")  # navnet skal stadig være stort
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


@pytest.mark.parametrize("navn", ["SQL_RAEKKER", "SQL_KILDE_HASH_FASE2"])
def test_raekke_sql_har_persongardene(f2, navn):
    s = getattr(f2, navn)
    assert "p.levende IS FALSE" in s
    assert "p.privat IS FALSE" in s
    assert "NOT coalesce(p.staged, false)" in s
    assert "NOT public.person_gruppe_skjult(p.id)" in s
    assert "e.slags IS DISTINCT FROM 'ikke_gods'" in s
    assert f2._SQL_SYNLIGE in s


def test_ingen_anden_forespoergsel_laeser_person(f2):
    person = re.compile(r"\b(?:from|join)\s+(?:public\.)?person\b", re.IGNORECASE)
    laeser = sorted(k for k, v in _sql(f2).items() if person.search(v))
    assert laeser == ["SQL_KILDE_HASH_FASE2", "SQL_RAEKKER"]
    # kun gennem den fælles port (plus staged-vagten om biografien i SQL_RAEKKER), og aldrig navne eller person-id i svaret
    assert len(person.findall(f2.SQL_KILDE_HASH_FASE2)) == 1
    assert len(person.findall(f2.SQL_RAEKKER)) == 2
    assert len(person.findall(f2._SQL_SYNLIGE)) == 1 and len(person.findall(f2._SQL_GRUPPE_UDEN_STAGED)) == 1
    assert f2._SQL_SYNLIGE in f2.SQL_RAEKKER and f2._SQL_GRUPPE_UDEN_STAGED in f2.SQL_RAEKKER
    # staged-vagten læser kun staged (og id'et til joinet) og returnerer intet fra person
    vagt = f2._SQL_GRUPPE_UDEN_STAGED
    assert vagt.startswith("NOT EXISTS (SELECT 1 ")
    assert set(re.findall(r"\bq\.(\w+)", vagt)) == {"id", "staged"}
    assert f2.SQL_KILDE_HASH_FASE2.rstrip().splitlines()[-1].lstrip().startswith("SELECT md5(")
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
            "afklaret": True, "valgt": 5000 + rid, "citationer": citationer, "citat": citat, "side": "12", "source_id": 7,
            "udgave": "DAA 1939", "haendelser": haendelser, "narrativer": list(narrativer)}


KH = {"estate": "e" * 32, "relation": "r" * 32, "fase2": "f" * 32}


def _data(raekker, nulstil=(1, 2, 3)):
    return {"gods_relationer": len(raekker) + 3, "udelukket": 2, "ikke_gods": 1, "raekker": raekker,
            "nulstil": [{"id": i, "erhverv": "født/arvet"} for i in nulstil]}


def _pv(f2, raekker, nulstil=(1, 2, 3)):
    return f2.byg_plan(_data(raekker, nulstil), "g471f2_t9_x", KH)


def _plan(f2, raekker, nulstil=(1, 2, 3)):
    return _pv(f2, raekker, nulstil)[0]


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
    plan, vis = _pv(f2, [_r(1, "Testrup (1712–38)", narrativer=[NARR_UDEN_AAR, NARR_EGEN]),
                         _r(2, "Testrup (1712–38)", narrativer=[]),
                         _r(3, "Testrup (1712–38)", narrativer=[NARR_UDEN_AAR])])
    po = plan["poster"]
    b = po["R1"]["biografi"]
    assert vis["R1"] == "Han købte 1712 Testrup og solgte den 1738 til en Nabo."
    assert (b["udgave"], b["side"], b["narrative_id"]) == ("DAA 1939", "300", 51)
    assert po["R2"]["biografi"] is None and "R2" not in vis
    assert vis["R3"] == "Han nævnes paa Testrup."


def test_planen_rummer_ingen_biografiprosa(f2):
    plan, vis = _pv(f2, [_r(1, "Testrup (1712–38)", narrativer=[NARR_UDEN_AAR, NARR_EGEN]),
                         _r(3, "Testrup (1712–38)", narrativer=[NARR_UDEN_AAR])])
    tekst = f2.plan_tekst(plan)
    for n in (NARR_EGEN, NARR_UDEN_AAR):
        for saetning in re.split(r"(?<=[.]) ", n["tekst"]):
            assert saetning not in tekst, saetning
    for pid in ("R1", "R3"):
        b = plan["poster"][pid]["biografi"]
        assert set(b) == {"narrative_id", "udgave", "side", "sha256"}
        assert b["sha256"] == hashlib.sha256(vis[pid].encode("utf-8")).hexdigest()


def test_biografi_kraever_hele_ord(f2):
    n = {"id": 1, "source_id": 7, "udgave": "DAA 1939", "side": "1", "tekst": "Han ejede Lundsgaard 1712. Gift."}
    assert _plan(f2, [_r(1, "Lund (1712)", estate="Lund", narrativer=[n])])["poster"]["R1"]["biografi"] is None
    n2 = dict(n, tekst="Han ejede Lundsgaard. Han købte 1712 Lund.")
    assert _pv(f2, [_r(1, "Lund (1712)", estate="Lund", narrativer=[n2])])[1]["R1"] == "Han købte 1712 Lund."


def test_biografi_klipper_ikke_ved_forkortelser(f2):
    n = {"id": 1, "source_id": 7, "udgave": "DAA 1939", "side": "1",
         "tekst": "Søn af Kapt. Hans T. Han blev f. 12. Maj 1690, cand. jur. og købte 1712 Testrup af R. af D. "
                  "for 300 Rd. Nr. 3 i Rækken. Gift."}
    b = _pv(f2, [_r(1, "Testrup (1712–38)", narrativer=[n])])[1]["R1"]
    assert "f. 12. Maj 1690" in b and "købte 1712 Testrup af R. af D." in b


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
        if sql == f2.SQL_KILDE_HASH_FASE2:
            return fase2[0]
        return "0" * 32

    fase2 = [f2.fase2_hash({"raekker": [], "nulstil": []})]
    monkeypatch.setattr(f2, "_psql", falsk)
    data, kh = f2.hent_data("g471f2_t9_x")
    assert kaldt == ["show transaction_read_only", f2.SQL_HASH_ESTATE, f2.SQL_HASH_RELATION, f2.SQL_RAEKKER,
                     f2.SQL_NULSTIL, f2.SQL_KILDE_HASH_FASE2]
    assert kh == {"estate": "0" * 32, "relation": "0" * 32, "fase2": fase2[0]}
    # databasens fase2-hash skal være den, de læste rækker giver
    fase2[0] = "1" * 32
    with pytest.raises(SystemExit):
        f2.hent_data("g471f2_t9_x")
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
    plan, vis = _pv(f2, [_r(1, "Testrup (1712–38)", narrativer=[NARR_EGEN]), _r(2, "Testrup (til)"),
                         _r(3, "Testrup <b> (i Pant fra 1431)", haendelser=1)])
    sha = f2.plan_sha(plan)
    return plan, sha, f2.render_html(plan, sha, vis)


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


# --- fix-runde 1 -------------------------------------------------------------

def test_fase2_hash_binder_de_viste_raekker(f2):
    base = [_r(1, "Testrup (1712–38)", haendelser=1), _r(2, "Testrup uden parentes"),
            _r(3, "Testrup (til)", citationer=2)]
    h0 = f2.fase2_hash(_data(base))

    def med(i, **kw):
        rr = [dict(x) for x in base]
        rr[i].update(kw)
        return f2.fase2_hash(_data(rr))

    assert med(0, citat="Testrup (1712–39)") != h0          # citattekst
    assert med(0, valgt=4242) != h0                          # valgt påstand
    assert med(0, haendelser=2) != h0                        # hændelse tilføjet
    assert med(0, periode="1712–38") != h0 and med(0, rolle="medejer") != h0
    assert f2.fase2_hash(_data(base, nulstil=(1, 2))) != h0  # nulstil-listen
    d = _data(base)
    d["nulstil"][0]["erhverv"] = "købt"
    assert f2.fase2_hash(d) != h0                            # erhvervelsesmåden
    # rækker, der ikke bliver kort, og narrativer påvirker den ikke
    assert med(1, citat="Testrup ændret") == h0 and med(2, citat="Testrup (ændret)") == h0
    assert med(0, narrativer=[NARR_EGEN]) == h0
    # og teksten er præcis den, SQL'en hasher
    assert f2.fase2_hash_tekst(_data(base)) == (
        "1|5001|Testrup (1712–38)|ejer|<NULL>|1##1|født/arvet#2|født/arvet#3|født/arvet")


def test_hash_sql_er_ascii_og_har_een_kilde(f2):
    """R/godser-fase2.R henter udtrykket med --print-hash-sql (ingen kopi i R), og det er ren ASCII."""
    s = f2.SQL_KILDE_HASH_FASE2
    assert s.isascii()
    assert "coalesce(periode_raw, '<NULL>')" in s and f2.NULL_MARKOER == "<NULL>"
    ud = _cli(["--print-hash-sql"])
    assert ud.returncode == 0, ud.stderr
    assert ud.stdout == s


def test_kilde_hash_sql_fase2_bruger_samme_felter(f2):
    s = f2.SQL_KILDE_HASH_FASE2
    for led in ("k.valgt_assertion_id", "c1.citat_tekst", "FROM haendelse h", "r.erhvervelsesmaade IS NOT NULL",
                "position('(' IN c1.citat_tekst) > 0", "k.status = 'afklaret'", "'##'"):
        assert led in s, led
    assert "narrative" not in s


def test_autosave_noeglen_skifter_med_planen(f2):
    plan, vis = _pv(f2, [_r(1, "Testrup (1712–38)")])

    def noegle(h):
        return json.loads(re.search(r"<script type=application/json id=meta>(.*?)</script>", h).group(1))["noegle"]

    assert noegle(f2.render_html(plan, "a" * 64, vis)) != noegle(f2.render_html(plan, "b" * 64, vis))


def test_ark_under_hovedcheckout_afvises(f2, monkeypatch, tmp_path):
    hoved = tmp_path / "hoved"
    monkeypatch.setattr(f2, "hovedcheckout", lambda: hoved)
    with pytest.raises(SystemExit):
        f2.tjek_ark_sti(hoved / "ark.html")
    with pytest.raises(SystemExit):
        f2.tjek_ark_sti(hoved / "a" / ".." / "b" / "ark.html")
    assert f2.tjek_ark_sti(tmp_path / "ude" / "ark.html") == (tmp_path / "ude" / "ark.html").resolve()


def test_hovedcheckout_er_git_common_dirs_foraelder(f2):
    k = subprocess.run(["git", "-C", str(HER), "rev-parse", "--path-format=absolute", "--git-common-dir"],
                       capture_output=True, text=True, check=True)
    hoved = Path(k.stdout.strip()).resolve().parent
    assert f2.hovedcheckout() == hoved
    with pytest.raises(SystemExit):
        f2.tjek_ark_sti(hoved / "ark.html")


# --- slutreview (I1, I2, I3, M3, M5) -------------------------------------------

@pytest.mark.parametrize("citat", [
    "Testrup (Halvparten)",
    "Testrup (sammen med Broderen)",
    "Testrup (købt 1755 sammen med Broderen)",
    "Testrup (Andelen)",
    "Testrup (bortpantede 1490)",
    "Testrup (Forlening 1397)",
    "Testrup (forlenede 1397)",
])
def test_ejerformsord_landes_aldrig_forvalgt(f2, citat):
    """Slutreview I1: et ejerformsord i enhver bøjning lander under »Skal afgøres« uden standard."""
    po = _plan(f2, [_r(1, citat)])["poster"]["R1"]
    assert (po["kategori"], po["forvalg"], po["standard"]) == ("skal", False, None), po["grund"]


def test_sammen_med_foreslaar_medejer_og_med_pant_panthaver(f2):
    po = _plan(f2, [_r(1, "Testrup (købt 1755 sammen med Broderen)"),
                    _r(2, "Testrup (i Pant, sammen med Hr. Claus)")])["poster"]
    assert (po["R1"]["forslag_periode"], po["R1"]["forslag_rolle"]) == ("1755–", "medejer")
    assert po["R2"]["forslag_rolle"] == "panthaver"


@pytest.mark.parametrize("citat", ["Testrup (1798-02)", "Testrup (købt 1755, solgt 1750)", "Testrup (1735—30)"])
def test_slutaar_foer_startaar_giver_intet_klikbart_forslag(f2, citat):
    """Slutreview I3: arket tilbyder aldrig et forslag, som --flet afviser."""
    plan, vis = _pv(f2, [_r(1, citat)])
    po = plan["poster"]["R1"]
    assert (po["kategori"], po["forvalg"], po["standard"], po["forslag_periode"]) == ("skal", False, None, None)
    assert "slutår før startår" in po["grund"]
    k = _kort(f2.render_html(plan, "a" * 64, vis), "R1")
    assert "value=forslag" not in k and "ingen ny periode" in k


def test_ugyldigt_forslag_vises_aldrig_som_radio(f2):
    """Forsvar i dybden: en forslagsperiode, periode_fejl afviser, bliver hverken radio eller forslagstekst."""
    plan, vis = _pv(f2, [_r(1, "Testrup (1712–38)")])
    plan["poster"]["R1"]["forslag_periode"] = "1798–02"
    k = _kort(f2.render_html(plan, "a" * 64, vis), "R1")
    assert "value=forslag" not in k and "1798–02" not in k


def test_alle_foreslaaede_perioder_kan_flettes(f2):
    """Hver periode, reglen foreslår, består --flets periodekontrol."""
    for parentes, periode, _ in PERIODE_CASES:
        f = r.foreslaa_periode(parentes, None)
        if f.periode is not None:
            assert f2.periode_fejl(f.periode) is None, (parentes, f.periode)


def test_nuvaerende_periode_uden_aarstal_faar_forslag_i_arket(f2):
    po = _plan(f2, [_r(1, "Testrup (solgt 1643)", periode="engang")])["poster"]["R1"]
    assert po["forslag_periode"] == "–1643"
    assert (po["kategori"], po["forvalg"]) == ("skal", False)


@pytest.mark.parametrize("citat", ["Bjørnholm (Sønder Dyrs H.), sammen med broderen Ove",
                                   "Koden (to der Koden/Köhn), indløst 1384 sammen med broderen Gotskalk"])
def test_ejerformsord_uden_for_parentesen_skal_afgoeres(f2, citat):
    po = _plan(f2, [_r(1, citat)])["poster"]["R1"]
    assert (po["kategori"], po["forvalg"], po["forslag_rolle"]) == ("skal", False, "medejer")
    assert "uden for parentesen" in po["grund_rolle"]


def test_stort_forholdsord_forvaelges_ikke(f2):
    po = _plan(f2, [_r(1, "Testrup (solgt 1643 Til Kongen)")])["poster"]["R1"]
    assert (po["kategori"], po["forvalg"]) == ("skal", False)


def test_hjaelpeteksten_naevner_rolleskift_uden_aarstal_og_fire_cifre(f2):
    _, _, h = _ark(f2)
    assert "nuværende periode ikke har et årstal" in h and "»Ingen periode«" in h
    assert "fire cifre" in h and "»1798–1802«" in h


# --- slutreview (M6, M7) ---------------------------------------------------------

def test_biografi_kun_naar_ingen_i_gruppen_er_staged(f2):
    """Slutreview M6: et staged gruppemedlems narrativ må ikke nå arket (fail-closed på manglende række og NULL)."""
    s = f2.SQL_RAEKKER
    vagt = f2._SQL_GRUPPE_UDEN_STAGED
    # vagten sidder i narrativ-forespørgslen (efter publiceringsporten), ikke i porten eller hash-udtrykket
    narr = s[s.index("'narrativer'"):s.index("ELSE '[]' END")]
    assert vagt in narr
    assert vagt not in f2._SQL_SYNLIGE and vagt not in f2.SQL_KILDE_HASH_FASE2
    assert "g2.rid = r.id" in vagt
    assert "q.id IS NULL" in vagt and "q.staged IS NOT FALSE" in vagt
    assert "FROM gruppe g2 LEFT JOIN person q ON q.id = g2.pid" in vagt


@pytest.mark.parametrize("navn", ["postgresql://bruger:hemmeligt@vaert:5432/basen", "host=vaert dbname=basen",
                                  "bruger@basen", "", "basen med mellemrum", None])
def test_planen_afviser_uri_og_dsn_som_kilde_db(f2, navn):
    with pytest.raises(SystemExit):
        f2.byg_plan(_data([_r(1, "Testrup (1712–38)")]), navn, KH)


def test_main_skriver_kun_basens_navn(f2, monkeypatch, tmp_path, capsys):
    """Slutreview M7: --db kan være en URI med kodeord; planen, arket og konsollen får kun current_database()."""
    uri = "postgresql://bruger:hemmeligt-kodeord@vaert.example:5432/g471f2_t9_x?sslmode=require"
    data = _data([_r(1, "Testrup (1712–38)")])
    kald = []

    def falsk_psql(db, sql):
        kald.append((db, sql))
        assert sql == f2.SQL_DB_NAVN, sql
        return "g471f2_t9_x"

    monkeypatch.setattr(f2, "_psql", falsk_psql)
    monkeypatch.setattr(f2, "hent_data", lambda db: (data, KH))
    monkeypatch.setattr(f2, "tjek_ark_sti", lambda sti: Path(sti).resolve())
    plan_sti, ark = tmp_path / "p.json", tmp_path / "ude" / "ark.html"
    assert f2.main(["--db", uri, "--ark", str(ark), "--plan", str(plan_sti)]) == 0
    plan = json.loads(plan_sti.read_text(encoding="utf-8"))
    assert plan["kilde_db"] == "g471f2_t9_x"
    ud = capsys.readouterr().out
    for tekst in (plan_sti.read_text(encoding="utf-8"), ark.read_text(encoding="utf-8"), ud):
        assert "hemmeligt" not in tekst and "vaert" not in tekst and "bruger" not in tekst
    assert kald == [(uri, f2.SQL_DB_NAVN)]

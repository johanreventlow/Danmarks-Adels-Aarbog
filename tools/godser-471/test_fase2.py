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

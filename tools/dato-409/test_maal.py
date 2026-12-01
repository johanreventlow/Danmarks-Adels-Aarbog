"""Tests for maal.py (opdigtede datoer; ingen database)."""
import importlib.util
from pathlib import Path

spec = importlib.util.spec_from_file_location("maal", Path(__file__).resolve().parent / "maal.py")
maal = importlib.util.module_from_spec(spec)
spec.loader.exec_module(maal)

TOM = {"date_min": None, "date_max": None, "date_qualifier": None, "date_certainty": None}


def gemt(mn=None, mx=None, q=None, c=None):
    return {"date_min": mn, "date_max": mx, "date_qualifier": q, "date_certainty": c}


def ny(mn=None, mx=None, q=None, c=None, cal=None):
    return {"date_min": mn, "date_max": mx, "qualifier": q, "certainty": c, "calendar": cal}


def test_nye_graenser():
    assert maal.klassificer(TOM, ny("1801-03-05", "1801-03-05")) == "nye_graenser"


def test_uaendret():
    assert maal.klassificer(gemt("1801-03-05", "1801-03-05"), ny("1801-03-05", "1801-03-05")) == "uaendret"


def test_forfinelse_aar_til_dag():
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"), ny("1801-03-05", "1801-03-05")) == "forfinelse"


def test_kun_kvalifikator():
    g = gemt("1801-01-01", "1801-12-31")
    assert maal.klassificer(g, ny("1801-01-01", "1801-12-31", "about")) == "kun_kvalifikator"
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31", "about"),
                            ny("1801-01-01", "1801-12-31", "about")) == "uaendret"


def test_modstrid():
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"), ny("1802-03-05", "1802-03-05")) == "modstrid"
    assert maal.klassificer(gemt("1801-03-05", "1801-03-05"), ny("1801-01-01", "1801-12-31")) == "modstrid"


def test_aaben_ende():
    assert maal.klassificer(gemt(None, "1801-12-31"), ny("1801-01-01", "1801-12-31")) == "forfinelse"
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"), ny(None, "1801-12-31", "before")) == "modstrid"


def test_ikke_laest():
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"), ny()) == "ikke_laest"
    assert maal.klassificer(TOM, ny()) == "ikke_laest"


def g(raw, klasse="nye_graenser", n=None):
    return maal.usikker_grund(raw, klasse, n or ny("1801-03-05", "1801-03-05"))


def test_sikre_former():
    assert g("5 Mar. 1801") == []
    assert g("1801") == []
    assert g("før 1801") == []


def test_usikre_former():
    assert "dagsinterval" in g("5-6 Mar. 1801")
    assert "forkortet_aarsspand" in g("1801-02")
    assert "forkortet_aarsspand" in g("1801—02")
    assert "alternativ_laesning" in g("5 Mar. el. 6 Mar. 1801")
    assert "alternativ_laesning" in g("1801 eller 1802")
    assert "alternativ_laesning" in g("1801/02")
    assert "alternativ_laesning" in g("5 Mar. 1801?")
    assert "kirkedag" in g("Mikkelsdag 1801")
    assert "kirkedag" in g("5 Mar. 1801", n=ny("1801-03-05", "1801-03-05", cal="gregoriansk"))
    assert "modstrid" in g("5 Mar. 1801", klasse="modstrid")
    assert "ikke_laest_med_cifre" in g("s.å. 12", klasse="ikke_laest", n=ny())
    assert g("s.å.", klasse="ikke_laest", n=ny()) == []


def test_helaarsspand_er_ikke_forkortet():
    assert "forkortet_aarsspand" not in g("1801-1803")


def test_parentes_og_og():
    assert "parentes" in g("6 (5) Mar. 1801")
    assert "to_aarstal_og" in g("1801 og 1802")
    assert "to_aarstal_og" in g("1801 kar-\nog 1802")
    assert g("5 Mar. 1801") == []

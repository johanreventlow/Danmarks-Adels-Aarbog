"""Tests for vielser_klassisk.py — kun opdigtede personer og datoer (repoet er offentligt)."""
from __future__ import annotations

import json

import pytest

import vielser_klassisk as vk


def felter(tekst: str) -> list[tuple]:
    return [(v["nr"], v["betegnelse"], v["vielsesaar"], v["foedt"], v["doedsaar"]) for v in vk.vielser(tekst)]


@pytest.mark.parametrize("tekst,forventet", [
    ("Per, f. 1840 † 1899. Gift 4 Maj 1870 i Testby m. Else Fiktiv (F.: Bo F. † 1801 og Ida Prøve), f. 2 Juni 1850 i "
     "Testby † 1911 smst. — Børn: Tredje Slægtled I.", [(1, "Else Fiktiv", 1870, 1850, 1911)]),
    ("Per. Gift 1° 1870 m. Else Fiktiv, f. 1850 † 1880, 2° 1882 m. Eva Digt, f. 1860. — Datter:",
     [(1, "Else Fiktiv", 1870, 1850, 1880), (2, "Eva Digt", 1882, 1860, None)]),
    ("Karen; g. 1680 m. Kaptajn Jens Vidne † 1700; 2° m. Major Test til Testgaard.",
     [(1, "Kaptajn Jens Vidne", 1680, None, 1700), (2, "Major Test til Testgaard", None, None, None)]),
    ("Ole † 1650; 1602 g. m. Ane Eksempel † 1660. — Børn:", [(1, "Ane Eksempel", 1602, None, 1660)]),
    ("Karen, g. sst. 1690 m. Jens Vidne.", [(1, "Jens Vidne", 1690, None, None)]),
    ("Per. Gift 1811 med Else Fiktiv, f. 1786.", [(1, "Else Fiktiv", 1811, 1786, None)]),
    ("Per, f. 1870; eft. 1918 g. m. Else Fiktiv.", [(1, "Else Fiktiv", None, None, None)]),
    ("Per, f. 1870; o. 1918 g. m. Else Fiktiv.", [(1, "Else Fiktiv", None, None, None)]),
    ("Per † 1918 g. m. Else Fiktiv.", [(1, "Else Fiktiv", None, None, None)]),
    ("Per. Gift 1905 i Testby (rettere 1930) m. Else Fiktiv.", [(1, "Else Fiktiv", None, None, None)]),
    ("Per. Gift 1925 m. Else Fiktiv, Datter af Bo Fiktiv, f. 1860.", [(1, "Else Fiktiv, Datter af Bo Fiktiv", 1925, None, None)]),
    ("Per. Gift 1905 i Testby (T. K.) m. Else Fiktiv, f. 1880 (R*). [T.]", [(1, "Else Fiktiv", 1905, 1880, None)]),
    ("Per, f. 1900.", []),
])
def test_vielser(tekst, forventet):
    assert felter(tekst) == forventet


def test_parenteser_er_ikke_aegtefaellens_egne_oplysninger():
    v, = vk.vielser("Karen, g. 1920 m. Jens Vidne (g. 1° 1910 m. Ida Prøve, f. 1890 † 1918, 2° 1919 m. Eva Digt) (D.A.A. 1931, 1).")
    assert (v["betegnelse"], v["foedt"], v["doed"]) == ("Jens Vidne", None, False)


def test_uafsluttet_parentes_meldes_og_goer_ingen_doed():
    v, = vk.vielser("Per. Gift 1930 m. Eva Digt, f. 1910 (g. 2° 1940 m. Jens Vidne † 1950. — Datter:")
    assert v["uafsluttet_parentes"] and not v["doed"] and v["foedt"] is None and v["sen_foedsel"]


@pytest.mark.parametrize("post,far_doed,forventet", [
    ("Per. Gift 1900 m. Eva Digt, f. 1880 † 1945.", None, "doed_i_bogen"),
    ("Per. Gift 1940 m. Eva Digt, f. 1910 † 1945.", None, "doedskors_skal_ses"),   # korset kan være en andens
    ("Per. Gift 1935 m. Eva Digt, f. 1910, Enke efter Jens Vidne † 1933.", None, "doedskors_skal_ses"),
    ("Per. Gift 1935 m. Eva Digt, f. 1910. † 1946 i Testby.", None, "doedskors_skal_ses"),
    ("Karen, f. 1912 g. m. Jens Vidne.", None, "mulig_nulevende"),            # fødselsåret er ikke vielsesåret
    ("Per, f. 1880, 1910 Amtmand—†, 1918 Kammerherre † 1950. Gift m. Eva Digt.", None, "mulig_nulevende"),
    ("Per. Gift m. Eva Digt, f. efter 1900.", None, "mulig_nulevende"),
    ("Per. Gift 1940 m. Eva Digt, f. 1906.", None, "foedt_senest_graense"),
    ("Per. Gift 1918 m. Eva Digt, f. 1930 i Testby (?).", None, "mulig_nulevende"),
    ("Per. Gift 1918 m. Eva Digt, født 1930.", None, "mulig_nulevende"),
    ("Per. Gift 1918 m. Eva Digt (F.: Bo Digt, Læge), f. 1930 (?).", None, "mulig_nulevende"),
    ("Per. Gift 1918 m. Eva Digt (F.: Bo Digt), f. 1930 (?).", None, "mulig_nulevende"),
    ("Per. Gift 1918 m. Eva Digt (g. 2° 1950 m. Bo Prøve), f. 1930 (?).", None, "mulig_nulevende"),
    ("Per. Gift 1940 m. Eva Digt, en Datter af Bo Digt, f. 1860.", None, "mulig_nulevende"),
    ("Per, f. 1890 † 1918. Gift m. Eva Digt, f. 1925, formentlig.", None, "mulig_nulevende"),
    ("Per, f. 1890 † efter 1918. Gift m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, f. 1890 † 1918 (rettere 1948). Gift m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, f. 1890 † 1918? Gift m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, f. 1890 † 1918. Vistnok gift 1905 m. Eva Digt.", None, "mulig_nulevende"),
    ("Per. Gift 1920 m. Eva Digt, f. 1907.", None, "mulig_nulevende"),        # fødselsåret går forud for vielsesåret
    ("Per. Gift 1920 m. Eva Digt.", None, "voksen_ved_vielsen"),
    ("Per. Gift 1921 m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, f. 1880 † 1920. Gift m. Eva Digt.", None, "hovedpersonens_levetid"),
    ("Per, f. 1826. Gift m. Eva Digt.", None, "hovedpersonens_levetid"),
    ("Per, f. 1827 † 1921. Gift m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, f. 1880. Gift m. Eva Digt (F.: Bo D. † 1890).", None, "mulig_nulevende"),
    ("Per, f. 1860 † 1900, ca. 1925 g. m. Eva Digt.", None, "mulig_nulevende"),        # et årstal efter døden: et af dem er en andens
    ("Per, f. 1860 † 1900; g. ca. 1925 m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, f. 1820, ca. 1925 g. m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, f. 1820; g. ca. 1945 m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, ca. 1945 g. m. Eva Digt.", 1800, "mulig_nulevende"),
    ("Per, f. 1860 † 1900; g. 1905 m. Eva Digt.", None, "mulig_nulevende"),
    ("Per, f. 1890 † 1960; g. 1825 m. Eva Digt.", None, "mulig_nulevende"),            # trykfejl for 1925
    ("Per, f. 1860 † 1900, bis. 1901. Gift 1885 m. Eva Digt.", None, "voksen_ved_vielsen"),
    ("Karen, g. m. Jens Vidne.", 1800, "foraelderens_levetid"),
    ("Karen, g. m. Jens Vidne.", 1826, "mulig_nulevende"),
    ("Karen, g. m. Jens Vidne.", None, "mulig_nulevende"),
])
def test_status_er_fail_closed(post, far_doed, forventet):
    v, = vk.vielser(post)
    assert vk.status(v, vk.hovedpersonens_aar(post), far_doed, vk.egen_tekst(post)) == forventet


@pytest.mark.parametrize("tekst", [
    "Per. Gift 1910 m. Else Fiktiv † 1930; g. 1935 m. Eva Digt, f. 1910.",
    "Per. Gift 1910 m. Else Fiktiv † 1930, 2. Gang 1935 m. Eva Digt.",
    "Per. Gift 1° 1910 m. Else Fiktiv † 1930; 2°1935 m. Eva Digt.",
    "Per. Gift 1° 1910 m. Else Fiktiv † 1930. — Børn: Tredje Slægtled I. — 2° 1935 m. Eva Digt.",
])
def test_tabt_vielse_goer_posten_ulaest(tekst):
    assert vk.opgoer([{"adresse": "A", "tekst": tekst}])["rapport"]["ulaeste"] == ["A"]


def test_stort_g_er_ogsaa_en_vielse():
    assert felter("Per. G. 1935 m. Eva Digt.") == [(1, "Eva Digt", 1935, None, None)]


def test_uafsluttet_parentes_foer_vielsen_meldes(tmp_path):
    poster = [{"adresse": "A", "tekst": "Per (kaldet Bo, f. 1905. Gift 1935 m. Eva Digt, f. 1910."}]
    assert vk.opgoer(poster)["rapport"]["uafsluttede_parenteser"] == ["A"]
    kilde = tmp_path / "p.json"
    kilde.write_text(json.dumps(poster), encoding="utf-8")
    assert vk.main([str(kilde)]) == 1


@pytest.mark.parametrize("linje", ["Børn (?): Andet", "Børn?: Andet", "børn: Andet", "Børn : Andet", "Børn af 1. Ægteskab: Andet", "Børn (af 1. Ægteskab): Andet",
                                   "Barn: Andet", "Sønnen: Andet"])
def test_boernelinjens_andre_former(linje):
    assert vk.opgoer([{"adresse": "A", "tekst": f"Per og Else. {linje} Slægtled."}])["rapport"]["boern_uden_vielse"] == ["A"]


def test_forælder_uden_vielse_og_boernelinje_meldes():
    poster = [{"adresse": "A", "tekst": "Per og Else.", "foraelder": None}, {"adresse": "B", "tekst": "Ib.", "foraelder": "A"}]
    assert vk.opgoer(poster)["rapport"]["boern_uden_vielse"] == ["A"]


def test_et_embedsaar_foer_vielsen_er_ikke_vielsens_aar():
    for skel in (". ", ". — ", " — "):
        assert felter(f"Per, f. 1890, Ejer af Prøvegaard, 1918{skel}Gift m. Eva Digt.")[0][2] is None
    assert felter("Per, 1602 g. m. Eva Digt.")[0][2] == 1602


def test_boern_uden_vielsesord_meldes(tmp_path):
    poster = [{"adresse": "A", "tekst": "Per Prøve og Else Fiktiv. Søn: Andet Slægtled."}, {"adresse": "B", "tekst": "Ole. Gift 1900 m. Eva Digt. — Børn:"},
              {"adresse": "C", "tekst": "Ida Prøve."}]
    r = vk.opgoer(poster)["rapport"]
    assert (r["boern_uden_vielse"], r["ulaeste"]) == (["A"], [])
    kilde = tmp_path / "p.json"
    kilde.write_text(json.dumps(poster), encoding="utf-8")
    assert vk.main([str(kilde)]) == 1


def test_facit_binder_indholdet_og_ikke_kun_antal():
    def sha(navn):
        return vk.opgoer([{"adresse": "A", "tekst": f"Per. Gift 1900 m. {navn}."}])["rapport"]["vielser_sha256"]
    assert sha("Eva Digt") != sha("Ida Digt")


def test_cli_melder_ulaeste_og_skriver_kun_antal(tmp_path, capsys):
    kilde, ud, facit = (tmp_path / n for n in ("p.json", "ud.json", "f.json"))
    poster = [{"adresse": "A.1.-.U", "tekst": "Ole † 1700. Gift 1680 m. Ane Eksempel. — Datter:", "foraelder": None},
              {"adresse": "A.2.-.U", "tekst": "Karen, g. m. Jens Vidne.", "foraelder": "A.1.-.U"}]
    kilde.write_text(json.dumps(poster), encoding="utf-8")
    assert vk.main([str(kilde), "--ud", str(ud)]) == 0
    out = capsys.readouterr().out
    assert "Vidne" not in out and json.loads(out)["status"] == {"foraelderens_levetid": 1, "voksen_ved_vielsen": 1}
    assert ud.stat().st_mode & 0o777 == 0o600
    facit.write_text(out, encoding="utf-8")
    assert vk.main([str(kilde), "--facit", str(facit)]) == 0
    facit.write_text("{}", encoding="utf-8")
    assert vk.main([str(kilde), "--facit", str(facit)]) == 1
    poster[1]["tekst"] = "Karen, gift 1690."                              # en vielse uden ægtefælle er ulæst
    kilde.write_text(json.dumps(poster), encoding="utf-8")
    assert vk.main([str(kilde)]) == 1

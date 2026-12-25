"""Tests for doedsliste_parser.py.  Alle personer og slægter er opdigtede."""
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import doedsliste_parser as dp

GAMMEL = """#pdfside 5
**DØDSLISTE**
(Navnene på de afdøde anføres nedenfor slægt for slægt).
**Prøve**, Prøve-Holm, II linie.
Død 3. maj 1998: Fru {sp:Karen} Marie grevinde P.-H., født Test-
sen, f. 4. juni 1910, skilt.
Død .. 1997. {sp:Ole} P., f. 1. jan. 1920 i Testby.
#pdfside 6
**von Holm**.
Død o. 1965: Frk. {sp:Ida} v. H.
"""
NY = """#pdfside 9
**Prøve**
II linje, Prøve-Holm
†...2001: {sp:Bo} P., * 2. febr. 1930.
**Holm** † 5. okt.2002: Else (Lis) H, 8. maj 1931.
† 7. juni 1998: {sp:Karen} Marie Holm, født P., * 4. juni 1910
† 1. dec. 2007: {sp:Karen} Sofie H., født Lund, * 4. juni 1910.
† før 1968: {sp:Per} H., f. Berg, * 32. okt. 1901.
"""


def test_poster_i_begge_tryk():
    a, u = dp.parse(GAMMEL, "a")
    assert u == [] and [(p["slaegt"], p["gren"], p["side"]) for p in a] == [
        ("Prøve", "Prøve-Holm, II linie", 5), ("Prøve", "Prøve-Holm, II linie", 5), ("von Holm", None, 6)]
    k = a[0]
    assert (k["navn"], k["kaldenavn"], k["titel"], k["stand"], k["foedenavn"], k["skilt"]) == (
        "Karen Marie P.-H", "Karen", "grevinde", "Fru", "Testsen", True)
    assert (k["doed"]["min"], k["foedt"]["min"]) == ("1998-05-03", "1910-06-04")
    assert (a[1]["doed"]["min"], a[1]["doed"]["max"], a[1]["note"]) == ("1997-01-01", "1997-12-31", "i Testby")
    assert a[2]["doed"] == {"raa": "o. 1965", "min": None, "max": None} and a[2]["foedt"] is None

    b, u = dp.parse(NY, "b")
    assert u == [] and [(p["slaegt"], p["gren"]) for p in b][:2] == [("Prøve", "II linje, Prøve-Holm"), ("Holm", None)]
    assert (b[1]["doed"]["min"], b[1]["foedt"]["min"]) == ("2002-10-05", "1931-05-08")   # stjernen mangler i trykket
    assert (b[4]["doed"]["max"], b[4]["foedenavn"], b[4]["foedt"]["min"]) == ("1967-12-31", "Berg", None)


def test_samme_person_faar_et_nummer_men_ikke_en_navnesoester():
    poster = dp.parse(GAMMEL, "a")[0] + dp.parse(NY, "b")[0]
    dp.nummerer(poster)
    karen = [p["person"] for p in poster if p.get("kaldenavn") == "Karen"]
    assert karen[0] == karen[1] != karen[2]
    assert [(k, p["tekstlinje"]) for k, p in dp.afvigelser(poster)] == [
        ("DOEDSDATO_ULAEST", 10), ("TO_DOEDSDATOER", 6), ("FOEDSELSDATO_ULAEST", 8)]


@pytest.mark.parametrize("linje", ["† 3. maj 1998", "noget helt andet"])
def test_linje_der_ikke_kan_laeses_meldes(tmp_path, capsys, linje):
    f = tmp_path / "v.txt"
    f.write_text(f"**Holm**\nII linje\n{linje}\n", encoding="utf-8")
    assert dp.main([f"a={f}", "--ud", str(tmp_path / "ud.json")]) == 1
    ud = capsys.readouterr().out
    assert "ULAEST a tekstlinje=3" in ud and "Holm" not in ud
    assert json.loads((tmp_path / "ud.json").read_text()) == []

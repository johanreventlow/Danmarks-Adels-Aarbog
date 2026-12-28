"""Tests for vielser_uden_navn.py — kun opdigtede navne (repoet er offentligt)."""
from __future__ import annotations

import json
import stat

import pytest

import relation_persona_extract_v3 as v3
import vielser_uden_navn as vun
from test_relation_persona_extract_v3 import row

SHA = "#" + "a" * 64


def raekker(*vielser, form="klassisk"):
    """Rækkefilen, som den er før hovedgodkendelsen: hovedpersonen har ingen accepteret identitet, så principal_ok er falsk."""
    r = [{**row(t, raw, principal=None, key=f"k{i}"), "principal_ok": False, "record_key": f"I-{i}"} for i, (t, raw) in enumerate(vielser, 1)]
    return {"deceased_cutoff_year": 1906, "rows": r, **({"vielsesform": form} if form else {})}


BOG = [("Gift 1860 m. Else Baronesse von der Prøve, f. 1840", "Else Baronesse von der Prøve"),
       ("Gift 1860 m. Else Prinsesse af Prøve, f. 1840", "Else Prinsesse af Prøve"),
       ("Gift 1860 m. N. N. Prøve", "N. N. Prøve"), ("Gift 1860 m. Else (Ilse) Prøve", "Else (Ilse) Prøve")]
VIELSER = {f"k{i}": f"0000000{i}-0000-4000-8000-000000000000{SHA}" for i in range(1, 5)}


def test_kun_vielser_uden_laesbart_navn():
    assert vun.parkerede(raekker(*BOG)) == [("k2", "I-2", "titel_i_navn"), ("k3", "I-3", "navn_uklart"), ("k4", "I-4", "navn_uklart")]


def test_samme_svar_som_udtraekket_giver_bagefter():
    """Udtrækket kører samme regel, når hovedpersonen har fået en person."""
    v = raekker(*BOG)
    bagefter = [v3.navneregel(v)({**r, "principal_ok": True, "principal_person_id": 7}, 1906, text_form="raw")["tok"] for r in v["rows"]]
    foer = {ik for ik, *_ in vun.parkerede(v)}
    assert [r["interpretation_key"] in foer for r in v["rows"]] == [t not in ("S", "D", "N") for t in bagefter]


@pytest.mark.parametrize("fejl", [{"supporting_count": 2}, {"marriage_ordinal": None}, {"marriage_ordinal": 2, "raw": "1° 1860 m. Else Prøve"}])
def test_en_grund_uden_for_navnet_stopper(fejl):
    v = raekker(("Gift 1° 1860 m. Else Prøve, f. 1840", "Else Prøve"))
    v["rows"][0].update(fejl)
    with pytest.raises(ValueError, match="handler om navnet: I-1"):
        vun.parkerede(v)


def test_andre_praedikater_springes_over():
    v = raekker(*BOG)
    for r in v["rows"]:
        r["predicate"] = "relation.child"
    assert vun.parkerede(v) == []


def test_filen(tmp_path, capsys):
    skriv = lambda n, x: (tmp_path / n).write_text(json.dumps(x), encoding="utf-8") and str(tmp_path / n)  # noqa: E731
    andre = [{"praedikat": "samme_person", "record_key": "I-1", "valg": "post:II-1", "begrundelse": "Se S. 1."},
             {"praedikat": "aegteskab", "record_key": VIELSER["k3"], "valg": "nn", "begrundelse": "Bogen kender hende ikke."}]
    argv = ["--v3-input", skriv("v3.json", raekker(*BOG)), "--vielser", skriv("vielser.json", VIELSER), "--erklaeringer", skriv("andre.json", andre), "--ud", str(tmp_path / "ud.json")]
    assert vun.main(argv) == 0
    ud = json.loads((tmp_path / "ud.json").read_text(encoding="utf-8"))
    assert ud[:2] == andre and [(e["record_key"], e["valg"]) for e in ud[2:]] == [(VIELSER["k2"], "uden_navn"), (VIELSER["k4"], "uden_navn")]   # svaret i hånden (k3) står
    assert stat.S_IMODE((tmp_path / "ud.json").stat().st_mode) == 0o600
    ud = capsys.readouterr().out
    assert json.loads(ud)["vielser_uden_navn"] == 2 and "Prøve" not in ud


def test_filer_fra_to_importer_stopper():
    with pytest.raises(ValueError, match="I-2"):
        vun.erklaeringer(vun.parkerede(raekker(*BOG)), {"k1": VIELSER["k1"]})


def test_navn_i_parentes_kraever_et_svar_i_haanden():
    """»(gift 2° m. Per Digt)« er som regel ægtefællens andet ægteskab; et automatisk »uden navn« ville gøre det til personens."""
    v = raekker(("Gift 1° 1860 m. Else Prøve (gift 2° 1870 m. Per Digt)", "Per Digt"))
    v["rows"][0]["marriage_ordinal"] = 2
    parkeret = vun.parkerede(v)
    assert parkeret == [("k1", "I-1", "navn_i_parentes")]
    with pytest.raises(ValueError, match="parentes.*I-1 " + VIELSER["k1"][:8]):
        vun.erklaeringer(parkeret, VIELSER)
    svar = {"praedikat": "aegteskab", "record_key": VIELSER["k1"], "valg": "disposition", "begrundelse": "Læst i bogen."}
    assert vun.erklaeringer(parkeret, VIELSER, [svar]) == []
    with pytest.raises(ValueError, match="parentes"):
        vun.erklaeringer(parkeret, VIELSER, [{**svar, "praedikat": "vielse_konfidens"}])


def test_et_svar_paa_posten_gaelder_i_enhver_base(tmp_path, capsys):
    """Vielsens nøgle er en ny i hver import; det samme svar skal kunne bruges i prøven og i prod."""
    v = raekker(("Gift 1° 1860 m. Else Prøve (gift 2° 1870 m. Per Digt)", "Per Digt"))
    v["rows"][0]["marriage_ordinal"] = 2
    skriv = lambda n, x: (tmp_path / n).write_text(json.dumps(x), encoding="utf-8") and str(tmp_path / n)  # noqa: E731
    svar = [{"praedikat": "aegteskab", "record_key": "I-1", "valg": "uden_navn", "begrundelse": "Læst i bogen."}]
    for noegle in ("1" * 8, "2" * 8):
        vielse = f"{noegle}-0000-4000-8000-000000000000{SHA}"
        argv = ["--v3-input", skriv("v3.json", v), "--vielser", skriv("vielser.json", {"k1": vielse}), "--erklaeringer", skriv("svar.json", svar), "--ud", str(tmp_path / "ud.json")]
        assert vun.main(argv) == 0
        assert json.loads((tmp_path / "ud.json").read_text(encoding="utf-8")) == [{**svar[0], "record_key": vielse}]


@pytest.mark.parametrize("parkeret", [[], [("k1", "I-1", "navn_uklart")], [("k1", "I-1", "navn_i_parentes"), ("k2", "I-1", "navn_i_parentes")]])
def test_et_svar_paa_posten_kraever_netop_en_vielse(parkeret):
    with pytest.raises(ValueError, match="netop én"):
        vun.med_vielsesnoegle([{"praedikat": "aegteskab", "record_key": "I-1", "valg": "uden_navn", "begrundelse": "x"}], parkeret, VIELSER)

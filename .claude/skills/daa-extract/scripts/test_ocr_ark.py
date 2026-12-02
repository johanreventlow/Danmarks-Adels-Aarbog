"""Tests for ocr_ark.py — kun opdigtede linjer (repoet er offentligt)."""
from __future__ import annotations

import ocr_ark as oa


def test_segmenter_og_synlig():
    assert oa.synlig("1. {sp:Ole} {spk:Bo}, **Hans Børn:**") == "1. Ole Bo, Hans Børn:"
    seg = oa.segmenter("x {sp:Ole}")
    assert [s for _, s in seg] == [None, None, "sp", "sp", "sp"]


def test_vis_diplomatisk_markering_inde_i_spatiering():
    h = oa.vis_diplomatisk("1. {sp:Ole} † 3", {3, 7})
    assert h == '1. <span class="sp"><mark>O</mark>le</span> <mark>†</mark> 3'


def test_afvigende_tegn_ignorerer_spatiering():
    """OCR-lagets »O l e t« mod »{sp:Ole} †«: kun korset afviger, ikke bogstaverne."""
    linje = "1. {sp:Ole} † 3"
    mark = oa.afvigende_tegn(linje, ["1. O l e t 3"])
    assert [oa.synlig(linje)[i] for i in sorted(mark)] == ["†"]


def test_laesninger_grupperer_pr_noegle_og_foretraekker_modelform():
    ls = oa.laesninger({"abbyy": "1. O l e t 3", "m1": "1. {sp:Ole} † 3", "m2": "1. {sp:Ole} † 3"})
    assert len(ls) == 2
    model = next(l for l in ls if "m1" in l["vidner"])
    assert model["vidner"] == ["m1", "m2"] and model["tekst"] == "1. {sp:Ole} † 3"
    ens = oa.laesninger({"abbyy": "O l e f.", "m1": "{sp:Ole} f."})
    assert len(ens) == 1 and ens[0]["tekst"] == "{sp:Ole} f."


def test_laesninger_manglende_linje():
    ls = oa.laesninger({"m1": "alfa", "m2": None})
    assert {l["tekst"] for l in ls} == {"alfa", ""}


def _r(klasse, kat, m1, m2="", abbyy=""):
    return {"klasse": klasse, "kategorier": kat, "linjer": {"m1": m1, "m2": m2 or m1, "abbyy": abbyy}}


def test_triage():
    assert oa.triage(_r("enige", [], "x")) == "enige"
    assert oa.triage(_r("enige", [], "f. ⟨?1801⟩", abbyy="f. 1801")) == "kort"
    assert oa.triage(_r("modeller_mod_abbyy", ["kors"], "† 1801", abbyy="t 1801")) == "auto"
    assert oa.triage(_r("modeller_mod_abbyy", ["kors", "tegnsaetning"], "† 1801:", abbyy="t 1801;")) == "auto"
    # cifre eller bogstaver mod OCR-laget, et tvivlstegn eller uenige modeller → kort
    assert oa.triage(_r("modeller_mod_abbyy", ["cifre"], "1801", abbyy="1807")) == "kort"
    assert oa.triage(_r("modeller_mod_abbyy", ["kors"], "† ⟨?1801⟩", abbyy="t 1801")) == "kort"
    assert oa.triage(_r("flertal", ["bogstaver"], "Maj", "Mai", "Maj")) == "kort"
    assert oa.triage({"klasse": "linje_mangler", "kategorier": [], "linjer": {"m1": "x", "abbyy": None}}) == "kort"


def test_laesninger_forskellig_markering_giver_to_laesninger():
    ls = oa.laesninger({"m1": "3. {spk:Ole} {sp:Hans}", "m2": "3. {sp:Ole Hans}", "abbyy": "3. O l e H a n s"})
    assert len(ls) == 2
    assert ls[0]["vidner"] == ["m1", "abbyy"] and ls[1]["vidner"] == ["m2"]


def test_triage_fornuftstjek_og_form_giver_kort():
    r = {"klasse": "enige", "kategorier": [], "tjek": ["nummer_spring"], "linjer": {"m1": "4. x", "abbyy": "4. x"}}
    assert oa.triage(r) == "kort"
    assert oa.triage({**r, "klasse": "form", "tjek": []}) == "kort"


def test_guld_udvalg_fast_og_uden_dubletter():
    pulje = [(f"s1-r{i}", {"nr": i, "linjer": {"m1": f"linje {i}" + (" † 1801" if i % 3 else ""), "abbyy": "x"}})
             for i in range(30)]
    a = oa.guld_udvalg(pulje, 10)
    assert a == oa.guld_udvalg(pulje, 10)
    assert len({kid for kid, _ in a}) == 10
    assert len(oa.guld_udvalg(pulje, 99)) == 30


def test_guld_udvalg_uvaegtet_er_ligefordelt():
    """Uvægtet: linjer med og uden cifre trækkes lige ofte (vægtet foretrækker cifre)."""
    pulje = [(f"s1-r{i}", {"nr": i, "linjer": {"m1": f"linje {'1801' if i % 2 else 'tekst'}", "abbyy": "x"}})
             for i in range(400)]
    med_cifre = lambda valg: sum("1801" in r["linjer"]["m1"] for _, r in valg)
    assert 70 <= med_cifre(oa.guld_udvalg(pulje, 160, "s", vaegtet=False)) <= 90
    assert med_cifre(oa.guld_udvalg(pulje, 160, "s", vaegtet=True)) > 100


def test_byg_html_ingen_forudfyldning_og_fast_hash():
    kort = [{"id": "s1-r0", "side": 1, "klasse": "flertal", "kategorier": ["cifre"], "billede": None,
             "muligheder": [{"valg": "a", "tekst": "f. 1801", "html": "f. 1801"},
                            {"valg": "b", "tekst": "f. 1807", "html": "f. 1807"}]}]
    h1, sha1 = oa.byg_html(kort, "Test")
    h2, sha2 = oa.byg_html(kort, "Test")
    assert sha1 == sha2 and h1 == h2
    assert "checked" not in h1.split("<script>")[0]
    assert "vidner" not in h1  # kilden bag hver læsning står kun i nøglefilen

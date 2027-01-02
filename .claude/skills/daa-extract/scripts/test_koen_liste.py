"""Reglen for læst køn (tools/koen/koen_fordeling.py).  Alle navne er opdigtede."""
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools/koen"))
import koen_fordeling as regel  # noqa: E402


def P(noegle, navn, koen="mand", ord_=True, lever=False):
    return {"noegle": noegle, "fornavn": regel.fornavn(navn), "koen": koen, "af_bogens_ord": ord_, "kan_leve": lever}


def test_bogens_ord_er_nok():
    assert regel.fordel([P("a", "Prøvemand")]) == {"a": ("mand", "bogens ord")}


def test_fornavn_kraever_en_anden_med_bogens_ord():
    gaet = P("b", "Prøvemand Carl", ord_=False)
    assert regel.fordel([P("a", "Prøvemand"), gaet])["b"][0] == "mand"
    assert regel.fordel([gaet])["b"][0] is None
    # To gæt støtter ikke hinanden.
    assert {v[0] for v in regel.fordel([gaet, P("c", "Prøvemand", ord_=False)]).values()} == {None}


def test_stoette_fra_en_anden_bog_kommer_ikke_med_i_svaret():
    assert regel.fordel([P("b", "Digtina", "kvinde", ord_=False)], [P("x", "Digtina", "kvinde")]) == {"b": ("kvinde", "fornavnet findes hos en anden med samme køn")}


def test_samme_fornavn_hos_det_andet_koen_saetter_ingen():
    ud = regel.fordel([P("a", "Prøve"), P("b", "Prøve", "kvinde"), P("c", "Prøve", ord_=False)])
    assert {v[0] for v in ud.values()} == {None}


def test_mulig_nulevende_saettes_aldrig():
    assert regel.fordel([P("a", "Prøvemand", lever=True), P("b", "Prøvemand")])["a"] == (None, "kan være nulevende")


def test_ugyldig_post_stopper():
    for poster in ([P("a", "Prøve", "ukendt")], [P("a", "Prøve"), P("a", "Prøve")]):
        with pytest.raises(ValueError, match="KOEN_POST_UGYLDIG"):
            regel.fordel(poster)


def test_post_uden_fornavn_stoettes_ikke():
    assert regel.fordel([P("a", "", ord_=False), P("b", "", ord_=True)])["a"][0] is None

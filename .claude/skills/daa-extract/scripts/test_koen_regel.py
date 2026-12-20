"""Tests for 7b L1b Task 10: koen_regel (køn for importens personer) og byg_koen_rule (B12, B35). Alle data er opdigtede."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import build_import_manifest as bim  # noqa: E402
import koen_regel as kr  # noqa: E402

PROFIL = {"source_id": -990061}
K1 = "11111111-1111-4111-8111-111111111111"
K2 = "22222222-2222-4222-8222-222222222222"
K3 = "33333333-3333-4333-8333-333333333333"
#: Delt med SQL-gruppen koen (tests/sql/test-import-rygrad.sql): samme lister, samme foldning (B35c).
ORD = json.loads((HER.parents[3] / "tests" / "sql" / "import-kontrol" / "koen-ord.json").read_text(encoding="utf-8"))


def _kilde(art, noegle, vaerdi, **felter):
    k = {"art": art, "noegle": noegle, "vaerdi": vaerdi, "status": "proposed",
         "praedikat": "person.title" if art == "titelord" else "relation.child", "vaerdi_form": "streng",
         "skrevet_af_importen": True}
    k.update(felter)
    return k


def test_datter_giver_kvinde():
    r = kr.koen([_kilde("boerneklausul", "b-1", "Datter")])
    assert r == {"koen": "kvinde", "kilder": [{"art": "boerneklausul", "noegle": "b-1"}]}
    assert kr.koen([_kilde("boerneklausul", "b-2", "døtre")])["koen"] == "kvinde"
    assert kr.koen([_kilde("boerneklausul", "b-3", "Søn")])["koen"] == "mand"
    assert kr.koen([_kilde("boerneklausul", "b-4", "sønner")])["koen"] == "mand"


def test_titelord():
    r = kr.koen([_kilde("titelord", K1, "Væbner")])
    assert r == {"koen": "mand", "kilder": [{"art": "titelord", "noegle": K1}]}
    assert kr.koen([_kilde("titelord", K1, "komtesse")])["koen"] == "kvinde"
    for ord_ in ("komtesse", "baronesse", "frøken", "fru", "enke"):
        assert kr.koen([_kilde("titelord", K1, ord_)])["koen"] == "kvinde"
    for ord_ in ("greve", "baron", "ridder", "væbner"):
        assert kr.koen([_kilde("titelord", K1, ord_)])["koen"] == "mand"


def test_modpart():
    r = kr.koen([_kilde("modpart", "m-1", "hustru")])
    assert r == {"koen": "kvinde", "kilder": [{"art": "modpart", "noegle": "m-1"}]}
    assert kr.koen([_kilde("modpart", "m-2", "ægtemand")])["koen"] == "mand"


def test_uenige_kilder_kort():
    assert kr.koen([_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "fru")]) == {"kort": "uenig"}
    assert kr.koen([_kilde("titelord", K1, "greve"), _kilde("boerneklausul", "b-1", "datter")]) == {"kort": "uenig"}


def test_ingen_kilde_kort():
    assert kr.koen([]) == {"kort": "ingen_kilde"}
    # Et ord uden for den lukkede liste er intet signal (fail-closed), også blandt flere kilder.
    assert kr.koen([_kilde("titelord", K1, "hofjægermester")]) == {"kort": "ingen_kilde"}
    assert kr.koen([_kilde("titelord", K1, "hofjægermester"), _kilde("titelord", K2, "greve")])["koen"] == "mand"


def test_enige_kilder_samles_sorteret_uden_dubletter():
    r = kr.koen([_kilde("titelord", K2, "fru"), _kilde("titelord", K1, "enke"), _kilde("titelord", K2, "fru")])
    assert r["koen"] == "kvinde"
    assert r["kilder"] == [{"art": "titelord", "noegle": K1}, {"art": "titelord", "noegle": K2}]
    assert all(set(k) == {"art", "noegle"} for k in r["kilder"])  # ingen bogtekst (vaerdi) i resultatet


def test_ukendt_art_er_kort():
    assert kr.koen([_kilde("andet", "x", "greve")]) == {"kort": "ukendt_art"}


@pytest.mark.parametrize("aendring", [
    {"noegle": ""},
    {"vaerdi": 5},
    {"vaerdi": None},
])
def test_ugyldig_kilde_er_kort(aendring):
    k = _kilde("titelord", K1, "greve")
    k.update(aendring)
    assert kr.koen([k]) == {"kort": "ugyldig_kilde"}


# --- Delt liste (B35c): Python og serveren giver samme svar ---------------------------------------------------------------

def test_lister_er_de_delte():
    assert {k: sorted(v) for k, v in kr.TITELORD_KOEN_GRUPPER.items()} == {k: sorted(v) for k, v in ORD["titelord"].items()}
    assert {k: sorted(v) for k, v in kr.BOERNEKLAUSUL_GRUPPER.items()} == {k: sorted(v) for k, v in ORD["boerneklausul"].items()}
    assert {k: sorted(v) for k, v in kr.MODPART_GRUPPER.items()} == {k: sorted(v) for k, v in ORD["modpart"].items()}


@pytest.mark.parametrize("tekst,koen", ORD["titelord_giver"])
def test_titelord_giver_delt(tekst, koen):
    assert kr.titelord_koen(tekst) == koen


@pytest.mark.parametrize("tekst", ORD["titelord_giver_ikke"])
def test_titelord_giver_ikke_delt(tekst):
    assert kr.titelord_koen(tekst) is None


def test_foldning_er_ascii_og_hele_ord():
    # Kelvin-tegnet og andre Unicode-foldninger tæller ikke (serverens foldning er ASCII + ÆØÅ).
    assert kr.titelord_koen("Kvinde") is None
    assert kr.titelord_koen("Komtesse") is None  # KELVIN SIGN
    assert kr.titelord_koen("baron") == "mand" and kr.titelord_koen("baronesse") == "kvinde"
    assert kr.titelord_koen("barones") is None


# --- Manifestbyggeren (B35a, B35b, B35f) ----------------------------------------------------------------------------------

NOEGLER = {"persona_key", "koen", "rule", "kilder"}


def _element(kilder=None, persona_key="pk-1", opretter=True, kort_samme=False):
    return {"dependency_class": "koen_rule", "noegle": {"persona_key": persona_key},
            "grundlag": {"persona_key": persona_key, "er_oprettelsespersona": opretter, "kort_samme": kort_samme,
                         "kilder": kilder if kilder is not None else [_kilde("titelord", K1, "komtesse")]}}


def test_lukket_noeglesaet_uden_person_id():
    p = bim.byg_koen_rule(_element(), None, PROFIL)
    assert set(p) == NOEGLER and len(p) == 4
    assert p == {"persona_key": "pk-1", "koen": "kvinde", "rule": "koen-v1",
                 "kilder": [{"art": "titelord", "noegle": K1}]}
    assert "person_id" not in p and "source_id" not in p


def test_kun_verificerbare_arter_udsendes():
    assert bim.KOEN_RULE_ARTER_UDSENDT == ("titelord",)
    # Børneklausul og modpart kan serveren ikke efterprøve i PR 2: de udsendes aldrig, og uden andet belæg er der intet payload.
    assert bim.byg_koen_rule(_element([_kilde("boerneklausul", "b-1", "datter")]), None, PROFIL) is None
    assert bim.byg_koen_rule(_element([_kilde("modpart", "m-1", "hustru")]), None, PROFIL) is None


def test_ikke_udsendt_art_droppes_naar_titelord_giver_samme_koen():
    p = bim.byg_koen_rule(_element([_kilde("boerneklausul", "b-1", "datter"), _kilde("titelord", K1, "fru")]), None, PROFIL)
    assert p["koen"] == "kvinde" and p["kilder"] == [{"art": "titelord", "noegle": K1}]


def test_uenighed_med_ikke_udsendt_art_giver_intet_payload():
    # Den droppede kilde må ikke skjule en konflikt: køn regnes af alle kilder, kun de verificerbare udsendes.
    assert bim.byg_koen_rule(_element([_kilde("boerneklausul", "b-1", "søn"), _kilde("titelord", K1, "fru")]), None, PROFIL) is None


def test_uenige_titelord_giver_intet_payload():
    assert bim.byg_koen_rule(_element([_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "fru")]), None, PROFIL) is None


def test_ingen_kilde_giver_intet_payload():
    assert bim.byg_koen_rule(_element([]), None, PROFIL) is None
    assert bim.byg_koen_rule(_element([_kilde("titelord", K1, "hofjægermester")]), None, PROFIL) is None


def test_kilder_sorteret_og_uden_vaerdi():
    p = bim.byg_koen_rule(_element([_kilde("titelord", K3, "greve"), _kilde("titelord", K1, "baron")]), None, PROFIL)
    assert p["kilder"] == [{"art": "titelord", "noegle": K1}, {"art": "titelord", "noegle": K3}]
    assert json.dumps(p, ensure_ascii=False).find("greve") == -1


@pytest.mark.parametrize("aendring", [
    {"ekstra": 1},
    {"person_id": 1},
    {"persona_key": ""},
])
def test_afviser_grundlag(aendring):
    e = _element()
    e["grundlag"].update(aendring)
    with pytest.raises(bim.ManifestFejl):
        bim.byg_koen_rule(e, None, PROFIL)


@pytest.mark.parametrize("kilder", [
    [_kilde("titelord", "ikke-et-uuid", "greve")],
    [{"art": "titelord", "noegle": K1}],
    [dict(_kilde("titelord", K1, "greve"), ekstra=1)],
    [_kilde("titelord", K1, "greve", vaerdi_form="ukendt")],
    "greve",
])
def test_afviser_kilder(kilder):
    e = _element()
    e["grundlag"]["kilder"] = kilder
    with pytest.raises(bim.ManifestFejl):
        bim.byg_koen_rule(e, None, PROFIL)


def test_afviser_noegle_der_afviger():
    e = _element()
    e["noegle"] = {"persona_key": "anden"}
    with pytest.raises(bim.ManifestFejl):
        bim.byg_koen_rule(e, None, PROFIL)


# --- I1: loftet; I3: byggeren springer over det, serveren afviser ----------------------------------------------------------

def test_loftet_er_delt_med_serveren():
    assert bim.KOEN_RULE_MAKS_KILDER == ORD["maks_kilder"] == 8


def test_ni_enige_kilder_giver_otte_sorteret_efter_noegle():
    noegler = [f"{n:08d}-0000-4000-8000-000000000000" for n in range(9, 0, -1)]
    p = bim.byg_koen_rule(_element([_kilde("titelord", n, "greve") for n in noegler]), None, PROFIL)
    assert len(p["kilder"]) == 8
    assert [k["noegle"] for k in p["kilder"]] == sorted(noegler)[:8]


def test_praecis_otte_kilder_udsendes_alle():
    noegler = [f"{n:08d}-0000-4000-8000-000000000000" for n in range(1, 9)]
    assert len(bim.byg_koen_rule(_element([_kilde("titelord", n, "baron") for n in noegler]), None, PROFIL)["kilder"]) == 8


def test_klyngemedlem_springes_over():
    assert bim.byg_koen_rule(_element(opretter=False), None, PROFIL) is None


def test_kort_samme_springes_over():
    assert bim.byg_koen_rule(_element(kort_samme=True), None, PROFIL) is None


@pytest.mark.parametrize("status", ["rejected", "unresolved"])
def test_afvist_eller_uafgjort_titel_er_intet_signal(status):
    assert bim.byg_koen_rule(_element([_kilde("titelord", K1, "greve", status=status)]), None, PROFIL) is None


def test_afvist_titel_skjuler_ikke_en_brugbar_og_giver_ikke_uenighed():
    p = bim.byg_koen_rule(_element([_kilde("titelord", K1, "greve", status="rejected"), _kilde("titelord", K2, "fru")]), None, PROFIL)
    assert p["koen"] == "kvinde" and p["kilder"] == [{"art": "titelord", "noegle": K2}]


def test_forkert_praedikat_springes_over():
    assert bim.byg_koen_rule(_element([_kilde("titelord", K1, "greve", praedikat="person.name")]), None, PROFIL) is None


def test_objektform_springes_over():
    assert bim.byg_koen_rule(_element([_kilde("titelord", K1, {"raw": "greve"}, vaerdi_form="objekt")]), None, PROFIL) is None


def test_ikke_skrevet_af_importen_springes_over():
    assert bim.byg_koen_rule(_element([_kilde("titelord", K1, "greve", skrevet_af_importen=False)]), None, PROFIL) is None


# --- N1 (B35h): ikke-verificerbare titelkilder indgår i kønsberegningen, men udsendes ikke ------------------------------------

def test_ikke_importeret_accepteret_titel_skjuler_ikke_uenighed():
    kilder = [_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "komtesse", status="accepted", skrevet_af_importen=False)]
    assert bim.byg_koen_rule(_element(kilder), None, PROFIL) is None


def test_objektform_med_raw_skjuler_ikke_uenighed():
    kilder = [_kilde("titelord", K1, "greve"), _kilde("titelord", K2, {"raw": "Komtesse"}, vaerdi_form="objekt")]
    assert bim.byg_koen_rule(_element(kilder), None, PROFIL) is None


def test_enig_ikke_verificerbar_kilde_udsendes_ikke():
    kilder = [_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "baron", skrevet_af_importen=False),
              _kilde("titelord", K3, {"raw": "Ridder"}, vaerdi_form="objekt")]
    p = bim.byg_koen_rule(_element(kilder), None, PROFIL)
    assert p["koen"] == "mand" and p["kilder"] == [{"art": "titelord", "noegle": K1}]


def test_afvist_ikke_verificerbar_kilde_er_stadig_intet_signal():
    kilder = [_kilde("titelord", K1, "greve"), _kilde("titelord", K2, "komtesse", status="rejected", skrevet_af_importen=False)]
    assert bim.byg_koen_rule(_element(kilder), None, PROFIL)["koen"] == "mand"

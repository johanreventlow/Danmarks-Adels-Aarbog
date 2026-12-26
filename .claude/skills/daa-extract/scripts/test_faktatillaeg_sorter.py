"""Tests for 7b L2/L3 opgave 2: faktatillaeg_sorter (hvert forslag til L2, L3, en grund eller talt). Alle data er opdigtede."""
from __future__ import annotations

import json
import random
import sys
from collections import Counter
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import faktatillaeg_sorter as fs  # noqa: E402

REGISTER = json.loads((HER.parent / "references" / "interpretation-predicates.json").read_text(encoding="utf-8"))

#: Planens tabel for de kategorier, der skrives: prædikat -> (slags, leverance, dele).
SKRIVES = {
    "person.title": ("titel", "L2", ()),
    "person.byname": ("tilnavn", "L2", ()),
    "person.floruit": ("floruit", "L2", ()),
    "person.decoration": ("dekoration", "L2", ()),
    "person.burial": ("begravelse", "L2", ("dato", "sted")),
    "person.baptism": ("dåb", "L2", ("dato", "sted")),
    "person.birth": ("fødsel", "L2", ("dato", "sted")),
    "person.death": ("død", "L2", ("dato", "sted")),
    "event.marriage": ("vielse", "L2", ("dato", "sted", "aegtefaelle")),
    "person.estate": ("ejerskab", "L3", ("navn", "sted", "periode")),
    "event.acquisition": ("erhvervelse", "L3", ("navn", "sted", "periode", "maade")),
    "person.office": ("embede", "L3", ("rolle", "navn", "periode")),
    "person.court_office": ("hofembede", "L3", ("rolle", "navn", "periode")),
    "person.rank": ("grad", "L3", ("rolle", "navn", "periode")),
    "person.military_service": ("tjeneste", "L3", ("rolle", "navn", "periode")),
    "event.appointment": ("udnaevnelse", "L3", ("rolle", "navn", "periode")),
    "event.dismissal": ("afsked", "L3", ("rolle", "navn", "periode")),
}
BIOGRAFI = ("person.education", "person.residence", "person.occupation", "event.travel", "person.name_variant")
REDAKTION = ("person.ennoblement", "lineage.adelsnavn")
IKKE_BYGGET = (
    "person.cause_of_death", "person.convent_entry", "event.divorce", "person.birth_name", "person.form_of_address",
    "person.identity", "person.name_part", "person.negation", "person.uncertainty", "person.unknown",
    "person.publication",
)
UDEN_FOR = (
    "person.name", "relation.child", "relation.parent", "relation.marriage", "mention.place", "mention.person",
    "mention.estate", "mention.organisation", "reference.cross_reference", "lineage.introduction",
    "genealogy.generation_header", "heraldry.blazon", "heraldry.description", "image.caption",
)


def _forslag(noegle, praedikat, **felter):
    f = {"noegle": noegle, "version": 1, "praedikat": praedikat, "tekst": "Opdigtet", "status": "proposed",
         "person_id": 1, "fra_importen": True, "post": "rk-1", "observationer": ["o-1"], "har_binding": False}
    f.update(felter)
    return f


def _et(praedikat, **felter):
    return fs.sorter([_forslag("i-1", praedikat, **felter)])


def _raekke(praedikat, **felter):
    r = _et(praedikat, **felter)
    assert r["uden_for_planen"] == {}
    return r["raekker"]["i-1"]


def _talt(praedikat, **felter):
    r = _et(praedikat, **felter)
    assert r["raekker"] == {}
    assert r["uden_for_planen"] == {praedikat: 1}


# --- tabellen ---

def test_hvert_praedikat_i_registret_staar_praecis_en_gang():
    register = [p["predicate"] for p in REGISTER["predicates"]]
    tabel = [p for raekke in fs.TABEL for p in raekke[0]]
    assert [p for p, n in Counter(tabel).items() if n > 1] == []
    assert sorted(tabel) == sorted(register)
    assert sorted(fs.PRAEDIKATER) == sorted(register)


def test_tabellen_er_planens():
    assert sorted(fs.PRAEDIKATER) == sorted((*SKRIVES, *BIOGRAFI, *REDAKTION, *IKKE_BYGGET, *UDEN_FOR))
    for praedikat, (slags, leverance, dele) in SKRIVES.items():
        post = fs.PRAEDIKATER[praedikat]
        assert (post["slags"], post["leverance"], post["dele"]) == (slags, leverance, dele), praedikat
    for praedikat in (*BIOGRAFI, *REDAKTION, *IKKE_BYGGET, *UDEN_FOR):
        post = fs.PRAEDIKATER[praedikat]
        assert (post["slags"], post["leverance"], post["dele"]) == ("andet", None, ()), praedikat


# --- stop, før reglerne ---

@pytest.mark.parametrize("praedikat", ["person.title", "person.name"])
@pytest.mark.parametrize("status", ["opdigtet", "", None])
def test_ukendt_status_stopper_med_koden_alene(praedikat, status):
    with pytest.raises(ValueError) as fejl:
        _et(praedikat, status=status)
    assert str(fejl.value) == "FAKTATILLAEG_STATUS_UKENDT"


@pytest.mark.parametrize("foerste, anden", [
    (("person.title", {}), ("person.title", {})),
    (("person.title", {}), ("person.name", {})),
    (("person.name", {}), ("person.title", {})),
    (("person.title", {"status": "superseded"}), ("person.title", {})),
    (("mention.place", {}), ("mention.place", {})),
])
def test_noegle_to_gange_stopper_med_koden_alene(foerste, anden):
    with pytest.raises(ValueError) as fejl:
        fs.sorter([_forslag("i-1", foerste[0], **foerste[1]), _forslag("i-1", anden[0], **anden[1])])
    assert str(fejl.value) == "FAKTATILLAEG_NOEGLE_DUBLET"


# --- reglerne, i rækkefølge ---

@pytest.mark.parametrize("praedikat", [p for p in SKRIVES if p not in ("person.birth", "person.death")])
def test_kategori_der_skrives_faar_slags_og_leverance_uden_kode(praedikat):
    slags, leverance, _ = SKRIVES[praedikat]
    assert _raekke(praedikat) == {"slags": slags, "leverance": leverance, "kode": None}


def test_1_ukendt_praedikat_stopper_med_koden_alene():
    with pytest.raises(ValueError) as fejl:
        fs.sorter([_forslag("i-1", "person.title"), _forslag("i-2", "person.opdigtet", tekst="Prøvegaard")])
    assert str(fejl.value) == "FAKTATILLAEG_PRAEDIKAT_UKENDT"


@pytest.mark.parametrize("felter", [
    {}, {"har_binding": True}, {"status": "rejected"}, {"status": "superseded"}, {"person_id": None},
    {"fra_importen": False},
])
@pytest.mark.parametrize("praedikat", UDEN_FOR)
def test_2_uden_for_planen_taelles_kun(praedikat, felter):
    _talt(praedikat, **felter)


@pytest.mark.parametrize("felter, antal", [
    ({}, 1), ({"status": "accepted"}, 1), ({"status": "rejected"}, 0), ({"status": "superseded"}, 0), ({"status": "unresolved"}, 0),
    ({"person_id": None}, 1),
    ({"fra_importen": False}, 1), ({"har_binding": True}, 0),
])
def test_2_navn_uden_binding_taelles_ogsaa_for_sig(felter, antal):
    r = _et("person.name", **felter)
    assert r["navne_uden_binding"] == antal
    assert r["uden_for_planen"] == {"person.name": 1}
    assert r["raekker"] == {}


def test_2_andre_forslag_uden_binding_er_ikke_navne():
    assert _et("relation.child")["navne_uden_binding"] == 0
    assert _et("person.name_variant")["navne_uden_binding"] == 0


@pytest.mark.parametrize("felter", [{}, {"status": "rejected"}, {"person_id": None}, {"fra_importen": False}])
@pytest.mark.parametrize("praedikat", ["person.birth", "person.death"])
def test_3_foedsel_og_doed_med_binding_taelles(praedikat, felter):
    _talt(praedikat, har_binding=True, **felter)


@pytest.mark.parametrize("felter", [
    {}, {"status": "accepted"}, {"status": "rejected"}, {"status": "superseded"}, {"status": "unresolved"},
    {"person_id": None}, {"fra_importen": False},
])
@pytest.mark.parametrize("praedikat, slags, leverance", [
    ("person.title", "titel", "L2"), ("person.office", "embede", "L3"), ("person.education", "andet", None),
    ("person.ennoblement", "andet", None), ("person.unknown", "andet", None),
])
def test_3_andre_med_binding_findes_i_forvejen(praedikat, slags, leverance, felter):
    assert _raekke(praedikat, har_binding=True, **felter) == {
        "slags": slags, "leverance": leverance, "kode": "findes_i_forvejen"}


@pytest.mark.parametrize("praedikat", ["person.title", "person.education", "person.ennoblement", "person.unknown",
                                       "person.birth"])
def test_4_superseded_taelles(praedikat):
    _talt(praedikat, status="superseded")
    _talt(praedikat, status="superseded", person_id=None)


@pytest.mark.parametrize("praedikat", ["person.title", "lineage.adelsnavn", "person.residence", "person.unknown",
                                       "person.death"])
def test_4_rejected_er_afvist_ogsaa_uden_person(praedikat):
    assert _raekke(praedikat, status="rejected")["kode"] == "afvist"
    assert _raekke(praedikat, status="rejected", person_id=None)["kode"] == "afvist"


def test_4_unresolved_gaar_videre():
    assert _raekke("person.title", status="unresolved") == {"slags": "titel", "leverance": "L2", "kode": None}
    assert _raekke("person.education", status="unresolved")["kode"] == "bliver_i_biografien"
    assert _raekke("person.title", status="unresolved", person_id=None)["kode"] == "person_ukendt"


def test_accepted_sorteres_som_proposed():
    assert _raekke("person.title", status="accepted") == _raekke("person.title")


@pytest.mark.parametrize("felter", [{}, {"person_id": None, "fra_importen": False}, {"fra_importen": False},
                                    {"status": "unresolved"}])
@pytest.mark.parametrize("praedikat", REDAKTION)
def test_5_adling_og_adelsnavn_er_indtastet_i_redaktionen(praedikat, felter):
    assert _raekke(praedikat, **felter) == {"slags": "andet", "leverance": None, "kode": "indtastet_i_redaktionen"}


@pytest.mark.parametrize("praedikat", ["person.title", "person.education", "person.unknown", "person.birth"])
def test_6_uden_person_og_person_der_fandtes(praedikat):
    assert _raekke(praedikat, person_id=None)["kode"] == "person_ukendt"
    assert _raekke(praedikat, person_id=None, fra_importen=False)["kode"] == "person_ukendt"
    assert _raekke(praedikat, fra_importen=False)["kode"] == "person_findes_i_forvejen"


def test_6_beholder_slags_og_leverance():
    assert _raekke("person.estate", fra_importen=False) == {
        "slags": "ejerskab", "leverance": "L3", "kode": "person_findes_i_forvejen"}


@pytest.mark.parametrize("praedikat", BIOGRAFI)
def test_7_biografiens_kategorier(praedikat):
    assert _raekke(praedikat) == {"slags": "andet", "leverance": None, "kode": "bliver_i_biografien"}


@pytest.mark.parametrize("praedikat", IKKE_BYGGET)
def test_7_ubyggede_kategorier(praedikat):
    assert _raekke(praedikat) == {"slags": "andet", "leverance": None, "kode": "ikke_bygget"}


@pytest.mark.parametrize("praedikat, slags", [("person.birth", "fødsel"), ("person.death", "død")])
def test_8_foedsel_og_doed_uden_binding_faar_en_raekke(praedikat, slags):
    assert _raekke(praedikat) == {"slags": slags, "leverance": "L2", "kode": None}


# --- hele listen ---

def _proevebog():
    """Tabellens antal (planens opdigtede prøve): 6 af de 66 fødsler og dødsfald er uden binding."""
    antal = {
        "person.title": 30, "person.byname": 3, "person.floruit": 31, "person.decoration": 2, "person.burial": 8,
        "person.baptism": 4, "person.birth": 29, "person.death": 37, "event.marriage": 49, "person.estate": 50,
        "event.acquisition": 12, "person.office": 22, "person.court_office": 19, "person.rank": 36,
        "person.military_service": 20, "event.appointment": 49, "event.dismissal": 6, "person.education": 8,
        "person.residence": 7, "person.occupation": 5, "event.travel": 4, "person.name_variant": 4,
        "person.ennoblement": 3, "lineage.adelsnavn": 4, "person.name": 140, "relation.child": 44, "relation.marriage": 41,
        "relation.parent": 14, "mention.place": 374, "mention.person": 213, "mention.estate": 87,
        "mention.organisation": 34, "reference.cross_reference": 62, "lineage.introduction": 18,
        "genealogy.generation_header": 1,
    }
    forslag = [_forslag(f"{p}-{i}", p) for p, n in antal.items() for i in range(n)]
    uden_binding = 6
    for f in forslag:
        if f["praedikat"] in ("person.birth", "person.death"):
            f["har_binding"] = uden_binding <= 0
            uden_binding -= 1
    return forslag


def test_tabellens_antal_giver_382_raekker_og_1088_uden_for():
    forslag = _proevebog()
    assert len(forslag) == 1470
    r = fs.sorter(forslag)
    assert len(r["raekker"]) == 382
    assert sum(r["uden_for_planen"].values()) == 1088
    assert r["uden_for_planen"]["person.birth"] + r["uden_for_planen"]["person.death"] == 60
    assert r["navne_uden_binding"] == 140
    assert set(r) == {"raekker", "uden_for_planen", "navne_uden_binding"}
    assert set(r["raekker"]) <= {f["noegle"] for f in forslag}


def test_hver_noegle_er_raekke_eller_talt_en_gang_og_raekkefoelgen_er_ligegyldig():
    rng = random.Random(7)
    praedikater = sorted(fs.PRAEDIKATER)
    forslag = [
        _forslag(f"i-{i}", rng.choice(praedikater), har_binding=rng.random() < 0.3,
                 status=rng.choice(["proposed", "accepted", "rejected", "unresolved", "superseded"]),
                 person_id=rng.choice([None, 1, 2]), fra_importen=rng.random() < 0.7)
        for i in range(600)
    ]
    r = fs.sorter(forslag)
    talt = Counter(f["praedikat"] for f in forslag if f["noegle"] not in r["raekker"])
    assert r["uden_for_planen"] == dict(talt)
    assert len(r["raekker"]) + sum(r["uden_for_planen"].values()) == len(forslag)
    blandet = list(forslag)
    rng.shuffle(blandet)
    assert fs.sorter(blandet) == r


def test_teksten_bruges_ikke():
    assert _raekke("person.title", tekst=None) == _raekke("person.title")


def test_tom_liste():
    assert fs.sorter([]) == {"raekker": {}, "uden_for_planen": {}, "navne_uden_binding": 0}

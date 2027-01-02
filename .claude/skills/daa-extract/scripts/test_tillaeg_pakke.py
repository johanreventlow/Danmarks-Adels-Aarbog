"""Tests for #883 opgave 11a: pakken til et tillæg (tillaeg_pakke). Alle navne, datoer og ord er opdigtede."""
from __future__ import annotations

import copy
import hashlib
import json
import os
import random
import re
import stat
import subprocess
import sys
from pathlib import Path

import pytest

import build_import_manifest as bim
import tillaeg_pakke as tp
from validate import derive_date_info

HER = Path(__file__).resolve().parent
IMPORT = "8ab2b212-8479-4c44-a534-8bf9b87cc080"


def _n(i: int) -> str:
    return f"{i:08x}-0000-4000-8000-000000000000"


def _f(i, praedikat, value, persona="p-1", **felter):
    return {"noegle": _n(i), "version": 1, "praedikat": praedikat, "value": value, "value_sha256": bim._sha(value), "persona_key": persona,
            "persona_id": _n(800 + int(persona[-1])), "person_id": None, "hovedposter": 1, **felter}


def _d(fra, til, kval=None, sikker=None, **felter):
    return {"date_min": fra, "date_max": til, "date_qualifier": kval, "date_certainty": sikker, **felter}


def _faktum(i, person, dato=None, udfald="nyt", fact_id=None, visning=False):
    return {"noegle": _n(i), "person_id": person, "udfald": udfald, "fact_id": fact_id, "maa_aendre_visning": visning, "dato": dato}


def _vielse(i, familie, dato=None, sted=None):
    return {"noegle": _n(i), "family_id": familie, "sted_id": sted, "bevis": {"art": "persona", "persona_id": _n(900)}, "dato": dato}


def _saet() -> tuple:
    """Et ark med alle trin: P1 og P2 er synlige, P3 er nulevende. P4 er den anden part i vielserne og koblet i forvejen, ligesom P2. F1 kan ses helt, F2 kun som par (et barn er nulevende), F3 slet ikke."""
    forslag = [_f(1, "person.title", "zimbelgreve"), _f(2, "person.occupation", "kvastbinder"), _f(3, "person.occupation", "penselpasser"), _f(4, "person.birth", "1712"),
               _f(5, "person.occupation", "mosevogter", "p-3"), _f(6, "event.marriage", {"raw": "g. 4. maj 1712 i Prøvelund"}), _f(7, "event.divorce", {"raw": "skilt 1763"}),
               _f(8, "event.marriage", {"raw": "g. 1713"}, "p-2", person_id=-2), _f(9, "event.marriage", {"raw": "g. 1714"}, "p-3"), _f(10, "person.title", "klokkebaron")]
    ark = {"schema_version": "tillaeg-ark-v1", "import_id": IMPORT, "import_key": "proeve-1",
           "maal": {"personer": [-4, -3, -2, -1], "familier": [-13, -12, -11], "godser": [], "organisationer": [], "steder": [-21], "fortolkninger": [_n(i) for i in range(1, 10)]},
           "afgoerelse_sha256": "b" * 64, "vielser_i_kilden": 3, "personer": [{"persona_key": "p-3", "person_id": -3}, {"persona_key": "p-1", "person_id": -1}],
           "dispositioner": [{"noegle": f"{_n(10)}#{forslag[9]['value_sha256']}", "praedikat": "person.title", "grund": "afvist"}],
           "fakta": [_faktum(1, -1, visning=True), _faktum(2, -1), _faktum(3, -1, udfald="paastand", fact_id=-31), _faktum(4, -1, _d("1712-01-01", "1712-12-31")), _faktum(5, -3)],
           "vielser": [_vielse(6, -11, _d("1712-05-04", "1712-05-04", char_from=3, char_to=14), -21), _vielse(7, -11, _d("1763-01-01", "1763-12-31", char_from=6, char_to=10)),
                       _vielse(8, -12, _d("1713-01-01", "1713-12-31", char_from=3, char_to=7)), _vielse(9, -13, None, -21)],
           "tilstand": {"samlet": "c" * 64, "dele": {"person": "d" * 64}}}
    data = {"schema_version": "tillaeg-forslag-v1",
            "import": {"id": IMPORT, "import_key": "proeve-1", "status": "delvist skrevet", "koersel": 1, "source_id": 7, "overgange": 0, "ark_sha256": None,
                       "profiler": [{"profile_id": "a", "profile_sha256": "a" * 64}, {"profile_id": "b", "profile_sha256": "e" * 64}],
                       "praedikater": ["event.divorce", "event.marriage", "person.birth", "person.byname", "person.occupation", "person.title"]},
            "regler": {p: {"regel": p.replace(".", "-") + "-v1", "dato": p in ("person.birth", "person.death"), "faktatype": slags, "flere": slags in ("titel", "erhverv")}
                       for p, slags in (("person.birth", "fødsel"), ("person.death", "død"), ("person.occupation", "erhverv"), ("person.title", "titel"))},
            "grunde": ["afvist", "findes_i_forvejen"],
            "personaer": [{"persona_key": k, "persona_id": _n(i), "person_id": p} for k, i, p in (("p-1", 801, None), ("p-2", 802, -2), ("p-3", 803, None), ("p-9", 900, -4))],
            "forslag": forslag, "bindinger": [], "synlige": {"personer": [-2, -1], "par": [-12, -11], "familier": [-11], "kredse": [-13, -12, -11]}}
    return ark, data


def _bytes(ark) -> bytes:
    return json.dumps(ark, ensure_ascii=False).encode()


def _byg(ark, data, formaal="udgiv"):
    return tp.byg(_bytes(ark), data, formaal)


def _sat(ark, data, status, **felter):
    """Importen er nået til `status` med netop dette ark."""
    data["import"] |= {"status": status, "ark_sha256": hashlib.sha256(_bytes(ark)).hexdigest(), **felter}


def _kode(ark, data, formaal="udgiv"):
    with pytest.raises(bim.ManifestFejl) as f:
        _byg(ark, data, formaal)
    return f.value


def _elementer(manifester):
    return [o["element_id"] for m in manifester for o in m["operations"]]


def _payload(manifester, element):
    (o,) = [o for m in manifester for o in m["operations"] if o["element_id"] == element]
    return {k: v for k, v in o.items() if k not in bim.RESERVEREDE}


# --- test_tillaeg_manifest: rækkefølge, form og stabilitet ------------------------------------------------------

def test_tillaeg_manifest_elementer_og_trin_staar_i_serverens_raekkefoelge():
    ark, data = _saet()
    manifester, pakke = _byg(ark, data)
    trin = [e.split(":")[1] if e.startswith("tillaeg:") else e for e in _elementer(manifester)]
    assert trin == ["godkendelse"] + ["person"] * 2 + ["accept"] * 9 + ["faktum"] * 5 + ["vielse"] * 4 + ["import-activate:proeve-1"]
    # En accept og det faktum, den gælder, må ikke stå i samme batch; ellers er forslaget ikke godkendt, når det skrives.
    assert [len(m["operations"]) for m in manifester] == [12, 9, 1]
    assert [m["expected_counts"].get("tillaeg") for m in manifester] == [12, 9, None] and manifester[2]["expected_counts"]["import_activate"] == 1
    assert [(m.get("operationsklasse"), m.get("koersel")) for m in manifester] == [("slettes", 1), ("slettes", 1), ("skelet", None)]
    assert [r["sti"] for r in pakke["manifester"]] == ["01-tillaeg.json", "02-tillaeg.json", "03-import-activate.json"]
    assert pakke["formaal"] == "udgiv" and pakke["maal"] == ark["maal"] and pakke["tilstand"] == ark["tilstand"]


def test_tillaeg_manifest_payloaden_har_serverens_felter():
    ark, data = _saet()
    manifester, pakke = _byg(ark, data)
    g = _payload(manifester, "tillaeg:godkendelse:proeve-1")
    assert g == {"ark_sha256": pakke["ark_sha256"], "tilstand_sha256": "c" * 64, "afgoerelse_sha256": "b" * 64, "vielser_i_kilden": 3,
                 "antal": {"event.divorce": 1, "event.marriage": 3, "person.birth": 1, "person.byname": 0, "person.occupation": 3, "person.title": 2},   # også de udeladte og nul
                 "personer": [{"persona_key": "p-1", "person_id": -1}, {"persona_key": "p-3", "person_id": -3}], "dispositioner": ark["dispositioner"]}
    assert _payload(manifester, "tillaeg:person:p-3") == {"person_id": -3}
    assert _payload(manifester, f"tillaeg:accept:{_n(1)}") == {"version": 1, "value_sha256": bim._sha("zimbelgreve")}
    tom = dict.fromkeys(["date_min", "date_max", "date_qualifier", "date_certainty", "date_regel"])
    assert _payload(manifester, f"tillaeg:faktum:{_n(3)}") == {"person_id": -1, "rule": "person-occupation-v1", "udfald": "paastand", "fact_id": -31, "maa_aendre_visning": False, **tom}
    assert _payload(manifester, f"tillaeg:faktum:{_n(4)}") == {"person_id": -1, "rule": "person-birth-v1", "udfald": "nyt", "fact_id": None, "maa_aendre_visning": False,
        "date_min": "1712-01-01", "date_max": "1712-12-31", "date_qualifier": None, "date_certainty": None, "date_regel": "datolaesning-v1"}
    assert _payload(manifester, f"tillaeg:vielse:{_n(6)}") == {"family_id": -11, "sted_id": -21, "bevis": {"art": "persona", "persona_id": _n(900)},
        "dato": {"char_from": 3, "char_to": 14, "date_min": "1712-05-04", "date_max": "1712-05-04", "date_qualifier": None, "date_certainty": None, "date_regel": "datolaesning-v1"}}
    assert _payload(manifester, f"tillaeg:vielse:{_n(9)}")["dato"] is None


def test_tillaeg_manifest_baerer_ingen_bogtekst():
    ark, data = _saet()
    alt = json.dumps(_byg(ark, data), ensure_ascii=False)
    ord_ = [w for f in data["forslag"] for w in re.findall(r"[A-Za-zæøåÆØÅ]{4,}", f["value"] if isinstance(f["value"], str) else f["value"]["raw"])]
    assert len(ord_) >= 7 and not [w for w in ord_ if w in alt]


def test_tillaeg_manifest_samme_bytes_ved_to_koersler_og_i_enhver_raekkefoelge():
    ark, data = _saet()
    m1, p1 = _byg(ark, data)
    assert [bim.artifact_tekst(x) for x in (*m1, p1)] == [bim.artifact_tekst(x) for x in (lambda r: (*r[0], r[1]))(_byg(ark, data))]
    ark2, data2 = copy.deepcopy(ark), copy.deepcopy(data)
    for liste in (ark2["fakta"], ark2["vielser"], ark2["personer"], data2["forslag"]):
        random.Random(3).shuffle(liste)
    m2, p2 = _byg(ark2, data2)
    # Arkets sum er dets bytes og skal følge dem; alt andet er ens.
    assert p1["ark_sha256"] == hashlib.sha256(json.dumps(ark, ensure_ascii=False).encode()).hexdigest() != p2["ark_sha256"]
    assert [m["operations"] for m in m1] == json.loads(json.dumps([m["operations"] for m in m2]).replace(p2["ark_sha256"], p1["ark_sha256"]))
    assert [bim.artifact_tekst(m) for m in m1[1:]] == [bim.artifact_tekst(m) for m in m2[1:]] and p1["forventet_vaekst"] == p2["forventet_vaekst"]


def test_tillaeg_manifest_pakken_binder_hver_fil():
    ark, data = _saet()
    manifester, pakke = _byg(ark, data)
    for m, r in zip(manifester, pakke["manifester"]):
        assert r["sha256"] == hashlib.sha256(bim.artifact_tekst(m).encode()).hexdigest() and re.fullmatch("[0-9a-f]{64}", r["preview_sha256"]) and r["autorisation"] is None
        assert m["manifest_content_sha256"] == bim._sha({k: v for k, v in m.items() if k != "manifest_content_sha256"})
    klar = tp.med_autorisationer(pakke, [_n(1), _n(2), _n(3)])
    assert [r["autorisation"] for r in klar["manifester"]] == [{"id": _n(i)} for i in (1, 2, 3)] and pakke["manifester"][0]["autorisation"] is None
    with pytest.raises(bim.ManifestFejl, match="TILLAEG_AUTORISATION_MANGLER"):
        tp.med_autorisationer(pakke, [_n(1)])


def test_tillaeg_manifest_deles_og_kan_bruge_flere_profiler(monkeypatch):
    ark, data = _saet()
    monkeypatch.setattr(tp, "ELEMENTER_PR_MANIFEST", 4)
    manifester, _ = _byg(ark, data)
    assert [len(m["operations"]) for m in manifester] == [4, 4, 4, 4, 4, 1, 1]
    monkeypatch.setattr(tp, "ELEMENTER_PR_MANIFEST", 400)
    manifester, _ = _byg({**ark, "profiler": {"standard": "a", "vielse": "b"}}, data)
    assert [m["source"]["profile_id"] for m in manifester] == ["a", "a", "b", "a"] and manifester[2]["source"]["profile_sha256"] == "e" * 64
    assert _kode({**ark, "profiler": {"vielse": "fremmed"}}, data).kode == "TILLAEG_PROFIL_FREMMED"
    assert _kode({**ark, "profiler": {"viilse": "b"}}, data).kode == "TILLAEG_ARK_UGYLDIGT"


def test_tillaeg_manifest_fortrydelsen_foelger_importens_status():
    ark, data = _saet()
    _sat(ark, data, "publiceret", overgange=1)
    manifester, pakke = _byg(ark, data, "fortryd")
    assert _elementer(manifester) == ["import-hide:proeve-1", "import-reverse:proeve-1"]
    assert [(m["operations"][0]["status_foer"], m["operations"][0]["overgang_nr"]) for m in manifester] == [("publiceret", 1), ("skjult igen", 2)]
    # Fortrydelsens sum kan først regnes, når importen er skjult; prøvekørslen skriver den ud.
    assert pakke["manifester"][0]["preview_sha256"] and pakke["manifester"][1]["preview_sha256"] is None and pakke["tilstand"] is None and pakke["formaal"] == "fortryd"
    assert tp.med_autorisationer(pakke, [_n(1), _n(2)], "f" * 64)["manifester"][1]["preview_sha256"] == "f" * 64
    _sat(ark, data, "delvist skrevet")
    manifester, pakke = _byg(ark, data, "fortryd")
    assert _elementer(manifester) == ["import-reverse:proeve-1"] and not any(pakke["forventet_vaekst"]["anon"]["andre"].values())
    _sat(ark, data, "skjult igen")
    assert _byg(ark, data, "fortryd")[1]["forventet_vaekst"]["anon"]["andre"]["fakta"] == -6
    data["import"] |= {"status": "fortrudt"}
    assert _kode(ark, data, "fortryd").kode == "TILLAEG_STATUS"
    data["import"] |= {"status": "publiceret"}
    assert _kode(ark, data).kode == "TILLAEG_STATUS"


def test_tillaeg_manifest_fortrydelsen_kraever_det_ark_importen_er_udgivet_med():
    # Fortrydelsen tager altid alt det tilbage, basen har skrevet. Med et andet ark ville pakkens forventning være en anden.
    ark, data = _saet()
    for status in ("publiceret", "skjult igen", "skrevet", "delvist skrevet"):
        _sat(ark, data, status)
        assert _byg(ark, data, "fortryd")[1]["ark_sha256"] == data["import"]["ark_sha256"]
        for andet in (_bytes(ark) + b"\n", _bytes({**ark, "vielser_i_kilden": 4})):   # også samme indhold med andre bytes
            with pytest.raises(bim.ManifestFejl) as f:
                tp.byg(andet, data, "fortryd")
            assert f.value.kode == "TILLAEG_ARK_FREMMED"
    # Uden en godkendelse er der intet ark at sammenligne med; det kan kun ske, før importen er skrevet færdig.
    data["import"] |= {"status": "delvist skrevet", "ark_sha256": None}
    assert _byg(ark, data, "fortryd")[0]
    data["import"] |= {"status": "publiceret"}
    assert _kode(ark, data, "fortryd").kode == "TILLAEG_ARK_FREMMED"
    # En udgivelse har endnu ingen godkendelse, eller en fra et tidligere forsøg; den prøver basen selv.
    data["import"] |= {"status": "delvist skrevet", "ark_sha256": "f" * 64}
    assert _byg(ark, data)[0]


def test_tillaeg_manifest_vaeksten_foelger_synligheden():
    ark, data = _saet()
    _, pakke = _byg(ark, data)
    v = pakke["forventet_vaekst"]
    # Nye fakta: titel, erhverv, fødsel, vielse, skilsmisse og vielsen med et nulevende barn; den sidste uden henvisning. Påstanden på et kendt faktum er kun en påstand.
    assert v["anon"]["andre"] == {"personer": 0, "fakta": 6, "paastande": 7, "konklusioner": 6, "citationer": 6, "familier": 0, "medlemsraekker": 0, "billeder": 0,
                                  "person_fakta": 4, "familie_kilder": 0, "kreds": 3, "slaegt_familier": 3}
    assert v["medlem"] == v["anon"] and not any(v["anon"]["nulevende"].values())
    _sat(ark, data, "publiceret")
    assert _byg(ark, data, "fortryd")[1]["forventet_vaekst"]["anon"]["andre"] == {k: -x for k, x in v["anon"]["andre"].items()}


@pytest.mark.parametrize("aendr,kode", [
    (lambda a, d: a["fakta"].pop(0), "TILLAEG_DAEKNING"),
    (lambda a, d: a["dispositioner"].clear(), "TILLAEG_DAEKNING"),
    (lambda a, d: a["fakta"].append(_faktum(10, -1)), "TILLAEG_DAEKNING"),
    (lambda a, d: a["fakta"].append(_faktum(77, -1)), "TILLAEG_FORSLAG_FREMMED"),
    (lambda a, d: a["fakta"].append(copy.deepcopy(a["fakta"][0])), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["personer"].append({"persona_key": "p-9", "person_id": -1}), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["fakta"][0].update(person_id=-2), "TILLAEG_PERSON_AFVIGER"),
    (lambda a, d: a.update(import_key="proeve-2"), "TILLAEG_IMPORT_AFVIGER"),
    (lambda a, d: a.update(navn="x"), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["fakta"][0].update(tekst="x"), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: d["forslag"][0].update(value="tromlegreve"), "TILLAEG_FORSLAG_AENDRET"),
    (lambda a, d: d["import"]["praedikater"].remove("person.birth"), "TILLAEG_PRAEDIKAT_UKENDT"),
    (lambda a, d: d["regler"].pop("person.title"), "TILLAEG_PRAEDIKAT_UKENDT"),
    (lambda a, d: a["dispositioner"][0].update(praedikat="person.byname"), "TILLAEG_FORSLAG_FREMMED"),
])
def test_tillaeg_manifest_stopper_foer_pakken(aendr, kode):
    ark, data = _saet()
    aendr(ark, data)
    f = _kode(ark, data)
    assert f.kode == kode and not re.search("greve|baron|vogter|binder|Prøvelund", str(f))


@pytest.mark.parametrize("fortegn", [1, -1], ids=["udgiv", "fortryd"])
@pytest.mark.parametrize("par,hele,kreds,tal", [
    (True, True, True, (1, 1, 3, 3)), (True, False, True, (1, 0, 3, 3)), (False, True, True, (1, 1, 3, 3)), (False, True, False, (1, 1, 0, 3)), (False, False, True, (0, 0, 0, 0)),
])
def test_tillaeg_manifest_en_vielse_taelles_naar_parret_eller_hele_familien_maa_ses(par, hele, kreds, tal, fortegn):
    # Hver vielse og skilsmisse for sig: kun én af arkets familier må ses ad gangen.
    ark, data = _saet()
    praedikat = {f["noegle"]: f["praedikat"] for f in data["forslag"]}
    for r in ark["vielser"]:
        ene = {**ark, "fakta": [], "vielser": [r]}
        data["synlige"] = {"personer": [], **{k: [r["family_id"]] if ja else [] for k, ja in (("par", par), ("familier", hele), ("kredse", kreds))}}
        for v in tp.forventet_vaekst(ene, data, fortegn).values():
            skilt = praedikat[r["noegle"]] == "event.divorce"
            assert not any(v["nulevende"].values())
            assert {k: fortegn * n for k, n in v["andre"].items() if n} == {k: n for k, n in zip(("fakta", "paastande", "konklusioner", "citationer", "kreds", "slaegt_familier"),
                (tal[0],) * 3 + (tal[1],) + (tal[2:] if skilt else (0, 0))) if n}


def _giv(o, sti, v):
    for k in sti[:-1]:
        o = o[k]
    o[sti[-1]] = v


# Serverens egne regler, prøvet før pakken bygges. Koden er den, serveren selv ville svare med.
@pytest.mark.parametrize("aendr,kode", [
    (lambda a, d: a["dispositioner"][0].update(grund="Ottilia"), "TILLAEG_DISPOSITION_UGYLDIG"),
    (lambda a, d: d.update(grunde=["findes_i_forvejen"]), "TILLAEG_DISPOSITION_UGYLDIG"),
    (lambda a, d: a.update(vielser_i_kilden=-1), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a.update(vielser_i_kilden=2**31), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["fakta"][0].update(fact_id=-31), "TILLAEG_FAKTUM_PAYLOAD_UGYLDIG"),
    (lambda a, d: a["fakta"][2].update(fact_id=None), "TILLAEG_FAKTUM_PAYLOAD_UGYLDIG"),
    (lambda a, d: a["vielser"][3].update(sted_id=None), "TILLAEG_VIELSE_TOM"),
    (lambda a, d: a["maal"].update(personer=[-1, -2, -3, -4]), "TILLAEG_MAAL_UGYLDIG"),
    (lambda a, d: a["maal"].update(personer=[-4, -3, -2, -1, -1]), "TILLAEG_MAAL_UGYLDIG"),
    (lambda a, d: a["maal"]["fortolkninger"].reverse(), "TILLAEG_MAAL_UGYLDIG"),
    (lambda a, d: a["maal"].update(godser=list(range(5001))), "TILLAEG_MAAL_UGYLDIG"),
    (lambda a, d: a["maal"]["fortolkninger"].remove(_n(1)), "TILLAEG_UDEN_FOR_MAAL"),
    (lambda a, d: a["maal"]["fortolkninger"].remove(_n(9)), "TILLAEG_UDEN_FOR_MAAL"),
    (lambda a, d: a["maal"]["personer"].remove(-3), "TILLAEG_UDEN_FOR_MAAL"),
    (lambda a, d: a["maal"]["personer"].remove(-2), "TILLAEG_UDEN_FOR_MAAL"),      # bogpostens person i en vielse, koblet i forvejen
    (lambda a, d: a["maal"]["personer"].remove(-4), "TILLAEG_UDEN_FOR_MAAL"),      # den anden part
    (lambda a, d: a["personer"].append({"persona_key": "p-8", "person_id": -8}) or d["personaer"].append({"persona_key": "p-8", "persona_id": _n(808), "person_id": None}), "TILLAEG_UDEN_FOR_MAAL"),
    (lambda a, d: a["maal"]["familier"].remove(-12), "TILLAEG_UDEN_FOR_MAAL"),
    (lambda a, d: a["maal"]["steder"].remove(-21), "TILLAEG_STED_UKENDT"),
    (lambda a, d: a["personer"].append({"persona_key": "p-7", "person_id": -2}), "TILLAEG_NOEGLE_UKENDT"),
    (lambda a, d: a["vielser"][1]["bevis"].update(persona_id=_n(907)), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: d["personaer"][3].update(person_id=None), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: d["personaer"][3].update(person_id=-1), "TILLAEG_VIELSE_FAMILIE"),   # hovedpersonens egen anden persona
    (lambda a, d: d["forslag"][7].update(person_id=None), "TILLAEG_PERSON_AFVIGER"),
    (lambda a, d: a["personer"].pop(), "TILLAEG_PERSON_AFVIGER"),
    (lambda a, d: d["personaer"][0].update(person_id=-8), "TILLAEG_PERSON_AFVIGER"),   # koblet til en person uden for målet
    (lambda a, d: _giv(d, ("forslag", 1), _f(2, "person.birth", "1713")) or _giv(a, ("fakta", 1), _faktum(2, -1, _d("1713-01-01", "1713-12-31"))), "TILLAEG_FAKTUM_FINDES"),
    (lambda a, d: d["regler"]["person.occupation"].update(faktatype="fødsel", flere=False), "TILLAEG_FAKTUM_FINDES"),
])
def test_tillaeg_manifest_det_serveren_vil_afvise_stopper_foer_pakken(aendr, kode):
    ark, data = _saet()
    _byg(ark, data)
    aendr(ark, data)
    f = _kode(ark, data)
    assert f.kode == kode and not re.search("Ottilia|greve|p-[0-9]", str(f))


@pytest.mark.parametrize("aendr", [
    lambda a, d: a.update(vielser_i_kilden=None), lambda a, d: a.update(vielser_i_kilden=0), lambda a, d: a.update(vielser_i_kilden=2**31 - 1),
    lambda a, d: a["maal"].update(godser=list(range(5000))), lambda a, d: a["maal"].update(personer=[-100, -20, -4, -3, -2, -1, 3, 10]),   # tal i talorden, ikke som tekst
    lambda a, d: a["fakta"][0].update(udfald="paastand", fact_id=-30),
    lambda a, d: a["vielser"][0].update(dato=None), lambda a, d: a["vielser"][0].update(sted_id=None),
    lambda a, d: a["vielser"][0]["bevis"].update(persona_id=_n(802)),                           # en part, der ikke står på listen, men er koblet
    lambda a, d: a["vielser"][0]["bevis"].update(persona_id=_n(803)),                           # en part, som pakken selv kobler
    lambda a, d: a["personer"].append({"persona_key": "p-2", "person_id": -2}),
    lambda a, d: a["dispositioner"].clear() or a["fakta"].append(_faktum(10, -1)) or a["maal"]["fortolkninger"].append(_n(10)),   # to titler på en person
    # Et nyt faktum og en påstand af samme slags, og to nye af samme slags på hver sin person.
    lambda a, d: _giv(d, ("forslag", 2), _f(3, "person.birth", "1713")) or _giv(a, ("fakta", 2), _faktum(3, -1, _d("1713-01-01", "1713-12-31"), "paastand", -31)),
    lambda a, d: _giv(d, ("forslag", 4), _f(5, "person.birth", "1713", "p-3")) or _giv(a, ("fakta", 4), _faktum(5, -3, _d("1713-01-01", "1713-12-31"))),
])
def test_tillaeg_manifest_er_ikke_strengere_end_serveren(aendr):
    ark, data = _saet()
    aendr(ark, data)
    assert _byg(ark, data)[0]


def _alle_steder(o, sti=()):
    """Hvert sted i en fil, der kan gå galt; af en liste kun den første række."""
    for k in o if isinstance(o, dict) else range(min(len(o), 1)) if isinstance(o, list) else ():
        yield (*sti, k)
        yield from _alle_steder(o[k], (*sti, k))


HEMMELIGT = "Ottilia Opdigtsen 4. maj 1712"
FORKERTE = (HEMMELIGT, [HEMMELIGT], {HEMMELIGT: HEMMELIGT}, None, True, -1, 1.5, 10**30, "", [], {}, [None], [{}], ...)   # ... = feltet mangler


@pytest.mark.parametrize("formaal", ["udgiv", "fortryd"])
@pytest.mark.parametrize("hvem", [0, 1])
def test_tillaeg_manifest_en_forkert_form_giver_en_kode_og_aldrig_filens_ord(tmp_path, capsys, hvem, formaal):
    grund = _saet()
    _binding(*grund)
    if formaal == "fortryd":
        _sat(*grund, "publiceret")
    antal = godtaget = 0
    for sti in _alle_steder(grund[hvem]):
        for forkert in FORKERTE:
            saet = copy.deepcopy(grund)
            o = saet[hvem]
            for k in sti[:-1]:
                o = o[k]
            if forkert is ...:
                del o[sti[-1]]
            else:
                o[sti[-1]] = copy.deepcopy(forkert)
            antal += 1
            (tmp_path / "a").write_bytes(_bytes(saet[0]))
            (tmp_path / "f").write_bytes(_bytes(saet[1]))
            kode = tp.cli(["--tillaeg", str(tmp_path / "a"), "--forslag", str(tmp_path / "f"), "--ud-mappe", str(tmp_path / f"ud{antal}"), *(["--fortryd"] if formaal == "fortryd" else [])])
            ud = capsys.readouterr()
            assert "Ottilia" not in ud.err + ud.out, (sti, forkert)
            if kode == 0:
                godtaget += 1
                continue
            fejl = json.loads(ud.err)
            assert kode == 2 and re.fullmatch("[A-Z_]+", fejl["fejl"]) and "har forkert form (" not in fejl["besked"], (sti, forkert, fejl)   # sidste udvej er ikke nået
    # En udgivelse: fri tekst (grund, nøglernes navne) og tomme lister er lovlige; langt det meste er ikke. En fortrydelse læser kun det, den bruger.
    assert antal > 700 and godtaget < antal * (0.2 if formaal == "udgiv" else 0.8), (antal, godtaget)


def test_tillaeg_manifest_en_fortrydelse_kraever_kun_det_den_bruger():
    ark, data = _saet()
    _binding(ark, data)
    _sat(ark, data, "publiceret", overgange=1)
    ventet = _byg(ark, data, "fortryd")
    for aendr in (lambda d: d["bindinger"][0].update(parter=None), lambda d: d.update(bindinger=None), lambda d: d.update(regler=None), lambda d: d.pop("personaer"), lambda d: d.update(grunde=None),
                  lambda d: d["import"].update(praedikater=None), lambda d: d["forslag"][0].update(persona_id=None, value=None)):
        andet = copy.deepcopy(data)
        aendr(andet)
        assert _byg(ark, andet, "fortryd") == ventet
        # Samme fil kan stadig ikke blive til en udgivelse.
        andet["import"] |= {"status": "delvist skrevet"}
        assert _kode(ark, andet).kode == "TILLAEG_FORSLAG_UGYLDIGE"
    for felt, vaerdi in (("import", None), ("forslag", None), ("synlige", None), ("synlige", {"personer": [], "par": []})):
        assert _kode(ark, {**data, felt: vaerdi}, "fortryd").kode == "TILLAEG_FORSLAG_UGYLDIGE"
    # Fortrydelsen kan ikke regne en vielse med, som den ikke kender slagsen på.
    assert _kode(ark, {**data, "forslag": data["forslag"][:5]}, "fortryd").kode == "TILLAEG_FORSLAG_FREMMED"


@pytest.mark.parametrize("fil,sti,vaerdi,kode", [
    (0, ("dispositioner", 0, "noegle"), f"{_n(10)}#Ottilia", "TILLAEG_ARK_UGYLDIGT"),         # summen efter #
    (0, ("dispositioner", 0, "noegle"), f"{_n(10)}#" + "A" * 64, "TILLAEG_ARK_UGYLDIGT"),
    (0, ("fakta", 0, "person_id"), True, "TILLAEG_ARK_UGYLDIGT"),                             # sandt og falsk er tal i Python, men ikke i basen
    (0, ("vielser", 0, "sted_id"), False, "TILLAEG_ARK_UGYLDIGT"),
    (0, ("fakta", 0, "person_id"), 2**63, "TILLAEG_ARK_UGYLDIGT"),                            # uden for en bigint
    (0, ("fakta", 0, "person_id"), -2**63 - 1, "TILLAEG_ARK_UGYLDIGT"),
    (1, ("forslag", 0, "persona_id"), "Ottilia", "TILLAEG_FORSLAG_UGYLDIGE"),
    (1, ("forslag", 0, "person_id"), "Ottilia", "TILLAEG_FORSLAG_UGYLDIGE"),
    (1, ("forslag", 0, "person_id"), True, "TILLAEG_FORSLAG_UGYLDIGE"),
])
def test_tillaeg_manifest_formen_paa_hvert_felt_for_sig(fil, sti, vaerdi, kode):
    saet = _saet()
    _giv(saet[fil], sti, vaerdi)
    f = _kode(*saet)
    assert f.kode == kode and "Ottilia" not in str(f)


def test_tillaeg_manifest_et_id_maa_vaere_bigints_yderste():
    ark, data = _saet()
    for i in (2**63 - 1, -2**63):
        ark["maal"]["godser"] = [i]
        assert _byg(ark, data)[1]["maal"]["godser"] == [i]
    ark["maal"]["godser"] = [2**63]
    assert _kode(ark, data).kode == "TILLAEG_ARK_UGYLDIGT"


def test_tillaeg_manifest_hoejst_400_elementer_i_hvert():
    # Tallet er målt (se programmet); med 801 erhverv på én person skal de deles i tre.
    ark, data = _saet()
    nye = [_f(i, "person.occupation", "kvastbinder") for i in range(1001, 1802)]
    data["forslag"] += nye
    ark["fakta"] += [_faktum(i, -1) for i in range(1001, 1802)]
    ark["maal"]["fortolkninger"] += [f["noegle"] for f in nye]
    antal = [len(m["operations"]) for m in _byg(ark, data)[0]]
    assert max(antal) == 400 and antal == [400, 400, 13, 400, 400, 10, 1]


def test_tillaeg_manifest_en_import_uden_profiler_stopper(tmp_path, capsys):
    for formaal in ("udgiv", "fortryd"):
        ark, data = _saet()
        _sat(ark, data, "delvist skrevet", profiler=[])
        assert _kode(ark, data, formaal).kode == "TILLAEG_FORSLAG_UGYLDIGE"


# --- test_tillaeg_vielser: beviset for den anden part --------------------------------------------------------------

def _binding(ark, data):
    """Vielse 6 på familie -11 bevises af grundlagets binding mellem p-1 (person -1) og p-2 (person -2)."""
    ark["vielser"][0]["bevis"] = {"art": "familiebinding", "promotion_id": _n(700), "persona_id": _n(802)}
    ark["personer"].append({"persona_key": "p-2", "person_id": -2})
    data["bindinger"] = [{"promotion_id": _n(700), "family_id": -11, "parter": [{"persona_id": _n(801), "persona_key": "p-1", "person_id": -1},
                                                                                {"persona_id": _n(802), "persona_key": "p-2", "person_id": -2}]}]


def test_tillaeg_vielser_familiebindingen_naevner_den_anden_part():
    ark, data = _saet()
    _binding(ark, data)
    manifester, _ = _byg(ark, data)
    assert _payload(manifester, f"tillaeg:vielse:{_n(6)}")["bevis"] == {"art": "familiebinding", "promotion_id": _n(700), "persona_id": _n(802)}
    # Den anden part er grundlagets og allerede koblet: hun står i godkendelsen, men får intet persontrin, som basen ville afvise.
    trin = [o["element_id"] for m in manifester for o in m["operations"]]
    assert {"persona_key": "p-2", "person_id": -2} in _payload(manifester, next(t for t in trin if t.startswith("tillaeg:godkendelse:")))["personer"]
    assert "tillaeg:person:p-1" in trin and "tillaeg:person:p-2" not in trin
    # Er bogpostens persona koblet af grundlaget, står hun ikke på arkets liste; så gælder basens egen kobling.
    ark["personer"] = [p for p in ark["personer"] if p["persona_key"] != "p-1"]
    for f in data["forslag"]:
        f["person_id"] = -1 if f["persona_key"] == "p-1" else f["person_id"]
    _byg(ark, data)


def test_tillaeg_vielser_en_part_kan_ikke_vaere_sin_egen_aegtefaelle_gennem_en_anden_persona():
    ark, data = _saet()
    _binding(ark, data)
    data["bindinger"][0]["parter"][1]["person_id"] = -1
    # p-1 er koblet i forvejen og står derfor ikke på listen; dér ville samme person to gange blive afvist.
    ark["personer"] = [p for p in ark["personer"] if p["persona_key"] == "p-3"] + [{"persona_key": "p-2", "person_id": -1}]
    for f in data["forslag"]:
        f["person_id"] = -1 if f["persona_key"] in ("p-1", "p-2") else f["person_id"]
    data["personaer"][0]["person_id"] = data["personaer"][1]["person_id"] = -1
    assert _kode(ark, data).kode == "TILLAEG_VIELSE_FAMILIE"


def test_tillaeg_vielser_en_binding_der_ikke_gaelder_stopper_kun_de_vielser_der_bruger_den():
    ark, data = _saet()
    _binding(ark, data)
    data["bindinger"][0]["parter"] = []
    assert _kode(ark, data).kode == "TILLAEG_VIELSE_FAMILIE"
    # De andre vielser har deres eget bevis.
    ark["vielser"][0]["bevis"] = {"art": "persona", "persona_id": _n(802)}
    assert _byg(ark, data)[0]


def test_tillaeg_forslag_uden_gaeldende_regler_stopper_kun_fakta():
    ark, data = _saet()
    data["regler"] = {}
    assert _kode(ark, data).kode == "TILLAEG_PRAEDIKAT_UKENDT"
    data["forslag"] = [f for f in data["forslag"] if f["praedikat"].startswith("event.")]
    ark |= {"fakta": [], "dispositioner": []}
    assert _byg(ark, data)[0]


def test_tillaeg_vielser_samme_par_gift_igen_stopper_foer_pakken():
    # Vielse 6 og skilsmisse 7 står på samme familie; to af samme slags kan ikke.
    ark, data = _saet()
    ark["vielser"][2]["family_id"] = -11
    f = _kode(ark, data)
    assert f.kode == "TILLAEG_FAKTUM_FINDES" and _n(6) in str(f) and _n(8) in str(f) and _n(7) not in str(f)


def test_tillaeg_vielser_en_persona_koblet_til_en_anden_person_stopper():
    ark, data = _saet()
    data["personaer"][0]["person_id"] = -9
    assert _kode(ark, data).kode == "TILLAEG_PERSON_AFVIGER"


@pytest.mark.parametrize("aendr,kode", [
    (lambda a, d: a["vielser"][0]["bevis"].pop("persona_id"), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["vielser"][0]["bevis"].update(persona_id=None), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["vielser"][0]["bevis"].update(persona_id="Ottilia"), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["vielser"][0]["bevis"].update(tekst="Ottilia"), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["vielser"][0].update(bevis=None), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["vielser"][0].update(bevis={"art": "person", "persona_id": _n(802)}), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["vielser"][1]["bevis"].update(promotion_id=_n(700)), "TILLAEG_ARK_UGYLDIGT"),
    (lambda a, d: a["vielser"][1]["bevis"].update(persona_id=_n(801)), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: a["vielser"][0]["bevis"].update(persona_id=_n(801)), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: a["vielser"][0]["bevis"].update(persona_id=_n(803)), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: a["vielser"][0]["bevis"].update(promotion_id=_n(701)), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: d["bindinger"][0].update(family_id=-12), "TILLAEG_VIELSE_FAMILIE"),
    # Hovedpersonens anden persona i samme binding, og en binding, der slet ikke handler om bogpostens person.
    (lambda a, d: d["bindinger"][0]["parter"].append({"persona_id": _n(804), "persona_key": "p-4", "person_id": -1}) or a["vielser"][0]["bevis"].update(persona_id=_n(804)), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: d["bindinger"][0]["parter"][0].update(person_id=-9), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: a["personer"].pop(), "TILLAEG_VIELSE_FAMILIE"),
    (lambda a, d: a["personer"][-1].update(person_id=-7), "TILLAEG_PERSON_AFVIGER"),
])
def test_tillaeg_vielser_et_manglende_eller_forkert_bevis_stopper_foer_pakken(aendr, kode):
    ark, data = _saet()
    _binding(ark, data)
    aendr(ark, data)
    f = _kode(ark, data)
    assert f.kode == kode and "Ottilia" not in str(f)


# --- test_tillaeg_datoer: eksportens egen regel ------------------------------------------------------------------

@pytest.mark.parametrize("tekst,dato", [
    ("4. maj 1712", _d("1712-05-04", "1712-05-04")), ("1712", _d("1712-01-01", "1712-12-31")), ("før 1712", _d(None, "1712-12-31", "before")),
    ("efter 1712", _d("1712-01-01", None, "after")), ("mellem 1712 og 1715", _d("1712-01-01", "1715-12-31", "between")), ("ca. 1712", _d("1712-01-01", "1712-12-31", "about")),
    ("1712?", _d("1712-01-01", "1712-12-31", None, "uncertain"))])
def test_tillaeg_datoer_gaar_igennem_med_eksportens_graenser(tekst, dato):
    ark, data = _saet()
    data["forslag"][3] = _f(4, "person.birth", tekst)
    ark["fakta"][3]["dato"] = dato
    assert {k: v for k, v in _payload(_byg(ark, data)[0], f"tillaeg:faktum:{_n(4)}").items() if k in dato} == dato


@pytest.mark.parametrize("felt,vaerdi", [("date_min", "1712-01-02"), ("date_max", "1713-12-31"), ("date_qualifier", "about"), ("date_certainty", "uncertain")])
@pytest.mark.parametrize("liste,nr", [("fakta", 3), ("vielser", 1)])
def test_tillaeg_datoer_en_aendring_i_arket_stopper(liste, nr, felt, vaerdi):
    ark, data = _saet()
    ark[liste][nr]["dato"][felt] = vaerdi
    f = _kode(ark, data)
    assert f.kode == "TILLAEG_DATO_AFVIGER" and ark[liste][nr]["noegle"] in str(f) and felt in str(f) and vaerdi not in str(f)


@pytest.mark.parametrize("liste,nr,tekst", [("fakta", 3, "1712"), ("vielser", 1, "1763")])
@pytest.mark.parametrize("ugyldig,kode", [(_d("1712-01-01", None, "between"), "TILLAEG_DATO_KVALIFIKATOR"), (_d(None, "1712-01-01", "between"), "TILLAEG_DATO_KVALIFIKATOR"),
                                          (_d("1712-01-01", "1712-12-31", "floruit"), "TILLAEG_DATO_KVALIFIKATOR"), (_d(None, None), "TILLAEG_DATO_UGYLDIG")])
def test_tillaeg_datoer_ugyldig_selv_naar_ark_og_genberegning_er_enige(monkeypatch, liste, nr, tekst, ugyldig, kode):
    ark, data = _saet()
    ark[liste][nr]["dato"].update(ugyldig)
    laest = {"date_min": ugyldig["date_min"], "date_max": ugyldig["date_max"], "qualifier": ugyldig["date_qualifier"], "certainty": ugyldig["date_certainty"]}
    monkeypatch.setattr(tp, "derive_date_info", lambda t: laest if t == tekst else derive_date_info(t))
    f = _kode(ark, data)
    assert f.kode == kode and ark[liste][nr]["noegle"] in str(f)


def test_tillaeg_datoer_udsnittet_og_felterne():
    for felter in ({"char_to": 99}, {"char_from": 14}, {"char_from": -1}, {"char_from": True}, {"ekstra": 1}):
        ark, data = _saet()
        ark["vielser"][0]["dato"].update(felter)
        assert _kode(ark, data).kode == "TILLAEG_DATO_UGYLDIG", felter
    ark, data = _saet()
    ark["vielser"][0]["dato"].update(char_from=10)      # »1712« i stedet for »4. maj 1712«: grænserne passer ikke længere
    assert _kode(ark, data).kode == "TILLAEG_DATO_AFVIGER"
    ark, data = _saet()
    ark["fakta"][3]["dato"] = None                      # en fødsel uden dato
    assert _kode(ark, data).kode == "TILLAEG_DATO_UGYLDIG"
    ark, data = _saet()
    ark["fakta"][1]["dato"] = _d("1712-01-01", "1712-12-31")   # et erhverv med dato
    assert _kode(ark, data).kode == "TILLAEG_DATO_UGYLDIG"


# --- test_tillaeg_hovedomtaler ------------------------------------------------------------------------------------

def test_tillaeg_hovedomtaler_i_to_poster_stopper():
    ark, data = _saet()
    data["forslag"][4]["hovedposter"] = 2
    f = _kode(ark, data)
    assert f.kode == "TILLAEG_FORSLAG_FREMMED" and _n(5) in str(f) and "p-3" not in str(f)   # personens nøgle kan være bogens ord
    data["forslag"][4]["hovedposter"] = 0
    assert _kode(ark, data).kode == "TILLAEG_FORSLAG_FREMMED"


def test_tillaeg_hovedomtaler_et_udeladt_forslag_stopper_ikke():
    ark, data = _saet()
    data["forslag"][9]["hovedposter"] = 2   # forslag 10 er udeladt og skrives ikke
    assert _byg(ark, data)[1]["manifester"]


# --- kommandoen ---------------------------------------------------------------------------------------------------

def _koer(tmp_path, ark: bytes, data, *flag):
    (tmp_path / "ark.json").write_bytes(ark)
    (tmp_path / "forslag.json").write_text(json.dumps(data), encoding="utf-8")
    return subprocess.run([sys.executable, str(HER / "build_import_manifest.py"), "--tillaeg", str(tmp_path / "ark.json"), "--forslag", str(tmp_path / "forslag.json"),
                           "--ud-mappe", str(tmp_path / "ud"), *flag], capture_output=True, text=True)


def test_kommandoen_skriver_private_filer_og_aldrig_oven_i_noget(tmp_path):
    ark, data = _saet()
    raa = json.dumps(ark).encode()
    r = _koer(tmp_path, raa, data)
    assert r.returncode == 0, r.stderr
    filer = sorted(os.listdir(tmp_path / "ud"))
    assert filer == ["01-tillaeg.json", "02-tillaeg.json", "03-import-activate.json", "pakke.json"]
    assert {stat.S_IMODE((tmp_path / "ud" / f).stat().st_mode) for f in filer} == {0o600} and stat.S_IMODE((tmp_path / "ud").stat().st_mode) == 0o700
    pakke = json.loads((tmp_path / "ud" / "pakke.json").read_text())
    assert pakke["ark_sha256"] == hashlib.sha256(raa).hexdigest() and json.loads(r.stdout)["pakke_sha256"] == hashlib.sha256((tmp_path / "ud" / "pakke.json").read_bytes()).hexdigest()
    assert [hashlib.sha256((tmp_path / "ud" / m["sti"]).read_bytes()).hexdigest() for m in pakke["manifester"]] == [m["sha256"] for m in pakke["manifester"]]
    r = _koer(tmp_path, raa, data)
    assert r.returncode == 2 and json.loads(r.stderr)["fejl"] == "MANIFEST_UD_FINDES"


@pytest.mark.parametrize("ark,kode", [(b'{"import_key": "Zimbelgreve Kvast', "TILLAEG_FIL_UGYLDIG"), (b"[1]", "TILLAEG_ARK_UGYLDIGT")])
def test_kommandoens_fejl_citerer_aldrig_filen(tmp_path, ark, kode):
    r = _koer(tmp_path, ark, _saet()[1])
    assert r.returncode == 2 and json.loads(r.stderr)["fejl"] == kode and "Zimbel" not in r.stderr + r.stdout and not (tmp_path / "ud").exists()


def test_kommandoen_et_forkert_felt_giver_en_kode_og_ingen_tekst(tmp_path):
    ark, data = _saet()
    ark["vielser"][0]["bevis"], ark["tilstand"] = "Zimbelgreve", "Zimbelgreve Kvast"
    r = _koer(tmp_path, json.dumps(ark).encode(), data)
    assert r.returncode == 2 and json.loads(r.stderr)["fejl"] == "TILLAEG_ARK_UGYLDIGT" and "Zimbel" not in r.stderr


@pytest.mark.parametrize("fejl", [KeyError, TypeError, AttributeError, IndexError, ValueError, OverflowError, RecursionError])
def test_kommandoen_sidste_udvej_viser_kun_fejlens_art(tmp_path, capsys, monkeypatch, fejl):
    def byg(*_):
        raise fejl(HEMMELIGT)
    monkeypatch.setattr(tp, "byg", byg)
    (tmp_path / "a").write_text("{}")
    assert tp.cli(["--tillaeg", str(tmp_path / "a"), "--forslag", str(tmp_path / "a"), "--ud-mappe", str(tmp_path / "ud")]) == 2
    ud = capsys.readouterr()
    assert json.loads(ud.err) == {"fejl": "TILLAEG_ARK_UGYLDIGT", "besked": f"et felt har forkert form ({fejl.__name__})"} and not ud.out


def test_sql_filens_navne_er_programmets():
    sql = (HER / "tillaeg_forslag.sql").read_text(encoding="utf-8")
    assert f"'{tp.FORSLAG_VERSION}'" in sql
    taelling = (HER / "tillaeg_taelling.sql").read_text(encoding="utf-8")
    slags = re.search(r"unnest\(ARRAY\[(.*?)\]\) AS slags|slags\(slags\) AS \(SELECT unnest\(ARRAY\[(.*?)\]\)", taelling, re.S)
    assert tuple(re.findall(r"'([a-z_]+)'", slags.group(0))) == tp.TAELLINGER
    ekstra = re.search(r"UNION ALL SELECT unnest\(ARRAY\[(.*?)\]\) FROM g WHERE g\.g \? 'forhold'", taelling)
    assert tuple(re.findall(r"'([a-z_]+)'", ekstra.group(1))) == tp.TAELLINGER_FORHOLD
    # Målingen familie for familie må ikke kende de tre nye: `_nye_virkning` tager kun imod de tolv.
    sql = (HER / "tillaeg_taelling.sql").read_text(encoding="utf-8")
    assert all(re.search(rf"UNION ALL SELECT '{n}',[^\n]*,NULL::bigint FROM", sql) for n in tp.TAELLINGER_FORHOLD)
    r = (HER / "apply_tillaeg.R").read_text(encoding="utf-8")
    navne = lambda n: tuple(re.findall('"([a-z_.]+)"', re.search(rf"^{n} <- c\((.*?)\)$", r, re.M | re.S).group(1)))
    assert (navne("tillaeg_taellinger"), navne("tillaeg_taellinger_forhold")) == (tp.TAELLINGER, tp.TAELLINGER_FORHOLD)
    assert navne("tillaeg_forholdstabeller") == (*tp.FORHOLD_TABELLER, "estate", "organisation")


def test_trinnenes_raekkefoelge_er_r_programmets():
    r = (HER / "apply_tillaeg.R").read_text(encoding="utf-8")
    assert tuple(re.findall('"([a-z_]+)"', re.search(r"^tillaeg_trin <- c\((.*)\)$", r, re.M).group(1))) == bim.TILLAEG_TRIN_RAEKKEFOELGE


# --- nye personer (planens opgave 11) ----------------------------------------------------------------------------

def _ref(v):
    return {"person_id": v} if isinstance(v, int) else {"persona_key": v}


def _kort(noegle, foraeldre=None, familie=None, koen="kvinde", i_familie=None):
    return {"persona_key": noegle, "koen": koen, "familie": None if familie is None else {"med": _ref(familie), "ordinal": None, "enlige": []},
            "foraeldre": None if foraeldre is None else {"personer": [_ref(x) for x in foraeldre], "family_id": i_familie, "slaegt_id": None, "lineage_id": None},
            "kandidater_sha256": "f" * 64}


def _ny_faktum(i, dato=None, visning=True):
    return _faktum(i, None, dato, visning=visning)


def _saet_nye() -> tuple:
    """_saet() og tre nye: p-4 er gift med P1, p-5 er deres barn, og p-6 er nyt barn i P1's og P2's familie F1."""
    ark, data = _saet()
    data["forslag"] += [_f(11, "person.name", "Zindra Quellmose", "p-4"), _f(12, "person.birth", "1741", "p-4"),
                        _f(13, "event.marriage", {"raw": "g. 1762"}, "p-4"), _f(14, "person.name", "Orvil Quellmose", "p-5"), _f(15, "person.name", "Tavia Brombeer", "p-6")]
    data["personaer"] += [{"persona_key": f"p-{i}", "persona_id": _n(800 + i), "person_id": None} for i in (4, 5, 6)]
    data["regler"]["person.name"] = {"regel": "person-name-v1", "dato": False, "faktatype": "navn", "flere": False}
    data["import"]["praedikater"] = sorted([*data["import"]["praedikater"], "person.name"])
    ark["maal"]["fortolkninger"] = [_n(i) for i in (*range(1, 10), *range(11, 16))]
    ark["nye"] = [_kort("p-6", (-1, -2), i_familie=-11), _kort("p-4", familie=-1), _kort("p-5", (-1, "p-4"), koen="mand")]
    ark["fakta"] += [_ny_faktum(11), _ny_faktum(12, _d("1741-01-01", "1741-12-31")), _ny_faktum(14), _ny_faktum(15)]
    ark["vielser"].append({"noegle": _n(13), "family_id": None, "sted_id": None, "bevis": {"art": "persona", "persona_id": _n(801)},
                           "dato": _d("1762-01-01", "1762-12-31", char_from=3, char_to=7)})
    return ark, data


def _virkning(familie, **slags):
    return {"familie": {"family_id" if isinstance(familie, int) else "persona_key": familie}, **{laeser: {"nulevende": {}, "andre": dict(slags)} for laeser in ("anon", "medlem")}}


def _trinene(manifester):
    return [e.split(":")[1] for e in _elementer(manifester) if e.startswith("tillaeg:")]


def test_ny_manifest_trin_payload_og_vielse():
    ark, data = _saet_nye()
    manifester, pakke = _byg(ark, data)
    assert _trinene(manifester) == ["godkendelse"] + ["ny_person"] * 3 + ["person"] * 2 + ["accept"] * 14 + ["ny_familie"] + ["nyt_barn"] * 2 + ["faktum"] * 9 + ["vielse"] * 5
    g = _payload(manifester, "tillaeg:godkendelse:proeve-1")
    assert [n["persona_key"] for n in g["nye"]] == ["p-4", "p-5", "p-6"] and g["nye"][0] == next(n for n in ark["nye"] if n["persona_key"] == "p-4")
    assert [p["persona_key"] for p in g["personer"]] == ["p-1", "p-3"]
    for element in ("ny_person:p-4", "ny_familie:p-4", "nyt_barn:p-5", "nyt_barn:p-6"):
        assert _payload(manifester, f"tillaeg:{element}") == {}
    assert _payload(manifester, f"tillaeg:faktum:{_n(11)}")["person_id"] is None and _payload(manifester, f"tillaeg:faktum:{_n(11)}")["maa_aendre_visning"] is True
    v = _payload(manifester, f"tillaeg:vielse:{_n(13)}")
    assert v["family_id"] is None and v["bevis"] == {"art": "persona", "persona_id": _n(801)}
    # En ny på den anden side af beviset: forslaget står hos den kendte.
    ark["vielser"][-1]["bevis"]["persona_id"] = _n(804)
    data["forslag"][-3] = _f(13, "event.marriage", {"raw": "g. 1762"}, "p-1")
    assert _payload(_byg(ark, data)[0], f"tillaeg:vielse:{_n(13)}")["family_id"] is None
    assert pakke["forventet_vaekst"] == _byg(*_saet())[1]["forventet_vaekst"]
    assert [r["familie"] for r in pakke["nye_virkning"]["familier"]] == [{"family_id": -11}, {"persona_key": "p-4"}]
    assert "nye_virkning" not in _byg(*_saet())[1] and "nye" not in _payload(_byg(*_saet())[0], "tillaeg:godkendelse:proeve-1")
    assert _byg({**_saet()[0], "nye": [], "virkning": []}, _saet()[1])[1].get("nye_virkning") is None


def test_null_kun_for_ny():
    def kode(ret):
        ark, data = _saet_nye()
        ret(ark, data)
        return _kode(ark, data).kode

    fakta = lambda ark, i: next(r for r in ark["fakta"] if r["noegle"] == _n(i))
    assert kode(lambda a, d: fakta(a, 1).update(person_id=None)) == "TILLAEG_PERSON_AFVIGER"
    assert kode(lambda a, d: fakta(a, 11).update(person_id=-1)) == "TILLAEG_PERSON_AFVIGER"
    assert kode(lambda a, d: fakta(a, 11).update(maa_aendre_visning=False)) == "TILLAEG_NY_VISNING"
    assert kode(lambda a, d: a["vielser"][0].update(family_id=None)) == "TILLAEG_VIELSE_FAMILIE"
    assert kode(lambda a, d: (d["forslag"][-3].update(praedikat="event.divorce"), a["vielser"][-1].update(family_id=-12))) == "TILLAEG_VIELSE_FAMILIE"
    assert kode(lambda a, d: a["vielser"][-1]["bevis"].update(persona_id=_n(805))) == "TILLAEG_VIELSE_FAMILIE"
    assert kode(lambda a, d: a["personer"].append({"persona_key": "p-4", "person_id": -4})) == "TILLAEG_PERSON_DOBBELT"
    assert kode(lambda a, d: a["nye"].append(_kort("p-3"))) == "TILLAEG_PERSON_DOBBELT"
    assert kode(lambda a, d: a["nye"].append(_kort("p-2"))) == "TILLAEG_NY_FINDES"
    assert kode(lambda a, d: a["nye"].append(_kort("p-8"))) == "TILLAEG_NOEGLE_UKENDT"
    assert kode(lambda a, d: a["nye"][0].update(koen="x")) == "TILLAEG_ARK_UGYLDIGT"
    assert kode(lambda a, d: a["nye"][1]["familie"].update(med={"persona_key": "p-9"})) == "TILLAEG_ARK_UGYLDIGT"
    assert kode(lambda a, d: a["nye"][1]["familie"].update(med={"person_id": -99})) == "TILLAEG_UDEN_FOR_MAAL"
    assert kode(lambda a, d: a["nye"][0]["foraeldre"].update(family_id=-99)) == "TILLAEG_UDEN_FOR_MAAL"
    assert kode(lambda a, d: a["nye"][0]["foraeldre"].update(family_id=None)) == "TILLAEG_NY_BAAND_KENDTE"
    ark, data = _saet_nye()
    ark["fakta"] = [r for r in ark["fakta"] if r["noegle"] != _n(15)]
    ark["dispositioner"].append({"noegle": f"{_n(15)}#{data['forslag'][-1]['value_sha256']}", "praedikat": "person.name", "grund": "afvist"})
    assert _kode(ark, data).kode == "TILLAEG_NY_UFAERDIG"


def test_raekkefoelge(monkeypatch):
    ark, data = _saet_nye()
    # p-0 er barn af den nye p-5 og P2: p-5's bånd skal være skrevet først, også selv om p-0 sorterer før.
    data["personaer"].append({"persona_key": "p-0", "persona_id": _n(800), "person_id": None})
    data["forslag"].append(_f(16, "person.name", "Ymer Quellmose", "p-0"))
    ark["maal"]["fortolkninger"].append(_n(16))
    ark["fakta"].append(_ny_faktum(16))
    ark["nye"][2]["familie"] = {"med": {"person_id": -2}, "ordinal": None, "enlige": []}
    ark["nye"].insert(0, _kort("p-0", ("p-5", -2)))
    manifester, _ = _byg(ark, data)
    e = _elementer(manifester)
    assert e.index("tillaeg:ny_familie:p-4") < e.index("tillaeg:ny_familie:p-5") < e.index("tillaeg:nyt_barn:p-5") < e.index("tillaeg:nyt_barn:p-0")
    # I et manifest følger elementerne en sum af nøglen; derfor skal hver generation have sit eget, ellers er ordenen et tilfælde.
    hvor = {o["element_id"]: i for i, m in enumerate(manifester) for o in m["operations"]}
    assert hvor["tillaeg:nyt_barn:p-5"] < hvor["tillaeg:nyt_barn:p-0"]
    assert max(i for i, x in enumerate(e) if x.startswith("tillaeg:ny_familie")) < min(i for i, x in enumerate(e) if x.startswith("tillaeg:nyt_barn"))
    ark["nye"][2] = _kort("p-4", ("p-0", -1), familie=-1)
    f = _kode(ark, data)
    assert f.kode == "TILLAEG_NY_BAAND_UMULIGT" and "ring" in str(f)


def test_virkning_familie_lukkes():
    ark, data = _saet_nye()
    uden = _byg(ark, data)[1]["forventet_vaekst"]
    ark["virkning"] = [_virkning(-11, citationer=-1), _virkning("p-4", familier=1, medlemsraekker=1)]
    pakke = _byg(ark, data)[1]
    for laeser in ("anon", "medlem"):
        forskel = {k: pakke["forventet_vaekst"][laeser]["andre"][k] - uden[laeser]["andre"][k] for k in tp.TAELLINGER}
        assert {k: v for k, v in forskel.items() if v} == {"citationer": -1, "familier": 1, "medlemsraekker": 1}
    assert pakke["nye_virkning"] == _byg({k: v for k, v in ark.items() if k != "virkning"}, data)[1]["nye_virkning"]


@pytest.mark.parametrize("raekke", [
    _virkning(-11, citationer=1),                                  # en kendt familie kan kun lukke
    _virkning(-12, citationer=-1),                                 # ingen kort nævner familien
    _virkning("p-5", familier=1),                                  # p-5 har intet ægteskab på sit kort
    _virkning("p-4", familier=2),
    _virkning("p-4", familier=1, medlemsraekker=2),
    _virkning("p-4", familier=1, personer=1),                      # en ny kan ikke måles ind
    _virkning("p-4", familier=1, fakta=1),
    {"familie": {"persona_key": "p-4"}, "anon": {"nulevende": {"familier": 1}, "andre": {}}, "medlem": {"nulevende": {}, "andre": {}}},
])
def test_virkning_uforklaret_stopper(raekke):
    ark, data = _saet_nye()
    ark["virkning"] = [raekke]
    assert _kode(ark, data).kode == "TILLAEG_VIRKNING_UFORKLARET"


def test_virkning_uden_nye_og_to_gange_stopper():
    ark, data = _saet()
    ark["virkning"] = [_virkning(-11, citationer=-1)]
    assert _kode(ark, data).kode == "TILLAEG_VIRKNING_UFORKLARET"
    ark, data = _saet_nye()
    ark["virkning"] = [_virkning(-11, citationer=-1)] * 2
    assert _kode(ark, data).kode == "TILLAEG_VIRKNING_UFORKLARET"


def test_fortryd_aabner_familien_igen():
    ark, data = _saet_nye()
    ark["virkning"] = [_virkning(-11, citationer=-1), _virkning("p-4", familier=1, medlemsraekker=1)]
    frem = _byg(ark, data)[1]["forventet_vaekst"]
    _sat(ark, data, "publiceret", overgange=1)
    tilbage = _byg(ark, data, "fortryd")[1]["forventet_vaekst"]
    assert all(tilbage[l][h][k] == -frem[l][h][k] for l in frem for h in frem[l] for k in tp.TAELLINGER) and tilbage["anon"]["andre"]["citationer"] != 0
    # Målt for sig efter udgivelsen: de målte tal erstatter arkets, og en fjernet ny familie nævnes på sit id.
    fjernet = {"familie": {"family_id": -500}, **{l: {"nulevende": {}, "andre": {"familier": -1}} for l in ("anon", "medlem")}}
    maalt = [_virkning(-11, citationer=1), fjernet]
    faaet = tp.byg(_bytes(ark), data, "fortryd", maalt)[1]["forventet_vaekst"]["anon"]
    assert faaet["andre"]["familier"] == -1 and faaet["andre"]["medlemsraekker"] == tilbage["anon"]["andre"]["medlemsraekker"] + 1
    for forkert in ([_virkning(-11, citationer=-1)], [_virkning(-500, medlemsraekker=1)],
                    [fjernet, {**fjernet, "familie": {"family_id": -501}}]):
        with pytest.raises(bim.ManifestFejl, match="TILLAEG_VIRKNING_UFORKLARET"):
            tp.byg(_bytes(ark), data, "fortryd", forkert)
    with pytest.raises(bim.ManifestFejl, match="TILLAEG_VIRKNING_UFORKLARET"):
        ark2, data2 = _saet_nye()
        tp.byg(_bytes(ark2), data2, "udgiv", maalt)

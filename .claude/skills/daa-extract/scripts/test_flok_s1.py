"""Tests for flok_s1.py — kun opdigtede personer og datoer (repoet er offentligt)."""
from __future__ import annotations

import json
import stat

import pytest

import build_source_evidence_manifest as sem
import flok_s1
from flok_s1 import FlokS1Fejl, noegler, s1_poster, sidekort_db
from test_segment_flok import RETTELSER_FORTL, TEKST, TEKST_FORTL

INDLEDNING = [{"adresse": "I.1", "linjenumre": [3, 3], "pdfsider": [10], "sider": ["1"], "tekst": "Indledning om slægten."}]


def profil(r, antal):
    return {"raw_text_sha256": r["kildetekst_sha256"], "source_id": 990001, "profile_id": "px-s1", "profile_sha256": "0" * 64,
            "segment_version": "px", "expected_counts": {"source_evidence": antal, "person_creates": 0}, "writer_config": {}}


def test_noegleform():
    n = noegler(["B.6.I.4", "B.6.I.4/2", "A.2.-.4", "B.1.-.U", "I.3"], slaegtskode="PX")
    assert [(x["linje"], x["nr_label"]) for x in n.values()] == [
        ("PX-B.6.I", "4a"), ("PX-B.6.I", "4b"), ("PX-A.2.0", "4"), ("PX-B.1.0", "U"), ("PX-I.3.0", "U")]
    assert n["B.6.I.4/2"]["nr_trykt"] == "4" and n["B.1.-.U"]["nr_trykt"] is None
    assert n["A.2.-.4"]["flok"] is None and n["B.6.I.4"]["slaegtled"] == 6 and n["B.6.I.4"]["flok"] == "I"
    assert n["I.3"]["linjekode"] == "I" and n["I.3"]["slaegtled"] == 3


@pytest.mark.parametrize("adresse", ["B.6.I", "b.6.I.4", "B.x.I.4", "B.6.I.4/1", "", "B.6.i.4"])
def test_ukendt_adresseform_afvises(adresse):
    with pytest.raises(FlokS1Fejl) as fejl:
        noegler([adresse], slaegtskode="PX")
    assert str(fejl.value) == "FLOK_ADRESSE_UKENDT"


def test_kollision_afvises():
    with pytest.raises(FlokS1Fejl, match="^FLOK_NOEGLE_DUBLET$"):
        noegler(["A.2.-.4", "A.2.-.4"], slaegtskode="PX")


def test_dublet_uden_foerste_afvises():
    with pytest.raises(FlokS1Fejl, match="^FLOK_DUBLET_UFULDSTAENDIG$"):
        noegler(["A.2.-.4/2"], slaegtskode="PX")


@pytest.mark.parametrize("kode", ["", "px", "P-X", "PX.A"])
def test_slaegtskodens_form(kode):
    with pytest.raises(FlokS1Fejl, match="^FLOK_SLAEGTSKODE$"):
        noegler(["A.2.-.4"], slaegtskode=kode)


def test_s1_godtager_alle_poster():
    r = s1_poster(TEKST, INDLEDNING, slaegtskode="PX")
    m = sem.build_manifest(profil(r, len(r["poster"])), r["kildetekst"].encode(), r["poster"])
    assert len(m["operations"]) == len(r["poster"]) == 9
    noegle = [sem.record_key_of(p) for p in r["poster"]]
    assert len(set(noegle)) == 9 and noegle[0] == "PX-I.1.0-U" and {"PX-A.3.II-2a", "PX-A.3.II-2b"} <= set(noegle)
    assert flok_s1.sideafvigelser(m, r["kildetekst"]) == 0


def test_sidehenvisning_en_og_to_sider():
    delt = TEKST.replace("(fejres\n21. Marts", "(fejres\n#side 2\n\n#pdfside 12\n21. Marts").replace(
        "\n#side 2\n\n#pdfside 12\nPer Prøve\n", "\n#side 3\n")
    delt = delt.replace("Ida Opdigtet:}\n2. {sp:Bo}, f. 1680 † 1681.\n#side 3", "Ida Opdigtet:}\n2. {sp:Bo}, f. 1680 † 1681.\n#side 4")
    r = s1_poster(delt.replace("[Prøvestad.]\n#side 4", "[Prøvestad.]\n#side 5"), [], slaegtskode="PX")
    sider = {p["adresse"]: p["sider"] for p in r["poster"]}
    assert sider["A.1.-.U"] == "11" and sider["A.2.-.2"] == "11-12"
    assert flok_s1.rapport(r)["sideafvigelser"] == 0


def test_fortloebende_form():
    r = s1_poster(TEKST_FORTL, [], slaegtskode="PX", behold_bindestreg=[], form="fortloebende", rettelser=RETTELSER_FORTL)
    assert [sem.record_key_of(p) for p in r["poster"]][-3:] == ["PX-II.2.0-2", "PX-II.2.0-3", "PX-II.3.0-U"]
    assert flok_s1.rapport(r)["sideafvigelser"] == 0
    tekst = flok_s1.slaegtstekst(r["kildetekst"], "px", stamtavle_fra=r["stamtavle_fra"])["raw_text"]
    assert tekst == "Prøveslægten. I. Ole til Testgaard, omtalt i indledningen."
    with pytest.raises(FlokS1Fejl, match="^FLOK_STAMTAVLE_MANGLER$"):
        flok_s1.slaegtstekst(r["kildetekst"], "px")
    assert "stamtavle_fra" not in s1_poster(TEKST, [], slaegtskode="PX")


def test_kildetekst_med_kontrolfejl_afvises(monkeypatch):
    monkeypatch.setattr(flok_s1.kildetekst_af_ocr, "kontroller", lambda *a: ["RAEKKEFOELGE"])
    with pytest.raises(FlokS1Fejl, match="^FLOK_KILDETEKST_KONTROL$"):
        s1_poster(TEKST, [], slaegtskode="PX")


def test_cli_med_form(tmp_path, capsys):
    kilde, ret = tmp_path / "t.txt", tmp_path / "r.json"
    kilde.write_text(TEKST_FORTL, encoding="utf-8")
    ret.write_text(json.dumps(RETTELSER_FORTL), encoding="utf-8")
    assert flok_s1.main([str(kilde), "--slaegtskode", "PX", "--form", "fortloebende", "--rettelser", str(ret)]) == 0
    assert json.loads(capsys.readouterr().out)["poster"] == 12


def test_sidekort_samles():
    assert sidekort_db({10: "7", 11: "8", 12: None}) == [{"pdf_fra": 10, "pdf_til": 11, "trykt_fra": 7}]


def test_sidekort_spring_giver_nyt_spand():
    assert sidekort_db({10: "7", 11: "9"}) == [{"pdf_fra": 10, "pdf_til": 10, "trykt_fra": 7},
                                               {"pdf_fra": 11, "pdf_til": 11, "trykt_fra": 9}]
    assert sidekort_db({10: "7", 11: None, 12: "8"}) == [{"pdf_fra": 10, "pdf_til": 10, "trykt_fra": 7},
                                                         {"pdf_fra": 12, "pdf_til": 12, "trykt_fra": 8}]


def test_sidekort_uden_tal_afvises():
    with pytest.raises(FlokS1Fejl, match="^FLOK_SIDETAL$"):
        sidekort_db({10: "vii"})


def test_konsol_facit_og_private_filer(tmp_path, capsys):
    kilde, ind, ud, kt, facit = (tmp_path / n for n in ("k.txt", "i.json", "ud.json", "kt.txt", "f.json"))
    kilde.write_text(TEKST, encoding="utf-8")
    ind.write_text(json.dumps({"poster": INDLEDNING}), encoding="utf-8")
    arg = [str(kilde), "--indledning", str(ind), "--slaegtskode", "PX"]
    assert flok_s1.main(arg + ["--ud", str(ud), "--kildetekst-ud", str(kt)]) == 0
    vist = capsys.readouterr()
    for ord_ in ("Prøve", "Karen", "Finn", "B.2", "A.3", "PX-"):
        assert ord_ not in vist.out + vist.err
    rapport = json.loads(vist.out)
    assert rapport["poster"] == rapport["s1_operationer"] == 9 and rapport["sideafvigelser"] == 0
    for f in (ud, kt):
        assert stat.S_IMODE(f.stat().st_mode) == 0o600
    facit.write_text(json.dumps(rapport), encoding="utf-8")
    assert flok_s1.main(arg + ["--facit", str(facit)]) == 0
    facit.write_text(json.dumps({**rapport, "poster": 8}), encoding="utf-8")
    assert flok_s1.main(arg + ["--facit", str(facit)]) == 1
    assert "FACIT_AFVIGER poster" in capsys.readouterr().err


def test_ulaest_post_stopper(tmp_path, capsys):
    kilde = tmp_path / "k.txt"
    kilde.write_text(TEKST.replace("Første Slægtled.\n{sp:Ejler", "Første Slægtled.\nII.\nII.\n{sp:Ejler"), encoding="utf-8")
    assert flok_s1.main([str(kilde), "--slaegtskode", "PX"]) == 1
    assert "Ejler" not in capsys.readouterr().err


def test_slaegtstekst_slutter_foer_stamtavlen():
    r = s1_poster(TEKST, [], slaegtskode="PX")
    s = flok_s1.slaegtstekst(r["kildetekst"], "proeve")
    assert s == {"slaegt_slug": "proeve", "raw_text": "Prøveslægten. Indledning om slægten.", "sider": "10"}
    p = {**profil(r, 1), "writer_config": {"helpost_observation_kind": "slaegt_tekst"}}
    assert sem.build_manifest(p, r["kildetekst"].encode(), [], slaegt_tekster=[s])["operations"][0]["source_record_key"] == "slaegt-tekst:proeve"
    with pytest.raises(FlokS1Fejl, match="^FLOK_STAMTAVLE_MANGLER$"):
        flok_s1.slaegtstekst("Kun tekst.", "proeve")


def test_delte_ord_samles_i_hele_kaeden(tmp_path, capsys):
    delt = TEKST.replace("Else Fiktiv", "El-\nse Fiktiv", 1)
    assert delt != TEKST
    foer, efter = (s1_poster(delt, INDLEDNING, slaegtskode="PX", behold_bindestreg=b) for b in (None, []))
    assert sum("El- se Fiktiv" in p["raw_text"] for p in foer["poster"]) == 1 and "samlede_orddelinger" not in foer
    assert sum("Else Fiktiv" in p["raw_text"] for p in efter["poster"]) == 1 and efter["samlede_orddelinger"] >= 1
    m = sem.build_manifest(profil(efter, len(efter["poster"])), efter["kildetekst"].encode(), efter["poster"])
    assert len(m["operations"]) == len(efter["poster"]) and flok_s1.sideafvigelser(m, efter["kildetekst"]) == 0
    kilde, valg = tmp_path / "k.txt", tmp_path / "ord.json"
    kilde.write_text(delt, encoding="utf-8")
    valg.write_text('{"behold_bindestreg": []}', encoding="utf-8")
    assert flok_s1.main([str(kilde), "--slaegtskode", "PX", "--saml-orddeling", str(valg)]) == 0
    assert json.loads(capsys.readouterr().out)["samlede_orddelinger"] == efter["samlede_orddelinger"]


_BOG = "#pdfside 1\nIndledning om slægten Prøve.\nI.\n**Testlinjen.**\n(S. 9)\nFørste Slægtled.\n{sp:Per} Prøve, f. 1700, † 1750. Børn:\nAndet Slægtled.\n%s\n#side 1\n"


@pytest.mark.parametrize("hale, kode", [
    # En nummereret person lige under en ny linje, uden »Første Slægtled.« over sig.
    ("1. {sp:Ole} Prøve, f. 1730, † 1790.\nII.\n**Anden linje.**\n(S. 10)\n1. {sp:Bo} Prøve, f. 1702, † 1760.", "FLOK_ULAESTE_POSTER"),
    # »Tredje Slægtled.« læses som en del af henvisningen, og Oles børn ville blive hans søskende.
    ("1. {sp:Ole} Prøve, f. 1730, † 1790. Børn:\nTredje Slægtled.\n{k:af første Ægteskab med Anna Test:}\n1. {sp:Kaj} Prøve, f. 1760, † 1800.", "FLOK_FORAELDRE_UAFKLAREDE")])
def test_poster_tabes_ikke_og_faar_ikke_forkert_foraelder_i_stilhed(hale, kode):
    assert s1_poster(_BOG % "1. {sp:Ole} Prøve, f. 1730, † 1790.", [], slaegtskode="PX", form="fortloebende")["poster"]
    with pytest.raises(flok_s1.FlokS1Fejl, match=kode):
        s1_poster(_BOG % hale, [], slaegtskode="PX", form="fortloebende")

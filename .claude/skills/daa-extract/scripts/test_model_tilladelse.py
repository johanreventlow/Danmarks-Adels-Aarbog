"""Tests for model_tilladelse.py — kun opdigtede personer og datoer (repoet er offentligt)."""
from __future__ import annotations

import copy
import json
import re
import stat

import pytest

import model_tilladelse as mt
import segment_flok
from model_tilladelse import TilladelseFejl
from test_segment_flok import RETTELSER_FORTL, TEKST, TEKST_FORTL

KILDE = "proeve"
POSTER = [{"record_key": "PX-A.1.0-1", "tekst": "Ole Prøve † 1650.", "status": "doed_i_bogen", "andre": []},
          {"record_key": "PX-A.1.0-2", "tekst": "Bo Prøve, f. 1700.", "status": "foedt_senest_graense", "andre": []},
          {"record_key": "PX-A.1.0-3", "tekst": "Per Prøve.", "status": "uden_eget_aarstal", "andre": []},
          {"record_key": "PX-A.1.0-4", "tekst": "Ib Prøve, f. 1920.", "status": "mulig_nulevende", "andre": []},
          {"record_key": "PX-I.1.0-U", "tekst": "Ane Prøve (1300).", "status": "aeldre_led", "andre": []},
          {"record_key": "slaegt-tekst:px", "tekst": "Om slægten.", "status": "slaegtstekst", "andre": []}]


def ja(noegle, *grunde, poster=POSTER):
    return {noegle: {"tekst_sha256": mt._sha(next(p["tekst"] for p in poster if p["record_key"] == noegle)), "grunde": list(grunde)}}


DOED = ja("PX-A.1.0-3", "uden_eget_aarstal")


def lav(poster=POSTER, afg=DOED):
    return mt.byg_liste(poster, afg, kilde=KILDE)


def lev(liste, **over):
    k = {"leverandoerer": ["anthropic"], "liste_sha256": liste["liste_sha256"], "antal_tilladte": len(liste["tilladte"]),
         "antal_udelukkede": len(liste["udelukkede"]), "koersel_godkendt": {"dato": "2026-01-01", "manifester": ["a" * 64]}, **over}
    return {"schema_version": "model-leverandoerer-1.0", "kilder": {KILDE: k}}


def kode(f, *a, **k):
    with pytest.raises(TilladelseFejl) as e:
        f(*a, **k)
    return e.value.kode


def kontrol(liste, leverandoerer, noegle="PX-A.1.0-1", tekst="Ole Prøve † 1650.", leverandoer="anthropic", kilde=KILDE):
    return mt.kontroller(liste, leverandoerer, kilde=kilde, leverandoer=leverandoer, record_key=noegle, tekst=tekst)


def test_listen_og_grundlag():
    liste = lav()
    assert {t["record_key"]: t["grundlag"] for t in liste["tilladte"]} == {
        "PX-A.1.0-1": "doed_i_bogen", "PX-A.1.0-2": "foedt_senest_graense", "PX-A.1.0-3": "projektejer",
        "PX-I.1.0-U": "aeldre_led", "slaegt-tekst:px": "slaegtstekst"}
    assert [u["record_key"] for u in liste["udelukkede"]] == ["PX-A.1.0-4"]
    assert "Prøve" not in json.dumps(liste, ensure_ascii=False)
    assert lav(list(reversed(POSTER)))["liste_sha256"] == liste["liste_sha256"]


def test_mulig_nulevende_udelukkes_altid():
    assert "PX-A.1.0-4" in {u["record_key"] for u in lav(afg={**DOED, **ja("PX-A.1.0-4"), })["udelukkede"]}


def test_ukendt_grundlag_afvises_selv_om_listen_er_laast():
    for grundlag in ("mulig_nulevende", "uden_eget_aarstal", "", "Projektejer"):
        liste = lav()
        liste["tilladte"][0]["grundlag"] = grundlag
        liste["liste_sha256"] = mt.liste_sha256(liste)
        p = next(p for p in POSTER if p["record_key"] == liste["tilladte"][0]["record_key"])
        assert kode(kontrol, liste, lev(liste), p["record_key"], p["tekst"]) == "MODEL_ALLE_POSTER_IKKE_GODKENDT"


def test_alle_poster_kun_for_en_kilde_projektejeren_har_aabnet():
    liste = mt.byg_liste(POSTER, {}, kilde=KILDE, alle_poster=True)
    assert len(liste["tilladte"]) == len(POSTER) and liste["udelukkede"] == []
    assert {t["record_key"]: t["grundlag"] for t in liste["tilladte"]}["PX-A.1.0-4"] == "alle_poster:mulig_nulevende"
    kontrol(liste, lev(liste, alle_poster="2026-01-01"))
    for forkert in ({}, {"alle_poster": None}, {"alle_poster": True}, {"alle_poster": "ja"}):
        assert not mt.alle_poster_tilladt(lev(liste, **forkert), KILDE)
        assert kode(kontrol, liste, lev(liste, **forkert)) == "MODEL_ALLE_POSTER_IKKE_GODKENDT"
    assert not mt.alle_poster_tilladt(lev(liste, alle_poster="2026-01-01"), "anden")
    flere = lev(liste, alle_poster="2026-01-01")
    flere["kilder"][KILDE]["leverandoerer"] = ["anthropic", "anden"]
    assert kode(kontrol, liste, flere) == "MODEL_ALLE_POSTER_IKKE_GODKENDT"
    blandet = {**liste, "tilladte": liste["tilladte"][1:], "udelukkede": [{k: v for k, v in liste["tilladte"][0].items() if k != "grundlag"}]}
    blandet["liste_sha256"] = mt.liste_sha256(blandet)
    noegle, tekst = next((p["record_key"], p["tekst"]) for p in POSTER if p["record_key"] != blandet["udelukkede"][0]["record_key"])
    assert kode(kontrol, blandet, lev(blandet, alle_poster="2026-01-01"), noegle, tekst) == "MODEL_ALLE_POSTER_IKKE_GODKENDT"


def test_de_rigtige_kilder_med_alle_poster():
    kilder = json.loads(mt.LEVERANDOERFIL.read_text(encoding="utf-8"))["kilder"]
    assert {k for k in kilder if mt.alle_poster_tilladt({"kilder": kilder}, k)} <= {"daa-1929-ahlefeldt"}


def test_fortloebende_form_med_alle_poster():
    kw = {"form": "fortloebende", "rettelser": RETTELSER_FORTL}
    facit = segment_flok.segmenter(TEKST_FORTL, **kw)["rapport"]
    ps = mt.poster_af_kilden(TEKST_FORTL, [], slaegtskode="PX", slug="px", segment_facit=facit, **kw)
    assert len(ps) == 13 and "mulig_nulevende" in {p["status"] for p in ps}
    assert mt.byg_liste(ps, {}, kilde=KILDE, alle_poster=True)["udelukkede"] == []


def test_uden_aarstal_kraever_projektejeren():
    assert "PX-A.1.0-3" in {u["record_key"] for u in lav(afg={})["udelukkede"]}


def test_ukendt_livsstatus_udelukkes():
    assert lav([{**POSTER[0], "status": "ny_status"}])["tilladte"] == []


def test_post_om_andre_der_kan_leve_stopper_til_den_er_afgjort():
    poster = [{**POSTER[0], "andre": ["aegtefaelle_ikke_doed"]}, *POSTER[1:]]
    assert kode(lav, poster) == "MODEL_POST_SKAL_AFGOERES"
    assert "PX-A.1.0-1" in {t["record_key"] for t in lav(poster, {**DOED, **ja("PX-A.1.0-1", "aegtefaelle_ikke_doed")})["tilladte"]}


def test_afgoerelse_gaelder_kun_teksten_og_grundene():
    poster = [{**POSTER[0], "andre": ["kun_doedskors", "foedt_efter_graensen"]}, *POSTER[1:]]
    assert kode(lav, poster, {**DOED, **ja("PX-A.1.0-1", "foedt_efter_graensen")}) == "MODEL_POST_SKAL_AFGOERES"
    fuldt = {**DOED, **ja("PX-A.1.0-1", "foedt_efter_graensen", "kun_doedskors")}
    assert lav(poster, fuldt)
    assert kode(lav, [{**poster[0], "tekst": "Ole Prøve † 1651."}, *POSTER[1:]], fuldt) == "MODEL_POST_SKAL_AFGOERES"
    uden = [*POSTER[:2], {**POSTER[2], "andre": ["aegtefaelle_ikke_doed"]}, *POSTER[3:]]
    assert "PX-A.1.0-3" in {u["record_key"] for u in lav(uden)["udelukkede"]}      # »død« dækker ikke ægtefællen


@pytest.mark.parametrize("tekst, grunde", [
    ("Ole Prøve, f. 1870 † 1940; g. 1900 m. Eva Digt, f. 1875 † 1946.", []),
    ("Ole Prøve, f. 1870 † 1945; g. 1944 m. Eva Digt, f. 1925.", ["aegtefaelle_ikke_doed", "foedt_efter_graensen"]),
    ("Ole Prøve, f. 1870 † 1945; g. 1935 m. Eva Digt.", ["aegtefaelle_ikke_doed"]),
    ("Ole Prøve, f. 1870 † 1945; g. 1900 m. Eva Digt, f. 1875 † 1946 (g. 2° 1940 m. Ib Opdigtet).", ["vielse_efter_1920_i_parentes"]),
    ("Ole Prøve, f. 1870 † 1945; Børn hos Ib, f. i Testby, 1931.", ["foedt_efter_graensen"]),      # over komma
    ("Ole Prøve, f. 1870 † 1945; Børn hos Ib, f.3/5 1931.", ["foedt_efter_graensen"]),            # uden mellemrum
    ("Ole Prøve, f. 1870 † 1945; Børn hos Ib (Prøve), f. (Testby) 1931.", ["foedt_efter_graensen"]),
    ("Ole Prøve, f. 1870 † 1945; Børn hos Ib, f. (jf. 1850) 1931.", ["foedt_efter_graensen"]),    # et tidligere år foran
    ("Ole Prøve, f. 1870 † 1945; Børn: Ib, f. 1890, Bo, f. 1931.", ["boern_uden_vielse", "foedt_efter_graensen"]),     # hver markør for sig
    ("Ole Prøve, f. 1870 † 1945; Ib, f. (tvilling med Bo, f. 1890) 1931.", ["foedt_efter_graensen"]),
    ("Ole Prøve, f. 1870 † 1945; Børn: Ib, født 1890 og Bo, født 1931.", ["boern_uden_vielse", "foedt_efter_graensen"]),
    ("Ole Prøve, f. 1870 i Testby, 1910 Kaptajn † 1945.", []),                                    # året lige efter »f.« afgør
    ("Ole Prøve, f. 1870 † 1945; g. 1900 m. Eva Digt, f. 1875 † 1946 (se S. 4.", ["parentes_uafsluttet"]),
    ("Ole Prøve, f. 1912 † 1918.", ["foedt_efter_graensen"]),
    ("Ole Prøve til Testgaard, levede 1543; g. m. Eva Digt.", []),            # hele posten er for gammel
    ("Ole Prøve til Testgaard; g. m. Eva Digt.", ["aegtefaelle_ikke_doed"]),  # uden årstal: ingen antagelse
    ("Ole Prøve, f. 1870 † 1945, og Eva Digt. Søn: Tredje Slægtled.", ["boern_uden_vielse"]),      # ingen regel har set Eva Digt
    ("Ole Prøve, levede 1543, og Eva Digt. Søn: Tredje Slægtled.", []),
    ("Slægten uddøde. En gren lever endnu ved Ib Prøve, født 1931.", ["foedt_efter_graensen"])])
def test_andre_i_teksten(tekst, grunde):
    assert mt.andre_i_teksten(tekst) == grunde


def test_post_uden_for_listen_afvises():
    liste = lav()
    assert kode(kontrol, liste, lev(liste), noegle="PX-A.1.0-4", tekst="Ib Prøve, f. 1920.") == "MODEL_POST_IKKE_PAA_LISTEN"
    assert kode(kontrol, liste, lev(liste), noegle="PX-Z.9.0-9") == "MODEL_POST_IKKE_PAA_LISTEN"


def test_aendret_tekst_afvises():
    liste = lav()
    kontrol(liste, lev(liste))
    assert kode(kontrol, liste, lev(liste), tekst="Ole Prøve † 1651.") == "MODEL_TEKST_AENDRET"


def test_forkert_leverandoer_og_kilde_afvises():
    liste = lav()
    assert kode(kontrol, liste, lev(liste), leverandoer="openai") == "MODEL_LEVERANDOER_IKKE_TILLADT"
    assert kode(kontrol, liste, lev(liste), kilde="anden") == "MODEL_KILDE_UKENDT"


def test_aendret_liste_afvises():
    liste = lav()
    ny = copy.deepcopy(liste)
    ny["tilladte"].append({"record_key": "PX-A.1.0-4", "tekst_sha256": "0" * 64, "grundlag": "projektejer"})
    assert kode(kontrol, ny, lev(liste)) == "MODEL_LISTE_AFVIGER"                              # sha i filen passer ikke længere
    ny["liste_sha256"] = mt.liste_sha256(ny)
    assert kode(kontrol, ny, lev(liste)) == "MODEL_LISTE_AFVIGER"                              # selvkonsistent, men ikke den låste
    assert kode(kontrol, liste, lev(liste, antal_udelukkede=0)) == "MODEL_LISTE_AFVIGER"


def test_koersel_uden_godkendelse_afvises():
    liste = lav()
    dette = {"kilde": KILDE, "leverandoer": "anthropic", "manifest_sha256": "a" * 64}
    mt.kontroller_koersel(liste, lev(liste), **dette)
    for vaerdi in (None, "", "ja", True, "2026-01-01", {}, {"dato": "2026-01-01"}, {"dato": "i dag", "manifester": ["a" * 64]},
                   {"dato": "2026-01-01", "manifester": []}, {"dato": "2026-01-01", "manifester": "a" * 64},
                   {"dato": "2026-01-01", "manifester": ["b" * 64]}):
        assert kode(mt.kontroller_koersel, liste, lev(liste, koersel_godkendt=vaerdi), **dette) == "MODEL_KOERSEL_IKKE_GODKENDT"


def test_repoets_fil_har_ingen_noegler():
    tekst = mt.LEVERANDOERFIL.read_text(encoding="utf-8")
    assert not re.search(r"[A-Z]{2,4}-[A-Z]\.\d", tekst)
    for kilde in json.loads(tekst)["kilder"].values():
        assert set(kilde) - {"alle_poster"} == {"leverandoerer", "liste_sha256", "antal_tilladte", "antal_udelukkede", "koersel_godkendt"}


def test_kommandolinjen(tmp_path, capsys):
    kilde, afg, ud = tmp_path / "k.txt", tmp_path / "a.json", tmp_path / "liste.json"
    kilde.write_text(TEKST, encoding="utf-8")
    facit = tmp_path / "f.json"
    facit.write_text(json.dumps(segment_flok.segmenter(TEKST)["rapport"]), encoding="utf-8")
    afg.write_text("{}", encoding="utf-8")
    arg = [str(kilde), "--slaegtskode", "PX", "--slug", "px", "--kilde", KILDE, "--segment-facit", str(facit), "--afgoerelser", str(afg), "--ud", str(ud)]
    assert mt.main(arg) == 0
    vist = capsys.readouterr()
    assert "Prøve" not in vist.out + vist.err and "PX-" not in vist.out + vist.err
    liste = json.loads(ud.read_text(encoding="utf-8"))
    assert json.loads(vist.out)["udelukkede"] == len(liste["udelukkede"]) >= 1
    assert "PX-B.2.0-U" in {u["record_key"] for u in liste["udelukkede"]}
    assert stat.S_IMODE(ud.stat().st_mode) == 0o600


def _poster(tekst, **k):
    r = segment_flok.segmenter(tekst)["rapport"]
    return {p["record_key"]: p for p in mt.poster_af_kilden(tekst, [], slaegtskode="PX", slug="px", segment_facit=r, **k)}


def test_sent_doedskors_skal_afgoeres():
    ps = _poster(TEKST.replace("f. 3 Maj 1910 i Testby.", "f. 3 Maj 1910 i Testby † 1911."))
    assert ps["PX-B.2.0-U"]["status"] == "doed_i_bogen" and "kun_doedskors" in ps["PX-B.2.0-U"]["andre"]


def test_slaegtstekst_med_sent_aarstal_skal_afgoeres():
    assert _poster(TEKST)["slaegt-tekst:px"]["andre"] == []
    ps = _poster(TEKST.replace("Indledning om slægten.", "Indledning om slægten, trykt 1931."))
    assert ps["slaegt-tekst:px"]["andre"] == ["aarstal_efter_graensen"]


def test_ulaest_vielse_skal_afgoeres():
    ps = _poster(TEKST.replace("Gift 1670 m. Else Fiktiv", "Gift 1670 Else Fiktiv"))
    assert "vielse_ulaest" in ps["PX-A.2.0-2"]["andre"]


@pytest.mark.parametrize("aar, forventet", [("1670", False), ("1870", True)])
def test_boern_uden_vielsesord_skal_afgoeres(monkeypatch, aar, forventet):
    """Den anden forælder står uden »g. m.«: posten stopper, til den er afgjort, medmindre alt i den er gammelt nok."""
    noegle = "PX-A.2.0-2"
    tekst = f"Ole Prøve, levede {aar}, og Else Fiktiv. Søn: Tredje Slægtled."
    s1, segmenter = mt.flok_s1.s1_poster, segment_flok.segmenter

    def ret(poster, felt):
        for p in poster:
            if p["adresse"] == "A.2.-.2":
                p[felt] = tekst
    def ny_s1(*a, **k):
        ud = s1(*a, **k); ret(ud["poster"], "raw_text"); return ud
    def ny_segmenter(*a, **k):
        ud = segmenter(*a, **k); ret(ud["poster"], "tekst"); return ud
    monkeypatch.setattr(mt.flok_s1, "s1_poster", ny_s1)
    monkeypatch.setattr(mt.segment_flok, "segmenter", ny_segmenter)
    p = _poster(TEKST)[noegle]
    assert p["tekst"] == tekst and p["andre"] == (["boern_uden_vielse"] if forventet else [])
    if forventet:
        assert kode(mt.byg_liste, [{**p, "status": "doed_i_bogen"}], {}, kilde=KILDE) == "MODEL_POST_SKAL_AFGOERES"


def test_usikker_opdeling_kraever_facit(monkeypatch):
    r = segment_flok.segmenter(TEKST)
    r["rapport"]["mulige_poststarter"] = [17]
    monkeypatch.setattr(mt.segment_flok, "segmenter", lambda _t, *_: r)
    assert kode(mt.poster_af_kilden, TEKST, [], slaegtskode="PX", slug="px") == "MODEL_OPDELING_IKKE_LAAST"
    assert kode(mt.poster_af_kilden, TEKST, [], slaegtskode="PX", slug="px", segment_facit={}) == "MODEL_OPDELING_IKKE_LAAST"
    assert mt.poster_af_kilden(TEKST, [], slaegtskode="PX", slug="px", segment_facit=r["rapport"])


def test_listen_bindes_til_den_samlede_tekst():
    delt = TEKST.replace("Else Fiktiv", "El-\nse Fiktiv", 1)
    s1 = {f"{p['linje']}-{p['nr_label']}": p["raw_text"] for p in mt.flok_s1.s1_poster(delt, [], slaegtskode="PX", behold_bindestreg=[])["poster"]}
    ps = _poster(delt, behold_bindestreg=[])
    assert {k: p["tekst"] for k, p in ps.items() if k in s1} == s1 and any("Else Fiktiv" in t for t in s1.values())

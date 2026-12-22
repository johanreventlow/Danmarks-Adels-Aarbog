"""Tests for kandidatgate.py (7b L1b, Task 5). Alle nøgler og navne er opdigtede; gate-filen er den, `import-gate` skriver."""
from __future__ import annotations

import copy
import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import kandidatgate as kg  # noqa: E402
import run_import_chain as rc  # noqa: E402

HEX = "a" * 64


def _klynge(medlemmer, udfald, prod=(), egne=(), aarsag=()):
    return {"klynge_id": f"k-{'-'.join(medlemmer)}", "medlemmer": list(medlemmer), "klynge_udfald": "sikker",
            "prod_kandidater": [{"person_id": p, "score": s} for p, s in prod],
            "egne_kandidater": [{"person_id": r, "persona_keys": ["x"], "score": s} for r, s in egne],
            "udfald": udfald, "aarsag": list(aarsag), "uden_navn": False, "kort_hash": f"h-{'-'.join(medlemmer)}"}


def _gate(*klynger, led="A"):
    return {"gate_version": "import-gate-1", "led": led, "cfg": {"kandidat": 0.5, "sikker": 0.7}, "klynger": list(klynger),
            "registrering": [], "gate_input_sha256": HEX}


def _pakke():
    return {"schema_version": ap.SCHEMA_VERSION, "import_key": "opdigtet-import",
            "profiles": [{"profile_id": "profil-a", "profile_sha256": HEX}], "runner_output": [], "afgoerelser": []}


def _gate_med_kort():
    # p1 og p2 er hver sin klynge: en klynge af ægtefæller uden hovedpost er et kort (egen test nedenfor).
    return _gate(_klynge(["p1"], "ny_person"), _klynge(["p2"], "ny_person"), _klynge(["p3"], "kort", prod=[(7, 0.5575)], aarsag=["prod_kandidat"]),
                 _klynge(["p4"], "samme_klynge", egne=[(9, 1.0)]), led="B")


def _afgoerelse(gate, pakke, persona_key, valg="ny_person"):
    kl = next(k for k in gate["klynger"] if persona_key in k["medlemmer"])
    return {"noegle": kg.persona_noegle(persona_key), "art": "kort", "valg": valg, "profile_id": "profil-a",
            "begrundelse": "opdigtet afgørelse", "input_sha256": kg.persona_input_sha256(gate, kl)}


def test_gate_til_pakke_lægger_alle_udfald_i_pakken():
    gate = _gate_med_kort()
    pakke = kg.gate_til_pakke(gate, _pakke())
    ro = {r["noegle"]["persona_key"]: r for r in pakke["runner_output"]}
    assert sorted(ro) == ["p1", "p2", "p3", "p4"]
    assert all(r["noegle"] == {"persona_key": k, "klasse": "identity_rule"} for k, r in ro.items())
    assert {k: r["forslag"]["udfald"] for k, r in ro.items()} == {"p1": "ny_person", "p2": "ny_person", "p3": "kort",
                                                                   "p4": "samme_klynge"}
    assert ro["p1"]["forslag"]["medlemmer"] == ["p1"]
    assert ro["p3"]["forslag"]["prod_kandidater"] == [{"person_id": 7, "score": 0.5575}]
    assert all(r["model"] == kg.MODEL for r in ro.values())


def test_gate_til_pakke_er_deterministisk_og_muterer_ikke():
    gate, original = _gate_med_kort(), _pakke()
    kopi = copy.deepcopy(original)
    a = kg.gate_til_pakke(gate, original)
    b = kg.gate_til_pakke(copy.deepcopy(gate), original)
    assert original == kopi
    assert ap.package_sha256(a) == ap.package_sha256(b)
    # Samme gate to gange giver ikke dubletter.
    assert len(kg.gate_til_pakke(gate, a)["runner_output"]) == 4


def test_gate_til_pakke_er_gyldig_naar_klassen_er_registreret():
    # identity_rule står i KLASSER_MED_AFGOERELSE (Task 20b); formen skal passe til pakkens nøgleregler (id-fri nøgle).
    gate = _gate_med_kort()
    pakke = kg.gate_til_pakke(gate, _pakke())
    pakke["afgoerelser"].append(_afgoerelse(gate, pakke, "p3"))
    ap.validate_package(pakke)


def test_input_sha_er_lokal_og_aendres_med_kort_hash_eller_taerskler():
    gate = _gate_med_kort()
    kl = gate["klynger"][1]
    a = kg.persona_input_sha256(gate, kl)
    # Eksportens globale hash er IKKE med (I3): en urelateret ændring i basen gør ikke afgørelsen forældet.
    andre = copy.deepcopy(gate)
    andre["gate_input_sha256"] = "b" * 64
    assert kg.persona_input_sha256(andre, andre["klynger"][1]) == a
    andre = copy.deepcopy(gate)
    andre["klynger"][1]["kort_hash"] = "ny"
    assert kg.persona_input_sha256(andre, andre["klynger"][1]) != a
    andre = copy.deepcopy(gate)
    andre["cfg"]["sikker"] = 0.8
    assert kg.persona_input_sha256(andre, andre["klynger"][1]) != a


def test_kort_stopper_kaeden():
    gate = _gate_med_kort()
    pakke = kg.gate_til_pakke(gate, _pakke())
    st = kg.identitet_status(gate, pakke)
    assert st["status"] == "venter_paa_identitet"
    k = next(x for x in gate["klynger"] if "p3" in x["medlemmer"])
    assert st["aabne_kort"] == [{"persona_key": "p3", "klynge_id": "k-p3", "aarsag": ["prod_kandidat"],
                                 "input_sha256": kg.persona_input_sha256(gate, k), "valg": ["ny_person", "kort_samme", "opret_ikke"],
                                 "egne_kandidater": [],
                                 "prod_kandidater": [{"rang": i + 1, "person_id": c["person_id"], "score": c["score"]}
                                                     for i, c in enumerate(k["prod_kandidater"])]}]
    assert kg.EXIT_IDENTITET == 6 == rc.EXIT["venter_paa_identitet"]   # 20e: koden er flyttet ind i kædens EXIT


def test_afgjort_kort_slipper_kaeden_igennem():
    gate = _gate_med_kort()
    pakke = kg.gate_til_pakke(gate, _pakke())
    pakke["afgoerelser"].append(_afgoerelse(gate, pakke, "p3"))
    st = kg.identitet_status(gate, pakke)
    assert st["status"] == "identitet_klar" and st["aabne_kort"] == []


def test_forældet_eller_ugyldig_afgoerelse_holder_kortet_aabent():
    gate = _gate_med_kort()
    pakke = kg.gate_til_pakke(gate, _pakke())
    forkert_sha = {**_afgoerelse(gate, pakke, "p3"), "input_sha256": "c" * 64}
    ukendt_valg = {**_afgoerelse(gate, pakke, "p3"), "valg": "vilkaarligt"}
    forkert_art = {**_afgoerelse(gate, pakke, "p3"), "art": "gennemsyn"}
    for afg in (forkert_sha, ukendt_valg, forkert_art):
        p = {**pakke, "afgoerelser": [afg]}
        assert kg.identitet_status(gate, p)["status"] == "venter_paa_identitet"


def test_pakke_der_ikke_matcher_gaten_afvises():
    gate = _gate_med_kort()
    pakke = kg.gate_til_pakke(gate, _pakke())
    pakke["runner_output"][0]["input_sha256"] = "d" * 64
    with pytest.raises(kg.GateFejl) as e:
        kg.identitet_status(gate, pakke)
    assert e.value.kode == "GATE_PAKKE_AFVIGER"
    with pytest.raises(kg.GateFejl):
        kg.identitet_status(gate, _pakke())   # gaten er aldrig lagt i pakken


def test_gate_med_dubleret_persona_afvises():
    gate = _gate(_klynge(["p1"], "ny_person"), _klynge(["p1"], "ny_person"))
    with pytest.raises(kg.GateFejl):
        kg.gate_til_pakke(gate, _pakke())


def test_main_giver_exit_6_ved_kort_og_0_naar_alt_er_afgjort(tmp_path):
    gate = _gate_med_kort()
    gate_sti, pakke_sti, ud_sti = tmp_path / "gate.json", tmp_path / "pakke.json", tmp_path / "ud.json"
    gate_sti.write_text(json.dumps(gate), encoding="utf-8")
    pakke_sti.write_text(json.dumps(_pakke()), encoding="utf-8")
    assert kg.main(["--gate", str(gate_sti), "--pakke", str(pakke_sti), "--out", str(ud_sti)]) == 6
    ud = json.loads(ud_sti.read_text(encoding="utf-8"))
    assert len(ud["runner_output"]) == 4
    ud["afgoerelser"].append(_afgoerelse(gate, ud, "p3"))
    ud_sti.write_text(json.dumps(ud), encoding="utf-8")
    assert kg.main(["--gate", str(gate_sti), "--pakke", str(ud_sti), "--out", str(tmp_path / "ud2.json")]) == 0


def test_forældet_afgoerelse_lukkes_ikke_af_anden_art_paa_samme_noegle():
    # I5 (reviewerens sonde): en forældet kort-afgørelse plus en gennemsyn-afgørelse med aktuel sha lukker ikke kortet.
    gate = _gate_med_kort()
    pakke = kg.gate_til_pakke(gate, _pakke())
    aktuel = _afgoerelse(gate, pakke, "p3")
    pakke["afgoerelser"] = [{**aktuel, "input_sha256": "c" * 64}, {**aktuel, "art": "gennemsyn"}]
    assert kg.identitet_status(gate, pakke)["status"] == "venter_paa_identitet"
    pakke["afgoerelser"].append(aktuel)
    assert kg.identitet_status(gate, pakke)["status"] == "identitet_klar"


def test_kort_samme_person_tillader_negative_id_som_fixturerne_bruger():
    # MINDRE 6: `-?` i KORT_SAMME_PERSON_RE; id'et skal stadig stå i kandidatlisten, og 0, `-0` og foranstillet nul er ikke id'er.
    assert kg.kort_samme_person("kort_samme:-990061") == -990061 and kg.kort_samme_person("kort_samme:7") == 7
    klynge = _klynge(["p3"], "kort", prod=[(-990061, 0.9), (7, 0.5)])
    assert kg.valg_gyldigt("kort_samme:-990061", klynge) and not kg.valg_gyldigt("kort_samme:-5", klynge)
    for ugyldig in ("kort_samme:-0", "kort_samme:0", "kort_samme:-", "kort_samme:--5", "kort_samme:-05", "kort_samme:+7"):
        assert kg.kort_samme_person(ugyldig) is None, ugyldig


# --- opret_ikke og led B's valg (tillægstrinnet) ------------------------------------------------------------------------

def _med(gate, *afg):
    p = kg.gate_til_pakke(gate, _pakke())
    p["afgoerelser"].extend(afg)
    return p


def test_opret_ikke_tager_en_post_ud_ogsaa_af_en_klynge_gaten_selv_har_dannet():
    gate = _gate(_klynge(["p1", "p2"], "ny_person"), _klynge(["p3"], "kort", prod=[(7, 0.6)]))
    pakke = _med(gate, _afgoerelse(gate, None, "p1", "opret_ikke"), _afgoerelse(gate, None, "p3", "opret_ikke"))
    k = gate["klynger"]
    assert kg.aabne_kort(gate, pakke) == []
    assert [kg.afgjort_valg(gate, pakke, m, kl) for m, kl in (("p1", k[0]), ("p2", k[0]), ("p3", k[1]))] == ["opret_ikke", "klynge", "opret_ikke"]


def test_et_foraeldet_opret_ikke_aabner_kortet_igen_i_stedet_for_at_blive_ignoreret():
    gate = _gate(_klynge(["p1", "p2"], "ny_person"))
    foraeldet = {**_afgoerelse(gate, None, "p1", "opret_ikke"), "input_sha256": "c" * 64}
    kort = kg.aabne_kort(gate, _med(gate, foraeldet))
    assert [(k["persona_key"], k["valg"], k["aarsag"]) for k in kort] == [("p1", ["klynge", "opret_ikke"], ["afgoerelse_foraeldet"])]
    assert kg.aabne_kort(gate, _med(gate, foraeldet, _afgoerelse(gate, None, "p1", "klynge"))) == []


@pytest.mark.parametrize("valg,led", [("kort_samme:7", "A"), ("kort_samme", "A"), ("ny_person", "A"), ("klynge:x", "B"), ("noget andet", "A")])
def test_ethvert_foraeldet_svar_aabner_kortet_naar_gaten_ellers_selv_ville_afgoere_posten(valg, led):
    """Codex' slutreview, fund 4: kandidaten bag svaret faldt ud, og gaten ville nu selv vælge noget andet end redaktøren."""
    gate = _gate(_klynge(["p1"], "ny_person"), led=led)
    foraeldet = {**_afgoerelse(gate, None, "p1", valg), "input_sha256": "c" * 64}
    assert [(k["persona_key"], k["aarsag"]) for k in kg.aabne_kort(gate, _med(gate, foraeldet))] == [("p1", ["afgoerelse_foraeldet"])]
    assert kg.aabne_kort(gate, _med(gate, foraeldet, _afgoerelse(gate, None, "p1", "ny_person"))) == []


def test_en_klynge_af_aegtefaeller_uden_hovedpost_er_et_kort_pr_medlem():
    gate = _gate(_klynge(["a#1", "b#1"], "ny_person"), led="B")
    kort = kg.aabne_kort(gate, _med(gate))
    assert [(k["persona_key"], k["valg"], k["aarsag"]) for k in kort] == [
        (p, ["ny_person", "opret_ikke"], ["aegtefaelleklynge_uden_hovedpost"]) for p in ("a#1", "b#1")]
    assert kg.aabne_kort(gate, _med(gate, _afgoerelse(gate, None, "a#1"), _afgoerelse(gate, None, "b#1", "opret_ikke"))) == []


def test_led_b_klynge_peger_paa_en_egen_kandidat():
    en = _klynge(["a#1"], "kort", egne=[(9, 0.6)])
    to = {**_klynge(["b#1"], "kort"), "egne_kandidater": [{"person_id": 9, "persona_keys": ["x"], "score": 0.6},
                                                          {"person_id": 10, "persona_keys": ["y", "z"], "score": 0.6}]}
    assert kg.gyldige_valg(en, "B") == ["ny_person", "klynge", "opret_ikke"]
    assert kg.gyldige_valg(to, "B") == ["ny_person", "klynge:x", "klynge:y", "opret_ikke"]
    assert kg.valg_gyldigt("klynge", en, "B") and not kg.valg_gyldigt("klynge", to, "B") and not kg.valg_gyldigt("klynge", _klynge(["c"], "kort"), "B")
    assert kg.valg_gyldigt("klynge:z", to, "B") and not kg.valg_gyldigt("klynge:q", to, "B") and not kg.valg_gyldigt("klynge:z", to, "A")

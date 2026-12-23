"""Tests for 7b L1b Task 20h: byg_godkendelse_input.py (godkendelsens inputfil). Alle data er opdigtede."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import byg_godkendelse_input as bgi  # noqa: E402
import run_import_chain as rc  # noqa: E402
from reimport_profile import load_profile  # noqa: E402
from test_prepare_import_chain import _gate, _eksport, inputs, read, write  # noqa: E402,F401

RYGRAD_FIL = HER.parent / "references" / "reimport-profiles" / "daa-2018-20-r2-rygrad-v1.json"
KP = bim.kaedeprofil(load_profile(RYGRAD_FIL))
VIELSE = "11111111-1111-4111-8111-111111111111#" + "a" * 64


def afg(praedikat, noegle, valg, *, sha=None, art="kort", profil=None, klasse="disposition"):
    return {"noegle": {"record_key": noegle, "praedikat": praedikat, "klasse": klasse}, "art": art, "valg": valg,
            "input_sha256": sha or ap.input_sha256("kort", {"art": praedikat, "noegle": noegle}),
            "profile_id": profil or KP["profile_id"], "begrundelse": "opdigtet"}


def pakke(*afgoerelser):
    return {"schema_version": ap.SCHEMA_VERSION, "import_key": "test", "runner_output": [], "afgoerelser": list(afgoerelser),
            "profiles": [{"profile_id": KP["profile_id"], "profile_sha256": KP["profile_sha256"]}]}


EKSPORT = {"records": [{"record_key": "test:r1", "occurrence_id": "o1", "occurrence_key": "ok-1"}]}


def kode(fejl):
    return str(fejl.value).split(":")[0]


# --- disposition_element og dispositioner_fra_afgoerelser ----------------------------------------------------------------

@pytest.mark.parametrize("praedikat,noegle,valg,raekke", [
    ("hovedpost", "test:r1", "ikke_oprettet", {"art": "hovedpost", "noegle": "test:r1", "vaerdi": {"grund": "ikke_oprettet"}}),
    ("hovedpost", "test:r1", "prod_person", {"art": "hovedpost", "noegle": "test:r1", "vaerdi": {"grund": "prod_person"}}),
    ("aegteskab", VIELSE, "familie", {"art": "aegteskab", "noegle": VIELSE, "vaerdi": {"valg": "familie"}}),
    ("aegteskab", VIELSE, "nn", {"art": "aegteskab", "noegle": VIELSE, "vaerdi": {"valg": "disposition", "grund": "nn"}}),
    ("klausul", "ok-1", "ikke_aegteskab-2", {"art": "aegteskab", "noegle": "klausul:ok-1",
                                             "vaerdi": {"valg": "klausul", "grund": "ikke_aegteskab", "daekker": 2}}),
    ("klausul", "ok-1", "overset_godkendt-1", {"art": "aegteskab", "noegle": "klausul:ok-1",
                                               "vaerdi": {"valg": "klausul", "grund": "overset_godkendt", "daekker": 1}}),
])
def test_elementet_bygger_praecis_den_dispositionsraekke_godkendelsen_kraever(praedikat, noegle, valg, raekke):
    e = bgi.disposition_element(praedikat, noegle, valg)
    assert e["dependency_class"] == "disposition"
    assert (bim.byg_klausul_disposition if praedikat == "klausul" else bim.byg_disposition)(e, None, {}) == raekke


@pytest.mark.parametrize("praedikat,noegle,valg", [
    ("hovedpost", "test:r1", "familie"), ("hovedpost", "test:r1", "gaet"), ("aegteskab", VIELSE, "ikke_aegteskab-1"),
    ("klausul", "ok-1", "ikke_aegteskab"), ("klausul", "ok-1", "ikke_aegteskab-0"), ("klausul", "ok-1", "andet-1"),
    ("hovedpost", "12345", "ikke_oprettet")])
def test_ukendt_valg_eller_noegle_giver_valueerror(praedikat, noegle, valg):
    with pytest.raises(ValueError):
        bgi.disposition_element(praedikat, noegle, valg)


def test_afgoerelser_giver_sorterede_elementer_og_springer_slaegtskortene_over():
    slaegt = {"noegle": {"record_key": "test:r1", "klasse": "disposition"}, "art": "kort", "valg": "a-slug",
              "input_sha256": "9" * 64, "profile_id": KP["profile_id"], "begrundelse": "opdigtet"}
    p = pakke(afg("klausul", "ok-1", "ikke_aegteskab-1"), slaegt, afg("hovedpost", "test:r1", "prod_person"),
              afg("aegteskab", VIELSE, "familie"))
    ud = bgi.dispositioner_fra_afgoerelser(p, KP, EKSPORT)
    assert [e["noegle"] for e in ud] == sorted([e["noegle"] for e in ud], key=json.dumps)
    assert len(ud) == 3
    assert {json.dumps(e["noegle"], sort_keys=True) for e in ud} == {
        json.dumps({"art": "hovedpost", "noegle": "test:r1"}, sort_keys=True),
        json.dumps({"art": "aegteskab", "noegle": VIELSE}, sort_keys=True),
        json.dumps({"art": "aegteskab", "noegle": "klausul:ok-1"}, sort_keys=True)}
    assert ud == bgi.dispositioner_fra_afgoerelser(pakke(*reversed(p["afgoerelser"])), KP, EKSPORT)   # rækkefølgen i pakken er uden betydning


@pytest.mark.parametrize("a,forventet", [
    (afg("hovedpost", "test:r1", "prod_person", sha="0" * 64), "BYG_INPUT_DISPOSITION_FORAELDET"),
    (afg("hovedpost", "test:findes-ikke", "prod_person"), "BYG_INPUT_DISPOSITION_UKENDT_NOEGLE"),
    (afg("klausul", "ok-findes-ikke", "ikke_aegteskab-1"), "BYG_INPUT_DISPOSITION_UKENDT_NOEGLE"),
    (afg("aegteskab", "ikke-en-vielse", "familie"), "BYG_INPUT_DISPOSITION_UKENDT_NOEGLE"),
    (afg("hovedpost", "test:r1", "gaet"), "BYG_INPUT_DISPOSITION_UGYLDIG"),
    (afg("hovedpost", "test:r1", "prod_person", art="gennemsyn"), "BYG_INPUT_DISPOSITION_UGYLDIG"),
    (afg("ukendt", "test:r1", "prod_person"), "BYG_INPUT_DISPOSITION_UGYLDIG"),
])
def test_forkert_afgoerelse_stopper_med_en_kode_aldrig_et_gaet(a, forventet):
    with pytest.raises(rc.KaedeFejl) as fejl:
        bgi.dispositioner_fra_afgoerelser(pakke(a), KP, EKSPORT)
    assert kode(fejl) == forventet


def test_afgoerelse_for_anden_profil_afvises():
    p = pakke(afg("hovedpost", "test:r1", "prod_person", profil="en-anden"))
    p["profiles"].append({"profile_id": "en-anden", "profile_sha256": "1" * 64})
    with pytest.raises(rc.KaedeFejl) as fejl:
        bgi.dispositioner_fra_afgoerelser(p, KP, EKSPORT)
    assert kode(fejl) == "BYG_INPUT_DISPOSITION_UGYLDIG"


def test_pakke_uden_rygradsprofilen_afvises():
    p = {**pakke(), "profiles": [{"profile_id": KP["profile_id"], "profile_sha256": "1" * 64}]}
    with pytest.raises(rc.KaedeFejl) as fejl:
        bgi.dispositioner_fra_afgoerelser(p, KP, EKSPORT)
    assert kode(fejl) == "KAEDE_PROFIL_AFVIGER"


# --- hele værktøjet med den rigtige kæde (som krydstjekkets tests) ------------------------------------------------------

def _med_noegler(ind):
    for r in ind["records"]:
        r["occurrence_id"] = "o-" + r["record_key"]
        r["occurrence_key"] = "ok-" + r["record_key"]


def _vaerktoej(inputs, tmp_path, *, preview_gen=1, aendr=_med_noegler, kaede_afg=(), bundet="ingen", **kw):
    """`bundet`: krydstjekfilens sha, som kæden har gemt ved S4 (None = ingen fil; "ingen" = kæden har ikke passeret porten, ingen fil skrevet)."""
    kopi, f_key, b_key, options = _gate(inputs, tmp_path, preview_gen=preview_gen, manifest_gen=preview_gen)
    psql = _eksport(tmp_path, kopi, f_key, aendr=aendr)["psql"]
    (kopi / "profiler").mkdir(exist_ok=True)
    (kopi / "profiler" / "rygrad.json").write_bytes(RYGRAD_FIL.read_bytes())
    if bundet != "ingen":
        rc._bind_krydstjek(kopi, bundet)
    afgfil = write(tmp_path / "l1b-pakke.json", pakke(*kaede_afg))
    args = ["--kaede", str(kopi / rc.ORIGINAL), "--fase1-sha256", hashlib.sha256((kopi / rc.FASE1_GRUNDLAG).read_bytes()).hexdigest(),
            "--fase2-sha256", options["fase2_sha"], "--afgoerelser", str(afgfil),
            "--afgoerelser-sha256", hashlib.sha256(afgfil.read_bytes()).hexdigest(), "--ud", str(tmp_path / "ud.json")]
    return kopi, f_key, b_key, args, psql


def test_vaerktoejet_skriver_par_og_dispositioner_i_driverens_form(inputs, tmp_path, capsys):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, bundet=None)
    capsys.readouterr()   # fixturen skriver sine egne rapporter
    assert bgi.main(args, psql=psql) == 0
    ud = tmp_path / "ud.json"
    d = json.loads(ud.read_text(encoding="utf-8"))
    assert set(d) == {"disposition", "par", "navnepar", "grundlag"} and d["disposition"] == [] and d["navnepar"] == []
    # Codex-review af #786, fund 5: filen bærer sit grundlag (importen og krydstjekkets afgørelsesfil; her ingen), som kæden kontrollerer
    import_id = read(kopi / rc.ORIGINAL)["import_id"]
    assert d["grundlag"] == {"import_id": import_id, "krydstjek_afgoerelser_sha256": None}
    assert [r["noegle"] for r in d["par"]] == [f"{b_key}:{f_key}"]
    assert d["par"][0]["art"] == "foraeldre_par"
    assert d["par"][0]["vaerdi"]["klausuler"][0]["occurrence_key"] == "ok-" + f_key
    rapport = json.loads(capsys.readouterr().out)
    assert rapport == {"status": "skrevet", "sha256": hashlib.sha256(ud.read_bytes()).hexdigest(), "disposition": 0, "par": 1, "navnepar": 0}
    assert (ud.stat().st_mode & 0o777) == 0o600
    # driveren accepterer filen uændret (samme form og sha-pin)
    r = rc._Rygrad.__new__(rc._Rygrad)
    r.filer, r.pakke, r.kp = {"godkendelse_input": (ud, rapport["sha256"])}, pakke(), KP
    r.basis, r.import_id = kopi, import_id
    assert r.godkendelse_input() == d
    # ... men ikke, når porten før S4 er bundet til en anden afgørelsesfil (fx efter et nyt krydstjek med par_forkert)
    (kopi / rc.KRYDSTJEK_BUNDET).unlink()
    rc._bind_krydstjek(kopi, "5" * 64)
    with pytest.raises(rc.KaedeFejl) as e:
        r.godkendelse_input()
    assert kode(e) == "KAEDE_GODKENDELSE_INPUT_GRUNDLAG_AFVIGER"


def test_vaerktoejet_er_deterministisk(inputs, tmp_path):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, bundet=None)
    assert bgi.main(args, psql=psql) == 0
    foerste = (tmp_path / "ud.json").read_bytes()
    assert bgi.main(args, psql=psql) == 0
    assert (tmp_path / "ud.json").read_bytes() == foerste


def test_vaerktoejet_tager_dispositioner_fra_afgoerelsespakken(inputs, tmp_path):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, bundet=None)
    afgfil = write(tmp_path / "l1b-pakke.json", pakke(afg("hovedpost", f_key, "prod_person"), afg("klausul", "ok-" + f_key, "ikke_aegteskab-1")))
    args[args.index("--afgoerelser") + 1] = str(afgfil)
    args[args.index("--afgoerelser-sha256") + 1] = hashlib.sha256(afgfil.read_bytes()).hexdigest()
    assert bgi.main(args, psql=psql) == 0
    d = json.loads((tmp_path / "ud.json").read_text(encoding="utf-8"))
    assert [e["noegle"] for e in d["disposition"]] == [{"art": "aegteskab", "noegle": "klausul:ok-" + f_key},
                                                       {"art": "hovedpost", "noegle": f_key}]


def test_aaben_afvigelse_stopper_og_skriver_intet(inputs, tmp_path, capsys):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, preview_gen=0, bundet=None)   # barnet står i forælderens led: afviger
    assert bgi.main(args, psql=psql) == 2
    assert "BYG_INPUT_KRYDSTJEK_AABEN" in capsys.readouterr().err
    assert not (tmp_path / "ud.json").exists()


def test_eksport_uden_occurrence_key_stopper(inputs, tmp_path, capsys):
    def uden(ind):
        _med_noegler(ind)
        del ind["records"][0]["occurrence_key"]
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, aendr=uden, bundet=None)
    assert bgi.main(args, psql=psql) == 2
    assert "BYG_INPUT_EKSPORT_UDEN_OCCURRENCE_KEY" in capsys.readouterr().err
    assert not (tmp_path / "ud.json").exists()


def test_klausul_med_ukendt_occurrence_id_stopper(inputs, tmp_path, capsys):
    def ukendt(ind):
        _med_noegler(ind)
        ind["klausuler"][0]["occurrence_id"] = "o-findes-ikke"
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, aendr=ukendt, bundet=None)
    assert bgi.main(args, psql=psql) == 2
    assert "BYG_INPUT_PAR_UDEN_OCCURRENCE_KEY" in capsys.readouterr().err


def test_forkert_afgoerelses_sha_stopper(inputs, tmp_path, capsys):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, bundet=None)
    args[args.index("--afgoerelser-sha256") + 1] = "0" * 64
    assert bgi.main(args, psql=psql) == 2
    assert "KAEDE_AFGOERELSER_UGYLDIG" in capsys.readouterr().err


def test_forkert_fase1_sha_stopper(inputs, tmp_path, capsys):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, bundet=None)
    args[args.index("--fase1-sha256") + 1] = "0" * 64
    assert bgi.main(args, psql=psql) == 2
    assert "KAEDE_FASE1_AFVIGER" in capsys.readouterr().err


# --- MINDRE 3: krydstjekkets afgørelsesfil er den, kæden brugte ved S4 -----------------------------------------------------

def test_vaerktoejet_kraever_at_kaeden_har_passeret_porten_for_s4(inputs, tmp_path, capsys):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path)   # ingen krydstjek-bundet.json
    assert bgi.main(args, psql=psql) == 2
    assert "KAEDE_KRYDSTJEK_UBUNDET" in capsys.readouterr().err
    assert not (tmp_path / "ud.json").exists()


def test_vaerktoejet_afviser_en_anden_krydstjekfil_end_kaedens(inputs, tmp_path, capsys):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, bundet="a" * 64)   # kæden brugte en fil; værktøjet får ingen
    assert bgi.main(args, psql=psql) == 2
    assert "BYG_INPUT_KRYDSTJEK_AFVIGER" in capsys.readouterr().err
    fil = write(tmp_path / "krydstjek.json", pakke())
    sha = hashlib.sha256(fil.read_bytes()).hexdigest()
    assert sha != "a" * 64
    assert bgi.main([*args, "--krydstjek-afgoerelser", str(fil), "--krydstjek-afgoerelser-sha256", sha], psql=psql) == 2
    assert "BYG_INPUT_KRYDSTJEK_AFVIGER" in capsys.readouterr().err
    assert not (tmp_path / "ud.json").exists()


def test_vaerktoejet_accepterer_krydstjekfilen_kaeden_brugte(inputs, tmp_path):
    fil = write(tmp_path / "krydstjek.json", {**pakke(), "profiles": []})
    sha = hashlib.sha256(fil.read_bytes()).hexdigest()
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, bundet=sha)
    assert bgi.main([*args, "--krydstjek-afgoerelser", str(fil), "--krydstjek-afgoerelser-sha256", sha], psql=psql) == 0


def test_vaerktoejet_laeser_kun_fra_den_kontrollerede_kopi_med_flaget(inputs, tmp_path, monkeypatch, capsys):
    kopi, f_key, b_key, args, psql = _vaerktoej(inputs, tmp_path, bundet=None)

    def fremmed(*a):
        raise AssertionError("kalderens forbindelse er brugt")
    monkeypatch.setattr(bgi.ric, "lokal_kopi_kald", lambda: (psql, None))
    assert bgi.main([*args, "--lokal-kopi"], psql=fremmed) == 0

    def afvis():
        raise bgi.ric.KaedeFejl("KAEDE_LOKAL_KOPI_AFVIST", "opdigtet")
    monkeypatch.setattr(bgi.ric, "lokal_kopi_kald", afvis)
    capsys.readouterr()
    assert bgi.main([*args, "--lokal-kopi"], psql=fremmed) == 2 and "KAEDE_LOKAL_KOPI_AFVIST" in capsys.readouterr().err


def test_kaeden_binder_krydstjekfilen_en_gang(tmp_path):
    rc._bind_krydstjek(tmp_path, "b" * 64)
    assert rc.laes_krydstjek_bundet(tmp_path) == "b" * 64
    rc._bind_krydstjek(tmp_path, "b" * 64)   # samme fil: i orden
    with pytest.raises(rc.KaedeFejl) as fejl:
        rc._bind_krydstjek(tmp_path, None)
    assert kode(fejl) == "KAEDE_KRYDSTJEK_AFGOERELSER_AENDRET"
    assert rc.laes_krydstjek_bundet(tmp_path) == "b" * 64


# --- MINDRE 4/5: vielsesnøglen tjekkes kun på formen ----------------------------------------------------------------------

def test_vielsesnoeglen_tjekkes_kun_paa_formen_og_fejlteksten_siger_det():
    with pytest.raises(rc.KaedeFejl) as fejl:
        bgi.dispositioner_fra_afgoerelser(pakke(afg("aegteskab", "ikke-en-vielse", "familie")), KP, EKSPORT)
    assert kode(fejl) == "BYG_INPUT_DISPOSITION_UKENDT_NOEGLE" and "formen" in str(fejl.value) and "eksport" not in str(fejl.value)
    assert bgi.dispositioner_fra_afgoerelser(pakke(afg("aegteskab", VIELSE, "familie")), KP, EKSPORT)   # velformet nøgle accepteres


def test_dispositionskortets_sha_binder_kun_noeglen():
    """MINDRE 5: sha'en afhænger kun af {art, noegle}; to afgørelser med samme nøgle har samme sha uanset valg."""
    assert afg("hovedpost", "test:r1", "ikke_oprettet")["input_sha256"] == afg("hovedpost", "test:r1", "prod_person")["input_sha256"]
    assert "binder kun nøglen" in bgi.__doc__

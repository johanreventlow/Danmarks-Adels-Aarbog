"""Tests for afgoerelsespakke. Alle data er opdigtede."""
import copy
import subprocess
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))

import afgoerelsespakke as ap  # noqa: E402

HEX_A = "a" * 64
HEX_CIFRE = "1234567890" * 6 + "1234"  # 64 tegn, kun cifre


def _noegle(n):
    return {"record_key": f"testslaegt-a:post-{n}"}


def _pakke():
    n1, n2, n3 = _noegle(1), _noegle(2), _noegle(3)
    grund = {n: ap.input_sha256("kort", {"tekst": f"tekst {n}"}) for n in (1, 2, 3)}
    return {
        "schema_version": ap.SCHEMA_VERSION,
        "import_key": "testimport-1",
        "profiles": [
            {"profile_id": "fortolkning", "profile_sha256": "p1"},
            {"profile_id": "kandidat", "profile_sha256": "p2"},
        ],
        "runner_output": [
            {"noegle": n1, "model": "testmodel", "forslag": {"x": 1}, "input_sha256": grund[1]},
        ],
        "afgoerelser": [
            {"noegle": n1, "art": "kort", "valg": "ja", "input_sha256": grund[1],
             "profile_id": "fortolkning", "begrundelse": "b1"},
            {"noegle": n2, "art": "kort", "valg": "nej", "input_sha256": grund[2],
             "profile_id": "kandidat", "begrundelse": "b2"},
            {"noegle": n3, "art": "gennemsyn", "valg": "ok", "input_sha256": grund[3],
             "profile_id": "fortolkning", "begrundelse": "b3"},
        ],
    }


def _aktuelt(pkg):
    return {
        ap.afgoerelse_noegle_tekst(a["art"], a["noegle"]): a["input_sha256"]
        for a in pkg["afgoerelser"]
    }


PROFILER = {"fortolkning": "p1", "kandidat": "p2"}


def _kode(pkg):
    with pytest.raises(ap.PakkeFejl) as e:
        ap.validate_package(pkg)
    assert e.value.kode in str(e.value)
    assert str(e.value).startswith(e.value.kode)
    return e.value.kode


def test_gyldig_pakke_valideres():
    ap.validate_package(_pakke())


def test_afspil_to_gange_ens():
    pkg = _pakke()
    a = ap.replay(pkg, _aktuelt(pkg), PROFILER)
    b = ap.replay(copy.deepcopy(pkg), _aktuelt(pkg), dict(PROFILER))
    assert a == b
    assert len(a.gyldige) == 3 and a.forældede == ()
    assert ap.package_sha256(pkg) == ap.package_sha256(copy.deepcopy(pkg))
    assert len(ap.package_sha256(pkg)) == 64


def test_foraeldet_bliver_kort():
    pkg = _pakke()
    akt = _aktuelt(pkg)
    nøgle = ap.afgoerelse_noegle_tekst("kort", _noegle(2))
    akt[nøgle] = "ny" * 32
    r = ap.replay(pkg, akt, PROFILER)
    assert [ap.afgoerelse_noegle_tekst(a["art"], a["noegle"]) for a in r.forældede] == [nøgle]
    f = r.forældede[0]
    assert f["gammel_input_sha256"] == pkg["afgoerelser"][1]["input_sha256"]
    assert f["ny_input_sha256"] == "ny" * 32
    assert len(r.gyldige) == 2


def test_manglende_input_er_foraeldet():
    pkg = _pakke()
    akt = _aktuelt(pkg)
    del akt[ap.afgoerelse_noegle_tekst("kort", _noegle(1))]
    r = ap.replay(pkg, akt, PROFILER)
    assert len(r.forældede) == 1
    assert r.forældede[0]["ny_input_sha256"] is None
    assert len(r.gyldige) == 2


def test_profilaendring_alene_er_foraeldet():
    pkg = _pakke()
    r = ap.replay(pkg, _aktuelt(pkg), {"fortolkning": "p1", "kandidat": "ændret"})
    assert [a["noegle"] for a in r.forældede] == [_noegle(2)]
    assert len(r.gyldige) == 2


def test_manglende_profil_er_foraeldet():
    pkg = _pakke()
    r = ap.replay(pkg, _aktuelt(pkg), {"kandidat": "p2"})
    assert len(r.forældede) == 2
    assert len(r.gyldige) == 1


def test_sortering_paa_art_og_noegle():
    pkg = _pakke()
    pkg["afgoerelser"].reverse()
    r = ap.replay(pkg, _aktuelt(pkg), PROFILER)
    nøgler = [ap.afgoerelse_noegle_tekst(a["art"], a["noegle"]) for a in r.gyldige]
    assert nøgler == sorted(nøgler)


def test_uuid_noegle_afvist():
    pkg = _pakke()
    pkg["afgoerelser"][0]["noegle"] = {"record_key": "3f0c2b1a-5d6e-4f70-8a9b-0c1d2e3f4a5b"}
    assert _kode(pkg) == "PAKKE_NOEGLE_USTABIL"


def test_heltal_noegle_afvist():
    pkg = _pakke()
    pkg["afgoerelser"][0]["noegle"] = {"record_key": 12}
    assert _kode(pkg) == "PAKKE_NOEGLE_USTABIL"


def test_heltal_som_streng_afvist():
    pkg = _pakke()
    pkg["afgoerelser"][0]["noegle"] = {"record_key": "12"}
    assert _kode(pkg) == "PAKKE_NOEGLE_USTABIL"


def test_id_felt_afvist():
    pkg = _pakke()
    pkg["afgoerelser"][0]["noegle"] = {"person_id": "12"}
    assert _kode(pkg) == "PAKKE_NOEGLE_USTABIL"


def test_ukendt_noeglefelt_er_skemafejl():
    pkg = _pakke()
    pkg["afgoerelser"][0]["noegle"] = {"andet": "x"}
    assert _kode(pkg) == "PAKKE_SKEMA_UGYLDIG"


def test_indhold_sha_med_kun_cifre_er_stabil():
    pkg = _pakke()
    pkg["afgoerelser"][0]["noegle"] = {"record_key": "testslaegt-a:post-1", "indhold_sha256": HEX_CIFRE}
    ap.validate_package(pkg)
    pkg["afgoerelser"][0]["noegle"] = {"indhold_sha256": HEX_A}
    ap.validate_package(pkg)


def test_runner_output_noegle_valideres_ogsaa():
    pkg = _pakke()
    pkg["runner_output"][0]["noegle"] = {"record_key": "7"}
    assert _kode(pkg) == "PAKKE_NOEGLE_USTABIL"


def test_dublet_i_samme_art():
    pkg = _pakke()
    d = copy.deepcopy(pkg["afgoerelser"][0])
    pkg["afgoerelser"].append(d)
    assert _kode(pkg) == "PAKKE_DUBLET"


def test_samme_noegle_i_forskellig_art_er_ok():
    pkg = _pakke()
    d = copy.deepcopy(pkg["afgoerelser"][0])
    d["art"] = "redaktoerkoe"
    pkg["afgoerelser"].append(d)
    ap.validate_package(pkg)


@pytest.mark.parametrize("aendring", [
    lambda p: p.update(schema_version="x"),
    lambda p: p.pop("import_key"),
    lambda p: p["afgoerelser"][0].update(art="ukendt"),
    lambda p: p["afgoerelser"][0].pop("valg"),
    lambda p: p["afgoerelser"][0].update(profile_id="findes-ikke"),
    lambda p: p["profiles"][0].pop("profile_sha256"),
    lambda p: p["runner_output"][0].pop("model"),
    lambda p: p.update(afgoerelser="ikke en liste"),
])
def test_skema_ugyldigt(aendring):
    pkg = _pakke()
    aendring(pkg)
    assert _kode(pkg) == "PAKKE_SKEMA_UGYLDIG"


def test_samme_noegle_i_to_arter_hver_sin_sha():
    pkg = _pakke()
    d = copy.deepcopy(pkg["afgoerelser"][0])
    d["art"] = "redaktoerkoe"
    d["input_sha256"] = ap.input_sha256("redaktoerkoe", {"tekst": "andet"})
    pkg["afgoerelser"].append(d)
    akt = _aktuelt(pkg)
    r = ap.replay(pkg, akt, PROFILER)
    assert len(r.gyldige) == 4 and r.forældede == ()
    akt[ap.afgoerelse_noegle_tekst("redaktoerkoe", d["noegle"])] = "ny" * 32
    r = ap.replay(pkg, akt, PROFILER)
    assert [(a["art"], a["noegle"]) for a in r.forældede] == [("redaktoerkoe", d["noegle"])]
    assert len(r.gyldige) == 3


def test_kun_praedikat_eller_tom_noegle_er_skemafejl():
    for n in ({"praedikat": "p"}, {}):
        pkg = _pakke()
        pkg["afgoerelser"][0]["noegle"] = n
        assert _kode(pkg) == "PAKKE_SKEMA_UGYLDIG"


def test_praedikat_sammen_med_identificerende_felt_er_ok():
    pkg = _pakke()
    pkg["afgoerelser"][0]["noegle"] = {"record_key": "testslaegt-a:post-1", "praedikat": "foedt"}
    ap.validate_package(pkg)


def test_dublet_profile_id():
    pkg = _pakke()
    pkg["profiles"].append({"profile_id": "fortolkning", "profile_sha256": "andet"})
    assert _kode(pkg) == "PAKKE_DUBLET"


@pytest.mark.parametrize("vaerdi", ["12\n", "3f0c2b1a-5d6e-4f70-8a9b-0c1d2e3f4a5b\n"])
def test_afsluttende_linjeskift_slipper_ikke_forbi(vaerdi):
    pkg = _pakke()
    pkg["afgoerelser"][0]["noegle"] = {"record_key": vaerdi}
    assert _kode(pkg) == "PAKKE_NOEGLE_USTABIL"


def test_input_sha256_er_stabil_og_art_afhaengig():
    g = {"tekst": "æøå", "b": 1}
    assert ap.input_sha256("kort", g) == ap.input_sha256("kort", {"b": 1, "tekst": "æøå"})
    assert ap.input_sha256("kort", g) != ap.input_sha256("gennemsyn", g)


def test_ingen_modelimport():
    kode = (
        "import sys; sys.path.insert(0, %r); import afgoerelsespakke; "
        "bad=[m for m in ('evidence_runner','openai','anthropic') if m in sys.modules]; "
        "print(bad); sys.exit(1 if bad else 0)"
    ) % str(Path(__file__).resolve().parent)
    r = subprocess.run([sys.executable, "-c", kode], capture_output=True, text=True)
    assert r.returncode == 0, r.stdout + r.stderr


# --- 7b L1a Task 11: den deterministiske nøgleform (designvalg 12) -----------------------------------------------------

def test_deterministisk_noegle_er_klasse_og_sha_af_navnefri_noegle():
    """`<klasse>:` + sha256 af den kanoniske JSON af nøglefelterne (sorterede nøgler, ingen mellemrum)."""
    import hashlib
    noegle = {"slug_sha256": HEX_A, "source_id": 5}
    forventet = hashlib.sha256(
        ('{"slug_sha256":"' + HEX_A + '","source_id":5}').encode("utf-8")).hexdigest()
    tekst = ap.deterministisk_noegle_tekst("klasse_x", noegle)
    assert tekst == f"klasse_x:{forventet}"
    assert ap.er_deterministisk_noegle(tekst)
    # Rækkefølgen af felterne i inputtet ændrer intet.
    assert ap.deterministisk_noegle_tekst("klasse_x", {"source_id": 5, "slug_sha256": HEX_A}) == tekst


@pytest.mark.parametrize("tekst", ["klasse_x:abc", "klasse_x:" + "A" * 64, "x" + "a" * 64, "", "klasse-x:" + "a" * 64])
def test_ikke_deterministisk_noegle(tekst):
    assert not ap.er_deterministisk_noegle(tekst)


@pytest.mark.parametrize("felt", ["afgoerelser", "runner_output"])
def test_pakke_med_afgoerelse_for_deterministisk_element_afvises(felt):
    """En deterministisk klasse (uden afgørelse) må ikke have en afgørelse eller et runner-output i pakken."""
    pkg = _pakke()
    noegle = {"record_key": ap.deterministisk_noegle_tekst("klasse_x", {"a": "b"})}
    if felt == "afgoerelser":
        pkg["afgoerelser"][0]["noegle"] = noegle
    else:
        pkg["runner_output"][0]["noegle"] = noegle
    assert _kode(pkg) == "PAKKE_AFGOERELSE_FOR_DETERMINISTISK"


# --- 7b L1a Task 11, rettelsesrunde 1 (fund 6): `klasse` valideres mod de kendte klasser ------------------------------

@pytest.mark.parametrize("felt", ["afgoerelser", "runner_output"])
@pytest.mark.parametrize("klasse", ["clause_evidence", "record_persona_create", "record_placement"])
def test_klasse_for_afgoerelsesklasse_accepteres(felt, klasse):
    pkg = _pakke()
    pkg[felt][0]["noegle"] = {**pkg[felt][0]["noegle"], "klasse": klasse}
    ap.validate_package(pkg)


@pytest.mark.parametrize("felt", ["afgoerelser", "runner_output"])
@pytest.mark.parametrize("klasse", ["structure_create", "header_evidence"])
def test_klasse_for_deterministisk_klasse_afvises(felt, klasse):
    """En afgørelse for en klasse uden afgørelse (designvalg 12) afvises med sin egen kode, også når nøglen ser ud
    som en afgørelsesnøgle (record_key + klasse) og ikke har den deterministiske nøgleform."""
    pkg = _pakke()
    pkg[felt][0]["noegle"] = {**pkg[felt][0]["noegle"], "klasse": klasse}
    assert _kode(pkg) == "PAKKE_AFGOERELSE_FOR_DETERMINISTISK"


@pytest.mark.parametrize("felt", ["afgoerelser", "runner_output"])
@pytest.mark.parametrize("klasse", ["ukendt_klasse", "source_evidence", "person_create", "Clause_evidence", "x"])
def test_ukendt_klasse_afvises(felt, klasse):
    """`klasse` findes kun for de tre nye afgørelsesklasser; L0's klasser og alt andet er ukendt."""
    pkg = _pakke()
    pkg[felt][0]["noegle"] = {**pkg[felt][0]["noegle"], "klasse": klasse}
    assert _kode(pkg) == "PAKKE_KLASSE_UKENDT"


# --- 7b L1b: krydstjekkets valg på record_placement ---------------------------------------------------------------


@pytest.mark.parametrize("valg", ap.KRYDSTJEK_VALG)
def test_krydstjekvalg_kun_paa_record_placement(valg):
    pkg = _pakke()
    pkg["afgoerelser"][0]["valg"] = valg
    assert _kode(pkg) == "PAKKE_SKEMA_UGYLDIG"  # ingen klasse
    pkg["afgoerelser"][0]["noegle"] = {**_noegle(1), "klasse": "clause_evidence"}
    assert _kode(pkg) == "PAKKE_SKEMA_UGYLDIG"
    pkg["afgoerelser"][0]["noegle"] = {**_noegle(1), "klasse": "record_placement"}
    ap.validate_package(pkg)

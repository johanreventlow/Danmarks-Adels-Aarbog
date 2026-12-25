"""Tests for run_import_chain (trin 7b L1a, Task 11 + rettelsesrunde 1). Alle data er opdigtede; runneren er en fake,
der efterligner databasens svar (dry-run giver already_applied for et anvendt manifest, ellers finalized uden commit)."""
from __future__ import annotations

import hashlib
import json
import re
import sys
import uuid
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import build_source_evidence_manifest as sem  # noqa: E402
import run_import_chain as rc  # noqa: E402
from reimport_profile import load_profile  # noqa: E402
from test_build_import_manifest import RIGTIG_KAEDE, rigtige_kaedeprofilfiler  # noqa: E402

IMPORT_ID = "0b9c7a52-5d1e-4c1a-9f00-000000000011"


def _s(tekst):
    return hashlib.sha256(tekst.encode("utf-8")).hexdigest()


def _auth(n):
    return {"id": str(uuid.UUID(int=0x22222222_2222_4222_8222_000000000000 + n))}


def _vaerdi(argv, flag):
    return argv[argv.index(flag) + 1]


class FakeDB:
    """Efterligner runneren mod én base: et anvendt manifest (filhash) giver already_applied, både i dry-run og
    apply; et nyt giver i dry-run finalized uden commit og i apply finalized med commit. `fejl` er et
    (manifeststamme, modus) der fejler med exit 1."""

    def __init__(self, fejl=None, proevestatus="finalized"):
        self.anvendt: set[str] = set()
        self.kald: list[tuple[str, str]] = []
        self.argv: list[list[str]] = []
        self.fejl, self.proevestatus = fejl, proevestatus

    def __call__(self, argv):
        dry = "--dry-run" in argv
        stamme = Path(_vaerdi(argv, "--manifest")).stem
        self.kald.append(("dry" if dry else "apply", stamme))
        self.argv.append(argv)
        if self.fejl == (stamme, "dry" if dry else "apply"):
            return 1, "", "REIMPORT_FEJL_TEST\nmere\n"
        sha = _vaerdi(argv, "--manifest-sha256")
        if sha in self.anvendt:
            return 0, json.dumps({"mode": "dry-run" if dry else "apply", "status": "already_applied"}) + " \n", ""
        if dry:
            return 0, json.dumps({"mode": "dry-run", "status": self.proevestatus, "committed": False}), ""
        self.anvendt.add(sha)
        return 0, json.dumps({"mode": "apply", "status": "finalized", "committed": True}), ""

    def anvendte(self):
        return [s for m, s in self.kald if m == "apply"]


# --- en kæde af falske manifester over de rigtige profiler -------------------------------------------------------------

def _profiler(mappe):
    """Profilsættets kontrakter i kædens rækkefølge med opdigtede strukturer."""
    ud = []
    for index, fil in enumerate(rigtige_kaedeprofilfiler()):
        rigtig = load_profile(fil)
        if "struktur" in rigtig:
            slug = f"teststruktur-{index}"
            rigtig["profile_id"] = slug
            rigtig["struktur"]["slaegt"] = {"slug": slug, "navn": slug, "sorteringsnavn": slug}
            rigtig["struktur"]["rod"] = {"navn": slug, "slaegtsnavn": slug}
            for entry in rigtig["struktur"]["linjer"]:
                entry["navn"] = entry["canonical_label"] = entry["kode"]
            fil = mappe / f"{slug}.json"
            _skriv(fil, {k: v for k, v in rigtig.items() if k != "profile_sha256"})
        ud.append((fil, rigtig, bim.kaedeprofil(rigtig)))
    return sorted(ud, key=lambda x: (bim.KLASSE_RAEKKEFOELGE.index(x[2]["klasser"][0]), x[2]["profile_id"]))


def _pakke(profiler, mappe, valg="ja"):
    afg = []
    for i, (_, _, kp) in enumerate(profiler):
        klasse = kp["klasser"][0]
        if bim.NOEGLEKONTRAKT[klasse]["kraever_afgoerelse"]:
            afg.extend({"noegle": _record_noegle(klasse, i, j), "art": "gennemsyn", "valg": valg,
                        "profile_id": kp["profile_id"], "input_sha256": _s(str(j)), "begrundelse": ""}
                       for j in range(kp["expected_counts"][bim.TAELLING[klasse]]))
    pkg = {"schema_version": ap.SCHEMA_VERSION, "import_key": "testimport-kaede",
           "profiles": [{"profile_id": kp["profile_id"], "profile_sha256": kp["profile_sha256"]} for _, _, kp in profiler],
           "runner_output": [], "afgoerelser": afg}
    sti = mappe / "pakke.json"
    sti.write_text(json.dumps(pkg), encoding="utf-8")
    return sti, ap.package_sha256(pkg)


def _record_noegle(klasse, trin, index):
    noegle = {"record_key": f"test:{trin}-{index}"}
    if klasse != "source_evidence":
        noegle["klasse"] = klasse
    return noegle


def _falsk_manifest(kp, pakke_sha, trin, *, import_id=IMPORT_ID):
    klasse = kp["klasser"][0]
    n = kp["expected_counts"][bim.TAELLING[klasse]]
    operations = []
    for i in range(n):
        op = {"element_id": f"x:{i}", "dependency_class": klasse, "element_key": f"{klasse}:{_s(str(i))}"}
        if bim.NOEGLEKONTRAKT[klasse]["kraever_afgoerelse"]:
            noegle = _record_noegle(klasse, trin, i)
            rk = noegle["record_key"]
            op.update(element_id=bim.element_praefiks(klasse) + rk,
                      element_key=ap.afgoerelse_noegle_tekst("gennemsyn", noegle), source_record_key=rk)
        operations.append(op)
    return {
        "source": {"id": kp["source_id"], "profile_id": kp["profile_id"], "profile_sha256": kp["profile_sha256"]},
        "expected_counts": {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0, **kp["expected_counts"]},
        "operations": operations,
        "import": {"id": import_id, "package_sha256": pakke_sha},
        "manifest_content_sha256": "c" * 64,
    }


def _byg_kaede(mappe, *, aendr_manifest=None, aendr_kaede=None, autorisation=True, udelad_klasse=None,
               valg="ja"):
    profiler = [p for p in _profiler(mappe) if p[2]["klasser"] != [udelad_klasse]]
    pakke_sti, pakke_sha = _pakke(profiler, mappe, valg)
    steps = []
    for i, (fil, _, kp) in enumerate(profiler):
        m = _falsk_manifest(kp, pakke_sha, i)
        if aendr_manifest:
            aendr_manifest(i, kp, m)
        if m is not None:
            (mappe / f"trin{i}.json").write_text(json.dumps(m), encoding="utf-8")
        step = {"navn": f"trin{i}", "klasse": kp["klasser"][0], "profil": str(fil), "manifest": f"trin{i}.json",
                "preview_sha256": f"{i % 10}" * 64}
        if autorisation:
            step["authorization"] = _auth(i)
        steps.append(step)
    kaede = {"schema_version": rc.SCHEMA_VERSION, "import_id": IMPORT_ID, "pakke": pakke_sti.name, "steps": steps}
    if aendr_kaede:
        aendr_kaede(kaede)
    return _pin_kaede(mappe, kaede)


def _pin_kaede(mappe, kaede):
    original = mappe / rc.ORIGINAL
    original.write_bytes(rc.preview_bytes({**kaede, "steps": [
        {k: v for k, v in s.items() if k != "authorization"} for s in kaede["steps"]
    ]}))
    registration = mappe / rc.IMPORT_PROFILER_FIL
    _skriv(registration, _kaede(mappe / kaede["pakke"])["profiles"])
    paths = {rc.ORIGINAL, rc.IMPORT_PROFILER_FIL, kaede["pakke"],
             *(s["profil"] for s in kaede["steps"]),
             *(s["manifest"] for s in kaede["steps"] if "preview_sha256" in s)}
    (mappe / rc.FASE1_GRUNDLAG).write_bytes(rc.grundlag_bytes({p: (mappe / p).read_bytes() for p in paths}))
    sti = mappe / "kaede-koersel.json"
    _skriv(sti, kaede)
    return sti


def _basis_sha(sti):
    return hashlib.sha256((sti.parent / rc.FASE1_GRUNDLAG).read_bytes()).hexdigest()


def _koer_kaede(sti, **kwargs):
    return rc.koer_kaede(sti, fase1_sha=_basis_sha(sti), **kwargs)


def _maal_psql(fil, variabler):
    """main spørger databasen, hvem den er, før L1a (maal.sql); intet andet i disse tests bruger psql."""
    assert fil.name == rc.MAAL_SQL
    return 0, json.dumps({"base": "opdigtet_a", "base_oid": "16400", "system_identifier": "7000000000000000001"}), ""


def _main(sti, *argv, runner):
    return rc.main(["--kaede", str(sti), "--fase1-sha256", _basis_sha(sti), *argv], runner=runner, psql=_maal_psql)


def _kaede(sti):
    return json.loads(sti.read_text(encoding="utf-8"))


def _skriv(sti, data):
    sti.write_text(json.dumps(data), encoding="utf-8")


@pytest.mark.parametrize("valg", sorted(bim.SKRIV_VALG))
def test_driveren_godtager_alle_manifestbyggerens_skrivevalg(tmp_path, valg):
    """Driverens afstemning følger manifestbyggerens lukkede liste: både "ja" og "ok" giver en operation."""
    res = _koer_kaede(_byg_kaede(tmp_path, valg=valg), modus="apply", runner=FakeDB())
    assert res["status"] == "faerdig", res.get("fejl")


def test_hele_kaeden_koeres_trin_for_trin(tmp_path):
    sti = _byg_kaede(tmp_path)
    db = FakeDB()
    res = _koer_kaede(sti, modus="apply", runner=db)
    assert res["status"] == "faerdig" and len(res["trin"]) == len(RIGTIG_KAEDE) == 10
    # Hvert trin prøves først uden autorisation (dry-run), derefter anvendes det med sin autorisation.
    assert db.kald == [(m, f"trin{i}") for i in range(10) for m in ("dry", "apply")]
    for i in range(10):
        proeve, anvend = db.argv[2 * i], db.argv[2 * i + 1]
        rå = (tmp_path / f"trin{i}.json").read_bytes()
        for argv in (proeve, anvend):
            assert _vaerdi(argv, "--manifest") == str(tmp_path / f"trin{i}.json")
            assert _vaerdi(argv, "--manifest-sha256") == hashlib.sha256(rå).hexdigest()
            assert _vaerdi(argv, "--preview-sha256") == f"{i % 10}" * 64
        assert "--authorization" not in proeve and "--apply" not in proeve
        assert json.loads(_vaerdi(anvend, "--authorization")) == _auth(i)
    assert [t["status"] for t in res["trin"]] == ["finalized"] * 10


def test_samme_klasse_med_flere_profiler_er_tilladt(tmp_path):
    klasser = [s["klasse"] for s in _kaede(_byg_kaede(tmp_path))["steps"]]
    assert klasser.count("structure_create") == 3 and klasser.count("source_evidence") == 2
    assert klasser.count("clause_evidence") == 2


def test_dry_run_sender_ingen_autorisation(tmp_path):
    sti = _byg_kaede(tmp_path, autorisation=False)
    db = FakeDB()
    res = _koer_kaede(sti, modus="dry-run", runner=db)
    assert res["status"] == "faerdig"
    assert all("--dry-run" in a and "--authorization" not in a and "--apply" not in a for a in db.argv)
    assert db.anvendte() == []


# --- fund 2: autorisation trin for trin ---------------------------------------------------------------------------------

def test_foerste_trin_uden_autorisation_stopper_med_venter_paa_autorisation(tmp_path):
    """Trinnene før kører; trinnet uden autorisation prøves (dry-run) og stopper; intet senere trin køres."""
    def uden(k):
        for s in k["steps"][5:]:
            del s["authorization"]
    sti = _byg_kaede(tmp_path, aendr_kaede=uden)
    db = FakeDB()
    res = _koer_kaede(sti, modus="apply", runner=db)
    assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == "trin5"
    assert db.anvendte() == [f"trin{i}" for i in range(5)]
    assert db.kald[-1] == ("dry", "trin5")
    assert _main(sti, "--apply", runner=FakeDB()) == rc.EXIT["venter_paa_autorisation"] == 3


def test_foerste_trin_uden_manifest_stopper_med_venter_paa_manifest(tmp_path):
    """S2b's manifest findes først, når S1 er anvendt: trinnet venter, og intet senere trin køres."""
    def uden(k):
        s = k["steps"][6]
        del s["preview_sha256"]
        (tmp_path / s["manifest"]).unlink()

    sti = _byg_kaede(tmp_path, aendr_kaede=uden)
    db = FakeDB()
    res = _koer_kaede(sti, modus="apply", runner=db)
    assert res["status"] == "venter_paa_manifest" and res["stoppet_ved"] == "trin6"
    assert db.anvendte() == [f"trin{i}" for i in range(6)] and ("dry", "trin6") not in db.kald
    assert _main(sti, "--apply", runner=FakeDB()) == rc.EXIT["venter_paa_manifest"] == 4


def test_trin_uden_previewhash_venter_paa_manifest(tmp_path):
    def uden(k):
        del k["steps"][6]["preview_sha256"]
    res = _koer_kaede(_byg_kaede(tmp_path, aendr_kaede=uden), modus="apply", runner=FakeDB())
    assert res["status"] == "venter_paa_manifest" and res["stoppet_ved"] == "trin6"


def test_genkoersel_springer_faerdige_trin_over_uden_autorisation(tmp_path):
    """Databasen afgør, om et trin er færdigt: en genkørsel prøver hvert trin (dry-run, ingen autorisation), og de
    færdige er already_applied. Deres autorisationer er forbrugt (og kan være udløbet), så driveren kræver ingen for
    dem og sender aldrig en; kun de resterende trin anvendes."""
    sti = _byg_kaede(tmp_path)
    kaede = _kaede(sti)
    for s in kaede["steps"][5:]:
        del s["authorization"]
    _skriv(sti, kaede)
    db = FakeDB()
    assert _koer_kaede(sti, modus="apply", runner=db)["status"] == "venter_paa_autorisation"
    # Første del er anvendt; autorisationerne for de færdige trin fjernes (forbrugt/udløbet), de resterende gives.
    kaede = _kaede(sti)
    for i, s in enumerate(kaede["steps"]):
        s.pop("authorization", None)
        if i >= 5:
            s["authorization"] = _auth(100 + i)
    _skriv(sti, kaede)
    db.kald.clear()
    db.argv.clear()
    res = _koer_kaede(sti, modus="apply", runner=db)
    assert res["status"] == "faerdig"
    assert [t["status"] for t in res["trin"]] == ["already_applied"] * 5 + ["finalized"] * 5
    assert db.anvendte() == [f"trin{i}" for i in range(5, 10)]
    assert all("--authorization" not in a for a, (m, s) in zip(db.argv, db.kald) if int(s[4:]) < 5)
    # En tredje kørsel gør intet: alt er already_applied, og intet anvendes.
    db.kald.clear()
    res = _koer_kaede(sti, modus="apply", runner=db)
    assert res["status"] == "faerdig" and db.anvendte() == []


def test_kaede_stopper_ved_fejl(tmp_path):
    """Første fejl stopper kæden: de senere trin køres ikke, og rapporten siger hvor og hvorfor."""
    db = FakeDB(fejl=("trin3", "apply"))
    res = _koer_kaede(_byg_kaede(tmp_path), modus="apply", runner=db)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "trin3"
    assert db.anvendte() == ["trin0", "trin1", "trin2", "trin3"]
    assert "REIMPORT_FEJL_TEST" in res["fejl"] and "mere" not in res["fejl"]


def test_fejl_i_proeven_stopper_foer_autorisationen_bruges(tmp_path):
    db = FakeDB(fejl=("trin2", "dry"))
    res = _koer_kaede(_byg_kaede(tmp_path), modus="apply", runner=db)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "trin2" and db.anvendte() == ["trin0", "trin1"]


@pytest.mark.parametrize("status", ["open", "rejected", None])
def test_kaede_stopper_ved_uventet_status_i_proeven(tmp_path, status):
    db = FakeDB(proevestatus=status)
    res = _koer_kaede(_byg_kaede(tmp_path), modus="apply", runner=db)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "trin0" and db.anvendte() == []


def test_main_giver_exitkoder(tmp_path):
    sti = _byg_kaede(tmp_path)
    assert _main(sti, "--apply", runner=FakeDB()) == 0
    assert _main(sti, "--apply", runner=FakeDB(fejl=("trin0", "dry"))) == 2
    assert _main(sti, "--apply", "--stop-foer-s4", runner=FakeDB()) == 0
    assert rc.EXIT == {"faerdig": 0, "klar_til_s3": 0, "stoppet": 2, "venter_paa_autorisation": 3,
                       "venter_paa_manifest": 4, "venter_paa_krydstjek": 5, "venter_paa_identitet": 6,
                       "venter_paa_doedsgrundlag": 7, "venter_paa_koen": 8, "venter_paa_disposition": 9,
                       "venter_paa_daekning": 10, "venter_paa_tillaeg": 11, "venter_paa_ddl": 12, "venter_paa_navnepar": 13}


# --- afvisning før noget køres ------------------------------------------------------------------------------------------

def _afvist(sti, kode, modus="apply"):
    db = FakeDB()
    with pytest.raises(rc.KaedeFejl) as e:
        _koer_kaede(sti, modus=modus, runner=db)
    assert e.value.kode == kode
    assert db.kald == []
    return db


def test_forkert_raekkefoelge_afvises_foer_noget_koeres(tmp_path):
    _afvist(_byg_kaede(tmp_path, aendr_kaede=lambda k: k["steps"].reverse()), "KAEDE_RAEKKEFOELGE_FORKERT")


def test_samme_profil_to_gange_afvises(tmp_path):
    def dublet(k):
        k["steps"][1]["profil"] = k["steps"][0]["profil"]
    _afvist(_byg_kaede(tmp_path, aendr_kaede=dublet), "KAEDE_FORM_UGYLDIG")


def test_samme_manifest_to_gange_afvises(tmp_path):
    def dublet(k):
        k["steps"][1]["manifest"] = k["steps"][0]["manifest"]
    _afvist(_byg_kaede(tmp_path, aendr_kaede=dublet), "KAEDE_FORM_UGYLDIG")


def test_ukendt_klasse_afvises(tmp_path):
    def ukendt(k):
        k["steps"][0]["klasse"] = "ukendt_klasse"
    _afvist(_byg_kaede(tmp_path, aendr_kaede=ukendt), "KAEDE_KLASSE_UKENDT")


def test_profilens_klasse_skal_passe_til_trinnet(tmp_path):
    """Fund 3: profilens skema bestemmer klassen; et trin, der påstår en anden, afvises."""
    def byt(k):
        k["steps"][2]["profil"], k["steps"][4]["profil"] = k["steps"][4]["profil"], k["steps"][2]["profil"]
    _afvist(_byg_kaede(tmp_path, aendr_kaede=byt), "KAEDE_PROFIL_KLASSE_AFVIGER")


def test_ufuldstaendig_kaede_afvises(tmp_path):
    """Alle klasser er med, men pakken kræver også profilen for det andet S0-trin."""
    def udelad(k):
        del k["steps"][1]
    _afvist(_byg_kaede(tmp_path, aendr_kaede=udelad), "KAEDE_UFULDSTAENDIG")


@pytest.mark.parametrize("klasse", [
    "structure_create", "source_evidence", "clause_evidence", "record_persona_create",
    "header_evidence", "record_placement",
])
def test_udeladt_klasse_afvises_selv_naar_kaede_og_pakke_er_enige(tmp_path, klasse):
    _afvist(_byg_kaede(tmp_path, udelad_klasse=klasse), "KAEDE_UFULDSTAENDIG")


def test_profil_uden_for_pakken_afvises(tmp_path):
    def fremmed(k):
        pakke = json.loads((tmp_path / k["pakke"]).read_text(encoding="utf-8"))
        pakke["profiles"][0]["profile_sha256"] = "e" * 64
        (tmp_path / k["pakke"]).write_text(json.dumps(pakke), encoding="utf-8")
    _afvist(_byg_kaede(tmp_path, aendr_kaede=fremmed), "KAEDE_PROFIL_AFVIGER")


def test_apply_uden_autorisationer_afvises_ikke_paa_forhaand(tmp_path):
    """Autorisationen kræves pr. trin, når trinnet skal skrive; en kæde helt uden autorisationer stopper ved første trin."""
    db = FakeDB()
    res = _koer_kaede(_byg_kaede(tmp_path, autorisation=False), modus="apply", runner=db)
    assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == "trin0" and db.kald == [("dry", "trin0")]


def test_ugyldig_kaedefil_afvises(tmp_path):
    sti = _byg_kaede(tmp_path)
    kaede = _kaede(sti)
    for aendring in (lambda k: k.update(ekstra=1), lambda k: k.update(import_id="X"), lambda k: k.update(steps=[]),
                     lambda k: k.update(schema_version="import-chain-v1"), lambda k: k.pop("pakke"),
                     lambda k: k["steps"][0].update(preview_sha256="xyz"), lambda k: k["steps"][0].update(ekstra=1),
                     lambda k: k["steps"][0].update(authorization={"id": "ikke-uuid"}),
                     lambda k: k["steps"][1].update(navn=k["steps"][0]["navn"])):
        k = json.loads(json.dumps(kaede))
        aendring(k)
        ny = tmp_path / "ny.json"
        ny.write_text(json.dumps(k), encoding="utf-8")
        with pytest.raises(rc.KaedeFejl) as e:
            rc.laes_kaede(ny)
        assert e.value.kode == "KAEDE_FORM_UGYLDIG"


def test_profil_der_ikke_kan_indlaeses_afvises_foer_noget_koeres(tmp_path):
    def forkert(k):
        (tmp_path / "ugyldig.json").write_text("{}")
        k["steps"][1]["profil"] = "ugyldig.json"
    _afvist(_byg_kaede(tmp_path, aendr_kaede=forkert), "KAEDE_PROFIL_UGYLDIG")


@pytest.mark.parametrize("kode,aendring", [
    ("KAEDE_IMPORT_ID_AFVIGER", lambda i, kp, m: m["import"].update(id="5555aaaa-5555-4555-8555-55555555aaaa")),
    ("KAEDE_PAKKE_AFVIGER", lambda i, kp, m: m["import"].update(package_sha256="d" * 64)),
    ("KAEDE_PROFIL_AFVIGER", lambda i, kp, m: m["source"].update(profile_sha256="e" * 64)),
    ("KAEDE_PROFIL_AFVIGER", lambda i, kp, m: m["source"].update(profile_id="andet")),
    ("KAEDE_KLASSE_AFVIGER", lambda i, kp, m: m["operations"][0].update(dependency_class="person_create")),
    ("KAEDE_KLASSE_AFVIGER", lambda i, kp, m: m.update(operations=[])),
    ("KAEDE_TAELLING_AFVIGER", lambda i, kp, m: m["operations"].pop()),
    ("KAEDE_TAELLING_AFVIGER", lambda i, kp, m: m["expected_counts"].update(
        {bim.TAELLING[kp["klasser"][0]]: m["expected_counts"][bim.TAELLING[kp["klasser"][0]]] + 1})),
])
def test_manifest_der_ikke_passer_til_kaeden_stopper_foer_sit_trin(tmp_path, kode, aendring):
    """Manifesterne tjekkes, når deres trin køres; trinnet før kører, trinnet med fejlen og de efter gør ikke."""
    db = FakeDB()
    sti = _byg_kaede(tmp_path, aendr_manifest=lambda i, kp, m: aendring(i, kp, m) if i == 3 else None)
    res = _koer_kaede(sti, modus="apply", runner=db)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "trin3" and res["fejl"].startswith(kode)
    assert db.kald == [(m, f"trin{i}") for i in range(3) for m in ("dry", "apply")]


@pytest.mark.parametrize(("record_key", "code"), [
    ("test:uden-afgoerelse", "KAEDE_OPERATION_UDEN_JA"),
    ("record-00000000-0000-4000-8000-000000000022", "KAEDE_PLACERING_UNUMMERERET"),
])
def test_driver_afviser_placering_uden_ja_og_unummereret_placering(tmp_path, record_key, code):
    def aendr(_i, profil, manifest):
        if profil["klasser"] == ["record_placement"]:
            op = manifest["operations"][0]
            op.update(source_record_key=record_key, element_id=bim.element_praefiks("record_placement") + record_key)
            if code == "KAEDE_OPERATION_UDEN_JA":
                op["element_key"] = ap.afgoerelse_noegle_tekst(
                    "gennemsyn", {"klasse": "record_placement", "record_key": record_key})

    sti = _byg_kaede(tmp_path, aendr_manifest=aendr)
    db = FakeDB()
    result = _koer_kaede(sti, modus="apply", runner=db)
    assert result.get("fejl", "").startswith(code)
    assert not any(stamme == "trin9" for _, stamme in db.kald)


def test_driveren_har_ingen_slaegts_eller_udgaveliteraler():
    kilde = (HER / "run_import_chain.py").read_text(encoding="utf-8")
    for moenster in (r"(?<![\d.])1939(?![\d.])", r"(?<![\d.])2018", r"(?i)reventlow", r"source_id\s*=\s*\d"):
        assert not re.search(moenster, kilde), moenster


# --- Critical 1: den rigtige kæde bygges og køres med det rigtige profilsæt og opdigtede elementer ----------------------

def _rigtige_elementer(profiler, *, med_mention):
    """Opdigtede previewelementer for hele kæden, i de tal profilerne pinner: 93 nummererede og 8 unummererede
    personposter, 3 slægtstekster, 44 overskrifter og 93 placeringer (de unummererede placeres ikke)."""
    struktur = [p for _, p, kp in profiler if kp["klasser"] == ["structure_create"]]
    header = next(p for _, p, kp in profiler if kp["klasser"] == ["header_evidence"])
    run_key = header["header_profile"]["run_key"]
    slug = struktur[0]["struktur"]["slaegt"]["slug"]
    nummererede = [f"testslaegt-x:post-{n}" for n in range(1, 94)]
    unummererede = [sem.unummereret_record_key(source_id=1, rendition_key="testrendition-x",
                                               efter_record_key=nummererede[k * 10], ordinal=1) for k in range(8)]
    tekster = [f"slaegt-tekst:testslaegt-{i}" for i in (1, 2, 3)]
    elementer = []

    def kilde(rk, kategori, i):
        return {"noegle": {"record_key": rk}, "art": "gennemsyn", "dependency_class": "source_evidence",
                "grundlag": {"source_record_key": rk, "category": kategori,
                             "source_span": {"char_from": 100 * i, "char_to": 100 * i + 50},
                             "page_evidence": {"page_from": 1, "page_to": 1},
                             "verbatim_text": f"opdigtet kildepost {i}", "rendition_content_sha256": "5" * 64}}

    def klausul(rk):
        return {"noegle": {"record_key": rk, "klasse": "clause_evidence"}, "art": "gennemsyn",
                "dependency_class": "clause_evidence",
                "grundlag": {"source_record_key": rk, "rendition_content_sha256": "5" * 64,
                             "rendition_projection_sha256": "6" * 64, "parent_verbatim_sha256": _s(rk),
                             "ledger_sha256": "8" * 64, "clause_rules_version": "testregler-v1",
                             "segmenter_version": "testsegmenter-v1", "gap_charset": [" "],
                             "clauses": [{"ordinal": 1, "char_from": 0, "char_to": 10, "rendition_char_from": 0,
                                          "rendition_char_to": 10, "classification": "record_text", "flags": [],
                                          "verbatim_sha256": _s("k" + rk)}]}}

    for i, rk in enumerate(nummererede + unummererede):
        elementer += [kilde(rk, "person_post", i), klausul(rk)]
        persona = {"noegle": {"record_key": rk, "klasse": "record_persona_create"}, "art": "gennemsyn",
                   "dependency_class": "record_persona_create",
                   "grundlag": {"source_record_key": rk, "mention_text_sha256": _s("m" + rk)}}
        if med_mention:
            persona["database"] = {"mention_id": str(uuid.uuid5(uuid.NAMESPACE_URL, "test-mention:" + rk))}
        elementer.append(persona)
    for i, rk in enumerate(tekster):
        elementer += [kilde(rk, "slaegt_tekst", 100 + i), klausul(rk)]
    for i in range(44):
        cf = 1000 + 100 * i
        tekst = f"opdigtet overskrift {i}"
        elementer.append({"noegle": {"rule_version": run_key, "char_from": cf}, "dependency_class": "header_evidence",
                          "grundlag": {"run_key": run_key, "rendition_content_sha256": "5" * 64,
                                       "header": {"kind": "header_slaegtled", "element_id": f"header:{cf}",
                                                  "char_from": cf, "char_to": cf + len(tekst), "page_from": 1,
                                                  "page_to": 1, "verbatim_text": tekst, "verbatim_sha256": _s(tekst)}}})
    for n, rk in enumerate(nummererede, start=1):
        elementer.append({"noegle": {"record_key": rk, "klasse": "record_placement"}, "art": "gennemsyn",
                          "dependency_class": "record_placement",
                          "grundlag": {"source_record_key": rk, "slaegt_slug": slug, "entry_code": "I",
                                       "printed_number": str(n), "generation_local": 1, "generation_global": None,
                                       "generation_label_raw": "Første", "kuld_label": None,
                                       "section_path": ["header:1000"], "header_run_key": run_key,
                                       "header_char_from": 1000}})
    return elementer


def _rigtig_pakke(profiler, elementer):
    """Afgørelserne træffes under den profil, der skriver elementet (observationsarten for S1, S2 og S2b)."""
    pr_art = {(kp["klasser"][0], kp.get("fordeling", {}).get("observation_kind")): kp["profile_id"]
              for _, _, kp in profiler}
    kategori = {e["noegle"]["record_key"]: e["grundlag"]["category"]
                for e in elementer if e["dependency_class"] == "source_evidence"}
    afg = []
    for e in elementer:
        if "art" not in e:
            continue
        k = e["dependency_class"]
        pid = pr_art.get((k, kategori[e["noegle"]["record_key"]])) or pr_art[(k, None)]
        afg.append({"noegle": e["noegle"], "art": e["art"], "valg": "ja", "profile_id": pid,
                    "input_sha256": ap.input_sha256(e["art"], e["grundlag"]), "begrundelse": "opdigtet gennemsyn"})
    return {"schema_version": ap.SCHEMA_VERSION, "import_key": "testimport-kaede",
            "profiles": [{"profile_id": kp["profile_id"], "profile_sha256": kp["profile_sha256"]} for _, _, kp in profiler],
            "runner_output": [], "afgoerelser": afg}


def _cli_byg(tmp_path, preview_sti, ud, profiler, kun):
    argv = ["--pakke", str(tmp_path / "pakke.json"), "--profiler", *[str(f) for f, _, _ in profiler],
            "--database-preview", str(preview_sti), "--import-id", IMPORT_ID, "--ud-mappe", str(ud)]
    for pid in kun:
        argv += ["--kun-profil", pid]
    bim.main(argv)


def test_den_rigtige_kaede_bygges_og_koeres(tmp_path):
    """Det rigtige profilsæt (3 struktur-, 2 kildeevidens-, 2 klausul-, persona-, header- og placeringsprofil) med
    opdigtede elementer: byggeren laver ét manifest pr. profil i to omgange (S2b efter S1), og driveren kører kæden trin
    for trin, venter på S2b's manifest og genoptager bagefter, hvor de færdige trin er already_applied."""
    profiler = _profiler(tmp_path)
    assert sorted((kp["klasser"][0], kp["expected_counts"][bim.TAELLING[kp["klasser"][0]]])
                  for _, _, kp in profiler) == RIGTIG_KAEDE
    persona = next(kp["profile_id"] for _, _, kp in profiler if kp["klasser"] == ["record_persona_create"])
    foer = _rigtige_elementer(profiler, med_mention=False)
    pkg = _rigtig_pakke(profiler, foer)
    (tmp_path / "pakke.json").write_text(json.dumps(pkg, ensure_ascii=False), encoding="utf-8")
    p1 = tmp_path / "preview-1.json"
    p1.write_text(json.dumps({"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": foer}), encoding="utf-8")
    ud = tmp_path / "manifester"

    # Omgang 1 (før S1): alle profiler undtagen personaen. Strukturelementerne bygges af strukturprofilerne.
    _cli_byg(tmp_path, p1, ud, profiler, [kp["profile_id"] for _, _, kp in profiler if kp["profile_id"] != persona])
    assert sorted(f.stem for f in ud.iterdir()) == sorted(kp["profile_id"] for _, _, kp in profiler
                                                          if kp["profile_id"] != persona)
    steps = []
    for i, (fil, _, kp) in enumerate(profiler):
        m_sti = ud / f"{kp['profile_id']}.json"
        step = {"navn": f"trin{i}-{kp['klasser'][0]}", "klasse": kp["klasser"][0], "profil": str(fil),
                "manifest": str(m_sti)}
        if m_sti.exists():
            m = json.loads(m_sti.read_text(encoding="utf-8"))
            assert len(m["operations"]) == kp["expected_counts"][bim.TAELLING[kp["klasser"][0]]]
            assert m["import"]["package_sha256"] == ap.package_sha256(pkg)
            step["preview_sha256"] = hashlib.sha256(p1.read_bytes()).hexdigest()
            step["authorization"] = _auth(i)
        steps.append(step)
    kaede_sti = _pin_kaede(tmp_path, {"schema_version": rc.SCHEMA_VERSION, "import_id": IMPORT_ID,
                                     "pakke": "pakke.json", "steps": steps})
    db = FakeDB()
    res = _koer_kaede(kaede_sti, modus="apply", runner=db)
    s2b = next(i for i, (_, _, kp) in enumerate(profiler) if kp["profile_id"] == persona)
    assert res["status"] == "venter_paa_manifest" and res["stoppet_ved"] == steps[s2b]["navn"]
    assert len(db.anvendte()) == s2b == 7  # S0 (3), S1 (2), S2 (2)

    # Omgang 2 (efter S1): personaerne kender deres mention_id; kun personaprofilen bygges, mod hele previewet.
    efter = _rigtige_elementer(profiler, med_mention=True)
    p2 = tmp_path / "preview-2.json"
    p2.write_text(json.dumps({"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": efter}), encoding="utf-8")
    _cli_byg(tmp_path, p2, ud, profiler, [persona])
    m = json.loads((ud / f"{persona}.json").read_text(encoding="utf-8"))
    assert len(m["operations"]) == 101 and m["import"]["package_sha256"] == ap.package_sha256(pkg)
    kaede = _kaede(kaede_sti)
    kaede["steps"][s2b]["preview_sha256"] = hashlib.sha256(p2.read_bytes()).hexdigest()
    kaede["steps"][s2b]["authorization"] = _auth(s2b)
    for s in kaede["steps"][:s2b]:
        del s["authorization"]  # forbrugt ved første kørsel; en genkørsel kræver dem ikke
    _pin_kaede(tmp_path, kaede)
    db.kald.clear()
    res = _koer_kaede(kaede_sti, modus="apply", runner=db)
    assert res["status"] == "faerdig" and len(res["trin"]) == 10
    assert [t["status"] for t in res["trin"]] == ["already_applied"] * 7 + ["finalized"] * 3
    assert [t["klasse"] for t in res["trin"]] == ["structure_create"] * 3 + ["source_evidence"] * 2 + \
        ["clause_evidence"] * 2 + ["record_persona_create", "header_evidence", "record_placement"]
    assert len(db.anvendte()) == 3

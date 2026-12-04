"""Tests for run_import_chain (trin 7b L1a, Task 11). Alle data er opdigtede; runneren er en fake."""
from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import run_import_chain as rc  # noqa: E402
from reimport_profile import load_profile  # noqa: E402

PROFILER = HER.parent / "references" / "reimport-profiles"
IMPORT_ID = "0b9c7a52-5d1e-4c1a-9f00-000000000011"
AUTORISATION = {"id": "22222222-2222-4222-8222-222222222222"}
PAKKE = "a" * 64
TRIN = [  # (navn, klasse, profilfil)
    ("S2b", "record_persona_create", "daa-2018-20-r2-persona-v1.json"),
    ("S4h", "header_evidence", "daa-2018-20-r2-header-v1.json"),
    ("S4p", "record_placement", "daa-2018-20-r2-placement-v1.json"),
]


def _byg_kaede(tmp_path, trin=TRIN, *, import_id=IMPORT_ID, manifest_aendring=None, autorisation=True):
    """Skriver manifester og en kædefil i tmp_path; returnerer kædefilens sti."""
    steps = []
    for i, (navn, klasse, profilfil) in enumerate(trin):
        profil = load_profile(PROFILER / profilfil)
        manifest = {
            "source": {"id": profil["source_id"], "profile_id": profil["profile_id"],
                       "profile_sha256": profil["profile_sha256"]},
            "expected_counts": {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0, klasse: 1},
            "operations": [{"element_id": f"x:{i}", "dependency_class": klasse, "element_key": f"{klasse}:{'b' * 64}"}],
            "import": {"id": import_id, "package_sha256": PAKKE},
            "manifest_content_sha256": "c" * 64,
        }
        if manifest_aendring:
            manifest_aendring(i, manifest)
        (tmp_path / f"{navn}.json").write_text(json.dumps(manifest), encoding="utf-8")
        step = {"navn": navn, "klasse": klasse, "profil": str(PROFILER / profilfil), "manifest": f"{navn}.json",
                "preview_sha256": f"{i}" * 64}
        if autorisation:
            step["authorization"] = AUTORISATION
        steps.append(step)
    sti = tmp_path / "kaede.json"
    sti.write_text(json.dumps({"schema_version": rc.SCHEMA_VERSION, "import_id": IMPORT_ID, "steps": steps}),
                   encoding="utf-8")
    return sti


class FakeRunner:
    """Optager kaldene; `fejl_ved` er indekset for det trin, der fejler (exit 1)."""

    def __init__(self, fejl_ved=None, status="finalized"):
        self.kald, self.fejl_ved, self.status = [], fejl_ved, status

    def __call__(self, argv):
        self.kald.append(argv)
        if self.fejl_ved == len(self.kald) - 1:
            return 1, "", "REIMPORT_FEJL_TEST\nmere\n"
        return 0, json.dumps({"mode": "apply", "status": self.status}) + " \n", ""


def _vaerdi(argv, flag):
    return argv[argv.index(flag) + 1]


def test_kaeden_koerer_trinnene_i_raekkefoelge_med_manifestets_filhash(tmp_path):
    sti = _byg_kaede(tmp_path)
    fake = FakeRunner()
    res = rc.koer_kaede(sti, modus="apply", runner=fake)
    assert res["status"] == "faerdig" and [t["navn"] for t in res["trin"]] == ["S2b", "S4h", "S4p"]
    assert len(fake.kald) == 3
    for i, (navn, _, _) in enumerate(TRIN):
        argv = fake.kald[i]
        rå = (tmp_path / f"{navn}.json").read_bytes()
        assert _vaerdi(argv, "--manifest") == str(tmp_path / f"{navn}.json")
        assert _vaerdi(argv, "--manifest-sha256") == hashlib.sha256(rå).hexdigest()
        assert _vaerdi(argv, "--preview-sha256") == f"{i}" * 64
        assert "--apply" in argv and "--dry-run" not in argv
        assert json.loads(_vaerdi(argv, "--authorization")) == AUTORISATION


def test_dry_run_sender_ingen_autorisation(tmp_path):
    sti = _byg_kaede(tmp_path, autorisation=False)
    fake = FakeRunner()
    assert rc.koer_kaede(sti, modus="dry-run", runner=fake)["status"] == "faerdig"
    assert all("--dry-run" in a and "--authorization" not in a and "--apply" not in a for a in fake.kald)


def test_already_applied_er_et_gyldigt_trin(tmp_path):
    res = rc.koer_kaede(_byg_kaede(tmp_path), modus="apply", runner=FakeRunner(status="already_applied"))
    assert res["status"] == "faerdig"


def test_kaede_stopper_ved_fejl(tmp_path):
    """Første fejl stopper kæden: de senere trin køres ikke, og rapporten siger hvor og hvorfor."""
    fake = FakeRunner(fejl_ved=1)
    res = rc.koer_kaede(_byg_kaede(tmp_path), modus="apply", runner=fake)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "S4h"
    assert len(fake.kald) == 2  # S2b lykkedes, S4h fejlede, S4p blev aldrig kaldt
    assert [t["navn"] for t in res["trin"]] == ["S2b", "S4h"]
    assert "REIMPORT_FEJL_TEST" in res["fejl"] and "mere" not in res["fejl"]


@pytest.mark.parametrize("status", ["open", "rejected", None])
def test_kaede_stopper_ved_uventet_status(tmp_path, status):
    fake = FakeRunner(status=status)
    res = rc.koer_kaede(_byg_kaede(tmp_path), modus="apply", runner=fake)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "S2b" and len(fake.kald) == 1


def test_main_giver_exitkode_2_ved_stop_og_0_ved_faerdig(tmp_path, capsys):
    sti = _byg_kaede(tmp_path)
    assert rc.main(["--kaede", str(sti), "--apply"], runner=FakeRunner()) == 0
    assert rc.main(["--kaede", str(sti), "--apply"], runner=FakeRunner(fejl_ved=0)) == 2
    assert '"stoppet"' in capsys.readouterr().out


def _afvist(tmp_path, kode, **kw):
    fake = FakeRunner()
    mod = kw.pop("modus", "apply")
    sti = kw.pop("sti", None) or _byg_kaede(tmp_path, **kw)
    with pytest.raises(rc.KaedeFejl) as e:
        res = rc.koer_kaede(sti, modus=mod, runner=fake)
        raise rc.KaedeFejl(res["fejl"].split(":")[0]) if res["status"] == "stoppet" else AssertionError("ikke afvist")
    assert e.value.kode == kode
    return fake


def test_forkert_raekkefoelge_afvises_foer_noget_koeres(tmp_path):
    omvendt = list(reversed(TRIN))
    fake = _afvist(tmp_path, "KAEDE_RAEKKEFOELGE_FORKERT", trin=omvendt)
    assert fake.kald == []


def test_samme_klasse_to_gange_afvises(tmp_path):
    _afvist(tmp_path, "KAEDE_RAEKKEFOELGE_FORKERT", trin=[TRIN[0], ("S2c", *TRIN[0][1:])])


def test_ukendt_klasse_afvises(tmp_path):
    sti = _byg_kaede(tmp_path)
    kaede = json.loads(sti.read_text(encoding="utf-8"))
    kaede["steps"][0]["klasse"] = "ukendt_klasse"
    sti.write_text(json.dumps(kaede), encoding="utf-8")
    _afvist(tmp_path, "KAEDE_KLASSE_UKENDT", sti=sti)


def test_apply_uden_autorisation_afvises_foer_noget_koeres(tmp_path):
    fake = _afvist(tmp_path, "KAEDE_AUTORISATION_MANGLER", autorisation=False)
    assert fake.kald == []


def test_ugyldig_kaedefil_afvises(tmp_path):
    sti = _byg_kaede(tmp_path)
    kaede = json.loads(sti.read_text(encoding="utf-8"))
    for aendring in (lambda k: k.update(ekstra=1), lambda k: k.update(import_id="X"), lambda k: k.update(steps=[]),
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


@pytest.mark.parametrize("kode,aendring", [
    ("KAEDE_IMPORT_ID_AFVIGER", lambda i, m: m["import"].update(id="5555aaaa-5555-4555-8555-55555555aaaa") if i == 1 else None),
    ("KAEDE_PAKKE_AFVIGER", lambda i, m: m["import"].update(package_sha256="d" * 64) if i == 1 else None),
    ("KAEDE_PROFIL_AFVIGER", lambda i, m: m["source"].update(profile_sha256="e" * 64) if i == 1 else None),
    ("KAEDE_PROFIL_AFVIGER", lambda i, m: m["source"].update(profile_id="andet") if i == 1 else None),
    ("KAEDE_KLASSE_AFVIGER", lambda i, m: m["operations"][0].update(dependency_class="person_create") if i == 1 else None),
    ("KAEDE_KLASSE_AFVIGER", lambda i, m: m.update(operations=[]) if i == 1 else None),
])
def test_manifest_der_ikke_passer_til_kaeden_stopper_foer_sit_trin(tmp_path, kode, aendring):
    """Manifesterne tjekkes, når deres trin køres; trinnet før kører, trinnet med fejlen og de efter gør ikke."""
    fake = FakeRunner()
    res = rc.koer_kaede(_byg_kaede(tmp_path, manifest_aendring=aendring), modus="apply", runner=fake)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "S4h" and res["fejl"].startswith(kode)
    assert len(fake.kald) == 1


def test_manifest_der_mangler_stopper_ved_sit_trin(tmp_path):
    sti = _byg_kaede(tmp_path)
    (tmp_path / "S4h.json").unlink()
    fake = FakeRunner()
    res = rc.koer_kaede(sti, modus="apply", runner=fake)
    assert res["stoppet_ved"] == "S4h" and res["fejl"].startswith("KAEDE_MANIFEST_MANGLER") and len(fake.kald) == 1


def test_profil_der_ikke_kan_indlaeses_afvises_foer_noget_koeres(tmp_path):
    sti = _byg_kaede(tmp_path)
    kaede = json.loads(sti.read_text(encoding="utf-8"))
    kaede["steps"][1]["profil"] = str(tmp_path / "findes-ikke.json")
    sti.write_text(json.dumps(kaede), encoding="utf-8")
    fake = _afvist(tmp_path, "KAEDE_PROFIL_UGYLDIG", sti=sti)
    assert fake.kald == []


def test_driveren_har_ingen_slaegts_eller_udgaveliteraler():
    kilde = (HER / "run_import_chain.py").read_text(encoding="utf-8")
    for moenster in (r"(?<![\d.])1939(?![\d.])", r"(?<![\d.])2018", r"(?i)reventlow", r"source_id\s*=\s*\d"):
        assert not re.search(moenster, kilde), moenster

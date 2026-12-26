"""Prøveimportens svar på krydstjekket: erklærede par og forkerte par fra opsætningen.  Kæden er en attrap; data er opdigtede."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools/ny-udgave"))
import proeveimport as pi
from afgoerelsespakke import validate_package

SHA = "a" * 64


class Attrap(pi.Proeve):
    """Kæden svarer med afvigelserne, til hver af dem har et svar med den rigtige sum."""

    def __init__(self, rod: Path, afviger: list, **opsaetning):
        self.o, self.bog, self.rod, self.afviger, self.kald = opsaetning, {"navn": "px", "noegle": "px"}, rod, afviger, 0
        self.k2.mkdir(parents=True)
        (self.k2 / "pakke.json").write_text(json.dumps({"profiles": [{"profile_id": "px-placering", "profile_sha256": SHA}]}))
        (self.k2 / "s4.json").write_text(json.dumps({"operations": [{"source_record_key": "A", "generation_local": 1}]}))
        (self.k2 / "kaede.json").write_text(json.dumps({"steps": [{"klasse": "record_placement", "manifest": "s4.json"}]}))

    k2 = property(lambda self: self.rod / "k2")
    fsha = lambda self: (SHA, SHA)  # noqa: E731
    s3_arg = lambda self: []  # noqa: E731

    def l1a(self, _mappe, _slut, *_arg):
        self.kald += 1
        svar = {(a["noegle"]["record_key"], a["input_sha256"]) for a in self.svar() if a["valg"] == "par_forkert"}
        rest = [a for a in self.afviger if (a["record_key"], a["input_sha256"]) not in svar]
        return {"status": "venter_paa_krydstjek" if rest else "faerdig", "krydstjek": {"afviger": rest}}

    def svar(self) -> list:
        sti = self.rod / "krydstjek.json"
        if not sti.exists():
            return []
        pakke = json.loads(sti.read_text())
        validate_package(pakke)
        return pakke["afgoerelser"]


def _a(barn, tegn="b"):
    return {"record_key": barn, "input_sha256": tegn * 64}


def test_et_forkert_par_bliver_svaret_paa_netop_den_afvigelse(tmp_path):
    p = Attrap(tmp_path, [_a("B"), _a("C", "c")], ikke_par=[["B", "bogen har byttet flokkene"], ["C", "trykfejl"]])
    p.placering()
    assert [(a["noegle"], a["input_sha256"][0], a["valg"], a["begrundelse"]) for a in p.svar()] == [
        ({"record_key": "B", "klasse": "record_placement"}, "b", "par_forkert", "bogen har byttet flokkene"),
        ({"record_key": "C", "klasse": "record_placement"}, "c", "par_forkert", "trykfejl")]
    foer = (tmp_path / "krydstjek.json").read_bytes()
    p.placering()
    assert p.kald == 3 and (tmp_path / "krydstjek.json").read_bytes() == foer


@pytest.mark.parametrize("afviger", [[], [_a("X")], [_a("B"), _a("B", "c")]])
def test_uden_netop_en_afvigelse_stopper_det(tmp_path, afviger):
    with pytest.raises(pi.Stop) as fejl:
        Attrap(tmp_path, afviger, ikke_par=[["B", "x"]]).placering()
    assert fejl.value.kode == "PROEVE_IKKE_PAR" and not (tmp_path / "krydstjek.json").exists()


def test_en_afvigelse_uden_svar_stopper_stadig(tmp_path):
    with pytest.raises(pi.Stop) as fejl:
        Attrap(tmp_path, [_a("B"), _a("C")], ikke_par=[["B", "x"]]).placering()
    assert fejl.value.kode == "PROEVE_KRYDSTJEK" and "1 poster" in str(fejl.value) and "C" in str(fejl.value)


def test_erklaerede_par_bliver_staaende_ved_siden_af(tmp_path, monkeypatch):
    p = Attrap(tmp_path, [_a("B")], par=[["D", "A", "sandsynlig", "ældre følge", [3, 9]]], ikke_par=[["B", "x"]])
    kilde, klausul = tmp_path / "s1.json", tmp_path / "s2.json"
    kilde.write_text(json.dumps({"operations": [{"source_record_key": k, "verbatim_text": "Opdigtet tekst."} for k in "AD"]}))
    klausul.write_text(json.dumps({"operations": [{"source_record_key": "A", "clauses": [{"char_from": 0, "char_to": 2}, {"char_from": 3, "char_to": 15}]}]}))
    p.manifester = lambda: {("source_evidence", "person_post"): kilde, ("clause_evidence", "person_post"): klausul}
    p.placering()
    assert [(a["noegle"]["record_key"], a["valg"]) for a in p.svar()] == [
        ("D", {"foraelder": "A", "konfidens": "sandsynlig", "klausuler": [[3, 9]]}), ("B", "par_forkert")]


def test_et_barn_maa_kun_staa_eet_sted(tmp_path):
    with pytest.raises(pi.Stop) as fejl:
        Attrap(tmp_path, [], par=[["B", "A", "sikker", "x"]], ikke_par=[["B", "x"]]).placering()
    assert fejl.value.kode == "PROEVE_PAR_DOBBELT"


def test_en_rettelse_efter_det_skrevne_trin_stopper(tmp_path):
    p = Attrap(tmp_path, [_a("B")], ikke_par=[["B", "x"]])
    p.placering()
    (p.k2 / pi.ric.KRYDSTJEK_BUNDET).write_text("{}")
    p.placering()
    p.o = {"ikke_par": [["B", "y"]]}
    with pytest.raises(pi.Stop) as fejl:
        p.placering()
    assert fejl.value.kode == "PROEVE_OPSAETNING_AENDRET"


def test_bogens_opstilling_naar_profilbyggeren(tmp_path):
    from test_segment_flok import RETTELSER_FORTL
    p = Attrap(tmp_path, [], opdeling={"form": "fortloebende", "rettelser": RETTELSER_FORTL})
    assert p.formarg() == ["--flok-form", "fortloebende", "--flok-rettelser", tmp_path / "rettelser.json"]
    assert json.loads((tmp_path / "rettelser.json").read_text(encoding="utf-8")) == RETTELSER_FORTL
    assert Attrap(tmp_path / "x", [], opdeling={"form": "fortloebende"}).formarg() == ["--flok-form", "fortloebende"]
    assert Attrap(tmp_path / "y", []).formarg() == []
    with pytest.raises(pi.Stop):
        Attrap(tmp_path / "z", [], opdeling={"rettelser": {}}).formarg()

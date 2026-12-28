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
    """Kædens port: afviger noget uden svar, venter den; ellers låser den svarene og går videre til at skrive."""

    def __init__(self, rod: Path, afviger: list, **opsaetning):
        self.o, self.bog, self.rod, self.afviger, self.skrevet = opsaetning, {"navn": "px", "noegle": "px"}, rod, afviger, 0
        self.k2.mkdir(parents=True)
        (self.k2 / "pakke.json").write_text(json.dumps({"profiles": [{"profile_id": "px-placering", "profile_sha256": SHA}]}))
        (self.k2 / "s4.json").write_text(json.dumps({"operations": [{"source_record_key": "A", "generation_local": 1}]}))
        (self.k2 / "kaede.json").write_text(json.dumps({"steps": [{"navn": "s4", "klasse": "record_placement", "manifest": "s4.json"}, {"navn": "s4b", "klasse": "record_placement", "manifest": "s4.json"}]}))
        (rod / "s1.json").write_text(json.dumps({"operations": [{"source_record_key": k, "verbatim_text": "Opdigtet tekst."} for k in "ABCD"]}))
        (rod / "s2.json").write_text(json.dumps({"operations": [{"source_record_key": "A", "clauses": [{"char_from": 0, "char_to": 2}, {"char_from": 3, "char_to": 15}]}]}))

    ved = "s4"
    k2 = property(lambda self: self.rod / "k2")
    fsha = lambda self: (SHA, SHA)  # noqa: E731
    s3_arg = lambda self: []  # noqa: E731
    manifester = lambda self: {("source_evidence", "person_post"): self.rod / "s1.json", ("clause_evidence", "person_post"): self.rod / "s2.json"}  # noqa: E731

    @property
    def laas(self) -> Path:
        return self.k2 / pi.ric.KRYDSTJEK_BUNDET

    def kaede(self, _navn, _fil, *_arg):
        svar = {(a["noegle"]["record_key"], a["input_sha256"]) for a in self.svar() if a["valg"] == "par_forkert"}
        rest = [a for a in self.afviger if (a["record_key"], a["input_sha256"]) not in svar]
        if rest:
            return {"status": "venter_paa_krydstjek", "krydstjek": {"afviger": rest}}
        self.laas.write_text("{}")
        return {"status": "faerdig" if self.skrevet else "venter_paa_autorisation", "stoppet_ved": self.ved, "krydstjek": {"afviger": []}}

    def l1a(self, mappe, _slut, *arg):
        r = self.kaede("l1a", self.kaedefil(mappe), *arg)
        if r["status"] == "venter_paa_autorisation":
            self.skrevet += 1
            r = self.kaede("l1a", None)
        return r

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
    assert p.skrevet == 1 and (tmp_path / "krydstjek.json").read_bytes() == foer


def test_facits_sum_af_et_forkert_par_er_ens_i_to_baser(tmp_path):
    """Kæden får basens egen sum; det, bogstart sammenligner med facit, må ikke bære tekststykkets id fra basen."""
    def koer(navn, tegn):
        (tmp_path / navn).mkdir()
        stykke = {"occurrence_id": tegn * 8, "char_from": 3, "char_to": 9, "ref": {"nr": 2}}
        p = Attrap(tmp_path / navn, [{**_a("B", tegn), "foraelder": "A", "forskel": "x", "par_kilde": "klausul", "klausul": [stykke]}], ikke_par=[["B", "x"]])
        p.placering()
        return json.loads((tmp_path / navn / "ikke-par.json").read_text()), p.svar()[0]["input_sha256"]
    (proeve, sum1), (prod, sum2) = koer("proeve", "b"), koer("prod", "c")
    assert proeve == prod and (sum1, sum2) == ("b" * 64, "c" * 64)


@pytest.mark.parametrize("afviger", [[], [_a("C")], [_a("B"), _a("B", "c")]])
def test_uden_netop_en_afvigelse_stopper_det_og_kan_rettes(tmp_path, afviger):
    p = Attrap(tmp_path, afviger, ikke_par=[["B", "x"]])
    with pytest.raises(pi.Stop) as fejl:
        p.placering()
    assert fejl.value.kode == "PROEVE_IKKE_PAR" and not (tmp_path / "krydstjek.json").exists()
    assert not p.skrevet and not p.laas.exists()
    p.o, p.afviger = {"ikke_par": [["C", "x"]]}, [_a("C")]
    p.placering()
    assert p.skrevet == 1 and [a["noegle"]["record_key"] for a in p.svar()] == ["C"]


def test_laasen_bliver_staaende_naar_kaeden_er_laengere_end_porten(tmp_path):
    p = Attrap(tmp_path, [], ikke_par=[["B", "x"]])
    p.ved = "s4b"
    with pytest.raises(pi.Stop) as fejl:
        p.placering()
    assert fejl.value.kode == "PROEVE_KAEDEN_STOPPET" and p.laas.exists()


@pytest.mark.parametrize("opsaetning", [{"ikke_par": [["X", "x"]]}, {"par": [["X", "A", "sikker", "x", [3, 9]]]}, {"par": [["B", "X", "sikker", "x", [3, 9]]]}])
def test_en_ukendt_post_stopper_foer_kaeden(tmp_path, opsaetning):
    p = Attrap(tmp_path, [], **opsaetning)
    with pytest.raises(pi.Stop) as fejl:
        p.placering()
    assert fejl.value.kode == "PROEVE_PAR_UKENDT_POST" and not p.skrevet and not p.laas.exists()


def test_en_afvigelse_uden_svar_stopper_stadig(tmp_path):
    with pytest.raises(pi.Stop) as fejl:
        Attrap(tmp_path, [_a("B"), _a("C")], ikke_par=[["B", "x"]]).placering()
    assert fejl.value.kode == "PROEVE_KRYDSTJEK" and "1 poster" in str(fejl.value) and "C" in str(fejl.value)


def test_erklaerede_par_bliver_staaende_ved_siden_af(tmp_path):
    p = Attrap(tmp_path, [_a("B")], par=[["D", "A", "sandsynlig", "ældre følge", [3, 9]]], ikke_par=[["B", "x"]])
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


def test_en_opstilling_der_aendres_efter_oprettelsen_stopper(tmp_path):
    p = Attrap(tmp_path, [], opdeling={"form": "fortloebende"})
    p.uaendret("opdeling", tmp_path / "rettelser.json", p.o["opdeling"], False, "bogens opstilling")
    (tmp_path / "import-id.txt").write_text("x")
    p.opret()
    for ny in ({"form": "fortloebende", "rettelser": {"uden_flok": ["A"]}}, {}):
        p.o["opdeling"] = ny
        with pytest.raises(pi.Stop) as fejl:
            p.opret()
        assert fejl.value.kode == "PROEVE_OPSAETNING_AENDRET"


def _forbindelser(tmp_path, monkeypatch, raekker, par=(), overskrift=None, postnavne=None, c_foraelder="A", **opsaetning):
    p = Attrap(tmp_path, [], ikke_par=[["B", "x"]])
    p.o["par"] = [list(x) for x in par]
    p.bog["slaegtskode"], p.o["verificeret"], p.hjem = "x", "s1.json", tmp_path
    poster = [{"adresse": a, "foraelder": f, "aegteskab": overskrift if a == "C" else None} for a, f in (("A", None), ("B", "A"), ("C", c_foraelder))]
    monkeypatch.setattr(pi.segment_flok, "segmenter", lambda *_a, **_k: {"poster": poster})
    monkeypatch.setattr(pi.flok_s1, "noegler", lambda adresser, **_k: {a: {"linje": "x", "nr_label": a} for a in adresser})
    p.o["ikke_par"] = [["x-B", "x"]]
    p.o.update(opsaetning)
    p.psql = lambda *_a, **_k: json.dumps([{"barn": f"x-{b}", "familie": n, "foraeldre": f, "aegtefaeller": [], "postnavne": postnavne or {}} for n, (b, f) in enumerate(raekker)])
    return p.forbindelser()


def test_et_afvist_barn_maa_ikke_staa_i_en_familie(tmp_path, monkeypatch):
    _forbindelser(tmp_path, monkeypatch, [("C", ["x-A"])])
    for nr, foraeldre in enumerate((["x-A"], ["x-C", None], [None, None])):
        with pytest.raises(pi.Stop) as fejl:
            _forbindelser(tmp_path / str(nr), monkeypatch, [("C", ["x-A"]), ("B", foraeldre)])
        assert fejl.value.kode == "PROEVE_FORAELDRE_AFVIGER" and "x-B" in str(fejl.value)


def test_boern_fra_indledningen_taeller_med(tmp_path, monkeypatch):
    """Indledningens poster står ikke i segmenteringen; derfor tælles børnene i familierne og ikke posterne uden forælder."""
    boern = [("C", ["x-A"]), *((f"I{n}", ["x-A"]) for n in range(4))]
    tal = _forbindelser(tmp_path, monkeypatch, boern, par=[(f"x-I{n}", "x-A", 1.0, "opdigtet") for n in range(4)])
    assert tal == {"boern_med_en_foraelder": 5, "boern_med_foraelder": 5}


@pytest.mark.parametrize("skjuler", [True, False])
def test_erklaeringerne_i_arket_findes_ogsaa_naar_ingen_poster_er_skjult(tmp_path, skjuler):
    """Skjuler arket poster, ligger dets kilder i en mappe for sig; ellers ligger de i arkets egen mappe."""
    p, ark = Attrap(tmp_path, []), tmp_path / "ark-01"
    egne = [{"praedikat": "samme_person", "record_key": "A", "valg": "post:B", "begrundelse": "Opdigtet."}]
    for m in (ark, pi.kort_ark.kilde_mappe(ark, True)):
        m.mkdir()   # programmet laver begge mapper, også når kun den ene bliver brugt
    (tmp_path / "ark-01.json").write_text("{}")
    (tmp_path / "erklaeringer.json").write_text(json.dumps(egne))
    (pi.kort_ark.kilde_mappe(ark, skjuler) / "ark-kilder.json").write_text(json.dumps({"erklaeringer": egne}))
    p.erklaeringer = lambda: tmp_path / "erklaeringer.json"
    assert not p.ark_uden_erklaeringerne()
    (tmp_path / "erklaeringer.json").write_text(json.dumps([]))
    assert p.ark_uden_erklaeringerne()


def test_en_forkert_trykt_henvisning_fjerner_ikke_barnets_foraelder(tmp_path, monkeypatch):
    """Er kun henvisningen trykt forkert, har barnet stadig den forælder, bogens opstilling giver, og ingen anden."""
    _forbindelser(tmp_path / "ok", monkeypatch, [("C", ["x-A"]), ("B", ["x-A"])], kun_henvisning=["x-B"])
    for nr, raekker in enumerate(([("C", ["x-A"])], [("C", ["x-A"]), ("B", ["x-C"])])):
        with pytest.raises(pi.Stop) as fejl:
            _forbindelser(tmp_path / str(nr), monkeypatch, raekker, kun_henvisning=["x-B"])
        assert fejl.value.kode == "PROEVE_FORAELDRE_AFVIGER" and "x-B" in str(fejl.value)
    for barn, svar in (("x-C", ["x-B"]), ("x-A", ["x-A", "x-B"])):   # ikke svaret på; ingen forælder i opstillingen
        with pytest.raises(pi.Stop) as fejl:
            _forbindelser(tmp_path / barn, monkeypatch, [("C", ["x-A"])], ikke_par=[[b, "x"] for b in svar], kun_henvisning=[barn])
        assert fejl.value.kode == "PROEVE_KUN_HENVISNING" and barn in str(fejl.value)


def test_et_afvist_barn_under_en_overskrift_giver_ingen_fejl(tmp_path, monkeypatch):
    """Kun det afviste barn må mangle; mangler et andet barn, også uden forælder i opstillingen, siges det."""
    o = "af første Ægteskab med Else Fiktiv"
    _forbindelser(tmp_path / "ok", monkeypatch, [("B", ["x-A"])], overskrift=o, ikke_par=[["x-C", "x"]])
    with pytest.raises(pi.Stop) as fejl:
        _forbindelser(tmp_path / "mangler", monkeypatch, [("B", ["x-A"])], overskrift=o, c_foraelder=None, ikke_par=[])
    assert fejl.value.kode == "PROEVE_FORAELDRE_AFVIGER" and "x-C" in str(fejl.value)


@pytest.mark.parametrize("bog, post, ens", [
    ("Else Fiktiv", "Else Fiktiv", True), ("Else Fiktiv:", "Else Karen Fiktiv", True), ("Else v. Fiktiv", "Else von Fiktiv", True),
    ("Else von Fiktiv", "Karen von Fiktiv", False), ("Else v. Fiktiv", "Karen v. Fiktiv", False), ("Else Prøve-Fiktiv", "Karen Prøve-Fiktiv", False),
    ("Else Prøve Fiktiv", "Karen Prøve Fiktiv", False), ("Komtesse Else Fiktiv", "Komtesse Karen Fiktiv", False), ("Komtesse Fiktiv", "Komtesse Karen Fiktiv", False),
    ("Anna Else Fiktiv", "Anna Karen Fiktiv", False), ("Fiktiv", "Karen Fiktiv", False), ("Else Fiktiv", None, False), ("", "", False)])
def test_to_hustruer_med_samme_efternavn_skilles_paa_fornavnet(bog, post, ens):
    assert pi.bi.samme_navn(bog, post) is ens and pi.bi.samme_navn(post, bog) is ens


def test_overskriftens_aegtefaelle_maa_have_sin_egen_post(tmp_path, monkeypatch):
    """Er begge forældre af slægten, står moderen med sit eget navn; faderens navn tæller ikke som hendes."""
    raekker, o = [("C", ["x-A", "x-D"])], "af første Ægteskab med Else Fiktiv"
    _forbindelser(tmp_path / "ok", monkeypatch, raekker, overskrift=o, postnavne={"x-A": "Hans Prøve", "x-D": "Else Fiktiv"})
    for nr, navne in enumerate(({"x-A": "Hans Fiktiv", "x-D": "Karen Prøve"}, {"x-A": "Hans Fiktiv"}, {"x-A": "Hans Fiktiv", "x-D": "Karen Fiktiv"},
                                {"x-A": "Else Fiktiv", "x-D": "Karen Prøve"})):   # den sidste: kun udelukkelsen af faderens post skiller dem
        with pytest.raises(pi.Stop) as fejl:
            _forbindelser(tmp_path / str(nr), monkeypatch, raekker, overskrift=o, postnavne=navne)
        assert fejl.value.kode == "PROEVE_FORAELDRE_AFVIGER" and "x-C" in str(fejl.value)

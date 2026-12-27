"""Tests for run_evidence_claude.py: falsk modelklient, intet netværk, opdigtede poster."""
from __future__ import annotations

import functools
import json
import stat
import subprocess
from types import SimpleNamespace

import pytest

import build_claude_manifest as bcm
import claude_runner
import run_evidence_claude as rec_
from test_build_claude_manifest import FORSLAG, KILDE, PREFIX, VERSION, grundlag, lav_input, lav_manifest
from test_claude_runner import STROEM

SONNET, OPUS = "claude-sonnet-5-6", "claude-opus-5-6"


def claim(rec, vaerdi=None, praedikat="person.name", ordinal=1):
    return {"clause_ordinals": [ordinal], "predicate": praedikat, "value": vaerdi or rec["clauses"][0]["verbatim_text"][:6],
            "confidence": 0.9, "source_persona_id": rec["persona_id"]}


def svar(*claims):
    besked = json.dumps({"claims": list(claims)}, ensure_ascii=False)
    return "\n".join(map(json.dumps, [{"type": "thread.started"}, {"type": "turn.started"},
                                      {"type": "item.completed", "item": {"type": "agent_message"}},
                                      {"type": "turn.completed", "usage": {"input_tokens": 10, "output_tokens": 5}}])), besked


def fejl(type_):
    return json.dumps({"type": "turn.failed", "error": {"type": type_}}), ""


class Klient:
    """`regel(rec, model, nr)` giver svaret til kald nummer `nr` for posten; kaldene huskes."""

    def __init__(self, regel=None):
        self.regel, self.kald = regel or (lambda rec, model, nr: svar(claim(rec))), []

    def __call__(self, model, rec):
        def run(_argv, cwd=None):
            self.kald.append((rec["record_key"], model))
            r = self.regel(rec, model, sum(k == rec["record_key"] for k, _ in self.kald))
            if isinstance(r, Exception):
                raise r
            return r
        return run


class Koersel:
    def __init__(self, mappe):
        self.mappe = mappe
        s1, s2, kildetekst, self.liste, self.lev = g = grundlag()
        self.input = lav_input(g)
        self.manifest = lav_manifest(self.input, self.liste)
        self.noegler, self.version = self.manifest["records"], VERSION
        self.godkend()

    def godkend(self):
        """Projektejerens ja gælder netop dette manifest."""
        self.lev["kilder"][KILDE]["koersel_godkendt"] = {"dato": "2026-01-01", "manifester": [self.manifest["manifest_sha256"]]}
        self.skriv()

    def skriv(self):
        for navn, x in {"manifest": self.manifest, "runner-input": self.input, "positivliste": self.liste, "leverandoerer": self.lev,
                        "forslagsprofil": FORSLAG}.items():
            (self.mappe / navn).write_text(json.dumps(x), encoding="utf-8")

    def __call__(self, klient, *, sha=None, version=None, kun=None):
        arg = [x for n in ("manifest", "runner-input", "positivliste", "forslagsprofil") for x in (f"--{n}", str(self.mappe / n))]
        return rec_.main([*arg, "--cache-dir", str(self.mappe / "lager"), "--ud", str(self.mappe / "ud"),
                          "--approved-sha256", sha or self.manifest["manifest_sha256"],
                          *(["--kun", str(self._kun(kun))] if kun is not None else [])],
                         kald=klient, cli_version=version or (lambda: self.version), leverandoerfil=self.mappe / "leverandoerer")

    def _kun(self, noegler):
        (self.mappe / "kun").write_text(json.dumps(noegler), encoding="utf-8")
        return self.mappe / "kun"

    @property
    def svarfiler(self):
        return list((self.mappe / "lager").glob("*.json"))

    @property
    def ud(self):
        return json.loads((self.mappe / "ud").read_text(encoding="utf-8"))


@pytest.fixture
def k(tmp_path):
    return Koersel(tmp_path)


def test_ens_svar_giver_to_kald(k):
    klient = Klient()
    assert k(klient) == 0
    assert klient.kald == [(n, SONNET) for n in k.noegler for _ in range(2)]
    assert set(k.ud) == {"valgregel", "manifest_sha256", "runner_output"} and k.ud["valgregel"] == "to-terra-sol"
    assert [r["noegle"]["record_key"] for r in k.ud["runner_output"]] == k.noegler
    assert all(r["valg"] == "foerste" and r["model"] == SONNET and r["antal_ukendte_praedikater"] == 0 for r in k.ud["runner_output"])
    assert stat.S_IMODE((k.mappe / "ud").stat().st_mode) == 0o600


def test_uenighed_kalder_opus(k):
    klient = Klient(lambda rec, model, nr: svar(claim(rec, rec["clauses"][0]["verbatim_text"][:3 + nr])))
    assert k(klient) == 0
    assert klient.kald[:3] == [(k.noegler[0], SONNET), (k.noegler[0], SONNET), (k.noegler[0], OPUS)]
    assert all(r["valg"] == "sol" and r["model"] == OPUS for r in k.ud["runner_output"])


def test_svar_genbruges_ikke_mellem_koersel_1_og_2_men_ved_genkoersel(k):
    assert k(Klient()) == 0
    assert len(k.svarfiler) == 2 * len(k.noegler)
    foer, klient = k.ud, Klient()
    assert k(klient) == 0 and klient.kald == [] and k.ud == foer


def test_ukendt_klausul_gemmes_ikke(k):
    klient = Klient(lambda rec, model, nr: svar(claim(rec, ordinal=99)))
    assert k(klient) == 1
    assert klient.kald == [(k.noegler[0], SONNET)] * 2 and not k.svarfiler and not (k.mappe / "ud").exists()


def test_genoptagelse_efter_kvote(k, tmp_path_factory):
    def kvote(rec, model, nr):
        return fejl("usage_limit_reached") if rec["record_key"] == k.noegler[2] and nr == 2 else svar(claim(rec))
    assert k(Klient(kvote)) == 1 and not (k.mappe / "ud").exists()
    klient = Klient()
    assert k(klient) == 0
    assert klient.kald == [(k.noegler[2], SONNET)] + [(n, SONNET) for n in k.noegler[3:] for _ in range(2)]
    uafbrudt = Koersel(tmp_path_factory.mktemp("uafbrudt"))
    assert uafbrudt(Klient()) == 0 and uafbrudt.ud == k.ud


def test_udvalg_fylder_lageret_uden_svarfil(k, tmp_path_factory):
    klient = Klient()
    assert k(klient, kun=k.noegler[1:3]) == 0
    assert {n for n, _ in klient.kald} == set(k.noegler[1:3]) and len(k.svarfiler) == 4 and not (k.mappe / "ud").exists()
    resten = Klient()
    assert k(resten) == 0 and not {n for n, _ in resten.kald} & set(k.noegler[1:3])
    samlet = Koersel(tmp_path_factory.mktemp("samlet"))
    assert samlet(Klient()) == 0 and samlet.ud == k.ud


def test_udvalg_uden_for_manifestet_afvises(k, capsys):
    for kun in ([], ["PX-Z.1.0-1"], [k.noegler[0]] * 2, "x"):
        klient = Klient()
        assert k(klient, kun=kun) == 1 and klient.kald == [] and "CLAUDE_UDVALG_UGYLDIGT" in capsys.readouterr().err


@pytest.mark.parametrize("foerste, antal, rc", [
    (subprocess.TimeoutExpired("claude", 1), 3, 0), (fejl("output_schema_violation"), 3, 0), (fejl("refusal"), 1, 1),
    (fejl("isolation_violation"), 1, 1)])
def test_genforsoeg_kun_ved_manglende_svar(k, foerste, antal, rc):
    klient = Klient(lambda rec, model, nr: foerste if nr == 1 else svar(claim(rec)))
    assert k(klient) == rc
    assert sum(n == k.noegler[0] for n, _ in klient.kald) == antal


def test_vaerktoejsbrug_stopper_straks(k, capsys):
    def brug(rec, model, nr):
        h, b = svar(claim(rec))
        return h + "\n" + json.dumps({"type": "item.completed", "item": {"type": "Bash"}}), b
    klient = Klient(brug)
    assert k(klient) == 1 and len(klient.kald) == 1 and "STOP_TOOL_USE" in capsys.readouterr().err


def _aendr_under_koersel(k, aendring, kode, capsys):
    """Ændringen sker under første kald; intet kald må følge efter."""
    def regel(rec, model, nr):
        aendring()
        return svar(claim(rec))
    klient = Klient(regel)
    assert k(klient) == 1 and len(klient.kald) == 1
    assert capsys.readouterr().err.startswith(kode)


def test_cli_version_skifter_stopper(k, capsys):
    _aendr_under_koersel(k, lambda: setattr(k, "version", "2.1.358"), "CLAUDE_VERSION_DRIFT", capsys)


def test_ja_trukket_tilbage_stopper_naeste_kald(k, capsys):
    def traek():
        k.lev["kilder"][KILDE]["koersel_godkendt"] = None
        k.skriv()
    _aendr_under_koersel(k, traek, "MODEL_KOERSEL_IKKE_GODKENDT", capsys)


def test_liste_aendret_mellem_to_kald_stopper(k, capsys):
    def fjern():
        k.liste["tilladte"] = k.liste["tilladte"][1:]
        k.skriv()
    _aendr_under_koersel(k, fjern, "MODEL_LISTE_AFVIGER", capsys)


def test_tekst_aendret_mellem_to_kald_stopper(k):
    """`foer_kald` ser det objekt, der sendes: ændres det efter første svar, sendes det ikke igen."""
    rec, set_ = dict(k.input["records"][k.noegler[0]]), []

    def foer_kald(r):
        set_.append(r["post_verbatim_text"])
        bcm.kontroller_post(r, k.liste, k.lev, KILDE)

    def regel(r, model, nr):
        rec["post_verbatim_text"] += " Finn"
        return svar(claim(r))
    ident = {"profile_id": "p", "profile_version": "1", "model": SONNET, "prompt_sha256": "0", "record_key": rec["record_key"],
             "record_input_sha256": "0", "clause_set_sha256": rec_.canonical_clause_set(rec), "claims_schema_sha256": "0",
             "runner_contract_version": k.manifest["runner_contract_version"]}
    klient = Klient(regel)
    with pytest.raises(ValueError, match="MODEL_TEKST_AENDRET"):
        rec_.koer_post(rec, foer_kald=foer_kald, ident=ident, cache_dir=k.mappe / "l", kald=klient, binding=k.manifest["valgregel"],
                       rolle_map=FORSLAG["persona_role_map"], tilstand="omskriv")
    assert len(klient.kald) == 1 and len(set_) == 2


def _stopper_foer_kald(k, kode, capsys, **kw):
    klient = Klient()
    assert k(klient, **kw) == 1 and klient.kald == []
    vist = capsys.readouterr()
    assert vist.err.startswith(kode) and vist.out == ""


def test_ikke_godkendt_kilde_stopper_foer_kald(k, capsys):
    k.lev["kilder"][KILDE]["koersel_godkendt"] = None
    k.skriv()
    _stopper_foer_kald(k, "MODEL_KOERSEL_IKKE_GODKENDT", capsys)


def test_kode_aendret_efter_godkendelse_stopper(k, capsys, monkeypatch):
    monkeypatch.setattr(bcm, "kode_sha256", lambda: "0" * 64)
    _stopper_foer_kald(k, "RUNNER_CODE_DRIFT", capsys)


def test_ja_til_et_andet_manifest_gaelder_ikke(k, capsys):
    k.lev["kilder"][KILDE]["koersel_godkendt"]["manifester"] = ["0" * 64]
    k.skriv()
    _stopper_foer_kald(k, "MODEL_KOERSEL_IKKE_GODKENDT", capsys)


def test_leverandoerfilen_kan_ikke_skiftes_ud(k):
    """Spærringen bor i repoets fil; ingen kommando må kunne pege på en anden."""
    for kommando in (rec_.main, bcm.main):
        with pytest.raises(SystemExit):
            kommando(["--leverandoerer", str(k.mappe / "leverandoerer")])


def test_svar_til_et_andet_input_bruges_ikke(k, capsys):
    """Med et andet kilde-id ville svarene miste alle personoplysninger uden et ord."""
    assert k(Klient()) == 0
    capsys.readouterr()
    (k.mappe / "lager" / rec_.LAGERMAERKE).write_text("0" * 64, encoding="utf-8")
    _stopper_foer_kald(k, "CLAUDE_LAGER_ANDET_INPUT", capsys)
    (k.mappe / "lager" / rec_.LAGERMAERKE).unlink()
    _stopper_foer_kald(k, "CLAUDE_LAGER_ANDET_INPUT", capsys)


def test_to_koersler_kan_ikke_maerke_samme_lager_hver_sit(tmp_path, monkeypatch):
    lager, rigtig = tmp_path / "lager", rec_.write_private_new

    def foerst_en_anden(sti, data):
        rigtig(sti, b"en anden koersel")
        rigtig(sti, data)

    monkeypatch.setattr(rec_, "write_private_new", foerst_en_anden)
    assert rec_.lager_af_input(lager, "min") is False and (lager / rec_.LAGERMAERKE).read_text(encoding="utf-8") == "en anden koersel"


def test_et_andet_svar_i_lageret_stopper_med_kode(k, capsys, monkeypatch):
    def konflikt(*_a, **_k):
        raise rec_.RunnerError("RUNNER_CACHE_CONFLICT")

    monkeypatch.setattr(rec_.evidence_runner.ResponseCache, "put", konflikt)
    assert k(Klient()) == 1
    assert capsys.readouterr().err.startswith("RUNNER_CACHE_CONFLICT ved ")


def test_flere_kald_end_godkendt_stopper(k, capsys):
    k.manifest["budget"]["maks"] = 3
    k.manifest["manifest_sha256"] = bcm.manifest_sha256(k.manifest)
    k.godkend()
    klient = Klient()
    assert k(klient) == 1 and len(klient.kald) == 3 and capsys.readouterr().err.startswith("MODELKALD_OVER_BUDGET")


def test_det_afsendte_er_praecis_de_tilladte_poster(k, monkeypatch):
    """Hele vejen til processen: hvert kald bærer én tilladt posts tekst, den bestilte model og de lukkede flag, og intet andet."""
    sendt = []

    def popen(argv, **kw):
        sendt.append((argv, kw))
        rec = json.loads(kw["input"].removeprefix("## Posten\n\n"))
        s = json.loads(json.dumps(STROEM))
        s[0]["claude_code_version"] = k.version
        s[-1]["structured_output"] = {"claims": [claim(rec)]}
        return SimpleNamespace(stdout="\n".join(map(json.dumps, s)), stderr="", returncode=0)
    monkeypatch.setattr(claude_runner, "lav_run", functools.partial(claude_runner.lav_run, popen=popen))
    assert k(None) == 0
    tilladt = {claude_runner.post_tekst(k.input["records"][n]): n for n in k.noegler}
    assert [tilladt[kw["input"]] for _, kw in sendt] == [n for n in k.noegler for _ in range(2)]
    paa_listen = {t["record_key"]: t["tekst_sha256"] for t in k.liste["tilladte"]}
    for noegle in tilladt.values():
        assert rec_.sha256_text(k.input["records"][noegle]["post_verbatim_text"]) == paa_listen[noegle]
    spaerret = {u["record_key"] for u in k.liste["udelukkede"]}
    assert spaerret and not any(u in x for u in spaerret for a, kw in sendt for x in (kw["input"], *a))
    for argv, kw in sendt:
        assert argv == claude_runner.byg_argv(SONNET, argv[argv.index("--system-prompt") + 1], json.loads(bcm.SKEMA.read_text(encoding="utf-8")))
        assert set(kw["env"]) <= {*claude_runner._MILJOE, *claude_runner._FAST}
        assert not any(k.input["records"][n]["post_verbatim_text"] in x for n in k.noegler for x in argv)


def test_vagten_staar_foer_processen(k, monkeypatch):
    """Trækkes ja'et tilbage under første kald, når intet andet kald processen."""
    antal = []

    def popen(argv, **kw):
        antal.append(1)
        k.lev["kilder"][KILDE]["koersel_godkendt"] = None
        k.skriv()
        return SimpleNamespace(stdout="", stderr="", returncode=1)
    monkeypatch.setattr(claude_runner, "lav_run", functools.partial(claude_runner.lav_run, popen=popen))
    assert k(None) == 1 and antal == [1]


@pytest.mark.parametrize("uden_starttjek", [False, True])
def test_godkendt_manifest_med_spaerrede_poster_sender_intet(k, capsys, monkeypatch, uden_starttjek):
    """Et ja til et forkert bygget manifest åbner ikke for en spærret post; tjekket før hvert kald holder også alene."""
    s1, s2, kildetekst, liste, _ = grundlag()
    spaerrede = bcm.udskaer(s1, s2, kildetekst, liste, source_id=k.input["source_id"], persona_key_prefix=PREFIX, udelukkede=True)["records"]
    assert spaerrede and not spaerrede.keys() & k.input["records"].keys()
    k.input["records"] = spaerrede
    k.manifest = lav_manifest(k.input, k.liste)
    k.godkend()
    rigtig, nr = bcm.kontroller_post, []

    def kontroller(*a):
        nr.append(1)
        if not uden_starttjek or len(nr) > len(spaerrede):
            rigtig(*a)
    monkeypatch.setattr(bcm, "kontroller_post", kontroller)
    klient = Klient()
    assert k(klient) == 1 and klient.kald == []
    assert capsys.readouterr().err.startswith("MODEL_POST_IKKE_PAA_LISTEN")
    assert len(nr) == (len(spaerrede) + 1 if uden_starttjek else 1)


def test_andet_manifest_end_det_godkendte_stopper(k, capsys):
    _stopper_foer_kald(k, "MANIFEST_NOT_APPROVED", capsys, sha="0" * 64)
    k.manifest["records"] = k.manifest["records"][:1]
    k.skriv()
    _stopper_foer_kald(k, "MANIFEST_TAMPERED", capsys)


def test_aendret_input_stopper(k, capsys):
    k.input["records"][k.noegler[0]]["persona_id"] = "en-anden"
    k.skriv()
    _stopper_foer_kald(k, "RUNNER_INPUT_DRIFT", capsys)


def test_ukendt_version_stopper(k, capsys):
    def ukendt():
        raise rec_.RunnerError("RUNNER_CLAUDE_VERSION_UNKNOWN")
    _stopper_foer_kald(k, "RUNNER_CLAUDE_VERSION_UNKNOWN", capsys, version=ukendt)


def test_konsol_viser_kun_noegler_og_antal(k, capsys):
    def blandet(rec, model, nr):
        return fejl("refusal") if rec["record_key"] == k.noegler[-1] else svar(claim(rec))
    assert k(Klient(blandet)) == 1
    vist = capsys.readouterr()
    for ord_ in ("Prøve", "Karen", "Eksempel", "Testgaard", "1650"):
        assert ord_ not in vist.out + vist.err
    assert k.noegler[0] in vist.out

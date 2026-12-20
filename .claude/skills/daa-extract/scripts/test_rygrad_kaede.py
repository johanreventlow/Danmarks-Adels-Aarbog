"""Tests for 7b L1b Task 20e: rygradsdriveren (run_import_chain.koer_rygrad). Alle data er opdigtede.

Runneren, psql og gaten er fakes. Manifestbyggerne for L1b-klasserne er erstattet af trivielle (de testes i deres egne filer);
godkendelsen bygges af den rigtige bygger. Kørselsnummer, operationsklasse, frysning, kort og Å6 er det rigtige."""
from __future__ import annotations

import hashlib
import json
import sys
import uuid
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import kandidatgate as kg  # noqa: E402
import run_import_chain as rc  # noqa: E402
from reimport_profile import load_profile  # noqa: E402
from test_godkendelse_manifest import _klynge  # noqa: E402
from test_prepare_import_chain import (S3Runner, _eksport, _gate, _koer, inputs, read, write)  # noqa: E402,F401
from test_run_import_chain import IMPORT_ID, _byg_kaede  # noqa: E402

RYGRAD_FIL = HER.parent / "references" / "reimport-profiles" / "daa-2018-20-r2-rygrad-v1.json"
H = lambda c: c * 64  # noqa: E731
ACTOR = "55555555-5555-4555-8555-555555555555"
KP = bim.kaedeprofil(load_profile(RYGRAD_FIL))
GATE_FIL = "kandidatgate_eksport.sql"


@pytest.fixture(autouse=True)
def _miljoe(monkeypatch):
    monkeypatch.setenv("DAA_REIMPORT_ACTOR_ID", ACTOR)

    def fake(e, a, p):   # trivial bygger: payloaden er grundlaget (id-feltet står deri)
        return dict(e["grundlag"])
    for klasse in bim.L1B_KLASSER + ("interpretation_accept", "identity_rule"):
        monkeypatch.setitem(bim.PAYLOAD_BYGGERE, klasse, fake)


# --- opdigtede data ---------------------------------------------------------------------------------------------------

def element(klasse, n=1, tag=""):
    noegle = {f: (n if f == "ordinal" else f"{klasse}-{f}-{tag}{n}") for f in bim.NOEGLEKONTRAKT[klasse]["noegle_felter"]}
    return {"noegle": noegle, "dependency_class": klasse, "grundlag": dict(noegle)}


def skelet_manifest(import_id, tal=1):
    return {"source": {"id": 1, "profile_id": "relation-persona-test", "profile_sha256": H("e")},
            "expected_counts": {"relation_persona": tal}, "import": {"id": import_id, "package_sha256": H("f")},
            "operations": [{"element_id": f"relation-persona:k{i}", "dependency_class": "relation_persona",
                            "element_key": "relation_persona:" + H(str(i))} for i in range(tal)],
            "operationsklasse": "skelet", "provenance": {"database_preview_sha256": H("d")}, "manifest_content_sha256": H("c")}


def gate_dict(led, medlemmer=("rygrad:p-1",), udfald="ny_person", prod=()):
    return {"gate_version": "import-gate-2", "led": led, "cfg": {"kandidat": 0.5, "sikker": 0.7},
            "registrering": [{"x": 1}], "registrering_run": {"source_id": 1, "input_spec": {}, "input_sha256": H("a")},
            "klynger": [_klynge(list(medlemmer), udfald, prod=prod, klynge_id=H("1" if led == "A" else "2"))]}


class Gate:
    def __init__(self, **a):
        self.a, self.kald = a, []

    def __call__(self, eksport, led):
        self.kald.append(led)
        return gate_dict(led, **self.a) if led == "A" else gate_dict("B", ("rygrad:p-9",))


class Psql:
    """Svarer pr. filnavn; `over` erstatter et svar (JSON-værdi eller funktion). Logger (filnavn, variabler)."""

    def __init__(self, import_id, koersel=1, status="forberedt", log=None, **over):
        self.import_id, self.koersel, self.status, self.over = import_id, koersel, status, over
        self.kald: list = [] if log is None else log
        self.klasser = {t["udvaelger"]: t["klasser"] for t in rc.RYGRAD_TRIN if t.get("udvaelger")}

    def svar(self, navn):
        if navn in self.over:
            v = self.over[navn]
            return v() if callable(v) else v
        if navn == "rygrad_tilstand.sql":
            return {"import_id": self.import_id, "koersel": self.koersel, "status": self.status}
        if navn == "rygrad_daekning.sql":
            return {"hul": 0, "raekker": []}
        if navn == "rygrad_skrevet.sql":
            return {"status": "skrevet"}
        if navn == GATE_FIL:
            return {"eksport": 1}
        if navn == "write-candidates.sql":
            return 1
        base = {"import_id": self.import_id, "koersel": self.koersel, "kort": []}
        if navn == "udvaelg_godkendelse.sql":
            return {**base, "doedsgrundlag": [], "slaegt": [], "disposition": [], "par": [], "oprettelsesposter": {},
                    "s3_manifester": []}
        if navn == "udvaelg_relationspersona.sql":
            return {**base, "manifest": skelet_manifest(self.import_id)}
        if navn == "udvaelg_tillaeg.sql":
            return {**base, "elementer": [{"noegle": {"afgoerelse_sha256": H("9")}, "dependency_class": "import_godkendelse",
                                           "grundlag": {"s3_pakke_sha256": H("8"), "afgoerelse_sha256": H("9"),
                                                        "s3_manifester": [], "dispositioner": []}}]}
        klasser = self.klasser[navn]
        return {**base, "elementer": [element(k, n, navn) for k in klasser for n in (1, 2)]}

    def __call__(self, fil, variabler):
        self.kald.append((fil.name, dict(variabler)))
        return 0, json.dumps(self.svar(fil.name)), ""


class Runner:
    """Runner uden DB (som FakeDB): anvendt manifest (filsha) giver already_applied. `gammel(manifest)` -> svar med
    IMPORT_REPLAY_GAMMEL_KOERSEL på prøven."""

    def __init__(self, gammel=lambda m: False, log=None):
        self.anvendt, self.kald, self.gammel = set(), [] if log is None else log, gammel

    def __call__(self, argv):
        sti = Path(argv[argv.index("--manifest") + 1])
        sha = argv[argv.index("--manifest-sha256") + 1]
        dry = "--dry-run" in argv
        self.kald.append(("runner", sti.stem, "dry" if dry else "apply"))
        if dry and self.gammel(json.loads(sti.read_text(encoding="utf-8"))):
            return 1, "", f"{rc.GAMMEL_KOERSEL}: opdigtet\nmere\n"
        if sha in self.anvendt:
            return 0, json.dumps({"status": "already_applied"}), ""
        if not dry:
            self.anvendt.add(sha)
        return 0, json.dumps({"status": "finalized"}), ""

    def anvendte(self):
        return [s for k, s, m in self.kald if k == "runner" and m == "apply"]


class Miljoe:
    def __init__(self, tmp_path, afg=()):
        tmp_path.mkdir(parents=True, exist_ok=True)
        self.mappe = tmp_path
        self.kaede = _byg_kaede(tmp_path)
        (tmp_path / "profiler").mkdir(exist_ok=True)
        (tmp_path / "profiler" / "rygrad.json").write_bytes(RYGRAD_FIL.read_bytes())
        self.pakke(afg)

    def pakke(self, afg=(), navn="l1b-pakke.json"):
        pkg = {"schema_version": ap.SCHEMA_VERSION, "import_key": "test-l1b", "runner_output": [], "afgoerelser": list(afg),
               "profiles": [{"profile_id": KP["profile_id"], "profile_sha256": KP["profile_sha256"]}]}
        self.afg = write(self.mappe / navn, pkg)
        self.sha = hashlib.sha256(self.afg.read_bytes()).hexdigest()

    def kort_afg(self, noegle, sha, valg="ja"):
        return {"noegle": noegle, "art": "kort", "valg": valg, "input_sha256": sha, "profile_id": KP["profile_id"],
                "begrundelse": "opdigtet"}

    def koer(self, modus, runner, psql, gate=None, **kw):
        return rc.koer_rygrad(self.kaede, modus=modus, runner=runner, psql=psql, s3_pakke_sha=H("8"), afgoerelser=self.afg,
                              afgoerelser_sha=self.sha, gate=gate or Gate(), **kw)

    def autoriser(self, res):
        """Autorisationer til alle trin i en tør kørsels rapport (manifestets filsha)."""
        a = {p["navn"]: {"manifest_sha256": p["manifest_sha256"], "authorization": {"id": str(uuid.UUID(int=i + 1))}}
             for i, p in enumerate(res["trin"]) if "manifest_sha256" in p}
        write(self.mappe / rc.RYGRAD_AUTORISATIONER, a)

    def koer_alle(self, runner, psql, gate=None):
        """apply til det stopper; autoriserer hvert trin, der venter (genkørsler genbruger de frosne manifester)."""
        for _ in range(60):
            res = self.koer("apply", runner, psql, gate)
            if res["status"] != "venter_paa_autorisation":
                return res
            post = res["trin"][-1]
            a = read(self.mappe / rc.RYGRAD_AUTORISATIONER) if (self.mappe / rc.RYGRAD_AUTORISATIONER).exists() else {}
            a[res["stoppet_ved"]] = {"manifest_sha256": post["manifest_sha256"], "authorization": {"id": str(uuid.uuid4())}}
            write(self.mappe / rc.RYGRAD_AUTORISATIONER, a)
        raise AssertionError("kæden stopper ikke")


def forventet_forloeb(til=None, *, tillaeg=True, skrevet=True):
    """Det forventede psql- og runnerforløb i RYGRAD_TRIN's orden (apply, én gang pr. trin)."""
    ud = [("psql", "rygrad_tilstand.sql")]
    for nr, t in enumerate(rc.RYGRAD_TRIN):
        if t.get("tillaeg") and not tillaeg:
            break
        if t["art"] == "gate":
            ud += [("psql", GATE_FIL), ("psql", "write-candidates.sql")]
        elif t["art"] == "daekning":
            ud.append(("psql", "rygrad_daekning.sql"))
        elif t["art"] == "skrevet":
            if skrevet:
                ud.append(("psql", "rygrad_skrevet.sql"))
        else:
            ud += [("psql", t["udvaelger"]), ("runner", f"{nr:02d}-{t['navn']}", "dry"), ("runner", f"{nr:02d}-{t['navn']}", "apply")]
    return ud


def norm(log):
    return [("runner", e[1], e[2]) if e[0] == "runner" else ("psql", e[0]) for e in log]


# --- rækkefølgen -------------------------------------------------------------------------------------------------------

def test_kaede_raekkefoelge(tmp_path):
    m = Miljoe(tmp_path)
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))
    log: list = []
    res = m.koer("apply", Runner(log=log), Psql(IMPORT_ID, log=log))
    assert res["status"] == "venter_paa_tillaeg" and rc.EXIT[res["status"]] == 11
    assert res["fejl"].startswith("KAEDE_TILLAEG_IKKE_UNDERSTOETTET")
    assert norm(log) == forventet_forloeb(tillaeg=False)
    stier = [e[1] for e in log if e[0] == "runner"]
    assert stier.index("01-godkendelse") < stier.index("02-accept") < stier.index("03-s5") < stier.index("04-identitetsregel")
    assert not any("s6" in x or "s8" in x for x in stier)


def test_kaede_raekkefoelge_med_tillaeg_som_understoettet(tmp_path, monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    tor = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert tor["status"] == "faerdig" and "skrevet" not in [p["navn"] for p in tor["trin"]]
    # aldrig red_import_skrevet i en tør kørsel
    log: list = []
    assert m.koer("dry-run", Runner(log=log), Psql(IMPORT_ID, log=log))["status"] == "faerdig"
    assert not any(e[0] == "rygrad_skrevet.sql" for e in log)
    m.autoriser(tor)
    log = []
    res = m.koer("apply", Runner(log=log), Psql(IMPORT_ID, log=log))
    assert res["status"] == "faerdig", res
    assert norm(log) == forventet_forloeb()
    psql = [e[0] for e in log if e[0] != "runner"]
    assert psql.count("rygrad_skrevet.sql") == 1 and psql[-1] == "rygrad_skrevet.sql"   # sidst og én gang
    assert psql.index("rygrad_daekning.sql") < [i for i, e in enumerate(psql) if e == "udvaelg_familie.sql"][0]
    s8 = read(tmp_path / "rygrad" / "k1" / "15-s8-familie.json")
    assert [o["dependency_class"] for o in s8["operations"]] == (
        ["family_create"] * 2 + ["interpretation_accept"] * 2 + ["family_marriage"] * 2)
    assert s8["operationsklasse"] == "slettes" and s8["koersel"] == 1


def test_tillaeg_stopper_foer_noget_efter_klynge_b(tmp_path):
    m = Miljoe(tmp_path)
    log: list = []
    res = m.koer("dry-run", Runner(log=log), Psql(IMPORT_ID, log=log))
    assert res["status"] == "venter_paa_tillaeg" and res["stoppet_ved"] == "tillaeg"
    assert res["fejl"].startswith("KAEDE_TILLAEG_IKKE_UNDERSTOETTET")
    navne = [e[0] for e in log if e[0] != "runner"]
    assert GATE_FIL in navne and "udvaelg_tillaeg.sql" not in navne and "udvaelg_spouse_create.sql" not in navne


# --- kort --------------------------------------------------------------------------------------------------------------

def _kort(art, noegle):
    return {"art": art, "noegle": noegle, "grund": "opdigtet", "input_sha256": H("7")}


class FastGate:
    def __init__(self, gd):
        self.gd = gd

    def __call__(self, eksport, led):
        return self.gd if led == "A" else gate_dict("B", ("rygrad:p-9",))


@pytest.mark.parametrize("art,trin", [("identitet", "klynge-a"), ("doedsgrundlag", "godkendelse"), ("disposition", "godkendelse"),
                                       ("koen", "koen"), ("daekning", "daekning")])
def test_stop_ved_kort(tmp_path, monkeypatch, art, trin):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    nr = [t["navn"] for t in rc.RYGRAD_TRIN].index(trin)
    gate, noegle, sha, over = Gate(), None, H("7"), {}
    if art == "identitet":
        gd = gate_dict("A", ("rygrad:p-1",), "kort", [(7, 0.6)])
        gate = FastGate(gd)
        noegle, sha = kg.persona_noegle("rygrad:p-1"), kg.persona_input_sha256(gd, gd["klynger"][0])
    elif art == "daekning":
        over = {"rygrad_daekning.sql": {"hul": 3, "raekker": [{"record_key": "r-1", "art": "hovedpost", "hul": 3}]}}
    else:
        klasse = {"doedsgrundlag": "person_from_persona", "disposition": "disposition", "koen": "koen_rule"}[art]
        noegle = {"persona_key" if art == "koen" else "record_key": "rygrad:x-1", "klasse": klasse}
        fil = "udvaelg_koen_rule.sql" if art == "koen" else "udvaelg_godkendelse.sql"
        base = Psql(IMPORT_ID).svar(fil)
        over = {fil: {**base, "kort": [_kort(art, noegle)]}}

    def psql_ny():
        return Psql(IMPORT_ID, **over)
    log: list = []
    res = m.koer("dry-run", Runner(log=log), Psql(IMPORT_ID, log=log, **over), gate)
    assert res["status"] == f"venter_paa_{art}" and res["stoppet_ved"] == trin
    assert rc.EXIT[res["status"]] == {"identitet": 6, "doedsgrundlag": 7, "koen": 8, "disposition": 9, "daekning": 10}[art]
    assert res["aabne_kort"]
    assert all(int(e[1][:2]) < nr for e in log if e[0] == "runner")   # intet runnerkald for trinnet eller senere
    if art == "daekning":
        m.pakke([], "ny.json")
        over.clear()
    else:
        assert art == "daekning" or noegle
        # en forældet afgørelse (forkert input_sha256) lukker ikke kortet
        m.pakke([m.kort_afg(noegle, H("6"))], "forældet.json")
        assert m.koer("dry-run", Runner(), psql_ny(), gate)["status"] == f"venter_paa_{art}"
        m.pakke([m.kort_afg(noegle, sha, "ny_person" if art == "identitet" else "ja")], "lukket.json")
    fortsat = m.koer("dry-run", Runner(), psql_ny(), gate)
    assert fortsat["status"] in ("faerdig", "venter_paa_tillaeg"), fortsat


# --- frosset godkendelse, aktør, status ---------------------------------------------------------------------------------

def test_godkendelsen_fryses_og_bygges_ikke_igen(tmp_path):
    m = Miljoe(tmp_path)
    koen = _kort("koen", {"persona_key": "rygrad:k-1", "klasse": "koen_rule"})
    over1 = {"udvaelg_koen_rule.sql": {**Psql(IMPORT_ID).svar("udvaelg_koen_rule.sql"), "kort": [koen]}}
    tor = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **over1))
    m.autoriser(tor)
    runner, g1 = Runner(), Gate()
    p1 = Psql(IMPORT_ID, **over1)
    assert m.koer("apply", runner, p1, g1)["status"] == "venter_paa_koen"
    godk = (tmp_path / "rygrad" / "k1" / "01-godkendelse.json").read_bytes()
    assert runner.anvendte().count("01-godkendelse") == 1
    # Databasen ser nu anderledes ud (importens egne personer): en ny eksport ville give en anden godkendelse.
    m.pakke([m.kort_afg(koen["noegle"], H("7"))], "efter.json")
    ændret = {"udvaelg_godkendelse.sql": {**Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql"),
                                          "s3_manifester": [{"batch_id": str(uuid.uuid4()), "manifest_text": "{}"}]}}
    g2, p2 = Gate(), Psql(IMPORT_ID, **ændret)
    res = m.koer_alle(runner, p2, g2)
    assert res["status"] == "venter_paa_tillaeg", res
    assert (tmp_path / "rygrad" / "k1" / "01-godkendelse.json").read_bytes() == godk
    assert runner.anvendte().count("01-godkendelse") == 1            # samme sha: already_applied, ikke en ny godkendelse
    assert g2.kald == ["B"]
    navne = [k[0] for k in p2.kald]
    assert "udvaelg_godkendelse.sql" not in navne and navne.count(GATE_FIL) == 1   # kun led B er eksporteret igen


def test_aktoer_mangler(tmp_path, monkeypatch):
    monkeypatch.delenv("DAA_REIMPORT_ACTOR_ID")
    m = Miljoe(tmp_path)
    p = Psql(IMPORT_ID)
    with pytest.raises(rc.KaedeFejl) as e:
        m.koer("apply", Runner(), p)
    assert e.value.kode == "KAEDE_AKTOER_MANGLER" and p.kald == []


def test_forkert_importstatus(tmp_path):
    m = Miljoe(tmp_path)
    p, r = Psql(IMPORT_ID, status="skrevet"), Runner()
    with pytest.raises(rc.KaedeFejl) as e:
        m.koer("apply", r, p)
    assert e.value.kode == "KAEDE_IMPORT_STATUS" and [k[0] for k in p.kald] == ["rygrad_tilstand.sql"] and r.kald == []


def test_udvaelger_med_forkert_form_stopper(tmp_path):
    m = Miljoe(tmp_path)
    ond = {"udvaelg_accept.sql": {**Psql(IMPORT_ID).svar("udvaelg_accept.sql"), "ekstra": 1}}
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **ond))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_UDVAELG_UGYLDIG")


# --- Å6: skelet efter genåbning -------------------------------------------------------------------------------------------

def test_skeletbatch_afspilles_efter_genaabning(tmp_path, inputs, monkeypatch):
    # L1a og S3 (skelet) er finaliseret i kørsel 1: prøven svarer med serverens kode, og intet anvendes.
    (tmp_path / "l1a").mkdir()
    kopi, f_key, b_key, options = _gate(inputs, tmp_path / "l1a", preview_gen=1, manifest_gen=1)
    options.update(_eksport(tmp_path, kopi, f_key))

    class Gammel(S3Runner):
        def __call__(self, argv):
            self.argv.append(list(argv))
            return 1, "", f"{rc.GAMMEL_KOERSEL}: opdigtet\n"
    db = Gammel(options["s3_manifester"])
    res = _koer(kopi, db, **options)
    assert res["status"] == "faerdig", res.get("fejl")
    assert {p["status"] for p in res["trin"]} == {rc.SKELET_GAMMEL_STATUS}
    assert not any("--apply" in a for a in db.argv) and res["s3_batch_ids"] == {"person_post": None, "slaegt_tekst": None}

    # L1b: kørsel 2. Skelet (relationspersona) er færdigt; slettes-trinnene skrives og bærer koersel 2.
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path / "l1b")
    gammel = lambda man: man.get("operationsklasse") == "skelet"  # noqa: E731
    k1 = m.koer("dry-run", Runner(gammel=gammel), Psql(IMPORT_ID, koersel=1))
    tor = m.koer("dry-run", Runner(gammel=gammel), Psql(IMPORT_ID, koersel=2))
    m.autoriser(tor)
    runner = Runner(gammel=gammel)
    res = m.koer("apply", runner, Psql(IMPORT_ID, koersel=2))
    assert res["status"] == "faerdig", res
    status = {p["navn"]: p.get("status") for p in res["trin"]}
    assert status["relationspersona"] == rc.SKELET_GAMMEL_STATUS
    assert not [x for x in runner.anvendte() if x.endswith("relationspersona")]
    assert status["godkendelse"] == "finalized"
    for navn in ("godkendelse", "s5", "koen", "s8-familie"):
        sti = next((tmp_path / "l1b" / "rygrad" / "k2").glob(f"*-{navn}.json"))
        man = read(sti)
        assert man["operationsklasse"] == "slettes" and man["koersel"] == 2
        sha1 = next(p for p in k1["trin"] if p["navn"] == navn)["manifest_sha256"]
        assert next(p for p in res["trin"] if p["navn"] == navn)["manifest_sha256"] != sha1   # koersel indgår i sha'en
    rel = next(p for p in res["trin"] if p["navn"] == "relationspersona")["manifest_sha256"]
    assert rel == next(p for p in k1["trin"] if p["navn"] == "relationspersona")["manifest_sha256"]   # skelet: samme manifest
    # Modbevis: samme kode på et slettes-trin er en fejl.
    ond = m.koer("dry-run", Runner(gammel=lambda man: True), Psql(IMPORT_ID, koersel=2))
    assert ond["status"] == "stoppet" and ond["stoppet_ved"] == "godkendelse" and rc.GAMMEL_KOERSEL in ond["fejl"]

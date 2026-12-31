"""Tests for 7b L1b Task 20e: rygradsdriveren (run_import_chain.koer_rygrad). Alle data er opdigtede.

Runneren, psql og gaten er fakes. Manifestbyggerne for L1b-klasserne er erstattet af trivielle (de testes i deres egne filer);
godkendelsen bygges af den rigtige bygger. Kørselsnummer, operationsklasse, frysning, kort og Å6 er det rigtige."""
from __future__ import annotations

import hashlib
import json
import re
import subprocess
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
from test_family_create_manifest import _barn, _element as _familie_element  # noqa: E402
from test_godkendelse_manifest import _klynge  # noqa: E402
from test_prepare_import_chain import (S3Runner, _eksport, _gate, _koer, inputs, read, write)  # noqa: E402,F401
from test_run_import_chain import IMPORT_ID, _byg_kaede  # noqa: E402

REEL_FAMILIE_BYGGER = bim.PAYLOAD_BYGGERE["family_create"]   # før autouse-fixturen erstatter den med den trivielle
RYGRAD_FIL = HER.parent / "references" / "reimport-profiles" / "daa-2018-20-r2-rygrad-v1.json"
H = lambda c: c * 64  # noqa: E731
ACTOR = "55555555-5555-4555-8555-555555555555"
KP = bim.kaedeprofil(load_profile(RYGRAD_FIL))
GATE_FIL = "kandidatgate_eksport.sql"
MAAL = {"base": "opdigtet_a", "base_oid": "16400", "system_identifier": "7000000000000000001"}   # rygrad_tilstand.sql: databasen selv


@pytest.fixture(autouse=True)
def _miljoe(monkeypatch):
    monkeypatch.setenv("DAA_REIMPORT_ACTOR_ID", ACTOR)
    monkeypatch.setattr(rc, "GATE_REGISTRERING_UNDERSTOETTET", True)   # K2: testene af registreringen forudsætter DDL'en; vagten har egne tests

    def fake(e, a, p):   # trivial bygger: payloaden er grundlaget (id-feltet står deri)
        return dict(e["grundlag"])
    for klasse in bim.L1B_KLASSER + ("interpretation_accept", "identity_rule"):
        monkeypatch.setitem(bim.PAYLOAD_BYGGERE, klasse, fake)
    monkeypatch.setitem(bim.KORT_BYGGERE, "koen_rule", lambda e: None)   # trivielle grundlag har ingen kilder at regne kønnet af


# --- opdigtede data ---------------------------------------------------------------------------------------------------

def element(klasse, n=1, tag=""):
    noegle = {f: (n if f == "ordinal" else f"{klasse}-{f}-{tag}{n}") for f in bim.NOEGLEKONTRAKT[klasse]["noegle_felter"]}
    return {"noegle": noegle, "dependency_class": klasse, "grundlag": {**noegle, **({"kilder": []} if klasse == "koen_rule" else {})}}


def klasse_ekstra(klasse, elementer):
    """Klassens ekstra udvælgernøgler (rygrad_udvaelg.KLASSE_NOEGLER): ingen klyngemedlemmer og ingen frasorterede kilder."""
    if klasse == "person_from_persona":
        return {"udeladt": 3}
    if klasse == "koen_rule":
        return {"antal_kilder": {e["noegle"]["persona_key"]: 0 for e in elementer}}
    if klasse == "fact_create":
        return {"personer": [{"record_key": e["noegle"]["record_key"], "persona_key": "p-" + e["noegle"]["record_key"],
                              "oprettelsespost": None} for e in elementer]}
    return {}


RELATION_FIL = HER.parent / "references" / "reimport-profiles" / "daa-2018-20-r2-relation-persona-v1.json"
RELATION_PROFIL = load_profile(RELATION_FIL)


def skelet_manifest(import_id, tal=1):
    """Relationspersonaernes skelet-manifest, som udtrækket giver det: relationsprofilens kilde og tællingen `relation_personas`."""
    return {"source": {"id": RELATION_PROFIL["source_id"], "profile_id": RELATION_PROFIL["profile_id"],
                       "profile_sha256": RELATION_PROFIL["profile_sha256"]},
            "expected_counts": {**RELATION_PROFIL["expected_counts"], "canonical_delta": 0, "relation_personas": tal},
            "import": {"id": import_id, "package_sha256": H("f")},
            "operations": [{"element_id": f"relation-persona:k{i}", "dependency_class": "relation_persona",
                            "element_key": "relation_persona:" + H(str(i))} for i in range(tal)],
            "operationsklasse": "skelet", "provenance": {"database_preview_sha256": H("d")}, "manifest_content_sha256": H("c")}


def registrering_run(led):
    """Som import-gate udsender den (cli.ts registreringRun): serverens fem nøgler (red_record_identity_candidates)."""
    return {"config": {"kandidat": 0.5, "sikker": 0.7, "led": led}, "generator_version": "import-gate-2", "input_sha256": H("a"),
            "input_spec": {}, "source_id": 1}


def gate_dict(led, medlemmer=("rygrad:p-1",), udfald="ny_person", prod=()):
    return {"gate_version": "import-gate-2", "led": led, "cfg": {"kandidat": 0.5, "sikker": 0.7},
            "registrering": [{"x": 1}], "registrering_run": registrering_run(led),
            "klynger": [_klynge(list(medlemmer), udfald, prod=prod, klynge_id=H("1" if led == "A" else "2"))]}


VIELSE = "11111111-1111-4111-8111-111111111111#" + H("7")


def noegler(**over):
    """De nøgler, udvaelg_godkendelse.sql giver til kontrollen af redaktørens svar. En ægtefælles persona hedder `<post>#...` (relation_persona)."""
    return {"poster": ["gn/1", "h-1", "rygrad:p-9", "rygrad:r-1", "rygrad:r-7", "rygrad:r-9", "tekst/1", "tom/1"], "forekomster": {"occ-1": 1},
            "vielser": [{"noegle": VIELSE, "forekomster": ["occ-v"], "poster": ["rygrad:r-1"], "aegtefaeller": []}], **over}


def aegtefaelle(persona="rygrad:p-9#rel", aar=(1700,), klausul="opdigtet klausul", egen=True, navn="Opdigtet Navn", vielse=VIELSE):
    """En ægtefælle, som udvaelg_tillaeg.sql giver hende."""
    return {"persona_key": persona, "navn": navn, "hovedperson_egen": egen, "antal_vielser": 1, "vielser": [{"noegle": vielse, "hovedperson": "rygrad:p-1", "klausul": klausul}],
            "doedsgrundlag": bim.doedsgrundlag(persona, list(aar), False, KP["doedsgraense"])}


def tillaeg_data(*aegtefaeller, **over):
    return {"udeladt": 0, "base": {"afgoerelse_sha256": H("9"), "s3_pakke_sha256": H("8")}, "hovedposter": {"rygrad:p-1": {"grundlag": "ny_person"}},
            "aegtefaeller": list(aegtefaeller) or [aegtefaelle()], **over}


class Gate:
    def __init__(self, **a):
        self.a, self.kald = a, []

    def __call__(self, eksport, led, taerskler):
        self.kald.append(led)
        return gate_dict(led, **self.a) if led == "A" else gate_dict("B", ("rygrad:p-9#rel",))


class Psql:
    """Svarer pr. filnavn; `over` erstatter et svar (JSON-værdi eller funktion). Logger (filnavn, variabler)."""

    def __init__(self, import_id, koersel=1, status="forberedt", log=None, **over):
        self.import_id, self.koersel, self.status, self.over = import_id, koersel, status, over
        self.kald: list = [] if log is None else log
        self.klasser = {t["udvaelger"]: t["klasser"] for t in rc.RYGRAD_TRIN if t.get("udvaelger")}

    def svar(self, navn, variabler=None):
        if navn in self.over:
            v = self.over[navn]
            return v() if callable(v) else v
        if navn == "rygrad_tilstand.sql":
            return {"import_id": self.import_id, "koersel": self.koersel, "status": self.status, "maal": MAAL}
        if navn == rc.MAAL_SQL:
            return MAAL
        if navn == "rygrad_daekning.sql":
            return {"hul": 0, "raekker": []}
        if navn == "rygrad_analyse.sql":
            return {"analyseret": 14}
        if navn == "rygrad_skrevet.sql":
            return {"status": "skrevet"}
        if navn == GATE_FIL:
            return {"eksport": 1}
        if navn == "write-candidates.sql":
            return 1
        if navn == rc.ANVENDT_SQL:
            return {"batches": int((variabler["manifest_sha"], variabler["preview_sha"]) in self.runner.batches)}
        if navn == rc.MAALPERSON_KONTROL:
            return {"ikke_afdoede": [], "skjulte": []}
        if navn == rc.NAVNEPAR_TEKSTER:
            par = json.loads(variabler["navnepar"])
            return {"tekster": {k: [f"opdigtet tekst om {k}"] for x in par for k in x.values()}}
        if navn == rc.NAVNEPAR_KONTROL:
            return {"ukendte": []}
        if navn == "boerneklausul_kontrol.sql":
            return {"fejl": []}
        base = {"import_id": self.import_id, "koersel": self.koersel, "kort": []}
        if navn == "udvaelg_godkendelse.sql":
            return {**base, "doedsgrundlag": [], "slaegt": [], "disposition": [], "par": [], "oprettelsesposter": {},
                    "s3_manifester": [], "stamtavle_personas": [], "huller": [], "findes": [], "noegler": noegler()}
        if navn == "udvaelg_tillaeg.sql":
            return {**base, **tillaeg_data()}
        klasser = self.klasser[navn]
        elementer = [element(k, n, navn) for k in klasser for n in (1, 2)]
        return {**base, "elementer": elementer, **{k: v for c in klasser for k, v in klasse_ekstra(c, elementer).items()}}

    def __call__(self, fil, variabler):
        self.kald.append((fil.name, dict(variabler)))
        return 0, json.dumps(self.svar(fil.name, variabler)), ""


class Runner:
    """Runner uden DB (som FakeDB): anvendt manifest (filsha) giver already_applied. `gammel(manifest)` -> svar med
    IMPORT_REPLAY_GAMMEL_KOERSEL på prøven."""

    def __init__(self, gammel=lambda m: False, log=None):
        self.anvendt, self.batches, self.kald, self.gammel = set(), set(), [] if log is None else log, gammel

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
            self.batches.add((json.loads(sti.read_text(encoding="utf-8")).get("manifest_content_sha256"), argv[argv.index("--preview-sha256") + 1]))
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
        (tmp_path / "profiler" / "relationspersona.json").write_bytes(RELATION_FIL.read_bytes())
        self.pakke(afg)
        self.s3 = []
        write(self.mappe / rc.L1A_MAAL, {**MAAL, "lokal_kopi": False})   # som L1a's --apply bandt mappen
        rc._bind_krydstjek(self.kaede.parent, None)   # L1a's port før S4 er passeret uden krydstjekkets afgørelsesfil
        self.godkendelse_input = self.inp("godkendelse-input.json", {"disposition": [], "par": [], "navnepar": []})     # eksplicit »ingen«
        self.relationspersona = self.fil("relationspersona.json", skelet_manifest(IMPORT_ID))

    def fil(self, navn, data):
        """En pinnet inputfil: (sti, sha256)."""
        sti = write(self.mappe / navn, data)
        return sti, hashlib.sha256(sti.read_bytes()).hexdigest()

    def inp(self, navn, data, krydstjek=None):
        """Godkendelsens inputfil, som byg_godkendelse_input.py skriver den: med grundlaget (importen og krydstjekkets afgørelsesfil)."""
        return self.fil(navn, {**data, "grundlag": {"import_id": IMPORT_ID, "krydstjek_afgoerelser_sha256": krydstjek}})

    def pakke(self, afg=(), navn="l1b-pakke.json", proeve=False, forseglet=True):
        pkg = {"schema_version": ap.SCHEMA_VERSION, "import_key": "test-l1b", "runner_output": [], "afgoerelser": list(afg),
               "profiles": [{"profile_id": KP["profile_id"], "profile_sha256": KP["profile_sha256"]},
                            {"profile_id": RELATION_PROFIL["profile_id"], "profile_sha256": RELATION_PROFIL["profile_sha256"]}]}
        # Uden for en lokal kopi tager kæden kun svar fra en forseglet pakke, som kort_ark.py indlaes skriver den.
        self.afg = write(self.mappe / navn, rc.forsegl_svarpakke(pkg, proeve=proeve, svarfiler=[H("5")]) if forseglet else pkg)
        self.sha = hashlib.sha256(self.afg.read_bytes()).hexdigest()

    def kort_afg(self, noegle, sha, valg="ja"):
        return {"noegle": noegle, "art": "kort", "valg": valg, "input_sha256": sha, "profile_id": KP["profile_id"],
                "begrundelse": "opdigtet"}

    def koer(self, modus, runner, psql, gate=None, **kw):
        if isinstance(psql, Psql):
            psql.runner = runner   # samme »database«: anvendte manifester
        filer = {"s3_manifester": self.s3, "godkendelse_input": self.godkendelse_input[0], "godkendelse_input_sha": self.godkendelse_input[1],
                 "relationspersona_manifest": self.relationspersona[0], "relationspersona_manifest_sha": self.relationspersona[1]}
        return rc.koer_rygrad(self.kaede, modus=modus, runner=runner, psql=psql, afgoerelser=self.afg,
                              afgoerelser_sha=self.sha, gate=gate or Gate(), **{"s3_pakke_sha": H("8"), **filer, **kw})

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


def _disp_afg(m, record_key, valg, praedikat="hovedpost"):
    """L1b-pakkens disposition-kort, som byg_godkendelse_input.py læser det (nøgle {record_key, praedikat, klasse})."""
    return m.kort_afg({"record_key": record_key, "praedikat": praedikat, "klasse": "disposition"},
                      ap.input_sha256("kort", {"art": praedikat, "noegle": record_key}), valg)


def _navnepar_sha(barn, foraelder, tekst="opdigtet tekst om {}"):
    return ap.input_sha256("kort", {"art": "navnepar", "noegle": f"{barn}:{foraelder}", "tekster": {"barn": [tekst.format(barn)], "foraelder": [tekst.format(foraelder)]}})


def _navnepar_afg(m, barn, foraelder, valg="uden_foraelder_i_importen", sha=None):
    return m.kort_afg({"record_key": f"{barn}:{foraelder}", "praedikat": "navnepar", "klasse": "disposition"}, sha or _navnepar_sha(barn, foraelder), valg)


def _udtaget_navnepar(m, navn, foraelder="a/1"):
    """Et navnepar, hvis barn er taget ud: det stilles ikke som kort og er det eneste, der når S8 (et besvaret par gør ikke)."""
    m.pakke([_disp_afg(m, "h-1", "ikke_oprettet")])
    m.godkendelse_input = m.inp(navn, {"disposition": [_hoved_element("h-1")], "par": [], "navnepar": [{"foraelder": foraelder, "barn": "h-1"}]})


def forventet_forloeb(til=None, *, tillaeg=True, skrevet=True):
    """Det forventede psql- og runnerforløb i RYGRAD_TRIN's orden (apply, én gang pr. trin)."""
    ud, gammel = [("psql", "rygrad_tilstand.sql")], True
    for nr, t in enumerate(rc.RYGRAD_TRIN):
        if t.get("tillaeg") and not tillaeg:
            break
        if gammel and (t["art"] in ("gate", "daekning") or "udvaelger" in t):   # frisk statistik før en tung læsning, når der er skrevet siden sidst
            ud.append(("psql", "rygrad_analyse.sql"))
            gammel = False
        gammel = gammel or t["art"] == "runner"
        if t["art"] == "gate":
            ud += [("psql", GATE_FIL), ("psql", "write-candidates.sql")]
        elif t["art"] == "daekning":
            ud.append(("psql", "rygrad_daekning.sql"))
        elif t["art"] == "skrevet":
            if skrevet:
                ud.append(("psql", "rygrad_skrevet.sql"))
        else:
            ud += ([("psql", t["udvaelger"])] if "udvaelger" in t else []) + [("runner", f"{nr:02d}-{t['navn']}", "dry"),
                                                                              ("psql", "rygrad_tilstand.sql"),   # Codex #786 fund 3
                                                                              ("runner", f"{nr:02d}-{t['navn']}", "apply")]
    return ud


def norm(log):
    return [("runner", e[1], e[2]) if e[0] == "runner" else ("psql", e[0]) for e in log]


# --- rækkefølgen -------------------------------------------------------------------------------------------------------

def test_proeven_gentages_ikke_naar_det_frosne_trin_er_autoriseret(tmp_path):
    """Målekørslen 23/12: prøven af 163 fakta tog længere end autorisationens 10 minutter, og `--apply` fejlede. Manifestet er prøvet, da det blev
    frosset; er det autoriseret og ikke skrevet, går kæden lige til `--apply` (én transaktion, der rulles tilbage ved en fejl)."""
    m, runner, psql = Miljoe(tmp_path), Runner(), Psql(IMPORT_ID)
    res = m.koer("apply", runner, psql)
    assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == "godkendelse"
    post = res["trin"][-1]
    write(m.mappe / rc.RYGRAD_AUTORISATIONER, {"godkendelse": {"manifest_sha256": post["manifest_sha256"], "authorization": {"id": str(uuid.uuid4())}}})
    runner.kald.clear()
    res = m.koer("apply", runner, psql)
    assert [k for k in runner.kald if k[1] == "01-godkendelse"] == [("runner", "01-godkendelse", "apply")]
    skrevet = next(p for p in res["trin"] if p["navn"] == "godkendelse")
    assert skrevet["proeve"] == rc.PROEVET_VED_FRYSNING and skrevet["status"] == "finalized", res
    # er trinnet skrevet, afgør prøven igen, at det er færdigt; den brugte autorisation sendes ikke
    runner.kald.clear()
    m.koer("apply", runner, psql)
    assert [k for k in runner.kald if k[1] == "01-godkendelse"] == [("runner", "01-godkendelse", "dry")]


@pytest.mark.parametrize("aendret", ["pakke", "grundlag"])
def test_kontrollerne_koeres_ogsaa_naar_proeven_springes_over(tmp_path, aendret):
    m, runner, psql = Miljoe(tmp_path), Runner(), Psql(IMPORT_ID)
    res = m.koer("apply", runner, psql)
    m.autoriser(res)
    if aendret == "pakke":
        m.pakke([m.kort_afg({"persona_key": "rygrad:p-1", "klasse": "koen_rule"}, H("5"), "mand")])
    else:
        psql.over["udvaelg_godkendelse.sql"] = lambda: {**Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql"), "stamtavle_personas": ["rygrad:p-7"]}
    runner.kald.clear()
    res = m.koer("apply", runner, psql)
    assert res["status"] == "stoppet" and res["fejl"].startswith({"pakke": "KAEDE_PAKKE_AENDRET", "grundlag": "KAEDE_GODKENDELSE_GRUNDLAG_AENDRET"}[aendret]), res
    assert runner.kald == []


def test_en_ugyldig_autorisation_siger_det_naeste_skridt(tmp_path):
    m, psql = Miljoe(tmp_path), Psql(IMPORT_ID)

    class Udloebet(Runner):
        def __call__(self, argv):
            if "--apply" in argv:
                return 1, "", "REIMPORT_WRITER_AUTHORIZATION_INVALID\n"
            return super().__call__(argv)

    runner = Udloebet()
    m.autoriser(m.koer("apply", runner, psql))
    res = m.koer("apply", runner, psql)
    assert res["status"] == "stoppet" and res["fejl"].startswith("RUNNER_FEJL") and "REIMPORT_WRITER_AUTHORIZATION_INVALID" in res["fejl"]
    assert "udsted en ny" in res["fejl"] and "10 minutter" in res["fejl"], res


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
    assert not any(e[0] in ("rygrad_skrevet.sql", "rygrad_analyse.sql") for e in log)   # tør kørsel skriver heller ikke statistik
    m.autoriser(tor)
    log = []
    res = m.koer("apply", Runner(log=log), Psql(IMPORT_ID, log=log))
    assert res["status"] == "faerdig", res
    assert norm(log) == forventet_forloeb()
    psql = [e[0] for e in log if e[0] != "runner"]
    assert psql.count("rygrad_skrevet.sql") == 1 and psql[-1] == "rygrad_skrevet.sql"   # sidst og én gang
    assert psql.index("rygrad_daekning.sql") < [i for i, e in enumerate(psql) if e == "udvaelg_familie.sql"][0]
    s8 = read(tmp_path / "rygrad" / "k1" / "16-s8-familie.json")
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

    def __call__(self, eksport, led, taerskler):
        return self.gd if led == "A" else gate_dict("B", ("rygrad:p-9#rel",))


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
        noegle = {"persona_key" if art == "koen" else "record_key": "rygrad:p-1" if art == "koen" else "rygrad:x-1", "klasse": klasse}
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
        # tjek_kort kræver et gyldigt valg for kortets art (rc.KORT_VALG): et ugyldigt valg lukker ikke kortet, heller ikke med rigtig sha
        m.pakke([m.kort_afg(noegle, sha, "ugyldigt_valg")], "ugyldigt.json")
        assert m.koer("dry-run", Runner(), psql_ny(), gate)["status"] == f"venter_paa_{art}"
        valg = {"identitet": "ny_person", "doedsgrundlag": "afdoed", "koen": "lad_staa_tom", "disposition": "ja"}[art]
        m.pakke([m.kort_afg(noegle, sha, valg)], "lukket.json")
    fortsat = m.koer("dry-run", Runner(), psql_ny(), gate)
    assert fortsat["status"] in ("faerdig", "venter_paa_tillaeg"), fortsat


# --- frosset godkendelse, aktør, status ---------------------------------------------------------------------------------

def test_godkendelsen_fryses_og_bygges_ikke_igen(tmp_path):
    m = Miljoe(tmp_path)
    koen = _kort("koen", {"persona_key": "rygrad:p-1", "klasse": "koen_rule"})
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
    s3 = m.mappe / "s3-ny.json"
    s3.write_text("{}", encoding="utf-8")
    m.s3 = [s3]
    ændret = {"udvaelg_godkendelse.sql": {**Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql"),
                                          "s3_manifester": [{"batch_id": str(uuid.uuid4()),
                                                             "manifest_text_sha256": hashlib.sha256(b"{}").hexdigest()}]}}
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
    p, r = Psql(IMPORT_ID, status="fortrudt"), Runner()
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
    assert not any("--apply" in a for a in db.argv) and res["s3_batch_ids"] == {"person_post": rc.S3_TIDLIGERE_KOERSEL, "slaegt_tekst": rc.S3_TIDLIGERE_KOERSEL}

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


# --- review af 20e ---------------------------------------------------------------------------------------------------------

def _frossen(tmp_path, koersel=1):
    return tmp_path / "rygrad" / f"k{koersel}"


def test_koen_kort_lukkes_kun_af_lad_staa_tom(tmp_path):
    # Å7 (rc.KORT_VALG): et "ja" på køn lukker ikke kortet; "lad_staa_tom" gør.
    m = Miljoe(tmp_path)
    koen = _kort("koen", {"persona_key": "rygrad:p-1", "klasse": "koen_rule"})
    over = {"udvaelg_koen_rule.sql": {**Psql(IMPORT_ID).svar("udvaelg_koen_rule.sql"), "kort": [koen]}}
    m.pakke([m.kort_afg(koen["noegle"], H("7"), "ja")])
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID, **over))["status"] == "venter_paa_koen"
    m.pakke([m.kort_afg(koen["noegle"], H("7"), "lad_staa_tom")])
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID, **over))["status"] == "venter_paa_tillaeg"


def test_aabent_doedsgrundlag_og_slaegtkort_fra_godkendelsen_venter(tmp_path):
    # Fund 1: ManifestFejl.art oversættes til venter_paa_<art> (exit 7 / 9), ikke stoppet (exit 2). Kortet er ikke i udvælgerens `kort`.
    doeds = bim.doedsgrundlag("rygrad:r-1", [1950, 2001], False, 1906)
    assert not doeds["regel_opfyldt"]
    base = Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql")
    for felt, vaerdi, art, exitkode in (
            ("doedsgrundlag", [{"noegle": {"record_key": "rygrad:r-1", "klasse": "person_from_persona"}, "grundlag": doeds,
                                "tekster": ["opdigtet passage"]}],
             "doedsgrundlag", 7),
            ("slaegt", [{"record_key": "rygrad:r-9", "struktur_noegler": ["testslaegt-a", "testslaegt-b"]}], "disposition", 9)):
        m = Miljoe(tmp_path / art)
        res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **{"udvaelg_godkendelse.sql": {**base, felt: vaerdi}}))
        assert res["status"] == f"venter_paa_{art}" and res["stoppet_ved"] == "godkendelse", res
        assert rc.EXIT[res["status"]] == exitkode and res["fejl"].startswith("MANIFEST_KORT_AABENT")


def test_relationspersona_manifestet_valideres_mod_form_profil_og_taelling(tmp_path):
    m = Miljoe(tmp_path)

    def stopper(ond, kode):
        m.relationspersona = m.fil(f"rp-{kode}-{len(list(tmp_path.iterdir()))}.json", ond)
        res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
        assert res["status"] == "stoppet" and res["stoppet_ved"] == "relationspersona" and res["fejl"].startswith(kode), res
    ond = skelet_manifest(IMPORT_ID)
    ond["operations"][0]["dependency_class"] = "fact_create"
    stopper(ond, "KAEDE_UDVAELG_UGYLDIG")                                       # formen (manifest-kontrollen): klassen
    ond = skelet_manifest(IMPORT_ID)
    ond["source"]["profile_sha256"] = H("1")
    stopper(ond, "KAEDE_PROFIL_AFVIGER")                                          # profilen er ikke relationsprofilen
    ond = skelet_manifest(IMPORT_ID, 2)
    ond["expected_counts"]["relation_personas"] = 1
    stopper(ond, "KAEDE_TAELLING_AFVIGER")                                        # tællingen er antallet af operationer
    ond = skelet_manifest(IMPORT_ID)
    ond["expected_counts"] = {**ond["expected_counts"], "relation_persona": 1}
    del ond["expected_counts"]["relation_personas"]
    stopper(ond, "KAEDE_TAELLING_AFVIGER")                                        # R-noten: tællingen hedder relation_personas
    ond = skelet_manifest(IMPORT_ID)
    del ond["expected_counts"]["canonical_delta"]
    stopper(ond, "KAEDE_TAELLING_AFVIGER")                                        # K1: R kræver canonical_delta (0) også her
    ond = skelet_manifest("99999999-9999-4999-8999-999999999999")
    stopper(ond, "KAEDE_UDVAELG_UGYLDIG")                                         # en anden import
    # uden fil og med forkert sha
    m.relationspersona = (None, None)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_RELATIONSPERSONA_MANGLER")
    # relationsprofilen skal stå i afgørelsespakken med samme sha
    m.relationspersona = m.fil("rp-ok.json", skelet_manifest(IMPORT_ID))
    m.pakke([], "uden-relationsprofil.json")
    pkg = read(m.afg)
    pkg["profiles"] = pkg["profiles"][:1]
    del pkg[rc.SVARKILDE]   # ellers er seglet brudt; en pakke uden svar må mangle feltet
    m.afg = write(tmp_path / "uden.json", pkg)
    m.sha = hashlib.sha256(m.afg.read_bytes()).hexdigest()
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_PROFIL_AFVIGER")
    m.pakke([])
    m.relationspersona = (tmp_path / "relationspersona.json", H("3"))
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_RELATIONSPERSONA_UGYLDIG")


def test_relationspersona_manifestets_taellingsnavne_er_rs():
    """K1: R's relation_persona-manifest har tællingsnavnene base + relation_personas (apply_reimport_helpers.R), som Python kræver."""
    assert frozenset(skelet_manifest(IMPORT_ID)["expected_counts"]) == bim.BASIS_TAELLINGER | {bim.RELATION_PERSONA_TAELLING}
    assert skelet_manifest(IMPORT_ID)["expected_counts"]["canonical_delta"] == 0


def test_relationspersona_har_ingen_sql_udvaelger_og_bruger_filens_sha(tmp_path):
    t = next(t for t in rc.RYGRAD_TRIN if t["navn"] == "relationspersona")
    assert "udvaelger" not in t and t["klasser"] == ("relation_persona",)
    m = Miljoe(tmp_path)
    log: list = []
    res = m.koer("dry-run", Runner(log=log), Psql(IMPORT_ID, log=log))
    post = next(p for p in res["trin"] if p["navn"] == "relationspersona")
    assert post["manifest_sha256"] == m.relationspersona[1]                       # filens bytes er manifestet (sha-pinnet)
    assert not (HER / "udvaelg_relationspersona.sql").exists()


def test_godkendelsen_kraever_input_fil_og_bruger_den(tmp_path):
    m = Miljoe(tmp_path)
    m.godkendelse_input = (None, None)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_MANGLER")
    m.godkendelse_input = (tmp_path / "godkendelse-input.json", H("3"))
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_UGYLDIG")
    m.godkendelse_input = m.fil("g2.json", {"disposition": []})
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_UGYLDIG")
    # dispositioner og forældrepar fra filen havner i godkendelsens dispositioner
    par = {"art": "foraeldre_par", "noegle": "b-1:f-1", "vaerdi": {"klausuler": [{"occurrence_key": "o", "char_from": 0, "char_to": 5, "ref": None}],
                                                                  "input_sha256": H("4"), "konfidens": "sikker", "kuld": None}}
    hoved = {"dependency_class": "disposition", "noegle": {"art": "hovedpost", "noegle": "h-1"},
             "grundlag": {"art": "hovedpost", "noegle": "h-1", "valg": None, "grund": "ikke_oprettet"}}
    m.godkendelse_input = m.inp("g3.json", {"disposition": [hoved], "par": [par], "navnepar": []})
    # V1: en håndskrevet disposition, som afgørelsespakken ikke giver, afvises (par er ikke afledt af pakken og kontrolleres ikke her)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_FORAELDET"), res
    m.pakke([_disp_afg(m, "h-1", "ikke_oprettet")])
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "venter_paa_tillaeg", res
    proeve = read(tmp_path / "rygrad" / "k1-proeve" / "01-godkendelse.json")
    tekst = json.dumps(proeve)
    assert "foraeldre_par" in tekst and "ikke_oprettet" in tekst


def test_godkendelsens_s3_manifester_parres_med_filerne_efter_tekst_sha(tmp_path):
    batch = str(uuid.uuid4())
    tekst = '{"opdigtet": "s3"}'
    sha = hashlib.sha256(tekst.encode("utf-8")).hexdigest()
    over = {"udvaelg_godkendelse.sql": {**Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql"),
                                        "s3_manifester": [{"batch_id": batch, "manifest_text_sha256": sha}]}}
    m = Miljoe(tmp_path)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **over))                    # ingen --s3-manifest
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_S3_MANIFEST_MANGLER")
    for navn, indhold in (("forkert.json", "{}"), ("s3.json", tekst)):
        (tmp_path / navn).write_text(indhold, encoding="utf-8")
    m.s3 = [tmp_path / "forkert.json"]
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID, **over))["fejl"].startswith("KAEDE_S3_MANIFEST_MANGLER")
    m.s3 = [tmp_path / "forkert.json", tmp_path / "s3.json"]
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID, **over))["status"] == "venter_paa_tillaeg"
    g = read(tmp_path / "rygrad" / "k1-proeve" / "01-godkendelse.json")
    assert {"batch_id": batch, "manifest_text": tekst} in next(iter(g["operations"]))["s3_manifester"]


def test_oprettelsespost_er_klyngens_medlem_med_stamtavleplacering(tmp_path):
    # En klynge med to medlemmer (sikker, ny_person); oprettelsesposten er det medlem, databasen har en stamtavleplacering for.
    gd = gate_dict("A", ("rygrad:p-1", "rygrad:p-2"), "ny_person")
    for placerede, ok in ((["rygrad:p-2"], True), (["rygrad:p-1", "rygrad:p-2"], False), ([], False)):
        over = {"udvaelg_godkendelse.sql": {**Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql"), "stamtavle_personas": placerede}}
        res = Miljoe(tmp_path / f"o{len(placerede)}").koer("dry-run", Runner(), Psql(IMPORT_ID, **over), FastGate(gd))
        if ok:
            assert res["status"] == "venter_paa_tillaeg", res
            tekst = json.dumps(read(tmp_path / "o1" / "rygrad" / "k1-proeve" / "01-godkendelse.json"))
            assert '"oprettelsespost": "rygrad:p-2"' in tekst
        else:   # to eller ingen kandidater: der gættes ikke, byggeren stopper
            assert res["status"] == "stoppet" and res["fejl"].startswith("MANIFEST_OPRETTELSESPOST_MANGLER"), res


class _FejlendeProeve(Runner):
    def __call__(self, argv):
        if "--dry-run" in argv and "01-godkendelse" in argv[argv.index("--manifest") + 1]:
            return 1, "", "FEJL: opdigtet\n"
        return super().__call__(argv)


def test_manifest_fryses_foerst_efter_en_proeve(tmp_path):
    m = Miljoe(tmp_path)
    res = m.koer("apply", _FejlendeProeve(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse"
    assert not (_frossen(tmp_path) / "01-godkendelse.json").exists()
    assert "01-godkendelse.json" not in read(_frossen(tmp_path) / rc.INDEKS)    # kun gate-A er frosset
    assert (tmp_path / "rygrad" / "k1-proeve" / "01-godkendelse.json").exists()


def test_indeks_har_fil_sha_og_pakke_sha_pr_frosset_trin(tmp_path, monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "faerdig"
    indeks = read(_frossen(tmp_path) / rc.INDEKS)
    assert {"gate-A.json", "gate-B.json", "01-godkendelse.json", "02-accept.json", "17-s8-medlemskab.json"} <= set(indeks), set(indeks)
    for filnavn, post in indeks.items():
        assert post["fil_sha256"] == hashlib.sha256((_frossen(tmp_path) / filnavn).read_bytes()).hexdigest()
        assert ("pakke_sha256" in post) == (not filnavn.startswith("gate-"))


def _med_aendret_pakke(m):
    ekstra = m.kort_afg({"persona_key": "rygrad:p-1", "klasse": "koen_rule"}, H("5"), "lad_staa_tom")
    m.pakke([ekstra], "aendret.json")


def test_frosset_ikke_anvendt_trin_afvises_ved_aendret_pakke(tmp_path, monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    tor = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    m.autoriser(tor)
    a = read(tmp_path / rc.RYGRAD_AUTORISATIONER)
    del a["accept"]
    write(tmp_path / rc.RYGRAD_AUTORISATIONER, a)
    runner = Runner()
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == "accept"
    assert m.koer("apply", runner, Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"   # uændret pakke: samme stop
    _med_aendret_pakke(m)
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    # godkendelsen er frosset med vilje og anvendt (already_applied); accept er frosset, ikke anvendt, og pakken er en anden
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "accept" and res["fejl"].startswith("KAEDE_PAKKE_AENDRET")


def test_frosne_filer_kontrolleres_mod_indekset(tmp_path, monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))
    runner = Runner()
    assert m.koer("apply", runner, Psql(IMPORT_ID))["status"] == "faerdig"
    k1 = _frossen(tmp_path)
    godk = k1 / "01-godkendelse.json"
    orig = godk.read_bytes()
    godk.write_bytes(orig + b" ")                          # ændret efter frysningen
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_FROSSEN_AFVIGER")
    godk.unlink()                                          # godkendelsen mangler, men senere trin er frosset
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_FROSSEN_MANGLER")
    godk.mkdir()                                           # en frossen fil, der ikke kan læses (OSError) er en KaedeFejl
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_FROSSEN_AFVIGER")
    godk.rmdir()
    gate = k1 / "gate-A.json"
    gate.write_bytes(gate.read_bytes() + b" ")
    assert m.koer("apply", runner, Psql(IMPORT_ID))["fejl"].startswith("KAEDE_FROSSEN_AFVIGER")   # gatefilen har også sha


def test_mindre_io_fejl_i_gate_og_registrering_er_kaedestop_ikke_traceback(tmp_path, monkeypatch):
    """MINDRE: PrivateIOError i standard_gate og OSError fra psql i registrer giver KaedeFejl (status stoppet), ikke en traceback."""
    def kan_ikke_skrive(*a, **kw):
        raise rc.PrivateIOError("opdigtet")
    with monkeypatch.context() as mp:
        mp.setattr(rc, "write_private_replace", kan_ikke_skrive)
        with pytest.raises(rc.KaedeFejl, match="KAEDE_GATE_FEJL"):
            rc.standard_gate({"x": 1}, "A", KP["gate"])

    class PsqlManglerBinaer(Psql):
        def __call__(self, fil, variabler):
            if fil.name == "write-candidates.sql":
                raise FileNotFoundError("psql")
            return super().__call__(fil, variabler)
    res = Miljoe(tmp_path).koer("apply", Runner(), PsqlManglerBinaer(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "klynge-a" and res["fejl"].startswith("KAEDE_REGISTRERING_FEJL"), res
    assert "FileNotFoundError" in res["fejl"]


def test_gaten_faar_profilens_taerskler_og_bindes_til_dem(tmp_path, monkeypatch):
    assert KP["gate"] == {"kandidat": "0.5", "sikker": "0.7", "gate_version": "import-gate-2"}
    # standard_gate sender tærsklerne til CLI'en og et miljø uden databaseforbindelsen
    monkeypatch.setenv("PGPASSWORD", "opdigtet")
    monkeypatch.setenv("PGHOST", "opdigtet")
    set_: dict = {}

    def falsk_run(argv, **kw):
        set_["argv"], set_["env"] = argv, kw["env"]
        Path(argv[argv.index("--out") + 1]).write_text(json.dumps({"led": "A"}), encoding="utf-8")
        return type("R", (), {"returncode": 0, "stderr": "", "stdout": ""})()
    monkeypatch.setattr(rc.subprocess, "run", falsk_run)
    assert rc.standard_gate({"x": 1}, "A", KP["gate"]) == {"led": "A"}
    a = set_["argv"]
    assert a[a.index("--kandidat") + 1] == "0.5" and a[a.index("--sikker") + 1] == "0.7"
    assert not any(k.startswith("PG") for k in set_["env"]) and "PATH" in set_["env"]
    # en gate med andre tærskler eller version afvises (ny gate, og indlæst/frossen gate)
    for ond in ({"cfg": {"kandidat": 0.4, "sikker": 0.7}}, {"cfg": {"kandidat": 0.5, "sikker": 0.8}},
                {"gate_version": "import-gate-3"}):
        class Ond(Gate):
            def __call__(self, eksport, led, taerskler):
                return {**super().__call__(eksport, led, taerskler), **ond}
        res = Miljoe(tmp_path / json.dumps(ond, sort_keys=True).replace(" ", "").replace('"', "")[:40].replace("/", "")).koer("dry-run", Runner(), Psql(IMPORT_ID), Ond())
        assert res["status"] == "stoppet" and res["stoppet_ved"] == "klynge-a" and res["fejl"].startswith("KAEDE_GATE_PROFIL_AFVIGER"), ond
    m = Miljoe(tmp_path / "frossen")
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"
    k1 = _frossen(tmp_path / "frossen")
    gate = read(k1 / "gate-A.json")
    gate["cfg"]["sikker"] = 0.8
    raa = json.dumps(gate, sort_keys=True).encode()
    (k1 / "gate-A.json").write_bytes(raa)
    indeks = read(k1 / rc.INDEKS)
    indeks["gate-A.json"]["fil_sha256"] = hashlib.sha256(raa).hexdigest()
    write(k1 / rc.INDEKS, indeks)
    res = m.koer("apply", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_GATE_PROFIL_AFVIGER")


class _RegistreringFejler(Psql):
    fejl = True

    def __call__(self, fil, variabler):
        if fil.name == "write-candidates.sql":
            self.kald.append((fil.name, dict(variabler)))
            assert (Path(variabler["cand_file"]).parent / "gate-A.json").exists()   # gaten er frosset, før den registreres
            return (1, "", "FEJL: opdigtet\n") if self.fejl else (0, "1", "")
        return super().__call__(fil, variabler)


def test_gaten_fryses_foer_registreringen_og_registreringen_gentages_til_den_lykkes(tmp_path):
    m = Miljoe(tmp_path)
    p = _RegistreringFejler(IMPORT_ID)
    res = m.koer("apply", Runner(), p)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "klynge-a" and res["fejl"].startswith("KAEDE_REGISTRERING_FEJL")
    k1 = _frossen(tmp_path)
    assert (k1 / "gate-A.json").exists() and read(k1 / rc.INDEKS)["gate-A.json"]["registreret"] is False
    p.fejl = False
    res = m.koer("apply", Runner(), p)
    assert res["status"] == "venter_paa_autorisation"
    assert read(k1 / rc.INDEKS)["gate-A.json"]["registreret"] is True
    antal = [n for n, _ in p.kald].count("write-candidates.sql")
    m.koer("apply", Runner(), p)
    assert [n for n, _ in p.kald].count("write-candidates.sql") == antal   # registreret: ikke igen
    assert all(re.fullmatch(r"[^\x00-\x1f]+", v["cand_file"]) for n, v in p.kald if n == "write-candidates.sql")


def test_v2_udvaelgerne_faar_rygradsprofilens_id(tmp_path):
    """V2: hver udvælger kaldes med -v rygrad_profil = rygradsprofilens profile_id (SQL vælger profilen med det, ikke LIMIT 1)."""
    m = Miljoe(tmp_path)
    p = Psql(IMPORT_ID)
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))
    m.koer("dry-run", Runner(), p)
    udvaelgere = {t["udvaelger"] for t in rc.RYGRAD_TRIN if t.get("udvaelger")}
    kald = [(n, v) for n, v in p.kald if n in udvaelgere]
    assert kald and all(v["rygrad_profil"] == KP["profile_id"] for n, v in kald), kald
    for sql in udvaelgere & {t.name for t in HER.glob("udvaelg_*.sql")}:   # SQL'en, der bruger variablen, vælger ikke længere med LIMIT 1
        tekst = (HER / sql).read_text(encoding="utf-8")
        assert "persona_key_prefix' ORDER BY" not in tekst and "LIMIT 1)) AS grund" not in tekst, sql


def test_k2_registreringen_staar_bag_vagten_og_gaten_fryses_til_en_genkoersel(tmp_path, monkeypatch):
    """K2: uden resternes DDL stopper kæden med venter_paa_ddl, før serveren kaldes; en genkørsel efter DDL'en registrerer den frosne gate."""
    monkeypatch.setattr(rc, "GATE_REGISTRERING_UNDERSTOETTET", False)
    m = Miljoe(tmp_path)
    log: list = []
    res = m.koer("apply", Runner(), Psql(IMPORT_ID, log=log))
    assert res["status"] == "venter_paa_ddl" and rc.EXIT[res["status"]] == 12 and res["stoppet_ved"] == "klynge-a", res
    assert res["fejl"].startswith("KAEDE_DDL_IKKE_I_PROD")
    assert "write-candidates.sql" not in [e[0] for e in log]                       # intet til serveren
    k1 = _frossen(tmp_path)
    assert read(k1 / rc.INDEKS)["gate-A.json"]["registreret"] is False             # frosset, ikke registreret
    assert "red_record_identity_candidates" not in str(log)
    # tør kørsel rammes ikke (den registrerer aldrig)
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["status"] != "venter_paa_ddl"
    # DDL'en i prod: vagten slås til, og registreringen gentages for den frosne gate
    monkeypatch.setattr(rc, "GATE_REGISTRERING_UNDERSTOETTET", True)
    res = m.koer("apply", Runner(), Psql(IMPORT_ID, log=log))
    assert res["status"] == "venter_paa_autorisation"
    assert [e[0] for e in log].count("write-candidates.sql") == 1
    assert read(k1 / rc.INDEKS)["gate-A.json"]["registreret"] is True


def test_k2_gate_uden_kandidater_stopper_ogsaa(tmp_path, monkeypatch):
    """Ændret 23/12 (sikkerhedsfund i 23796342): før slap en gate uden registreringsrækker forbi vagten. Men om der er noget at registrere, stod kun i
    de gemte filer, og vagten må ikke afhænge af dem: uden projektejerens ja går --apply aldrig forbi led A."""
    monkeypatch.setattr(rc, "GATE_REGISTRERING_UNDERSTOETTET", False)
    gd = {**gate_dict("A"), "registrering": []}
    res = Miljoe(tmp_path).koer("apply", Runner(), Psql(IMPORT_ID), FastGate(gd))
    assert res["status"] == "venter_paa_ddl" and res["stoppet_ved"] == "klynge-a", res


def test_write_candidates_citerer_cand_file():
    sql = rc.KANDIDAT_SKRIVER.read_text(encoding="utf-8")
    assert "`cat :'cand_file'`" in sql and ":cand_file" not in sql.replace(":'cand_file'", "")


def test_registrering_med_apply_ved_aabne_kort_og_ikke_i_tor_koersel(tmp_path):
    gd = gate_dict("A", ("rygrad:p-1",), "kort", [(7, 0.6)])
    log: list = []
    m = Miljoe(tmp_path)
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID, log=log), FastGate(gd))["status"] == "venter_paa_identitet"
    assert "write-candidates.sql" not in [e[0] for e in log] and not (_frossen(tmp_path) / "gate-A.json").exists()
    res = m.koer("apply", Runner(), Psql(IMPORT_ID, log=log), FastGate(gd))
    assert res["status"] == "venter_paa_identitet" and res["aabne_kort"]
    assert [e[0] for e in log].count("write-candidates.sql") == 1
    assert read(_frossen(tmp_path) / rc.INDEKS)["gate-A.json"]["registreret"] is True
    # genkørsel genbruger den frosne gate: hverken ny eksport eller ny registrering
    assert m.koer("apply", Runner(), Psql(IMPORT_ID, log=log), FastGate(gd))["status"] == "venter_paa_identitet"
    assert [e[0] for e in log].count("write-candidates.sql") == 1 and [e[0] for e in log].count(GATE_FIL) == 2   # tør + første apply


def test_koersel_2_genbruger_ikke_koersel_1s_frosne_filer(tmp_path):
    m = Miljoe(tmp_path)
    log1: list = []
    assert m.koer_alle(Runner(), Psql(IMPORT_ID, koersel=1, log=log1))["status"] == "venter_paa_tillaeg"
    k1 = {f.name: f.read_bytes() for f in _frossen(tmp_path).iterdir()}
    log2: list = []
    assert m.koer_alle(Runner(), Psql(IMPORT_ID, koersel=2, log=log2))["status"] == "venter_paa_tillaeg"
    navne = [e[0] for e in log2]
    assert GATE_FIL in navne and "udvaelg_godkendelse.sql" in navne          # eksport og udvælger er kørt igen i kørsel 2
    assert {f.name: f.read_bytes() for f in _frossen(tmp_path).iterdir()} == k1   # k1 er urørt
    k2 = _frossen(tmp_path, 2)
    assert read(k2 / "01-godkendelse.json")["koersel"] == 2 and (k2 / "01-godkendelse.json").read_bytes() != k1["01-godkendelse.json"]


def test_mapper_er_private(tmp_path):
    m = Miljoe(tmp_path)
    m.koer("apply", Runner(), Psql(IMPORT_ID))
    for sti in (tmp_path / "rygrad", _frossen(tmp_path), tmp_path / "rygrad" / "k1-proeve"):
        assert sti.stat().st_mode & 0o777 == 0o700, sti


def test_genkoersel_efter_skrevet_er_faerdig(tmp_path):
    m = Miljoe(tmp_path)
    p, r = Psql(IMPORT_ID, status="skrevet"), Runner()
    res = m.koer("apply", r, p)
    assert res["status"] == "faerdig" and res["trin"] == [] and rc.EXIT[res["status"]] == 0
    assert [k[0] for k in p.kald] == ["rygrad_tilstand.sql"] and r.kald == []


def test_fund10_genkoersel_efter_skrevet_stopper_foer_l1a(tmp_path, monkeypatch, capsys):
    """main kørte L1a før rygradens tilstandslæsning; på en skrevet import afviser serveren L1a's batch (IMPORT_STATUS_UGYLDIG)."""
    from test_run_import_chain import _basis_sha
    m = Miljoe(tmp_path)
    r, p = Runner(), Psql(IMPORT_ID, status="skrevet")
    kode = rc.main(["--kaede", str(m.kaede), "--fase1-sha256", _basis_sha(m.kaede), "--apply", "--rygrad", "--afgoerelser", str(m.afg),
                    "--afgoerelser-sha256", m.sha, "--s3-pakke-sha256", H("8"), *RYGRAD_FILFLAG(m)], runner=r, psql=p)
    ud = json.loads(capsys.readouterr().out)
    assert kode == 0 and ud == {"status": "faerdig", "trin": [], "allerede_skrevet": True}, ud
    assert r.kald == [] and [k[0] for k in p.kald] == [rc.MAAL_SQL, "rygrad_tilstand.sql"]


def test_nye1_relationspersona_manifestet_kraeves_foerst_ved_trinnet(tmp_path, monkeypatch, capsys):
    """Manifestet bygges af et udtræk, der først kan laves, når S5 har oprettet personerne: kæden skal kunne køre frem til trinnet."""
    from test_run_import_chain import _basis_sha
    m = Miljoe(tmp_path)
    monkeypatch.setattr(rc, "standard_gate", Gate())
    r = Runner()
    kode = rc.main(["--kaede", str(m.kaede), "--fase1-sha256", _basis_sha(m.kaede), "--dry-run", "--rygrad", "--afgoerelser", str(m.afg),
                    "--afgoerelser-sha256", m.sha, "--s3-pakke-sha256", H("8"), *RYGRAD_FILFLAG(m)[:4]], runner=r, psql=Psql(IMPORT_ID))
    ud = json.loads(capsys.readouterr().out)
    assert kode == rc.EXIT["stoppet"] and ud["stoppet_ved"] == "relationspersona", ud
    assert ud["fejl"].startswith("KAEDE_RELATIONSPERSONA_MANGLER")
    assert any(e[1].endswith("-s5") for e in r.kald if e[0] == "runner")


def test_fund2_inputfilens_par_maa_kun_vaere_foraeldre_par(tmp_path):
    """`par` står ikke i pakken og kontrolleres ikke mod den: en anden art ville gå uden om kortene."""
    m = Miljoe(tmp_path)
    fremmed = {"art": "identitet", "noegle": "rygrad:p-9#rel", "vaerdi": {"grundlag": "kort_samme"}, "person_id": 7}
    m.godkendelse_input = m.inp("g-par.json", {"disposition": [], "par": [fremmed], "navnepar": []})
    log: list = []
    res = m.koer("dry-run", Runner(log=log), Psql(IMPORT_ID, log=log))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_UGYLDIG"), res
    assert not any(e[0] == "runner" for e in log)


class TomGatePsql(Psql):
    """Eksporten svarer for leddene i `tomme` med det mærkede tomme svar (ingen uafgjorte personaer på leddet)."""

    def __init__(self, *a, tomme=(), **kw):
        super().__init__(*a, **kw)
        self.tomme = set(tomme)

    def __call__(self, fil, variabler):
        kode, ud, fejl = super().__call__(fil, variabler)
        if fil.name == GATE_FIL and variabler.get("led") in self.tomme:
            ud = json.dumps({"led": variabler["led"], "tom": True})
        return kode, ud, fejl


def test_fund9_eksporten_faar_leddet(tmp_path):
    m = Miljoe(tmp_path)
    p = Psql(IMPORT_ID)
    m.koer("dry-run", Runner(), p)
    assert [v.get("led") for n, v in p.kald if n == GATE_FIL] == ["A", "B"]


def test_fund9_tom_gatepopulation_giver_trin_tomt_uden_gatekald_og_registrering(tmp_path):
    m = Miljoe(tmp_path)
    gate = Gate()
    tor = m.koer("dry-run", Runner(), TomGatePsql(IMPORT_ID, tomme="AB"), gate)
    assert tor["status"] == "venter_paa_tillaeg", tor
    assert gate.kald == []
    assert [(r["navn"], r["status"]) for r in tor["trin"] if "led" in r] == [("klynge-a", "trin_tomt"), ("klynge-b", "trin_tomt")]
    # apply uden autorisation fryser gate A og stopper ved godkendelsen; næste kørsel eksporterer led A igen (aktualitetsprøven)
    assert m.koer("apply", Runner(), TomGatePsql(IMPORT_ID, tomme="AB"), gate)["status"] == "venter_paa_autorisation"
    m.autoriser(tor)
    log: list = []
    res = m.koer("apply", Runner(log=log), TomGatePsql(IMPORT_ID, tomme="AB", log=log), gate)
    assert res["status"] == "venter_paa_tillaeg" and gate.kald == [], res    # det tomme svar er stadig gatens udfald
    assert "write-candidates.sql" not in [e[0] for e in log]
    assert [e[1]["led"] for e in log if e[0] == GATE_FIL] == ["A", "B"]      # aktualitetsprøven (gate A er frosset) og gate B


def test_uden_statistik_skrives_intet(tmp_path, monkeypatch):
    """Kan statistikken ikke skrives (rollen ejer ikke tabellerne), stopper kæden før den første tunge læsning, og før noget er skrevet."""
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))

    class Uden(Psql):
        def __call__(self, fil, variabler):
            r = super().__call__(fil, variabler)
            return (3, "", "ERROR:  ANALYSE_RETTIGHED_MANGLER: rollen x") if fil.name == "rygrad_analyse.sql" else r

    psql, runner = Uden(IMPORT_ID), Runner()
    res = m.koer("apply", runner, psql)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == rc.RYGRAD_TRIN[0]["navn"], res
    assert "KAEDE_ANALYSE_FEJL" in res["fejl"] and "ANALYSE_RETTIGHED_MANGLER" in res["fejl"]
    assert GATE_FIL not in [k[0] for k in psql.kald] and "rygrad_daekning.sql" not in [k[0] for k in psql.kald]
    assert not runner.kald   # intet er prøvet eller skrevet


def test_laesende_sql_er_laese_kun():
    for fil in ("rygrad_tilstand.sql", "rygrad_daekning.sql", rc.MAALPERSON_KONTROL, rc.NAVNEPAR_KONTROL, rc.NAVNEPAR_TEKSTER, rc.ANVENDT_SQL, "boerneklausul_kontrol.sql"):
        assert "BEGIN READ ONLY;" in (HER / fil).read_text(encoding="utf-8"), fil


def RYGRAD_FILFLAG(m):
    return ["--godkendelse-input", str(m.godkendelse_input[0]), "--godkendelse-input-sha256", m.godkendelse_input[1],
            "--relationspersona-manifest", str(m.relationspersona[0]), "--relationspersona-manifest-sha256", m.relationspersona[1]]


def test_rygrad_dry_run_via_main_kraever_ikke_s3_og_bevarer_l1a(tmp_path, monkeypatch, capsys):
    from test_run_import_chain import _basis_sha
    m = Miljoe(tmp_path)
    monkeypatch.setattr(rc, "standard_gate", Gate())
    kode = rc.main(["--kaede", str(m.kaede), "--fase1-sha256", _basis_sha(m.kaede), "--dry-run", "--rygrad", "--afgoerelser", str(m.afg),
                    "--afgoerelser-sha256", m.sha, "--s3-pakke-sha256", H("8"), *RYGRAD_FILFLAG(m)], runner=Runner(), psql=Psql(IMPORT_ID))
    ud = json.loads(capsys.readouterr().out)
    assert kode == rc.EXIT["venter_paa_tillaeg"] and ud["status"] == "venter_paa_tillaeg", ud
    assert ud["l1a"]["trin"] and all(p["status"] for p in ud["l1a"]["trin"])     # L1a-rapporten bevares ved siden af rygradens


# --- review af 20e+20f: K1, V3, M1, M2, M4 ---------------------------------------------------------------------------------

def test_k1_registrerings_run_har_serverens_fem_noegler():
    # Serverens nøglesæt står i schema.sql (red_record_identity_candidates); driveren og gatens udsendelse skal holde det.
    sql = (HER.parents[3] / "schema.sql").read_text(encoding="utf-8")
    funktion = sql[sql.index("CREATE OR REPLACE FUNCTION red_record_identity_candidates"):]
    server = set(re.search(r"<> ARRAY\[([^\]]+)\]", funktion).group(1).replace("'", "").replace(" ", "").split(","))
    assert server == {"config", "generator_version", "input_sha256", "input_spec", "source_id"}
    assert rc.REGISTRERING_RUN_NOEGLER == server
    for led in ("A", "B"):
        assert set(registrering_run(led)) == server == set(gate_dict(led)["registrering_run"])
    # cli.ts' registreringRun bygger samme sæt (klynge.ts REGISTRERING_RUN_NOEGLER; vitest holder den mod funktionen)
    ts = (HER.parents[3] / "packages" / "identity-candidates" / "src" / "klynge.ts").read_text(encoding="utf-8")
    assert set(re.findall(r"'(\w+)'", re.search(r"REGISTRERING_RUN_NOEGLER = \[([^\]]+)\]", ts).group(1))) == server


@pytest.mark.parametrize("aendring", [lambda r: r.pop("config"), lambda r: r.pop("generator_version"), lambda r: r.update(ekstra=1),
                                       lambda r: r.update(input_sha256="x"), lambda r: r.update(generator_version=" ")])
def test_k1_driveren_afviser_en_registrering_uden_serverens_form(tmp_path, aendring):
    gd = gate_dict("A")
    aendring(gd["registrering_run"])
    log: list = []
    res = Miljoe(tmp_path).koer("apply", Runner(), Psql(IMPORT_ID, log=log), FastGate(gd))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "klynge-a" and res["fejl"].startswith("KAEDE_REGISTRERING_FEJL")
    assert "write-candidates.sql" not in [e[0] for e in log] and "slet rygrad/k1/gate-A.json" in res["fejl"]


def test_v3_godkendelsen_afvises_ved_aendret_pakke_og_kan_bygges_igen(tmp_path):
    m = Miljoe(tmp_path)
    runner = Runner()
    assert m.koer("apply", runner, Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"   # godkendelsen frosset, ikke anvendt
    foer = read(_frossen(tmp_path) / rc.INDEKS)["01-godkendelse.json"]["pakke_sha256"]
    _med_aendret_pakke(m)
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_PAKKE_AENDRET")
    assert "slet rygrad/k1/01-godkendelse.json" in res["fejl"]                                  # M1: vejen ud
    (_frossen(tmp_path) / "01-godkendelse.json").unlink()
    assert m.koer("apply", runner, Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"
    assert read(_frossen(tmp_path) / rc.INDEKS)["01-godkendelse.json"]["pakke_sha256"] != foer


def test_m2_godkendelsens_aabne_kort_nævnes_alle_med_input_sha256(tmp_path):
    graenser = [bim.doedsgrundlag(f"rygrad:r-{n}", [1950, 2001], False, 1906) for n in (1, 2)]
    base = Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql")
    doeds = [{"noegle": {"record_key": f"rygrad:r-{n}", "klasse": "person_from_persona"}, "grundlag": g, "tekster": ["opdigtet passage"]} for n, g in zip((1, 2), graenser)]
    slaegt = [{"record_key": "rygrad:r-9", "struktur_noegler": ["testslaegt-a", "testslaegt-b"]}]
    res = Miljoe(tmp_path).koer("dry-run", Runner(), Psql(IMPORT_ID, **{"udvaelg_godkendelse.sql": {**base, "doedsgrundlag": doeds, "slaegt": slaegt}}))
    assert res["status"] == "venter_paa_doedsgrundlag" and res["stoppet_ved"] == "godkendelse"
    assert [k["noegle"]["record_key"] for k in res["aabne_kort"]] == ["rygrad:r-1", "rygrad:r-2"]       # begge, ikke kun det første
    assert [k["input_sha256"] for k in res["aabne_kort"]] == [bim.doedskort_sha(g, ["opdigtet passage"]) for g in graenser]
    assert all(k["art"] == "doedsgrundlag" for k in res["aabne_kort"])
    # slægtskortet (næste art) står først åbent, når dødskortene er lukket
    afg = [Miljoe(tmp_path / "x").kort_afg(d["noegle"], bim.doedskort_sha(d["grundlag"], d["tekster"]), "afdoed") for d in doeds]
    m = Miljoe(tmp_path / "y", afg)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **{"udvaelg_godkendelse.sql": {**base, "doedsgrundlag": doeds, "slaegt": slaegt}}))
    assert res["status"] == "venter_paa_disposition"
    assert res["aabne_kort"] == [{"art": "disposition", "noegle": {"record_key": "rygrad:r-9", "klasse": "disposition"},
                                  "grund": "disposition: slaegt rygrad:r-9",
                                  "input_sha256": ap.input_sha256("kort", {"art": "slaegt", "record_key": "rygrad:r-9",
                                                                           "struktur_noegler": ["testslaegt-a", "testslaegt-b"]})}]


def test_m4_rygrad_med_stop_foer_s4_afvises_med_en_tydelig_parserfejl(tmp_path, capsys):
    # MINDRE 5: main afviser kombinationen med parser.error (exit 2) i stedet for den indirekte KAEDE_MODUS_UGYLDIG.
    from test_run_import_chain import _basis_sha
    m = Miljoe(tmp_path)
    with pytest.raises(SystemExit) as ud:
        rc.main(["--kaede", str(m.kaede), "--fase1-sha256", _basis_sha(m.kaede), "--apply", "--rygrad", "--stop-foer-s4",
                 "--afgoerelser", str(m.afg), "--afgoerelser-sha256", m.sha, "--s3-pakke-sha256", H("8"), *RYGRAD_FILFLAG(m)],
                runner=Runner(), psql=Psql(IMPORT_ID))
    assert ud.value.code == 2 and "--rygrad og --stop-foer-s4 udelukker hinanden" in capsys.readouterr().err


# --- review af a3eed07..e4895a7: V-a og MINDRE 1-3, 7 -----------------------------------------------------------------------

def _frosset_men_ikke_anvendt(m, tmp_path, fra, monkeypatch=None):
    """Dry-run for autorisationerne; `fra` (et trinnavn) får ingen, så apply fryser trinnet og stopper der."""
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))
    a = read(tmp_path / rc.RYGRAD_AUTORISATIONER)
    del a[fra]
    write(tmp_path / rc.RYGRAD_AUTORISATIONER, a)
    res = m.koer("apply", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == fra, res
    return res


def test_va_godkendelsens_input_sha_staar_i_indekset_og_i_provenance(tmp_path):
    m = Miljoe(tmp_path)
    (tmp_path / "s3.json").write_text("{}", encoding="utf-8")
    m.s3 = [tmp_path / "s3.json"]
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"
    forventet = {"godkendelse_input": m.godkendelse_input[1], "s3_filer": [hashlib.sha256(b"{}").hexdigest()]}
    assert read(_frossen(tmp_path) / rc.INDEKS)["01-godkendelse.json"]["input_sha256"] == forventet
    assert read(_frossen(tmp_path) / "01-godkendelse.json")["provenance"]["input_sha256"] == forventet
    assert "input_sha256" not in read(_frossen(tmp_path) / rc.INDEKS)["gate-A.json"]


def test_va_aendret_godkendelse_input_afvises_og_kan_bygges_igen(tmp_path):
    m = Miljoe(tmp_path)
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"
    foer = read(_frossen(tmp_path) / rc.INDEKS)["01-godkendelse.json"]["input_sha256"]
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"      # uændret: samme stop
    m.godkendelse_input = m.inp("g-ny.json", {"disposition": [], "par": [], "navnepar": []})
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"      # samme indhold, samme sha
    m.godkendelse_input = m.inp("g-ny2.json", {"par": [], "navnepar": [{"barn": "b-1", "foraelder": "a-1"}], "disposition": []})
    res = m.koer("apply", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_INPUT_AENDRET")
    assert "slet rygrad/k1/01-godkendelse.json" in res["fejl"]
    (_frossen(tmp_path) / "01-godkendelse.json").unlink()
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_navnepar"      # det nye par skal besvares før frysningen (målekørslen 23/12)
    m.pakke([_navnepar_afg(m, "b-1", "a-1")])
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"
    assert read(_frossen(tmp_path) / rc.INDEKS)["01-godkendelse.json"]["input_sha256"]["godkendelse_input"] != foer["godkendelse_input"]


def test_va_ekstra_s3_fil_og_manglende_inputfil_er_aendret_input(tmp_path):
    m = Miljoe(tmp_path)
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"
    (tmp_path / "s3.json").write_text("{}", encoding="utf-8")
    m.s3 = [tmp_path / "s3.json"]
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_INPUT_AENDRET")
    m.s3 = []
    m.godkendelse_input = (None, None)                     # filen kan ikke bekræftes: samme vej ud
    res = m.koer("apply", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_INPUT_AENDRET")
    assert "KAEDE_GODKENDELSE_INPUT_MANGLER" in res["fejl"]      # MINDRE 2: koden står i beskeden


def test_va_anvendt_godkendelse_tjekker_ikke_inputtet(tmp_path):
    # Er godkendelsen anvendt, er prøven already_applied: den frosne fil er sandheden, og nye inputfiler ændrer intet.
    m = Miljoe(tmp_path)
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))
    runner = Runner()
    assert m.koer("apply", runner, Psql(IMPORT_ID))["status"] == "venter_paa_tillaeg"
    m.godkendelse_input = m.inp("g-andet.json", {"par": [], "navnepar": [], "disposition": [
        {"dependency_class": "disposition", "noegle": {"art": "hovedpost", "noegle": "h-1"},
         "grundlag": {"art": "hovedpost", "noegle": "h-1", "valg": None, "grund": "ikke_oprettet"}}]})
    (tmp_path / "s3.json").write_text("{}", encoding="utf-8")
    m.s3 = [tmp_path / "s3.json"]
    assert m.koer("apply", runner, Psql(IMPORT_ID))["status"] == "venter_paa_tillaeg"


def test_va_aendret_relationspersona_manifest_afvises(tmp_path):
    m = Miljoe(tmp_path)
    _frosset_men_ikke_anvendt(m, tmp_path, "relationspersona")
    assert read(_frossen(tmp_path) / rc.INDEKS)["07-relationspersona.json"]["input_sha256"] == {"relationspersona": m.relationspersona[1]}
    m.relationspersona = m.fil("rp-ny.json", {**skelet_manifest(IMPORT_ID), "manifest_content_sha256": H("e")})
    res = m.koer("apply", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "relationspersona" and res["fejl"].startswith("KAEDE_INPUT_AENDRET")
    assert "slet rygrad/k1/07-relationspersona.json" in res["fejl"]


def test_mindre1_relationspersona_sti_uden_sha_er_ikke_pinnet(tmp_path):
    m = Miljoe(tmp_path)
    m.relationspersona = (m.relationspersona[0], None)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "relationspersona" and res["fejl"].startswith("KAEDE_RELATIONSPERSONA_UGYLDIG")


def test_mindre2_relationspersona_manifest_uden_operationer_er_trin_tomt(tmp_path):
    m = Miljoe(tmp_path)
    m.relationspersona = m.fil("rp-tom.json", skelet_manifest(IMPORT_ID, 0))
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "venter_paa_tillaeg", res
    assert {"navn": "relationspersona", "status": "trin_tomt"} in res["trin"]
    assert not any(p["navn"] == "relationspersona" and "manifest_sha256" in p for p in res["trin"])      # intet blev sendt til runneren


def test_mindre3_aabne_kort_vises_foer_en_manglende_inputfil(tmp_path):
    doeds = bim.doedsgrundlag("rygrad:r-1", [1950, 2001], False, 1906)
    base = Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql")
    over = {"udvaelg_godkendelse.sql": {**base, "doedsgrundlag": [
        {"noegle": {"record_key": "rygrad:r-1", "klasse": "person_from_persona"}, "grundlag": doeds, "tekster": ["opdigtet passage"]}]}}
    m = Miljoe(tmp_path)
    m.godkendelse_input = (None, None)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **over))
    assert res["status"] == "venter_paa_doedsgrundlag" and res["aabne_kort"][0]["noegle"]["record_key"] == "rygrad:r-1", res
    # uden åbne kort er filen stadig et krav (og S3-filen, når serveren har en batch)
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_MANGLER")


def test_mindre7_relationsprofilens_source_id_skal_vaere_importens(tmp_path, monkeypatch):
    rigtig = rc._rygrad_profil
    monkeypatch.setattr(rc, "_rygrad_profil", lambda basis: {**rigtig(basis), "source_id": 2})
    res = Miljoe(tmp_path).koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "relationspersona" and res["fejl"].startswith("KAEDE_PROFIL_AFVIGER")
    assert "source_id" in res["fejl"]


# --- Task 20h: navnepar og byggerens udfald i S8 -----------------------------------------------------------------------------

def _familie_svar(elementer):
    return {"udvaelg_familie.sql": {**Psql(IMPORT_ID).svar("udvaelg_familie.sql"), "elementer": elementer}}


def test_20h_navneparrene_fra_inputfilen_gives_kun_s8_som_psql_variabel(tmp_path, monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    _udtaget_navnepar(m, "g-np.json")   # et par uden udtagne poster stilles nu som kort før godkendelsen og når ikke hertil
    log: list = []
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID, log=log))["status"] == "faerdig"
    ved_fil = {n: v for n, v in log if n.endswith(".sql") and n.startswith("udvaelg_")}
    assert ved_fil["udvaelg_familie.sql"]["navnepar"] == '[{"barn":"h-1","foraelder":"a/1"}]'      # kanonisk, deterministisk
    assert not any("navnepar" in v for n, v in log if n not in ("udvaelg_familie.sql", rc.NAVNEPAR_KONTROL))
    navne = [n for n, _ in log]
    assert navne.index(rc.NAVNEPAR_KONTROL) < navne.index("udvaelg_familie.sql")      # MINDRE 6: kontrollen før udvælgeren
    assert dict(log)[rc.NAVNEPAR_KONTROL]["navnepar"] == ved_fil["udvaelg_familie.sql"]["navnepar"]
    assert rc.NAVNEPAR_KONTROL not in [n for n, _ in _kald_uden_navnepar(tmp_path / "u")]     # ingen navnepar, ingen kontrol


def _kald_uden_navnepar(tmp_path):
    log: list = []
    assert Miljoe(tmp_path).koer("dry-run", Runner(), Psql(IMPORT_ID, log=log))["status"] == "faerdig"
    return log


def test_mindre6_navnepar_med_ukendt_record_stopper_foer_udvaelgeren(tmp_path, monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    _udtaget_navnepar(m, "g-np.json", foraelder="b/findes-ikke")
    log: list = []
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, log=log, **{rc.NAVNEPAR_KONTROL: {"ukendte": ["b/findes-ikke"]}}))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "s8-familie", res
    assert res["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_NAVNEPAR_UKENDT") and "b/findes-ikke" in res["fejl"]
    assert "udvaelg_familie.sql" not in [n for n, _ in log]
    # en kontrol med forkert form er en udvælgerfejl, ikke en stille accept
    n = Miljoe(tmp_path / "x")
    _udtaget_navnepar(n, "g-np.json")
    res = n.koer("dry-run", Runner(), Psql(IMPORT_ID, **{rc.NAVNEPAR_KONTROL: {"andet": []}}))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_UDVAELG_FEJL")


def test_20h_inputfilen_kraever_navnepar_som_eksplicit_liste(tmp_path):
    m = Miljoe(tmp_path)
    for navn, indhold in (("to.json", {"disposition": [], "par": []}),
                          ("form.json", {"disposition": [], "par": [], "navnepar": [{"barn": "b"}]}),
                          ("tom.json", {"disposition": [], "par": [], "navnepar": [{"barn": "", "foraelder": "a"}]})):
        m.godkendelse_input = m.inp(navn, indhold)
        assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_UGYLDIG"), navn


def test_20h_barn_med_kun_et_navnepar_giver_kortet_navnepar_i_stedet_for_at_blive_udeladt(tmp_path, monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    monkeypatch.setitem(bim.PAYLOAD_BYGGERE, "family_create", REEL_FAMILIE_BYGGER)
    navnepar_barn = _barn("rygrad:n-1/1", "rygrad:n-1", par=False, klausuler=[], kun_navnepar=True)
    res = Miljoe(tmp_path).koer("dry-run", Runner(), Psql(IMPORT_ID, **_familie_svar([_familie_element(born=[navnepar_barn])])))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "s8-familie"
    assert res["fejl"].startswith("MANIFEST_ELEMENT_KORT") and "'navnepar'" in res["fejl"]
    # uden navneparret (som før 20h) blev barnet udeladt og familien skrevet uden det: der var intet kort
    res = Miljoe(tmp_path / "uden").koer("dry-run", Runner(), Psql(IMPORT_ID, **_familie_svar([_familie_element(born=[_barn()])])))
    assert res["status"] == "faerdig", res


def _navnepar_miljoe(tmp_path, *afg_par, par=(("b/1", "a/1"), ("b/2", "a/1"))):
    m = Miljoe(tmp_path)
    m.pakke([_navnepar_afg(m, b, f) for b, f in afg_par])
    m.godkendelse_input = m.inp("g-np.json", {"disposition": [], "par": [], "navnepar": [{"barn": b, "foraelder": f} for b, f in par]})
    return m


def test_navnepar_stilles_som_kort_foer_hovedgodkendelsen_fryses(tmp_path):
    """Målekørslen 23/12: to børn med kun et navnepar stoppede S8 (MANIFEST_ELEMENT_KORT), efter at godkendelsen var anvendt, og intet svar kunne lukke
    det. Nu afgør redaktøren det, mens godkendelsen kan bygges om."""
    m, runner = _navnepar_miljoe(tmp_path, ("b/2", "a/1")), Runner()
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    assert res["status"] == "venter_paa_navnepar" and res["stoppet_ved"] == "godkendelse" and rc.EXIT[res["status"]] == 13, res
    fil = "rygrad/k1-proeve/navnepar-kort.json"
    assert res["aabne_kort"] == [{"art": "navnepar", "noegle": {"record_key": "b/1:a/1", "praedikat": "navnepar", "klasse": "disposition"},
                                  "input_sha256": _navnepar_sha("b/1", "a/1"), "valg": ["uden_foraelder_i_importen"], "fil": fil}]
    assert "opdigtet tekst" not in json.dumps(res) and runner.kald == [] and not (_frossen(tmp_path) / "01-godkendelse.json").exists()
    kort = read(tmp_path / fil)
    assert (tmp_path / fil).stat().st_mode & 0o777 == 0o600 and len(kort) == 1
    assert kort[0]["barn"] == {"record_key": "b/1", "tekster": ["opdigtet tekst om b/1"]} and kort[0]["foraelder"]["record_key"] == "a/1"
    # et svar på en ældre tekst eller med et andet valg lukker ikke kortet
    for ugyldig in (_navnepar_afg(m, "b/1", "a/1", sha=_navnepar_sha("b/1", "a/1", "ældre tekst om {}")), _navnepar_afg(m, "b/1", "a/1", valg="ja")):
        m.pakke([_navnepar_afg(m, "b/2", "a/1"), ugyldig])
        assert m.koer("apply", runner, Psql(IMPORT_ID))["status"] == "venter_paa_navnepar"


def test_besvarede_navnepar_naar_ikke_s8_og_staar_som_opgaver(tmp_path, med_tillaeg):
    m, runner, log = _navnepar_miljoe(tmp_path, ("b/1", "a/1"), ("b/2", "a/1")), Runner(), []
    res = m.koer_alle(runner, Psql(IMPORT_ID, log=log))
    opgaver = [{"art": "foraelder_mangler", "barn": b, "foraelder": "a/1"} for b in ("b/1", "b/2")]
    assert res["status"] == "faerdig" and res["opgaver"] == opgaver, res
    assert {v["navnepar"] for n, v in log if n == "udvaelg_familie.sql"} == {"[]"}
    # også når importen er skrevet, og kæden ikke kører noget
    igen = m.koer("apply", runner, Psql(IMPORT_ID, status="skrevet"))
    assert igen["allerede_skrevet"] is True and igen["opgaver"] == opgaver
    # og et svar, der fjernes, efter at godkendelsen er frosset, bliver ikke overset
    m.pakke([_navnepar_afg(m, "b/1", "a/1")])
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    assert res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_GODKENDELSE_AENDRET") and "b/2:a/1" in res["fejl"], res


def test_navnepar_svar_uden_modpart_og_udtaget_par(tmp_path):
    m = _navnepar_miljoe(tmp_path, ("b/9", "a/1"), par=())
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_SVAR_UKENDT_NOEGLE") and "b/9:a/1" in res["fejl"], res
    # er barnet taget ud, stilles kortet ikke, og et svar vises som ubrugt
    m = Miljoe(tmp_path / "ude")
    _udtaget_navnepar(m, "g-np.json")
    m.pakke([_disp_afg(m, "h-1", "ikke_oprettet"), _navnepar_afg(m, "h-1", "a/1")])
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    post = next(p for p in res["trin"] if p["navn"] == "godkendelse")
    assert [(u["art"], u["noegle"]["record_key"]) for u in post["ubrugte_svar"]] == [("navnepar", "h-1:a/1")] and "opgaver" not in res, res


def test_navnepar_kortet_stilles_ogsaa_for_en_post_disponeret_prod_person(tmp_path):
    """En `prod_person`-post kan være bundet af kort_samme; S8 ville så stoppe på navneparret. Kun `ikke_oprettet` tager den ud."""
    m = Miljoe(tmp_path)
    r = rc._Rygrad.__new__(rc._Rygrad)
    r.pakke_a, r.ubrugte, r.psql, r.import_id, r.actor, r.proeve, r.basis = {"afgoerelser": []}, {}, Psql(IMPORT_ID), IMPORT_ID, "x", m.mappe / "proeve", m.mappe
    par = [{"barn": "h-1", "foraelder": "a/1"}]
    assert r.tjek_navnepar(par, [{"art": "hovedpost", "noegle": "h-1", "vaerdi": {"grund": "ikke_oprettet"}}]) == []
    with pytest.raises(rc._Venter) as v:
        r.tjek_navnepar(par, [{"art": "hovedpost", "noegle": "h-1", "vaerdi": {"grund": "prod_person"}}])
    assert v.value.status == "venter_paa_navnepar"


def test_navnepar_uden_bogens_tekst_stopper_og_ny_tekst_forælder_det_frosne(tmp_path):
    m = _navnepar_miljoe(tmp_path, ("b/1", "a/1"), par=(("b/1", "a/1"),))
    for tekster in ({"b/1": ["opdigtet"]}, {"b/1": ["opdigtet"], "a/1": [" "]}):
        res = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **{rc.NAVNEPAR_TEKSTER: {"tekster": tekster}}))
        assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_NAVNEPAR_TEKST_MANGLER") and "opdigtet" not in res["fejl"], res
    runner = Runner()
    m.autoriser(m.koer("apply", runner, Psql(IMPORT_ID)))
    res = m.koer("apply", runner, Psql(IMPORT_ID, **{rc.NAVNEPAR_TEKSTER: {"tekster": {"b/1": ["rettet"], "a/1": ["opdigtet tekst om a/1"]}}}))
    assert res["fejl"].startswith("KAEDE_GODKENDELSE_GRUNDLAG_AENDRET") and runner.anvendte() == [], res


def test_20h_familie_element_og_accept_foelger_family_create_byggerens_udfald(monkeypatch):
    monkeypatch.setitem(bim.PAYLOAD_BYGGERE, "family_create", REEL_FAMILIE_BYGGER)
    r = rc._Rygrad.__new__(rc._Rygrad)
    r.kp, r.sprunget = {"source_id": -990061}, {}

    def familie(rk, born):
        g = {"record_key": rk, "ordinal": 1}
        return [_familie_element(record_key=rk, foraelder_persona_key="rygrad:" + rk, born=born),
                {"dependency_class": "interpretation_accept", "noegle": {"interpretation_key": "k-" + rk},
                 "grundlag": {"regel": "familie-accept-v1", "family_ref": bim.family_create_element_id(rk, 1)}},
                {"dependency_class": "family_marriage", "noegle": g, "grundlag": {**g, "familie_element": rk == "rygrad:ikke/1"}}]
    ok, navn = familie("rygrad:ok/1", [_barn()]), familie("rygrad:ikke/1", [_barn(par=False, klausuler=[], kun_navnepar=True)])
    ud = r.familie_efter_udfald([*ok, *navn])
    marriage = {e["grundlag"]["record_key"]: e["grundlag"]["familie_element"] for e in ud if e["dependency_class"] == "family_marriage"}
    assert marriage == {"rygrad:ok/1": True, "rygrad:ikke/1": False}          # SQL sagde det modsatte; byggeren afgør
    assert [e["noegle"]["interpretation_key"] for e in ud if e["dependency_class"] == "interpretation_accept"] == ["k-rygrad:ok/1"]
    assert r.sprunget == {"s8-familie": {"interpretation_accept": {"familien_skrives_ikke": 1}}}   # den udeladte accept tælles
    # en familie, hvis family_create ikke findes (eller byggeren giver None), har heller ingen accept eller familie_element
    kun_rest = r.familie_efter_udfald(familie("rygrad:ok/1", [_barn()])[1:])
    assert [e["dependency_class"] for e in kun_rest] == ["family_marriage"] and kun_rest[0]["grundlag"]["familie_element"] is False


# --- review af 72b1247..3af64e5: V1 og MINDRE 1-3 ------------------------------------------------------------------------------

def _hoved_element(rk):
    return {"dependency_class": "disposition", "noegle": {"art": "hovedpost", "noegle": rk},
            "grundlag": {"art": "hovedpost", "noegle": rk, "valg": None, "grund": "ikke_oprettet"}}


def test_v1_inputfil_skrevet_til_en_ældre_pakke_er_foraeldet(tmp_path):
    # Filen er skrevet af værktøjet, da pakken sagde ikke_oprettet; redaktøren har siden ændret valget (ny pakke, ny sha).
    m = Miljoe(tmp_path, [_disp_afg(Miljoe(tmp_path / "x"), "h-1", "prod_person")])
    m.godkendelse_input = m.inp("g-gammel.json", {"disposition": [_hoved_element("h-1")], "par": [], "navnepar": []})
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_FORAELDET"), res
    # en fil uden den disposition, pakken har, er lige så forældet
    m.godkendelse_input = m.inp("g-uden.json", {"disposition": [], "par": [], "navnepar": []})
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_FORAELDET")
    # filen, værktøjet skriver af den nuværende pakke, accepteres
    afledt = rc.dispositioner_fra_afgoerelser(read(m.afg), KP, None)
    m.godkendelse_input = m.inp("g-ny.json", {"disposition": afledt, "par": [], "navnepar": []})
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_tillaeg"


def _kør_til_s8_frisk_med(m, monkeypatch):
    """Anvend alle trin til og med godkendelsen og de følgende; returnér efter at s8-families frosne fil og indeksrække er fjernet."""
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    runner = Runner()
    assert m.koer_alle(runner, Psql(IMPORT_ID))["status"] == "faerdig"
    nr = next(i for i, t in enumerate(rc.RYGRAD_TRIN) if t["navn"] == "s8-familie")
    fil = f"{nr:02d}-s8-familie.json"
    (_frossen(m.mappe) / fil).unlink()
    indeks = read(_frossen(m.mappe) / rc.INDEKS)
    del indeks[fil]
    write(_frossen(m.mappe) / rc.INDEKS, indeks)
    return runner


def test_mindre1_frisk_s8_kraever_samme_inputfil_som_godkendelsen(tmp_path, monkeypatch):
    m = Miljoe(tmp_path)
    runner = _kør_til_s8_frisk_med(m, monkeypatch)
    m.godkendelse_input = m.inp("g-andre-navnepar.json", {"disposition": [], "par": [], "navnepar": [{"barn": "b-1", "foraelder": "a-1"}]})
    res = m.koer("apply", runner, Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "s8-familie" and res["fejl"].startswith("KAEDE_INPUT_AENDRET"), res
    assert "godkendelse" in res["fejl"]
    # den oprindelige fil bygger s8 igen
    m.godkendelse_input = m.inp("g-som-foer.json", {"disposition": [], "par": [], "navnepar": []})
    assert m.koer("apply", runner, Psql(IMPORT_ID))["status"] in ("venter_paa_autorisation", "faerdig")


def test_mindre2_frosset_godkendelse_uden_input_sha_i_indekset_kan_ikke_bekraeftes(tmp_path):
    m = Miljoe(tmp_path)
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"
    indeks = read(_frossen(tmp_path) / rc.INDEKS)
    del indeks["01-godkendelse.json"]["input_sha256"]
    write(_frossen(tmp_path) / rc.INDEKS, indeks)
    res = m.koer("apply", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_INPUT_AENDRET"), res
    assert "input_sha256" in res["fejl"] and "slet rygrad/k1/01-godkendelse.json" in res["fejl"]


def test_mindre2_indekset_bruger_manifestets_provenance_ikke_en_ny_laesning(tmp_path, monkeypatch):
    kald = []
    ægte = rc._Rygrad.input_shas

    def uens(self, trin):
        ud = ægte(self, trin)
        if trin["navn"] == "godkendelse":
            kald.append(1)
            if len(kald) > 1:   # en senere læsning (S3-filerne er ikke pinnet) ville give noget andet
                return {**ud, "godkendelse_input": H("0")}
        return ud
    monkeypatch.setattr(rc._Rygrad, "input_shas", uens)
    m = Miljoe(tmp_path)
    assert m.koer("apply", Runner(), Psql(IMPORT_ID))["status"] == "venter_paa_autorisation"
    raekke = read(_frossen(tmp_path) / rc.INDEKS)["01-godkendelse.json"]["input_sha256"]
    assert raekke == read(_frossen(tmp_path) / "01-godkendelse.json")["provenance"]["input_sha256"]
    assert raekke["godkendelse_input"] == m.godkendelse_input[1]


def test_gate_version_i_klynge_ts_begynder_med_import_gate():
    """Kontrakt: serveren sorterer gatekørsler fra på præfikset `import-gate-` (generator_version = GATE_VERSION); konstanten må ikke miste det."""
    kilde = (HER.parents[3] / "packages" / "identity-candidates" / "src" / "klynge.ts").read_text(encoding="utf-8")
    m = re.search(r"export const GATE_VERSION = '([^']+)';", kilde)
    assert m is not None and m.group(1).startswith("import-gate-")
    assert KP["gate"]["gate_version"].startswith("import-gate-")      # profilens version er den, gaten udsender


# --- Codex-review af #786 (NO-GO ved 322f30e0) ---------------------------------------------------------------------------

def _kort_gate(*prod):
    """Gate A med én persona på et identitetskort (prod-kandidaterne `prod` = person_id'er) og kortets nøgle og input-sha."""
    gd = gate_dict("A", ("rygrad:p-1",), "kort", [(p, 0.6) for p in prod])
    return gd, kg.persona_noegle("rygrad:p-1"), kg.persona_input_sha256(gd, gd["klynger"][0])


def test_et_forslag_uden_godkendelse_stopper_kaeden_uden_for_en_lokal_kopi(tmp_path, monkeypatch):
    # En prøvepakke (kort_ark.py --proeve-uden-godkendelse) må aldrig nå prod, heller ikke som dry-run. Begrundelsen siger intet; feltet afgør det.
    gd, noegle, sha = _kort_gate(101, 202)
    m = Miljoe(tmp_path)
    p, r = Psql(IMPORT_ID), Runner()
    for kw, kode in (({"forseglet": False}, "KAEDE_SVARKILDE_MANGLER"), ({"proeve": True}, "KAEDE_FORSLAG_IKKE_GODKENDT")):
        m.pakke([m.kort_afg(noegle, sha, "kort_samme:202")], **kw)
        for modus in ("dry-run", "apply"):
            with pytest.raises(rc.KaedeFejl) as e:
                m.koer(modus, r, p, FastGate(gd))
            assert e.value.kode == kode and p.kald == [] and r.kald == []

    def ikke_lokal():
        raise rc.KaedeFejl(rc.lk.KODE, "serveren er ikke lokal")
    monkeypatch.setattr(rc, "lokal_kopi_kald", ikke_lokal)   # flaget mod en fremmed server: vagten på forbindelsen stopper, før pakken læses
    with pytest.raises(rc.KaedeFejl, match=rc.lk.KODE):
        m.koer("apply", r, p, FastGate(gd), lokal_kopi=True)
    assert p.kald == [] and r.kald == []
    monkeypatch.setattr(rc, "lokal_kopi_kald", lambda: (Psql(IMPORT_ID), Runner()))
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID), FastGate(gd), lokal_kopi=True)["status"] in ("faerdig", "venter_paa_tillaeg")


def test_codex2_kortafgoerelse_under_en_anden_profil_stopper_kaeden(tmp_path):
    # Fund 2: et kort_samme med rigtig nøgle og sha, men under relationsprofilen, lukkede kortet (pakken kræver kun, at profilen er listet).
    gd, noegle, sha = _kort_gate(101, 202)
    m = Miljoe(tmp_path)
    m.pakke([{**m.kort_afg(noegle, sha, "kort_samme:202"), "profile_id": RELATION_PROFIL["profile_id"]}])
    p = Psql(IMPORT_ID)
    with pytest.raises(rc.KaedeFejl) as e:
        m.koer("dry-run", Runner(), p, FastGate(gd))
    assert e.value.kode == "KAEDE_KORT_PROFIL_AFVIGER" and p.kald == []      # før noget kald til databasen
    # Samme afgørelse under rygradsprofilen lukker kortet.
    m.pakke([m.kort_afg(noegle, sha, "kort_samme:202")], "rygrad.json")
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID), FastGate(gd))["status"] in ("faerdig", "venter_paa_tillaeg")


def test_kort_samme_til_en_person_der_ikke_er_afdoed_stopper_foer_godkendelsen(tmp_path):
    """Serveren binder kun til en registreret afdød; godkendelsen kan ikke ændres bagefter, så svaret afvises, før den fryses."""
    gd, noegle, sha = _kort_gate(101, 202)
    m = Miljoe(tmp_path)
    m.pakke([m.kort_afg(noegle, sha, "kort_samme:202")])
    psql = Psql(IMPORT_ID, **{rc.MAALPERSON_KONTROL: {"ikke_afdoede": [202], "skjulte": []}})
    res = m.koer("apply", Runner(), psql, FastGate(gd))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse", res
    assert "KAEDE_MAALPERSON_IKKE_AFDOED" in res["fejl"] and "202" in res["fejl"]
    assert [v["personer"] for f, v in psql.kald if f == rc.MAALPERSON_KONTROL] == ["[202]"]
    assert not list((tmp_path / "rygrad" / "k1").glob("*-godkendelse.json"))


def test_codex1_aendret_identitetsvalg_efter_frosset_godkendelse_stopper(tmp_path):
    # Fund 1: godkendelsen er anvendt med kort_samme:101; redaktøren retter valget til 202 (ny pakke). Identitetsudvælgeren læser databasens
    # disposition (101), så et frisk identitetsmanifest ville bære den nye pakkes sha og binde til 101. Kæden stopper ved godkendelsen.
    gd, noegle, sha = _kort_gate(101, 202)
    m = Miljoe(tmp_path)
    m.pakke([m.kort_afg(noegle, sha, "kort_samme:101")])
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID), FastGate(gd)))
    a = read(tmp_path / rc.RYGRAD_AUTORISATIONER)
    del a["identitetsregel"]
    write(tmp_path / rc.RYGRAD_AUTORISATIONER, a)
    runner = Runner()
    res = m.koer("apply", runner, Psql(IMPORT_ID), FastGate(gd))
    assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == "identitetsregel", res
    godk = read(_frossen(tmp_path) / "01-godkendelse.json")["operations"][0]["dispositioner"]
    assert [d.get("person_id") for d in godk if d["art"] == "identitet"] == [101]
    m.pakke([m.kort_afg(noegle, sha, "kort_samme:202")], "rettet.json")
    for _ in range(2):   # også efter, at det frosne identitetsmanifest er slettet (vejen ud for KAEDE_PAKKE_AENDRET)
        res = m.koer("apply", runner, Psql(IMPORT_ID), FastGate(gd))
        assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse", res
        assert res["fejl"].startswith("KAEDE_IDENTITET_AENDRET") and "rygrad:p-1" in res["fejl"]
        (_frossen(tmp_path) / "04-identitetsregel.json").unlink(missing_ok=True)
    # Nye kortafgørelser må stadig komme til (her et kønskort); de allerede anvendte valg er uændrede.
    koen = m.kort_afg({"persona_key": "rygrad:p-1", "klasse": "koen_rule"}, H("7"), "lad_staa_tom")
    m.pakke([m.kort_afg(noegle, sha, "kort_samme:101"), koen], "tilfoejet.json")
    res = m.koer("apply", runner, Psql(IMPORT_ID), FastGate(gd))
    assert res["stoppet_ved"] != "godkendelse" and res["status"] == "venter_paa_autorisation", res


def test_codex4_kandidatdrift_efter_frosset_gate_stopper_foer_hovedgodkendelsen(tmp_path):
    # Fund 4: første --apply finder ingen kandidater og fryser gate A (registreret: true); godkendelsen venter på autorisation. Inden
    # genkørslen er en prod-person oprettet, som nu ville være kandidat: den frosne gate må ikke godkende ny_person uden at blive kontrolleret.
    m = Miljoe(tmp_path)
    res = m.koer("apply", Runner(), Psql(IMPORT_ID), Gate())
    assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == "godkendelse", res
    assert read(_frossen(tmp_path) / rc.INDEKS)["gate-A.json"]["registreret"] is True    # frosset og registreret
    write(tmp_path / rc.RYGRAD_AUTORISATIONER, {"godkendelse": {"manifest_sha256": res["trin"][-1]["manifest_sha256"],
                                                                "authorization": {"id": str(uuid.uuid4())}}})
    gd, _, _ = _kort_gate(303)
    runner, log = Runner(), []
    res = m.koer("apply", runner, Psql(IMPORT_ID, log=log), FastGate(gd))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse", res
    assert res["fejl"].startswith("KAEDE_KANDIDATGRUNDLAG_AENDRET") and "slet rygrad/k1/gate-A.json" in res["fejl"]
    assert "01-godkendelse" not in runner.anvendte() and GATE_FIL in [e[0] for e in log]
    # Uændret kandidatgrundlag: godkendelsen anvendes.
    runner = Runner()
    res = m.koer("apply", runner, Psql(IMPORT_ID), Gate())
    assert runner.anvendte() == ["01-godkendelse"] and res["stoppet_ved"] == "accept", res


def test_codex4_tom_kandidatliste_kontrolleres_ogsaa(tmp_path):
    # Også en gate uden registrering (ingen kandidater, registreret: true fra start) kontrolleres før hovedgodkendelsen.
    m = Miljoe(tmp_path)
    uden = {**gate_dict("A"), "registrering": []}
    res = m.koer("apply", Runner(), Psql(IMPORT_ID), FastGate(uden))
    assert res["stoppet_ved"] == "godkendelse" and read(_frossen(tmp_path) / rc.INDEKS)["gate-A.json"]["registreret"] is True
    write(tmp_path / rc.RYGRAD_AUTORISATIONER, {"godkendelse": {"manifest_sha256": res["trin"][-1]["manifest_sha256"],
                                                                "authorization": {"id": str(uuid.uuid4())}}})
    gd, _, _ = _kort_gate(303)
    res = m.koer("apply", Runner(), Psql(IMPORT_ID), FastGate(gd))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KANDIDATGRUNDLAG_AENDRET"), res


def test_codex3_koersel_aendret_foer_apply_stopper_uden_at_forbruge_autorisationen(tmp_path):
    # Fund 3: driveren læser kørselsnummeret ved start. Fortrydes og genåbnes importen, inden en kørsel 1-autorisation forbruges, ville
    # serveren binde batchen til kørsel 2. Tilstanden læses igen lige før hvert --apply.
    m = Miljoe(tmp_path)
    m.autoriser(m.koer("dry-run", Runner(), Psql(IMPORT_ID)))
    svar = iter([1])
    p = Psql(IMPORT_ID, **{"rygrad_tilstand.sql": lambda: {"import_id": IMPORT_ID, "koersel": next(svar, 2), "status": "forberedt", "maal": MAAL}})
    runner = Runner()
    res = m.koer("apply", runner, p)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse", res
    assert res["fejl"].startswith("KAEDE_KOERSEL_AENDRET") and runner.anvendte() == []
    # Fortrudt (status) mellem prøve og apply stopper også.
    status = iter(["forberedt"])
    p = Psql(IMPORT_ID, **{"rygrad_tilstand.sql": lambda: {"import_id": IMPORT_ID, "koersel": 1, "status": next(status, "fortrudt"), "maal": MAAL}})
    res = m.koer("apply", runner, p)
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_KOERSEL_AENDRET") and runner.anvendte() == []


def test_codex5_inputfilen_er_bundet_til_importen_og_krydstjekkets_afgoerelsesfil(tmp_path):
    # Fund 5: en inputfil skrevet ud fra en ældre krydstjek-afgørelsesfil (fx før et par fik par_forkert) blev accepteret, så længe dens
    # dispositioner passede til L1b-pakken. Filen bærer nu sit grundlag, og kæden kræver importens id og den bundne krydstjekfil.
    m = Miljoe(tmp_path)
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["stoppet_ved"] != "godkendelse"
    (m.kaede.parent / rc.KRYDSTJEK_BUNDET).unlink()
    rc._bind_krydstjek(m.kaede.parent, H("5"))                        # porten før S4 brugte en anden afgørelsesfil end filens
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse", res
    assert res["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_GRUNDLAG_AFVIGER")
    m.godkendelse_input = m.inp("g-rigtig-krydstjek.json", {"disposition": [], "par": [], "navnepar": []}, krydstjek=H("5"))
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["stoppet_ved"] != "godkendelse"
    # en anden imports fil
    m.godkendelse_input = m.fil("g-fremmed.json", {"disposition": [], "par": [], "navnepar": [],
                                                   "grundlag": {"import_id": str(uuid.UUID(int=7)), "krydstjek_afgoerelser_sha256": H("5")}})
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_GRUNDLAG_AFVIGER")
    # en fil uden grundlag (den gamle form) har ukendt grundlag
    m.godkendelse_input = m.fil("g-uden-grundlag.json", {"disposition": [], "par": [], "navnepar": []})
    assert m.koer("dry-run", Runner(), Psql(IMPORT_ID))["fejl"].startswith("KAEDE_GODKENDELSE_INPUT_UGYLDIG")


# --- hovedgodkendelsens grundlag (Codex' slutreview af #786, fund 2, 3 og 5) -------------------------------------------------

def _doed_post(tekst="hemmelig passage", aar=(1950,)):
    return {"noegle": {"record_key": "rygrad:r-1", "klasse": "person_from_persona"}, "tekster": [tekst],
            "grundlag": bim.doedsgrundlag("rygrad:p-1", list(aar), False, KP["doedsgraense"])}


class Grundlag:
    """Hovedgodkendelsen med ét dødskort (besvaret `afdoed`) og ét slægtskort; `post`, `slaegt` og pakken kan ændres mellem kørslerne."""

    def __init__(self, tmp_path):
        self.m, self.runner, self.post, self.slaegt, self.over = Miljoe(tmp_path), Runner(), _doed_post(), ["test-a", "test-b"], {}
        self.gate = FastGate(gate_dict("A", ("rygrad:p-1",)))
        self.svar("afdoed")

    def psql(self):
        base = Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql")
        return Psql(IMPORT_ID, **{"udvaelg_godkendelse.sql": {**base, "doedsgrundlag": [self.post], "slaegt": [
            {"record_key": "rygrad:r-1", "struktur_noegler": self.slaegt}], **self.over}})

    def svar(self, doed, slaegt="test-a", *mere, post=None):
        d = post or self.post
        s = {"art": "slaegt", "record_key": "rygrad:r-1", "struktur_noegler": self.slaegt}
        self.m.pakke([self.m.kort_afg(d["noegle"], bim.doedskort_sha(d["grundlag"], d["tekster"]), doed),
                      *([self.m.kort_afg({"record_key": "rygrad:r-1", "klasse": "disposition"}, ap.input_sha256("kort", s), slaegt)] if slaegt else []), *mere])

    def koer(self, autoriser=False):
        res = self.m.koer("apply", self.runner, self.psql(), self.gate)
        if autoriser:
            assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == "godkendelse", res
            write(self.m.mappe / rc.RYGRAD_AUTORISATIONER, {"godkendelse": {"manifest_sha256": res["trin"][-1]["manifest_sha256"],
                                                                            "authorization": {"id": str(uuid.uuid4())}}})
            return self.koer()
        return res


def test_hovedpostens_doedskort_viser_bogens_tekst_kun_i_en_privat_fil(tmp_path):
    g = Grundlag(tmp_path)
    g.m.pakke([])
    res = g.koer()
    assert res["status"] == "venter_paa_doedsgrundlag" and "emmelig" not in json.dumps(res, ensure_ascii=False), res
    kort, = res["aabne_kort"]
    fil = tmp_path / kort["fil"]
    assert fil.stat().st_mode & 0o777 == 0o600
    assert read(fil) == [{"noegle": kort["noegle"], "input_sha256": kort["input_sha256"], "valg": ["afdoed", "nej"], "tekster": ["hemmelig passage"]}]
    g.post = _doed_post(" ")
    res = g.koer()
    assert res["status"] == "stoppet" and res["fejl"].startswith("MANIFEST_KLAUSULTEKST_MANGLER"), res


@pytest.mark.parametrize("ret", [lambda g: g.svar("nej"), lambda g: g.svar("afdoed", "test-b"), lambda g: g.m.pakke([]),
                                 lambda g: g.svar("afdoed", "test-a", _disp_afg(g.m, "rygrad:r-7", "ikke_oprettet"))],
                         ids=["doedskort", "slaegtskort", "svar_fjernet", "ny_disposition"])
def test_fund2_ethvert_aendret_svar_efter_hovedgodkendelsen_stopper_foer_s5(tmp_path, ret):
    g = Grundlag(tmp_path)
    assert g.koer(autoriser=True)["stoppet_ved"] == "accept" and g.runner.anvendte() == ["01-godkendelse"]
    assert (_frossen(tmp_path) / rc.GODKENDELSE_GRUNDLAG).stat().st_mode & 0o777 == 0o600
    ret(g)
    res = g.koer()
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse", res
    assert res["fejl"].startswith("KAEDE_GODKENDELSE_AENDRET") and "emmelig" not in res["fejl"]
    g.svar("afdoed")
    assert g.koer()["stoppet_ved"] == "accept"
    res = g.m.koer("apply", g.runner, g.psql(), g.gate, s3_pakke_sha=H("7"))
    assert res["fejl"].startswith("KAEDE_GODKENDELSE_AENDRET") and "S3-pakke" in res["fejl"]


def test_fund2_anvendt_godkendelse_foelger_ikke_databasen_men_forældreparrene_i_filen(tmp_path):
    g = Grundlag(tmp_path)
    g.koer(autoriser=True)
    g.post, g.slaegt = _doed_post("en senere passage"), ["test-b"]      # S5 ændrer databasens grundlag: det frosne gælder
    assert g.koer()["stoppet_ved"] == "accept"
    par = {"art": "foraeldre_par", "noegle": "rygrad:b-1:rygrad:f-1", "vaerdi": {
        "klausuler": [{}], "input_sha256": H("e"), "konfidens": "sikker", "kuld": None}}
    g.m.godkendelse_input = g.m.inp("gi-par.json", {"disposition": [], "par": [par], "navnepar": []})
    assert g.koer()["fejl"].startswith("KAEDE_GODKENDELSE_AENDRET")
    g.m.godkendelse_input = (None, None)                                 # en manglende fil siger intet om parrene; s8 kræver den selv
    assert g.koer()["stoppet_ved"] == "accept"


@pytest.mark.parametrize("ret", [lambda g: setattr(g, "post", _doed_post(aar=(1950, 1951))), lambda g: setattr(g, "post", _doed_post("en rettet passage")),
                                 lambda g: setattr(g, "slaegt", ["test-a"]), lambda g: g.over.update(stamtavle_personas=["rygrad:p-1"])],
                         ids=["doedsgrundlag", "bogtekst", "slaegt", "placering"])
def test_fund3_frossen_godkendelse_skrives_ikke_paa_et_aendret_databasegrundlag(tmp_path, ret):
    g = Grundlag(tmp_path)
    assert g.koer()["status"] == "venter_paa_autorisation"
    ret(g)
    res = g.koer()
    assert res["fejl"].startswith("KAEDE_GODKENDELSE_GRUNDLAG_AENDRET") and "rettet" not in res["fejl"] and g.runner.anvendte() == [], res
    (_frossen(tmp_path) / "01-godkendelse.json").unlink()                # vejen ud; grundlagsfilen bygges med igen
    assert g.koer()["status"] in ("venter_paa_doedsgrundlag", "venter_paa_disposition", "venter_paa_autorisation")


def test_frosset_godkendelse_uden_grundlag_stopper_og_et_afbrud_mellem_de_to_filer_kan_genoptages(tmp_path):
    g = Grundlag(tmp_path)
    assert g.koer()["status"] == "venter_paa_autorisation"
    grundlag = _frossen(tmp_path) / rc.GODKENDELSE_GRUNDLAG
    raa = grundlag.read_bytes()
    grundlag.unlink()
    assert g.koer()["fejl"].startswith("KAEDE_FROSSEN_AFVIGER")
    grundlag.write_bytes(raa)
    (_frossen(tmp_path) / "01-godkendelse.json").unlink()                # som et afbrud, efter at grundlaget er frosset
    assert g.koer()["status"] == "venter_paa_autorisation"


def test_maalpersonen_kontrolleres_igen_foer_en_frossen_godkendelse_skrives(tmp_path):
    gd, noegle, sha = _kort_gate(101)
    m = Miljoe(tmp_path, [])
    m.pakke([m.kort_afg(noegle, sha, "kort_samme:101")])
    assert m.koer("apply", Runner(), Psql(IMPORT_ID), FastGate(gd))["status"] == "venter_paa_autorisation"
    runner = Runner()
    res = m.koer("apply", runner, Psql(IMPORT_ID, **{rc.MAALPERSON_KONTROL: {"ikke_afdoede": [101], "skjulte": []}}), FastGate(gd))
    assert res["fejl"].startswith("KAEDE_MAALPERSON_IKKE_AFDOED") and runner.anvendte() == []


def test_nej_paa_hovedpostens_doedskort_afgoeres_foer_godkendelsen_fryses(tmp_path):
    """Uafhængigt review af e83fb713, fund 1: posten er sin egen person (ikke i en klynge)."""
    g = Grundlag(tmp_path)
    g.svar("nej")
    res = g.koer()
    assert res["status"] == "venter_paa_identitet" and res["stoppet_ved"] == "godkendelse", res
    kort, = res["aabne_kort"]
    assert kort["valg"] == ["opret_ikke"] and g.runner.kald == [] and not list(_frossen(tmp_path).glob("*godkendelse*"))
    g.svar("nej", "test-a", g.m.kort_afg(kort["noegle"], kort["input_sha256"], "opret_ikke"))
    assert g.koer()["status"] == "venter_paa_autorisation"
    rk = read(_frossen(tmp_path) / "01-godkendelse.json")["operations"][0]["dispositioner"]
    assert rk == [{"art": "hovedpost", "noegle": "rygrad:r-1", "vaerdi": {"grund": "ikke_oprettet"}}]


@pytest.mark.parametrize("placeret, slaegt, disponeret, aaben", [
    (True, False, False, False), (False, True, False, False), (False, False, True, False), (False, False, False, True)])
def test_en_hovedpost_s5_ikke_kan_oprette_vises_foer_godkendelsen_fryses(tmp_path, placeret, slaegt, disponeret, aaben):
    """S5 opretter kun en post med præcis én stamtavleplacering eller en slægtsrække; ellers udelades den (`udeladt`), og hullet ville først ses ved
    dækningen. Uden en slægt i importen stilles der heller ikke et slægtskort, og et svar på et findes derfor ikke."""
    g = Grundlag(tmp_path)
    kort_svar = "test-a" if slaegt else None
    g.svar("afdoed", kort_svar)
    g.over = {"stamtavle_personas": ["rygrad:p-1"] if placeret else [], **({} if slaegt else {"slaegt": []})}
    if disponeret:
        g.m.godkendelse_input = g.m.inp("g-disp.json", {"par": [], "navnepar": [], "disposition": [
            rc.disposition_element("hovedpost", "rygrad:r-1", "ikke_oprettet")]})
        g.svar("afdoed", kort_svar, _disp_afg(g.m, "rygrad:r-1", "ikke_oprettet", "hovedpost"))
    res = g.koer()
    if disponeret:   # dispositionen lukker hullet, men identiteten ny_person står endnu: posten skal også tages ud dér
        kort, = res["aabne_kort"]
        assert res["status"] == "venter_paa_identitet" and kort["valg"] == ["opret_ikke"], res
        g.svar("afdoed", kort_svar, _disp_afg(g.m, "rygrad:r-1", "ikke_oprettet", "hovedpost"),
               g.m.kort_afg(kort["noegle"], kort["input_sha256"], "opret_ikke"))
        res = g.koer()
    assert res["status"] == ("venter_paa_daekning" if aaben else "venter_paa_autorisation"), res
    if aaben:
        assert res["aabne_kort"] == [{"record_key": "rygrad:r-1", "art": "hovedpost", "hul": 1,
                                      "svar": [{"praedikat": "hovedpost", "noegle": "rygrad:r-1", "valg": ["ikke_oprettet"]}]}]
        assert g.runner.kald == [] and not list(_frossen(tmp_path).glob("*godkendelse*"))


def _hul(rk="gn/1", uden_person=False, uden_klausuler=False, *forekomster):
    return {"record_key": rk, "uden_person": uden_person, "uden_klausuler": uden_klausuler,
            "forekomster": [{"occurrence_key": o, "frie": n, "klausuler": ["hemmelig: Gift med NN."]} for o, n in forekomster]}


def _koer_huller(tmp_path, huller, *dispositioner, modus="apply"):
    m = Miljoe(tmp_path)
    m.pakke([_disp_afg(m, *d) for d in dispositioner])
    m.godkendelse_input = m.inp("g-hul.json", {"par": [], "navnepar": [], "disposition": sorted(
        (rc.disposition_element(p, n, v) for n, v, p in dispositioner), key=lambda e: (e["noegle"]["art"], e["noegle"]["noegle"]))})
    psql = Psql(IMPORT_ID, **{"udvaelg_godkendelse.sql": {**Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql"), "huller": huller,
                                                                 "noegler": noegler(forekomster={f["occurrence_key"]: f["frie"] for h in huller for f in h["forekomster"]})}})
    runner = Runner()
    return m.koer(modus, runner, psql), runner


@pytest.mark.parametrize("modus", ["apply", "dry-run"])
def test_daekningshuller_vises_foer_hovedgodkendelsen_fryses(tmp_path, modus):
    """En post med flere ægteskabsmarkører end forslag og klausuldispositioner (»Gift med NN«) og en slægtstekst uden persona ses før godkendelsen
    og ikke først ved dækningen, hvor vejen ud er fortryd og kørsel 2."""
    huller = [_hul("gn/1", False, False, ("occ-gn", 2)), _hul("tekst/1", True, False, ("occ-t", 1)), _hul("tom/1", False, True)]
    res, runner = _koer_huller(tmp_path, huller, modus=modus)
    assert res["status"] == "venter_paa_daekning" and res["stoppet_ved"] == "godkendelse" and runner.kald == [], res
    ikke = {"praedikat": "hovedpost", "valg": ["ikke_oprettet"]}
    assert [{k: v for k, v in x.items() if k != "fil"} for x in res["aabne_kort"]] == [
        {"record_key": "gn/1", "art": "aegteskab", "hul": 2,
         "svar": [{"praedikat": "klausul", "noegle": "occ-gn", "valg": ["overset_godkendt-2", "ikke_aegteskab-2"]}]},
        {"record_key": "tekst/1", "art": "hovedpost", "hul": 1, "svar": [{**ikke, "noegle": "tekst/1"}]},
        {"record_key": "tekst/1", "art": "aegteskab", "hul": 1,
         "svar": [{"praedikat": "klausul", "noegle": "occ-t", "valg": ["overset_godkendt-1", "ikke_aegteskab-1"]}]},
        {"record_key": "tom/1", "art": "klausuler", "hul": 1, "svar": [{**ikke, "noegle": "tom/1"}]}]
    assert "hemmelig" not in json.dumps(res, ensure_ascii=False)
    fil = tmp_path / res["aabne_kort"][0]["fil"]
    assert fil.stat().st_mode & 0o777 == 0o600
    assert [(x["record_key"], x["occurrence_key"], x["klausuler"]) for x in read(fil)] == [
        ("gn/1", "occ-gn", ["hemmelig: Gift med NN."]), ("tekst/1", "occ-t", ["hemmelig: Gift med NN."])]
    assert not list(_frossen(tmp_path).glob("*godkendelse*"))


@pytest.mark.parametrize("hul, disposition, tilbage", [
    (_hul("gn/1", False, False, ("occ-gn", 1)), [("occ-gn", "overset_godkendt-1", "klausul")], 0),
    (_hul("gn/1", False, False, ("occ-gn", 2)), [("occ-gn", "ikke_aegteskab-2", "klausul")], 0),
    (_hul("gn/1", False, False, ("occ-gn", 2)), [("occ-gn", "overset_godkendt-1", "klausul")], 1),
    (_hul("gn/1", False, False, ("occ-a", 1), ("occ-b", 1)), [("occ-a", "overset_godkendt-1", "klausul")], 1),   # svaret gælder én forekomst
    (_hul("tekst/1", True, True, ("occ-t", 1)), [("tekst/1", "ikke_oprettet", "hovedpost")], 0),
    (_hul("tekst/1", True, False, ("occ-t", 1)), [("tekst/1", "prod_person", "hovedpost")], 1),                  # som serveren: kun hovedposten
])
def test_daekningshuller_lukkes_af_de_samme_dispositioner_som_paa_serveren(tmp_path, hul, disposition, tilbage):
    res, _ = _koer_huller(tmp_path, [hul], *disposition)
    if tilbage:
        assert res["status"] == "venter_paa_daekning" and sum(x["hul"] for x in res["aabne_kort"]) == tilbage, res
    else:
        assert res["status"] == "venter_paa_autorisation", res


# --- ethvert svar har virkning eller stopper før frysningen (review af 80200407) ------------------------------------------

DOED_P = {"klasse": "person_from_persona"}
FORAELDET = VIELSE.split("#")[0] + "#" + H("6")   # samme vielse, men med en nøgle fra før teksten blev rettet


def _svar_koer(tmp_path, *svar, noegle_data=None, gate=None, over=None, modus="apply"):
    """Kæden med `svar` [(nøgle, valg[, input_sha256])] i pakken; en disposition får kortets sha og kommer også i inputfilen."""
    m = Miljoe(tmp_path)
    afg = []
    for n, valg, *sha in svar:
        p = n.get("praedikat")
        afg.append(m.kort_afg(n, sha[0] if sha else ap.input_sha256("kort", {"art": p, "noegle": n["record_key"]}) if p else H("5"), valg))
    m.pakke(afg)
    m.godkendelse_input = m.inp("g-svar.json", {"par": [], "navnepar": [], "disposition": rc.dispositioner_fra_afgoerelser(read(m.afg), KP, None)})
    psql = Psql(IMPORT_ID, **{"udvaelg_godkendelse.sql": {**Psql(IMPORT_ID).svar("udvaelg_godkendelse.sql"), "noegler": noegle_data or noegler(), **(over or {})}})
    runner = Runner()
    return m.koer(modus, runner, psql, gate), runner


def _dn(praedikat, noegle):
    return {"record_key": noegle, "praedikat": praedikat, "klasse": "disposition"}


@pytest.mark.parametrize("modus", ["apply", "dry-run"])
@pytest.mark.parametrize("noegle, valg, hvad", [
    (_dn("hovedpost", "rygrad:r-404"), "ikke_oprettet", "hovedpost"), (_dn("aegteskab", FORAELDET), "ikke_oprettet", "aegteskab"),
    (_dn("aegteskab", FORAELDET), "familie", "aegteskab"), (_dn("klausul", "occ-404"), "ikke_aegteskab-1", "klausul"),
    ({"record_key": "rygrad:r-1", "klasse": "disposition"}, "test-a", "slaegt"),                    # posten findes, men der stilles intet slægtskort
    ({"record_key": "rygrad:r-404", **DOED_P}, "afdoed", "doedskort"), ({"persona_key": "rygrad:r-404#rel", **DOED_P}, "nej", "doedskort_aegtefaelle"),
    (kg.persona_noegle("rygrad:p-404"), "opret_ikke", "identitet"), (kg.persona_noegle("rygrad:r-404#rel"), "ny_person", "identitet"),
    ({"persona_key": "rygrad:p-404", "klasse": "koen_rule"}, "lad_staa_tom", "koen"),
])
def test_et_svar_uden_modpart_i_importen_stopper_foer_frysningen(tmp_path, noegle, valg, hvad, modus):
    """Fund C: nøglen blev gemt og aldrig læst; en ægteskabsdisposition med en forældet sha oprettede ægtefællen trods »ikke_oprettet«."""
    res, runner = _svar_koer(tmp_path, (noegle, valg), modus=modus)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_SVAR_UKENDT_NOEGLE"), res
    assert f"{hvad} {noegle.get('record_key', noegle.get('persona_key'))}" in res["fejl"]
    assert (f"nu nøglen {VIELSE}" in res["fejl"]) is (hvad == "aegteskab")   # og siger, hvad nøglen skal rettes til
    assert runner.kald == [] and not list(_frossen(tmp_path).glob("*godkendelse*"))


def test_svar_med_modpart_gaar_igennem(tmp_path):
    res, _ = _svar_koer(tmp_path, (_dn("hovedpost", "rygrad:r-7"), "ikke_oprettet"), (_dn("aegteskab", VIELSE), "ikke_oprettet"), (_dn("klausul", "occ-1"), "ikke_aegteskab-1"),
                        (kg.persona_noegle("rygrad:r-9#rel"), "opret_ikke"), ({"persona_key": "rygrad:p-1", "klasse": "koen_rule"}, "lad_staa_tom"))
    assert res["status"] == "venter_paa_autorisation", res


@pytest.mark.parametrize("aendring", [{"art": "gennemsyn"}, {"noegle": {"record_key": "rygrad:r-1", "klasse": "record_placement"}}, {"noegle": {"record_key": "rygrad:r-1"}}])
def test_et_svar_ingen_laeser_stopper(tmp_path, aendring):
    m = Miljoe(tmp_path)
    m.pakke([{**m.kort_afg(kg.persona_noegle("rygrad:p-1"), H("5"), "ny"), **aendring}])
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID), FastGate(gate_dict("A", ("rygrad:p-2",))))
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_SVAR_UDEN_LAESER"), res


def test_en_noegle_med_tekst_fra_bogen_gengives_ikke(tmp_path):
    res, _ = _svar_koer(tmp_path, (_dn("hovedpost", "Opdigtet Passage, f. 1950"), "ikke_oprettet"))
    assert res["fejl"].startswith("KAEDE_SVAR_UKENDT_NOEGLE") and "Passage" not in json.dumps(res, ensure_ascii=False)


@pytest.mark.parametrize("frie, valg, ok", [(1, "ikke_aegteskab-1", True), (1, "ikke_aegteskab-2", False), (2, "overset_godkendt-9", False), (0, "ikke_aegteskab-1", False)])
def test_et_klausulsvar_afkortes_aldrig(tmp_path, frie, valg, ok):
    """Fund D: et tal over forekomstens frie markører blev sat ned uden et ord, og et forslag på klausulen blev alligevel til et ægteskab."""
    n = noegler(forekomster={"occ-1": frie, "occ-v": 1}, vielser=[{"noegle": VIELSE, "forekomster": ["occ-1"], "poster": ["rygrad:r-1"], "aegtefaeller": []}])
    res, runner = _svar_koer(tmp_path, (_dn("klausul", "occ-1"), valg), noegle_data=n)
    if ok:
        assert res["status"] == "venter_paa_autorisation", res
        return
    assert res["fejl"].startswith("KAEDE_SVAR_FOR_MANGE_MARKOERER") and "occ-1" in res["fejl"] and f"har kun {frie}" in res["fejl"], res
    assert f"disposition på vielsen (aegteskab): {VIELSE}" in res["fejl"] and runner.kald == []


@pytest.mark.parametrize("svar, ramt", [
    ([(_dn("hovedpost", "rygrad:r-7"), "ikke_oprettet"), (_dn("aegteskab", VIELSE), "familie")], f"aegteskab {VIELSE}"),
    ([(_dn("aegteskab", VIELSE), "ikke_oprettet"), (kg.persona_noegle("rygrad:r-7#rel"), "ny_person")], "identitet rygrad:r-7#rel"),
    ([(_dn("hovedpost", "rygrad:r-7"), "ikke_oprettet"), (kg.persona_noegle("rygrad:r-7#rel"), "klynge")], "identitet rygrad:r-7#rel"),
    ([(_dn("aegteskab", VIELSE), "ikke_oprettet"), (kg.persona_noegle("rygrad:r-7#rel"), "opret_ikke")], None),       # siger det samme
])
def test_to_svar_om_samme_aegteskab_maa_ikke_modsige_hinanden(tmp_path, svar, ramt):
    n = noegler(vielser=[{"noegle": VIELSE, "forekomster": ["occ-1"], "poster": ["rygrad:r-7"], "aegtefaeller": ["rygrad:r-7#rel"]}])   # kørsel 2: personaen findes
    res, runner = _svar_koer(tmp_path, *svar, noegle_data=n)
    if ramt is None:
        assert res["status"] == "venter_paa_autorisation", res
    else:
        assert res["fejl"].startswith("KAEDE_SVAR_MODSIGES") and ramt in res["fejl"] and runner.kald == [], res


def test_et_ubrugt_slaegtssvar_vises_i_rapporten(tmp_path):
    """Fund E: posten bindes til en person, der findes i forvejen; slægtssvaret kan ikke få virkning, men skal kunne ses."""
    gd, noegle, sha = _kort_gate(101)
    g = Grundlag(tmp_path)
    g.gate = FastGate(gd)
    g.svar("afdoed", "test-a", g.m.kort_afg(noegle, sha, "kort_samme:101"))
    res = g.koer()
    assert res["status"] == "venter_paa_autorisation", res
    post = next(t for t in res["trin"] if t["navn"] == "godkendelse")
    assert post["ubrugte_svar"] == [{"art": "slaegt", "noegle": {"record_key": "rygrad:r-1", "klasse": "disposition"},
                                     "grund": "posten bindes til en anden person og bliver ikke oprettet selv"}]
    g.svar("afdoed", None, g.m.kort_afg(noegle, sha, "kort_samme:101"))   # uden svaret stilles kortet heller ikke
    (_frossen(tmp_path) / "01-godkendelse.json").unlink()
    res = g.koer()
    assert res["status"] == "venter_paa_autorisation" and "ubrugte_svar" not in res["trin"][-1], res


PASSAGE = "Opdigtet Passage, f. 1950"


@pytest.mark.parametrize("korttype", ["identitet-a", "identitet-b", "doed-hovedpost", "doed-aegtefaelle", "slaegt", "koen", "hovedpost", "aegteskab",
                                      "klausul", "art", "klasse", "noeglefelt"])
def test_fund9_redaktoerens_frie_vaerdi_kommer_aldrig_i_uddata_eller_fejl(tmp_path, monkeypatch, korttype):
    """Codex' slutreview, fund 9: en passage fra bogen, der står i det forkerte felt i pakken, må ikke gengives i kædens rapport."""
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)
    m = Miljoe(tmp_path)
    gd = gate_dict("A", ("rygrad:p-1",), "kort", [(7, 0.6)])
    gb = gate_dict("B", ("rygrad:p-9#rel",), "kort", [(8, 0.6)])
    a, post = aegtefaelle(aar=()), _doed_post("opdigtet")
    slaegt = {"record_key": "rygrad:r-9", "struktur_noegler": ["test-a"]}
    koen = _kort("koen", {"persona_key": "rygrad:p-1", "klasse": "koen_rule"})
    kort = {"identitet-a": (kg.persona_noegle("rygrad:p-1"), kg.persona_input_sha256(gd, gd["klynger"][0]), "ny_person"),
            "identitet-b": (kg.persona_noegle("rygrad:p-9#rel"), kg.persona_input_sha256(gb, gb["klynger"][0]), "ny_person"),
            "doed-hovedpost": (post["noegle"], bim.doedskort_sha(post["grundlag"], post["tekster"]), "afdoed"),
            "doed-aegtefaelle": ({"persona_key": "rygrad:p-9#rel", "klasse": "person_from_persona"},
                                 bim.doedskort_sha(a["doedsgrundlag"], ["opdigtet klausul"]), "afdoed"),
            "slaegt": ({"record_key": "rygrad:r-9", "klasse": "disposition"}, ap.input_sha256("kort", {"art": "slaegt", **slaegt}), "test-a"),
            "koen": (koen["noegle"], koen["input_sha256"], "lad_staa_tom")}
    for p, n in (("hovedpost", "rygrad:r-7"), ("aegteskab", VIELSE), ("klausul", "occ-1")):
        if p == korttype:
            kort[p] = ({"record_key": n, "praedikat": p, "klasse": "disposition"}, ap.input_sha256("kort", {"art": p, "noegle": n}), None)
    afg = [m.kort_afg(n, sha, PASSAGE if k == korttype else v) for k, (n, sha, v) in kort.items()]
    ond = {"art": {"art": PASSAGE}, "klasse": {"noegle": {"record_key": "r", "klasse": PASSAGE}}, "noeglefelt": {"noegle": {"record_key": "r", PASSAGE: "x"}}}
    m.pakke([*afg, *([{**afg[0], **ond[korttype]}] if korttype in ond else [])])
    svar = lambda f: Psql(IMPORT_ID).svar(f)   # noqa: E731
    psql = Psql(IMPORT_ID, **{"udvaelg_godkendelse.sql": {**svar("udvaelg_godkendelse.sql"), "doedsgrundlag": [post], "slaegt": [slaegt]},
                              "udvaelg_tillaeg.sql": {**svar("udvaelg_tillaeg.sql"), "aegtefaeller": [a]},
                              "udvaelg_koen_rule.sql": {**svar("udvaelg_koen_rule.sql"), "kort": [koen]}})
    try:
        res = m.koer("dry-run", Runner(), psql, lambda e, led, t: gd if led == "A" else gb)
    except rc.KaedeFejl as fejl:
        res = {"status": "afvist", "fejl": str(fejl)}
    assert res["status"] not in ("faerdig", "venter_paa_autorisation"), res
    assert "Opdigtet" not in json.dumps(res, ensure_ascii=False) and "1950" not in json.dumps(res), res


# --- tillægstrinnet (led B) ------------------------------------------------------------------------------------------------

@pytest.fixture()
def med_tillaeg(monkeypatch):
    monkeypatch.setattr(rc, "TILLAEG_UNDERSTOETTET", True)


def _tillaeg_fil(tmp_path):
    nr = next(i for i, t in enumerate(rc.RYGRAD_TRIN) if t.get("tillaeg"))
    return _frossen(tmp_path) / f"{nr:02d}-tillaeg.json"


def _vielse_afg(m, valg):
    return m.kort_afg({"record_key": VIELSE, "praedikat": "aegteskab", "klasse": "disposition"},
                      ap.input_sha256("kort", {"art": "aegteskab", "noegle": VIELSE}), valg)


def test_tillaegget_bygges_af_led_b_og_hovedgodkendelsens_sha(tmp_path, med_tillaeg):
    m = Miljoe(tmp_path)
    assert m.koer_alle(Runner(), Psql(IMPORT_ID))["status"] == "faerdig"
    man = read(_tillaeg_fil(tmp_path))
    op, = man["operations"]
    assert op["element_id"] == "import-godkendelse:" + op["afgoerelse_sha256"] and op["tillaeg_til"] == H("9") != op["afgoerelse_sha256"]
    assert op["dispositioner"] == [{"art": "aegteskab", "noegle": VIELSE, "vaerdi": {"valg": "familie"}},
                                   {"art": "identitet", "noegle": "rygrad:p-9#rel", "vaerdi": {"grundlag": "ny_person"}}]
    assert "s3_manifester" not in op and man["koersel"] == 1 and man["operationsklasse"] == "slettes"
    navne = [t["navn"] for t in rc.RYGRAD_TRIN]
    assert navne.index("tillaeg") + 1 == navne.index("identitetsregel-aegtefaelle") == navne.index("s6") - 1


def test_tomt_tillaeg_er_trin_tomt_uden_serverkald(tmp_path, med_tillaeg):
    runner = Runner()
    gate = Gate()
    tom_b = lambda e, led, t: {**gate(e, led, t), **({"klynger": [], "registrering": []} if led == "B" else {})}  # noqa: E731
    m = Miljoe(tmp_path)
    res = m.koer_alle(runner, Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": {"import_id": IMPORT_ID, "koersel": 1, "kort": [],
                                                                         **tillaeg_data(), "aegtefaeller": []}}), tom_b)
    assert res["status"] == "faerdig" and next(p for p in res["trin"] if p["navn"] == "tillaeg") == {"navn": "tillaeg", "status": "trin_tomt"}
    assert not any("tillaeg" in k[1] for k in runner.kald) and not _tillaeg_fil(tmp_path).exists()


def test_doedskortet_viser_bogens_tekst_kun_i_en_privat_fil(tmp_path, med_tillaeg):
    a = aegtefaelle(aar=(), klausul="hemmelig klausul", navn="Hemmeligt Navn")
    svar = {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data(a)}
    psql = Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": svar})
    m, runner = Miljoe(tmp_path), Runner()
    res = m.koer_alle(runner, psql)
    assert res["status"] == "venter_paa_doedsgrundlag" and res["stoppet_ved"] == "tillaeg", res
    assert "emmelig" not in json.dumps(res, ensure_ascii=False)
    kort, = res["aabne_kort"]
    fil = tmp_path / kort["fil"]
    assert fil.stat().st_mode & 0o777 == 0o600 and read(fil)[0]["klausuler"] == ["hemmelig klausul"]
    assert read(fil)[0]["input_sha256"] == kort["input_sha256"]
    m.pakke([m.kort_afg(kort["noegle"], kort["input_sha256"], "afdoed")])
    assert m.koer_alle(runner, psql)["status"] == "faerdig"
    # ændret svar efter anvendelsen: aldrig stille ignoreret
    m.pakke([m.kort_afg(kort["noegle"], kort["input_sha256"], "nej")])
    res = m.koer_alle(runner, psql)
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_TILLAEG_AENDRET") and "emmelig" not in res["fejl"]


def test_frosset_tillaeg_foelger_databasen_og_gate_b_til_det_er_anvendt(tmp_path, med_tillaeg):
    svar = {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data()}
    psql, runner, m = Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": lambda: svar}), Runner(), Miljoe(tmp_path)
    while not _tillaeg_fil(tmp_path).exists():   # frem til tillægget er frosset og venter på autorisation
        res = m.koer("apply", runner, psql)
        if res["stoppet_ved"] != "tillaeg":
            a = read(tmp_path / rc.RYGRAD_AUTORISATIONER) if (tmp_path / rc.RYGRAD_AUTORISATIONER).exists() else {}
            a[res["stoppet_ved"]] = {"manifest_sha256": res["trin"][-1]["manifest_sha256"], "authorization": {"id": str(uuid.uuid4())}}
            write(tmp_path / rc.RYGRAD_AUTORISATIONER, a)
    assert res["status"] == "venter_paa_autorisation"
    gate = Gate()

    def andet_udfald(e, led, t):
        g = gate(e, led, t)
        if led == "B":
            g["klynger"][0]["kort_hash"] = "ny-prod-kandidat"
        return g
    res = m.koer("apply", runner, psql, andet_udfald)
    assert res["fejl"].startswith("KAEDE_KANDIDATGRUNDLAG_AENDRET") and "gate-B.json" in res["fejl"] and "11-tillaeg.json" in res["fejl"]
    svar = {**svar, "aegtefaeller": [aegtefaelle(klausul="rettet klausul")]}
    res = m.koer("apply", runner, psql)
    assert res["fejl"].startswith("KAEDE_TILLAEG_GRUNDLAG_AENDRET") and "rettet" not in res["fejl"]
    svar = {**svar, **tillaeg_data()}
    assert m.koer_alle(runner, psql)["status"] == "faerdig"
    assert m.koer("apply", runner, psql, andet_udfald)["status"] == "faerdig"   # anvendt: gaten og grundlaget kontrolleres ikke længere


def _til_tillaeg(m, runner, psql, gate=None):
    """Kæden, til tillægget er bygget eller stopper."""
    for _ in range(40):
        res = m.koer("apply", runner, psql, gate)
        if res["status"] != "venter_paa_autorisation" or res["stoppet_ved"] == "tillaeg":
            return res
        sti = m.mappe / rc.RYGRAD_AUTORISATIONER
        write(sti, {**(read(sti) if sti.exists() else {}), res["stoppet_ved"]: {"manifest_sha256": res["trin"][-1]["manifest_sha256"], "authorization": {"id": str(uuid.uuid4())}}})
    raise AssertionError("kæden når ikke tillægget")


def test_familie_paa_en_aegtefaelle_der_ikke_oprettes_stopper_tillaegget(tmp_path, med_tillaeg):
    """Tillægget skriver selv ja eller nej; redaktørens `familie` havde ingen læser, så `opret_ikke` vandt uden et ord."""
    gb = gate_dict("B", ("rygrad:p-9#rel",))
    noegle, sha = kg.persona_noegle("rygrad:p-9#rel"), kg.persona_input_sha256(gb, gb["klynger"][0])
    m = Miljoe(tmp_path)
    ja = _vielse_afg(m, "familie")
    m.pakke([ja, m.kort_afg(noegle, sha, "opret_ikke")])
    m.godkendelse_input = m.inp("gi.json", {"disposition": rc.dispositioner_fra_afgoerelser(read(m.afg), KP, None), "par": [], "navnepar": []})
    runner, psql = Runner(), Psql(IMPORT_ID)
    res = _til_tillaeg(m, runner, psql)
    assert res["stoppet_ved"] == "tillaeg" and res["fejl"].startswith("KAEDE_SVAR_MODSIGES") and VIELSE in res["fejl"], res
    m.pakke([ja])
    assert _til_tillaeg(m, runner, psql)["status"] == "venter_paa_autorisation"   # med ny_person giver tillægget ægteskabet
    m.pakke([ja, m.kort_afg(noegle, sha, "opret_ikke")])                          # og det frosne tillæg følger stadig svarene
    assert _til_tillaeg(m, runner, psql)["fejl"].startswith("KAEDE_TILLAEG_AENDRET")


@pytest.mark.parametrize("tomt", [False, True])
@pytest.mark.parametrize("noegle", [kg.persona_noegle("rygrad:r-1#rel"), {"persona_key": "rygrad:r-1#rel", **DOED_P}])
def test_et_svar_om_en_aegtefaelle_uden_for_tillaegget_stopper(tmp_path, med_tillaeg, noegle, tomt):
    m, runner, gate = Miljoe(tmp_path), Runner(), Gate()
    m.pakke([m.kort_afg(noegle, H("5"), "ny_person" if noegle["klasse"] == "identity_rule" else "afdoed")])
    tom_b = lambda e, led, t: {**gate(e, led, t), **({"klynger": [], "registrering": []} if tomt and led == "B" else {})}  # noqa: E731
    psql = Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data(), **({"aegtefaeller": []} if tomt else {})}})
    res = _til_tillaeg(m, runner, psql, tom_b)
    assert res["stoppet_ved"] == "tillaeg" and res["fejl"].startswith("KAEDE_SVAR_UKENDT_NOEGLE") and "rygrad:r-1#rel" in res["fejl"], res
    m.pakke([])
    assert m.koer_alle(runner, psql, tom_b)["status"] == "faerdig"
    if not tomt:   # også efter anvendelsen: et nyt svar, ingen læser, bliver ikke overset
        m.pakke([m.kort_afg(noegle, H("5"), "opret_ikke" if noegle["klasse"] == "identity_rule" else "afdoed")])
        res = m.koer_alle(runner, psql, tom_b)
        assert res["stoppet_ved"] == "tillaeg" and res["fejl"].startswith("KAEDE_SVAR_UKENDT_NOEGLE"), res


@pytest.mark.parametrize("noegle, valg", [(kg.persona_noegle("rygrad:r-1#rel"), "ny_person"), ({"persona_key": "rygrad:r-1#rel", **DOED_P}, "afdoed"),
                                          (None, "familie")])
def test_en_toer_koersel_kender_ikke_aegtefaellerne_foer_relationspersonaerne_er_skrevet(tmp_path, med_tillaeg, noegle, valg):
    """Målekørslen 23/12: hovedgodkendelsen er anvendt, relationspersonaerne ikke. Svarene om ægtefællerne har endnu ingen modpart, og det er ingen fejl i dem."""
    m, runner = Miljoe(tmp_path), Runner()
    m.pakke([_vielse_afg(m, valg) if noegle is None else m.kort_afg(noegle, H("5"), valg)])
    if noegle is None:
        m.godkendelse_input = m.inp("gi.json", {"disposition": rc.dispositioner_fra_afgoerelser(read(m.afg), KP, None), "par": [], "navnepar": []})
    tom_b = lambda e, led, t: {**Gate()(e, led, t), **({"klynger": [], "registrering": []} if led == "B" else {})}  # noqa: E731
    psql = Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data(), "aegtefaeller": []}})
    res = m.koer("dry-run", runner, psql, tom_b)
    assert res["status"] == "faerdig", res
    t = next(p for p in res["trin"] if p["navn"] == "tillaeg")
    assert t["status"] == "trin_tomt" and t["svar_ikke_kontrolleret"] == 1   # vist, ikke overset
    # når de tidligere trin er skrevet, stopper det samme svar, også i en tør kørsel
    assert _til_tillaeg(m, runner, psql, tom_b)["status"] == "stoppet"
    res = m.koer("dry-run", runner, psql, tom_b)
    assert res["stoppet_ved"] == "tillaeg" and res["fejl"].startswith("KAEDE_SVAR_MODSIGES" if noegle is None else "KAEDE_SVAR_UKENDT_NOEGLE"), res


@pytest.mark.parametrize("aar", [1700, 1950])
def test_to_aegtefaeller_i_samme_klausul_vises_paa_kortene_og_i_rapporten(tmp_path, med_tillaeg, aar):
    """Målekørslen 23/12: bogen nævnte to mulige ægtefæller i én klausul, og et ja til begge gav to ægteskaber. Om det er »eller«, kan teksten ikke
    afgøre sikkert, så kæden viser altid, at klausulen deles."""
    ens = [aegtefaelle(p, aar=(aar,), klausul="opdigtet, gift med A eller B", vielse=v) for p, v in (("rygrad:p-9#rel", VIELSE), ("rygrad:p-9#rel2", VIELSE[:-1] + "0"))]
    alene = aegtefaelle("rygrad:p-9#rel3", aar=(aar,), klausul="en anden klausul", vielse=VIELSE[:-1] + "1")
    alle = [a["persona_key"] for a in (*ens, alene)]
    gb = {**gate_dict("B"), "klynger": [_klynge([p], "kort", klynge_id=H(str(i + 4))) for i, p in enumerate(alle)]}
    gate = lambda e, led, t: gb if led == "B" else Gate()(e, led, t)  # noqa: E731
    m, runner = Miljoe(tmp_path), Runner()
    ubesvaret = Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data(*ens, alene)}})
    res = _til_tillaeg(m, runner, ubesvaret, gate)   # identitetskortene i led B viser det også
    assert res["stoppet_ved"] == "klynge-b" and res["status"] == "venter_paa_identitet", res
    assert {k["persona_key"]: k.get("deler_klausul_med") for k in res["aabne_kort"]} == {alle[0]: [alle[1]], alle[1]: [alle[0]], alle[2]: None}
    m.pakke([m.kort_afg(kg.persona_noegle(k["medlemmer"][0]), kg.persona_input_sha256(gb, k), "ny_person") for k in gb["klynger"]])
    psql = Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data(*ens, alene)}})
    res = _til_tillaeg(m, runner, psql, gate)
    if aar == 1700:   # dødsreglen er opfyldt: intet kort, men rapporten viser det, også fra det frosne tillæg
        for _ in range(2):
            assert res["status"] == "venter_paa_autorisation" and res["trin"][-1]["delte_klausuler"] == [alle[:2]], res
            res = _til_tillaeg(m, runner, psql, gate)
    else:
        assert res["status"] == "venter_paa_doedsgrundlag", res
        assert {k["noegle"]["persona_key"]: k.get("deler_klausul_med") for k in res["aabne_kort"]} == {alle[0]: [alle[1]], alle[1]: [alle[0]], alle[2]: None}
        fil = read(tmp_path / res["aabne_kort"][0]["fil"])
        assert [k.get("deler_klausul_med") for k in fil] == [[alle[1]], [alle[0]], None] and "gift med" not in json.dumps(res)


def test_tillaegget_kraever_den_anvendte_hovedgodkendelse(tmp_path, med_tillaeg):
    for base in (None, {"afgoerelse_sha256": H("9"), "s3_pakke_sha256": H("7")}):
        mappe = tmp_path / ("a" if base is None else "b")
        svar = {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data(base=base)}
        m = Miljoe(mappe)
        if base is None:
            tor = m.koer("dry-run", Runner(), Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": svar}))
            assert next(p for p in tor["trin"] if p["navn"] == "tillaeg")["status"] == "trin_tomt"
        res = m.koer_alle(Runner(), Psql(IMPORT_ID, **{"udvaelg_tillaeg.sql": svar}))
        assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_TILLAEG_GRUNDLAG_AFVIGER"), res


def test_hovedgodkendelsen_udelader_familie_og_viser_antallet(tmp_path):
    m = Miljoe(tmp_path)
    m.pakke([_vielse_afg(m, "familie")])
    m.godkendelse_input = m.inp("gi.json", {"disposition": rc.dispositioner_fra_afgoerelser(read(m.afg), KP, None), "par": [], "navnepar": []})
    res = m.koer("dry-run", Runner(), Psql(IMPORT_ID))
    post = next(p for p in res["trin"] if p["navn"] == "godkendelse")
    assert post["vielser_til_tillaeg"] == 1, res
    man = read(tmp_path / "rygrad" / "k1-proeve" / "01-godkendelse.json")
    assert [d["art"] for d in man["operations"][0]["dispositioner"]] == ["identitet"]


# --- kædemappen er privat (uafhængigt review af e83fb713, fund 6) ----------------------------------------------------------

from test_run_import_chain import _basis_sha  # noqa: E402


def _repo(mappe, ignorer=""):
    mappe.mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "init", "-q", str(mappe)], check=True)
    (mappe / ".gitignore").write_text(ignorer, encoding="utf-8")
    return mappe


@pytest.mark.parametrize("under, ignorer, ok", [("kaede", "", False), (".", "", False), ("work_x/kaede", "work_*/\n", True), ("work_x", "/work_x/\n", True)])
def test_kaedemappen_maa_ikke_ligge_i_git_uden_for_ignorerede_mapper(tmp_path, under, ignorer, ok, capsys):
    """Mappen rummer bogens tekst og godkendelser; ligger den i et repo, skal git selv ignorere den. Intet kald og ingen fil før kontrollen."""
    m = Miljoe(_repo(tmp_path / "repo", ignorer) / under)
    runner, psql = Runner(), Psql(IMPORT_ID)
    foer = sorted(m.mappe.rglob("*"))
    argv = ["--kaede", str(m.kaede), "--fase1-sha256", _basis_sha(m.kaede), "--dry-run"]
    if ok:
        assert rc.main(argv, runner=runner, psql=psql) == 0
        return
    assert rc.main(argv, runner=runner, psql=psql) == rc.EXIT["stoppet"]
    assert "KAEDE_MAPPE_I_GIT" in capsys.readouterr().err
    with pytest.raises(rc.KaedeFejl, match="KAEDE_MAPPE_I_GIT"):
        m.koer("dry-run", runner, psql)
    assert runner.kald == [] and psql.kald == [] and sorted(m.mappe.rglob("*")) == foer


def test_forberedelsen_laver_ikke_en_kaedemappe_i_git(tmp_path):
    import prepare_import_chain as pic
    repo = _repo(tmp_path / "repo", "work_*/\n")
    with pytest.raises(rc.KaedeFejl, match="KAEDE_MAPPE_I_GIT"):
        pic.write_outputs(repo / "kaede", {"a.json": b"{}"})
    assert not (repo / "kaede").exists()
    pic.write_outputs(repo / "work_x", {"a.json": b"{}"})
    assert (repo / "work_x" / "a.json").exists()


def test_kaedemappen_foelger_et_symlink_til_dens_rigtige_plads(tmp_path):
    m = Miljoe(_repo(tmp_path / "repo") / "kaede")
    (tmp_path / "udenfor").symlink_to(m.mappe)
    with pytest.raises(rc.KaedeFejl, match="KAEDE_MAPPE_I_GIT"):
        rc._tjek_privat_mappe(tmp_path / "udenfor")


# --- det, byggeren springer over, ses i rapporten (uafhængigt review af e83fb713, fund 3) ----------------------------------

def _fakta(*datoer):
    """S7a's elementer: en dato med et sted og en ulæselig dato springes over af byggeren (fact_create)."""
    ud = []
    for i, d in enumerate(datoer, 1):
        n = {"record_key": f"r-{i}", "interpretation_key": str(uuid.UUID(int=i))}
        ud.append({"noegle": n, "dependency_class": "fact_create", "grundlag": {**n, "faktatype": "fødsel", "vaerdi": d}})
    return ud


def _fakta_svar(*datoer):
    e = _fakta(*datoer)
    return {**Psql(IMPORT_ID).svar("udvaelg_fact_create.sql"), "elementer": e, **klasse_ekstra("fact_create", e)}


def _s7a(res):
    return next(t for t in res["trin"] if t["navn"] == "s7a")


def test_sprunget_over_staar_i_rapporten_pr_grund_ogsaa_naar_trinnet_er_frosset(tmp_path, monkeypatch, med_tillaeg):
    trivial = bim.PAYLOAD_BYGGERE["fact_create"]   # ægtefællernes trin beholder den trivielle bygger
    monkeypatch.setitem(bim.PAYLOAD_BYGGERE, "fact_create", lambda e, a, p: (bim.byg_fact_create if "vaerdi" in e["grundlag"] else trivial)(e, a, p))
    svar = _fakta_svar("f. 1700", "f. i Opdigtet by 1701", "31. febr. 1700", "f. 0")
    psql, m, runner = Psql(IMPORT_ID, **{"udvaelg_fact_create.sql": svar}), Miljoe(tmp_path), Runner()
    grunde = _s7a(m.koer("dry-run", runner, psql))["sprunget_over"]                       # før noget er frosset
    assert sum(grunde["fact_create"].values()) == 3 and set(grunde["fact_create"]) == {"ikke_en_ren_dato", "dato_kan_ikke_laeses"}, grunde
    res = m.koer_alle(runner, psql)
    assert res["status"] == "faerdig" and _s7a(res)["sprunget_over"] == grunde            # det frosne trin bygges ikke igen, men tallene følger med
    assert not any("sprunget_over" in t for t in res["trin"] if t["navn"] == "s5")        # intet sprunget over: intet felt
    manifest = read(next(_frossen(tmp_path).glob("*-s7a.json")))
    assert manifest["provenance"]["afgoerelser"] == {"skrevet": 1, "sprunget_over": 3}    # manifestets form er uændret


def test_et_trin_hvor_alt_springes_over_viser_hvorfor(tmp_path, monkeypatch):
    trivial = bim.PAYLOAD_BYGGERE["fact_create"]   # ægtefællernes trin beholder den trivielle bygger
    monkeypatch.setitem(bim.PAYLOAD_BYGGERE, "fact_create", lambda e, a, p: (bim.byg_fact_create if "vaerdi" in e["grundlag"] else trivial)(e, a, p))
    svar = _fakta_svar("31. febr. 1700", "f. 0")
    res = Miljoe(tmp_path).koer("dry-run", Runner(), Psql(IMPORT_ID, **{"udvaelg_fact_create.sql": svar}))
    t = _s7a(res)
    assert t["status"] == "trin_tomt" and t["sprunget_over"] == {"fact_create": {"dato_kan_ikke_laeses": 2}}


def test_hver_bygger_navngiver_grunden_til_at_springe_over():
    """En bygger må ikke returnere None uden en grund: `andet` ville skjule, hvad der mangler."""
    import ast
    import inspect
    trae = ast.parse(inspect.getsource(bim))
    navne = {f.__name__ for f in bim.PAYLOAD_BYGGERE.values()}
    uden = [f"{fn.name}:{n.lineno}" for fn in trae.body if isinstance(fn, ast.FunctionDef) and fn.name in navne
            for n in ast.walk(fn) if isinstance(n, ast.Return) and (n.value is None or (isinstance(n.value, ast.Constant) and n.value.value is None))]
    assert uden == []


# --- runneren og L1a er bundet til den samme database (uafhængigt review af e83fb713, fund 2 og 5) ------------------------

def _main_argv(m, *argv):
    return ["--kaede", str(m.kaede), "--fase1-sha256", _basis_sha(m.kaede), *argv]


def _rygrad_argv(m):
    return ["--rygrad", "--afgoerelser", str(m.afg), "--afgoerelser-sha256", m.sha, "--s3-pakke-sha256", H("8"), *RYGRAD_FILFLAG(m)]


def test_hvert_runnerkald_baerer_den_database_psql_har_svaret_for(tmp_path, monkeypatch):
    """~/.Renviron kan flytte runnerens forbindelse, men ikke et argument: runneren sammenligner selv, også i prøven og i L1a."""
    monkeypatch.setattr(rc, "standard_gate", Gate())
    m, kald, indre = Miljoe(tmp_path), [], Runner()

    def runner(argv):
        kald.append(list(argv))
        return indre(argv)
    rc.main(_main_argv(m, "--dry-run", *_rygrad_argv(m)), runner=runner, psql=Psql(IMPORT_ID))
    assert len(kald) > len(rc.KAEDE_KLASSER)                                         # både L1a og rygraden
    for argv in kald:
        assert argv.count("--forventet-maal") == 1 and json.loads(argv[argv.index("--forventet-maal") + 1]) == MAAL


def test_l1as_mappe_er_bundet_til_databasen(tmp_path, capsys):
    m, runner = Miljoe(tmp_path), Runner()
    (tmp_path / rc.L1A_MAAL).unlink()
    (tmp_path / rc.KRYDSTJEK_BUNDET).unlink()                                        # en ny mappe
    argv = _main_argv(m, "--dry-run")
    assert rc.main(argv, runner=runner, psql=Psql(IMPORT_ID)) == 0 and not (tmp_path / rc.L1A_MAAL).exists()   # en tør kørsel binder ikke
    apply = _main_argv(m, "--apply", "--stop-foer-s4")
    rc.main(apply, runner=runner, psql=Psql(IMPORT_ID))
    fil = tmp_path / rc.L1A_MAAL
    assert read(fil) == {**MAAL, "lokal_kopi": False} and fil.stat().st_mode & 0o777 == 0o600
    raa = fil.read_bytes()
    for felt in MAAL:
        for a in (argv, apply, _main_argv(m, "--apply", *_rygrad_argv(m))):
            kald = len(runner.kald)
            capsys.readouterr()
            andet = Psql(IMPORT_ID, **{rc.MAAL_SQL: {**MAAL, felt: "andet"}})
            assert rc.main(a, runner=runner, psql=andet) == rc.EXIT["stoppet"]
            fejl = capsys.readouterr().err
            assert "KAEDE_FROSSEN_AFVIGER" in fejl and felt in fejl and "andet\"" not in fejl
            assert len(runner.kald) == kald and [k[0] for k in andet.kald] == [rc.MAAL_SQL] and fil.read_bytes() == raa


def test_en_l1a_mappe_med_tilstand_men_uden_binding_opgraderes_ikke(tmp_path, capsys):
    m, runner = Miljoe(tmp_path), Runner()                                           # krydstjek-bundet.json: S4 kan være anvendt
    (tmp_path / rc.L1A_MAAL).unlink()
    assert rc.main(_main_argv(m, "--apply", "--stop-foer-s4"), runner=runner, psql=Psql(IMPORT_ID)) == rc.EXIT["stoppet"]
    assert "KAEDE_FROSSEN_AFVIGER" in capsys.readouterr().err and runner.kald == []


def test_et_ugyldigt_maal_stopper_foer_noget_koeres(tmp_path, capsys):
    m, runner = Miljoe(tmp_path), Runner()
    for v in (None, {}, {**MAAL, "base": ""}, {**MAAL, "mere": "x"}):
        assert rc.main(_main_argv(m, "--dry-run"), runner=runner, psql=Psql(IMPORT_ID, **{rc.MAAL_SQL: v})) == rc.EXIT["stoppet"]
        assert "KAEDE_TILSTAND_UGYLDIG" in capsys.readouterr().err and runner.kald == []


# --- fejltekster (uafhængigt review af e83fb713, fund 7) ------------------------------------------------------------------

HEMMELIG = "Opdigtet Hemmelig"


@pytest.mark.parametrize("stderr, vist", [
    (f'psql:x.sql:9: ERROR:  22P02: invalid input syntax for type integer: "{HEMMELIG}"\nLOCATION:  pg_strtoint32, numutils.c:1\n', "SQLSTATE 22P02"),
    (f"ERROR:  P0001: IMPORT_GODKENDELSE_DRIFT: {HEMMELIG}\nDETAIL:  HEMMELIG_NOEGLE\nCONTEXT:  PL/pgSQL function x()\n", "IMPORT_GODKENDELSE_DRIFT, SQLSTATE P0001"),
    (f"Fejl: Failed to fetch row : ERROR:  SPOUSE_CREATE_KORT_FORAELDET\nCONTEXT: {HEMMELIG}\nKørsel stoppet\n", "SPOUSE_CREATE_KORT_FORAELDET"),
    (f'ERROR:  23505: duplicate key value\nDETAIL:  Key (navn)=({HEMMELIG}) "HEMMELIG_VAERDI"\n', "SQLSTATE 23505"),
    (f"{HEMMELIG} STORE BOGSTAVER ERROR\n", None), ("", None)])
@pytest.mark.parametrize("kilde", ["psql", "runner", "gate"])
def test_fremmede_fejltekster_vises_kun_som_koder_og_resten_staar_i_en_privat_fil(tmp_path, monkeypatch, stderr, vist, kilde):
    m = Miljoe(tmp_path)
    if kilde == "psql":
        res = m.koer("apply", Runner(), lambda f, v: (3, "", stderr) if f.name == "udvaelg_godkendelse.sql" else Psql(IMPORT_ID)(f, v))
    elif kilde == "runner":
        res = m.koer("apply", lambda argv: (1, f"uddata med {HEMMELIG}", stderr), Psql(IMPORT_ID))
    else:
        monkeypatch.setattr(rc.subprocess, "run", lambda argv, **kw: subprocess.CompletedProcess(argv, 1, HEMMELIG, stderr))
        res = m.koer("apply", Runner(), Psql(IMPORT_ID), rc.standard_gate)
    ud = json.dumps(res, ensure_ascii=False)
    assert res["status"] == "stoppet" and "emmelig" not in ud and "HEMMELIG" not in ud and "STORE" not in ud, res
    fil = tmp_path / rc.FEJLFIL
    if not stderr:
        assert not fil.exists() and rc.FEJLFIL not in ud
        return
    assert (vist is None or f", {vist}; " in res["fejl"]) and rc.FEJLFIL in res["fejl"], res["fejl"]
    assert fil.stat().st_mode & 0o777 == 0o600 and stderr in fil.read_text(encoding="utf-8")


def test_psql_giver_sqlstate(monkeypatch):
    kald = []
    monkeypatch.setattr(rc.subprocess, "run", lambda argv, **kw: kald.append(argv) or subprocess.CompletedProcess(argv, 0, "", ""))
    rc.standard_psql(Path("x.sql"), {})
    assert "VERBOSITY=verbose" in kald[0]


# --- klik-arkets review, fund 1: forbindelser til en person, der findes i forvejen ---------------------------------------------------

def _ident(persona, grundlag="ny_person", **ekstra):
    v = {"grundlag": grundlag, **({"klynge": H("e"), "oprettelsespost": ekstra.pop("post")} if "post" in ekstra else {})}
    return {"art": "identitet", "noegle": persona, "vaerdi": v, **ekstra}


def _par(barn, foraelder, klausul=40, **ref):
    return {"art": "foraeldre_par", "noegle": f"{barn}:{foraelder}", "vaerdi": {"input_sha256": H("a"), "konfidens": "sikker", "kuld": None, "klausuler": [
        {"occurrence_key": "occ-1", "char_from": klausul, "char_to": klausul + 10, "ref": {"count": 1, "sex": None, **ref}}]}}


def _dg_poster(*poster):
    return [{"noegle": {"record_key": rk, "klasse": "person_from_persona"}, "grundlag": {"persona_key": f"r:{rk}"}} for rk in poster]


def _mangler(barn, foraelder, *findes):
    return {"art": "foraelder_mangler", "barn": barn, "foraelder": foraelder, "findes": list(findes)}


@pytest.mark.parametrize("raekker, opgaver", [
    ([_ident("r:f"), _ident("r:b"), _ident("r:c")], []),
    # forælderen findes i forvejen: begge børn mister leddet
    ([_ident("r:f", "kort_samme", person_id=7), _ident("r:b"), _ident("r:c")], [_mangler("b", "f", "f"), _mangler("c", "f", "f")]),
    # kun det ene barn findes i forvejen: søskende er ikke berørt
    ([_ident("r:f"), _ident("r:b", "kort_samme", person_id=7), _ident("r:c")], [_mangler("b", "f", "b")]),
    ([_ident("r:f", "kort_samme", person_id=7), _ident("r:b", "kort_samme", person_id=8), _ident("r:c")], [_mangler("b", "f", "b", "f"), _mangler("c", "f", "f")]),
    # en udtaget part giver ingen opgave: den har ingen side
    ([_ident("r:f"), _ident("r:c")], []),
    ([_ident("r:b", "kort_samme", person_id=7), _ident("r:c")], []),
    # b og c er samme person, oprettet af c: c's eget led bærer forælderen
    ([_ident("r:f"), _ident("r:b", "klynge", post="r:c"), _ident("r:c", "klynge", post="r:c")], []),
    # ... og findes forælderen i forvejen, er det ét led, ikke to
    ([_ident("r:f", "kort_samme", person_id=7), _ident("r:b", "klynge", post="r:c"), _ident("r:c", "klynge", post="r:c")], [_mangler("c", "f", "f")]),
])
def test_familie_udfald(raekker, opgaver):
    ud = rc.familie_udfald([*raekker, _par("b", "f"), _par("c", "f")], _dg_poster("b", "c", "f"))
    assert ud == {"opgaver": opgaver, "uens_klausuler": []}


def test_familie_udfald_klyngemedlem_uden_oprettelsespostens_par():
    """b er samme person som d, oprettet af d; kun b's post nævner forælderen, og serveren tager kun et barn fra dets egen post."""
    raekker = [_ident("r:f"), _ident("r:b", "klynge", post="r:d"), _ident("r:d", "klynge", post="r:d"), _par("b", "f")]
    assert rc.familie_udfald(raekker, _dg_poster("b", "d", "f"))["opgaver"] == [_mangler("b", "f")]


def test_familie_udfald_uens_klausuler_forudses():
    """Byggerens stop `flere_klausuler` (B37o) kom først i S8. Klausulen er det første barns, også når det er taget ud (som udvaelg_familie.sql)."""
    dg, f, b, c = _dg_poster("b", "c", "f"), _ident("r:f"), _ident("r:b"), _ident("r:c")
    uens = [_par("b", "f"), _par("c", "f", klausul=80)]
    assert rc.familie_udfald([f, b, c, *uens], dg)["uens_klausuler"] == ["f"]
    assert rc.familie_udfald([f, c, *uens], dg)["uens_klausuler"] == ["f"]
    assert rc.familie_udfald([f, b, *uens], dg)["uens_klausuler"] == []
    assert rc.familie_udfald([f, b, c, _par("b", "f"), _par("c", "f", count=2)], dg)["uens_klausuler"] == ["f"]
    assert rc.familie_udfald([_ident("r:f", "kort_samme", person_id=7), b, c, *uens], dg)["uens_klausuler"] == []   # familien skrives slet ikke


@pytest.mark.parametrize("raekker, par, ventet", [
    # barnet og forælderen er samme person: i samme gruppe, eller bundet til den samme person i databasen
    ([_ident("r:f", "klynge", post="r:b"), _ident("r:b", "klynge", post="r:b")], [_par("b", "f")], {"samme_person": [["b", "f"]], "to_foraeldre": []}),
    ([_ident("r:f", "kort_samme", person_id=7), _ident("r:b", "kort_samme", person_id=7)], [_par("b", "f")], {"samme_person": [["b", "f"]], "to_foraeldre": []}),
    # barnet ville blive skrevet i to familier: to forældre med hver sin post, også når de to er samme person
    ([_ident("r:f"), _ident("r:g"), _ident("r:b")], [_par("b", "f"), _par("b", "g")], {"samme_person": [], "to_foraeldre": [["b", "f", "g"]]}),
    ([_ident("r:f", "klynge", post="r:g"), _ident("r:g", "klynge", post="r:g"), _ident("r:b")], [_par("b", "f"), _par("b", "g")],
     {"samme_person": [], "to_foraeldre": [["b", "f", "g"]]}),
    # kun det ene led bliver skrevet: den anden forælder findes i forvejen eller er taget ud
    ([_ident("r:f"), _ident("r:g", "kort_samme", person_id=7), _ident("r:b")], [_par("b", "f"), _par("b", "g")], {"samme_person": [], "to_foraeldre": []}),
    ([_ident("r:f"), _ident("r:b")], [_par("b", "f"), _par("b", "g")], {"samme_person": [], "to_foraeldre": []}),
])
def test_familiens_umulige_svar(raekker, par, ventet):
    """Serveren afviser begge dele med FAMILY_CREATE_BARN_KONFLIKT, men først i S8, når hovedgodkendelsen er låst."""
    assert rc.familie_fejl(rc.familie_led([*raekker, *par], _dg_poster("b", "f", "g"))) == ventet


def test_barn_med_to_foraeldre_stopper_foer_godkendelsen_fryses(tmp_path):
    m, gate, psql = _findes_miljoe(tmp_path, _par("h-1", "b/1"), _par("h-1", "c/1", klausul=80))
    m.pakke([m.kort_afg(kg.persona_noegle("rygrad:p-1"), kg.persona_input_sha256(gate.gd, gate.gd["klynger"][0]), "ny_person")])
    dg = json.loads(json.dumps(psql().over["udvaelg_godkendelse.sql"]))
    dg["doedsgrundlag"].append({"noegle": {"record_key": "c/1", "klasse": "person_from_persona"},
                                "grundlag": bim.doedsgrundlag("rygrad:p-3", [1700], False, KP["doedsgraense"]), "tekster": []})
    dg["stamtavle_personas"].append("rygrad:p-3")
    gate.gd["klynger"].append(_klynge(["rygrad:p-3"], "ny_person", klynge_id=H("4")))
    res = m.koer("apply", Runner(), psql(**{"udvaelg_godkendelse.sql": dg}), gate)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_FAMILIE_TO_FORAELDRE") and "h-1" in res["fejl"], res
    assert not (_frossen(tmp_path) / "01-godkendelse.json").exists()


@pytest.mark.parametrize("person_id", [101, 303])
def test_aegtefaelle_som_er_hovedpersonens_barn_stopper_foer_tillaegget_fryses(tmp_path, med_tillaeg, person_id):
    """h-1 er barn af b/1, og ægtefællen til b/1 er besvaret »samme person« som h-1's person: FAMILY_CREATE_BARN_KONFLIKT eller FAMILY_MARRIAGE_AFVIGER i S8."""
    m, gate, psql = _findes_miljoe(tmp_path, _par("h-1", "b/1"))
    a = tillaeg_data()["aegtefaeller"][0]
    a = {**a, "vielser": [{**v, "hovedperson": "rygrad:p-2"} for v in a["vielser"]]}
    b = gate_dict("B", (a["persona_key"],), "kort", [(101, 0.6), (303, 0.6)])
    m.pakke([*read(m.afg)["afgoerelser"], m.kort_afg(kg.persona_noegle(a["persona_key"]), kg.persona_input_sha256(b, b["klynger"][0]), f"kort_samme:{person_id}")])
    ps = psql(**{"udvaelg_tillaeg.sql": {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data(a, hovedposter={
        "rygrad:p-1": {"grundlag": "kort_samme", "person_id": 101}, "rygrad:p-2": {"grundlag": "ny_person"}})}})
    res = m.koer_alle(Runner(), ps, lambda eksport, led, t: b if led == "B" else gate.gd)
    if person_id == 303:
        assert res["status"] == "faerdig", res
        return
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "tillaeg" and res["fejl"].startswith("KAEDE_FAMILIE_SAMME_PERSON") and "h-1" in res["fejl"], res
    assert not list(_frossen(tmp_path).glob("*-tillaeg.json"))


def test_aegteskab_opgaver_for_en_hovedperson_der_findes_i_forvejen():
    v = lambda n, h: {"noegle": n, "hovedperson": h, "klausul": "opdigtet"}  # noqa: E731
    data = {"hovedposter": {"r:f": {"grundlag": "kort_samme", "person_id": 7}, "r:b": {"grundlag": "ny_person"}},
            "aegtefaeller": [{"persona_key": "f#1", "vielser": [v("n1", "r:f")]}, {"persona_key": "f#2", "vielser": [v("n2", "r:f")]},
                             {"persona_key": "b#1", "vielser": [v("n3", "r:b")]}]}
    assert rc.aegteskab_opgaver(data, _dg_poster("b", "f")) == [{"art": "aegteskab_mangler", "post": "f", "antal": 2}]


def _findes_miljoe(tmp_path, *par):
    """Gate A med h-1 (rygrad:p-1), der kan være prod-person 101, og b/1 (rygrad:p-2), der er barnet i parret b/1:h-1."""
    gd = gate_dict("A", ("rygrad:p-1",), "kort", [(101, 0.6)])
    gd["klynger"].append(_klynge(["rygrad:p-2"], "ny_person", klynge_id=H("3")))
    m = Miljoe(tmp_path)
    sha = kg.persona_input_sha256(gd, gd["klynger"][0])
    m.pakke([m.kort_afg(kg.persona_noegle("rygrad:p-1"), sha, "kort_samme:101")])
    m.godkendelse_input = m.inp("g-par.json", {"disposition": [], "par": list(par) or [_par("b/1", "h-1")], "navnepar": []})
    dg = [{"noegle": {"record_key": rk, "klasse": "person_from_persona"}, "grundlag": bim.doedsgrundlag(pk, [1700], False, KP["doedsgraense"]), "tekster": []}
          for rk, pk in (("h-1", "rygrad:p-1"), ("b/1", "rygrad:p-2"))]
    base = {"import_id": IMPORT_ID, "koersel": 1, "kort": []}
    psql = lambda **o: Psql(IMPORT_ID, **{"udvaelg_godkendelse.sql": {**base, "doedsgrundlag": dg, "slaegt": [], "disposition": [], "par": [], "oprettelsesposter": {},  # noqa: E731
                                          "s3_manifester": [], "stamtavle_personas": ["rygrad:p-1", "rygrad:p-2"], "huller": [], "findes": [], "noegler": noegler(poster=["h-1", "b/1", "rygrad:p-9"])},
                                          "udvaelg_tillaeg.sql": {**base, **tillaeg_data(hovedposter={"rygrad:p-1": {"grundlag": "kort_samme", "person_id": 101}})}, **o})
    return m, FastGate(gd), psql


def test_samme_person_paa_foraelderen_giver_opgaver_foer_frysningen_og_en_faerdig_import(tmp_path, med_tillaeg):
    """Klik-arkets review, fund 1: før stoppede S8 med MANIFEST_ELEMENT_KORT (prod_person), efter at godkendelsen var låst."""
    m, gate, psql = _findes_miljoe(tmp_path)
    led = {"art": "foraelder_mangler", "barn": "b/1", "foraelder": "h-1", "findes": ["h-1"]}
    res = m.koer("apply", Runner(), psql(), gate)
    assert res["status"] == "venter_paa_autorisation" and res["stoppet_ved"] == "godkendelse" and res["opgaver"] == [led], res
    # ægtefællen i tillægget kan ikke oprettes hos en person, der findes i forvejen: hun tages ud, og ægteskabet bliver en opgave
    a = tillaeg_data()["aegtefaeller"][0]
    b = gate_dict("B", (a["persona_key"],))
    m.pakke([*read(m.afg)["afgoerelser"], m.kort_afg(kg.persona_noegle(a["persona_key"]), kg.persona_input_sha256(b, b["klynger"][0]), kg.OPRET_IKKE)])
    ps = psql(**{"udvaelg_tillaeg.sql": {"import_id": IMPORT_ID, "koersel": 1, "kort": [], **tillaeg_data({**a, "hovedperson_egen": False},
                                                                                                         hovedposter={"rygrad:p-1": {"grundlag": "kort_samme", "person_id": 101}})}})
    n = Miljoe(tmp_path / "ny")
    n.afg, n.sha, n.godkendelse_input = m.afg, m.sha, m.godkendelse_input
    res = n.koer_alle(Runner(), ps, gate)
    opgaver = [led, {"art": "aegteskab_mangler", "post": "h-1", "antal": 1}]
    assert res["status"] == "faerdig" and res["opgaver"] == opgaver, res
    ps.status = "skrevet"   # en genkørsel af den skrevne import viser dem stadig, læst af de frosne filer
    igen = n.koer("apply", Runner(), ps, gate)
    assert igen["allerede_skrevet"] is True and igen["opgaver"] == opgaver


def test_foraelder_i_en_gruppe_beholder_sine_boern():
    """udvaelg_familie.sql's `foraelder_egen` er sand for enhver post, hvis person importen har oprettet, også et gruppemedlem, der ikke er oprettelsesposten:
    børnene skrives, så de må ikke stå som opgave. Kun barnets egen post kræves (FAMILY_CREATE_BARN_PERSONA)."""
    dg = [{"noegle": {"record_key": x, "klasse": "person_from_persona"}, "grundlag": {"persona_key": "rygrad:" + x}} for x in ("f1", "f2", "b1", "b2")]
    k = {"occurrence_key": "o", "char_from": 0, "char_to": 5, "ref": {"sex": "mand"}}
    klynge = {"grundlag": "klynge", "klynge": "k" * 64, "oprettelsespost": "rygrad:f1"}
    raekker = [{"art": "identitet", "noegle": "rygrad:f1", "vaerdi": klynge}, {"art": "identitet", "noegle": "rygrad:f2", "vaerdi": klynge},
               {"art": "identitet", "noegle": "rygrad:b1", "vaerdi": {"grundlag": "ny_person"}}, {"art": "identitet", "noegle": "rygrad:b2", "vaerdi": {"grundlag": "ny_person"}},
               *({"art": "foraeldre_par", "noegle": n, "vaerdi": {"klausuler": [k]}} for n in ("b1:f2", "f2:b2"))]
    assert rc.familie_udfald(raekker, dg) == {"opgaver": [{"art": "foraelder_mangler", "barn": "f2", "foraelder": "b2", "findes": []}], "uens_klausuler": []}


@pytest.mark.parametrize("svar, stopper", [("ny_person", True), ("kort_samme:101", False)])
def test_post_der_har_en_person_i_forvejen_stopper_foer_godkendelsen_fryses(tmp_path, svar, stopper):
    """S5 opretter ingen person for en post, der har en i forvejen (PERSON_FROM_PERSONA_PERSON_FINDES); da var godkendelsen låst."""
    m, gate, psql = _findes_miljoe(tmp_path)
    m.pakke([m.kort_afg(kg.persona_noegle("rygrad:p-1"), kg.persona_input_sha256(gate.gd, gate.gd["klynger"][0]), svar)])
    data = {**psql().over["udvaelg_godkendelse.sql"], "findes": ["h-1"]}
    res = m.koer("apply", Runner(), psql(**{"udvaelg_godkendelse.sql": data}), gate)
    if not stopper:
        assert res["status"] == "venter_paa_autorisation", res
        return
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_POST_HAR_PERSON") and "h-1" in res["fejl"], res
    assert not (_frossen(tmp_path) / "01-godkendelse.json").exists()


def test_uens_boerneklausuler_stopper_foer_godkendelsen_fryses(tmp_path):
    m, gate, psql = _findes_miljoe(tmp_path, _par("h-1", "b/1"), _par("c/1", "b/1", klausul=80))
    m.pakke([m.kort_afg(kg.persona_noegle("rygrad:p-1"), kg.persona_input_sha256(gate.gd, gate.gd["klynger"][0]), "ny_person")])
    dg = json.loads(json.dumps(psql().over["udvaelg_godkendelse.sql"]))
    dg["doedsgrundlag"].append({"noegle": {"record_key": "c/1", "klasse": "person_from_persona"},
                                "grundlag": bim.doedsgrundlag("rygrad:p-3", [1700], False, KP["doedsgraense"]), "tekster": []})
    dg["stamtavle_personas"].append("rygrad:p-3")
    gate.gd["klynger"].append(_klynge(["rygrad:p-3"], "ny_person", klynge_id=H("4")))
    res = m.koer("apply", Runner(), psql(**{"udvaelg_godkendelse.sql": dg}), gate)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_FAMILIE_UENS_KLAUSULER") and "b/1" in res["fejl"], res
    assert not (_frossen(tmp_path) / "01-godkendelse.json").exists()


@pytest.mark.parametrize("grund", ["fremmed", "ukendt", "flertydig", "tekst", None])
def test_en_boerneklausul_s8_ikke_kan_bruge_stopper_foer_godkendelsen_fryses(tmp_path, grund):
    """FAMILY_CREATE_KLAUSUL_*: serveren finder klausulen med samme regel; den findes før låsen, så svarene stadig kan ændres."""
    m, gate, psql = _findes_miljoe(tmp_path, _par("h-1", "b/1"))
    m.pakke([m.kort_afg(kg.persona_noegle("rygrad:p-1"), kg.persona_input_sha256(gate.gd, gate.gd["klynger"][0]), "ny_person")])
    p = psql(**{"boerneklausul_kontrol.sql": {"fejl": [{"record_key": "b/1", "grund": grund}] if grund else []}})
    res = m.koer("apply", Runner(), p, gate)
    spurgt = [json.loads(v["klausuler"]) for n, v in p.kald if n == "boerneklausul_kontrol.sql"]
    assert spurgt[0] == [{"record_key": "b/1", "persona_key": "rygrad:p-2", **{f: v for f, v in _par("h-1", "b/1")["vaerdi"]["klausuler"][0].items() if f != "ref"}}]
    if grund is None:
        assert res["status"] == "venter_paa_autorisation", res
        return
    assert res["status"] == "stoppet" and res["fejl"].startswith("KAEDE_FAMILIE_KLAUSUL") and f"b/1 ({grund})" in res["fejl"], res
    assert not (_frossen(tmp_path) / "01-godkendelse.json").exists()


def test_boerneklausuler_er_kun_dem_s8_skriver():
    b, c, f = _ident("r:b"), _ident("r:c"), _ident("r:f")
    dg = _dg_poster("b", "c", "f")
    ud = rc.boerneklausuler([f, b, c, _par("c", "f", klausul=80), _par("b", "f")], dg)
    assert [(x["record_key"], x["char_from"]) for x in ud] == [("f", _par("b", "f")["vaerdi"]["klausuler"][0]["char_from"])]   # det første barns, som S8's
    assert rc.boerneklausuler([_ident("r:f", "kort_samme", person_id=7), b, _par("b", "f")], dg) == []


def test_samme_person_som_en_skjult_person_stopper_foer_tillaegget_fryses(tmp_path, med_tillaeg):
    """Klik-arkets review, fund 2: importen må ikke gifte sig ind i en person, der er skjult for læserne; det stopper, før tillægget låses."""
    a = tillaeg_data()["aegtefaeller"][0]
    b = gate_dict("B", (a["persona_key"],), "kort", [(303, 0.6)])
    m = Miljoe(tmp_path)
    m.pakke([m.kort_afg(kg.persona_noegle(a["persona_key"]), kg.persona_input_sha256(b, b["klynger"][0]), "kort_samme:303")])
    gate = lambda eksport, led, t: b if led == "B" else gate_dict("A")  # noqa: E731
    runner, skjult = Runner(), {rc.MAALPERSON_KONTROL: {"ikke_afdoede": [], "skjulte": [303]}}
    res = m.koer_alle(runner, Psql(IMPORT_ID, **skjult), gate)
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "tillaeg" and res["fejl"].startswith("KAEDE_MAALPERSON_SKJULT") and "303" in res["fejl"], res
    assert not list(_frossen(tmp_path).glob("*-tillaeg.json"))
    assert m.koer_alle(runner, Psql(IMPORT_ID), gate)["status"] == "faerdig"   # personen er gjort synlig i Redaktionen


def test_samme_person_som_en_skjult_person_stopper_foer_hovedgodkendelsen_fryses(tmp_path):
    """Vendt 23/12: serveren kræver grundreglen (private.person_grundregel) af enhver målperson, også en hovedposts. Kæden siger det selv, med personens nummer og en vej videre."""
    gd, noegle, sha = _kort_gate(101, 202)
    m = Miljoe(tmp_path)
    m.pakke([m.kort_afg(noegle, sha, "kort_samme:202")])
    runner = Runner()
    res = m.koer("apply", runner, Psql(IMPORT_ID, **{rc.MAALPERSON_KONTROL: {"ikke_afdoede": [], "skjulte": [202]}}), FastGate(gd))
    assert res["status"] == "stoppet" and res["stoppet_ved"] == "godkendelse" and res["fejl"].startswith("KAEDE_MAALPERSON_SKJULT") and "202" in res["fejl"], res
    assert not (_frossen(tmp_path) / "01-godkendelse.json").exists() and not runner.kald
    assert m.koer("apply", Runner(), Psql(IMPORT_ID), FastGate(gd))["status"] == "venter_paa_autorisation"   # personen er gjort synlig


@pytest.mark.parametrize("fil,kald", [("rygrad_daekning.sql", "red_import_daekning("), ("rygrad_skrevet.sql", "red_import_skrevet(")])
def test_daekningen_beregnes_uden_indlejrede_loekker(fil, kald):
    """Øvelsen på en kopi af prod: med planlæggerens egen plan tog dækningen 27-95 s af prods 120 s. Indstillingen skal stå i transaktionen, før kaldet."""
    sql = "\n".join(l for l in (rc.HER / fil).read_text(encoding="utf-8").splitlines() if not l.startswith("--"))
    assert sql.index("BEGIN") < sql.index("SET LOCAL enable_nestloop = off;") < sql.index("FROM public." + kald if "daekning(" in kald else "SELECT public." + kald)

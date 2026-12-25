"""Hele importkæden for en stamtavle i de ældre årbøgers form: fra korrekturlæst tekst til `red_import_skrevet` gennem den rigtige forberedelse,
den rigtige driver, den rigtige runner og de rigtige writere, på en base med udkastet (docs/evidensbaseret-genimport/ny-udgave/).

Falsk er kun modellens svar og redaktørens valg.  Bogen og alle personer er opdigtede, og facit er skrevet i hånden ud fra bogen.

Brug (fra repo-roden; kun en lokal PostgreSQL, PG*-miljø som test-import-tillaeg.py):
  python3 tests/sql/test-ny-udgave-kaede.py <skabelonbase med udkastet> <præfiks>
Scriptet læser skabelonen (createdb -T) og sletter kun de baser, det selv har oprettet."""
from __future__ import annotations

import contextlib
import functools
import hashlib
import importlib.util
import io
import json
import re
import sys
import tempfile
from collections import Counter
from pathlib import Path

_spec = importlib.util.spec_from_file_location("tillaeg", Path(__file__).with_name("test-import-tillaeg.py"))
T = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(T)
import bogtekst_vaern as bv  # noqa: E402
import build_claude_manifest as bcm  # noqa: E402
import build_clause_ledger  # noqa: E402
import build_import_proposal_manifest as s3  # noqa: E402
import byg_godkendelse_input  # noqa: E402
import claude_profil  # noqa: E402
import evidence_extract  # noqa: E402
import evidence_runner as er  # noqa: E402
import flok_s1  # noqa: E402
import haandark  # noqa: E402
import kildetekst_af_ocr as ko  # noqa: E402
import kort_ark  # noqa: E402
import krydstjek_placering as kt  # noqa: E402
import model_tilladelse as mt  # noqa: E402
import prepare_import_chain as pic  # noqa: E402
import reimport_profile as rp  # noqa: E402
import run_evidence_claude  # noqa: E402
import segment_flok  # noqa: E402
from flok_s4 import overskrifter  # noqa: E402

rc, krav, psql, ROD = T.rc, T.krav, T.psql, T.ROD
BEHOLD: list = []   #: ord, der beholder bindestregen ved linjeskift
KLASSISK, CLI, PREFIX, NOEGLE, RELATIONSPROFIL = "daa-1948-klassisk-v1", "2.1.357", "px:", "px", "relation-persona-px-v3"
#: Stamtavlens opstilling (`form` og `rettelser` som i segment_flok.segmenter) og dens linjer: (kode, navn).
FORMVALG: dict = {}
#: Datoen, hvis alle kildens poster må læses (model-leverandoerer.json); så er der intet håndark.
ALLE_POSTER = None
#: Faren til den, der kan leve: et fornavn alene søges kun hos den nærmeste familie.
FAR = "Finn"
LINJER = (("I", "Ældre slægtsfølge"), ("A", "Den ældre linje"), ("B", "Linje B"))

BOG = """#pdfside 10
**Prøveslægten.**
Indledning om slægten. En ældre Bog giver
følgende Række:
Aage (1701), Fader til
Bent (1725).
#side 1

#pdfside 11
**Stamtavle.**
**A.**
{sp:Den ældre Linje}
Første Slægtled.
{sp:Ole Prøve}, f. 1750 † 1810; g. m. Ane Eksempel. — Børn:
Andet Slægtled.
1. {sp:Karen}, f. 1782 † 1840.
2. {sp:Per} til Testgaard, f. 1785 † 1850. Gift 1° 1812 m. Else Fiktiv, f. 1790 † 1820; 2° 1822 m. Ida Opdigtet, f. 1800 † 1870. — Børn: Tred-
je Slægtled II.
#side 2

#pdfside 12
#hoved Prøveslægten.
Tredje Slægtled.
II.
**Per Prøves Børn**
{k:af første Ægteskab med Else Fiktiv:}
1. {sp:Anna}, f. 1814 † 1880.
2. {sp:Ib}, f. 1816 † 1817.
{k:af andet Ægteskab med Ida Opdigtet:}
2. {sp:Bo}, f. 1824 † 1890.
3. {sp:Ejler}, f. 1845 † 1920, Stamfader til Linjen B.
#side 3

#pdfside 13
**Stamrække.**
**B.**
(Se S. 3).
Første Slægtled.
{sp:Ejler Prøve}, f. 1845 † 1920; g. 1875 m. Eva Digt. — Søn:
Andet Slægtled.
{sp:Finn}, f. 1880 † 1940; g. 1905 m. Lis Vers, f. 1883 † 1946. — Søn:
Tredje Slægtled.
{sp:Jens}, f. 1910.
#side 4
"""
LED = [{"adresse": "I.1", "linjenumre": [5, 5], "pdfsider": [10]}, {"adresse": "I.2", "linjenumre": [6, 6], "pdfsider": [10]}]
AAGE, BENT, OLE, KAREN, PER = "PX-I.1.0-U", "PX-I.2.0-U", "PX-A.1.0-U", "PX-A.2.0-1", "PX-A.2.0-2"
ANNA, IB, BO, EJLER_A = "PX-A.3.II-1", "PX-A.3.II-2a", "PX-A.3.II-2b", "PX-A.3.II-3"
EJLER_B, FINN, JENS = "PX-B.1.0-U", "PX-B.2.0-U", "PX-B.3.0-U"
AFVIGER = [BENT]   #: krydstjekket stopper her, før forældreparrene er erklæret
POSTER = {AAGE, BENT, OLE, KAREN, PER, ANNA, IB, BO, EJLER_A, EJLER_B, FINN, JENS}

#: Ane og Eva har intet fødselsår: Ole døde 1810, og Eva blev gift 1875, så ingen af dem kan leve.
#: Det, modellen læser i hver post: (oplysningstype, bogens ord).  Slægtsteksten har kun slægtsudsagn.
LIV = {OLE: ("Ole Prøve", "f. 1750", "† 1810"), KAREN: ("Karen", "f. 1782", "† 1840"), PER: ("Per", "f. 1785", "† 1850"), ANNA: ("Anna", "f. 1814", "† 1880"),
       IB: ("Ib", "f. 1816", "† 1817"), BO: ("Bo", "f. 1824", "† 1890"), EJLER_A: ("Ejler", "f. 1845", "† 1920"),
       EJLER_B: ("Ejler Prøve", "f. 1845", "† 1920"), FINN: ("Finn", "f. 1880", "† 1940")}
SVAR = {k: [("person.name", n), ("person.birth", f), ("person.death", d)] for k, (n, f, d) in LIV.items()}
SVAR[AAGE] = [("person.name", "Aage"), ("person.floruit", "(1701)")]
SVAR[BENT] = [("person.name", "Bent"), ("person.floruit", "(1725)")]
SVAR[OLE] += [("event.marriage", "g. m. Ane Eksempel"), ("relation.marriage", "Ane Eksempel")]
SVAR[PER] += [("person.estate", "Testgaard"), ("event.marriage", "Gift 1° 1812 m. Else Fiktiv"), ("relation.marriage", "Else Fiktiv"),
              ("event.marriage", "2° 1822 m. Ida Opdigtet"), ("relation.marriage", "Ida Opdigtet")]
SVAR[EJLER_B] += [("event.marriage", "g. 1875 m. Eva Digt"), ("relation.marriage", "Eva Digt")]
SVAR[FINN] += [("event.marriage", "g. 1905 m. Lis Vers"), ("relation.marriage", "Lis Vers")]
SVAR["slaegt-tekst:px"] = [("lineage.introduction", "Indledning om slægten.")]


def laes(sti):
    return json.loads(Path(sti).read_text(encoding="utf-8"))


def skriv(sti, x):
    Path(sti).write_text(json.dumps(x, ensure_ascii=False), encoding="utf-8")
    Path(sti).chmod(0o600)
    return Path(sti)


def fil_sha(sti):
    return hashlib.sha256(Path(sti).read_bytes()).hexdigest()


def stille(f, *arg, **kw):
    """Et værktøjs main: (exit, stdout).  Fejlkoden vises, hvis det ikke går godt."""
    ud, fejl = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(ud), contextlib.redirect_stderr(fejl):
        kode = f(*arg, **kw)
    krav(kode == 0, f"{f.__module__}.{f.__name__}: {kode} {fejl.getvalue().strip()[-600:]}")
    return ud.getvalue()


# --- modellens svar ---------------------------------------------------------------------------------------------------

def paastand(rec, praedikat, vaerdi):
    nr = next((k["ordinal"] for k in rec["clauses"] if vaerdi in er.normalize_ws(k["verbatim_text"])), None)
    krav(nr is not None, f"bogens ord »{vaerdi}« findes ikke i {rec['record_key']}")
    objekt = praedikat.startswith(("relation.", "event."))
    return {"clause_ordinals": [nr], "predicate": praedikat, "value": {"raw": vaerdi, "normalized": None} if objekt else vaerdi, "confidence": 1.0,
            "source_persona_id": rec["persona_id"] if praedikat.startswith("person.") else None}


class Klient:
    """Modellen: svarer altid det samme og husker, hvilke poster den blev spurgt om."""

    def __init__(self):
        self.kald = Counter()

    def __call__(self, _model, rec):
        def run(_argv, cwd=None):
            self.kald[rec["record_key"]] += 1
            besked = json.dumps({"claims": [paastand(rec, p, v) for p, v in SVAR[rec["record_key"]]]}, ensure_ascii=False)
            return "\n".join(map(json.dumps, [{"type": "thread.started"}, {"type": "turn.started"},
                                              {"type": "item.completed", "item": {"type": "agent_message"}},
                                              {"type": "turn.completed", "usage": {"input_tokens": 10, "output_tokens": 5}}])), besked
        return run


# --- bogens filer og profiler -----------------------------------------------------------------------------------------

class Bog:
    """Den opdigtede bogs inputfiler og profiler til kilden `kilde`; `args` er forberedelsens argumenter uden import og mappe."""

    def __init__(self, m, kilde):
        self.m, self.kilde = m, kilde
        r = flok_s1.s1_poster(BOG, LED, slaegtskode="PX", behold_bindestreg=BEHOLD, **FORMVALG)
        krav({f"{p['linje']}-{p['nr_label']}" for p in r["poster"]} == POSTER, "opdelingen giver ikke bogens poster")
        self.kildetekst, sha = r["kildetekst"], r["kildetekst_sha256"]
        for navn, tekst in (("verificeret.txt", BOG), ("rendition.txt", self.kildetekst)):
            (m / navn).write_text(tekst, encoding="utf-8")
        skriv(m / "indledning.json", {"poster": LED})
        skriv(m / "samlede.json", {"behold_bindestreg": BEHOLD})
        sider = [int(x) for x in re.findall(r"(?m)^### PAGE (\d+) ###$", self.kildetekst)]
        cfg = {"citation_label_template": "Prøvebogen side {page_from}", "extractor_version": "px", "observation_extraction_method": "deterministic_segment_v1",
               "rendition_key": "px-tekst", "rendition_kind": "ocr_text", "run_key_prefix": "px:", "schema_version": "px",
               "rendition_metadata": {"edition": "px", "kilde_sha256": hashlib.sha256(BOG.encode()).hexdigest(), "pages": sider}}
        if FORMVALG:
            cfg["rendition_metadata"] |= {"flok_form": FORMVALG["form"], "flok_rettelser_sha256": fil_sha(skriv(m / "rettelser.json", FORMVALG["rettelser"]))}
        forslag_cfg = {**cfg, "observation_extraction_method": "clause_segment_v1", "schema_version": "interpretation-proposal-manifest-v1"}
        base = {"source_id": kilde, "profile_version": "px-v1"}
        regler = claude_profil.klausulregler(claude_profil.load_profile(KLASSISK))["version"]
        n, koder = len(r["poster"]), sorted(k for k, _ in LINJER)
        self.stier: list = []

        def add(slot, navn, **felter):
            self.stier += [f"--{slot}-profil", str(skriv(m / f"{navn}.json", {**base, "profile_id": navn, **felter}))]

        add("struktur", "px-struktur", profile_schema_version=rp.STRUCTURE_PROFILE_SCHEMA_VERSION,
            writer_config={"writer_kind": "structure", "structure_profile_version": "px-v1"},
            struktur={"slaegt": {"slug": "px", "navn": "Prøve", "sorteringsnavn": "Prøve"}, "rod": {"navn": "Prøve", "slaegtsnavn": "Prøve"},
                      "skema": {"kind": "stamtavle", "label": "Stamtavle, Prøvebogen"},
                      "linjer": [{"kode": k, "canonical_label": k, "navn": navn, "sort_order": i} for i, (k, navn) in
                                 enumerate(LINJER, 1)]})
        for kind, antal in (("person_post", n), ("slaegt_tekst", 1)):
            w = {**cfg, "helpost_observation_kind": kind}
            add("kilde", f"px-kilde-{kind}", profile_schema_version=rp.PROFILE_SCHEMA_VERSION, raw_text_sha256=sha, segment_version="px",
                writer_config=w, expected_counts={"source_evidence": antal, "person_creates": 0})
            add("klausul", f"px-klausul-{kind}", profile_schema_version=rp.CLAUSE_PROFILE_SCHEMA_VERSION, raw_text_sha256=sha, clause_rules_version=regler,
                segmenter_version=build_clause_ledger.segmenter_version(),
                writer_config={**w, "observation_extraction_method": "clause_segment_v1", "text_form": "folded_projection@anywhere"},
                expected_counts={"clause_evidence": antal, "source_evidence": 0, "person_creates": 0})
        for navn, skabelon, over in (("model", "interpretation-proposal-v3", {"helpost_observation_kind": "person_post", "uafklarede_forslag": True}),
                                     ("slaegtstekst", "slaegt-tekst-interpretation-proposal-v3", {"helpost_observation_kind": "slaegt_tekst"}),
                                     ("haand", "interpretation-proposal-v3", {"helpost_observation_kind": "person_post", "forslag_ophav": "menneske"})):
            if navn == "haand" and ALLE_POSTER:
                continue
            p = laes(T.PROFILER / f"daa-2018-20-r2-{skabelon}.json")
            add("forslag", f"px-forslag-{navn}", **{k: v for k, v in p.items() if k not in base and k != "profile_id"}
                | {"edition": "px", "writer_config": {**forslag_cfg, **over}})
        alle = sorted([*LED, *segment_flok.segmenter(BOG, **FORMVALG)["poster"]], key=lambda p: p["linjenumre"])
        antal_h = len(overskrifter(BOG, ko.omform(BOG, behold_bindestreg=BEHOLD, poster=alle), FORMVALG.get("form", "klassisk"))) + bool(LED)
        for slot, klasse, antal, w in (("persona", "record_persona_create", n, {"helpost_observation_kind": "person_post", "persona_key_prefix": PREFIX}),
                                       ("header", "header_evidence", antal_h, {}), ("placering", "record_placement", n, {})):
            ekstra = {"header_profile": {"grammar": "flok", "entry_codes": koder, "run_key": "px-h", "slaegtskode": "PX"}} if slot == "header" else {}
            add(slot, f"px-{slot}", profile_schema_version=next(s for s, k in rc.bim.PROFILSKEMA_KLASSE.items() if k == klasse), raw_text_sha256=sha,
                writer_config={**cfg, "observation_extraction_method": "deterministic_header_v1" if slot != "persona" else cfg["observation_extraction_method"], **w},
                expected_counts={klasse: antal, "source_evidence": 0, "person_creates": 0}, **ekstra)
        for slot, fil in (("rygrad", "rygrad"), ("relationspersona", "relation-persona")):
            p = laes(T.PROFILER / f"daa-2018-20-r2-{fil}-v1.json")
            gammel = p["writer_config"]
            meta = {**cfg["rendition_metadata"], **{k: gammel["rendition_metadata"][k] for k in ("rygrad", "relation_profile") if k in gammel["rendition_metadata"]}}
            for sted in (meta, meta.get("rygrad", {})):
                if "relation_profile" in sted:
                    sted["relation_profile"] = RELATIONSPROFIL
            w = {**cfg, **{k: gammel[k] for k in ("observation_extraction_method", "schema_version")}, "rendition_metadata": meta}
            if slot == "rygrad":
                # Porten slår kun to personer sammen af sig selv ved fuldt sammenfald; med 7b's 0,7 er navnet og ét årstal nok.
                meta["rygrad"]["klynge"]["sikker"] = "1"
                w |= {"helpost_observation_kind": "person_post", "persona_key_prefix": PREFIX, "doedsgraense": 1906, "doedsregel_version": 2, "uafklarede_forslag": True, "kan_leve": True,
                      "mor_af_overskrift": True}
            add(slot, f"px-{slot}", profile_schema_version=p["profile_schema_version"], raw_text_sha256=sha, writer_config=w, expected_counts=p["expected_counts"])

    def fase1(self, ud, import_id):
        stille(pic.main, ["--rendition", str(self.m / "rendition.txt"), "--verificeret", str(self.m / "verificeret.txt"), "--indledning", str(self.m / "indledning.json"),
                          "--saml-orddeling", str(self.m / "samlede.json"), "--fortolkningsprofil", KLASSISK, "--import-id", import_id, "--import-key", NOEGLE,
                          *(["--flok-form", FORMVALG["form"], "--flok-rettelser", str(self.m / "rettelser.json")] if FORMVALG else []), *self.stier, "--ud-mappe", str(ud)])
        return fil_sha(ud / rc.FASE1_GRUNDLAG)

    def positivliste(self):
        poster = mt.poster_af_kilden(BOG, LED, slaegtskode="PX", slug="px", segment_facit=segment_flok.segmenter(BOG, **FORMVALG)["rapport"], behold_bindestreg=BEHOLD, **FORMVALG)
        afg = {p["record_key"]: {"tekst_sha256": er.sha256_text(p["tekst"]), "grunde": p["andre"]} for p in poster if p["andre"]}
        liste = mt.byg_liste(poster, afg, kilde="px", alle_poster=bool(ALLE_POSTER))
        krav([u["record_key"] for u in liste["udelukkede"]] == ([] if ALLE_POSTER else [JENS]), f"udelukket: {[u['record_key'] for u in liste['udelukkede']]}")
        return liste


# --- kæden ------------------------------------------------------------------------------------------------------------

AKTOER = "15300000-0000-4000-8000-000000000001"   #: den ene redaktør, e2e-bootstrap.sql opretter
REDAKTOER = f"SELECT set_config('request.jwt.claim.sub','{AKTOER}',false) IS NOT NULL"


class Import(T.Kaede):
    """T.Kaede's driverkald på en kæde, der er lavet af forberedelsen i stedet for af en fixture."""

    def __init__(self, db, m):
        self.db, self.m, self.mappe, self.renviron, self.relation, self.afg, self.par, self.navn = db, m, m, None, None, [], [], NOEGLE

    def l1a(self, fase, sha1, sha2=None, **kw):
        """--apply, til kæden stopper af en anden grund end en manglende autorisation.  Autorisationerne står i en kørselskopi af kaede.json."""
        sti = fase / "koersel.json"
        if not sti.exists():
            skriv(sti, laes(fase / rc.ORIGINAL))
        T.os.environ["PGDATABASE"] = self.db
        try:
            for _ in range(40):
                r = rc.koer_kaede(sti, modus="apply", runner=self.runner, psql=rc.standard_psql, fase1_sha=sha1, fase2_sha=sha2, **kw)
                if r["status"] != "venter_paa_autorisation":
                    return r
                kaede = laes(sti)
                trin = next(s for s in kaede["steps"] if s["navn"] == r["stoppet_ved"])
                trin["authorization"] = self.autoriser(sti.parent / trin["manifest"])
                skriv(sti, kaede)
        finally:
            T.os.environ.pop("PGDATABASE", None)
        krav(False, "L1a stopper ikke")

    def udtraekkets_filer(self, fase2, bog, liste):
        """S3: modellens og håndens svarfiler, bygget af kædens egne S1- og S2-manifester."""
        m, manifester = self.m, {}
        for trin in laes(fase2 / "kaede.json")["steps"]:
            if trin["klasse"] in ("source_evidence", "clause_evidence"):
                x = laes(fase2 / trin["manifest"])
                art = laes(fase2 / trin["profil"])["writer_config"]["helpost_observation_kind"]
                manifester[trin["klasse"], art] = x
        lev = {"schema_version": "model-leverandoerer-1.0", "kilder": {"px": {
            "leverandoerer": ["anthropic"], "liste_sha256": liste["liste_sha256"], "antal_tilladte": len(liste["tilladte"]),
            "antal_udelukkede": len(liste["udelukkede"]), "koersel_godkendt": {"dato": "2026-01-01", "manifester": []}, **({"alle_poster": ALLE_POSTER} if ALLE_POSTER else {})}}}
        skriv(m / "positivliste.json", liste)
        ud, self.s3_input = [], {}
        for art in ("person_post", "slaegt_tekst"):
            s1, s2 = manifester["source_evidence", art], manifester["clause_evidence", art]
            ri = bcm.byg_input(s1, s2, bog.kildetekst, source_id=bog.kilde, persona_key_prefix=PREFIX, liste=liste, leverandoerer=lev, kilde="px")
            forslag = laes(m / ("px-forslag-model.json" if art == "person_post" else "px-forslag-slaegtstekst.json"))
            manifest = bcm.byg_manifest(ri, profil=claude_profil.load_profile(KLASSISK), forslagsprofil=forslag, liste=liste, kilde="px", restore_identity="px", cli_version=CLI)
            lev["kilder"]["px"]["koersel_godkendt"]["manifester"].append(manifest["manifest_sha256"])
            filer = {"manifest": manifest, "runner-input": ri, "forslagsprofil": forslag}
            skriv(m / "leverandoerer.json", lev)
            for navn, x in filer.items():
                skriv(m / f"{art}-{navn}.json", x)
            klient = Klient()
            stille(run_evidence_claude.main, [*(x for n in filer for x in (f"--{n}", str(m / f"{art}-{n}.json"))), "--positivliste", str(m / "positivliste.json"),
                                              "--cache-dir", str(m / f"lager-{art}"), "--ud", str(m / f"{art}-svar.json"), "--approved-sha256", manifest["manifest_sha256"]],
                   kald=klient, cli_version=lambda: CLI, leverandoerfil=m / "leverandoerer.json")
            krav((ALLE_POSTER or JENS not in klient.kald) and set(klient.kald) == set(ri["records"]), "modellen blev spurgt om de forkerte poster")
            ud.append((forslag["profile_id"], m / f"{art}-svar.json", manifest, ri))
        if ALLE_POSTER:
            return ud
        s1, s2 = manifester["source_evidence", "person_post"], manifester["clause_evidence", "person_post"]
        hri = bcm.udskaer(s1, s2, bog.kildetekst, liste, source_id=bog.kilde, persona_key_prefix=PREFIX, udelukkede=True)
        profil = laes(m / "px-forslag-haand.json")
        manifest, svar = haandark.laes_svar({"schema_version": "haand-svar-1.0", "ark_sha256": bcm.input_sha256(hri),
                                             "svar": {JENS: {"person.name": "Jens", "person.birth": "f. 1910"}}}, hri, forslagsprofil=profil, restore_identity="px")
        ud.append((profil["profile_id"], skriv(m / "haand-svar.json", svar), manifest, hri))
        return ud


    def erklaer_par(self):
        """Bogens ældre følge har ingen tal: Aage er far til Bent, og Bent til linje A's stamfader.  Belægget er forælderens egen tekst."""
        tekster = {op["source_record_key"]: op["verbatim_text"] for trin in laes(self.fase2 / "kaede.json")["steps"] if trin["klasse"] == "source_evidence"
                   for op in laes(self.fase2 / trin["manifest"])["operations"]}
        profil = next(p for p in laes(self.fase2 / "pakke.json")["profiles"] if p["profile_id"] == "px-placering")
        afg = [{"noegle": {"record_key": barn, "klasse": "record_placement", "praedikat": kt.ERKLAERET}, "art": "kort", "profile_id": profil["profile_id"],
                "input_sha256": kt.erklaering_input_sha256(barn, far, er.sha256_text(tekster[far])),
                "valg": {"foraelder": far, "konfidens": "sandsynlig", "klausuler": [[0, len(tekster[far])]]}, "begrundelse": "den ældre følge"}
               for far, barn in ((AAGE, BENT), (BENT, OLE))]
        sti = skriv(self.m / "krydstjek.json", {"schema_version": T.SCHEMA_VERSION, "import_key": NOEGLE, "runner_output": [], "profiles": [profil], "afgoerelser": afg})
        self.par_kald = {"krydstjek_afgoerelser": sti, "krydstjek_afgoerelser_sha": fil_sha(sti)}

    # --- L1b ---

    def pak(self, tom=False):
        """L1b's afgørelsespakke og godkendelsens input, lavet af kortarkets kommando og byg_godkendelse_input.py."""
        if tom:
            profiler = [rp.load_profile(self.fase2 / p) for p in (rc.RYGRAD_PROFIL, rc.RELATIONSPERSONA_PROFIL)]
            skriv(self.m / "l1b.json", {"schema_version": T.SCHEMA_VERSION, "import_key": NOEGLE, "runner_output": [], "afgoerelser": [],
                                        "profiles": [{n: p[n] for n in ("profile_id", "profile_sha256")} for p in profiler]})
        stille(byg_godkendelse_input.main, ["--kaede", str(self.kaedefil), "--fase1-sha256", self.sha1, "--fase2-sha256", self.sha2,
                                            "--krydstjek-afgoerelser", str(self.par_kald["krydstjek_afgoerelser"]),
                                            "--krydstjek-afgoerelser-sha256", self.par_kald["krydstjek_afgoerelser_sha"],
                                            "--afgoerelser", str(self.m / "l1b.json"), "--afgoerelser-sha256", fil_sha(self.m / "l1b.json"),
                                            "--ud", str(self.m / "godkendelse-input.json")], psql=self.psql)

    def psql(self, *arg, **kw):
        T.os.environ["PGDATABASE"] = self.db
        try:
            return rc.standard_psql(*arg, **kw)
        finally:
            T.os.environ.pop("PGDATABASE", None)

    def driver(self, modus="apply"):
        filer = {n: self.m / f for n, f in (("afgoerelser", "l1b.json"), ("godkendelse_input", "godkendelse-input.json"))}
        if (self.m / "relationspersona.json").exists():
            filer["relationspersona_manifest"] = self.m / "relationspersona.json"
        T.os.environ["PGDATABASE"] = self.db
        try:
            return rc.koer_rygrad(self.kaedefil, modus=modus, runner=self.runner, psql=rc.standard_psql, gate=rc.standard_gate, s3_pakke_sha=self.s3_pakke,
                                  s3_manifester=self.s3, udelukkede=self.m / "positivliste.json", **filer, **{f"{n}_sha": fil_sha(f) for n, f in filer.items()})
        finally:
            T.os.environ.pop("PGDATABASE", None)

    def udtraek(self):
        """Ægtefællernes personaer: serverens input, det rigtige udtræk (v3) og den rigtige manifestbygger."""
        m = self.m
        r = T.sh("psql", "-X", "-v", f"actor={AKTOER}", "-v", f"source_id={self.bog.kilde}", "-f", T.SCRIPTS / "relation_persona_input.sql", db=self.db)
        krav(r.returncode == 0, f"v1-input: {r.stderr[-400:]}")
        (m / "v1.json").write_text(r.stdout, encoding="utf-8")
        r = T.sh("psql", "-XAtq", "-v", f"actor={AKTOER}", "-v", f"source={self.bog.kilde}", "-f", T.SCRIPTS / "relation_v3_rows.sql", db=self.db)
        krav(r.returncode == 0, f"v3-input: {r.stderr[-400:]}")
        (m / "v3.json").write_text(r.stdout, encoding="utf-8")
        r = T.sh(sys.executable, T.SCRIPTS / "relation_persona_extract_v3.py", "--input", m / "v1.json", "--v3-input", m / "v3.json", "--profile",
                 skriv(m / "relationsprofil.json", {"relation_profile": RELATIONSPROFIL, "predicate_forms": {"relation.marriage": "v3"}, "text_form": "raw"}),
                 "--out", m / "udtraek.json")
        krav(r.returncode == 0, f"udtræk: {r.stderr[-400:]}")
        stille(T.brm.main, ["--udtraek", str(m / "udtraek.json"), "--profil", str(self.fase2 / rc.RELATIONSPERSONA_PROFIL), "--pakke", str(self.fase2 / "pakke.json"),
                            "--preview", str(self.fase2 / "preview.json"), "--v1-input", str(m / "v1.json"), "--import-id", self.import_id, "--ud", str(m / "relationspersona.json")])

    def ark(self, runde):
        """Et nyt kortark, redaktørens svar og den forseglede pakke.  Tidligere svar følger med, som når projektejeren svarer ad flere gange."""
        ny = self.m / f"ark-{runde}"
        stille(kort_ark.main, ["byg", "--kaede", str(self.kaedefil), "--godkendelse-input", str(self.m / "godkendelse-input.json"), "--ud", str(ny),
                               "--udelukkede", str(self.m / "positivliste.json"), "--erklaeringer", str(self.m / "erklaeringer.json")], psql=self.psql)
        for fil in ny.iterdir():
            krav(ALLE_POSTER or not re.search(r"\bJens\b|1910", fil.read_text(encoding="utf-8")), f"{fil.name} viser den, der kan leve")
        ark, sha = laes(ny / "ark.json"), kort_ark.ark_sha256(laes(ny / "ark.json"))
        svar = {q["id"]: {"valg": vaelg(q), "tid": 0, "binding": q["binding_sha256"]} for kort in ark["kort"] for q in kort["spoergsmaal"]}
        skriv(ny / "svar.json", {"skema": kort_ark.SVAR_SKEMA, "ark_sha256": sha, "opdigtet": False, "svar": svar, "bekraeftelser": {}})
        self.runder += ["--ark", str(ny), "--ark-sha256", sha, "--svar", str(ny / "svar.json")]
        (self.m / "l1b.json").unlink(missing_ok=True)
        stille(kort_ark.main, ["indlaes", *self.runder, "--aktuelt", str(ny), "--import-key", NOEGLE, "--ud", str(self.m / "l1b.json")])
        self.pak()
        return ark


def opret_import(db, m):
    """Kilden, relationsprofilen, skriverprofilerne og importen, med de rigtige scripts.  Giver (Bog, import-id)."""
    sidekort = flok_s1.s1_poster(BOG, LED, slaegtskode="PX", behold_bindestreg=BEHOLD, **FORMVALG)["sidekort"]
    skriv(m / "sidekort.json", sidekort)
    kilde = int(psql(db, ROD / "tools/ny-udgave/opret-kilde.sql", "-v", f"import_key={NOEGLE}", "-v", "titel=Prøvebogen", "-v", "udgave=1900", "-v", "aar=1900",
                     "-v", f"sidekort_fil={m / 'sidekort.json'}").splitlines()[-1])
    psql(db, ROD / "tools/ny-udgave/opret-relationsprofil.sql", "-v", f"import_key={NOEGLE}", "-v", f"profil={RELATIONSPROFIL}", "-v", "tekstform=raw",
         "-v", "vielsesform=klassisk")
    bog = Bog(m, kilde)
    stille(pic.main, ["--kun-profiler", *bog.stier, "--ud-mappe", str(m / "profilsaet")])
    registreret = laes(m / "profilsaet" / rc.IMPORT_PROFILER_FIL)
    filer = {p["profile_id"]: p for p in map(laes, m.glob("px-*.json"))}
    skriv(m / "registrering.json", [{**r, "source_id": kilde, "profile_version": filer[r["profile_id"]]["profile_version"], "writer_config": filer[r["profile_id"]]["writer_config"]}
                                    for r in registreret])
    skriv(m / "import-saet.json", registreret)
    (m / "opret.sql").write_text(f"""\\set r `cat '{m}/registrering.json'`
\\set s `cat '{m}/import-saet.json'`
BEGIN;
{REDAKTOER} \\g /dev/null
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT x.source_id,x.profile_id,x.profile_version,x.profile_sha256,x.writer_config
  FROM jsonb_to_recordset(:'r'::jsonb) x(source_id bigint,profile_id text,profile_version text,profile_sha256 text,writer_config jsonb);
SELECT public.red_create_import('{NOEGLE}',{kilde},:'s'::jsonb);
COMMIT;
""", encoding="utf-8")
    return bog, psql(db, m / "opret.sql").splitlines()[-1]


OMTALER = """SELECT jsonb_agg(jsonb_build_object('record_key',r.record_key,'mention_id',s.id) ORDER BY r.record_key)
  FROM private.source_record r
  JOIN private.source_record_anchor_current a ON a.source_record_id=r.id
  JOIN private.source_observation o ON o.occurrence_id=a.occurrence_id AND o.observation_kind='person_post'
  JOIN private.source_mention s ON s.observation_id=o.id WHERE r.source_id=%d"""


def l1a(db, m):
    bog, import_id = opret_import(db, m)
    k = Import(db, m)
    k.import_id, k.bog, k.liste = import_id, bog, bog.positivliste()
    k.sha1 = bog.fase1(m / "fase1", import_id)
    r = k.l1a(m / "fase1", k.sha1, stop_foer_s4=True)
    krav(r["status"] == "venter_paa_manifest", f"fase 1: {json.dumps(r, ensure_ascii=False)[:900]}")
    T.ok("S0-S2 er skrevet, og fase 1 venter på omtalerne")
    skriv(m / "omtaler.json", {"import_id": import_id, "source_id": bog.kilde, "mentions": json.loads(psql(db, OMTALER % bog.kilde) or "null")})
    stille(pic.main, ["--fra", str(m / "fase1"), "--fase1-sha256", k.sha1, "--mentions", str(m / "omtaler.json"), "--ud-mappe", str(m / "fase2")])
    k.fase2, k.sha2 = m / "fase2", fil_sha(m / "fase2" / rc.FASE2_GRUNDLAG)
    r = k.l1a(k.fase2, k.sha1, k.sha2, stop_foer_s4=True)
    krav(r["status"] == "klar_til_s3", f"fase 2: {json.dumps(r, ensure_ascii=False)[:900]}")
    T.ok("S2b er skrevet")

    svar = k.udtraekkets_filer(k.fase2, bog, k.liste)
    stille(pic.main, ["--fra", str(k.fase2), "--fase2-sha256", k.sha2, *(a for _, sti, _, _ in svar for a in ("--s3-output", str(sti))), "--ud-mappe", str(m / "s3")])
    pakke = laes(m / "s3" / "s3-pakke.json")
    k.s3_pakke, k.s3 = rc.package_sha256(pakke), []
    for i, (profil_id, _, runner, ri) in enumerate(svar):
        profil = rp.load_profile(next(sti for sti in m.glob("px-forslag-*.json") if laes(sti)["profile_id"] == profil_id), allow_proposal=True)
        manifest = s3.build_manifest(pakke, profil, runner, ri["records"], import_id=import_id, expected_package_sha=k.s3_pakke)
        k.s3.append(skriv(m / f"s3-{i}.json", manifest))
        kode, status = k.direkte(k.s3[-1])
        krav(kode == 0 and status == "finalized", f"S3 {profil_id}: {status}")
    T.ok("S3: modellens, håndens og slægtstekstens forslag er skrevet; modellen så ikke den, der kan leve")
    k.l1a_kald = {"s3_manifester": k.s3, "s3_pakke_sha": k.s3_pakke}
    r = k.l1a(k.fase2, k.sha1, k.sha2, **k.l1a_kald)
    afviger = [a["record_key"] for a in r.get("krydstjek", {}).get("afviger", [])]
    krav(r["status"] == "venter_paa_krydstjek" and sorted(afviger) == AFVIGER, f"krydstjekket: {json.dumps(r, ensure_ascii=False)[-900:]}")
    k.erklaer_par()
    r = k.l1a(k.fase2, k.sha1, k.sha2, **k.l1a_kald, **k.par_kald)
    krav(r["status"] == "faerdig" and not r["krydstjek"]["afviger"], f"S4: {json.dumps(r, ensure_ascii=False)[-900:]}")
    T.ok("krydstjekket stopper ved den ældre følge, og S4 skrives, når forældreparrene er erklæret")
    k.mappe, k.kaedefil = k.fase2, k.fase2 / "koersel.json"
    return k


# --- rygraden ---------------------------------------------------------------------------------------------------------

def vaelg(q):
    """Redaktørens svar på et kort.  Bogen er lavet, så kun det, der står her, må blive spurgt om."""
    post = str(q["noegle"].get("persona_key", q["noegle"].get("record_key"))).removeprefix(PREFIX)
    svar = {("identitet", EJLER_A): "ny_person", ("identitet", EJLER_B): "ny_person", ("doedsgrundlag", JENS): "kan_leve",
            ("hovedpost", "slaegt-tekst:px"): "ikke_oprettet"}.get((q["art"], post))
    krav(svar in [v["valg"] for v in q["valg"]], f"uventet kort: {q['art']} {q['noegle']} {[v['valg'] for v in q['valg']]}")
    return svar


def rygrad(k):
    k.runder = []
    # Positivlisten er låst i repoets references/model-leverandoerer.json; den opdigtede bogs liste er låst i prøvens egen fil af samme form.
    bv.laes_udelukkede = functools.partial(bv.laes_udelukkede, leverandoerfil=k.m / "leverandoerer.json")
    k.pak(tom=True)
    r = k.koer(stop_foer="godkendelse")
    aabne = sorted(c["persona_key"].removeprefix(PREFIX) for c in r.get("aabne_kort", []))
    krav(r["status"] == "venter_paa_identitet" and aabne == [EJLER_A, EJLER_B], f"gate A: {json.dumps(r, ensure_ascii=False)[:900]}")
    T.ok("gate A spørger om de to poster, der ligner hinanden, og kun dem")
    samme = {"praedikat": "samme_person", "record_key": EJLER_B, "valg": f"post:{EJLER_A}", "begrundelse": "Bogens henvisning (Se S. 3)."}
    skriv(k.m / "erklaeringer.json", [samme])
    k.ark(1)
    for runde in range(2, 9):
        r = k.koer()
        if r["status"].startswith("venter_paa_") and r.get("aabne_kort"):
            k.ark(runde)
        elif "KAEDE_RELATIONSPERSONA_MANGLER" in r.get("fejl", ""):
            k.udtraek()
        else:
            break
    krav(r["status"] == "faerdig" and r["trin"][-1]["status"] == "skrevet", f"rygraden: {json.dumps(r, ensure_ascii=False)[-900:]}")
    T.ok("driveren skriver personer, ægtefæller, familier og forbindelsen, dækningen har ingen huller, og importen er skrevet")


# --- facit, skrevet i hånden ud fra bogen -----------------------------------------------------------------------------

AEGTEFAELLER = {"Ane Eksempel", "Else Fiktiv", "Ida Opdigtet", "Eva Digt", "Lis Vers"}
FAMILIER = sorted([[[AAGE], [BENT]], [[BENT], [OLE]], [["Ane Eksempel", OLE], [KAREN, PER]], [["Else Fiktiv", PER], [ANNA, IB]], [["Ida Opdigtet", PER], [BO, EJLER_A]],
                   [["Eva Digt", EJLER_B], [FINN]], [["Lis Vers", FINN], [JENS]]])
#: post: (linje, bogens nummer, slægtled).  Bogen har nummer 2 to gange, og specens punkt 9 kalder dem 2a og 2b.
PLACERINGER = {AAGE: ["I", None, 1], BENT: ["I", None, 2], OLE: ["A", None, 1], KAREN: ["A", "1", 2], PER: ["A", "2", 2], ANNA: ["A", "1", 3], IB: ["A", "2a", 3],
               BO: ["A", "2b", 3], EJLER_A: ["A", "3", 3], EJLER_B: ["B", None, 1], FINN: ["B", None, 2], JENS: ["B", None, 3]}

FACIT = """WITH i AS (SELECT * FROM private.creation_import WHERE import_key='px'),
 post AS (SELECT DISTINCT e.canonical_person_id AS id,e.payload->>'record_key' AS navn FROM i JOIN private.creation_import_batch cb ON cb.import_id=i.id
            JOIN private.reimport_event e ON e.batch_id=cb.batch_id AND e.operation='person_from_persona'),
 p AS (SELECT p.*,coalesce(post.navn,p.visning_navn) AS navn FROM i JOIN public.person p ON p.id=ANY(private.import_personer(i.id)) LEFT JOIN post ON post.id=p.id),
 fam AS (SELECT m.family_id,jsonb_build_array(coalesce(jsonb_agg(p.navn ORDER BY p.navn COLLATE "C") FILTER (WHERE m.rolle<>'barn'),'[]'),
                coalesce(jsonb_agg(p.navn ORDER BY p.navn COLLATE "C") FILTER (WHERE m.rolle='barn'),'[]')) AS f FROM public.family_member m JOIN p ON p.id=m.person_id GROUP BY 1)
SELECT jsonb_build_object('personer',(SELECT jsonb_agg(navn) FROM p),'levende',(SELECT jsonb_agg(navn) FROM p WHERE levende),'familier',(SELECT jsonb_agg(f) FROM fam),
 'usikre_boern',(SELECT jsonb_agg(p.navn ORDER BY p.navn) FROM public.family_member m JOIN p ON p.id=m.person_id WHERE m.rolle='barn' AND m.konfidens='sandsynlig'),
 'placeringer',(SELECT jsonb_object_agg(p.navn,jsonb_build_array(k.legacy_line_code,k.printed_number_label,k.generation_local)) FROM p JOIN private.person_kilde_koordinat k ON k.person_id=p.id),
 'samme',(SELECT jsonb_agg(jsonb_build_array(a.navn,b.navn)) FROM public.relation r JOIN p a ON a.id=r.subjekt_id JOIN p b ON b.id=r.objekt_id
           WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'))"""


def facit(k):
    f = json.loads(psql(k.db, FACIT))
    for navn, fundet, ventet in (("personer", sorted(f["personer"]), sorted(POSTER | AEGTEFAELLER)), ("levende", f["levende"], [JENS]),
                                 ("familier", sorted(f["familier"]), FAMILIER), ("usikre børn", f["usikre_boern"], sorted([BENT, OLE])),
                                 ("placeringer", f["placeringer"], PLACERINGER), ("forbindelser", f["samme"], [[EJLER_B, EJLER_A]])):
        krav(fundet == ventet, f"facit {navn}: {fundet} != {ventet}")
    T.ok("facit: 17 personer, 7 familier med hver mors egne børn, 12 placeringer og én forbindelse")


def vielsesaaret(k):
    """Eva Digt har intet fødselsår, så vielsen i 1875 beviser, at hun er død.  Nævner hendes egen tekst et senere fødselsår, også et usikkert, må den ikke."""
    persona = ("(SELECT DISTINCT p.source_persona_id FROM private.interpretation_party_current p JOIN private.interpretation_current i USING (interpretation_key) "
               "WHERE p.party_role='spouse' AND i.predicate='relation.marriage' AND i.value->>'raw' LIKE '%Eva Digt%')")
    grundlag = f"""SELECT private.doedsgrundlag_for_persona({persona},(SELECT writer_config FROM private.reimport_writer_profile WHERE profile_id='px-rygrad'))"""
    for i, (tilfoejet, opfyldt) in enumerate((("", True), (", f. 1930 i Prøveby (?)", False), (" (f. 1930)", False), (", f. 1850 (?)", True), ("; 2° 1890 m. Ida Prøve, f. 1850", True),
                                                  (" (g. 2° 1950 m. Per Prøve), f. 1930 (?)", False))):
        db = k.baser.kopi(k.db, f"v{i}")
        psql(db, f"SET session_replication_role=replica; UPDATE private.source_observation SET verbatim_text=replace(verbatim_text,'Eva Digt','Eva Digt{tilfoejet}')")
        g = json.loads(psql(db, grundlag))
        krav(g["regel_opfyldt"] is opfyldt and ("vielse_senest" in g) is opfyldt, f"vielsesåret med »{tilfoejet}«: {g}")
    T.ok("vielsen beviser kun, at en ægtefælle er død, når hendes egen tekst ikke nævner et senere fødselsår")


# --- persondata, aktivering og fortrydelse ----------------------------------------------------------------------------

MEDLEM = "15300000-0000-4000-8000-00000000ca02"


def tjek(k, navn, *fejl, saml="", db=None):
    """Et af persondatatjekkene.  Med fejl: falder det på den bevidste fejl `saml`, som lægges i en kopi af basen, og nævner det alle ordene?"""
    db = db or k.db
    db = k.baser.kopi(db, f"t{len(k.baser.egne)}") if saml else db
    if saml:
        psql(db, f"SET session_replication_role=replica; {saml}")
    r = T.sh("psql", "-X", "-v", f"import_key={NOEGLE}", "-v", "antal=1", "-v", f"medlem={MEDLEM}", "-f", ROD / f"tools/ny-udgave/udelukkede-{navn}.sql", db=db)
    krav((r.returncode != 0 and all(f in r.stderr for f in fejl)) if fejl else r.returncode == 0, f"{navn} ventede {fejl or 'OK'}: {r.stderr[-400:]}")
    krav("Jens" not in r.stdout + r.stderr, f"{navn} viser navnet")


def overgange(k, navn, *trin):
    """Overgangene efter hinanden i en kopi af basen, med SQL-prøvernes egne hjælpere (driveren har ingen aktivering, skjul eller fortryd)."""
    db, fil = k.baser.kopi(k.db, navn), k.m / "overgang.sql"
    fil.write_text("\n".join([
        "\\set ON_ERROR_STOP on", "BEGIN;", f"\\i {ROD}/tests/sql/import-kontrol/fortryd-alt.sql",
        # Hjælperne slår fixturens profil op; her er det bogens egen.
        "CREATE OR REPLACE FUNCTION pg_temp.rygrad_profil() RETURNS private.reimport_writer_profile LANGUAGE sql AS $f$ SELECT p FROM private.reimport_writer_profile p "
        f"WHERE source_id={k.bog.kilde} AND profile_id='px-rygrad' $f$;",
        f"{REDAKTOER} \\g /dev/null", *(f"SELECT pg_temp.{f} \\g /dev/null" for f in trin), "COMMIT;", ""]), encoding="utf-8")
    psql(db, fil)
    return db


#: Mere om den levende, end bogen har: vielse med en afdød, med faktum, påstand, konklusion og henvisning, en biografi og en hændelse.
FYLD = """SET session_replication_role=replica;
DO $f$ DECLARE v_jens bigint:=:jens; v_ida bigint:=:ida; v_fam bigint; v_fakt bigint; v_paa bigint; v_nar bigint; v_kilde bigint:=(SELECT max(source_id) FROM private.creation_import); BEGIN
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_fam;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_jens,'partner',1),(v_fam,v_ida,'partner',2);
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('family',v_fam,'vielse') RETURNING id INTO v_fakt;
  INSERT INTO public.assertion(target_type,target_id,date_raw) VALUES ('fact',v_fakt,'1935') RETURNING id INTO v_paa;
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fakt,v_paa,'afklaret');
  INSERT INTO public.citation(assertion_id,source_id) VALUES (v_paa,v_kilde);
  INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,tekst,privat) VALUES ('person',v_jens,v_kilde,'x',false) RETURNING id INTO v_nar;
  INSERT INTO public.haendelse(subjekt_type,subjekt_id,narrative_id,noegle,klausul) VALUES ('person',v_jens,v_nar,'px','x');
END $f$;"""
#: Alle læseregler og synlighedshjælpere åbnes for én rolle.
HUL = """UPDATE public.person SET privat=false,levende=true,status='published' WHERE levende;
DO $h$ DECLARE t record; BEGIN
  FOR t IN SELECT c.relname FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind='r' AND c.relname=ANY(ARRAY['person','family','family_member','fact','assertion','conclusion','citation','narrative']) LOOP
    EXECUTE format('CREATE POLICY px_hul ON public.%I FOR SELECT TO :rolle USING (true)',t.relname); EXECUTE format('GRANT SELECT ON public.%I TO :rolle',t.relname);
  END LOOP;
END $h$;"""
#: De veje, tjekket mindst skal nævne, når HUL er åbent.
VEJE = ("person=", "family_member=", "fact=", "assertion=", "conclusion=", "citation=", "narrative=", "public_slaegt_personer()=", "public_slaegt_familier()=",
        "public_person_kreds(levende)=", "public_person_kreds(afdoede)=")


def aktivering(k):
    imp, person = f"'{k.import_id}'", lambda navn: f"(SELECT id FROM public.person WHERE visning_navn LIKE '{navn}%' AND id=ANY(private.import_personer('{k.import_id}')) LIMIT 1)"
    tjek(k, "navne")
    tjek(k, "navne", "UDELUKKEDE_NAVN_I_TEKST", saml=f"UPDATE public.narrative SET tekst=tekst||' Søn: Jens.' WHERE subjekt_type='person' AND subjekt_id={person(FAR)};")
    for saetning in (" Jenss Fader.", " Forældre til Jens Peter."):
        tjek(k, "navne", "UDELUKKEDE_NAVN_I_TEKST: 1", saml=f"UPDATE public.person SET visning_navn='Jens Peter Eksempel',visning_efternavn='Eksempel' WHERE id={person('Jens')}; "
             f"UPDATE public.narrative SET tekst=tekst||'{saetning}' WHERE subjekt_type='person' AND subjekt_id={person(FAR)};")
    tjek(k, "navne", "UDELUKKEDE_NAVN_I_TEKST: 1", saml=f"UPDATE public.person SET visning_navn='Bo Eksempel',visning_efternavn='Eksempel' WHERE id={person('Jens')}; "
         f"UPDATE public.narrative SET tekst=tekst||' Fader til Bo.' WHERE subjekt_type='person' AND subjekt_id={person(FAR)};")
    tjek(k, "navne", "UDELUKKEDE_UDEN_NAVN: 1", saml=f"UPDATE public.person SET visning_navn='B. Eksempel',visning_efternavn='Eksempel' WHERE id={person('Jens')};")
    tjek(k, "navne", "UDELUKKEDE_NAVN_I_TEKST: 1", saml=f"UPDATE public.citation SET citat_tekst='Peters Fader' WHERE id=(SELECT min(c.id) FROM public.citation c JOIN public.assertion a ON a.id=c.assertion_id "
         f"JOIN public.fact f ON a.target_type='fact' AND f.id=a.target_id WHERE f.subjekt_type='person' AND f.subjekt_id={person(FAR)}); "
         f"UPDATE public.person SET visning_navn='Jens Peter Eksempel',visning_efternavn='Eksempel' WHERE id={person('Jens')};")
    tjek(k, "synlighed", "UDELUKKEDE_IKKE_AKTIVERET", saml="SELECT 1;")
    T.ok("navnet på den, der kan leve, står ikke i en tekst, der udgives; et indsat navn bliver fundet")
    aktiv = overgange(k, "aktiv", f"ak_overgang({imp},'activate','px-1')")
    tjek(k, "synlighed", db=aktiv)
    # Den levende får en ægtefælle, et vielsesfaktum, en biografi og en hændelse: det må heller ikke ses.
    fyldt = k.baser.kopi(aktiv, "fyldt")
    psql(fyldt, FYLD.replace(":jens", person("Jens")).replace(":ida", person("Ida")))
    tjek(k, "synlighed", db=fyldt)
    # Hver vej ind lukkes op, for én rolle ad gangen: tjekket skal nævne dem alle.
    for rolle in ("anon", "authenticated"):
        tjek(k, "synlighed", f"UDELUKKEDE_SYNLIGE: {rolle}", *VEJE, db=fyldt, saml=HUL.replace(":rolle", rolle))
    tjek(k, "synlighed", "UDELUKKEDE_FUNKTION_UKENDT: public_px_ny", db=aktiv,
         saml="CREATE FUNCTION public.public_px_ny() RETURNS integer LANGUAGE sql AS 'SELECT 1'; GRANT EXECUTE ON FUNCTION public.public_px_ny() TO anon;")
    T.ok("efter aktivering ser hverken gæst eller medlem noget om den, der kan leve, heller ikke hans ægteskab; åbnes en vej ind, bliver den fundet")
    vaek = overgange(k, "vaek", f"ak_overgang({imp},'activate','px-1')", f"ak_overgang({imp},'hide','px-2')", f"fo_fortryd({imp},'px-3')")
    rest = psql(vaek, f"SELECT status||':'||cardinality(private.import_personer(id)) FROM private.creation_import WHERE id={imp}")
    krav(rest == "fortrudt:0", f"efter fortrydelsen: {rest}")
    T.ok("importen kan skjules og fortrydes helt")


def main() -> None:
    skabelon, praefiks = sys.argv[1:3]
    T.miljoe()
    T.os.environ["DAA_REIMPORT_ACTOR_ID"] = AKTOER
    baser = T.Baser(praefiks)
    with tempfile.TemporaryDirectory() as t:
        try:
            db = baser.kopi(skabelon, "l1a")
            psql(db, ROD / "tests/sql/import-kontrol/e2e-bootstrap.sql")
            m = Path(t).resolve() / "px"
            m.mkdir(mode=0o700)
            k = l1a(db, m)
            k.baser = baser
            rygrad(k)
            facit(k)
            vielsesaaret(k)
            aktivering(k)
        finally:
            baser.ryd()


if __name__ == "__main__":
    main()

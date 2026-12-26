"""En opdigtet stamtavle i de ældre årbøgers form hele vejen fra korrekturlæst tekst til S3's forslag.

Modellen er falsk, og afgørelsespakken bygges her, fordi `prepare_import_chain.py` endnu ikke kender flokformen.  Alt andet er
den rigtige kode.
"""
from __future__ import annotations

import json

import pytest

import build_claude_manifest as bcm
import build_clause_evidence_manifest as cem
import build_clause_ledger
import build_import_manifest as bim
import build_import_proposal_manifest as s3
import clause_segment
import evidence_extract
import evidence_runner as er
import haandark
import livskrydstjek
import reimport_profile
import run_evidence_claude
import segment_flok
from afgoerelsespakke import SCHEMA_VERSION, package_sha256
from flok_s1 import noegler
from test_build_claude_manifest import FORSLAG, KILDE, PREFIX, SOURCE, VERSION, grundlag, lav_input, lav_manifest
from test_run_evidence_claude import OPUS, SONNET, Klient, claim, svar
from test_segment_flok import TEKST

FORSLAG_V = {**FORSLAG, "writer_config": {**FORSLAG["writer_config"], "uafklarede_forslag": True}}
IMPORT_ID = "00000000-0000-4000-8000-000000000001"
PER, EJLER, FINN = "PX-A.2.0-2", "PX-B.1.0-U", "PX-B.2.0-U"


def rigtig_s2(s1, kildetekst):
    """Som `prepare_import_chain.clause_elements`, uden den låste forberedelse."""
    regler = json.loads((evidence_extract.REFERENCES / "klausulregler-klassisk.json").read_text(encoding="utf-8"))["clause_rules"]
    version = build_clause_ledger.segmenter_version()
    poster = []
    for op in s1["operations"]:
        r = clause_segment.build_record_ledger(op["source_record_key"], op["element_id"], op["verbatim_text"], regler)
        assert not r["gap_violations"]
        poster.append({"record_key": op["source_record_key"], "parent_char_from": op["source_span"]["char_from"],
                       "parent_char_to": op["source_span"]["char_to"], "parent_verbatim_sha256": op["verbatim_sha256"],
                       "rendition_content_sha256": op["rendition_content_sha256"], "rules_version": regler["version"],
                       "ledger_sha256": r["ledger_sha256"], "clauses": r["clauses"]})
    profil = {"source_id": SOURCE, "profile_id": "px-s2", "profile_sha256": "0" * 64, "raw_text_sha256": er.sha256_text(kildetekst),
              "clause_rules_version": regler["version"], "segmenter_version": version, "writer_config": {},
              "expected_counts": {"clause_evidence": len(poster)}}
    ledger = {"schema_version": cem.LEDGER_SCHEMA_VERSION, "rules_version": regler["version"], "segmenter_version": version,
              "gap_charset": regler["gap_charset"], "records": poster}
    return cem.build_manifest(profil, ledger, kildetekst, "0" * 64)


def find(rec, praedikat, vaerdi):
    """Et svar som modellens: værdien ordret, med den klausul, den står i."""
    nr = next(k["ordinal"] for k in rec["clauses"] if vaerdi in er.normalize_ws(k["verbatim_text"]))
    return {"clause_ordinals": [nr], "predicate": praedikat, "value": vaerdi, "confidence": 1.0, "source_persona_id": rec["persona_id"]}


def modelsvar(rec, model, nr):
    noegle, navn = rec["record_key"], claim(rec)
    if noegle == EJLER and model == SONNET and nr == 2:
        return svar(navn, find(rec, "person.birth", "f. 1875"))                       # uenighed: hustruens fødselsår
    if noegle == EJLER:
        return svar(navn, find(rec, "person.birth", "f. 1870 i Testby"))
    if noegle == PER:                                                                  # begge svar giver ham hustruens død
        return svar(navn, find(rec, "person.birth", "f. 1640"), find(rec, "person.death", "† 1710"),
                    {**navn, "predicate": "person.opdigtet"})                          # ukendt oplysningstype: frasorteres
    return svar(navn)


@pytest.fixture(scope="module")
def forloeb(tmp_path_factory):
    m = tmp_path_factory.mktemp("px")
    s1, _, kildetekst, liste, lev = grundlag(TEKST)
    s2 = rigtig_s2(s1, kildetekst)
    ri = lav_input((s1, s2, kildetekst, liste, lev))
    runner = lav_manifest(ri, liste, FORSLAG_V)
    lev["kilder"][KILDE]["koersel_godkendt"] = {"dato": "2026-01-01", "manifester": [runner["manifest_sha256"]]}
    filer = {"manifest": runner, "runner-input": ri, "positivliste": liste, "forslagsprofil": FORSLAG_V}
    (m / "leverandoerer").write_text(json.dumps(lev), encoding="utf-8")
    for navn, x in filer.items():
        (m / navn).write_text(json.dumps(x, ensure_ascii=False), encoding="utf-8")
    klient = Klient(modelsvar)
    assert run_evidence_claude.main(
        [*(x for n in filer for x in (f"--{n}", str(m / n))), "--cache-dir", str(m / "lager"), "--ud", str(m / "ud"),
         "--approved-sha256", runner["manifest_sha256"]], kald=klient, cli_version=lambda: VERSION, leverandoerfil=m / "leverandoerer") == 0
    model_ud = json.loads((m / "ud").read_text(encoding="utf-8"))

    hri = bcm.udskaer(s1, s2, kildetekst, liste, source_id=SOURCE, persona_key_prefix=PREFIX, udelukkede=True)
    felter = {k: {"person.name": er.normalize_ws(r["post_verbatim_text"])[:4].strip(" ,.")} for k, r in hri["records"].items()}
    felter[FINN] = {"person.name": "Finn", "person.birth": "f. 3 Maj 1910 i Testby"}
    haandprofil = {**FORSLAG, "profile_id": "px-forslag-haand", "writer_config": {**FORSLAG["writer_config"], "forslag_ophav": "menneske"}}
    hrunner, haand_ud = haandark.laes_svar({"schema_version": "haand-svar-1.0", "ark_sha256": haandark.ark_sha256(hri), "svar": felter}, hri,
                                           forslagsprofil=haandprofil, restore_identity="px")

    veje = {}
    for navn, profil, r, inp, ud in (("model", FORSLAG_V, runner, ri, model_ud), ("haand", haandprofil, hrunner, hri, haand_ud)):
        profil = {**profil, "profile_sha256": reimport_profile.canonical_json_sha256(profil["writer_config"])}
        veje[navn] = {"profil": profil, "runner": r, "input": inp, "ud": ud}
    pakke = {"schema_version": SCHEMA_VERSION, "import_key": "px", "afgoerelser": [],
             "profiles": [{k: v["profil"][k] for k in ("profile_id", "profile_sha256")} for v in veje.values()],
             "runner_output": [{**r, "profile_id": v["profil"]["profile_id"], "runner_manifest_sha256": v["ud"]["manifest_sha256"]}
                               for v in veje.values() for r in v["ud"]["runner_output"]]}
    for v in veje.values():
        v["s3"] = s3.build_manifest(pakke, v["profil"], v["runner"], v["input"]["records"], import_id=IMPORT_ID,
                                    expected_package_sha=package_sha256(pakke))
    return {"mappe": m, "s1": s1, "liste": liste, "klient": klient, **veje}


def test_hver_post_har_praecis_eet_forslag(forloeb):
    noegler = {navn: [op["source_record_key"] for op in forloeb[navn]["s3"]["operations"]] for navn in ("model", "haand")}
    assert set(noegler["model"]) == {t["record_key"] for t in forloeb["liste"]["tilladte"] if not t["record_key"].startswith("slaegt-tekst:")}
    assert set(noegler["haand"]) == {u["record_key"] for u in forloeb["liste"]["udelukkede"]}
    assert sorted(noegler["model"] + noegler["haand"]) == sorted(op["source_record_key"] for op in forloeb["s1"]["operations"])


def test_mulig_nulevende_findes_ingen_steder_paa_modelvejen(forloeb):
    ude = [u["record_key"] for u in forloeb["liste"]["udelukkede"]]
    assert FINN in ude and not {k for k, _ in forloeb["klient"].kald} & set(ude)
    m = forloeb["mappe"]
    for sti in [m / "runner-input", m / "manifest", m / "ud", *(m / "lager").iterdir()]:
        tekst = sti.read_text(encoding="utf-8")
        assert "Finn" not in tekst and not any(f'"{n}"' in tekst for n in ude), sti.name
    assert "Finn" not in json.dumps(forloeb["model"]["s3"], ensure_ascii=False)


def test_haandens_raekke_baerer_den_nulevende(forloeb):
    op = next(o for o in forloeb["haand"]["s3"]["operations"] if o["source_record_key"] == FINN)
    assert op["model_version"] == haandark.MODEL
    assert {(c["predicate"], c["value"]) for c in op["claims"]} == {("person.name", "Finn"), ("person.birth", "f. 3 Maj 1910 i Testby")}


def test_uenighed_afgoeres_af_opus(forloeb):
    op = next(o for o in forloeb["model"]["s3"]["operations"] if o["source_record_key"] == EJLER)
    assert op["model_version"] == OPUS and "f. 1870 i Testby" in {c["value"] for c in op["claims"]}


def test_ukendt_oplysningstype_frasorteres_og_taelles(forloeb):  # tælles i begge svar
    r = next(r for r in forloeb["model"]["ud"]["runner_output"] if r["noegle"]["record_key"] == PER)
    assert r["antal_ukendte_praedikater"] == 2 and "person.opdigtet" not in json.dumps(r["forslag"])


def test_forbyttet_doed_findes_af_krydstjekket(forloeb):
    """To enige svar er ikke et bevis: begge gav hovedpersonen hustruens dødsår."""
    opdelte = segment_flok.segmenter(TEKST)["poster"]
    n = noegler([p["adresse"] for p in opdelte], slaegtskode="PX")
    poster = {"{linje}-{nr_label}".format(**n[p["adresse"]]): p for p in opdelte}
    fund = {}
    for row in forloeb["model"]["ud"]["runner_output"]:
        k = row["noegle"]["record_key"]
        for i in livskrydstjek.uafklarede(row["forslag"], poster[k]):
            fund.setdefault(k, []).append(row["forslag"][i]["value"])
    assert fund == {PER: ["f. 1640", "† 1710"]}   # »1640 (fejres 21. Marts 1641)«: to årstal
    # Forslagsbyggeren giver samme svar af den posttekst, inputtet er bundet til.
    svar = {(op["source_record_key"], c["predicate"], c["value"]): c["uafklaret"] for op in forloeb["model"]["s3"]["operations"] for c in op["claims"] if "uafklaret" in c}
    assert svar == {(PER, "person.birth", "f. 1640"): True, (PER, "person.death", "† 1710"): True, (EJLER, "person.birth", "f. 1870 i Testby"): False}
    assert not any("uafklaret" in c for op in forloeb["haand"]["s3"]["operations"] for c in op["claims"])


@pytest.mark.parametrize("tekst, ventet", [
    ("Per Prøve, f. 1 Jan. 1700 i Kbhvn., dbt. 3 Jan.; 1720 Prltnt. ved 2. jyske Regt. Ryttere. Gift 1° 1730 m. Ane Test; 2° 1740 m. Karen Test.",
     ["1720 Prltnt.", "Gift 1°", "2° 1740"]),
    ("Ole Prøve, Hofchef hos Hs. Maj. Kongen, afsk. m. Oberstltnts. Kar. 1780. Børn: Anden Slægtled II.", ["Børn:"])])
def test_saetningsreglerne_deler_ikke_efter_en_forkortelse(tekst, ventet):
    regler = json.loads((evidence_extract.REFERENCES / "klausulregler-klassisk.json").read_text(encoding="utf-8"))["clause_rules"]
    klausuler = [tekst[k["char_from"]:k["char_to"]] for k in clause_segment.segment_clauses(tekst, regler) if k["classification"] != "layout"]
    assert len(klausuler) == len(ventet) + 1 and all(k.startswith(v) for k, v in zip(klausuler[1:], ventet))

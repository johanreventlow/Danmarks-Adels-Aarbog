"""Valgreglen `to-terra-sol` og prompt 1.2.0 (trin 7b L1a Task 12, designvalg 3-5).

Hver post køres to gange med terra. Er svarene enige om INDHOLDET, gælder det første;
ellers afgør sol. Alt her kører med en falsk modelklient: intet netværk, ingen Codex.
Alle data er opdigtede (ingen bogtekst, ingen virkelige navne).
"""
from __future__ import annotations

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

import pytest

import build_43b_manifest as bm
import evidence_extract
import evidence_runner
import run_evidence_43b as r
from evidence_runner import sha256_text

HER = Path(__file__).resolve().parent
REFERENCER = HER.parent / "references"
PERSON_PROFIL = REFERENCER / "reimport-profiles" / "daa-2018-20-r2-interpretation-proposal-v3.json"
SLAEGT_PROFIL = REFERENCER / "reimport-profiles" / "daa-2018-20-r2-slaegt-tekst-interpretation-proposal-v3.json"
R2 = "daa-2018-20-r2-v1"
TERRA, SOL = "gpt-6.1-terra", "gpt-6.2-sol"
TEKST = "Henrik Prøvesen, f. 3. maj 1390 i Fiktivby, væbner."

sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))
import afgoerelsespakke as ap  # noqa: E402


def _rec(key, persona="p-1", tekst=TEKST):
    return {"record_key": key, "persona_id": persona, "post_verbatim_text": tekst,
            "clauses": [{"ordinal": 1, "verbatim_text": tekst, "verbatim_sha256": sha256_text(tekst)}]}


def _c(predicate, value, persona="p-1", confidence=0.9):
    return {"clause_ordinals": [1], "predicate": predicate, "value": value,
            "confidence": confidence, "source_persona_id": persona}


def _stroem(claims):
    """En opdigtet Codex-hændelsesstrøm med ét svar og et forbrug."""
    besked = json.dumps({"claims": claims}, ensure_ascii=False)
    linjer = [{"type": "thread.started", "thread_id": "t"}, {"type": "turn.started"},
              {"type": "item.completed", "item": {"id": "i", "type": "agent_message", "text": besked}},
              {"type": "turn.completed", "usage": {"input_tokens": 10, "cached_input_tokens": 0,
                                                   "cache_write_input_tokens": 0, "output_tokens": 5,
                                                   "reasoning_output_tokens": 1}}]
    return "\n".join(json.dumps(x, ensure_ascii=False) for x in linjer), besked


def _stroem_med_besked(besked):
    """En vellykket tur, hvis sidste besked bryder outputskemaet."""
    linjer = [{"type": "thread.started", "thread_id": "t"}, {"type": "turn.started"},
              {"type": "item.completed", "item": {"id": "i", "type": "agent_message", "text": besked}},
              {"type": "turn.completed", "usage": {"input_tokens": 10, "cached_input_tokens": 0,
                                                   "cache_write_input_tokens": 0, "output_tokens": 5,
                                                   "reasoning_output_tokens": 1}}]
    return "\n".join(json.dumps(x, ensure_ascii=False) for x in linjer), besked


def _model(argv):
    return argv[argv.index("--model") + 1]


def _koer(tmp_path, monkeypatch, svar, *, records=None, forslagsprofil=PERSON_PROFIL,
          flag=True, bind=True, cache="c", runner_profil=None, bundne_modeller=None):
    """Hele runnerens main med valgreglen og en falsk modelklient.

    `svar` er en liste af claim-lister, én pr. modelkald i kaldsrækkefølge. Returnerer
    (rc, kald), hvor kald er (record_key, model) pr. modelkald."""
    records = records or {"R-1": _rec("R-1")}
    noegler = list(records)
    shas = {k: evidence_runner.canonical_record_input(v) for k, v in records.items()}
    writerprofil = evidence_runner.load_writer_profile(forslagsprofil)
    ledger = {"schema_version": evidence_runner.LEDGER_SCHEMA_VERSION, "policy_version": "exclusion-2018-20-v2",
              "rules_script_sha256": "r" * 64, "source_id": 1, "restore_identity": "x",
              "rules_policy_sha256": "a" * 64, "uden_person_antal": len(records),
              "writer_profile_id": writerprofil["profile_id"],
              "writer_profile_sha256": writerprofil["profile_sha256"], "tekstaar_regel": {"aktiv": False},
              "records": {k: {"status": "eligible", "reasons": [], "record_input_sha256": shas[k],
                              "import_record": True}
                          for k in noegler}}
    (tmp_path / "ledger.json").write_text(json.dumps(ledger), encoding="utf-8")
    (tmp_path / "input.json").write_text(json.dumps({"source_id": 1, "records": records}), encoding="utf-8")
    udvalg = {"records": noegler, "bundter": {"bundt_1": noegler}, "record_input_sha256": shas,
              "strata_version": "t", "strata_sha256": "s" * 64}
    profil = evidence_extract.load_profile(R2)
    fp = json.loads(Path(forslagsprofil).read_text(encoding="utf-8"))
    binding = bm.valgregel_binding(r.VALGREGEL, profil, fp) if bind else None
    if bundne_modeller:
        binding["modeller"].update(bundne_modeller)
    m = bm.build_manifest(udvalg, dagsvaerk="7b-l1a", restore_identity="x",
                          ledger_sha256=hashlib.sha256((tmp_path / "ledger.json").read_bytes()).hexdigest(),
                          profil=profil,
                          claims_schema_sha256=sha256_text(bm.SKEMA.read_text(encoding="utf-8")),
                          code_sha256=bm.runner_code_sha256(), codex_cli_version="0.155.1", source_id=1,
                          valgregel=binding)
    (tmp_path / "m.json").write_text(json.dumps(m), encoding="utf-8")
    koe = list(svar)
    kald = []

    def falsk_codex(argv, **kw):
        prompt = argv[-1]
        key = json.loads(prompt.split("## Posten\n\n", 1)[1])["record_key"]
        kald.append((key, _model(argv)))
        svarpost = koe.pop(0)
        if svarpost == "timeout":
            raise subprocess.TimeoutExpired(argv, 900)
        if svarpost == "skemabrud":
            return _stroem_med_besked('{"forkert": []}')
        return _stroem(svarpost)

    monkeypatch.setattr(evidence_runner, "codex_cli_version", lambda **k: "0.155.1")
    monkeypatch.setattr(evidence_runner, "run_codex", falsk_codex)
    # Adgangstesten (Seatbelt) findes ikke i CI; den lykkes her.
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: subprocess.CompletedProcess(a, 0, "", ""))
    argv = ["run", "--manifest", str(tmp_path / "m.json"), "--approved-sha256", m["manifest_sha256"],
            "--runner-input", str(tmp_path / "input.json"), "--ledger", str(tmp_path / "ledger.json"),
            "--bundle", "bundt_1", "--cache-dir", str(tmp_path / cache), "--out", str(tmp_path / "o.json"),
            "--judgement-sheet", str(tmp_path / "a.json"), "--writer-profile", str(forslagsprofil)]
    if flag:
        argv += ["--valgregel", r.VALGREGEL, "--forslagsprofil", str(runner_profil or forslagsprofil)]
    monkeypatch.setattr("sys.argv", argv)
    return r.main(), kald


def _ud(tmp_path):
    return json.loads((tmp_path / "o.json").read_text(encoding="utf-8"))


def _profil_med_afvisningsregel(tmp_path, profil, tilstand, **regel):
    data = json.loads(profil.read_text(encoding="utf-8"))
    data["afvisningsregel"] = {"tilstand": tilstand, **regel}
    sti = tmp_path / "forslagsprofil.json"
    sti.write_text(json.dumps(data), encoding="utf-8")
    return sti


# --- designvalg 3: valget -------------------------------------------------------------------------

def test_enige_svar_foerste_gaelder(tmp_path, monkeypatch, capsys):
    """To terra-svar med samme indhold, men anden rækkefølge og confidence: det første gælder, og sol
    kaldes ikke."""
    foerste = [_c("person.birth", "f. 3. maj 1390", confidence=0.9), _c("person.title", "væbner", confidence=1.0)]
    andet = [_c("person.title", "væbner", confidence=0.7), _c("person.birth", "f. 3. maj 1390", confidence=0.6)]
    rc, kald = _koer(tmp_path, monkeypatch, [foerste, andet])
    out = capsys.readouterr().out
    assert rc == 0 and kald == [("R-1", TERRA), ("R-1", TERRA)]
    assert "valg=foerste" in out
    ud = _ud(tmp_path)
    assert ud["valgregel"] == r.VALGREGEL
    [res] = ud["resultater"]
    assert res["valg"] == "foerste" and res["model"] == TERRA and res["svar_sha256"]["sol"] is None
    [ro] = ud["runner_output"]
    assert ro["noegle"] == {"record_key": "R-1"} and ro["model"] == TERRA and ro["valgregel"] == r.VALGREGEL
    assert [c["confidence"] for c in ro["forslag"]] == [0.9, 1.0]       # det FØRSTE svar
    ap.validate_package({"schema_version": ap.SCHEMA_VERSION, "import_key": "test-import",
                         "profiles": [], "runner_output": ud["runner_output"], "afgoerelser": []})


def test_uenige_svar_sol_afgoer(tmp_path, monkeypatch, capsys):
    t1 = [_c("person.birth", "f. 3. maj 1390")]
    t2 = [_c("person.birth", "f. 3. maj 1390"), _c("person.title", "væbner")]
    sol = [_c("person.title", "væbner"), _c("mention.place", {"raw": "Fiktivby", "normalized": None}, persona=None)]
    rc, kald = _koer(tmp_path, monkeypatch, [t1, t2, sol])
    out = capsys.readouterr().out
    assert rc == 0 and kald == [("R-1", TERRA), ("R-1", TERRA), ("R-1", SOL)]
    assert "valg=sol" in out
    ud = _ud(tmp_path)
    [res] = ud["resultater"]
    assert res["valg"] == "sol" and res["model"] == SOL
    assert all(isinstance(res["svar_sha256"][k], str) for k in r.KOERSLER)
    [ro] = ud["runner_output"]
    assert ro["model"] == SOL and ro["valg"] == "sol"
    assert sorted(c["predicate"] for c in ro["forslag"]) == ["mention.place", "person.title"]


def test_v2_taeller_ukendte_praedikater_i_alle_koersler(tmp_path, monkeypatch, capsys):
    profil = _profil_med_afvisningsregel(tmp_path, PERSON_PROFIL, "stop-frasorter-ukendt-praedikat")
    records = {key: _rec(key, tekst="Prøvefigur, arkivar.") for key in ("R-1", "R-2")}
    titel = _c("person.title", "arkivar")
    navn = _c("person.name", "Prøvefigur")
    ukendt = _c("mention.organization", "Fiktiv prøveværdi")
    svar = [[titel], [titel, ukendt], [titel, ukendt], [navn], [navn, ukendt, ukendt]]

    rc, kald = _koer(tmp_path, monkeypatch, svar, records=records, forslagsprofil=profil)

    assert rc == 0
    assert kald == [("R-1", TERRA), ("R-1", TERRA), ("R-2", TERRA), ("R-2", TERRA), ("R-2", SOL)]
    ud = _ud(tmp_path)
    foerste, andet = ud["runner_output"]
    assert (foerste["valg"], foerste["forslag"]) == ("foerste", [titel])
    assert (andet["valg"], andet["forslag"]) == ("sol", [navn])
    for felt in ("runner_output", "resultater"):
        assert [row["antal_ukendte_praedikater"] for row in ud[felt]] == [1, 3]
    assert ud["antal_ukendte_praedikater"] == 4
    out = capsys.readouterr().out
    for n in (1, 3, 4):
        assert f"antal_ukendte_praedikater={n}" in out
    assert ukendt["value"] not in out


def test_v2_cachegenkoersel_taeller_kun_gemte_svar(tmp_path, monkeypatch):
    profil = _profil_med_afvisningsregel(tmp_path, PERSON_PROFIL, "stop-frasorter-ukendt-praedikat")
    titel = _c("person.title", "væbner")
    ukendt = _c("mention.organization", "Fiktiv prøveværdi")
    forkert_ordinal = dict(titel, clause_ordinals=[99])
    svar = [[ukendt, forkert_ordinal], [titel, ukendt], [titel]]

    rc, kald = _koer(tmp_path, monkeypatch, svar, forslagsprofil=profil)
    assert rc == 0 and len(kald) == 3
    foerste = _ud(tmp_path)
    assert _koer(tmp_path, monkeypatch, [], forslagsprofil=profil) == (0, [])
    genkoert = _ud(tmp_path)

    assert foerste["runner_output"] == genkoert["runner_output"]
    for ud in (foerste, genkoert):
        assert ud["antal_ukendte_praedikater"] == 1
        for felt in ("runner_output", "resultater"):
            assert ud[felt][0]["antal_ukendte_praedikater"] == 1


def test_v2_genforsoeg_taeller_samme_cachede_svar_en_gang(tmp_path, monkeypatch, capsys):
    profil = _profil_med_afvisningsregel(tmp_path, PERSON_PROFIL, "stop-frasorter-ukendt-praedikat")
    titel = _c("person.title", "væbner")
    ukendt = _c("mention.organization", "Fiktiv prøveværdi")
    assert _koer(tmp_path, monkeypatch, [[titel, ukendt], [titel]], forslagsprofil=profil)[0] == 0
    capsys.readouterr()

    # Samme cachenøgle, men den gamle titel tilhører ikke længere postens persona.
    records = {"R-1": _rec("R-1", persona="p-2")}
    assert _koer(tmp_path, monkeypatch, [], records=records, forslagsprofil=profil) == (1, [])

    assert "BUNDLE_STOPPED STOP_TERRA_VALIDATION_FAILED" in capsys.readouterr().out
    ud = _ud(tmp_path)
    assert ud["resultater"][0]["antal_ukendte_praedikater"] == 1
    assert ud["antal_ukendte_praedikater"] == 1


def test_v2_kun_ukendte_praedikater_er_et_gyldigt_tomt_svar_ogsaa_fra_cache(tmp_path, monkeypatch):
    profil = _profil_med_afvisningsregel(tmp_path, PERSON_PROFIL, "stop-frasorter-ukendt-praedikat")
    ukendt = _c("mention.organization", "Fiktiv prøveværdi")
    rc, kald = _koer(tmp_path, monkeypatch, [[ukendt], [ukendt, ukendt]], forslagsprofil=profil)
    assert rc == 0 and len(kald) == 2
    assert _koer(tmp_path, monkeypatch, [], forslagsprofil=profil) == (0, [])
    [row] = _ud(tmp_path)["runner_output"]
    assert row["valg"] == "foerste" and row["forslag"] == []
    assert row["antal_ukendte_praedikater"] == 3


def test_v3_omskriver_v2_cache_foer_valg_og_taeller_brugte_svar(tmp_path, monkeypatch, capsys):
    v2 = _profil_med_afvisningsregel(tmp_path, PERSON_PROFIL, "stop-frasorter-ukendt-praedikat")
    variant = _c("mention.organization", {"raw": "Prøveforeningen"}, persona=None)
    gyldig = dict(variant, predicate="mention.organisation")
    ukendt = _c("mention.opfundet", {"raw": "Prøveværdi"}, persona=None)
    assert _koer(tmp_path, monkeypatch, [[variant, ukendt], [gyldig], [variant, variant]],
                 forslagsprofil=v2) == (0, [("R-1", TERRA), ("R-1", TERRA), ("R-1", SOL)])
    assert _ud(tmp_path)["antal_ukendte_praedikater"] == 4
    capsys.readouterr()
    before = {p.name: p.read_bytes() for p in (tmp_path / "c").glob("*.json")}

    assert _koer(tmp_path, monkeypatch, []) == (0, [])

    ud = _ud(tmp_path)
    [row] = ud["runner_output"]
    assert row["valg"] == "foerste" and row["forslag"] == [gyldig]
    assert row["svar_sha256"]["sol"] is None
    for data in (row, ud["resultater"][0], ud):
        assert data["antal_omskrevne_praedikater"] == 1
        assert data["antal_ukendte_praedikater"] == 1
    assert {p.name: p.read_bytes() for p in (tmp_path / "c").glob("*.json")} == before
    out = capsys.readouterr().out
    assert out.count("antal_omskrevne_praedikater=1") == 2
    assert "Prøveforeningen" not in out and "Prøveværdi" not in out


def test_v3_omskrevet_dato_afvises_naar_den_ikke_staar_ordret(tmp_path, monkeypatch):
    profil = _profil_med_afvisningsregel(
        tmp_path, PERSON_PROFIL, "stop-omskriv-stavevarianter",
        praedikat_stavevarianter={"person.birt": "person.birth"},
    )
    titel = _c("person.title", "arkivar")
    dato = _c("person.birt", "2000-01-01")
    records = {"R-1": _rec("R-1", tekst="Opdigtet arkivar.")}
    assert _koer(tmp_path, monkeypatch, [[titel, dato], [titel]], records=records,
                 forslagsprofil=profil)[0] == 0
    ud = _ud(tmp_path)
    assert ud["runner_output"][0]["forslag"] == [titel]
    assert ud["resultater"][0]["afviste"] == ["RUNNER_CLAIM_VALUE_NOT_VERBATIM"]
    assert ud["antal_omskrevne_praedikater"] == 1
    assert ud["antal_ukendte_praedikater"] == 0


def test_v3_ny_uenighed_bruger_sol_og_omskriver_sol_svaret(tmp_path, monkeypatch):
    v2 = _profil_med_afvisningsregel(tmp_path, PERSON_PROFIL, "stop-frasorter-ukendt-praedikat")
    variant = _c("mention.organization", {"raw": "Prøveforeningen"}, persona=None)
    assert _koer(tmp_path, monkeypatch, [[variant], []], forslagsprofil=v2)[0] == 0
    assert _ud(tmp_path)["runner_output"][0]["valg"] == "foerste"

    assert _koer(tmp_path, monkeypatch, [[variant]]) == (0, [("R-1", SOL)])

    ud = _ud(tmp_path)
    [row] = ud["runner_output"]
    assert row["valg"] == "sol" and row["forslag"] == [dict(variant, predicate="mention.organisation")]
    assert ud["antal_omskrevne_praedikater"] == 2
    assert ud["antal_ukendte_praedikater"] == 0


def test_genkoersel_kalder_ikke_modellen_og_kaldene_har_hver_sin_cachenoegle(tmp_path, monkeypatch, capsys):
    t1 = [_c("person.birth", "f. 3. maj 1390")]
    t2 = [_c("person.title", "væbner")]
    sol = [_c("person.title", "væbner")]
    assert _koer(tmp_path, monkeypatch, [t1, t2, sol])[0] == 0
    assert len(list((tmp_path / "c").glob("*.json"))) == 3
    rc, kald = _koer(tmp_path, monkeypatch, [])
    assert rc == 0 and kald == []
    assert _ud(tmp_path)["resultater"][0]["valg"] == "sol"


def test_cachenoeglen_adskiller_koersel_1_2_og_sol():
    ident = {"profile_id": R2, "profile_version": "1", "model": TERRA, "prompt_sha256": "a",
             "record_key": "R-1", "record_input_sha256": "b", "clause_set_sha256": "c",
             "claims_schema_sha256": "d", "runner_contract_version": evidence_runner.RUNNER_CONTRACT_VERSION}
    noegler = {r.valgregel_cache_key(ident, k) for k in r.KOERSLER}
    noegler.add(evidence_runner.ResponseCache.key(ident))
    assert len(noegler) == 4
    with pytest.raises(ValueError):
        r.valgregel_cache_key(ident, "terra-3")


# --- designvalg 4: »enige om indholdet« -----------------------------------------------------------

def _rollet(*claims):
    return [dict(c, persona_role="principal") for c in claims]


def test_markoerforskel_er_ikke_uenighed(tmp_path, monkeypatch, capsys):
    """Dato-prædikater: ledende markører (f., *, †, d., begr.) tæller ikke. Heller ikke store/små
    bogstaver, sammensat whitespace eller Unicode-normalform."""
    for a, b in (("f. 3. maj 1390", "3. maj 1390"), ("† 1412", "1412"), ("* 1390", "1390"),
                 ("d. 1412", "1412"), ("begr. 1412", "1412"), ("F.  3. Maj 1390", "3. maj 1390")):
        assert r.indholdsnoegle(_rollet(_c("person.death", a))) == r.indholdsnoegle(_rollet(_c("person.death", b))), a
    assert r.indholdsnoegle(_rollet(_c("person.name", "Henrik  Prøvesen"))) == \
        r.indholdsnoegle(_rollet(_c("person.name", "henrik prøvesen")))
    assert r.indholdsnoegle(_rollet(_c("person.name", "Anné"))) == \
        r.indholdsnoegle(_rollet(_c("person.name", "Anné")))
    # Hele kørslen: markørforskellen udløser ikke sol.
    rc, kald = _koer(tmp_path, monkeypatch, [[_c("person.birth", "f. 3. maj 1390")],
                                             [_c("person.birth", "3. maj 1390")]])
    assert rc == 0 and kald == [("R-1", TERRA), ("R-1", TERRA)]
    assert "valg=foerste" in capsys.readouterr().out


def test_markoerer_fjernes_kun_paa_dato_praedikater():
    """`d.` foran en titel er tekst, ikke en dødsmarkør."""
    assert r.indholdsnoegle(_rollet(_c("person.title", "d. ældre"))) != \
        r.indholdsnoegle(_rollet(_c("person.title", "ældre")))


def test_indholdsnoeglen_er_et_sorteret_multisaet_af_tripler():
    a = _rollet(_c("person.title", "væbner", confidence=0.1), _c("person.birth", "f. 1390"))
    b = [dict(c, clause_ordinals=[1, 1], confidence=1.0) for c in reversed(a)]
    assert r.indholdsnoegle(a) == r.indholdsnoegle(b) == (
        ("person.birth", "principal", "1390"), ("person.title", "principal", "væbner"))
    # Multisæt: to ens claims er ikke ét.
    assert r.indholdsnoegle(a + a[:1]) != r.indholdsnoegle(a)
    # Rollen tæller.
    assert r.indholdsnoegle([dict(a[0], persona_role="other")]) != r.indholdsnoegle(a[:1])


def test_objektvaerdi_er_raw_og_normalized():
    """For objektværdier er værdien `raw`; en `normalized` ud over null er også indhold."""
    def k(v):
        return r.indholdsnoegle([{"predicate": "relation.marriage", "persona_role": "other", "value": v}])
    assert k({"raw": "Mette  Opdigtsdatter", "normalized": None}) == k({"raw": "mette opdigtsdatter"})
    assert k({"raw": "Mette", "normalized": "x"}) != k({"raw": "Mette", "normalized": None})


# --- review focus 5: prædikat, der ikke findes, og principal på en slaegt_tekst --------------------

def test_ukendt_praedikat_stopper(tmp_path, monkeypatch, capsys):
    svar = [_c("person.opfundet", "noget"), _c("person.title", "væbner")]
    records = {"R-1": _rec("R-1"), "R-2": _rec("R-2")}
    profil = _profil_med_afvisningsregel(tmp_path, PERSON_PROFIL, "stop")
    rc, kald = _koer(tmp_path, monkeypatch, [svar, svar], records=records, forslagsprofil=profil)
    out = capsys.readouterr().out
    assert rc == 1
    assert "STOP_PREDICATE_UNKNOWN ved R-1" in out and "BUNDLE_STOPPED" in out
    assert [k for k, _ in kald] == ["R-1"]          # hverken Terra-2 eller R-2 sendes


@pytest.mark.parametrize("claim", [
    _c("person.name", "Henrik Prøvesen", persona=None),          # person.*: runneren afviser (ingen persona)
    _c("event.marriage", {"raw": "Gift 1° m. Mette", "normalized": None}, persona=None),  # event.* er principal
])
def test_slaegt_tekst_principal_afvist(tmp_path, monkeypatch, capsys, claim):
    # Eksporten giver en post uden persona `persona_id = ""` (export_43b_runner_input.R).
    key = "slaegt-tekst:testslaegt-a"
    records = {key: _rec(key, persona="", tekst="Slægten fører navnet von Prøvesen. Gift 1° m. Mette."),
               "slaegt-tekst:testslaegt-b": _rec("slaegt-tekst:testslaegt-b", persona="")}
    adelsnavn = _c("lineage.adelsnavn", {"raw": "von Prøvesen", "normalized": None}, persona=None)
    rc, kald = _koer(tmp_path, monkeypatch, [[adelsnavn, claim], [adelsnavn, claim]],
                     records=records, forslagsprofil=SLAEGT_PROFIL)
    out = capsys.readouterr().out
    assert rc == 1
    assert f"STOP_PRINCIPAL_UDEN_PERSONA ved {key}" in out
    assert {k for k, _ in kald} == {key}


@pytest.mark.parametrize("claim,kode", [
    (_c("person.name", "Henrik Prøvesen", persona=None), "STOP_PRINCIPAL_UDEN_PERSONA"),
    (_c("person.opfundet", "noget", persona=None), "STOP_PREDICATE_UNKNOWN"),
])
def test_svar_med_kun_afviste_claims_stopper_ogsaa(tmp_path, monkeypatch, capsys, claim, kode):
    """Er ALLE claims i et svar afvist, er kørslen `failed/validation_failed` uden `rejected` og caches ikke.
    Den strukturelle fejl stopper allerede den pågældende Terra-kørsel og går ikke videre."""
    key = "slaegt-tekst:testslaegt-a"
    records = {key: _rec(key, persona=""), "slaegt-tekst:testslaegt-b": _rec("slaegt-tekst:testslaegt-b", persona="")}
    profil = (_profil_med_afvisningsregel(tmp_path, SLAEGT_PROFIL, "stop")
              if kode == "STOP_PREDICATE_UNKNOWN" else SLAEGT_PROFIL)
    rc, kald = _koer(tmp_path, monkeypatch, [[claim]], records=records, forslagsprofil=profil)
    out = capsys.readouterr().out
    assert rc == 1 and f"{kode} ved {key}" in out
    assert kald == [(key, TERRA)]


def test_afvist_foerste_svar_stopper_foer_senere_svar(tmp_path, monkeypatch, capsys):
    """Et ukendt prædikat i Terra-1 stopper, selv om de senere svar kunne være gyldige."""
    god = [_c("person.title", "væbner")]
    profil = _profil_med_afvisningsregel(tmp_path, PERSON_PROFIL, "stop")
    rc, kald = _koer(tmp_path, monkeypatch, [[_c("person.opfundet", "noget")], god, god], forslagsprofil=profil)
    out = capsys.readouterr().out
    assert rc == 1 and "STOP_PREDICATE_UNKNOWN ved R-1" in out
    assert [m for _, m in kald] == [TERRA]


@pytest.mark.parametrize("fejl", ["timeout", "skemabrud", "valideringsfejl"])
def test_manglende_terra_koersel_genkoeres_uden_sol(tmp_path, monkeypatch, capsys, fejl):
    """Den samme Terra-kørsel prøves igen; et manglende svar er aldrig uenighed."""
    ugyldig = [_c("person.birth", {"raw": "3. maj 1390"})]
    foerste = ugyldig if fejl == "valideringsfejl" else fejl
    god = [_c("person.title", "væbner")]
    rc, kald = _koer(tmp_path, monkeypatch, [foerste, god, god])
    assert rc == 0 and [m for _, m in kald] == [TERRA, TERRA, TERRA]
    assert "valg=foerste" in capsys.readouterr().out


@pytest.mark.parametrize("fejl", ["timeout", "skemabrud", "valideringsfejl"])
def test_terra_koersel_stopper_efter_to_fejlede_forsoeg(tmp_path, monkeypatch, capsys, fejl):
    ugyldig = [_c("person.birth", {"raw": "3. maj 1390"})]
    svar = ugyldig if fejl == "valideringsfejl" else fejl
    rc, kald = _koer(tmp_path, monkeypatch, [svar, svar])
    out = capsys.readouterr().out
    assert rc == 1 and [m for _, m in kald] == [TERRA, TERRA]
    assert "STOP_TERRA_" in out and "ved R-1" in out and "BUNDLE_STOPPED" in out


@pytest.mark.parametrize("fejl", ["timeout", "skemabrud", "valideringsfejl"])
def test_ugyldigt_sol_svar_stopper_uden_genkoersel(tmp_path, monkeypatch, capsys, fejl):
    ugyldig = [_c("person.birth", {"raw": "3. maj 1390"})]
    sol = ugyldig if fejl == "valideringsfejl" else fejl
    rc, kald = _koer(tmp_path, monkeypatch,
                     [[_c("person.title", "væbner")], [_c("person.name", "Henrik Prøvesen")], sol])
    out = capsys.readouterr().out
    assert rc == 1 and [m for _, m in kald] == [TERRA, TERRA, SOL]
    assert "STOP_SOL_" in out and "ved R-1" in out


@pytest.mark.parametrize("koersel", ["terra-1", "terra-2", "sol"])
@pytest.mark.parametrize(("claim", "kode"), [
    (_c("person.name", "Prøvefigur", persona=None), "STOP_PRINCIPAL_UDEN_PERSONA"),
    (_c("event.marriage", {"raw": "Fiktiv prøveværdi"}, persona=None), "STOP_PRINCIPAL_UDEN_PERSONA"),
    (_c("mention.place", {"raw": "Fiktiv prøveværdi"}, persona=None), "STOP_ROLE_UNKNOWN"),
    (_c("mention.organization", "Fiktiv prøveværdi", persona=None), "STOP_PREDICATE_UNKNOWN"),
])
def test_strukturel_stopfejl_i_enhver_koersel_stopper(tmp_path, monkeypatch, capsys, koersel, claim, kode):
    key = "slaegt-tekst:test"
    tilstand = "stop" if kode == "STOP_PREDICATE_UNKNOWN" else "stop-frasorter-ukendt-praedikat"
    profil = _profil_med_afvisningsregel(tmp_path, SLAEGT_PROFIL, tilstand)
    records = {key: _rec(key, persona="", tekst="Prøvefigur. Fiktiv prøveværdi.")}
    god = [_c("lineage.adelsnavn", {"raw": "Prøvefigur"}, persona=None)]
    anden = [_c("lineage.introduction", "Fiktiv prøveværdi.", persona=None)]
    daarlig = god + [_c("mention.organization", "Fiktiv prøveværdi", persona=None), claim]
    svar = {"terra-1": [daarlig], "terra-2": [god, daarlig], "sol": [god, anden, daarlig]}[koersel]
    rc, kald = _koer(tmp_path, monkeypatch, svar, records=records, forslagsprofil=profil)
    assert rc == 1 and f"{kode} ved {key}" in capsys.readouterr().out
    assert len(kald) == {"terra-1": 1, "terra-2": 2, "sol": 3}[koersel]


def test_slaegt_tekst_afviser_relation_selv_med_other_form(tmp_path, monkeypatch, capsys):
    key = "slaegt-tekst:testslaegt-a"
    claim = _c("relation.marriage", {"raw": "Testdatter", "normalized": None}, persona=None)
    rc, kald = _koer(tmp_path, monkeypatch, [[claim]],
                     records={key: _rec(key, persona="", tekst="Gift med Testdatter.")},
                     forslagsprofil=SLAEGT_PROFIL)
    assert rc == 1 and kald == [(key, TERRA)]
    assert f"STOP_ROLE_UNKNOWN ved {key}" in capsys.readouterr().out


def test_slaegt_tekst_med_kun_slaegtsudsagn_gaar_igennem(tmp_path, monkeypatch, capsys):
    key = "slaegt-tekst:testslaegt-a"
    tekst = "Slægten fører navnet von Prøvesen."
    adelsnavn = _c("lineage.adelsnavn", {"raw": "von Prøvesen", "normalized": None}, persona=None)
    rc, kald = _koer(tmp_path, monkeypatch, [[adelsnavn], [adelsnavn]],
                     records={key: _rec(key, persona="", tekst=tekst)}, forslagsprofil=SLAEGT_PROFIL)
    assert rc == 0 and kald == [(key, TERRA), (key, TERRA)]
    assert "valg=foerste" in capsys.readouterr().out


# --- bindingen: valgreglen er en del af GO-grundlaget -------------------------------------------

def test_valgregel_uden_binding_i_manifestet_stopper_foer_kald(tmp_path, monkeypatch, capsys):
    rc, kald = _koer(tmp_path, monkeypatch, [], bind=False)
    assert rc == 1 and kald == [] and "VALGREGEL_UNBOUND" in capsys.readouterr().out


def test_bundet_valgregel_kraever_flaget(tmp_path, monkeypatch, capsys):
    rc, kald = _koer(tmp_path, monkeypatch, [], flag=False)
    assert rc == 1 and kald == [] and "VALGREGEL_DRIFT" in capsys.readouterr().out


@pytest.mark.parametrize("modeller", [{"terra-2": "unknown-model"}, {"sol": "gpt-5.6-sol"}])
def test_manifestets_modeller_skal_matche_profilen(tmp_path, monkeypatch, capsys, modeller):
    rc, kald = _koer(tmp_path, monkeypatch, [], bundne_modeller=modeller)
    assert rc == 1 and kald == [] and "VALGREGEL_MODEL_DRIFT" in capsys.readouterr().out


def test_anden_forslagsprofil_end_den_bundne_stopper(tmp_path, monkeypatch, capsys):
    """Manifestet er bundet til personpostprofilen; runneren får slaegt_tekst-profilen."""
    rc, kald = _koer(tmp_path, monkeypatch, [], runner_profil=SLAEGT_PROFIL)
    assert rc == 1 and kald == [] and "FORSLAGSPROFIL_DRIFT" in capsys.readouterr().out


# --- prompt 1.2.0 ---------------------------------------------------------------------------------

PROMPT = REFERENCER / "evidence-extract-prompt-1.2.0.md"


def test_prompt_sha_bundet(tmp_path, monkeypatch):
    profil = evidence_extract.load_profile(R2)
    tekst = PROMPT.read_text(encoding="utf-8")
    assert profil["prompt_file"] == PROMPT.name
    assert profil["prompt_sha256"] == hashlib.sha256(tekst.encode("utf-8")).hexdigest()
    assert profil["prompt_version"] == "evidence-extract-1.2.0"
    # Én byte ændret = drift, ikke en stille ny prompt.
    with pytest.raises(evidence_extract.ExtractionError, match="EXTRACTION_PROMPT_FILE_DRIFT"):
        evidence_extract.resolve_prompt(PROMPT.name, hashlib.sha256((tekst + " ").encode("utf-8")).hexdigest())
    # Manifestet bærer samme sha, og kørslen stopper, hvis profilen siden peger på andre bytes.
    m = bm.build_manifest({"records": ["R-1"], "bundter": {"b": ["R-1"]}, "record_input_sha256": {"R-1": "h"},
                           "strata_version": "t", "strata_sha256": "s"}, dagsvaerk="7b-l1a",
                          restore_identity="x", ledger_sha256="l", profil=profil, claims_schema_sha256="c")
    assert m["prompt_sha256"] == profil["prompt_sha256"] and m["prompt_file"] == PROMPT.name
    # De ældre profiler er urørte.
    assert evidence_extract.load_profile("daa-2018-20-v2")["prompt_file"] == "evidence-extract-prompt-1.0.0.md"
    assert evidence_extract.load_profile("daa-1939-v2")["prompt_file"] == "evidence-extract-prompt-1.1.0.md"


def test_prompten_naevner_de_seks_nye_praedikater_og_kun_kendte():
    tekst = PROMPT.read_text(encoding="utf-8")
    for p in ("person.floruit", "person.cause_of_death", "person.ennoblement", "person.convent_entry",
              "event.divorce", "lineage.adelsnavn", "person.birth_name"):
        assert f"`{p}`" in tekst, p
    naevnte = set(re.findall(r"`((?:person|event|relation|mention|reference|lineage|heraldry|image|genealogy)"
                             r"\.[a-z_]+)`", tekst))
    assert naevnte and naevnte <= set(evidence_extract.PREDICATES), naevnte - set(evidence_extract.PREDICATES)


def test_prompten_har_fortolkningsreglerne():
    tekst = PROMPT.read_text(encoding="utf-8")
    # Eksporten (export_43b_runner_input.R) giver en post uden persona `persona_id = ""`, ikke null.
    for brudstykke in ("ridder", "væbner", "hr.", "-†", "-1428-", "ca.", "erhvervet",
                       "henvisning", "ORDRET", "Er `persona_id` tom (`\"\"`) eller `null`",
                       "fødenavn", "andre navneformer", "person.birth_name", "person.name_variant"):
        assert brudstykke in tekst, brudstykke


def test_promptens_eksempler_er_gyldige_svar():
    """Eksemplerne skal selv bestå runnerens validering, ellers lærer de modellen en afvist form."""
    tekst = PROMPT.read_text(encoding="utf-8")
    poster = re.findall(r"Post \(`persona_id` = (.+?)\):\n\n```\n(.*?)```", tekst, re.S)
    svar = re.findall(r"Svar:\n\n```json\n(.*?)```", tekst, re.S)
    assert len(poster) == len(svar) == 2
    for (persona, post), s in zip(poster, svar):
        persona_id = "" if persona.strip() == '`""`' else "<postens persona_id>"
        klausuler = [re.sub(r"^\d+\. ", "", linje) for linje in post.strip().splitlines()]
        rec = {"record_key": "X-1", "persona_id": persona_id,
               "clauses": [{"ordinal": i, "verbatim_text": k, "verbatim_sha256": sha256_text(k)}
                           for i, k in enumerate(klausuler, 1)]}
        claims = json.loads(s)["claims"]
        evidence_runner.validate_record_claims(claims, rec)
        for c in claims:
            assert set(c) == evidence_runner.CLAIM_KEYS


def test_r2_profilen_har_kun_promptbindingen_og_de_kraevede_felter():
    """Task 11 udvider profilen med klausulregler; Task 12 ejer kun promptbindingen."""
    raw = json.loads((REFERENCER / "extraction-profiles.json").read_text(encoding="utf-8"))["profiles"][R2]
    assert raw["model_id"] == TERRA and raw["escalation_model_id"] == SOL
    assert raw["prompt_file"] == PROMPT.name

"""Tests for build_claude_manifest.py — kun opdigtede personer og datoer (repoet er offentligt)."""
from __future__ import annotations

import ast
import json
import re
import stat
from pathlib import Path

import pytest

import build_claude_manifest as bcm
import build_source_evidence_manifest as sem
import claude_profil
import evidence_runner as er
import flok_s1
import model_tilladelse as mt
import segment_flok
from build_43b_proposal_manifest import verify_runner_manifest
from test_segment_flok import TEKST

HER = Path(__file__).resolve().parent
KILDE, SOURCE, VERSION, PREFIX = "proeve", 990001, "2.1.357", "px:"
FORSLAG = {**json.loads((HER.parent / "references" / "reimport-profiles" / "daa-2018-20-r2-interpretation-proposal-v3.json")
                        .read_text(encoding="utf-8")), "source_id": SOURCE, "profile_id": "px-forslag"}
PROFIL = claude_profil.load_profile("daa-1948-klassisk-v1")


def s1_manifest(tekst=TEKST, slaegt=False):
    r = flok_s1.s1_poster(tekst, [], slaegtskode="PX")
    tekster = [flok_s1.slaegtstekst(r["kildetekst"], "px")] if slaegt else None
    p = {"raw_text_sha256": r["kildetekst_sha256"], "source_id": SOURCE, "profile_id": "px-s1", "profile_sha256": "0" * 64,
         "segment_version": "px", "expected_counts": {"source_evidence": 1 if slaegt else len(r["poster"]), "person_creates": 0},
         "writer_config": {"helpost_observation_kind": "slaegt_tekst"} if slaegt else {}}
    return sem.build_manifest(p, r["kildetekst"].encode(), [] if slaegt else r["poster"], slaegt_tekster=tekster), r["kildetekst"]


def s2_manifest(s1):
    """S2's form med en enkel deling ved semikolon; den rigtige deling prøves i test_klassisk_ende_til_ende."""
    ops = []
    for op in s1["operations"]:
        t = op["verbatim_text"]
        ks = [{"ordinal": i, "char_from": m.start(), "char_to": m.end(), "verbatim_sha256": er.sha256_text(m[0])}
              for i, m in enumerate(re.finditer(r"[^;]+;?", t), 1)]
        ops.append({"source_record_key": op["source_record_key"], "rendition_content_sha256": op["rendition_content_sha256"],
                    "parent_verbatim_sha256": er.sha256_text(t), "clauses": ks})
    return {"source": {"id": SOURCE}, "operations": ops}


def grundlag(tekst=TEKST, slaegt=False):
    s1, kildetekst = s1_manifest(tekst, slaegt)
    poster = mt.poster_af_kilden(tekst, [], slaegtskode="PX", slug="px", segment_facit=segment_flok.segmenter(tekst)["rapport"])
    afg = {p["record_key"]: {"tekst_sha256": er.sha256_text(p["tekst"]), "grunde": p["andre"]} for p in poster if p["andre"]}
    liste = mt.byg_liste(poster, afg, kilde=KILDE)
    lev = {"schema_version": "model-leverandoerer-1.0", "kilder": {KILDE: {
        "leverandoerer": ["anthropic"], "liste_sha256": liste["liste_sha256"], "antal_tilladte": len(liste["tilladte"]),
        "antal_udelukkede": len(liste["udelukkede"]), "koersel_godkendt": None}}}
    return s1, s2_manifest(s1), kildetekst, liste, lev


def lav_input(g, **over):
    s1, s2, kildetekst, liste, lev = g
    return bcm.byg_input(s1, s2, over.get("kildetekst", kildetekst), source_id=over.get("source_id", SOURCE),
                         persona_key_prefix=PREFIX, liste=liste, leverandoerer=lev, kilde=KILDE)


def lav_manifest(ri, liste, forslag=FORSLAG):
    return bcm.byg_manifest(ri, profil=PROFIL, forslagsprofil=forslag, liste=liste, kilde=KILDE, restore_identity="px",
                            cli_version=VERSION)


def kode(f, *a, **k):
    with pytest.raises(ValueError) as e:
        f(*a, **k)
    return bcm.fejlkode(e.value)


def test_udelukket_post_er_ikke_i_input():
    g = grundlag()
    ri = lav_input(g)
    ude = {u["record_key"] for u in g[3]["udelukkede"]}
    skrevet = json.dumps(ri, ensure_ascii=False)
    assert "PX-B.2.0-U" in ude and "PX-B.1.0-U" in ri["records"]
    assert not ude & ri["records"].keys() and "Finn" not in skrevet and not any(f'"{u}"' in skrevet for u in ude)


def test_persona_kun_paa_personposter():
    ri = lav_input(grundlag())
    assert all(re.fullmatch(r"[0-9a-f-]{36}", r["persona_id"]) for r in ri["records"].values())
    s = lav_input(grundlag(slaegt=True))["records"]
    assert list(s) == ["slaegt-tekst:px"] and s["slaegt-tekst:px"]["persona_id"] == ""


def test_klausultekst_skaeres_af_s2():
    for r in lav_input(grundlag())["records"].values():
        assert all(er.sha256_text(k["verbatim_text"]) == k["verbatim_sha256"] for k in r["clauses"])


def test_klausul_uden_for_posten_stopper():
    g = grundlag()
    rec = json.loads(json.dumps(next(iter(lav_input(g)["records"].values()))))
    bcm.kontroller_post(rec, g[3], g[4], KILDE)
    rec["clauses"][0]["verbatim_text"] = "Finn, f. 3 Maj 1910"
    assert kode(bcm.kontroller_post, rec, g[3], g[4], KILDE) == "CLAUSE_OUTSIDE_POST"


@pytest.mark.parametrize("aendr, forventet", [
    (lambda s1, s2: s2["operations"][0].update(parent_verbatim_sha256="0" * 64), "CLAUDE_INPUT_TEKST_AFVIGER"),
    (lambda s1, s2: s2["operations"][0]["clauses"][0].update(char_to=3), "CLAUDE_INPUT_KLAUSUL_AFVIGER"),
    (lambda s1, s2: s2["operations"][0].update(clauses=[]), "CLAUDE_INPUT_KLAUSUL_AFVIGER"),
    (lambda s1, s2: s2["operations"].pop(0), "CLAUDE_INPUT_DAEKNING"),
    (lambda s1, s2: s1["operations"][0].update(source_record_key="PX-Z.1.0-1"), "CLAUDE_INPUT_DAEKNING"),
    (lambda s1, s2: s1["operations"][0].update(category="slaegt_tekst"), "CLAUDE_INPUT_BLANDEDE_ARTER"),
    (lambda s1, s2: s2["source"].update(id=1), "CLAUDE_INPUT_KILDE_AFVIGER")])
def test_input_der_ikke_haenger_sammen_afvises(aendr, forventet):
    g = json.loads(json.dumps(grundlag()))
    tilladt = {t["record_key"] for t in g[3]["tilladte"]}
    for m in g[:2]:                                      # en tilladt post først, så ændringen rammer den
        m["operations"].sort(key=lambda o: (o["source_record_key"] not in tilladt, o["source_record_key"]))
    aendr(g[0], g[1])
    assert kode(lav_input, g) == forventet


def test_anden_kildetekst_afvises():
    assert kode(lav_input, grundlag(), kildetekst="andet") == "CLAUDE_INPUT_KILDETEKST_AFVIGER"


def test_manifest_godtages_af_s3_og_binder_alt():
    g = grundlag()
    ri = lav_input(g)
    m = lav_manifest(ri, g[3])
    verify_runner_manifest(m, m["manifest_sha256"])
    assert m["records"] == sorted(ri["records"]) and m["valgregel"]["modeller"]["sol"] == "claude-opus-5-6"
    assert m["claude_cli_version"] == VERSION and m["positivliste_sha256"] == g[3]["liste_sha256"]
    assert "Prøve" not in json.dumps(m, ensure_ascii=False)
    ri2 = json.loads(json.dumps(ri))
    ri2["records"][m["records"][0]]["persona_id"] = "x"
    assert lav_manifest(ri2, g[3])["manifest_sha256"] != m["manifest_sha256"]
    assert kode(lav_manifest, ri, g[3], {**FORSLAG, "source_id": 1}) == "CLAUDE_MANIFEST_KILDE_AFVIGER"


def test_kodelisten_er_hele_importgrafen():
    mapper = (HER, HER.parents[3] / "tools" / "afgoerelsespakke")

    def naboer(sti):
        for n in ast.parse(sti.read_text(encoding="utf-8")).body:
            for navn in [a.name for a in n.names] if isinstance(n, ast.Import) else [n.module] if isinstance(n, ast.ImportFrom) else []:
                yield from (m / f"{navn}.py" for m in mapper if (m / f"{navn}.py").exists())
    fundet, koe = set(), [HER / "run_evidence_claude.py"]
    while koe:
        if (p := koe.pop()) not in fundet:
            fundet.add(p)
            koe += naboer(p)
    assert fundet == {(HER / f).resolve() for f in bcm.KODEFILER if f.endswith(".py")}


def test_kommandolinjen(tmp_path, capsys):
    s1, s2, kildetekst, liste, lev = grundlag()
    f = {"s1": s1, "s2": s2, "positivliste": liste, "forslagsprofil": FORSLAG}
    arg = []
    (tmp_path / "leverandoerer").write_text(json.dumps(lev), encoding="utf-8")
    koer = lambda: bcm.main(arg, cli_version=lambda: VERSION, leverandoerfil=tmp_path / "leverandoerer")  # noqa: E731
    for navn, indhold in f.items():
        (tmp_path / navn).write_text(json.dumps(indhold), encoding="utf-8")
        arg += [f"--{navn}", str(tmp_path / navn)]
    (tmp_path / "k").write_text(kildetekst, encoding="utf-8")
    arg += ["--kildetekst", str(tmp_path / "k"), "--kilde", KILDE, "--profil-id", PROFIL["profile_id"], "--persona-prefix", PREFIX,
            "--restore-identity", "px", "--input-ud", str(tmp_path / "ri"), "--ud", str(tmp_path / "m")]
    assert koer() == 0
    assert all(stat.S_IMODE((tmp_path / n).stat().st_mode) == 0o600 for n in ("ri", "m"))
    (tmp_path / "s2").write_text(json.dumps({**s2, "operations": s2["operations"][:1]}), encoding="utf-8")
    capsys.readouterr()
    assert koer() == 1
    vist = capsys.readouterr()
    assert vist.err.strip() == "CLAUDE_INPUT_DAEKNING" and vist.out == ""

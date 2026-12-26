"""Tests for haandark.py — kun opdigtede personer og datoer (repoet er offentligt)."""
from __future__ import annotations

import html
import json
import re
import stat

import pytest

import build_claude_manifest as bcm
import haandark as h
from build_43b_proposal_manifest import verify_runner_manifest
from test_build_claude_manifest import FORSLAG, PREFIX, SOURCE, grundlag
from test_segment_flok import TEKST

FINN = "PX-B.2.0-U"


def data(tekst=TEKST):
    s1, s2, kildetekst, liste, _ = grundlag(tekst)
    return bcm.udskaer(s1, s2, kildetekst, liste, source_id=SOURCE, persona_key_prefix=PREFIX, udelukkede=True), liste


def svar(ri, **felter):
    """Alle poster får det første ord som navn; Finn får `felter`."""
    ud = {k: {"person.name": r["post_verbatim_text"].split()[0].rstrip(",")} for k, r in ri["records"].items()}
    ud[FINN] = {"person.name": "Finn", **{p.replace("_", "."): v for p, v in felter.items()}}
    return {"schema_version": "haand-svar-1.0", "ark_sha256": h.ark_sha256(ri), "svar": ud}


def laes(s, ri):
    return h.laes_svar(s, ri, forslagsprofil=FORSLAG, restore_identity="px")


def kode(f, *a):
    with pytest.raises(ValueError) as e:
        f(*a)
    return bcm.fejlkode(e.value)


def test_arket_har_kun_udelukkede_poster():
    ri, liste = data()
    ark = h.byg_ark(ri)
    assert set(re.findall(r'data-noegle="([^"]+)"', ark)) == {u["record_key"] for u in liste["udelukkede"]}
    assert "Finn, f. 3 Maj 1910" in ark and "Ejler" not in ark and "Safari" in ark


def test_arket_har_ingen_eksterne_kald():
    ark = h.byg_ark(data()[0])
    assert not re.search(r"https?:|src=|<link|@import|fetch\(|XMLHttp|localStorage|sendBeacon", ark)
    assert "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'" in ark


def test_html_i_teksten_koeres_ikke():
    ri, _ = data()
    ri["records"][FINN]["post_verbatim_text"] += "<script>alert(1)</script>"
    ark = h.byg_ark(ri)
    assert ark.count("<script>") == 1 and html.escape("<script>alert(1)</script>") in ark


def test_output_har_modelkoerslens_form():
    ri, _ = data()
    m, ud = laes(svar(ri, person_birth="f. 3 Maj 1910"), ri)
    verify_runner_manifest(m, m["manifest_sha256"])
    assert set(m["valgregel"]["modeller"].values()) == {h.MODEL} and m["leverandoer"] == "menneske"
    assert set(ud) == {"valgregel", "manifest_sha256", "runner_output"}
    r = next(r for r in ud["runner_output"] if r["noegle"]["record_key"] == FINN)
    assert [(c["predicate"], c["value"]) for c in r["forslag"]] == [("person.name", "Finn"), ("person.birth", "f. 3 Maj 1910")]
    assert r["model"] == h.MODEL and r["antal_omskrevne_praedikater"] == 0


def test_spoergsmaalstegn_saenker_sikkerheden():
    ri, _ = data(TEKST.replace("f. 3 Maj 1910", "f. 1910?"))
    _, ud = laes(svar(ri, person_birth="f. 1910?"), ri)
    assert [c["confidence"] for r in ud["runner_output"] for c in r["forslag"] if c["predicate"] == "person.birth"] == [0.5]


@pytest.mark.parametrize("aendr, forventet", [
    (lambda s: s["svar"][FINN].update({"person.birth": "f. 1911"}), "HAAND_VAERDI_IKKE_I_KLAUSUL"),
    (lambda s: s["svar"][FINN].update({"person.name": " "}), "HAAND_NAVN_MANGLER"),
    (lambda s: s["svar"][FINN].update({"person.residence": "Testby"}), "HAAND_FELT_UKENDT"),
    (lambda s: s["svar"].pop(FINN), "HAAND_SVAR_DAEKNING"),
    (lambda s: s.update(ark_sha256="0" * 64), "HAAND_SVAR_FRA_ANDET_ARK")])
def test_forkerte_svar_afvises(aendr, forventet):
    ri, _ = data()
    s = svar(ri)
    aendr(s)
    assert kode(laes, s, ri) == forventet


def test_svarene_gaelder_ogsaa_efter_at_kilden_har_faaet_sit_endelige_id():
    """Arket udfyldes med et foreløbigt kilde-id; ens tekst er nok, en ændret tekst er ikke."""
    ri, _ = data()
    s = svar(ri, person_birth="f. 3 Maj 1910")
    nyt = json.loads(json.dumps(ri))
    nyt["source_id"] = SOURCE + 1
    for i, r in enumerate(nyt["records"].values()):
        r["persona_id"] = f"00000000-0000-4000-8000-{i:012d}"
    m, ud = h.laes_svar(s, nyt, forslagsprofil={**FORSLAG, "source_id": SOURCE + 1}, restore_identity="px")
    assert m["source_id"] == SOURCE + 1 and m["runner_input_sha256"] == bcm.input_sha256(nyt) != bcm.input_sha256(ri)
    ider = {c["source_persona_id"] for r in ud["runner_output"] for c in r["forslag"]}
    assert ider == {r["persona_id"] for r in nyt["records"].values()}
    nyt["records"][FINN]["post_verbatim_text"] += " x"
    assert kode(laes, s, nyt) == "HAAND_SVAR_FRA_ANDET_ARK"


def test_svarfil_med_aabne_rettigheder_afvises(tmp_path):
    f = tmp_path / "svar.json"
    f.write_text("{}", encoding="utf-8")
    f.chmod(0o644)
    assert kode(h.laes_svarfil, f) == "HAAND_SVARFIL_IKKE_PRIVAT"
    f.chmod(0o600)
    assert h.laes_svarfil(f) == {}
    (tmp_path / "link").symlink_to(f)
    assert kode(h.laes_svarfil, tmp_path / "link") == "HAAND_SVARFIL_IKKE_PRIVAT"


def test_kommandolinjen_er_privat_og_tavs(tmp_path, capsys):
    s1, s2, kildetekst, liste, _ = grundlag()
    for navn, x in {"s1": s1, "s2": s2, "positivliste": liste, "forslagsprofil": FORSLAG}.items():
        (tmp_path / navn).write_text(json.dumps(x), encoding="utf-8")
    (tmp_path / "kildetekst").write_text(kildetekst, encoding="utf-8")
    faelles = [x for n in ("s1", "s2", "kildetekst", "positivliste") for x in (f"--{n}", str(tmp_path / n))] + ["--persona-prefix", PREFIX]
    assert h.main(["byg", *faelles, "--ud", str(tmp_path / "ark.html")]) == 0
    f = tmp_path / "svar"
    f.write_text(json.dumps(svar(data()[0])), encoding="utf-8")
    f.chmod(0o644)
    laes_arg = ["laes", *faelles, "--svar", str(f), "--forslagsprofil", str(tmp_path / "forslagsprofil"), "--restore-identity", "px",
                *(x for n in ("ud-input", "ud-manifest", "ud-output") for x in (f"--{n}", str(tmp_path / n)))]
    assert h.main(laes_arg) == 1 and not (tmp_path / "ud-output").exists()
    f.chmod(0o600)
    assert h.main(laes_arg) == 0
    for n in ("ark.html", "ud-input", "ud-manifest", "ud-output"):
        assert stat.S_IMODE((tmp_path / n).stat().st_mode) == 0o600
    vist = capsys.readouterr()
    assert "Finn" not in vist.out + vist.err and "PX-" not in vist.out + vist.err

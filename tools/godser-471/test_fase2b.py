"""Tests for fase 2b (#471): overskriftens perioder, udledte perioder, fletning og runbook. Kører uden database.

Kør med `/usr/bin/python3 -m pytest tools/godser-471/test_fase2b.py`.
Overskrifterne i reglernes tests er bogens egne (DAA 2018-20 om afdøde, citeret i designet). Data i plan-, ark-, flet- og
runbooktestene er opdigtede (»Testrup«, »Prøvegaard«).
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import re
import subprocess
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
REPO = HER.parents[1]


@pytest.fixture(scope="module")
def f():
    spec = importlib.util.spec_from_file_location("fase2b", HER / "fase2b.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["fase2b"] = mod
    spec.loader.exec_module(mod)
    return mod


# ===================================================================== A: reglerne på bogens overskrifter

OTTO = "Otto til Wittenberg med Tresdorf (1667-†)."
ACHIM = "Achim til Fahren (Fahren S., Plön Kr.), Goldebeck (-1635) og Maslow (-1637-)."
HENNEKE = "Henneke til Gallentin og Wendisch Rambow (-1414)."
TIELLUF = ("Tielluf til Guldborggaard (1465-†) (Lindelse S., Langelands Sønder H.) og Gram (ca. 1467-†) (Gram S., "
           "Frøs H.), Steensgaard (Svanninge S., Sallinge H.) og Tovskov (mellem 1468 og 1476-†) (Sommersted S., Gram H.).")

# (overskrift, gods, nuværende periode, forslag, forvalg, kategori)
REGLER = [
    (OTTO, "Wittenberg", None, "1667-†", True, "forslag"),             # »X med Y (P)«
    (OTTO, "Tresdorf", "1667", "1667-†", True, "forslag"),            # afkortning
    ("Iwan til Gaarz (1496-†).", "Gaarz", "1496", "1496-†", True, "forslag"),
    ("Hinrich til Dunkelstorf (-1353).", "Dunkelstorf", None, "-1353", True, "forslag"),
    ("Henneke til Ziesendorf (-1419-1428-).", "Ziesendorf", None, "-1419-1428-", True, "forslag"),
    (HENNEKE, "Wendisch Rambow", None, "-1414", True, "forslag"),       # »X og Y (P)«: Y forvalgt
    (HENNEKE, "Gallentin", None, "-1414", False, "skal"),             # X: forslag uden forvalg
    (ACHIM, "Fahren", None, None, True, "enkle"),                      # stedsparentes er ingen periode
    (ACHIM, "Goldebeck", None, "-1635", True, "forslag"),
    (ACHIM, "Maslow", None, "-1637-", True, "forslag"),
    (ACHIM, "Elmenhorst", "Overtog 1615 det Bülowske gods Elmenhorst ved Klütz for otte år", None, True, "enkle"),
    (TIELLUF, "Steensgaard", None, "mellem 1468 og 1476-†", False, "skal"),  # »…, X og Y (P)«
    (TIELLUF, "Gram", None, "ca. 1467-†", True, "forslag"),
    ("Lorenz til Gnemern, Gischow og Grese (alle 1622-1629).", "Gnemern", None, "1622-1629", False, "skal"),
    ("Lorenz til Gnemern, Gischow og Grese (alle 1622-1629).", "Grese", None, "1622-1629", True, "forslag"),
    ("Detlef til Lammershagen med Selent, Bäslin og Bauersdorf (1667-1668) og Wittenberg med Tresdorf (1676-†).",
     "Bäslin", None, "1667-1668", False, "skal"),                     # »X med Y, Z … (P)« står ikke i listen
    ("Detlef til Lammershagen med Selent, Bäslin og Bauersdorf (1667-1668) og Wittenberg med Tresdorf (1676-†).",
     "Wittenberg", None, "1676-†", True, "forslag"),
    ("Greve Johann Ludwig til baroniet Brahetrolleborg (1775‑†)", "Baroniet Brahe-Trolleborg", None, "1775‑†", True,
     "forslag"),
    ("Komtesse Testa til Ober- Ellguth (1801‑†).", "Ober‑Ellguth", None, "1801‑†", True, "forslag"),
    ("Joachim (Jacob) til Rixdorf (1493-) (Lebrade S., Plön Kr.), Tovskov (ca. 1475-†), Stensgaard (-1492-1493) og "
     "Gram (ca. 1475-†).", "Steensgaard", None, "-1492-1493", False, "skal"),          # én bogstavforskel
    ("Greve Carl Otto Ferdinand til grevskaberne Reventlow (1851‑†) og Christians­ sæde (1851‑†) og baroniet "
     "Brahetrolleborg (1854‑†), Nyholm (1868‑1874) (Håsum S., Rødding H.) og medejer af Lyngdalsgaard (‑1872) "
     "(Homå S., Djurs Sønder H.).", "Lyngdalsgaard", None, "‑1872", False, "skal"),   # ejerformsord ved godset
    ("Detlef til Reetz (1636-†), Neudorff (1642-†) (Lütjenburg S., Plön Kr.), Futterkamp (1648-†), Waterneverstorf "
     "og Gischow (-†).", "Gischow", None, None, True, "enkle"),                     # »-†« har intet årstal
]


@pytest.mark.parametrize("hoved,gods,nuv,forslag,forvalg,kategori", REGLER)
def test_overskriftens_regler(f, hoved, gods, nuv, forslag, forvalg, kategori):
    v = f.vurder_raekke_a(hoved, gods, nuv)
    assert v is not None
    assert (v["forslag"], v["forvalg"], v["kategori"]) == (forslag, forvalg, kategori), v["grund"]


def test_wendisch_rambow_med_broedtekstens_periode_skal_afgoeres(f):
    """Positionen giver forvalg, men rækken har »Solgte 1414« (en anden periode med årstal): intet forvalg."""
    v = f.vurder_raekke_a(HENNEKE, "Wendisch Rambow", "Solgte 1414")
    assert (v["forslag"], v["forvalg"], v["kategori"]) == ("-1414", False, "skal")


def test_brunsholm_fra_broedteksten_aendres_ikke(f):
    """»Skrives 1729 til Brunsholm« står efter » – «: overskriften er kun navnet, så ingen ændring."""
    narr = {"id": 1, "udgave": "DAA 2018-20", "side": None, "har_streg": True, "overskrift": "Christian Albrecht"}
    n, _ = f.overskrift([narr])
    v = f.vurder_raekke_a(n["overskrift"], "Brunsholm", "1729")
    assert (v["forslag"], v["kategori"]) == (None, "enkle")


def test_narrativ_uden_tankestreg_giver_ingen_overskrift(f):
    """Uden » – « ville brødteksten blive læst som overskrift (anti-mål 3)."""
    n, grund = f.overskrift([{"id": 1, "har_streg": False, "overskrift": "Skrives 1729 til Brunsholm (1729)"}])
    assert n is None and "– " in grund
    assert f.overskrift([{"id": 1, "har_streg": True, "overskrift": "a"}, {"id": 2, "har_streg": True,
                                                                             "overskrift": "b"}])[0] is None


def test_nuvaerende_lig_bogens_er_ingen_kandidat(f):
    assert f.vurder_raekke_a(OTTO, "Tresdorf", "1667-†") is None
    assert f.vurder_raekke_a(OTTO, "Tresdorf", "1667‑ †") is None  # kun tegnforskel


def test_anden_periode_med_aarstal_giver_aldrig_forvalg(f):
    v = f.vurder_raekke_a(OTTO, "Tresdorf", "1690")
    assert v["forvalg"] is False and v["kategori"] == "skal" and v["forslag"] == "1667-†"
    v = f.vurder_raekke_a("Johann til Dunkelstorf (-1353).", "Dunkelstorf", "(-1353)")
    assert v["forvalg"] is False and "parentes" in v["grund"]


def test_uren_parentes_giver_forreste_periode_uden_forvalg(f):
    hoved = "Greve Testa til Tølløsegaard (1737‑†) og Brusgaard (1744‑†, lagt under Frisenvold) (Ølst S., Galten H.)"
    assert f.vurder_raekke_a(hoved, "Brusgaard", "1744‑†") is None
    v = f.vurder_raekke_a(hoved, "Brusgaard", None)
    assert (v["forslag"], v["forvalg"]) == ("1744‑†", False)


def test_godset_som_hovedord_foretraekkes(f):
    hoved = "Lensgreve Testa til Altenhof (1762‑†), Aschau (1782‑†) ved Altenhof og Osterrade (1758‑1772)."
    assert f.vurder_raekke_a(hoved, "Altenhof", "1762‑†") is None
    assert f.vurder_raekke_a(hoved, "Altenhof", None)["forslag"] == "1762‑†"


def test_beskyttet_godsnavn_deles_ikke(f):
    hoved = "Hartwich til Tønder Slot, Herreder og Fogderi (1440-†)."
    v = f.vurder_raekke_a(hoved, "Tønder Slot, Herreder og Fogderi", None)
    assert (v["forslag"], v["forvalg"]) == ("1440-†", True)


def test_alle_forslag_kan_skrives(f):
    for hoved, gods, nuv, *_ in REGLER:
        v = f.vurder_raekke_a(hoved, gods, nuv)
        if v and v["forslag"]:
            assert f.periode_fejl(v["forslag"]) is None, (gods, v)


# ===================================================================== B: dødsår og forgænger

def _fg(rid, periode, doed=(), visning=None, navn="Testa"):
    return {"rid": rid, "navn": navn, "periode": periode, "visning_doed": visning,
            "doed": [{"min": a, "max": b, "raw": r} for a, b, r in doed], "narrativer": []}


def test_doedsaar_struktureret_foer_tekst(f):
    assert f.doedsaar([{"min": "2002-07-13", "max": "2002-07-13", "raw": "13. juli 2002"}], None) == 2002
    assert f.doedsaar([{"min": "1676-01-01", "max": None, "raw": "efter 4 Decbr. 1676"}], None) == 1676
    assert f.doedsaar([], "† 1755") == 1755
    assert f.doedsaar([{"min": "1690-01-01", "max": "1690-12-31", "raw": "x"},
                       {"min": "1691-01-01", "max": "1691-12-31", "raw": "y"}], None) is None
    assert f.doedsaar([{"min": None, "max": None, "raw": "† s.st."}], None) is None


def test_forgaenger_er_seneste_afdoede_med_kors(f):
    fg = [_fg(1, "1906‑†", [("1938-01-12", "1938-01-12", "12. jan. 1938")]),
          _fg(2, "1939‑†", [("2002-07-13", "2002-07-13", "13. juli 2002")]),
          _fg(3, None, [])]
    g, aar, grund = f.find_forgaenger(fg)
    assert g["rid"] == 2 and aar == 2002 and grund == ""


@pytest.mark.parametrize("fg,brud", [
    ([_fg(1, "1939-1950", [("2002-07-13", "2002-07-13", "x")])], "ender ikke"),
    ([_fg(1, "1939-†", [])], "kendt dødsår"),
    ([_fg(1, "1939-†", [("1990-01-01", "1990-01-01", "x")]), _fg(2, "1995-†", [])], "senere periode"),
    ([_fg(1, "1939-†", [("1990-01-01", "1990-01-01", "x")]), _fg(2, "1940-†", [("1990-02-01", "1990-02-01", "y")])],
     "samme seneste"),
])
def test_ingen_forgaenger_uden_entydig_regel(f, fg, brud):
    g, aar, grund = f.find_forgaenger(fg)
    assert g is None and brud in grund


# ===================================================================== persondata: SQL-vagter

def _sql(f) -> dict:
    return {k: v for k, v in vars(f).items() if k.startswith("SQL_") and isinstance(v, str)}


@pytest.mark.parametrize("navn", ["SQL_RAEKKER", "SQL_KILDE_HASH_FASE2B"])
def test_porten_er_fase_2s(f, navn):
    s = getattr(f, navn)
    for led in ("p.levende IS FALSE", "p.privat IS FALSE", "NOT coalesce(p.staged, false)",
                "NOT public.person_gruppe_skjult(p.id)", "e.slags IS DISTINCT FROM 'ikke_gods'"):
        assert led in s, led
    assert f._SQL_SYNLIGE in s and f._SQL_LEVENDE in s
    assert "r.rolle IN ('ejer','medejer','panthaver')" in s


def test_person_laeses_kun_gennem_portene(f):
    person = re.compile(r"\b(?:from|join)\s+(?:public\.)?person\b", re.IGNORECASE)
    laeser = sorted(k for k, v in _sql(f).items() if person.search(v))
    assert laeser == ["SQL_KILDE_HASH_FASE2B", "SQL_RAEKKER"]
    assert len(person.findall(f._SQL_SYNLIGE)) == 1 and len(person.findall(f._SQL_LEVENDE)) == 1
    # hash: kun portene; rækker: portene + forgængerens navn (fp), som kun nås gennem kilde (= synlige)
    assert len(person.findall(f.SQL_KILDE_HASH_FASE2B)) == 2
    assert len(person.findall(f.SQL_RAEKKER)) == 3
    assert "FROM kilde kk JOIN relation fr ON fr.id = kk.rid JOIN person fp ON fp.id = kk.pid" in f.SQL_RAEKKER
    assert set(re.findall(r"\bfp\.(\w+)", f.SQL_RAEKKER)) == {"id", "visning_fuldt_navn", "visning_navn",
                                                              "visning_doed"}
    # den levende port læser kun levende; intet fra person forlader den
    lev = f._SQL_LEVENDE
    assert set(re.findall(r"\bp\.(\w+)", lev)) == {"id", "levende"} and "p.levende IS NOT FALSE" in lev
    assert "SELECT a.id AS rid, a.objekt_id AS eid" in lev
    for v in _sql(f).values():
        assert "'pid'" not in v and "'subjekt_id'" not in v


def test_levende_ejeres_tekst_laeses_aldrig(f):
    b = f._SQL_B
    for forbudt in ("citat_tekst", "narrative", "visning_", "person", "fact"):
        assert forbudt not in b, forbudt
    # B's rækker i svaret: kun relation, gods, rolle, periode, valgt påstand, antal citationer og forgængerne
    m = re.search(r"'b', \(SELECT coalesce\(json_agg\(json_build_object\((.*?)'forgaengere'", f.SQL_RAEKKER, re.S)
    assert set(re.findall(r"'(\w+)'", m.group(1))) == {"rid", "estate_id", "estate", "rolle", "periode", "valgt",
                                                       "citationer"}
    # forgængerne er kun synlige (afdøde) personer
    assert "FROM kilde kk" in f.SQL_RAEKKER and "FROM synlige v" in f._SQL_KILDE


def test_overskrift_kun_fra_personens_egen_publicerede_narrativ(f):
    s = f._sql_overskrifter("x.pid", "x.source_id")
    for led in ("n.subjekt_type = 'person' AND n.subjekt_id = x.pid", "n.source_id = x.source_id",
                "n.privat IS FALSE", "public.person_daa_narrative_publication_allowed(n.id)",
                "split_part(n.tekst, ' – ', 1)"):
        assert led in s, led
    assert "'tekst'" not in s  # kun overskriften læses, ikke hele narrativen


def test_hash_sql_er_ascii_og_spejlet(f):
    s = f.SQL_KILDE_HASH_FASE2B
    assert s.isascii() and s.rstrip().splitlines()[-1].startswith("SELECT md5(")
    data = {"a": [{"rid": 2, "valgt": 20, "rolle": "ejer", "periode": None},
                  {"rid": 1, "valgt": 10, "rolle": "medejer", "periode": "1667-†"}],
            "b": [{"rid": 9, "valgt": None, "rolle": "ejer", "periode": None}]}
    assert f.fase2b_hash_tekst(data) == "A:1|10|medejer|1667-†#2|20|ejer|<NULL>##B:9|<NULL>|ejer|<NULL>"
    h0 = f.fase2b_hash(data)
    data["a"][0]["valgt"] = 21
    assert f.fase2b_hash(data) != h0
    ud = subprocess.run([sys.executable, "-I", str(HER / "fase2b.py"), "--print-hash-sql"], capture_output=True,
                        text=True)
    assert ud.returncode == 0 and ud.stdout == s


# ===================================================================== plan og ark (opdigtede data)

NARR = {"id": 501, "udgave": "DAA 2018-20", "side": "7", "har_streg": True,
        "overskrift": "Testa til Testrup med Prøvegaard (1701-†)."}


def _data():
    a = [
        {"rid": 1, "estate_id": 11, "estate": "Testrup", "rolle": "ejer", "periode": None, "valgt": 101,
         "narrativer": [NARR]},
        {"rid": 2, "estate_id": 12, "estate": "Prøvegaard", "rolle": "ejer", "periode": "1701", "valgt": 102,
         "narrativer": [NARR]},
        {"rid": 3, "estate_id": 13, "estate": "Andetsted", "rolle": "ejer", "periode": "1705", "valgt": 103,
         "narrativer": [NARR]},
        {"rid": 4, "estate_id": 11, "estate": "Testrup", "rolle": "ejer", "periode": "1650-1660", "valgt": 104,
         "narrativer": [{"id": 502, "udgave": "DAA 2018-20", "side": None, "har_streg": True,
                         "overskrift": "Testo til Testrup (1650-1661)."}]},
        {"rid": 5, "estate_id": 11, "estate": "Testrup", "rolle": "ejer", "periode": "1600-1610", "valgt": 105,
         "narrativer": [{"id": 503, "udgave": "DAA 2018-20", "side": None, "har_streg": True,
                         "overskrift": "Testi til Testrup (1600-1610)."}]},
    ]
    b = [{"rid": 9, "estate_id": 11, "estate": "Testrup", "rolle": "ejer", "periode": None, "valgt": 109,
          "citationer": 1,
          "forgaengere": [_fg(1, "1701-†", [("1750-03-01", "1750-03-01", "1. marts 1750")], navn="Testa Testesen")]}]
    return {"gods_relationer": 7, "synlige": 5, "levende": 2, "levende_med_periode": 1, "udelukket_andet": 0,
            "synlige_uden_entydig_kilde": 0, "synlige_anden_kilde": 0, "a": a, "b": b}


KH = {"estate": "e" * 32, "relation": "r" * 32, "fase2b": "f" * 32}


def _plan(f):
    return f.byg_plan(_data(), "g471f2b_test", KH)


def test_plan_kategorier_og_b(f):
    plan, vis = _plan(f)
    p = plan["poster"]
    assert set(p) == {"R1", "R2", "R3", "R4", "R9"}  # R5 har allerede bogens periode
    assert (p["R1"]["kategori"], p["R1"]["forslag_periode"], p["R1"]["standard"]) == \
        ("forslag", "1701-†", {"periode": "1701-†", "rolle": "uændret"})
    assert p["R2"]["kategori"] == "forslag"                       # afkortning
    assert p["R3"]["kategori"] == "enkle" and p["R3"]["standard"]["periode"] == "uændret"
    assert p["R4"]["kategori"] == "skal" and p["R4"]["standard"] is None
    b = p["R9"]
    assert (b["art"], b["forslag_periode"], b["forvalg"], b["doedsaar"]) == \
        ("B", "2002– (udledt af forgængerens død)".replace("2002", "1750"), False, 1750)
    assert b["forgaenger"]["navn"] == "Testa Testesen" and b["forgaenger"]["doedsdato"] == "1. marts 1750"
    assert plan["optaelling"]["a_allerede_bogens"] == 1 and plan["optaelling"]["b_raekker"] == 1


def test_planen_rummer_ingen_overskriftsprosa(f):
    plan, vis = _plan(f)
    t = f.plan_tekst(plan)
    assert NARR["overskrift"] not in t and "Testo til" not in t
    assert vis["R1"] == NARR["overskrift"]
    assert plan["poster"]["R1"]["overskrift"]["sha256"] == hashlib.sha256(NARR["overskrift"].encode()).hexdigest()
    b = plan["poster"]["R9"]
    assert set(b) >= {"relation", "estate", "valgt"} and "navn" not in b  # kun forgængeren har et navn


def _ark(f):
    plan, vis = _plan(f)
    sha = f.plan_sha(plan)
    return plan, sha, f.render_html(plan, sha, vis)


def _kort(h, pid):
    m = re.search(rf"<section class='kort' id={pid} .*?</section>", h, re.S)
    assert m, pid
    return m.group(0)


def test_ark_er_lokalt_og_interaktivt(f):
    plan, sha, h = _ark(f)
    assert "http" not in h and "<link" not in h and "src=" not in h and "@import" not in h
    assert "localStorage" in h and sha in h
    for x in ("id=gem", "id=kopier", "id=naeste", "value=skal checked", "value=forslag", "value=enkle", "value=alle"):
        assert x in h
    assert "godser471-fase2b:" in h and "471-fase2b-svar.json" in h


def test_ark_kort_forvalg_og_b(f):
    _, _, h = _ark(f)
    assert _kort(h, "R1").count(" checked") == 1 and "data-kat=forslag" in _kort(h, "R1")
    assert " checked" not in _kort(h, "R4") and " checked" not in _kort(h, "R9")
    b = _kort(h, "R9")
    assert "Levende ejer" in b and "Testa Testesen" in b and "1. marts 1750" in b and "1701-†" in b
    assert "value=eget" not in b  # en udledt periode kan kun være forslaget
    assert NARR["overskrift"] in _kort(h, "R1") and "DAA 2018-20, s. 7" in _kort(h, "R1")


def test_ark_i_repo_afvises(f, monkeypatch, tmp_path):
    with pytest.raises(SystemExit):
        f.main(["--db", "x", "--ark", str(REPO / "ark.html"), "--plan", str(tmp_path / "p.json")])


# ===================================================================== --flet

def _svar(plan, sha, svar):
    return {"version": 1, "kilde_hash": plan["kilde_hash"], "plan_forslag_sha256": sha, "svar": svar}


SKAL_SVAR = {"R4": {"periode": "uændret", "rolle": "uændret"},
             "R9": {"periode": "1750– (udledt af forgængerens død)", "rolle": "uændret"}}


def test_gyldigt_svar_giver_ret(f):
    plan, _ = _plan(f)
    sha = f.plan_sha(plan)
    ud = f.flet(plan, sha, _svar(plan, sha, SKAL_SVAR), "s" * 64)
    assert [(r["relation"], r["art"], r["periode"]) for r in ud["ret"]] == \
        [(1, "A", "1701-†"), (2, "A", "1701-†"), (9, "B", "1750– (udledt af forgængerens død)")]
    r9 = ud["ret"][2]
    assert r9["doedsaar"] == 1750 and r9["valgt"] == 109 and r9["periode_foer"] is None and r9["rolle"] == "ejer"


def test_svar_lig_nuvaerende_giver_ingen_ret(f):
    plan, _ = _plan(f)
    sha = f.plan_sha(plan)
    svar = dict(SKAL_SVAR, R4={"periode": "1650-1660", "rolle": "uændret"}, R2={"periode": "1701", "rolle": "ejer"})
    rel = [r["relation"] for r in f.flet(plan, sha, _svar(plan, sha, svar), "s")["ret"]]
    assert 4 not in rel and 2 not in rel


@pytest.mark.parametrize("aendring,brud", [
    (lambda s, p: s.update(kilde_hash={"x": 1}), "kilde_hash"),
    (lambda s, p: s.update(plan_forslag_sha256="0" * 64), "plan_forslag_sha256"),
    (lambda s, p: s["svar"].update(R99={"periode": "uændret", "rolle": "uændret"}), "R99: ukendt post"),
    (lambda s, p: s["svar"].pop("R4"), "R4: mangler svar"),
    (lambda s, p: s["svar"].update(R1={"periode": "1701-†", "rolle": "medejer"}), "ugyldig rolle"),
    (lambda s, p: s["svar"].update(R1={"periode": "engang", "rolle": "uændret"}), "intet årstal"),
    (lambda s, p: s["svar"].update(R1={"periode": "1790–60", "rolle": "uændret"}), "slutter før"),
    (lambda s, p: s["svar"].update(R1={"periode": None, "rolle": "uændret"}), "fjerner ingen perioder"),
    (lambda s, p: s["svar"].update(R1={"periode": "1701-†"}), "{periode, rolle}"),
    (lambda s, p: s["svar"].update(R9={"periode": "1749–", "rolle": "uændret"}), "kun være forslaget"),
    (lambda s, p: s.update(ekstra=1), "præcis nøglerne"),
])
def test_flet_afviser(f, aendring, brud):
    plan, _ = _plan(f)
    sha = f.plan_sha(plan)
    s = _svar(plan, sha, json.loads(json.dumps(SKAL_SVAR)))
    aendring(s, plan)
    with pytest.raises(f.FletFejl) as e:
        f.flet(plan, sha, s, "s")
    assert brud in str(e.value)


def test_cli_flet_og_runbook(f, tmp_path):
    plan, _ = _plan(f)
    fp = tmp_path / "forslag.json"
    fp.write_text(f.plan_tekst(plan), encoding="utf-8")
    sha = hashlib.sha256(fp.read_bytes()).hexdigest()
    sv = tmp_path / "svar.json"
    sv.write_text(json.dumps(_svar(plan, sha, SKAL_SVAR), ensure_ascii=False), encoding="utf-8")
    ud = tmp_path / "plan.json"
    k = subprocess.run([sys.executable, "-I", str(HER / "fase2b.py"), "--plan", str(fp), "--flet", str(sv),
                        "--plan-ud", str(ud)], capture_output=True, text=True)
    assert k.returncode == 0, k.stderr
    sv.write_text(json.dumps(_svar(plan, "0" * 64, SKAL_SVAR)), encoding="utf-8")
    ud2 = tmp_path / "plan2.json"
    k = subprocess.run([sys.executable, "-I", str(HER / "fase2b.py"), "--plan", str(fp), "--flet", str(sv),
                        "--plan-ud", str(ud2)], capture_output=True, text=True)
    assert k.returncode == 1 and not ud2.exists()
    rb = tmp_path / "rb.sql"
    k = subprocess.run([sys.executable, "-I", str(HER / "fase2b.py"), "--runbook", str(ud), "--ud", str(rb)],
                       capture_output=True, text=True)
    assert k.returncode == 0, k.stderr
    assert rb.exists() and (tmp_path / "rb-proeve.sql").exists()


# ===================================================================== runbook

def _endelig(f):
    plan, _ = _plan(f)
    sha = f.plan_sha(plan)
    return f.flet(plan, sha, _svar(plan, sha, SKAL_SVAR), "s" * 64)


def _blokke(sql: str) -> list[str]:
    return re.findall(r"^-- \d+/\d+ .*?^END \$f2b\$;", sql, re.S | re.M)


def test_runbook_er_deterministisk(f):
    p = _endelig(f)
    assert f.runbook(p, "a" * 64, False) == f.runbook(json.loads(json.dumps(p)), "a" * 64, False)
    assert f.runbook(p, "a" * 64, True) == f.runbook(p, "a" * 64, True)
    assert f.runbook(p, "a" * 64, False) != f.runbook(p, "b" * 64, False)


def test_runbook_tjekker_forudsaetning_for_hver_raekke(f):
    p = _endelig(f)
    sql = f.runbook(p, "a" * 64, False)
    blokke = _blokke(sql)
    assert len(blokke) == len(p["ret"]) == 3
    for r, blok in zip(p["ret"], blokke):
        rel = r["relation"]
        assert f"WHERE r.id = {rel} AND r.rolle = 'ejer'" in blok
        assert f"r.periode_raw IS NOT DISTINCT FROM {f._lit(r['periode_foer'])}" in blok
        assert f"k.valgt_assertion_id = {r['valgt']};" in blok
        assert blok.index("IF NOT FOUND THEN") < blok.index("SET LOCAL ROLE authenticated;") \
            < blok.index(f"public.red_ret_ejerforhold({rel}, 'ejer', {f._lit(r['periode'])})") \
            < blok.index("RESET ROLE;") < blok.index("INSERT INTO pg_temp.fase2b_saet") \
            < blok.index("PERFORM set_config('app.change_set_id', '', true);")


def test_runbook_rydder_citationen_kun_for_b(f):
    p = _endelig(f)
    blokke = _blokke(f.runbook(p, "a" * 64, False))
    for r, blok in zip(p["ret"], blokke):
        if r["art"] == "B":
            assert "UPDATE public.citation SET source_id = NULL, side = NULL, kvalitet = NULL" in blok
            assert "citat_tekst = 'Udledt af redaktionen: forgængerens død (†1750)'" in blok
            assert "WHERE assertion_id = v_ny;" in blok and "IF v_n <> 1 THEN" in blok
            # i samme ændringssæt: efter RPC'en og FØR app.change_set_id nulstilles
            assert blok.index("red_ret_ejerforhold") < blok.index("UPDATE public.citation") \
                < blok.index("PERFORM set_config('app.change_set_id', '', true);")
        else:
            assert "UPDATE public.citation" not in blok


def test_runbook_form(f):
    p = _endelig(f)
    sql, proeve = f.runbook(p, "a" * 64, False), f.runbook(p, "a" * 64, True)
    assert not any(l.lstrip().startswith("\\") for l in sql.splitlines())  # ingen psql-metakommandoer
    assert sql.count("BEGIN;") == 1 and sql.rstrip().endswith("COMMIT;") and "ROLLBACK" not in sql
    assert proeve.rstrip().endswith("ROLLBACK;") and "FASE2B_PROEVE" in proeve and "COMMIT;" not in proeve
    assert "WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1" in sql
    assert "public.current_rolle() IS DISTINCT FROM 'redaktion'" in sql
    assert "SELECT nr, relation, art, change_set FROM pg_temp.fase2b_saet ORDER BY nr;" in sql
    assert "FASE2B_KONTROL" in sql
    assert re.search(r"[0-9a-f]{8}-[0-9a-f]{4}-", sql) is None  # ingen uuid i teksten


def test_runbook_afviser_forkert_plan(f):
    p = _endelig(f)
    p["ret"][2]["periode"] = "1750–"  # B uden den udledte tekst
    with pytest.raises(SystemExit):
        f.runbook(p, "a" * 64, False)
    p = _endelig(f)
    p["ret"][0]["valgt"] = "101; DROP TABLE x"
    with pytest.raises(ValueError):
        f.runbook(p, "a" * 64, False)


def test_literal_escaper_apostrof(f):
    assert f._lit("O'Neill") == "'O''Neill'" and f._lit(None) == "NULL"


@pytest.mark.skipif(not __import__("shutil").which("node"), reason="node findes ikke på maskinen")
def test_arkets_js_kan_parses_af_node(f, tmp_path):
    js = tmp_path / "ark.js"
    js.write_text(f.JS, encoding="utf-8")
    k = subprocess.run(["node", "--check", str(js)], capture_output=True, text=True)
    assert k.returncode == 0, k.stderr

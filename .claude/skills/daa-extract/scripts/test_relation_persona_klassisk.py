"""Tests for relation_persona_klassisk.py — kun opdigtede navne (repoet er offentligt)."""
from __future__ import annotations

import pytest

import relation_persona_extract_v3 as v3
import relation_persona_klassisk as k
from test_relation_persona_extract_v3 import partner, row


def navn(raw):
    s = k.navn(raw)
    return raw[s[0]:s[1]] if s else None


@pytest.mark.parametrize("raw, forventet", [
    ("Gift 1° 4 Maj 1860 m. Anna Beate Prøve, f. 1840", "Anna Beate Prøve"),
    ("2° 5 Juni 1870 m. Karen Prøve, f. 1845", "Karen Prøve"),
    ("1602 g. m. Karen Prøve", "Karen Prøve"),
    ("g. sst. 3 Marts 1701 m. Else Fiktiv", "Else Fiktiv"),
    ("Gift 4 Maj 1860 med Anna Beate Prøve, f. 1840", "Anna Beate Prøve"),
    ("Gift 4 Maj 1860 i Prøveby Kirke m. Anna Prøve", "Anna Prøve"),
    ("Gift 4 Maj 1860 i Kbh. (B) m. Anna Prøve", "Anna Prøve"),                 # kirken i parentes
    ("Gift 4 Maj 1860 i Kbh. (B) m. Anna Prøve (g. 2° 1870 m. Ib Digt)", "Anna Prøve"),
    ("2° 1610 Else Fiktiv", "Else Fiktiv"),
    ("g.m. Else Fiktiv", "Else Fiktiv"),
    ("Else Fiktiv", "Else Fiktiv"),
    ("Else M. Fiktiv", "Else M. Fiktiv"),
    ("Else Fiktiv?", "Else Fiktiv"),
    ("Else", "Else"),
    ("Gift 1860 m. Kammerherre Ole Prøve til Prøvegaard", "Ole Prøve"), ("Gift 1860 m. Comtesse Else Prøve", "Else Prøve"),
    ("Gift 1860 m. Oberstløjtnant Ole von Prøve † 1880", "Ole von Prøve"),
    ("1602 g. m. Else Fiktiv (F.: Per Fiktiv og Ane Digt), f. 1580", "Else Fiktiv"),
    ("Gift 1860 m. Else Fiktiv. — Børn", "Else Fiktiv")])
def test_navn(raw, forventet):
    assert navn(raw) == forventet


@pytest.mark.parametrize("maaned", ["Jan.", "Januar", "Febr.", "Februar", "Marts", "April", "Maj", "Juni", "Juli", "Aug.", "August", "Sept.",
                                    "September", "Septbr.", "Okt.", "Oktbr.", "Oktober", "Octbr.", "Nov.", "Novbr.", "November", "Dec.",
                                    "Decbr.", "December"])
def test_maanedsnavn_er_aldrig_et_navn(maaned):
    assert navn(f"Gift 1° 4 {maaned} 1860 m. Else Fiktiv") == "Else Fiktiv"
    assert navn(f"2° 4 {maaned} 1860 Else Fiktiv") == "Else Fiktiv"
    assert navn(f"Gift 4 {maaned} 1860") is None


@pytest.mark.parametrize("raw", ["g. m. Datter af Kancelliraad Prøve", "g. m. Enken Anna Prøve", "g. m. Enke efter Ole Prøve",
                                 "g. m. Overlærer Ole Prøve", "g. m. Bankbestyrer Ole Prøve"])
def test_en_beskrivelse_er_ikke_et_navn(raw):
    assert navn(raw) is None


@pytest.mark.parametrize("raw", [
    "Gift 1860 m. Prøvemester Ole Prøve",                # ligner en titel, men står ikke på listen
    "Gift 1860 m. Ejer af Prøvegaard Ole Prøve",
    "Gift 1860 m. Else kaldet Fiktiv",                   # navnet kan fortsætte
    "Gift 1860 m. Carl Fr. Prøve",
    "Anna Prøve Datter af Per Prøve", "Hans Søsterdatter Else Fiktiv", "Brodersøn Ole Prøve",
    "Gift 4 Maj 1860.", "Gift 1860 m.", "Gift 1860 i Prøveby", "Gift 1860 Karen Prøve m. noget", "m. N. N.", "", "?", "Gift 1860 m. en Datter"])
def test_tvivl_parkeres(raw):
    assert navn(raw) is None


@pytest.mark.parametrize("raw, forventet", [
    ("Ole von der Prøve", "Ole von der Prøve"), ("g. m. Else von den Prøve, f. 1580", "Else von den Prøve"),
    ("Ole Prøve genannt von der Digt", "Ole Prøve genannt von der Digt"),
    ("Else Prøve von der Mark til Prøvegaard", "Else Prøve von der Mark"),
    ("Else v. Prøve, f. 1870", "Else v. Prøve"), ("Else v. d. Prøve", "Else v. d. Prøve"), ("August Prøve", "August Prøve"), ("August von Prøve", "August von Prøve"), ("Maj Fiktiv", "Maj Fiktiv"),
    ("Else M. v. Prøve", "Else M. v. Prøve"), ("Else M. von der Prøve", "Else M. von der Prøve"),
    ("Else Prøve (Prøven)", "Else Prøve"), ("Else Prøve (?)", "Else Prøve")])
def test_hele_navnet_eller_intet(raw, forventet):
    assert navn(raw) == forventet


@pytest.mark.parametrize("raw", ["Ole (Olle) Prøve", "Ole (Olle) von der Prøve", "Ole (Olle) Greve Prøve", "Else Fik tiv", "Else Cathr. v. Prøve", "Else Marg. v. d. Prøve", "Carl Fr. von Prøve", "Else Marg. Prøve", "Else [Prøve]", "Else »Pip« Prøve", "Else — Prøve",
                                 "Else d'Prøve", "Skuespillerinde Else Prøve", "Hustru Else Prøve", "Kusinen Else Prøve"])
def test_et_navn_der_fortsaetter_parkeres(raw):
    """Et navn, der er klippet over, ligner et rigtigt; en parkeret vielse gør ikke."""
    assert navn(raw) is None


def test_et_patronym_er_et_navn():
    assert navn("g. m. Karen Jensdatter") == "Karen Jensdatter"


def test_titellisten_dækker_v3():
    assert {t for t in v3.TITLE_WORDS if t not in ("hertug", "hertuginde", "prins", "prinsesse")} <= k.TITLER


def test_bogens_nummer():
    assert [k.bogens_nummer(r) for r in ("2° 1610 m. Else", "Gift 1° 1602 m. Else", "1602 g. m. Else", "Gift 1602 m. Else (g. 2° 1610)", "Else",
                                         None)] == [2, 1, None, None, None, None]


TEKST = "Gift 1° 4 Maj 1860 m. Anna Beate Prøve, f. 1840 † 1870;"


def test_forslag_har_vielsens_spaend_og_navnets_plads():
    for raw in ("Gift 1° 4 Maj 1860 m. Anna Beate Prøve", "Anna Beate Prøve"):
        p = k.propose(row(TEKST, raw), 1906)
        assert (p["tok"], p["name_basis"], TEKST[p["name_from"]:p["name_to"]], TEKST[p["span_from"]:p["span_to"]]) == ("D", "rule", "Anna Beate Prøve", raw)


def test_dagens_regel_laeser_maaneden_som_navn():
    """Grunden til, at modulet findes (mangel 16).  Bliver v3 en dag rettet, kan modulet forenkles."""
    p = v3.propose(row(TEKST, "Gift 1° 4 Maj 1860 m. Anna Beate Prøve"), 1906)
    assert TEKST[p["name_from"]:p["name_to"]] == "Maj"


@pytest.mark.parametrize("hele, tok", [("Else v. Prøve", "D"), ("Else v. d. Prøve", "D"), ("Else von Prøve", "D"), ("Else Baronesse Prøve", "D"),
                                      ("Else Baronesse v. Prøve", "D"), ("Else Comtesse Prøve", "D"), ("Else Friin v. d. Prøve", "D"),
                                      ("Else Baronesse Comtesse Prøve", "U"), ("Else Prinsesse af Prøve", "U"), ("Else Prinsesse von Prøve", "U"),
                                      ("Hans Greve Kammerherre Prøve", "U"), ("Hans Kammerherre Prøve", "U")])
def test_en_forkortet_partikel_er_ingen_titel(hele, tok):
    """Én titel midt i navnet tages ud, når navnet skrives; mentionen er stadig bogens tekst.  Kan titlen ikke tages ud, spærrer den."""
    t = f"Gift 4 Maj 1860 m. {hele}, f. 1840 † 1870;"
    p = k.propose(row(t, hele), 1906)
    assert (p["tok"], t[p["name_from"]:p["name_to"]]) == (tok, hele)
    assert p["reason"] == ("titel_i_navn" if tok == "U" else "aldersregel")
    assert k.propose(row(t, hele), 1850)["tok"] == ("U" if tok == "U" else "N")


def test_v3s_regler_gaelder_stadig():
    raw = "Gift 1° 4 Maj 1860 m. Anna Beate Prøve"
    assert k.propose(row(TEKST, raw, [partner(7, "Anna Prøve")]), 1906)["partner_person_id"] == 7
    assert k.propose(row(TEKST, raw, principal=None), 1906)["reason"] == "ingen_hovedperson"
    assert k.propose(row(TEKST, raw, ordinal=2), 1906)["reason"] == "nummer_modsiger_bog"
    assert k.propose(row(TEKST, raw), 1850)["tok"] == "N"
    assert k.propose(row(TEKST, "Gift 1861 m. En Anden"), 1906)["reason"] == "intet_vindue"
    assert k.propose(row(TEKST + " Anna Beate Prøve", "Anna Beate Prøve"), 1906)["reason"] == "tvetydigt_vindue"


def test_raa_tekst_med_linjeskift_giver_originalens_spaend():
    t = "Gift 4 Maj 1860 m. Anna Be-\nate Prøve, f. 1840."
    p = k.propose(row(t, "Gift 4 Maj 1860 m. Anna Beate Prøve"), 1906)
    assert t[p["name_from"]:p["name_to"]] == "Anna Be-\nate Prøve"


def test_rettet_navn():
    raw = "Gift 1860 m. Prøvemester Ole Prøve"
    p = k.propose(row(TEKST, "Gift 1° 4 Maj 1860 m. Anna Beate Prøve"), 1906, "Anna Beate")
    assert p["name_basis"] == "sheet" and TEKST[p["name_from"]:p["name_to"]] == "Anna Beate"
    with pytest.raises(v3.NameOverrideError):
        k.propose(row(raw, raw), 1906, "Ole Prøve")


def test_foedselsaaret_laeses_efter_navnet_ogsaa_uden_for_modellens_citat():
    """Modellen gengiver kun navnet, så året ligger altid uden for spændet.  Reglens egne tilfælde står i klassiske-regler.json."""
    for raw in ("Anna Beate Prøve", "Gift 1° 4 Maj 1860 m. Anna Beate Prøve"):
        assert k.propose(row(TEKST, raw), 1906)["birth_raw"] == "1840"
        assert "birth_raw" not in v3.propose(row(TEKST, raw), 1906)
    uden = "Gift 1° 4 Maj 1860 m. Anna Beate Prøve, Datter af Per Prøve, f. 1799;"
    assert "birth_raw" not in k.propose(row(uden, "Anna Beate Prøve"), 1906)


def test_en_aegtefaelles_eget_andet_aegteskab_parkeres():
    """»Cia Ceta« er gift med Bo Beta, ikke med hovedpersonen; hovedpersonens død siger intet om hans."""
    tekst = "Gift 1900 m. Else Beta (g. 2° 1925 m. Carl Ceta) † 1904."
    assert k.propose(row(tekst, "Carl Ceta", ordinal=2), 1960)["reason"] == "navn_i_parentes"
    assert k.propose(row(tekst, "Else Beta"), 1960)["tok"] == "D"

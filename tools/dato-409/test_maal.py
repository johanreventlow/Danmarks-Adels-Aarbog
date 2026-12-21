"""Tests for maal.py (opdigtede datoer; ingen database)."""
import importlib.util
from pathlib import Path

spec = importlib.util.spec_from_file_location("maal", Path(__file__).resolve().parent / "maal.py")
maal = importlib.util.module_from_spec(spec)
spec.loader.exec_module(maal)

TOM = {"date_min": None, "date_max": None, "date_qualifier": None, "date_certainty": None}


def gemt(mn=None, mx=None, q=None, c=None):
    return {"date_min": mn, "date_max": mx, "date_qualifier": q, "date_certainty": c}


def ny(mn=None, mx=None, q=None, c=None, cal=None):
    return {"date_min": mn, "date_max": mx, "qualifier": q, "certainty": c, "calendar": cal}


def test_nye_graenser():
    assert maal.klassificer(TOM, ny("1801-03-05", "1801-03-05")) == "nye_graenser"


def test_uaendret():
    assert maal.klassificer(gemt("1801-03-05", "1801-03-05"), ny("1801-03-05", "1801-03-05")) == "uaendret"


def test_forfinelse_aar_til_dag():
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"), ny("1801-03-05", "1801-03-05")) == "forfinelse"


def test_kun_kvalifikator():
    g = gemt("1801-01-01", "1801-12-31")
    assert maal.klassificer(g, ny("1801-01-01", "1801-12-31", "about")) == "kun_kvalifikator"
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31", "about"),
                            ny("1801-01-01", "1801-12-31", "about")) == "uaendret"


def test_lige_graenser_men_anden_gammel_kvalifikator_er_modstrid():
    g = gemt("1801-01-01", "1801-12-31", "about")
    assert maal.klassificer(g, ny("1801-01-01", "1801-12-31", "before")) == "modstrid"
    assert maal.klassificer(g, ny("1801-01-01", "1801-12-31")) == "modstrid"
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"),
                            ny("1801-01-01", "1801-12-31", "about")) == "kun_kvalifikator"


def test_modstrid():
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"), ny("1802-03-05", "1802-03-05")) == "modstrid"
    assert maal.klassificer(gemt("1801-03-05", "1801-03-05"), ny("1801-01-01", "1801-12-31")) == "modstrid"


def test_aaben_ende():
    assert maal.klassificer(gemt(None, "1801-12-31"), ny("1801-01-01", "1801-12-31")) == "forfinelse"
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"), ny(None, "1801-12-31", "before")) == "modstrid"


def test_ikke_laest():
    assert maal.klassificer(gemt("1801-01-01", "1801-12-31"), ny()) == "ikke_laest"
    assert maal.klassificer(TOM, ny()) == "ikke_laest"


def g(raw, klasse="nye_graenser", n=None):
    return maal.usikker_grund(raw, klasse, n or ny("1801-03-05", "1801-03-05"))


def test_sikre_former():
    assert g("5 Mar. 1801") == []
    assert g("1801") == []
    assert g("før 1801") == []


def test_usikre_former():
    assert "dagsinterval" in g("5-6 Mar. 1801")
    assert "forkortet_aarsspand" in g("1801-02")
    assert "forkortet_aarsspand" in g("1801—02")
    assert "alternativ_laesning" in g("5 Mar. el. 6 Mar. 1801")
    assert "alternativ_laesning" in g("1801 eller 1802")
    assert "alternativ_laesning" in g("1801/02")
    assert "alternativ_laesning" in g("5 Mar. 1801?")
    assert "kirkedag" in g("Mikkelsdag 1801")
    assert "kirkedag" in g("5 Mar. 1801", n=ny("1801-03-05", "1801-03-05", cal="gregoriansk"))
    assert "modstrid" in g("5 Mar. 1801", klasse="modstrid")
    assert "ikke_laest_med_cifre" in g("s.å. 12", klasse="ikke_laest", n=ny())
    assert g("s.å.", klasse="ikke_laest", n=ny()) == []


def test_helaarsspand_er_ikke_forkortet():
    assert "forkortet_aarsspand" not in g("1801-1803")


def test_parentes_og_og():
    assert "parentes" in g("6 (5) Mar. 1801")
    assert "to_aarstal_og" in g("1801 og 1802")
    assert "to_aarstal_og" in g("1801 kar-\nog 1802")
    assert g("5 Mar. 1801") == []


def test_parentes_praeciserende_er_maskinel():
    assert g("1743 (5. Jan.)") == []
    assert g("1749 (4 Marts)-1752 (26 Jan.)") == []


def test_parentes_anden_laesning_er_usikker():
    for raw in ("6 (5) Jan. 1885", "1 Apr. (Nov.) 1603", "4 April (e. a. 27) 1600", "6 (5 Jan.) 1885"):
        assert "parentes" in g(raw), raw


def test_parentes_anden_haendelse_er_usikker():
    assert "parentes" in g("1652 (ægtepagt dat. Kiel 4 Okt. s.A.)")


def test_ugyldig_dato_er_usikker():
    assert "ugyldig_dato" in g("31 Feb. 1700", n=ny("1700-02-31", "1700-02-31"))
    assert "ugyldig_dato" not in g("5 Mar. 1801")


def test_familieport_kraever_family_offentlig():
    assert "family_offentlig(" in maal.FAMILIE_OK


def test_plan_sortering_og_hash_konstant():
    assert "ORDER BY a.id" in maal.KILDE_HASH_SQL and "to_char(" in maal.KILDE_HASH_SQL
    assert maal.KILDE_HASH_SQL.isascii()

    def p(i, raw):
        return {"id": i, "foer": {"date_raw": raw, "date_min": None, "date_max": "1801-12-31",
                                  "date_qualifier": None, "date_certainty": None}}
    t = maal.hash_tekst([p(9, "b"), p(2, "a")])
    assert t == "2|a|~NULL~|1801-12-31|~NULL~|~NULL~#9|b|~NULL~|1801-12-31|~NULL~|~NULL~"


def test_byg_plan_sorterer_og_filtrerer(monkeypatch):
    def rk(i, subj, sid, ft, raw):
        return {"id": i, "subjekt": subj, "subjekt_id": sid, "fact_id": i + 1000, "faktatype": ft, "vaerdi_tekst": "x",
                "valgt": None, "kilder": [3], "raw": raw, "date_min": None, "date_max": None, "date_qualifier": None,
                "date_certainty": None}
    raekker = [rk(30, "person", 7, "fødsel", "5 Mar. 1801"), rk(10, "family", 4, "vielse", "1801"),
               rk(20, "person", 2, "floruit", "1801"), rk(5, "person", 7, "død", "1802")]
    ny = {"date_min": "1801-03-05", "date_max": "1801-03-05", "qualifier": None, "certainty": None, "calendar": None}
    monkeypatch.setattr(maal, "_klassificer_omfang", lambda db: (
        raekker, {r["id"]: "nye_graenser" for r in raekker}, {r["id"]: ny for r in raekker}, set(), {}))
    svar = iter(['{"personer_fejl":0,"familier_fejl":0,"partnere_fejl":0,"familier_ikke_offentlige":0}'])
    forventet = [{"id": i, "foer": {"date_raw": r, "date_min": None, "date_max": None, "date_qualifier": None,
                                    "date_certainty": None}} for i, r in ((5, "1802"), (10, "1801"), (30, "5 Mar. 1801"))]

    def falsk_psql(db, sql, **kw):
        for x in svar:
            return x
        return maal.hashlib.md5(maal.hash_tekst(forventet).encode()).hexdigest()
    monkeypatch.setattr(maal, "_psql", falsk_psql)
    plan = maal.byg_plan("x")
    assert plan["antal"] == 3  # floruit er uden for allow-listen
    assert [(e["type"], e["id"]) for e in plan["emner"]] == [("family", 4), ("person", 7)]
    assert [q["id"] for q in plan["emner"][1]["paastande"]] == [5, 30]


# ---------------------------------------------------------------- runbook (opdigtet plan; ingen database)

import json
import re


def _plan():
    def p(i, fact, ft, raw, mn, mx, q, ny_mn, ny_mx, ny_q, valgt=None, vt=None):
        return {"id": i, "fact_id": fact, "faktatype": ft, "vaerdi_tekst": vt, "valgt_assertion_id": valgt or i,
                "citation_sources": [3],
                "foer": {"date_raw": raw, "date_min": mn, "date_max": mx, "date_qualifier": q, "date_certainty": None},
                "ny": {"date_min": ny_mn, "date_max": ny_mx, "date_qualifier": ny_q, "date_certainty": None}}
    return {"plan_version": 1, "kilde_db": "t", "kilde_hash": "h", "antal": 4, "emner": [
        {"type": "family", "id": 7, "paastande": [p(101, 11, "vielse", "5 Jan. 1701", "1701-01-01", "1701-12-31", None,
                                                   "1701-01-05", "1701-01-05", None)]},
        {"type": "person", "id": 9, "paastande": [
            p(201, 21, "fødsel", "o. 1650 (d'Arc)", None, None, None, "1650-01-01", "1650-12-31", "about"),
            p(202, 22, "død", "før 1700", None, None, None, None, "1700-12-31", "before", vt="Tekst 'x'"),
            p(203, 23, "titel", "1 Marts 1700", "1700-01-01", "1700-12-31", None, "1700-03-01", "1700-03-01", None)]}]}


def test_runbook_en_do_pr_emne_og_forudsaetning_foer_skrivning():
    sql = maal.runbook(_plan(), "sha", False)
    blokke = re.findall(r"^DO \$d409\$\nDECLARE.*?^END \$d409\$;", sql, re.S | re.M)
    blokke = [b for b in blokke if "begin_change_set" in b]
    assert len(blokke) == 2
    for b, n in zip(blokke, (1, 3)):
        assert b.count("red_ret_datolaesning(") == n
        assert b.count("SET LOCAL ROLE authenticated;") == n and b.count("RESET ROLE;") == n
        # forudsætningen før første skrivning; begin_change_set uden for rollen (rollen har ikke EXECUTE på den)
        assert b.index("DATO409_FORUDSAETNING") < b.index("begin_change_set") < b.index("SET LOCAL ROLE authenticated")
        for kol in ("vaerdi_tekst", "valgt", "date_raw", "date_min", "date_certainty", "c.source_id"):
            assert kol in b.split("DATO409_FORUDSAETNING")[0]
        assert "set_config('app.change_set_id', '', true)" in b
        assert "begin_change_set('red_ret_datolaesning', 'datolaesning-v1: " in b
    assert "d''Arc" in sql and "Tekst ''x''" in sql and "d'Arc" not in sql
    assert "\\" not in sql


def test_runbook_slutkontrol_og_afslutning():
    plan = _plan()
    rigtig, proeve = maal.runbook(plan, "sha", False), maal.runbook(plan, "sha", True)
    assert rigtig.rstrip().endswith("COMMIT;") and "ROLLBACK" not in rigtig and "DATO409_PROEVE" not in rigtig
    assert proeve.rstrip().endswith("ROLLBACK;") and "RAISE EXCEPTION 'DATO409_PROEVE" in proeve and "COMMIT;" not in proeve
    for sql in (rigtig, proeve):
        kontrol = sql.split("-- Slutkontrol")[1]
        assert "DATO409_KONTROL" in kontrol and "datolaesning-v1" in kontrol and "bindinger_gyldige" in kontrol
        assert "ny_min" in kontrol and sql.count("BEGIN;") == 1
        assert "lock_timeout = '10s'" in sql and "statement_timeout = '110s'" in sql
        assert "LOCK TABLE public.assertion, public.conclusion, public.citation IN SHARE ROW EXCLUSIVE MODE" in sql
        assert "120 s" in sql and "R37B-6" in sql
        assert "DATO409_PORT" in kontrol and "levende IS NOT FALSE OR p.privat IS NOT FALSE" in kontrol
        assert "person_gruppe_skjult" in kontrol and "NOT public.family_offentlig" in kontrol
        assert "facit" not in sql and "fortryd-proeve" in sql and "i ~/.private som bevis" in sql


def test_runbook_er_deterministisk_og_plan_json_giver_ren_sql():
    plan = json.loads((maal.HER / "plan.json").read_text())
    a, b = maal.runbook(plan, "s", False), maal.runbook(plan, "s", False)
    assert a == b
    assert a.count("\nDO $d409$") == len(plan["emner"]) + 2  # emner + aktørtjek + slutkontrol
    assert "\\" not in a and "\\" not in maal.runbook(plan, "s", True)
    assert a.count("red_ret_datolaesning(") == plan["antal"]


def test_runbook_afviser_usikker_plan():
    plan = _plan()
    plan["emner"][1]["paastande"][0]["foer"]["date_raw"] = "a\\b"
    try:
        maal.runbook(plan, "s", False)
    except SystemExit:
        return
    raise AssertionError("burde stoppe")

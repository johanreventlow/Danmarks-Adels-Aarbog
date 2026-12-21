"""Tests for forslagsarket til godsernes sammenlægning (#471, fase 1).

Kører uden database: alle data er små fixtures. Kør med
`/usr/bin/python3 -m pytest tools/godser-471/test_forslag.py`.
"""
from __future__ import annotations

import importlib.util
import re
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("forslag", HER / "forslag.py")
forslag = importlib.util.module_from_spec(_spec)
sys.modules["forslag"] = forslag
_spec.loader.exec_module(forslag)

REPO = HER.parents[1]


def data(rows, snapshots=(), media=(), samme_ejer=(), udgave=None):
    """rows: (id, navn[, antal ejerforhold[, periode]]). Ejerforholdenes relations-id = id*100 + n."""
    estates, ejer = [], []
    for r in rows:
        eid, navn = r[0], r[1]
        n = r[2] if len(r) > 2 else 1
        periode = r[3] if len(r) > 3 else None
        estates.append({"id": eid, "navn": navn, "slags": None, "sted_id": None, "sted": None})
        for i in range(n):
            u = (udgave or {}).get(eid, "DAA 2018-20")
            ejer.append({"rid": eid * 100 + i, "estate": eid, "periode": periode,
                         "kilder": [{"source_id": 1 if u == "DAA 2018-20" else 3, "udgave": u}],
                         "kopierbar": True})
    return {"estates": estates, "ejer": ejer, "media": list(media), "snapshots": list(snapshots),
            "gods_relationer": [], "andre_koblinger": [], "samme_ejer": list(samme_ejer), "levende_estates": [],
            "kilder": {"DAA 2018-20": 1, "DAA 1939": 3}}


def gruppe_med(f, eid):
    for g in f.grupper:
        if eid in g.medlemmer:
            return g
    raise AssertionError(f"ingen gruppe med {eid}")


# ---------- navnenøglen ----------

def test_noegle_ignorerer_parentes_til_og_store_bogstaver():
    keys = {forslag.parse_navn(n).noegle for n in ["Wittenberg", "Wittenberg (1779)", "Wittenberg (til)"]}
    assert keys == {"gård:wittenberg"}


def test_noegle_for_majorat_uden_formord():
    a = forslag.parse_navn("Grevskabet Christianssæde (1775)")
    b = forslag.parse_navn("grevskabet Christianssæde")
    assert a.noegle == b.noegle == "grevskab:christianssæde"
    assert a.art == "grevskab"


def test_noegle_uden_bindestreg_og_haarde_bindestreger():
    assert forslag.parse_navn("Baroniet Brahe-Trolleborg (1722)").noegle == \
        forslag.parse_navn("baroniet Brahetrolleborg").noegle
    assert forslag.parse_navn("Ober-Ellguth").noegle == forslag.parse_navn("Ober‑Ellguth").noegle


def test_til_foran_og_flertal_af_formord():
    p = forslag.parse_navn("til Grevskaberne Reventlow og Christianssæde")
    assert p.art == "grevskab" and p.liste == "flertal"
    assert p.noegle == "grevskab:reventlow"
    assert p.dele == ["Christianssæde"]


def test_ingen_automatisk_aa_til_aa():
    p = forslag.parse_navn("Gaarz")
    assert p.hoved == "Gaarz" and p.noegle == "gård:gaarz"


def test_med_liste_giver_gaard_og_dele():
    p = forslag.parse_navn("Christianssæde med Pederstrup, Aalstrup og Frihedsminde")
    assert p.liste == "med" and p.hoved == "Christianssæde"
    assert p.dele == ["Pederstrup", "Aalstrup", "Frihedsminde"]
    assert p.noegle == "gård:christianssæde"


def test_landsbyer_er_ikke_gaarde():
    p = forslag.parse_navn("Rixdorf med landsbyerne Sellin")
    assert p.hoved == "Rixdorf" and p.landsbyer and p.dele == []


def test_sammen_med_er_ikke_en_liste():
    p = forslag.parse_navn("Bjørnholm (Sønder Dyrs H.), sammen med broderen Ove")
    assert p.sammen_med and p.liste is None and p.dele == []


def test_og_liste_er_egen_gruppe_med_dele():
    p = forslag.parse_navn("Aakær og Dybvad (1802 Medejer, 1816-1836 Eneejer)")
    assert p.liste == "og" and p.dele == ["Aakær", "Dybvad"]
    assert p.noegle != forslag.parse_navn("Aakær").noegle


def test_ikke_gaard_ord_flages():
    assert forslag.parse_navn("Silkeborg Len").ikke_gaard
    assert forslag.parse_navn("det Reventlowske palæ").ikke_gaard
    assert forslag.parse_navn("Lollands Sønder Herred (1752)").ikke_gaard
    assert not forslag.parse_navn("Skivehus").ikke_gaard
    assert not forslag.parse_navn("Bibow (pantegods)").ikke_gaard


def test_navneskift_i_parentes():
    assert forslag.parse_navn("grevskabet Christiansborg (fra 1741 Christianssæde)").navneskift == "Christianssæde"
    assert forslag.parse_navn("Gjællebrede (senere Ditlevslyst)").navneskift == "Ditlevslyst"


# ---------- gruppering og forslag ----------

def test_wittenberg_en_gruppe_gaard():
    f = forslag.byg_forslag(data([(5, "Wittenberg", 3), (405, "Wittenberg (1779)"), (417, "Wittenberg (til)")]))
    g = gruppe_med(f, 5)
    assert sorted(g.medlemmer) == [5, 405, 417]
    assert g.art == "gård" and g.forvalg == "A"
    ops = g.alternativer["A"].ops
    assert ops["saet"] == [{"estate": 5, "navn": "Wittenberg", "slags": "gård", "gruppe": g.nr}]
    assert sorted(o["fra"] for o in ops["sammenlaeg"]) == [405, 417]
    assert all(o["til"] == 5 for o in ops["sammenlaeg"])


def test_christianssaede_majorat_en_gruppe_med_stort_formord():
    f = forslag.byg_forslag(data([(372, "Grevskabet Christianssæde (1775)"), (170, "grevskabet Christianssæde", 6)]))
    g = gruppe_med(f, 170)
    assert sorted(g.medlemmer) == [170, 372] and g.art == "grevskab"
    ops = g.alternativer[g.forvalg].ops
    assert ops["saet"][0]["estate"] == 170
    assert ops["saet"][0]["navn"] == "Grevskabet Christianssæde"
    assert ops["sammenlaeg"] == [{"fra": 372, "til": 170, "gruppe": g.nr}]


def test_med_liste_gaard_og_kopi_til_tre_gaarde():
    f = forslag.byg_forslag(data([(171, "Christianssæde med Pederstrup, Aalstrup og Frihedsminde"),
                                  (367, "Pederstrup med Skjelstofte (1725)")]))
    g = gruppe_med(f, 171)
    assert g.art == "gård" and g.navn == "Christianssæde" and g.forvalg == "A"
    ops = g.alternativer["A"].ops
    assert ops["saet"][0] == {"estate": 171, "navn": "Christianssæde", "slags": "gård", "gruppe": g.nr}
    til = [k["til"] for k in ops["kopier"]]
    assert til == [367, f"ny:G{g.nr}:Aalstrup", f"ny:G{g.nr}:Frihedsminde"]
    assert {k["citat"] for k in ops["kopier"]} == {"Christianssæde med Pederstrup, Aalstrup og Frihedsminde"}
    assert {k["relation"] for k in ops["kopier"]} == {17100}
    assert [o["noegle"] for o in ops["opret"]] == [f"ny:G{g.nr}:Aalstrup", f"ny:G{g.nr}:Frihedsminde"]
    assert all(o["slags"] == "gård" for o in ops["opret"])


def test_landsbyer_flages_og_giver_ingen_kopi():
    f = forslag.byg_forslag(data([(34, "Rixdorf", 6), (290, "Rixdorf med landsbyerne Sellin"), (52, "Sellin", 2)]))
    g = gruppe_med(f, 290)
    assert 34 in g.medlemmer
    assert any("landsby" in t.lower() for t in g.info + g.tvivl)
    for alt in g.alternativer.values():
        assert alt.ops["kopier"] == []


def test_gaarz_forbliver_gaarz():
    f = forslag.byg_forslag(data([(27, "Gaarz", 2)]))
    g = gruppe_med(f, 27)
    assert g.navn == "Gaarz"
    assert g.alternativer[g.forvalg].ops["saet"][0]["navn"] == "Gaarz"


def test_snapshot_raekke_overlever():
    # 261 har et slettet ejerforhold i change_event; 172 har det nyeste navn og billedet.
    d = data([(261, "Baroniet Brahe-Trolleborg", 6), (172, "baroniet Brahetrolleborg", 8)],
             snapshots=[261], udgave={261: "DAA 1939"})
    f = forslag.byg_forslag(d)
    g = gruppe_med(f, 172)
    ops = g.alternativer[g.forvalg].ops
    assert ops["sammenlaeg"] == [{"fra": 172, "til": 261, "gruppe": g.nr}]
    assert ops["saet"][0] == {"estate": 261, "navn": "Baroniet Brahetrolleborg", "slags": "baroni", "gruppe": g.nr}


def test_to_snapshot_raekker_giver_ingen_forvalg():
    f = forslag.byg_forslag(data([(1, "Lammershagen", 3), (298, "Lammershagen (solgt 1668)")], snapshots=[1, 298]))
    g = gruppe_med(f, 1)
    assert g.forvalg is None and g.tvivl


def test_forskellige_steder_giver_ingen_forvalg():
    d = data([(90, "Gottesgabe", 2), (120, "Gottesgabe (Sterdebølgaard)")])
    d["estates"][0]["sted_id"], d["estates"][1]["sted_id"] = 436, 453
    g = gruppe_med(forslag.byg_forslag(d), 90)
    assert g.forvalg is None


def test_ikke_gaard_har_intet_forvalg_for_art():
    g = gruppe_med(forslag.byg_forslag(data([(100, "Silkeborg Len")])), 100)
    assert g.forvalg is None
    assert {a.ops["saet"][0]["slags"] for a in g.alternativer.values()} == {"gård", None}


def test_og_liste_tilbydes_delt_uden_forvalg():
    f = forslag.byg_forslag(data([(161, "Aakær"), (162, "Dybvad"), (408, "Aakær og Dybvad (1802 Medejer)")]))
    g = gruppe_med(f, 408)
    assert g.medlemmer == [408] and g.forvalg is None
    delt = [a for a in g.alternativer.values() if a.ops["sammenlaeg"]]
    assert delt and delt[0].ops["sammenlaeg"] == [{"fra": 408, "til": 161, "gruppe": g.nr}]
    assert [k["til"] for k in delt[0].ops["kopier"]] == [162]


def test_enkeltraekke_med_parentes_beholder_navnet():
    g = gruppe_med(forslag.byg_forslag(data([(360, "Kain (1690)")])), 360)
    # Runde 3: det korte navn er forslaget, når det er utvetydigt; bogens navn kan stadig vælges.
    assert g.forvalg == "A"
    assert g.alternativer["A"].ops["saet"][0]["navn"] == "Kain"
    assert any(a.ops["saet"][0]["navn"] == "Kain (1690)" for a in g.alternativer.values())


def test_navneskift_samler_grupper():
    f = forslag.byg_forslag(data([(170, "grevskabet Christianssæde", 6),
                                  (205, "grevskabet Christiansborg (fra 1741 Christianssæde)"),
                                  (363, "Grevskabet Christiansborg (1729)")]))
    g = gruppe_med(f, 170)
    assert sorted(g.medlemmer) == [170, 205, 363]


def test_stavevariant_er_et_spoergsmaal_ikke_et_forvalg():
    f = forslag.byg_forslag(data([(198, "Broløkke", 2), (427, "Brolykke")]))
    assert gruppe_med(f, 198) is not gruppe_med(f, 427)
    s = [s for s in f.sammenhaenge if {198, 427} <= set(s.medlemmer)]
    assert s and s[0].forvalg is None


def test_ved_tilfoejelse_er_et_spoergsmaal():
    f = forslag.byg_forslag(data([(146, "Aschau", 6), (406, "Aschau ved Altenhof (1782)")]))
    assert any({146, 406} <= set(s.medlemmer) for s in f.sammenhaenge)


def test_hoerer_under_er_altid_et_spoergsmaal_og_krenkerup_moenstret_flages():
    f = forslag.byg_forslag(data([(202, "stamhuset Krenkerup", 3, "1736-1790"), (210, "Krenkerup", 1, "1750-1760")]))
    h = [h for h in f.hoerer if h.majorat_gruppe == gruppe_med(f, 202).nr]
    assert h and h[0].forvalg is None and h[0].krenkerup
    assert any("Krenkerup" in t for t in gruppe_med(f, 210).info + gruppe_med(f, 210).tvivl)


def test_bygningsbillede_paa_majorat_flyttes_til_gaarden():
    media = [{"rid": 3433, "media_id": 208, "estate": 172, "slags": "gods",
              "titel": "Brahetrolleborg (Brahetrolleborg Sogn, Sallinge Herred) 1722-1972 i slægtens eje"},
             {"rid": 3412, "media_id": 189, "estate": 172, "slags": "våben", "titel": None}]
    f = forslag.byg_forslag(data([(172, "baroniet Brahetrolleborg", 8), (189, "Brahetrolleborg")], media=media))
    g = gruppe_med(f, 172)
    assert g.alternativer[g.forvalg].ops["flyt"] == [{"relation": 3433, "til": 189, "gruppe": g.nr}]


def test_eksakt_kopi_der_allerede_findes_udelades_og_flages():
    # Ejeren af relation 7500 står allerede på Tresdorf (6) med samme periode og kilde.
    d = data([(5, "Wittenberg", 2), (75, "Wittenberg med Tresdorf"), (6, "Tresdorf")],
             samme_ejer=[[7500, 6, 600, True]])
    g = gruppe_med(forslag.byg_forslag(d), 75)
    assert g.alternativer[g.forvalg].ops["kopier"] == []
    assert any("findes allerede" in t for t in g.info)


# ---------- samlet plan ----------

def test_plan_samler_kun_forvalg_og_har_kilde_hash():
    f = forslag.byg_forslag(data([(5, "Wittenberg", 3), (405, "Wittenberg (1779)"), (100, "Silkeborg Len"),
                                  (171, "Christianssæde med Pederstrup, Aalstrup og Frihedsminde"),
                                  (369, "Taastrup og Aalstrup (1728)")]))
    p = f.plan("db", {"estate": "e", "relation": "r"})
    assert p["version"] == 1 and p["kilde_hash"] == {"estate": "e", "relation": "r"}
    assert list(p)[:9] == ["version", "kilde_db", "kilde_hash", "opret", "saet", "sammenlaeg", "kopier",
                           "hoerer_under", "flyt"]
    assert 100 not in {s["estate"] for s in p["saet"]}
    assert f"G{gruppe_med(f, 100).nr}" in p["aabne"]
    assert [o["navn"] for o in p["opret"]].count("Aalstrup") == 1
    forslag.valider_plan(p, snapshots=set())


def test_valider_plan_afviser_kaede_og_snapshot():
    p = {"opret": [], "saet": [], "kopier": [], "hoerer_under": [], "flyt": [],
         "sammenlaeg": [{"fra": 1, "til": 2}, {"fra": 2, "til": 3}]}
    with pytest.raises(forslag.PlanFejl):
        forslag.valider_plan(p, snapshots=set())
    p["sammenlaeg"] = [{"fra": 1, "til": 2}]
    with pytest.raises(forslag.PlanFejl):
        forslag.valider_plan(p, snapshots={1})
    p["sammenlaeg"], p["kopier"] = [], [{"relation": 1, "til": "ny:X", "citat": "c"}]
    with pytest.raises(forslag.PlanFejl):
        forslag.valider_plan(p, snapshots=set())


# ---------- arket, sti-vagt og persondata ----------

def test_ark_inde_i_repo_afvises(tmp_path):
    with pytest.raises(SystemExit):
        forslag.tjek_ark_sti(REPO / "tools" / "godser-471" / "x.html")
    with pytest.raises(SystemExit):
        forslag.tjek_ark_sti(REPO / "tools" / ".." / "tools" / "x.html")
    assert forslag.tjek_ark_sti(tmp_path / "ark.html") == (tmp_path / "ark.html").resolve()


def test_html_escaper_navne():
    f = forslag.byg_forslag(data([(1, "<script>x</script>")]))
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": {"estate": "e", "relation": "r"}})
    assert "<script>x</script>" not in html and "&lt;script&gt;" in html


def test_sql_laeser_kun_personers_levende_flag():
    sql = [v for k, v in vars(forslag).items() if k.startswith("SQL_")]
    assert sql
    med_person = [s for s in sql if re.search(r"\bperson\b\s+\w+\s+on|\bjoin\s+person\b|\bfrom\s+person\b", s, re.I)]
    assert med_person == [forslag.SQL_LEVENDE_EJER]
    assert re.search(r"\bp\.levende\b", forslag.SQL_LEVENDE_EJER)
    assert not re.search(r"\bp\.(navn|visning|fornavn|efternavn|koen)", forslag.SQL_LEVENDE_EJER, re.I)


def test_levende_ejer_paa_navn_med_tekst_stopper():
    d = data([(5, "Wittenberg (købt af Hr. X)")])
    d["levende_estates"] = [5]
    with pytest.raises(forslag.PlanFejl):
        forslag.byg_forslag(d)


# ---------- rettelser efter første kørsel mod prod-kopien ----------

def test_forkortet_bindestreg_udvides():
    p = forslag.parse_navn("Koppel med Gross- og Klein‑Koppel, Etelsen")
    assert p.dele == ["Gross-Koppel", "Klein\u2011Koppel", "Etelsen"]


def test_med_i_parentes_kraever_et_stednavn():
    assert not forslag.parse_navn("Gneningen (Hansiihn S., arvet med hustru)").parentes_med
    assert forslag.parse_navn("Lammershagen (med Selent, Bäslin og Bauersdorf)").parentes_med


def test_stedtilfoejelse_goer_ikke_arten_tvivlsom():
    assert not forslag.parse_navn("Glibstrup Gaard i Andst Sogn").ikke_gaard
    assert not forslag.parse_navn("Kollerup, Galten Herred (1692)").ikke_gaard
    assert forslag.parse_navn("Dänischenhagen Sogn (til 1780)").ikke_gaard


def test_overlevende_er_raekken_med_sted():
    d = data([(93, "Dörphof"), (136, "Dörphof (Torp)")])
    d["estates"][1]["sted_id"], d["estates"][1]["sted"] = 471, "Karby S."
    g = gruppe_med(forslag.byg_forslag(d), 93)
    assert g.overlever == 136 and g.navn == "Dörphof"


def test_og_deling_saetter_ikke_maalets_navn_og_springer_maerkelige_lister_over():
    f = forslag.byg_forslag(data([(27, "Gaarz", 2), (267, "Gaarz og Kaden (arvekrav 1528)"),
                                  (190, "Polle I og II")]))
    delt = gruppe_med(f, 267).alternativer["A"].ops
    assert delt["saet"] == [] and delt["sammenlaeg"][0] == {"fra": 267, "til": 27, "gruppe": gruppe_med(f, 267).nr}
    polle = gruppe_med(f, 190)
    assert polle.forvalg is None and not any(a.ops["sammenlaeg"] or a.ops["kopier"]
                                             for a in polle.alternativer.values())


def test_kopi_til_navn_der_ligner_en_eksisterende_gaard_er_tvivl():
    f = forslag.byg_forslag(data([(75, "Lundsgaard med Filipsborg"), (316, "Philipsburg i Angel (forpagtet 1700)")]))
    g = gruppe_med(f, 75)
    assert g.forvalg is None
    assert any("Philipsburg" in t for t in g.tvivl)


def test_og_lister_der_kun_adskiller_sig_ved_sted_er_et_spoergsmaal():
    f = forslag.byg_forslag(data([(213, "Ballegaard og Bøgskov"), (393, "Ballegaard og Bøgskov i Sundeved")]))
    assert any({213, 393} <= set(s.medlemmer) for s in f.sammenhaenge)


def test_samme_sogn_stavet_forskelligt_er_ikke_tvivl():
    d = data([(147, "Osterrade"), (140, "Osterrade med Bovenau")])
    d["estates"][0].update(sted_id=484, sted="Bovenau S., Rendsburg Kr.")
    d["estates"][1].update(sted_id=478, sted="Bovenau S., Rendsburg-Egernførde Kr.")
    assert not any("steder" in t for t in gruppe_med(forslag.byg_forslag(d), 147).tvivl)


def test_stavevarianter_samles_i_et_spoergsmaal():
    f = forslag.byg_forslag(data([(262, "Neudorf"), (106, "Neudorff"), (151, "Neuendorf"), (34, "Pugerup"),
                                  (219, "Ugerup")]))
    s = [s for s in f.sammenhaenge if 262 in s.medlemmer]
    assert len(s) == 1 and {262, 106, 151} <= set(s[0].medlemmer)
    assert not any({34, 219} <= set(x.medlemmer) for x in f.sammenhaenge)  # forskelligt forbogstav


def test_med_hr_i_parentes_er_ikke_en_liste():
    assert not forslag.parse_navn("Gaarz og Kaden (arvekrav 1528, trætte med Hr. Iven Reventlow)").parentes_med


def test_haard_bindestreg_bevares_i_navnet():
    f = forslag.byg_forslag(data([(158, "Ober\u2011Ellguth"), (416, "Ober-Ellguth")], udgave={416: "DAA 1939"}))
    g = gruppe_med(f, 158)
    assert sorted(g.medlemmer) == [158, 416] and g.navn == "Ober\u2011Ellguth"


def test_gaardnavn_inde_i_et_andet_navn_er_et_spoergsmaal():
    f = forslag.byg_forslag(data([(32, "Glibstrup"), (264, "Glibstrup Gaard i Andst Sogn"), (371, "Tølløse"),
                                  (203, "Tølløsegaard"), (384, "til Bistingsmåla i Mønsterås"),
                                  (226, "gård i Bistingsmåla"), (306, "Lammershagen — solgt til Bertram Rantzau"),
                                  (143, "Rantzau")]))
    par = [set(s.medlemmer) for s in f.sammenhaenge]
    for a, b in ((32, 264), (371, 203), (384, 226)):
        assert any({a, b} <= x for x in par), (a, b)
    assert not any({306, 143} <= x for x in par)


def test_sted_paa_raekke_der_laegges_sammen_vises():
    d = data([(170, "grevskabet Christianssæde", 6), (205, "grevskabet Christiansborg (fra 1741 Christianssæde)")],
             snapshots=[170])
    d["estates"][1].update(sted_id=667, sted="Skørringe S., Fuglse H.")
    g = gruppe_med(forslag.byg_forslag(d), 170)
    assert g.overlever == 170 and any("Skørringe" in t for t in g.info)


def test_stedtilfoejelse_skaber_ikke_lighed_med_stedet():
    f = forslag.byg_forslag(data([(119, "Altenhof"), (406, "Aschau ved Altenhof (1782)"), (36, "kongsgård i Hamburg"),
                                  (37, "Hvidøre Kongsgaard")]))
    par = [set(s.medlemmer) for s in f.sammenhaenge]
    assert not any({119, 406} <= x for x in par) and not any({36, 37} <= x for x in par)



# ---------- review-runde 1 ----------

def test_fixture_noegler_er_dem_hent_data_giver():
    d = data([(1, "X")])
    kilde = Path(forslag.__file__).read_text(encoding="utf-8")
    for k in d:
        assert f'"{k}"' in kilde, k


def test_forskellige_majorater_i_dag_giver_tvivl():
    d = data([(5, "Wittenberg"), (405, "Wittenberg (1779)"), (170, "grevskabet A"), (163, "grevskabet B")])
    d["gods_relationer"] = [
        {"rid": 1, "subjekt_type": "estate", "subjekt_id": 5, "objekt_type": "estate", "objekt_id": 170,
         "rolle": "hører_under"},
        {"rid": 2, "subjekt_type": "estate", "subjekt_id": 405, "objekt_type": "estate", "objekt_id": 163,
         "rolle": "hører_under"}]
    g = gruppe_med(forslag.byg_forslag(d), 5)
    assert g.forvalg is None and any("forskellige majorater" in t for t in g.tvivl)


def test_kopi_til_sognets_navn_er_tvivl():
    d = data([(147, "Osterrade"), (140, "Osterrade med Bovenau")])
    d["estates"][0].update(sted_id=484, sted="Bovenau S., Rendsburg Kr.")
    d["estates"][1].update(sted_id=478, sted="Bovenau S., Rendsburg-Egernførde Kr.")
    g = gruppe_med(forslag.byg_forslag(d), 147)
    assert g.forvalg is None and any("sognet" in t and "Bovenau" in t for t in g.tvivl)
    assert any(not a.ops["kopier"] and a.ops["sammenlaeg"] for a in g.alternativer.values())


def test_sogn_i_parentes_mod_overlevendes_sted():
    d = data([(27, "Gaarz", 2), (254, "Gaarz (Oldenburg Sogn, nævnt 1472)")])
    d["estates"][0].update(sted_id=392, sted="Göhl S., Oldenburg Kr.")
    g = gruppe_med(forslag.byg_forslag(d), 27)
    assert g.forvalg is None and any("Oldenburg" in t for t in g.tvivl)
    # stavevarianter af samme sogn er ikke tvivl
    for sted, navn in (("Krokek S., Östergötland Len", "Getå (Krokels S.)"),
                       ("Östra Strö S., Malmöhus Len", "Jeppstorp (Strø S.)"),
                       ("Oldenburg S., Ostholstein Kr.", "Bankendorf (Oldenburg Sogn i Holsten)")):
        hoved = navn.split(" (")[0]
        d = data([(1, hoved), (2, navn)])
        d["estates"][0].update(sted_id=9, sted=sted)
        assert gruppe_med(forslag.byg_forslag(d), 1).forvalg == "A", navn


def test_sogn_i_parentes_uden_sted_paa_overlevende_er_info():
    g = gruppe_med(forslag.byg_forslag(data([(174, "Pugerup", 4), (378, "Pugerup (Gudmunstorp S.) (1845)")])), 174)
    assert g.forvalg == "A" and any("Gudmunstorp" in t for t in g.info)


def test_krenkerup_moenster_streng_slut_og_aabne_perioder():
    assert forslag.periode_spaend("1924\u2011†") == (1924, None)
    assert forslag.periode_spaend("1889\u2011afløst 26. marts 1924") == (1889, 1924)
    # Christianssæde: gårdens ejer tiltræder det år, grevskabet afløses → ikke mønstret
    f = forslag.byg_forslag(data([(170, "grevskabet Christianssæde", 1, "1889\u2011afløst 26. marts 1924"),
                                  (171, "Christianssæde", 1, "1924\u2011†")]))
    assert not any(h.krenkerup for h in f.hoerer)
    # Krenkerup: stamhusets ejere 1736‑† (åbent), gårdens 1750‑† → mønstret
    f = forslag.byg_forslag(data([(202, "stamhuset Krenkerup", 1, "1736\u2011†"), (210, "Krenkerup", 1, "1750\u2011†")]))
    assert any(h.krenkerup for h in f.hoerer)


def test_kort_navn_med_flere_loese_traef_er_tvivl():
    f = forslag.byg_forslag(data([(1, "Holm med Kain"), (2, "Kain Mark"), (3, "Store Kain")]))
    g = gruppe_med(f, 1)
    assert g.forvalg is None and any("passer løst" in t for t in g.tvivl)


def test_enkeltraekke_med_kopi_kan_beholde_navnet_og_fravaelge_kopien():
    g = gruppe_med(forslag.byg_forslag(data([(367, "Pederstrup med Skjelstofte (1725)")])), 367)
    alts = list(g.alternativer.values())
    assert any(a.ops["saet"][0]["navn"] == "Pederstrup med Skjelstofte (1725)" and a.ops["kopier"] for a in alts)
    assert any(a.ops["saet"][0]["navn"] == "Pederstrup" and not a.ops["kopier"] and not a.ops["opret"] for a in alts)


def test_len_efter_komma_er_ikke_en_gaard():
    assert forslag.parse_navn("Below (Bälau ved Mölln), fik 1376 til Len af Greve Henrik").ikke_gaard


def test_ingen_dobbelt_art_og_ingen_kryptiske_koder():
    g = gruppe_med(forslag.byg_forslag(data([(100, "Silkeborg Len")])), 100)
    assert all(re.fullmatch(r"[A-P]", k) for k in g.alternativer)
    assert not any("art art" in a.tekst for a in g.alternativer.values())



# ---------- runde 2: udfyldeligt ark og fletning af svar ----------

import json as _json

FIXTUR = [(5, "Wittenberg", 3), (405, "Wittenberg (1779)"), (100, "Silkeborg Len"),
          (171, "Christianssæde med Pederstrup, Aalstrup og Frihedsminde"), (367, "Pederstrup med Skjelstofte (1725)"),
          (369, "Taastrup og Aalstrup (1728)"), (198, "Broløkke", 2), (427, "Brolykke"), (199, "Brolykke (til)"),
          (202, "stamhuset Krenkerup", 1, "1736\u2011†"), (210, "Krenkerup", 1, "1750\u2011†"),
          (75, "Lundsgaard med Filipsborg"), (316, "Philipsburg i Angel (forpagtet 1700)")]
KH = {"estate": "e", "relation": "r"}


def _forslag():
    f = forslag.byg_forslag(data(FIXTUR))
    p = f.plan("db", KH)
    return f, p, forslag.plan_sha(p)


def _fuldt_svar(p, sha, **saerlige):
    svar = {}
    for pid in p["aabne"]:
        if pid.startswith("S"):
            svar[pid] = "nej"
        elif pid.startswith("H"):
            svar[pid] = {"svar": "nej"}
        else:
            svar[pid] = sorted(p["alternativer"][pid])[0]
    svar.update(saerlige)
    return {"version": 1, "kilde_hash": KH, "plan_forslag_sha256": sha, "svar": svar}


def test_flet_fuldt_svar_giver_gyldig_plan():
    f, p, sha = _forslag()
    plan, opsum = forslag.flet(p, sha, _fuldt_svar(p, sha))
    forslag.valider_plan(plan, f.snapshots)
    assert list(plan)[:9] == ["version", "kilde_db", "kilde_hash", *forslag.OPS]
    assert "aabne" not in plan and "alternativer" not in plan
    assert any("sammenlægninger" in l for l in opsum)


@pytest.mark.parametrize("fejl", ["mangler", "ukendt", "gammel_hash", "gammel_sha", "ugyldigt_valg", "ekstra_noegle",
                                  "h_uden_citat"])
def test_flet_afviser(fejl):
    f, p, sha = _forslag()
    s = _fuldt_svar(p, sha)
    if fejl == "mangler":
        del s["svar"][p["aabne"][0]]
    elif fejl == "ukendt":
        s["svar"]["G999"] = "A"
    elif fejl == "gammel_hash":
        s["kilde_hash"] = {"estate": "x", "relation": "r"}
    elif fejl == "gammel_sha":
        s["plan_forslag_sha256"] = "0" * 64
    elif fejl == "ugyldigt_valg":
        s["svar"][p["aabne"][0]] = "Z"
    elif fejl == "ekstra_noegle":
        s["bemaerkning"] = "x"
    elif fejl == "h_uden_citat":
        h = next(x for x in p["aabne"] if x.startswith("H"))
        s["svar"][h] = {"svar": "ja", "periode": "1750-1760", "citat": "", "kilde": 1}
    with pytest.raises(forslag.FletFejl):
        forslag.flet(p, sha, s)


def test_flet_h_ja_bruger_svarets_felter():
    f, p, sha = _forslag()
    h = next(x for x in p["aabne"] if x.startswith("H"))
    plan, _ = forslag.flet(p, sha, _fuldt_svar(p, sha, **{h: {"svar": "ja", "periode": "1750-1760",
                                                              "citat": "bogens ord", "kilde": 3}}))
    assert plan["hoerer_under"] == [{"gaard": 210, "majorat": 202, "periode": "1750-1760", "source": 3,
                                     "citat": "bogens ord", "gruppe": h}]


def test_flet_s_ja_erstatter_gruppernes_egne_sammenlaegninger():
    f, p, sha = _forslag()
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S"
                and {198, 427} <= {m for g in x["grupper"] for m in p["poster"][g]["medlemmer"]})
    gl = p["poster"][s_id]["grupper"]
    hoved = p["poster"][gl[0]]["overlever"]
    plan, _ = forslag.flet(p, sha, _fuldt_svar(p, sha, **{s_id: "ja"}))
    medl = [m for g in gl for m in p["poster"][g]["medlemmer"] if m != hoved]
    assert sorted(o["fra"] for o in plan["sammenlaeg"] if o["fra"] in medl) == sorted(medl)
    assert all(o["til"] == hoved for o in plan["sammenlaeg"] if o["fra"] in medl)
    assert not any(o["estate"] in medl for o in plan["saet"])


def test_flet_s_ja_mod_behold_adskilt_afvises():
    f, p, sha = _forslag()
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S"
                and any(len(p["poster"][g]["medlemmer"]) > 1 for g in x["grupper"]))
    gl = p["poster"][s_id]["grupper"]
    g = next(g for g in gl if len(p["poster"][g]["medlemmer"]) > 1)
    adskilt = next(k for k, a in p["alternativer"][g].items() if a.get("adskilt"))
    if g == gl[0]:
        # hovedgruppen kan ikke både holdes adskilt og samle de andre
        with pytest.raises(forslag.FletFejl, match="adskilt"):
            forslag.flet(p, sha, _fuldt_svar(p, sha, **{s_id: "ja", g: adskilt}))
    else:
        # en gruppe, som S-»ja« afgør: dens gamle svar ignoreres
        plan, opsum = forslag.flet(p, sha, _fuldt_svar(p, sha, **{s_id: "ja", g: adskilt}))
        assert any(g in l and "ignoreret" in l for l in opsum)


def test_ark_har_en_inputgruppe_pr_beslutning_og_ingen_personfelter():
    f, p, sha = _forslag()
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH, "plan_sha": sha})
    radio_navne = {n for n in re.findall(r'type=radio name="([^"]+)"', html) if "~" not in n}
    beslut = set(re.findall(r'data-id="([^"]+)"', html))
    assert radio_navne == beslut
    forventet = {f"G{g.nr}" for g in f.grupper}  # alle grupper kan deles op
    forventet |= {s.nr for s in f.sammenhaenge} | {h.nr for h in f.hoerer} | {q.nr for q in f.nye}
    assert beslut == forventet
    alle_navne = set(re.findall(r'name="([^"]+)"', html.split("<script>")[0]))
    assert all(re.fullmatch(r"[GSHN]\d+(~G\d+|-periode|-citat|-kilde|-gruppe)?", n) for n in alle_navne), alle_navne
    assert not re.search(r"person|fornavn|efternavn", html, re.I)
    # ingen forvalg ved »Du skal vælge«
    for pid in p["aabne"]:
        assert not re.search(rf'name="{pid}" value="[^"]+" checked', html), pid
    assert '"plan_sha": "' + sha in html and "http" not in html.split("<script>")[1]


def test_rundtur_ark_svar_flet_valider():
    f, p, sha = _forslag()
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH, "plan_sha": sha})
    meta = _json.loads(re.search(r"<script type=application/json id=meta>(.*?)</script>", html).group(1))
    svar = {}
    for pid in sorted(set(re.findall(r'data-id="([^"]+)"', html))):
        koder = re.findall(rf'name="{pid}" value="([^"]+)"', html)
        if pid.startswith("H"):
            svar[pid] = {"svar": "ja", "periode": "", "citat": "bogens ord", "kilde": 1}
        elif pid in p["aabne"]:
            svar[pid] = [k for k in koder if k not in ("del", "samme")][-1]
    plan, _ = forslag.flet(p, sha, {"version": 1, "kilde_hash": meta["kilde_hash"],
                                    "plan_forslag_sha256": meta["plan_sha"], "svar": svar})
    forslag.valider_plan(plan, f.snapshots)


def test_cli_flet_skriver_intet_ved_fejl(tmp_path):
    f, p, sha = _forslag()
    pf = tmp_path / "plan.forslag.json"
    pf.write_text(forslag.plan_tekst(p), encoding="utf-8")
    svar = _fuldt_svar(p, sha)
    del svar["svar"][p["aabne"][0]]
    sf = tmp_path / "svar.json"
    sf.write_text(_json.dumps(svar), encoding="utf-8")
    ud = tmp_path / "plan.json"
    assert forslag.main(["--flet", str(sf), "--plan", str(pf), "--plan-ud", str(ud), "--faste", str(tmp_path / "ingen.json")]) == 1
    assert not ud.exists()
    sf.write_text(_json.dumps(_fuldt_svar(p, sha)), encoding="utf-8")
    assert forslag.main(["--flet", str(sf), "--plan", str(pf), "--plan-ud", str(ud), "--faste", str(tmp_path / "ingen.json")]) == 0
    forslag.valider_plan(_json.loads(ud.read_text(encoding="utf-8")), f.snapshots)


# ---------- runde 3: kort navn og klart sprog ----------

def test_below_faar_det_korte_navn_tilbudt():
    navn = "Below (Bälau ved Mölln), fik 1376 til Len af Greve Henrik"
    n = forslag.parse_navn(navn)
    assert forslag.kort_navn(n) == "Below" and forslag.kort_entydigt(n, "Below")
    g = gruppe_med(forslag.byg_forslag(data([(249, navn)])), 249)
    assert g.forvalg is None  # »Len« gør slags tvivlsom
    valg = {(a.ops["saet"][0]["navn"], a.ops["saet"][0]["slags"]) for a in g.alternativer.values()}
    assert ("Below", None) in valg and ("Below", "gård") in valg and (navn, "gård") in valg
    # det dårlige mellemvalg (parentes væk, sætningen bevaret) tilbydes ikke længere
    assert not any(x[0].startswith("Below, fik") for x in valg)
    assert any("Bälau ved Mölln" in t and "sted" in t for t in g.info)
    assert "Navnet rummer mere end godsets navn" in g.problem and "ikke på en gård" in g.problem


def test_kort_navn_er_forslag_kun_naar_det_er_utvetydigt():
    f = forslag.byg_forslag(data([(361, "Kollerup, Galten Herred (1692)"), (253, "Forpagter af Gjelskov i Fyen (1670)"),
                                  (158, "Ober‑Ellguth (1739)")]))
    assert gruppe_med(f, 361).alternativer[gruppe_med(f, 361).forvalg].ops["saet"][0]["navn"] == "Kollerup"
    assert gruppe_med(f, 158).alternativer["A"].ops["saet"][0]["navn"] == "Ober‑Ellguth"
    g = gruppe_med(f, 253)
    assert g.forvalg is None and any(a.ops["saet"][0]["navn"] == "Forpagter af Gjelskov"
                                     for a in g.alternativer.values())


def test_gaardliste_med_er_uaendret():
    g = gruppe_med(forslag.byg_forslag(data([(171, "Christianssæde med Pederstrup, Aalstrup og Frihedsminde")])), 171)
    a = g.alternativer["A"].ops
    assert a["saet"][0]["navn"] == "Christianssæde" and len(a["kopier"]) == 3


def test_valgene_siger_hvad_laeseren_ser():
    f = forslag.byg_forslag(data([(5, "Wittenberg", 3), (405, "Wittenberg (1779)"), (100, "Silkeborg Len")]))
    for g in f.grupper:
        for a in g.alternativer.values():
            assert "Siden viser" in a.tekst, a.tekst
            assert " art " not in a.tekst and "parentes" not in a.tekst
        assert g.problem
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert "Hvad er problemet?" in html


def test_autosave_noegle_pr_post_med_fingeraftryk():
    f = forslag.byg_forslag(data(FIXTUR))
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH, "plan_sha": "x" * 64})
    js = html.split("<script>")[1]
    noegle = re.search(r"var NOEGLE = ([^;]+);", js).group(1)
    assert "plan_sha" not in noegle and "kilde_hash" in noegle
    for p_ in f.poster():
        pid = forslag.post_id(p_)
        m = re.search(rf'id="{pid}"[^>]*data-valghash="([0-9a-f]+)"', html)
        assert m and m.group(1) == forslag.valg_hash(p_), pid
    g = f.grupper[0]
    h0 = forslag.valg_hash(g)
    for a in g.alternativer.values():
        a.tekst += " (ny formulering)"
    assert forslag.valg_hash(g) == h0  # ny tekst: svaret genbruges
    next(iter(g.alternativer.values())).ops["saet"][0]["navn"] += "x"
    assert forslag.valg_hash(g) != h0  # andre operationer: spørg igen
    # flettingen afviser stadig et svar på et andet forslag
    p = f.plan("db", KH)
    s = _fuldt_svar(p, "0" * 64)
    with pytest.raises(forslag.FletFejl, match="andet forslag"):
        forslag.flet(p, forslag.plan_sha(p), s)


# ---------- review-runde 2 (runde 2-3): modstridende svar ----------

def _alle_aabne(f, p, **saerlige):
    svar = {}
    for pid in p["aabne"]:
        if pid[0] in "SN":
            svar[pid] = "nej"
        elif pid[0] == "H":
            svar[pid] = {"svar": "nej"}
        else:
            svar[pid] = sorted(p["alternativer"][pid])[0]
    svar.update(saerlige)
    return svar


def _flet(f, svar):
    p = f.plan("db", KH)
    sha = forslag.plan_sha(p)
    return forslag.flet(p, sha, {"version": 1, "kilde_hash": KH, "plan_forslag_sha256": sha, "svar": svar})


def _kode(g, navn=None, pred=None):
    for k, a in g.alternativer.items():
        if (navn is None or a.ops["saet"] and a.ops["saet"][0]["navn"] == navn) and (pred is None or pred(a)):
            return k
    raise AssertionError((navn, list(g.alternativer)))


def test_m1_kort_navn_der_rammer_en_anden_gruppe_er_ikke_forslag_og_kollision_afvises():
    f = forslag.byg_forslag(data([(162, "Kollerup"), (361, "Kollerup, Galten Herred (1692)")]))
    g = gruppe_med(f, 361)
    assert g.forvalg is None and any("også navnet på gruppe" in t for t in g.tvivl)
    p = f.plan("db", KH)
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S")
    svar = _alle_aabne(f, p, **{f"G{g.nr}": _kode(g, "Kollerup")})
    with pytest.raises(forslag.FletFejl, match=rf"(?i)svar ja i {s_id}.*»Kollerup«"):
        _flet(f, svar)
    plan, _ = _flet(f, {**svar, s_id: "ja"})
    assert {"fra": 361, "til": 162, "gruppe": s_id} in plan["sammenlaeg"]


def test_m2_nye_gaarde_deles_kun_ved_ja():
    f = forslag.byg_forslag(data([(1, "Holm med Aalstrup"), (2, "Gram med Aalstrup")]))
    g1, g2 = gruppe_med(f, 1), gruppe_med(f, 2)
    n1 = g1.alternativer["A"].ops["opret"][0]["noegle"]
    n2 = g2.alternativer["A"].ops["opret"][0]["noegle"]
    assert n1 != n2 and n1.startswith(f"ny:G{g1.nr}:")
    assert len(f.nye) == 1
    nid = f.nye[0].nr
    with pytest.raises(forslag.FletFejl, match=rf"(?i)svar ja i {nid}.*»Aalstrup«"):
        _flet(f, {nid: "nej"})
    plan, _ = _flet(f, {nid: "ja"})
    assert [o["noegle"] for o in plan["opret"]] == ["ny:Aalstrup"]
    assert {k["til"] for k in plan["kopier"]} == {"ny:Aalstrup"} and len(plan["kopier"]) == 2
    # nej er i orden, når kun den ene gruppe opretter gården
    plan, _ = _flet(f, {nid: "nej", f"G{g2.nr}": _kode(g2, pred=lambda a: not a.ops["kopier"])})
    assert len(plan["opret"]) == 1


FRIS = [(201, "stamhuset Frisenvold", 1, "1731‑†"), (166, "Frisenvold", 1, "1684-1703"),
        (358, "Friisenvold")]


def test_m3_hoerer_under_med_forskellige_citater_efter_s_ja_afvises_ens_citat_samles():
    f = forslag.byg_forslag(data(FRIS))
    p = f.plan("db", KH)
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S")
    h = [x.nr for x in f.hoerer]
    assert len(h) == 2
    ja = lambda c: {"svar": "ja", "periode": "1731-1800", "citat": c, "kilde": 1}
    with pytest.raises(forslag.FletFejl, match="forskellige citater"):
        _flet(f, _alle_aabne(f, p, **{s_id: "ja", h[0]: ja("ord A"), h[1]: ja("ord B")}))
    plan, _ = _flet(f, _alle_aabne(f, p, **{s_id: "ja", h[0]: ja("ord A"), h[1]: ja("ord A")}))
    # L4: »hører under« peger om på den overlevende gård
    surv = p["poster"][p["poster"][s_id]["grupper"][0]]["overlever"]
    assert [(o["gaard"], o["majorat"]) for o in plan["hoerer_under"]] == [(surv, 201)]


def test_l4_kopier_og_flytninger_peger_om_efter_s_ja():
    media = [{"rid": 3434, "media_id": 209, "estate": 170, "slags": "gods",
              "titel": "Tresdorf (Selent Sogn) 1700-1800 i slægtens eje"}]
    f = forslag.byg_forslag(data([(5, "Wittenberg med Tresdorf"), (6, "Tresdorf"), (7, "Tresdorff", 3),
                                  (170, "grevskabet Tresdorf", 2)], media=media, udgave={6: "DAA 1939"}))
    p = f.plan("db", KH)
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S")
    gl = p["poster"][s_id]["grupper"]
    surv = p["poster"][gl[0]]["overlever"]
    assert surv == 7  # 6 (1939) lægges ind i 7 (2018-20)
    plan, _ = _flet(f, _alle_aabne(f, p, **{s_id: "ja"}))
    fra = {o["fra"] for o in plan["sammenlaeg"]}
    assert 6 in fra
    assert {k["til"] for k in plan["kopier"]} == {7}
    assert [x["til"] for x in plan["flyt"]] == [7]


def test_m4_ingen_chatinstrukser_og_kopimaal_kan_vaelges_i_arket():
    f = forslag.byg_forslag(data([(75, "Lundsgaard med Filipsborg"), (316, "Philipsburg i Angel (forpagtet 1700)"),
                                  (1, "Neudorf"), (2, "Neudorff"), (3, "Neuendorf")]))
    g = gruppe_med(f, 75)
    maal = {a.ops["kopier"][0]["til"] for a in g.alternativer.values() if a.ops["kopier"]}
    assert 316 in maal and any(isinstance(x, str) and x.endswith(":Filipsborg") for x in maal)
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    for t in ("svar med gruppenummeret", "svar »ny«", "sig til", "i chatten", "Svar evt.", "fx »H"):
        assert t not in html, t
    s = next(x for x in f.sammenhaenge if len(x.grupper) == 3)
    assert "delvis" in s.alternativer and html.count(f'name="{s.nr}-gruppe"') == 3


def test_s_delvis_laegger_kun_de_valgte_sammen():
    f = forslag.byg_forslag(data([(1, "Neudorf", 2), (2, "Neudorff"), (3, "Neuendorf")]))
    p = f.plan("db", KH)
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S")
    gl = p["poster"][s_id]["grupper"]
    plan, _ = _flet(f, _alle_aabne(f, p, **{s_id: {"svar": "delvis", "grupper": [gl[2], gl[0]]}}))
    head = p["poster"][gl[0]]["overlever"]
    flyttet = {o["fra"] for o in plan["sammenlaeg"] if o["gruppe"] == s_id}
    assert flyttet == set(p["poster"][s_id]["flyttes"][gl[2]]) and all(
        o["til"] == head for o in plan["sammenlaeg"] if o["gruppe"] == s_id)
    for daarlig in ({"svar": "delvis", "grupper": [gl[0]]}, {"svar": "delvis", "grupper": [gl[0], "G999"]},
                    ["ja"], "delvis"):
        with pytest.raises(forslag.FletFejl):
            _flet(f, _alle_aabne(f, p, **{s_id: daarlig}))


def test_og_liste_kort_navn_beholder_hele_listen():
    n = forslag.parse_navn("Eskær, Astrup og Skivehus i Nørre H. (1735-50)")
    assert forslag.kort_navn(n) == "Eskær, Astrup og Skivehus"


@pytest.mark.parametrize("h", [{"svar": "ja", "citat": ["liste"], "kilde": 1},
                               {"svar": "ja", "citat": "x", "kilde": 999},
                               {"svar": "ja", "citat": "x", "kilde": 1.0},
                               {"svar": "ja", "citat": "x", "kilde": True},
                               {"svar": "ja", "periode": {"x": 1}, "citat": "x", "kilde": 1},
                               {"svar": ["ja"]}])
def test_l1_h_felternes_typer_og_kilde(h):
    f = forslag.byg_forslag(data(FRIS))
    p = f.plan("db", KH)
    with pytest.raises(forslag.FletFejl):
        _flet(f, _alle_aabne(f, p, **{f.hoerer[0].nr: h}))


def test_l2_svar_sha_er_filens_bytes_og_l3_plan_ud_maa_ikke_vaere_forslaget(tmp_path):
    f, p, sha = _forslag()
    pf = tmp_path / "plan.forslag.json"
    pf.write_text(forslag.plan_tekst(p), encoding="utf-8")
    sf = tmp_path / "svar.json"
    sf.write_bytes(("  " + _json.dumps(_fuldt_svar(p, sha), indent=3) + "\n").encode("utf-8"))
    ud = tmp_path / "plan.json"
    assert forslag.main(["--flet", str(sf), "--plan", str(pf), "--plan-ud", str(ud), "--faste", str(tmp_path / "ingen.json")]) == 0
    import hashlib
    assert _json.loads(ud.read_text())["grundlag"]["svar_sha256"] == hashlib.sha256(sf.read_bytes()).hexdigest()
    foer = pf.read_bytes()
    assert forslag.main(["--flet", str(sf), "--plan", str(pf), "--plan-ud", str(pf), "--faste", str(tmp_path / "ingen.json")]) == 1
    assert pf.read_bytes() == foer


def test_l3_samme_relation_flyttet_to_gange_afvises():
    p = {"opret": [], "saet": [], "sammenlaeg": [], "kopier": [], "hoerer_under": [],
         "flyt": [{"relation": 1, "til": 2}, {"relation": 1, "til": 3}]}
    with pytest.raises(forslag.PlanFejl):
        forslag.valider_plan(p, snapshots=set())


def test_l3_to_nye_gaarde_under_samme_majorat_faar_hvert_sit_billede():
    media = [{"rid": 10, "media_id": 1, "estate": 196, "slags": "gods",
              "titel": "Vallø (Valløby Sogn) 1713-1730 hovedsæde i grevskabet Vallø"},
             {"rid": 11, "media_id": 2, "estate": 196, "slags": "gods",
              "titel": "Gammel Vallø (Valløby Sogn) 1700-1712 hovedsæde i grevskabet Vallø"}]
    f = forslag.byg_forslag(data([(196, "grevskabet Vallø")], media=media))
    flyt = sorted(h.alternativer["ja"].ops["flyt"][0]["relation"] for h in f.hoerer)
    assert flyt == [10, 11]


def test_l5_autosave_gemmer_ikke_uroerte_forslag():
    js = forslag.JS
    assert 'k.getAttribute("data-skal") !== "1" && v === k.getAttribute("data-forvalg")' in js



# ---------- projektejerens navneregel 27/11: »det skal bare være godset« ----------

@pytest.mark.parametrize("navn, kort", [
    ("Aschau ved Altenhof (1782)", "Aschau"),
    ("Tovskov i Sommersted Sogn (købt før 1476)", "Tovskov"),
    ("Kongsgaard i Hamborg (forlenet 1510)", "Kongsgaard"),
    ("Steensgaard i Fyen (ejede 1472)", "Steensgaard"),
    ("Nørre-Gyldenbjerg ved Nakskov (til)", "Nørre-Gyldenbjerg"),
    ("Wennberga i Brostorp i Frosta Herred", "Wennberga"),
    ("til Rudbjerggaard, Maribo Amt (1891)", "Rudbjerggaard"),
    ("Ober\u2011Ellguth ved X", "Ober\u2011Ellguth"),
    ("Gaarz (Oldenburg Sogn)", "Gaarz"),
    ("gård i Bistingsmåla", "gård i Bistingsmåla"),
    ("det Reventlowske hus i Amaliegade", "det Reventlowske hus i Amaliegade"),
    ("Ballegaard og Bøgskov i Sundeved", "Ballegaard og Bøgskov"),
    ("Grevskabet Christianssæde (1775)", "Grevskabet Christianssæde"),
])
def test_godsets_navn_uden_stedtilfoejelse(navn, kort):
    assert forslag.kort_navn(forslag.parse_navn(navn)) == kort


def test_stedtilfoejelse_giver_forslag_naar_utvetydigt_og_tvivl_ved_kollision():
    f = forslag.byg_forslag(data([(406, "Aschau ved Altenhof (1782)"), (333, "Stubbe i Riseby S. (1722)")]))
    for eid, navn in ((406, "Aschau"), (333, "Stubbe")):
        g = gruppe_med(f, eid)
        assert g.forvalg and g.alternativer[g.forvalg].ops["saet"][0]["navn"] == navn
    f = forslag.byg_forslag(data([(146, "Aschau", 6), (406, "Aschau ved Altenhof (1782)")]))
    g = gruppe_med(f, 406)
    assert g.forvalg is None and any("også navnet på gruppe" in t for t in g.tvivl)


def test_ny_gaard_fra_liste_faar_godsets_navn_og_teksten_viser_ikke_noeglen():
    f = forslag.byg_forslag(data([(213, "Ballegaard og Bøgskov i Sundeved")]))
    g = gruppe_med(f, 213)
    delt = next(a for a in g.alternativer.values() if a.ops["opret"])
    assert [o["navn"] for o in delt.ops["opret"]] == ["Bøgskov"]
    assert "Bøgskov (ny side)" in delt.tekst and ":Bøgskov" not in delt.tekst


def test_n_nej_siger_hvornaar_det_virker():
    f = forslag.byg_forslag(data([(1, "Holm med Aalstrup"), (2, "Gram med Aalstrup i Salling")]))
    assert len(f.nye) == 1
    assert f.nye[0].alternativer["nej"].tekst.startswith("Nej, forskellige gårde — virker kun, hvis")


# ---------- arket viser navnekonflikter, mens man svarer (JS = Python) ----------

import random as _random
import shutil as _shutil
import subprocess as _subprocess


def _tilfaeldige_valg(p, n, frø=0):
    rng = _random.Random(frø)
    ud = []
    for _ in range(n):
        v = {}
        for pid, alts in p["alternativer"].items():
            if pid not in p["aabne"] and rng.random() < 0.6:
                continue
            k = rng.choice(list(alts))
            if pid[0] == "G" and rng.random() < 0.05:
                v[pid] = {"svar": "ikke"}
                continue
            if pid[0] == "G" and len(p["poster"][pid]["medlemmer"]) > 1 and rng.random() < 0.15:
                ov = p["poster"][pid]["overlever"]
                r = {}
                for m in p["poster"][pid]["medlemmer"]:
                    t_ = "her" if m == ov else rng.choice(["her", "ny", "ikke", "G"])
                    if t_ == "G":
                        r[str(m)] = {"maal": rng.choice([x for x in p["poster"] if x[0] == "G" and x != pid])}
                    elif t_ == "ny":
                        r[str(m)] = {"maal": "ny", "navn": f"Ny{m} (Sted)", "slags": "gård"}
                    else:
                        r[str(m)] = {"maal": t_}
                v[pid] = {"svar": "fordel", "raekker": r, **({"navn": "Fælles (Sted)"} if rng.random() < 0.5 else {})}
                if p["poster"][pid].get("kopidele"):
                    v[pid]["kopier"] = [{"maal": rng.choice(["ingen"] + kd["muligheder"])}
                                        for kd in p["poster"][pid]["kopidele"]]
                continue
            if pid[0] == "G" and k not in ("delvis",) and rng.random() < 0.1:
                v[pid] = {"svar": k, "navn": f"Eget{pid} (Sted)"}
                continue
            if pid[0] == "G" and rng.random() < 0.05:
                v[pid] = {"svar": "samme", "maal": rng.choice([x for x in p["poster"] if x[0] == "G" and x != pid])}
                if p["poster"][pid].get("kopidele"):
                    v[pid]["kopier"] = [{"maal": rng.choice(["ingen"] + kd["muligheder"])}
                                        for kd in p["poster"][pid]["kopidele"]]
                continue
            if pid[0] == "G" and rng.random() < 0.08:
                maal = rng.choice(["ny", rng.choice([x for x in p["poster"] if x[0] == "G" and x != pid])])
                v[pid] = {"svar": "del", "dele": [{"navn": f"Del{pid}", "slags": "gård", "maal": "ny"},
                                                   {"navn": "Koppel", "slags": None, "maal": maal}]}
                continue
            if k == "delvis":
                gl = p["poster"][pid]["grupper"]
                v[pid] = {"svar": "delvis", "grupper": rng.sample(gl, rng.randint(2, len(gl)))}
            else:
                v[pid] = {"svar": k}
        ud.append(v)
    return ud


def _reparerede_svar(p, n, frø=3):
    """Svarsæt, der kan godkendes: S/N ja, H nej, tilfældige ikke-adskilte gruppevalg; grupper i konflikt
    sættes tilbage til forslaget (eller første valg), til reglen ikke finder flere."""
    d = forslag.konfliktdata(p)
    ud = []
    for i in range(n):
        rng = _random.Random(frø * 1000 + i)
        svar = {}
        for pid, alts in p["alternativer"].items():
            if pid[0] in "SN":
                svar[pid] = "ja"
            elif pid[0] == "H":
                svar[pid] = {"svar": "nej"}
            elif pid in p["aabne"] or rng.random() < 0.5:
                svar[pid] = rng.choice([k for k, a in alts.items() if not a.get("adskilt")])
        for _ in range(6):
            ks = forslag.konflikter(d, {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()})
            if not ks:
                break
            for k in ks:
                for h in k["hvem"]:
                    if h.startswith("G"):
                        svar[h] = p["forvalg"].get(h) or list(p["alternativer"][h])[0]
        ud.append(svar)
    return ud


def _planer_til_test():
    planer = [_forslag()[1]]
    rigtig = HER / "plan.forslag.json"
    if rigtig.exists():
        planer.append(_json.loads(rigtig.read_text(encoding="utf-8")))
    return planer


@pytest.mark.skipif(not _shutil.which("node"), reason="node findes ikke på maskinen")
def test_arkets_konfliktberegning_er_den_samme_som_fletningens(tmp_path):
    for p in _planer_til_test():
        d = forslag.konfliktdata(p)
        valg = _tilfaeldige_valg(p, 150) + [{}] + [
            {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in s.items()} for s in _reparerede_svar(p, 30)]
        py = [[forslag.konflikter(d, v), forslag.afgjorte(d, v), forslag.faste_advarsler(d, v)] for v in valg]
        js_fil = tmp_path / "k.js"
        js_fil.write_text(forslag.JS_KONFLIKT + "\nconst D = " + _json.dumps(d, ensure_ascii=False) +
                          ";\nconst V = " + _json.dumps(valg, ensure_ascii=False) +
                          ";\nprocess.stdout.write(JSON.stringify(V.map(v => [konflikter(D, v), afgjorte(D, v), fasteAdvarsler(D, v)])));\n", encoding="utf-8")
        ud = _subprocess.run(["node", str(js_fil)], capture_output=True, text=True, check=True).stdout
        assert _json.loads(ud) == _json.loads(_json.dumps(py, ensure_ascii=False))
        assert any(x[0] for x in py) and any(x[1] for x in py)  # testen rammer konflikter og afgjorte grupper


def test_konfliktreglen_passer_med_den_faerdige_plan():
    """Hvor regel og plan er enige: ingen konflikt ⇒ planen har ingen to sider med samme navn og slags."""
    for p in _planer_til_test():
        # Navnereglen testes her uden de faste rettelser (de har deres egne tests).
        p = {k: v for k, v in p.items() if k not in ("faste_rettelser", "faste_hoerer_under")}
        sha = forslag.plan_sha(p)
        d = forslag.konfliktdata(p)
        godkendt = 0
        tilf = []
        for v in _tilfaeldige_valg(p, 200, frø=7):
            s_ = {pid: (x if x["svar"] == "delvis" else x["svar"]) for pid, x in v.items() if pid[0] != "H"}
            s_.update({pid: {"svar": "nej"} for pid in p["aabne"] if pid[0] == "H"})
            tilf.append(s_)
        for svar in tilf + _reparerede_svar(p, 40):
            valg = {pid: (x if isinstance(x, dict) else {"svar": x}) for pid, x in svar.items()}
            try:
                plan, _ = forslag.flet(p, sha, {"version": 1, "kilde_hash": p["kilde_hash"],
                                                "plan_forslag_sha256": sha, "svar": svar})
            except forslag.FletFejl:
                continue
            # Godkendt plan ⇒ reglen fandt ingen konflikt, og planen har ingen to sider med samme navn og slags.
            assert not forslag.konflikter(d, valg)
            navne = [(forslag.navn_ens(o["navn"]), o["slags"]) for o in plan["saet"] + plan["opret"]]
            assert len(navne) == len(set(navne))
            godkendt += 1
        assert godkendt >= 40  # mindst de reparerede svarsæt godkendes


def test_arket_har_konfliktdata_og_advarer_ved_gem():
    f, p, sha = _forslag()
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH, "plan_sha": sha})
    d = _json.loads(re.search(r"<script type=application/json id=konflikt>(.*?)</script>", html).group(1))
    assert d == _json.loads(_json.dumps(forslag.konfliktdata(p), ensure_ascii=False))
    assert "id=konflikter" in html and "fletningen vil afvise dem" in html and "function konflikter(" in html



# ---------- et »ja« til samme gods afgør de berørte grupper ----------

def test_s_ja_afgoer_gruppen_i_fletningen_og_nej_kraever_den_igen():
    f = forslag.byg_forslag(data([(146, "Aschau", 6), (406, "Aschau ved Altenhof (1782)")]))
    p = f.plan("db", KH)
    g8 = f"G{gruppe_med(f, 406).nr}"
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S")
    assert g8 in p["aabne"]
    d = forslag.konfliktdata(p)
    assert forslag.afgjorte(d, {s_id: {"svar": "ja"}}) == {g8: [s_id, f"G{gruppe_med(f, 146).nr}"]}
    plan, opsum = _flet(f, {s_id: "ja"})  # G8 mangler: afgjort af S
    assert {"fra": 406, "til": 146, "gruppe": s_id} in plan["sammenlaeg"]
    assert not any(o["estate"] == 406 for o in plan["saet"])
    plan2, opsum2 = _flet(f, {s_id: "ja", g8: "B"})  # gammelt svar ignoreres
    assert plan2["sammenlaeg"] == plan["sammenlaeg"] and any("ignoreret: " + g8 in l for l in opsum2)
    with pytest.raises(forslag.FletFejl, match=f"{g8}: mangler svar"):
        _flet(f, {s_id: "nej"})
    assert forslag.afgjorte(d, {s_id: {"svar": "nej"}}) == {}


def test_s_ja_afgoer_ikke_en_gruppe_med_kopier():
    f = forslag.byg_forslag(data([(88, "Lundegaard", 3), (75, "Lundsgaard med Filipsborg")]))
    p = f.plan("db", KH)
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S")
    g = f"G{gruppe_med(f, 75).nr}"
    assert g in p["poster"][s_id]["grupper"][1:]
    assert g not in forslag.afgjorte(forslag.konfliktdata(p), {s_id: {"svar": "ja"}})


def test_arket_har_spoergsmaalet_inde_i_gruppen_og_foer_den():
    f = forslag.byg_forslag(data([(146, "Aschau", 6), (406, "Aschau ved Altenhof (1782)")]))
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    s_id = f.sammenhaenge[0].nr
    g8 = f"G{gruppe_med(f, 406).nr}"
    assert f'name="{s_id}~{g8}"' in html and f'data-spejl="{s_id}"' in html
    assert html.index(f'id="{s_id}"') < html.index(f'id="{g8}"')
    assert "Svar først på, om grupperne er samme gods" in html
    assert "function afgjorte(" in forslag.JS_KONFLIKT



# ---------- »del op i flere godser« ----------

FIDEI = [(395, "Fideikommisgodserne Varste-Polle og Koppel"), (182, "Koppel", 2), (180, "Varste")]


def test_del_forslag_fra_navnet_uden_ejerskabsform():
    f = forslag.byg_forslag(data(FIDEI))
    g = gruppe_med(f, 395)
    assert g.dele_forslag == [{"navn": "Varste-Polle", "slags": "gård", "maal": "ny"},
                              {"navn": "Koppel", "slags": "gård", "maal": f"G{gruppe_med(f, 182).nr}"}]


def test_del_op_omdoeber_og_kopierer_til_eksisterende_gruppe():
    f = forslag.byg_forslag(data(FIDEI))
    g, koppel = gruppe_med(f, 395), gruppe_med(f, 182)
    p = f.plan("db", KH)
    dele = [{"navn": "Varste-Polle", "slags": "gård", "maal": "ny"},
            {"navn": "Koppel", "slags": "gård", "maal": f"G{koppel.nr}"}]
    plan, opsum = _flet(f, _alle_aabne(f, p, **{f"G{g.nr}": {"svar": "del", "dele": dele}}))
    assert {"estate": 395, "navn": "Varste-Polle", "slags": "gård", "gruppe": g.nr} in plan["saet"]
    assert {"relation": 39500, "til": 182, "citat": "Fideikommisgodserne Varste-Polle og Koppel",
            "gruppe": g.nr} in plan["kopier"]
    assert any("delt op i 2" in l for l in opsum)


def test_del_op_med_to_nye_sider():
    f = forslag.byg_forslag(data(FIDEI))
    g = gruppe_med(f, 395)
    p = f.plan("db", KH)
    dele = [{"navn": "Varste-Polle", "slags": "gård", "maal": "ny"}, {"navn": "Nykoppel", "slags": None, "maal": "ny"}]
    plan, _ = _flet(f, _alle_aabne(f, p, **{f"G{g.nr}": {"svar": "del", "dele": dele}}))
    assert {"noegle": f"ny:G{g.nr}:Nykoppel", "navn": "Nykoppel", "slags": None, "gruppe": g.nr} in plan["opret"]
    assert {"relation": 39500, "til": f"ny:G{g.nr}:Nykoppel", "citat": "Fideikommisgodserne Varste-Polle og Koppel",
            "gruppe": g.nr} in plan["kopier"]


def test_del_op_del_1_til_eksisterende_laegger_raekken_ind():
    f = forslag.byg_forslag(data(FIDEI))
    g, varste = gruppe_med(f, 395), gruppe_med(f, 180)
    p = f.plan("db", KH)
    dele = [{"navn": "Varste", "slags": "gård", "maal": f"G{varste.nr}"},
            {"navn": "Koppel", "slags": "gård", "maal": f"G{gruppe_med(f, 182).nr}"}]
    plan, _ = _flet(f, _alle_aabne(f, p, **{f"G{g.nr}": {"svar": "del", "dele": dele}}))
    assert {"fra": 395, "til": 180, "gruppe": g.nr} in plan["sammenlaeg"]
    assert not any(o["estate"] == 395 for o in plan["saet"])


@pytest.mark.parametrize("dele, tekst", [
    ([{"navn": "Varste-Polle", "slags": "gård", "maal": "ny"}], "mindst to"),
    ([{"navn": "Varste-Polle", "slags": "gård", "maal": "ny"}, {"navn": "Koppel", "slags": "gård", "maal": "G999"}],
     "ukendt mål"),
    ([{"navn": "Varste-Polle", "slags": "gård", "maal": "ny"}, {"navn": "", "slags": "gård", "maal": "ny"}],
     "navnet mangler"),
    ([{"navn": "Varste (1700)", "slags": "gård", "maal": "ny"}, {"navn": "Koppel", "slags": "gård", "maal": "ny"}],
     "årstal"),
    ([{"navn": "Varste-Polle", "slags": "hus", "maal": "ny"}, {"navn": "Koppel", "slags": "gård", "maal": "ny"}],
     "ukendt slags"),
    ([{"navn": "Varste-Polle", "slags": "gård", "maal": "ny"}, {"navn": "Koppel", "slags": "gård", "maal": "SELV"}],
     "gruppen selv"),
])
def test_del_op_ugyldigt_afvises(dele, tekst):
    f = forslag.byg_forslag(data(FIDEI))
    g = gruppe_med(f, 395)
    p = f.plan("db", KH)
    dele = [dict(d, maal=f"G{g.nr}" if d["maal"] == "SELV" else d["maal"]) for d in dele]
    with pytest.raises(forslag.FletFejl, match=tekst):
        _flet(f, _alle_aabne(f, p, **{f"G{g.nr}": {"svar": "del", "dele": dele}}))


def test_del_op_til_afgjort_gruppe_afvises():
    f = forslag.byg_forslag(data([(146, "Aschau", 6), (406, "Aschau ved Altenhof (1782)"),
                                  (395, "Holm og Aschau ved Altenhof")]))
    p = f.plan("db", KH)
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S" and
                f"G{gruppe_med(f, 406).nr}" in x["grupper"])
    g = gruppe_med(f, 395)
    dele = [{"navn": "Holm", "slags": "gård", "maal": "ny"},
            {"navn": "Aschau", "slags": "gård", "maal": f"G{gruppe_med(f, 406).nr}"}]
    with pytest.raises(forslag.FletFejl, match="peg på"):
        _flet(f, _alle_aabne(f, p, **{s_id: "ja", f"G{g.nr}": {"svar": "del", "dele": dele}}))


def test_del_op_navnekonflikt_vises_i_reglen():
    f = forslag.byg_forslag(data(FIDEI))
    p = f.plan("db", KH)
    g = gruppe_med(f, 395)
    v = {f"G{g.nr}": {"svar": "del", "dele": [{"navn": "Koppel", "slags": "gård", "maal": "ny"},
                                               {"navn": "X", "slags": "gård", "maal": "ny"}]}}
    ks = forslag.konflikter(forslag.konfliktdata(p), v)
    assert any(k["navn"] == "Koppel" for k in ks)



# ---------- »samme gods som en anden gruppe« ----------

def _sogn_data():
    d = data([(157, "Kaltenhof", 1, "1750-1780"), (351, "Dänischenhagen Sogn (til 1780)", 1, "-1780"),
              (5, "Wittenberg", 2)], udgave={157: "DAA 1939", 351: "DAA 1939"})
    d["samme_ejer"] = [[35100, 157, 15700, False], [15700, 351, 35100, False]]
    return d


def test_samme_gods_laegger_raekken_ind_med_citat_og_hint():
    f = forslag.byg_forslag(_sogn_data())
    g69, g154 = gruppe_med(f, 351), gruppe_med(f, 157)
    assert g69.samme_hint == [[f"G{g154.nr}", "Kaltenhof"]] and not gruppe_med(f, 5).samme_hint
    p = f.plan("db", KH)
    plan, opsum = _flet(f, _alle_aabne(f, p, **{f"G{g69.nr}": {"svar": "samme", "maal": f"G{g154.nr}"}}))
    assert {"fra": 351, "til": 157, "gruppe": g69.nr} in plan["sammenlaeg"]
    assert not any(o["estate"] == 351 for o in plan["saet"])  # navnet gemmes som citat af sammenlægningen
    assert any("samme gods som" in l for l in opsum)
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert "Mulig rigtig gård" in html and 'value="samme"' in html and "slet ikke et gods" in html


def test_samme_gods_kaede_og_snapshot_afvises():
    f = forslag.byg_forslag(_sogn_data())
    g69, g154, g5 = gruppe_med(f, 351), gruppe_med(f, 157), gruppe_med(f, 5)
    p = f.plan("db", KH)
    with pytest.raises(forslag.FletFejl, match="lægges selv ind i"):
        _flet(f, _alle_aabne(f, p, **{f"G{g69.nr}": {"svar": "samme", "maal": f"G{g154.nr}"},
                                      f"G{g154.nr}": {"svar": "samme", "maal": f"G{g5.nr}"}}))
    with pytest.raises(forslag.FletFejl, match="sig selv"):
        _flet(f, _alle_aabne(f, p, **{f"G{g69.nr}": {"svar": "samme", "maal": f"G{g69.nr}"}}))
    d = _sogn_data()
    d["snapshots"] = [351]
    f = forslag.byg_forslag(d)
    p = f.plan("db", KH)
    with pytest.raises(forslag.FletFejl, match="slettede ejerforhold"):
        _flet(f, _alle_aabne(f, p, **{f"G{gruppe_med(f, 351).nr}": {"svar": "samme",
                                                                     "maal": f"G{gruppe_med(f, 157).nr}"}}))


def test_raekke_uden_ejerforhold_beholder_bogens_navn():
    f = forslag.byg_forslag(data([(360, "Kain (1690)", 0)]))
    g = gruppe_med(f, 360)
    assert {a.ops["saet"][0]["navn"] for a in g.alternativer.values()} == {"Kain (1690)"}
    assert any("ingen ejerforhold" in t for t in g.info)
    p = f.plan("db", KH)
    with pytest.raises(forslag.FletFejl, match="ingen ejerforhold"):
        _flet(f, _alle_aabne(f, p, **{f"G{g.nr}": {"svar": "del", "dele": [
            {"navn": "Kain", "slags": "gård", "maal": "ny"}, {"navn": "Holm", "slags": "gård", "maal": "ny"}]}}))
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert 'data-uden-ejer="Kain (1690)"' in html



# ---------- »ikke et gods (skjules)« ----------

IKKE = [(251, "Forlening af Preetz Kloster (1399)"),
        (230, "Skænkede o. 1240-45 (sammen med hustru X) et stykke jord til Bredenberg Sogn — bortgivet, ikke i eje."),
        (237, "andel af Ziesendorf (forlenet 1397)"), (84, "Ziesendorf", 3), (5, "Wittenberg", 2),
        (64, "Wittenberg med Ziesendorf")]


def test_ikke_gods_hint_og_aldrig_forvalgt():
    f = forslag.byg_forslag(data(IKKE))
    for eid in (251, 230, 237):
        g = gruppe_med(f, eid)
        assert g.ikke_hint and g.forvalg != "ikke" and "ikke" not in g.alternativer
    assert not gruppe_med(f, 84).ikke_hint and not gruppe_med(f, 5).ikke_hint
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert "Forslag: Ikke et gods" in html and 'value="ikke"' in html and "Ikke et gods (skjules)" in html
    assert not re.search(r'value="ikke" checked', html)


def test_ikke_gods_saetter_slags_og_beholder_navn():
    f = forslag.byg_forslag(data(IKKE))
    p = f.plan("db", KH)
    g90, g230 = gruppe_med(f, 251), gruppe_med(f, 230)
    plan, opsum = _flet(f, _alle_aabne(f, p, **{f"G{g90.nr}": "ikke", f"G{g230.nr}": "ikke"}))
    for g, eid in ((g90, 251), (g230, 230)):
        assert {"estate": eid, "navn": f.raekker[eid]["navn"], "slags": "ikke_gods", "gruppe": g.nr} in plan["saet"]
    assert not any(o["fra"] in (251, 230) or o["til"] in (251, 230) for o in plan["sammenlaeg"])
    assert any("ikke et gods" in l for l in opsum)


def test_ikke_gods_kan_ikke_vaere_maal():
    f = forslag.byg_forslag(data(IKKE))
    p = f.plan("db", KH)
    g84, g64, g237 = f"G{gruppe_med(f, 84).nr}", f"G{gruppe_med(f, 64).nr}", f"G{gruppe_med(f, 237).nr}"
    # kopien fra »Wittenberg med Ziesendorf« peger på Ziesendorf
    with pytest.raises(forslag.FletFejl, match="ikke et gods"):
        _flet(f, _alle_aabne(f, p, **{g84: "ikke"}))
    with pytest.raises(forslag.FletFejl, match="ikke et gods"):
        _flet(f, _alle_aabne(f, p, **{g84: "ikke", g64: _kode(gruppe_med(f, 64), pred=lambda a: not a.ops["kopier"]),
                                      g237: {"svar": "samme", "maal": g84}}))
    d = forslag.konfliktdata(p)
    assert forslag.konflikter(d, {g237: {"svar": "ikke"}}) == []  # skjulte rækker kolliderer ikke


def test_ikke_gods_mod_s_ja_afvises():
    f = forslag.byg_forslag(data([(84, "Ziesendorf", 3), (237, "andel af Ziesendorf (forlenet 1397)")]))
    p = f.plan("db", KH)
    s_id = next((pid for pid, x in p["poster"].items() if x["type"] == "S"), None)
    if s_id is None:
        pytest.skip("intet S-spørgsmål i fixturen")
    g = p["poster"][s_id]["grupper"][1]
    with pytest.raises(forslag.FletFejl, match="ikke et gods"):
        _flet(f, _alle_aabne(f, p, **{s_id: "ja", g: "ikke"}))


# ---------- embeder og forleninger (projektejeren 29/11) ----------

def test_embede_i_parentes_giver_ikke_gods_hint_og_forklaring():
    f = forslag.byg_forslag(data([(245, "Glambæk (Høvedsmand)"), (5, "Wittenberg")]))
    g = gruppe_med(f, 245)
    assert g.ikke_hint and g.forvalg is None
    assert any("»Høvedsmand« er et embede" in t for t in g.info)
    assert not any("Høvedsmand« er et sted" in t for t in g.info)
    for navn in ("Bibow (pantegods)", "Tielenburg (havde i Pant)", "X (Lensmand)", "Y (Amtmann)", "Z (Vogt)",
                 "Fogderiet Tørning (i Pant, sammen med Hr. Claus)", "W (Lehen 1400)"):
        assert gruppe_med(forslag.byg_forslag(data([(1, navn)])), 1).ikke_hint, navn
    assert not gruppe_med(forslag.byg_forslag(data([(1, "Panker")])), 1).ikke_hint


def test_mulig_rigtig_gaard_foreslaar_ikke_et_embede():
    d = data([(351, "Dänischenhagen Sogn (til 1780)"), (246, "Fogderiet Tørning (i Pant)"), (157, "Kaltenhof")],
             udgave={351: "DAA 1939", 246: "DAA 1939", 157: "DAA 1939"})
    d["samme_ejer"] = [[35100, 246, 24600, False], [35100, 157, 15700, False]]
    f = forslag.byg_forslag(d)
    assert gruppe_med(f, 351).samme_hint == [[f"G{gruppe_med(f, 157).nr}", "Kaltenhof"]]


def test_ikke_gods_hint_kun_naar_alle_raekker_lyder_saadan():
    f = forslag.byg_forslag(data([(114, "Bibow"), (286, "Bibow (pantegods)")]))
    assert not gruppe_med(f, 114).ikke_hint



# ---------- »fordel rækkerne« og eget navn med sted ----------

def _gottesgabe():
    d = data([(90, "Gottesgabe", 2), (120, "Gottesgabe (Sterdebølgaard)"), (334, "Gottesgabe (solgt 1708)"),
              (348, "Gottesgabe (Kappel Herred)"), (322, "Gottesgabe ved Bredsted (bygget af ham 1688)")])
    for e in d["estates"]:
        if e["id"] == 90:
            e.update(sted_id=436, sted="Kappel S., Lolland Sønder H.")
        if e["id"] == 120:
            e.update(sted_id=453, sted="Bordelum S., Nordfriesland Kr.")
    return d


def test_region_til_stednavn():
    assert forslag.region("Kappel S., Lolland Sønder H.") == "Lolland"
    assert forslag.region("Bordelum S., Nordfriesland Kr.") == "Nordfrisland"
    assert forslag.region("Göhl S., Oldenburg Kr.") == "Oldenburg"
    assert forslag.region(None) == ""


def test_sidenavn_med_sted():
    assert forslag.sidenavn_fejl("Gottesgabe (Lolland)") is None
    assert forslag.sidenavn_fejl("Gottesgabe") is None
    assert "årstal" in forslag.sidenavn_fejl("Gottesgabe (1688)")
    assert "til" in forslag.sidenavn_fejl("til Gottesgabe")
    assert forslag.sidenavn_fejl("Gottesgabe ved Bredsted (Lolland)")


def test_gottesgabe_fordeles_og_faar_stednavne():
    f = forslag.byg_forslag(_gottesgabe())
    g115, g116 = gruppe_med(f, 90), gruppe_med(f, 322)
    assert sorted(g115.medlemmer) == [90, 120, 334, 348] and g115.overlever == 90
    p = f.plan("db", KH)
    svar = _alle_aabne(f, p, **{
        f"G{g115.nr}": {"svar": "fordel", "navn": "Gottesgabe (Lolland)",
                        "raekker": {"90": {"maal": "her"}, "334": {"maal": "her"}, "348": {"maal": "her"},
                                    "120": {"maal": f"G{g116.nr}"}}},
        f"G{g116.nr}": {"svar": _kode(g116, "Gottesgabe"), "navn": "Gottesgabe (Nordfrisland)"}})
    plan, opsum = _flet(f, svar)
    fra = {o["fra"]: o["til"] for o in plan["sammenlaeg"]}
    assert fra[334] == 90 and fra[348] == 90 and fra[120] == 322
    navne = {o["estate"]: o["navn"] for o in plan["saet"]}
    assert navne[90] == "Gottesgabe (Lolland)" and navne[322] == "Gottesgabe (Nordfrisland)"
    assert any("fordelt" in l for l in opsum)
    # uden stednavne: navnekonflikt mellem de to sider
    svar2 = dict(svar)
    svar2[f"G{g115.nr}"] = {k: v for k, v in svar[f"G{g115.nr}"].items() if k != "navn"}
    svar2[f"G{g116.nr}"] = _kode(g116, "Gottesgabe")
    with pytest.raises(forslag.FletFejl, match="»Gottesgabe«"):
        _flet(f, svar2)


def test_fordel_snapshot_raekke_og_overlever_afvises():
    d = _gottesgabe()
    d["snapshots"] = [90, 334]  # 90 bliver stående; 334 må ikke lægges sammen væk
    f = forslag.byg_forslag(d)
    g = gruppe_med(f, 90)
    assert g.overlever == 90
    p = f.plan("db", KH)
    raekker = {str(m): {"maal": "her"} for m in g.medlemmer}
    with pytest.raises(forslag.FletFejl, match="slettede ejerforhold"):
        _flet(f, _alle_aabne(f, p, **{f"G{g.nr}": {"svar": "fordel", "raekker": raekker}}))
    raekker["334"] = {"maal": "ny", "navn": "Gottesgabe Nord", "slags": "gård"}
    raekker[str(g.overlever)] = {"maal": "ikke"}
    with pytest.raises(forslag.FletFejl, match="bliver stående"):
        _flet(f, _alle_aabne(f, p, **{f"G{g.nr}": {"svar": "fordel", "raekker": raekker}}))


def test_arket_har_fordel_eget_navn_og_stednavne():
    f = forslag.byg_forslag(_gottesgabe())
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    g115 = gruppe_med(f, 90)
    assert f'name="G{g115.nr}" value="fordel"' in html and f'data-fordel="G{g115.nr}"' in html
    assert "class=e-navn" in html and "Brug stednavne" in html
    steder = _json.loads(re.search(r"<script type=application/json id=steder>(.*?)</script>", html).group(1))
    assert steder["90"] == "Lolland" and steder["120"] == "Nordfrisland"
    g1 = gruppe_med(forslag.byg_forslag(data([(1, "Holm")])), 1)
    assert 'value="fordel"' not in forslag._valg_html("G1", g1, None, del_op=True, f=forslag.byg_forslag(data([(1, "Holm")])))


# ---------- ved navnesammenfald skal begge have sted i parentes ----------

def test_navne_kolliderer_paa_grundnavn():
    k = forslag.navne_kolliderer
    assert k("Gottesgabe", "Gottesgabe (Lolland)")
    assert k("Gottesgabe", "gottesgabe")
    assert k("Gottesgabe (Lolland)", "Gottesgabe (lolland)")
    assert not k("Gottesgabe (Lolland)", "Gottesgabe (Nordfrisland)")
    assert not k("Gottesgabe", "Gottesgave")


def test_bart_navn_mod_navn_med_sted_er_konflikt_i_regel_og_fletning():
    f = forslag.byg_forslag(_gottesgabe())
    g115, g116 = gruppe_med(f, 90), gruppe_med(f, 322)
    p = f.plan("db", KH)
    fordel = {"svar": "fordel", "raekker": {"90": {"maal": "her"}, "334": {"maal": "her"}, "348": {"maal": "her"},
                                            "120": {"maal": f"G{g116.nr}"}}}
    v = {f"G{g115.nr}": fordel, f"G{g116.nr}": {"svar": _kode(g116, "Gottesgabe"), "navn": "Gottesgabe (Nordfrisland)"}}
    ks = forslag.konflikter(forslag.konfliktdata(p), v)
    assert ks and ks[0]["navne"] == ["Gottesgabe", "Gottesgabe (Nordfrisland)"]
    with pytest.raises(forslag.FletFejl, match="skal begge have et sted i parentes"):
        _flet(f, _alle_aabne(f, p, **v))
    v[f"G{g115.nr}"] = dict(fordel, navn="Gottesgabe (Lolland)")
    assert forslag.konflikter(forslag.konfliktdata(p), v) == []


def test_modstridende_svar_forklares_med_spoergsmaal_og_rettelse():
    f = forslag.byg_forslag(_gottesgabe())
    g115, g116 = gruppe_med(f, 90), gruppe_med(f, 322)
    p = f.plan("db", KH)
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S" and f"G{g116.nr}" in x["grupper"])
    assert p["poster"][s_id]["grupper"][0] == f"G{g115.nr}"
    fordel = {"svar": "fordel", "raekker": {"90": {"maal": "her"}, "334": {"maal": "her"}, "348": {"maal": "her"},
                                            "120": {"maal": f"G{g116.nr}"}}}
    with pytest.raises(forslag.FletFejl) as e:
        _flet(f, _alle_aabne(f, p, **{s_id: "ja", f"G{g115.nr}": fordel}))
    t = " ".join(e.value.fejl)
    assert (f"{s_id} er besvaret »ja«, så gruppe {g116.nr} lægges ind i gruppe {g115.nr} — du kan ikke samtidig sende "
            f"række 120 til gruppe {g116.nr}. Svar »nej« i {s_id}") in t
    js = forslag.JS
    assert "function afgjortTekst(" in js and "function sFejl(" in js and "function visFejl(" in js
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert f'data-sfejl="{s_id}"' in html



# ---------- faste rettelser (projektejeren 29/11) ----------

FASTE = {"version": 1, "flyt": [{"relation": 9001, "til_raekke": 334,
                                 "begrundelse": "ligger i Karby S., Egernførde Kr. (DAA 2018-20)",
                                 "godkendt": "projektejeren 2026-11-29"}]}


def _gottesgabe_faste():
    d = _gottesgabe()
    pf = forslag.faste_til_plan(FASTE, d)
    return forslag.byg_forslag(d, pf), pf


def _ejers_svar(f, p, s20="nej", raekke334=None):
    g115, g116 = gruppe_med(f, 90), gruppe_med(f, 322)
    s_id = next(pid for pid, x in p["poster"].items() if x["type"] == "S" and f"G{g116.nr}" in x["grupper"])
    return _alle_aabne(f, p, **{
        s_id: s20,
        f"G{g115.nr}": {"svar": "fordel", "navn": "Gottesgabe (Lolland)", "raekker": {
            "90": {"maal": "her"}, "348": {"maal": "her"}, "120": {"maal": f"G{g116.nr}"},
            "334": raekke334 or {"maal": "ny", "navn": "Gottesgabe (Egernførde)", "slags": "gård"}}},
        f"G{g116.nr}": {"svar": _kode(g116, "Gottesgabe"), "navn": "Gottesgabe (Nordfrisland)"}})


def _flet_faste(f, svar, faste=FASTE):
    p = f.plan("db", KH)
    sha = forslag.plan_sha(p)
    return forslag.flet(p, sha, {"version": 1, "kilde_hash": KH, "plan_forslag_sha256": sha, "svar": svar}, None,
                        faste, None if faste is None else _json.dumps(faste).encode())


def test_faste_rettelse_validering_og_plan():
    f, pf = _gottesgabe_faste()
    assert pf == [{"relation": 9001, "fra": 90, "til_raekke": 334, "periode": None,
                   "sted": "Karby S., Egernførde Kr.", "godkendt": "projektejeren 2026-11-29"}]
    assert "Hinrich" not in _json.dumps(f.plan("db", KH))  # begrundelsens tekst kommer ikke i planen
    with pytest.raises(forslag.PlanFejl, match="findes ikke"):
        forslag.faste_til_plan({"version": 1, "flyt": [dict(FASTE["flyt"][0], relation=1)]}, _gottesgabe())
    with pytest.raises(forslag.PlanFejl, match="allerede"):
        forslag.faste_til_plan({"version": 1, "flyt": [dict(FASTE["flyt"][0], til_raekke=90)]}, _gottesgabe())
    with pytest.raises(forslag.PlanFejl):
        forslag.faste_til_plan({"version": 1, "flyt": [{"relation": 9001}]}, _gottesgabe())


def test_gottesgabe_tre_godser_som_ejeren_svarer():
    f, _ = _gottesgabe_faste()
    p = f.plan("db", KH)
    svar = _ejers_svar(f, p)
    valg = {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()}
    d = forslag.konfliktdata(p)
    assert forslag.konflikter(d, valg) == [] and forslag.faste_advarsler(d, valg) == []
    plan, _ = _flet_faste(f, svar)
    fra = {o["fra"]: o["til"] for o in plan["sammenlaeg"]}
    assert fra.get(348) == 90 and fra.get(120) == 322 and 334 not in fra
    navne = {o["estate"]: o["navn"] for o in plan["saet"]}
    assert navne[90] == "Gottesgabe (Lolland)" and navne[322] == "Gottesgabe (Nordfrisland)"
    assert navne[334] == "Gottesgabe (Egernførde)"
    assert {"relation": 9001, "til": 334, "gruppe": "fast"} in plan["flyt"]
    assert "faste_rettelser_sha256" in plan["grundlag"]


def test_faste_rettelse_mod_svar_der_samler_raekkerne():
    f, _ = _gottesgabe_faste()
    p = f.plan("db", KH)
    d = forslag.konfliktdata(p)
    svar = _ejers_svar(f, p, raekke334={"maal": "her"})
    valg = {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()}
    assert forslag.faste_advarsler(d, valg) == [{"relation": 9001, "fejl": "samme_side", "side": 90}]
    with pytest.raises(forslag.FletFejl, match="samme side"):
        _flet_faste(f, svar)
    svar = _ejers_svar(f, p, raekke334={"maal": "ikke"})
    valg = {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()}
    assert forslag.faste_advarsler(d, valg)[0]["fejl"] == "ikke"
    with pytest.raises(forslag.FletFejl, match="ikke et gods"):
        _flet_faste(f, svar)


def test_faste_fil_skal_passe_med_forslaget():
    f, _ = _gottesgabe_faste()
    p = f.plan("db", KH)
    svar = _ejers_svar(f, p)
    with pytest.raises(forslag.FletFejl, match="mangler"):
        _flet_faste(f, svar, faste=None)
    with pytest.raises(forslag.FletFejl, match="passer ikke"):
        _flet_faste(f, svar, faste={"version": 1, "flyt": [dict(FASTE["flyt"][0], til_raekke=348)]})


def test_arket_viser_fast_rettelse_og_sted_til_maalet():
    f, _ = _gottesgabe_faste()
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert "Fast rettelse: ejerforhold 9001" in html and "ved Egernførde" in html
    steder = _json.loads(re.search(r"<script type=application/json id=steder>(.*?)</script>", html).group(1))
    assert steder["334"] == "Egernførde"
    assert "function fasteAdvarsler(" in forslag.JS_KONFLIKT and "data-fast" in html



# ---------- »Fordel« og »Samme« beholder kopierne til »med …«-gårdene ----------

def _lundsgaard():
    return forslag.byg_forslag(data([(75, "Lundsgaard med Filipsborg"), (315, "Lundsgaard (forpagtet 1700)"),
                                     (346, "Lundsgaard (1736)"), (88, "Lundegaard"),
                                     (316, "Philipsburg i Angel (forpagtet 1700)")]))


def test_g189_fordel_beholder_kopien_til_philipsburg():
    f = _lundsgaard()
    g189, g188, g215 = gruppe_med(f, 75), gruppe_med(f, 88), gruppe_med(f, 316)
    assert g189.overlever == 75 and sorted(g189.medlemmer) == [75, 315, 346]
    assert g189.kopidele and g189.kopidele[0]["del"] == "Filipsborg"
    assert f"G{g215.nr}" in g189.kopidele[0]["muligheder"] and g189.kopidele[0]["forslag"] is None
    p = f.plan("db", KH)
    s_id = next((pid for pid, x in p["poster"].items() if x["type"] == "S" and f"G{g189.nr}" in x["grupper"]), None)
    svar = {f"G{g189.nr}": {"svar": "fordel", "raekker": {"75": {"maal": "her"}, "315": {"maal": "her"},
                                                         "346": {"maal": f"G{g188.nr}"}},
                            "kopier": [{"maal": f"G{g215.nr}"}]}}
    if s_id:
        svar[s_id] = "nej"
    plan, _ = _flet(f, _alle_aabne(f, p, **svar))
    fra = {o["fra"]: o["til"] for o in plan["sammenlaeg"]}
    assert fra[315] == 75 and fra[346] == 88
    assert {"relation": 7500, "til": 316, "citat": "Lundsgaard med Filipsborg", "gruppe": g189.nr} in plan["kopier"]
    assert {o["estate"]: o["navn"] for o in plan["saet"]}[75] == "Lundsgaard"
    # uden kopivalg afvises svaret (gruppens kopivalg er i tvivl)
    svar[f"G{g189.nr}"] = {k: v for k, v in svar[f"G{g189.nr}"].items() if k != "kopier"}
    with pytest.raises(forslag.FletFejl, match="kopieres"):
        _flet(f, _alle_aabne(f, p, **svar))


def test_samme_beholder_kopien_og_ingen_kopi_kan_vaelges():
    f = _lundsgaard()
    g189, g188, g215 = gruppe_med(f, 75), gruppe_med(f, 88), gruppe_med(f, 316)
    p = f.plan("db", KH)
    plan, _ = _flet(f, _alle_aabne(f, p, **{f"G{g189.nr}": {"svar": "samme", "maal": f"G{g188.nr}",
                                                           "kopier": [{"maal": "ny"}]}}))
    assert {o["fra"] for o in plan["sammenlaeg"] if o["til"] == 88} >= {75, 315, 346}
    assert any(o["noegle"] == f"ny:G{g189.nr}:Filipsborg" for o in plan["opret"])
    assert {"relation": 7500, "til": f"ny:G{g189.nr}:Filipsborg", "citat": "Lundsgaard med Filipsborg",
            "gruppe": g189.nr} in plan["kopier"]
    plan, _ = _flet(f, _alle_aabne(f, p, **{f"G{g189.nr}": {"svar": "samme", "maal": f"G{g188.nr}",
                                                           "kopier": [{"maal": "ingen"}]}}))
    assert not any(o["relation"] == 7500 for o in plan["kopier"])
    with pytest.raises(forslag.FletFejl, match="kopi 1"):
        _flet(f, _alle_aabne(f, p, **{f"G{g189.nr}": {"svar": "samme", "maal": f"G{g188.nr}",
                                                     "kopier": [{"maal": "G999"}]}}))


def test_fordel_raekke_sendt_vaek_giver_ingen_kopi():
    f = _lundsgaard()
    g189, g188, g215 = gruppe_med(f, 75), gruppe_med(f, 88), gruppe_med(f, 316)
    p = f.plan("db", KH)
    fa = forslag.fordel_alt(p["poster"], f"G{g189.nr}", {"svar": "fordel", "raekker": {
        "75": {"maal": "her"}, "315": {"maal": "her"}, "346": {"maal": "her"}}, "kopier": [{"maal": f"G{g215.nr}"}]})
    assert fa["kopier"] == [[7500, 316, "Lundsgaard med Filipsborg"]]
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert "class=k-valg" in html and "— vælg —" in html


def test_fordel_siger_til_naar_med_kopien_udelades():
    f = forslag.byg_forslag(data([(5, "Wittenberg", 3), (64, "Wittenberg med Tresdorf"), (6, "Tresdorf")]))
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert re.search(r'class=frad data-r="64"[^>]*data-med="Tresdorf"', html)
    assert "laves kopien til " in forslag.JS


def test_taastrup_samme_som_christianssaede_og_n1_samler_aalstrup():
    f = forslag.byg_forslag(data([(171, "Christianssæde med Pederstrup, Aalstrup og Frihedsminde"),
                                  (367, "Pederstrup med Skjelstofte (1725)"), (369, "Taastrup og Aalstrup (1728)")]))
    g48, g271 = gruppe_med(f, 171), gruppe_med(f, 369)
    assert g48.forvalg == "A"
    assert [kd["del"] for kd in g271.kopidele] == ["Aalstrup"] and "ny" in g271.kopidele[0]["muligheder"]
    n1 = next(q for q in f.nye if "Aalstrup" in q.tekst)
    p = f.plan("db", KH)
    assert set(p["poster"][n1.nr]["noegler"].values()) == {f"ny:G{g48.nr}:Aalstrup", f"ny:G{g271.nr}:Aalstrup"}
    svar = _alle_aabne(f, p, **{f"G{g271.nr}": {"svar": "samme", "maal": f"G{g48.nr}", "kopier": [{"maal": "ny"}]},
                                n1.nr: "ja"})
    valg = {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()}
    assert forslag.konflikter(forslag.konfliktdata(p), valg) == []
    plan, _ = _flet(f, svar)
    assert {"fra": 369, "til": 171, "gruppe": g271.nr} in plan["sammenlaeg"]
    aal = [o for o in plan["opret"] if o["navn"] == "Aalstrup"]
    assert aal == [{"noegle": "ny:Aalstrup", "navn": "Aalstrup", "slags": "gård", "gruppe": g48.nr}]
    kop = {(o["relation"], o["citat"]) for o in plan["kopier"] if o["til"] == "ny:Aalstrup"}
    assert kop == {(17100, "Christianssæde med Pederstrup, Aalstrup og Frihedsminde"),
                   (36900, "Taastrup og Aalstrup (1728)")}
    # uden N1 = ja: to nye »Aalstrup« er en navnekonflikt
    with pytest.raises(forslag.FletFejl, match="Aalstrup"):
        _flet(f, dict(svar, **{n1.nr: "nej"}))


def test_ny_gaard_fra_kopi_mod_eksisterende_side_peger_paa_gruppen():
    f = forslag.byg_forslag(data([(408, "Aakær og Dybvad (1802 Medejer)"), (162, "Dybvad"), (161, "Holm")]))
    g2, g67 = gruppe_med(f, 408), gruppe_med(f, 162)
    p = f.plan("db", KH)
    kd = p["poster"][f"G{g2.nr}"]["kopidele"]
    assert kd and kd[0]["del"] == "Dybvad"
    # »Samme« ind i Holm med kopien til en ny gård »Dybvad« — den findes allerede som gruppe
    v = {f"G{g2.nr}": {"svar": "samme", "maal": f"G{gruppe_med(f, 161).nr}", "kopier": [{"maal": "ny"}]}}
    ks = forslag.konflikter(forslag.konfliktdata(p), v)
    k = next(x for x in ks if x["navn"] == "Dybvad")
    assert k["nye"] == [f"G{g2.nr}"] and k["eksisterende"] == [f"G{g67.nr}"]
    assert forslag.konflikt_tekst(k) == (f"Den nye gård »Dybvad« fra kopien i gruppe {g2.nr} hedder det samme som "
                                         f"gruppe {g67.nr}. Er det samme gård, så vælg »gruppe {g67.nr}« som mål for "
                                         f"kopien; ellers vælg »ingen kopi«.")


# ---------- faste »hører under« (grevskabet Christianssæde) ----------

CITAT_CS = ("grevskabet Christiansborg (senere Christianssæde) (25. juli 1729‑†, oprettet af Lungholm (købt 1723), "
            "Pederstrup med Skelstofte (købt 1725), Taastrup (købt 1728) og Aalstrup (købt 1728))")
_FAST_HU = {"majorat": 170, "periode": "1729-1924", "kilde": "DAA 2018-20", "citat": CITAT_CS,
            "begrundelse": "DAA 2018-20 (person 515 og 395)", "godkendt": "projektejeren 2026-11-29"}
FASTE_HU = {"version": 1, "flyt": [], "hoerer_under": [dict(_FAST_HU, gaard=368), dict(_FAST_HU, gaard=367),
                                                       dict(_FAST_HU, gaard_ny="Aalstrup")]}


def _cs():
    d = data([(170, "grevskabet Christianssæde", 2), (171, "Christianssæde med Pederstrup, Aalstrup og Frihedsminde"),
              (367, "Pederstrup med Skjelstofte (1725)"), (368, "Lungholm (1727)"), (369, "Taastrup og Aalstrup (1728)")])
    f = forslag.byg_forslag(d, forslag.faste_til_plan(FASTE_HU, d), forslag.faste_hu_til_plan(FASTE_HU, d))
    return f


def _cs_svar(f, p, **over):
    g48, g271 = gruppe_med(f, 171), gruppe_med(f, 369)
    n1 = next(q.nr for q in f.nye if "Aalstrup" in q.tekst)
    return _alle_aabne(f, p, **{f"G{g48.nr}": "A", n1: "ja",
                                f"G{g271.nr}": {"svar": "samme", "maal": f"G{g48.nr}", "kopier": [{"maal": "ny"}]},
                                **over})


def test_faste_hoerer_under_giver_tre_relationer_med_citat():
    f = _cs()
    p = f.plan("db", KH)
    assert len(p["faste_hoerer_under"]) == 3 and "begrundelse" not in _json.dumps(p["faste_hoerer_under"])
    svar = _cs_svar(f, p)
    valg = {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()}
    assert forslag.faste_advarsler(forslag.konfliktdata(p), valg) == []
    plan, _ = _flet_faste(f, svar, faste=FASTE_HU)
    fast = [o for o in plan["hoerer_under"] if o["gruppe"] == "fast"]
    assert sorted(map(str, (o["gaard"] for o in fast))) == ["367", "368", "ny:Aalstrup"]
    assert all(o["majorat"] == 170 and o["periode"] == "1729-1924" and o["source"] == 1 and o["citat"] == CITAT_CS
               for o in fast)
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert "Fast »hører under«: Lungholm (række 368) hørte under" in html


def test_faste_hoerer_under_afvisninger():
    f = _cs()
    p = f.plan("db", KH)
    d = forslag.konfliktdata(p)
    g368, g171, g369 = f"G{gruppe_med(f, 368).nr}", gruppe_med(f, 171), f"G{gruppe_med(f, 369).nr}"
    # Lungholm skjult → ikke en gård
    svar = _cs_svar(f, p, **{g368: "ikke"})
    assert any(a["fejl"] == "ikke_gaard" for a in forslag.faste_advarsler(
        d, {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()}))
    with pytest.raises(forslag.FletFejl, match="ikke er en gård"):
        _flet_faste(f, svar, faste=FASTE_HU)
    # ingen ny Aalstrup
    uden = _kode(g171, pred=lambda a: not any(o["navn"] == "Aalstrup" for o in a.ops["opret"]))
    svar = _cs_svar(f, p, **{f"G{g171.nr}": uden, g369: {"svar": "samme", "maal": f"G{g171.nr}",
                                                         "kopier": [{"maal": "ingen"}]}})
    assert any(a["fejl"] == "mangler_ny" for a in forslag.faste_advarsler(
        d, {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()}))
    with pytest.raises(forslag.FletFejl, match="opretter ikke den gård"):
        _flet_faste(f, svar, faste=FASTE_HU)
    # majoratet skjult
    with pytest.raises(forslag.FletFejl, match="ikke er et majorat"):
        _flet_faste(f, _cs_svar(f, p, **{f"G{gruppe_med(f, 170).nr}": "ikke"}), faste=FASTE_HU)


def test_hoerer_under_foelger_majoratet_ind_i_et_andet():
    f = forslag.byg_forslag(data([(163, "grevskabet Reventlow", 3), (374, "Grevskabet Sandberg (1775)"),
                                  (169, "Sandbjerg", 2), (355, "Sandberg i Sundeved (1673)")]))
    g122, g123, g233, g232 = (gruppe_med(f, x) for x in (163, 374, 169, 355))
    p = f.plan("db", KH)
    h = next(x for x in f.hoerer if x.majorat_gruppe == g123.nr)
    s = next(x for x in f.sammenhaenge if {169, 355} <= set(x.medlemmer))
    citat = ("grevskabet Reventlow (3. okt. 1685‑†, oprettet af Sandbjerg (købt 1673) med Sottrup (købt 1674) og "
             "Snogbæk (købt 1674) (alle i Sottrup S., Nybøl H.))")
    svar = _alle_aabne(f, p, **{f"G{g123.nr}": {"svar": "samme", "maal": f"G{g122.nr}"}, s.nr: "ja",
                                h.nr: {"svar": "ja", "periode": "1685-1924", "citat": citat, "kilde": 1}})
    valg = {k: (v if isinstance(v, dict) else {"svar": v}) for k, v in svar.items()}
    assert forslag.konflikter(forslag.konfliktdata(p), valg) == []
    plan, _ = _flet(f, svar)
    fra = {o["fra"]: o["til"] for o in plan["sammenlaeg"]}
    assert fra[374] == 163
    assert fra.get(355) == 169 or fra.get(169) == 355
    side = 169 if fra.get(355) == 169 else 355
    assert {o["estate"]: o["navn"] for o in plan["saet"]}[side] == "Sandbjerg"
    assert plan["hoerer_under"] == [{"gaard": side, "majorat": 163, "periode": "1685-1924", "source": 1,
                                     "citat": citat, "gruppe": h.nr}]
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert f'data-hside="{h.nr}"' in html


# ---------- faste »hører under« under Stamhuset Frisenvold ----------

def _rigtige_faste_hu():
    fil = _json.loads((HER / "faste-rettelser.json").read_text(encoding="utf-8"))
    return {"version": 1, "flyt": [], "hoerer_under": fil["hoerer_under"]}


def test_frisenvold_faste_og_identiske_h5_h6_samles():
    d = data([(170, "grevskabet Christianssæde", 2), (171, "Christianssæde med Pederstrup, Aalstrup og Frihedsminde"),
              (367, "Pederstrup med Skjelstofte (1725)"), (368, "Lungholm (1727)"), (369, "Taastrup og Aalstrup (1728)"),
              (201, "stamhuset Frisenvold", 3, "1731‑†"), (166, "Frisenvold", 1, "1684-1703"), (358, "Friisenvold"),
              (167, "Kalø"), (359, "Løjstrup"), (204, "Brusgaard")])
    fh = _rigtige_faste_hu()
    f = forslag.byg_forslag(d, [], forslag.faste_hu_til_plan(fh, d))
    p = f.plan("db", KH)
    g255 = gruppe_med(f, 201)
    h56 = [x for x in f.hoerer if x.majorat_gruppe == g255.nr]
    assert len(h56) == 2
    s = next(x for x in f.sammenhaenge if {166, 358} <= set(x.medlemmer))
    c = "stamhuset Frisenvold (bogens ord)"
    svar = _cs_svar(f, p, **{s.nr: "ja", **{h.nr: {"svar": "ja", "periode": "1731-", "citat": c, "kilde": 1} for h in h56}})
    plan, _ = _flet_faste(f, svar, faste=fh)
    fast = sorted((str(o["gaard"]), o["majorat"], o["periode"]) for o in plan["hoerer_under"] if o["gruppe"] == "fast")
    assert fast == [("167", 201, "1731-"), ("204", 201, "1744-"), ("359", 201, "1731-"),
                    ("367", 170, "1729-1924"), ("368", 170, "1729-1924"), ("ny:Aalstrup", 170, "1729-1924")]
    # H5 og H6 peger efter S-»ja« på samme Frisenvold-side → én relation
    h = [o for o in plan["hoerer_under"] if o["gruppe"] in {x.nr for x in h56}]
    assert len(h) == 1 and h[0]["majorat"] == 201
    html = forslag.render_html(f, {"kilde_db": "db", "kilde_hash": KH})
    assert "Fast »hører under«: Kalø (række 167) hørte under Stamhuset Frisenvold" in html


def test_samme_ejer_eksakt_kraever_samme_rolle():
    # Serverens idempotens nøgles på rollen: en ejer-kopi til et gods, hvor personen er forpagter, er ikke »findes allerede«.
    eksakt = forslag.SQL_SAMME_EJER.split("json_build_array(", 1)[1].split("order by", 1)[0]
    assert re.search(r"\br2\.rolle\s*=\s*r1\.rolle\b", eksakt)

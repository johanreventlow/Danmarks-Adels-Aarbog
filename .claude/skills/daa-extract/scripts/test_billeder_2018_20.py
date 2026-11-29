"""Tests for udtræk af portrætter og billedtekster fra DAA 2018-20 (særudgaven).

Billedteksterne er kopieret fra `pdftotext -layout` af den publicerede særudgave (må læses, jf. CLAUDE.md).
"""
import hashlib
from pathlib import Path

from PIL import Image

from billeder_2018_20 import lav_varianter, parse_billedtekst, vaelg_billedtekst

S300 = """                                                Hofjægermester
                 Christian Benedictus Johan Ludvig Conrad Ferdinand greve af Reventlow
                            til Agerup, Varste og Polle og fideikomisgodset Koppel
                                                   1845-1922
                                                    (V, 106)
                                          Malet af Knud Erik Larsen
           300
6116990-DAA 2018-20_saerudgave.indd 300                                                  25/10/2023 14.07
"""

S185 = """                                Emilia Louisa Henrietta lensgrevinde de Reventlou
                                             født komtesse af Bernstorff
                                                     1766-1855
                                Gift med Cay Friedrich lensgreve de Reventlou (IV, 2)
                                                                                        185
6116990-DAA 2018-20_saerudgave.indd 185                                                  25/10/2023 14.05
"""

S279 = """                                      Hildeborg Sophie grevinde af Reventlow
                                             født komtesse af Reventlow
                                                     1804-1868
                                                       (V, 70)
                                Gift med Einert Carl Detlef greve af Reventlow (V, 56)
                                               Malet 1867 af H. Olrik
                                                                                         279
6116990-DAA 2018-20_saerudgave.indd 279                                                  25/10/2023 14.06
"""

S340 = """                                          Ellen Marie grevinde af Reventlow
                                                        født Iuel
                                                     til Hverringe
                                                       født 1929
                      Gift med Claus Detlev Frederik Ferdinand greve af Reventlow (V, 164)
                                             Malet 1983 af Gertrud Boberg
           340
6116990-DAA 2018-20_saerudgave.indd 340                                                      25/10/2023 14.08
"""

S365 = """                                                   Fra venstre:
                                                  Vicepresident
                                    Alexander Rudolph Iuel greve af Reventlow
                                                  til Hverringe
                                                    født 1987
                                                      (V, 192)
                                                     Konsulent
                                          Charlotte Benedicte Iuel Arnstedt
                                             født komtesse af Reventlow
                                                     født 1991
                                                      (V, 194)
                                                         Ph.d.
                                          Ditlev Otto Iuel greve af Reventlow
                                                       født 1988
                                                        (V, 193)
                                   Foto: Martin Mydtskov Rønne, Huset Mydtskov
                                                                                 365
6116990-DAA 2018-20_saerudgave.indd 365                                           25/10/2023 14.08
"""

S323 = """                                          Kreditforeningsdirektør
                       Eduard Vilhelm Christian Ferdinand Ludvig greve af Reventlow
                                                 1855-1928
                                                  (V, 111)
                                                 og hans nevøer
                             Eduard August greve af Reventlow, 1886-1918, (V, 147)
                               Overordentlig gesandt og befuldmægtiget minister
                    Eduard Vilhelm Sofus Kristian lensgreve af Reventlow, 1883-1963, (V, 144)
                                                                                                323
6116990-DAA 2018-20_saerudgave.indd 323                                                          25/10/2023 14.07
"""


def lille_jpeg(mappe, bredde, hoejde):
    sti = mappe / f"kilde-{bredde}x{hoejde}.jpg"
    Image.new("RGB", (bredde, hoejde), (120, 80, 40)).save(sti, "JPEG", quality=90)
    return sti


def jpeg_med_nulmaske(mappe):
    """Et sort billede med en helt gennemsigtig maske (0 = gennemsigtig i en PDF-smask)."""
    kilde = mappe / "maskeret.jpg"
    Image.new("RGB", (40, 30), (0, 0, 0)).save(kilde, "JPEG", quality=90)
    maske = mappe / "maske.png"
    Image.new("L", (40, 30), 0).save(maske)
    return kilde, maske


def test_egen_med_maler():
    r = parse_billedtekst(S300)
    assert r["klasse"] == "egen" and r["refs"] == [["V", 106]]
    assert r["kunstner"] == "Knud Erik Larsen" and (r["slags"], r["teknik"]) == ("portræt", "Maleri")
    assert r["datering"] is None


def test_titel_er_billedteksten_uden_kunstner_sidetal_og_sidefod():
    titel = parse_billedtekst(S300)["titel"]
    assert titel.startswith("Hofjægermester Christian Benedictus")
    assert titel.endswith("1845-1922 (V, 106)")
    assert "Malet" not in titel and "indd" not in titel and "300" not in titel.split()


def test_aegtefaelle_uden_egen_ref():
    r = parse_billedtekst(S185)
    assert r["klasse"] == "aegtefaelle" and r["refs"] == [] and r["aegtefaelle_anker"] == ["IV", 2]
    assert r["aegtefaelle_aar"] == [1766, 1855]
    assert r["aegtefaelle_navn"].startswith("Emilia Louisa Henrietta")


def test_egen_ref_foer_gift_med_vinder():
    r = parse_billedtekst(S279)
    assert r["klasse"] == "egen" and r["refs"] == [["V", 70]]
    assert r["aegtefaelle_anker"] is None


def test_malet_aar_bliver_datering():
    r = parse_billedtekst(S340)
    assert r["datering"] == "1983" and r["kunstner"] == "Gertrud Boberg"
    assert r["klasse"] == "aegtefaelle" and r["aegtefaelle_aar"] == [1929, None]


def test_fra_venstre_er_gruppe():
    r = parse_billedtekst(S365)
    assert r["klasse"] == "gruppe" and r["refs"] == [["V", 192], ["V", 194], ["V", 193]]
    assert (r["slags"], r["teknik"]) == ("portræt", "Fotografi") and r["kunstner"] == "Martin Mydtskov Rønne, Huset Mydtskov"


def test_flere_refs_uden_fra_venstre_er_flere():
    r = parse_billedtekst(S323)
    assert r["klasse"] == "flere" and r["refs"] == [["V", 111], ["V", 147], ["V", 144]]
    assert r["slags"] == "portræt"


def test_tom_tekst_er_uafklaret():
    r = parse_billedtekst("272")
    assert r["klasse"] == "uafklaret" and r["refs"] == [] and r["titel"] == ""


def test_varianter_opskalerer_aldrig(tmp_path):
    v = lav_varianter(lille_jpeg(tmp_path, 499, 754), None, tmp_path, "k")
    assert v["dims"]["thumb"] == [499, 754] and v["dims"]["medium"] == [499, 754]
    assert v["dims"]["large"] == [499, 754]


def test_varianter_skalerer_bredt_billede(tmp_path):
    v = lav_varianter(lille_jpeg(tmp_path, 1500, 1000), None, tmp_path, "k")
    assert v["dims"]["thumb"][0] == 500 and v["dims"]["medium"][0] == 1100 and v["dims"]["large"][0] == 1500
    assert v["filer"] == {"large": "k-large.jpg", "medium": "k-medium.jpg", "thumb": "k-thumb.jpg"}


def test_large_uden_maske_er_originalens_bytes(tmp_path):
    kilde = lille_jpeg(tmp_path, 600, 800)
    v = lav_varianter(kilde, None, tmp_path, "k")
    assert (tmp_path / v["filer"]["large"]).read_bytes() == kilde.read_bytes()


def test_smask_flades_paa_hvid(tmp_path):
    kilde, maske = jpeg_med_nulmaske(tmp_path)
    v = lav_varianter(kilde, maske, tmp_path, "k")
    r, g, b = Image.open(tmp_path / v["filer"]["large"]).convert("RGB").getpixel((0, 0))
    assert min(r, g, b) >= 250


def test_sha_og_bytes_er_large_filens(tmp_path):
    v = lav_varianter(lille_jpeg(tmp_path, 600, 800), None, tmp_path, "k")
    data = (tmp_path / v["filer"]["large"]).read_bytes()
    assert v["sha256"] == hashlib.sha256(data).hexdigest()
    assert v["bytes"]["large"] == len(data)


def test_tom_billedside_laaner_naeste_sides_tekst():
    # Opslag (s. 272-273): billedet står på venstre side, billedteksten på højre, som ikke selv har et billede.
    naeste = "Fra venstre\nChristian Detlef greve af Reventlow, 1775-1851 (V, 47)\n273\n"
    assert vaelg_billedtekst("272\n", naeste, naeste_har_billede=False) == naeste
    assert vaelg_billedtekst("272\n", naeste, naeste_har_billede=True) == "272\n"
    assert vaelg_billedtekst(S300, naeste, naeste_har_billede=False) == S300
    assert vaelg_billedtekst("272\n", None, naeste_har_billede=False) == "272\n"


# --- Final review: ekstra personer i billedteksten, kunstnerlinjer, grupper og sidefod ---------------------------

S351 = """Overlæge
Christian greve af Reventlow
født 1952
(V, 176)
og hustru Professor, speciallæge Susanne Dalsgård grevinde af Reventlow
født Nielsen født 1954
351
"""

S346 = """Fra venstre:
Victoria Franziska Marie komtesse af Reventlow
født 1998
(V, 184)
Caroline grevinde af Reventlow
født Boyens
født 1969
Gift med Nicolaus Franz Friedrich greve af Reventlow (V, 170)
Løjtnant Nicolaus Franz Friedrich greve af Reventlow til Eckhof
født 1964
(V, 170)
Fanny Sophie komtesse af Reventlow
født 2001
(V, 185)
25/10/2023 14.08
"""


def test_egen_med_og_hustru_markeres_som_ekstra_tekst():
    r = parse_billedtekst(S351)
    assert r["klasse"] == "egen" and r["refs"] == [["V", 176]]
    assert r["ekstra_tekst"] is True


def test_egen_uden_ekstra_tekst():
    assert parse_billedtekst(S300)["ekstra_tekst"] is False
    assert parse_billedtekst(S279)["ekstra_tekst"] is False


def test_aegtefaelle_med_tekst_efter_ankeret_er_ekstra():
    tekst = S185.replace("(IV, 2)\n", "(IV, 2)\nUdsnit af epitafium ca. 1699 i Auning Kirke\n")
    r = parse_billedtekst(tekst)
    assert r["klasse"] == "aegtefaelle" and r["ekstra_tekst"] is True


def test_kunstnerlinjer_med_datering_foer_af():
    r = parse_billedtekst(S300.replace("Malet af Knud Erik Larsen", "Malet ca. 1823 af C. A. Jensen"))
    assert (r["kunstner"], r["datering"], r["slags"], r["teknik"], r["ekstra_tekst"]) == ("C. A. Jensen", "ca. 1823", "portræt", "Maleri", False)
    r = parse_billedtekst(S300.replace("Malet af Knud Erik Larsen", "Tegning i farvet kridt ca. 1780 af Jens Juel"))
    assert (r["kunstner"], r["datering"], r["ekstra_tekst"]) == ("Jens Juel", "ca. 1780", False)
    r = parse_billedtekst(S300.replace("Malet af Knud Erik Larsen", "Litografi fra 1870’erne (?) af Gustav Feckert"))
    assert (r["kunstner"], r["datering"]) == ("Gustav Feckert", "1870’erne (?)")
    r = parse_billedtekst(S300.replace("Malet af Knud Erik Larsen", "Malet 1744 eller 1752 af Louis Tocqué"))
    assert (r["kunstner"], r["datering"]) == ("Louis Tocqué", "1744 eller 1752")


def test_gruppe_tager_alle_henvisninger_ogsaa_efter_gift_med():
    r = parse_billedtekst(S346)
    assert r["klasse"] == "gruppe" and r["refs"] == [["V", 184], ["V", 170], ["V", 185]]


def test_sidefodens_dato_kommer_ikke_med_i_titlen():
    assert "25/10/2023" not in parse_billedtekst(S346)["titel"]


# --- Runde 2: segl og medaljer ---------------------------------------------------------------------------------

from billeder_2018_20 import KURATEREDE, kombiner_vandret  # noqa: E402


def test_kombiner_vandret_laegger_billederne_side_om_side_paa_hvidt(tmp_path):
    a = lille_jpeg(tmp_path, 10, 8)
    b = tmp_path / "b.jpg"
    Image.new("RGB", (12, 6), (0, 0, 0)).save(b, "JPEG", quality=95)
    ud = kombiner_vandret([a, b], tmp_path / "k.jpg")
    with Image.open(ud) as k:
        assert k.size == (22, 8)
        r, g, bb = k.convert("RGB").getpixel((21, 7))  # under det lave billede: hvid fyld
        assert min(r, g, bb) >= 245


def test_kuraterede_poster_er_de_elleve_segl_og_medaljer():
    noegler = [f"daa-2018-20-s{p['side']:04d}-{p['nr']}" for p in KURATEREDE]
    assert len(KURATEREDE) == 11 and len(set(noegler)) == 11
    assert {p["slags"] for p in KURATEREDE} == {"segl", "medalje"}
    assert sum(p["slags"] == "segl" for p in KURATEREDE) == 6
    assert all(p["titel"].strip() for p in KURATEREDE)


def test_kuraterede_koblinger():
    efter = {(p["side"], p["nr"]): p for p in KURATEREDE}
    hartwig = next(p for p in KURATEREDE if p["titel"].startswith("Hartwig"))
    assert hartwig["refs"] == [["I", 3]] and hartwig["klasse"] == "egen"
    assert efter[(83, 1)]["klasse"] == "flere" and efter[(83, 2)]["klasse"] == "flere"
    assert len(efter[(83, 2)]["billeder"]) == 2  # guldmedaljens for- og bagside
    assert "guld" in efter[(83, 2)]["titel"]
    assert efter[(379, 1)]["refs"] == [["VI", 39]]


# --- Runde 3: våben ----------------------------------------------------------------------------------------------

from billeder_2018_20 import KURATEREDE_RUNDE3  # noqa: E402


def test_runde3_har_de_20_vaaben_uden_revenfeld():
    # Projektejeren 24/11: Revenfeld-våbnet (s. 405) skal ikke med.
    assert len(KURATEREDE_RUNDE3) == 20
    assert 405 not in {p["side"] for p in KURATEREDE_RUNDE3}
    assert {p["slags"] for p in KURATEREDE_RUNDE3} == {"våben"}
    assert len({(p["side"], p["nr"]) for p in KURATEREDE_RUNDE3}) == 20


def test_runde3_objekt_koblinger_har_ingen_personer():
    objekter = {p["side"]: p["objekt"] for p in KURATEREDE_RUNDE3 if p.get("objekt")}
    assert objekter == {53: {"type": "lineage", "id": 6}, 55: {"type": "lineage", "id": 4},
                        56: {"type": "lineage", "id": 5}, 58: {"type": "estate", "id": 196}}
    assert all(p["klasse"] == "objekt" for p in KURATEREDE_RUNDE3 if p.get("objekt"))
    refs = {p["side"]: p["refs"] for p in KURATEREDE_RUNDE3 if p.get("objekt")}
    # Projektejeren 24/11: grevskabet Vallø knyttes også til Anna Sophia (V, 17); de øvrige objekt-billeder har ingen personer.
    assert refs == {53: [], 55: [], 56: [], 58: [["V", 17]]}


def test_runde3_flere_personer_gaar_til_gennemgang():
    klasse = {p["side"]: p["klasse"] for p in KURATEREDE_RUNDE3}
    assert klasse[57] == klasse[64] == klasse[65] == "flere"
    assert all(klasse[s] == "egen" for s in (59, 60, 61, 62, 63, 68, 69, 70, 71, 72, 73, 74, 75))


def test_runde3_elefantridder_refs():
    refs = {p["side"]: p["refs"] for p in KURATEREDE_RUNDE3}
    assert refs[68] == [["III", 61]] and refs[73] == [["V", 3]] and refs[75] == [["V", 42]]


def test_runde3_kun_53_har_kurateret_titel():
    assert {p["side"] for p in KURATEREDE_RUNDE3 if p.get("titel")} == {53}


# --- Runde 4: godser + Hennekes våben (spec-afsnit »Runde 4«, projektejerens svar 24/11) --------------------------
from billeder_2018_20 import KURATEREDE_RUNDE4  # noqa: E402

# Efter godsernes fase 1 (#471): Brahetrolleborg og Christianssæde peger på gårdene (189, 171), ikke majoraterne.
_GODS_SVAR = {8: 5, 10: 169, 15: 189, 20: 171, 29: 119, 31: 145, 34: 185, 37: 165, 39: 196, 41: 367, 43: 182}


def test_runde4_har_11_godser_og_henneke():
    assert len(KURATEREDE_RUNDE4) == 12
    assert {p["side"] for p in KURATEREDE_RUNDE4} == {3, *_GODS_SVAR}
    assert len({(p["side"], p["nr"]) for p in KURATEREDE_RUNDE4}) == 12


def test_runde4_godser_kobles_til_projektejerens_valg_uden_personer():
    godser = [p for p in KURATEREDE_RUNDE4 if p["side"] != 3]
    assert {p["side"]: p["objekt"] for p in godser} == {s: {"type": "estate", "id": i} for s, i in _GODS_SVAR.items()}
    assert all(p["slags"] == "gods" and p["klasse"] == "objekt" and p["refs"] == [] for p in godser)


def test_runde4_godstitler_er_bogens_overskrift_ikke_sidens_prosa():
    titler = {p["side"]: p["titel"] for p in KURATEREDE_RUNDE4}
    assert titler[8] == "Wittenberg (Selent Sogn, Plön Kreds) Siden 1584 i slægtens eje"
    assert titler[43] == "Etelsen, Langwedel, Niedersachsen (Daverden Sogn, Verden Kreds) 1896-1937 i slægtens eje"
    assert all(t and len(t) < 200 for t in titler.values())


def test_runde4_henneke_er_vaaben_paa_person():
    (h,) = [p for p in KURATEREDE_RUNDE4 if p["side"] == 3]
    assert (h["slags"], h["klasse"], h["refs"], h["objekt"], h["datering"]) == ("våben", "egen", [["III", 27]], None, "1587")
    assert "Dronning Sophies Våbenbog" in h["titel"]


def test_slags_er_motiv_og_teknik_kun_fra_billedteksten():
    """Spec 2026-11-25-media-slags-ordliste: slags = motiv; teknik kun når bogen siger »Malet af« / »Foto:«."""
    assert (parse_billedtekst("Greve X 1800-1850 (V, 1)")["slags"], parse_billedtekst("Greve X 1800-1850 (V, 1)")["teknik"]) == ("portræt", None)
    assert {p["slags"] for p in KURATEREDE + KURATEREDE_RUNDE3 + KURATEREDE_RUNDE4} <= {"portræt", "våben", "segl", "medalje", "gods", "dokument"}


# --- Godsernes fase 1 (#471): manifestet må ikke pege på et gods, planen lægger sammen eller flytter billedet fra ---
_PLAN_471 = Path(__file__).resolve().parents[4] / "tools" / "godser-471" / "plan.json"
# Billedrelationerne (media → estate, rolle afbildet) for gods-siderne, som planens »flyt« rammer (prod, 29/11).
_BILLEDRELATION_471 = {15: 3433, 20: 3434, 39: 3439}


def _manifest_estate_ids():
    return {(p["side"], p["objekt"]["id"]) for p in KURATEREDE_RUNDE3 + KURATEREDE_RUNDE4
            if p.get("objekt") and p["objekt"]["type"] == "estate"}


def test_manifestet_peger_ikke_paa_et_sammenlagt_gods():
    import json
    plan = json.loads(_PLAN_471.read_text(encoding="utf-8"))
    sammenlagt = {s["fra"] for s in plan["sammenlaeg"]}
    assert {(side, i) for side, i in _manifest_estate_ids() if i in sammenlagt} == set()


def test_manifestet_foelger_planens_flyt_af_godsbillederne():
    import json
    plan = json.loads(_PLAN_471.read_text(encoding="utf-8"))
    flyt = {f["relation"]: f["til"] for f in plan["flyt"]}
    godser = {p["side"]: p["objekt"]["id"] for p in KURATEREDE_RUNDE4 if p["side"] != 3}
    for side, relation in _BILLEDRELATION_471.items():
        til = flyt[relation]
        if isinstance(til, int):
            assert godser[side] == til, (side, relation, til)
        else:
            # Ny gård (Vallø): id'et findes først efter prod-kørslen og indsættes da (plan Task 12).
            assert (side, til, godser[side]) == (39, "ny:H4:Vallø", 196)


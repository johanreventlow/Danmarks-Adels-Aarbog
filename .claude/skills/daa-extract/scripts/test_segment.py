import os, sys, io, json, collections, subprocess, tempfile, contextlib, unittest, hashlib
sys.path.insert(0, os.path.dirname(__file__))
import segment


def run_segment(text, udgave=None):
    """Kør segment.main på en midlertidig råtekst; returnér posts (undertryk stdout/stderr)."""
    with tempfile.NamedTemporaryFile('w', suffix='.txt', delete=False, encoding='utf-8') as fh:
        fh.write(text); path = fh.name
    try:
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return segment.main(path, udgave=udgave)
    finally:
        os.unlink(path)


def run_segment_med_rapport(text, udgave=None):
    """Som run_segment, men behold kvalitetsrapporten til assertions."""
    with tempfile.NamedTemporaryFile('w', suffix='.txt', delete=False, encoding='utf-8') as fh:
        fh.write(text); path = fh.name
    try:
        stderr = io.StringIO()
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr):
            posts = segment.main(path, udgave=udgave)
        return posts, stderr.getvalue()
    finally:
        os.unlink(path)


class TestMarrRegex(unittest.TestCase):
    def test_matcher_bar_kolon(self):
        self.assertTrue(segment.MARR_RE.match("af andet ægteskab med Anna Hedwig von Qualen:"))

    def test_matcher_kolon_bindestreg(self):
        # DAA-bogen skriver undertiden "...:-" (kolon + bindestreg). Skal stadig matche,
        # ellers klæber den forrige heading til det næste barn (III-85-fejlen).
        m = segment.MARR_RE.match("af første ægteskab med Catharina von Brockdorff:-")
        self.assertTrue(m)
        self.assertEqual(segment.norm(m.group(1)), "af første ægteskab med Catharina von Brockdorff")

    def test_matcher_med_krydsref_og_bindestreg(self):
        self.assertTrue(segment.MARR_RE.match("med Beke von Pogwisch (se nr. 16):-"))


class TestKolonBindestregBleed(unittest.TestCase):
    def test_bindestreg_heading_klaeber_ikke_til_naeste_barn(self):
        # Reproducerer III-85: en "(se nr. N):"-heading, derefter en "...:-"-heading,
        # derefter et barn. Barnet SKAL få den nærmeste (:-)-heading, ikke den forrige.
        raw = "\n".join([
            "### PAGE 1 ###",
            "        55.       Iwan, til Roest. – Gift med NN.",
            "                  med Margaretha von Rumohr (se nr. 55):",
            "        84.       Sophie – * 1670.",
            "                  af første ægteskab med Catharina von Brockdorff:-",
            "        85.       Detlef – * 2. okt. 1673, † 1. marts 1674.",
            "                  af andet ægteskab med Anna Hedwig von Qualen:",
            "        86.       Abel – * 1675.",
        ])
        posts = run_segment(raw)
        by = {p["nr"]: p.get("aegteskab_kontekst") for p in posts}
        self.assertEqual(by.get(85), "af første ægteskab med Catharina von Brockdorff")
        self.assertEqual(by.get(86), "af andet ægteskab med Anna Hedwig von Qualen")
        # barn 84 hører til den forrige (Rumohr)-heading
        self.assertEqual(by.get(84), "med Margaretha von Rumohr (se nr. 55)")


class TestLokalId(unittest.TestCase):
    """lokal_id = bogens egen strukturelle adresse (linje.nr_label) — TRYKT,
    ikke beregnet. Halvdelen af identitetsregisterets lokator; en overset post
    må aldrig forskyde naboernes identitet (jf. test_perturbation.py)."""

    RAW = "\n".join([
        "### PAGE 1 ###",
        "I",
        "DEN HOLSTENSKE LINJE",
        "        1.       Gottschalk, nævnes 1237.",
        "        15a.       Claus, til Aalebæk.",
        "        15b.       Ditlev, broder til 15a.",
    ])

    def test_lokal_id_er_linje_punkt_nr_label(self):
        posts = run_segment(self.RAW)
        self.assertEqual([p["lokal_id"] for p in posts], ["I.1", "I.15a", "I.15b"])

    def test_suffiks_poster_faar_hver_sin_identitet(self):
        # 15a/15b er DISTINKTE personer — nr alene ville give kollision.
        posts = run_segment(self.RAW)
        self.assertEqual(len({p["lokal_id"] for p in posts}), len(posts))

    def test_manglende_linje_giver_none_ikke_gaet(self):
        # Post uden linje-kontekst: lokal_id sættes ikke — R9-gaten blokerer
        # posten nedstrøms frem for at give den en gættet identitet.
        posts = run_segment("### PAGE 1 ###\n        7.       Henning, uden gren-header.")
        self.assertEqual(posts[0].get("lokal_id"), None)


class TestSegment1939Profil(unittest.TestCase):
    """Syntetiske 1939-eksempler; ingen rå bogtekst eller PII."""

    def test_centreret_afspaerret_slaegtled_og_lille_romertal(self):
        raw = "\n".join([
            "### PAGE 490 ###",
            "   Reventlow.",
            "490",
            "                    III.",
            "Den anden meklenborgske Linje af Teststed.",
            "                  (S. 19).",
            "                     O ttende S læ gtled ,",
            "                              i.",
            "3. J o h a n til Gram og Tovskov (udskilt Testgods),",
            "   fortsatte sin opdigtede fortælling.",
        ])
        posts = run_segment(raw, udgave="1939")
        self.assertEqual(len(posts), 1)
        self.assertEqual((posts[0]["slaegtled"], posts[0]["afsnit"]),
                         ("Ottende", "I"))
        self.assertEqual(posts[0]["raw_text"],
                         "J o h a n til Gram og Tovskov (udskilt Testgods), "
                         "fortsatte sin opdigtede fortælling.")
        self.assertEqual(posts[0]["lokal_id"], "III.Ottende.I.3")

    def test_usikker_post_og_titelpraefiks_med_spaerret_navn(self):
        raw = "\n".join([
            "                    IV.",
            "Den fjerde Linje af Teststed.",
            "                  (S. 43).",
            "                     O ttende S læ gtled ,",
            "                             II.",
            "1. (?) M a g d a 1 e n e er en syntetisk post.",
            "2. Comtesse H i l d e b o r g J u t t a fortsætter.",
        ])
        posts = run_segment(raw, udgave="1939")
        self.assertEqual([p["nr_label"] for p in posts], ["1", "2"])
        self.assertEqual([p["usikker"] for p in posts], [True, False])
        self.assertTrue(posts[0]["raw_text"].startswith("(?) M a g d a 1 e n e"))
        self.assertTrue(posts[1]["raw_text"].startswith(
            "Comtesse H i l d e b o r g J u t t a"))

    def test_venstrestillet_pegepind_wrap_aendrer_aldrig_state(self):
        raw = "\n".join([
            "                    IV.",
            "Den fjerde Linje af Teststed.",
            "                  (S. 43).",
            "                     O ttende S læ gtled ,",
            "                             II.",
            "5. A n n a skrev en opdigtet fortælling.",
            "— Børn: Ottende",
            "Slægtled I.",
            "6. B e n t fortsatte fortællingen.",
        ])
        posts = run_segment(raw, udgave="1939")
        self.assertEqual([p["slaegtled"] for p in posts], ["Ottende", "Ottende"])
        self.assertEqual([p["afsnit"] for p in posts], ["II", "II"])
        self.assertIn("— Børn: Ottende Slægtled I.", posts[0]["raw_text"])

    def test_gruppebeskrivelse_droppes_og_taelles(self):
        raw = "\n".join([
            "                    IV.",
            "Den fjerde Linje af Teststed.",
            "                  (S. 43).",
            "                     O ttende S læ gtled ,",
            "                             II.",
            "Christian Detlev Frederik Vilhelm Ferdinand Greve Re-",
            "  ventlows Døtre med Hilda Charlotte Malvine Agnes",
            "                  Comtesse Reventlow:",
            "6. B e n t er en syntetisk post.",
        ])
        posts, rapport = run_segment_med_rapport(raw, udgave="1939")
        self.assertEqual(posts[0]["raw_text"], "B e n t er en syntetisk post.")
        self.assertIn("3 gruppe-kontekstlinjer droppet", rapport)

    def test_s_m_dato_og_kildelinje_afvises_som_poststarter(self):
        raw = "\n".join([
            "                    IL",
            "Linjen Gallentin.",
            "                  (S. 21).",
            "                     O ttende S læ gtled ,",
            "                             II.",
            "4. A n n a har en fortsættelse.",
            "6. 24 s. M. (B).",
            "6. Conrad: Den danske grevelige Linie, IV, S. 52.",
            "5. B e n t er næste post.",
        ])
        posts = run_segment(raw, udgave="1939")
        self.assertEqual([p["nr_label"] for p in posts], ["4", "5"])
        self.assertIn("24 s. M. (B).", posts[0]["raw_text"])
        self.assertIn("Conrad: Den danske grevelige Linie, IV, S. 52.",
                      posts[0]["raw_text"])

    def test_iil_normalisering_og_lokal_id_komposition(self):
        raw = "\n".join([
            "                    IV.",
            "Den fjerde Linje af Teststed.",
            "                  (S. 43).",
            "                     O ttende S læ gtled ,",
            "                            IIL.",
            "5. A n n a er en syntetisk post.",
            "                             II.",
            "6. B e n t er en syntetisk post.",
        ])
        posts = run_segment(raw, udgave="1939")
        self.assertEqual(
            [(p["afsnit"], p["lokal_id"]) for p in posts],
            [("III", "IV.Ottende.III.5"), ("II", "IV.Ottende.II.6")],
        )

    def test_afsnit_udelades_og_lokal_id_er_fail_closed(self):
        med_kontekst = run_segment("\n".join([
            "                    IL",
            "Linjen Gallentin.",
            "                  (S. 21).",
            "                     O ttende S læ gtled ,",
            "6. C a r l er en syntetisk post.",
        ]), udgave="1939")
        uden_linje = run_segment(
            "                     O ttende S læ gtled ,\n"
            "1. A n n a er syntetisk.", udgave="1939")
        uden_slaegtled = run_segment(
            "                    I\nDen første Linje af Teststed.\n1. B e n t er syntetisk.", udgave="1939")
        # IL er OCR for II — romertallet fra blok-headeren ER linje-leddet
        self.assertEqual(med_kontekst[0]["lokal_id"], "II.Ottende.6")
        self.assertIsNone(uden_linje[0]["lokal_id"])
        self.assertIsNone(uden_slaegtled[0]["lokal_id"])

    def test_ombrudt_romertals_linje_header_saetter_kort_label(self):
        raw = "\n".join([
            # blok-form uden "(S. nn)."-linje — sidehenvisningen er valgfri
            "                    III,",
            "Den anden meklenborgske Linje af Teststed.",
            "                     O ttende S læ gtled ,",
            "                              I.",
            "1. D o r a er en syntetisk post.",
        ])
        posts = run_segment(raw, udgave="1939")
        self.assertEqual(posts[0]["linje"], "III")
        self.assertEqual(posts[0]["lokal_id"], "III.Ottende.I.1")

    def test_navnlost_barn_og_rent_spoergsmaalstegn_er_poster(self):
        raw = "\n".join([
            "                    I",
            "Den første Linje af Teststed.",
            "                     F ø rste S læ gtled .",
            "1. En Søn",
            "2. en Datter",
            "3. (?)",
        ])
        posts = run_segment(raw, udgave="1939")
        self.assertEqual([p["nr_label"] for p in posts], ["1", "2", "3"])
        self.assertEqual([p["usikker"] for p in posts], [False, False, True])

    def test_kvalitetsrapport_taeller_og_lister_alle_risici(self):
        raw = "\n".join([
            "U n n a er en unummereret stamfader.",
            "                    I",
            "Den første Linje af Teststed.",
            "                     O ttende S læ gtled ,",
            "                              I.",
            "1. A n n a er en syntetisk post.",
            "1. B e n t er en dublet.",
            "3. C a r l efterlader et hul.",
            "                     Z zte S læ gtled ,",
            "gruppebeskrivelse:",
            "                     F ø rste S læ gtled .",
            "1. D o r a følger efter et umarkeret slægtledsfald.",
        ])
        _, rapport = run_segment_med_rapport(raw, udgave="1939")
        self.assertIn("[segment] 4 poster", rapport)
        self.assertIn("0 poster uden lokal_id", rapport)
        self.assertIn("1 unummererede poster", rapport)
        self.assertIn("1 gruppe-kontekstlinjer droppet", rapport)
        self.assertIn("1 ukendte ordinalord: ['Zzte']", rapport)
        self.assertIn("1 slægtled-fald uden linjeskift", rapport)
        self.assertIn("dublet-poster i gruppe I.Ottende.I: ['1']", rapport)
        self.assertIn("mangler [2]", rapport)
        self.assertIn("lokal_id-dubletter: ['I.Ottende.I.1']", rapport)


class TestPegepindKrydstjek1939(unittest.TestCase):
    """Bogen dobbeltbogfører strukturen — pegepindene er facitliste."""

    def _profil(self):
        return segment.UDGAVE_PROFILER["1939"]

    def test_peget_gruppe_der_findes_giver_ingen_advarsel(self):
        posts = [
            {"linje": "I", "slaegtled": "Syvende", "afsnit": "II", "lokal_id": "I.Syvende.II.1",
             "raw_text": "N.N. † 1700. — Børn: Ottende Slægtled I."},
            {"linje": "I", "slaegtled": "Ottende", "afsnit": "I", "lokal_id": "I.Ottende.I.1",
             "raw_text": "M.M. f. 1690."},
        ]
        self.assertEqual(segment._pegepind_krydstjek_1939(posts, self._profil()), [])

    def test_peget_gruppe_uden_modpart_meldes(self):
        # Pegepinden nævner Niende Slægtled — ingen gruppe har det: misset
        # markør ELLER OCR-tab. Skal meldes, aldrig ties.
        posts = [{"linje": "I", "slaegtled": "Syvende", "afsnit": None,
                  "lokal_id": "I.Syvende.3",
                  "raw_text": "N.N. † 1700. — Børn: Niende Slægtled II."}]
        mangler = segment._pegepind_krydstjek_1939(posts, self._profil())
        self.assertEqual(len(mangler), 1)
        self.assertIn("Niende", mangler[0][1])

    def test_pegepind_uden_roman_matcher_ethvert_afsnit(self):
        posts = [
            {"linje": "I", "slaegtled": "Femte", "afsnit": "III", "lokal_id": "I.Femte.III.2",
             "raw_text": "N.N. — Børn: Sjette Slægtled."},
            {"linje": "I", "slaegtled": "Sjette", "afsnit": "I", "lokal_id": "I.Sjette.I.1",
             "raw_text": "M.M."},
        ]
        self.assertEqual(segment._pegepind_krydstjek_1939(posts, self._profil()), [])

    def test_prosa_med_ordinallignende_ord_ignoreres(self):
        # "Søn: Peter Slægtled…" findes ikke — men et ikke-ordinal førsteord
        # må aldrig udløse krydstjek (fail-soft mod prosa).
        posts = [{"linje": "I", "slaegtled": "Femte", "afsnit": None, "lokal_id": "I.Femte.1",
                  "raw_text": "N.N. — Børn: Peter Slægtled arvede intet."}]
        self.assertEqual(segment._pegepind_krydstjek_1939(posts, self._profil()), [])


class TestStoejregel(unittest.TestCase):
    """A6b (decisions 2026-10-27/-28): NOISE_RE må kun fjerne sidehoveder. v1
    ('2018-20') er frosset, så gamle manifester kan genbygges; v2 ('2018-20-v2')
    bevarer en støjlignende linje midt på en side, fordi den er prosa."""

    MIDTSIDE = "\n".join([
        "### PAGE 1 ###",
        "I",
        "DEN TESTLIGE LINJE",
        "        1.       Anders Testesen, * 1801. Han var gift med Inger",
        "von Reventlow, der ejede Testgaard.",
        "                  Han døde 1860.",
    ])
    SIDEHOVED = "\n".join([
        "### PAGE 1 ###",
        "I",
        "DEN TESTLIGE LINJE",
        "        1.       Anders Testesen, * 1801.",
        "### PAGE 2 ###",
        "",
        "von REVENTLOW",
        "                  Han døde 1860.",
    ])

    def test_v1_springer_midtsidelinje_over(self):
        posts = run_segment(self.MIDTSIDE)
        self.assertNotIn("Testgaard", posts[0]["raw_text"])

    def test_v2_bevarer_midtsidelinje(self):
        posts = run_segment(self.MIDTSIDE, udgave="2018-20-v2")
        self.assertIn("von Reventlow, der ejede Testgaard.", posts[0]["raw_text"])

    def test_v2_springer_sidehoved_over_ogsaa_efter_blank_linje(self):
        posts = run_segment(self.SIDEHOVED, udgave="2018-20-v2")
        self.assertNotIn("REVENTLOW", posts[0]["raw_text"])
        self.assertIn("Han døde 1860.", posts[0]["raw_text"])

    def test_v2_stoej_foer_foerste_page_er_ikke_sidehoved(self):
        raw = "\n".join([
            "Ridder Testesens sønner",
            "### PAGE 1 ###",
            "I",
            "DEN TESTLIGE LINJE",
            "        1.       Anders Testesen, * 1801.",
        ])
        self.assertFalse(segment.is_noise(raw.split("\n"), 0, "page_header"))
        posts = run_segment(raw, udgave="2018-20-v2")
        self.assertTrue(all("Ridder" not in p["raw_text"] for p in posts))

    def test_significant_ser_forbi_sidehoved_men_ikke_forbi_midtsidelinje(self):
        lines = ["### PAGE 1 ###", "von REVENTLOW", "tekst", "von Reventlow, der ejede", "mere"]
        self.assertEqual(segment.significant(lines, 1, "page_header"), 2)
        self.assertEqual(segment.significant(lines, 3, "page_header"), 3)
        self.assertEqual(segment.significant(lines, 1), 2)
        self.assertEqual(segment.significant(lines, 3), 4)

    def test_profilerne_er_ens_bortset_fra_stoejregel(self):
        p = segment.UDGAVE_PROFILER
        self.assertEqual(p["2018-20"]["noise_rule"], "anywhere")
        self.assertEqual(p["2018-20-v2"]["noise_rule"], "page_header")
        uden = lambda d: {k: v for k, v in d.items() if k != "noise_rule"}
        self.assertEqual(uden(p["2018-20-v2"]), uden(p["2018-20"]))

    def test_ukendt_stoejregel_afvises(self):
        with self.assertRaises(ValueError):
            segment.is_noise(["x"], 0, "overalt")


# ---------------------------------------------------------------------------------------------
# Generel stamtavleprofil (2018-20-r2): opdigtet tekst, der kun efterligner strukturen i bogens
# nyere slægtsafsnit (små linjeoverskrifter, en linje kendt fra sidehovedet, kuld i én-linjes-
# overskrift, sidehoveder, efterskrift med unummererede poster og billedtekst). Ingen bogtekst.
# ---------------------------------------------------------------------------------------------
R2_OPDIGTET = "\n".join([
    "### PAGE 10 ###",
    "                                    von PRØVESTED",
    "",
    "                                          IV",
    "                                  Den prøvende linje",
    "",
    "                                    Første slægtled",
    "           1.        Anna von Prøvested – Nævnt 1300 som vidne.",
    "",
    "                                    Andet slægtled",
    "",
    "                     Til denne generation hørte formentlig:",
    "",
    "           2.        Bent – Nævnt 1320. – 2 sønner: Tredje slægtled,",
    "                     I, nr. 4-5.",
    "           3.        Carl – Nævnt 1322.",
    "",
    "                                Tredje slægtled, I, nr. 4-5",
    "                          Bent von Prøvesteds sønner med NN (se nr. 2):",
    "",
    "           4.        Dorte – Nævnt 1350, var",
    "",
    "",
    "### PAGE 11 ###",
    "           von Remtest – von Prøvested – iv linje",
    "",
    "                     vidne ved et opdigtet salg,",
    "                     von Remtest nævnes også her.",
    "           5.        Erik – Nævnt 1352.",
    "",
    "                                          II",
    "                     af første ægteskab med Gerda Opdigt:",
    "",
    "           6.        Frida – Nævnt 1360.",
    "           7.        Gorm – Nævnt 1362.",
    "",
    "                     Endvidere forekommer følgende medlemmer af slægten:",
    "",
    "                     Ulla von Prøvested – Nævnt 1400 som opdigtet vidne.",
    "",
    "                     Vagn von Prøvested – Nævnt 1410, fik et opdigtet",
    "                     len.",
    "",
    "",
    "                                   Opdigtet segl",
    "                                      (IV, 2)",
    "",
    "### PAGE 12 ###",
    "                                          V",
    "                                  Den afprøvede linje",
    "",
    "                                    Første slægtled",
    "           1.        Hans – Nævnt 1450.",
    "           2.        Inge – Nævnt 1452.",
    "",
    "### PAGE 13 ###",
    "                                          VI",
    "                                   von EKSEMPELSTED",
    "",
    "                                    Første slægtled",
    "           1.        Jens von Eksempelsted – Nævnt 1500.",
    "",
    "                                    Andet slægtled",
    "                     Jens von Eksempelsteds børn med NN (se nr. 1):",
    "           2.        Karen – Nævnt 1530.",
    "           ? 3.      Lars – Nævnt 1532, var",
    "",
    "### PAGE 14 ###",
    "           von Remtest – von Eksempelsted – VI linje",
    "",
    "                     endnu væbner.",
    "           4.        Mette – Nævnt 1534.",
])
R2_FACIT = {"poster": 13, "unummererede": 2, "IV": 7, "V": 2, "VI": 4}


SYNTETISKE_KLASSIFIKATIONER = {
    "034d9e4d1904ada296882529e83725b64cb30cd7df84f2d4a23a2d7825020342": "slaegtled",
    "03853af96fe613928e1e0a7c488363eef013c9f1ba44fd668abd2951e228dbb5": "efterskrift",
    "28e4547575f7eaa85e5b40a0e5bafc12618c34d2328ae7c718154b3a6df638e0": "tekst",
    "39617d25777f3ab56a0db3f1088d48d5b97d489b1894d8be3154256ccd1651cd": "aegteskab",
    "4845a8734d7ea009ceb7915972abef590dc0525d097dc1b4547c3a0a309c5684": "tekst",
    "5166d71308524b17ad5daa9c97b13502bba305cce50c646015d66f97277035bf": "tekst",
    "5adb48b0e720ca7f71acb0ed27f29a9c7eafee99fb64795e0058ea58b5cdcefd": "tekst",
    "5c506b074e4a1715f7fdc5ca030e1945cbdc64340978bcb07cf572682f011206": "aegteskab",
    "6e488683d7b199033ffc29333e31c50b80b9e3d2e5cb8fdce1524c8fd6f6c4d8": "tekst",
    "7b9219c82d4a4dcbfdb24cf607153013c631c07a02d3adbf1bddf6654cd4c6b2": "gruppeindledning",
    "8a7f2a35a5ae2b90cf4dced3e75adedb5b548f04ad00d9dfe5551bb426bf6c28": "gruppeindledning",
    "a7bcb29ffd805a386a98550db91b7b41df084a5d9fb4212e0c15dbfd90e36d72": "gruppebeskrivelse",
    "cdc38feba18f999cd6eb437c47572df6e02ad8e1d426747a97ab47d9c21eb0d1": "gruppebeskrivelse",
    "d0d476e53c6ec585e179b611fa69a5394f317ca287c3161041f62a35bbc991d5": "slaegtled_kuld",
    "d34860df15f51009197d3844948172bf56615b8ff2a16c2b792ee9ce44974d7a": "gruppebeskrivelse",
    "f21fcfacdc40778eaf6e2ab8aa5f322482e5a813a1c91a3d7d875dce78310dc0": "tekst",
    "f57019e1b0ddfbaa0dc2e24808868ce5d7892bc3556ce4a8bb92eb7b1afd9c9b": "slaegtled",
}


def sha_af(linje):
    return hashlib.sha256(segment.norm(linje).encode("utf-8")).hexdigest()


# Fixturets billedtekster efter efterskriften (kandidatlågen gælder også efterskriften).
SYNTETISKE_KLASSIFIKATIONER[sha_af("Opdigtet segl")] = "billedtekst"
SYNTETISKE_KLASSIFIKATIONER[sha_af("(IV, 2)")] = "billedtekst"


def profil_r2(klassifikationer=None):
    """Produktionsprofilen + de syntetiske fixture-klassifikationer (aldrig i produktionsfilen)."""
    profile = segment.UDGAVE_PROFILER["2018-20-r2"]
    return {
        **profile,
        "strukturklassifikationer": {
            **profile["strukturklassifikationer"],
            **SYNTETISKE_KLASSIFIKATIONER,
            **(klassifikationer or {}),
        },
    }


def segment_r2(text, klassifikationer=None):
    profile = profil_r2(klassifikationer)
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        return segment.segmenter_stamtavle_generel(
            text.split("\n"), profile)


def efter_linje(text, anker, *nye):
    lines = text.split("\n")
    i = next(k for k, l in enumerate(lines) if anker in l)
    return "\n".join(lines[:i + 1] + list(nye) + lines[i + 1:])


class TestStamtavleGenerel(unittest.TestCase):
    """Task 9 (7b L1a): generel segmenteringsprofil. Linjens romertal kendes fra overskriften
    eller sidehovedet, aldrig fra et løst romertal; en ulæst overskrift stopper kørslen."""

    def test_profil_r2_taeller_opdigtet(self):
        posts, rapport = segment_r2(R2_OPDIGTET)
        self.assertEqual(segment.afvigelser_fra_facit(rapport, R2_FACIT), [])
        self.assertEqual((rapport["poster"], rapport["unummererede"]), (13, 2))
        self.assertEqual(rapport["pr_linje"], {"IV": 7, "V": 2, "VI": 4})
        self.assertEqual(rapport["linje_via"], {"IV": "overskrift", "V": "overskrift", "VI": "sidehoved"})
        self.assertEqual((rapport["kontekstlinjer"], rapport["uplacerede_linjer"]), (2, 2))
        nummererede = [p for p in posts if p["postklasse"] == "nummereret"]
        self.assertEqual([p["lokal_id"] for p in nummererede],
                         [f"IV.{n}" for n in range(1, 8)] + ["V.1", "V.2"]
                         + [f"VI.{n}" for n in range(1, 5)])
        by = {p["lokal_id"]: p for p in nummererede}
        # Sidehovedet er støj, men en støjlignende linje midt på siden er prosa (noise_rule page_header).
        self.assertEqual(by["IV.4"]["raw_text"],
                         "Dorte – Nævnt 1350, var vidne ved et opdigtet salg, von Remtest nævnes også her.")
        self.assertEqual(by["IV.4"]["sider"], "10-11")
        # En henvisning i prosaen (»Tredje slægtled, / I, nr. 4-5.«) er ingen overskrift.
        self.assertIn("Tredje slægtled, I, nr. 4-5.", by["IV.2"]["raw_text"])
        self.assertEqual(by["IV.3"]["raw_text"], "Carl – Nævnt 1322.")
        self.assertEqual(by["IV.7"]["aegteskab_kontekst"], "af første ægteskab med Gerda Opdigt")
        self.assertEqual(by["VI.3"]["raw_text"], "Lars – Nævnt 1532, var endnu væbner.")
        self.assertTrue(by["VI.3"]["usikker"])
        self.assertEqual((by["VI.4"]["slaegtled"], by["VI.4"]["slaegtled_lokal"]), ("Andet", 2))
        # Efterskriften afgrænser IV.7; de unummererede er hvert sit afsnit uden billedteksten.
        self.assertEqual(by["IV.7"]["raw_text"], "Gorm – Nævnt 1362.")
        unum = [p for p in posts if p["postklasse"] == "unummereret"]
        self.assertEqual([(p["linje"], p["efter_lokal_id"], p["unummereret_nr"], p["lokal_id"], p["nr"])
                          for p in unum], [("IV", "IV.7", 1, None, None), ("IV", "IV.7", 2, None, None)])
        self.assertEqual(unum[1]["raw_text"], "Vagn von Prøvested – Nævnt 1410, fik et opdigtet len.")
        self.assertNotIn("segl", " ".join(p["raw_text"] for p in posts))

    def test_kuld_ikke_linje(self):
        posts, rapport = segment_r2(R2_OPDIGTET)
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        # Romertallet i én-linjes-overskriften og det løse »II« er kuld, ikke linjer.
        self.assertEqual([(by[k]["linje"], by[k]["slaegtled"], by[k]["kuld"]) for k in ("IV.4", "IV.5", "IV.6")],
                         [("IV", "Tredje", "I"), ("IV", "Tredje", "I"), ("IV", "Tredje", "II")])
        self.assertNotIn("I", rapport["pr_linje"])
        self.assertNotIn("II", rapport["pr_linje"])
        # Et højere niveau annullerer de lavere: nyt slægtled nulstiller kuld og ægteskab.
        self.assertEqual((by["VI.2"]["kuld"], by["VI.2"]["aegteskab_kontekst"]), (None, None))
        self.assertIsNone(by["IV.4"]["aegteskab_kontekst"])
        # Et romertal lig den aktive linje er aldrig en ny linje, heller ikke via sidehovedet.
        lines = R2_OPDIGTET.split("\n")
        i = next(k for k, l in enumerate(lines) if l.strip() == "VI")
        tekst = "\n".join(lines[:i + 4] + ["                                          VI"] + lines[i + 4:])
        posts2, rapport2 = segment_r2(tekst)
        self.assertEqual(rapport2["pr_linje"], {"IV": 7, "V": 2, "VI": 4})
        self.assertEqual(next(p for p in posts2 if p["lokal_id"] == "VI.1")["kuld"], "VI")

    def test_sidehovedmatcher_er_profilejet(self):
        tekst = R2_OPDIGTET.replace(
            "von Remtest – von Eksempelsted – VI linje",
            "PRØVESTED – EKSEMPEL – VI linje",
        )
        posts, rapport = segment_r2(tekst)
        self.assertEqual(rapport["pr_linje"], {"IV": 7, "V": 2, "VI": 4})
        self.assertEqual(rapport["linje_via"]["VI"], "sidehoved")
        self.assertEqual(next(p for p in posts if p["lokal_id"] == "VI.1")["linje"], "VI")

    def test_klassificeret_overskrift_bruger_type_og_nulstiller_kontekst(self):
        tekst = efter_linje(
            R2_OPDIGTET,
            "6.        Frida",
            "                          Prøvegruppens børn med NN",
        )
        posts, rapport = segment_r2(tekst)
        events = {i: art for i, art, _ in segment.stamtavle_forloeb(
            tekst.split("\n"), profil_r2()
        )}
        kandidat_i = next(i for i, line in enumerate(tekst.split("\n"))
                          if line.strip() == "Prøvegruppens børn med NN")
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        self.assertEqual(rapport["ulaeste_overskrifter"], [])
        self.assertEqual(events[kandidat_i], "gruppebeskrivelse")
        self.assertEqual(by["IV.6"]["raw_text"], "Frida – Nævnt 1360.")
        self.assertEqual((by["IV.7"]["kuld"], by["IV.7"]["aegteskab_kontekst"]), (None, None))

    def test_prosalinje_med_punktum_klassificeret_som_tekst(self):
        tekst = efter_linje(
            R2_OPDIGTET,
            "6.        Frida",
            "                     Til sidst fortalte hun om næste generation uden ophold.",
        )
        posts, rapport = segment_r2(tekst)
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        self.assertEqual(rapport["ulaeste_overskrifter"], [])
        self.assertEqual(
            by["IV.6"]["raw_text"],
            "Frida – Nævnt 1360. Til sidst fortalte hun om næste generation uden ophold.",
        )
        self.assertEqual(
            (by["IV.7"]["kuld"], by["IV.7"]["aegteskab_kontekst"]),
            ("II", "af første ægteskab med Gerda Opdigt"),
        )

    def test_nummereret_post_prioriteres_over_gruppebeskrivelse(self):
        tekst = R2_OPDIGTET.replace(
            "           7.        Gorm – Nævnt 1362.",
            "           7.        Prøvegruppens børn med NN:",
        )
        posts, rapport = segment_r2(tekst)
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        self.assertEqual(rapport["poster"], 13)
        self.assertEqual(rapport["ulaeste_overskrifter"], [])
        self.assertEqual(by["IV.7"]["raw_text"], "Prøvegruppens børn med NN:")
        self.assertEqual(
            (by["IV.7"]["kuld"], by["IV.7"]["aegteskab_kontekst"]),
            ("II", "af første ægteskab med Gerda Opdigt"),
        )

    def test_ukendt_kolonloes_gruppeform_med_21_og_26_mellemrum_bliver_ulaest(self):
        for indrykning in (21, 26):
            with self.subTest(indrykning=indrykning):
                tekst = efter_linje(
                    R2_OPDIGTET,
                    "6.        Frida",
                    " " * indrykning + "Prøvegruppens arvinger med NN",
                )
                posts, rapport = segment_r2(tekst)
                by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
                self.assertEqual(len(rapport["ulaeste_overskrifter"]), 1)
                self.assertEqual(by["IV.6"]["raw_text"], "Frida – Nævnt 1360.")
                self.assertEqual(
                    (by["IV.7"]["kuld"], by["IV.7"]["aegteskab_kontekst"]),
                    (None, None),
                )
                self.assertIn(
                    "ulaeste_overskrifter",
                    [a["felt"] for a in segment.afvigelser_fra_facit(rapport, R2_FACIT)],
                )

    def test_strukturkandidat_bruger_profilens_broedtekstindrykning_og_ordgraense(self):
        profile = segment.UDGAVE_PROFILER["2018-20-r2"]
        lang_prosa = " " * 21 + "Denne syntetiske linje har netop ti ord men intet sluttegn"
        kort_form = " " * 21 + "Ukendt gruppeform med NN"
        kendt_ordforraad = (
            " " * 21
            + "Prøvegruppens børn med NN omtales her i en syntetisk gruppe"
        )

        self.assertIsNone(segment._strukturkandidat(lang_prosa, profile))
        self.assertIsNotNone(segment._strukturkandidat(kort_form, profile))
        self.assertIsNotNone(segment._strukturkandidat(kendt_ordforraad, profile))

    def test_tegnsaetningsloes_prosa_er_ulaest_eller_eksplicit_tekst(self):
        linje = "Hans børn boede siden i Holsten"
        tekst = efter_linje(R2_OPDIGTET, "6.        Frida", " " * 24 + linje)

        posts, rapport = segment_r2(tekst)
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        self.assertEqual(len(rapport["ulaeste_overskrifter"]), 1)
        self.assertEqual(by["IV.6"]["raw_text"], "Frida – Nævnt 1360.")
        self.assertEqual(
            (by["IV.7"]["kuld"], by["IV.7"]["aegteskab_kontekst"]),
            (None, None),
        )

        tekst_sha = "4e2e92dc5b65f8df80daf1a4fa5c2d3b7f38dd6de89a5d66cc48be2443e474cd"
        posts, rapport = segment_r2(tekst, {tekst_sha: "tekst"})
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        self.assertEqual(rapport["ulaeste_overskrifter"], [])
        self.assertEqual(
            by["IV.6"]["raw_text"],
            "Frida – Nævnt 1360. Hans børn boede siden i Holsten",
        )
        self.assertEqual(
            (by["IV.7"]["kuld"], by["IV.7"]["aegteskab_kontekst"]),
            ("II", "af første ægteskab med Gerda Opdigt"),
        )

    def test_profilform_gruppeindledning(self):
        gruppe_tekst = efter_linje(
            R2_OPDIGTET,
            "6.        Frida",
            "                     Til den opdigtede generation hørte prøvegruppen:",
        )
        gruppe_posts, gruppe_rapport = segment_r2(gruppe_tekst)
        gruppe_by = {p["lokal_id"]: p for p in gruppe_posts if p["lokal_id"]}
        self.assertEqual(gruppe_rapport["ulaeste_overskrifter"], [])
        self.assertEqual(gruppe_by["IV.6"]["raw_text"], "Frida – Nævnt 1360.")
        self.assertEqual(
            (gruppe_by["IV.7"]["kuld"], gruppe_by["IV.7"]["aegteskab_kontekst"]),
            (None, None),
        )

    def test_profilform_aegteskab_uden_aegtefaelle(self):
        aegteskab_tekst = efter_linje(
            R2_OPDIGTET,
            "6.        Frida",
            "                     af første eller andet ægteskab:",
        )
        aegteskab_posts, aegteskab_rapport = segment_r2(aegteskab_tekst)
        aegteskab_by = {p["lokal_id"]: p for p in aegteskab_posts if p["lokal_id"]}
        self.assertEqual(aegteskab_rapport["ulaeste_overskrifter"], [])
        self.assertEqual(
            aegteskab_by["IV.7"]["aegteskab_kontekst"],
            "af første eller andet ægteskab",
        )

    def test_klassificer_kandidater_udskriver_kun_sha_indrykning_og_ordantal(self):
        tekst = efter_linje(
            R2_OPDIGTET,
            "6.        Frida",
            "                     Prøvegruppens arvinger med NN",
        )
        with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as fh:
            fh.write(tekst)
            sti = fh.name
        script = os.path.join(
            os.path.dirname(__file__), "..", "..", "..", "..", "tools", "ny-slaegt",
            "klassificer_kandidater.py",
        )
        try:
            result = subprocess.run(
                [sys.executable, script, sti],
                check=False,
                capture_output=True,
                text=True,
            )
        finally:
            os.unlink(sti)
        self.assertEqual(result.returncode, 0, result.stderr)
        kandidater = json.loads(result.stdout)
        self.assertTrue(kandidater)
        self.assertTrue(all(set(k) == {"sha256", "indrykning", "ordantal"} for k in kandidater))
        self.assertIn(
            {
                "sha256": "164ffe659544ca170673db0a49eae4a1cf76362d9225ca06537ce15c83e31ecc",
                "indrykning": 21,
                "ordantal": 4,
            },
            kandidater,
        )
        self.assertNotIn("Prøvegruppens", result.stdout)

    def test_r2_bogklassifikationer_er_adskilt_og_laaset_uden_bogtekst(self):
        sti = os.path.join(
            os.path.dirname(__file__), "..", "references", "segment-profiles",
            "strukturklassifikationer-2018-20-r2.json",
        )
        with open(sti, encoding="utf-8") as fh:
            data = json.load(fh)

        self.assertEqual(set(data), {"bog"})
        self.assertEqual(len(data["bog"]), 91)
        self.assertEqual(
            collections.Counter(data["bog"].values()),
            {
                "tekst": 41,
                "gruppebeskrivelse": 18,
                "slaegtled": 9,
                "aegteskab": 3,
                "gruppeindledning": 2,
                "efterskrift": 1,
                "billedtekst": 12,
                "overskriftsfortsaettelse": 5,
            },
        )
        # Fixtures ligger aldrig i produktionsprofilen.
        self.assertEqual(
            set(segment.UDGAVE_PROFILER["2018-20-r2"]["strukturklassifikationer"]),
            set(data["bog"]),
        )
        self.assertEqual(len(SYNTETISKE_KLASSIFIKATIONER), 19)

    def test_r2_rigtige_sider_kandidatforekomster_pr_type_er_laast(self):
        # Låser forekomster (ikke unikke sha) på de rigtige sider; springer over hvis den
        # gitignorerede udgave ikke findes. Ingen bogtekst i testen, kun tal.
        import hashlib
        raa = os.path.join(
            os.path.dirname(__file__), "..", "..", "..", "..",
            "work_2018_saerudgave", "raw_370_384.txt",
        )
        if not os.path.exists(raa):
            self.skipTest("work_2018_saerudgave/raw_370_384.txt findes ikke")
        with open(raa, "rb") as fh:
            raa_bytes = fh.read()
        self.assertEqual(
            hashlib.sha256(raa_bytes).hexdigest(),
            "6c7337443b4b75056292566901afe6dbb12710be36f499cf0e0bebbe0e5d5046",
        )
        linjer = raa_bytes.decode("utf-8", errors="replace").splitlines()
        profile = segment.UDGAVE_PROFILER["2018-20-r2"]
        kandidater = segment.strukturkandidater(linjer, profile)
        self.assertEqual(len(kandidater), 107)
        self.assertEqual(len({k["sha256"] for k in kandidater}), 91)
        self.assertEqual(
            collections.Counter(
                profile["strukturklassifikationer"].get(k["sha256"]) for k in kandidater
            ),
            {
                "tekst": 41,
                "slaegtled": 20,
                "gruppebeskrivelse": 18,
                "gruppeindledning": 7,
                "aegteskab": 3,
                "efterskrift": 1,
                "billedtekst": 12,
                "overskriftsfortsaettelse": 5,
            },
        )
        # Tallene, som tørkørslen låser i facit (ingen stille placering af efterskriftslinjer).
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            _, rapport = segment.segmenter_stamtavle_generel(linjer, profile)
        self.assertEqual((rapport["uplacerede_linjer"], rapport["kontekstlinjer"]), (13, 6))
        self.assertEqual(rapport["ulaeste_overskrifter"], [])

    def _forloeb(self, tekst, klassifikationer=None):
        return [(i, art) for i, art, _ in segment.stamtavle_forloeb(
            tekst.split("\n"), profil_r2(klassifikationer))]

    def test_efterskrift_gaar_gennem_kandidatlaagen(self):
        # C1: efter efterskriften må en overskrift hverken klæbe stille til afsnittet eller
        # lade næste post arve forrige kontekst.
        anker = "(IV, 2)"
        slgt = "                                    Andet slægtled"
        post = "           8.        Hugo – Nævnt 1420."
        tekst = efter_linje(R2_OPDIGTET, anker, "", slgt, post)
        i = next(k for k, l in enumerate(tekst.split("\n")) if l == slgt)
        self.assertEqual(dict(self._forloeb(tekst))[i], "slaegtled")
        for ukendt in ("                     Prøvegruppens arvinger med NN:",
                       "                     Prøvegruppens arvinger med NN"):
            with self.subTest(ukendt=ukendt):
                tekst = efter_linje(R2_OPDIGTET, anker, "", ukendt, post)
                posts, rapport = segment_r2(tekst)
                self.assertEqual(len(rapport["ulaeste_overskrifter"]), 1)
                by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
                self.assertEqual((by["IV.8"]["kuld"], by["IV.8"]["aegteskab_kontekst"]), (None, None))
        # En ukendt billedtekst er ulæst; klassificeret som billedtekst er den uplaceret.
        billede = "                                          Ukendt prøvebillede"
        tekst = efter_linje(R2_OPDIGTET, anker, "", billede, post)
        _, rapport = segment_r2(tekst)
        self.assertEqual(len(rapport["ulaeste_overskrifter"]), 1)
        _, rapport = segment_r2(tekst, {sha_af(billede): "billedtekst"})
        self.assertEqual(rapport["ulaeste_overskrifter"], [])
        # billedtekst uden for en efterskrift (åben post) er ulæst
        tekst = efter_linje(R2_OPDIGTET, "6.        Frida", billede)
        _, rapport = segment_r2(tekst, {sha_af(billede): "billedtekst"})
        self.assertEqual(len(rapport["ulaeste_overskrifter"]), 1)

    def test_heuristisk_match_paa_ikke_kandidat_er_ulaest(self):
        # M1: en lang linje uden tegn/ordforråd, som aegteskab_re alligevel kan læse (»: –«).
        linje = " " * 21 + "med Ida Opdigt og hendes syntetiske kære mand Ole Prøve her: –"
        profile = profil_r2()
        self.assertIsNone(segment._strukturkandidat(linje, profile))
        tekst = efter_linje(R2_OPDIGTET, "6.        Frida", linje)
        posts, rapport = segment_r2(tekst)
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        self.assertEqual(len(rapport["ulaeste_overskrifter"]), 1)
        self.assertEqual(by["IV.6"]["raw_text"], "Frida – Nævnt 1360.")
        self.assertEqual(by["IV.7"]["aegteskab_kontekst"], None)

    def test_overskriftsfortsaettelse_kraever_lukket_post(self):
        fortsaet = " " * 36 + "fortsat med Ida (se nr. 2):"
        gruppe = " " * 26 + "Prøvegruppens børn med NN"
        kl = {sha_af(fortsaet): "overskriftsfortsaettelse", sha_af(gruppe): "gruppebeskrivelse"}
        # lukket post (efter gruppebeskrivelse): læst som kontekst
        tekst = efter_linje(R2_OPDIGTET, "6.        Frida", "", gruppe, fortsaet, "")
        posts, rapport = segment_r2(tekst, kl)
        self.assertEqual(rapport["ulaeste_overskrifter"], [])
        # åben post: ulæst
        tekst = efter_linje(R2_OPDIGTET, "6.        Frida", fortsaet)
        posts, rapport = segment_r2(tekst, kl)
        self.assertEqual(len(rapport["ulaeste_overskrifter"]), 1)
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        self.assertEqual(by["IV.6"]["raw_text"], "Frida – Nævnt 1360.")

    def test_klassifikationsfil_er_doven_og_afviser_dubletter(self):
        with tempfile.TemporaryDirectory() as mappe:
            defekt = os.path.join(mappe, "defekt.json")
            with open(defekt, "w", encoding="utf-8") as fh:
                fh.write("{ikke json")
            lazy = segment._LazyKlassifikationer(defekt)   # opretter uden at læse
            with self.assertRaises(ValueError):
                len(lazy)
            dubl = os.path.join(mappe, "dubl.json")
            sha = "0" * 64
            with open(dubl, "w", encoding="utf-8") as fh:
                fh.write('{"bog": {"%s": "tekst", "%s": "slaegtled"}}' % (sha, sha))
            with self.assertRaises(ValueError):
                segment._load_strukturklassifikationer(dubl)
        # en defekt profilfil vælter ikke import eller de øvrige profiler
        self.assertIn("2018-20", segment.UDGAVE_PROFILER)

    def test_eksisterende_profiler_uaendret(self):
        # sha'erne er målt på c13cd4e9 FØR den generelle profil kom til (byte-identisk output).
        import hashlib
        import warnings
        stoej = TestStoejregel
        koersler = {
            ("2018-20", "r2"): (R2_OPDIGTET, "6d771a67cbaeb422f470b4bf88c1dc4219f8cd972e140c8dd8a88622c8c0b32e"),
            ("2018-20-v2", "r2"): (R2_OPDIGTET, "3364da4fd11b34061d5c016be895de182a5b8a504b5fde2c84cfe04f4232f6be"),
            ("2018-20", "sidehoved"):
                (stoej.SIDEHOVED, "7e41f092f5509f8f235610ac0a693db02aaa4e6a3edd6f18be12a3c8717b6e9e"),
            ("2018-20-v2", "midtside"):
                (stoej.MIDTSIDE, "99d368b8169935e02b986b1549579810ad8aa8bad34a2805f5e8f4e733d2a86e"),
            ("1939", "lokal"): (TestLokalId.RAW, "c48e6b1e87befaa55c0476b188a8f4245838415be5fe3d74f1ca991b896df845"),
            ("1939-v2", "lokal"): (TestLokalId.RAW, "0a672d8f3783680163fb9fa964a9852e42875d6f3e8c6b542756e599a6209c69"),
        }
        for (udgave, navn), (tekst, forventet) in koersler.items():
            with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as fh:
                fh.write(tekst); sti = fh.name
            try:
                ud, fejl = io.StringIO(), io.StringIO()
                # segment.main lukker ikke sin fil; under unittest ville ResourceWarning (med den
                # tilfældige tmp-sti) ellers havne i stderr og gøre sha'en ikke-deterministisk.
                with warnings.catch_warnings(), contextlib.redirect_stdout(ud), \
                        contextlib.redirect_stderr(fejl):
                    warnings.simplefilter("ignore", ResourceWarning)
                    segment.main(sti, udgave=udgave)
            finally:
                os.unlink(sti)
            faktisk = hashlib.sha256((ud.getvalue() + "\x00" + fejl.getvalue()).encode("utf-8")).hexdigest()
            self.assertEqual(faktisk, forventet, (udgave, navn))
        p = segment.UDGAVE_PROFILER
        self.assertIs(p["2018-20"]["segmenter"], segment._segment_2018_20)
        self.assertIs(p["1939"]["segmenter"], segment._segment_1939)
        self.assertIs(p["1939-v2"]["segmenter"], segment._segment_1939_v2)
        self.assertEqual(segment.LINJE_NAME.pattern, r'^[A-ZÆØÅ0-9 .]*\bLINJEN?\b[A-ZÆØÅ0-9 .]*$')
        self.assertEqual(p["2018-20-r2"]["noise_rule"], "page_header")

    def test_ukendt_overskrift_stopper(self):
        # (a) En overskrift, grammatikken ikke kan læse, efter en post: den må hverken klæbe
        # til posten eller lade næste post arve den forrige kontekst — og kørslen afviger.
        tekst = efter_linje(R2_OPDIGTET, "6.        Frida", "",
                            "                     uklassificeret prøveforløb:", "")
        posts, rapport = segment_r2(tekst)
        by = {p["lokal_id"]: p for p in posts if p["lokal_id"]}
        self.assertEqual(rapport["pr_linje"], {"IV": 7, "V": 2, "VI": 4})       # tallene alene ser intet
        self.assertEqual(len(rapport["ulaeste_overskrifter"]), 1)
        self.assertEqual(by["IV.6"]["raw_text"], "Frida – Nævnt 1360.")
        self.assertEqual((by["IV.7"]["kuld"], by["IV.7"]["aegteskab_kontekst"]), (None, None))
        self.assertIn("ulaeste_overskrifter", [a["felt"] for a in segment.afvigelser_fra_facit(rapport, R2_FACIT)])
        # (b) En ukendt gruppeform midt mellem poster er også en ulæst overskrift.
        _, rapport_b = segment_r2(efter_linje(
            R2_OPDIGTET, "5.        Erik", "", "                     Prøvegruppens efterkommere:", ""))
        self.assertEqual(len(rapport_b["ulaeste_overskrifter"]), 1)
        # (c) En linje uden overskrift og uden sidehoved: romertallet bliver kuld, og linjens poster
        # lander i den forrige linje -> tal, dubletter og afvigelse; aldrig en stille placering.
        uden = "\n".join(l for l in R2_OPDIGTET.split("\n") if "VI linje" not in l)
        posts_c, rapport_c = segment_r2(uden)
        afv = segment.afvigelser_fra_facit(rapport_c, R2_FACIT)
        felter = {a["felt"] for a in afv}
        self.assertEqual(rapport_c["pr_linje"], {"IV": 7, "V": 6})
        self.assertTrue({"VI", "V", "dubletter"} <= felter, afv)
        # (d) En linjeoverskrift uden romertal kan ikke give linjen et nummer: ulæst.
        _, rapport_d = segment_r2(efter_linje(R2_OPDIGTET, "2.        Inge", "",
                                              "                                  Den tredje linje", ""))
        self.assertEqual(len(rapport_d["ulaeste_overskrifter"]), 1)
        # Rapporten har kun tal og romertal, aldrig tekst.
        self.assertNotIn("ægteskab", repr(rapport))
        self.assertNotIn("Frida", repr(rapport))


if __name__ == "__main__":
    unittest.main()

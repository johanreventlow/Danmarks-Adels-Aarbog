"""7b L2/L3, opgave 3: udsnit af bogens ord. Alle navne, steder, godser og årstal er opdigtede."""
import json
import random
import re
import sys
import unicodedata
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
import faktatillaeg_udsnit as fu  # noqa: E402

HEL_TEKST = ("titel", "tilnavn", "floruit", "dekoration")
EMBEDER = ("embede", "hofembede", "grad", "tjeneste", "udnaevnelse", "afsked")
DATO_STED = ("begravelse", "dåb", "fødsel", "død")
ALLE = HEL_TEKST + DATO_STED + ("vielse", "ejerskab", "erhvervelse") + EMBEDER + ("andet",)


def svar(slags, tekst):
    """(delenes ord, form, aaben) og kontrol af det, der altid skal gælde for et svar fra del_op."""
    u = fu.del_op(slags, tekst)
    assert set(u) == {"dele", "form", "aaben"}
    fu.tjek_udsnit(slags, tekst, u)
    ord_ = {}
    slut = 0
    for navn, (fra, til) in sorted(u["dele"].items(), key=lambda d: d[1]):
        assert 0 <= slut <= fra < til <= len(tekst)
        ord_[navn] = tekst[fra:til]
        assert ord_[navn] == ord_[navn].strip()
        slut = til
    if u["aaben"] is not None:
        assert u["dele"] == {} and u["form"] is None
    return ord_, u["form"], u["aaben"]


@pytest.mark.parametrize("slags", HEL_TEKST)
@pytest.mark.parametrize("tekst", ["greve", "nævnt 1388-1412", "den Lange", "R.* 1700 og DM."])
def test_hel_tekst(slags, tekst):
    assert svar(slags, tekst) == ({}, None, None)


def test_formatets_eksempel():
    assert fu.del_op("ejerskab", "Prøvegaard 1700-10") == {
        "dele": {"navn": [0, 10], "periode": [11, 18]}, "form": None, "aaben": None}
    assert json.loads(json.dumps(fu.del_op("ejerskab", "Prøvegaard 1700-10")))["dele"]["periode"] == [11, 18]


LUKKEDE = [
    # ejerskab
    ("ejerskab", "Prøvegaard 1700-10", {"navn": "Prøvegaard", "periode": "1700-10"}),
    ("ejerskab", "Prøvegaard ca. 1410-†", {"navn": "Prøvegaard", "periode": "ca. 1410-†"}),
    ("ejerskab", "til Prøvegaard", {"navn": "Prøvegaard"}),
    ("ejerskab", "Til Prøvegaard 1700.", {"navn": "Prøvegaard", "periode": "1700"}),
    ("ejerskab", "Prøvegaard, Opdigt S., 1700", {"navn": "Prøvegaard", "sted": "Opdigt S.", "periode": "1700"}),
    ("ejerskab", "Prøvegaard i Opdigt S. 1700", {"navn": "Prøvegaard", "sted": "Opdigt S.", "periode": "1700"}),
    ("ejerskab", "Prøvegaard, Opdigt S., Prøve H.", {"navn": "Prøvegaard", "sted": "Opdigt S., Prøve H."}),
    ("ejerskab", "Prøvegaard (Opdigt S.) 1700", {"navn": "Prøvegaard", "sted": "Opdigt S.", "periode": "1700"}),
    ("ejerskab", "Prøvegaard (1700-10)", {"navn": "Prøvegaard", "periode": "1700-10"}),
    ("ejerskab", "Pantegaard 1700", {"navn": "Pantegaard", "periode": "1700"}),
    ("ejerskab", "Andelsholm 1700", {"navn": "Andelsholm", "periode": "1700"}),
    ("ejerskab", "Store Prøvegaard 1700–†", {"navn": "Store Prøvegaard", "periode": "1700–†"}),
    ("ejerskab", "Øster-Prøvegaard -1428-", {"navn": "Øster-Prøvegaard", "periode": "-1428-"}),
    ("ejerskab", "Grevskabet Prøve -1700", {"navn": "Grevskabet Prøve", "periode": "-1700"}),
    ("ejerskab", "ejede Prøvegaard til 1780", {"navn": "Prøvegaard", "periode": "til 1780"}),
    ("ejerskab", "herre til Prøvegaard 1700", {"navn": "Prøvegaard", "periode": "1700"}),
    ("ejerskab", "ejer af Prøvegaard i 1700", {"navn": "Prøvegaard", "periode": "1700"}),
    ("ejerskab", "Prøvegaard 3. maj 1700-1. juni 1710", {"navn": "Prøvegaard", "periode": "3. maj 1700-1. juni 1710"}),
    ("ejerskab", "Prøvegaard 1798-1802", {"navn": "Prøvegaard", "periode": "1798-1802"}),
    ("ejerskab", "1700-10 til Prøvegaard", {"navn": "Prøvegaard", "periode": "1700-10"}),
    # erhvervelse
    ("erhvervelse", "købte 1700 Prøvegaard", {"maade": "købte", "periode": "1700", "navn": "Prøvegaard"}),
    ("erhvervelse", "arvede Prøvegaard 1700", {"maade": "arvede", "navn": "Prøvegaard", "periode": "1700"}),
    ("erhvervelse", "1700 købte Prøvegaard", {"periode": "1700", "maade": "købte", "navn": "Prøvegaard"}),
    ("erhvervelse", "Købte i 1700 Prøvegaard, Opdigt S.",
     {"maade": "Købte", "periode": "1700", "navn": "Prøvegaard", "sted": "Opdigt S."}),
    # embede, hofembede, grad, tjeneste
    ("embede", "amtmand i Prøveamt 1700-10", {"rolle": "amtmand", "navn": "Prøveamt", "periode": "1700-10"}),
    ("embede", "Amtmand over Prøve amt 1700", {"rolle": "Amtmand", "navn": "Prøve amt", "periode": "1700"}),
    ("embede", "1700 amtmand paa Prøvestift", {"periode": "1700", "rolle": "amtmand", "navn": "Prøvestift"}),
    ("embede", "herredsfoged i Prøve Herred 1700", {"rolle": "herredsfoged", "navn": "Prøve Herred", "periode": "1700"}),
    ("embede", "lensmand paa Prøve Len 1500", {"rolle": "lensmand", "navn": "Prøve Len", "periode": "1500"}),
    ("hofembede", "kammerjunker 1700", {"rolle": "kammerjunker", "periode": "1700"}),
    ("grad", "oberst 1700", {"rolle": "oberst", "periode": "1700"}),
    ("grad", "blev oberst i 1700", {"rolle": "oberst", "periode": "1700"}),
    ("grad", "Oberstløjtnant", {"rolle": "Oberstløjtnant"}),
    ("tjeneste", "kaptajn ved Prøve Regiment 1700-10",
     {"rolle": "kaptajn", "navn": "Prøve Regiment", "periode": "1700-10"}),
    # udnævnelse og afsked
    ("udnaevnelse", "udnævnt til amtmand i Prøveamt 3. maj 1700",
     {"rolle": "amtmand", "navn": "Prøveamt", "periode": "3. maj 1700"}),
    ("udnaevnelse", "blev 1700 oberst", {"periode": "1700", "rolle": "oberst"}),
    ("udnaevnelse", "udnævnt 1700 til oberst.", {"periode": "1700", "rolle": "oberst"}),
    ("afsked", "afsked som oberst 1710", {"rolle": "oberst", "periode": "1710"}),
    ("afsked", "fik sin afsked som oberst 1710", {"rolle": "oberst", "periode": "1710"}),
    ("afsked", "1710 afskediget som amtmand i Prøveamt", {"periode": "1710", "rolle": "amtmand", "navn": "Prøveamt"}),
    # dato med sted
    ("begravelse", "begr. 3. maj 1700 i Prøvekirke", {"dato": "3. maj 1700", "sted": "Prøvekirke"}),
    ("begravelse", "begravet i Prøve Kirke 1700", {"sted": "Prøve Kirke", "dato": "1700"}),
    ("begravelse", "begr. s.st.", {"sted": "s.st."}),
    ("begravelse", "3. maj 1700 i s.st.", {"dato": "3. maj 1700", "sted": "s.st."}),
    ("dåb", "døbt den 3/5 1700 smst.", {"dato": "3/5 1700", "sted": "smst."}),
    ("fødsel", "f. 3 Febr. 1700 paa Prøvegaard", {"dato": "3 Febr. 1700", "sted": "Prøvegaard"}),
    ("død", "† ca. 1700", {"dato": "ca. 1700"}),
    ("død", "død før 1700 i Prøve S.", {"dato": "før 1700", "sted": "Prøve S."}),
    ("død", "3.5.1700", {"dato": "3.5.1700"}),
    # vielse
    ("vielse", "g. 3. maj 1700 i Prøvekirke m. Else Prøvedatter",
     {"dato": "3. maj 1700", "sted": "Prøvekirke", "aegtefaelle": "Else Prøvedatter"}),
    ("vielse", "Gift 1° m. Else Prøvedatter", {"aegtefaelle": "Else Prøvedatter"}),
    ("vielse", "Gift 2º 1700 m. Else Prøvedatter.", {"dato": "1700", "aegtefaelle": "Else Prøvedatter"}),
    ("vielse", "g. 1700", {"dato": "1700"}),
    ("vielse", "g. 1700 m. Else Prøvedatter, f. 1680, † 1720, datter af Jens Opdigtsen til Prøvegaard",
     {"dato": "1700", "aegtefaelle": "Else Prøvedatter"}),
    ("vielse", "g. m. Else Prøvedatter, f. 3. maj 1680, † ca. 1720", {"aegtefaelle": "Else Prøvedatter"}),
    ("vielse", "g. m. Else Prøvedatter f. 1680", {"aegtefaelle": "Else Prøvedatter"}),
    ("vielse", "g. m. Frøken Else von Prøve (F.: Jens Opdigtsen)", {"aegtefaelle": "Else von Prøve"}),
    ("vielse", "g. m. Else M. Prøve, enke efter Jens Opdigtsen", {"aegtefaelle": "Else M. Prøve"}),
    ("vielse", "g. m. Maj Prøvedatter", {"aegtefaelle": "Maj Prøvedatter"}),
    ("vielse", "g. maj 1700 m. August Opdigtsen", {"dato": "maj 1700", "aegtefaelle": "August Opdigtsen"}),
    ("vielse", "g. 1700 i Prøvekirke, m. Else Prøvedatter",
     {"dato": "1700", "sted": "Prøvekirke", "aegtefaelle": "Else Prøvedatter"}),
    ("begravelse", "begr. i Prøvekirke, 3. maj 1700", {"sted": "Prøvekirke", "dato": "3. maj 1700"}),
    ("grad", "Oberst-Lieutenant 1700", {"rolle": "Oberst-Lieutenant", "periode": "1700"}),
    ("ejerskab", "Vester Prøve Kloster 1700", {"navn": "Vester Prøve Kloster", "periode": "1700"}),
    ("tjeneste", "major ved Prøve Jyske Infanteriregiment",
     {"rolle": "major", "navn": "Prøve Jyske Infanteriregiment"}),
]


@pytest.mark.parametrize("slags,tekst,ventet", LUKKEDE)
def test_lukkede(slags, tekst, ventet):
    assert svar(slags, tekst) == (ventet, None, None)


@pytest.mark.parametrize("slags,tekst,ventet", [
    ("embede", "nævnt som amtmand 1700", {"rolle": "amtmand", "periode": "1700"}),
    ("embede", "var amtmand i Prøveamt 1700", {"rolle": "amtmand", "navn": "Prøveamt", "periode": "1700"}),
    ("hofembede", "nævnt 1700 som hofjunker", {"periode": "1700", "rolle": "hofjunker"}),
    ("grad", "1700 nævnt som oberst", {"periode": "1700", "rolle": "oberst"}),
])
def test_naevnt(slags, tekst, ventet):
    assert svar(slags, tekst) == (ventet, "naevnt", None)


AABNE = [
    # ejerskab: flere navne
    ("ejerskab", "Prøvegaard og Opdigtsholm 1700", "FLERE_NAVNE"),
    ("ejerskab", "Prøvegaard, Opdigtsholm, 1700", "FLERE_NAVNE"),
    ("ejerskab", "Prøvegaard med Opdigtsholm 1700", "FLERE_NAVNE"),
    ("ejerskab", "til Prøvegaard og til Opdigtsholm", "FLERE_NAVNE"),
    # ejerform
    ("ejerskab", "Prøvegaard i pant 1700", "EJERFORM"),
    ("ejerskab", "Prøvegaard i Pant 1700", "EJERFORM"),
    ("ejerskab", "medejer af Prøvegaard", "EJERFORM"),
    ("ejerskab", "Medejer af Prøvegaard", "EJERFORM"),
    ("ejerskab", "forpagtede Prøvegaard", "EJERFORM"),
    ("ejerskab", "havde Prøvegaard til leje", "EJERFORM"),
    ("ejerskab", "Prøvegaard i leje 1700", "EJERFORM"),
    ("ejerskab", "lejet Prøvegaard 1700", "EJERFORM"),
    ("ejerskab", "lejer af Prøvegaard", "EJERFORM"),
    ("ejerskab", "lejede Prøvegaard", "EJERFORM"),
    ("ejerskab", "bortforpagtet Prøvegaard", "EJERFORM"),
    ("ejerskab", "halvdelen af Prøvegaard", "EJERFORM"),
    ("ejerskab", "Halvdelen af Prøvegaard 1700", "EJERFORM"),
    ("ejerskab", "Halve Prøvegaard 1700", "EJERFORM"),
    ("ejerskab", "Prøvegaard (pantsat 1700)", "EJERFORM"),
    ("ejerskab", "panthaver i Prøvegaard", "EJERFORM"),
    ("ejerskab", "Prøvegaard sammen med Jens Opdigtsen", "EJERFORM"),
    ("ejerskab", "en tredjedel af Prøvegaard", "EJERFORM"),
    ("erhvervelse", "købte halvdelen af Prøvegaard 1700", "EJERFORM"),
    # forlening
    ("ejerskab", "forlenet med Prøvegaard 1700", "FORLENING"),
    ("ejerskab", "Forlenet med Prøvegaard", "FORLENING"),
    ("ejerskab", "lensmand på Prøvegaard", "FORLENING"),
    ("ejerskab", "Lensmand paa Prøvegaard", "FORLENING"),
    ("ejerskab", "Prøvegaard i forlening 1700", "FORLENING"),
    ("ejerskab", "havde Prøvegaard i len", "FORLENING"),
    ("ejerskab", "Prøve Len 1700", "FORLENING"),
    ("erhvervelse", "fik 1700 Prøvegaard i Forlening", "FORLENING"),
    # datoer
    ("ejerskab", "Prøvegaard 1700-10 og 1715-20", "FLERE_DATOER"),
    ("ejerskab", "Prøvegaard 1700, 1705", "FLERE_DATOER"),
    ("vielse", "g. 1700 el. 1701 m. Else Prøvedatter", "FLERE_DATOER"),
    ("vielse", "g. 1700 eller 1701", "FLERE_DATOER"),
    ("vielse", "g. 1700 i Prøveby 3. maj 1701", "FLERE_DATOER"),
    ("vielse", "g. 1700-10 m. Else Prøvedatter", "FLERE_DATOER"),
    ("død", "† 1700-10", "FLERE_DATOER"),
    ("død", "† 1700 el. 1701", "FLERE_DATOER"),
    ("begravelse", "begr. 3. maj 1700 el. 4. maj 1700", "FLERE_DATOER"),
    ("embede", "amtmand 1700, 1705", "FLERE_DATOER"),
    # embeder
    ("embede", "amtmand og kammerherre 1700", "FLERE_EMBEDER"),
    ("embede", "Amtmand, Kammerherre", "FLERE_EMBEDER"),
    ("embede", "amtmand i Prøveamt Kammerherre 1700", "FLERE_EMBEDER"),
    ("afsked", "afsked som oberst 1710 med rang af general", "FLERE_EMBEDER"),
    ("tjeneste", "i opdigtet tjeneste 1700", "ROLLE_MANGLER"),
    ("afsked", "afsked 1710", "ROLLE_MANGLER"),
    ("grad", "", "ROLLE_MANGLER"),
    ("embede", "amtmand i Prøveamt og Opdigtamt", "FLERE_NAVNE"),
    ("vielse", "g. m. Else Prøvedatter og Karen Opdigtsdatter", "FLERE_NAVNE"),
    # rest
    ("erhvervelse", "solgte Prøvegaard 1710", "REST"),
    ("erhvervelse", "købte og solgte Prøvegaard", "REST"),
    ("erhvervelse", "arvede efter faderen Prøvegaard", "REST"),
    ("erhvervelse", "købte 1700 Prøvegaard af Jens Opdigtsen", "REST"),
    ("erhvervelse", "Prøvegaard købte Jens", "REST"),
    ("ejerskab", "", "REST"),
    ("ejerskab", "   ", "REST"),
    ("ejerskab", "1700", "REST"),
    ("ejerskab", "til", "REST"),
    ("ejerskab", "arvede Prøvegaard", "REST"),
    ("ejerskab", "solgte Prøvegaard 1710", "REST"),
    ("ejerskab", "Prøvegaard 1710-02", "REST"),
    ("ejerskab", "Prøvegaard 1710-1702", "REST"),
    ("ejerskab", "Prøvegaard 1700?", "REST"),
    ("ejerskab", "Prøvegaard 17000", "REST"),
    ("ejerskab", "Prøvegaard 1.700", "REST"),
    ("ejerskab", "Prøvegaard 1700-1", "REST"),
    ("ejerskab", "Prøvegaard 1700/01", "REST"),
    ("ejerskab", "Prøvegaard Opdigt S. 1700", "REST"),
    ("ejerskab", "Prøvegaard 1700, solgt", "REST"),
    ("ejerskab", "Prøvegaard 1700 (solgt 1710)", "FLERE_DATOER"),
    ("ejerskab", "Prøve Herred 1700", "REST"),
    ("ejerskab", "Prøve Kirke 1700", "REST"),
    ("ejerskab", "Amtmand paa Prøvegaard", "REST"),
    ("ejerskab", "gods i Prøve S.", "REST"),
    ("ejerskab", "Prøvegaard 1700 ²", "REST"),
    ("ejerskab", "Prøvegaard\u200b1700", "REST"),
    ("ejerskab", "Prøvegaard\x001700", "REST"),
    ("ejerskab", "Prøvegaard １７００", "REST"),
    ("ejerskab", "((Prøvegaard))", "REST"),
    ("ejerskab", "Prøvegaard (1700", "REST"),
    ("ejerskab", "Prøvegaard 1700)", "REST"),
    ("embede", "virkelig geheimeraad 1700", "REST"),
    ("embede", "amtmand fra 1700", "REST"),
    ("embede", "amtmand i Prøveamt i Opdigtby", "REST"),
    ("embede", "amtmand i 1700 Prøveamt", "REST"),
    ("hofembede", "page hos Dronning Opdigta", "REST"),
    ("tjeneste", "adjudant ved Prins Opdigt", "REST"),
    ("tjeneste", "kaptajn Prøve Regiment", "REST"),
    ("udnaevnelse", "var oberst 1700", "REST"),
    ("udnaevnelse", "afsked som oberst 1700", "REST"),
    ("afsked", "oberst 1710", "REST"),
    ("afsked", "udnævnt til oberst 1710", "REST"),
    ("død", "† 1700 i slaget ved Prøveby", "REST"),
    ("død", "f. 1700", "REST"),
    ("død", "†", "REST"),
    ("begravelse", "bisat 1700", "REST"),
    ("begravelse", "begr. s.å.", "REST"),
    ("begravelse", "begr. 3. maj s.å. i Prøvekirke", "REST"),
    ("begravelse", "3. maj 1700 Prøvekirke", "REST"),
    ("vielse", "g. m. Else Prøvedatter 3. maj 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, 3. maj 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter i Prøvekirke 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680, viet 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680, g. 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, 2° m. Karen Opdigtsdatter", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680, 2° m. Karen Opdigtsdatter", "REST"),
    ("vielse", "g. m. Else Prøvedatter til Prøvegaard", "REST"),
    ("vielse", "g. m.", "REST"),
    ("vielse", "g. 1700 Else Prøvedatter", "REST"),
    ("vielse", "trolovet 1700 m. Else Prøvedatter", "REST"),
    ("vielse", "g. 1700 m. en datter af Jens Opdigtsen", "REST"),
    ("vielse", "g. m. Else Prøvedatter Skilt.", "REST"),
    ("vielse", "g. , m. Else Prøvedatter", "REST"),
    # et ukendt ord med stort må aldrig glide med ind i et navn
    ("ejerskab", "Afstod Prøvegaard 1700", "REST"),
    ("ejerskab", "Mistede Prøvegaard", "REST"),
    ("erhvervelse", "Testamenterede Prøvegaard 1700", "REST"),
    ("embede", "amtmand i Prøveamt Afskediget", "REST"),
    ("embede", "amtmand i Prøveby Fradømt", "REST"),
    ("tjeneste", "oberst i Pension 1700", "REST"),
    ("tjeneste", "kaptajn i Reserven", "REST"),
    ("død", "† i Aaret 1700", "REST"),
    ("død", "† i Slaget ved Prøveby", "REST"),
    ("ejerskab", "Prøvegaard-1700", "REST"),
    ("ejerskab", "Prøvegaard - 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680, viedes 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680, 3. maj 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680, den 3. maj 1700", "REST"),
    ("vielse", "g. m. Greven", "REST"),
    ("embede", "amtmand i Aaret 1700", "REST"),
    ("tjeneste", "oberst i Unaade 1700", "REST"),
    ("død", "† 1700 paa Rejse", "REST"),
    ("begravelse", "begr. 1700 i Prøvekirke Barnløs", "REST"),
]


# Titler og roller foran ægtefællen er ikke en del af navnet; almindelige stednavne og regimenter går stadig igennem.
@pytest.mark.parametrize("slags,tekst,ventet", [
    ("vielse", "g. m. Greve Jens Opdigtsen", {"aegtefaelle": "Jens Opdigtsen"}),
    ("vielse", "g. 1700 m. Oberst Jens Opdigtsen", {"dato": "1700", "aegtefaelle": "Jens Opdigtsen"}),
    ("vielse", "g. m. Frue Else Prøvedatter", {"aegtefaelle": "Else Prøvedatter"}),
    ("begravelse", "begr. i Vor Frue Kirke 1700", {"sted": "Vor Frue Kirke", "dato": "1700"}),
    ("tjeneste", "oberst ved Kongens Livregiment", {"rolle": "oberst", "navn": "Kongens Livregiment"}),
])
def test_titler_og_navne(slags, tekst, ventet):
    assert svar(slags, tekst) == (ventet, None, None)


# Et navn godtages kun, når noget viser, at det er et navn. Ordene her (Vrøvlet, Embedet, Døden, Duel) er ikke
# valgt efter nogen ordliste i koden.
AABNE += [
    # organisation: institutionsord eller -endelse, også ved ét ord
    ("embede", "amtmand i Prøvekøbing 1700", "REST"),
    ("embede", "amtmand i Vrøvlet 1700", "REST"),
    ("embede", "amtmand i Embedet 1700", "REST"),
    ("grad", "oberst ved Døden 1710", "REST"),
    ("grad", "oberst i Duel 1710", "REST"),
    ("embede", "1700 amtmand paa Prøveø", "REST"),
    ("embede", "lensmand paa Prøvegaard 1500", "REST"),
    ("embede", "amtmand over Prøveamt Opdigtamt", "REST"),
    ("embede", "amtmand i Prøve Dalen 1700", "REST"),
    ("embede", "amtmand i Gesamt 1700", "REST"),
    ("embede", "amtmand i Kontoret 1700", "REST"),
    ("grad", "oberst ved Frue Regiment 1700", "REST"),
    # vielse: uden dato i hovedet må intet andet årstal stå i halen
    ("vielse", "g. m. Else Prøvedatter (f. 1680) 3. maj 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680. 3. maj 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680; i Prøvekirke 1700", "REST"),
    ("vielse", "g. m. Else Prøvedatter, datter af Jens Opdigtsen 3. maj 1700 i Prøvekirke", "REST"),
    ("vielse", "g. m. Else Prøvedatter, enke 1700, m. Karen Opdigtsdatter", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680, og Karen Opdigtsdatter", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 3. maj 1680 el. 1681", "REST"),
    ("vielse", "g. 1700 m. Else Prøvedatter, f. 1680, med Karen Opdigtsdatter", "REST"),
    ("vielse", "g. 1700 m. Else Prøvedatter, datter af Jens og Karen", "REST"),
    ("vielse", "g. 1700 med Bevilling", "REST"),
    ("vielse", "g. 1700 med Vrøvlet", "REST"),
    ("vielse", "g. m. Doktor Jens Opdigtsen", "REST"),
    ("vielse", "g. 1700 med Kongelig Bevilling", "REST"),
    ("vielse", "g. 1700 m. Kongelig Bevilling", "REST"),
    ("vielse", "g. m. Stor Pragt", "REST"),
    ("vielse", "g. m. Prøvedatter", "REST"),
    ("ejerskab", "Bryllupsgave 1700", "REST"),
    ("ejerskab", "Bispesæde 1700", "REST"),
    ("erhvervelse", "arvede Landsby 1700", "REST"),
    ("grad", "oberst ved Regimentet 1700", "REST"),
    ("embede", "amtmand i Amtet 1700", "REST"),
    ("begravelse", "begr. 1700 i Kirke", "REST"),
    ("begravelse", "begr. 1700 i Kloster", "REST"),
    ("embede", "amtmand i Prøveby Prøveamt", "REST"),
    ("vielse", "g. m. Else Prøvedatter Opdigt Kirke", "REST"),
    ("vielse", "g. m. E Prøvedatter", "REST"),
    # gods: forled, efterled og artsord alene er aldrig et navn; et ukendt ord kræver endelse eller »til«
    ("erhvervelse", "arvede Penge 1700", "REST"),
    ("erhvervelse", "købte 1700 Jord", "REST"),
    ("ejerskab", "Hus i Opdigt S. 1700", "REST"),
    ("ejerskab", "Afstod 1700", "REST"),
    ("ejerskab", "Vrøvlet 1700", "REST"),
    ("erhvervelse", "købte Vrøvlet 1700", "REST"),
    ("ejerskab", "ejede Vrøvlet 1700", "REST"),
    ("ejerskab", "Slot 1700", "REST"),
    ("ejerskab", "Store 1700", "REST"),
    ("ejerskab", "Grevskabet 1700", "REST"),
    ("ejerskab", "Enkesæde 1700", "REST"),
    ("ejerskab", "Arvefæste 1700", "REST"),
    ("ejerskab", "til Penge 1700", "REST"),
    ("ejerskab", "til Jord", "REST"),
    ("ejerskab", "til Store 1700", "REST"),
    ("ejerskab", "til Slot", "REST"),
    ("ejerskab", "til Å 1700", "REST"),
    ("erhvervelse", "købte Halvgaard 1700", "REST"),
    ("erhvervelse", "købte til Prøvegaard 1700", "REST"),
    ("ejerskab", "Prøvelen 1700", "FORLENING"),
    ("ejerskab", "til Prøvelehn", "FORLENING"),
    ("ejerskab", "Prøvegaard 1/2 1700", "EJERFORM"),
    ("ejerskab", "1/3 af Prøvegaard 1700", "EJERFORM"),
    ("ejerskab", "Prøvegaard (2/3) 1700", "EJERFORM"),
    ("ejerskab", "Prøvegaard ¾", "EJERFORM"),
    ("erhvervelse", "købte Prøvegaard 3/4 1700", "EJERFORM"),
    # dødsmåde og omstændigheder er ikke steder
    ("død", "† 1700 ved Drukning", "REST"),
    ("død", "† 1700 i Duel", "REST"),
    ("begravelse", "begr. 1700 i Stilhed", "REST"),
    ("død", "† 1700 i Maj", "REST"),
    ("død", "† 1700 i Å", "REST"),
    ("fødsel", "f. 1700 i København Jens", "REST"),
    ("fødsel", "f. 1700 i Prøveby Else", "REST"),
    ("begravelse", "begr. 1700 i Maj Kirke", "REST"),
    ("begravelse", "begr. 1700 i Prøvekirke Opdigtkirke", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680, anden Hustru Karen Opdigtsdatter", "REST"),
    ("vielse", "g. m. Else Prøvedatter, f. 1680. Karen Opdigtsdatter", "REST"),
    ("embede", "amtmand i Maj Regiment 1700", "REST"),
    ("ejerskab", "til Maj", "REST"),
    ("ejerskab", "til Rigsgreve 1700", "REST"),
    ("ejerskab", "til Døden 1700", "REST"),
    ("fødsel", "f. 1/2 1700 i Å", "REST"),
    ("begravelse", "begr. 1700 i Prøve Maj", "REST"),
    # umulige datoer
    ("fødsel", "f. 31. februar 1700", "REST"),
    ("fødsel", "f. 31/4 1700", "REST"),
    ("fødsel", "f. 29. februar 1701", "REST"),
    ("fødsel", "f. 31.6.1700", "REST"),
    ("vielse", "g. 31. april 1700", "REST"),
    ("ejerskab", "Prøvegaard 1. maj 1700-31. juni 1710", "REST"),
    ("embede", "amtmand 31. nov. 1700", "REST"),
]

LUKKEDE_POSITIVE = [
    ("embede", "amtmand i Prøveby Amt", {"rolle": "amtmand", "navn": "Prøveby Amt"}),
    ("vielse", "g. m. Else Nielsdatter Prøve", {"aegtefaelle": "Else Nielsdatter Prøve"}),
    ("ejerskab", "til Vrøvlet 1700", {"navn": "Vrøvlet", "periode": "1700"}),
    ("ejerskab", "ejer af Vrøvlet", {"navn": "Vrøvlet"}),
    ("ejerskab", "Baroniet Vrøvlet", {"navn": "Baroniet Vrøvlet"}),
    ("ejerskab", "Prøvedal 1700", {"navn": "Prøvedal", "periode": "1700"}),
    ("fødsel", "f. 29. februar 1696", {"dato": "29. februar 1696"}),
    ("fødsel", "f. 1/2 1700", {"dato": "1/2 1700"}),
    ("fødsel", "f. 29. februar 1600 i Prøveby", {"dato": "29. februar 1600", "sted": "Prøveby"}),
    ("vielse", "g. 1700 med Else Prøvedatter", {"dato": "1700", "aegtefaelle": "Else Prøvedatter"}),
    ("vielse", "g. m. Rigsgrevinde Else Prøvedatter", {"aegtefaelle": "Else Prøvedatter"}),
    ("vielse", "g. m. Else von der Prøve", {"aegtefaelle": "Else von der Prøve"}),
    ("vielse", "g. 1700 m. Else Prøvedatter, datter af Jens Opdigtsen (1640-1699)",
     {"dato": "1700", "aegtefaelle": "Else Prøvedatter"}),
]


@pytest.mark.parametrize("slags,tekst,ventet", LUKKEDE_POSITIVE)
def test_positive_tegn(slags, tekst, ventet):
    assert svar(slags, tekst) == (ventet, None, None)


def test_slutkontrollen_i_del_op(monkeypatch):
    """Giver reglerne et udsnit, der ikke er hele ord, svarer del_op REST i stedet for at sende det videre."""
    monkeypatch.setattr(fu, "_ejer", lambda slags, r: ({"navn": [0, 5]}, None))
    assert fu.del_op("ejerskab", "Prøvegaard") == {"dele": {}, "form": None, "aaben": "REST"}


@pytest.mark.parametrize("slags,tekst,kode", AABNE)
def test_aabne(slags, tekst, kode):
    assert svar(slags, tekst) == ({}, None, kode)


def test_usaedvanlige_mellemrum():
    tekst = "\u00a0 begr.\u00a03.\u2009maj\t1700\u202fi\nPrøvekirke \u2003"
    assert svar("begravelse", tekst) == (
        {"dato": "3.\u2009maj\t1700", "sted": "Prøvekirke"}, None, None)


def test_kombinerede_accenttegn_foran_udsnittet():
    tekst = unicodedata.normalize("NFD", "Prøvegård 1700")
    assert len(tekst) == 15
    assert fu.del_op("ejerskab", tekst)["dele"] == {"navn": [0, 10], "periode": [11, 15]}
    assert svar("ejerskab", tekst)[0] == {"navn": unicodedata.normalize("NFD", "Prøvegård"), "periode": "1700"}
    tekst = unicodedata.normalize("NFD", "nævnt som amtmand i Åprøveamt 1700")
    assert svar("embede", tekst)[0]["navn"] == unicodedata.normalize("NFD", "Åprøveamt")
    tekst = unicodedata.normalize("NFD", "købte 1700 Åprøvegård")
    assert svar("erhvervelse", tekst)[0]["maade"] == unicodedata.normalize("NFD", "købte")


def test_blød_bindestreg_i_navnet():
    assert svar("ejerskab", "Prøve\u00adgaard 1700")[0]["navn"] == "Prøve\u00adgaard"


def test_ukendt_slags():
    for kald in (lambda: fu.del_op("Ejerskab", "Prøvegaard"),
                 lambda: fu.tjek_udsnit("gods", "Prøvegaard", {"dele": {}, "form": None})):
        with pytest.raises(fu.UdsnitFejl) as e:
            kald()
        assert str(e.value) == "FAKTATILLAEG_SLAGS_UKENDT"


def test_andet_har_ingen_dele():
    assert svar("andet", "cand. jur. 1700") == ({}, None, None)


def test_delnavnene_er_planens():
    assert fu.DELE == {
        "titel": (), "tilnavn": (), "floruit": (), "dekoration": (), "andet": (),
        "begravelse": ("dato", "sted"), "dåb": ("dato", "sted"), "fødsel": ("dato", "sted"), "død": ("dato", "sted"),
        "vielse": ("dato", "sted", "aegtefaelle"),
        "ejerskab": ("navn", "sted", "periode"), "erhvervelse": ("navn", "sted", "periode", "maade"),
        **{s: ("rolle", "navn", "periode") for s in EMBEDER}}
    assert set(fu.AABEN) == {"FLERE_NAVNE", "EJERFORM", "FORLENING", "FLERE_EMBEDER", "ROLLE_MANGLER",
                             "FLERE_DATOER", "REST"}


# ---------------------------------------------------------------- tjek_udsnit

TEKST = "Prøvegaard 1700-10"


@pytest.mark.parametrize("udsnit", [
    {"dele": {"navn": [0, 10], "periode": [11, 18]}, "form": None, "hvorfor": "opdigtet"},
    {"dele": {"navn": [0, 10]}},
    {"dele": {}, "form": None, "aaben": "REST"},
    {"grund": "om_en_anden", "hvorfor": "opdigtet"},
    {"grund": "ikke_et_gods", "hvorfor": "opdigtet"},
    {"flere": [{"dele": {"navn": [0, 10]}, "form": None}, {"dele": {"navn": [0, 10], "periode": [11, 18]}}],
     "hvorfor": "opdigtet"},
])
def test_tjek_godtager(udsnit):
    assert fu.tjek_udsnit("ejerskab", TEKST, udsnit) is None


@pytest.mark.parametrize("udsnit", [
    None, [], "navn", {},
    {"dele": None},
    {"dele": []},
    {"dele": {"navn": [0, 19]}},
    {"dele": {"navn": [-1, 10]}},
    {"dele": {"navn": [19, 25]}},
    {"dele": {"navn": [10, 0]}},
    {"dele": {"navn": [3, 3]}},
    {"dele": {"navn": [10, 11]}},            # kun et mellemrum
    {"dele": {"navn": [0, 11]}},             # slutter med mellemrum
    {"dele": {"periode": [10, 18]}},         # begynder med mellemrum
    {"dele": {"navn": [0, 5]}},              # skærer et ord over
    {"dele": {"navn": [5, 10]}},
    {"dele": {"periode": [11, 13]}},         # skærer et årstal over
    {"dele": {"navn": [0, 10], "periode": [0, 10]}},
    {"dele": {"navn": [0, 15], "periode": [11, 18]}},
    {"dele": {"rolle": [0, 10]}},
    {"dele": {"dato": [11, 15]}},
    {"dele": {"navn": [0]}},
    {"dele": {"navn": [0, 10, 11]}},
    {"dele": {"navn": [0.0, 10]}},
    {"dele": {"navn": ["0", "10"]}},
    {"dele": {"navn": [False, 10]}},
    {"dele": {"navn": "Prøvegaard"}},
    {"dele": {"navn": [0, 10]}, "form": "var"},
    {"dele": {"navn": [0, 10]}, "form": None, "aaben": "REST"},
    {"dele": {}, "form": None, "aaben": "ANDET"},
    {"dele": {}, "form": "naevnt", "aaben": "REST"},
    {"dele": {"navn": [0, 10]}, "form": None, "note": "x"},
    {"grund": "afvist"},
    {"grund": "om_en_anden", "dele": {"navn": [0, 10]}},
    {"grund": None},
    {"dele": {}, "form": None},                                   # ejerskab kræver et navn
    {"dele": {"periode": [11, 18]}},
    {"dele": {"navn": [0, 10]}, "form": "naevnt"},                # form kun ved embeder
    {"dele": {"navn": [0, 18]}},                                  # navnet rummer perioden
    {"flere": []},
    {"flere": [{"dele": {"navn": [0, 10]}}]},                     # mindst to sæt
    {"flere": [{"dele": {"navn": [0, 10]}}, {"dele": {}}]},       # hvert sæt prøves for sig
    {"flere": [{"dele": {"navn": [0, 10]}}, {"dele": {"navn": [0, 5]}}]},
    {"flere": [{"dele": {"navn": [0, 10]}}, {"grund": "om_en_anden"}]},
    {"flere": [{"dele": {"navn": [0, 10]}}, {"dele": {}, "aaben": "REST"}]},
    {"flere": [{"dele": {"navn": [0, 10]}}, {"dele": {"navn": [0, 10]}}], "dele": {}},
    {"flere": {"dele": {"navn": [0, 10]}}},
])
def test_tjek_afviser_med_kode_uden_tekst(udsnit):
    with pytest.raises(fu.UdsnitFejl) as e:
        fu.tjek_udsnit("ejerskab", TEKST, udsnit)
    assert str(e.value) == "FAKTATILLAEG_UDSNIT_UGYLDIGT"
    assert e.value.__cause__ is None and e.value.__context__ is None


@pytest.mark.parametrize("udsnit", [
    {"dele": {"rolle": [0, 7]}, "form": None},
    {"dele": {"rolle": [0, 7], "periode": [8, 12]}, "form": "naevnt"},       # embede uden navn
    {"flere": [{"dele": {"rolle": [0, 7]}}, {"dele": {"rolle": [0, 7], "periode": [8, 12]}}]},
])
def test_tjek_godtager_embede(udsnit):
    assert fu.tjek_udsnit("embede", "amtmand 1700", udsnit) is None


@pytest.mark.parametrize("udsnit", [{"dele": {}, "form": None}, {"dele": {"periode": [8, 12]}}])
def test_tjek_kraever_rolle(udsnit):
    with pytest.raises(fu.UdsnitFejl):
        fu.tjek_udsnit("embede", "amtmand 1700", udsnit)


def test_tjek_flere_kun_ved_godser_og_embeder():
    saet = {"dele": {"dato": [3, 7]}, "form": None}
    with pytest.raises(fu.UdsnitFejl):
        fu.tjek_udsnit("vielse", "g. 1700", {"flere": [saet, saet]})


@pytest.mark.parametrize("tekst,navn", [
    ("Prøvegaard, 1700", "Prøvegaard,"), ("(Prøvegaard) 1700", "(Prøvegaard"), ("Prøvegaard. Opdigt", "Prøvegaard."),
    ("»Prøvegaard« 1700", "»Prøvegaard"), ("-Prøvegaard", "-Prøvegaard"), ("Prøvegaard- og", "Prøvegaard-"),
])
def test_tjek_afviser_tegnsaetning_i_kanten(tekst, navn):
    fra = tekst.index(navn)
    with pytest.raises(fu.UdsnitFejl):
        fu.tjek_udsnit("ejerskab", tekst, {"dele": {"navn": [fra, fra + len(navn)]}, "form": None})


def test_tjek_godtager_punktum_og_streg_hvor_de_hoerer_til():
    tekst = "Prøvegaard, Opdigt S. -1700"
    fu.tjek_udsnit("ejerskab", tekst, {"dele": {"navn": [0, 10], "sted": [12, 21], "periode": [22, 27]}})
    tekst = "† 1700 s.st."
    fu.tjek_udsnit("død", tekst, {"dele": {"dato": [2, 6], "sted": [7, 12]}})


def test_tjek_afviser_dele_til_hel_tekst():
    with pytest.raises(fu.UdsnitFejl):
        fu.tjek_udsnit("titel", "greve", {"dele": {"navn": [0, 5]}, "form": None})


def test_tjek_skaerer_ikke_et_accenttegn_af():
    tekst = unicodedata.normalize("NFD", "Prøvegå")
    with pytest.raises(fu.UdsnitFejl):
        fu.tjek_udsnit("ejerskab", tekst, {"dele": {"navn": [0, len(tekst) - 1]}, "form": None})


# ---------------------------------------------------------------- invarianter på tilfældige sammensætninger

STUMPER = [
    "Prøvegaard", "Opdigtsholm", "Pantegaard", "Else Prøvedatter", "Jens Opdigtsen", "Prøveamt", "Prøve Regiment",
    "Opdigt S.", "Prøvekirke", "s.st.", "s.å.", "Maj", "August", "Den", "S.", "M.",
    "1700", "1710-†", "1700-10", "ca. 1410-†", "-1428-", "3. maj 1700", "3/5 1700", "maj 1700", "1°", "2°",
    "g.", "Gift", "m.", "med", "i", "paa", "ved", "til", "af", "og", "el.", "eller", "som", "var", "nævnt",
    "blev", "udnævnt til", "afsked", "begr.", "døbt", "f.", "†", "den", "før", "fra", "ca.",
    "amtmand", "oberst", "kammerherre", "købte", "arvede", "solgte", "pant", "medejer", "forlenet", "lejet",
    "halvdelen", "datter af", "enke efter", "(F.:", "(", ")", ",", ";", ".", "-", "–", "?", ":", "»", "«",
    "æøå", "e\u0301", "\u0301", "\u00ad", "\u200b", "²", "١", "Ⅳ", "_", "'", "1700-02", "99999",
    "Afstod", "Oberst", "Greve", "Aaret", "Skilt", "Pant", "Unaade", "Rejse", "Barnløs", "Enke",
    "Vrøvlet", "Embedet", "Døden", "Duel", "Penge",
]
UKENDTE = {"vrøvlet", "embedet", "døden", "duel", "penge", "afstod"}
SKIL = [" ", " ", " ", "", "  ", "\u00a0", "\n", ", "]

# De eneste ord, et lukket svar må lade stå uden for delene (vielsens hale efter ægtefællen er hendes og prøves for sig).
FRIE_ORD = {
    "ejerskab": {"til", "i", "paa", "på", "ejer", "af", "ejede", "herre", "besad"},
    "erhvervelse": {"til", "i", "paa", "på", "ejer", "af", "ejede", "herre", "besad"},
    "vielse": {"g", "gift", "gm", "viet", "gang", "den", "i", "paa", "på", "ved", "m", "med", "frk", "frøken", "fru",
               "jomfru", "comtesse", "komtesse", "baronesse", "enkefru", "enkebaronesse", "grevinde", "hr", "greve",
               "amtmand", "oberst", "kammerherre"},  # titler og roller foran ægtefællen
    **{s: {"i", "paa", "på", "ved", "over", "den"} for s in DATO_STED},
    **{s: {"i", "paa", "på", "ved", "over", "den", "var", "nævnt", "som", "blev", "udnævnt", "udnævntes", "til",
           "beskikket"} for s in EMBEDER},
}
FRIE_ORD["begravelse"] |= {"begr", "begravet"}
FRIE_ORD["dåb"] |= {"døbt", "dbt", "dåb", "daab"}
FRIE_ORD["fødsel"] |= {"født", "f"}
FRIE_ORD["død"] |= {"død", "døde", "d"}
FRIE_ORD["afsked"] |= {"afsked", "afskediget", "fik", "tog", "fratrådte", "fratraadte", "sin"}


def test_tilfaeldige_sammensaetninger():
    r = random.Random(7)
    lukkede = 0
    for _ in range(60000):
        tekst = "".join(r.choice(STUMPER) + r.choice(SKIL) for _ in range(r.randint(1, 7)))
        slags = r.choice(ALLE)
        dele, _form, aaben = svar(slags, tekst)
        if aaben is not None or slags in HEL_TEKST or slags == "andet":
            continue
        lukkede += 1
        navn = dele.get("navn", "")
        if UKENDTE & {o.lower() for o in re.findall(r"[^\W\d_]+", navn)}:
            # et ukendt ord bliver aldrig en institution og kun et gods, når bogen skriver »til« eller »ejer af«
            assert slags in ("ejerskab", "erhvervelse"), (slags, tekst, dele)
            foran = tekst[:fu.del_op(slags, tekst)["dele"]["navn"][0]].split()
            assert foran and foran[-1] in ("til", "af") or navn.split()[-1].lower() not in UKENDTE, (slags, tekst, dele)
        spans = fu.del_op(slags, tekst)["dele"]
        slut = spans["aegtefaelle"][1] if "aegtefaelle" in spans else len(tekst)
        rest = list(tekst[:slut])
        for fra, til in spans.values():
            rest[fra:til] = " " * (til - fra)
        rest = "".join(rest)
        assert not re.search(r"[0-9]", re.sub(r"(?<![0-9])[0-9]\s?[°º]|[0-9](?=\.\s?gang)", " ", rest, flags=re.I)), (
            slags, tekst, dele)
        ord_ = {o.lower() for o in re.findall(r"[^\W\d_]+", rest)}
        assert ord_ <= FRIE_ORD[slags], (slags, tekst, dele, ord_ - FRIE_ORD[slags])
    assert lukkede > 200


# ---------------------------------------------------------------- efter den første rigtige læsning


def _spaend(tekst, **dele):
    return {navn: [tekst.index(v), tekst.index(v) + len(v)] for navn, v in dele.items()}


@pytest.mark.parametrize("slags, tekst, dele", [
    ("embede", "amtmand 1700 (30. maj)", {"rolle": "amtmand", "periode": "1700 (30. maj)"}),
    ("død", "† 1700 (30. Maj) i Prøveby", {"dato": "1700 (30. Maj)", "sted": "Prøveby"}),
    ("grad", "oberst ved Prøve Dragonreg.", {"rolle": "oberst", "navn": "Prøve Dragonreg."}),
    ("tjeneste", "page hos kong Ib 7.", {"rolle": "page", "navn": "kong Ib 7."}),
])
def test_tjek_godtager_parentes_og_forkortelse_i_kanten(slags, tekst, dele):
    fu.tjek_udsnit(slags, tekst, {"dele": _spaend(tekst, **dele), "form": None})


@pytest.mark.parametrize("slags, tekst, dele", [
    ("embede", "amtmand (1700)", {"rolle": "amtmand", "periode": "1700)"}),      # parentesen begynder udenfor
    ("embede", "amtmand 1700 (30. maj))", {"rolle": "amtmand", "periode": "1700 (30. maj))"}),
    ("embede", "amtmand) 1700", {"rolle": "amtmand)"}),
    ("grad", "oberst ved Prøveby.", {"rolle": "oberst", "navn": "Prøveby."}),     # sætningens punktum
    ("grad", "oberst i 1700.", {"rolle": "oberst", "periode": "1700."}),
])
def test_tjek_afviser_stadig_anden_tegnsaetning(slags, tekst, dele):
    with pytest.raises(fu.UdsnitFejl):
        fu.tjek_udsnit(slags, tekst, {"dele": _spaend(tekst, **dele), "form": None})


ROLLE_DEL = {"rolle": [0, 7]}
LAEST = {"dele": ROLLE_DEL, "laest": {"periode": "1700"}, "hvorfor": "året står før"}


@pytest.mark.parametrize("slags, svaret", [
    ("embede", LAEST),
    ("grad", {"dele": {}, "laest": {"rolle": "oberst"}, "hvorfor": "ejefald"}),
    ("embede", {"flere": [LAEST, {"dele": {}, "laest": {"rolle": "oberst"}, "hvorfor": "flertal"}]}),
    ("begravelse", {"dele": {}, "laest": {"dato": "1700"}, "hvorfor": "s.å."}),
])
def test_tjek_godtager_laest(slags, svaret):
    fu.tjek_udsnit(slags, "amtmand s.å.", svaret)


@pytest.mark.parametrize("slags, svaret", [
    ("embede", {"dele": ROLLE_DEL, "laest": {"periode": "1700"}}),                      # intet hvorfor
    ("embede", {**LAEST, "hvorfor": " "}),
    ("embede", {**LAEST, "laest": {}}),
    ("embede", {**LAEST, "laest": {"periode": ""}}),
    ("embede", {**LAEST, "laest": {"periode": " – "}}),
    ("embede", {**LAEST, "laest": {"periode": 1700}}),
    ("embede", {**LAEST, "laest": "1700"}),
    ("embede", {**LAEST, "laest": {"rolle": "oberst"}}),                                # også i dele
    ("embede", {**LAEST, "laest": {"dato": "1700"}}),                                   # ikke en del for slagsen
    ("embede", {**LAEST, "laest": {"navn": "Prøve 1700"}}),                             # et navn har intet årstal
    ("titel", {"dele": {}, "laest": {"rolle": "oberst"}, "hvorfor": "x"}),
    ("ejerskab", {"dele": {}, "laest": {"navn": "Prøvegaard"}, "hvorfor": "x"}),        # godsnavnet skal stå i teksten
    ("embede", {"dele": {}, "aaben": "REST", "laest": {"periode": "1700"}, "hvorfor": "x"}),
    ("embede", {"flere": [LAEST, {"dele": ROLLE_DEL, "laest": {"periode": "1700"}}], "hvorfor": "x"}),
])
def test_tjek_afviser_laest(slags, svaret):
    with pytest.raises(fu.UdsnitFejl, match="^FAKTATILLAEG_UDSNIT_UGYLDIGT$"):
        fu.tjek_udsnit(slags, "amtmand s.å.", svaret)


@pytest.mark.parametrize("slags", EMBEDER)
def test_intet_embede_er_en_grund_ved_embeder(slags):
    fu.tjek_udsnit(slags, "i Felten", {"grund": "intet_embede", "hvorfor": "ingen rolle"})


@pytest.mark.parametrize("slags", ["ejerskab", "erhvervelse", "vielse", "begravelse", "titel"])
def test_intet_embede_gaelder_ikke_andre(slags):
    with pytest.raises(fu.UdsnitFejl):
        fu.tjek_udsnit(slags, "i Felten", {"grund": "intet_embede"})


@pytest.mark.parametrize("slags, tekst, ventet", [
    ("embede", "amtmand (-1700-1710-)", {"rolle": "amtmand", "periode": "-1700-1710-"}),
    ("embede", "amtmand i Prøveamt (-1700-1710-)",
     {"rolle": "amtmand", "navn": "Prøveamt", "periode": "-1700-1710-"}),
    ("ejerskab", "Prøvegaard (-1700-1710-)", {"navn": "Prøvegaard", "periode": "-1700-1710-"}),
])
def test_sikre_former_laeses_af_reglerne(slags, tekst, ventet):
    assert svar(slags, tekst) == (ventet, None, None)


@pytest.mark.parametrize("slags, tekst", [
    ("embede", "amtmand -1700-1710-"), ("embede", "amtmand (-1710-1700-)"), ("embede", "amtmand (-1700-10-)"),
    ("embede", "amtmand (-1700-)"), ("embede", "amtmand (-1700-1710-) 1720"), ("embede", "virkl. 1700"),
    ("embede", "virkl. kammerherre 1700"), ("grad", "karakt. Major 1700"), ("udnaevnelse", "udnævnt til virkl. kammerherre 1700"),
    ("embede", "virkl kammerherre 1700"), ("embede", "kammerherre virkl. 1700"), ("embede", "virkl. Prøve kammerherre"),
    ("ejerskab", "virkl. Prøvegaard 1700"),
])
def test_uklare_former_er_stadig_aabne(slags, tekst):
    assert svar(slags, tekst)[2] is not None

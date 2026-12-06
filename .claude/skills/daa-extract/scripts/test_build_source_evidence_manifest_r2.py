"""7b L1a Task 10: r2 (generel stamtavleprofil), unummererede poster og slaegt_tekst i kildeevidens-manifestet.

Alle data er opdigtede (testslaegt-a, Alfa Bravo …). Ingen bogtekst.
"""
import hashlib
import re
import sys
from pathlib import Path

import pytest

import build_source_evidence_manifest as builder
import segment

HER = Path(__file__).resolve().parent
REPO = HER.parents[3]
sys.path.insert(0, str(REPO / "tools" / "afgoerelsespakke"))
import afgoerelsespakke  # noqa: E402

R2_RENDITION = (
    "### PAGE 21 ###\n"
    "Indledning om testslaegt-a. Kun opdigtet tekst her.\n"
    "Anden linje om testslaegt-a.\n"
    "\n"
    "### PAGE 22 ###\n"
    "Slutning af indledningen om testslaegt-a.\n"
    "\n"
    "### PAGE 370 ###\n"
    "                    Testsidehoved  VI linje\n"
    "\n"
    "1.  Alfa  Bravo,  f. 1601,\n"
    "\n"
    "### PAGE 371 ###\n"
    "                    Testsidehoved  VI linje\n"
    "    d. 1650.\n"
    "2.  Charlie Delta, f. 1630,\n"
    "    boern af Foxtrot Golf VI linje\n"
    "Endvidere forekommer:\n"
    "Echo Hotel - gift med en testperson.\n"
)
R2_BYTES = R2_RENDITION.encode("utf-8")


def r2_profile(kind="person_post", count=3, **overrides):
    base = {
        "source_id": 4242,
        "profile_id": "fixture-r2-source-evidence-v1",
        "profile_sha256": "d" * 64,
        "raw_text_sha256": hashlib.sha256(R2_BYTES).hexdigest(),
        "segment_version": "segment.py@fixture-r2",
        "segment_profile": "2018-20-r2",
        "writer_config": {"rendition_key": "fixture-r2", "rendition_kind": "pdf_text_layer",
                          "helpost_observation_kind": kind},
        "expected_counts": {"person_creates": 0, "source_evidence": count},
    }
    base.update(overrides)
    return base


def r2_posts():
    return [
        {"linje": "VI", "nr": 1, "nr_label": "1", "sider": "370-371", "postklasse": "nummereret",
         "lokal_id": "VI.1", "raw_text": "Alfa Bravo, f. 1601, d. 1650."},
        {"linje": "VI", "nr": 2, "nr_label": "2", "sider": "371", "postklasse": "nummereret",
         "lokal_id": "VI.2",
         "raw_text": "Charlie Delta, f. 1630, boern af Foxtrot Golf VI linje"},
        {"linje": "VI", "nr": None, "nr_label": None, "sider": "371", "postklasse": "unummereret",
         "lokal_id": None, "efter_lokal_id": "VI.2", "unummereret_nr": 1,
         "raw_text": "Echo Hotel - gift med en testperson."},
    ]


R2_SLAEGT = [{"slaegt_slug": "testslaegt-a", "sider": "21-22",
              "raw_text": "Indledning om testslaegt-a. Kun opdigtet tekst her. Anden linje om testslaegt-a. "
                          "Slutning af indledningen om testslaegt-a."}]

# Beregnet i SQL på en lokal syntetisk base (cx10_vektor, droppet bagefter) med
# private.deterministic_uuid fra schema.sql; de to sidste tekster er de kanoniske nøgletekster.
SQL_VEKTORER = [
    ("testvektor-1", "8f7ab290-9aeb-57aa-95b5-f2773636f528"),
    ("æøå-testvektor", "a4609e81-63ab-5083-91ac-9f6cca36feff"),
    ('{"art":"unummereret","efter_record_key":"X-9","ordinal":1,"rendition_key":"fixture-r2","source_id":4242}',
     "8e3aed0c-3ea9-5da7-8346-eb04e1c7df33"),
    ('{"art":"unummereret","efter_record_key":"X-9","ordinal":2,"rendition_key":"fixture-r2","source_id":4242}',
     "3e6be20e-9ee8-508e-a6a4-1bdf61554666"),
]


def test_testvektor_python_sql():
    for tekst, forventet in SQL_VEKTORER:
        assert builder.deterministic_uuid(tekst) == forventet
    # Nøgletekstens form er låst: den kanoniske JSON af de fem navnefrie værdier.
    assert builder.unummereret_noegle_input(
        source_id=4242, rendition_key="fixture-r2", efter_record_key="X-9", ordinal=1) == SQL_VEKTORER[2][0]
    assert builder.unummereret_record_key(
        source_id=4242, rendition_key="fixture-r2", efter_record_key="X-9", ordinal=2) \
        == "record-3e6be20e-9ee8-508e-a6a4-1bdf61554666"


def _bognoegle_regex_fra_schema():
    sql = (REPO / "schema.sql").read_text(encoding="utf-8")
    m = re.search(r"FUNCTION private\.record_key_uden_bognoegle\(.*?SELECT p_record_key ~ '([^']+)'", sql, re.S)
    assert m, "private.record_key_uden_bognoegle findes ikke i schema.sql"
    return re.compile(m.group(1))


def test_unummereret_noegle_deterministisk():
    args = dict(source_id=4242, rendition_key="fixture-r2", efter_record_key="VI-2", ordinal=1)
    noegle = builder.unummereret_record_key(**args)
    assert noegle == builder.unummereret_record_key(**args)               # samme input → samme nøgle
    assert noegle != builder.unummereret_record_key(**{**args, "ordinal": 2})
    assert noegle != builder.unummereret_record_key(**{**args, "efter_record_key": "VI-3"})
    assert noegle != builder.unummereret_record_key(**{**args, "source_id": 4243})
    # Ingen navn i nøglen: den er `record-<uuid>`, og nøgleteksten bærer kun navnefrie værdier.
    assert re.fullmatch(r"record-[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}", noegle)
    assert "Echo" not in noegle and "Hotel" not in noegle
    assert "Echo" not in builder.unummereret_noegle_input(**args)
    # private.record_key_uden_bognoegle (schema.sql) genkender den — mønsteret læses fra schema.sql.
    assert _bognoegle_regex_fra_schema().search(noegle)
    assert not _bognoegle_regex_fra_schema().search("VI-1")
    # validate_package (afgoerelsespakke) accepterer den som nøglefelt.
    afgoerelsespakke.validate_package({
        "schema_version": afgoerelsespakke.SCHEMA_VERSION, "import_key": "testimport-1", "profiles": [],
        "runner_output": [{"noegle": {"record_key": noegle}, "model": "m", "forslag": {},
                           "input_sha256": "a" * 64}],
        "afgoerelser": []})
    # …og manifestet bærer præcis den nøgle for den unummererede post, ens ved hver kørsel.
    foerste = builder.build_manifest(r2_profile(), R2_BYTES, r2_posts())
    anden = builder.build_manifest(r2_profile(), R2_BYTES, r2_posts())
    assert foerste["manifest_content_sha256"] == anden["manifest_content_sha256"]
    uden_bognoegle = [o for o in foerste["operations"]
                      if _bognoegle_regex_fra_schema().search(o["source_record_key"])]
    assert len(uden_bognoegle) == 1
    assert uden_bognoegle[0]["source_record_key"] == builder.unummereret_record_key(**args)
    assert uden_bognoegle[0]["element_id"] == "source-evidence:" + uden_bognoegle[0]["source_record_key"]
    assert uden_bognoegle[0]["category"] == "person_post"


@pytest.mark.parametrize("aendring,kode", [
    ({"efter_lokal_id": None}, "SOURCE_EVIDENCE_RECORD_KEY_INVALID"),
    ({"efter_lokal_id": ""}, "SOURCE_EVIDENCE_RECORD_KEY_INVALID"),
    ({"unummereret_nr": 0}, "SOURCE_EVIDENCE_RECORD_KEY_INVALID"),
    ({"unummereret_nr": "1"}, "SOURCE_EVIDENCE_RECORD_KEY_INVALID"),
    ({"efter_lokal_id": "VI.99"}, "SOURCE_EVIDENCE_UNNUMBERED_ANCHOR_UNKNOWN"),
])
def test_unummereret_post_uden_gyldigt_anker_afvises(aendring, kode):
    broken = r2_posts()
    broken[2].update(aendring)
    with pytest.raises(builder.ManifestError) as error:
        builder.build_manifest(r2_profile(), R2_BYTES, broken)
    assert str(error.value) == kode


def test_unummereret_post_uden_profilkontekst_afvises():
    # record_key_of kender ikke kilden og renditionen; en unummereret post kan ikke få en nøgle uden dem.
    with pytest.raises(builder.ManifestError) as error:
        builder.record_key_of(r2_posts()[2])
    assert str(error.value) == "SOURCE_EVIDENCE_RECORD_KEY_INVALID"


def test_r2_manifest_page_header():
    manifest = builder.build_manifest(r2_profile(), R2_BYTES, r2_posts())
    assert manifest["expected_counts"]["source_evidence"] == 3
    # Sidehovedet lige efter en sidemarkør er støj (page_header): post 1 løber over sideskiftet, og
    # sidehovedet står ikke i dens tekst…
    assert not any("Testsidehoved" in o["verbatim_text"] for o in manifest["operations"])
    # …mens den samme mønsterlinje midt i en post bevares.
    midt = [o for o in manifest["operations"] if o["source_record_key"] == "VI-2"][0]
    assert midt["verbatim_text"].endswith("Foxtrot Golf VI linje")
    # Spænd: roundtrip gennem r2-projektionen; siden følger posten.
    sp = segment.UDGAVE_PROFILER["2018-20-r2"]
    for operation in manifest["operations"]:
        span = operation["source_span"]
        sliced = R2_RENDITION[span["char_from"]:span["char_to"]]
        assert builder.project_rendition(sliced, sp["noise_rule"], sp["noise_re"],
                                         sp["page_header_re"])[0] == operation["verbatim_text"]
    assert sorted(o["page_evidence"]["page_from"] for o in manifest["operations"]) == [370, 371, 371]
    # Uden r2-profilen (v1-reglen) er sidehovedet ikke støj: posten kan ikke ankres.
    v1 = r2_profile()
    del v1["segment_profile"]
    with pytest.raises(builder.ManifestError):
        builder.build_manifest(v1, R2_BYTES, r2_posts())
    # v1-kaldet af project_rendition er uændret (to positionelle argumenter, ingen nye).
    assert builder.project_rendition("### PAGE 1 ###\nvon REGNBUE\nAlfa  Bravo\n")[0] == "Alfa Bravo"
    assert builder.project_rendition("### PAGE 1 ###\nRidder Alfa Bravos sønner\nCharlie  Delta\n")[0] \
        == "Charlie Delta"


@pytest.mark.parametrize("post,sider", [
    (0, "369-371"),   # starter ikke på side 369
    (0, "370"),       # slutter på side 371
    (1, "370"),       # hører til side 371
    (1, "371-372"),   # slutter ikke på side 372
    (2, "372"),
])
def test_r2_spaendets_side_skal_stemme_med_renditionens_sidemarkoerer(post, sider):
    """M6: spændet findes med find() fremad; siden i page_evidence krydstjekkes mod sidemarkørerne."""
    broken = r2_posts()
    broken[post]["sider"] = sider
    with pytest.raises(builder.ManifestError) as error:
        builder.build_manifest(r2_profile(), R2_BYTES, broken)
    assert str(error.value) == "SOURCE_EVIDENCE_PAGE_MISMATCH"
    # Slægtstekstens sider krydstjekkes på samme måde.
    forkert = [{**R2_SLAEGT[0], "sider": "21"}]
    with pytest.raises(builder.ManifestError) as error:
        builder.build_manifest(r2_profile("slaegt_tekst", count=1), R2_BYTES, [], slaegt_tekster=forkert)
    assert str(error.value) == "SOURCE_EVIDENCE_PAGE_MISMATCH"


def test_v1_manifest_krydstjekker_ikke_sider():
    """v1 (ingen segmentprofil) er uændret: dens sider er trykte sider, ikke PDF-sider."""
    v1 = r2_profile()
    del v1["segment_profile"]
    tekst = b"### PAGE 5 ###\nAlfa  Bravo\n### PAGE 6 ###\nCharlie  Delta\n"
    v1["raw_text_sha256"] = hashlib.sha256(tekst).hexdigest()
    v1["expected_counts"]["source_evidence"] = 1
    manifest = builder.build_manifest(v1, tekst, [
        {"linje": "VI", "nr": 1, "nr_label": "1", "sider": "99", "postklasse": "nummereret",
         "lokal_id": "VI.1", "raw_text": "Alfa Bravo"}])
    assert manifest["operations"][0]["page_evidence"] == {"page_from": 99, "page_to": 99}


def test_ukendt_segmentprofil_afvises():
    with pytest.raises(builder.ManifestError) as error:
        builder.build_manifest(r2_profile(segment_profile="findes-ikke"), R2_BYTES, r2_posts())
    assert str(error.value) == "SOURCE_EVIDENCE_SEGMENT_PROFILE_UNKNOWN"


def test_slaegt_tekst_kategori():
    manifest = builder.build_manifest(r2_profile("slaegt_tekst", count=1), R2_BYTES, [],
                                      slaegt_tekster=R2_SLAEGT)
    assert len(manifest["operations"]) == 1
    op = manifest["operations"][0]
    assert op["category"] == "slaegt_tekst"
    assert op["source_record_key"] == "slaegt-tekst:testslaegt-a"
    assert op["element_id"] == "source-evidence:slaegt-tekst:testslaegt-a"
    assert op["page_evidence"] == {"page_from": 21, "page_to": 22}
    assert op["dependency_class"] == "source_evidence" and op["disposition"] == "retain_source_only"
    span = op["source_span"]
    assert builder.project_rendition(R2_RENDITION[span["char_from"]:span["char_to"]], "page_header")[0] \
        == op["verbatim_text"]
    # Samme lukkede feltmængde som person_post, så writeren ikke ser en ny form.
    assert set(op) == {"element_id", "dependency_class", "source_record_key", "source_id", "category",
                       "disposition", "rendition_content_sha256", "source_span", "page_evidence",
                       "verbatim_text", "verbatim_sha256", "anchor_method", "segment_version"}


def test_slaegt_tekst_og_person_post_blandes_ikke():
    with pytest.raises(builder.ManifestError) as error:       # slaegt_tekst-profil + poster
        builder.build_manifest(r2_profile("slaegt_tekst", count=3), R2_BYTES, r2_posts(),
                               slaegt_tekster=R2_SLAEGT)
    assert str(error.value) == "SOURCE_EVIDENCE_CATEGORY_MISMATCH"
    with pytest.raises(builder.ManifestError) as error:       # person_post-profil + slægtstekst
        builder.build_manifest(r2_profile(count=4), R2_BYTES, r2_posts(), slaegt_tekster=R2_SLAEGT)
    assert str(error.value) == "SOURCE_EVIDENCE_CATEGORY_MISMATCH"


@pytest.mark.parametrize("aendring", [
    {"slaegt_slug": "Testslaegt A"}, {"slaegt_slug": ""}, {"slaegt_slug": "../x"},
    {"sider": "tyve"}, {"raw_text": ""}])
def test_slaegt_tekst_ugyldigt_input_afvises(aendring):
    with pytest.raises(builder.ManifestError):
        builder.build_manifest(r2_profile("slaegt_tekst", count=1), R2_BYTES, [],
                               slaegt_tekster=[{**R2_SLAEGT[0], **aendring}])


def test_slaegt_tekst_dublet_og_ukendt_tekst_afvises():
    with pytest.raises(builder.ManifestError) as error:
        builder.build_manifest(r2_profile("slaegt_tekst", count=2), R2_BYTES, [],
                               slaegt_tekster=R2_SLAEGT + R2_SLAEGT)
    assert str(error.value) == "SOURCE_EVIDENCE_RECORD_KEY_DUPLICATE"
    ukendt = [{**R2_SLAEGT[0], "raw_text": "Tekst, der ikke findes i renditionen."}]
    with pytest.raises(builder.ManifestError) as error:
        builder.build_manifest(r2_profile("slaegt_tekst", count=1), R2_BYTES, [], slaegt_tekster=ukendt)
    assert str(error.value) == "SOURCE_EVIDENCE_SPAN_NOT_FOUND"


PROFILER = HER.parent / "references" / "reimport-profiles"


def test_r2_profiler_deler_rendition_og_adskiller_kategori():
    import reimport_profile
    p = reimport_profile.load_profile(PROFILER / "daa-2018-20-r2-source-evidence-v1.json")
    s = reimport_profile.load_profile(PROFILER / "daa-2018-20-r2-slaegt-tekst-source-evidence-v1.json")
    # Writeren afviser forskellig rendition (REIMPORT_WRITER_RENDITION_DRIFT): alt, der binder renditionen, er ens.
    for felt in ("rendition_key", "rendition_kind", "rendition_metadata"):
        assert p["writer_config"][felt] == s["writer_config"][felt]
    for felt in ("source_id", "pdf_sha256", "raw_text_sha256", "pdftotext_args", "segment_version"):
        assert p[felt] == s[felt]
    assert p["writer_config"]["rendition_key"] == "daa-2018-20-pdftotext-r2-7b"
    assert p["writer_config"]["rendition_kind"] == "pdf_text_layer"
    meta = p["writer_config"]["rendition_metadata"]
    assert meta["edition"] == "2018-20" and meta["pages"] == sorted(set(meta["pages"]))
    assert {21, 22, 23, 44, 48, 54, 370, 384, 400, 401, *range(404, 413)} <= set(meta["pages"])
    assert not {20, 24, 43, 49, 53, 55, 369, 385, 399, 402, 403, 413} & set(meta["pages"])
    assert p["pdftotext_args"]["pages"] == meta["pages"]
    # De to profiler adskiller sig på helpostart og tælling og intet andet i renditionen.
    assert p["writer_config"]["helpost_observation_kind"] == "person_post"
    assert s["writer_config"]["helpost_observation_kind"] == "slaegt_tekst"
    assert p["expected_counts"]["source_evidence"] == 101 and s["expected_counts"]["source_evidence"] == 3
    assert p["profile_sha256"] != s["profile_sha256"]
    assert p["segment_profile"] == s["segment_profile"] == "2018-20-r2"

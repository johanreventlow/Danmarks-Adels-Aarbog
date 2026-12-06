"""7b L1a Task 10: r2-renditionens sideliste, sidemarkører og segmentparitet med --udgave. Opdigtede data."""
import json

import pytest

import build_source_evidence_rendition as rendition

TEKST = (
    "### PAGE 21 ###\nA\n### PAGE 22 ###\nB\n### PAGE 370 ###\nC\n### PAGE 371 ###\nD\n### PAGE 400 ###\nE\n"
)


def profile(**args):
    base = {"first_page": 21, "last_page": 400, "layout": True, "page_marker": "### PAGE {page} ###"}
    base.update(args)
    return {"pdftotext_args": base}


def test_parse_sider():
    assert rendition.parse_sider("370-372") == [370, 371, 372]
    assert rendition.parse_sider("21-22,370,400-401") == [21, 22, 370, 400, 401]
    for ugyldig in ("", "tyve", "5-3", "0", "21,,22", "21-", "21 22", None, 370):
        with pytest.raises(rendition.RenditionError) as error:
            rendition.parse_sider(ugyldig)
        assert str(error.value) == "SOURCE_EVIDENCE_PAGE_INVALID"


def test_profile_pages_default_er_det_sammenhaengende_interval():
    assert rendition.profile_pages(profile(first_page=3, last_page=5)) == [3, 4, 5]
    assert rendition.profile_pages(profile(pages=[21, 22, 370])) == [21, 22, 370]


def test_check_page_markers_kraever_praecis_sideliste_i_orden():
    assert rendition.check_page_markers(TEKST.encode(), [21, 22, 370, 371, 400]) is None
    for forkert in ([21, 22, 370, 371], [21, 22, 371, 370, 400], [21, 22, 370, 371, 400, 401]):
        with pytest.raises(rendition.RenditionError) as error:
            rendition.check_page_markers(TEKST.encode(), forkert)
        assert str(error.value) == "SOURCE_EVIDENCE_PAGES_MISMATCH"


def test_restrict_to_pages_giver_kun_de_navngivne_sider():
    ud = rendition.restrict_to_pages(TEKST, [370, 371])
    assert ud == "### PAGE 370 ###\nC\n### PAGE 371 ###\nD\n"
    with pytest.raises(rendition.RenditionError) as error:
        rendition.restrict_to_pages(TEKST, [370, 999])
    assert str(error.value) == "SOURCE_EVIDENCE_PAGES_MISMATCH"


def numbered(linje, nr, sider="370"):
    return {"linje": linje, "nr": nr, "nr_label": str(nr), "sider": sider, "postklasse": "nummereret",
            "lokal_id": f"{linje}.{nr}", "raw_text": "tekst"}


def unnumbered(efter="VI.2", nr=1, sider="371"):
    return {"linje": "VI", "nr": None, "nr_label": None, "sider": sider, "postklasse": "unummereret",
            "lokal_id": None, "efter_lokal_id": efter, "unummereret_nr": nr, "raw_text": "tekst"}


def test_segment_parity_r2_udgave_og_sider():
    posts = [numbered("VI", 1), numbered("VI", 2), unnumbered()]
    ids = rendition.segment_parity(posts, ["VI.1", "VI.2"], 3, udgave="2018-20-r2", sider=[370, 371])
    assert ids == ["VI.1", "VI.2"]
    # Tællingen er numrerede + unummererede.
    with pytest.raises(rendition.RenditionError):
        rendition.segment_parity(posts, ["VI.1", "VI.2"], 2, udgave="2018-20-r2", sider=[370, 371])
    # Manglende eller ekstra nummereret post.
    with pytest.raises(rendition.RenditionError):
        rendition.segment_parity(posts, ["VI.1", "VI.2", "VI.3"], 4, udgave="2018-20-r2", sider=[370, 371])
    with pytest.raises(rendition.RenditionError):
        rendition.segment_parity(posts, ["VI.1"], 3, udgave="2018-20-r2", sider=[370, 371])
    # En post uden for stamtavlesiderne er en afvigelse.
    with pytest.raises(rendition.RenditionError):
        rendition.segment_parity(posts, ["VI.1", "VI.2"], 3, udgave="2018-20-r2", sider=[370])
    with pytest.raises(rendition.RenditionError):
        rendition.segment_parity([numbered("VI", 1, sider="369-370")], ["VI.1"], 1,
                                 udgave="2018-20-r2", sider=[370, 371])


@pytest.mark.parametrize("aendring", [
    {"efter_lokal_id": None}, {"efter_lokal_id": "VI.9"}, {"unummereret_nr": 0}, {"unummereret_nr": "1"}])
def test_segment_parity_r2_unummereret_skal_have_et_kendt_anker(aendring):
    post = {**unnumbered(), **aendring}
    with pytest.raises(rendition.RenditionError) as error:
        rendition.segment_parity([numbered("VI", 1), numbered("VI", 2), post], ["VI.1", "VI.2"], 3,
                                 udgave="2018-20-r2", sider=[370, 371])
    assert str(error.value) == "SOURCE_EVIDENCE_SEGMENT_PARITY_MISMATCH"


def test_segment_parity_r2_dublet_unummereret():
    with pytest.raises(rendition.RenditionError):
        rendition.segment_parity([numbered("VI", 1), numbered("VI", 2), unnumbered(), unnumbered()],
                                 ["VI.1", "VI.2"], 4, udgave="2018-20-r2", sider=[370, 371])


def test_segment_parity_uden_udgave_afviser_stadig_unummererede():
    # v1-stien er uændret: en post uden nr_label er en afvigelse.
    with pytest.raises(rendition.RenditionError):
        rendition.segment_parity([numbered("VI", 1), unnumbered()], ["VI.1"], 2)


def test_segment_digest_bruger_den_deterministiske_noegle_for_unummererede():
    import hashlib
    import build_source_evidence_manifest as manifest

    profil = {"source_id": 4242, "raw_text_sha256": "a" * 64, "segment_version": "segment.py@fixture-r2",
              "writer_config": {"rendition_key": "fixture-r2"}}
    digest = rendition.segment_digest([numbered("VI", 1), numbered("VI", 2), unnumbered()], profil)
    noegle = manifest.unummereret_record_key(source_id=4242, rendition_key="fixture-r2",
                                             efter_record_key="VI-2", ordinal=1)
    assert [p["record_key"] for p in digest["posts"]] == sorted(["VI-1", "VI-2", noegle])
    assert all(p["verbatim_sha256"] == hashlib.sha256(b"tekst").hexdigest() for p in digest["posts"])


def test_baseline_ids_fra_fil_er_navnefri(tmp_path):
    sti = tmp_path / "ids.json"
    sti.write_text(json.dumps(["VI.2", "VI.1"]), encoding="utf-8")
    assert rendition.baseline_ids_from_file(sti) == ["VI.1", "VI.2"]
    sti.write_text(json.dumps(["VI.1", "VI.1"]), encoding="utf-8")
    with pytest.raises(rendition.RenditionError) as error:
        rendition.baseline_ids_from_file(sti)
    assert str(error.value) == "SOURCE_EVIDENCE_BASELINE_INVALID"
    sti.write_text(json.dumps({"VI": 3}), encoding="utf-8")
    with pytest.raises(rendition.RenditionError):
        rendition.baseline_ids_from_file(sti)

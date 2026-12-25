"""Tests for dumplaeser.py (opdigtede rækker)."""
import io
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from dumplaeser import raekker  # noqa: E402

HOVED = "COPY public.media (id, titel, sha256) FROM stdin;\n"


def stroem(tekst):
    """En rigtig tekststrøm, så linjedelingen er den samme som ved læsning fra pg_restore."""
    return io.TextIOWrapper(io.BytesIO(tekst.encode("utf-8")), encoding="utf-8", newline="\n")


def laes(tekst):
    return list(raekker(stroem(tekst)))


def test_copy_med_specialtegn():
    linjer = HOVED + "1\ta\\tb\\nc\\\\d\t\\N\n" + "\\.\n" + "2\tefter blokken\t\\N\n"
    assert laes(linjer) == [("public.media", {"id": "1", "titel": "a\tb\nc\\d", "sha256": None})]


def test_backslash_foran_bogstav_er_tekst():
    # \\N og \\n i dumpen er bogstavelig backslash efterfulgt af N og n, ikke NULL og linjeskift.
    (_, r), = laes(HOVED + "1\t\\\\N\t\\\\n\\r\n\\.\n")
    assert r == {"id": "1", "titel": "\\N", "sha256": "\\n\r"}


def test_u2028_i_tekst_deler_ikke_raekken():
    (_, r), = laes(HOVED + "1\ta\u2028b\u2029c\x0bd\x0ce\x85f\t\n\\.\n")
    assert r == {"id": "1", "titel": "a\u2028b\u2029c\x0bd\x0ce\x85f", "sha256": ""}


def test_flere_blokke_og_anden_sql():
    tekst = ("SET client_encoding = 'UTF8';\n\n" + HOVED + "1\tx\t\\N\n\\.\n\n"
             'COPY public."user" ("order", note) FROM stdin;\n2\ty\n\\.\n'
             "COPY public.tom (id) FROM stdin;\n\\.\n")
    assert laes(tekst) == [
        ("public.media", {"id": "1", "titel": "x", "sha256": None}),
        ("public.user", {"order": "2", "note": "y"}),
    ]


@pytest.mark.parametrize("tekst", [
    HOVED + "1\themmelig\t\\N\n",                      # afbrudt før "\."
    HOVED + "1\themmelig\n\\.\n",                      # for få felter
    HOVED + "1\themmelig\t\\N\tekstra\n\\.\n",         # for mange felter
])
def test_oedelagt_dump_giver_fejl_uden_indhold(tekst):
    with pytest.raises(ValueError) as fejl:
        laes(tekst)
    assert "hemmelig" not in str(fejl.value)

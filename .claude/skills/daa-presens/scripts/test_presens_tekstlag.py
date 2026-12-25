"""Tests for presens_tekstlag.py.  Alle personer og steder er opdigtede."""
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import presens_tekstlag as pt

LAG = "H ans Bjørn Prøve,f. 1. maj 1950 i Æblerød, f 27. jan.1982"


@pytest.mark.parametrize("laest,ventet", [
    ("{sp:Hans} Bjørn Prøve, f. 1. maj 1950 i Æblerød, † 27. jan. 1982", []),
    ("{sp:Hans} Bjørn Prøve, f. 1. maj 1951 i Æblerød, † 27. jan. 1982", ["tal"]),
    ("{sp:Hans} Bjorn Prøve, f. 1. maj 1950 i Æblerød, † 27. jan. 1982", ["bogstaver"]),
    ("{sp:Hans} Bjørn Prøve, f. 1. maj 1950 i Æblerød, 27. jan. 1982", ["bogstaver"]),
    ("{sp:Hans} Prøve, f. 1. maj 1950 i Æblerød, † 27. jan. 1982", ["bogstaver"]),
])
def test_fejl_i_tal_navne_og_doedskors_vises(laest, ventet):
    assert pt.afvigelser(laest, LAG) == ventet


def test_kendt_stoej_springes_kun_over_i_sin_egen_retning():
    assert pt.afvigelser("Børn i Jægerby K.", "Bøm i Øgerby K.") == []
    assert pt.afvigelser("Bøm", "Børn") == ["bogstaver"]
    assert pt.afvigelser("noget", None) == ["mangler"]
    assert pt.afvigelser("† 4. maj 2001: {sp:Bo} P.", "1 4. maj 2001: B o P.") == []
    assert pt.afvigelser("† 24. maj 2001: {sp:Bo} P.", "124. maj 2001: B o P.") == []
    assert pt.afvigelser("{k:Bo, f. 4. maj 1901, gift} f. 5. juni 1902", "Bo,/ 4. maj 1901, gift £ 5. juni 1902") == []
    assert pt.afvigelser("Bo, 4. maj 1901", "Bo,/ 4. maj 1901") == ["bogstaver"]
    assert "tal" in pt.afvigelser("† 4. maj 2001: {sp:Bo} P.", "14. maj 2001: B o P.")


def _liste(tmp_path, laest):
    from PIL import Image
    lag = ["Naboslægt", "Hans Prøve, f. 1. maj 1950", "Karen Holm, f. 2. juni 1951", "Ole Prøve, f. 3. juli 1975"]
    for m in ("sider", "abbyy", "laesning/opus"):
        (tmp_path / m).mkdir(parents=True)
    Image.new("L", (300, 200), 255).save(tmp_path / "sider/s7.png")
    (tmp_path / "abbyy/s7.linjer.json").write_text(
        json.dumps([{"tekst": t, "bbox": [10, 10 + 40 * i, 290, 40 + 40 * i]} for i, t in enumerate(lag)]), encoding="utf-8")
    (tmp_path / "laesning/opus/s7.txt").write_text("#pdfside 7\n" + "\n".join(laest) + "\n", encoding="utf-8")
    return tmp_path


def test_oversprunget_linje_findes_og_stdout_er_kun_antal(tmp_path, capsys):
    d = _liste(tmp_path, ["Hans Prøve, f. 1. maj 1950", "Ole Prøve, f. 3. juli 1976"])
    assert pt.main([str(d), "--ud", str(d / "kontrol")]) == 0
    assert capsys.readouterr().out == "OK linjer=2 til_kontrol=2 heraf_uden_udsnit=0\n"
    fund = json.loads((d / "kontrol/kontrol.json").read_text(encoding="utf-8"))
    assert [(x["hvad"], x["linje"], x["ark"]) for x in fund] == [(["ikke læst"], None, 1), (["tal"], 2, 1)]
    assert (d / "kontrol/ark-1.png").stat().st_mode & 0o077 == 0


def test_uden_laesning_stopper_den(tmp_path):
    d = _liste(tmp_path, [])
    assert pt.main([str(d), "--ud", str(d / "kontrol")]) == 2

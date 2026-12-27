"""#883, tillægskernens opgave 2: ren dato i Python. Alle navne, steder og årstal er opdigtede."""
import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
from tillaeg_dato import er_kun_dato  # noqa: E402

FIXTUR = json.loads((HER.parents[3] / "tests" / "fixtures" / "kun-dato.json").read_text(encoding="utf-8"))

AFVISTE = [
    None, "", "f. 4. maj 1712", "4. maj 1712 Lilleby", "4. maj 1712, se note",
    "\n1670", "18/11\n1670", "18/11 1670\n",                  # linjeskift før, i og efter
    "18/11\u00a01670",                                         # hårdt mellemrum
    "4. \u017fept. 1712", "4. o\u212at. 1712",                  # langt s og Kelvin-tegnet
    "\uff11\uff16\uff17\uff10",                                 # fuldbredde-cifre
    "1\u258870",                                               # █
]


def test_samme_svar_som_sql_fixturet():
    """Den samme fil prøves mod SQL-funktionen i tests/sql/test-vielse-tekst.sql."""
    forkerte = [(ventet, t) for noegle, ventet in (("godkendt", True), ("afvist", False))
                for t in FIXTUR[noegle] if er_kun_dato(t) is not ventet]
    assert forkerte == []
    assert len(FIXTUR["godkendt"]) >= 15 and len(FIXTUR["afvist"]) >= 25


@pytest.mark.parametrize("tekst", AFVISTE)
def test_afvises_og_staar_i_fixturet(tekst):
    assert er_kun_dato(tekst) is False
    assert tekst in FIXTUR["afvist"]


def test_hoejst_60_tegn():
    """Fixturets lange eksempler er også forkerte på anden vis; her afgør længden alene."""
    paa_60 = "gift 1° mellem 18. september 1670 (?) og 19. november 1675 ?"
    paa_61 = "gift 1° mellem 18. september 1670 (?) og 19. november 1675(?)"
    assert (len(paa_60), len(paa_61)) == (60, 61)
    assert er_kun_dato(paa_60) is True
    assert er_kun_dato(paa_61) is False
    assert er_kun_dato(paa_61.replace("18.", "8.")) is True

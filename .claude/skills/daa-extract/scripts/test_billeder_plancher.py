import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import billeder_plancher as bp  # noqa: E402
import ocr_forbered  # noqa: E402

POST = {"side": 9, "planche_ved": 7, "post": "PX-I.1.0-U", "titel": "Anna Opdigtet 1700-1750", "beskaer": [0, 0, 0, 0]}


class Plancher(unittest.TestCase):
    def test_vandmaerket_er_aldrig_portraettet(self):
        b = [{"width": 565, "height": 856, "color": "rgb"}, {"width": 846, "height": 1082, "color": "rgb"},
             {"width": 2146, "height": 547, "color": "icc"}]
        self.assertEqual(bp.stoerste_farvebillede(b), 1)
        with self.assertRaises(ocr_forbered.ForberedError):
            bp.stoerste_farvebillede(b[2:])

    def test_personen_selv_og_aegtefaellen(self):
        egen = bp.post_til_manifest(POST, "1948")
        self.assertEqual((egen["noegle"], egen["klasse"], egen["refs"], egen["kildested"]),
                         ("daa-1948-s0009-1", "egen", ["PX-I.1.0-U"], "planche ved s. 7"))
        gift = bp.post_til_manifest(POST | {"aegtefaelle": {"navn": "Anna", "aar": [1700, 1750]}}, "1948")
        self.assertEqual((gift["klasse"], gift["refs"], gift["aegtefaelle_anker"], gift["aegtefaelle_aar"]),
                         ("aegtefaelle", [], "PX-I.1.0-U", [1700, 1750]))

    def test_side_uden_for_listen_afvises(self):
        with self.assertRaisesRegex(ocr_forbered.ForberedError, "SIDE_IKKE_TILLADT"):
            ocr_forbered.kontroller_udgave("daa:1948", ocr_forbered.MODEL_TILLADTE_SIDER["daa:1948"]["sha256"], [1])


if __name__ == "__main__":
    unittest.main()

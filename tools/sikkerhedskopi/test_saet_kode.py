"""Tests for saet_kode.py mod en lille lokal server på 127.0.0.1 (opdigtede konti)."""
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import saet_kode  # noqa: E402
from miljoe import PROD_ID, Fejl  # noqa: E402

PROJEKT = "opdigtetopdigtetopdi"
KONTO = "00000000-0000-0000-0000-000000000002"
KODE, NOEGLE = "en lang opdigtet kode æ", "opdigtet-noegle"


class Server(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_PUT(self):
        s = self.server
        s.kald.append((self.path, self.headers["Authorization"], self.headers["apikey"], json.loads(self.rfile.read(int(self.headers["Content-Length"])))))
        self.send_response(s.status)
        if s.status == 302:
            self.send_header("Location", "/andet")
        self.send_header("Content-Length", str(len(s.krop)))
        self.end_headers()
        self.wfile.write(s.krop)


@pytest.fixture
def mappe(tmp_path):
    (tmp_path / "projekt.txt").write_text(PROJEKT + "\n")
    return str(tmp_path)


@pytest.fixture
def server():
    s = ThreadingHTTPServer(("127.0.0.1", 0), Server)
    s.kald, s.status, s.krop = [], 200, json.dumps({"id": KONTO, "email": "hemmelig@example.invalid"}).encode()
    s.url = f"http://127.0.0.1:{s.server_port}"
    threading.Thread(target=s.serve_forever, daemon=True).start()
    yield s
    s.shutdown()
    s.server_close()


def test_koden_saettes_paa_netop_den_konto(server, capsys):
    saet_kode.saet_kode(server.url, KONTO, KODE, NOEGLE)
    assert server.kald == [(f"/auth/v1/admin/users/{KONTO}", f"Bearer {NOEGLE}", NOEGLE, {"password": KODE})]
    assert capsys.readouterr().out == "OK kode\n"


@pytest.mark.parametrize("status, krop, ventet", [(401, b"", "NOEGLE"), (403, b"", "NOEGLE"), (404, b"", "KONTO"), (422, b"", "KODE"), (500, b"", "AUTH"), (302, b"", "AUTH"),
                                                 (200, b'{"id":"en anden, hemmelig"}', "AUTH"), (200, b"hemmelig", "AUTH"), (200, b"[]", "AUTH")])
def test_fejl_giver_kun_en_fast_kode(server, capsys, status, krop, ventet):
    server.status, server.krop = status, krop or b'{"msg":"hemmelig"}'
    with pytest.raises(Fejl) as e:
        saet_kode.saet_kode(server.url, KONTO, KODE, NOEGLE)
    assert e.value.kode == ventet and "hemmelig" not in str(e.value) and KODE not in str(e.value) and NOEGLE not in str(e.value)
    assert capsys.readouterr().out == "" and len(server.kald) == 1


def test_ingen_forbindelse():
    with pytest.raises(Fejl, match="FORBINDELSE"):
        saet_kode.saet_kode("http://127.0.0.1:1", KONTO, KODE, NOEGLE)


@pytest.mark.parametrize("svar, ventet", [((KODE, KODE, NOEGLE), None), ((KODE, "noget andet", NOEGLE), "KODE"), (("kort", "kort", NOEGLE), "KODE"), (("æ" * 40, "æ" * 40, NOEGLE), "KODE"),
                                          ((KODE, KODE, ""), "NOEGLE"), ((KODE, KODE, "nøgle\n"), "NOEGLE"), ((EOFError(),), "AFBRUDT")])
def test_det_tastede_kontrolleres_foer_nettet(mappe, monkeypatch, capsys, svar, ventet):
    kald, svar = [], iter(svar)

    def tast(spoerg):
        x = next(svar)
        if isinstance(x, Exception):
            raise x
        return x
    monkeypatch.setattr(saet_kode.getpass, "getpass", tast)
    monkeypatch.setattr(saet_kode, "saet_kode", lambda *a: kald.append(a))
    assert saet_kode.main([mappe, PROJEKT, KONTO]) == (1 if ventet else 0)
    assert kald == ([] if ventet else [(f"https://{PROJEKT}.supabase.co", KONTO, KODE, NOEGLE)])
    fejl = capsys.readouterr().err
    assert (f"STOP {ventet}: " in fejl) == bool(ventet) and KODE not in fejl and NOEGLE not in fejl


@pytest.mark.parametrize("argv", [[PROD_ID, KONTO], ["kort", KONTO], [PROJEKT, "../andet"], [PROJEKT]])
def test_forkerte_argumenter_afvises(mappe, monkeypatch, capsys, argv):
    monkeypatch.setattr(saet_kode.getpass, "getpass", lambda s: pytest.fail("spurgte"))
    assert saet_kode.main([mappe, *argv]) != 0


@pytest.mark.parametrize("maerke", [None, "a" * 20, ""])
def test_mappen_skal_vaere_maerket_med_projektet(mappe, monkeypatch, capsys, maerke):
    fil = Path(mappe) / "projekt.txt"
    fil.write_text(maerke) if maerke is not None else fil.unlink()
    monkeypatch.setattr(saet_kode.getpass, "getpass", lambda s: pytest.fail("spurgte"))
    assert saet_kode.main([mappe, PROJEKT, KONTO]) == 1 and "STOP FORKERT_PROJEKT: " in capsys.readouterr().err


def test_koden_vises_aldrig(mappe, monkeypatch, capsys):
    def advar(spoerg):
        import warnings
        warnings.warn("kan ses", saet_kode.getpass.GetPassWarning)
        return KODE
    monkeypatch.setattr(saet_kode.getpass, "getpass", advar)
    assert saet_kode.main([mappe, PROJEKT, KONTO]) == 1 and "STOP SYNLIG: " in capsys.readouterr().err

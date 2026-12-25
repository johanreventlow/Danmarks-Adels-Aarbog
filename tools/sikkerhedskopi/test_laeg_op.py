"""Tests for laeg_op.py mod en lille lokal server på 127.0.0.1 (opdigtede filer)."""
import hashlib
import io
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import laeg_op  # noqa: E402
from miljoe import PROD_ID, Fejl  # noqa: E402

FILER = {"1": "portraet/æ 1.jpg", "2": "portraet/2.png", "3": "vaaben/3.ukendt"}
PROJEKT = "opdigtetopdigtetopdi"
PRIVAT = [{"id": "media", "public": False}]


class Server(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def svar(self, status, krop):
        self.send_response(status)
        self.send_header("Content-Length", str(len(krop)))
        self.end_headers()
        self.wfile.write(krop)

    def do_GET(self):
        if self.path != "/storage/v1/bucket":
            assert self.headers["Authorization"] == "Bearer opdigtet-noegle"
            if self.server.hentefejl:
                return self.svar(self.server.hentefejl, b"hemmeligt svar")
            return self.svar(200, self.server.lagt[unquote(self.path.removeprefix("/storage/v1/object/media/"))][0])
        self.svar(200, json.dumps(self.server.boetter).encode())

    def do_POST(self):
        s, krop = self.server, self.rfile.read(int(self.headers["Content-Length"]))
        if self.path.startswith("/storage/v1/object/list-v2/"):
            navne = [{"name": n} for n in s.lagt] if self.path.endswith("/media") else s.andre
            return self.svar(200, json.dumps({"objects": navne, "hasNext": False}).encode())
        sti = unquote(self.path.removeprefix("/storage/v1/object/media/"))
        assert self.headers["Authorization"] == "Bearer opdigtet-noegle" and self.headers["x-upsert"] == "false"
        if s.fejl:
            return self.svar(s.fejl, b"hemmeligt svar")
        if sti in s.lagt:
            return self.svar(400, b'{"statusCode":"409"}')
        s.lagt[sti] = (krop, self.headers["Content-Type"])
        s.efter(sti)
        self.svar(200, b"{}")


def klargoer(s):
    s.boetter, s.lagt, s.andre, s.fejl, s.hentefejl, s.efter = PRIVAT, {}, [], None, None, lambda sti: None


@pytest.fixture
def server():
    s = ThreadingHTTPServer(("127.0.0.1", 0), Server)
    klargoer(s)
    s.url = f"http://127.0.0.1:{s.server_port}"
    threading.Thread(target=s.serve_forever, daemon=True).start()
    yield s
    s.shutdown()
    s.server_close()


@pytest.fixture
def mappe(tmp_path):
    (tmp_path / "filer/media").mkdir(parents=True)
    filer = {}
    for nr, sti in FILER.items():
        b = f"opdigtet {nr}".encode()
        (tmp_path / "filer/media" / nr).write_bytes(b)
        filer[nr] = {"boette": "media", "sti": sti, "sha256": hashlib.sha256(b).hexdigest(), "bytes": len(b)}
    (tmp_path / "indhold.json").write_text(json.dumps({"filer": filer}))
    (tmp_path / "projekt.txt").write_text(PROJEKT + "\n")
    return tmp_path


def koer(mappe, server):
    laeg_op.laeg_op(mappe, server.url, "opdigtet-noegle")


def test_alle_laegges_op_og_igen_uden_at_overskrive(mappe, server, capsys):
    koer(mappe, server)
    assert server.lagt == {FILER["1"]: (b"opdigtet 1", "image/jpeg"), FILER["2"]: (b"opdigtet 2", "image/png"),
                           FILER["3"]: (b"opdigtet 3", "application/octet-stream")}
    koer(mappe, server)
    ud = capsys.readouterr().out
    assert "ANTAL lagt_op 0\nANTAL fandtes 3\n" in ud and "portraet" not in ud


def test_en_anden_fil_paa_samme_sti_taeller_ikke_som_faerdig(mappe, server, capsys):
    server.lagt[FILER["2"]] = (b"noget andet", "image/png")
    with pytest.raises(Fejl, match="ANDEN_FIL"):
        koer(mappe, server)
    assert "OK" not in capsys.readouterr().out


def test_et_svar_der_mangler_er_ikke_en_anden_fil(mappe, server, capsys):
    koer(mappe, server)
    server.hentefejl = 503
    with pytest.raises(Fejl, match="LAEG_OP: .*HTTP 503.*kør kommandoen igen") as e:
        koer(mappe, server)
    assert "hemmeligt" not in str(e.value) and capsys.readouterr().out.count("OK") == 1


def test_det_der_sendes_er_det_der_er_kontrolleret(mappe, server, capsys):
    """Filen ændres, efter at alle filer er set efter, men før den sendes."""
    server.efter = lambda sti: (mappe / "filer/media/3").write_bytes(b"andet")
    with pytest.raises(Fejl, match="KOPI_AENDRET"):
        koer(mappe, server)
    assert FILER["3"] not in server.lagt and "OK" not in capsys.readouterr().out


@pytest.mark.parametrize("aendring", ["mangler", "ekstra"])
def test_listen_afstemmes_foer_ok(mappe, server, capsys, aendring):
    def efter(sti):
        if sti == FILER["3"]:
            server.lagt.pop(FILER["1"]) if aendring == "mangler" else server.lagt.update({"x.jpg": (b"x", "image/jpeg")})
    server.efter = efter
    with pytest.raises(Fejl, match="AFSTEMNING: 1 "):
        koer(mappe, server)
    assert "OK" not in capsys.readouterr().out


def test_en_boette_der_kommer_til_undervejs_opdages(mappe, server, capsys):
    def efter(sti):
        server.boetter, server.andre = [*PRIVAT, {"id": "ny", "public": True}], [{"name": "x.jpg"}]
    server.efter = efter
    with pytest.raises(Fejl, match="AFSTEMNING: 1 "):
        koer(mappe, server)
    assert "OK" not in capsys.readouterr().out


@pytest.mark.parametrize("sted", ["lagt", "andre"])
def test_en_fil_kopien_ikke_har_meldes_foer_noget_laegges_op(mappe, server, capsys, sted):
    """Den kan være slettet siden eller høre til en anden kopi. Også i en bøtte, kopien ikke kender."""
    server.boetter = [*PRIVAT, {"id": "anden", "public": True}]
    if sted == "lagt":
        server.lagt["portraet/fremmed.jpg"] = (b"x", "image/jpeg")
    else:
        server.andre = [{"name": "portraet/fremmed.jpg"}, {"name": FILER["1"]}]
    foer = dict(server.lagt)
    with pytest.raises(Fejl, match="FREMMEDE_FILER") as e:
        koer(mappe, server)
    ud = capsys.readouterr()
    assert server.lagt == foer and "portraet" not in ud.out + ud.err + str(e.value) and "OK" not in ud.out
    assert str(e.value).split(": ")[1].startswith("1 " if sted == "lagt" else "2 ")


@pytest.mark.parametrize("boetter", [[], [{"id": "media", "public": True}], [{"id": "media"}], {"fejl": 1}])
def test_boetten_skal_findes_og_vaere_privat(mappe, server, boetter):
    server.boetter = boetter
    with pytest.raises(Fejl, match="BOETTER"):
        koer(mappe, server)
    assert not server.lagt


def test_en_aendret_fil_eller_ingen_indholdsliste_stopper_foer_noget_sendes(mappe, server):
    (mappe / "filer/media/3").write_bytes(b"andet")
    with pytest.raises(Fejl, match="KOPI_AENDRET"):
        koer(mappe, server)
    (mappe / "indhold.json").unlink()
    with pytest.raises(Fejl, match="INDHOLD"):
        koer(mappe, server)
    assert not server.lagt


def test_afvisning_stopper_uden_svarets_tekst(mappe, server):
    server.fejl = 403
    with pytest.raises(Fejl) as e:
        koer(mappe, server)
    assert "HTTP 403" in str(e.value) and "hemmeligt" not in str(e.value)


@pytest.mark.parametrize("projekt", [PROD_ID, "", "x.example.invalid/aaaaaa", "etandetetandetetande"])
def test_kun_projektet_fra_trin_1(mappe, monkeypatch, capsys, projekt):
    monkeypatch.setattr(laeg_op, "laeg_op", lambda *a: pytest.fail("maa ikke kaldes"))
    monkeypatch.setattr(laeg_op.getpass, "getpass", lambda *a: pytest.fail("maa ikke spoerges"))
    assert laeg_op.main([str(mappe), projekt]) == 1
    (mappe / "projekt.txt").unlink()
    assert laeg_op.main([str(mappe), PROJEKT]) == 1
    assert capsys.readouterr().err.count("STOP FORKERT_PROJEKT") == 2


def test_noeglen_skrives_kun_skjult(mappe, monkeypatch, capsys):
    """Uden en terminal advarer getpass og viser det, man skriver. Så stoppes der."""
    monkeypatch.setattr(laeg_op, "laeg_op", lambda *a: pytest.fail("maa ikke kaldes"))
    monkeypatch.setattr(laeg_op.getpass, "getpass", lambda p: laeg_op.getpass.fallback_getpass(p))
    monkeypatch.setattr("sys.stdin", io.StringIO("opdigtet-noegle\n"))
    assert laeg_op.main([str(mappe), PROJEKT]) == 1
    ud = capsys.readouterr()
    assert "STOP NOEGLE" in ud.err and "opdigtet-noegle" not in ud.out + ud.err


def test_den_rigtige_vej(mappe, monkeypatch):
    kald = []
    monkeypatch.setattr(laeg_op, "laeg_op", lambda *a: kald.append(a))
    monkeypatch.setattr(laeg_op.getpass, "getpass", lambda *a: " opdigtet-noegle ")
    assert laeg_op.main([str(mappe), PROJEKT]) == 0
    assert kald == [(mappe, f"https://{PROJEKT}.supabase.co", "opdigtet-noegle")]

"""Tests for storage.py mod en lille lokal server på 127.0.0.1, der svarer som Storage (opdigtede filer)."""
import hashlib
import json
import ssl
import stat
import sys
import threading
import time
import urllib.error
from contextlib import suppress
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import unquote

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import storage  # noqa: E402
from miljoe import Fejl, Miljoe, Sftp  # noqa: E402

NOEGLE = "opdigtet-noegle"
INDHOLD = b"opdigtet billede \x00\x01" * 1000
ALLE = ["a b.jpg", "æøå/1.jpg", "100%.jpg", "d#?.jpg", "e.jpg", "f.jpg", "g.jpg"]


def sha(b):
    return hashlib.sha256(b).hexdigest()


class Haandtering(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def svar(self, status, krop=b"", hoveder=None, laengde=True):
        self.send_response(status)
        for k, v in (hoveder or {}).items():
            self.send_header(k, v)
        if laengde:
            self.send_header("Content-Length", str(len(krop)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(krop)
        self.close_connection = True

    def do_GET(self):
        s = self.server
        s.agenter.add(self.headers.get("User-Agent"))
        s.log.append(("GET", self.path, self.headers.get("Authorization"), self.headers.get("apikey")))
        if self.path == "/storage/v1/bucket":
            return self.svar(200, json.dumps([{"id": "media", "name": "media"}, {"id": "andet"}]).encode())
        if s.tilstand:
            return s.tilstand(self)
        sti = unquote(self.path.removeprefix("/storage/v1/object/media/"))
        if sti in s.filer:
            return self.svar(200, s.filer[sti])
        return self.svar(404, b'{"statusCode":"404"}')

    def do_POST(self):
        s = self.server
        krop = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        s.agenter.add(self.headers.get("User-Agent"))
        s.log.append(("POST", self.path, self.headers.get("Authorization"), self.headers.get("apikey")))
        s.kroppe.append(krop)
        if s.tilstand:
            return s.tilstand(self)
        start = int(krop.get("cursor", "0"))
        slut = start + 3
        side = {"objects": [{"name": n} for n in ALLE[start:slut]], "hasNext": slut < len(ALLE)}
        if side["hasNext"]:
            side["nextCursor"] = str(slut)
        self.svar(200, json.dumps(side).encode())

    def do_DELETE(self):
        self.server.log.append(("DELETE", self.path, None, None))
        self.svar(500)

    do_PUT = do_DELETE


def start():
    s = ThreadingHTTPServer(("127.0.0.1", 0), Haandtering)
    s.log, s.kroppe, s.tilstand, s.agenter = [], [], None, set()
    s.filer = {n: INDHOLD for n in ALLE}
    threading.Thread(target=s.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()
    return s


@pytest.fixture
def server(monkeypatch):
    monkeypatch.setattr(storage, "PAUSER", (0, 0))
    s = start()
    yield s
    s.shutdown()
    s.server_close()


@pytest.fixture
def m(server, tmp_path):
    return Miljoe(rod=tmp_path, test=True, pg={}, storage_url=f"http://127.0.0.1:{server.server_port}",
                  storage_noegle=NOEGLE, sftp=Sftp("h", "u", 22, "d", tmp_path / "n"),
                  age_noeglefil=tmp_path / "age.key")


@pytest.fixture
def ud(tmp_path):
    mappe = tmp_path / "ud"
    mappe.mkdir()
    return mappe


def fejl(kaldet):
    with pytest.raises(Fejl) as fanget:
        kaldet()
    return fanget.value


def test_boetter(m):
    assert storage.boetter(m) == ["media", "andet"]


def test_flere_sider_og_specialtegn(m, server, ud):
    assert sorted(storage.list_filer(m, "media")) == sorted(ALLE)
    assert len(server.kroppe) == 3 and server.kroppe[0]["with_delimiter"] is False
    for sti in ("æøå/1.jpg", "a b.jpg", "100%.jpg", "d#?.jpg"):
        assert storage.hent(m, "media", sti, ud / "p") == sha(INDHOLD)
        assert (ud / "p").read_bytes() == INDHOLD
    stier = [p for metode, p, *_ in server.log if metode == "GET"]
    assert stier[0] == "/storage/v1/object/media/%C3%A6%C3%B8%C3%A5/1.jpg"
    assert stier[1:] == ["/storage/v1/object/media/" + x for x in ("a%20b.jpg", "100%25.jpg", "d%23%3F.jpg")]
    assert stat.S_IMODE((ud / "p").stat().st_mode) == 0o600 and list(ud.iterdir()) == [ud / "p"]
    assert all(a == f"Bearer {NOEGLE}" and k == NOEGLE for _, _, a, k in server.log)


@pytest.mark.parametrize("status, varig", [(401, True), (403, True), (400, False), (404, False), (500, False), (429, False)])
def test_et_afvist_login_er_varigt(m, server, status, varig):
    server.tilstand = lambda h: h.svar(status, b"{}")
    with pytest.raises(Fejl) as fanget:
        storage.list_filer(m, "media")
    assert fanget.value.varig is varig


def test_et_afvist_certifikat_er_varigt(m, monkeypatch):
    def aaben(*a, **k):
        raise urllib.error.URLError(ssl.SSLCertVerificationError("hemmelig"))
    monkeypatch.setattr(storage, "_AABNER", SimpleNamespace(open=aaben))
    with pytest.raises(Fejl) as fanget:
        storage.boetter(m)
    assert fanget.value.varig and "certifikat" in fanget.value.tekst and "hemmelig" not in str(fanget.value)


def test_tom_fil(m, server, ud):
    server.filer["tom"] = b""
    assert storage.hent(m, "media", "tom", ud / "p") == sha(b"")


@pytest.mark.parametrize("sti", ["", "/a", "a//b", "../a", "a/.."])
def test_ugyldig_sti_sendes_ikke(m, server, ud, sti):
    assert fejl(lambda: storage.hent(m, "media", sti, ud / "p")).kode == "STORAGE_HENT"
    assert server.log == []


def side(svar):
    return lambda h: h.svar(200, json.dumps(svar).encode())


def test_gentaget_cursor_stopper(m, server):
    server.tilstand = side({"objects": [{"name": "a"}], "hasNext": True, "nextCursor": "samme"})
    assert fejl(lambda: storage.list_filer(m, "media")).kode == "STORAGE_LISTE"
    assert len(server.kroppe) == 2


@pytest.mark.parametrize("svar", [
    [], {}, {"objects": None, "hasNext": False}, {"objects": [{}], "hasNext": False},
    {"objects": [{"name": ""}], "hasNext": False}, {"objects": []},
    {"objects": [], "hasNext": True}, {"objects": [], "hasNext": True, "nextCursor": ""},
])
def test_uventet_listesvar_er_ikke_en_tom_liste(m, server, svar):
    server.tilstand = side(svar)
    assert fejl(lambda: storage.list_filer(m, "media")).kode == "STORAGE_LISTE"


def test_liste_500_proeves_tre_gange(m, server):
    server.tilstand = lambda h: h.svar(500, b"x")
    assert fejl(lambda: storage.list_filer(m, "media")).kode == "STORAGE_LISTE"
    assert len(server.log) == 3


@pytest.mark.parametrize("status, krop", [
    (404, b"{}"), (400, b'{"statusCode":"404","error":"not_found"}'),
])
def test_404_er_findes_ikke(m, server, ud, status, krop):
    server.tilstand = lambda h: h.svar(status, krop)
    with pytest.raises(storage.FindesIkke) as fanget:
        storage.hent(m, "media", "hemmelig/sti.jpg", ud / "p")
    assert "hemmelig" not in str(fanget.value)
    assert len(server.log) == 1 and list(ud.iterdir()) == []


def test_anden_400_er_en_fejl(m, server, ud):
    server.tilstand = lambda h: h.svar(400, b'{"statusCode":"400"}')
    assert fejl(lambda: storage.hent(m, "media", "a", ud / "p")).kode == "STORAGE_HENT"


def test_500_proeves_tre_gange_og_fejler(m, server, ud):
    server.tilstand = lambda h: h.svar(500, b"krop-med-markoer")
    f = fejl(lambda: storage.hent(m, "media", "hemmelig/sti.jpg", ud / "p"))
    assert f.kode == "STORAGE_HENT" and len(server.log) == 3 and list(ud.iterdir()) == []
    tekst = str(f) + repr(f)
    for hemmelig in ("hemmelig", "sti.jpg", "markoer", "127.0.0.1", str(server.server_port), NOEGLE):
        assert hemmelig not in tekst
    assert f.__cause__ is None and f.__suppress_context__


def test_nyt_forsoeg_efter_500_lykkes(m, server, ud):
    server.tilstand = lambda h: h.svar(500 if len(h.server.log) == 1 else 200, b"ok")
    assert storage.hent(m, "media", "e.jpg", ud / "p") == sha(b"ok")
    assert len(server.log) == 2


@pytest.mark.parametrize("chunked", [False, True])
def test_en_fil_der_drypper(m, server, ud, monkeypatch, chunked):
    """Hver bid når frem inden for TIMEOUT, så kun den samlede grænse stopper den."""
    monkeypatch.setattr(storage, "FIL_TID", 0.5)

    def dryp(h):
        h.send_response(200)
        h.send_header(*(("Transfer-Encoding", "chunked") if chunked else ("Content-Length", "100")))
        h.end_headers()
        with suppress(OSError):  # klienten går
            for _ in range(100):
                h.wfile.write(b"1\r\nx\r\n" if chunked else b"x")
                time.sleep(0.1)
    server.tilstand = dryp
    begyndt = time.monotonic()
    f = fejl(lambda: storage.hent(m, "media", "e.jpg", ud / "p"))
    assert f.kode == "STORAGE_HENT" and "i tide" in f.tekst and time.monotonic() - begyndt < 5
    assert len(server.log) == 1 and list(ud.iterdir()) == []


def test_foelger_ikke_omdirigering(m, server, ud):
    anden = start()
    try:
        maal = f"http://127.0.0.1:{anden.server_port}/storage/v1/object/media/e.jpg"
        server.tilstand = lambda h: h.svar(302, hoveder={"Location": maal})
        assert fejl(lambda: storage.hent(m, "media", "e.jpg", ud / "p")).kode == "STORAGE_HENT"
        assert anden.log == [] and list(ud.iterdir()) == []
    finally:
        anden.shutdown()
        anden.server_close()


def afkortet(h):
    h.send_response(200)
    h.send_header("Content-Length", "100000")
    h.send_header("Connection", "close")
    h.end_headers()
    h.wfile.write(b"x" * 5000)
    h.close_connection = True


def test_afkortet_svar(m, server, ud):
    (ud / "p").write_bytes(b"gammel")
    server.tilstand = afkortet
    assert fejl(lambda: storage.hent(m, "media", "e.jpg", ud / "p")).kode == "STORAGE_HENT"
    assert len(server.log) == 3
    assert list(ud.iterdir()) == [ud / "p"] and (ud / "p").read_bytes() == b"gammel"


def test_svar_uden_laengde_afvises(m, server, ud):
    server.tilstand = lambda h: h.svar(200, b"halv", laengde=False)
    assert fejl(lambda: storage.hent(m, "media", "e.jpg", ud / "p")).kode == "STORAGE_HENT"
    assert list(ud.iterdir()) == []


def chunked(slut):
    def haandter(h):
        h.svar(200, b"4\r\nabcd\r\n" + slut, {"Transfer-Encoding": "chunked"}, laengde=False)
    return haandter


def test_chunked_laest_til_ende_godtages(m, server, ud):
    server.tilstand = chunked(b"0\r\n\r\n")
    assert storage.hent(m, "media", "e.jpg", ud / "p") == sha(b"abcd")


def test_chunked_uden_afslutning_afvises(m, server, ud):
    server.tilstand = chunked(b"")
    assert fejl(lambda: storage.hent(m, "media", "e.jpg", ud / "p")).kode == "STORAGE_HENT"
    assert list(ud.iterdir()) == []


def test_fejl_paa_disken_melder_ikke_stien(m, ud):
    f = fejl(lambda: storage.hent(m, "media", "e.jpg", ud / "mangler" / "p"))
    assert f.kode == "STORAGE_HENT" and "mangler" not in str(f)


def test_kun_laesekald(m, server, ud):
    storage.boetter(m)
    for sti in storage.list_filer(m, "media"):
        storage.hent(m, "media", sti, ud / "p")
    assert {(metode, p.startswith("/storage/v1/object/list-v2/")) for metode, p, *_ in server.log} == {
        ("GET", False), ("POST", True)}
    assert server.agenter == {"sikkerhedskopi/1"}

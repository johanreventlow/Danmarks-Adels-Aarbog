"""Tests for fjernlager.py med en erstatning for sftp (attrap.py). Kun midlertidige mapper."""
import json
import stat
import sys
from pathlib import Path

import pytest

MAPPE = Path(__file__).resolve().parent
sys.path.insert(0, str(MAPPE))
import fjernlager  # noqa: E402
import programmer  # noqa: E402
from fjernlager import Fjernlager  # noqa: E402
from miljoe import Fejl, Miljoe, Sftp  # noqa: E402

KOPI = "daa-kopi-20261223T200000Z.tar.age"


@pytest.fixture
def verden(tmp_path, monkeypatch):
    for navn in programmer.PROGRAMMER:
        monkeypatch.setitem(programmer.PROGRAMMER, navn, [sys.executable, str(MAPPE / "attrap.py"), navn, str(tmp_path)])
    (tmp_path / "rod").mkdir()
    (tmp_path / "server").mkdir()
    tilstand(tmp_path)
    return tmp_path


def tilstand(verden, **t):
    (verden / "tilstand.json").write_text(json.dumps(t))


def kald(verden):
    return [json.loads(x) for x in (verden / "kald.jsonl").read_text().splitlines()]


def lager(verden, test=True, mappe=None, noegle="/n/50%/ssh", **sftp):
    felter = dict(host="server.example", bruger="kopibruger", port=2222, mappe=mappe or str(verden / "server"),
                  noegle=Path(noegle))
    return Fjernlager(Miljoe(rod=verden / "rod", test=test, pg={"PGPASSWORD": "opdigtet-kode"}, storage_url="",
                             storage_noegle="", sftp=Sftp(**{**felter, **sftp}), age_noeglefil=Path("/a")))


def test_mappen_oprettes_kun_naar_den_mangler(verden):
    f = lager(verden)
    f.klar()
    mappe = verden / "server" / "sikkerhedskopi"
    assert stat.S_IMODE(mappe.stat().st_mode) == 0o700
    mappe.chmod(0o750)
    f.klar()
    assert stat.S_IMODE(mappe.stat().st_mode) == 0o750 and len(kald(verden)) == 3


def test_rundtur(verden):
    f = lager(verden)
    f.klar()
    (verden / "l ok").write_bytes(b"indhold")
    f.send(verden / "l ok", f".{KOPI}.del")
    assert f.liste() == {f".{KOPI}.del": 7}
    f.omdoeb(f".{KOPI}.del", KOPI)
    f.hent(KOPI, verden / "retur")
    assert f.liste() == {KOPI: 7} and (verden / "retur").read_bytes() == b"indhold"
    f.slet(KOPI)
    assert f.liste() == {}


def test_fremmede_navne_ignoreres(verden):
    f = lager(verden)
    f.klar()
    s = verden / "server" / "sikkerhedskopi"
    for navn in ("noter.txt", "x " + KOPI, KOPI + ".txt", "daa-kopi-2026.tar.age", ".daa-kopi-x.del",
                 "daa-kopi-20261399T200000Z.tar.age"):
        (s / navn).write_text("x")
    (s / (KOPI + ".json")).mkdir()
    (s / KOPI).write_text("abc")
    assert f.liste() == {KOPI: 3}


@pytest.mark.parametrize("navn", ["noter.txt", "../" + KOPI, KOPI + "\n", "*", ""])
def test_kun_egne_navne_roeres(verden, navn):
    f = lager(verden)
    for handling in (lambda: f.slet(navn), lambda: f.omdoeb(KOPI, navn), lambda: f.omdoeb(navn, KOPI),
                     lambda: f.send(verden / "x", navn), lambda: f.hent(navn, verden / "x")):
        with pytest.raises(ValueError):
            handling()
    assert not (verden / "kald.jsonl").exists()


def test_argumenter_i_prod(verden):
    f = lager(verden, test=False)
    f.klar()
    k = kald(verden)[0]
    assert k["arg"] == [
        "-b", "-", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=20",
        "-o", "ServerAliveInterval=15", "-o", "IdentitiesOnly=yes", "-i", "/n/50%%/ssh", "-P", "2222",
        "--", "kopibruger@server.example"]
    assert k["env"] == {}  # databasens adgangskode gives ikke videre


def test_testtilstand_bruger_den_lokale_sftp_server(verden):
    lager(verden).klar()
    arg = kald(verden)[0]["arg"]
    assert arg[-2:] == ["-D", "/usr/libexec/sftp-server"] and not any("example" in a for a in arg)


@pytest.mark.parametrize("aendring", [{"mappe": "a\nrm x"}, {"mappe": "a\\b"}, {"noegle": "relativ"}])
def test_stier_der_ikke_kan_citeres_afvises(verden, aendring):
    with pytest.raises(Fejl) as fanget:
        lager(verden, **aendring)
    assert fanget.value.kode == "SFTP_OPSAETNING"


def test_mappe_med_specialtegn(verden):
    (verden / 'a b"[1]*').mkdir()
    f = lager(verden, mappe=str(verden / 'a b"[1]*'))
    f.klar()
    assert f.liste() == {} and (verden / 'a b"[1]*' / "sikkerhedskopi").is_dir()


@pytest.mark.parametrize("t", [{"sftp_nede": True}, {"sftp_fejl": [["ls", "i"]], "sftp_kode": 1}])
def test_en_mislykket_liste_er_aldrig_en_tom_liste(verden, t):
    f = lager(verden)
    f.klar()
    tilstand(verden, **t)
    for handling in (f.liste, f.klar):
        with pytest.raises(Fejl) as fanget:
            handling()
        assert fanget.value.kode == "SFTP" and "server" not in str(fanget.value)


def test_program_der_ikke_svarer_stoppes(verden, monkeypatch):
    monkeypatch.setitem(programmer.PROGRAMMER, "sftp", [sys.executable, "-c", "import time; time.sleep(60)"])
    monkeypatch.setattr(fjernlager, "KORT", 0.3)
    with pytest.raises(Fejl) as fanget:
        lager(verden).liste()
    assert fanget.value.kode == "SFTP" and not programmer._koerende

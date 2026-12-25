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
    assert stat.S_IMODE(mappe.stat().st_mode) == 0o750 and len(kald(verden)) == 5


def test_server_uden_chmod(verden):
    tilstand(verden, chmod_afviser=True)
    f = lager(verden)
    assert f.klar() is False and f.liste() == {}  # mappen er oprettet
    assert f.klar() is True  # der prøves kun, når mappen oprettes


def erstat(verden, f, indhold=b"ny"):
    (verden / "ny").write_bytes(indhold)
    f.send(verden / "ny", f".{KOPI}.json.del")
    f.erstat_kvittering(KOPI, 2)


@pytest.mark.parametrize("afviser", [False, True])
@pytest.mark.parametrize("fandtes", [False, True])
def test_erstat_kvittering(verden, afviser, fandtes):
    f = lager(verden)
    f.klar()
    s = verden / "server" / "sikkerhedskopi"
    (s / KOPI).write_bytes(b"pakke")
    if fandtes:
        (s / (KOPI + ".json")).write_bytes(b"gammel")
    tilstand(verden, rename_afviser=afviser)
    erstat(verden, f)
    assert {p.name: p.read_bytes() for p in s.iterdir()} == {KOPI: b"pakke", KOPI + ".json": b"ny"}


@pytest.mark.parametrize("t, indhold", [
    ({"sftp_fejl": [["rename", ".json"]], "sftp_kode": 255}, b"ny"),  # forbindelsen er væk: omdøbningen kan være sket
    ({"rename_afviser": True}, b"halv fil"),  # den nye er ikke kommet helt over
    ({"rename_afviser": True, "sftp_fejl": [["ls", "i"]]}, b"ny")])  # det kan ikke ses, om den nye er der
def test_den_gamle_kvittering_slettes_ikke_i_tvivl(verden, t, indhold):
    f = lager(verden)
    f.klar()
    s = verden / "server" / "sikkerhedskopi"
    for navn in (KOPI, KOPI + ".json"):
        (s / navn).write_bytes(b"gammel")
    tilstand(verden, **t)
    with pytest.raises(Fejl) as fanget:
        erstat(verden, f, indhold)
    assert fanget.value.kode == "SFTP"
    assert (s / KOPI).read_bytes() == (s / (KOPI + ".json")).read_bytes() == b"gammel"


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

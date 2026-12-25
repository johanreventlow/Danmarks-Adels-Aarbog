"""Tests for cli.py: kommandoerne kaldt i processen med samme erstatninger som test_kopi."""
import errno
import io
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import time
from datetime import timedelta

import pytest

import attrap
import cli
import kopi
import programmer
from test_kopi import ANTAL, FILER, FORFALSKET, MAPPE, MODTAGER, NAVN, NU, UretRettes, forfalsk, navn_for, sha, v  # noqa: F401  (v er en fixture)


@pytest.fixture
def koer(v, capfd):
    def _koer(*arg, nu=NU):
        v.ur = nu
        v.skriv()
        capfd.readouterr()
        rc = cli.main(list(arg), v.environ, nu)
        ud = capfd.readouterr()
        assert attrap.STDERR not in ud.out + ud.err and "Traceback" not in ud.err
        return rc, ud.out.splitlines(), ud.err.splitlines()
    return _koer


def stoppet(svar, kode):
    rc, _, err = svar
    assert rc == 1 and len(err) == 1 and err[0].startswith(f"STOP {kode}: "), svar
    return err[0]


def dage(n):
    return NU - timedelta(days=n)


def filer_i(mappe):
    return {p.relative_to(mappe).as_posix(): p.read_bytes() for p in mappe.rglob("*") if p.is_file()}


# --- brug og fejl ------------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("arg", [[], ["andet"], ["kopi", "x"], ["godkend"], ["udpak", "x"], ["status", "x"],
                                 ["kraev-frisk", "x"]])
def test_ukendt_argument(v, koer, arg):
    v.environ = {}  # forkert brug opdages, før noget læses
    rc, ud, err = koer(*arg)
    assert rc == 2 and ud == [] and err and v.kald() == [] and not v.rod.exists()


def test_fejl_i_miljoet_er_et_stop(v, koer):
    v.environ["SIKKERHEDSKOPI_TEST"] = "0"
    stoppet(koer("status"), "TESTFLAG")


@pytest.mark.parametrize("fejl, linje", [(RuntimeError("Opdigtet Titel"), "STOP UVENTET: RuntimeError"),
                                         (programmer.Afbrudt(), "STOP AFBRUDT: kørslen blev stoppet"),
                                         (KeyboardInterrupt(), "STOP AFBRUDT: kørslen blev stoppet")])
def test_uventet_fejl_viser_kun_typen(koer, monkeypatch, fejl, linje):
    def lokale(*a):
        raise fejl
    monkeypatch.setattr(kopi, "lokale", lokale)
    assert koer("status") == (1, [], [linje])


# --- kopi --------------------------------------------------------------------------------------------------------------
def test_kopi(v, koer):
    rc, ud, err = koer("kopi")
    pakke = (v.kopier / NAVN).read_bytes()
    assert rc == 0 and err == [] and kvit(v.kopier, NAVN)["antal"] == ANTAL
    assert ud == [f"OK kopi: {NAVN} kontrolleret begge steder", *(f"ANTAL {n} {t}" for n, t in kvit(v.kopier, NAVN)["antal"].items()),
                  f"ANTAL bytes {len(pakke)}", f"OK sha256: {sha(pakke)}"]


def test_kopi_uden_grundlag_er_ikke_ok(v, koer):
    v.gammel(dage(7), antal={"person": 10})
    svar = koer("kopi")
    assert f"godkend {NAVN}" in stoppet(svar, "IKKE_RIMELIG")
    assert "ANTAL fact 10" in svar[1] and "ANTAL forrige_person 10" in svar[1]
    assert not any(x.startswith("OK") for x in svar[1])


def test_kopi_med_fald(v, koer):
    v.gammel(dage(7))
    v.personer = 1
    svar = koer("kopi")
    assert f"godkend {NAVN}" in stoppet(svar, "FALD")
    assert "ANTAL person 1" in svar[1] and "ANTAL forrige_person 10" in svar[1]


def test_kun_kendte_taellere_udskrives(v, koer):
    v.gammel(dage(8), antal={**ANTAL, "Opdigtet Titel\nOK alt er godt": 3, "person": "Opdigtet"})
    navn = v.gammel(dage(1), rimelig=False, antal={**ANTAL, "x\nSTOP": 1, "filer": True})
    rc, ud, _ = koer("godkend", navn)
    assert rc == 0 and len(ud) == 6 + 1 + 6 + 1 and not any("Opdigtet" in x or "STOP" in x for x in ud)


# --- status ------------------------------------------------------------------------------------------------------------
def test_status_linjer(v, koer):
    for n in (16, 9, 2):
        v.gammel(dage(n))
    assert koer("status") == (0, [f"OK nyeste: {navn_for(dage(2))} (2 dage gammel)", "ANTAL lokalt 3",
                                  "ANTAL server 3"], [])


def test_status_laeser_kun(v, koer):
    v.gammel(dage(2))
    foer = filer_i(v.tmp / "server"), filer_i(v.rod)
    koer("status")
    assert (filer_i(v.tmp / "server"), filer_i(v.rod)) == foer
    assert [k["navn"] for k in v.kald()] == ["sftp"] * len(v.kald()) and not (v.rod / "laas").exists()


def test_status_uden_kopi(v, koer):
    v.server.mkdir(parents=True)
    stoppet(koer("status"), "INGEN_KOPI")


def test_status_uden_god_kopi_naevner_den_ikke_godkendte(v, koer):
    navn = v.gammel(dage(1), rimelig=False)
    svar = koer("status")
    stoppet(svar, "INGEN_KOPI")
    assert f"BEMÆRK IKKE_GODKENDT: {navn}" in svar[1]


@pytest.mark.parametrize("sted, tal", [("l", (2, 1)), ("s", (1, 2))])
def test_status_naar_en_kopi_kun_findes_ét_sted(v, koer, sted, tal):
    v.gammel(dage(9))
    v.gammel(dage(2), steder=sted)
    rc, ud, _ = koer("status")
    assert rc == 0
    assert ud == [f"OK nyeste: {navn_for(dage(9))} (9 dage gammel)", f"ANTAL lokalt {tal[0]}",
                  f"ANTAL server {tal[1]}", "BEMÆRK KUN_ET_STED: 1", "BEMÆRK KOPI_GAMMEL: 9 dage"]


def test_status_uden_kopi_begge_steder(v, koer):
    v.gammel(dage(2), steder="l")
    v.server.mkdir(parents=True)
    svar = koer("status")
    stoppet(svar, "KUN_ET_STED")
    assert "BEMÆRK KUN_ET_STED: 1" in svar[1]


def test_status_nyere_kopi_ikke_godkendt_og_mangler(v, koer):
    v.gammel(dage(8), mangler_i_storage=2)
    navn = v.gammel(dage(1), rimelig=False)
    rc, ud, _ = koer("status")
    assert rc == 0 and ud[1:] == ["ANTAL lokalt 1", "ANTAL server 1", f"BEMÆRK IKKE_GODKENDT: {navn}",
                                  "BEMÆRK MANGLER_I_STORAGE: 2"]  # 8 dage er ikke »over 8 dage«


def test_status_uden_server(v, koer):
    v.gammel(dage(2))
    v.t["sftp_nede"] = True
    rc, ud, err = koer("status")
    assert rc == 1 and ud == ["ANTAL lokalt 1", "BEMÆRK SERVER: SFTP"] and err == []


def test_status_foer_allerfoerste_kopi(v, koer):
    assert not v.server.exists()
    stoppet(koer("status"), "INGEN_KOPI")
    assert not v.server.exists()


def test_status_uden_servermappe_men_med_lokal_kopi(v, koer):
    v.gammel(dage(1), steder="l")
    svar = koer("status")
    stoppet(svar, "KUN_ET_STED")
    assert "ANTAL server 0" in svar[1]


def test_kopi_laeser_aldrig_en_fejlet_liste_som_tom(v, koer):
    v.t["sftp_fejl"] = [["ls", "sikkerhedskopi"]]
    stoppet(koer("kopi"), "SFTP")
    assert not (v.kopier / NAVN).exists()


FREMTID = NU + timedelta(days=30)


def test_status_uden_fremtidige(v, koer):
    v.gammel(dage(9))
    v.gammel(FREMTID)
    v.gammel(NU + timedelta(minutes=6), steder="l", rimelig=False)
    assert koer("status") == (0, ["BEMÆRK KOPI_FREMTID: 2", f"OK nyeste: {navn_for(dage(9))} (9 dage gammel)",
                                  "ANTAL lokalt 1", "ANTAL server 1", "BEMÆRK KOPI_GAMMEL: 9 dage"], [])


def test_status_taaler_et_ur_der_er_lidt_foran(v, koer):
    navn = v.gammel(NU + timedelta(minutes=5))
    assert koer("status") == (0, [f"OK nyeste: {navn} (0 dage gammel)", "ANTAL lokalt 1", "ANTAL server 1"], [])


def test_status_kun_fremtidige(v, koer):
    v.gammel(FREMTID)
    svar = koer("status")
    stoppet(svar, "INGEN_KOPI")
    assert svar[1] == ["BEMÆRK KOPI_FREMTID: 1"]


def test_kraev_frisk_uden_fremtidige(v, koer):
    v.koer()
    v.gammel(FREMTID)
    rc, ud, err = koer("kraev-frisk")
    assert rc == 0 and err == []
    assert ud[:2] == ["BEMÆRK KOPI_FREMTID: 1", f"OK kopi_frisk: {v.kopier / NAVN}"]


@pytest.mark.parametrize("gammel, kode", [(True, "KOPI_GAMMEL"), (False, "INGEN_KOPI")])
def test_kraev_frisk_fremtidig_kopi_er_aldrig_frisk(v, koer, gammel, kode):
    if gammel:
        v.gammel(dage(1))
    v.gammel(FREMTID)
    svar = koer("kraev-frisk")
    stoppet(svar, kode)
    assert svar[1] == ["BEMÆRK KOPI_FREMTID: 1"]


@pytest.mark.parametrize("skade", ["vaek", "kort", "kun-kvittering-et-sted"])
def test_status_oedelagt_nyere_kopi(v, koer, skade):
    v.gammel(dage(8))
    navn = v.gammel(dage(1), steder="l" if skade == "kun-kvittering-et-sted" else "ls")
    for mappe in (v.kopier, v.server):
        if (mappe / navn).exists():
            (mappe / navn).write_bytes(b"x") if skade == "kort" else (mappe / navn).unlink()
    rc, ud, _ = koer("status")
    assert rc == 0 and ud[1:] == ["ANTAL lokalt 1", "ANTAL server 1", "BEMÆRK KOPI_OEDELAGT: 1"]


def test_status_under_ascii_sprog(v):
    v.gammel(dage(9))
    v.skriv()
    barn = ("import json, runpy, sys; sys.path.insert(0, sys.argv[1]); import programmer; "
            "programmer.PROGRAMMER.update(json.loads(sys.argv[2])); sys.argv = ['cli.py', 'status']; "
            "runpy.run_path(sys.path[0] + '/cli.py', run_name='__main__')")
    env = {**v.environ, "PYTHONIOENCODING": "ascii"}
    r = subprocess.run([sys.executable, "-c", barn, str(MAPPE), json.dumps(kopi.PROGRAMMER)], env=env,
                       capture_output=True, timeout=60)
    assert r.returncode == 0 and "BEMÆRK KOPI_GAMMEL" in r.stdout.decode("utf-8"), r
    env = {**env, "PGDATABASE": ""}
    r = subprocess.run([sys.executable, str(MAPPE / "cli.py"), "status"], env=env, capture_output=True, timeout=60)
    assert r.returncode == 1 and "skal være" in r.stderr.decode("utf-8"), r


# --- godkend -----------------------------------------------------------------------------------------------------------
def kvit(mappe, navn):
    return json.loads((mappe / (navn + ".json")).read_text())


def ret_kvit(v, mappe, navn, **felter):
    """Ændrer kvitteringen og sætter et nyt, gyldigt segl."""
    (mappe / (navn + ".json")).write_bytes(v.med_segl({**kvit(mappe, navn), **felter}))


def test_godkend_skriver_begge_steder(v, koer):
    forrige = v.gammel(dage(8))
    navn = v.gammel(dage(1), rimelig=False, antal={**ANTAL, "person": 5})
    rc, ud, err = koer("godkend", navn)
    assert rc == 0 and err == []
    assert "ANTAL person 5" in ud and "ANTAL forrige_person 10" in ud and f"BEMÆRK FORRIGE: {forrige}" in ud
    assert ud[-1] == f"OK godkend: {navn} er godkendt begge steder"
    assert kvit(v.server, navn) == kvit(v.kopier, navn) and kvit(v.kopier, navn)["godkendt"] is True
    assert "bytes_fundet" not in kvit(v.kopier, navn) and not kvit(v.kopier, navn)["rimelig"]
    assert stat.S_IMODE((v.kopier / (navn + ".json")).stat().st_mode) == 0o600
    assert v.navne(v.kopier) == v.navne(v.server) == sorted([forrige, forrige + ".json", navn, navn + ".json"])
    assert (v.rod / "laas").exists()

    foer = filer_i(v.tmp / "server"), filer_i(v.rod), len(v.kald())
    rc, ud, _ = koer("godkend", navn)
    assert rc == 0 and ud[-1] == f"OK godkend: {navn} var allerede god; intet er ændret"
    assert (filer_i(v.tmp / "server"), filer_i(v.rod)) == foer[:2]


def test_godkend_serveren_foerst(v, koer):
    navn = v.gammel(dage(1), rimelig=False)
    v.t["sftp_fejl"] = [["rename", navn + ".json"]]
    stoppet(koer("godkend", navn), "SFTP")
    assert not kvit(v.kopier, navn)["godkendt"] and (v.server / navn).read_bytes() == b"gammel kopi"
    assert not [n for n in v.navne(v.kopier) if n.startswith(".")]
    assert navn + ".json" not in v.navne(v.server)  # slettet for at gøre plads til den nye, der så ikke kunne omdøbes
    v.t = {}
    assert koer("godkend", navn)[0] == 0
    assert kvit(v.server, navn) == kvit(v.kopier, navn) and kvit(v.server, navn)["godkendt"]


def test_godkend_paa_en_server_der_ikke_overskriver(v, koer):
    andre = v.gammel(dage(8))
    navn = v.gammel(dage(1), rimelig=False)
    v.t["rename_afviser"] = True
    rc, ud, err = koer("godkend", navn)
    assert rc == 0 and err == [] and ud[-1] == f"OK godkend: {navn} er godkendt begge steder"
    assert kvit(v.server, navn) == kvit(v.kopier, navn) and kvit(v.server, navn)["godkendt"]
    assert v.navne(v.server) == v.navne(v.kopier) == sorted([andre, andre + ".json", navn, navn + ".json"])
    assert (v.server / navn).read_bytes() == b"gammel kopi"


def test_godkend_efter_at_kvitteringen_forsvandt_midt_i_udskiftningen(v, koer):
    """Serveren overskriver ikke; den gamle er slettet, svaret forsvandt, og så var der ikke mere forbindelse."""
    navn = v.gammel(dage(1), rimelig=False)
    v.t = {"rename_afviser": True, "sftp_brud": {"ord": "rm", "efter": True, "derefter_nede": True}}
    stoppet(koer("godkend", navn), "SFTP")
    assert navn + ".json" not in v.navne(v.server) and (v.server / navn).read_bytes() == b"gammel kopi"
    v.t = {"rename_afviser": True}
    assert koer("godkend", navn)[0] == 0
    assert kvit(v.server, navn) == kvit(v.kopier, navn) and kvit(v.server, navn)["godkendt"]
    assert v.navne(v.server) == v.navne(v.kopier) == [navn, navn + ".json"]


@pytest.mark.parametrize("rimelig", [True, False])
def test_godkend_genskaber_serverens_manglende_kvittering(v, koer, rimelig):
    navn = v.gammel(dage(1), rimelig=rimelig)
    (v.server / (navn + ".json")).unlink()
    rc, ud, _ = koer("godkend", navn)
    assert rc == 0 and kvit(v.server, navn) == kvit(v.kopier, navn)
    assert koer("status")[1][0] == f"OK nyeste: {navn} (1 dage gammel)"


@pytest.mark.parametrize("skade, kode", [("pakke-vaek", "KVITTERING"), ("pakke-kort", "STOERRELSE"),
                                         ("lokal-forfalsket", "KVITTERING"), ("lokal-pakke-kort", "STOERRELSE")])
def test_godkend_uden_serverens_kvittering_afvises(v, koer, skade, kode):
    navn = v.gammel(dage(1), rimelig=False)
    (v.server / (navn + ".json")).unlink()
    if skade == "pakke-vaek":
        (v.server / navn).unlink()
    elif skade == "lokal-forfalsket":
        forfalsk(v.kopier, navn, antal={})
    else:
        ((v.server if skade == "pakke-kort" else v.kopier) / navn).write_bytes(b"kort")
    foer = filer_i(v.tmp / "server")
    stoppet(koer("godkend", navn), kode)
    assert filer_i(v.tmp / "server") == foer


@pytest.mark.parametrize("sted", ["kopier", "server"])
def test_godkend_goer_det_andet_sted_faerdigt(v, koer, sted):
    navn = v.gammel(dage(1), rimelig=False)
    mappe = getattr(v, sted)
    ret_kvit(v, mappe, navn, godkendt=True)
    rc, ud, _ = koer("godkend", navn)
    assert rc == 0 and ud[-1] == f"OK godkend: {navn} er godkendt begge steder"
    assert kvit(v.server, navn) == kvit(v.kopier, navn) and kvit(v.kopier, navn)["godkendt"]


@pytest.mark.parametrize("navn", ["andet", navn_for(dage(1)), NAVN + ".json", "../" + NAVN])
def test_godkend_ukendt_navn_afvises(v, koer, navn):
    v.server.mkdir(parents=True)
    stoppet(koer("godkend", navn), "UKENDT_KOPI")


@pytest.mark.parametrize("skade, kode", [("uden_server", "KVITTERING"), ("ugyldig", "KVITTERING"),
                                         ("stoerrelse", "STOERRELSE"), ("afviger", "KVITTERING_AFVIGER")])
def test_godkend_afvises(v, koer, skade, kode):
    navn = v.gammel(dage(1), steder="l" if skade == "uden_server" else "ls", rimelig=False)
    v.server.mkdir(parents=True, exist_ok=True)
    if skade == "ugyldig":
        (v.server / (navn + ".json")).write_text("{}")
    if skade == "stoerrelse":
        (v.server / navn).write_bytes(b"kort")
    if skade == "afviger":
        ret_kvit(v, v.server, navn, sha256="0" * 64)
    foer = filer_i(v.tmp / "server"), filer_i(v.kopier)
    stoppet(koer("godkend", navn), kode)
    assert (filer_i(v.tmp / "server"), filer_i(v.kopier)) == foer


def test_godkend_tager_laasen(v, koer):
    navn = v.gammel(dage(1), rimelig=False)
    with cli.miljoe.laas(v.m()):
        stoppet(koer("godkend", navn), "LAAST")
    assert not kvit(v.server, navn)["godkendt"]


@pytest.mark.parametrize("felter", FORFALSKET)
def test_godkend_kraever_gyldigt_segl(v, koer, felter):
    navn = v.gammel(dage(1), rimelig=False)
    forfalsk(v.server, navn, **felter)
    foer = filer_i(v.tmp / "server"), filer_i(v.kopier)
    stoppet(koer("godkend", navn), "KVITTERING")
    forfalsk(v.kopier, navn, **felter)
    stoppet(koer("godkend", navn), "KVITTERING")  # heller ikke »ukendt kopi«, når begge er ugyldige
    assert filer_i(v.tmp / "server") == foer[0] and (v.kopier / navn).read_bytes() == foer[1][navn]


def test_godkend_giver_et_gyldigt_segl_begge_steder(v, koer):
    navn = v.gammel(dage(1), rimelig=False)
    foer = kvit(v.kopier, navn)["segl"]
    assert koer("godkend", navn)[0] == 0
    for liste in (kopi.lokale(v.m()), kopi.fjerne(v.m())):
        assert [(k["navn"], k["godkendt"]) for k in liste] == [(navn, True)] and liste[0]["segl"] != foer


@pytest.mark.parametrize("sted", ["kopier", "server"])
def test_status_bruger_ikke_en_forfalsket_kvittering(v, koer, sted):
    v.gammel(dage(3))
    navn = v.gammel(dage(1), steder=sted[0].replace("k", "l"), rimelig=False)
    forfalsk(getattr(v, sted), navn, godkendt=True)
    rc, ud, _ = koer("status")
    assert rc == 0 and ud == ["BEMÆRK KVITTERING_UGYLDIG: 1", f"OK nyeste: {navn_for(dage(3))} (3 dage gammel)",
                              "ANTAL lokalt 1", "ANTAL server 1"]


# --- udpak -------------------------------------------------------------------------------------------------------------
@pytest.fixture
def ud_mappe(v):
    return v.tmp / "ud pakket"


def test_udpak(v, koer, ud_mappe, monkeypatch):
    v.koer()
    raekke = []
    for modul, navn in ((programmer, "start"), (kopi, "sha_fil")):
        rigtig = getattr(modul, navn)
        monkeypatch.setattr(modul, navn, lambda *a, _r=rigtig, **k: raekke.append(a[1] if len(a) > 1 else "sha")
                            or _r(*a, **k))
    rc, ud, err = koer("udpak", NAVN, str(ud_mappe))
    assert rc == 0 and err == []
    assert ud == [f"OK udpak: {NAVN} er pakket ud i {ud_mappe}",
                  f"BEMÆRK UKRYPTERET: slet mappen bagefter med: rm -rf '{ud_mappe}'"]
    filer = filer_i(ud_mappe)
    indhold = json.loads(filer.pop("indhold.json"))
    assert filer.pop("db.dump") == json.loads((v.tmp / "tilstand.json").read_text())["dump"].encode()
    assert {f["sti"]: filer[f"filer/{f['boette']}/{nr}"] for nr, f in indhold["filer"].items()} == FILER
    assert len(filer) == 3
    for p in [ud_mappe, *ud_mappe.rglob("*")]:
        assert stat.S_IMODE(p.stat().st_mode) == (0o700 if p.is_dir() else 0o600)
    assert [x for x in raekke if x != "sftp"] == ["tmutil", "tmutil", "sha", "age"]
    assert ["addexclusion", str(ud_mappe)] in [k["arg"] for k in v.kald("tmutil")]


def test_kun_udpak_virker_uden_supabase_indstillingerne(v, koer, ud_mappe):
    """Er Mac'en tabt, skal kopien kunne låses op med nøglen og SFTP-indstillingerne alene."""
    v.koer()
    for navn in ("SUPABASE_URL", "SUPABASE_SERVICE_ROLE"):
        del v.environ[navn]
    for arg in (["kopi"], ["kraev-frisk"], ["status"], ["godkend", NAVN]):
        stoppet(koer(*arg), "IKKE_LOKAL")
    rc, _, err = koer("udpak", NAVN, str(ud_mappe))
    assert rc == 0 and err == [] and (ud_mappe / "db.dump").exists()


def test_udpak_henter_fra_serveren(v, koer, ud_mappe):
    v.koer()
    (v.kopier / NAVN).unlink()
    (v.kopier / (NAVN + ".json")).unlink()
    ud_mappe.mkdir()
    rc, ud, _ = koer("udpak", NAVN, str(ud_mappe))
    assert rc == 0 and ud[0] == "BEMÆRK KUN_SERVERENS_KVITTERING: 1" and sorted(p.name for p in ud_mappe.iterdir()) == ["db.dump", "filer", "indhold.json"]
    assert stat.S_IMODE(ud_mappe.stat().st_mode) == 0o700 and not (v.kopier / NAVN).exists()


@pytest.mark.parametrize("indhold", [b"aendret", None])
def test_udpak_kontrollerer_sha_foer_oplaasning(v, koer, ud_mappe, indhold):
    v.koer()
    pakke = (v.kopier / NAVN).read_bytes()
    (v.kopier / NAVN).write_bytes(indhold or pakke[:-1] + bytes([pakke[-1] ^ 1]))
    antal = len(v.kald("age"))
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "KOPI_AENDRET")
    assert len(v.kald("age")) == antal and not ud_mappe.exists()


@pytest.mark.parametrize("git_er_fil", [False, True])
@pytest.mark.parametrize("under", ["ud", "a/b/ud", ""])
def test_udpak_i_git_repo_afvises(v, koer, git_er_fil, under):
    repo = v.tmp / "repo"
    repo.mkdir()
    (repo / ".git").write_text("gitdir: x") if git_er_fil else (repo / ".git").mkdir()
    stoppet(koer("udpak", NAVN, str(repo / under)), "MAPPE_I_REPO")
    assert [p.name for p in repo.iterdir()] == [".git"] and v.kald() == []


def test_udpak_genvej_ind_i_repo_afvises(v, koer):
    (v.tmp / "repo" / ".git").mkdir(parents=True)
    (v.tmp / "genvej").symlink_to(v.tmp / "repo")
    stoppet(koer("udpak", NAVN, str(v.tmp / "genvej" / "ud")), "MAPPE_I_REPO")


def test_udpak_i_vaerktoejets_rod_afvises(v, koer):
    stoppet(koer("udpak", NAVN, str(v.rod / "ud")), "MAPPE_I_ROD")
    assert not (v.rod / "ud").exists()


def test_udpak_i_ikke_tom_mappe_afvises(v, koer, ud_mappe):
    ud_mappe.mkdir()
    (ud_mappe / "min fil").write_text("x")
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "MAPPE_IKKE_TOM")
    stoppet(koer("udpak", NAVN, str(ud_mappe / "min fil")), "MAPPE_IKKE_TOM")
    assert filer_i(ud_mappe) == {"min fil": b"x"}


def test_udpak_uden_time_machine_undtagelse(v, koer, ud_mappe):
    v.koer()
    v.t["tm_med"] = True
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "TIME_MACHINE")
    assert not ud_mappe.exists()


def test_udpak_ukendt_navn(v, koer, ud_mappe):
    v.server.mkdir(parents=True)
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "UKENDT_KOPI")
    stoppet(koer("udpak", "andet", str(ud_mappe)), "UKENDT_KOPI")
    assert not ud_mappe.exists()


def pakke(*poster, liste=True, **felter):
    """En krypteret pakke med de givne (navn, indhold) eller TarInfo; indholdslisten passer til db.dump og dage(1)."""
    ud = io.BytesIO()
    indhold = json.dumps({"navn": navn_for(dage(1)), "tid": dage(1).isoformat(),
                          "db": {"sha256": sha(b"d"), "bytes": 1}, "filer": {}, **felter}).encode()
    with tarfile.open(fileobj=ud, mode="w") as tar:
        for post in [*poster, *([("indhold.json", indhold)] if liste else [])]:
            if isinstance(post, tarfile.TarInfo):
                tar.addfile(post)
            else:
                info = tarfile.TarInfo(post[0])
                info.size = len(post[1])
                tar.addfile(info, io.BytesIO(post[1]))
    return attrap.krypter(MODTAGER, ud.getvalue())


def genvej(navn, maal):
    post = tarfile.TarInfo(navn)
    post.type, post.linkname = tarfile.SYMTYPE, maal
    return post


DB = ("db.dump", b"d")


@pytest.mark.parametrize("indhold", [
    pakke(DB, ("../ude", b"x")), pakke(DB, ("/tmp/ude", b"x")), pakke(DB, ("filer/../ude", b"x")),
    pakke(DB, ("filer/m/../../../ude", b"x")), pakke(DB, ("filer/m/navn", b"x")), pakke(DB, ("andet", b"x")),
    pakke(DB, genvej("filer/m/1", "/etc/hosts")), pakke(DB, DB), pakke(("db.dump", b"e")),
    pakke(DB, ("filer/m/1", b"x")), pakke(), pakke(DB, liste=False), pakke(DB, ("indhold.json", b"ikke json"),
                                                                          liste=False),
    b"ikke en pakke"],
    ids=["op", "absolut", "op-i-filer", "op-dybt", "ikke-nummer", "fremmed", "genvej", "dobbelt", "forkert-sum",
         "ekstra-fil", "mangler", "uden-liste", "daarlig-liste", "vroevl"])
def test_udpak_usikker_sti_i_pakken(v, koer, ud_mappe, indhold):
    navn = v.gammel(dage(1), indhold=indhold)
    stoppet(koer("udpak", navn, str(ud_mappe)), "PAKKE")
    assert not ud_mappe.exists() and not (v.tmp / "ude").exists()


def test_udpak_fejl_efterlader_en_tom_mappe(v, koer, ud_mappe):
    navn = v.gammel(dage(1), steder="s", indhold=pakke(DB, ("filer/m/1", b"x")))
    ud_mappe.mkdir()
    stoppet(koer("udpak", navn, str(ud_mappe)), "PAKKE")
    assert list(ud_mappe.iterdir()) == []


def test_udpak_afbrudt_rydder_op(v, koer, ud_mappe, monkeypatch):
    v.koer()

    def ventede_filer(indhold):
        assert (ud_mappe / "db.dump").exists()
        raise programmer.Afbrudt
    monkeypatch.setattr(kopi, "ventede_filer", ventede_filer)
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "AFBRUDT")
    assert not ud_mappe.exists()


@pytest.mark.parametrize("fandtes", [False, True])
def test_udpak_mappen_faar_indhold_efter_foerste_kontrol(v, koer, ud_mappe, monkeypatch, fandtes):
    v.koer()
    if fandtes:
        ud_mappe.mkdir()
    rigtig = cli._udpak_kvittering

    def kvittering(*a):
        ud_mappe.mkdir(exist_ok=True)
        (ud_mappe / "db.dump").write_bytes(b"en andens")
        return rigtig(*a)
    monkeypatch.setattr(cli, "_udpak_kvittering", kvittering)
    antal = len(v.kald("age"))
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "MAPPE_IKKE_TOM")
    assert filer_i(ud_mappe) == {"db.dump": b"en andens"} and len(v.kald("age")) == antal


@pytest.mark.parametrize("fandtes", [False, True])
def test_udpak_sletter_kun_det_den_selv_har_oprettet(v, koer, ud_mappe, monkeypatch, fandtes):
    v.koer()
    if fandtes:
        ud_mappe.mkdir()

    def ventede_filer(indhold):
        (ud_mappe / "en andens").write_bytes(b"x")
        (ud_mappe / "filer" / "media" / "ogsaa en andens").write_bytes(b"y")
        raise ValueError
    monkeypatch.setattr(kopi, "ventede_filer", ventede_filer)
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "PAKKE")
    assert filer_i(ud_mappe) == {"en andens": b"x", "filer/media/ogsaa en andens": b"y"}


def test_udpak_signal_lige_foer_oprydningen(v, koer, ud_mappe, monkeypatch):
    navn = v.gammel(dage(1), indhold=pakke(DB, ("filer/m/1", b"x")))
    rigtig, sendt = programmer.afslut, []

    def afslut():
        if not sendt:
            sendt.append(1)
            assert (ud_mappe / "db.dump").exists()
            os.kill(os.getpid(), signal.SIGTERM)
        rigtig()
    monkeypatch.setattr(programmer, "afslut", afslut)
    stoppet(koer("udpak", navn, str(ud_mappe)), "AFBRUDT")
    assert sendt and not ud_mappe.exists()


def test_udpak_der_ikke_kan_rydde_siger_det(v, koer, ud_mappe, monkeypatch):
    def fjern(mappe, skrevet, oprettet):
        raise OSError
    monkeypatch.setattr(cli, "_fjern_udpakket", fjern)
    navn = v.gammel(dage(1), indhold=b"ikke en pakke")
    assert str(ud_mappe) in stoppet(koer("udpak", navn, str(ud_mappe)), "RESTER")


@pytest.mark.parametrize("hvad", ["flyttet", "vaek", "erstattet"])
def test_udpak_mappen_forsvinder_efter_at_der_er_skrevet(v, koer, ud_mappe, monkeypatch, hvad):
    v.koer()
    flyttet = v.tmp / "flyttet"

    def ventede_filer(indhold):
        assert (ud_mappe / "db.dump").exists()
        if hvad == "vaek":
            shutil.rmtree(ud_mappe)
        else:
            ud_mappe.rename(flyttet)
        if hvad == "erstattet":
            ud_mappe.mkdir()
            (ud_mappe / "db.dump").write_bytes(b"en andens")
        raise ValueError
    monkeypatch.setattr(kopi, "ventede_filer", ventede_filer)
    assert str(ud_mappe) in stoppet(koer("udpak", NAVN, str(ud_mappe)), "RESTER")
    if hvad == "erstattet":
        assert filer_i(ud_mappe) == {"db.dump": b"en andens"}
    if hvad != "vaek":
        assert (flyttet / "db.dump").exists()


@pytest.mark.parametrize("sig", [signal.SIGTERM, signal.SIGINT, signal.SIGHUP])
def test_udpak_signal_efter_udpakningen_naevner_mappen(v, koer, ud_mappe, monkeypatch, sig):
    """Alt er pakket ud, men de sidste linjer er ikke skrevet: brugeren skal vide, at der ligger klartekst."""
    v.koer()
    rigtig = cli.shlex.quote

    def quote(tekst):
        os.kill(os.getpid(), sig)
        return rigtig(tekst)
    monkeypatch.setattr(cli.shlex, "quote", quote)
    assert str(ud_mappe) in stoppet(koer("udpak", NAVN, str(ud_mappe)), "RESTER")
    assert (ud_mappe / "db.dump").exists()


def test_udpak_slutlinjerne_kan_ikke_skrives(v, koer, ud_mappe, monkeypatch):
    v.koer()

    def quote(tekst):
        raise BrokenPipeError(errno.EPIPE, "lukket")
    monkeypatch.setattr(cli.shlex, "quote", quote)
    assert str(ud_mappe) in stoppet(koer("udpak", NAVN, str(ud_mappe)), "RESTER")
    assert (ud_mappe / "db.dump").exists()


def test_udpak_til_et_lukket_roer(v, ud_mappe):
    """Et rigtigt lukket rør: fejlen kommer først, når udskriften sendes af sted."""
    v.koer()
    v.skriv()
    barn = ("import json, runpy, sys; sys.path.insert(0, sys.argv[1]); import programmer; "
            "programmer.PROGRAMMER.update(json.loads(sys.argv[2])); sys.argv = ['cli.py', *sys.argv[3:]]; "
            "runpy.run_path(sys.path[0] + '/cli.py', run_name='__main__')")
    laes, skriv = os.pipe()
    os.close(laes)
    try:
        r = subprocess.run([sys.executable, "-c", barn, str(MAPPE), json.dumps(kopi.PROGRAMMER),
                            "udpak", NAVN, str(ud_mappe)], env=v.environ, stdout=skriv, stderr=subprocess.PIPE, timeout=60)
    finally:
        os.close(skriv)
    linjer = r.stderr.decode("utf-8").splitlines()
    assert r.returncode == 1 and len(linjer) == 1 and linjer[0].startswith("STOP RESTER: "), r
    assert str(ud_mappe) in linjer[0] and (ud_mappe / "db.dump").exists()


def test_udpak_boetter_der_kun_adskiller_sig_ved_store_og_smaa(v, koer, ud_mappe):
    """På en almindelig Mac-disk er filer/Media og filer/media samme mappe."""
    liste = {nr: {"boette": b, "sha256": sha(x), "bytes": 1} for nr, b, x in (("1", "Media", b"x"), ("2", "media", b"y"))}
    navn = v.gammel(dage(1), indhold=pakke(DB, ("filer/Media/1", b"x"), ("filer/media/2", b"y"), filer=liste))
    rc, _, err = koer("udpak", navn, str(ud_mappe))
    assert rc == 0 and err == []
    assert (ud_mappe / "filer" / "Media" / "1").read_bytes() == b"x"
    assert (ud_mappe / "filer" / "media" / "2").read_bytes() == b"y"


def test_udpak_genbruger_ikke_en_andens_mappe(v, koer, ud_mappe, monkeypatch):
    navn = v.gammel(dage(1), indhold=pakke(DB, ("filer/media/1", b"x"),
                                           filer={"1": {"boette": "media", "sha256": sha(b"x"), "bytes": 1}}))
    rigtig = cli._opret

    def opret(sti, skrevet, lav):
        if sti.name == "media":
            (v.tmp / "en andens").mkdir()
            sti.symlink_to(v.tmp / "en andens")
        return rigtig(sti, skrevet, lav)
    monkeypatch.setattr(cli, "_opret", opret)
    stoppet(koer("udpak", navn, str(ud_mappe)), "PAKKE")
    assert list((v.tmp / "en andens").iterdir()) == []


def test_udpak_uden_lokal_kvittering_bruger_serverens(v, koer, ud_mappe):
    v.koer()
    (v.kopier / (NAVN + ".json")).unlink()
    rc, ud, _ = koer("udpak", NAVN, str(ud_mappe))
    assert rc == 0 and ud[0] == "BEMÆRK KUN_SERVERENS_KVITTERING: 1"


def test_udpak_hentet_fil_skal_passe_med_den_lokale_kvittering(v, koer, ud_mappe):
    """Serveren har byttet både pakke og kvittering ud: den lokale kvittering afslører det."""
    v.koer()
    (v.kopier / NAVN).unlink()
    falsk = pakke(DB, navn=NAVN)
    (v.server / NAVN).write_bytes(falsk)
    (v.server / (NAVN + ".json")).write_text(json.dumps(
        {**kvit(v.server, NAVN), "sha256": sha(falsk), "bytes": len(falsk)}))
    antal = len(v.kald("age"))
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "KOPI_AENDRET")
    assert len(v.kald("age")) == antal and not ud_mappe.exists()
    (v.server / (NAVN + ".json")).unlink()  # uden serverens kvittering er det stadig den lokale, der gælder
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "KOPI_AENDRET")
    assert len(v.kald("age")) == antal and not ud_mappe.exists()


def test_udpak_paa_en_ny_mac_afsloerer_en_ombyttet_pakke(v, koer, ud_mappe):
    """Serveren har byttet begge filer ud med en pakke til den offentlige nøgle. Kun seglet kan vise det."""
    v.koer()
    for fil in v.kopier.iterdir():
        fil.unlink()
    falsk = pakke(DB, navn=NAVN, tid=NU.isoformat())
    (v.server / NAVN).write_bytes(falsk)
    (v.server / (NAVN + ".json")).write_text(json.dumps(
        {**kvit(v.server, NAVN), "sha256": sha(falsk), "bytes": len(falsk)}))
    foer = len(v.kald())
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "KVITTERING_FALSK")
    assert {k["navn"] for k in v.kald()[foer:]} == {"sftp"} and not ud_mappe.exists()


@pytest.mark.parametrize("felter", FORFALSKET)
@pytest.mark.parametrize("steder", ["ls", "s"])
def test_udpak_kraever_segl(v, koer, ud_mappe, felter, steder):
    navn = v.gammel(dage(1), steder=steder, indhold=pakke(DB), rimelig=False)
    for mappe in (v.kopier, v.server):
        if mappe.exists():
            forfalsk(mappe, navn, **felter)
    stoppet(koer("udpak", navn, str(ud_mappe)), "KVITTERING_FALSK")
    assert v.kald("age") == v.kald("tmutil") == [] and not ud_mappe.exists()


@pytest.mark.parametrize("felt", [{"sha256": "0" * 64}, {"bytes": 1}])
@pytest.mark.parametrize("lokal_kopi", [True, False])
def test_udpak_uenige_kvitteringer(v, koer, ud_mappe, felt, lokal_kopi):
    v.koer()
    if not lokal_kopi:
        (v.kopier / NAVN).unlink()
    ret_kvit(v, v.server, NAVN, **felt)
    antal = len(v.kald("age"))
    stoppet(koer("udpak", NAVN, str(ud_mappe)), "KVITTERING_UENIG")
    assert len(v.kald("age")) == antal and not ud_mappe.exists()


def test_udpak_maa_gerne_afvige_i_godkendelsen(v, koer, ud_mappe):
    v.koer()
    ret_kvit(v, v.server, NAVN, rimelig=False, godkendt=True)
    rc, ud, _ = koer("udpak", NAVN, str(ud_mappe))
    assert rc == 0 and not any(x.startswith("BEMÆRK KUN_") for x in ud)


def test_udpak_uden_server_bruger_den_lokale_kopi(v, koer, ud_mappe):
    v.koer()
    v.t["sftp_nede"] = True
    rc, ud, _ = koer("udpak", NAVN, str(ud_mappe))
    assert rc == 0 and ud[0] == "BEMÆRK SERVER: SFTP" and (ud_mappe / "db.dump").exists()


@pytest.mark.parametrize("felter", [{"navn": NAVN}, {"navn": None}, {"tid": dage(2).isoformat()},
                                    {"tid": "ikke en tid"}, {"tid": None}],
                         ids=["andet-navn", "uden-navn", "anden-tid", "vroevl", "uden-tid"])
def test_udpak_pakken_skal_vaere_den_kopi_der_blev_bedt_om(v, koer, ud_mappe, felter):
    navn = v.gammel(dage(1), indhold=pakke(DB, **felter))
    stoppet(koer("udpak", navn, str(ud_mappe)), "PAKKE")
    assert not ud_mappe.exists()


# --- kraev-frisk -------------------------------------------------------------------------------------------------------
def test_kraev_frisk(v, koer):
    v.koer()
    fil = v.kopier / NAVN
    foer = len(v.kald("psql"))
    assert koer("kraev-frisk", nu=NU + timedelta(hours=12)) == (
        0, [f"OK kopi_frisk: {fil}", f"OK kopi_sha256: {sha(fil.read_bytes())}"], [])
    _, k = v.kald("psql")[foer:]  # den første er kontrollen af uret
    sql = k["arg"][k["arg"].index("-c") + 1]
    assert {"-X", "-w", "-q"} <= set(k["arg"]) and sql.startswith("BEGIN TRANSACTION READ ONLY;")
    assert k["env"]["PGPASSWORD"] == "opdigtet-kode"
    stoppet(koer("kraev-frisk", nu=NU + timedelta(hours=13)), "KOPI_GAMMEL")


@pytest.mark.parametrize("t, kode", [({"antal_nu": "3|4"}, "KOPI_NYE_DATA"), ({"antal_nu": "2|5"}, "KOPI_NYE_DATA"),
                                     ({"antal_nu": "2"}, "DATABASE"), ({"antal_nu": "2|4\n2|4"}, "DATABASE"),
                                     ({"psql_fejl": True}, "DATABASE"), ({"sftp_nede": True}, "SFTP")])
def test_kraev_frisk_prod_og_server(v, koer, t, kode):
    v.koer()
    v.t = t
    svar = koer("kraev-frisk")
    stoppet(svar, kode)
    assert svar[1] == []


def test_kraev_frisk_med_forkert_ur(v, koer):
    v.koer()
    v.t["ur"] = int(NU.timestamp()) + 13 * 3600  # Mac'ens ur er stillet tilbage, så kopien ser frisk ud
    svar = koer("kraev-frisk")
    stoppet(svar, "UR")
    assert svar[1] == []


def test_kraev_frisk_naar_uret_rettes_undervejs(v, koer, monkeypatch):
    v.koer(NU + timedelta(days=366))
    v.t["ur"] = int(NU.timestamp())
    monkeypatch.setattr(time, "time", UretRettes())
    stoppet(koer("kraev-frisk", nu=NU + timedelta(days=366)), "UR")


def test_forloebet_maales_fra_nu_blev_aflaest(v, koer):
    """main får begge aflæsninger; er der gået 10 minutter siden `nu`, regnes de med."""
    v.koer()
    v.t["ur"] = int(NU.timestamp()) + 600
    v.skriv()
    begyndt = time.clock_gettime(time.CLOCK_MONOTONIC) - 600
    assert cli.main(["kraev-frisk"], v.environ, NU, begyndt) == 0 and cli.main(["kraev-frisk"], v.environ, NU) == 1
    v.t["ur"] = int(NU.timestamp()) + 86400 + 600
    v.skriv()
    assert cli.main(["kopi"], v.environ, NU + timedelta(days=1), begyndt) == 0


def test_kraev_frisk_siger_hvorfor_serveren_ikke_svarer(v, koer):
    v.koer()
    v.t = {"sftp_nede": True, "stderr": {"sftp": "Host key verification failed."}}
    assert "fingeraftryk" in stoppet(koer("kraev-frisk"), "SFTP")


@pytest.mark.parametrize("steder", ["l", "s"])
def test_kraev_frisk_kun_et_sted(v, koer, steder):
    v.gammel(dage(1))
    v.gammel(NU - timedelta(hours=1), steder=steder)  # den nyeste tæller, ikke den gamle gode
    v.server.mkdir(parents=True, exist_ok=True)
    stoppet(koer("kraev-frisk"), "KUN_ET_STED")


def test_kraev_frisk_uden_god_kopi(v, koer):
    v.server.mkdir(parents=True)
    stoppet(koer("kraev-frisk"), "INGEN_KOPI")
    v.gammel(NU - timedelta(hours=2))
    navn = v.gammel(NU - timedelta(hours=1), rimelig=False)
    assert navn in stoppet(koer("kraev-frisk"), "INGEN_KOPI")


@pytest.mark.parametrize("skade", ["indhold", "kvittering", "stoerrelse"])
def test_kraev_frisk_aendret_kopi(v, koer, skade):
    v.koer()
    if skade == "indhold":
        (v.kopier / NAVN).write_bytes(b"\0" * (v.kopier / NAVN).stat().st_size)
    if skade == "kvittering":
        ret_kvit(v, v.server, NAVN, sha256="0" * 64)
    if skade == "stoerrelse":
        for mappe in (v.kopier, v.server):
            (mappe / NAVN).write_bytes(b"kort")
    stoppet(koer("kraev-frisk"), "KOPI_AENDRET")


@pytest.mark.parametrize("sted", ["kopier", "server"])
@pytest.mark.parametrize("felter", [{"segl": None}, {"segl": "0" * 64}, {"rimelig": False}, {"antal": {}}])
def test_kraev_frisk_kraever_segl(v, koer, sted, felter):
    v.koer()
    forfalsk(getattr(v, sted), NAVN, **felter)
    stoppet(koer("kraev-frisk"), "KUN_ET_STED")
    forfalsk(getattr(v, "server" if sted == "kopier" else "kopier"), NAVN, **felter)
    stoppet(koer("kraev-frisk"), "INGEN_KOPI")


def test_umask_gendannes(v, koer):
    v.server.mkdir(parents=True)
    maske = os.umask(0o022)
    try:
        koer("status")
        assert os.umask(0o022) == 0o022
    finally:
        os.umask(maske)

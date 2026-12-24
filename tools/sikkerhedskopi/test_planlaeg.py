"""Tests for planlaeg.py. launchctl og osascript er altid erstatninger (attrap.py); git er rigtig, men i et eget, lokalt repo."""
import json
import os
import plistlib
import pwd
import re
import signal
import stat
import subprocess
import sys
import threading
import time
from contextlib import suppress
from datetime import timedelta
from pathlib import Path

import pytest

import attrap
import kopi
import miljoe
import planlaeg
import programmer
from miljoe import Fejl
from test_cli import dage, filer_i, koer, stoppet  # noqa: F401  (koer er en fixture)
from test_kopi import ANTAL, NAVN, NU, navn_for, v  # noqa: F401  (v er en fixture)

KOPI, TJEK = f"{planlaeg.ETIKET}.kopi", f"{planlaeg.ETIKET}.tjek"


@pytest.fixture(autouse=True)
def _hurtig(monkeypatch):
    monkeypatch.setattr(planlaeg, "VENT", 0.01)
    monkeypatch.setattr(planlaeg, "LAAS_TID", 0)


def tjek(v, kopien=None, nu=NU):
    """Det, tjekket gjorde, i rækkefølge. `kopien` er den Fejl, en ny kopi giver; uden den lykkes kopien."""
    gjort = []

    def koer_kopi():
        with miljoe.laas(v.m()):  # som den rigtige: låsen skal være fri
            gjort.append("kopi")
        if kopien:
            raise kopien
    v.ur = nu
    v.skriv()
    planlaeg.tjek(v.m(), nu, koer_kopi, lambda t: gjort.append(f"besked {t}"), lambda t: gjort.append(f"dialog {t}"))
    return gjort


def former(gjort):
    return [x.split(" ")[0] for x in gjort]


# --- plister -----------------------------------------------------------------------------------------------------------
def test_plister():
    p = planlaeg.plister(Path("/h/.private/sikkerhedskopi"), "/h")
    assert set(p) == {KOPI, TJEK} and all(k == x["Label"] for k, x in p.items())
    assert p[KOPI]["StartCalendarInterval"] == {"Weekday": 3, "Hour": 22, "Minute": 0} and "RunAtLoad" not in p[KOPI]
    assert p[TJEK]["StartCalendarInterval"] == [{"Hour": t, "Minute": 0} for t in (9, 13, 17, 21)] and p[TJEK]["RunAtLoad"]
    for x, kommando in ((p[KOPI], "ugentlig"), (p[TJEK], "tjek")):
        *start, script, sidste, fejlede = x["ProgramArguments"]
        assert fejlede == f"/h/.private/sikkerhedskopi/log/{planlaeg.DIALOG_FEJLEDE}"
        assert start == ["/usr/bin/env", "-u", "SSH_AUTH_SOCK", "/bin/sh", "-c", planlaeg.VAGT, "sikkerhedskopi"] and sidste == kommando
        assert script == "/h/.private/sikkerhedskopi/app/sikkerhedskopi.zsh"
        assert x["EnvironmentVariables"] == {"HOME": "/h", "PATH": planlaeg.STI}  # ingen hemmeligheder
        assert x["StandardOutPath"] == x["StandardErrorPath"] == f"/h/.private/sikkerhedskopi/log/{x['Label'].rsplit('.')[-1]}.log"
        assert x["Umask"] == 0o077 and plistlib.loads(plistlib.dumps(x)) == x


# --- tjek --------------------------------------------------------------------------------------------------------------
def test_tjek_frisk(v):
    v.gammel(dage(3))
    assert tjek(v) == []


def test_tjek_praecis_7_dage(v):
    v.gammel(dage(7))
    assert tjek(v) == []


def test_tjek_over_7_dage(v):
    v.gammel(NU - timedelta(days=7, seconds=1))
    assert tjek(v) == ["kopi"]


def test_tjek_over_7_dage_og_kopien_fejler(v):
    v.gammel(NU - timedelta(days=7, seconds=1))
    gjort = tjek(v, Fejl("DATABASE", "psql sluttede med kode 2"))
    assert former(gjort) == ["kopi", "besked"] and "DATABASE" in gjort[1]


def test_tjek_over_8_dage_og_kopien_fejler(v):
    v.gammel(dage(9))
    gjort = tjek(v, Fejl("SFTP", "x"))
    assert former(gjort) == ["kopi", "besked", "dialog"] and "9 dage" in gjort[2] and "SFTP" in gjort[2]


def test_tjek_uden_nogen_kopi(v):
    assert tjek(v) == ["kopi"]
    assert former(tjek(v, Fejl("SFTP", "x"))) == ["kopi", "besked", "dialog"]


def test_tjek_laast(v):
    """Kopien kan også møde låsen, selv om den var fri lige før."""
    v.gammel(NU - timedelta(days=7, hours=1))
    assert tjek(v, Fejl("LAAST", "x")) == ["kopi"]
    with miljoe.laas(v.m()):
        assert tjek(v) == []


def test_en_koersel_der_haenger_goer_ikke_tjekket_stumt(v):
    v.gammel(dage(9))
    with miljoe.laas(v.m()):
        gjort = tjek(v)
    assert former(gjort) == ["dialog"] and "9 dage" in gjort[0] and "i gang netop nu" in gjort[0] and "lykkedes ikke" not in gjort[0]
    gjort = tjek(v, Fejl("LAAST", "x"))
    assert former(gjort) == ["kopi", "dialog"] and "i gang netop nu" in gjort[1]


def test_tjek_venter_lidt_paa_laasen(v, monkeypatch):
    """installer holder den lidt endnu, når den starter tjekket; det må ikke give en dialog."""
    monkeypatch.setattr(planlaeg, "LAAS_TID", 10)
    laast, slip = threading.Event(), threading.Event()

    def hold():
        with miljoe.laas(v.m()):
            laast.set()
            slip.wait(10)
    traad = threading.Thread(target=hold)
    traad.start()
    laast.wait(10)
    threading.Timer(0.5, slip.set).start()
    assert tjek(v) == ["kopi"]
    traad.join()


def test_laasen_er_fri_under_dialogen(v):
    v.gammel(dage(9))
    v.skriv()
    fri = []

    def dialog(tekst):
        with miljoe.laas(v.m()):
            fri.append(1)

    def koer_kopi():
        raise Fejl("SFTP", "x")
    planlaeg.tjek(v.m(), NU, koer_kopi, lambda t: None, dialog)
    assert fri == [1]


def test_afbrudt_kopi_giver_ingen_besked(v):
    v.gammel(dage(9))
    with pytest.raises(Fejl) as fanget:
        tjek(v, Fejl("AFBRUDT", "x"))
    assert fanget.value.kode == "AFBRUDT"


@pytest.mark.parametrize("optaget", [False, True])
def test_tjek_rydder_rester(v, optaget):
    v.gammel(dage(3))
    rest = v.rod / "arbejde" / "gammel-1"
    rest.mkdir(parents=True)
    (rest / "db.dump").write_text("klartekst")
    halv, ny = (v.server / f".{navn_for(dage(n))}.del" for n in (3, 1))
    for fil in (halv, ny):
        fil.write_bytes(b"x")
    if optaget:  # den anden kørsel ejer måske mappen
        with miljoe.laas(v.m()):
            assert tjek(v) == []
        assert rest.exists() and halv.exists()
    else:
        assert tjek(v) == [] and not rest.exists() and not halv.exists() and ny.exists()


def test_rester_der_ikke_kan_slettes(v, monkeypatch):
    def ryd(m):
        raise Fejl("RESTER", "ukrypterede filer")
    v.gammel(dage(3))
    monkeypatch.setattr(kopi, "ryd_arbejde", ryd)
    gjort = tjek(v)
    assert former(gjort) == ["besked"] and "RESTER" in gjort[0]


@pytest.mark.parametrize("steder", ["l", "s"])
def test_tjek_kopi_kun_et_sted(v, steder):
    v.gammel(dage(9))
    v.gammel(dage(2), steder=steder)
    assert former(tjek(v, Fejl("SFTP", "x"))) == ["kopi", "besked", "dialog"]


def test_tjek_server_svarer_ikke(v):
    v.gammel(dage(6))
    assert tjek(v) == []  # svaret gemmes
    v.t["sftp_nede"] = True
    assert tjek(v) == []
    assert former(tjek(v, Fejl("SFTP", "x"), NU + timedelta(days=1, hours=1))) == ["kopi", "besked"]
    gjort = tjek(v, Fejl("SFTP", "x"), NU + timedelta(days=9))
    assert former(gjort) == ["kopi", "besked", "besked", "dialog"] and "siden 23.12.2026" in gjort[2]


def test_lige_vaagnet_efter_ferien(v):
    """Nettet er ikke oppe endnu, men kopien venter på det og lykkes: så er der intet at sige."""
    v.gammel(dage(1))
    assert tjek(v) == []
    v.t["sftp_nede"] = True
    assert tjek(v, None, NU + timedelta(days=9)) == ["kopi"]


@pytest.mark.parametrize("ord_", ["ls", "get"])
def test_en_server_der_haenger_goer_ikke_tjekket_stumt(v, monkeypatch, ord_):
    v.gammel(dage(9))
    assert tjek(v) == ["kopi"]  # svaret gemmes
    monkeypatch.setattr(planlaeg, "SERVER_TID", 1)
    v.t["sftp_haenger"] = ord_
    begyndt = time.monotonic()
    gjort = tjek(v, Fejl("SFTP", "x"))
    assert former(gjort) == ["kopi", "besked", "dialog"] and "9 dage" in gjort[2]
    with miljoe.laas(v.m()):
        assert former(tjek(v)) == ["dialog"]
    assert time.monotonic() - begyndt < 30 and not programmer._koerende


def test_tjekkets_serverkald_har_en_faelles_graense(v, monkeypatch):
    v.gammel(dage(9))
    monkeypatch.setattr(planlaeg, "SERVER_TID", 100)
    graenser, rigtig = [], planlaeg._spoerg_server
    monkeypatch.setattr(planlaeg, "_spoerg_server", lambda m, nu, ryd, tid: time.sleep(1.2) or graenser.append(tid) or rigtig(m, nu, ryd, tid))
    assert tjek(v) == ["kopi"]
    assert graenser[0] == 100 and 90 < graenser[1] < 99


@pytest.mark.parametrize("optaget", [False, True])
def test_sidste_svar_skrives_kun_med_laasen(v, monkeypatch, optaget):
    v.gammel(dage(3))
    rigtig, skrevet = kopi.gem_svar, []

    def gem_svar(*a):
        with pytest.raises(Fejl), miljoe.laas(v.m()):
            pass
        skrevet.append(a[2])
        rigtig(*a)
    monkeypatch.setattr(kopi, "gem_svar", gem_svar)
    if optaget:
        with miljoe.laas(v.m()):
            tjek(v)
    else:
        tjek(v)
    assert skrevet == ([] if optaget else [navn_for(dage(3))])


def test_sidste_svar_gaelder_kun_naar_kopien_stadig_er_her(v):
    navn = v.gammel(dage(2))
    assert tjek(v) == []
    v.t["sftp_nede"] = True
    (v.kopier / navn).unlink()
    assert tjek(v) == ["kopi"]


@pytest.mark.parametrize("svar", ["", "[]", '{"tid": "x", "nyeste": null}', '{"tid": "2027-12-23T20:00:00+00:00", "nyeste": "%s"}',
                                  '{"tid": "2026-12-23T19:00:00+00:00", "nyeste": "../x"}', '{"tid": "2026-12-23T19:00:00", "nyeste": null}'])
def test_ubrugeligt_sidste_svar(v, svar):
    navn = v.gammel(dage(2))
    (v.rod / "log").mkdir()
    (v.rod / "log" / "sidste-svar.json").write_text(svar.replace("%s", navn))
    v.t["sftp_nede"] = True
    assert tjek(v) == ["kopi"]


def test_tjek_fald(v):
    """En kopi, der venter på et ja: ellers blev der lagt en ny ved hvert tjek, til disken var fuld."""
    for god in (3, 9):
        v.gammel(dage(god))
    navn = v.gammel(dage(1), rimelig=False)
    gjort = tjek(v)
    assert former(gjort) == ["dialog"] and f"godkend {navn}" in gjort[0]
    v.t["sftp_nede"] = True
    assert former(tjek(v)) == ["dialog"]


def test_fald_i_det_eneste_der_findes(v):
    v.gammel(dage(20), rimelig=False)
    assert former(tjek(v)) == ["dialog"]


@pytest.mark.parametrize("skade", ["godkendt", "nyere god", "kan ikke godkendes", "kun et sted"])
def test_kopier_der_ikke_venter_paa_et_ja(v, skade):
    v.gammel(dage(9))
    navn = v.gammel(dage(5), rimelig=False, godkendt=skade == "godkendt", steder="l" if skade == "kun et sted" else "ls")
    if skade == "nyere god":
        v.gammel(dage(2))
    if skade == "kan ikke godkendes":
        (v.server / navn).write_bytes(b"kort")
    assert tjek(v) == ([] if skade in ("godkendt", "nyere god") else ["kopi"])


def test_tjek_over_90_dage(v):
    v.gammel(dage(3))
    v.gammel(dage(90))
    assert tjek(v) == []
    v.gammel(NU - timedelta(days=90, seconds=1))
    (v.server / navn_for(dage(200))).write_bytes(b"x")  # uden kvittering bliver den aldrig slettet af sig selv
    gjort = tjek(v)
    assert former(gjort) == ["besked"] and "2 kopier er over 90 dage" in gjort[0]


def test_dialogen_er_altid_det_sidste(v):
    """Den venter i timer, og beskederne må ikke vente med den."""
    v.gammel(dage(95))
    (v.rod / "app").mkdir()  # uden VERSION
    assert former(tjek(v, Fejl("SFTP", "x"))) == ["kopi", "besked", "besked", "besked", "dialog"]


def test_over_90_dage_taelles_efter_en_ny_kopi(v):
    v.gammel(dage(95))
    v.skriv()
    gjort = []

    def koer_kopi():  # en ny kopi rydder de gamle væk
        for mappe in (v.kopier, v.server):
            for fil in mappe.iterdir():
                fil.unlink()
    planlaeg.tjek(v.m(), NU, koer_kopi, gjort.append, gjort.append)
    assert gjort == []


def test_fremtidig_kopi_goer_ikke_de_andre_friske(v):
    v.gammel(dage(9))
    v.gammel(NU + timedelta(days=5))
    assert tjek(v) == ["kopi"]


def test_loggen_begraenses(v):
    v.gammel(dage(3))
    log = v.rod / "log" / "kopi.log"
    log.parent.mkdir()
    linjer = "".join(f"OK linje {i}\n" for i in range(30_000))
    log.write_text(linjer)
    tjek(v)
    tekst = log.read_text()
    assert len(tekst) <= planlaeg.BEHOLD_LOG and linjer.endswith(tekst) and tekst.startswith("OK linje ")
    tjek(v)
    assert log.read_text() == tekst


# --- tjek, ugentlig og proeve gennem cli --------------------------------------------------------------------------------
def skaerm(v):
    """(art, tekst) for hver besked og dialog, i rækkefølge."""
    return [("dialog" if any("display dialog" in x for x in k["arg"]) else "besked", k["arg"][-2]) for k in v.kald("osascript")]


def sagt(svar, kode):
    """Opgaven har selv sagt til på skærmen og slutter derfor med 0; STOP-linjen står i loggen."""
    rc, _, err = svar
    assert rc == 0 and len(err) == 1 and err[0].startswith(f"STOP {kode}: "), svar


def test_tjek_tager_en_rigtig_kopi(v, koer):
    v.gammel(dage(9))
    rc, ud, err = koer("tjek")
    assert rc == 0 and err == [] and skaerm(v) == [] and (v.kopier / NAVN).exists() and (v.server / NAVN).exists()
    assert ud[0] == "BEMÆRK START: tjek 2026-12-23T20:00:00Z" and ud[-1] == "OK tjek"
    assert planlaeg.laes_svar(v.m(), NU) == (NU, NAVN)


def test_tjek_naar_den_rigtige_kopi_fejler(v, koer):
    v.gammel(dage(9))
    v.t["pg_dump_fejl"] = True
    rc, _, _ = koer("tjek")
    assert rc == 0 and [a for a, _ in skaerm(v)] == ["besked", "dialog"] and "DUMP" in skaerm(v)[0][1]


def test_tjek_uden_supabase_indstillinger(v, koer):
    """Det er kopien, der fejler, ikke tjekket: er den nyeste frisk, er der intet at sige."""
    del v.environ["SUPABASE_URL"]
    v.gammel(dage(3))
    assert koer("tjek")[0] == 0 and skaerm(v) == []
    for mappe in (v.kopier, v.server):
        for fil in mappe.iterdir():
            fil.unlink()
    v.gammel(dage(9))
    assert koer("tjek")[0] == 0
    assert [a for a, _ in skaerm(v)] == ["besked", "dialog"] and "IKKE_LOKAL" in skaerm(v)[0][1]


@pytest.mark.parametrize("kommando, arter", [("ugentlig", ["besked"]), ("tjek", ["besked", "dialog"])])
def test_fejl_i_opsaetningen_ses_paa_skaermen(v, koer, kommando, arter):
    del v.environ["SFTP_DIR"]
    sagt(koer(kommando), "SFTP_OPSAETNING")
    assert [a for a, _ in skaerm(v)] == arter


@pytest.mark.parametrize("mangler", ["SFTP_DIR", "SIKKERHEDSKOPI_AGE_NOEGLE"])
def test_klartekst_ryddes_ogsaa_uden_opsaetning(v, koer, mangler):
    rest = v.rod / "arbejde" / "draebt"
    rest.mkdir(parents=True)
    (rest / "db.dump").write_text("klartekst")
    del v.environ[mangler]
    with miljoe.laas(miljoe.laes(v.environ, kun_rod=True)):
        assert koer("tjek")[0] == 0 and rest.exists()  # den anden kørsel ejer måske mappen
    assert koer("tjek")[0] == 0 and not rest.exists()
    assert [a for a, _ in skaerm(v)] == ["besked", "dialog"] * 2


def test_kun_rod_er_stadig_afskaermet(v):
    for navn, vaerdi, kode in (("SIKKERHEDSKOPI_TEST", "0", "TESTFLAG"),
                               ("SIKKERHEDSKOPI_ROD", str(Path(v.environ["HOME"]) / ".private" / "x"), "IKKE_LOKAL")):
        with pytest.raises(Fejl) as fanget:
            miljoe.laes({**v.environ, navn: vaerdi}, kun_rod=True)
        assert fanget.value.kode == kode
    m = miljoe.laes({"HOME": "/h"}, kun_rod=True)
    assert m.rod == Path("/h/.private/sikkerhedskopi") and not m.test


def test_ugentlig(v, koer):
    rc, ud, _ = koer("ugentlig")
    assert rc == 0 and f"OK kopi: {NAVN} kontrolleret begge steder" in ud and skaerm(v) == []


def test_ugentlig_laast(v, koer):
    v.gammel(dage(7))
    with miljoe.laas(v.m()):
        rc, ud, err = koer("ugentlig")
    assert rc == 0 and err == [] and any("LAAST" in x for x in ud) and skaerm(v) == []


@pytest.mark.parametrize("server", [True, False])
def test_ugentlig_laast_og_kopien_er_gammel(v, koer, server):
    """Et tjek, der hænger, holder låsen og bliver ikke startet igen; så må den ugentlige sige til."""
    v.gammel(dage(9))
    v.t["sftp_nede"] = not server
    with miljoe.laas(v.m()):
        assert koer("ugentlig")[0] == 0
    ((art, tekst),) = skaerm(v)
    assert art == "dialog" and "i gang netop nu" in tekst and ("9 dage" in tekst) == server


def test_ugentlig_tager_ingen_ny_mens_en_venter(v, koer):
    v.gammel(dage(9))
    navn = v.gammel(dage(1), rimelig=False)
    foer = v.navne(v.kopier)
    assert koer("ugentlig")[0] == 0 and v.navne(v.kopier) == foer
    ((art, tekst),) = skaerm(v)
    assert art == "dialog" and f"godkend {navn}" in tekst
    assert koer("kopi")[0] == 0  # den manuelle er uændret


@pytest.mark.parametrize("kommando", ["ugentlig", "tjek"])
def test_automatiske_kopier_har_en_graense(v, koer, monkeypatch, kommando):
    v.gammel(dage(9))
    v.t["vent"] = True
    monkeypatch.setattr(planlaeg, "KOPI_TID", 3)
    begyndt = time.monotonic()
    assert koer(kommando)[0] == 0 and time.monotonic() - begyndt < 40
    assert "TID" in skaerm(v)[0][1] and v.arbejde() == [] and not programmer._koerende


def test_den_manuelle_kopi_har_ingen_graense(v, koer, monkeypatch):
    graenser, rigtig = [], kopi.koer
    monkeypatch.setattr(kopi, "koer", lambda *a, **k: graenser.append(a[3:] + tuple(k.values())) or rigtig(*a, **k))
    koer("kopi")
    assert graenser == [(None,)]


def test_ugentlig_fald_naevner_godkend(v, koer):
    v.gammel(dage(7))
    v.personer = 1
    sagt(koer("ugentlig"), "FALD")
    assert [a for a, _ in skaerm(v)] == ["besked"] and f"godkend {NAVN}" in skaerm(v)[0][1]


def test_almindelig_kopi_viser_ingen_besked(v, koer):
    v.t["psql_fejl"] = True
    stoppet(koer("kopi"), "DATABASE")
    assert skaerm(v) == []


def test_besked_uden_persondata(v, koer):
    for t in ({"pg_dump_fejl": True}, {"psql_fejl": True}, {"sftp_nede": True}, {"byt_byte": True}, {"age_fejl": True}):
        v.t = {**t, "stderr": {n: "Permission denied (Opdigtet Titel) a b.jpg" for n in ("pg_dump", "psql", "sftp")}}
        koer("tjek")
        koer("ugentlig")
    v.t = {}
    v.personer = 1
    v.gammel(dage(9))
    koer("tjek")
    tekster = [t for _, t in skaerm(v)]
    assert len(tekster) > 10
    for t in tekster:
        assert not any(x in t for x in ("Opdigtet", ".jpg", "opdigtet-kode", "opdigtet-noegle", str(v.tmp), "127.0.0.1")), t


def test_en_besked_der_ikke_kan_vises_stopper_ikke_tjekket(v, koer):
    v.gammel(dage(9))
    v.t = {"psql_fejl": True, "osascript_fejl": True}
    rc, ud, _ = koer("tjek")
    assert rc == 1 and ud.count("BEMÆRK BESKED_FEJLEDE: 1") == 2 and ud[-1] == "OK tjek"  # 1: så prøver plistens egen dialog
    assert koer("ugentlig")[0] == 1


def test_besked_er_argument_og_aldrig_kode(v):
    v.skriv()
    planlaeg.Skaerm(v.environ, True).besked('" & do shell script "x')
    (k,) = v.kald("osascript")
    assert k["arg"][-2:] == ['" & do shell script "x', "Sikkerhedskopi"] and not any("do shell" in x for x in k["arg"][:-2])
    assert set(k["miljoe"]) <= {"HOME", "PATH", "USER", "LOGNAME", "LC_CTYPE", "__CF_USER_TEXT_ENCODING"}


def test_dialogen_lukker_foer_naeste_tjek(v):
    """launchd starter ikke et tjek til, så længe det gamle venter på et klik."""
    v.skriv()
    planlaeg.Skaerm(v.environ, True).dialog("x")
    lukker = f"giving up after {planlaeg.DIALOG_TID}"
    assert any(lukker in x for x in v.kald("osascript")[0]["arg"]) and lukker in planlaeg.VAGT and planlaeg.DIALOG_TID < 4 * 3600


def test_testtilstand_viser_aldrig_noget_rigtigt(v, monkeypatch, capfd):
    kaldt = []
    monkeypatch.setattr(programmer, "kald", lambda *a, **k: kaldt.append(a))
    monkeypatch.setitem(programmer.PROGRAMMER, "osascript", ["/usr/bin/osascript"])
    s = planlaeg.Skaerm(v.environ, True)
    s.besked("x")
    s.dialog("y")
    assert kaldt == [] and capfd.readouterr().out == "BEMÆRK BESKED: x\nBEMÆRK DIALOG: y\n"
    monkeypatch.setitem(programmer.PROGRAMMER, "launchctl", ["/bin/launchctl"])
    for handling in (lambda: planlaeg.installer(v.m(), v.tmp), lambda: planlaeg.afinstaller(v.m())):
        with pytest.raises(Fejl) as fanget:
            handling()
        assert fanget.value.kode == "IKKE_LOKAL"
    assert kaldt == []


def test_den_rigtige_hjemmemappe_roeres_ikke_i_testtilstand(v):
    v.environ["HOME"] = pwd.getpwuid(os.getuid()).pw_dir  # v har erstattet den med en mappe i tmp
    with pytest.raises(Fejl) as fanget:
        planlaeg.installer(v.m(), v.tmp)
    assert fanget.value.kode == "IKKE_LOKAL"


def test_proeve(v, koer):
    rc, ud, err = koer("proeve")
    assert rc == 0 and err == [] and ud[-1] == "OK proeve" and [a for a, _ in skaerm(v)] == ["besked"]
    sendt = [k for k in v.kald("sftp")]
    assert len(sendt) >= 5 and v.navne(v.server) == v.navne(v.kopier) == [] and v.arbejde() == []
    assert {k["navn"]: k["arg"] for k in v.kald() if "--version" in k["arg"]} == {n: ["--version"] for n in ("pg_dump", "pg_restore", "age")}


@pytest.mark.parametrize("klient, server, ok", [("17.6", "170009", True), ("18.0", "170009", True), ("16.4", "170009", False), ("x", "170009", False)])
def test_proeve_kraever_en_ny_nok_pg_dump(v, koer, klient, server, ok):
    v.t = {"klient": klient, "server_version": server}
    svar = koer("proeve")
    if ok:
        assert svar[0] == 0
    else:
        stoppet(svar, "PROGRAMMER")


@pytest.mark.parametrize("navn", ["pg_dump", "pg_restore", "age"])
def test_proeve_naar_et_program_ikke_kan_starte(v, koer, navn):
    v.t = {"kan_ikke_starte": navn}
    assert navn in stoppet(koer("proeve"), "PROGRAMMER")


@pytest.mark.parametrize("t, kode", [
    ({"psql_fejl": True}, "DATABASE"), ({"osascript_fejl": True}, "BESKED"), ({"sftp_fejl": [["put", ".del"]]}, "SFTP"),
    ({"sftp_fejl": [["rm", ".del"]]}, "SFTP"), ({"sftp_nede": True}, "SFTP"), ({"tm_med": True}, "TIME_MACHINE"),
    ({"sftp_nede": True, "stderr": {"sftp": "Permission denied (publickey)."}}, "SFTP_NOEGLE")])
def test_proeve_fejler(v, koer, t, kode):
    v.t = t
    svar = koer("proeve")
    assert ("adgangskode" in stoppet(svar, kode)) == (kode == "SFTP_NOEGLE") and "OK proeve" not in svar[1]


# --- installation ------------------------------------------------------------------------------------------------------
PROEVE_SVARER = """#!/bin/sh
[ "$1" != proeve ] || cat "${HOME%/*}/proeve_svar"
"""


class Repo:
    """Et lokalt repo med en opdigtet udgave af mappen og en origin/main, der aldrig hentes fra nettet."""

    def __init__(self, sti):
        self.sti, self.mappe = sti, sti / planlaeg.KILDE
        self.mappe.mkdir(parents=True)
        self.git("init", "-q")
        self.skriv("cli.py", "kode 1\n")
        self.skriv("supabase-ca.crt", "certifikat\n")
        self.skriv("sikkerhedskopi.zsh", PROEVE_SVARER).chmod(0o755)
        self.udgiv()

    def git(self, *arg):
        env = {"PATH": os.environ["PATH"], "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
               **{f"GIT_{r}_{f}": "x" for r in ("AUTHOR", "COMMITTER") for f in ("NAME", "EMAIL")}}
        return subprocess.run(["git", "-C", str(self.sti), *arg], env=env, check=True, capture_output=True, text=True).stdout.strip()

    def skriv(self, navn, tekst):
        (self.mappe / navn).write_text(tekst)
        return self.mappe / navn

    def udgiv(self):
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", "x")
        self.git("update-ref", planlaeg.MAIN, "HEAD")
        return self.git("rev-parse", "HEAD")


@pytest.fixture
def repo(v, tmp_path, monkeypatch):
    monkeypatch.setitem(programmer.PROGRAMMER, "git", ["/usr/bin/git"])
    v.skriv()
    return Repo(tmp_path / "repo")


def installer(v, repo, sti=None):
    v.skriv()
    planlaeg.installer(v.m(), sti or repo.sti)


def ikke_installeret(v, kode, handling):
    with pytest.raises(Fejl) as fanget:
        handling()
    assert fanget.value.kode == kode, fanget.value
    return fanget.value.tekst


def indlaest(v):
    mappe = v.tmp / "launchd"
    return sorted(p.name for p in mappe.iterdir()) if mappe.exists() else []


def agenter(v):
    mappe = Path(v.environ["HOME"]) / "Library" / "LaunchAgents"
    return sorted(p.name for p in mappe.iterdir()) if mappe.exists() else []


def hel(v):
    """app peger på en hel udgave, højst den forrige ligger der også, og begge opgaver er indlæst."""
    app = v.rod / "app"
    assert app.is_symlink() and app.resolve().name in v.navne(v.rod / "udgaver") and len(v.navne(v.rod / "udgaver")) <= 2
    assert not planlaeg.udgave_afviger(app) or (app / "cli.py").read_text() == "kode 1\n"  # efter en mislykket opdatering er main nyere
    assert indlaest(v) == [KOPI, TJEK] and agenter(v) == [KOPI + ".plist", TJEK + ".plist"]
    assert v.navne(v.rod) == ["app", "installation", "laas", "log", "udgaver"]
    return True


def intet_i_brug(v):
    return indlaest(v) in ([], [planlaeg.ETIKET + ".proeve"]) and agenter(v) == [] and not os.path.lexists(v.rod / "app")


def intet(v):
    assert indlaest(v) == agenter(v) == [] and not os.path.lexists(v.rod / "app") and v.navne(v.rod / "udgaver") == []
    return True


def ny_udgave(v, repo):
    """Udgave 1 er installeret, og main har udgave 2."""
    installer(v, repo)
    repo.skriv("cli.py", "kode 2\n")
    repo.udgiv()


def test_installer(v, repo):
    commit = repo.udgiv()
    installer(v, repo)
    app = v.rod / "app"
    version = json.loads((app / "VERSION").read_text())
    assert {n: b for n, b in filer_i(app).items() if n != "VERSION"} == filer_i(repo.mappe)
    assert version["commit"] == commit and version["repo"] == str(repo.sti.resolve()) and set(version["filer"]) == set(filer_i(repo.mappe))
    assert stat.S_IMODE((app / "sikkerhedskopi.zsh").stat().st_mode) == 0o700 and stat.S_IMODE((app / "cli.py").stat().st_mode) == 0o600
    assert indlaest(v) == [KOPI, TJEK] and agenter(v) == [KOPI + ".plist", TJEK + ".plist"]
    for navn, p in planlaeg.plister(v.rod, v.environ["HOME"]).items():
        assert plistlib.loads((v.tmp / "launchd" / navn).read_bytes()) == p
    assert hel(v) and planlaeg.mangler(v.m()) is None


def test_proeven_koerer_den_nye_udgave_gennem_launchd(v, repo):
    installer(v, repo)
    ind = [k["arg"][2] for k in v.kald("launchctl") if k["arg"][0] == "bootstrap"]
    assert [Path(x).name for x in ind] == [f"{planlaeg.ETIKET}.proeve.plist", KOPI + ".plist", TJEK + ".plist"]
    (log,) = (v.rod / "log").glob("proeve-*.log")  # skrevet af det, plisten starter
    assert log.read_text().endswith("OK proeve\n") and log.stem == f"proeve-{(v.rod / 'app').resolve().name}"


@pytest.mark.parametrize("skade", ["findes ikke", "kan ikke koeres"])
def test_proeven_bruger_plistens_egne_argumenter(v, repo, monkeypatch, skade):
    """Attrappen svarer kun, hvis den nye udgave faktisk kan startes sådan."""
    if skade == "findes ikke":
        (repo.mappe / "sikkerhedskopi.zsh").unlink()
    else:
        (repo.mappe / "sikkerhedskopi.zsh").chmod(0o644)
    repo.udgiv()
    monkeypatch.setattr(planlaeg, "PROEVE_TID", 1)
    ikke_installeret(v, "PROEVE", lambda: installer(v, repo))
    assert "MANGLER" in next((v.rod / "log").glob("proeve-*.log")).read_text()


def test_en_gammel_proeve_svarer_ikke_for_den_nye(v, repo, monkeypatch):
    (v.rod / "log").mkdir(parents=True)
    for navn in ("proeve.log", "proeve-gammel.log"):
        (v.rod / "log" / navn).write_text("OK proeve\n")
    (v.tmp / "launchd").mkdir()
    (v.tmp / "launchd" / f"{planlaeg.ETIKET}.proeve").write_text("en afbrudt installation")
    monkeypatch.setattr(planlaeg, "PROEVE_TID", 1)
    v.t["proeve_svar"] = ""
    ikke_installeret(v, "PROEVE", lambda: installer(v, repo))
    v.t = {}
    installer(v, repo)  # den gamle er afmeldt, ellers ville launchd afvise den nye
    assert indlaest(v) == [KOPI, TJEK]


@pytest.mark.parametrize("haenger", ["bootstrap", "print"])
def test_proevens_frist_gaelder_ogsaa_launchd(v, repo, monkeypatch, haenger):
    monkeypatch.setattr(planlaeg, "PROEVE_TID", 1)
    v.t["launchd_haenger"] = haenger
    begyndt = time.monotonic()
    with pytest.raises(Fejl) as fanget, monkeypatch.context() as p:
        p.setattr(planlaeg, "LAUNCHCTL_TID", 5)
        installer(v, repo)
    assert "svarede ikke inden for" in fanget.value.tekst and time.monotonic() - begyndt < 40


def test_installer_igen_opdaterer(v, repo):
    installer(v, repo)
    repo.skriv("cli.py", "kode 2\n")
    repo.skriv("ny.py", "ny\n")
    (repo.mappe / "supabase-ca.crt").unlink()
    repo.udgiv()
    assert planlaeg.udgave_afviger(v.rod / "app")
    foer = len(v.kald("launchctl"))
    installer(v, repo)
    assert (v.rod / "app" / "cli.py").read_text() == "kode 2\n" and not (v.rod / "app" / "supabase-ca.crt").exists() and hel(v)
    # Opgaverne er uændrede og indlæst, så de røres ikke: ingen kopi og ingen åben dialog bliver stoppet.
    assert not [k for k in v.kald("launchctl")[foer:] if k["arg"][0] != "print" and "proeve" not in k["arg"][-1]]


@pytest.mark.parametrize("skade", ["ikke indlæst", "ændret plist", "plist væk"])
def test_installer_igen_reparerer_opgaverne(v, repo, skade):
    installer(v, repo)
    agent = Path(v.environ["HOME"]) / "Library" / "LaunchAgents" / (TJEK + ".plist")
    if skade == "ikke indlæst":
        (v.tmp / "launchd" / TJEK).unlink()
    elif skade == "ændret plist":
        agent.write_bytes(plistlib.dumps({"Label": TJEK}))
    else:
        agent.unlink()
    assert (planlaeg.mangler(v.m()) is None) == (skade == "ændret plist")
    installer(v, repo)
    assert hel(v) and plistlib.loads((v.tmp / "launchd" / TJEK).read_bytes()) == plistlib.loads(agent.read_bytes()) == planlaeg.plister(
        v.rod, v.environ["HOME"])[TJEK]


@pytest.mark.parametrize("aendring", ["ret", "ny fil", "slet", "ikke paa main"])
def test_installer_kraever_main(v, repo, aendring):
    if aendring == "ret":
        repo.skriv("cli.py", "ikke set igennem\n")
    elif aendring == "ny fil":
        repo.skriv("ekstra.py", "x\n")
    elif aendring == "slet":
        (repo.mappe / "cli.py").unlink()
    else:
        repo.git("update-ref", "-d", planlaeg.MAIN)
    ikke_installeret(v, "IKKE_MAIN", lambda: installer(v, repo))
    assert not v.rod.exists() and v.kald("launchctl") == []


def test_python_og_finders_egne_filer_er_ikke_en_afvigelse(v, repo):
    (repo.mappe / "__pycache__").mkdir()
    (repo.mappe / "__pycache__" / "cli.pyc").write_text("x")
    repo.skriv(".DS_Store", "x")
    installer(v, repo)
    assert "__pycache__" not in v.navne(v.rod / "app")


def test_installer_fra_et_worktree_noterer_hovedmappen(v, repo, tmp_path):
    repo.git("worktree", "add", "-q", str(tmp_path / "wt"))
    installer(v, repo, tmp_path / "wt")
    assert json.loads((v.rod / "app" / "VERSION").read_text())["repo"] == str(repo.sti.resolve())


@pytest.mark.parametrize("foerste", [True, False])
@pytest.mark.parametrize("svar, tekst", [
    ("BEMÆRK START: x\nSTOP SFTP_NOEGLE: skal kunne bruges uden\n", "SFTP_NOEGLE: skal kunne bruges uden"),
    ("STOP SFTP: ikke færdig med at skri", "svarede ikke"), ("x OK proeve\n", "svarede ikke"), ("", "svarede ikke")])
def test_proeven_mislykkes(v, repo, monkeypatch, foerste, svar, tekst):
    if not foerste:
        installer(v, repo)
        repo.skriv("cli.py", "kode 2\n")
        repo.udgiv()
    foer = filer_i(v.rod / "app") if not foerste else {}
    monkeypatch.setattr(planlaeg, "PROEVE_TID", 10 if tekst != "svarede ikke" else 1)
    v.t["proeve_svar"] = svar
    assert tekst in ikke_installeret(v, "PROEVE", lambda: installer(v, repo))
    assert filer_i(v.rod / "app") == foer and (intet(v) if foerste else hel(v))


def test_launchd_er_lidt_om_at_tage_imod(v, repo, monkeypatch):
    """Lige efter en afmelding kan launchd afvise den samme opgave et øjeblik."""
    rigtig, afvist = planlaeg._launchctl, []

    def launchctl(m, *arg):
        if arg[0] == "bootstrap" and afvist.count(arg[2]) < 2:
            return afvist.append(arg[2]) or 5
        return rigtig(m, *arg)
    monkeypatch.setattr(planlaeg, "_launchctl", launchctl)
    installer(v, repo)
    assert len(afvist) == 6 and hel(v)


@pytest.mark.parametrize("opgave", [".kopi", ".tjek", ".proeve"])
def test_launchd_vil_ikke(v, repo, opgave, capfd):
    v.t["launchd_afviser"] = [opgave]
    ikke_installeret(v, "LAUNCHD", lambda: installer(v, repo))
    assert intet(v) and ("BEMÆRK FJERNET" in capfd.readouterr().out) == (opgave != ".proeve")


@pytest.mark.parametrize("opgave", [".kopi", ".tjek", ".proeve"])
def test_en_opdatering_fjerner_aldrig_en_koersel_der_virkede(v, repo, monkeypatch, opgave):
    """Den nye udgave har en anden rytme, men launchd vil ikke have den nye plist."""
    ny_udgave(v, repo)
    foer = {n: (v.tmp / "launchd" / n).read_bytes() for n in (KOPI, TJEK)}
    monkeypatch.setattr(planlaeg, "STI", planlaeg.STI + ":/ny")
    rigtig, afvist = planlaeg._launchctl, []

    def launchctl(m, *arg):
        if arg[0] == "bootstrap" and opgave in arg[2] and b":/ny" in Path(arg[2]).read_bytes():
            return afvist.append(1) or 5
        return rigtig(m, *arg)
    monkeypatch.setattr(planlaeg, "_launchctl", launchctl)
    ikke_installeret(v, "LAUNCHD", lambda: installer(v, repo))
    assert afvist and hel(v) and (v.rod / "app" / "cli.py").read_text() == "kode 1\n"
    assert {n: (v.tmp / "launchd" / n).read_bytes() for n in (KOPI, TJEK)} == foer
    assert {p.stem: p.read_bytes() for p in (Path(v.environ["HOME"]) / "Library" / "LaunchAgents").iterdir()} == foer


@pytest.mark.parametrize("skade", ["begge afvises", "launchd svarer ikke bagefter", "opgaven manglede i forvejen"])
def test_en_mislykket_tilbagefoersel_siger_at_koerslen_er_stoppet(v, repo, monkeypatch, capfd, skade):
    ny_udgave(v, repo)
    monkeypatch.setattr(planlaeg, "STI", planlaeg.STI + ":/ny")
    rigtig, afvist = planlaeg._launchctl, []
    if skade == "opgaven manglede i forvejen":
        (v.tmp / "launchd" / KOPI).unlink()
        (Path(v.environ["HOME"]) / "Library" / "LaunchAgents" / (KOPI + ".plist")).unlink()

    def launchctl(m, *arg):
        if arg[0] == "bootstrap" and "proeve" not in arg[2] and (skade == "begge afvises" or b":/ny" in Path(arg[2]).read_bytes()):
            return afvist.append(1) or 5
        if skade == "launchd svarer ikke bagefter" and afvist and "proeve" not in arg[-1]:
            return 1
        return rigtig(m, *arg)
    monkeypatch.setattr(planlaeg, "_launchctl", launchctl)
    ikke_installeret(v, "LAUNCHD", lambda: installer(v, repo))
    ud = capfd.readouterr().out
    assert "UAENDRET" not in ud and "BEMÆRK STOPPET: " in ud and "installer" in ud and (v.rod / "app" / "cli.py").read_text() == "kode 1\n"
    monkeypatch.setattr(planlaeg, "_launchctl", rigtig)
    installer(v, repo)
    assert hel(v) and (v.rod / "app" / "cli.py").read_text() == "kode 2\n"


def test_vil_launchd_ikke_slippe_den_gamle_opgave_koerer_den_videre(v, repo, monkeypatch, capfd):
    ny_udgave(v, repo)
    foer = {n: (v.tmp / "launchd" / n).read_bytes() for n in (KOPI, TJEK)}
    monkeypatch.setattr(planlaeg, "STI", planlaeg.STI + ":/ny")
    monkeypatch.setattr(planlaeg, "UD_FORSOEG", 2)
    v.t["launchd_slipper_ikke"] = [".tjek"]
    ikke_installeret(v, "LAUNCHD", lambda: installer(v, repo))
    assert "BEMÆRK UAENDRET" in capfd.readouterr().out and hel(v)
    assert {n: (v.tmp / "launchd" / n).read_bytes() for n in (KOPI, TJEK)} == foer
    assert {p.stem: p.read_bytes() for p in (Path(v.environ["HOME"]) / "Library" / "LaunchAgents").iterdir()} == foer


@pytest.mark.parametrize("opgave", [KOPI, TJEK])
@pytest.mark.parametrize("hvor", ["foer afmelding", "foer filen", "foer indlaesning"])
def test_en_draebt_opdatering_af_opgaverne_goeres_faerdig(v, repo, monkeypatch, hvor, opgave):
    """Ellers kunne launchd blive ved med at bruge den gamle plist, mens den nye ligger på disken."""
    ny_udgave(v, repo)
    v.skriv()
    monkeypatch.setattr(planlaeg, "STI", planlaeg.STI + ":/ny")
    if (pid := os.fork()) == 0:
        def draeb():
            os.kill(os.getpid(), signal.SIGKILL)
        ud, replace, launchctl = planlaeg._ud, os.replace, planlaeg._launchctl
        if hvor == "foer afmelding":
            planlaeg._ud = lambda m, e: draeb() if e == opgave else ud(m, e)
        elif hvor == "foer filen":
            os.replace = lambda fra, til: draeb() if Path(til).stem == opgave else replace(fra, til)
        else:
            planlaeg._launchctl = lambda m, *a: draeb() if a[0] == "bootstrap" and opgave in a[2] else launchctl(m, *a)
        try:
            planlaeg.installer(v.m(), repo.sti)
        finally:
            os._exit(1)
    assert os.waitpid(pid, 0)[1] == signal.SIGKILL
    if hvor != "foer afmelding":
        assert planlaeg.mangler(v.m())[0] == "FAST_KOERSEL"
    installer(v, repo)
    ventet = {n: plistlib.dumps(p) for n, p in planlaeg.plister(v.rod, v.environ["HOME"]).items()}
    assert hel(v) and {n: (v.tmp / "launchd" / n).read_bytes() for n in (KOPI, TJEK)} == ventet
    assert b":/ny" in ventet[KOPI]


@pytest.mark.parametrize("hvad", ["mappe", "fremmed genvej"])
def test_en_app_vi_ikke_selv_har_lavet_roeres_aldrig(v, repo, hvad):
    v.rod.mkdir(parents=True)
    andet = v.tmp / "andet"
    (andet if hvad == "fremmed genvej" else v.rod / "app").mkdir()
    if hvad == "fremmed genvej":
        (v.rod / "app").symlink_to(andet)
    (v.rod / "app" / "vigtig").write_text("x")
    for handling in (lambda: installer(v, repo), lambda: planlaeg.afinstaller(v.m())):
        assert "app" in ikke_installeret(v, "APP", handling)
        assert (v.rod / "app" / "vigtig").read_text() == "x" and (v.rod / "app").is_symlink() == (hvad == "fremmed genvej")
        assert indlaest(v) == agenter(v) == []


def test_den_forrige_udgave_bliver_liggende_til_naeste_installation(v, repo):
    """En kørsel, der begyndte før opdateringen, læser stadig certifikatet i sin egen udgave."""
    foer = []
    for n in range(1, 4):
        repo.skriv("cli.py", f"kode {n}\n")
        repo.udgiv()
        installer(v, repo)
        foer.append((v.rod / "app").resolve())
        assert set(v.navne(v.rod / "udgaver")) == {x.name for x in foer[-2:]}
        assert [(x / "cli.py").read_text() for x in foer[-2:]] == [f"kode {i}\n" for i in (n - 1, n) if i]
        assert (foer[-2:][0] / "supabase-ca.crt").exists()
    v.t["proeve_svar"] = "STOP SFTP: x\n"
    ikke_installeret(v, "PROEVE", lambda: installer(v, repo))
    assert v.navne(v.rod / "udgaver") == [foer[-1].name]  # den mislykkede er væk


@pytest.mark.parametrize("sig", [signal.SIGHUP, signal.SIGTERM, signal.SIGINT])
@pytest.mark.parametrize("hvor", ["_byg", "_peg", "_ind"])
@pytest.mark.parametrize("foerste", [True, False])
def test_et_signal_efterlader_en_hel_udgave(v, repo, monkeypatch, sig, hvor, foerste):
    if not foerste:
        ny_udgave(v, repo)
        monkeypatch.setattr(planlaeg, "STI", planlaeg.STI + ":/ny")  # så opgaverne også skal skiftes
    rigtig = getattr(planlaeg, hvor)

    def skridt(*a):
        if hvor != "_ind" or a[1].stem == TJEK:  # mellem de to opgaver
            os.kill(os.getpid(), sig)
        rigtig(*a)
    monkeypatch.setattr(planlaeg, hvor, skridt)
    with pytest.raises(programmer.Afbrudt):
        installer(v, repo)
    if hvor == "_byg":  # før ombytningen
        assert intet(v) if foerste else hel(v) and (v.rod / "app" / "cli.py").read_text() == "kode 1\n"
    else:  # ombytningen gøres færdig
        assert hel(v) and (v.rod / "app" / "cli.py").read_text() == ("kode 1\n" if foerste else "kode 2\n")


@pytest.mark.parametrize("hvor", ["_byg", "_peg", "replace", "_ind", "_ryd_udgaver"])
@pytest.mark.parametrize("foerste", [True, False])
def test_kill_9_under_installationen(v, repo, koer, hvor, foerste):
    """Opgaverne har altid en hel udgave at køre, og et nyt installer gør resten færdig."""
    if not foerste:
        ny_udgave(v, repo)
    v.skriv()
    if (pid := os.fork()) == 0:
        def draeb(*a, **k):
            os.kill(os.getpid(), signal.SIGKILL)
        if hvor == "replace":  # symlinken er lavet, men ikke skiftet
            rigtig = os.replace
            os.replace = lambda fra, til: draeb() if Path(fra).name == "app.ny" else rigtig(fra, til)
        else:
            setattr(planlaeg, hvor, draeb)
        try:
            planlaeg.installer(v.m(), repo.sti)
        finally:
            os._exit(1)
    assert os.waitpid(pid, 0)[1] == signal.SIGKILL
    if foerste and hvor == "_ryd_udgaver":
        assert planlaeg.mangler(v.m()) is None
    elif foerste:
        assert planlaeg.mangler(v.m()) is not None or intet_i_brug(v)
    else:
        assert indlaest(v)[:1] + indlaest(v)[-1:] == [KOPI, TJEK]
        assert (v.rod / "app" / "cli.py").read_text() == ("kode 2\n" if hvor == "_ryd_udgaver" else "kode 1\n")
    installer(v, repo)
    assert hel(v) and (v.rod / "app" / "cli.py").read_text() == ("kode 1\n" if foerste else "kode 2\n")


@pytest.mark.parametrize("trin", ["_ud", "_ryd_udgaver"])
def test_oprydningen_skjuler_ikke_fejlen(v, repo, monkeypatch, capfd, trin):
    ny_udgave(v, repo)
    monkeypatch.setattr(planlaeg, "PROEVE_TID", 1)
    v.t["proeve_svar"] = "STOP SFTP: serveren svarer ikke\n"
    rigtig, n = getattr(planlaeg, trin), []

    def fejler(*a):
        n.append(1)
        if trin != "_ud" or len(n) == 2:  # den, der rydder prøven væk
            raise Fejl("LAUNCHD", "svarede ikke i tide")
        rigtig(*a)
    monkeypatch.setattr(planlaeg, trin, fejler)
    assert "SFTP: serveren svarer ikke" in ikke_installeret(v, "PROEVE", lambda: installer(v, repo))
    assert "BEMÆRK OPRYDNING" in capfd.readouterr().out
    assert indlaest(v)[:1] + indlaest(v)[-1:] == [KOPI, TJEK] and (v.rod / "app" / "cli.py").read_text() == "kode 1\n"
    assert not list(v.rod.glob("*.plist")) and len(list((v.rod / "udgaver").iterdir())) == (1 if trin == "_ud" else 2)


def test_en_installation_ad_gangen(v, repo):
    installer(v, repo)
    with miljoe.laas(v.m(), planlaeg.INSTALLATION):
        for handling in (lambda: installer(v, repo), lambda: planlaeg.afinstaller(v.m())):
            assert "installation" in ikke_installeret(v, "LAAST", handling)
        with miljoe.laas(v.m()):  # en kopi kan godt køre imens, og det kan prøven derfor også
            pass
    assert hel(v)


def test_installationens_laas_holdes_ogsaa_under_proeven_og_oprydningen(v, repo, monkeypatch):
    set_ = []
    for navn in ("_proev", "_tag_i_brug", "_ryd_udgaver"):
        def omkring(*a, rigtig=getattr(planlaeg, navn), navn=navn):
            with pytest.raises(Fejl), miljoe.laas(v.m(), planlaeg.INSTALLATION):
                pass
            set_.append(navn)
            return rigtig(*a)
        monkeypatch.setattr(planlaeg, navn, omkring)
    installer(v, repo)
    assert set_ == ["_proev", "_tag_i_brug", "_ryd_udgaver"]


def test_opgaver_afmeldes_kun_med_kopilaasen(v, repo, monkeypatch):
    installer(v, repo)
    monkeypatch.setattr(planlaeg, "STI", planlaeg.STI + ":/ny")
    rigtig, afmeldt = planlaeg._launchctl, []

    def launchctl(m, *arg):
        if arg[0] == "bootout" and not arg[1].endswith(".proeve"):
            with pytest.raises(Fejl), miljoe.laas(v.m()):
                pass
            afmeldt.append(arg[1])
        return rigtig(m, *arg)
    monkeypatch.setattr(planlaeg, "_launchctl", launchctl)
    installer(v, repo)
    planlaeg.afinstaller(v.m())
    assert len(afmeldt) == 4


def test_installer_bytter_ikke_midt_i_en_kopi(v, repo):
    installer(v, repo)
    repo.skriv("cli.py", "kode 2\n")
    repo.udgiv()
    with miljoe.laas(v.m()):
        ikke_installeret(v, "LAAST", lambda: installer(v, repo))
        assert ikke_installeret(v, "LAAST", lambda: planlaeg.afinstaller(v.m()))
    assert (v.rod / "app" / "cli.py").read_text() == "kode 1\n" and hel(v)


def test_afinstaller_roerer_ikke_kopier(v, repo):
    v.gammel(dage(3))
    installer(v, repo)
    andet = Path(v.environ["HOME"]) / "Library" / "LaunchAgents" / "andet.plist"
    andet.write_text("x")
    foer = filer_i(v.kopier), filer_i(v.server)
    planlaeg.afinstaller(v.m())
    assert (filer_i(v.kopier), filer_i(v.server)) == foer and len(foer[0]) == 2
    assert indlaest(v) == [] and agenter(v) == ["andet.plist"] and v.navne(v.rod) == ["installation", "kopier", "laas", "log"]
    planlaeg.afinstaller(v.m())  # anden gang er uden virkning


@pytest.mark.parametrize("skade", [{"launchd_slipper_ikke": [".kopi"]}, {"launchd_slipper_ikke": [".tjek"]}, {"launchd_nede": True}])
def test_afinstaller_kun_naar_opgaverne_er_vaek(v, repo, koer, monkeypatch, skade):
    monkeypatch.setattr(planlaeg, "UD_FORSOEG", 3)
    v.gammel(dage(3))
    installer(v, repo)
    v.t = skade
    assert "OK afinstaller" not in "".join(stoppet(koer("afinstaller"), "LAUNCHD"))
    bliver = [KOPI, TJEK] if "launchd_nede" in skade else [planlaeg.ETIKET + skade["launchd_slipper_ikke"][0]]
    assert indlaest(v) == bliver and agenter(v) == [n + ".plist" for n in bliver]
    assert (v.rod / "app" / "cli.py").exists()  # det, der stadig kører, har sin udgave
    v.t = {}
    for navn in [n for n in v.environ if n.startswith(("SFTP_", "SUPABASE_", "SIKKERHEDSKOPI_AGE"))]:
        del v.environ[navn]
    rc, ud, _ = koer("afinstaller")
    assert rc == 0 and ud[-1].startswith("OK afinstaller") and indlaest(v) == agenter(v) == [] and not (v.rod / "app").is_symlink()


# --- plistens egen vagt ------------------------------------------------------------------------------------------------
def vagt(v, tmp_path, script, kommando, foer=None, mode=0o700, dialog=None):
    """Kører plistens argumenter med et opdigtet sikkerhedskopi.zsh. Giver slutkode og udskrift.

    `dialog` er et program i stedet for osascript; så køres vagten uden testflag, som launchd gør det.
    """
    app = v.rod / "app"
    app.mkdir(parents=True, exist_ok=True)
    if script is not None:
        (app / "sikkerhedskopi.zsh").write_text("#!/bin/sh\n" + script)
        (app / "sikkerhedskopi.zsh").chmod(mode)
    p = planlaeg._plist(v.rod, app, v.environ["HOME"], "x", kommando)
    # Et signal, der er ignoreret fra start (nohup ignorerer SIGHUP), kan en shell ikke fange; launchd ignorerer ingen.
    argumenter = attrap.uden_osascript(p["ProgramArguments"], *([dialog] if dialog else []))
    p = subprocess.Popen(argumenter, start_new_session=True,
                         env={**p["EnvironmentVariables"], **({} if dialog else {"SIKKERHEDSKOPI_ROD": "x"}), "SSH_AUTH_SOCK": "x"},
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                         preexec_fn=lambda: [signal.signal(s, signal.SIG_DFL) for s in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM)])

    def draeb():
        with suppress(ProcessLookupError, PermissionError):
            os.killpg(p.pid, signal.SIGKILL)
    ur = threading.Timer(30, draeb)  # også mens vi venter på en linje
    ur.start()
    try:
        if foer:
            foer(p)
        return p.communicate(timeout=30)[0].decode(), p.returncode
    finally:
        ur.cancel()
        draeb()
        p.wait(10)
        p.stdout.close()


@pytest.mark.parametrize("script, mode, kode", [("exit 1", 0o700, 1), ("exit 2", 0o700, 2), ("findes-ikke-x", 0o700, 127),
                                                ("kill -9 $$", 0o700, 137), (None, 0, 127), ("exit 0", 0o600, 127)])
def test_vagten_siger_til_naar_vaerktoejet_ikke_kan(v, tmp_path, script, mode, kode):
    for kommando in ("ugentlig", "tjek"):
        ud, rc = vagt(v, tmp_path, script, kommando, mode=mode)
        assert rc == kode and ud.endswith(f"BEMÆRK DIALOG: {planlaeg.KAN_IKKE_STARTE}\n") and "RIGTIG" not in ud
        assert script == "findes-ikke-x" or str(v.rod) not in ud  # den linje skriver skallen i det opdigtede script
    ud, rc = vagt(v, tmp_path, script, "proeve", mode=mode)
    assert rc == kode and "DIALOG" not in ud  # her venter installer på svaret


def test_en_dialog_vagten_ikke_kan_vise_ses_af_status_og_naeste_tjek(v, tmp_path, koer):
    v.gammel(dage(3))
    (v.rod / "log").mkdir(parents=True)
    ud, rc = vagt(v, tmp_path, "exit 1", "ugentlig", dialog="/usr/bin/true")
    assert (ud, rc) == ("", 1) and not any("DIALOG" in x for x in koer("status")[1])
    ud, rc = vagt(v, tmp_path, "exit 1", "ugentlig", dialog="/usr/bin/false")
    assert (ud, rc) == ("BEMÆRK DIALOG_FEJLEDE: 1\n", 1)
    assert any(x.startswith("BEMÆRK DIALOG_FEJLEDE: ") for x in koer("status")[1])
    assert any(x.startswith("BEMÆRK DIALOG_FEJLEDE: ") for x in koer("status")[1])  # status sletter det ikke
    for _ in range(2):  # tjekket siger det én gang
        assert koer("tjek")[0] == 0
        (tekst,) = [t for a, t in skaerm(v) if a == "dialog"]
        assert "kunne ikke vises" in tekst and not any("DIALOG" in x for x in koer("status")[1])


def test_en_tabt_advarsel_kommer_i_samme_vindue_som_det_andet(v):
    v.gammel(dage(9))
    (v.rod / "log").mkdir(parents=True)
    (v.rod / "log" / planlaeg.DIALOG_FEJLEDE).touch()
    gjort = tjek(v, Fejl("SFTP", "x"))
    assert former(gjort) == ["kopi", "besked", "dialog"] and "9 dage" in gjort[2] and "kunne ikke vises" in gjort[2]


def test_hjaelperen_lader_aldrig_osascript_staa():
    """Prøver kun hjælperen; intet køres."""
    assert "osascript" not in "".join(attrap.uden_osascript([planlaeg.VAGT]))
    for farlig in ("osascript -e x", "/usr/local/bin/osascript", "/usr/bin/osascript; osascript"):
        with pytest.raises(AssertionError):
            attrap.uden_osascript(["x", farlig])


def test_vagten_er_stille_naar_alt_er_i_orden(v, tmp_path):
    assert vagt(v, tmp_path, 'echo "$1 ${SSH_AUTH_SOCK-uden}"', "tjek") == ("tjek uden\n", 0)


@pytest.mark.parametrize("sig", [signal.SIGTERM, signal.SIGHUP])
def test_vagten_giver_signalet_videre_og_venter(v, tmp_path, sig):
    """launchd stopper kun vagten; uden dette blev en kopi dræbt, før den nåede at rydde sin klartekst."""
    def stop(p):
        assert p.stdout.readline() == b"klar\n"
        p.send_signal(sig)
    ud, rc = vagt(v, tmp_path, "trap 'sleep 0.5; echo ryddet; exit 7' TERM\necho klar\nn=0; while [ $n -lt 400 ]; do sleep 0.05; n=$((n+1)); done", "tjek", stop)
    assert ud == "ryddet\n" and rc == 7  # værktøjets egen slutkode: vagten blev, til oprydningen var færdig


@pytest.mark.parametrize("navn", ["SIKKERHEDSKOPI_TEST", "SIKKERHEDSKOPI_ROD"])
def test_en_halv_testopsaetning_viser_ingen_rigtig_dialog(navn):
    linje = next(x for x in planlaeg.VAGT.splitlines() if "osascript" in x)
    (proev,) = attrap.uden_osascript([linje.replace(">/dev/null 2>&1", "")])
    for env, rigtig in (({}, True), ({navn: ""}, False), ({navn: "1"}, False)):
        ud = subprocess.run(["/bin/sh", "-c", f't=x\n{proev}'], env={"PATH": planlaeg.STI, **env}, capture_output=True, text=True).stdout
        assert ("RIGTIG" in ud) == rigtig
    assert "osascript" not in (Path(planlaeg.__file__).parent / "sikkerhedskopi.zsh").read_text()  # kun vagten viser den


@pytest.mark.parametrize("skade, tekst", [("", "cli.py er ikke hel"), ("x = 1", "cli.py er ikke hel"), ("raise SystemExit(0)", ""), ("import findes_ikke_hemmelig", "ModuleNotFoundError"), ("x = (", "SyntaxError"),
                                          (None, "FileNotFoundError"), ("raise SystemExit(3)", "")])
def test_en_skadet_udgave_skriver_kun_fejltypen(tmp_path, skade, tekst):
    """Et Python-spor rummer stier. Stumpen tages ud af sikkerhedskopi.zsh, for zsh findes ikke i CI."""
    stump = re.search(r"-c '\n(import runpy.*?)' ", (Path(planlaeg.__file__).parent / "sikkerhedskopi.zsh").read_text(), re.S)[1]
    if skade is not None:
        (tmp_path / "cli.py").write_text(skade)
    p = subprocess.run([sys.executable, "-I", "-B", "-c", stump, str(tmp_path / "cli.py"), "tjek"], capture_output=True, text=True)
    assert p.returncode == {"raise SystemExit(0)": 0, "raise SystemExit(3)": 3}.get(skade, 1) and p.stdout == ""
    assert p.stderr == (f"STOP SKADET: {tekst}\n" if tekst else "")


def test_en_halv_cli_er_ikke_en_koersel(tmp_path):
    """Filen er afkortet mellem to linjer, så den stadig er gyldig Python, men aldrig gør noget."""
    mappe = Path(planlaeg.__file__).parent
    for fil in mappe.glob("*.py"):
        (tmp_path / fil.name).write_bytes(fil.read_bytes())
    hele = (mappe / "cli.py").read_text()
    (tmp_path / "cli.py").write_text(hele[:hele.index('if __name__ == "__main__"')])
    stump = re.search(r"-c '\n(import runpy.*?)' ", (mappe / "sikkerhedskopi.zsh").read_text(), re.S)[1]
    p = subprocess.run([sys.executable, "-I", "-B", "-c", stump, str(tmp_path / "cli.py"), "tjek"], env={}, capture_output=True, text=True)
    assert (p.returncode, p.stdout, p.stderr) == (1, "", "STOP SKADET: cli.py er ikke hel\n")


@pytest.mark.parametrize("skade", ["app vaek", "opgave ikke indlaest", "plist vaek", "launchd nede", "uden plister"])
def test_status_og_tjek_siger_til_om_installationen(v, repo, koer, skade):
    v.gammel(dage(3))
    installer(v, repo)
    assert not any("FAST_KOERSEL" in x for x in koer("status")[1])
    agent = Path(v.environ["HOME"]) / "Library" / "LaunchAgents"
    if skade == "app vaek":
        (v.rod / "app").unlink()
    elif skade == "opgave ikke indlaest":
        (v.tmp / "launchd" / KOPI).unlink()
    elif skade == "plist vaek":
        (agent / (KOPI + ".plist")).unlink()
    elif skade == "uden plister":
        for fil in agent.iterdir():
            fil.unlink()
    else:
        v.t["launchd_nede"] = True
    rc, ud, _ = koer("status")
    assert rc == 0 and any(x.startswith("BEMÆRK FAST_KOERSEL: ") and "installer" in x for x in ud)
    assert former(tjek(v)) == ["besked"]


def test_ugentlig_siger_til_naar_tjekket_mangler(v, repo, koer):
    """Uden tjekket er der ingen andre til det, fx efter en installation, der blev dræbt midt i et skift af opgaverne."""
    installer(v, repo)
    assert koer("ugentlig")[0] == 0 and skaerm(v) == []
    (v.tmp / "launchd" / TJEK).unlink()
    assert koer("ugentlig", nu=NU + timedelta(days=7))[0] == 0
    ((art, tekst),) = skaerm(v)
    assert art == "dialog" and "installer" in tekst and len(v.navne(v.kopier)) == 4


@pytest.mark.parametrize("ellers", ["ny udgave paa main", "kopien fejler", "ingen opsaetning", "venter paa ja", "laast og gammel"])
def test_ugentlig_siger_til_om_tjekket_uanset_hvad_der_ellers_sker(v, repo, koer, ellers):
    installer(v, repo)
    v.gammel(dage(20))
    (v.tmp / "launchd" / TJEK).unlink()
    ventet, laast = ["dialog"], suppress()
    if ellers == "ny udgave paa main":
        repo.skriv("cli.py", "kode 2\n")
        repo.udgiv()
    elif ellers == "kopien fejler":
        v.t["pg_dump_fejl"], ventet = True, ["besked", "dialog"]
    elif ellers == "ingen opsaetning":
        del v.environ["SFTP_DIR"]
        ventet = ["besked", "dialog"]
    elif ellers == "venter paa ja":
        v.gammel(dage(1), rimelig=False)
    else:
        laast = miljoe.laas(v.m())
    with laast:
        assert koer("ugentlig")[0] == 0
    assert [a for a, _ in skaerm(v)] == ventet  # højst ét vindue: det næste ville først komme, når det første er lukket
    tekst = skaerm(v)[-1][1]
    assert "launchd har ikke begge opgaver" in tekst and "installer" in tekst
    assert ("godkend" in tekst) == (ellers == "venter paa ja") and ("i gang netop nu" in tekst) == (ellers == "laast og gammel")


def test_en_manglende_opgave_skjules_ikke_af_en_ny_udgave(v, repo, koer):
    ny_udgave(v, repo)
    assert planlaeg.mangler(v.m())[0] == "GAMMEL_UDGAVE"
    for navn in (KOPI, TJEK):
        indhold = (v.tmp / "launchd" / navn).read_bytes()
        (v.tmp / "launchd" / navn).unlink()
        assert planlaeg.mangler(v.m())[0] == "FAST_KOERSEL"
        (v.tmp / "launchd" / navn).write_bytes(indhold)


def test_uden_installation_er_der_intet_at_sige(v, koer):
    v.gammel(dage(3))
    assert not any("KOERSEL" in x or "UDGAVE" in x for x in koer("status")[1]) and tjek(v) == []


# --- den installerede udgave ---------------------------------------------------------------------------------------------
def test_tjek_gammel_installation(v, repo, koer):
    v.gammel(dage(9))
    installer(v, repo)
    assert tjek(v) == ["kopi"] and not any("GAMMEL_UDGAVE" in x for x in koer("status")[1])
    repo.skriv("cli.py", "kode 2\n")
    repo.udgiv()
    gjort = tjek(v)
    assert former(gjort) == ["kopi", "besked"] and "installer" in gjort[1]
    assert "main" in gjort[1]
    assert any(x.startswith("BEMÆRK GAMMEL_UDGAVE: ") for x in koer("status")[1])


def test_andre_merges_giver_ingen_besked(v, repo):
    v.gammel(dage(3))
    installer(v, repo)
    (repo.sti / "andet.txt").write_text("x")
    repo.udgiv()
    assert tjek(v) == []


@pytest.mark.parametrize("skade", ["aendret", "mangler", "VERSION", "repo vaek"])
def test_en_udgave_der_ikke_kan_sammenlignes_afviger(v, repo, skade):
    installer(v, repo)
    app = v.rod / "app"
    assert not planlaeg.udgave_afviger(app)
    if skade == "aendret":
        (app / "cli.py").write_text("x")
    elif skade == "mangler":
        (app / "cli.py").unlink()
    elif skade == "VERSION":
        (app / "VERSION").write_text("[]")
    else:
        repo.sti.rename(v.tmp / "flyttet")
    assert planlaeg.udgave_afviger(app)


@pytest.mark.parametrize("tekst, commit", [(json.dumps({"commit": "b" * 40}), "b" * 40), ("[]", "ukendt"), ("x", "ukendt")])
def test_kvitteringens_commit_i_den_installerede_udgave(v, monkeypatch, tekst, commit):
    (v.tmp / "VERSION").write_text(tekst)
    monkeypatch.setattr(kopi, "VERSION", v.tmp / "VERSION")
    assert v.koer()["commit"] == commit and v.kald("git") == []


def test_en_dialog_lukkes_naar_opgaven_stoppes(v):
    """osascript har sin egen session, så launchd rammer den ikke selv."""
    v.gammel(dage(20), rimelig=False)
    v.skriv()
    barn = ("import json, runpy, sys; sys.path.insert(0, sys.argv[1]); import programmer; "
            "programmer.PROGRAMMER.update(json.loads(sys.argv[2])); sys.argv = ['cli.py', 'tjek']; "
            "runpy.run_path(sys.path[0] + '/cli.py', run_name='__main__')")
    pidfil = v.tmp / "pid"
    vent = [sys.executable, "-S", "-c", f"import os, time; open({str(pidfil)!r}, 'w').write(str(os.getpid())); time.sleep(60)"]
    p = subprocess.Popen([sys.executable, "-c", barn, str(Path(planlaeg.__file__).parent),
                          json.dumps({**programmer.PROGRAMMER, "osascript": vent})], env=v.environ,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        for _ in range(300):
            if pidfil.exists() and pidfil.read_text():
                break
            time.sleep(0.1)
        p.terminate()
        _, err = p.communicate(timeout=20)
    finally:
        p.kill()
    assert "STOP AFBRUDT" in err.decode()
    with pytest.raises(ProcessLookupError):
        os.kill(int(pidfil.read_text()), 0)

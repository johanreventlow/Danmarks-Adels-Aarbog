"""Tests for planlaeg.py. launchctl og osascript er altid erstatninger (attrap.py); git er rigtig, men i et eget, lokalt repo."""
import json
import os
import plistlib
import pwd
import signal
import stat
import subprocess
import sys
import time
from datetime import timedelta
from pathlib import Path

import pytest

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
    p = planlaeg.plister(Path("/h/.private/sikkerhedskopi/app"), "/h")
    assert set(p) == {KOPI, TJEK} and all(k == x["Label"] for k, x in p.items())
    assert p[KOPI]["StartCalendarInterval"] == {"Weekday": 3, "Hour": 22, "Minute": 0} and "RunAtLoad" not in p[KOPI]
    assert p[TJEK]["StartCalendarInterval"] == [{"Hour": t, "Minute": 0} for t in (9, 13, 17, 21)] and p[TJEK]["RunAtLoad"]
    for x, kommando in ((p[KOPI], "ugentlig"), (p[TJEK], "tjek")):
        *start, script, sidste = x["ProgramArguments"]
        assert start == ["/usr/bin/env", "-u", "SSH_AUTH_SOCK", "/bin/zsh", "-f"] and sidste == kommando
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
    assert former(gjort) == ["dialog"] and "anden kørsel" in gjort[0]
    assert former(tjek(v, Fejl("LAAST", "x"))) == ["kopi", "dialog"]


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
    assert former(gjort) == ["besked", "kopi", "besked", "dialog"] and "siden 23.12.2026" in gjort[0]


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
    (v.rod / "app").mkdir()  # uden VERSION: kan ikke sammenlignes med main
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
    stoppet(koer(kommando), "SFTP_OPSAETNING")
    assert [a for a, _ in skaerm(v)] == arter


def test_ugentlig(v, koer):
    rc, ud, _ = koer("ugentlig")
    assert rc == 0 and f"OK kopi: {NAVN} kontrolleret begge steder" in ud and skaerm(v) == []


def test_ugentlig_laast(v, koer):
    with miljoe.laas(v.m()):
        stoppet(koer("ugentlig"), "LAAST")
    assert skaerm(v) == []


def test_ugentlig_fald_naevner_godkend(v, koer):
    v.gammel(dage(7))
    v.personer = 1
    stoppet(koer("ugentlig"), "FALD")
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
    assert rc == 0 and ud.count("BEMÆRK BESKED_FEJLEDE: 1") == 2


def test_besked_er_argument_og_aldrig_kode(v):
    v.skriv()
    planlaeg.Skaerm(v.environ, True).besked('" & do shell script "x')
    (k,) = v.kald("osascript")
    assert k["arg"][-2:] == ['" & do shell script "x', "Sikkerhedskopi"] and not any("do shell" in x for x in k["arg"][:-2])
    assert set(k["miljoe"]) <= {"HOME", "PATH", "USER", "LOGNAME", "LC_CTYPE", "__CF_USER_TEXT_ENCODING"}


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
    assert v.kald("pg_dump") == []


@pytest.mark.parametrize("t, kode", [
    ({"psql_fejl": True}, "DATABASE"), ({"osascript_fejl": True}, "BESKED"), ({"sftp_fejl": [["put", ".del"]]}, "SFTP"),
    ({"sftp_fejl": [["rm", ".del"]]}, "SFTP"), ({"sftp_nede": True}, "SFTP"), ({"tm_med": True}, "TIME_MACHINE"),
    ({"sftp_nede": True, "stderr": {"sftp": "Permission denied (publickey)."}}, "SFTP_NOEGLE")])
def test_proeve_fejler(v, koer, t, kode):
    v.t = t
    svar = koer("proeve")
    assert ("adgangskode" in stoppet(svar, kode)) == (kode == "SFTP_NOEGLE") and "OK proeve" not in svar[1]


# --- installation ------------------------------------------------------------------------------------------------------
class Repo:
    """Et lokalt repo med en opdigtet udgave af mappen og en origin/main, der aldrig hentes fra nettet."""

    def __init__(self, sti):
        self.sti, self.mappe = sti, sti / planlaeg.KILDE
        self.mappe.mkdir(parents=True)
        self.git("init", "-q")
        self.skriv("cli.py", "kode 1\n")
        self.skriv("supabase-ca.crt", "certifikat\n")
        self.skriv("sikkerhedskopi.zsh", "#!/bin/zsh\n").chmod(0o755)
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


def test_installer(v, repo):
    commit = repo.udgiv()
    installer(v, repo)
    app = v.rod / "app"
    version = json.loads((app / "VERSION").read_text())
    assert {n: b for n, b in filer_i(app).items() if n != "VERSION"} == filer_i(repo.mappe)
    assert version["commit"] == commit and version["repo"] == str(repo.sti.resolve()) and set(version["filer"]) == set(filer_i(repo.mappe))
    assert stat.S_IMODE((app / "sikkerhedskopi.zsh").stat().st_mode) == 0o700 and stat.S_IMODE((app / "cli.py").stat().st_mode) == 0o600
    assert indlaest(v) == [KOPI, TJEK] and agenter(v) == [KOPI + ".plist", TJEK + ".plist"]
    for navn, p in planlaeg.plister(app, v.environ["HOME"]).items():
        assert plistlib.loads((v.tmp / "launchd" / navn).read_bytes()) == p
    assert v.navne(v.rod) == ["app", "laas", "log"] and not planlaeg.udgave_afviger(app)


def test_proeven_koerer_den_nye_udgave_gennem_launchd(v, repo):
    installer(v, repo)
    ind = [k["arg"][2] for k in v.kald("launchctl") if k["arg"][0] == "bootstrap"]
    assert [Path(x).name for x in ind] == ["proeve.plist", KOPI + ".plist", TJEK + ".plist"]
    p = planlaeg._plist(v.rod / "app.ny", "/h", "proeve", "proeve", RunAtLoad=True)
    assert p["ProgramArguments"][-2:] == [str(v.rod / "app.ny" / "sikkerhedskopi.zsh"), "proeve"]


def test_installer_igen_opdaterer(v, repo):
    installer(v, repo)
    repo.skriv("cli.py", "kode 2\n")
    repo.skriv("ny.py", "ny\n")
    (repo.mappe / "supabase-ca.crt").unlink()
    repo.udgiv()
    assert planlaeg.udgave_afviger(v.rod / "app")
    installer(v, repo)
    assert (v.rod / "app" / "cli.py").read_text() == "kode 2\n" and not planlaeg.udgave_afviger(v.rod / "app")
    assert not (v.rod / "app" / "supabase-ca.crt").exists() and indlaest(v) == [KOPI, TJEK]
    assert v.navne(v.rod) == ["app", "laas", "log"]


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
    monkeypatch.setattr(planlaeg, "PROEVE_TID", 0.05)
    v.t["proeve_svar"] = svar
    assert tekst in ikke_installeret(v, "PROEVE", lambda: installer(v, repo))
    assert indlaest(v) == ([] if foerste else [KOPI, TJEK]) and agenter(v) == ([] if foerste else [KOPI + ".plist", TJEK + ".plist"])
    assert filer_i(v.rod / "app") == foer and v.navne(v.rod) == (["log"] if foerste else ["app", "laas", "log"])


@pytest.mark.parametrize("opgave", [".kopi", ".tjek"])
def test_launchd_vil_ikke(v, repo, opgave, capfd):
    v.t["launchd_afviser"] = [opgave]
    ikke_installeret(v, "LAUNCHD", lambda: installer(v, repo))
    assert indlaest(v) == agenter(v) == [] and not (v.rod / "app").exists()
    assert "BEMÆRK FJERNET" in capfd.readouterr().out


def test_installer_bytter_ikke_midt_i_en_kopi(v, repo):
    installer(v, repo)
    repo.skriv("cli.py", "kode 2\n")
    repo.udgiv()
    with miljoe.laas(v.m()):
        ikke_installeret(v, "LAAST", lambda: installer(v, repo))
        assert ikke_installeret(v, "LAAST", lambda: planlaeg.afinstaller(v.m()))
    assert (v.rod / "app" / "cli.py").read_text() == "kode 1\n" and indlaest(v) == [KOPI, TJEK]
    assert v.navne(v.rod) == ["app", "laas", "log"]


def test_ombytningen_kan_ikke_efterlade_en_halv_udgave(v, repo, monkeypatch):
    installer(v, repo)
    repo.skriv("cli.py", "kode 2\n")
    repo.udgiv()
    rigtig = os.rename

    def rename(fra, til):
        if Path(fra).name == "app.ny":
            os.kill(os.getpid(), signal.SIGTERM)
        rigtig(fra, til)
    monkeypatch.setattr(os, "rename", rename)
    with pytest.raises(programmer.Afbrudt):
        installer(v, repo)
    assert (v.rod / "app" / "cli.py").read_text() == "kode 1\n"
    assert v.navne(v.rod) == ["app", "laas", "log"] and indlaest(v) == [KOPI, TJEK]


def test_afinstaller_roerer_ikke_kopier(v, repo):
    v.gammel(dage(3))
    installer(v, repo)
    andet = Path(v.environ["HOME"]) / "Library" / "LaunchAgents" / "andet.plist"
    andet.write_text("x")
    foer = filer_i(v.kopier), filer_i(v.server)
    planlaeg.afinstaller(v.m())
    assert (filer_i(v.kopier), filer_i(v.server)) == foer and len(foer[0]) == 2
    assert indlaest(v) == [] and agenter(v) == ["andet.plist"] and v.navne(v.rod) == ["kopier", "laas", "log"]
    planlaeg.afinstaller(v.m())  # anden gang er uden virkning


# --- den installerede udgave ---------------------------------------------------------------------------------------------
def test_tjek_gammel_installation(v, repo, koer):
    v.gammel(dage(9))
    installer(v, repo)
    assert tjek(v) == ["kopi"] and not any("GAMMEL_UDGAVE" in x for x in koer("status")[1])
    repo.skriv("cli.py", "kode 2\n")
    repo.udgiv()
    gjort = tjek(v)
    assert former(gjort) == ["kopi", "besked"] and "installer" in gjort[1]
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

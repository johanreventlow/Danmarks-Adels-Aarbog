"""Den faste rytme: launchd-opgaverne, det daglige tjek, beskederne på skærmen og installationen.

launchd kører en installeret kopi af mappen (app/ i roden), aldrig repoet: hovedmappen kan stå på hvilken som helst gren.
Beskeder og log rummer kun koder, antal, datoer og kopiernes navne.
"""
from __future__ import annotations

import hashlib
import json
import os
import plistlib
import pwd
import re
import shutil
import tarfile
import tempfile
import time
from contextlib import suppress
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import BinaryIO, Callable, Mapping

import kopi
import programmer
import regler
from fjernlager import Fjernlager, tolk
from miljoe import Fejl, Miljoe, laas

ETIKET = "dk.danmarksadelsaarbog.sikkerhedskopi"
KILDE = "tools/sikkerhedskopi"
MAIN = "refs/remotes/origin/main"
NY_KOPI = timedelta(days=7)  # ældre: tjekket tager selv en kopi
KOPI_GAMMEL = timedelta(days=8)  # ældre: dialog, og `status` siger til
FRIST = timedelta(days=90)  # løftet i #783; sletningens egen grænse er regler.MAKS_ALDER
DIALOG_TID = 12600  # 3,5 time, så den er væk før næste tjek
PROEVE_TID = 120  # sekunder, installer venter på proeve
VENT = 1  # sekunder mellem forsøg hos launchd
MAKS_LOG, BEHOLD_LOG = 200_000, 100_000  # bytes
RIGTIGE = {"osascript": ["/usr/bin/osascript"], "launchctl": ["/bin/launchctl"]}  # bruges aldrig i testtilstand
STI = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"


# --- beskeder ----------------------------------------------------------------------------------------------------------
class Skaerm:
    """Beskeder på Mac'ens skærm. Teksten gives som argument, så den aldrig kan blive til kode."""

    BESKED = ("on run a", "display notification (item 1 of a) with title (item 2 of a)", "end run")
    DIALOG = ("on run a", "try", "activate", "end try",  # ellers kan den ligge bag de andre vinduer
              'display dialog (item 1 of a) with title (item 2 of a) buttons {"OK"} default button 1 with icon caution '
              f"giving up after {DIALOG_TID}", "end run")

    def __init__(self, environ: Mapping[str, str], test: bool):
        self._env, self._test = {"PATH": STI, **{n: environ[n] for n in ("HOME", "USER", "LOGNAME") if n in environ}}, test

    def vis(self, script: tuple[str, ...], tekst: str, tid: float = 60) -> None:
        if self._test and programmer.PROGRAMMER["osascript"] == RIGTIGE["osascript"]:
            print(f"BEMÆRK {'DIALOG' if script is self.DIALOG else 'BESKED'}: {tekst}", flush=True)
            return
        programmer.kald("BESKED", "osascript", *(x for linje in script for x in ("-e", linje)), tekst, "Sikkerhedskopi",
                        env=self._env, tid=tid)

    def _uden_fejl(self, *arg) -> None:
        try:
            self.vis(*arg)
        except Fejl:  # en besked, der ikke kan vises, må ikke stoppe resten
            print("BEMÆRK BESKED_FEJLEDE: 1", flush=True)

    def besked(self, tekst: str) -> None:
        self._uden_fejl(self.BESKED, tekst)

    def dialog(self, tekst: str) -> None:
        self._uden_fejl(self.DIALOG, tekst, DIALOG_TID + 300)


# --- overblik over kopierne --------------------------------------------------------------------------------------------
def tid_for(navn: str) -> datetime:
    return tolk(navn)[2]


def er_god(k: dict) -> bool:
    return regler.fra_kvittering(k, k["bytes_fundet"]).god


@dataclass(frozen=True)
class Overblik:
    """Kvitteringerne begge steder efter navn. En kopi dateret ude i fremtiden er ikke med."""
    lokalt: dict[str, dict]
    server: dict[str, dict]
    fremtidige: int

    @property
    def her(self) -> set[str]:
        return {n for n, k in self.lokalt.items() if er_god(k)}

    @property
    def der(self) -> set[str]:
        return {n for n, k in self.server.items() if er_god(k)}

    @property
    def nyeste(self) -> str | None:
        """Den nyeste, der er god begge steder."""
        return max(self.her & self.der, key=tid_for, default=None)


def overblik(nu: datetime, lokalt: list[dict], server: list[dict]) -> Overblik:
    """En fremtidig kopi må hverken gælde som nyeste eller spærre for de andre."""
    fremtidige = {k["navn"] for k in (*lokalt, *server) if tid_for(k["navn"]) > nu + kopi.SKAEVT_UR}
    return Overblik(*({k["navn"]: k for k in s if k["navn"] not in fremtidige} for s in (lokalt, server)), len(fremtidige))


# --- serverens sidste kendte svar --------------------------------------------------------------------------------------
def _svarfil(m: Miljoe) -> Path:
    return m.rod / "log" / "sidste-svar.json"


def gem_svar(m: Miljoe, nu: datetime, nyeste: str | None) -> None:
    """Hvad serveren sidst svarede: den nyeste kopi, der er god begge steder."""
    fil = _svarfil(m)
    fil.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    ny = fil.with_suffix(".ny")
    ny.write_text(json.dumps({"tid": nu.isoformat(), "nyeste": nyeste}))
    os.replace(ny, fil)


def laes_svar(m: Miljoe, nu: datetime) -> tuple[datetime, str | None] | None:
    try:
        svar = json.loads(_svarfil(m).read_bytes())
        tid, nyeste = datetime.fromisoformat(svar["tid"]), svar["nyeste"]
        if tid > nu + kopi.SKAEVT_UR or (nyeste is not None and tolk(nyeste)[1] != "kopi"):
            return None
    except (OSError, ValueError, KeyError, TypeError):
        return None
    return tid, nyeste


# --- tjek --------------------------------------------------------------------------------------------------------------
def _begraens_logge(m: Miljoe) -> None:
    """launchd skriver selv i filerne og gør dem aldrig mindre."""
    for navn in ("kopi", "tjek"):
        fil = m.rod / "log" / f"{navn}.log"
        if fil.is_file() and fil.stat().st_size > MAKS_LOG:
            with fil.open("r+b") as f:
                f.seek(-BEHOLD_LOG, os.SEEK_END)
                rest = f.read().partition(b"\n")[2]
                f.seek(0)
                f.write(rest)
                f.truncate()
    for fd in (1, 2):  # vores egen log kan lige være blevet kortere
        with suppress(OSError):
            os.lseek(fd, 0, os.SEEK_END)


def _spoerg_server(m: Miljoe, nu: datetime, ryd: bool) -> tuple[dict[str, int], list[dict]] | None:
    """Filerne og de gyldige kvitteringer på serveren; None, når den ikke svarer."""
    try:
        fjern = Fjernlager(m)
        liste = fjern.liste() if fjern.findes() else {}  # før første kopi findes mappen ikke
        kvitteringer = kopi.fjerne(m, fjern=fjern, liste=liste) if liste else []
    except Fejl as e:
        if e.kode != "SFTP":
            raise
        print(f"BEMÆRK SERVER: {e.kode}", flush=True)
        return None
    if ryd:
        with suppress(Fejl):
            kopi.ryd_midlertidige(fjern, liste, nu)
    return liste, kvitteringer


def _afventer(o: Overblik, server_svarer: bool) -> str | None:
    """Den nyeste kopi, når det eneste, den mangler, er projektejerens ja. En kopi med skader kan ikke godkendes."""
    hele = [n for n in {**o.lokalt, **o.server}
            if all(n in s and s[n]["bytes_fundet"] == s[n]["bytes"] for s in ((o.lokalt, o.server) if server_svarer else (o.lokalt,)))]
    nyeste = max(hele, key=tid_for, default=None)
    if nyeste is None or any(k["rimelig"] or k["godkendt"] for s in (o.lokalt, o.server) if (k := s.get(nyeste))):
        return None
    return nyeste


def _over_fristen(m: Miljoe, nu: datetime, liste: dict[str, int]) -> int:
    """Kopier over 90 dage, talt efter filnavn: også en kopi uden gyldig kvittering kan rumme et slettet navn."""
    mappe = m.rod / "kopier"
    navne = {*liste, *(p.name for p in (mappe.iterdir() if mappe.is_dir() else ()))}
    return sum(1 for n in navne if (t := tolk(n)) and t[1] == "kopi" and nu - t[2] > FRIST)


def _godkend_tekst(navn: str) -> str:
    return (f"Den nyeste kopi, {navn}, skal ses igennem, før den tæller: tallene afviger, eller de kan ikke sammenlignes. "
            f"Der tages ingen nye kopier imens. Er tallene rigtige, så kør: sikkerhedskopi.zsh godkend {navn}")


def tjek(m: Miljoe, nu: datetime, koer_kopi: Callable[[], None], besked: Callable[[str], None],
         dialog: Callable[[str], None]) -> None:
    """Rydder rester, tager en kopi, når den nyeste er over 7 dage, og siger til. Dialogen er altid det sidste, for den venter.

    Låsen slippes, før kopien startes (den tager den selv), og før dialogen, så en ubesvaret dialog ikke spærrer.
    """
    rester, optaget = None, False
    try:
        with laas(m):
            _begraens_logge(m)
            try:
                kopi.ryd_arbejde(m)
            except Fejl as e:
                rester = e
            svar = _spoerg_server(m, nu, ryd=True)
    except Fejl as e:
        if e.kode != "LAAST":
            raise
        optaget = True  # ikke en fejl; men en kørsel, der hænger, må ikke gøre tjekket stumt
        print("BEMÆRK LAAST: en anden kørsel er i gang", flush=True)
        svar = _spoerg_server(m, nu, ryd=False)
    if rester:
        besked(f"{rester}. Slet mappen arbejde i ~/.private/sikkerhedskopi.")

    o = overblik(nu, kopi.lokale(m), svar[1] if svar else [])
    if svar:
        nyeste = o.nyeste
        gem_svar(m, nu, nyeste)
    else:
        sidste = laes_svar(m, nu)
        nyeste = sidste[1] if sidste and sidste[1] in o.her else None
        if sidste and nu - sidste[0] > KOPI_GAMMEL:
            besked(f"Serveren med kopierne har ikke svaret siden {sidste[0]:%d.%m.%Y}.")

    tekst = None
    if afventer := _afventer(o, svar is not None):
        tekst = _godkend_tekst(afventer)
    else:
        alder = nu - tid_for(nyeste) if nyeste else None
        aarsag = "en anden kørsel er i gang og bliver ikke færdig"
        faerdig = alder is not None and alder <= NY_KOPI
        if not faerdig and not optaget:
            try:
                koer_kopi()
                faerdig = True
            except Fejl as e:
                if e.kode == "AFBRUDT":  # Mac'en lukker, eller opgaven stoppes; næste tjek tager over
                    raise
                if e.kode != "LAAST":
                    aarsag = str(e)
                    besked(f"Kopien lykkedes ikke: {e}")
            svar = _spoerg_server(m, nu, ryd=False) if faerdig and svar else svar  # kopien kan have slettet gamle
        if not faerdig and (alder is None or alder > KOPI_GAMMEL):
            hvor = f"er {alder.days} dage gammel" if alder else "findes ikke"
            tekst = f"En god sikkerhedskopi, der ligger begge steder, {hvor}. Den nye lykkedes ikke: {aarsag}. Se vejledningen."

    if antal := _over_fristen(m, nu, svar[0] if svar else {}):
        besked(f"{antal} kopier er over 90 dage gamle og skulle have været slettet. Se vejledningen.")
    if udgave_afviger(m.rod / "app"):
        besked("Den faste kørsel bruger ikke samme udgave som main. Kør installer igen fra repoet.")
    if tekst:
        dialog(tekst)


# --- den installerede udgave ---------------------------------------------------------------------------------------------
def _git(repo: Path, *arg: str) -> str:
    return programmer.kald("GIT", "git", "-C", str(repo), *arg, env={"PATH": STI}, tid=60)[1].strip()


def _paa_main(repo: Path) -> dict[str, tuple[bytes, bool]]:
    """Mappens filer på main, som repoet kender den: indhold, og om filen kan køres. Henter ikke fra nettet."""
    def laes(ud: BinaryIO) -> dict[str, tuple[bytes, bool]]:
        filer = {}
        with tarfile.open(fileobj=ud, mode="r|") as tar:
            for post in tar:
                if post.isreg():
                    filer[post.name.removeprefix(KILDE + "/")] = (tar.extractfile(post).read(), bool(post.mode & 0o100))
        while ud.read(kopi.STYK):
            pass
        return filer

    try:
        return programmer.laes_fra("GIT", "git", "-C", str(repo), "archive", "--format=tar", MAIN, KILDE,
                                   env={"PATH": STI}, laeser=laes)
    except (tarfile.TarError, EOFError):
        raise Fejl("GIT", "mappen på main kan ikke læses") from None


def _summer(filer: Mapping[str, tuple[bytes, bool]]) -> dict[str, str]:
    return {navn: hashlib.sha256(indhold).hexdigest() for navn, (indhold, _) in filer.items()}


def udgave_afviger(app: Path) -> bool:
    """Den installerede udgave er ikke den på main, eller det kan ikke afgøres. Uden installation: falsk."""
    if not app.exists():
        return False
    try:
        version = json.loads((app / "VERSION").read_bytes())
        filer = version["filer"]
        return (filer != _summer(_paa_main(Path(version["repo"])))
                or any(kopi.sha_fil(app / navn)[0] != sha for navn, sha in filer.items()))
    except (Fejl, OSError, ValueError, KeyError, TypeError, AttributeError):
        return True


# --- launchd -----------------------------------------------------------------------------------------------------------
def _plist(app: Path, hjem: str, opgave: str, kommando: str, **egne) -> dict:
    log = str(app.parent / "log" / f"{opgave}.log")
    return {
        "Label": f"{ETIKET}.{opgave}",
        # Uden nøgleagenten: har SFTP-nøglen en adgangskode, skal proeve opdage det nu og ikke efter næste genstart.
        "ProgramArguments": ["/usr/bin/env", "-u", "SSH_AUTH_SOCK", "/bin/zsh", "-f", str(app / "sikkerhedskopi.zsh"), kommando],
        "EnvironmentVariables": {"HOME": hjem, "PATH": STI},
        "WorkingDirectory": "/", "StandardOutPath": log, "StandardErrorPath": log, "Umask": 0o077, **egne}


def plister(app: Path, hjem: str | None = None) -> dict[str, dict]:
    hjem = hjem or str(Path.home())
    return {p["Label"]: p for p in (
        _plist(app, hjem, "kopi", "ugentlig", StartCalendarInterval={"Weekday": 3, "Hour": 22, "Minute": 0}),
        _plist(app, hjem, "tjek", "tjek", RunAtLoad=True,
               StartCalendarInterval=[{"Hour": time_, "Minute": 0} for time_ in (9, 13, 17, 21)]))}


def _kraev_launchd(m: Miljoe) -> None:
    """Testtilstand må aldrig røre den rigtige launchd eller den rigtige hjemmemappe."""
    if m.test and (programmer.PROGRAMMER["launchctl"] == RIGTIGE["launchctl"]
                   or Path(m.arv["HOME"]).resolve() == Path(pwd.getpwuid(os.getuid()).pw_dir).resolve()):
        raise Fejl("IKKE_LOKAL", "launchd bruges ikke i testtilstand")


def _agenter(m: Miljoe) -> Path:
    return Path(m.arv["HOME"]) / "Library" / "LaunchAgents"


def _launchctl(m: Miljoe, *arg: str) -> int:
    return programmer.kald("LAUNCHD", "launchctl", *arg, env=m.arv, tid=60, tilladt=tuple(range(256)))[0]


def _ud(m: Miljoe, etiket: str) -> None:
    _launchctl(m, "bootout", f"gui/{os.getuid()}/{etiket}")  # en fejl betyder, at den ikke var indlæst


def _ind(m: Miljoe, fil: Path, plist: dict) -> None:
    fil.write_bytes(plistlib.dumps(plist))
    _ud(m, plist["Label"])
    for _ in range(10):  # launchd kan være lidt om at slippe den gamle
        if _launchctl(m, "bootstrap", f"gui/{os.getuid()}", str(fil)) == 0:
            return
        time.sleep(VENT)
    raise Fejl("LAUNCHD", "launchd vil ikke indlæse opgaven")


def _fjern(sti: Path) -> None:
    if sti.is_dir() and not sti.is_symlink():
        shutil.rmtree(sti)
    else:
        sti.unlink(missing_ok=True)


def _fjern_opgaver(m: Miljoe) -> None:
    for etiket in plister(m.rod / "app", m.arv["HOME"]):
        _ud(m, etiket)
        _fjern(_agenter(m) / f"{etiket}.plist")
    _fjern(m.rod / "app")


def _proev(m: Miljoe, app: Path) -> None:
    """Kører proeve fra den nye udgave gennem launchd, som hverken har terminalens stier eller en åben SSH-nøgle."""
    log = m.rod / "log" / "proeve.log"
    _ud(m, f"{ETIKET}.proeve")  # en gammel prøve må ikke svare for den nye
    log.unlink(missing_ok=True)
    slut = time.monotonic() + PROEVE_TID
    _ind(m, m.rod / "proeve.plist", _plist(app, m.arv["HOME"], "proeve", "proeve", RunAtLoad=True))
    while True:
        svar = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
        if re.search(r"^OK proeve\n", svar, re.M):
            return
        if stop := re.search(r"^STOP ([A-Z0-9_]+: .{1,300})\n", svar, re.M):
            raise Fejl("PROEVE", f"prøven gennem launchd mislykkedes, og intet er ændret: {stop[1]}")
        if time.monotonic() > slut:
            raise Fejl("PROEVE", f"prøven gennem launchd svarede ikke inden for {PROEVE_TID // 60} minutter; intet er ændret")
        time.sleep(VENT)


def _hovedmappe(repo: Path) -> Path:
    """Repoets hovedmappe. Et worktree bliver slettet, og så kan udgaven ikke længere sammenlignes med main."""
    git = (repo / _git(repo, "rev-parse", "--git-common-dir")).resolve()  # svaret kan være relativt
    if git.name != ".git":
        raise Fejl("GIT", "repoets hovedmappe kan ikke findes")
    return git.parent


def _byg(ny: Path, filer: Mapping[str, tuple[bytes, bool]], commit: str, hoved: Path) -> None:
    ny.mkdir(mode=0o700)
    for navn, (indhold, koerbar) in filer.items():
        (ny / navn).parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        (ny / navn).write_bytes(indhold)
        (ny / navn).chmod(0o700 if koerbar else 0o600)
    (ny / "VERSION").write_text(json.dumps({"commit": commit, "repo": str(hoved), "filer": _summer(filer)}, indent=1) + "\n")


def _byt_om(app: Path, ny: Path) -> None:
    gammel = app.with_name("app.gammel")
    _fjern(gammel)
    try:
        if app.exists():
            os.rename(app, gammel)
        os.rename(ny, app)
    except BaseException:
        if gammel.exists() and not app.exists():
            os.rename(gammel, app)
        raise
    _fjern(gammel)


def _filer_fra_main(repo: Path) -> dict[str, tuple[bytes, bool]]:
    """Det, der installeres. Mappen skal være ens med main, ellers er det en anden installer end den, der er set igennem."""
    try:
        filer = _paa_main(repo)
    except Fejl:
        raise Fejl("IKKE_MAIN", "kør installer fra repoet, når værktøjet er på main") from None
    mappe = repo / KILDE
    her = {p.relative_to(mappe).as_posix(): p.read_bytes() for p in mappe.rglob("*")
           if p.is_file() and p.parent.name != "__pycache__" and not p.name.startswith(".")}
    if not filer or her != {navn: indhold for navn, (indhold, _) in filer.items()}:
        raise Fejl("IKKE_MAIN", "mappen er ikke den samme som på main; hent main, og kør installer derfra")
    return filer


def installer(m: Miljoe, repo: Path) -> None:
    """Sætter de to opgaver op eller opdaterer dem.

    Den nye udgave bygges ved siden af og prøves gennem launchd, før den gamle røres: mislykkes prøven, kører den gamle videre.
    """
    _kraev_launchd(m)
    filer = _filer_fra_main(repo)
    commit, hoved = _git(repo, "rev-parse", MAIN), _hovedmappe(repo)
    for mappe in (m.rod, m.rod / "log"):
        mappe.mkdir(mode=0o700, parents=True, exist_ok=True)
    app, ny = m.rod / "app", m.rod / "app.ny"
    try:
        with programmer.afbrydelser():
            _fjern(ny)
            _byg(ny, filer, commit, hoved)
            _proev(m, ny)
            _ud(m, f"{ETIKET}.proeve")
            with laas(m):  # aldrig midt i en kopi
                _byt_om(app, ny)
    finally:  # uden for afbrydelser(): efter et signal kan der ellers ikke startes programmer
        _ud(m, f"{ETIKET}.proeve")
        _fjern(m.rod / "proeve.plist")
        _fjern(ny)
    try:
        with programmer.afbrydelser():
            _agenter(m).mkdir(parents=True, exist_ok=True)
            for etiket, plist in plister(app, m.arv["HOME"]).items():
                _ind(m, _agenter(m) / f"{etiket}.plist", plist)
    except BaseException:
        _fjern_opgaver(m)
        print("BEMÆRK FJERNET: den faste kørsel er ikke sat op", flush=True)
        raise


def afinstaller(m: Miljoe) -> None:
    """Fjerner opgaverne og den installerede udgave. Kopier og log røres ikke."""
    _kraev_launchd(m)
    with laas(m):  # aldrig midt i en kopi
        _fjern_opgaver(m)

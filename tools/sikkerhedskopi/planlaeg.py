"""Den faste rytme: launchd-opgaverne, det daglige tjek, beskederne på skærmen og installationen.

launchd kører en installeret udgave af mappen, aldrig repoet: hovedmappen kan stå på hvilken som helst gren. Udgaverne ligger
hver for sig i udgaver/, og app er en genvej til den, der er i brug, så skiftet sker i ét trin.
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
KOPI_TID = 6 * 3600  # sekunder til en automatisk kopi
SERVER_TID = 300  # sekunder til tjekkets egne spørgsmål til serveren
LAAS_TID = 10  # sekunder: installer holder låsen lidt endnu, når den starter tjekket
PROEVE_TID = 120  # sekunder til hele prøven gennem launchd
LAUNCHCTL_TID = 60
VENT, UD_FORSOEG = 1, 30  # sekunder mellem forsøg hos launchd, og hvor mange en afmelding får
DIALOG_FEJLEDE = "dialog-fejlede"  # i log/: vagten lægger den, når dens dialog ikke kunne vises; tjekket siger det og fjerner den
INSTALLATION = "installation"  # låsen, så der kun installeres én ad gangen; prøven skal selv kunne tage kopiens
MAKS_LOG, BEHOLD_LOG = 200_000, 100_000  # bytes
RIGTIGE = {"osascript": ["/usr/bin/osascript"], "launchctl": ["/bin/launchctl"]}  # bruges aldrig i testtilstand
STI = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
KAN_IKKE_STARTE = "Sikkerhedskopien kan ikke starte. Kør installer igen fra repoet."
# Ligger i selve plisten, så den virker, når udgaven eller Python mangler: opgaverne slutter kun med 0, når alt er i orden,
# eller de selv har sagt til. launchd stopper kun denne skal, så signalet gives videre, og oprydningen får lov at blive færdig.
VAGT = f"""p= stoppet=
trap 'stoppet=1; [ -z "$p" ] || kill -TERM "$p" 2>/dev/null' TERM INT HUP
if [ -x "$1" ]; then
  "$1" "$2" & p=$!
  while :; do wait "$p"; r=$?; kill -0 "$p" 2>/dev/null || break; done
  p=
else
  echo "STOP MANGLER: den installerede udgave kan ikke startes"; r=127
fi
if [ "$r" = 0 ] || [ -n "$stoppet" ] || [ "$2" = proeve ]; then exit "$r"; fi
t="{KAN_IKKE_STARTE}"
if [ -n "${{SIKKERHEDSKOPI_TEST+x}}${{SIKKERHEDSKOPI_ROD+x}}" ]; then echo "BEMÆRK DIALOG: $t"; else /usr/bin/osascript -e "display dialog \\"$t\\" with title \\"Sikkerhedskopi\\" buttons {{\\"OK\\"}} default button 1 with icon caution giving up after {DIALOG_TID}" >/dev/null 2>&1 || [ -n "$stoppet" ] || {{ echo "BEMÆRK DIALOG_FEJLEDE: 1"; touch "$3"; }}; fi
exit "$r"
"""


# --- beskeder ----------------------------------------------------------------------------------------------------------
class Skaerm:
    """Beskeder på Mac'ens skærm. Teksten gives som argument, så den aldrig kan blive til kode."""

    BESKED = ("on run a", "display notification (item 1 of a) with title (item 2 of a)", "end run")
    DIALOG = ("on run a", "try", "activate", "end try",  # ellers kan den ligge bag de andre vinduer
              'display dialog (item 1 of a) with title (item 2 of a) buttons {"OK"} default button 1 with icon caution '
              f"giving up after {DIALOG_TID}", "end run")

    def __init__(self, environ: Mapping[str, str], test: bool):
        self.fejlet = False  # noget kunne ikke vises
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
            self.fejlet = True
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
def laes_svar(m: Miljoe, nu: datetime) -> tuple[datetime, str | None] | None:
    try:
        svar = json.loads(kopi.svarfil(m).read_bytes())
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


def _ryd(m: Miljoe) -> None:
    _begraens_logge(m)
    kopi.ryd_arbejde(m)


def ryd(m: Miljoe) -> None:
    """Fjerner klartekst fra en dræbt kørsel. Kaldes, før opsætningen læses, så det også sker, når den mangler."""
    try:
        with laas(m):
            _ryd(m)
    except Fejl as e:  # tjek prøver selv igen og siger til
        print(f"BEMÆRK {e.kode}: {e.tekst}", flush=True)


def _spoerg_server(m: Miljoe, nu: datetime, ryd: bool, tid: float) -> tuple[dict[str, int], list[dict]] | None:
    """Filerne og de gyldige kvitteringer på serveren; None, når den ikke svarer inden for `tid` sekunder."""
    svar = None
    try:
        with programmer.afbrydelser(tid):
            fjern = Fjernlager(m)
            liste = fjern.liste() if fjern.findes() else {}  # før første kopi findes mappen ikke
            svar = liste, kopi.fjerne(m, fjern=fjern, liste=liste) if liste else []
            if ryd:
                kopi.ryd_midlertidige(fjern, liste, nu)
    except Fejl as e:
        if e.kode not in ("SFTP", "TID"):
            raise
        print(f"BEMÆRK SERVER: {e.kode}", flush=True)
    return svar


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


def _gammel_tekst(nu: datetime, nyeste: str | None, aarsag: str | None) -> str:
    """`aarsag` er None, når en anden kopi er i gang; så er den ikke mislykket endnu."""
    hvor = f"er {(nu - tid_for(nyeste)).days} dage gammel" if nyeste else "findes ikke"
    saa = f"Den nye lykkedes ikke: {aarsag}. Se" if aarsag else "En anden kørsel er i gang netop nu. Bliver den ikke færdig, så se"
    return f"En god sikkerhedskopi, der ligger begge steder, {hvor}. {saa} vejledningen."


def _i_uorden(galt: tuple[str, str]) -> str:
    return f"Den faste kørsel er ikke i orden: {galt[1]}. Kør installer igen fra repoet."


def _aeldre_end(nu: datetime, nyeste: str | None, graense: timedelta) -> bool:
    return nyeste is None or nu - tid_for(nyeste) > graense


def _nyeste(m: Miljoe, nu: datetime, o: Overblik, server_svarer: bool) -> tuple[str | None, datetime | None]:
    """Den nyeste gode kopi, og hvornår serveren sidst svarede, når den ikke gør det nu."""
    if server_svarer:
        return o.nyeste, None
    sidste = laes_svar(m, nu)
    return (sidste[1] if sidste[1] in o.her else None, sidste[0]) if sidste else (None, None)


def ugentlig(m: Miljoe, nu: datetime, koer_kopi: Callable[[], None], dialog: Callable[[str], None]) -> None:
    """Tager en kopi, medmindre en venter på et ja. En fejl er kalderens at sige til om, også om opgaverne; er låsen optaget, tager tjekket over.

    Det kan være netop tjekket, der hænger med låsen eller mangler, og så er der ikke andre end denne til at sige det.
    Alt står i ét vindue: et nyt ville først komme, når det forrige var lukket.
    """
    tekster, svar = [], _spoerg_server(m, nu, False, SERVER_TID)
    o = overblik(nu, kopi.lokale(m), svar[1] if svar else [])
    if afventer := _afventer(o, svar is not None):
        print("BEMÆRK IKKE_GODKENDT: 1", flush=True)
        tekster.append(_godkend_tekst(afventer))
    else:
        try:
            koer_kopi()
        except Fejl as e:
            if e.kode != "LAAST":
                raise
            print("BEMÆRK LAAST: en anden kørsel er i gang", flush=True)
            nyeste, _ = _nyeste(m, nu, o, svar is not None)
            if _aeldre_end(nu, nyeste, KOPI_GAMMEL):
                tekster.append(_gammel_tekst(nu, nyeste, None))
    if uorden := koersel_mangler(m):
        tekster.append(uorden)
    if tekster:
        dialog(" ".join(tekster))


def tjek(m: Miljoe, nu: datetime, koer_kopi: Callable[[], None], besked: Callable[[str], None],
         dialog: Callable[[str], None]) -> None:
    """Rydder rester, tager en kopi, når den nyeste er over 7 dage, og siger til. Dialogen er altid det sidste, for den venter.

    Låsen slippes, før kopien startes (den tager den selv), og før dialogen, så en ubesvaret dialog ikke spærrer.
    """
    rester, optaget, tid = None, False, SERVER_TID

    def spoerg(ryd: bool) -> tuple[dict[str, int], list[dict]] | None:
        nonlocal tid
        foer = time.monotonic()
        try:
            return _spoerg_server(m, nu, ryd, max(1, tid))  # en tid på 0 ville være ingen grænse
        finally:
            tid -= time.monotonic() - foer

    try:
        with laas(m, vent=LAAS_TID):
            try:
                _ryd(m)
            except Fejl as e:
                rester = e
            svar = spoerg(True)
            o = overblik(nu, kopi.lokale(m), svar[1] if svar else [])
            if svar:
                kopi.gem_svar(m, nu, o.nyeste)
    except Fejl as e:
        if e.kode != "LAAST":
            raise
        optaget = True  # ikke en fejl; men en kørsel, der hænger, må ikke gøre tjekket stumt
        print("BEMÆRK LAAST: en anden kørsel er i gang", flush=True)
        svar = spoerg(False)
        o = overblik(nu, kopi.lokale(m), svar[1] if svar else [])
    if rester:
        besked(f"{rester}. Slet mappen arbejde i ~/.private/sikkerhedskopi.")

    tekst = None
    nyeste, sidst = _nyeste(m, nu, o, svar is not None)
    if afventer := _afventer(o, svar is not None):
        tekst = _godkend_tekst(afventer)
    elif _aeldre_end(nu, nyeste, NY_KOPI):
        faerdig, aarsag = False, None
        if not optaget:
            try:
                koer_kopi()
                faerdig = True
            except Fejl as e:
                if e.kode == "AFBRUDT":  # Mac'en lukker, eller opgaven stoppes; næste tjek tager over
                    raise
                if e.kode != "LAAST":
                    aarsag = str(e)
                    besked(f"Kopien lykkedes ikke: {e}")
                    if sidst and nu - sidst > KOPI_GAMMEL:
                        besked(f"Serveren med kopierne har ikke svaret siden {sidst:%d.%m.%Y}.")
        if faerdig and svar:
            svar = spoerg(False)  # kopien kan have slettet gamle
        if not faerdig and _aeldre_end(nu, nyeste, KOPI_GAMMEL):
            tekst = _gammel_tekst(nu, nyeste, aarsag)

    if antal := _over_fristen(m, nu, svar[0] if svar else {}):
        besked(f"{antal} kopier er over 90 dage gamle og skulle have været slettet. Se vejledningen.")
    if galt := mangler(m):
        besked(_i_uorden(galt))
    if tabt := tabt_dialog(m):
        tekst = f"{tekst} {tabt}" if tekst else tabt
        (m.rod / "log" / DIALOG_FEJLEDE).unlink(missing_ok=True)  # kan denne heller ikke vises, lægger vagten den igen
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
def _plist(rod: Path, app: Path, hjem: str, opgave: str, kommando: str, log: str | None = None, **egne) -> dict:
    log = str(rod / "log" / f"{log or opgave}.log")
    return {
        "Label": f"{ETIKET}.{opgave}",
        # Uden nøgleagenten: har SFTP-nøglen en adgangskode, skal proeve opdage det nu og ikke efter næste genstart.
        "ProgramArguments": ["/usr/bin/env", "-u", "SSH_AUTH_SOCK", "/bin/sh", "-c", VAGT, "sikkerhedskopi",
                             str(app / "sikkerhedskopi.zsh"), kommando, str(rod / "log" / DIALOG_FEJLEDE)],
        "EnvironmentVariables": {"HOME": hjem, "PATH": STI},
        "WorkingDirectory": "/", "StandardOutPath": log, "StandardErrorPath": log, "Umask": 0o077, **egne}


def plister(rod: Path, hjem: str | None = None) -> dict[str, dict]:
    app, hjem = rod / "app", hjem or str(Path.home())
    return {p["Label"]: p for p in (
        _plist(rod, app, hjem, "kopi", "ugentlig", StartCalendarInterval={"Weekday": 3, "Hour": 22, "Minute": 0}),
        _plist(rod, app, hjem, "tjek", "tjek", RunAtLoad=True,
               StartCalendarInterval=[{"Hour": time_, "Minute": 0} for time_ in (9, 13, 17, 21)]))}


def _kraev_launchd(m: Miljoe) -> None:
    """Testtilstand må aldrig røre den rigtige launchd eller den rigtige hjemmemappe."""
    if m.test and (programmer.PROGRAMMER["launchctl"] == RIGTIGE["launchctl"]
                   or Path(m.arv["HOME"]).resolve() == Path(pwd.getpwuid(os.getuid()).pw_dir).resolve()):
        raise Fejl("IKKE_LOKAL", "launchd bruges ikke i testtilstand")


def _agenter(m: Miljoe) -> Path:
    return Path(m.arv["HOME"]) / "Library" / "LaunchAgents"


def _agentfiler(m: Miljoe) -> dict[Path, dict]:
    return {_agenter(m) / f"{etiket}.plist": plist for etiket, plist in plister(m.rod, m.arv["HOME"]).items()}


def _launchctl(m: Miljoe, *arg: str) -> int:
    return programmer.kald("LAUNCHD", "launchctl", *arg, env=m.arv, tid=LAUNCHCTL_TID, tilladt=tuple(range(256)))[0]


def _indlaest(m: Miljoe, etiket: str) -> bool:
    """Falsk, kun når launchd svarer, men ikke kender opgaven. Ellers kunne et tavst launchd ligne en afmeldt opgave."""
    domaene = f"gui/{os.getuid()}"
    if _launchctl(m, "print", f"{domaene}/{etiket}") == 0:
        return True
    if _launchctl(m, "print", domaene) != 0:
        raise Fejl("LAUNCHD", "launchd svarer ikke")
    return False


def _ud(m: Miljoe, etiket: str) -> None:
    if not _indlaest(m, etiket):
        return
    _launchctl(m, "bootout", f"gui/{os.getuid()}/{etiket}")
    for _ in range(UD_FORSOEG):  # en opgave, der kører, får tid til at rydde op
        if not _indlaest(m, etiket):
            return
        time.sleep(VENT)
    raise Fejl("LAUNCHD", "launchd vil ikke afmelde opgaven")


def _ind(m: Miljoe, fil: Path, indhold: bytes) -> None:
    """Lægger filen og indlæser opgaven, der har filens navn.

    Den gamle afmeldes først. Så er filen altid den, launchd har indlæst, og bliver det afbrudt, ser et nyt installer, hvad der mangler.
    """
    _ud(m, fil.stem)
    ny = fil.with_name(f".{fil.name}.ny")
    ny.write_bytes(indhold)
    os.replace(ny, fil)
    for _ in range(10):  # launchd kan være lidt om at slippe den gamle
        if _launchctl(m, "bootstrap", f"gui/{os.getuid()}", str(fil)) == 0 and _indlaest(m, fil.stem):
            return
        time.sleep(VENT)
    raise Fejl("LAUNCHD", "launchd vil ikke indlæse opgaven")


def mangler(m: Miljoe) -> tuple[str, str] | None:
    """(kode, tekst) om det, der er galt med den faste kørsel; None, når den er i orden eller slet ikke er sat op."""
    app, filer = m.rod / "app", _agentfiler(m)
    if not os.path.lexists(app) and not any(f.exists() for f in filer):
        return None
    if not app.exists():
        return "FAST_KOERSEL", "den installerede udgave er væk"
    try:  # før udgaven: en ny udgave på main må ikke skjule, at en opgave mangler
        _kraev_launchd(m)
        if not all(f.exists() and _indlaest(m, f.stem) for f in filer):
            return "FAST_KOERSEL", "launchd har ikke begge opgaver"
    except Fejl as e:
        return "FAST_KOERSEL", f"det kan ikke ses, om den er slået til ({e.tekst})"
    if udgave_afviger(app):
        return "GAMMEL_UDGAVE", "den bruger ikke samme udgave som main, eller den er skadet"
    return None


def koersel_mangler(m: Miljoe) -> str | None:
    """Teksten til skærmen, når opgaverne eller udgaven er væk. En gammel udgave siger tjekket til om, og det er der så."""
    galt = mangler(m)
    return _i_uorden(galt) if galt and galt[0] == "FAST_KOERSEL" else None


def tabt_dialog(m: Miljoe) -> str | None:
    fil = m.rod / "log" / DIALOG_FEJLEDE
    if not fil.exists():
        return None
    return (f"Den {datetime.fromtimestamp(fil.stat().st_mtime):%d.%m.%Y} kunne sikkerhedskopien ikke starte, og advarslen kunne ikke vises. "
            "Se vejledningen.")


def _kraev_egen_app(m: Miljoe) -> None:
    """app er altid en genvej, vi selv har lavet. Er den noget andet, er det ikke vores at erstatte eller slette."""
    app = m.rod / "app"
    if os.path.lexists(app) and not (app.is_symlink() and Path(os.readlink(app)).parent == Path("udgaver")):
        raise Fejl("APP", "app i sikkerhedskopiens mappe er ikke lavet af installer; flyt den væk, og kør kommandoen igen")


def _fjern(sti: Path) -> None:
    if sti.is_dir() and not sti.is_symlink():
        shutil.rmtree(sti)
    else:
        sti.unlink(missing_ok=True)


def _hver_for_sig(*trin: Callable[[], object]) -> None:
    """Oprydning: ét trin, der fejler, må hverken stoppe de andre eller skjule den fejl, der var årsagen."""
    for handling in trin:
        try:
            handling()
        except (Fejl, OSError) as e:
            print(f"BEMÆRK OPRYDNING: {e.kode if isinstance(e, Fejl) else type(e).__name__}", flush=True)


def _i_brug(m: Miljoe) -> str | None:
    app = m.rod / "app"
    return Path(os.readlink(app)).name if app.is_symlink() else None


def _ryd_udgaver(m: Miljoe, forrige: str | None) -> None:
    """Beholder den, app peger på, og `forrige` til næste installation: en kørsel, der er i gang, læser stadig i den."""
    behold = {_i_brug(m), forrige}
    for mappe in (m.rod / "udgaver").iterdir():
        if mappe.name not in behold:
            _fjern(mappe)


def _proev(m: Miljoe, app: Path) -> None:
    """Kører proeve fra den nye udgave gennem launchd, som hverken har terminalens stier eller en åben SSH-nøgle."""
    for gammel in (m.rod / "log").glob("proeve*.log"):
        gammel.unlink()
    navn = f"proeve-{app.name}"  # nyt hver gang, så en gammel prøve ikke kan svare for den nye
    log = m.rod / "log" / f"{navn}.log"
    plist = _plist(m.rod, app, m.arv["HOME"], "proeve", "proeve", navn, RunAtLoad=True)
    try:
        with programmer.afbrydelser(PROEVE_TID):
            _ind(m, m.rod / f"{plist['Label']}.plist", plistlib.dumps(plist))
            while True:
                svar = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
                if re.search(r"^OK proeve\n", svar, re.M):
                    return
                if stop := re.search(r"^STOP ([A-Z0-9_]+: .{1,300})\n", svar, re.M):
                    raise Fejl("PROEVE", f"prøven gennem launchd mislykkedes, og intet er ændret: {stop[1]}")
                time.sleep(VENT)
    except Fejl as e:
        if e.kode != "TID":
            raise
        raise Fejl("PROEVE", f"prøven gennem launchd svarede ikke inden for {PROEVE_TID // 60} minutter; intet er ændret") from None


def _hovedmappe(repo: Path) -> Path:
    """Repoets hovedmappe. Et worktree bliver slettet, og så kan udgaven ikke længere sammenlignes med main."""
    git = (repo / _git(repo, "rev-parse", "--git-common-dir")).resolve()  # svaret kan være relativt
    if git.name != ".git":
        raise Fejl("GIT", "repoets hovedmappe kan ikke findes")
    return git.parent


def _byg(ny: Path, filer: Mapping[str, tuple[bytes, bool]], commit: str, hoved: Path) -> None:
    for navn, (indhold, koerbar) in filer.items():
        (ny / navn).parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        (ny / navn).write_bytes(indhold)
        (ny / navn).chmod(0o700 if koerbar else 0o600)
    (ny / "VERSION").write_text(json.dumps({"commit": commit, "repo": str(hoved), "filer": _summer(filer)}, indent=1) + "\n")


def _peg(app: Path, udgave: str) -> None:
    ny = app.with_name("app.ny")
    ny.unlink(missing_ok=True)
    ny.symlink_to(Path("udgaver") / udgave)
    os.replace(ny, app)


def _begge_indlaest(m: Miljoe) -> bool:
    try:
        return all(_indlaest(m, f.stem) for f in _agentfiler(m))
    except Fejl:
        return False


def _tilbage(m: Miljoe, fil: Path, gammel: bytes | None) -> None:
    if gammel is None:
        _ud(m, fil.stem)
        _fjern(fil)
    elif not (fil.exists() and fil.read_bytes() == gammel and _indlaest(m, fil.stem)):  # den nåede måske aldrig at blive afmeldt
        _ind(m, fil, gammel)


def _tag_i_brug(m: Miljoe, udgave: str) -> None:
    """Skifter til udgaven og indlæser de opgaver, der er ændret eller ikke er indlæst. Vil launchd ikke, skiftes der tilbage."""
    app, roert = m.rod / "app", {}
    foer = _i_brug(m)
    try:
        _peg(app, udgave)
        _agenter(m).mkdir(parents=True, exist_ok=True)
        for fil, plist in _agentfiler(m).items():
            gammel, ny = fil.read_bytes() if fil.exists() else None, plistlib.dumps(plist)
            if gammel != ny or not _indlaest(m, fil.stem):
                roert[fil] = gammel
                _ind(m, fil, ny)
    except (Fejl, OSError):
        if foer is None:
            _hver_for_sig(*(lambda f=f: (_ud(m, f.stem), _fjern(f)) for f in roert), lambda: app.unlink(missing_ok=True))
            print("BEMÆRK FJERNET: den faste kørsel er ikke sat op", flush=True)
        else:
            if (hel := (m.rod / "udgaver" / foer).exists()):
                _hver_for_sig(lambda: _peg(app, foer))
            _hver_for_sig(*(lambda f=f, g=g: _tilbage(m, f, g) for f, g in roert.items()))
            if hel and _i_brug(m) == foer and _begge_indlaest(m):
                print("BEMÆRK UAENDRET: den forrige udgave er i brug igen, og begge opgaver er slået til", flush=True)
            else:
                print("BEMÆRK STOPPET: den faste kørsel er helt eller delvist stoppet, og du får måske ingen besked om det; "
                      "genstart Mac'en, og kør installer igen", flush=True)
        raise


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

    Den nye udgave prøves gennem launchd, før den tages i brug. Hvor end det afbrydes, peger app på en hel udgave, og et nyt
    installer gør resten færdigt.
    """
    _kraev_launchd(m)
    filer = _filer_fra_main(repo)
    commit, hoved = _git(repo, "rev-parse", MAIN), _hovedmappe(repo)
    with laas(m, INSTALLATION):
        for mappe in (m.rod / "log", m.rod / "udgaver"):
            mappe.mkdir(mode=0o700, exist_ok=True)
        _kraev_egen_app(m)
        forrige = _i_brug(m)
        try:
            with programmer.afbrydelser():
                ny = Path(tempfile.mkdtemp(dir=m.rod / "udgaver", prefix=f"{commit[:12]}-"))
                _byg(ny, filer, commit, hoved)
                _proev(m, ny)
                with laas(m), programmer.uafbrudt():  # aldrig midt i en kopi
                    _tag_i_brug(m, ny.name)
        finally:  # uden for afbrydelser(): efter et signal kan der ellers ikke startes programmer
            proeve = f"{ETIKET}.proeve"
            _hver_for_sig(lambda: _ud(m, proeve), lambda: _fjern(m.rod / f"{proeve}.plist"), lambda: _ryd_udgaver(m, forrige))


def afinstaller(m: Miljoe) -> None:
    """Fjerner opgaverne og den installerede udgave. Kopier og log røres ikke. Kan køres igen, hvis launchd ikke vil."""
    _kraev_launchd(m)
    with laas(m, INSTALLATION), laas(m):  # aldrig midt i en kopi
        fejl = None
        for fil in (*_agentfiler(m), m.rod / f"{ETIKET}.proeve.plist"):
            try:
                _ud(m, fil.stem)
                _fjern(fil)  # først når opgaven beviseligt er væk
            except Fejl as e:
                fejl = fejl or e
        if fejl:  # det, der stadig kører, skal have sin udgave
            raise fejl
        _kraev_egen_app(m)
        (m.rod / "log" / DIALOG_FEJLEDE).unlink(missing_ok=True)
        for navn in ("app", "app.ny", "udgaver"):
            _fjern(m.rod / navn)

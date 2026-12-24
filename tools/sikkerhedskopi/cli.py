"""Kommandoerne: kopi, status, godkend <navn>, udpak <navn> <mappe>, kraev-frisk, installer og afinstaller.

launchd og installer kalder desuden ugentlig, tjek og proeve. ugentlig og tjek siger også til på skærmen, når noget fejler.

Slutkode 0 = i orden, 1 = stoppet (STOP KODE: …), 2 = forkert brug. Udskriften rummer kun navne på kopier, tal, hashes,
koder og de mapper, brugeren selv har nævnt.
"""
from __future__ import annotations

import errno
import json
import os
import re
import shlex
import sys
import tarfile
import tempfile
from contextlib import suppress
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import BinaryIO, Mapping

sys.path.insert(0, str(Path(__file__).resolve().parent))  # python -I lægger ikke selv mappen i stien
import kopi  # noqa: E402
import miljoe  # noqa: E402
import planlaeg  # noqa: E402
import programmer  # noqa: E402
from fjernlager import Fjernlager, midlertidigt, tolk  # noqa: E402
from miljoe import Fejl, Miljoe  # noqa: E402
from planlaeg import er_god as _god, tid_for as _tid  # noqa: E402

FRISK = timedelta(hours=12)  # kraev-frisk
BRUG = ("brug: sikkerhedskopi.zsh kopi | status | godkend <navn> | udpak <navn> <mappe> | kraev-frisk | installer | "
        "afinstaller")


def _kontroller_navn(navn: str) -> None:
    t = tolk(navn)
    if not t or t[1] != "kopi":
        raise Fejl("UKENDT_KOPI", "navnet er ikke navnet på en kopi")


def _efter_navn(kvitteringer: list[dict]) -> dict[str, dict]:
    return {k["navn"]: k for k in kvitteringer}


def _overblik(nu: datetime, lokalt: list[dict], server: list[dict]) -> planlaeg.Overblik:
    o = planlaeg.overblik(nu, lokalt, server)
    if o.fremtidige:
        print(f"BEMÆRK KOPI_FREMTID: {o.fremtidige}")
    return o


# --- kopi --------------------------------------------------------------------------------------------------------------
def _kopi(m: Miljoe, nu: datetime, begyndt: float, graense: float | None = None) -> None:
    navn = kopi.kopi_navn(nu)
    vejledning = f"er tallene rigtige, så kør: sikkerhedskopi.zsh godkend {navn}"
    try:
        k = kopi.koer(m, nu, begyndt, graense)
    except Fejl as e:
        if e.kode == "FALD":
            raise Fejl(e.kode, f"{e.tekst}; {vejledning}") from None
        raise
    if not k["rimelig"]:
        raise Fejl("IKKE_RIMELIG", f"{navn} er gemt, men tallene kan ikke sammenlignes; {vejledning}")
    print(f"OK kopi: {navn} kontrolleret begge steder")
    kopi.vis_tal(k)
    print(f"ANTAL bytes {k['bytes']}")
    print(f"OK sha256: {k['sha256']}")


# --- status ------------------------------------------------------------------------------------------------------------
def _status(m: Miljoe, nu: datetime) -> int:
    if galt := planlaeg.mangler(m):
        print(f"BEMÆRK {galt[0]}: den faste kørsel er ikke i orden: {galt[1]}; kør installer igen")
    if tabt := planlaeg.tabt_dialog(m):
        print(f"BEMÆRK DIALOG_FEJLEDE: {tabt}")
    ugyldige_her, ugyldige_der = {}, {}
    lokale = kopi.lokale(m, ugyldige_her)
    try:
        # Før første kopi findes mappen ikke; det er en tom server, ikke en server, der ikke svarer.
        fjerne = kopi.fjerne(m, ugyldige_der) if Fjernlager(m).findes() else []
    except Fejl as e:
        print(f"ANTAL lokalt {len(_overblik(nu, lokale, []).her)}")
        print(f"BEMÆRK SERVER: {e.kode}")
        return 1
    if ugyldige := len(ugyldige_her) + len(ugyldige_der):
        print(f"BEMÆRK KVITTERING_UGYLDIG: {ugyldige}")
    o = _overblik(nu, lokale, fjerne)
    lokalt, server, her, der, nyeste = o.lokalt, o.server, o.her, o.der, o.nyeste
    efter = [n for n in her | der if not nyeste or _tid(n) > _tid(nyeste)]  # gode, men kun ét sted
    # Ikke godkendt læses af kvitteringen: en forkert størrelse gør også en kopi ikke-god.
    alle = {**server, **lokalt}
    afventer = sorted(n for n, k in alle.items()
                      if not (k["rimelig"] or k["godkendt"]) and (not nyeste or _tid(n) > _tid(nyeste)))
    # Godkendt ifølge en kvittering, men ikke god noget sted: kopien mangler eller har en forkert størrelse.
    oedelagte = {n for s in (lokalt, server) for n, k in s.items()
                 if (k["rimelig"] or k["godkendt"]) and n not in her | der and (not nyeste or _tid(n) > _tid(nyeste))}
    if nyeste:
        print(f"OK nyeste: {nyeste} ({max(0, (nu - _tid(nyeste)).days)} dage gammel)")
    if her or der:
        print(f"ANTAL lokalt {len(her)}")
        print(f"ANTAL server {len(der)}")
    if efter:
        print(f"BEMÆRK KUN_ET_STED: {len(efter)}")
    for navn in afventer:
        print(f"BEMÆRK IKKE_GODKENDT: {navn}")
    if oedelagte:
        print(f"BEMÆRK KOPI_OEDELAGT: {len(oedelagte)}")
    if not nyeste:
        if efter:
            raise Fejl("KUN_ET_STED", "ingen god kopi findes begge steder")
        raise Fejl("INGEN_KOPI", "der er ingen god kopi")
    if nu - _tid(nyeste) > planlaeg.KOPI_GAMMEL:
        print(f"BEMÆRK KOPI_GAMMEL: {(nu - _tid(nyeste)).days} dage")
    mangler = lokalt[nyeste].get("mangler_i_storage")
    if type(mangler) is int and mangler > 0:
        print(f"BEMÆRK MANGLER_I_STORAGE: {mangler}")
    return 0


# --- godkend -----------------------------------------------------------------------------------------------------------
def _uden(k: dict, *felter: str) -> dict:
    return {n: x for n, x in k.items() if n not in ("bytes_fundet", *felter)}


def _godkend(m: Miljoe, nu: datetime, navn: str) -> None:
    _kontroller_navn(navn)
    kvit = navn + ".json"
    with miljoe.laas(m), programmer.afbrydelser():
        fjern, ugyldige = Fjernlager(m), {}
        lokalt, server = _efter_navn(kopi.lokale(m, ugyldige)), _efter_navn(kopi.fjerne(m, ugyldige))
        if navn not in lokalt and navn not in server and navn not in ugyldige:
            raise Fejl("UKENDT_KOPI", "der er ingen kopi med det navn")
        # Mangler serverens kvittering helt, fx efter en afbrudt godkendelse, genskabes den ud fra den lokale.
        liste = fjern.liste() if navn in lokalt and navn not in server else {}
        genskab = navn in liste and kvit not in liste
        if genskab:
            server[navn] = {**lokalt[navn], "bytes_fundet": liste[navn]}
        if navn not in lokalt or navn not in server:
            raise Fejl("KVITTERING", "kvitteringen mangler eller er ugyldig mindst ét sted")
        her, der = lokalt[navn], server[navn]
        if any(k["bytes_fundet"] != k["bytes"] for k in (her, der)):
            raise Fejl("STOERRELSE", "kopien mangler eller har en forkert størrelse")
        if _uden(her, "godkendt", "segl") != _uden(der, "godkendt", "segl"):
            raise Fejl("KVITTERING_AFVIGER", "de to kvitteringer er ikke ens")
        if _god(her) and _god(der) and not genskab:
            print(f"OK godkend: {navn} var allerede god; intet er ændret")
            return

        gode = {n: k for samling in (lokalt, server) for n, k in samling.items() if _god(k) and _tid(n) < _tid(navn)}
        kopi.vis_tal(her, gode[max(gode, key=_tid)] if gode else None)

        ny = _uden(her)
        if not _god(her):
            ny["godkendt"] = True
            ny["segl"] = kopi.segl(m.age_noeglefil, ny)
        tekst = kopi.kvittering_tekst(ny)
        mappe = m.rod / "kopier"
        mappe.mkdir(mode=0o700, exist_ok=True)
        fd, midlertidig = tempfile.mkstemp(prefix=".godkend-", dir=mappe)
        fil = Path(midlertidig)
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(tekst)
            kopi.paa_disken(fil)
            if genskab or not _god(der):  # serveren først
                fjern.send(fil, midlertidigt(kvit))
                fjern.erstat_kvittering(navn, len(tekst))
            if not _god(her):
                os.replace(fil, mappe / kvit)
                kopi.paa_disken(mappe)
        finally:
            fil.unlink(missing_ok=True)
    print(f"OK godkend: {navn} er godkendt begge steder")


# --- udpak -------------------------------------------------------------------------------------------------------------
_PAKKENAVN = re.compile(rf"db\.dump|indhold\.json|filer/{kopi.BOETTE}/[0-9]+")


def _ny_mappe(m: Miljoe, angivet: str) -> Path:
    """Den opløste mappe, når den må bruges til ukrypterede data."""
    mappe = Path(angivet).resolve()
    if any(os.path.lexists(p / ".git") for p in (mappe, *mappe.parents)):  # .git er en fil i et worktree
        raise Fejl("MAPPE_I_REPO", "mappen ligger i et git-repo")
    rod = [d.casefold() for d in m.rod.resolve().parts]  # macOS skelner ikke store og små
    if [d.casefold() for d in mappe.parts][:len(rod)] == rod:
        raise Fejl("MAPPE_I_ROD", "mappen ligger i sikkerhedskopiens egen mappe")
    if mappe.exists() and (not mappe.is_dir() or any(mappe.iterdir())):
        raise Fejl("MAPPE_IKKE_TOM", "mappen skal være tom eller ikke findes")
    return mappe


def _udpak_kvittering(m: Miljoe, navn: str, paa_serveren: bool) -> dict:
    """Den lokale kvittering gælder; serverens bruges kun, når der ingen gyldig lokal er (ny Mac)."""
    ugyldige: dict[str, bool] = {}
    her, der = _efter_navn(kopi.lokale(m, ugyldige)).get(navn), None
    try:
        der = _efter_navn(kopi.fjerne(m, ugyldige)).get(navn)
    except Fejl as e:
        if her is None or paa_serveren:
            raise
        print(f"BEMÆRK SERVER: {e.kode}")  # kopien og kvitteringen på maskinen er nok til at pakke ud
    if her and der and (her.get("sha256"), her["bytes"]) != (der.get("sha256"), der["bytes"]):
        raise Fejl("KVITTERING_UENIG", "de to kvitteringer har hver sin sha256 eller størrelse")
    if her:
        return her
    if der is None and ugyldige.get(navn):
        raise Fejl("KVITTERING_FALSK", "kvitteringens segl passer ikke til nøglefilen; brug ikke kopien")
    if der is None:
        raise Fejl("UKENDT_KOPI", "der er ingen gyldig kvittering til en kopi med det navn")
    print("BEMÆRK KUN_SERVERENS_KVITTERING: 1")
    return der


def _opret(sti: Path, skrevet: list[Path], opret):
    """Noterer stien, før den oprettes, så et signal ikke kan efterlade noget uset. Fandtes den, er den ikke vores."""
    skrevet.append(sti)
    try:
        return opret(sti)
    except OSError:
        skrevet.pop()
        raise


def _opret_mappe(sti: Path, skrevet: list[Path]) -> None:
    """Som mkdir, men en mappe fra samme udpakning genbruges: på en Mac-disk er bøtterne Media og media samme mappe."""
    try:
        _opret(sti, skrevet, lambda s: s.mkdir(mode=0o700))
    except FileExistsError:
        fundet = os.lstat(sti)  # en genvej har sit eget nummer og passer derfor ikke
        if not any(os.path.samestat(fundet, os.lstat(vores)) for vores in skrevet if os.path.lexists(vores)):
            raise


def _pak_ud(ud: BinaryIO, mappe: Path, navn: str, skrevet: list[Path]) -> None:
    """Skriver pakkens filer i mappen og holder dem op mod pakkens indholdsliste, der skal være kopien `navn`s."""
    fundet: dict[str, tuple[str, int] | None] = {}
    try:
        with tarfile.open(fileobj=ud, mode="r|") as tar:
            for post in tar:
                if not post.isreg() or post.name in fundet or not _PAKKENAVN.fullmatch(post.name):
                    raise ValueError
                maal = mappe / post.name
                for del_ in reversed(maal.relative_to(mappe).parents[:-1]):
                    if mappe / del_ not in skrevet:
                        _opret_mappe(mappe / del_, skrevet)
                flag = os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW
                fd = _opret(maal, skrevet, lambda s: os.open(s, flag, 0o600))
                with os.fdopen(fd, "wb") as f:
                    ind, stroem = tar.extractfile(post), kopi.Sum(f)
                    while b := ind.read(kopi.STYK):
                        stroem.write(b)
                    fundet[post.name] = (stroem.hex(), post.size)
        while ud.read(kopi.STYK):  # programmet skal nå at slutte, før slutkoden kontrolleres
            pass
        indhold = json.loads((mappe / "indhold.json").read_bytes())
        if indhold["navn"] != navn or datetime.fromisoformat(indhold["tid"]) != _tid(navn):
            raise ValueError  # en ægte pakke, men til en anden kopi
        ventet = kopi.ventede_filer(indhold)
        fundet["indhold.json"] = None  # listen har ingen sum af sig selv; mangler den, fejler læsningen ovenfor
        if fundet != ventet:
            raise ValueError
    except (ValueError, KeyError, TypeError, AttributeError, RecursionError, FileNotFoundError, FileExistsError,
            NotADirectoryError, tarfile.TarError, EOFError):  # teksten kan rumme data og gives ikke videre
        raise Fejl("PAKKE", "pakken rummer ikke det, den skal") from None


def _fjern_hvis_tom(mappe: Path) -> None:
    try:
        mappe.rmdir()
    except OSError as e:
        if e.errno not in (errno.ENOTEMPTY, errno.EEXIST, errno.ENOENT):
            raise


def _fjern_udpakket(mappe: Path, skrevet: list[Path], oprettet: bool) -> None:
    """Fjerner kun det, udpak selv har oprettet; andres filer bliver liggende. Kan kaldes igen."""
    for sti in reversed(skrevet):
        if sti.is_dir() and not sti.is_symlink():
            _fjern_hvis_tom(sti)
        else:
            sti.unlink(missing_ok=True)
    if oprettet:
        _fjern_hvis_tom(mappe)


def _samme_mappe(mappe: Path, foer: os.stat_result) -> bool:
    try:
        return os.path.samestat(os.lstat(mappe), foer)
    except OSError:
        return False


def _udpak(m: Miljoe, nu: datetime, navn: str, angivet: str) -> None:
    _kontroller_navn(navn)
    mappe = _ny_mappe(m, angivet)
    lokal = m.rod / "kopier" / navn
    paa_serveren = not lokal.is_file()
    faerdig = False
    try:
        with programmer.afbrydelser():
            k = _udpak_kvittering(m, navn, paa_serveren)
            try:
                mappe.mkdir(mode=0o700)
                oprettet = True
            except FileExistsError:
                oprettet = False
            if any(mappe.iterdir()):  # noget er kommet til siden første kontrol
                raise Fejl("MAPPE_IKKE_TOM", "mappen skal være tom eller ikke findes")
            vores = os.lstat(mappe)
            skrevet: list[Path] = []

            def ryd() -> None:
                programmer.afslut()  # fra nu af må et signal ikke afbryde oprydningen
                try:
                    if skrevet and not _samme_mappe(mappe, vores):  # det skrevne er et andet sted, og det her er ikke vores
                        raise OSError
                    _fjern_udpakket(mappe, skrevet, oprettet)
                except OSError:
                    raise Fejl("RESTER", f"ukrypterede filer kan ligge i {mappe}, eller hvor den er flyttet hen; slet dem") from None
                skrevet.clear()  # ryd() kaldes to gange og må svare det samme

            try:
                try:
                    mappe.chmod(0o700)
                    kopi.undtag_fra_time_machine(m, mappe)
                    if paa_serveren:
                        lokal = mappe / midlertidigt(navn)
                        if os.path.lexists(lokal):
                            raise Fejl("MAPPE_IKKE_TOM", "mappen skal være tom eller ikke findes")
                        skrevet.append(lokal)
                        Fjernlager(m).hent(navn, lokal)
                    if kopi.sha_fil(lokal) != (k.get("sha256"), k["bytes"]):
                        raise Fejl("KOPI_AENDRET", "kopiens størrelse eller sha256 passer ikke med kvitteringen")
                    with tempfile.TemporaryDirectory() as fejlmappe:  # til age's stderr, uden for den udpakkede mappe
                        programmer.laes_fra("OPLAASNING", "age", "-d", "-i", str(m.age_noeglefil), str(lokal), env=m.arv,
                                            mappe=Path(fejlmappe), laeser=lambda ud: _pak_ud(ud, mappe, navn, skrevet))
                    if paa_serveren:
                        lokal.unlink()
                    faerdig = True
                finally:
                    if not faerdig:
                        ryd()
            except BaseException:  # et signal kan ramme, lige før afslut() lukker for dem; det kan kun ske én gang
                if not faerdig:
                    ryd()
                raise
            print(f"OK udpak: {navn} er pakket ud i {mappe}")
            print(f"BEMÆRK UKRYPTERET: slet mappen bagefter med: rm -rf {shlex.quote(str(mappe))}")
            sys.stdout.flush()
    except (programmer.Afbrudt, KeyboardInterrupt, OSError):  # signal, eller de sidste linjer kan ikke skrives
        if not faerdig:
            raise
        raise Fejl("RESTER", f"udpakningen sluttede ikke rigtigt; ukrypterede filer ligger i {mappe}; slet den") from None


# --- kraev-frisk -------------------------------------------------------------------------------------------------------
def _kraev_frisk(m: Miljoe, nu: datetime, begyndt: float) -> None:
    kopi.kontroller_ur(m, nu, begyndt)
    o = _overblik(nu, kopi.lokale(m), kopi.fjerne(m))
    lokalt, server = o.lokalt, o.server
    if not lokalt and not server:
        raise Fejl("INGEN_KOPI", "der er ingen kopi")
    navn = max([*lokalt, *server], key=_tid)  # den nyeste, god eller ej
    her, der = lokalt.get(navn), server.get(navn)
    kvitteringer = [k for k in (her, der) if k]
    if not any(k["rimelig"] or k["godkendt"] for k in kvitteringer):
        raise Fejl("INGEN_KOPI", f"den nyeste kopi {navn} er ikke godkendt; tag en ny, eller se på den og godkend den")
    gode = [_god(k) for k in kvitteringer]
    if not any(gode):
        raise Fejl("KOPI_AENDRET", "den nyeste kopi mangler eller har en forkert størrelse")
    if gode != [True, True]:
        raise Fejl("KUN_ET_STED", "den nyeste kopi er ikke god begge steder")
    if her.get("sha256") != der.get("sha256"):
        raise Fejl("KOPI_AENDRET", "de to kvitteringer har hver sin sha256")
    if nu - _tid(navn) > FRISK:
        raise Fejl("KOPI_GAMMEL", "den nyeste kopi er over 12 timer gammel; tag en ny")
    antal = her.get("antal")
    if not isinstance(antal, dict) or any(antal.get(n) != x for n, x in kopi.antal_nu(m).items()):
        raise Fejl("KOPI_NYE_DATA", "der er gemt ændringer siden kopien; tag en ny")
    sti = m.rod / "kopier" / navn
    sha = kopi.sha_fil(sti)[0]
    if sha != her.get("sha256"):
        raise Fejl("KOPI_AENDRET", "den lokale kopi har en anden sha256 end kvitteringen")
    print(f"OK kopi_frisk: {sti}")
    print(f"OK kopi_sha256: {sha}")


# --- den faste rytme --------------------------------------------------------------------------------------------------
def _start(nu: datetime, hvad: str) -> None:
    print(f"BEMÆRK START: {hvad} {nu:%Y-%m-%dT%H:%M:%SZ}", flush=True)  # loggen har ellers ingen tider


def _ugentlig(m: Miljoe, nu: datetime, begyndt: float, skaerm: planlaeg.Skaerm) -> None:
    _start(nu, "ugentlig")
    with programmer.afbrydelser():  # ellers bliver en dialog stående, når opgaven stoppes
        planlaeg.ugentlig(m, nu, lambda: _kopi(m, nu, begyndt, planlaeg.KOPI_TID), skaerm.dialog)


def _tjek(m: Miljoe, nu: datetime, begyndt: float, environ: Mapping[str, str], skaerm: planlaeg.Skaerm) -> None:
    """`m` er kun roden. Mangler indstillingerne til database og Storage, er det kopien, der fejler, ikke tjekket."""
    _start(nu, "tjek")
    with programmer.afbrydelser():
        planlaeg.ryd(m)
        m = miljoe.laes(environ, kun_kopier=True)
        planlaeg.tjek(m, nu, lambda: _kopi(miljoe.laes(environ), nu, begyndt, planlaeg.KOPI_TID), skaerm.besked, skaerm.dialog)
    print("OK tjek")


def _proeve(m: Miljoe, nu: datetime, begyndt: float, skaerm: planlaeg.Skaerm) -> None:
    _start(nu, "proeve")
    try:
        kopi.proev(m, nu, begyndt)
    except Fejl as e:
        if e.kode == "SFTP" and "login blev afvist" in e.tekst:
            raise Fejl("SFTP_NOEGLE", "serveren afviste login; den faste kørsel kan ikke taste en adgangskode, så SFTP-nøglen "
                                      "skal kunne bruges uden") from None
        raise
    skaerm.vis(skaerm.BESKED, "Prøve: beskeder fra sikkerhedskopien virker.")
    print("OK proeve")


def _installer(m: Miljoe, nu: datetime) -> None:
    planlaeg.installer(m, Path(__file__).resolve().parents[2])
    print("OK installer: onsdag kl. 22 og fire daglige tjek")


def _afinstaller(m: Miljoe, nu: datetime) -> None:
    planlaeg.afinstaller(m)
    print("OK afinstaller: den faste kørsel er fjernet; kopierne er ikke rørt")


def _meld(funktion, environ: Mapping[str, str], skaerm: planlaeg.Skaerm, kode: str, tekst: str) -> bool:
    """Ingen ser loggen for en opgave, launchd har startet. Sand, når der er sagt til på skærmen."""
    if funktion not in OPGAVER or kode == "AFBRUDT":
        return False
    hvad = "Kopien lykkedes ikke" if funktion is _ugentlig else "Det daglige tjek af sikkerhedskopien virker ikke"
    with suppress(programmer.Afbrudt), programmer.afbrydelser():
        skaerm.besked(f"{hvad}: {kode}: {tekst}")
        if funktion is _tjek:  # uden tjek ved ingen, hvor gammel den nyeste kopi er
            skaerm.dialog(f"{hvad}: {kode}: {tekst}. Se vejledningen.")
        elif uorden := planlaeg.koersel_mangler(miljoe.laes(environ, kun_rod=True)):
            skaerm.dialog(uorden)
        return not skaerm.fejlet
    return False


# --- indgang -----------------------------------------------------------------------------------------------------------
KOMMANDOER = {"kopi": (_kopi, 0), "status": (_status, 0), "godkend": (_godkend, 1), "udpak": (_udpak, 2),
              "kraev-frisk": (_kraev_frisk, 0), "ugentlig": (_ugentlig, 0), "tjek": (_tjek, 0), "proeve": (_proeve, 0),
              "installer": (_installer, 0), "afinstaller": (_afinstaller, 0)}
UDEN_DATABASE = (_udpak, _installer)  # kun nøglen og SFTP læses
KUN_ROD = (_tjek, _afinstaller)  # ingen opsætning læses på forhånd
OPGAVER = (_ugentlig, _tjek)  # startes af launchd; slutter med 0, når de selv har sagt til, ellers gør plistens vagt det


def main(argv: list[str], environ: Mapping[str, str], nu: datetime, begyndt: float | None = None) -> int:
    """`begyndt` er kopi.forloeb(), aflæst sammen med `nu`."""
    begyndt = kopi.forloeb() if begyndt is None else begyndt
    funktion, antal = KOMMANDOER.get(argv[0] if argv else "", (None, 0))
    if funktion is None or len(argv) - 1 != antal:  # før noget læses
        print(BRUG, file=sys.stderr)
        return 2
    umask = os.umask(0o077)
    skaerm = planlaeg.Skaerm(environ, any(n in environ for n in ("SIKKERHEDSKOPI_TEST", "SIKKERHEDSKOPI_ROD")))
    try:
        m = miljoe.laes(environ, kun_kopier=funktion in UDEN_DATABASE, kun_rod=funktion in KUN_ROD)
        ekstra = {_kopi: (begyndt,), _kraev_frisk: (begyndt,), _ugentlig: (begyndt, skaerm),
                  _tjek: (begyndt, environ, skaerm), _proeve: (begyndt, skaerm)}.get(funktion, ())
        return funktion(m, nu, *ekstra, *argv[1:]) or int(funktion in OPGAVER and skaerm.fejlet)
    except Fejl as e:
        kode, tekst = e.kode, e.tekst
    except (programmer.Afbrudt, KeyboardInterrupt):
        kode, tekst = "AFBRUDT", "kørslen blev stoppet"
    except OSError as e:
        kode, tekst = "DISK", os.strerror(e.errno) if e.errno else type(e).__name__
    except Exception as e:  # teksten kan rumme data
        kode, tekst = "UVENTET", type(e).__name__
    finally:
        os.umask(umask)
    with suppress(OSError):  # et lukket rør må ikke skjule STOP-linjen
        sys.stdout.flush()
    print(f"STOP {kode}: {tekst}", file=sys.stderr, flush=True)
    return 0 if _meld(funktion, environ, skaerm, kode, tekst) else 1


if __name__ == "__main__":
    nu, begyndt = datetime.now(timezone.utc), kopi.forloeb()  # sammen og før alt andet
    for stroem in (sys.stdout, sys.stderr):  # et ASCII-sprogmiljø må ikke stoppe en kommando på et æ
        stroem.reconfigure(encoding="utf-8", errors="backslashreplace")
    rc = main(sys.argv[1:], os.environ, nu, begyndt)
    try:
        sys.stdout.flush()
    except OSError:  # ellers skriver Python en fejl mere og ændrer slutkoden, når den lukker
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
    sys.exit(rc)

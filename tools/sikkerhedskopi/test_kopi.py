"""Tests for kopi.py: hele forløbet med erstatninger for programmerne (attrap.py) og en lokal Storage-attrap."""
import hashlib
import json
import os
import pwd
import shutil
import signal
import stat
import subprocess
import sys
import threading
import time
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import unquote

import pytest

MAPPE = Path(__file__).resolve().parent
sys.path.insert(0, str(MAPPE))
import attrap  # noqa: E402
import fjernlager  # noqa: E402
import kopi  # noqa: E402
import miljoe  # noqa: E402
import programmer  # noqa: E402
import regler  # noqa: E402
import storage  # noqa: E402
from miljoe import Fejl  # noqa: E402

NU = datetime(2026, 12, 23, 20, 0, 0, tzinfo=timezone.utc)
NAVN = "daa-kopi-20261223T200000Z.tar.age"
MODTAGER = "age1opdigtet"
HEMMELIG_NOEGLE = "AGE-SECRET-KEY-" + "1OPDIGTET"  # delt, så det ikke ligner en rigtig nøgle i repoet
ANTAL = {"person": 10, "fact": 10, "media": 3, "konti": 1, "filer": 3, "change_set": 2, "change_event": 4}
FILER = {"a b.jpg": b"billede et", "æøå/2.jpg": b"billede to", "thumb/1.jpg": b"lille"}


def sha(b):
    return hashlib.sha256(b).hexdigest()


def navn_for(tid):
    return f"daa-kopi-{tid:%Y%m%dT%H%M%SZ}.tar.age"


def tabel(navn, kolonner, raekker):
    linjer = "".join("\t".join("\\N" if v is None else str(v) for v in r) + "\n" for r in raekker)
    return f"COPY {navn} ({', '.join(kolonner)}) FROM stdin;\n{linjer}\\.\n\n"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def svar(self, status, krop):
        self.send_response(status)
        self.send_header("Content-Length", str(len(krop)))
        self.end_headers()
        self.wfile.write(krop)

    def do_GET(self):
        v = self.server.verden
        if self.path.endswith("/bucket"):
            return self.svar(200, json.dumps([{"id": b} for b in v.boetter]).encode())
        _, _, _, _, boette, sti = unquote(self.path).split("/", 5)
        v.hentet.append(sti)
        if sti in v.fejler and v.fejler[sti] > 0:
            v.fejler[sti] -= 1
            return self.svar(500, b"x")
        if sti not in v.boetter[boette]:
            return self.svar(404, b"{}")
        self.svar(200, v.boetter[boette][sti])

    def do_POST(self):
        v = self.server.verden
        self.rfile.read(int(self.headers["Content-Length"]))
        boette = unquote(self.path).rsplit("/", 1)[1]
        v.lister += 1
        self.svar(200, json.dumps({"objects": [{"name": n} for n in list(v.boetter[boette]) + v.kun_i_listen],
                                   "hasNext": False}).encode())


class Verden:
    """Alt omkring en kopi: rod, server, database, Storage og programmer. Alle data er opdigtede."""

    def __init__(self, tmp, url):
        self.tmp, self.rod, self.server = tmp, tmp / "rod", tmp / "server" / "sikkerhedskopi"
        self.kopier = self.rod / "kopier"
        self.boetter = {"media": dict(FILER)}
        self.fejler, self.kun_i_listen, self.hentet, self.lister = {}, [], [], 0
        self.personer, self.t, self.gamle = 10, {}, {}
        self.media = [
            [1, "Opdigtet Titel", "media", "a b.jpg", 10, sha(b"billede et"), "klar"],
            [2, None, "media", "æøå/2.jpg", 10, sha(b"billede to").upper(), "klar"],
            [3, None, "media", "kladde.jpg", None, None, "kladde"]]
        self.varianter = [[1, 1, "thumb/1.jpg", 5]]
        self.uden_tabel = None
        self.objekter = None  # rækkerne i storage.objects, når de ikke skal være dem, Storage har
        self.ur = NU  # databasens ur
        (tmp / "server").mkdir()
        for navn in ("age.key", "segl.key"):  # den anden bruges til gamle kvitteringer, også når testen ændrer den første
            (tmp / navn).write_text(f"# public key: {MODTAGER}\n{HEMMELIG_NOEGLE}\n")
        self.environ = {
            "HOME": str(tmp / "hjem"), "PATH": os.environ.get("PATH", ""), "SIKKERHEDSKOPI_TEST": "1",
            "SIKKERHEDSKOPI_ROD": str(self.rod), "PGDATABASE": "proevebase", "PGPASSWORD": "opdigtet-kode",
            "SUPABASE_URL": url, "SUPABASE_SERVICE_ROLE": "opdigtet-noegle", "SFTP_HOST": "127.0.0.1",
            "SFTP_USER": "u", "SFTP_DIR": str(tmp / "server"), "SFTP_KEY": str(tmp / "ssh"),
            "SIKKERHEDSKOPI_AGE_NOEGLE": str(tmp / "age.key"), "SIKKERHEDSKOPI_AGE_MODTAGER": MODTAGER}

    def skriv(self):
        tabeller = {
            "public.person": (["id", "navn"], [[i, "Opdigtet\u2028Navn"] for i in range(self.personer)]),
            "public.fact": (["id"], [[i] for i in range(10)]),
            "public.media": (["id", "titel", "bucket", "storage_path", "byte_size", "sha256", "upload_status"],
                             self.media),
            "public.media_variant": (["id", "media_id", "storage_path", "byte_size"], self.varianter),
            "auth.users": (["id"], [["u1"]]),
            "storage.objects": (["id", "bucket_id", "name"], [[i, b, n] for i, (b, n) in enumerate(
                self.objekter if self.objekter is not None else [(b, n) for b in self.boetter for n in self.boetter[b]])]),
            "public.change_set": (["id"], [[1], [2]]),
            "public.change_event": (["id"], [[1], [2], [3], [4]]),
            "private.andet": (["id"], [])}
        dump = "".join(tabel(n, k, r) for n, (k, r) in tabeller.items() if n != self.uden_tabel)
        (self.tmp / "tilstand.json").write_text(json.dumps({"dump": dump, "ur": int(self.ur.timestamp()), **self.t}))

    def flere_klare(self, antal):
        """Klare medier, der har en fil, så et enkelt manglende ikke er over 10 %."""
        self.media += [[100 + i, None, "media", "æøå/2.jpg", 10, None, "klar"] for i in range(antal)]

    def m(self):
        return miljoe.laes(self.environ)

    def koer(self, nu=NU):
        self.ur = nu
        self.skriv()
        return kopi.koer(self.m(), nu)

    def fejl(self, kode, nu=NU):
        f = self.fejl_uden_kontrol(kode, nu)
        self.intet_tabt()
        return f

    def fejl_uden_kontrol(self, kode, nu=NU):
        """Som fejl(), når testen selv har ændret en gammel fil."""
        with pytest.raises(Fejl) as fanget:
            self.koer(nu)
        assert fanget.value.kode == kode, fanget.value
        return fanget.value

    def gammel(self, tid, steder="ls", antal=None, indhold=b"gammel kopi", **felter):
        """En tidligere kopi med kvittering, lokalt (l), på serveren (s) eller begge steder."""
        navn = navn_for(tid)
        k = {"navn": navn, "tid": tid.isoformat(), "bytes": len(indhold), "sha256": sha(indhold),
             "antal": antal or ANTAL, "mangler_i_storage": 0, "rimelig": True, "godkendt": False,
             "commit": "ukendt", "format": 1, **felter}
        k = self.med_segl(k)
        for sted, mappe in (("l", self.kopier), ("s", self.server)):
            if sted in steder:
                mappe.mkdir(parents=True, exist_ok=True)
                self.laeg(mappe / navn, indhold)
                self.laeg(mappe / (navn + ".json"), k)
        return navn

    def med_segl(self, k):
        return json.dumps({**k, "segl": kopi.segl(self.tmp / "segl.key", k)}).encode()

    def laeg(self, sti, indhold):
        sti.write_bytes(indhold)
        self.gamle[sti] = indhold

    def intet_tabt(self):
        assert self.arbejde() == [] and not programmer._koerende
        assert {s: s.read_bytes() for s in self.gamle if s.exists()} == self.gamle

    def arbejde(self):
        return list((self.rod / "arbejde").rglob("*"))

    def kald(self, navn=None):
        fil = self.tmp / "kald.jsonl"
        alle = [json.loads(x) for x in fil.read_text().splitlines()] if fil.exists() else []
        return [k for k in alle if navn in (None, k["navn"])]

    def navne(self, mappe):
        return sorted(p.name for p in mappe.iterdir()) if mappe.exists() else []


@pytest.fixture
def v(tmp_path, monkeypatch):
    monkeypatch.setattr(pwd, "getpwuid", lambda uid: SimpleNamespace(pw_dir=str(tmp_path / "rigtigt-hjem")))
    monkeypatch.setattr(storage, "PAUSER", (0, 0))
    monkeypatch.setattr(fjernlager, "PAUSER", (0, 0))
    monkeypatch.setattr(kopi, "NET_TID", 0)  # ét forsøg
    monkeypatch.setattr(shutil, "disk_usage", lambda sti: SimpleNamespace(free=10 * 10**9))
    # -S -E: Python starter hurtigere
    for navn in kopi.PROGRAMMER:  # alle erstattes, så intet rigtigt program kan rammes
        monkeypatch.setitem(kopi.PROGRAMMER, navn, [sys.executable, "-S", "-E", str(MAPPE / "attrap.py"), navn, str(tmp_path)])
    s = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=s.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()
    verden = s.verden = Verden(tmp_path, f"http://127.0.0.1:{s.server_port}")
    yield verden
    s.shutdown()
    s.server_close()


def test_standardstier():
    p = programmer.PROGRAMMER
    assert kopi.PROGRAMMER is p and all(len(x) == 1 and x[0].startswith("/") for x in p.values())
    assert p["pg_dump"] == ["/opt/homebrew/bin/pg_dump"] and p["age-keygen"] == ["/opt/homebrew/bin/age-keygen"]
    assert p["sftp"] == ["/usr/bin/sftp"] and p["launchctl"] == ["/bin/launchctl"]
    assert {"pg_restore", "psql", "age", "caffeinate", "tmutil", "osascript"} <= p.keys()


# --- en hel kopi -------------------------------------------------------------------------------------------------------
def test_hel_kopi(v, capfd):
    k = v.koer(NU + timedelta(microseconds=7))
    assert v.navne(v.kopier) == v.navne(v.server) == [NAVN, NAVN + ".json"]
    pakke = (v.kopier / NAVN).read_bytes()
    assert pakke == (v.server / NAVN).read_bytes()
    kvittering = json.loads((v.kopier / (NAVN + ".json")).read_text())
    assert (v.server / (NAVN + ".json")).read_bytes() == (v.kopier / (NAVN + ".json")).read_bytes()
    segl = kvittering.pop("segl")
    assert segl == kopi.segl(v.tmp / "age.key", kvittering) and len(segl) == 64
    assert kvittering == {
        "navn": NAVN, "tid": "2026-12-23T20:00:00+00:00", "bytes": len(pakke), "sha256": sha(pakke),
        "antal": ANTAL, "mangler_i_storage": 0, "klare_medier": 2, "medier_uden_fil": 0, "rimelig": True,
        "godkendt": False, "commit": "a" * 40, "format": 1}
    assert k == {**kvittering, "segl": segl, "advarsler": []}
    assert capfd.readouterr().out == ""
    for mappe in (v.rod, v.kopier, v.server, v.rod / "arbejde"):
        assert stat.S_IMODE(mappe.stat().st_mode) == 0o700
    assert all(stat.S_IMODE(p.stat().st_mode) == 0o600 for p in v.kopier.iterdir())
    v.intet_tabt()


def test_pakkens_indhold(v, tmp_path):
    import io
    import tarfile
    v.koer()
    _, _, rest = (v.kopier / NAVN).read_bytes().removeprefix(attrap.HOVED).partition(b"\n")
    with tarfile.open(fileobj=io.BytesIO(attrap.xor(rest[32:]))) as tar:
        filer = {m.name: tar.extractfile(m).read() for m in tar}
    indhold = json.loads(filer.pop("indhold.json"))
    assert filer.pop("db.dump") == json.loads((tmp_path / "tilstand.json").read_text())["dump"].encode()
    assert indhold["antal"] == ANTAL and indhold["ufaerdige"] == 1 and indhold["commit"] == "a" * 40
    assert {(f["boette"], f["sti"]): filer[f"filer/{f['boette']}/{nr}"] for nr, f in indhold["filer"].items()} == {
        ("media", sti): b for sti, b in FILER.items()}
    assert len(filer) == 3


def test_anden_kopi_sammenlignes_med_den_foerste(v):
    v.koer(NU - timedelta(days=7))
    assert v.koer()["advarsler"] == []
    assert len(v.navne(v.kopier)) == len(v.navne(v.server)) == 4


def test_pg_dump_argumenter(v, monkeypatch):
    raekke, rigtig = [], programmer.start
    monkeypatch.setattr(programmer, "start", lambda kode, navn, *a, **k: raekke.append(navn) or rigtig(kode, navn, *a, **k))
    v.koer()
    (k,) = v.kald("pg_dump")
    assert "-Fc" in k["arg"] and "--lock-wait-timeout=60s" in k["arg"] and "--no-password" in k["arg"]
    assert k["env"]["PGPASSWORD"] == "opdigtet-kode"
    for andet in v.kald():
        assert "opdigtet-kode" not in " ".join(andet["arg"]) and "opdigtet-noegle" not in " ".join(andet["arg"])
        if andet["navn"] not in ("pg_dump", "psql"):
            assert andet["env"] == {}
    assert raekke[0] == "caffeinate" and v.kald("caffeinate")[0]["arg"] == ["-i", "-w", str(os.getpid())]
    assert ["-f", "/dev/null"] == [k for k in v.kald("pg_restore")][-1]["arg"][:2]


def test_segl_daekker_hele_kvitteringen_og_kun_noeglelinjen(tmp_path):
    k = {"navn": NAVN, "tid": NU.isoformat(), "bytes": 5, "sha256": "ab" * 32, "antal": ANTAL,
         "mangler_i_storage": 0, "rimelig": False, "godkendt": False, "format": 1}
    fil = tmp_path / "n"

    def segl(tekst, **felter):
        fil.write_bytes(tekst.encode())
        return kopi.segl(fil, {**k, **felter})
    rigtigt = segl(HEMMELIG_NOEGLE)
    for tekst in (f"# created: i går\r\n# public key: {MODTAGER}\r\n{HEMMELIG_NOEGLE}\r\n", f"\n  {HEMMELIG_NOEGLE} \n\n"):
        assert segl(tekst) == rigtigt
    assert segl(HEMMELIG_NOEGLE, segl="x") == rigtigt and kopi.segl(fil, dict(reversed(k.items()))) == rigtigt
    andre = [segl(HEMMELIG_NOEGLE + "X"), segl(HEMMELIG_NOEGLE, nyt=1), segl(HEMMELIG_NOEGLE, antal={**ANTAL, "person": 11}),
             *(segl(HEMMELIG_NOEGLE, **{felt: "x"}) for felt in k)]
    assert len({rigtigt, *andre}) == 4 + len(k)
    for daarlig in ("", "# kun en kommentar\n", f"{HEMMELIG_NOEGLE}\n{HEMMELIG_NOEGLE}X\n"):
        with pytest.raises(Fejl) as fanget:
            segl(daarlig)
        assert fanget.value.kode == "NOEGLE" and "AGE" not in str(fanget.value)
    fil.unlink()
    with pytest.raises(Fejl) as fanget:
        kopi.segl(fil, k)
    assert fanget.value.kode == "NOEGLE" and str(tmp_path) not in str(fanget.value)


def test_noeglen_naar_aldrig_et_program_eller_udskriften(v, capfd):
    v.koer()
    assert HEMMELIG_NOEGLE not in (v.tmp / "kald.jsonl").read_text() + "".join(capfd.readouterr())
    assert not [p for p in [*v.kopier.iterdir(), *v.server.iterdir()] if HEMMELIG_NOEGLE.encode() in p.read_bytes()]


@pytest.mark.parametrize("svar", ["ikke en commit", ""])
def test_ukendt_commit(v, svar):
    v.t["commit"] = svar
    assert v.koer()["commit"] == "ukendt"


def test_programmerne_faar_kun_et_kendt_miljoe(v):
    v.environ |= {"DATABASE_URL": "postgres://hemmelig", "AWS_SECRET_ACCESS_KEY": "hemmelig", "SSH_AUTH_SOCK": "/s",
                  "GIT_DIR": "/x", "LC_ALL": "C", "LANG": "da_DK.UTF-8"}
    v.koer()
    faelles = {"HOME", "PATH", "SSH_AUTH_SOCK", "LC_ALL", "LANG"}
    for k in v.kald():
        navne = {n for n in k["miljoe"] if n not in ("__CF_USER_TEXT_ENCODING", "LC_CTYPE")}  # sættes af macOS og Python
        egne = {"PGDATABASE", "PGPASSWORD"} if k["navn"] in ("psql", "pg_dump") else set()
        assert navne == faelles | egne, k["navn"]


def test_git_mangler(v, monkeypatch):
    monkeypatch.setitem(kopi.PROGRAMMER, "git", ["/findes/ikke"])
    assert v.koer()["commit"] == "ukendt"


# --- billeder ----------------------------------------------------------------------------------------------------------
def test_fil_mangler_i_storage(v, capfd):
    v.flere_klare(20)
    v.gammel(NU - timedelta(days=7), antal={**ANTAL, "filer": 2})
    del v.boetter["media"]["a b.jpg"]
    k = v.koer()
    assert k["mangler_i_storage"] == 1 and k["rimelig"] and k["advarsler"] == ["MANGLER_I_STORAGE", "MANGLER_STEGET"]
    assert "BEMÆRK MANGLER_I_STORAGE: 1\n" in capfd.readouterr().out


def test_mangler_uaendret_giver_ingen_saerskilt_advarsel(v):
    v.gammel(NU - timedelta(days=7), antal={**ANTAL, "filer": 2}, mangler_i_storage=1)
    v.flere_klare(20)
    del v.boetter["media"]["a b.jpg"]
    assert v.koer()["advarsler"] == ["MANGLER_I_STORAGE"]


def test_klart_medie_uden_sti_taeller_som_manglende(v):
    v.flere_klare(20)
    v.media.append([4, None, "media", None, None, None, "klar"])
    assert v.koer()["mangler_i_storage"] == 1


def test_byte_size_afviger(v, capfd):
    v.media[0][4] = 11
    v.varianter[0][3] = 6
    k = v.koer()
    assert k["rimelig"] and k["advarsler"] == ["BYTE_SIZE"]
    assert capfd.readouterr().out == "BEMÆRK BYTE_SIZE: 2\n"


@pytest.mark.parametrize("boetter", [{}, {"media": {}}])
def test_tom_liste_med_klare_medier(v, boetter):
    v.boetter = boetter
    v.fejl("FILER")
    assert v.navne(v.kopier) == v.navne(v.server) == []


def test_tom_storage_uden_klare_medier(v):
    v.boetter, v.media, v.varianter = {}, v.media[2:], []
    assert v.koer()["antal"]["filer"] == 0


def test_fil_kan_ikke_hentes(v):
    v.gammel(NU - timedelta(days=7))
    v.fejler["æøå/2.jpg"] = 99
    f = v.fejl("FILER")
    assert v.lister == 2 and "æøå" not in str(f)
    assert NAVN not in v.navne(v.kopier) + v.navne(v.server)


def test_andet_forsoeg_lykkes(v):
    v.fejler["æøå/2.jpg"] = 3  # hele det første forsøg
    assert v.koer()["antal"]["filer"] == 3 and v.lister == 2


def test_listen_hentes_igen_ved_nyt_forsoeg(v, monkeypatch):
    v.kun_i_listen = ["slettet-undervejs.jpg"]
    rigtig = storage.hent

    def hent(m, boette, sti, maal):
        if sti == "slettet-undervejs.jpg":
            v.kun_i_listen = []
        return rigtig(m, boette, sti, maal)
    monkeypatch.setattr(storage, "hent", hent)
    assert v.koer()["antal"]["filer"] == 3 and v.lister == 2


def test_listet_men_404_paa_klart_medie(v):
    v.flere_klare(20)
    v.kun_i_listen = ["a b.jpg"]  # listet, men væk
    del v.boetter["media"]["a b.jpg"]
    v.gammel(NU - timedelta(days=7), antal={**ANTAL, "filer": 2})
    k = v.koer()
    assert k["mangler_i_storage"] == 1 and k["antal"]["filer"] == 2 and k["rimelig"] and v.lister == 2
    assert k["advarsler"] == ["MANGLER_I_STORAGE", "MANGLER_STEGET"]


def test_listet_men_404_uden_medie(v, capfd):
    v.kun_i_listen = [f"borte-{i}.jpg" for i in range(kopi.MAKS_FEJL + 5)]  # 404 tæller ikke som en fejl
    k = v.koer()
    assert k["mangler_i_storage"] == 0 and k["antal"]["filer"] == 3 and v.lister == 2
    assert k["advarsler"] == ["LISTET_UDEN_FIL"]
    assert capfd.readouterr().out == f"BEMÆRK LISTET_UDEN_FIL: {kopi.MAKS_FEJL + 5}\n"


def test_alle_listede_filer_er_404(v):
    v.kun_i_listen, v.boetter = list(FILER), {"media": {}}
    v.fejl("FILER")
    assert v.lister == 2 and v.navne(v.kopier) == v.navne(v.server) == []


@pytest.mark.parametrize("gange, lister, filer", [(1, 1, 3), (2, 2, 3), (3, 2, 3), (4, 2, 2)])
def test_kortvarig_404(v, monkeypatch, gange, lister, filer):
    """To forsøg i hver af de to omgange. Først når alle fire giver 404, findes filen ikke."""
    v.flere_klare(20)
    rigtig, svar, kaldt = storage.hent, [], []

    def hent(m, boette, sti, maal):
        kaldt.append(sti)
        if sti == "a b.jpg" and len(svar) < gange:
            svar.append(sti)
            raise storage.FindesIkke
        return rigtig(m, boette, sti, maal)
    monkeypatch.setattr(storage, "hent", hent)
    k = v.koer()
    assert k["antal"]["filer"] == filer and v.lister == lister and k["mangler_i_storage"] == 3 - filer
    assert kaldt[:4] == ["a b.jpg", "thumb/1.jpg", "æøå/2.jpg", "a b.jpg"]  # igen efter de andre


BORTE, NEJ, AFBRUDT = storage.FindesIkke(), Fejl("STORAGE_HENT", "HTTP 403"), Fejl("STORAGE_HENT", "afbrudt")


@pytest.mark.parametrize("svar, ok", [([BORTE, NEJ, BORTE, NEJ], False), ([BORTE, AFBRUDT, BORTE, AFBRUDT], False),
                                      ([NEJ, BORTE, BORTE], True)])
def test_kun_det_sidste_svar_afgoer_om_en_fil_er_borte(v, monkeypatch, svar, ok):
    """Ellers kunne en fil, der findes, tælle som borte, og en ældre kopi med den blive slettet."""
    v.flere_klare(20)
    for dage in (200, 7):
        v.gammel(NU - timedelta(days=dage), antal={**ANTAL, "filer": 2})
    rigtig, svar = storage.hent, list(svar)

    def hent(m, boette, sti, maal):
        if sti == "a b.jpg":
            raise svar.pop(0)
        return rigtig(m, boette, sti, maal)
    monkeypatch.setattr(storage, "hent", hent)
    if ok:
        assert v.koer()["mangler_i_storage"] == 1
    else:
        assert "ikke hentet: 1," in v.fejl("FILER").tekst  # intet er slettet, heller ikke kopien på 200 dage
    assert svar == []


def test_404_skjuler_ikke_en_rigtig_fejl(v):
    v.kun_i_listen, v.fejler["æøå/2.jpg"] = ["borte.jpg"], 99
    assert "ikke hentet: 1," in v.fejl("FILER").tekst


def test_forkert_kontrolsum(v):
    v.boetter["media"]["a b.jpg"] = b"et andet!!"
    v.fejl("FILER")
    assert v.lister == 2


def test_kladde_kraever_ikke_fil(v):
    k = v.koer()
    assert k["antal"]["media"] == 3 and k["mangler_i_storage"] == 0


def test_medie_paa_variant(v):
    v.boetter = {"media": {"æøå/2.jpg": FILER["æøå/2.jpg"]}, "arkiv": {n: FILER[n] for n in ("a b.jpg", "thumb/1.jpg")}}
    v.media[0][2] = "arkiv"
    v.flere_klare(20)
    assert v.koer()["mangler_i_storage"] == 0
    v.boetter["media"]["thumb/1.jpg"] = v.boetter["arkiv"].pop("thumb/1.jpg")
    assert v.koer(NU + timedelta(days=1))["mangler_i_storage"] == 1


def uden_fil(v, antal):
    """Så mange klare medier, hvis fil ikke findes."""
    v.media += [[200 + i, None, "media", f"vaek-{i}.jpg", 1, None, "klar"] for i in range(antal)]


@pytest.mark.parametrize("flere, ok", [(7, True), (6, False)])  # 1 af 10 og 1 af 9
def test_foerste_kopi_med_mange_medier_uden_fil(v, capfd, flere, ok):
    uden_fil(v, 1)
    v.flere_klare(flere)
    if ok:
        k = v.koer()
        assert k["rimelig"] and (k["klare_medier"], k["medier_uden_fil"]) == (10, 1)
        return
    f = v.fejl("FALD")
    assert "1 af 9 klare medier" in f.tekst and NAVN in f.tekst and "vaek" not in f.tekst + capfd.readouterr().out
    for mappe in (v.kopier, v.server):
        assert json.loads((mappe / (NAVN + ".json")).read_text())["rimelig"] is False and (mappe / NAVN).exists()


def test_medier_uden_fil_stopper_ogsaa_naar_der_er_en_forrige(v):
    v.gammel(NU - timedelta(days=200))
    v.gammel(NU - timedelta(days=7), klare_medier=2, medier_uden_fil=0)
    uden_fil(v, 1)
    v.fejl("FALD")  # og intet_tabt: den 200 dage gamle er ikke slettet


def test_et_medie_uden_sin_lille_udgave_er_uden_fil(v):
    del v.boetter["media"]["thumb/1.jpg"]
    assert "1 af 2 klare medier" in v.fejl("FALD").tekst


@pytest.mark.parametrize("foer, ok", [
    ({"klare_medier": 4, "medier_uden_fil": 2}, True), ({"klare_medier": 40, "medier_uden_fil": 20}, True),
    ({"klare_medier": 100, "medier_uden_fil": 49}, True), ({"klare_medier": 4, "medier_uden_fil": 1}, False), ({}, False), ({"klare_medier": 0, "medier_uden_fil": 0}, False),
    ({"klare_medier": True, "medier_uden_fil": True}, False), ({"klare_medier": "4", "medier_uden_fil": "2"}, False)])
def test_et_godkendt_niveau_stopper_ikke_hver_uge(v, foer, ok):
    v.gammel(NU - timedelta(days=7), rimelig=False, godkendt=True, **foer)
    uden_fil(v, 2)  # 2 af 4
    if ok:
        assert v.koer()["rimelig"]
    else:
        v.fejl("FALD")


def test_afkortet_liste_fra_storage(v):
    """Listen siger, at den er færdig, men databasen kender flere filer."""
    v.gammel(NU - timedelta(days=7))
    v.objekter = [("media", n) for n in [*FILER, "udeladt.jpg"]]
    f = v.fejl("FILER")
    assert "mangler 1 " in f.tekst and v.lister == 2 and "udeladt" not in str(f)
    assert NAVN not in v.navne(v.kopier) + v.navne(v.server)


def test_en_fil_der_er_kommet_til_efter_dumpet(v):
    v.objekter = [("media", "a b.jpg")]
    assert v.koer()["antal"]["filer"] == 3 and v.lister == 1


def test_afkortet_liste_lykkes_i_andet_forsoeg(v, monkeypatch):
    rigtig, kald = storage.list_filer, []

    def liste(m, boette):
        kald.append(1)
        return rigtig(m, boette)[:None if len(kald) > 1 else 1]
    monkeypatch.setattr(storage, "list_filer", liste)
    assert v.koer()["antal"]["filer"] == 3 and len(kald) == 2


def test_en_boette_der_mangler_paa_listen(v):
    v.objekter = [("media", "a b.jpg"), ("skjult", "1.jpg"), ("skjult", "2.jpg")]
    assert "mangler 2 " in v.fejl("FILER").tekst


def test_i_dumpet_og_listet_men_404(v):
    """En ødelagt post i Storage stopper stadig ikke kopierne."""
    v.kun_i_listen = ["borte.jpg"]
    v.objekter = [("media", n) for n in [*FILER, "borte.jpg"]]
    assert v.koer()["advarsler"] == ["LISTET_UDEN_FIL"]


# --- klar-tjek: alt stopper, før pg_dump er kaldt --------------------------------------------------------------------------
def stoppet_foer_dump(v, kode):
    v.gammel(NU - timedelta(days=7))
    v.fejl(kode)
    assert v.kald("pg_dump") == [] and v.navne(v.kopier) == [navn_for(NU - timedelta(days=7)) + e for e in ("", ".json")]


def test_time_machine_ikke_undtaget(v):
    v.t["tm_med"] = True
    stoppet_foer_dump(v, "TIME_MACHINE")


@pytest.mark.parametrize("noegle", [HEMMELIG_NOEGLE + "X", "", HEMMELIG_NOEGLE + "\n" + HEMMELIG_NOEGLE])
def test_forkert_noegle(v, noegle):
    (v.tmp / "age.key").write_text(noegle)
    stoppet_foer_dump(v, "NOEGLE")


def test_modtager_mangler_i_test(v):
    del v.environ["SIKKERHEDSKOPI_AGE_MODTAGER"]
    with pytest.raises(Fejl) as fanget:
        v.koer()
    assert fanget.value.kode == "AGE_OPSAETNING"


def test_prods_modtager():
    rigtig = "age17f59" + "q" * 50 + "q0e7"
    m = SimpleNamespace(test=False, age_modtager=None)
    assert kopi._passer(m, rigtig)
    for forkert in ("age17f59q0e7", "age17f58" + "q" * 50 + "q0e7", rigtig[:-1] + "8", rigtig + "\n" + rigtig):
        assert not kopi._passer(m, forkert)


def test_for_lidt_disk(v, monkeypatch):
    set_ = []
    monkeypatch.setattr(shutil, "disk_usage", lambda sti: set_.append(sti) or SimpleNamespace(free=2 * 10**9 - 1))
    stoppet_foer_dump(v, "PLADS")
    assert set_ == [v.rod]


class Klokke:
    """Et ur for kopi.py, hvor kun pauser og `tag` flytter tiden."""

    def __init__(self, ved_pause=lambda: None):
        self.nu, self.pauser, self._ved_pause = 0, [], ved_pause

    def monotonic(self):
        return self.nu

    CLOCK_MONOTONIC = time.CLOCK_MONOTONIC

    def clock_gettime(self, ur):
        assert ur == self.CLOCK_MONOTONIC  # går videre, mens Mac'en sover
        return self.nu

    def sleep(self, sekunder):
        self.nu += sekunder
        self.pauser.append(sekunder)
        self._ved_pause()


@pytest.fixture
def klokke(v, monkeypatch):
    k = Klokke()
    monkeypatch.setattr(kopi, "NET_TID", 300)
    monkeypatch.setattr(kopi, "time", k)
    return k


@pytest.mark.parametrize("t, kode", [({"psql_fejl": True}, "DATABASE"), ({"sftp_nede": True}, "SFTP")])
def test_nettet_proeves_i_fem_minutter(v, klokke, t, kode):
    v.t.update(t)
    stoppet_foer_dump(v, kode)
    assert klokke.pauser == [30] * 10


def test_fem_minutter_er_samlet_tid(v, klokke, monkeypatch):
    """Et kald, der selv er længe om at fejle, og de andre kontroller tæller med i de fem minutter."""
    begyndt = []

    def boetter(m):
        begyndt.append(klokke.nu)
        klokke.nu += 70
        raise Fejl("STORAGE_LISTE", "x")
    klokke._ved_pause = lambda: (v.t.pop("psql_fejl", None), v.skriv())
    v.t["psql_fejl"] = True
    monkeypatch.setattr(storage, "boetter", boetter)
    stoppet_foer_dump(v, "STORAGE_LISTE")
    assert begyndt == [30, 130, 230]


def test_storage_svarer_ikke(v):
    v.environ["SUPABASE_URL"] = "http://127.0.0.1:1"
    stoppet_foer_dump(v, "STORAGE_LISTE")


def test_nettet_kommer_igen(v, klokke, capfd):
    v.t["psql_fejl"] = True
    klokke._ved_pause = lambda: len(klokke.pauser) > 2 and (v.t.pop("psql_fejl", None), v.skriv())
    k = v.koer()
    assert k["rimelig"] and klokke.pauser == [30] * 3 and k["advarsler"] == []
    assert capfd.readouterr().out == "BEMÆRK VENTER_PAA_NETTET: prøver igen i højst 5 minutter\n"  # kun én gang


AARSAGER = [
    ("psql", "SSL error: certificate verify failed", "DATABASE", "certifikat", False),
    ("psql", 'FATAL:  password authentication failed for user "hemmelig"', "DATABASE", "login", False),
    ("psql", 'could not translate host name "hemmelig" to address', "DATABASE", "slås op", True),
    ("psql", "connection to server failed: Connection refused", "DATABASE", "afvist", True),
    ("psql", "connection to server failed: timeout expired", "DATABASE", "i tide", True),
    ("sftp", "Host key verification failed.\r\nConnection closed", "SFTP", "fingeraftryk", False),
    ("sftp", "hemmelig@server: Permission denied (publickey).", "SFTP", "login", False),
    ("sftp", "ssh: Could not resolve hostname hemmelig: x", "SFTP", "slås op", True),
    ("sftp", "ssh: connect to host hemmelig port 22: Operation timed out", "SFTP", "i tide", True),
    ("sftp", "noget helt andet", "SFTP", "sluttede med kode 255", True)]


@pytest.mark.parametrize("program, stderr, kode, aarsag, proeves_igen", AARSAGER)
def test_aarsagen_staar_i_stoplinjen(v, klokke, capfd, program, stderr, kode, aarsag, proeves_igen):
    v.t = {"stderr": {program: stderr}, "psql_fejl": program == "psql", "sftp_nede": program == "sftp"}
    f = v.fejl(kode)
    ud = "".join(capfd.readouterr())
    assert aarsag in f.tekst and bool(klokke.pauser) == proeves_igen
    assert ("VENTER_PAA_NETTET" in ud) == proeves_igen
    assert not any(x in f.tekst + ud for x in ("hemmelig", "Opdigtet", "failed", "denied"))


@pytest.mark.parametrize("stderr, aarsag", [("aborting because of server version mismatch", "ældre"),
                                            ("permission denied for table hemmelig", "adgang"),
                                            ("could not write: No space left on device", "fuld")])
def test_aarsag_til_mislykket_dump(v, stderr, aarsag):
    v.t = {"pg_dump_fejl": True, "stderr": {"pg_dump": stderr}}
    f = v.fejl("DUMP")
    assert aarsag in f.tekst and "hemmelig" not in f.tekst


def test_aarsagen_er_kun_fra_programmets_egen_koersel(v):
    """Programmer med samme navn deler fil i arbejdsmappen: en advarsel fra et kald, der lykkedes, må ikke skylde på det næste."""
    v.t = {"stderr": {"pg_restore": "No space left"}, "pg_restore_fejl": "/dev/null"}
    assert "fuld" in v.fejl("DUMP").tekst
    arg = dict(env={}, mappe=v.tmp)
    v.t = {"stderr": {"age-keygen": "Connection refused"}}
    v.skriv()
    programmer.kald("X", "age-keygen", str(v.tmp / "age.key"), **arg)
    v.t = {}
    v.skriv()
    with pytest.raises(Fejl) as fanget:
        programmer.kald("X", "age-keygen", str(v.tmp / "findes-ikke"), **arg)
    assert fanget.value.tekst == "age-keygen sluttede med kode 1"


# --- uret --------------------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("skaevt, ok", [(301, False), (-301, False), (366 * 86400, False), (240, True), (-240, True)])
def test_forkert_ur(v, skaevt, ok):
    v.gammel(NU - timedelta(days=200))
    v.gammel(NU - timedelta(days=7))
    v.t["ur"] = int(NU.timestamp()) - skaevt
    if ok:
        assert v.koer()["rimelig"]
        return
    foer = v.navne(v.server)
    f = v.fejl("UR")
    assert ("foran" if skaevt > 0 else "bagud") in f.tekst and v.navne(v.server) == foer
    assert v.kald("pg_dump") == v.kald("sftp") == []


class UretRettes:
    """time.time() er et år foran, første gang den aflæses, og derefter rigtig (NU): uret er rettet undervejs."""

    def __init__(self):
        self.aflaest = 0

    def __call__(self):
        self.aflaest += 1
        return NU.timestamp() + (366 * 86400 if self.aflaest == 1 else 0)


def test_uret_rettes_mellem_start_og_kontrol(v, monkeypatch):
    """Kopiens tidspunkt er stadig et år forkert, så den må ikke gemmes eller bruges til at slette."""
    v.gammel(NU - timedelta(days=200))
    v.gammel(NU - timedelta(days=7))
    v.t["ur"] = int(NU.timestamp())
    monkeypatch.setattr(time, "time", UretRettes())
    foer = v.navne(v.server)
    assert "foran" in v.fejl("UR", NU + timedelta(days=366)).tekst
    assert v.navne(v.server) == foer and v.kald("sftp") == []


def test_ventetid_er_ikke_et_forkert_ur(v, klokke):
    """Kontrollen lykkes først efter fire minutter; databasens ur er fulgt med."""
    v.t["psql_fejl"] = True

    def ved_pause():
        if klokke.nu >= 270:
            v.t = {"ur": int(NU.timestamp()) + klokke.nu + 100}
            v.skriv()
    klokke._ved_pause = ved_pause
    assert v.koer()["rimelig"]


def test_et_forkert_ur_proeves_ikke_igen(v, klokke):
    v.t["ur"] = 0
    v.fejl("UR")
    assert klokke.pauser == []


def test_samtidig_koersel(v):
    with miljoe.laas(v.m()):
        rest = v.rod / "arbejde" / "den-andens"
        rest.mkdir(parents=True)
        v.skriv()
        with pytest.raises(Fejl) as fanget:
            kopi.koer(v.m(), NU)
        assert fanget.value.kode == "LAAST" and rest.exists() and v.kald() == []


@pytest.mark.parametrize("sted", ["l", "s"])
def test_en_kopi_med_samme_navn_overskrives_aldrig(v, sted):
    v.gammel(NU, steder=sted)
    v.fejl("NAVN")
    assert v.kald("pg_dump") == []


def test_tid_uden_tidszone_afvises(v):
    with pytest.raises(ValueError):
        kopi.koer(v.m(), datetime(2026, 12, 23))


# --- dump --------------------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("t", [{"pg_dump_fejl": True}, {"pg_restore_fejl": "-l"}, {"pg_restore_fejl": "-a"},
                               {"pg_restore_fejl": "/dev/null"}])
def test_dump_fejler(v, t):
    v.gammel(NU - timedelta(days=7))
    v.t.update(t)
    v.fejl("DUMP")


@pytest.mark.parametrize("tabel_", ["public.person", "public.media_variant", "auth.users", "public.change_event",
                                    "storage.objects"])
def test_en_manglende_tabel_er_ikke_nul_raekker(v, tabel_):
    v.uden_tabel = tabel_
    v.fejl("DUMP")


def test_afkortet_udskrift(v, monkeypatch):
    skriv = v.skriv

    def afkort():
        skriv()
        t = json.loads((v.tmp / "tilstand.json").read_text())
        t["dump"] = t["dump"][:-4]  # uden den sidste \\.
        (v.tmp / "tilstand.json").write_text(json.dumps(t))
    monkeypatch.setattr(v, "skriv", afkort)
    v.fejl("DUMP")


# --- server og rundtur -------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("kode", [255, 1])  # forbindelsen dør midt i filen; serveren er fuld
def test_afbrudt_upload(v, kode):
    for dage in (7, 200, 400):
        v.gammel(NU - timedelta(days=dage))
    v.t = {"sftp_fejl": [["put", ".tar.age.del"]], "sftp_kode": kode}
    v.fejl("SFTP")
    assert not [n for n in v.navne(v.server) if n.startswith(".")]  # en halv fil fylder ikke på serveren
    assert len(v.navne(v.kopier)) == 6
    v.t = {}
    assert v.koer(NU + timedelta(hours=1))["rimelig"]


def test_fuld_server_ved_kvitteringen(v):
    v.gammel(NU - timedelta(days=7))
    v.t = {"sftp_fejl": [["put", ".json.del"]]}
    v.fejl("SFTP")
    assert NAVN not in v.navne(v.server) + v.navne(v.kopier)


def test_kvitteringen_kommer_foerst(v):
    """Dør forbindelsen mellem de to omdøbninger, ligger der ingen kopi uden kvittering."""
    v.gammel(NU - timedelta(days=7))
    v.t = {"sftp_fejl": [["rename", NAVN]], "sftp_kode": 255}
    v.fejl("SFTP")
    assert NAVN + ".json" in v.navne(v.server) and NAVN not in v.navne(v.server) + v.navne(v.kopier)
    v.t = {}
    assert v.koer(NU + timedelta(hours=1))["advarsler"] == []


def test_lokal_kvittering_foer_kopi(v, monkeypatch):
    raekke, rigtig = [], os.replace
    monkeypatch.setattr(os, "replace", lambda a, b: (raekke.append(Path(b).name), rigtig(a, b)))
    v.koer()
    assert raekke[-3:] == [NAVN + ".json", NAVN, "sidste-svar.json"]


def test_rundtur_opdager_aendret_byte(v):
    v.gammel(NU - timedelta(days=7))
    v.t["byt_byte"] = True
    v.fejl("RUNDTUR")
    assert NAVN not in v.navne(v.server) + v.navne(v.kopier)


@pytest.mark.parametrize("byt", [["billede to", "billede tO"], ["billede to", "billede t"],
                                 ["\"ufaerdige\": 1", "\"ufaerdige\": 2"]])
def test_rundtur_opdager_forkert_indhold(v, byt):
    v.gammel(NU - timedelta(days=7))
    v.t["age_bytter"] = byt
    v.fejl("RUNDTUR")


def test_kryptering_fejler(v):
    v.t["age_fejl"] = True
    v.fejl("KRYPTERING")


def test_pakkens_filer_kontrolleres_hver_for_sig(v, monkeypatch):
    """Ændres en fil på disken, efter den er hentet, passer den ikke til indholdslisten."""
    rigtig = storage.hent

    def hent(m, boette, sti, maal):
        s = rigtig(m, boette, sti, maal)
        if sti == "thumb/1.jpg":
            maal.write_bytes(b"LILLE")
        return s
    monkeypatch.setattr(storage, "hent", hent)
    v.fejl("RUNDTUR")


# --- rimelighed --------------------------------------------------------------------------------------------------------
def test_halvtom_base(v, capfd):
    v.personer = 100
    gammel = v.gammel(NU - timedelta(days=7), antal={**ANTAL, "person": 100})
    meget_gammel = v.gammel(NU - timedelta(days=300))
    v.personer = 50
    f = v.fejl("FALD")
    assert "person" in f.tekst and NAVN in f.tekst
    ud = capfd.readouterr().out.splitlines()
    assert f"BEMÆRK FORRIGE: {gammel}" in ud and {"ANTAL person 50", "ANTAL forrige_person 100"} <= set(ud)
    for mappe in (v.kopier, v.server):
        assert {NAVN, gammel, meget_gammel} <= set(v.navne(mappe))
        k = json.loads((mappe / (NAVN + ".json")).read_text())
        assert k["rimelig"] is False and k["godkendt"] is False and k["antal"]["person"] == 50
        assert not regler.fra_kvittering(k, (mappe / NAVN).stat().st_size).god
    v.fejl("FALD", NU + timedelta(days=1))  # der sammenlignes stadig med den gode, ikke med den halvtomme


def test_ny_mac_halvtom_base(v):
    v.gammel(NU - timedelta(days=7), steder="s", antal={**ANTAL, "person": 20})
    v.fejl("FALD")
    assert json.loads((v.kopier / (NAVN + ".json")).read_text())["rimelig"] is False


def test_godkendt_kopi_er_det_nye_grundlag(v):
    v.gammel(NU - timedelta(days=14), antal={**ANTAL, "person": 100})
    v.gammel(NU - timedelta(days=7), rimelig=False, godkendt=True)
    assert v.koer()["rimelig"]


@pytest.mark.parametrize("antal", [{"person": 10}, {**ANTAL, "filer": "3"}, {**ANTAL, "fact": True}, [1],
                                   {**ANTAL, "media": -1}])
def test_manglende_grundlag(v, capfd, antal):
    v.gammel(NU - timedelta(days=200))
    v.gammel(NU - timedelta(days=7), antal=antal)
    k = v.koer()
    assert k["rimelig"] is False and k["advarsler"] == ["GRUNDLAG_MANGLER"]
    ud = capfd.readouterr().out.splitlines()
    assert "ANTAL person 10" in ud and f"BEMÆRK FORRIGE: {navn_for(NU - timedelta(days=7))}" in ud
    v.intet_tabt()


def test_kun_en_kopi_fra_fremtiden_er_ikke_en_foerste_kopi(v):
    v.gammel(NU + timedelta(days=7))
    k = v.koer()
    assert k["rimelig"] is False and k["advarsler"] == ["GRUNDLAG_MANGLER"]


@pytest.mark.parametrize("sted", ["l", "s"])
def test_ugyldig_kvittering_er_ikke_en_foerste_kopi(v, sted):
    navn = v.gammel(NU - timedelta(days=7), steder=sted, antal={**ANTAL, "person": 1000})
    v.laeg((v.kopier if sted == "l" else v.server) / (navn + ".json"), b"{")
    k = v.koer()
    v.intet_tabt()
    assert k["rimelig"] is False and k["advarsler"] == ["KVITTERING_UGYLDIG", "GRUNDLAG_MANGLER"]


FORFALSKET = [{"antal": {**ANTAL, "person": 1}}, {"rimelig": True}, {"godkendt": True}, {"mangler_i_storage": 9},
              {"segl": "0" * 64}, {"segl": None}, {"segl": 7}, {"segl": "æ" * 64}, {"segl": ""}]


def forfalsk(mappe, navn, **felter):
    """Ændrer kvitteringen uden nøglen, som en fremmed med adgang til serveren kunne."""
    fil = mappe / (navn + ".json")
    fil.write_bytes(json.dumps({**json.loads(fil.read_bytes()), **felter}).encode())


@pytest.mark.parametrize("felter", FORFALSKET)
def test_aendret_kvittering_er_ugyldig(v, felter):
    navn = v.gammel(NU - timedelta(days=7), rimelig=False)
    forfalsk(v.server, navn, **felter)
    ugyldige = {}
    v.skriv()
    assert kopi.fjerne(v.m(), ugyldige) == [] and ugyldige == {navn: True}  # True: kun seglet er forkert
    assert len(kopi.lokale(v.m())) == 1


def test_forfalsket_god_kvittering_sletter_intet_og_skjuler_ikke_et_fald(v, capfd):
    """En fremmed på serveren lægger en nyere »god« kvittering med lave tal og gør en gammel kopi »ikke god«."""
    gode = [v.gammel(NU - timedelta(days=d), antal={**ANTAL, "person": 100}) for d in (170, 8)]
    v.gammel(NU - timedelta(days=1), steder="s", antal={**ANTAL, "person": 10}, rimelig=False)
    forfalsk(v.server, navn_for(NU - timedelta(days=1)), godkendt=True)
    f = v.fejl_uden_kontrol("FALD")
    ud = capfd.readouterr().out
    assert "person" in f.tekst and "BEMÆRK KVITTERING_UGYLDIG: 1\n" in ud and f"BEMÆRK FORRIGE: {gode[1]}\n" in ud
    assert "SLETTET" not in ud and all((m / n).exists() for m in (v.kopier, v.server) for n in gode)


def test_oprydningen_roerer_ikke_pakker_med_forfalsket_kvittering(v, capfd):
    v.gammel(NU - timedelta(days=7))
    falsk = v.gammel(NU - timedelta(days=300))  # ville være slettet, var kvitteringen gyldig
    for mappe in (v.kopier, v.server):
        forfalsk(mappe, falsk, godkendt=True)
    k = v.koer()
    assert k["rimelig"] and k["advarsler"] == ["KVITTERING_UGYLDIG"] and "SLETTET" not in capfd.readouterr().out
    assert all((mappe / (falsk + e)).exists() for mappe in (v.kopier, v.server) for e in ("", ".json"))


def test_forfalsket_nyere_kopi_goer_ikke_de_gamle_overfloedige(v, capfd):
    """Uden seglet ville den forfalskede være ugens nyeste og den ægte fra samme uge blive slettet på serveren."""
    aegte = v.gammel(NU - timedelta(days=36))  # over 30 dage, så kun ugens nyeste beholdes
    foerste = v.gammel(NU - timedelta(days=48))
    v.gammel(NU - timedelta(days=35, hours=1), steder="s", rimelig=False)
    forfalsk(v.server, navn_for(NU - timedelta(days=35, hours=1)), rimelig=True)
    assert v.koer()["rimelig"] and "SLETTET" not in capfd.readouterr().out
    assert all((m / n).exists() for m in (v.kopier, v.server) for n in (aegte, foerste))


def test_kun_daarlige_kopier_naevnes(v):
    v.gammel(NU - timedelta(days=7), rimelig=False)
    k = v.koer()
    assert k["rimelig"] and k["advarsler"] == ["INGEN_GOD_FORRIGE"]


# --- oprydning ---------------------------------------------------------------------------------------------------------
def test_gamle_kopier_slettes_begge_steder(v, capfd):
    gamle = [v.gammel(NU - timedelta(days=d)) for d in (200, 300)]
    sidste = v.gammel(NU - timedelta(days=7))
    v.koer()
    for mappe in (v.kopier, v.server):
        assert v.navne(mappe) == [sidste, sidste + ".json", NAVN, NAVN + ".json"]
    ud = capfd.readouterr().out
    assert ud == "SLETTET lokalt: 2\nSLETTET server: 2\n" and gamle[0] not in ud


def test_stederne_ryddes_hver_for_sig(v):
    v.gammel(NU - timedelta(days=200), steder="s")
    v.koer()
    assert v.navne(v.server) == v.navne(v.kopier) == [NAVN, NAVN + ".json"]


def test_oprydning_roerer_ikke_fremmede_filer(v, capfd):
    g = NU - timedelta(days=300)
    ugyldige = {
        navn_for(g): None,  # uden kvittering
        navn_for(g + timedelta(hours=1)): b"ikke json",
        navn_for(g + timedelta(hours=2)): b"[" * 5000,
        navn_for(g + timedelta(hours=3)): "andet navn",
        navn_for(g + timedelta(hours=4)): "anden tid"}
    for mappe in (v.kopier, v.server):
        mappe.mkdir(parents=True)
        for navn in ("noter.txt", "prod-20250101.dump", "daa-kopi-x.tar.age", "daa-kopi-x.tar.age.json"):
            v.laeg(mappe / navn, b"andet")
        for navn, k in ugyldige.items():
            v.laeg(mappe / navn, b"gammel kopi")
            if k is not None:
                gyldig = {"navn": navn, "tid": g.isoformat(), "bytes": 11, "sha256": sha(b"gammel kopi"),
                          "antal": ANTAL, "rimelig": True,
                          "godkendt": False, "format": 1}
                if k == "andet navn":
                    k = v.med_segl({**gyldig, "navn": NAVN, "tid": (g + timedelta(hours=3)).isoformat()})
                elif k == "anden tid":
                    k = v.med_segl(gyldig)
                v.laeg(mappe / (navn + ".json"), k)
    v.gammel(NU - timedelta(days=7))
    fremmede = dict(v.gamle)
    v.gammel(NU - timedelta(days=200))
    k = v.koer()
    v.gamle = fremmede  # kun kopien på 200 dage er væk
    v.intet_tabt()
    assert k["rimelig"] and k["advarsler"] == ["KVITTERING_UGYLDIG"]
    assert capfd.readouterr().out == "BEMÆRK KVITTERING_UGYLDIG: 8\nSLETTET lokalt: 1\nSLETTET server: 1\n"


def test_mislykket_oprydning_er_en_bemaerkning(v):
    v.gammel(NU - timedelta(days=200))
    v.t = {"sftp_fejl": [["rm", ".age"]]}
    k = v.koer()
    assert k["rimelig"] and k["advarsler"] == ["OPRYDNING"]
    assert len(v.navne(v.server)) == 4 and len(v.navne(v.kopier)) == 2


def test_nettet_forsvinder_efter_kopien_er_paa_plads(v, monkeypatch):
    v.gammel(NU - timedelta(days=200))
    rigtig = kopi._ryd_op

    def ryd_op(*a):
        v.t = {"sftp_nede": True}
        v.skriv()
        return rigtig(*a)
    monkeypatch.setattr(kopi, "_ryd_op", ryd_op)
    k = v.koer()
    v.intet_tabt()
    assert k["navn"] == NAVN and k["rimelig"] and k["advarsler"] == ["OPRYDNING"]
    assert {NAVN, NAVN + ".json"} <= set(v.navne(v.kopier)) & set(v.navne(v.server))


@pytest.mark.parametrize("sted", ["kopier", "server"])
def test_sletteregel_der_vil_slette_alt(v, monkeypatch, sted):
    """Spærren: en fejl i reglen må ikke kunne fjerne den nye kopi eller den sidste gode, og så slettes intet noget sted."""
    v.gammel(NU - timedelta(days=200))
    v.gammel(NU - timedelta(days=7))
    kald = []

    def vaelg(kopier, nu):
        kald.append(1)
        ramt = len(kald) == (1 if sted == "kopier" else 2)  # kun det ene sted; det andet svarer som reglen
        return {k.navn for k in kopier} if ramt else {navn_for(NU - timedelta(days=200))}
    monkeypatch.setattr(regler, "vaelg_sletning", vaelg)
    f = v.fejl("SLETTEREGEL")
    assert NAVN in f.tekst and len(kald) == 2
    assert len(v.navne(v.kopier)) == len(v.navne(v.server)) == 6


@pytest.mark.parametrize("sted", ["kopier", "server"])
def test_ny_kopi_der_ikke_kan_genfindes(v, monkeypatch, sted):
    v.gammel(NU - timedelta(days=200))
    rigtig = kopi._ryd_op

    def ryd_op(*a):
        (getattr(v, sted) / NAVN).unlink()
        return rigtig(*a)
    monkeypatch.setattr(kopi, "_ryd_op", ryd_op)
    v.fejl("RUNDTUR")


def test_en_kvittering_uden_kopi_ryddes_med_tiden(v):
    navn = v.gammel(NU - timedelta(days=200))
    (v.kopier / navn).unlink()
    (v.server / navn).unlink()
    assert v.koer()["advarsler"] == ["INGEN_GOD_FORRIGE"]
    assert v.navne(v.kopier) == v.navne(v.server) == [NAVN, NAVN + ".json"]


def test_server_uden_chmod_giver_en_bemaerkning(v, capfd):
    v.t["chmod_afviser"] = True
    k = v.koer()
    assert k["rimelig"] and k["advarsler"] == ["MAPPE_RETTIGHEDER"]
    assert "BEMÆRK MAPPE_RETTIGHEDER: 1\n" in capfd.readouterr().out
    assert v.koer(NU + timedelta(days=1))["advarsler"] == []


def test_midlertidige_paa_serveren(v):
    v.server.mkdir()
    gammel = [f".{navn_for(NU - timedelta(days=2, seconds=1))}{e}.del" for e in ("", ".json")]
    ung = f".{navn_for(NU - timedelta(days=1))}.del"
    for navn in [*gammel, ung, ".andet.del"]:
        (v.server / navn).write_bytes(b"halv")
        os.utime(v.server / navn, (0, 0))  # serverens ur bruges ikke
    v.t["pg_dump_fejl"] = True
    v.fejl("DUMP")
    assert v.navne(v.server) == sorted([ung, ".andet.del"])


def test_rester_ryddes_ved_start(v):
    rest = v.rod / "arbejde" / "20261201T000000Z-1" / "filer"
    rest.mkdir(parents=True)
    (rest / "1").write_bytes(b"klartekst")
    v.t["psql_fejl"] = True  # også når kørslen selv fejler
    v.fejl("DATABASE")


def test_arbejdsmappen_maa_ikke_vaere_en_genvej(v):
    andet = v.tmp / "andet" / "vigtigt"
    andet.mkdir(parents=True)
    v.rod.mkdir()
    (v.rod / "arbejde").symlink_to(andet.parent)
    v.skriv()
    with pytest.raises(Fejl) as fanget:
        kopi.koer(v.m(), NU)
    assert fanget.value.kode == "RESTER" and andet.exists()


def test_fjerne_henter_alle_kvitteringer_i_en_forbindelse(v):
    for n in range(5):
        v.gammel(NU - timedelta(days=n), steder="s")
    v.skriv()
    assert len(kopi.fjerne(v.m())) == 5 and len(v.kald("sftp")) == 2  # listen og kvitteringerne


def test_lokale_og_fjerne(v):
    god = v.gammel(NU - timedelta(days=7))
    v.gammel(NU - timedelta(days=9), steder="s", bytes=5)
    v.koer()
    for liste, antal in ((kopi.lokale(v.m()), 2), (kopi.fjerne(v.m()), 3)):
        kopier = {k["navn"]: regler.fra_kvittering(k, k["bytes_fundet"]).god for k in liste}
        assert len(kopier) == antal and kopier[god] and kopier[NAVN] and list(kopier.values()).count(True) == 2


# --- udskrift ----------------------------------------------------------------------------------------------------------
HEMMELIGT = ["Opdigtet", "hemmelig", "opdigtet", "billede", "a b.jpg", "æøå", "thumb"]


@pytest.mark.parametrize("t", [{}, {"pg_dump_fejl": True}, {"pg_restore_fejl": "-a"}, {"age_fejl": True},
                               {"sftp_fejl": [["put", ".del"]]}, {"byt_byte": True}, {"psql_fejl": True}])
def test_udskrift_uden_persondata(v, capfd, t):
    v.t.update(t)
    v.media[1][4] = 7
    tekst = ""
    try:
        v.koer()
    except Fejl as e:
        tekst = str(e) + repr(e)
        assert e.__cause__ is None and (e.__context__ is None or e.__suppress_context__)
    ud = capfd.readouterr()
    log = "".join(p.read_text() for p in (v.rod / "log").rglob("*") if p.is_file())
    kvittering = "".join(p.read_text() for p in v.kopier.glob("*.json"))
    for ord_ in HEMMELIGT:
        assert ord_ not in ud.out + ud.err + tekst + log + kvittering


def test_uventet_fejl_naevner_ikke_indholdet(v, monkeypatch):
    def hent(*a):
        raise RuntimeError("hemmelig/sti.jpg")
    monkeypatch.setattr(storage, "hent", hent)
    f = v.fejl("UVENTET")
    assert "hemmelig" not in str(f) and "RuntimeError" in str(f) and f.__suppress_context__


def test_fuld_disk(v, monkeypatch):
    monkeypatch.setattr(kopi, "_pak", lambda *a: (_ for _ in ()).throw(OSError(28, "x", "/hemmelig")))
    assert "hemmelig" not in str(v.fejl("DISK"))


# --- afbrydelse --------------------------------------------------------------------------------------------------------
BARN = """
import json, pwd, sys, types
from datetime import datetime
mappe, environ, hjem, programmer, nu = sys.argv[1:]
sys.path.insert(0, mappe)
import kopi, miljoe
pwd.getpwuid = lambda uid: types.SimpleNamespace(pw_dir=hjem)
kopi.PROGRAMMER.update(json.loads(programmer))
try:
    kopi.koer(miljoe.laes(json.loads(environ)), datetime.fromisoformat(nu))
except miljoe.Fejl as e:
    print(e.kode, flush=True)
"""


def start_barn(v):
    """En kørsel i sin egen proces, stoppet midt i pg_dump."""
    v.t["vent"] = True
    v.skriv()
    barn = subprocess.Popen(
        [sys.executable, "-c", BARN, str(MAPPE), json.dumps(v.environ), str(v.tmp / "rigtigt-hjem"),
         json.dumps(kopi.PROGRAMMER), NU.isoformat()], stdout=subprocess.PIPE, text=True)
    slut = time.monotonic() + 20
    while not any(p.name == "db.dump" and p.stat().st_size for p in v.arbejde()):
        assert barn.poll() is None and time.monotonic() < slut
        time.sleep(0.02)
    return barn


def lever(pid):
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False


def ryd_barn(v, barn):
    barn.kill()
    barn.wait()
    barn.stdout.close()
    for k in v.kald("pg_dump") + v.kald("caffeinate"):  # testens egne programmer
        if lever(k["pid"]):
            os.kill(k["pid"], signal.SIGKILL)


@pytest.mark.parametrize("signalet", [signal.SIGTERM, signal.SIGINT, signal.SIGHUP])
def test_afbrydelse_rydder_op(v, signalet):
    v.gammel(NU - timedelta(days=200))
    barn = start_barn(v)
    try:
        barn.send_signal(signalet)
        barn.send_signal(signalet)  # et utålmodigt andet tryk må ikke afbryde oprydningen
        assert barn.communicate(timeout=20)[0] == "AFBRUDT\n"
        v.intet_tabt()
        assert not any(lever(k["pid"]) for k in v.kald("pg_dump") + v.kald("caffeinate"))
    finally:
        ryd_barn(v, barn)


@pytest.mark.parametrize("fejler", [False, True])
@pytest.mark.parametrize("hvor", ["foer", "i"])
def test_signal_lige_foer_oprydningen(v, monkeypatch, fejler, hvor):
    """Signalet rammer, efter kopien er slut, men før signalerne ignoreres."""
    rigtig, sendt = programmer.afslut, []

    def afslut():
        if not sendt:
            sendt.append(1)
            assert v.arbejde()
            os.kill(os.getpid(), signal.SIGTERM)
        rigtig()
    if hvor == "i":  # ét skridt senere: et program, der skriver, lever stadig under den første rydning
        ryd, kald = kopi.ryd_arbejde, []

        def ryd_arbejde(m):
            kald.append(1)
            if len(kald) == 2:
                raise Fejl("RESTER", "x")
            ryd(m)
        monkeypatch.setattr(kopi, "ryd_arbejde", ryd_arbejde)
    monkeypatch.setattr(programmer, "afslut", afslut)
    if fejler:
        v.t["pg_restore_fejl"] = "-a"
    with pytest.raises(Fejl) as fanget:
        v.koer()
    assert fanget.value.kode == ("RESTER" if hvor == "i" else "AFBRUDT")
    v.intet_tabt()


def test_program_der_haenger_giver_kaldets_kode(v, monkeypatch):
    monkeypatch.setattr(programmer, "LANG", 0.3)
    monkeypatch.setitem(programmer.PROGRAMMER, "age", [sys.executable, "-S", "-c",
                                                       "import os, time; os.close(1); time.sleep(60)"])
    for handling in (lambda: programmer.laes_fra("RUNDTUR", "age", env={}, mappe=v.tmp, laeser=lambda f: f.read()),
                     lambda: programmer.skriv_til("RUNDTUR", "age", env={}, mappe=v.tmp, skriver=lambda f: f.write(b"x"))):
        with pytest.raises(Fejl) as fanget:
            handling()
        assert fanget.value.kode == "RUNDTUR" and not programmer._koerende


HAENGER = {"midt i udskriften": "import sys, time; sys.stdout.buffer.write(b'x' * 9); sys.stdout.flush(); time.sleep(60)",
           "laeser aldrig": "import time; time.sleep(60)",
           "og ignorerer SIGTERM": "import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(60)",
           "et barn holder roeret": "import subprocess, sys; subprocess.run([sys.executable, '-c', 'import time; time.sleep(60)'])"}


@pytest.mark.parametrize("program", HAENGER.values(), ids=HAENGER.keys())
def test_program_der_haenger_midt_i_stroemmen(v, monkeypatch, program):
    monkeypatch.setattr(programmer, "LANG", 0.5)
    monkeypatch.setitem(programmer.PROGRAMMER, "age", [sys.executable, "-S", "-c", program])

    def laes(f):  # som de rigtige læsere: en afkortet strøm er en fejl med sin egen kode
        f.read()
        raise Fejl("PAKKE", "x")
    begyndt = time.monotonic()
    for handling in (lambda: programmer.laes_fra("RUNDTUR", "age", env={}, mappe=v.tmp, laeser=laes),
                     lambda: programmer.laes_fra("RUNDTUR", "age", env={}, mappe=v.tmp, laeser=lambda f: f.read()),
                     lambda: programmer.skriv_til("RUNDTUR", "age", env={}, mappe=v.tmp,
                                                  skriver=lambda f: f.write(b"x" * 10**7))):
        with pytest.raises(Fejl) as fanget:
            handling()
        assert (fanget.value.kode, fanget.value.tekst) == ("RUNDTUR", "age svarede ikke i tide")
        assert not programmer._koerende
    assert time.monotonic() - begyndt < 30


def test_en_rigtig_fejl_bliver_ikke_til_en_tidsgraense(v, monkeypatch):
    """Programmet er død af sin egen fejl, men læseren er først færdig efter fristen."""
    monkeypatch.setattr(programmer, "LANG", 0.5)
    monkeypatch.setitem(programmer.PROGRAMMER, "age", [sys.executable, "-S", "-c", "import sys; sys.exit(3)"])
    for handling in (lambda: programmer.laes_fra("RUNDTUR", "age", env={}, mappe=v.tmp, laeser=lambda f: time.sleep(1)),
                     lambda: programmer.skriv_til("RUNDTUR", "age", env={}, mappe=v.tmp, skriver=lambda f: time.sleep(1))):
        with pytest.raises(Fejl) as fanget:
            handling()
        assert fanget.value.tekst == "age sluttede med kode 3"


def test_en_langsom_laeser_af_et_faerdigt_program_stoppes_ikke(v, monkeypatch):
    monkeypatch.setattr(programmer, "LANG", 0.5)
    monkeypatch.setitem(programmer.PROGRAMMER, "age", [sys.executable, "-S", "-c", "print('x')"])
    assert programmer.laes_fra("RUNDTUR", "age", env={}, mappe=v.tmp, laeser=lambda f: time.sleep(1) or f.read()) == b"x\n"


@pytest.mark.parametrize("kode", [0, 3])
def test_et_faerdigt_program_hvis_barn_holder_roeret(v, monkeypatch, kode):
    monkeypatch.setattr(programmer, "LANG", 0.5)
    monkeypatch.setitem(programmer.PROGRAMMER, "age", [
        sys.executable, "-S", "-c", "import subprocess, sys; subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)']); "
        f"sys.exit({kode})"])
    begyndt = time.monotonic()
    try:
        assert programmer.laes_fra("RUNDTUR", "age", env={}, mappe=v.tmp, laeser=lambda f: f.read()) == b"" and kode == 0
    except Fejl as e:
        assert e.tekst == "age sluttede med kode 3"
    assert time.monotonic() - begyndt < 30


@pytest.mark.parametrize("t", [{"vent": True}, {"dryp": True}])
def test_samlet_graense_for_en_kopi(v, t, monkeypatch):
    """Et program eller en server, der hænger, giver en almindelig Fejl, og intet ligger tilbage."""
    v.gammel(NU - timedelta(days=7))
    v.t = t
    v.skriv()
    begyndt = time.monotonic()
    with pytest.raises(Fejl) as fanget, monkeypatch.context() as p:
        if "dryp" in t:
            p.setattr(storage, "boetter", lambda m: time.sleep(60))
        kopi.koer(v.m(), NU, graense=2)
    assert fanget.value.kode == "TID" and time.monotonic() - begyndt < 30
    v.intet_tabt()
    v.t = {}
    assert v.koer()["rimelig"]


def test_sidste_svar_skrives_mens_laasen_holdes(v, monkeypatch):
    rigtig, holdt = kopi.gem_svar, []

    def gem_svar(*a):
        with pytest.raises(Fejl), miljoe.laas(v.m()):
            pass
        holdt.append(a[2])
        rigtig(*a)
    monkeypatch.setattr(kopi, "gem_svar", gem_svar)
    v.koer()
    v.personer = 1
    v.fejl("FALD", NU + timedelta(days=1))
    assert holdt == [NAVN]  # kun en god kopi noteres


def test_kill_9_og_naeste_koersel(v):
    v.gammel(NU - timedelta(days=7))
    barn = start_barn(v)
    try:
        barn.kill()
        barn.wait()
        assert v.arbejde()  # klartekst ligger tilbage, og det forladte barn lever måske endnu
        v.t = {}
        assert v.koer(NU + timedelta(hours=1))["rimelig"]
        v.intet_tabt()
    finally:
        ryd_barn(v, barn)


def test_signaler_gendannes(v):
    foer = [signal.getsignal(s) for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)]
    maske = os.umask(0o022)
    try:
        v.koer()
        assert os.umask(0o022) == 0o022
    finally:
        os.umask(maske)
    assert [signal.getsignal(s) for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)] == foer

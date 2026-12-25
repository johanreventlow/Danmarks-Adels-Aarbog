"""Operatørlaget til importstarten (tools/7b-importstart/importstart.py). Uden database: kæden, psql og R er attrapper. Hele forløbet er øvet på en
lokal kopi af prod (runbook §8.4); her prøves det, der skal standse operatøren. Ligger her, fordi CI samler Python-tests i denne mappe."""
import importlib.util
import json
import os
import pty
import re
import threading
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[4]
spec = importlib.util.spec_from_file_location("importstart", REPO / "tools/7b-importstart/importstart.py")
ims = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ims)

IMP, AKT = "11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"
MAAL = {"base": "kopi", "base_oid": "1", "system_identifier": "7"}


def tilstand(skriv=None, **over):
    return {"import": {"id": IMP, "status": "delvist skrevet", "koersel": 1}, "andre_aabne_importer": 0, "aabne_batches": 0, "kandidatkoersler": 0, "skriv": skriv or {},
            "importens_levende": 0, "importens_synlige": 0, "importens_udgivne_biografier": 0, "importens_aktive_slaegter": 0, "overgang_nr": 0,
            "rygrad_profil": {"id": 1, "profile_id": "rygrad", "profile_sha256": "c" * 64}, "importens_fremmede_medlemskaber": 0, "basen": {"person": 100, "change_set": 5, "change_event": 9},
            "redaktoerer": [AKT], "mangler_rettighed": 0, **over}


class Attrap(ims.Importstart):
    """Basen er self.t; kæden er en liste af svar. Kald, der ville ramme databasen, noteres i self.kald."""

    def __init__(self, tmp, forventet=None, svar=(), maal="lokal:kopi"):
        super().__init__(maal, forventet or {"trin": {}}, tmp / "7b-importstart")
        self.t, self.svar, self.kald = tilstand(), list(svar), []
        self.log.mkdir(parents=True, exist_ok=True)

    def psql(self, navn, fil, **var):
        assert Path(fil).exists(), fil
        if navn in ("analyse", "fortryd-preview"):
            self.kald.append(navn)
        return json.dumps(MAAL if navn == "maal" else self.t)

    def kaede(self, navn, kaede, *arg):
        self.kald.append("kaede")
        x = self.svar.pop(0)
        if isinstance(x, BaseException):
            raise x
        return x(self) if callable(x) else x

    def r(self, navn, script, *arg, **kw):
        self.kald.append(navn)
        if "--ud" in arg:
            ims.skriv_json(arg[arg.index("--ud") + 1], {"id": IMP})
        return ims.subprocess.CompletedProcess([], 0, '{"status": "finalized"}', "")

    def tjek_filer(self):
        pass


def stop(kode, f, *a, **kw):
    with pytest.raises(ims.Stop) as e:
        f(*a, **kw)
    assert e.value.kode == kode, str(e.value)
    return str(e.value)


@pytest.fixture
def hjem(tmp_path, monkeypatch):
    """Et tomt hjem, så ingen test kan læse den rigtige ~/.Renviron eller skrive i den rigtige ~/.private; ethvert underkald er en fejl."""
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.delenv("IMPSTART_PRIVAT_ROD", raising=False)
    monkeypatch.setattr(ims.subprocess, "run", lambda *a, **k: pytest.fail("der blev kaldt et underprogram"))
    return tmp_path


# --- det, der afvises, før der er en forbindelse ---------------------------------------------------------------------------------
@pytest.mark.parametrize("trin", [*ims.GRUPPER, *ims.OVERGANGE, "fortryd"])
@pytest.mark.parametrize("maal", ["prod", "lokal:kopi"])
def test_uden_flaget_koeres_intet(hjem, capsys, maal, trin):
    assert ims.main([maal, trin]) == 2
    assert "IMPSTART_FLAG_MANGLER" in capsys.readouterr().err
    assert not (hjem / ".private").exists()


@pytest.mark.parametrize("argv", [[], ["prod"], ["lokal:", "--foer"], ["lokal:X;y", "--foer"], ["stage", "--foer"], ["prod", "opret", "--foer"], ["prod", "personerne"], ["prod", "klargoer"]])
def test_maalet_og_trinnet_skal_skrives(hjem, argv):
    with pytest.raises(SystemExit) as e:
        ims.main(argv)
    assert e.value.code == 2


@pytest.mark.parametrize("trin", list(ims.GRUPPER))
@pytest.mark.parametrize("aaben", [(), ("GATE_REGISTRERING_UNDERSTOETTET",), ("TILLAEG_UNDERSTOETTET",)])
def test_lukket_vagt_stopper_hvert_skrivende_prodtrin(hjem, monkeypatch, capsys, trin, aaben):
    for v in aaben:
        monkeypatch.setattr(ims.ric, v, True)
    foer = {v: getattr(ims.ric, v) for v in ims.VAGTER}
    assert ims.main(["prod", trin, "--jeg-mener-det"]) == 1
    err = capsys.readouterr().err
    assert "IMPSTART_VAGT_LUKKET" in err and "§8.4" in err
    assert {v: getattr(ims.ric, v) for v in ims.VAGTER} == foer
    assert not (hjem / ".private").exists()


def test_testindstillinger_gaelder_ikke_prod(hjem, monkeypatch, capsys):
    assert ims.main(["prod", "--foer", "--skriv-maaling", "x.json"]) == 2
    monkeypatch.setenv("IMPSTART_PRIVAT_ROD", str(hjem))
    assert ims.main(["prod", "--foer"]) == 2
    assert capsys.readouterr().err.count("IMPSTART_TESTFLAG") == 2


# --- et ja kommer kun fra en terminal ------------------------------------------------------------------------------------------------
def test_ja_fra_et_roer_eller_en_variabel_afvises(monkeypatch):
    laes, skriv = os.pipe()
    os.write(skriv, b"ja\n")
    monkeypatch.setenv("JA", "ja")
    monkeypatch.setattr(ims.sys, "stdin", os.fdopen(laes))
    stop("IMPSTART_INGEN_TERMINAL", ims.spoerg_ja, "PROD?")
    os.close(skriv)


@pytest.mark.parametrize("foer, svar, kode", [("", "ja", 0), ("", "nej", 3), ("", "", 3), ("", "j", 3), ("", "JA", 3),
                                               ("ja\n", "nej", 3), ("ja\nja\n", "ja", 0), ("ja\n", "", 3)])   # `foer` er tastet, før der spørges
def test_kun_ordet_ja_ved_terminalen(foer, svar, kode):
    vent, klar = os.pipe()
    pid, fd = pty.fork()
    if pid == 0:   # barnet har en rigtig terminal
        try:
            os.read(vent, 1)
            ims.sys.stdin, ims.sys.stdout = open(0, closefd=False), open(1, "w", closefd=False)   # pytest har byttet dem ud
            ims.spoerg_ja("PROD?")
        except ims.Stop as e:
            os._exit(3 if e.kode == "IMPSTART_NEJ" else 4)
        except BaseException:
            os._exit(5)
        os._exit(0)
    os.write(fd, foer.encode())
    ud = b""
    while ud.count(b"ja") < foer.count("ja"):   # terminalens ekko: først nu ligger det tastede i dens buffer (på Linux lidt efter os.write)
        ud += os.read(fd, 1024)
    os.write(klar, b"x")
    while b"Skriv ja" not in ud:
        nyt = os.read(fd, 1024)
        assert nyt, "barnet sluttede uden at spørge"
        ud += nyt
    os.write(fd, svar.encode() + b"\n")
    threading.Thread(target=_toem, args=(fd,), daemon=True).start()   # ellers kan barnet ikke afslutte sin terminal
    st = os.waitpid(pid, 0)[1]
    os.close(vent), os.close(klar)
    assert os.WIFEXITED(st) and os.WEXITSTATUS(st) == kode


def _toem(fd):
    try:
        while os.read(fd, 1024):
            pass
    except OSError:
        pass


def test_prod_spoerger_foer_der_skrives(tmp_path, monkeypatch):
    m = tmp_path / "m.json"
    ims.skriv_json(m, {"operations": [{"dependency_class": "fact_create"}] * 2})
    a = Attrap(tmp_path, {"trin": {"s7a": {"foer": {}, "operationer": {"fact_create": 2}}}}, maal="prod")
    monkeypatch.setattr(ims, "spoerg_ja", lambda s: (_ for _ in ()).throw(ims.Stop("IMPSTART_NEJ", "")))
    stop("IMPSTART_NEJ", a.skriv_trin, "s7a", m, "0" * 64)
    assert a.kald == []


# --- forkert base ------------------------------------------------------------------------------------------------------------------------
def test_forkert_base_afvises(tmp_path, monkeypatch):
    monkeypatch.setattr(ims.lk, "lokalt_miljoe", lambda e: {k: v for k, v in e.items() if k in ims.lk.TILLADTE})
    a = Attrap(tmp_path)
    a.forbind()
    b = Attrap(tmp_path)
    b.psql = lambda navn, fil, **v: json.dumps({**MAAL, "base_oid": "2"} if navn == "maal" else a.t)
    stop("IMPSTART_FORKERT_BASE", b.forbind)


def test_lokal_paa_en_server_afvises(tmp_path, monkeypatch):
    monkeypatch.setenv("PGHOST", "db.xjnvdhajfyrcytatnzos.supabase.co")
    a = Attrap(tmp_path)
    a.psql = lambda *x, **y: pytest.fail("forbandt")
    stop("KAEDE_LOKAL_KOPI_AFVIST", a.forbind)


GOD = {"HOST": "aws.pooler.supabase.com", "PORT": "5432", "USER": "postgres.xjnvdhajfyrcytatnzos", "PASSWORD": "opdigtet-kode"}


@pytest.mark.parametrize("over", [{"HOST": "localhost"}, {"HOST": "ond.supabase.com.eksempel.dk"}, {"USER": "postgres.etandetprojekt"}, {"PORT": "6543"}, {"SSLMODE": "disable"}, {"PASSWORD": ""}])
def test_forkert_prodforbindelse_afvises_uden_at_naevne_vaerdier(tmp_path, over):
    f = tmp_path / "Renviron"
    f.write_text("".join(f"SUPABASE_{k}={v}\n" for k, v in {**GOD, **over}.items()))
    tekst = stop("IMPSTART_FORBINDELSE", ims.supabase_miljoe, f)
    assert "opdigtet-kode" not in tekst and "etandetprojekt" not in tekst


def test_prodforbindelsen(tmp_path):
    f = tmp_path / "Renviron"
    f.write_text("ANDET=1\n" + "".join(f'SUPABASE_{k}="{v}"\n' for k, v in GOD.items()))
    assert ims.supabase_miljoe(f) == {"PGHOST": GOD["HOST"], "PGPORT": "5432", "PGUSER": GOD["USER"], "PGPASSWORD": GOD["PASSWORD"], "PGDATABASE": "postgres", "PGSSLMODE": "require"}


# --- antal ------------------------------------------------------------------------------------------------------------------------------------
def test_afvigende_antal_stopper_foer_der_skrives(tmp_path, capsys):
    m = tmp_path / "m.json"
    ims.skriv_json(m, {"operations": [{"dependency_class": "fact_create"}] * 3})
    f = {"trin": {"s7a": {"foer": {"INSERT person": 99}, "operationer": {"fact_create": 2}}}}
    a = Attrap(tmp_path, f)
    a.t = tilstand({"INSERT person": 98, "INSERT fact": 1})
    stop("IMPSTART_ANTAL_AFVIGER", a.skriv_trin, "s7a", m, "0" * 64)
    err = capsys.readouterr().err
    assert "AFVIGER INSERT person: ventet 99, fundet 98" in err and "AFVIGER INSERT fact: ventet 0, fundet 1" in err
    a.t = tilstand({"INSERT person": 99})
    stop("IMPSTART_ANTAL_AFVIGER", a.skriv_trin, "s7a", m, "0" * 64)   # manifestet vil skrive tre, kopiprøven skrev to
    assert a.kald == []


def test_flere_personer_i_basen_er_ingen_afvigelse(tmp_path):
    a = Attrap(tmp_path, {"trin": {"s7a": {"foer": {"INSERT person": 99}}}})
    a.t = tilstand({"INSERT person": 99}, basen={"person": 5000})
    a.tjek_antal("s7a")


@pytest.mark.parametrize("felt", ["importens_levende", "importens_synlige", "importens_udgivne_biografier", "importens_aktive_slaegter", "importens_fremmede_medlemskaber"])
def test_levende_synlige_og_andre_slaegter_stopper(tmp_path, felt):
    a = Attrap(tmp_path, {"trin": {"s7a": {"foer": {}}}})
    a.t = tilstand(**{felt: 1})
    stop("IMPSTART_IMPORTEN_BRYDER_REGEL", a.tjek_antal, "s7a")


# --- rækkefølge, afbrydelse og genstart -----------------------------------------------------------------------------------------------------------
@pytest.fixture
def koersel(tmp_path, monkeypatch):
    """Trinnet `placering`: kæden venter ved to trin; attrappens base får sine rækker, når trinnets autorisation er brugt."""
    f = {"trin": {"09-header_evidence": {"foer": {}, "operationer": {"header_evidence": 1}}, "10-record_placement": {"foer": {"INSERT a": 1}, "operationer": {"record_placement": 1}},
                  "efter placering": {"foer": {"INSERT a": 1, "INSERT b": 1}}}}

    def ny(*svar):
        a = Attrap(tmp_path, f, svar)
        a.maal = MAAL
        monkeypatch.setattr(a, "forbind", lambda: None)
        monkeypatch.setattr(a, "fsha", lambda: ("1", "2"))
        monkeypatch.setattr(a, "s3_arg", lambda: [])
        return a
    rod = tmp_path / "7b-importstart/lokal-kopi"
    (rod / "fase2").mkdir(parents=True)
    trin = [("09-header_evidence", "header_evidence"), ("10-record_placement", "record_placement")]
    for navn, k in trin:
        ims.skriv_json(rod / f"fase2/{navn}.json", {"operations": [{"dependency_class": k}]})
    ims.skriv_json(rod / "fase2/kaede.json", {"steps": [{"navn": n, "manifest": f"{n}.json", "preview_sha256": "0" * 64} for n, _ in trin]})
    ims.skriv_json(rod / "faerdige-trin.json", ["opret", "kilder", "laesning"])
    return ny


def vent(ved, skriv):
    def f(a):
        a.t = tilstand(skriv)
        return {"status": "venter_paa_autorisation", "stoppet_ved": ved}
    return f


def faerdig(a):
    a.t = tilstand({"INSERT a": 1, "INSERT b": 1})
    return {"status": "faerdig"}


def test_trin_kan_ikke_springes_over_eller_koeres_to_gange(koersel, capsys):
    a = koersel()
    stop("IMPSTART_RAEKKEFOELGE", a.udfoer, "personer")
    a.udfoer("laesning")
    assert a.kald == [] and "allerede færdigt" in capsys.readouterr().out


def test_afbrudt_trin_og_genstart(koersel):
    a = koersel(vent("09-header_evidence", {}), KeyboardInterrupt())   # afbrudt, mens 09 bliver skrevet
    with pytest.raises(KeyboardInterrupt):
        a.udfoer("placering")
    assert a.faerdige() == ["opret", "kilder", "laesning"]
    b = koersel(vent("10-record_placement", {"INSERT a": 1}), faerdig)   # 09 nåede at blive skrevet og skrives ikke igen
    b.udfoer("placering")
    assert b.faerdige()[-1] == "placering" and b.kald == ["kaede", "autoriser-10-record_placement", "10-record_placement-skriv", "kaede"]


def test_autorisationen_bruges_med_det_samme(koersel):
    """Den lever kun i 10 minutter: hverken ANALYZE eller en gentaget kæde må ligge mellem udstedelse og skrivning (op til 6 minutter ved 40 ms)."""
    a = koersel(vent("09-header_evidence", {}), vent("10-record_placement", {"INSERT a": 1}), faerdig)
    a.udfoer("placering")
    for trin in ("09-header_evidence", "10-record_placement"):
        assert a.kald[a.kald.index(f"autoriser-{trin}") + 1] == f"{trin}-skriv"
    assert a.kald.count("kaede") == 3


@pytest.mark.parametrize("nyt_manifest, spurgt", [(False, 1), (True, 2)])
def test_et_sent_ja_giver_en_ny_kontrol_men_intet_nyt_spoergsmaal(koersel, monkeypatch, nyt_manifest, spurgt):
    ur, spm = [0.0], []
    monkeypatch.setattr(ims.time, "monotonic", lambda: ur[0])
    monkeypatch.setattr(ims, "tjek_terminal", lambda: None)

    def ja(tekst):
        spm.append(tekst)
        ur[0] += 3600 if len(spm) == 1 else 1

    def igen(a):
        if nyt_manifest:   # kæden bygger et andet manifest: det gamle ja gælder ikke
            ims.skriv_json(a.k2 / "10-record_placement.json", {"operations": [{"dependency_class": "record_placement", "ny": 1}]})
        return vent("10-record_placement", {"INSERT a": 1})(a)
    monkeypatch.setattr(ims, "spoerg_ja", ja)
    a = koersel(vent("10-record_placement", {"INSERT a": 1}), igen, faerdig)
    a.prod = True
    a.placering()
    assert a.kald == ["kaede", "kaede", "autoriser-10-record_placement", "10-record_placement-skriv", "kaede"] and len(spm) == spurgt


def test_status_aendret_mens_der_blev_spurgt(koersel, monkeypatch):
    a = koersel(vent("10-record_placement", {"INSERT a": 1}))
    a.prod = True
    monkeypatch.setattr(ims, "spoerg_ja", lambda s: a.t["import"].update(status="fortrudt"))
    stop("IMPSTART_STATUS", a.placering)
    assert a.kald == ["kaede"]


def test_afvigelse_efter_trinnet_noterer_det_ikke_som_faerdigt(koersel):
    def for_meget(a):
        a.t = tilstand({"INSERT a": 1, "INSERT b": 2})
        return {"status": "faerdig"}
    a = koersel(for_meget)
    stop("IMPSTART_ANTAL_AFVIGER", a.udfoer, "placering")
    assert "placering" not in a.faerdige()


def test_kaedens_fejl_vises_kun_som_koder(koersel):
    a = koersel({"status": "stoppet", "stoppet_ved": "09-header_evidence", "fejl": "KAEDE_NOGET_GALT: Opdigtet Navn fra bogen"})
    tekst = stop("IMPSTART_KAEDEN_STOPPET", a.udfoer, "placering")
    assert "KAEDE_NOGET_GALT" in tekst and "Opdigtet" not in tekst


def test_statistikken_er_frisk_foer_kaeden_arket_og_fortrydelsen(tmp_path):
    """Øvelsen: med gammel statistik ramte et opslag prods grænse på 2 minutter lige efter en stor indsættelse."""
    a = Attrap(tmp_path)
    a.py = lambda navn, *arg, **kw: (a.kald.append(navn), type("R", (), {"stdout": "{}", "stderr": ""}))[1]
    ims.Importstart.kaede(a, "l1b", tmp_path / "k.json")
    assert a.kald == ["analyse", "kaede-l1b"]
    a.kald.clear()
    a.preview = lambda: (a.kald.append("fortryd-preview"), {"afvigelser": 1, "grunde": {}})[1]
    stop("IMPSTART_FORTRYD_AFVIGELSE", a.fortryd)
    assert a.kald == ["analyse", "fortryd-preview"]
    b = svar_attrap(tmp_path / "b", _pakke(True))
    stop("KAEDE_FORSLAG_IKKE_GODKENDT", b.indlaes_svar)
    assert b.kald[:2] == ["analyse", "ark-byg"]


# --- udgivelsen -----------------------------------------------------------------------------------------------------------------------
SKREVET = {"INSERT person": 137, "INSERT narrative": 92, "INSERT slaegt": 3}
SYNLIG = {"importens_synlige": 137, "importens_udgivne_biografier": 92, "importens_aktive_slaegter": 3}


def status(st, **over):
    return tilstand(SKREVET, **{"import": {"id": IMP, "status": st, "koersel": 1}, **over})


@pytest.fixture
def udgivelse(tmp_path, monkeypatch):
    def byg(st, efter, faerdige=tuple(ims.GRUPPER), maal="lokal:kopi", backup="", **over):
        a = Attrap(tmp_path, {"trin": {"efter familier": {"foer": SKREVET}}}, maal=maal)
        a.maal, a.t = MAAL, status(st, **over)
        a.backup = lambda t: backup
        a.overgangsmanifest = lambda navn, klasse, payload: (a.kald.append((klasse, payload)), tmp_path / "manifest.json")[1]
        (tmp_path / "manifest.json").write_text("{}")
        ims.skriv_json(a.rod / "faerdige-trin.json", list(faerdige))
        r = a.r

        def koer(navn, script, *arg, **kw):
            r(navn, script, *arg, **kw)
            if navn.endswith("-skriv"):
                a.t = efter
        a.r = koer
        return a
    return byg


def test_udgiv_proeves_foerst_og_kontrollerer_hvad_laeserne_kan_se(udgivelse, capsys):
    a = udgivelse("skrevet", status("publiceret", **SYNLIG))
    a.overgang("udgiv")
    assert a.kald == ["analyse", ("import_activate", {"status_foer": "skrevet", "overgang_nr": 0}), "udgiv-proeve", "autoriser-udgiv", "udgiv-skriv"]
    assert "137 personer, 92 biografier, 3 slægter" in capsys.readouterr().out


def test_skjul_tager_udgivelsen_tilbage(udgivelse):
    a = udgivelse("publiceret", status("skjult igen"), overgang_nr=1, **SYNLIG)
    a.overgang("skjul")
    assert ("import_hide", {"status_foer": "publiceret", "overgang_nr": 1}) in a.kald and a.kald[-1] == "skjul-skriv"


@pytest.mark.parametrize("navn,st", [("udgiv", "delvist skrevet"), ("udgiv", "fortrudt"), ("skjul", "skrevet"), ("skjul", "fortrudt")])
def test_udgivelse_fra_forkert_status_afvises(udgivelse, navn, st):
    a = udgivelse(st, None)
    stop("IMPSTART_STATUS", a.overgang, navn)
    assert a.kald == []


@pytest.mark.parametrize("navn, st, synlig", [("udgiv", "publiceret", SYNLIG), ("skjul", "skjult igen", {}), ("fortryd", "fortrudt", {})])
def test_samme_kommando_igen_efter_en_afbrydelse_kontrollerer_og_skriver_intet(udgivelse, capsys, navn, st, synlig):
    """Forbindelsen kan ryge, efter at databasen har skrevet, men før scriptet har set det."""
    def koer(**over):
        a = udgivelse(st, None, maal="prod", **{**synlig, **over})
        a.fortryd() if navn == "fortryd" else a.overgang(navn)
        assert a.kald == []
    koer()
    assert f"OK {navn}: er allerede sket" in capsys.readouterr().out
    stop("IMPSTART_SYNLIGHED", koer, importens_synlige=1)
    if navn == "udgiv":
        stop("IMPSTART_IMPORTEN_BRYDER_REGEL", koer, importens_levende=1)
    else:
        koer(importens_levende=1)
        assert "BEMÆRK IMPSTART_IMPORTEN_BRYDER_REGEL" in capsys.readouterr().err


@pytest.mark.parametrize("st, ord_", [("forberedt", "intet at fortryde"), ("publiceret", "først skjules"), (None, "")])
def test_fortryd_foelger_serverens_startstatus(udgivelse, st, ord_):
    """private.import_overgang_startstatus('import_reverse') i schema.sql: en import, der kun er oprettet, kan ikke fortrydes."""
    a = udgivelse(st, None)
    a.t["import"] = st and a.t["import"]
    assert ord_ in stop("IMPSTART_FORTRYD_STATUS", a.fortryd)
    assert a.kald == []


def test_kun_vejen_tilbage_faar_en_laengere_tidsgraense(tmp_path):
    """Slutprøven: på en meget travl maskine ramte fortrydelsen basens grænse på 2 minutter pr. kald."""
    a = Attrap(tmp_path)
    a.maal = MAAL
    (tmp_path / "m.json").write_text("{}")
    assert "--tidsgraense-min" not in a.apply_arg(tmp_path / "m.json", "0" * 64)
    assert a.apply_arg(tmp_path / "m.json", "0" * 64, tilbage=True)[-2:] == ["--tidsgraense-min", ims.TIDSGRAENSE_MIN]
    assert f"statement_timeout = '{ims.TIDSGRAENSE_MIN}min'" in (ims.HER / "fortryd_preview.sql").read_text()


@pytest.mark.parametrize("navn", ["udgiv", "skjul", "fortryd"])
def test_tidsgraensen_foelger_med_i_kaldene(udgivelse, navn):
    a = udgivelse({"udgiv": "skrevet"}.get(navn, "publiceret" if navn == "skjul" else "skrevet"),
                  {"udgiv": status("publiceret", **SYNLIG), "skjul": status("skjult igen"), "fortryd": status("fortrudt")}[navn], **({} if navn != "skjul" else SYNLIG))
    r, arg = a.r, []

    def koer(kald, script, *x, **kw):
        if script.name == "apply_reimport.R":
            arg.append("--tidsgraense-min" in x)
            if kald == "fortryd":
                a.t = status("fortrudt")
        r(kald, script, *x, **kw)
    a.r = koer
    a.preview = lambda: {"afvigelser": 0, "grunde": {}, "preview_sha256": "0" * 64, "payload": {}}
    a.fortryd() if navn == "fortryd" else a.overgang(navn)
    assert arg and set(arg) == {navn != "udgiv"}


def test_en_halvfaerdig_import_udgives_ikke(udgivelse):
    a = udgivelse("skrevet", None, faerdige=list(ims.GRUPPER)[:-1])
    stop("IMPSTART_RAEKKEFOELGE", a.overgang, "udgiv")
    assert a.kald == []


def test_udgiv_kraever_frisk_backup_i_prod_og_et_ja(udgivelse, monkeypatch):
    a = udgivelse("skrevet", None, maal="prod", backup="der er gemt noget siden sidste backup")
    stop("IMPSTART_FOER", a.overgang, "udgiv")
    assert a.kald == []
    a = udgivelse("skrevet", None, maal="prod")

    def nej(tekst):
        raise ims.Stop("IMPSTART_NEJ", "nej")
    monkeypatch.setattr(ims, "spoerg_ja", nej)
    stop("IMPSTART_NEJ", a.overgang, "udgiv")
    assert a.kald[-1] == "udgiv-proeve"


@pytest.mark.parametrize("fejl,kode", [({"importens_synlige": 136}, "IMPSTART_SYNLIGHED"), ({"importens_udgivne_biografier": 0}, "IMPSTART_SYNLIGHED"),
                                       ({"importens_levende": 1}, "IMPSTART_IMPORTEN_BRYDER_REGEL")])
def test_halv_udgivelse_opdages(udgivelse, fejl, kode):
    a = udgivelse("skrevet", status("publiceret", **{**SYNLIG, **fejl}))
    stop(kode, a.overgang, "udgiv")


# --- nødbremsen: skjul kræver kun rigtig base, rigtig import, flaget og operatørens ja -------------------------------------------------
@pytest.mark.parametrize("over", [{"importens_levende": 1}, {"importens_fremmede_medlemskaber": 2}, {"importens_synlige": 40}, {"importens_udgivne_biografier": 0},
                                  {"importens_aktive_slaegter": 1, "importens_levende": 3}])
def test_skjul_koerer_netop_naar_noget_er_galt(udgivelse, capsys, over):
    efter = {k: v for k, v in over.items() if k in ("importens_levende", "importens_fremmede_medlemskaber")}
    a = udgivelse("publiceret", status("skjult igen", **efter), **{**SYNLIG, **over})
    a.overgang("skjul")
    ud = capsys.readouterr()
    assert a.kald[-1] == "skjul-skriv" and "BEMÆRK IMPSTART_" in ud.err and "OK skjul" in ud.out


def test_skjul_fejler_hvis_noget_stadig_er_synligt(udgivelse):
    a = udgivelse("publiceret", status("skjult igen", importens_synlige=1), **SYNLIG)
    stop("IMPSTART_SYNLIGHED", a.overgang, "skjul")


@pytest.mark.parametrize("navn", ["skjul", "fortryd"])
def test_vejen_tilbage_koerer_uden_den_private_mappe(hjem, monkeypatch, capsys, navn):
    """Ingen kædemappe, ingen forventet.json, forkert kode, ingen backup, vagterne lukket, to redaktører og ingen frisk statistik."""
    st = {"skjul": status("publiceret", **SYNLIG), "fortryd": status("skrevet")}[navn]
    st["redaktoerer"], kald = [AKT, IMP], []
    monkeypatch.setattr(ims, "HER", hjem / "tom")
    monkeypatch.setattr(ims, "kode_sha", lambda: "0" * 64)
    monkeypatch.setattr(ims.lk, "lokalt_miljoe", lambda env: dict(env))
    monkeypatch.setattr(ims.Importstart, "udsted", lambda self, *a: {"id": IMP})

    def psql(self, n, fil, **var):
        if n == "analyse":
            raise ims.Stop("IMPSTART_DELTRIN", "57014")
        return json.dumps({"maal": MAAL, "fortryd-preview": {"afvigelser": 0, "grunde": {}, "preview_sha256": "b" * 64, "payload": {}}}.get(n, st))

    def r(self, n, script, *arg, **kw):
        kald.append(n)
        m = ims.laes(arg[arg.index("--manifest") + 1])
        assert m["import"]["id"] == IMP and m["source"] == st["rygrad_profil"]
        if "--apply" in arg:
            st.update(status({"skjul": "skjult igen", "fortryd": "fortrudt"}[navn]), redaktoerer=[AKT, IMP])
    monkeypatch.setattr(ims.Importstart, "psql", psql), monkeypatch.setattr(ims.Importstart, "r", r)
    assert ims.main(["lokal:kopi", navn, "--jeg-mener-det"]) == 0, capsys.readouterr().err
    ud = capsys.readouterr()
    assert kald[-1] in ("skjul-skriv", "fortryd") and "BEMÆRK statistikken" in ud.err and "BEMÆRK der er 2 redaktører" in ud.err


@pytest.mark.parametrize("skjult", ["rod", "log", "privat"])
def test_skjul_falder_ikke_paa_en_privat_mappe_der_ikke_kan_skrives(hjem, monkeypatch, capsys, skjult):
    """Alt undtagen underprogrammerne er ægte: låsefil, maal.json, logge, manifest og autorisation skal kunne lægges et andet sted."""
    rod = hjem / "privat/7b-importstart/lokal-kopi"
    (rod / "log").mkdir(parents=True)
    laast = {"rod": rod, "log": rod / "log", "privat": hjem / "privat"}[skjult]
    if skjult == "privat":
        monkeypatch.setenv("IMPSTART_PRIVAT_ROD", str(hjem / "privat/findes-ikke"))
    else:
        monkeypatch.setenv("IMPSTART_PRIVAT_ROD", str(hjem / "privat"))
    monkeypatch.setattr(ims.tempfile, "tempdir", str(hjem))
    monkeypatch.setattr(ims.lk, "lokalt_miljoe", lambda env: dict(env))
    st = status("publiceret", **SYNLIG)

    def run(argv, **kw):
        ud = "{}"
        if "--ud" in argv:
            Path(argv[argv.index("--ud") + 1]).write_text(json.dumps({"id": IMP}))
        elif argv[0] == "psql":
            ud = json.dumps(MAAL if argv[-1].endswith("maal.sql") else st)
        elif "--apply" in argv:
            st.update(status("skjult igen"))
        return ims.subprocess.CompletedProcess(argv, 0, ud, "")
    monkeypatch.setattr(ims.subprocess, "run", run)
    laast.chmod(0o500)
    try:
        assert ims.main(["lokal:kopi", "--status"]) == 1   # alt andet end vejen tilbage stopper
        assert "STOP IMPSTART_PRIVAT_MAPPE" in capsys.readouterr().err
        assert ims.main(["lokal:kopi", "skjul", "--jeg-mener-det"]) == 0
    finally:
        laast.chmod(0o700)
    ud = capsys.readouterr()
    assert "OK skjul" in ud.out and "BEMÆRK den private mappe kan ikke skrives" in ud.err


def test_en_uventet_fejl_giver_en_stoplinje_uden_data(hjem, monkeypatch, capsys):
    monkeypatch.setenv("IMPSTART_PRIVAT_ROD", str(hjem))
    monkeypatch.setattr(ims.Importstart, "forbind", lambda self, tilbage=False: {}["Opdigtet Navn"])
    assert ims.main(["lokal:kopi", "--status"]) == 1
    err = capsys.readouterr().err
    assert err.startswith("STOP IMPSTART_UVENTET: KeyError i ") and "Opdigtet" not in err and "Traceback" not in err


def test_vejen_tilbage_i_forkert_privat_mappe_advarer_men_andre_trin_stopper(tmp_path, monkeypatch, capsys):
    a = Attrap(tmp_path)
    monkeypatch.setattr(ims.lk, "lokalt_miljoe", lambda env: dict(env))
    ims.skriv_json(a.rod / "maal.json", {**MAAL, "system_identifier": "8"})
    stop("IMPSTART_FORKERT_BASE", a.forbind)
    a.forbind(tilbage=True)
    assert "BEMÆRK den private mappe" in capsys.readouterr().err


@pytest.mark.parametrize("kode", ["IMPORT_SKJUL_NARRATIV_AENDRET", "NARRATIVE_PUBLICATION_EVENT_STATE_DRIFT"])
def test_en_roert_biografi_faar_en_vej_videre(udgivelse, capsys, kode):
    a = udgivelse("publiceret", None, **SYNLIG)
    a.psql = lambda n, fil, **v: json.dumps([7, 9]) if n == "roerte-biografier" else json.dumps(a.t)

    def r(navn, *arg, **kw):
        raise ims.Stop("IMPSTART_DELTRIN", f"skjul-proeve: exit 1 {kode}")
    a.r = r
    stop("IMPSTART_DELTRIN", a.overgang, "skjul")
    assert (a.rod / "roerte-biografier.txt").read_text() == "/person/7\n/person/9\n"
    assert "2 biografier" in capsys.readouterr().err


def test_vejen_tilbage_er_aldrig_spaerret_af_vagterne(hjem, capsys):
    for trin in ("skjul", "fortryd"):
        ims.main(["prod", trin, "--jeg-mener-det"])
        assert "IMPSTART_VAGT_LUKKET" not in capsys.readouterr().err
    ims.main(["prod", "udgiv", "--jeg-mener-det"])
    assert "IMPSTART_VAGT_LUKKET" in capsys.readouterr().err


def test_en_fortrudt_import_koeres_ikke_videre(koersel):
    a = koersel()
    a.t = tilstand(**{"import": {"id": IMP, "status": "fortrudt", "koersel": 1}})
    stop("IMPSTART_STATUS", a.udfoer, "placering")


# --- svarene ------------------------------------------------------------------------------------------------------------------------------------------
def svar_attrap(tmp_path, pakke):
    a = Attrap(tmp_path)
    (a.kilder / "ark").mkdir(parents=True)
    (a.kilder / "ark/ark.json").write_text("{}")
    (a.kilder / "svar").mkdir()
    (a.kilder / "svar/01.json").write_text("{}")
    ims.skriv_json(a.pakke, {"afgoerelser": []})

    def py(navn, script, *arg, **kw):
        a.kald.append(navn)
        if navn == "ark-indlaes":
            ims.skriv_json(arg[arg.index("--ud") + 1], pakke)
        return type("R", (), {"stdout": json.dumps({"spoergsmaal": {"klausul": 1}, "besvarede": 1, "overfloedige": 0, "ubesvarede": 0, "stilles_igen": {}})})
    a.py = py
    return a


def _pakke(proeve):
    p = {"schema_version": ims.SCHEMA_VERSION, "import_key": "x", "profiles": [], "runner_output": [], "afgoerelser": [{"noegle": "n", "valg": "ja"}]}
    p["svarkilde"] = {"proeve": proeve, "svarfiler": ["a" * 64], "segl_sha256": ""}
    p["svarkilde"]["segl_sha256"] = ims.ric._svarsegl(p)
    return p


def test_forslag_uden_godkendelse_afvises_ogsaa_paa_kopien(tmp_path):
    a = svar_attrap(tmp_path, _pakke(True))
    stop("KAEDE_FORSLAG_IKKE_GODKENDT", a.indlaes_svar)
    assert ims.laes(a.pakke) == {"afgoerelser": []} and "godkendelse-input" not in a.kald


def test_godkendte_svar_bindes(tmp_path):
    a = svar_attrap(tmp_path, _pakke(False))
    a.godkendelse_input = lambda: a.kald.append("input")
    assert a.indlaes_svar() is True and a.indlaes_svar() is False   # anden gang ændrer svarene intet: kortene er stadig åbne


def test_kort_uden_svar_stopper(tmp_path):
    a = Attrap(tmp_path, svar=[{"status": "venter_paa_identitet", "stoppet_ved": "klynge-a", "aabne_kort": [{}, {}]}])
    (a.rod / "godkendelse-input.json").write_text("{}")
    a.pakke.write_text("{}")
    a.fsha, a.s3_arg, a.indlaes_svar = lambda: ("1", "2"), lambda: [], lambda: False
    assert "2 kort" in stop("IMPSTART_KORT_AABNE", a.rygrad, "kandidater")


# --- arbejdsmappen: rent checkout, og højst de to vagter er åbnet lokalt (runbook §8.7) ----------------------------------------------------------------
KAEDE = ".claude/skills/daa-extract/scripts/run_import_chain.py"
LUKKET = "x = 1\nTILLAEG_UNDERSTOETTET = False\nGATE_REGISTRERING_UNDERSTOETTET = False\n"


@pytest.mark.parametrize("kaede, anden, ord_", [
    (LUKKET, "a", ""), (LUKKET.replace("False", "True"), "a", ""), (LUKKET.replace("False", "True", 1), "a", "kun den ene"),
    (LUKKET.replace("False", "True") + "y = 2\n", "a", "andet end de to vagter"), (LUKKET.replace("False", "1"), "a", "andet end"), (LUKKET.replace("False", "True"), "b", "1 filer er ændret")])
def test_foer_godtager_kun_de_to_vagter_som_lokal_aendring(tmp_path, monkeypatch, kaede, anden, ord_):
    repo = tmp_path / "repo"
    (repo / KAEDE).parent.mkdir(parents=True)
    (repo / KAEDE).write_text(LUKKET)
    (repo / "anden.txt").write_text("a")
    monkeypatch.setattr(ims, "REPO", repo), monkeypatch.setattr(ims, "S", (repo / KAEDE).parent)
    for v in [k for k in os.environ if k.startswith("GIT_")]:   # testene kan køre inde fra en git-krog
        monkeypatch.delenv(v)
    a = Attrap(tmp_path)
    a.env = {**os.environ, "GIT_CONFIG_GLOBAL": os.devnull}
    assert "ikke et git-checkout" in a.checkout()
    for arg in (["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-qm", "t"]):
        ims.subprocess.run(["git", *arg], cwd=repo, check=True, env=a.env)
    (repo / KAEDE).write_text(kaede)
    (repo / "anden.txt").write_text(anden)
    (repo / "ny.txt").write_text("en ny fil spærrer ikke")
    assert (ord_ in a.checkout()) if ord_ else a.checkout() == ""


def test_runbookens_kommando_aabner_netop_de_to_vagter():
    runbook = (REPO / ims.RUNBOOK.split(" ")[0]).read_text()
    udtryk = re.search(rf"(?m)^ *sed -i '' -E '([^']+)' {re.escape(KAEDE)}$", runbook)[1]
    ud = ims.subprocess.run(["sed", "-E", udtryk, str(REPO / KAEDE)], check=True, capture_output=True, text=True).stdout   # uden -i: det flag er kun macOS'
    foer, efter = (REPO / KAEDE).read_text().splitlines(), ud.splitlines()
    assert [(a, b) for a, b in zip(foer, efter) if a != b] == [("TILLAEG_UNDERSTOETTET = False", "TILLAEG_UNDERSTOETTET = True"),
                                                               ("GATE_REGISTRERING_UNDERSTOETTET = False", "GATE_REGISTRERING_UNDERSTOETTET = True")]
    assert len(foer) == len(efter)


GODT_SVAR = {"status": "forbindelse_ok", "tidsgraense": "15min", "maa_skrive": True}


@pytest.mark.parametrize("svar, ok", [(GODT_SVAR, True), ({**GODT_SVAR, "tidsgraense": "2min"}, False), ({**GODT_SVAR, "maa_skrive": False}, False), (None, False)])
def test_foer_proever_r_forbindelsen_med_en_ren_laesning(tmp_path, capsys, svar, ok):
    """Skrivningerne går gennem R; ellers blev den forbindelse først brugt, efter at importen var oprettet."""
    a = Attrap(tmp_path, maal="prod")
    a.maal, a.t, a.checkout, a.backup, set_ = MAAL, tilstand(**{"import": None}), lambda: "", lambda t: "", []

    def r(navn, script, *arg, **kw):
        set_.append((script.name, arg))
        if svar is None:
            raise ims.Stop("IMPSTART_DELTRIN", "exit 1 KAEDE_MAAL_AFVIGER")
        return ims.subprocess.CompletedProcess([], 0, json.dumps(svar), "")
    a.r = r
    a.foer() if ok else stop("IMPSTART_FOER", a.foer)
    (script, arg), = set_
    assert script == "apply_reimport.R" and arg[0] == "--proev-forbindelse" and "--apply" not in arg and arg[-2:] == ("--tidsgraense-min", "15")


def test_hver_stopkode_staar_i_runbookens_tabel():
    tekst = (REPO / ims.RUNBOOK.split(" ")[0]).read_text()
    tabel = tekst[tekst.index("**Stop-regler.**"):tekst.index("**Når skjul bliver afvist.**")]
    mappe = REPO / "tools/7b-importstart"
    koder = {k for f in mappe.iterdir() if f.suffix in (".py", ".sql") for k in re.findall(r"\bIMPSTART_[A-Z0-9_]+", f.read_text())} - {"IMPSTART_PRIVAT_ROD"}
    assert len(koder) > 30 and not {k for k in koder if f"`{k}`" not in tabel}


# --- kode og kilder ------------------------------------------------------------------------------------------------------------------------------------------
def test_kodesummen_taaler_kun_vagternes_to_linjer(tmp_path, monkeypatch):
    s = tmp_path / "scripts"
    s.mkdir()
    f = s / "run_import_chain.py"
    monkeypatch.setattr(ims, "S", s), monkeypatch.setattr(ims, "REPO", tmp_path), monkeypatch.setattr(ims, "HER", tmp_path / "tools")
    monkeypatch.setattr(ims, "PROFILER", tmp_path / "ref/reimport-profiles")
    monkeypatch.setattr(ims.ric, "KANDIDAT_SKRIVER", tmp_path / "docs/runbooks/export-import-mentions.sql")
    (tmp_path / "tools").mkdir()
    (tmp_path / "tools/importstart.py").write_text("import run_import_chain")
    (tmp_path / "ref/header-profiles").mkdir(parents=True)
    for n in ("interpretation-predicates.json", "evidence-claims-1.0.json", "header-profiles/header-2018-20-v1.json"):
        (tmp_path / "ref" / n).write_text("{}")
    (tmp_path / "docs/runbooks").mkdir(parents=True)
    (tmp_path / "docs/runbooks/export-import-mentions.sql").write_text("")
    (tmp_path / "packages/core/src").mkdir(parents=True)
    for n in ("matchUdgaver", "navnevarianter", "fields"):
        (tmp_path / f"packages/core/src/{n}.ts").write_text("")

    def sum_af(tekst):
        f.write_text(tekst)
        return ims.kode_sha()
    lukket = "TILLAEG_UNDERSTOETTET = False\nGATE_REGISTRERING_UNDERSTOETTET = False\nx = False\n"
    assert sum_af(lukket) == sum_af(lukket.replace("TET = False", "TET = True"))
    assert sum_af(lukket) != sum_af(lukket.replace("x = False", "x = True"))
    foer = sum_af(lukket)
    (s / "anden_udgave.py").write_text("main må gerne ændre den: importen når den ikke")
    assert ims.kode_sha() == foer
    (s / ".pytest_cache").mkdir()
    (s / ".pytest_cache/README.md").write_text("ligger der kun, når nogen har kørt testene")
    assert ims.kode_sha() == foer


def test_kodesummen_rummer_det_importen_kalder():
    navne = {f.name for f in ims.kodefiler()}
    kaldt = set(re.findall(r'"([a-z_0-9]+\.(?:py|R|sql))"', (REPO / "tools/7b-importstart/importstart.py").read_text()))
    assert kaldt - {"export-import-mentions.sql"} <= navne and {t["udvaelger"] for t in ims.ric.RYGRAD_TRIN if t.get("udvaelger")} <= navne
    assert {"apply_reimport_helpers.R", "lokal_kopi_vagt.sql", "rygrad_skrevet.sql"} <= navne and "segment_flok.py" not in navne


def test_vagterne_findes_paa_den_form_kodesummen_kender():
    kilde = (REPO / ".claude/skills/daa-extract/scripts/run_import_chain.py").read_text()
    assert all(re.search(rf"(?m)^{v} = (True|False)$", kilde) for v in ims.VAGTER)


def test_forkerte_kilder_afvises(tmp_path):
    a = Attrap(tmp_path, {"trin": {}, "kilder": {"rendition": "0", "slaegt_tekster": "0", "ark": "0", "svar": [], "cache_person_post": "0", "cache_slaegt_tekst": "0"}})
    for f in ("r.txt", "s.json", "v.json"):
        (tmp_path / f).write_text("{}")
    (tmp_path / "ark").mkdir()
    (tmp_path / "ark/ark.json").write_text("{}")
    arg = type("A", (), {"rendition": tmp_path / "r.txt", "slaegt_tekster": tmp_path / "s.json", "ark": tmp_path / "ark", "svar": [tmp_path / "v.json"], "s3": tmp_path})
    stop("IMPSTART_KILDER", a.klargoer, arg)
    assert not a.kilder.exists()


def test_forventet_fil_rummer_kun_antal_summer_og_kendte_ord():
    f = ims.laes(REPO / "tools/7b-importstart/forventet.json")
    assert set(f) == {"kode_sha256", "kilder", "s3_input", "trin"}
    assert set(f["trin"]) >= {t for g, ts in ims.GRUPPER.items() for t in (*ts, *([f"efter {g}"] if g != "opret" else []))} - {"aegtefaelle-accept", "identitetsregel-aegtefaelle"}
    for t in f["trin"].values():
        assert all(isinstance(v, int) for d in t.values() for v in d.values())
        assert all(re.fullmatch(r"(INSERT|UPDATE|DELETE) (private\.)?[a-z_]+", k) for k in t["foer"])
    summer = [f["kode_sha256"], *f["s3_input"].values(), *f["kilder"].pop("svar"), *f["kilder"].values()]
    assert all(re.fullmatch(r"[0-9a-f]{64}", s) for s in summer)

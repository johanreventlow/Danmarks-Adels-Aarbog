"""Hvilke af 7b's egne værdier kan programmet til nye bøger (tools/ny-udgave/bogstart.py) nå?  Det arver fra 7b's Importstart, som ikke må ændres
endnu; en metode, der stadig bruger 7b's nøgle, trin, kilde eller regler, ville skrive i eller tage den forkerte import tilbage.

Prøven læser de metoder, klassen faktisk har (MRO), også dem, der nås med super(), og de hjælpefunktioner, de kalder."""
import ast
import importlib.util
import inspect
import json
import re
import sys
import textwrap
import types
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[4]
SYVB = REPO / "tools/7b-importstart"
#: 7b's konstanter, som kun er rigtige for 7b.
BUNDNE = ("NOEGLE", "GRUPPER", "ARTER", "SIDER", "UDEN_PERSON", "PROFIL_ARG", "RUNBOOK", "CODEX")
#: 7b's konstanter, som gælder enhver import.  En ny konstant skal stå i den ene eller den anden liste.
FAELLES = {"HER", "REPO", "S", "PROFILER", "PROD_ID", "VAGTER", "OVERGANGE", "TILBAGE", "TIDSGRAENSE_MIN", "SVARTID_SEK", "KODER"}
#: Filer, der har 7b's værdier skrevet i sig: kilde 1, 7b's rygradsprofil og en tælling af alle importers kandidatkørsler.
BUNDET_FIL = re.compile(r"red_create_import\(:'noegle', 1,|daa-2018-20-|candidate_run WHERE generator_version LIKE 'import-gate-%'")


def _hent(navn):
    spec = importlib.util.spec_from_file_location(navn, SYVB / "importstart.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


syvb = _hent("importstart_uroert")


def _funktion(x):
    x = getattr(x, "__func__", x.fget if isinstance(x, property) else x)
    return x if isinstance(x, types.FunctionType) else None


def _koder(kode):
    yield kode
    for x in kode.co_consts:
        if isinstance(x, types.CodeType):
            yield from _koder(x)


def _flad(x):
    for y in x:
        if isinstance(y, (tuple, frozenset)):
            yield y
            yield from _flad(y)
        elif not isinstance(y, types.CodeType):
            yield y


def _her(f):
    """Funktionens eget modul er en af tools/-filerne (ikke skillens scripts, som er fælles)."""
    return "/tools/" in f.__code__.co_filename


def _syvb(f):
    return f.__code__.co_filename.startswith(str(SYVB))


def _super(f):
    """De metoder, funktionen kalder med super()."""
    trae = ast.parse(textwrap.dedent(inspect.getsource(f)))
    return {x.attr for x in ast.walk(trae) if isinstance(x, ast.Attribute) and isinstance(x.value, ast.Call) and isinstance(x.value.func, ast.Name) and x.value.func.id == "super"}


def _tegn(f):
    """Det 7b-bundne, funktionen selv bruger."""
    ud, glob = set(), f.__globals__
    for kode in _koder(f.__code__):
        konst = list(_flad(kode.co_consts))
        for n in set(kode.co_names) & set(BUNDNE):
            egen = [glob[n]] if n in glob and (_syvb(f) or type(glob[n]).__name__ == "Bundet") else []   # et moduls egen ARTER er ikke 7b's
            for vaerdi in egen + [getattr(glob[m], n) for m in kode.co_names if isinstance(glob.get(m), types.ModuleType) and hasattr(glob[m], n) and m != "bi"]:
                if type(vaerdi) is not type(getattr(syvb, n)) or vaerdi == getattr(syvb, n):   # 7b's værdi eller en fælde
                    ud.add(n)
        if ("--source-id" in konst and 1 in konst) or ("1" in konst and {"source_id", "source"} & {x for x in konst if isinstance(x, str)}):
            ud.add("kilde 1")
        if any(isinstance(x, tuple) and "importens_levende" in x for x in konst):
            ud.add("ingen levende")
        if "7b-maaling" in konst:
            ud.add("backup")
        for x in konst:
            if isinstance(x, str) and x.endswith(".sql") and isinstance(glob.get("HER"), Path) and (glob["HER"] / x).is_file() \
                    and BUNDET_FIL.search((glob["HER"] / x).read_text(encoding="utf-8")):
                ud.add(x)
    return ud | ({f.__name__} if f.__name__ == "kode_sha" and _syvb(f) else set())


def _kaldte(f):
    """De funktioner i tools/, som funktionen nævner ved navn, også gennem et modul."""
    glob = f.__globals__
    for kode in _koder(f.__code__):
        for n in kode.co_names:
            for x in [glob.get(n), *(getattr(glob[m], n, None) for m in kode.co_names if isinstance(glob.get(m), types.ModuleType))]:
                if isinstance(x, types.FunctionType) and _her(x):
                    yield x


#: Ord på skærmen, som kun passer på 7b: runbookens afsnit, de to vagter, 7b's backup og selve navnet.
SYVB_ORD = re.compile(r"§|runbooken|to vagter|ændringssæt|kopiprøve|\b7b\b|import-l1b", re.I)


def syvb_tekster(f):
    """De tekster i en af 7b's funktioner, som ville nå skærmen med 7b's ord."""
    if not _syvb(f):
        return set()
    return {x for kode in _koder(f.__code__) for x in _flad(kode.co_consts) if isinstance(x, str) and x != f.__doc__ and SYVB_ORD.search(bi.bogens_ord(x))}


def bundet(klasse, *ekstra, tegn=_tegn):
    """{metode: det 7b-bundne, den kan nå}."""
    def arvet(navn, fra):
        i = next((i for i, k in enumerate(klasse.__mro__) if i >= fra and navn in k.__dict__), None)
        return (f, i) if i is not None and (f := _funktion(klasse.__mro__[i].__dict__[navn])) else None

    ud = {}
    for navn, koe in {**{n: [x] for n in dir(klasse) if (x := arvet(n, 0))}, **{f.__name__: [(f, 0)] for f in ekstra}}.items():
        set_, fund = set(), set()
        while koe:
            f, i = koe.pop()
            if f in set_:
                continue
            set_.add(f)
            fund |= tegn(f)
            koe += [(x, 0) for x in _kaldte(f)] + [x for m in _super(f) if (x := arvet(m, i + 1))]
        if fund:
            ud[navn] = fund
    return ud


def test_hver_konstant_i_7bs_program_er_enten_bundet_eller_faelles():
    konstanter = set(re.findall(r"^([A-Z][A-Z0-9_]*)\b(?:, [A-Z]+)* = ", (SYVB / "importstart.py").read_text(encoding="utf-8"), re.M))
    assert konstanter == {*BUNDNE, *FAELLES}


def test_uden_erstatninger_naar_en_ny_klasse_alle_7bs_vaerdier():
    """Prøvens egen prøve: arver man bare, bliver alt på listen fundet.  Det er også listen over, hvad Bogstart skal erstatte."""
    f = bundet(type("Bar", (syvb.Importstart,), {}))
    assert set().union(*f.values()) == {*BUNDNE, "kilde 1", "ingen levende", "backup", "opret.sql", "tilstand.sql", "kode_sha"}
    for metode in ("overgangsmanifest", "overgang", "fortryd", "roerte_biografier", "udfoer", "tjek_raekkefoelge", "rygrad", "tjek_antal", "status", "opret", "tilstand",
                   "relationspersona", "laesning", "backup", "afvigelser", "tjek_filer", "kandidater", "kildetrin", "klargoer"):
        assert metode in f, metode


def test_super_og_hjaelpefunktioner_bliver_fulgt():
    class Naeste(syvb.Importstart):
        def opret(self):
            super().fortryd()

        def fortryd(self):
            pass
    f = bundet(Naeste)
    assert "NOEGLE" in f["opret"] and "fortryd" not in f


# --- Bogstart ---------------------------------------------------------------------------------------------------------------------
sys.path.insert(0, str(REPO / "tools/ny-udgave"))
import bogimport as bi  # noqa: E402
import bogstart as bs  # noqa: E402

BOG = {"noegle": "daa:1900:proeve", "navn": "daa-1900-proeve"}


@pytest.fixture
def bog(tmp_path, monkeypatch):
    """En opdigtet bog; processens konstanter sættes tilbage bagefter."""
    for n in ("NOEGLE", "GRUPPER", "RUNBOOK"):
        monkeypatch.setattr(bi.ims, n, getattr(bi.ims, n))
    monkeypatch.setattr(bi.flok_profiler, "tjek_bog", lambda b: b)
    (tmp_path / "bog.json").write_text(json.dumps(BOG))
    return lambda **x: bs.Bogstart("lokal:x", _skriv(tmp_path / "bog.json", {**BOG, **x}), None, tmp_path)


def _skriv(sti, data):
    sti.write_text(json.dumps(data))
    return sti


def test_bogstart_naar_ingen_af_7bs_vaerdier(bog):
    bog()
    assert bundet(bs.Bogstart, bs.main) == {}


def test_ingen_af_7bs_egne_ord_naar_skaermen(bog, monkeypatch, capsys):
    """Hver tekst i de arvede metoder læses, også §-henvisningen.  Uden listen er prøven rød, og et ord på listen, 7b ikke længere bruger, skal ud igen."""
    bog()
    assert bundet(bs.Bogstart, bs.main, tegn=syvb_tekster) == {}
    kilde = (SYVB / "importstart.py").read_text(encoding="utf-8")
    assert all(x in kilde for x in bi.ORD)
    bi.ims.print("OK fortryd: importen er fortrudt. Det, der bliver tilbage, står i runbookens §8.7", file=sys.stderr)
    assert "§" not in (vist := capsys.readouterr().err) and bi.RUNBOOK.rsplit("/", 1)[0] in vist
    assert str(bi.ims.Stop("X", "kør kopiprøven igen")) == "X: kør prøveimporten igen" and str(syvb.Stop("X", "kopiprøven")) == "X: kopiprøven"
    assert "Det, der bliver tilbage efter en fortrydelse" in (REPO / bi.RUNBOOK).read_text(encoding="utf-8")
    monkeypatch.setattr(bi, "ORD", {})
    assert {"fortryd", "foer", "rygrad", "aabn_rod"} <= set(bundet(bs.Bogstart, bs.main, tegn=syvb_tekster))


def test_uden_erstatningerne_er_proeven_roed(bog, monkeypatch):
    """Fjernes én erstatning ad gangen, bliver netop den metode fundet."""
    bog()
    # nøglen, grupperne og runbooken er sat for bogen, så de metoder, der kun bruger dem, må gerne arves
    egne = [n for n, x in bundet(type("Bar", (syvb.Importstart,), {})).items() if x - {"NOEGLE", "GRUPPER", "RUNBOOK"} and n not in ("overgang", "udfoer", "efterkontrol", "foer", "fortryd")]
    assert {"klargoer", "tjek_filer", "tjek_antal", "afvigelser", "backup", "opret", "tilstand", "kildetrin", "laesning", "relationspersona", "s3_arg", "profil_arg"} <= set(egne)
    for n in egne:
        with monkeypatch.context() as m:
            for k in (bs.Bogstart, bi.Bogimport):
                if n in vars(k):
                    m.delattr(k, n)
            assert n in bundet(bs.Bogstart), n


def test_er_bogens_vaerdier_ikke_sat_bliver_det_fundet():
    f = bundet(bs.Bogstart, bs.main)
    assert {"overgangsmanifest", "fortryd", "roerte_biografier"} <= {n for n, x in f.items() if "NOEGLE" in x} and {"udfoer", "rygrad", "status", "overgang"} <= {n for n, x in f.items() if "GRUPPER" in x}


def test_en_vaerdi_der_ikke_er_sat_stopper(bog):
    b = bog()
    with pytest.raises(bs.Stop, match="BOG_7B_VAERDI"):
        syvb_metode = bi.ims.Importstart.profil_arg
        syvb_metode(b)
    with pytest.raises(bs.Stop, match="BOG_7B_VAERDI"):
        f"{bi.ims.SIDER}"
    with pytest.raises(bs.Stop, match="BOG_FLERE_BOEGER"):
        bog(noegle="daa:1901:en-anden")


def test_7bs_eget_program_ser_intet_til_bogens_vaerdier(bog):
    bog()
    igen = _hent("importstart")
    assert all(getattr(igen, n) == getattr(syvb, n) for n in BUNDNE) and igen.supabase_miljoe is not bi.ims.supabase_miljoe
    assert tuple(sorted(bi.BUNDNE)) == tuple(sorted(BUNDNE))


@pytest.mark.parametrize("samlet", [False, True])
def test_skriv_trin_er_7bs_og_ikke_proevens(bog, monkeypatch, samlet):
    """Prøvens skrivning kender intet facit.  Bogstarts egen lægger kun svaret til rette; skrivningen og kontrollerne er altid 7b's."""
    kald = []
    monkeypatch.setattr(bi.ims.Importstart, "skriv_trin", lambda self, *a: kald.append(a) or "7b")
    monkeypatch.setattr(bs, "sha", lambda _f: "a" * 64)
    b = bog()
    b.f, b.samlet_ja = {"trin": {"s7a": {}}}, samlet
    assert b.skriv_trin("s7a", "m", "p") == "7b" and kald == [("s7a", "m", "p")]
    assert bs.Proeve.skriv_trin not in (bs.Bogstart.skriv_trin, bi.ims.Importstart.skriv_trin) and not issubclass(bs.Bogstart, bs.Proeve)

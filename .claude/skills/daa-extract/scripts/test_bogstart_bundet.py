"""Hvilke af 7b's egne værdier kan programmet til nye bøger (tools/ny-udgave/bogstart.py) nå?  Det arver fra 7b's Importstart, som ikke må ændres
endnu; en metode, der stadig bruger 7b's nøgle, trin, kilde eller regler, ville skrive i eller tage den forkerte import tilbage.

Prøven læser de metoder, klassen faktisk har (MRO), også dem, der nås med super(), og de hjælpefunktioner, de kalder."""
import importlib.util
import inspect
import re
import types
from pathlib import Path

REPO = Path(__file__).resolve().parents[4]
SYVB = REPO / "tools/7b-importstart"
#: 7b's konstanter, som kun er rigtige for 7b.
BUNDNE = ("NOEGLE", "GRUPPER", "ARTER", "SIDER", "UDEN_PERSON", "PROFIL_ARG", "RUNBOOK", "CODEX")
#: 7b's konstanter, som gælder enhver import.  En ny konstant skal stå i den ene eller den anden liste.
FAELLES = {"HER", "REPO", "S", "PROFILER", "PROD_ID", "VAGTER", "OVERGANGE", "TILBAGE", "TIDSGRAENSE_MIN", "SVARTID_SEK", "KODER"}
#: Filer, der har 7b's værdier skrevet i sig: kilde 1, 7b's rygradsprofil og en tælling af alle importers kandidatkørsler.
BUNDET_FIL = re.compile(r"red_create_import\(:'noegle', 1,|daa-2018-20-|LIKE 'import-gate-%'\)")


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


def _tegn(f):
    """Det 7b-bundne, funktionen selv bruger."""
    ud, glob = set(), f.__globals__
    for kode in _koder(f.__code__):
        konst = list(_flad(kode.co_consts))
        for n in set(kode.co_names) & set(BUNDNE):
            for vaerdi in [glob.get(n), *(getattr(glob[m], n, None) for m in kode.co_names if isinstance(glob.get(m), types.ModuleType))]:
                if vaerdi is not None and (type(vaerdi) is not type(getattr(syvb, n)) or vaerdi == getattr(syvb, n)):   # 7b's værdi eller en fælde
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
    return ud | ({f.__name__} if f.__name__ == "kode_sha" and f.__code__.co_filename.startswith(str(SYVB)) else set())


def _kaldte(f):
    """De funktioner i tools/, som funktionen nævner ved navn, også gennem et modul."""
    glob = f.__globals__
    for kode in _koder(f.__code__):
        for n in kode.co_names:
            for x in [glob.get(n), *(getattr(glob[m], n, None) for m in kode.co_names if isinstance(glob.get(m), types.ModuleType))]:
                if isinstance(x, types.FunctionType) and _her(x):
                    yield x


def bundet(klasse, *ekstra):
    """{metode: det 7b-bundne, den kan nå}."""
    start = {}
    for n in dir(klasse):
        if f := _funktion(inspect.getattr_static(klasse, n)):
            start[n] = [f]
            # super() når forældrenes udgave af de metoder, den nævner
            for i, k in enumerate(klasse.__mro__):
                if (g := _funktion(k.__dict__.get(n))) and (g is f or g in start[n]):
                    navne = {x for kode in _koder(g.__code__) for x in kode.co_names}
                    if "super" in navne:
                        start[n] += [h for m in navne for p in klasse.__mro__[i + 1:]
                                     if (h := _funktion(p.__dict__.get(m))) and _foerste(klasse, i + 1, m) is h]
    start.update({f.__name__: [f] for f in ekstra})
    ud = {}
    for n, koe in start.items():
        set_, fund = set(), set()
        while koe:
            f = koe.pop()
            if f in set_:
                continue
            set_.add(f)
            fund |= _tegn(f)
            koe += _kaldte(f)
        if fund:
            ud[n] = fund
    return ud


def _foerste(klasse, fra, navn):
    return next((f for k in klasse.__mro__[fra:] if (f := _funktion(k.__dict__.get(navn)))), None)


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

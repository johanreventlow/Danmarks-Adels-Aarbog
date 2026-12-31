"""Vagterne i liste.py uden en database (#883). Hele vejen prøves af tests/sql/test-praesensliste-import.sh."""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import liste as li  # noqa: E402

PROD_ID = "xjnvdhajfyrcytatnzos"
LINJE = "STOP TILLAEG_VAEKST: anon andre fakta: 3, ventet 2; anon person bliver synlig: -98001, 7; medlem person bliver skjult: 12: det, en gæst"


@pytest.fixture(autouse=True)
def rent(monkeypatch):
    for k in list(os.environ):
        if k.startswith("PG") or k == "DATABASE_URL":
            monkeypatch.delenv(k)


def renviron(tmp_path: Path, **andet) -> Path:
    v = {"HOST": "aws-0-eu.pooler.supabase.com", "PORT": "5432", "USER": f"postgres.{PROD_ID}", "PASSWORD": "proeve", "DB": "postgres"} | andet
    sti = tmp_path / "renviron"
    sti.write_text("".join(f"SUPABASE_{k}={x}\n" for k, x in v.items()))
    return sti


@pytest.mark.parametrize("navn,vaerdi", [("PGHOST", "aws-0-eu.pooler.supabase.com"), ("PGHOST", "127.0.0.1"), ("PGHOST", "/tmp,/var"), ("PGHOSTADDR", "10.0.0.1"), ("PGSERVICE", "x"),
                                         ("PGSERVICEFILE", "/x"), ("PGUSER", f"postgres.{PROD_ID}"), ("DATABASE_URL", "postgres://a.supabase.co/b"), ("PGPORT", "5432,5433")])
def test_en_fremmed_variabel_stopper_en_kopi(monkeypatch, navn, vaerdi):
    monkeypatch.setenv(navn, vaerdi)
    with pytest.raises(li.Stop) as e:
        li.kopi_miljoe("proeve")
    assert e.value.kode == "KAEDE_LOKAL_KOPI_AFVIST" and vaerdi not in str(e.value)


@pytest.mark.parametrize("base", ["postgresql://x/y", "host=x dbname=y", "", "a b"])
def test_basens_navn_er_kun_et_navn(base):
    with pytest.raises(li.Stop):
        li.kopi_miljoe(base)


def test_prod_tager_intet_fra_operatoerens_skal(monkeypatch, tmp_path):
    for k, v in (("PGHOST", "/tmp"), ("PGDATABASE", "kopi"), ("PGOPTIONS", "-c role=anon"), ("PGSERVICE", "x"), ("PGSSLMODE", "disable"), ("HEMMELIG", "x")):
        monkeypatch.setenv(k, v)
    env = li.prod_miljoe(renviron(tmp_path))
    assert env["PGHOST"].endswith(".supabase.com") and env["PGDATABASE"] == "postgres" and env["PGSSLMODE"] == "verify-full" and Path(env["PGSSLROOTCERT"]).is_file()
    assert not {"PGOPTIONS", "PGSERVICE", "HEMMELIG"} & set(env)


@pytest.mark.parametrize("andet", [{"HOST": "localhost"}, {"USER": "postgres.enandenbase"}, {"PORT": "6543"}, {"SSLMODE": "disable"}, {"PASSWORD": ""}])
def test_prod_er_kun_prod(tmp_path, andet):
    with pytest.raises(li.Stop) as e:
        li.prod_miljoe(renviron(tmp_path, **andet))
    assert e.value.kode == "LISTE_FORBINDELSE" and "proeve" not in str(e.value)


def test_uden_valg_af_base_sker_der_intet(tmp_path):
    for flag in ([], ["--prod", "--kopi", "x"], ["--pro"]):
        with pytest.raises(SystemExit) as e:
            li.main(["status", "--mappe", str(tmp_path), *flag])
        assert e.value.code == 2


def test_prod_uden_ja_naar_aldrig_forbindelsen(monkeypatch, tmp_path, capsys):
    monkeypatch.setattr(li, "prod_miljoe", lambda: pytest.fail("prod blev spurgt"))
    assert li.main(["kilde", "--mappe", str(tmp_path), "--prod", "--skriv"]) == 1
    assert "LISTE_FLAG_MANGLER" in capsys.readouterr().err


def test_laesende_trin_tager_ikke_skriv(tmp_path, capsys):
    for trin in set(li.TRIN) - set(li.SKRIVENDE):
        assert li.main([trin, "--mappe", str(tmp_path), "--kopi", "x", "--skriv"]) == 1
        assert "LISTE_FLAG:" in capsys.readouterr().err


def test_mappen_skal_vaere_privat(tmp_path, capsys):
    tmp_path.chmod(0o755)
    assert li.main(["status", "--mappe", str(tmp_path), "--kopi", "x"]) == 1
    assert "LISTE_MAPPE" in capsys.readouterr().err


def test_synlighedsskift():
    assert li.synlighedsskift(LINJE) == {"gæst": {"bliver synlig": (2, [-98001, 7])}, "medlem": {"bliver skjult": (1, [12])}}
    mange = "anon person bliver synlig: " + ", ".join(map(str, range(1, 21))) + " og 13 til"
    assert li.synlighedsskift(mange)["gæst"]["bliver synlig"] == (33, list(range(1, 21)))
    assert li.synlighedsskift("anon andre fakta: 3, ventet 2") == {}


def test_synlighedens_format_er_programmets():
    """Skifter apply_tillaeg.R ordlyd, skal denne prøve sige fra, før synlighed gør det."""
    kilde = (li.S / "apply_tillaeg.R").read_text(encoding="utf-8")
    assert '"%s person %s: %s%s"' in kilde and '" og %d til"' in kilde and 'c("bliver synlig", "bliver skjult")' in kilde


def test_kun_programmernes_egne_koder_vises():
    assert li.koder("STOP TILLAEG_VAEKST: x; ERROR: LISTE_PROFIL_DRIFT; HANS_PETER_OPDIGTSEN OTTO_1899") == ["TILLAEG_VAEKST", "LISTE_PROFIL_DRIFT"]
    assert "\n" not in li.forklar("TILLAEG_LAAS_OPTAGET") and "samme pakke" in li.forklar("TILLAEG_LAAS_OPTAGET")


@pytest.mark.parametrize("kode,fejl,ventet", [(2, "", True), (-9, "", True), (137, "", True), (3, "ERROR:  LISTE_PROFIL_DRIFT", False), (1, "", False),
                                              (3, "FATAL:  terminating connection due to administrator command", True), (1, "server closed the connection unexpectedly", True)])
def test_tabt(kode, fejl, ventet):
    assert li.tabt(kode, fejl) is ventet


ARK = {"personer": [{}] * 3, "fakta": [{"noegle": "a", "udfald": "nyt"}, {"noegle": "b", "udfald": "paastand"}], "vielser": [{"noegle": "c"}],
       "dispositioner": [{"praedikat": "person.name", "grund": "afvist"}]}
FORSLAG = {"forslag": [{"noegle": "a", "praedikat": "person.title"}, {"noegle": "b", "praedikat": "person.birth"}, {"noegle": "c", "praedikat": "event.marriage"}]}


def test_arkets_tal():
    assert li.maalestok(ARK, FORSLAG) == {"familie event.marriage": 1, "nyt person.title": 1, "paastand person.birth": 1, "personer": 3, "udeladt person.name afvist": 1}
    assert li.forventet_i_public(ARK) == {"public.fact": 2, "public.conclusion": 2, "public.assertion": 3, "public.citation": 3}


def test_kopiproeven(tmp_path, capsys):
    stok, m = li.maalestok(ARK, FORSLAG), tmp_path / "kopi-a"
    m.mkdir()

    def gem(**p):
        (m / "tilstand.json").write_text(json.dumps({"trin": {"proev": {"tilstand": "faerdig", "plan_sha256": "p", "liste_sha256": "l", "maalestok": stok} | p}}))
    gem()
    assert li.tjek_kopiproeve(tmp_path, "p", "l", stok) == "kopi-a"
    for ret in ({"tilstand": "begyndt"}, {"plan_sha256": "q"}, {"liste_sha256": "m"}, {"liste_sha256": None}, {"maalestok": stok | {"personer": 4}}):
        gem(**ret)
        with pytest.raises(li.Stop) as e:
            li.tjek_kopiproeve(tmp_path, "p", "l", stok)
        assert e.value.kode == "LISTE_IKKE_PROEVET_PAA_KOPI"
    ud = capsys.readouterr().out
    assert "AFVIGER personer: kopi-a 4, prod 3" in ud and "AFVIGER liste.json: kopi-a" in ud


@pytest.mark.parametrize("ret,kode", [({}, None), ({"plan_udgave": "daa:anden"}, "LISTE_PLAN_UDGAVE"), ({"plan_udgave": ""}, "LISTE_PLAN_UDGAVE"), ({"plan_udgave": None}, "LISTE_JSON")])
def test_liste_og_plan_hoerer_sammen(tmp_path, monkeypatch, ret, kode):
    monkeypatch.setattr(li.pf, "privat_mappe", lambda _: None)
    monkeypatch.setattr(li.pf, "laes_plan", lambda p: p)
    liste = {"noegle": "proeve-1901", "kilde": {"titel": "Prøve", "udgave": "1901", "aar": 1901}, "maerke": "Prøve", "citat": "Prøve, s. {page_from}", "stamtavle": {"id": 1, "udgave": "x"}, "plan_udgave": "daa:1901"}
    for navn, d in (("liste.json", liste | ret), ("plan.json", {"udgave": "daa:1901"}), ("importklar.json", {})):
        (tmp_path / navn).write_text(json.dumps(d))
    if kode is None:
        assert li.Liste(tmp_path, "x", False, False).liste_sha == li.sha(tmp_path / "liste.json")
        return
    with pytest.raises(li.Stop) as e:
        li.Liste(tmp_path, "x", True, False)
    assert e.value.kode == kode and not (tmp_path / "kopi-x").exists()


def bar_liste(tmp_path: Path) -> li.Liste:
    x = li.Liste.__new__(li.Liste)
    x.rod, x.nr, x.env, x.prod, x.skriver, x.skrivning = tmp_path, 0, dict(os.environ), False, True, None
    (tmp_path / "log").mkdir()
    return x


def test_fejltekst_bliver_i_den_private_fil(tmp_path):
    x = bar_liste(tmp_path)
    with pytest.raises(li.Stop) as e:
        x.koer("proeve", [sys.executable, "-c", "import sys; sys.exit('ERROR: noget om Ottilia Opdigtsen')"])
    assert "Ottilia" not in str(e.value) and e.value.kode == "LISTE_DELTRIN" and not e.value.ukendt
    (logfil,) = (tmp_path / "log").iterdir()
    assert "Ottilia" in logfil.read_text() and logfil.stat().st_mode & 0o777 == 0o600


def test_et_draebt_program_under_en_skrivning_er_ukendt(tmp_path):
    x = bar_liste(tmp_path)
    draeb = [sys.executable, "-c", "import os; os.kill(os.getpid(), 9)"]
    with pytest.raises(li.Stop) as e:
        x.koer("skrivning", draeb, skriver=True)
    assert e.value.ukendt and "ukendt" in e.value.besked and "status" in e.value.besked and "intet er skrevet" not in e.value.besked
    with pytest.raises(li.Stop) as e:
        x.koer("laesning", draeb)
    assert not e.value.ukendt


@pytest.mark.parametrize("exit_kode,tekst,ukendt", [(1, "noget helt nyt", True), (1, "STOP TILLAEG_STATUS", False), (3, "ERROR: noget helt nyt", False)])
def test_et_stop_uden_kendt_kode_under_en_skrivning_er_ukendt(tmp_path, exit_kode, tekst, ukendt):
    x = bar_liste(tmp_path)
    with pytest.raises(li.Stop) as e:
        x.koer("skrivning", [sys.executable, "-c", f"import sys; print({tekst!r}, file=sys.stderr); sys.exit({exit_kode})"], skriver=True)
    assert e.value.ukendt is ukendt


def afbryd(*_, **__):
    raise KeyboardInterrupt


@pytest.mark.parametrize("skriver,hvornaar,exit_kode,siger", [(True, "under", 3, "LISTE_UDFALD_UKENDT"), (True, "efter", 3, "LISTE_UDFALD_UKENDT"), (False, "under", 1, "LISTE_AFBRUDT"),
                                                              (False, "efter", 1, "LISTE_AFBRUDT")])
def test_tastaturet(tmp_path, monkeypatch, capsys, skriver, hvornaar, exit_kode, siger):
    """Ctrl-C under et program og lige efter det, mens scriptet arbejder videre."""
    x = bar_liste(tmp_path)

    def trin():
        if hvornaar == "under":
            monkeypatch.setattr(subprocess, "run", afbryd)
        x.koer("skrivning", [sys.executable, "-c", ""], skriver=skriver)
        afbryd()
    x.status, x.forbind = trin, lambda: None
    monkeypatch.setattr(li, "Liste", lambda *_: x)
    assert li.main(["status", "--mappe", str(tmp_path), "--kopi", "x"]) == exit_kode
    assert f"STOP {siger}" in capsys.readouterr().err


def test_basen_der_ikke_svarer_efter_en_skrivning_er_ukendt(tmp_path):
    x = bar_liste(tmp_path)

    def basen():
        raise li.Stop("LISTE_DELTRIN")
    x.basen = basen
    with pytest.raises(li.Stop) as e:
        x.slaa_op("forbered")
    assert e.value.ukendt


@pytest.mark.parametrize("v", ["Åby", "O'Høje", "a\\nb\\", "to\nlinjer\r\n", ":noegle :'noegle' `ls` \"x\"", "", '[{"a": "b\\"c\\u00e6"}]', 7])
def test_en_vaerdi_til_psql_staar_paa_en_linje(v):
    t = li.psql_tekst(v)
    assert "\n" not in t and "\r" not in t and t[0] == t[-1] == "'"
    # Læst igen efter psql's regler giver den det samme.
    ud, i, inde = [], 0, t[1:-1]
    while i < len(inde):
        assert inde[i] != "'"
        if inde[i] == "\\":
            i += 1
            ud.append({"n": "\n", "r": "\r"}.get(inde[i], inde[i]))
        else:
            ud.append(inde[i])
        i += 1
    assert "".join(ud) == str(v)


def test_vaerdier_staar_aldrig_paa_kommandolinjen(tmp_path):
    x, set_ = bar_liste(tmp_path), []
    x.koer = lambda navn, argv, ind=None, **_: set_.append((argv, ind)) or subprocess.CompletedProcess(argv, 0, "", "")
    x.psql("proeve", Path("x.sql"), steder='["Opdigteby"]')
    argv, ind = set_[0]
    assert "Opdigteby" not in " ".join(map(str, argv)) and ind == "\\set steder '[\"Opdigteby\"]'\n"
    assert argv.index(li.lk.VAGT) < argv.index("-") < argv.index(Path("x.sql"))


def test_scriptet_lover_aldrig_at_intet_er_skrevet():
    assert "intet er skrevet" not in Path(li.__file__).read_text(encoding="utf-8")


@pytest.mark.parametrize("prod,mener_det,ventet", [(False, False, ["ledig", "analyse"]), (True, False, []), (True, True, ["ledig", "analyse"])])
def test_statistikken(tmp_path, capsys, prod, mener_det, ventet):
    x, gjort = bar_liste(tmp_path), []
    x.prod, x.mener_det = prod, mener_det
    x.kraev_ledig, x.psql = lambda: gjort.append("ledig"), lambda navn, *_, **__: gjort.append(navn)
    x.statistik()
    assert gjort == ventet and ("BEMÆRK statistikken" in capsys.readouterr().out) is (not ventet)


def test_statistikken_venter_paa_en_tidligere_koersel(tmp_path, monkeypatch):
    x = bar_liste(tmp_path)
    x.nu, x.basen = {"i_gang": 1}, lambda: {"i_gang": 1}
    x.psql = lambda *_, **__: pytest.fail("ANALYZE, mens en tidligere kørsel er i gang")
    monkeypatch.setattr(li.time, "sleep", lambda _: None)
    with pytest.raises(li.Stop) as e:
        x.statistik()
    assert e.value.kode == "LISTE_STADIG_I_GANG" and "statistik" in li.forklar("TILLAEG_TIDSGRAENSE")


def test_analysens_tabeller_er_runbookens():
    rb = (li.REPO / "docs/runbooks/2026-12-26-tillaegskerne-ddl.md").read_text(encoding="utf-8")
    assert "\n".join(l for l in (li.HER / "analyse.sql").read_text(encoding="utf-8").splitlines() if not l.startswith("--")).strip() in rb


def test_svar_forsvinder_aldrig(tmp_path, capsys):
    x = bar_liste(tmp_path)
    tom = {"plan_sha256": "p", "hvem": "", "svar": {"a": ""}, "spoergsmaal": {"a": "?"}, "begrundelser": {}}

    def koer(skabelon):
        (tmp_path / "skabelon.json").write_text(json.dumps(skabelon))
        x.svarfil()
        return json.loads((tmp_path / "kernesvar.json").read_text())
    assert koer(tom) == tom
    svar = tom | {"hvem": "CL", "svar": {"a": "ja"}}
    (tmp_path / "kernesvar.json").write_text(json.dumps(svar))
    assert koer(tom) == svar
    assert koer(tom | {"spoergsmaal": {"a": "noget andet?"}})["svar"] == {"a": ""}
    assert json.loads((tmp_path / "kernesvar-gammel-1.json").read_text()) == svar
    (tmp_path / "kernesvar.json").write_text("{halvt")
    koer(tom)
    assert (tmp_path / "kernesvar-gammel-2.json").read_text() == "{halvt"

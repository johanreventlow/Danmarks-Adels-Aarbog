#!/usr/bin/env python3
"""En ny bogs hele vej ind i databasen: prøveimporten laver facit på én kopi, og importprogrammet (tools/ny-udgave/bogstart.py) følger det på en anden,
fra klargoer til udgiv, skjul og fortryd.  Hvert skrivetrin afbrydes to gange og genoptages: når det er autoriseret, men ikke skrevet, og når det er
skrevet, men ikke noteret.  Kopi nummer to har en ekstra kilde, så bogens kilde får et andet id end i prøven.

  PGHOST=<socket-mappe> PGPORT=… test-ny-udgave-bogstart.py <skabelonbase med blokken klassisk-import> <præfiks>

Bogen er den opdigtede fra test-ny-udgave-kaede.py med lidt mere: en ægtefælle, der findes i basen i forvejen, en vielse uden brugbart navn, en
forælder, krydstjekket tager fejl af, og en tekst, der nævner den, der kan leve.
"""
from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

_s = importlib.util.spec_from_file_location("bogproeve", Path(__file__).with_name("test-ny-udgave-proeveimport.py"))
B = importlib.util.module_from_spec(_s)
sys.modules["bogproeve"] = B
_s.loader.exec_module(B)
import bogimport as bi  # noqa: E402
import bogstart as bs  # noqa: E402

K, P, T, krav = B.K, B.P, B.T, B.krav
for fra, til in (("f. 1782 † 1840.", "f. 1782 † 1840; g. 1805 m. Else Prinsesse af Prøve."), ("{sp:Finn}, f. 1880 † 1940;", "{sp:Finn}, f. 1880 † 1940, Fader til Jens;")):
    krav(K.BOG.count(fra) == 1, fra)
    K.BOG = K.BOG.replace(fra, til)
K.SVAR[K.KAREN] = [*K.SVAR[K.KAREN], ("event.marriage", "g. 1805 m. Else Prinsesse af Prøve"), ("relation.marriage", "Else Prinsesse af Prøve")]
KENDT = 990001   #: Lis Vers, som basen kender i forvejen
_vaelg = K.vaelg


def vaelg(q):
    mulige = [v["valg"] for v in q["valg"]]
    return f"kort_samme:{KENDT}" if f"kort_samme:{KENDT}" in mulige else _vaelg(q)


K.vaelg = vaelg


class Afbrudt(KeyboardInterrupt):
    pass


class Start(bs.Bogstart):
    leverandoerfil = None
    afbryd: "tuple | None" = None   #: (underkaldets navn, "foer" eller "efter")

    def py(self, navn, script, *arg, **kw):
        return self.koer(navn, [sys.executable, self.leverandoerfil.with_name("indpak.py"), bs.S / script, *arg], **kw)

    def koer(self, navn, argv, **kw):
        ramt = Start.afbryd and Start.afbryd[0] == navn and Start.afbryd[1]
        if ramt == "foer":
            Start.afbryd = None
            raise Afbrudt
        r = super().koer(navn, argv, **kw)
        if ramt:
            Start.afbryd = None
            raise Afbrudt
        return r


def koer(f, argv, ventet, *tekster):
    ud, fejl = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(ud), contextlib.redirect_stderr(fejl):
        kode = f(argv)
    alt = ud.getvalue() + fejl.getvalue()
    krav(kode == ventet and all(t in alt for t in tekster), f"{argv}: ventede exit {ventet} og {tekster}, fik {kode}: {alt[-1800:]}")
    navne = {o for v in K.LIV.values() for o in v[0].split()} | {"Jens", "Eksempel", "Fiktiv", "Opdigtet", "Digt", "Vers", "Lis"}
    krav(not re.search(rf"\b({'|'.join(sorted(navne))})\b", alt), f"{argv}: skærmen viser et navn fra bogen")
    return alt


def klargoer_baser(baser, skabelon):
    """To ens kopier; den anden har en kilde mere, som i prod kan være kommet til siden kopien."""
    a = baser.kopi(skabelon, "proeve")
    K.psql(a, K.ROD / "tests/sql/import-kontrol/e2e-bootstrap.sql")
    K.psql(a, f"""SET session_replication_role=replica;
      INSERT INTO public.person(id,visning_navn,visning_efternavn,visning_foedt,visning_doed,koen,levende,privat,status) OVERRIDING SYSTEM VALUE
        VALUES ({KENDT},'Lis Vers','Vers','1883','1946','kvinde',false,false,'published')""")
    b = baser.kopi(a, "rigtig")
    K.psql(b, "INSERT INTO public.source(titel) SELECT 'En anden bog' FROM generate_series(1,3)")
    return a, b


def proeven(db, h):
    """Prøveimporten til facit.  Dødslisten og navnetræffene skal være godkendt, før der laves et."""
    haand = B.privat_mappe(h)
    o = K.laes(h / "opsaetning.json")
    K.skriv(h / "opsaetning.json", {**o, "par": [[K.OLE, K.BENT, "sandsynlig", "den ældre følge"]], "ikke_par": [[K.BENT, "bogen nævner ham kun som den næste i rækken"]], "medlem": K.MEDLEM})
    K.skriv(h / "haandark-svar.json", haand)
    B.Proeve.leverandoerfil, B.Proeve.svarer = h / "leverandoerer.json", True
    proeve = lambda ventet, *tekst: koer(lambda a: P.main(a, B.Proeve), ["--base", db, "--opsaetning", str(h / "opsaetning.json"), "--facit"], ventet, *tekst)  # noqa: E731
    facit, rod = bi.facit_sti(h / "bog.json"), h / "kaede" / f"lokal-{db}"
    print(proeve(3, "PROEVE_DOEDSLISTE_VENTER"))
    (h / bi.DOEDSLISTE).write_text("".join((rod / f"doedsliste-{t}.txt").read_text() for t in ("s5", "s6")))
    proeve(3, "PROEVE_NAVNETRAEF_VENTER")
    krav(len(K.laes(rod / "navnetraef.json")) >= 1 and not facit.exists(), "teksten, der nævner den, der kan leve, skal findes, og uden godkendelser er der intet facit")
    (h / bi.NAVNETRAEF).write_bytes((rod / "navnetraef.json").read_bytes())
    sprunget = (rod / "sprunget.json").read_bytes()
    K.skriv(rod / "sprunget.json", {"s5": {"udeladt": 1}})
    proeve(4, "BOG_POST_SPRUNGET")
    (rod / "sprunget.json").write_bytes(sprunget)
    maalt = (rod / "maaling.json").read_text()
    (rod / "maaling.json").write_text(maalt.replace('"sekunder"', '"x"', 1))
    proeve(1, "PROEVE_MAALING_MANGLER")
    (rod / "maaling.json").write_text(maalt)
    krav(not facit.exists(), "en sprunget post eller en manglende måling giver intet facit")
    T.ok("er noget ikke godkendt, sprunget over eller ikke målt, bliver der intet facit")
    print(proeve(0, "OK facit"))
    tekst = facit.read_text(encoding="utf-8")
    f = json.loads(tekst)
    krav(f["kontrol"]["kendt_person"] == 1 and f["kontrol"]["uden_navn"] == 1 and f["uden_navn"]["antal"] == f["ikke_par"]["antal"] == 1,
         f"bogens særlige tilfælde er ikke med i facit: {f['kontrol']} {f['ikke_par']}")
    krav(f["kan_leve"] == K.laes(h / bi.KAN_LEVE)["sum"] and {x["levende"] for x in f["trin"].values()} == {True, False}, "facit binder ikke listen over dem, der kan leve, eller har et antal")
    tal = [v for x in f["trin"].values() for k in ("foer", "operationer") for v in x.get(k, {}).values()] + [*f["sprunget"].values()]
    krav(tal and all(isinstance(v, str) and re.fullmatch(r"[0-9a-f]{64}", v) for v in tal), "facit har et antal pr. trin, som ikke er en sum")
    krav(K.JENS not in tekst and "Jens" not in tekst and str(h) not in tekst and db not in tekst, "facit nævner den, der kan leve, stien eller basen")
    private = [x for x in h.rglob("*") if x.is_file() and "log" not in x.parts and x not in (facit, h / "bog.json")]
    lagre = [x for x in private if any(d.startswith("lager-") for d in x.relative_to(h).parts)]
    krav(len(lagre) > 5 and not [x for x in lagre if x.stem in tekst], "facit nævner et af lagerets filnavne")
    krav(not [x for x in private if K.fil_sha(x) in tekst], "facit har en usaltet sum af en privat fil")
    T.ok("facit nævner hverken navne, basen, lagerets filer eller den, der kan leve, og ingen sum af en privat fil er uden salt")
    return f


def den_rigtige(db, h, privat, kopi):
    os.environ["BOGSTART_PRIVAT_ROD"] = str(privat)
    bs.Bogstart, Start.leverandoerfil = Start, h / "leverandoerer.json"
    start = lambda ventet, trin, *tekst: koer(bs.main, [f"lokal:{db}", *([trin] if trin.startswith("--") else [trin, "--jeg-mener-det"]), "--bog", str(h / "bog.json"),  # noqa: E731
                                                        *(["--opsaetning", str(h / "opsaetning.json"), "--kopi", kopi] if trin == "klargoer" else [])], ventet, *tekst)
    rod = privat / "px" / f"lokal-{db}"

    def afbrudt(trin, navn, sted, *tekst):
        Start.afbryd = (navn, sted)
        ud = start(1, trin, "IMPSTART_AFBRUDT", *tekst)
        krav(Start.afbryd is None, f"{trin}: {navn} blev aldrig nået")
        return ud

    start(1, "opret", "IMPSTART_IKKE_KLARGJORT")
    start(0, "klargoer", "OK klargoer")
    start(0, "--foer", "OK databasens funktioner er prøvens", "OK før-kontrol")
    K.psql(db, "CREATE FUNCTION private.en_fremmed() RETURNS integer LANGUAGE sql AS 'SELECT 1'")
    start(1, "--foer", "BOG_FUNKTIONER")
    K.psql(db, "DROP FUNCTION private.en_fremmed()")
    start(1, "kilder", "næste trin er opret")
    for navn in ("kilde", "relationsprofil", "opret"):   # hver er sin egen transaktion
        afbrudt("opret", navn, "efter")
    start(0, "opret", "OK opret er færdigt")
    kilde = int((rod / "kilde-id.txt").read_text())
    krav(kilde != int((h / "kaede" / f"lokal-{kopi}" / "kilde-id.txt").read_text()), "kilden skal have et andet id end i prøven, ellers beviser forløbet det ikke")
    T.ok("opret kan afbrydes mellem transaktionerne og fortsætte, og kilden får et andet id end i prøven")
    trin = [n for n in K.laes(bi.facit_sti(h / "bog.json"))["trin"] if not n.startswith("efter ") and n != "udgiv"]
    for g in list(bi.GRUPPER)[1:]:
        mine = [n for n in bi.GRUPPER[g] or trin if n in trin and bi.gruppe(n) == g]   # i kædens rækkefølge; facit er alfabetisk
        if g == "kandidater":
            afbrudt(g, "kaede-l1b", "efter")
        for n in (mine[0], mine[-1]) if mine else ():
            afbrudt(g, f"{n}-skriv", "foer", f"NÆSTE {n}")
            afbrudt(g, f"{n}-skriv", "efter")
        if g == "laesning":   # importer går videre til det næste trin af sig selv, og et stop dér rører ikke det færdige
            foerste = next(n for n in trin if bi.gruppe(n) == "placering")
            afbrudt("importer", f"{foerste}-skriv", "foer", "OK laesning er færdigt", f"NÆSTE {foerste}")
        else:
            start(0, "importer" if g == "familier" else g, f"OK {g} er færdigt")
        start(0, g, "er allerede færdigt; intet er kørt")
    start(0, "importer", "OK alle trin er noteret som færdige; intet er kørt")
    T.ok("hvert trin kan afbrydes før og efter skrivningen og fortsætte, og et færdigt trin køres ikke igen")
    return start, rod, afbrudt


def vaernene(db, h, start, rod):
    """På den rigtige base: hver fejl stopper kontrollen eller udgivelsen.  Rettelsen tages tilbage, og til sidst er kontrollen grøn."""
    start(0, "kontrol", "OK kontrol")
    person = lambda post: f"(SELECT DISTINCT canonical_person_id FROM private.reimport_event WHERE operation='person_from_persona' AND payload->>'record_key'='{post}')"  # noqa: E731
    for kode, frem, tilbage in (
            ("BOG_LEVENDE_AFVIGER: 1 er levende", f"UPDATE public.person SET levende=true,privat=true WHERE id={person(K.BO)}", f"UPDATE public.person SET levende=false,privat=false WHERE id={person(K.BO)}"),
            ("BOG_LEVENDE_AFVIGER: 0 er levende", f"UPDATE public.person SET levende=false WHERE id={person(K.JENS)}", f"UPDATE public.person SET levende=true WHERE id={person(K.JENS)}"),
            ("BOG_LEVENDE_AFVIGER: 1 levende er ikke private", f"UPDATE public.person SET privat=false WHERE id={person(K.JENS)}", f"UPDATE public.person SET privat=true WHERE id={person(K.JENS)}"),
            ("BOG_NAVNETRAEF: 1 tekster", f"UPDATE public.narrative SET tekst=tekst||' Søn: Jens.' WHERE subjekt_type='person' AND subjekt_id={person(K.FINN)}",
             f"UPDATE public.narrative SET tekst=left(tekst,-11) WHERE subjekt_type='person' AND subjekt_id={person(K.FINN)}"),
            ("PROEVE_FORAELDRE_AFVIGER", f"UPDATE public.family_member SET family_id=-family_id WHERE rolle='barn' AND person_id={person(K.BO)}",
             f"UPDATE public.family_member SET family_id=-family_id WHERE family_id<0")):
        K.psql(db, f"SET session_replication_role=replica; {frem}")
        start(1, "udgiv", kode)
        K.psql(db, f"SET session_replication_role=replica; {tilbage}")
    start(0, "kontrol", "OK kontrol")
    T.ok("en levende for meget, en for lidt, en, der ikke er privat, en ændret tekst med et godkendt navnetræf og et barn uden forælder stopper udgivelsen")


def tilbage(db, h, start, afbrudt):
    for navn, status in (("udgiv", "publiceret"), ("skjul", "skjult igen"), ("udgiv", "publiceret"), ("skjul", "skjult igen"), ("fortryd", "fortrudt")):
        afbrudt(navn, "fortryd" if navn == "fortryd" else f"{navn}-skriv", "foer")
        afbrudt(navn, "fortryd" if navn == "fortryd" else f"{navn}-skriv", "efter")
        ud = start(0, navn, f"OK {navn}: er allerede sket")
        krav(navn != "udgiv" or "OK synlighed" in ud, "udgiv skal prøve, hvad læserne kan se, også når den fortsætter")
        krav(K.psql(db, "SELECT status FROM private.creation_import WHERE import_key='px'").strip() == status, f"{navn} gav ikke {status}")
    rest = K.psql(db, f"SELECT (SELECT count(*) FROM public.person WHERE id<>{KENDT} AND visning_navn IN ('Ole Prøve','Jens','Ane Eksempel'))||':'||(SELECT count(*) FROM public.person WHERE id={KENDT})").strip()
    krav(rest == "0:1", f"efter fortrydelsen er der {rest} (importens personer : den kendte)")
    start(0, "--status", "fortrudt")
    T.ok("importen kan udgives, skjules, udgives igen og fortrydes helt, og hvert skridt kan afbrydes")


def certifikatet(db):
    """R sætter ikke selv sslmode.  Mod en server uden TLS skal skrivningens forbindelse derfor lykkes med `disable` og falde med miljøet til prod, også når kæden
    starter R uden --vanilla, og en .Renviron siger noget andet.  Den sidste linje viser, at filen virker, når miljøet ikke spærrer for den."""
    maal, lukket = K.psql(db, P.S / "maal.sql").strip(), {"R_ENVIRON_USER": os.devnull, "R_PROFILE_USER": os.devnull}
    with tempfile.TemporaryDirectory() as t:
        (Path(t) / ".Renviron").write_text("PGSSLMODE=disable\nSUPABASE_SSLMODE=require\n")
        for ssl, flag, ekstra, ok in (("disable", ["--vanilla"], lukket, True), ("verify-full", ["--vanilla"], lukket, False), ("verify-full", [], lukket, False), ("verify-full", [], {}, True)):
            env = {**{k: v for k, v in os.environ.items() if k not in lukket}, "PGHOST": "localhost", "PGDATABASE": db, "PGSSLMODE": ssl, "PGSSLROOTCERT": str(bi.CA), **ekstra}
            r = subprocess.run(["Rscript", *flag, P.S / "apply_reimport.R", "--proev-forbindelse", "--forventet-maal", maal, "--tidsgraense-min", "15"], env=env, cwd=t, capture_output=True, text=True)
            krav((r.returncode == 0) is ok and (ok or "SSL" in r.stderr), f"R med sslmode={ssl} {flag} {sorted(ekstra)}: exit {r.returncode} {r.stderr[-300:]}")
    T.ok("kravet om serverens certifikat når frem til R")


def main():
    skabelon, praefiks = sys.argv[1:3]
    T.miljoe()
    baser = T.Baser(praefiks)
    with tempfile.TemporaryDirectory() as t:
        t = Path(t).resolve()
        try:
            a, b = klargoer_baser(baser, skabelon)
            certifikatet(a)
            proeven(a, t / "px")
            start, rod, afbrudt = den_rigtige(b, t / "px", t / "privat", a)
            vaernene(b, t / "px", start, rod)
            tilbage(b, t / "px", start, afbrudt)
        finally:
            baser.ryd()


if __name__ == "__main__":
    main()

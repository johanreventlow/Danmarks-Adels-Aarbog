#!/usr/bin/env python3
"""Prøveimportens program (tools/ny-udgave/proeveimport.py) på den opdigtede bog fra test-ny-udgave-kaede.py, i en engangsbase med eller
uden databaseændringen (blokken klassisk-import).

  PGHOST=<socket-mappe> PGPORT=… test-ny-udgave-proeveimport.py <skabelonbase> <præfiks>

Prøver, at programmet lægger blokken i en base, der mangler den, og kun dér; at det stopper ved hvert menneskes svar, fortsætter med samme
kommando og ikke kalder en model; og at resultatet er det samme facit som kædeprøvens.  Skærmen må aldrig vise et navn fra bogen.
"""
from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import re
import sys
import tempfile
from pathlib import Path

_s = importlib.util.spec_from_file_location("kaede", Path(__file__).with_name("test-ny-udgave-kaede.py"))
K = importlib.util.module_from_spec(_s)
sys.modules["kaede"] = K
_s.loader.exec_module(K)
sys.path.insert(0, str(K.ROD / "tools/ny-udgave"))
import proeveimport as P  # noqa: E402

T, krav = K.T, K.krav
#: Positivlisten er låst i repoets references/; den opdigtede bogs er låst i prøvens egen fil, også for underprocesserne.
INDPAK = """import functools,runpy,sys
sys.path[:0]=[{s!r},{a!r}]
import {bv} as bv
bv.laes_udelukkede=functools.partial(bv.laes_udelukkede,leverandoerfil=__import__('pathlib').Path({lev!r}))
sys.argv=sys.argv[1:]
runpy.run_path(sys.argv[0],run_name='__main__')
"""


class Proeve(P.Proeve):
    svarer = False

    def py(self, navn, script, *arg, **kw):
        return self.koer(navn, [sys.executable, self.hjem / "indpak.py", P.S / script, *arg], **kw)

    def besvar(self, ark):
        if self.svarer:
            besvar(ark)


def besvar(ark):
    a = K.laes(ark / "ark.json")
    svar = {q["id"]: {"valg": K.vaelg(q), "tid": 0, "binding": q["binding_sha256"]} for kort in a["kort"] for q in kort["spoergsmaal"]}
    K.skriv(ark / "svar.json", {"skema": K.kort_ark.SVAR_SKEMA, "ark_sha256": K.kort_ark.ark_sha256(a), "opdigtet": False, "svar": svar, "bekraeftelser": {}})


def privat_mappe(h):
    """Bogens private mappe, som den ser ud efter udtrækket: svarene er lavet, før kilden fik sit id i basen."""
    h.mkdir(mode=0o700)
    bog = K.Bog(h, 990048)
    bog.fase1(h / "fase1", "00000000-0000-4000-8000-000000000001")
    k = K.Import.__new__(K.Import)
    k.m = h
    liste = bog.positivliste()
    k.udtraekkets_filer(h / "fase1", bog, liste)
    s = {t["klasse"]: K.laes(h / "fase1" / t["manifest"]) for t in K.laes(h / "fase1/kaede.json")["steps"] if t["klasse"] in ("source_evidence", "clause_evidence")
         and K.laes(h / "fase1" / t["profil"])["writer_config"]["helpost_observation_kind"] == "person_post"}
    hri = K.bcm.udskaer(s["source_evidence"], s["clause_evidence"], bog.kildetekst, liste, source_id=990048, persona_key_prefix=K.PREFIX, udelukkede=True)
    haand = {"schema_version": "haand-svar-1.0", "ark_sha256": K.haandark.ark_sha256(hri), "svar": {K.JENS: {"person.name": "Jens", "person.birth": "f. 1910"}}}
    (h / "indpak.py").write_text(INDPAK.format(s=str(P.S), a=str(K.ROD / "tools/afgoerelsespakke"), bv=K.bv.__name__, lev=str(h / "leverandoerer.json")), encoding="utf-8")
    K.skriv(h / "bog.json", K.BOGFIL)
    K.skriv(h / "samme.json", [{"praedikat": "samme_person", "record_key": K.EJLER_B, "valg": f"post:{K.EJLER_A}", "begrundelse": "Bogens henvisning (Se S. 3)."}])
    K.skriv(h / "opsaetning.json", {
        "bog": str(h / "bog.json"), "verificeret": "verificeret.txt", "indledning": "indledning.json", "saml_orddeling": "samlede.json", "positivliste": "positivliste.json",
        "haand_svar": "haandark-svar.json", "erklaeringer": "samme.json", "par": [[K.BENT, K.AAGE, "sandsynlig", "den ældre følge"], [K.OLE, K.BENT, "sandsynlig", "den ældre følge"]],
        "model": {a: {"input": f"{a}-runner-input.json", "manifest": f"{a}-manifest.json", "lager": f"lager-{a}"} for a in P.ARTER}})
    return haand


def grundlag(rod):
    """En rettet opsætning: før trinnet er skrevet, bygges den afledte fil igen, og bagefter stopper det."""
    rod.mkdir(mode=0o700)
    p, fil = object.__new__(Proeve), rod / "x.json"
    p.rod = rod
    for data, laast, findes in (([1], False, False), ([1], False, True), ([1], True, True), ([2], False, False)):
        p.uaendret("x", fil, data, laast, "x")
        krav(fil.exists() == findes, "en afledt fil overlever en rettelse, eller en uændret bygges igen")
        fil.write_text("{}")
    try:
        p.uaendret("x", fil, [3], True, "x")
    except P.Stop as fejl:
        krav(fejl.kode == "PROEVE_OPSAETNING_AENDRET" and fil.exists(), "forkert stop")
    else:
        krav(False, "en rettelse efter det skrevne trin skal stoppe")


def koer(db, h, ventet, tekst):
    ud, fejl = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(ud), contextlib.redirect_stderr(fejl):
        kode = P.main(["--base", db, "--opsaetning", str(h / "opsaetning.json")], Proeve)
    alt = ud.getvalue() + fejl.getvalue()
    krav(kode == ventet and tekst in alt, f"ventede exit {ventet} og »{tekst}«, fik {kode}: {alt[-1500:]}")
    navne = {o for _, n in ((k, v[0]) for k, v in K.LIV.items()) for o in n.split()} | {"Jens", "Eksempel", "Fiktiv", "Opdigtet", "Digt", "Vers"}
    krav(not re.search(rf"\b({'|'.join(sorted(navne))})\b", alt), "skærmen viser et navn fra bogen")
    return alt


def main():
    skabelon, praefiks = sys.argv[1:3]
    T.miljoe()
    baser = T.Baser(praefiks)
    with tempfile.TemporaryDirectory() as t:
        try:
            db = baser.kopi(skabelon, "pi")
            K.psql(db, K.ROD / "tests/sql/import-kontrol/e2e-bootstrap.sql")
            h = Path(t).resolve() / "px"
            haand = privat_mappe(h)
            har_blok = K.psql(db, "SELECT to_regprocedure('private.uden_klammer(text)') IS NOT NULL").strip() == "t"
            Proeve.leverandoerfil = h / "leverandoerer.json"
            aendret = baser.kopi(db, "aendret")
            K.psql(aendret, "UPDATE pg_proc SET prosrc=prosrc||' ' WHERE oid='private.creation_import_tabelklasse()'::regprocedure")
            koer(aendret, h, 1, "PROEVE_ANDEN_BLOK" if har_blok else "PROEVE_FUNKTION_AFVIGER")
            T.ok("en funktion, der ikke er den ventede, stopper kørslen, før noget er ændret")
            grundlag(h / "grundlag")
            alt = koer(db, h, 3, "PROEVE_HAANDARK_MANGLER")
            krav(("er lagt i kopien" in alt) != har_blok, "blokken lægges i en base, der mangler den, og kun dér")
            K.skriv(h / "haandark-svar.json", haand)
            et_svar = next(f for f in sorted((h / "lager-person_post").rglob("*.json")))
            gemt = et_svar.read_bytes()
            et_svar.unlink()
            koer(db, h, 1, "PROEVE_SVAR_MANGLER_I_LAGERET")
            et_svar.write_bytes(gemt)
            o = K.laes(h / "opsaetning.json")
            K.skriv(h / "opsaetning.json", {**o, "erklaeringer": None, "par": [[*o["par"][0], [0, 9999]], *o["par"][1:]]})
            foerst = koer(db, h, 1, f"PROEVE_PAR_STED: stedet i forælderens post ligger ikke i netop ét tekststykke: {K.BENT} hos {K.AAGE}")
            K.skriv(h / "opsaetning.json", {**o, "erklaeringer": None, "par": [[*o["par"][0], [0, 5]], *o["par"][1:]]})
            alt = foerst + koer(db, h, 3, "ark-01 venter på svar")
            krav(alt.count("0 modelkald") == 2 and "lagt i kopien" not in alt, "svarene skal genbruges, og blokken kun lægges i én gang")
            krav("KORT ark-01" in alt and f"første led uden forælder: {', '.join(sorted((K.AAGE, K.EJLER_B)))}\n" in alt, "det første ark eller listen over første led uden forælder mangler")
            o["par"][0].append([0, 5])
            K.skriv(h / "opsaetning.json", {**o, "par": o["par"][:1], "erklaeringer": None})
            koer(db, h, 1, "PROEVE_OPSAETNING_AENDRET")
            K.skriv(h / "opsaetning.json", o)
            koer(db, h, 3, "ark-02 venter på svar")
            alt = koer(db, h, 3, "ark-02 venter på svar")
            krav("KORT ark" not in alt, "et uændret grundlag må ikke give et nyt ark")
            T.ok("et rettet forældrepar og en ny erklæring bliver ikke overset; et skrevet trin stopper, og ellers kommer et nyt ark")
            T.ok("programmet stopper ved håndarket og ved kortene, og samme kommando fortsætter; mangler et gemt svar, stopper det i stedet for at spørge en model")
            rod = h / "kaede" / f"lokal-{db}"
            besvar(rod / "ark-02")   # ark-01 blev afløst, før nogen svarede på det
            Proeve.svarer = True
            alt = koer(db, h, 0, '"status": "skrevet"')
            krav('"poster": 12, "vielser": 5, "uden_navn": 0, "aegtefaeller": 5' in alt and "BEMÆRK" not in alt, "antallet af poster, vielser og ægtefæller passer ikke")
            krav('"kan_leve": true' in alt and '"synlige": 0' in alt, "importen har ingen, der kan leve, eller noget er synligt")
            k = K.Import.__new__(K.Import)
            k.db = db
            K.facit(k)
            koer(db, h, 0, f"OK forbindelser: 10 børn har bogens forælder, og 8 har også den anden; uden den anden: {', '.join(sorted((K.BENT, K.OLE)))}")
            koer(db, h, 0, "OK ægteskabsoverskrifter: 4 af 4 børn står hos den, overskriften nævner")
            byt = "SET session_replication_role=replica; UPDATE public.person SET visning_navn=CASE visning_navn WHEN 'Else Fiktiv' THEN 'Ida Opdigtet' ELSE 'Else Fiktiv' END WHERE visning_navn IN ('Else Fiktiv','Ida Opdigtet')"
            K.psql(db, byt)
            koer(db, h, 4, f"4 børn står hos en anden end den, overskriften nævner: {', '.join(sorted((K.ANNA, K.IB, K.BO, K.EJLER_A)))}")
            K.psql(db, byt)
            barn = """m.rolle='barn' AND m.person_id=(SELECT DISTINCT canonical_person_id FROM private.reimport_event WHERE operation='person_from_persona' AND payload->>'record_key'='%s')"""
            K.psql(db, f"SET session_replication_role=replica; UPDATE public.family_member m SET family_id=(SELECT m.family_id FROM public.family_member m WHERE {barn % K.ANNA}) WHERE {barn % K.BO}")
            koer(db, h, 4, f"4 børn følger ikke bogens ægteskabsoverskrifter: {', '.join(sorted((K.ANNA, K.IB, K.BO, K.EJLER_A)))}")
            K.psql(db, f"SET session_replication_role=replica; DELETE FROM public.family_member m WHERE {barn % K.BO}")
            koer(db, h, 4, f"1 børn har ikke netop den forælder, bogen siger: {K.BO}")
            T.ok("et barn i det forkerte ægteskab og et barn uden forælder bliver fundet, også når kæden er tilfreds")
            K.skriv(rod / "blok-sha.txt", "x")
            koer(db, h, 1, "PROEVE_ANDEN_BLOK")
            aabne = [f for f in rod.rglob("*") if f.is_file() and f.stat().st_mode & 0o077]
            krav(not aabne, f"{len(aabne)} filer kan læses af andre")
            T.ok("en ny kørsel ændrer intet, og alle filer er private")
        finally:
            baser.ryd()


if __name__ == "__main__":
    main()

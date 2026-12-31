#!/usr/bin/env python3
"""Kan en bog, der er ført ind før blokken tillaeg-kerne, stadig skjules og fortrydes efter den (#883 opgave 12)?  Køres af tests/sql/test-tillaeg-bog.sh:

  tillaeg_bog.py <checkout af BOG_COMMIT> <base af PROD_SQL> <præfiks> <blok.sql> <foer.sql> [<navn på en base, der beholdes med bogen udgivet>]

Den opdigtede bog fra test-ny-udgave-bogstart.py føres ind og udgives med de programmer, der lå i BOG_COMMIT.  Fra den samme udgivne base går tre veje:
  kontrol   skjul, fortryd; blokken er aldrig med
  udgivet   blokken, skjul, fortryd
  skjult    skjul, blokken, fortryd
Alle rækker i alle tabeller i public og private sammenlignes: de to veje med blokken skal slette, ændre og tilføje præcist det samme som kontrollen; hver
række fra før bogen skal være urørt; og af bogens egne må kun sporet være tilbage.  Den ene undtagelse er identitetsvagtens tæller (TAELLER), som hver
sammenkobling af to personer tæller op, også uden blokken; den skal stå på det samme som i kontrollen.  Udskriften har kun antal, koder og tabelnavne.
"""
from __future__ import annotations

import importlib.util
import os
import shutil
import sys
import tempfile
from collections import Counter
from pathlib import Path

BOG, SKABELON, PRAEFIKS, BLOK, FOER = Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3], Path(sys.argv[4]).resolve(), Path(sys.argv[5]).resolve()
BEHOLD = sys.argv[6] if len(sys.argv) > 6 else None
os.chdir(BOG)
_s = importlib.util.spec_from_file_location("bogstartproeve", BOG / "tests/sql/test-ny-udgave-bogstart.py")
S = importlib.util.module_from_spec(_s)
sys.modules["bogstartproeve"] = S
_s.loader.exec_module(S)
K, T, krav = S.K, S.T, S.krav

#: Én række med en generation. Forbindelsens nummer og transaktionen i den siger intet om bogen og er ikke med i summen.
TAELLER = "private.identity_mutation_generation"

#: Importens eget register: hvilke rækker den skrev, og i hvilke kørsler. Det er sporet selv og har derfor ingen klasse i creation_import_tabelklasse().
REGISTER = {"private.creation_import", "private.creation_import_batch", "private.creation_import_write"}

#: Hver række som en sum uden tomme felter: blokken giver private.creation_import_godkendelse to kolonner, der er tomme for en bog.
RAEKKER = """SET timezone='UTC'; SET client_min_messages=warning;
CREATE TEMP TABLE ud(tabel text, sum text);
DO $$ DECLARE r record; BEGIN
  FOR r IN SELECT c.oid::regclass::text AS rel, n.nspname||'.'||c.relname AS navn FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p') AND NOT c.relispartition LOOP
    EXECUTE format('INSERT INTO ud SELECT %L,md5((jsonb_strip_nulls(to_jsonb(t))%s)::text) FROM %s t',r.navn,
      CASE WHEN r.navn='private.identity_mutation_generation' THEN $x$-'guard_backend_pid'-'guard_transaction_id'$x$ ELSE '' END,r.rel);
  END LOOP; END $$;
SELECT tabel||' '||sum FROM ud"""


def raekker(db, mindst=1000):
    ud = Counter(K.psql(db, RAEKKER).split("\n"))
    ud.pop("", None)
    krav(sum(ud.values()) >= mindst, f"{db}: kun {sum(ud.values())} rækker læst; sammenligningen beviser intet")
    return ud


def pr_tabel(c):
    ud = Counter()
    for linje, n in c.items():
        ud[linje.split(" ")[0]] += n
    return dict(sorted(ud.items()))


def en_transaktion(db, *filer):
    r = T.sh("psql", "-X", "-q", "-1", "-v", "ON_ERROR_STOP=1", "-d", db, *[x for f in filer for x in ("-f", f)])
    return r.returncode, r.stderr


def main():
    T.miljoe()
    baser = T.Baser(PRAEFIKS)
    with tempfile.TemporaryDirectory() as t:
        t = Path(t).resolve()
        try:
            a, b = S.klargoer_baser(baser, SKABELON)
            foer = raekker(b, 100)   # før bogen er der kun opsætningens rækker
            S.proeven(a, t / "px")
            start, rod, _ = S.den_rigtige(b, t / "px", t / "privat", a)
            start(0, "udgiv", "OK synlighed")
            status = lambda: K.psql(b, "SELECT status FROM private.creation_import WHERE import_key='px'").strip()  # noqa: E731
            krav(status() == "publiceret", "bogen er ikke udgivet")
            udgivet, klasser = raekker(b), dict(x.split("|") for x in K.psql(b, "SELECT CASE WHEN tabel LIKE 'private.%' THEN tabel ELSE 'public.'||tabel END||'|'||klasse FROM private.creation_import_tabelklasse()").split())
            bogens = udgivet - foer
            slettes = Counter({k: n for k, n in bogens.items() if klasser.get(k.split(" ")[0]) == "slettes"})
            krav(sum(slettes.values()) > 50, f"bogen har kun {sum(slettes.values())} rækker, der skal slettes; prøven beviser intet")
            gemt = baser.kopi(b, "gemt")
            if BEHOLD:
                krav(T.sh("createdb", "-T", b, BEHOLD).returncode == 0, f"{BEHOLD} kunne ikke oprettes")
            shutil.copytree(t / "privat", t / "privat-gemt")

            def forfra():
                """Basen og bogens private mappe, som de var, da bogen var udgivet."""
                # Med samme OID: bogens private mappe er bundet til databasen, og »udgiv« afviser en anden.
                oid = K.psql("postgres", f"SELECT oid FROM pg_database WHERE datname='{b}'").strip()
                krav(T.sh("dropdb", b).returncode == 0, "basen kunne ikke slettes")
                K.psql("postgres", f'CREATE DATABASE "{b}" TEMPLATE "{gemt}" OID {int(oid)}')
                shutil.move(t / "privat", t / f"privat-brugt-{len(list(t.glob('privat-brugt-*')))}")
                shutil.copytree(t / "privat-gemt", t / "privat")

            def blok():
                kode, fejl = en_transaktion(b, BLOK)
                krav(kode == 0, f"blokken fejlede: {fejl[-300:]}")

            def skjul():
                start(0, "skjul", "OK skjul")
                krav(status() == "skjult igen", "bogen er ikke skjult")

            def fortryd():
                start(0, "fortryd", "OK fortryd")
                krav(status() == "fortrudt", "bogen er ikke fortrudt")
                return raekker(b)

            skjul()
            kontrol = fortryd()

            forfra()
            kode, fejl = en_transaktion(b, FOER, BLOK)
            krav(kode == 0, f"før-kontrollen og blokken fejlede med en udgivet bog: {fejl[-300:]}")
            skjul()
            start(1, "udgiv", "BOG_FUNKTIONER")
            efter_udgivet = fortryd()

            forfra()
            skjul()
            kode, fejl = en_transaktion(b, FOER, BLOK)
            krav(kode != 0 and "TK_FOER_SKJULT" in fejl, "før-kontrollen lod en skjult bog slippe igennem")
            blok()
            start(1, "udgiv", "BOG_FUNKTIONER")
            efter_skjult = fortryd()

            afvigelser = []   # alle på én gang: en kørsel tager over en halv time

            def tjek(ok, tekst):
                if not ok:
                    afvigelser.append(tekst)

            def taeller(x):
                return Counter({k: n for k, n in x.items() if k.split(" ")[0] == TAELLER})

            krav(not REGISTER & set(klasser), f"importens register har fået en klasse: {REGISTER & set(klasser)}")
            krav(sum(taeller(foer).values()) == 1, f"{TAELLER} har ikke præcis én række; undtagelsen for den gælder ikke mere")
            for navn, x in (("kontrol", kontrol), ("udgivet", efter_udgivet), ("skjult", efter_skjult)):
                tjek(taeller(x) == taeller(kontrol), f"{navn}: identitetsvagtens tæller står ikke som i kontrollen")
                tjek(not (v := foer - x - taeller(foer)), f"{navn}: rækker fra før bogen er væk eller ændret: {pr_tabel(v)}")
                tjek(not (v := slettes & x), f"{navn}: rækker, bogen selv skrev, er tilbage: {pr_tabel(v)}")
                spor = pr_tabel(x - foer)
                fremmed = {n: v for n, v in spor.items() if klasser.get(n) in ("slettes", None) and n not in REGISTER}
                tjek(not fremmed, f"{navn}: rækker uden for sporet er kommet til: {fremmed}")
                tjek((x & udgivet, pr_tabel(x - udgivet)) == (kontrol & udgivet, pr_tabel(kontrol - udgivet)),
                     f"{navn}: afviger fra kontrollen: mangler {pr_tabel((kontrol & udgivet) - x)}, for meget {pr_tabel((x & udgivet) - kontrol)}, nye {pr_tabel(x - udgivet)} mod {pr_tabel(kontrol - udgivet)}")
            krav(not afvigelser, "\n".join(afvigelser))
            print(f"ANTAL raekker_foer_bogen {sum(foer.values())}\nANTAL bogens_raekker {sum(bogens.values())}\nANTAL bogens_raekker_der_skal_slettes {sum(slettes.values())}")
            print("Sporet, der er tilbage (som uden blokken): " + ", ".join(f"{n} ({klasser.get(n, 'register')}) {v}" for n, v in pr_tabel(kontrol - foer).items()))
            T.ok("bogen kan skjules og fortrydes efter blokken, også når den var skjult før, og fortrydelsen gør præcis det samme som uden blokken")
        finally:
            baser.ryd()


if __name__ == "__main__":
    main()

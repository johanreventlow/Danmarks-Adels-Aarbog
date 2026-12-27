#!/usr/bin/env python3
"""Hold blokken klassisk-import ens med schema.sql.

    python3 tools/klassisk-import-ddl/synk.py           skriv alt nedenfor om ud fra schema.sql
    python3 tools/klassisk-import-ddl/synk.py --tjek    skriv intet; exit 1, hvis noget ikke er ens byte for byte

Er en funktion rettet i schema.sql, er det den ene kommando, der skal køres. Den skriver:
  db-migrations.sql                         hele blokken klassisk-import: schema.sql's afsnit »klassisk-import-regler« og »klassisk-import-boern«, hver
                                            funktion uden for dem, der er ændret siden prods SQL, og de tre tabelændringer
  db-verify.sql                             summerne og tabellernes regler i enheden klassisk-import, og de samme funktioners summer i ældre enheder
  tools/klassisk-import-ddl/foer.sql        summerne på de kroppe, blokken erstatter i prod, de nye navne og tabellernes gamle regler
  docs/runbooks/…-fortryd.sql               prods gamle kroppe og regler
  tools/klassisk-import-ddl/koer-blok.zsh   SHA-256 på filerne, der køres i prod

Prods SQL er det commit, der står som PROD_SQL i tests/sql/test-klassisk-import-upgrade.sh, og kun dér. Skiftes det, så kør scriptet igen.
Læsningen af funktioner og mærker er bogtekst-scriptets (tools/bogtekst-sletning-ddl/synk.py). Kræver kun python3 og git; forbinder aldrig til en database.
"""
import importlib.util
import re
import subprocess
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
MAPPE = "tools/klassisk-import-ddl"
TEST = "tests/sql/test-klassisk-import-upgrade.sh"
FORTRYD = "docs/runbooks/2026-12-26-klassisk-import-ddl-fortryd.sql"
NAVN = "klassisk-import"
AFSNIT = (("-- BEGIN klassisk-import-regler", "-- END klassisk-import-regler"), ("-- BEGIN klassisk-import-boern", "-- END klassisk-import-boern"))
OPERATION = "samme_som"
#: Den ene sætning i afsnittene, der ikke er en funktion. Den låser private.reimport_event hver gang; blokken kører den kun, når operationen mangler.
UDVID = f"SELECT private.ensure_reimport_operations(ARRAY['{OPERATION}']);\n"

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("bogtekst_synk", ROD / "tools/bogtekst-sletning-ddl/synk.py")
faelles = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(faelles)
fejl, sha, imellem, udtraek = faelles.fejl, faelles.sha, faelles.imellem, faelles.udtraek

HOVED = """-- BEGIN klassisk-import
-- Import af ældre årbøger i klassisk opstilling (docs/evidensbaseret-genimport/ny-udgave/README.md). Alt nyt vælges i en profil eller en ny
-- disposition; uden valget opfører importen sig som før. Ingen læserfunktion ændres.
-- SKRIV IKKE HER: blokken dannes af schema.sql med python3 tools/klassisk-import-ddl/synk.py. Kroppene er de endelige.
-- Ingen data ændres. Kan køres igen. Køres alene i én transaktion i prod. Ved en hel kørsel af filen overskriver den de ældre kroppe ovenfor.
-- Låse, første gang: private.relation_persona_profile, private.creation_import_disposition og private.reimport_event låses helt til COMMIT.
-- Kun importen, redaktionens importvisninger og sletning af personer og steder bruger dem; ingen læser gør. Køres blokken igen, låses intet.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';

-- Kolonnen først: private.kildens_vielsesform nedenfor læser den.
DO $klassisk_kolonne$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='private.relation_persona_profile'::regclass AND attname='vielsesform' AND NOT attisdropped) THEN
    ALTER TABLE private.relation_persona_profile ADD COLUMN @KOLONNE@;
  END IF;
END $klassisk_kolonne$;

"""
HALE = """
-- Tabellernes regler til sidst, så låsene holdes kortest. De røres kun, når de ikke allerede er udvidet.
DO $klassisk_regler$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='private.creation_import_disposition'::regclass AND conname='creation_import_disposition_art_check'
                  AND strpos(pg_get_constraintdef(oid),'''samme_person''')>0 AND strpos(pg_get_constraintdef(oid),'''vielse_konfidens''')>0) THEN
    ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_art_check,
      ADD CONSTRAINT creation_import_disposition_art_check @ART@;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='private.creation_import_disposition'::regclass AND conname='creation_import_disposition_check'
                  AND strpos(pg_get_constraintdef(oid),'''samme_person''')>0) THEN
    ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_check,
      ADD CONSTRAINT creation_import_disposition_check @PERSON@;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='private.reimport_event'::regclass AND conname='reimport_event_operation_check'
                  AND pg_get_constraintdef(oid) ~ '[{,]samme_som[,}]') THEN
    PERFORM private.ensure_reimport_operations(ARRAY['samme_som']);
  END IF;
END $klassisk_regler$;

SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';
-- END klassisk-import
"""


def netop_en(moenster, tekst, hvad):
    fundne = re.findall(moenster, tekst, re.M)
    if len(fundne) != 1:
        fejl(f"{hvad} skal stå præcis én gang i schema.sql; fandt {len(fundne)}")
    return fundne[0]


class Regler:
    """De tre tabelregler, som én udgave af schema.sql skriver dem, og som PostgreSQL viser dem i pg_get_constraintdef."""

    def __init__(self, sql):
        self.art = netop_en(r"^  art text NOT NULL (CHECK \(art IN \([^)]*\)\)),$", sql, "dispositionens arter")
        self.person = netop_en(r"^  person_id bigint REFERENCES public\.person\(id\) (CHECK \(person_id IS NULL OR art IN \([^)]*\)\)),$", sql, "dispositionens person_id")
        ops = netop_en(r"CONSTRAINT reimport_event_operation_check CHECK\(operation = ANY\('\{([^}]*)\}'::text\[\]\)\)", sql, "listen over operationer").split(",")
        self.operationer = sorted({*ops, *([OPERATION] if UDVID in sql else [])})

    def vist(self):
        ord_i = lambda t: ", ".join(f"'{x}'::text" for x in re.findall(r"'([a-z_]+)'", t))
        return [("private.creation_import_disposition", "creation_import_disposition_art_check", f"CHECK ((art = ANY (ARRAY[{ord_i(self.art)}])))"),
                ("private.creation_import_disposition", "creation_import_disposition_check",
                 f"CHECK (((person_id IS NULL) OR (art = ANY (ARRAY[{ord_i(self.person)}]))))"),
                ("private.reimport_event", "reimport_event_operation_check", f"CHECK ((operation = ANY ('{{{','.join(self.operationer)}}}'::text[])))")]

    def liste(self):
        return ",\n".join(f"    ('{t}','{n}',$def${d}$def$)" for t, n, d in self.vist()) + "\n"


def main():
    tjek = sys.argv[1:] == ["--tjek"]
    if sys.argv[1:] and not tjek:
        sys.exit("Brug: synk.py [--tjek]")
    laes = lambda sti: (ROD / sti).read_text(encoding="utf-8")
    prod = re.findall(r"^PROD_SQL=([0-9a-f]{40})\b", laes(TEST), re.M)
    if len(prod) != 1:
        fejl(f"PROD_SQL skal stå præcis én gang i {TEST} med hele commit-id'et")
    git = subprocess.run(["git", "-C", str(ROD), "show", f"{prod[0]}:schema.sql"], capture_output=True)
    if git.returncode:
        fejl(f"schema.sql findes ikke ved {prod[0]}")
    skema, gammelt = laes("schema.sql"), git.stdout.decode()

    # --- hvad er ændret ---
    nu, foer = faelles.funktioner(skema), faelles.funktioner(gammelt)
    dele = [faelles.afsnit(skema, *a) for a in AFSNIT]
    nye = [f for k, f in nu.items() if k not in foer]
    aendret = [f for k, f in nu.items() if k in foer and foer[k].tekst != f.tekst]
    erstattet = [foer[k] for k, f in nu.items() if k in foer and foer[k].tekst != f.tekst]
    if vaek := [g.signatur for k, g in foer.items() if k not in nu]:
        fejl(f"funktioner i prod findes ikke i schema.sql: {', '.join(vaek)}; blokken kan kun tilføje og erstatte")
    if skaeve := [f.signatur for f in nye if sum(f.tekst in d for d in dele) != 1] + [f.signatur for f in aendret if any(f.tekst in d for d in dele)]:
        fejl(f"nye funktioner skal stå i et af de to afsnit og ændrede uden for dem: {', '.join(skaeve)}")
    navne = [f.navn for f in nu.values()]
    if flere := sorted({f.navn for f in [*nye, *aendret] if navne.count(f.navn) != 1}):
        fejl(f"funktioner findes i mere end én form: {', '.join(flere)}")
    regler, gamle_regler = Regler(skema), Regler(gammelt)
    kolonne = netop_en(r"^  (vielsesform text NOT NULL .*),$", skema, "kolonnen vielsesform")

    # --- blokken: alt i schema.sql's egen rækkefølge, som er den, en frisk base indlæses i ---
    def afsnittet(tekst):
        """Afsnittet, så det kan køres igen. Andet end funktioner, rettigheder, kommentarer og den ene kendte sætning afvises."""
        rest = re.sub(r"\s*--[^\n]*", "", tekst.replace(UDVID, ""))
        for f in nye:
            rest = rest.replace(re.sub(r"\s*--[^\n]*", "", f.tekst), "")
        if fremmed := [s.strip() for s in rest.split(";") if s.strip() and not re.match(r"(REVOKE ALL|GRANT EXECUTE) ON FUNCTION ", s.strip())]:
            fejl(f"et afsnit har en sætning, blokken ikke kender: {fremmed[0][:120]}")
        return re.sub(r"^CREATE FUNCTION ", "CREATE OR REPLACE FUNCTION ", tekst.replace(UDVID, "-- Operationen føjes til listen sidst i blokken.\n"), flags=re.M)
    if skema.count(UDVID) != 1 or sum(d.count(UDVID) for d in dele) != 1:
        fejl("udvidelsen af operationslisten skal stå præcis én gang, i et af de to afsnit")
    stykker = [(skema.index(d), afsnittet(d)) for d in dele] + [(f.start, f.erstat + "\n") for f in aendret]
    blok = HOVED.replace("@KOLONNE@", kolonne) + "\n".join(t for _, t in sorted(stykker)) + HALE.replace("@ART@", regler.art).replace("@PERSON@", regler.person)
    mig = laes("db-migrations.sql")
    start = mig.find(f"-- BEGIN {NAVN}\n")
    if start < 0:
        mig += "\n"
        start, blok_foer = len(mig), ""
    else:
        slut = mig.find(f"-- END {NAVN}\n")
        if slut < 0 or mig.count(f"-- BEGIN {NAVN}\n") != 1:
            fejl(f"blokken {NAVN} skal stå præcis én gang i db-migrations.sql")
        blok_foer = mig[start:slut + len(f"-- END {NAVN}\n")]
    ny_mig = mig[:start] + blok + mig[start + len(blok_foer):]

    # --- db-verify.sql ---
    def har_grant(f, sql):
        return bool(re.search(rf"GRANT EXECUTE ON FUNCTION [^;]*{re.escape(f.navn)}\({re.escape(f.typer)}\)[^;]* TO authenticated;", sql))
    boolsk = lambda b: "true" if b else "false"
    liste = lambda fs, sql: ",\n".join(f"    ('{f.signatur}','{f.md5}','{f.indstillinger}',{boolsk(f.definer)},{boolsk(har_grant(f, sql))})"
                                       for f in sorted(fs, key=lambda f: f.signatur)) + "\n"
    ny_ver = imellem(laes("db-verify.sql"), "    -- SYNK klassisk summer", "    -- SYNK SLUT klassisk summer", liste([*nye, *aendret], skema), "db-verify.sql")
    ny_ver = imellem(ny_ver, "    -- SYNK klassisk regler", "    -- SYNK SLUT klassisk regler", regler.liste(), "db-verify.sql")
    for f in aendret:
        # Også i de andre enheder, som binder funktionens krop og indstillinger.
        ny_ver = re.sub(rf"('{re.escape(f.signatur)}',\s*')[0-9a-f]{{32}}'(,\s*')?(?(2)search_path=[^']*')",
                        lambda m: f"{m[1]}{f.md5}'" + (f"{m[2]}{f.indstillinger}'" if m[2] else ""), ny_ver)

    # --- foer.sql og tilbagerulningen ---
    ny_foer = imellem(laes(f"{MAPPE}/foer.sql"), "    -- SYNK summer", "    -- SYNK SLUT summer", liste(erstattet, gammelt), "foer.sql")
    ny_foer = imellem(ny_foer, "    -- SYNK nye navne", "    -- SYNK SLUT nye navne", ",\n".join(f"    '{n}'" for n in sorted(f.navn for f in nye)) + "\n", "foer.sql")
    ny_foer = imellem(ny_foer, "    -- SYNK regler", "    -- SYNK SLUT regler", gamle_regler.liste(), "foer.sql")
    ny_fort = imellem(laes(FORTRYD), "-- SYNK gamle kroppe", "-- SYNK SLUT gamle kroppe", "".join(g.erstat + "\n" for g in sorted(erstattet, key=lambda g: g.start)), FORTRYD)
    ny_fort = imellem(ny_fort, "-- SYNK nye funktioner", "-- SYNK SLUT nye funktioner", "".join(f"DROP FUNCTION {s};\n" for s in sorted(f.signatur for f in nye)), FORTRYD)
    tilbage = "".join(f"ALTER TABLE {t} DROP CONSTRAINT {n},\n  ADD CONSTRAINT {n} {d};\n" for t, n, d in gamle_regler.vist())
    ny_fort = imellem(ny_fort, "-- SYNK gamle regler", "-- SYNK SLUT gamle regler", tilbage, FORTRYD)

    # --- koer-blok.zsh ---
    summer = {
        "BLOK": udtraek(ny_mig, f"-- BEGIN {NAVN}", f"-- END {NAVN}", "db-migrations.sql"),
        "ENHED": udtraek(ny_ver, f"-- BEGIN-VERIFY {NAVN}", f"-- END-VERIFY {NAVN}", "db-verify.sql"),
        "FOER": ny_foer, "FORTRYD": ny_fort,
    }
    ny_koer = laes(f"{MAPPE}/koer-blok.zsh")
    for navn, tekst in summer.items():
        ny_koer, antal = re.subn(rf"^SHA_{navn}=.*$", f"SHA_{navn}={sha(tekst)}", ny_koer, flags=re.M)
        if antal != 1:
            fejl(f"SHA_{navn} skal stå præcis én gang i koer-blok.zsh")

    uens = []
    for sti, nyt in (("db-migrations.sql", ny_mig), ("db-verify.sql", ny_ver), (f"{MAPPE}/foer.sql", ny_foer), (FORTRYD, ny_fort), (f"{MAPPE}/koer-blok.zsh", ny_koer)):
        if laes(sti) != nyt:
            uens.append(sti)
            if not tjek:
                (ROD / sti).write_text(nyt, encoding="utf-8")
    print(f"SYNK: {len(nye)} nye og {len(aendret)} ændrede funktioner i blokken")
    if tjek and uens:
        fejl("ikke ens med schema.sql: " + ", ".join(uens) + f". Kør python3 {MAPPE}/synk.py")
    print("SYNK OK: alt er ens med schema.sql" if tjek or not uens else "SYNK: skrev " + ", ".join(uens))


if __name__ == "__main__":
    main()

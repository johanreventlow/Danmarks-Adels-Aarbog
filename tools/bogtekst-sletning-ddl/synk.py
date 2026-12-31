#!/usr/bin/env python3
"""Hold blokken bogtekst-sletning ens med schema.sql (#883).

    python3 tools/bogtekst-sletning-ddl/synk.py           skriv alt nedenfor om ud fra schema.sql
    python3 tools/bogtekst-sletning-ddl/synk.py --tjek    skriv intet; exit 1, hvis noget ikke er ens byte for byte

Er en funktion rettet i schema.sql, er det den ene kommando, der skal køres. Den skriver:
  db-migrations.sql                         hele blokken bogtekst-sletning: schema.sql's afsnit »bogtekst« og »bogtekst-godkendelse« og hver
                                            funktion uden for dem, der er ny eller ændret siden prods SQL
  db-verify.sql                             kontrolsummerne i enheden bogtekst-sletning, og de samme funktioners summer i ældre enheder
  tools/bogtekst-sletning-ddl/foer.sql      kontrolsummerne på de kroppe, blokken erstatter i prod
  docs/runbooks/…-fortryd.sql               prods gamle kroppe
  tools/bogtekst-sletning-ddl/koer-blok.zsh SHA-256 på filerne, der køres i prod

Prods SQL er det commit, der står som PROD_SQL i tests/sql/test-bogtekst-upgrade.sh, og kun dér. Skiftes det, så kør scriptet igen.
Listen over ændrede funktioner udledes af de to udgaver af schema.sql; ændres andet end funktioner uden for de to afsnit, ser
scriptet det ikke, men katalogsammenligningen i opgraderingstesten gør. Kræver kun python3 og git; forbinder aldrig til en database.
"""
import hashlib
import re
import subprocess
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
MAPPE = "tools/bogtekst-sletning-ddl"
TEST = "tests/sql/test-bogtekst-upgrade.sh"
FORTRYD = "docs/runbooks/2026-12-26-bogtekst-sletning-ddl-fortryd.sql"
AFSNIT = (("-- BEGIN bogtekst (#883", "-- END bogtekst"), ("-- BEGIN bogtekst-godkendelse (#883", "-- END bogtekst-godkendelse"))
LUK = "FROM PUBLIC,anon,authenticated,service_role;"

HOVED = """-- BEGIN bogtekst-sletning
-- Sletning af bogens tekst om en person (#883, designet 2026-12-25). Bogens ord kan dækkes med █, aldrig omskrives, og kun i kilder, der står
-- i private.bogtekst_sletbar. Tabellen er tom, når blokken er kørt: intet dækkes, før en kilde mærkes ved en særskilt ceremoni.
-- SKRIV IKKE HER: blokken dannes af schema.sql med python3 tools/bogtekst-sletning-ddl/synk.py. Kroppene er de endelige.
-- Ingen data ændres. Kan køres igen. Køres alene i én transaktion i prod. Ved en hel kørsel af filen overskriver den de ældre kroppe ovenfor.
-- Låse, første gang: skrivning (ikke læsning) spærres til COMMIT i source, haendelse, lineage, lineage_scheme, lineage_scheme_entry og seks
-- private tabeller. Køres blokken igen, låses de også for læsning, fordi triggerne først fjernes.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
"""
HALE = """
-- Importens to triggere på de nye tabeller, som løkken i creation-import-l0 giver dem på en frisk base.
DO $bogtekst_importtriggere$
DECLARE r regclass;
BEGIN
  FOREACH r IN ARRAY ARRAY['private.bogtekst_sletbar','private.bogtekst_tilladelse']::regclass[] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid=r AND tgname='trg_creation_import') THEN
      EXECUTE format('CREATE TRIGGER trg_creation_import AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW '
                     'WHEN (coalesce(current_setting(''app.creation_import_batch'', true), '''') <> '''') '
                     'EXECUTE FUNCTION private.creation_import_capture()',r);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid=r AND tgname='trg_creation_import_truncate') THEN
      EXECUTE format('CREATE TRIGGER trg_creation_import_truncate BEFORE TRUNCATE ON %s FOR EACH STATEMENT '
                     'WHEN (coalesce(current_setting(''app.creation_import_batch'', true), '''') <> '''') '
                     'EXECUTE FUNCTION private.creation_import_truncate_afvis()',r);
    END IF;
  END LOOP;
END $bogtekst_importtriggere$;

SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';
-- END bogtekst-sletning
"""


def fejl(besked):
    sys.exit(f"SYNK_FEJL: {besked}")


def sha(tekst):
    return hashlib.sha256(tekst.encode()).hexdigest()


class Funktion:
    """Én CREATE [OR REPLACE] FUNCTION i en SQL-fil."""

    def __init__(self, sql, start):
        navn = re.compile(r"CREATE (?:OR REPLACE )?FUNCTION\s+([a-z0-9_.]+)\s*\(", re.I).match(sql, start)
        self.navn = navn[1] if "." in navn[1] else "public." + navn[1]
        dybde, i = 1, navn.end()
        while dybde:
            dybde += {"(": 1, ")": -1}.get(sql[i], 0)
            i += 1
        self.args = sql[navn.end():i - 1]
        krop = re.compile(r"\bAS\s+(\$[A-Za-z0-9_]*\$)").search(sql, i)
        if not krop:
            fejl(f"{self.navn} har ingen krop i dollartegn")
        slut = sql.index(krop[1], krop.end())
        self.krop = sql[krop.end():slut]
        ende = sql.index(";", slut + len(krop[1])) + 1
        self.hoved = sql[i:krop.start()] + sql[slut + len(krop[1]):ende]
        self.tekst = sql[start:ende]
        self.start, self.slut = start, ende

    @property
    def erstat(self):
        """Teksten, som den skal stå, når funktionen allerede findes. Nogle ældre i schema.sql mangler OR REPLACE."""
        return re.sub(r"^CREATE FUNCTION", "CREATE OR REPLACE FUNCTION", self.tekst)

    @property
    def typer(self):
        """Argumenttyperne, som de skrives i en signatur. Kun navngivne IN-argumenter; resten bruger de berørte funktioner ikke."""
        ud = []
        for a in filter(None, (x.strip() for x in re.split(r",(?![^(]*\))", self.args))):
            a = re.split(r"\s+DEFAULT\s+|\s*=\s*", a, maxsplit=1, flags=re.I)[0]
            navn, _, slags = a.partition(" ")
            if not slags or navn.upper() in ("IN", "OUT", "INOUT", "VARIADIC"):
                fejl(f"{self.navn}: argumentet »{a}« kan ikke læses")
            ud.append(slags.strip().lower())
        return ",".join(ud)

    @property
    def signatur(self):
        return f"{self.navn}({self.typer})"

    @property
    def md5(self):
        return hashlib.md5(self.krop.encode()).hexdigest()

    @property
    def indstillinger(self):
        m = re.search(r"SET\s+search_path\s*(?:=|TO)\s*([a-z_]+(?:\s*,\s*[a-z_]+)*)", self.hoved)
        # Alle andre SET skal have formen navn=værdi; de sammenlignes i den rækkefølge, de står.
        andre = re.findall(r"\bSET\s+(?!search_path\b)(\w+)\s*=\s*('[^']*'|[\w.]+)", self.hoved, re.I)
        if not m or len(re.findall(r"\bSET\s", self.hoved)) != 1 + len(andre):
            fejl(f"{self.signatur}: forventede netop ét SET search_path og ellers kun SET navn=værdi")
        return "search_path=" + ", ".join(re.split(r"\s*,\s*", m[1])) + "".join(f", {n}={v}" for n, v in andre)

    @property
    def definer(self):
        return "SECURITY DEFINER" in self.hoved


def funktioner(sql):
    """Den sidste definition af hver funktion, nøglet på navn og argumenter."""
    ud = {}
    for m in re.finditer(r"^CREATE (?:OR REPLACE )?FUNCTION\s", sql, re.M | re.I):
        f = Funktion(sql, m.start())
        ud[f.navn, re.sub(r"\s+", " ", f.args.strip())] = f
    return ud


def afsnit(sql, fra, til):
    """Linjerne mellem de to mærker, uden mærkerne."""
    linjer = sql.splitlines(keepends=True)
    a = [i for i, l in enumerate(linjer) if l.startswith(fra)]
    b = [i for i, l in enumerate(linjer) if l.rstrip("\n") == til]
    if len(a) != 1 or len(b) != 1 or a[0] > b[0]:
        fejl(f"»{fra}« og »{til}« skal stå præcis én gang i schema.sql")
    return "".join(linjer[a[0] + 1:b[0]])


def imellem(tekst, fra, til, nyt, hvor):
    """Erstat linjerne mellem to mærkelinjer; mærkerne bliver."""
    if tekst.count(fra + "\n") != 1 or tekst.count(til) != 1:
        fejl(f"»{fra}« og »{til}« skal stå præcis én gang i {hvor}")
    a = tekst.index(fra + "\n") + len(fra) + 1
    b = tekst.rindex("\n", 0, tekst.index(til)) + 1
    return tekst[:a] + nyt + tekst[b:]


def udtraek(tekst, fra, til, hvor):
    """Mærkelinjerne og alt imellem, som koer-blok.zsh trækker dem ud."""
    m = re.search(rf"^{re.escape(fra)}\n.*?^{re.escape(til)}\n", tekst, re.M | re.S)
    if not m:
        fejl(f"»{fra}« findes ikke i {hvor}")
    return m[0]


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

    nu, foer = funktioner(skema), funktioner(gammelt)
    dele = [afsnit(skema, *a) for a in AFSNIT]
    i_afsnit = lambda f: any(f.tekst in d for d in dele)
    beroert = [f for k, f in nu.items() if k not in foer or foer[k].tekst != f.tekst]
    uden_for = sorted((f for f in beroert if not i_afsnit(f)), key=lambda f: f.start)
    ny_signatur = [f for f in uden_for if f.signatur not in {g.signatur for g in foer.values() if g.navn == f.navn}]
    vaek = sorted((g for k, g in foer.items() if k not in nu and g.signatur not in {f.signatur for f in nu.values() if f.navn == g.navn}), key=lambda g: g.start)
    erstattet = [g for f in uden_for for g in foer.values() if g.navn == f.navn and g.signatur == f.signatur] + vaek
    # REVOKE og GRANT lige efter en funktion hører til den; de har betydning, når signaturen er ny.
    def rettigheder(sql, f):
        m = re.compile(r"\s*((?:(?:REVOKE|GRANT) [^;]*;\s*)+)").match(sql, f.slut)
        r = [s.strip() + ";" for s in m[1].split(";") if f.typer in s and f.navn.split(".")[1] in s] if m else []
        if not r:
            fejl(f"{f.signatur} har ingen REVOKE lige efter sig")
        return r

    # --- blokken ---
    blok = HOVED + dele[0] + "\n" + dele[1]
    blok += "\n-- Funktionerne uden for afsnittet, som personsletningen, importen og de gamle værn bruger.\n"
    blok += "".join(f.erstat + "\n" + "".join(r + "\n" for r in (rettigheder(skema, f) if f in ny_signatur else [])) for f in uden_for)
    if vaek:
        blok += "-- De gamle signaturer. Ældre blokke ovenfor genskaber dem ved en hel kørsel, så de fjernes hver gang.\n"
        blok += "".join(f"DROP FUNCTION IF EXISTS {g.signatur};\n" for g in vaek)
    blok += HALE
    mig = laes("db-migrations.sql")
    start = mig.find("-- BEGIN bogtekst-sletning\n")
    if start < 0:
        start = len(mig)
        blok_foer = ""
    else:
        slut = mig.find("-- END bogtekst-sletning\n")
        if slut < 0 or mig.count("-- BEGIN bogtekst-sletning\n") != 1:
            fejl("blokken bogtekst-sletning skal stå præcis én gang i db-migrations.sql")
        blok_foer = mig[start:slut + len("-- END bogtekst-sletning\n")]
    ny_mig = mig[:start] + blok + mig[start + len(blok_foer):]

    # --- db-verify.sql ---
    har_grant = lambda f: bool(re.search(rf"GRANT EXECUTE ON FUNCTION [^;]*{re.escape(f.navn)}\({re.escape(f.typer)}\)[^;]* TO authenticated;", skema))
    boolsk = lambda b: "true" if b else "false"
    liste = lambda fs: ",\n".join(f"    ('{f.signatur}','{f.md5}','{f.indstillinger}',{boolsk(f.definer)},{boolsk(har_grant(f))})" for f in fs) + "\n"
    alle = sorted((f for f in nu.values() if i_afsnit(f) or f in uden_for), key=lambda f: f.signatur)
    ver = laes("db-verify.sql")
    ny_ver = imellem(ver, "    -- SYNK summer", "    -- SYNK SLUT summer", liste(alle), "db-verify.sql")
    for f in alle:
        # Også i de andre enheder, som binder funktionens krop og indstillinger.
        ny_ver = re.sub(rf"('{re.escape(f.signatur)}',\s*')[0-9a-f]{{32}}'(,\s*')?(?(2)search_path=[^']*')",
                        lambda m: f"{m[1]}{f.md5}'" + (f"{m[2]}{f.indstillinger}'" if m[2] else ""), ny_ver)

    # --- foer.sql og tilbagerulningen ---
    har_grant_foer = lambda g: bool(re.search(rf"GRANT EXECUTE ON FUNCTION [^;]*{re.escape(g.navn)}\({re.escape(g.typer)}\)[^;]* TO authenticated;", gammelt))
    gamle = ",\n".join(f"    ('{g.signatur}','{g.md5}','{g.indstillinger}',{boolsk(g.definer)},{boolsk(har_grant_foer(g))})" for g in sorted(erstattet, key=lambda g: g.signatur)) + "\n"
    ny_foer = imellem(laes(f"{MAPPE}/foer.sql"), "    -- SYNK summer", "    -- SYNK SLUT summer", gamle, "foer.sql")
    kroppe = "".join(g.erstat + "\n" + "".join(r + "\n" for r in (rettigheder(gammelt, g) if g in vaek else [])) for g in sorted(erstattet, key=lambda g: g.start))
    nye = sorted((f for f in beroert if i_afsnit(f) or f in ny_signatur), key=lambda f: f.signatur)
    fjern = "".join(f"DROP FUNCTION {f.signatur};\n" for f in nye)
    ny_fort = imellem(laes(FORTRYD), "-- SYNK gamle kroppe", "-- SYNK SLUT gamle kroppe", kroppe, FORTRYD)
    ny_fort = imellem(ny_fort, "-- SYNK nye funktioner", "-- SYNK SLUT nye funktioner", fjern, FORTRYD)

    # --- koer-blok.zsh ---
    summer = {
        "BLOK": udtraek(ny_mig, "-- BEGIN bogtekst-sletning", "-- END bogtekst-sletning", "db-migrations.sql"),
        "ENHED": udtraek(ny_ver, "-- BEGIN-VERIFY bogtekst-sletning", "-- END-VERIFY bogtekst-sletning", "db-verify.sql"),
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
    print(f"SYNK: {len(alle)} funktioner i blokken, {len(uden_for)} uden for afsnittet, {len(erstattet)} gamle kroppe, {len(nye)} nye fjernes ved tilbagerulning")
    if tjek and uens:
        fejl("ikke ens med schema.sql: " + ", ".join(uens) + ". Kør python3 tools/bogtekst-sletning-ddl/synk.py")
    print("SYNK OK: alt er ens med schema.sql" if tjek or not uens else "SYNK: skrev " + ", ".join(uens))


if __name__ == "__main__":
    main()

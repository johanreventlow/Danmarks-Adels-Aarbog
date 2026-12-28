#!/usr/bin/env python3
"""Hold før-kontrollen, tilbagerulningen og kørescriptet for blokken tillaeg-kerne ens med blokken og med prods SQL (#883).

    python3 tools/tillaeg-kerne-ddl/synk.py           skriv alt nedenfor om
    python3 tools/tillaeg-kerne-ddl/synk.py --tjek    skriv intet; exit 1, hvis noget ikke er ens byte for byte

Er blokken i db-migrations.sql rettet, eller er udgangspunktet skiftet i tools/tillaeg-kerne-ddl/udgangspunkt.sh, er det den ene kommando, der skal køres. Den
læser blokken og prods schema.sql og db-rls.sql (PROD_SQL) og skriver:
  tools/tillaeg-kerne-ddl/foer-tillaeg-kerne.sql   de tidligere blokke, summer og egenskaber på de kroppe, blokken erstatter, de nye navne og de gamle regler
  docs/runbooks/2026-12-28-…-fortryd.sql           summerne, prods gamle kroppe og regler og listen over nye funktioner
  tools/tillaeg-kerne-ddl/koer-blok.zsh            SHA-256 på filerne, der køres i prod (SHA_KERNE_*)
Blokken selv og verify-enheden skrives i hånden og røres ikke. At summerne er dem, databasen har, viser tests/sql/test-tillaeg-kerne-upgrade.sh på en base af
PROD_SQL. Kræver kun python3 og git; forbinder aldrig til en database.
"""
import importlib.util
import re
import subprocess
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
MAPPE = "tools/tillaeg-kerne-ddl"
NAVN = "tillaeg-kerne"
FOER, KOER = f"{MAPPE}/foer-tillaeg-kerne.sql", f"{MAPPE}/koer-blok.zsh"
FORTRYD = "docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql"
#: Fjernes først og i denne rækkefølge (planens opgave 9 og 10); de gamle kroppe kalder dem ikke.
FOERST = ("private.tillaeg_kort_fortrudt(uuid,integer)", "private.bogtekst_personaer(bigint)", "private.tillaeg_andres_personaer(bigint,uuid[])", "private.tillaeg_kortkobling(uuid[])")
#: Har blokkens egen tabel som type og fjernes derfor for sig, lige før tabellen.
MED_TABELLEN = "private.tillaeg_bevis(uuid,text)"
#: Som HJAELP i koer-blok.zsh, i samme rækkefølge.
HJAELP = ("efter-tillaeg-kerne.sql", "gaest-tillaeg-kerne.sql", "kopi-visning.sql", "kopi-fortryd.sql", "katalog.sql")

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("bogtekst_synk", ROD / "tools/bogtekst-sletning-ddl/synk.py")
faelles = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(faelles)
fejl, sha, imellem, udtraek = faelles.fejl, faelles.sha, faelles.imellem, faelles.udtraek


def laes(sti):
    return (ROD / sti).read_text(encoding="utf-8")


def tildeling(navn):
    fundne = re.findall(rf"^{navn}=(?:'([^']*)'|(\S+))$", laes(f"{MAPPE}/udgangspunkt.sh"), re.M)
    if len(fundne) != 1:
        fejl(f"{navn} skal stå præcis én gang i {MAPPE}/udgangspunkt.sh")
    return fundne[0][0] or fundne[0][1]


def netop_en(moenster, tekst, hvad):
    fundne = re.findall(moenster, tekst, re.M)
    if len(fundne) != 1:
        fejl(f"{hvad} skal stå præcis én gang i prods schema.sql; fandt {len(fundne)}")
    return fundne[0]


def sprog(f):
    m = re.search(r"\bLANGUAGE\s+(\w+)", f.hoved, re.I)
    return m[1].lower() if m else fejl(f"{f.navn} har intet sprog")


def volatilitet(f):
    return {"IMMUTABLE": "i", "STABLE": "s"}.get((re.findall(r"\b(IMMUTABLE|STABLE|VOLATILE)\b", f.hoved) or ["VOLATILE"])[0], "v")


def indstillinger(f):
    """Som PostgreSQL viser dem i proconfig: DateStyle, der er skrevet i anførselstegn, vises uden."""
    return f.indstillinger.replace("'", "")


def kalder(f, sql):
    """De roller ud over ejeren, der må kalde funktionen: den sidste GRANT på den, skemaet giver."""
    givet = re.findall(rf"^\s*GRANT EXECUTE ON FUNCTION [^;]*\b{re.escape(f.navn)}\([^;]*\)\s*TO ([a-z_, ]+);", sql, re.M)
    return ",".join(sorted(x.strip() for x in givet[-1].split(","))) if givet else ""


def regler(sql):
    """De to tabelregler, som prods schema.sql giver dem, og som PostgreSQL viser dem i pg_get_constraintdef: {navn: (tabel, gammel, ny)}."""
    arter = re.findall(r"'([a-z_]+)'", netop_en(r"^  art text NOT NULL CHECK \(art IN \(([^)]*)\)\),$", sql, "dispositionens arter"))
    ops = set(netop_en(r"CONSTRAINT reimport_event_operation_check CHECK\(operation = ANY\('\{([^}]*)\}'::text\[\]\)\)", sql, "listen over operationer").split(","))
    for x in re.findall(r"^SELECT private\.ensure_reimport_operations\(ARRAY\[([^\]]*)\]\);$", sql, re.M):
        ops |= set(re.findall(r"'([a-z_]+)'", x))
    art = lambda a: "CHECK ((art = ANY (ARRAY[" + ", ".join(f"'{x}'::text" for x in a) + "])))"  # noqa: E731
    op = lambda o: "CHECK ((operation = ANY ('{" + ",".join(sorted(o)) + "}'::text[])))"  # noqa: E731
    if "forslag" in arter or "tillaeg" in ops:
        fejl("prods SQL har allerede arten forslag eller operationen tillaeg")
    return {"creation_import_disposition_art_check": ("private.creation_import_disposition", art(arter), art([*arter, "forslag"])),
            "reimport_event_operation_check": ("private.reimport_event", op(ops), op(ops | {"tillaeg"}))}


def main():
    tjek = sys.argv[1:] == ["--tjek"]
    if sys.argv[1:] and not tjek:
        sys.exit("Brug: synk.py [--tjek]")
    prod = tildeling("PROD_SQL")
    if not re.fullmatch(r"[0-9a-f]{40}", prod):
        fejl("PROD_SQL skal være hele commit-id'et")
    filer = {}
    for fil in ("schema.sql", "db-rls.sql"):
        git = subprocess.run(["git", "-C", str(ROD), "show", f"{prod}:{fil}"], capture_output=True)
        if git.returncode:
            fejl(f"{fil} findes ikke ved {prod}")
        filer[fil] = git.stdout.decode()
    gammelt = filer["schema.sql"]
    blok = udtraek(laes("db-migrations.sql"), f"-- BEGIN {NAVN}", f"-- END {NAVN}", "db-migrations.sql")
    enhed = udtraek(laes("db-verify.sql"), f"-- BEGIN-VERIFY {NAVN}", f"-- END-VERIFY {NAVN}", "db-verify.sql")

    i_blok, foer, skema = faelles.funktioner(blok), faelles.funktioner(gammelt), faelles.funktioner(laes("schema.sql"))
    nye = [f for k, f in i_blok.items() if k not in foer]
    erstattet = [foer[k] for k in i_blok if k in foer]
    if ens := [f.signatur for k, f in i_blok.items() if k in foer and foer[k].tekst == f.tekst]:
        fejl(f"blokken erstatter funktioner, der er ens med prods: {', '.join(ens)}; tag dem ud af blokken")
    if glemt := [f.navn for k, f in skema.items() if k not in i_blok and (k not in foer or foer[k].erstat != f.erstat)]:
        fejl(f"funktioner i schema.sql er hverken prods eller i blokken: {', '.join(glemt)}")
    navne = [f.navn for f in skema.values()]
    if flere := sorted({f.navn for f in i_blok.values() if navne.count(f.navn) != 1}):
        fejl(f"funktioner findes i mere end én form: {', '.join(flere)}")
    nye_sig = {f.signatur for f in nye}
    if mangler := [s for s in (*FOERST, MED_TABELLEN) if s not in nye_sig]:
        fejl(f"tilbagerulningen nævner funktioner, blokken ikke tilføjer: {', '.join(mangler)}")

    forgaengere = [linje.split("|") for linje in tildeling("FORGAENGERE").splitlines()]
    liste = lambda rk: ",\n".join(f"    ({', '.join(x)})" for x in rk) + "\n"  # noqa: E731
    q = lambda s: "'" + s.replace("'", "''") + "'"  # noqa: E731
    efter_sig = lambda fs: sorted(fs, key=lambda f: f.signatur)  # noqa: E731
    faste = regler(gammelt)
    begge = gammelt + filer["db-rls.sql"]

    ny_foer = laes(FOER)
    for maerke, nyt in (
            ("forgængere", liste((str(n), q(b), q(s)) for n, (b, s) in enumerate(forgaengere, 1))),
            ("nye navne", ",\n".join(f"    '{n}'" for n in sorted(f.navn for f in nye)) + "\n"),
            ("summer", liste((q(f.signatur), q(f.md5), q(sprog(f)), q(volatilitet(f)), "true" if f.definer else "false", q(indstillinger(f)), q(kalder(f, begge))) for f in efter_sig(erstattet))),
            ("regler", liste((q(t), q(n), f"$def${g}$def$") for n, (t, g, _) in faste.items()))):
        ny_foer = imellem(ny_foer, f"    -- SYNK {maerke}", f"    -- SYNK SLUT {maerke}", nyt, FOER)

    gamle = {f.signatur: f.md5 for f in erstattet}
    rest = sorted(nye_sig - {*FOERST, MED_TABELLEN})
    tilbage = "".join(f"""DO $tk_regel$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = '{t}'::regclass AND conname = '{n}' AND pg_get_constraintdef(oid) = $def${g}$def$) THEN
    ALTER TABLE {t} DROP CONSTRAINT {n},
      ADD CONSTRAINT {n} {g};
  END IF;
END
$tk_regel$;
""" for n, (t, g, _) in faste.items())
    ny_fort = laes(FORTRYD)
    for ind, maerke, nyt in (
            ("    ", "summer", liste((q(f.signatur), q(f.md5), q(gamle[f.signatur]) if f.signatur in gamle else "NULL") for f in efter_sig(i_blok.values()))),
            ("    ", "regler", liste((q(t), q(n), f"$def${ny}$def$", f"$def${g}$def$") for n, (t, g, ny) in faste.items())),
            ("", "gamle kroppe", "".join(g.erstat + "\n" for g in sorted(erstattet, key=lambda g: g.start))),
            ("", "gamle regler", tilbage),
            ("", "nye funktioner", "".join(f"DROP FUNCTION IF EXISTS {s};\n" for s in (*FOERST, *rest)))):
        ny_fort = imellem(ny_fort, f"{ind}-- SYNK {maerke}", f"{ind}-- SYNK SLUT {maerke}", nyt, FORTRYD)

    ny_koer = laes(KOER)
    for navn, tekst in {"BLOK": blok, "ENHED": enhed, "FOER": ny_foer, "FORTRYD": ny_fort,
                         "HJAELP": "".join(laes(f"{MAPPE}/{f}") for f in HJAELP)}.items():
        ny_koer, antal = re.subn(rf"^SHA_KERNE_{navn}=.*$", f"SHA_KERNE_{navn}={sha(tekst)}", ny_koer, flags=re.M)
        if antal != 1:
            fejl(f"SHA_KERNE_{navn} skal stå præcis én gang i koer-blok.zsh")

    uens = []
    for sti, nyt in ((FOER, ny_foer), (FORTRYD, ny_fort), (KOER, ny_koer)):
        if laes(sti) != nyt:
            uens.append(sti)
            if not tjek:
                (ROD / sti).write_text(nyt, encoding="utf-8")
    print(f"SYNK: {len(nye)} nye og {len(erstattet)} erstattede funktioner, udgangspunkt {prod[:9]}")
    if tjek and uens:
        fejl("ikke ens med blokken og prods SQL: " + ", ".join(uens) + f". Kør python3 {MAPPE}/synk.py")
    print("SYNK OK: alt er ens med blokken og prods SQL" if tjek or not uens else "SYNK: skrev " + ", ".join(uens))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Det i tools/tillaeg-l3-ddl/, der kommer fra prods SQL og fra blokken (7b L3, opgave 9).

    python3 tools/tillaeg-l3-ddl/byg.py           skriv det om
    python3 tools/tillaeg-l3-ddl/byg.py --tjek    skriv intet; exit 1, hvis noget ikke er ens

Skriver kun imellem mærkerne »BYG …« og i SHA-linjerne:
  foer.sql og fortryd.sql   hver funktions sum i prod og i blokken
  fortryd.sql               prods kroppe af de funktioner, blokken erstatter, de nye, der fjernes, og prods CHECK
  koer-blok.zsh             SHA-256 på de filer, der køres i prod

Prods SQL er det commit, der står som PROD_SQL i tests/sql/test-tillaeg-l3-upgrade.sh, og kun dér. Kommer en anden blok i prod først, så ret den ene linje,
og kør scriptet igen. Bruger kun python3 og git; forbinder aldrig til en database.
"""
import importlib.util
import re
import subprocess
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
MAPPE, TEST, BLOK = "tools/tillaeg-l3-ddl", "tests/sql/test-tillaeg-l3-upgrade.sh", "tillaeg-l3"
#: Så mange funktioner erstatter blokken, og så mange er nye. De samme tal står i foer.sql og fortryd.sql.
ERSTATTER, NYE = 12, 10
sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("s", ROD / "tools/bogtekst-sletning-ddl/synk.py")
s = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(s)


def en(moenster, tekst, hvad):
    """Den ene forekomst af mønstret."""
    m = re.findall(moenster, tekst, re.M | re.S)
    if len(m) != 1:
        s.fejl(f"{hvad} skal findes præcis én gang, fandt {len(m)}")
    return m[0]


def main():
    tjek = sys.argv[1:] == ["--tjek"]
    if sys.argv[1:] and not tjek:
        sys.exit("Brug: byg.py [--tjek]")
    laes = lambda sti: (ROD / sti).read_text(encoding="utf-8")
    prod = en(r"^PROD_SQL=([0-9a-f]{40})\b", laes(TEST), f"PROD_SQL i {TEST}")
    gammel_fil = {}
    for fil in ("schema.sql", "db-migrations.sql"):
        git = subprocess.run(["git", "-C", str(ROD), "show", f"{prod}:{fil}"], capture_output=True)
        if git.returncode:
            s.fejl(f"{fil} findes ikke ved {prod}; hent commit'et først")
        gammel_fil[fil] = git.stdout.decode()
    gammelt = gammel_fil["schema.sql"]
    blok = s.udtraek(laes("db-migrations.sql"), f"-- BEGIN {BLOK}", f"-- END {BLOK}", "db-migrations.sql")
    enhed = s.udtraek(laes("db-verify.sql"), f"-- BEGIN-VERIFY {BLOK}", f"-- END-VERIFY {BLOK}", "db-verify.sql")

    # Ændringer når prod gennem blokkene i db-migrations.sql, så den udgave sættes tilbage. Har schema.sql andre linjeskift, er begge summer i orden.
    nye, gamle, skema = s.funktioner(blok), s.funktioner(gammel_fil["db-migrations.sql"]), s.funktioner(gammelt)
    gamle = {**skema, **gamle}
    taet = lambda f: re.sub(r"\s+", "", f.krop)
    flygtig = lambda f: "i" if "IMMUTABLE" in f.hoved else "s" if "STABLE" in f.hoved else "v"
    form = lambda f: (flygtig(f), f.definer, f.indstillinger.replace("DateStyle='ISO, YMD'", "DateStyle=ISO, YMD"))
    raekker, kroppe, kroppe_af = [], "", []
    for k, f in sorted(nye.items(), key=lambda x: x[1].signatur):
        g = gamle.get(k)
        if g:
            if form(g) != form(f):
                s.fejl(f"{f.signatur} skifter andet end sin krop; det kan tilbagerulningen ikke")
            if k not in skema or taet(skema[k]) != taet(g):
                s.fejl(f"{f.signatur} er ikke den samme i prods schema.sql og db-migrations.sql")
            kroppe += re.sub(r"^(CREATE OR REPLACE FUNCTION\s+)[a-z0-9_.]+", lambda m: m[1] + g.navn, g.erstat) + "\n"
            kroppe_af.append(k)
        gammel = "'" + ",".join(dict.fromkeys((g.md5, skema[k].md5))) + "'" if g else "NULL"
        raekker.append(f"    ('{f.signatur}', {gammel}, '{f.md5}', '{flygtig(f)}', {str(f.definer).lower()}, '{form(f)[2]}')")
    if (len(kroppe_af), len(nye) - len(kroppe_af)) != (ERSTATTER, NYE):
        s.fejl(f"blokken erstatter {len(kroppe_af)} og tilføjer {len(nye) - len(kroppe_af)}, ventet {ERSTATTER} og {NYE}; ret tallene her, i foer.sql og i fortryd.sql")
    summer = ",\n".join(raekker) + "\n"
    fjern = "".join(f"DROP FUNCTION IF EXISTS {f.signatur};\n" for k, f in sorted(nye.items(), key=lambda x: x[1].signatur) if k not in gamle)

    regel = "interpretation_promotion_rule_mode_check"
    check = en(rf"^  CONSTRAINT {regel} (CHECK \(.*?)\n\);\n", gammelt, "prods CHECK")
    check = f"ALTER TABLE private.interpretation_promotion_rule DROP CONSTRAINT {regel},\n  ADD CONSTRAINT {regel} {check};\n"

    foer = s.imellem(laes(f"{MAPPE}/foer.sql"), "    -- BYG summer", "    -- BYG SLUT summer", summer, "foer.sql")
    fortryd = laes(f"{MAPPE}/fortryd.sql")
    for navn, nyt, ind in (("summer", summer, "    "), ("prods kroppe", kroppe, ""), ("nye funktioner", fjern, ""), ("prods regel", check, "")):
        fortryd = s.imellem(fortryd, f"{ind}-- BYG {navn}", f"{ind}-- BYG SLUT {navn}", nyt, "fortryd.sql")
    koer = laes(f"{MAPPE}/koer-blok.zsh")
    filer = {"BLOK": blok, "ENHED": enhed, "FOER": foer, "FORTRYD": fortryd,
             "MAAL": laes("tools/tillaeg-kerne-ddl/maal-tillaeg-binding.sql"), "KATALOG": laes("tools/tillaeg-kerne-ddl/katalog.sql")}
    for navn, tekst in filer.items():
        en(rf"^SHA_{navn}=", koer, f"SHA_{navn}")
        koer = re.sub(rf"^SHA_{navn}=.*$", f"SHA_{navn}={s.sha(tekst)}", koer, flags=re.M)

    uens = [sti for sti, nyt in (("foer.sql", foer), ("fortryd.sql", fortryd), ("koer-blok.zsh", koer)) if laes(f"{MAPPE}/{sti}") != nyt]
    if tjek and uens:
        s.fejl(f"ikke ens med prods SQL og blokken: {', '.join(uens)}. Kør python3 {MAPPE}/byg.py")
    for sti, nyt in (("foer.sql", foer), ("fortryd.sql", fortryd), ("koer-blok.zsh", koer)):
        if sti in uens:
            (ROD / MAPPE / sti).write_text(nyt, encoding="utf-8")
    print(f"OK byg: {len(nye)} funktioner, {len(kroppe_af)} af dem i prod; " + (f"skrev {', '.join(uens)}" if uens else "alt er ens"))


if __name__ == "__main__":
    main()

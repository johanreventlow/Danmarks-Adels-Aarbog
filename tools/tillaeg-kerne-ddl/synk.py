#!/usr/bin/env python3
"""Hold før-kontrollen, tilbagerulningen og kørescriptet for blokken tillaeg-nye-personer ens med blokken og med prods SQL (#883).

    python3 tools/tillaeg-kerne-ddl/synk.py                        skriv alt nedenfor om
    python3 tools/tillaeg-kerne-ddl/synk.py --tjek                 skriv intet; exit 1, hvis noget ikke er ens byte for byte
    python3 tools/tillaeg-kerne-ddl/synk.py --udgangspunkt <base>  byg en ny lokal base af PROD_SQL, og læs den tilstand af den, før-kontrollen kræver
    python3 tools/tillaeg-kerne-ddl/synk.py --tjek-base <base>     er tilstanden i før-kontrollen den, som denne base af PROD_SQL har? (opgraderingsprøven)

Er blokken i db-migrations.sql rettet, eller er udgangspunktet skiftet i tools/tillaeg-kerne-ddl/udgangspunkt.sh, er det den første kommando, der skal køres. Den
læser blokken og prods schema.sql (PROD_SQL) og skriver:
  tools/tillaeg-kerne-ddl/foer-tillaeg-nye-personer.sql   de tidligere blokke, summer og egenskaber på de kroppe, blokken erstatter, de nye navne, de godkendte
                                                          afvigelser og (kun med --udgangspunkt) tilstanden af de funktioner og tabeller, blokken bruger
  docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql   summerne, prods gamle kroppe og listen over nye funktioner
  tools/tillaeg-kerne-ddl/koer-blok.zsh                   SHA-256 på filerne, der køres i prod (SHA_KERNE_* og SHA_NYE_*)
Blokken selv, verify-enhederne, byggegrundlag-nye-personer.txt og kendte-afvigelser.txt skrives i hånden og røres ikke. Den stopper, når
  - schema.sql uden blokkens sektion har andre funktioner end PROD_SQL: så er en ændring hverken i prod eller i blokken, eller udgangspunktet er forældet
  - blokken ikke er ens med sin sektion i schema.sql, har andet end funktioner, ikke er bygget på prods nuværende udgaver (byggegrundlag-nye-personer.txt), eller dens
    summer ikke står i db-verify.sql
  - en tidligere blok mangler i TIDLIGERE
  - tilstanden er læst af et andet PROD_SQL, eller blokken bruger noget, den ikke dækker. De funktioner, blokken kun kalder, og som er ændret siden, nævnes
Blokken tillaeg-kerne er i prod (docs/database-historik.md §136). Den og dens før-kontrol og tilbagerulning skal være, som de er i PROD_SQL, og skrives ikke om; kun
deres summer i koer-blok.zsh følger med. Kernens før-kontrol er stadig skabelonen for kontrollen af tilstanden.
At summerne er dem, databasen har, viser tests/sql/test-tillaeg-nye-personer-upgrade.sh på en base af PROD_SQL. Kræver python3 og git, og til de to sidste former psql
og en LOKAL PostgreSQL; de to første forbinder aldrig til en database.
"""
import difflib
import importlib.util
import os
import re
import subprocess
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
MAPPE = "tools/tillaeg-kerne-ddl"
NAVN = "tillaeg-kerne"
FOER, KOER = f"{MAPPE}/foer-tillaeg-kerne.sql", f"{MAPPE}/koer-blok.zsh"
FORTRYD = "docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql"
#: Som HJAELP i koer-blok.zsh, i samme rækkefølge.
HJAELP = ("efter-tillaeg-kerne.sql", "gaest-tillaeg-kerne.sql", "kopi-visning.sql", "kopi-fortryd.sql", "katalog.sql", "kendte-afvigelser.txt")
AFVIGELSER = f"{MAPPE}/kendte-afvigelser.txt"
#: Blokken, der mangler i prod, og de udgaver, dens erstatninger bygger på: signatur|md5 af hele definitionen (hel_md5).
NYE = "tillaeg-nye-personer"
NYE_GRUNDLAG = f"{MAPPE}/byggegrundlag-nye-personer.txt"
NYE_FOER, NYE_FORTRYD = f"{MAPPE}/foer-tillaeg-nye-personer.sql", "docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql"
#: Den nye bloks kontroller. Kun efterkontrollen er dens egen; resten deler den med kernen.
NYE_HJAELP = ("efter-tillaeg-nye-personer.sql", *HJAELP[1:])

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


def ved(commit, fil):
    """Filen, som den står ved et commit; None, hvis den ikke kan hentes frem."""
    git = subprocess.run(["git", "-C", str(ROD), "show", f"{commit}:{fil}"], capture_output=True)
    return None if git.returncode else git.stdout.decode()


def hel_md5(f):
    """Summen af hele definitionen: også hovedet (indstillinger, volatilitet) kan være ændret af en anden blok."""
    return faelles.hashlib.md5(f.erstat.encode()).hexdigest()


def tjek_tidligere(prod_migrationer):
    """Hver blok i prod fra og med TIDLIGERE_FRA skal have sin tilbagerulning på listen, den nyeste øverst."""
    blokke = re.findall(r"^-- BEGIN ([a-z0-9-]+)$", prod_migrationer, re.M)
    fra, navne = tildeling("TIDLIGERE_FRA"), [x.split("|")[0] for x in tildeling("TIDLIGERE").splitlines()]
    if fra not in blokke:
        fejl(f"TIDLIGERE_FRA={fra} er ikke en blok i prods db-migrations.sql")
    if mangler := [b for b in blokke[blokke.index(fra):] if b not in navne]:
        fejl(f"TIDLIGERE i udgangspunkt.sh mangler en linje for: {', '.join(mangler)}. Skriv den øverst, så dens tilbagerulning stadig prøves")
    if navne[0] != blokke[-1]:
        fejl(f"den nyeste blok i prod er {blokke[-1]}, men {navne[0]} står øverst i TIDLIGERE")


# --- blokken ---------------------------------------------------------------------------------------------------------------------
def uden_nye(skema):
    """schema.sql, som den er uden blokken."""
    return skema.replace(udtraek(skema, f"-- BEGIN {NYE}", f"-- END {NYE}", "schema.sql"), "")


def tjek_nye(prods):
    """Stopper, hvis blokken ikke er, som den skal være; ellers (blokkens tekst, dens funktioner). prods er prods funktioner."""
    skema = laes("schema.sql")
    sektion = faelles.funktioner(udtraek(skema, f"-- BEGIN {NYE}", f"-- END {NYE}", "schema.sql"))
    blok = udtraek(laes("db-migrations.sql"), f"-- BEGIN {NYE}", f"-- END {NYE}", "db-migrations.sql")
    i_blok, alle = faelles.funktioner(blok), faelles.funktioner(skema)
    if skaeve := sorted({f.signatur for a, b in ((sektion, i_blok), (i_blok, sektion), (sektion, alle)) for k, f in a.items() if k not in b or b[k].tekst != f.tekst}):
        fejl(f"blokken {NYE} er ikke ens med sin sektion i schema.sql, eller en senere definition gælder: {', '.join(skaeve)}")
    navne = [f.navn for f in alle.values()]
    if flere := sorted({f.navn for f in i_blok.values() if navne.count(f.navn) != 1}):
        fejl(f"{NYE}: funktioner findes i mere end én form: {', '.join(flere)}")
    rest = blok
    for f in i_blok.values():
        rest = rest.replace(f.tekst, "")
    tilladt = r"SET LOCAL (lock_timeout|statement_timeout) (= '[^']+'|TO DEFAULT)|(REVOKE|GRANT) [A-Z]+ ON FUNCTION [^;]+|NOTIFY pgrst, 'reload schema'"
    if andet := [s for x in uden_kommentarer(rest).split(";") if (s := " ".join(x.split())) and not re.fullmatch(tilladt, s)]:
        fejl(f"blokken {NYE} må kun have funktioner og deres rettigheder: {andet[0][:120]}")
    grundlag = dict(x.split("|") for x in laes(NYE_GRUNDLAG).splitlines() if x and not x.startswith("#"))
    erstattet = {f.signatur: prods[k] for k, f in i_blok.items() if k in prods}
    if ens := [s for s, f in erstattet.items() if f.tekst in blok]:
        fejl(f"{NYE} erstatter funktioner, der er ens med dem før: {', '.join(ens)}; tag dem ud af blokken")
    if ud := [f"  {s}|{hel_md5(f)}" for s, f in sorted(erstattet.items()) if grundlag.get(s) != hel_md5(f)]:
        fejl(f"{NYE} er ikke bygget på de nuværende udgaver af disse funktioner. Se efter, at blokkens udgave har alle deres regler med, og skriv så linjen i {NYE_GRUNDLAG}:\n" + "\n".join(ud))
    if for_meget := sorted(grundlag.keys() - erstattet.keys()):
        fejl(f"{NYE_GRUNDLAG} har linjer for funktioner, blokken ikke erstatter: {', '.join(for_meget)}")
    ud, verify = [], laes("db-verify.sql")
    enhed = udtraek(verify, f"-- BEGIN-VERIFY {NYE}", f"-- END-VERIFY {NYE}", "db-verify.sql")
    for f in sorted(i_blok.values(), key=lambda f: f.signatur):
        if f"('{f.signatur}','{f.md5}','{volatilitet(f)}',{str(f.definer).lower()},'{indstillinger(f)}')" not in enhed:
            ud.append(f"  enheden {NYE}: {f.signatur} skal have summen {f.md5}, volatiliteten {volatilitet(f)}, {str(f.definer).lower()} og {indstillinger(f)}")
        # En ældre enhed, der også har funktionens sum, skal kende begge: før blokken og efter.
        for linje in verify.replace(enhed, "").splitlines():
            if f.signatur in erstattet and re.search(rf"(?<!to_regprocedure)\('{re.escape(f.signatur)}'", linje) and (summer := re.findall(r"'([0-9a-f]{32})'", linje)) and not {f.md5, erstattet[f.signatur].md5} <= set(summer):
                ud.append(f"  en ældre enhed har {', '.join(summer)} for {f.signatur}; den er {erstattet[f.signatur].md5} før blokken og {f.md5} efter")
    if ud:
        fejl(f"db-verify.sql passer ikke til blokken {NYE}; ret i hånden:\n" + "\n".join(ud))
    print(f"SYNK: {NYE} har {len(i_blok) - len(erstattet)} nye og {len(erstattet)} erstattede funktioner")
    return blok, i_blok


def raekker_af(foer):
    """Linjerne med tilstanden i en før-kontrol: [(art, navn med argumenter, sum)]."""
    return re.findall(r"^    \('([a-z]+)', '([^']+)', '([0-9a-f]{32})'\),?$", foer[foer.index("    -- SYNK tilstand\n"):foer.index("    -- SYNK SLUT tilstand")], re.M)


def tjek_tilstand(foer, prod, navne, prods):
    """Uden database: samme PROD_SQL, alt det, blokken bruger, og for hver funktion den krop, prods SQL giver den. Resten ser --tjek-base."""
    raekker, ud = raekker_af(foer), []
    if f"    -- læst af en base af PROD_SQL {prod}\n" not in foer:
        ud.append("den er læst af et andet PROD_SQL")
    ud += mangler_i(raekker, navne)
    # Prod har sine funktioner fra db-migrations.sql, og nogle få ældre har andre linjeskift dér end i schema.sql. Den sidste udgave i hver af de to filer er god.
    migrationer, kroppe = laes("db-migrations.sql"), {}
    for f in (*prods.values(), *faelles.funktioner(migrationer.replace(udtraek(migrationer, f"-- BEGIN {NYE}", f"-- END {NYE}", "db-migrations.sql"), "")).values()):
        kroppe.setdefault(f.navn, set()).add(f.md5[:8])
    if gamle := sorted(n for a, n, s in raekker if a != "tabel" and s[:8] not in kroppe.get(n.split("(")[0], ())):
        ud.append(f"kroppen er en anden nu: {', '.join(gamle)}")
    if ud:
        fejl(f"tilstanden i {NYE_FOER} passer ikke til blokken: {'; '.join(ud)}. Læs den igen (lokal PostgreSQL): python3 {MAPPE}/synk.py --udgangspunkt <navn på en ny base>"
             + "".join("\n" + x for x in kaldte_aendret(foer, prod, navne[1])))


def nye_filer(i_blok, prods, kontrol, raekker):
    """(før-kontrollen, tilbagerulningen). kontrol er kernens kontrol af tilstanden; raekker er blokkens tilstand, som tekst."""
    skema, rls = laes("schema.sql"), laes("db-rls.sql")
    foer_sql, efter_sql = uden_nye(skema) + rls, skema + rls
    sorteret = sorted(i_blok.items(), key=lambda x: x[1].signatur)
    gamle = {k: prods[k] for k in i_blok if k in prods}
    hoved = lambda f, sql: (sprog(f), volatilitet(f), f.definer, indstillinger(f), kalder(f, sql))  # noqa: E731
    if skifter := [f.signatur for k, f in sorteret if k in gamle and hoved(f, efter_sql) != hoved(gamle[k], foer_sql)]:
        fejl(f"{NYE} skifter mere end kroppen på {', '.join(skifter)}; driftkontrollen i {NYE_FORTRYD} kender kun én udgave af resten")
    ret = lambda f, sql: ", ".join((q(sprog(f)), q(volatilitet(f)), "true" if f.definer else "false", q(indstillinger(f)), q(kalder(f, sql))))  # noqa: E731
    linjer = lambda rk: ",\n".join(f"    ({x})" for x in rk) + "\n"  # noqa: E731
    forgaengere = [x.split("|") for x in tildeling("FORGAENGERE").splitlines()]
    foer, fort = laes(NYE_FOER), laes(NYE_FORTRYD)
    kontrol = imellem(kontrol, "    -- SYNK tilstand", "    -- SYNK SLUT tilstand", raekker, FOER).replace("TK_FOER_", "TN_FOER_")
    kendte = ",\n".join(f"    ({q(x[1])}, {q(x[2])})" for x in afvigelser() if x[0] == "foer") or "    (NULL::text, NULL::text)"
    kontrol = imellem(kontrol, "    -- SYNK godkendte afvigelser", "    -- SYNK SLUT godkendte afvigelser", kendte + "\n", FOER)
    for ind, maerke, nyt in (
            ("    ", "forgængere", linjer(f"{n}, {q(b)}, {q(s)}" for n, (b, s) in enumerate(forgaengere, 1))),
            ("    ", "nye navne", ",\n".join(f"    '{f.navn}'" for k, f in sorteret if k not in gamle) + "\n"),
            ("    ", "summer", linjer(f"{q(f.signatur)}, {q(gamle[k].md5)}, {ret(gamle[k], foer_sql)}" for k, f in sorteret if k in gamle)),
            ("  ", "kontrol af tilstanden", kontrol)):
        foer = imellem(foer, f"{ind}-- SYNK {maerke}", f"{ind}-- SYNK SLUT {maerke}", nyt, NYE_FOER)
    for ind, maerke, nyt in (
            ("    ", "summer", linjer(f"{q(f.signatur)}, {q(f.md5)}, {q(gamle[k].md5) if k in gamle else 'NULL'}, {ret(f, efter_sql)}" for k, f in sorteret)),
            ("", "gamle kroppe", "".join(g.erstat + "\n" for g in sorted(gamle.values(), key=lambda g: g.start))),
            ("", "nye funktioner", "".join(f"DROP FUNCTION IF EXISTS {f.signatur};\n" for k, f in sorteret if k not in gamle))):
        fort = imellem(fort, f"{ind}-- SYNK {maerke}", f"{ind}-- SYNK SLUT {maerke}", nyt, NYE_FORTRYD)
    return foer, fort


def tilstandskontrol(foer):
    """Kontrollen af tilstanden i kernens før-kontrol, fra søgestien sættes, til fejlen er givet. Den nye blok bruger den samme."""
    slut = "RAISE EXCEPTION 'TK_FOER_TILSTAND: %', v USING ERRCODE = '55000'; END IF;\n"
    if foer.count(slut) != 1 or foer.count("  -- TILSTAND: indstil\n") != 1:
        fejl(f"kontrollen af tilstanden kan ikke findes i {FOER}")
    return foer[foer.index("  -- TILSTAND: indstil\n"):foer.index(slut) + len(slut)]


# --- det, blokken bruger -------------------------------------------------------------------------------------------------------
def uden_kommentarer(sql):
    return re.sub(r"--[^\n]*", "", sql)


def bruger(blok, prod, i_blok, skema):
    """({funktioner, blokken erstatter}, {funktioner, den kalder}, {tabeller og visninger, den bruger}): navne med skema, udledt af teksten.

    Kaldte funktioner følges hele vejen ned gennem prods egne kroppe, og de funktioner, prods triggere kører, er med. Et navn uden skema søges i public og så private,
    som i funktionernes search_path. skema er teksten, prod er læst af. Hellere et navn for meget end et for lidt: det koster kun en linje i før-kontrollen.
    """
    kroppe = {}
    for f in prod.values():
        kroppe.setdefault(f.navn, []).append(f.krop)
    skema = uden_kommentarer(skema)
    hel = lambda n: n if "." in n else "public." + n  # noqa: E731
    fjernet = {hel(n) for n in re.findall(r"^\s*DROP (?:TABLE|VIEW) (?:IF EXISTS )?([a-z_.0-9]+)", skema, re.M | re.I)}
    tabeller = {hel(n) for n in re.findall(r"^\s*CREATE (?:OR REPLACE )?(?:TABLE|VIEW|MATERIALIZED VIEW)\s+(?:IF NOT EXISTS\s+)?([a-z_.0-9]+)", skema, re.M | re.I)}
    tabeller = {t for t in tabeller if t.split(".")[0] in ("public", "private")}

    def find(navn, skemanavn, blandt):
        return next((f"{s}.{navn}" for s in ([skemanavn] if skemanavn else ["public", "private"]) if f"{s}.{navn}" in blandt), None)

    def kald(sql):
        sql = uden_kommentarer(sql)
        ud = {find(m[2], m[1], kroppe) for m in re.finditer(r"(?<![\w.])(?:(public|private)\.)?([a-z_][a-z0-9_]*)\s*\(", sql)}
        for m in re.finditer(r"\b((?:public|private)\.[a-z_]+)%[sI]", sql):   # et navn, der først sættes sammen, når funktionen kører
            ud |= {n for n in kroppe if n.startswith(m[1])}
        return ud - {None}

    def tabelnavne(sql):
        sql = uden_kommentarer(sql)
        ud = {find(m[2], m[1], tabeller) for m in re.finditer(r"(?<![\w.])(public|private)\.([a-z_][a-z0-9_]*)", sql)}
        return (ud | {find(m[1], None, tabeller) for m in re.finditer(r"\b(?:FROM|JOIN|INTO|UPDATE|TABLE|ONLY|USING)\s+([a-z_][a-z0-9_]*)\b(?!\.)", sql)}) - {None}

    erstattet = {f.navn for k, f in i_blok.items() if k in prod}
    koe = list(kald(blok) | {n for n in map(hel, re.findall(r"EXECUTE (?:FUNCTION|PROCEDURE)\s+([a-z_.0-9]+)", skema, re.I)) if n in kroppe})
    kaldt, brugte = set(), tabelnavne(blok)
    while koe:
        navn = koe.pop()
        if navn in kaldt or navn in erstattet:
            continue
        kaldt.add(navn)
        for krop in kroppe[navn]:
            brugte |= tabelnavne(krop)
            koe += kald(krop)
    return erstattet, kaldt, brugte - fjernet


def q(s):
    return "'" + s.replace("'", "''") + "'"


def psql(base, *argumenter):
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", base, *argumenter], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else fejl(f"psql mod {base}: {r.stderr.strip()[-400:]}")


def kun_lokalt():
    vaert = os.environ.get("PGHOST", "")
    if any(os.environ.get(v) for v in ("PGSERVICE", "PGSERVICEFILE", "PGHOSTADDR")) or "," in vaert or not (vaert in ("", "localhost", "127.0.0.1") or vaert.startswith("/")):
        fejl("kun en lokal PostgreSQL er tilladt (PGHOST tom, en socket-mappe eller localhost; ikke PGSERVICE eller PGHOSTADDR)")
    os.environ.pop("PGOPTIONS", None)
    os.environ["PSQLRC"] = "/dev/null"


def byg_base(base, prod):
    if not re.fullmatch(r"[a-z][a-z0-9_]{0,50}", base) or psql("postgres", "-c", f"SELECT 1 FROM pg_database WHERE datname = '{base}'").strip():
        fejl(f"»{base}« er ikke et nyt navn til en base")
    subprocess.run(["createdb", base], check=True)
    for fil in ("tests/sql/evidence-promotion-bootstrap.sql", "schema.sql", "db-migrations.sql", "db-rls.sql"):
        tekst = laes(fil) if "/" in fil else ved(prod, fil)
        r = subprocess.run(["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", base, "-f", "-"], input=tekst, capture_output=True, text=True)
        if r.returncode:
            fejl(f"basen {base} kunne ikke bygges af {fil}: {r.stderr.strip()[-400:]}")


def tilstand_af(base, navne):
    """Tilstanden af de nævnte funktioner og tabeller, regnet ud med præcis den forespørgsel, før-kontrollen selv bruger."""
    foer = laes(FOER)
    spoerg = foer[foer.index("    -- TILSTAND: spørg"):foer.index("    -- TILSTAND: slut")]
    erstattet, kaldt, tabeller = navne
    facit = ",".join(f"({q(a)},{q(n)},'')" for a, ns in (("erstattet", erstattet), ("kaldt", kaldt), ("tabel", tabeller)) for n in sorted(ns))
    indstil = foer[foer.index("  -- TILSTAND: indstil"):foer.index("  -- TILSTAND: indstillet")]
    ud = psql(base, "-c", "BEGIN", "-c", "SET TRANSACTION READ ONLY", "-c", f"DO $x$ BEGIN\n{indstil}\nEND $x$",
              "-c", f"WITH facit(art, noegle, sum) AS (VALUES {facit}),\n{spoerg}\n SELECT art || '|' || noegle || '|' || sum FROM nu ORDER BY art COLLATE \"C\", noegle COLLATE \"C\"", "-c", "ROLLBACK")
    raekker = [x.split("|") for x in ud.splitlines()]
    if any(len(r) != 3 or not re.fullmatch(r"[0-9a-f]{32}", r[2]) for r in raekker):
        fejl("tilstanden kunne ikke læses")
    fundet = {n.split("(")[0] for a, n, _ in raekker if a in ("erstattet", "kaldt")} | {n for a, n, _ in raekker if a == "tabel"}
    if mangler := sorted((erstattet | kaldt | tabeller) - fundet):
        fejl(f"basen {base} har ikke: {', '.join(mangler)}")
    return raekker


def tilstandstekst(prod, raekker):
    return f"    -- læst af en base af PROD_SQL {prod}\n" + ",\n".join(f"    ({q(a)}, {q(n)}, {q(s)})" for a, n, s in raekker) + "\n"


def kaldte_aendret(foer, prod, kaldt):
    """Er tilstanden læst af et ældre PROD_SQL: de funktioner, blokken kun kalder, som prod har ændret, fået eller fjernet siden, med forskellen."""
    gammelt = re.findall(r"^    -- læst af en base af PROD_SQL ([0-9a-f]{40})$", foer, re.M)
    if gammelt == [prod]:
        return []
    if len(gammelt) != 1 or (skema := ved(gammelt[0], "schema.sql")) is None:
        return ["  det gamle PROD_SQL kan ikke hentes frem, så det kan ikke vises, hvad der er ændret i de funktioner, blokken kalder; kør git fetch"]
    # Med argumentnavne: ikke alle kaldte funktioner har kun navngivne IN-argumenter, som f.signatur kræver.
    a, b = ({f"{navn}({args})": f for (navn, args), f in faelles.funktioner(s).items() if navn in kaldt} for s in (skema, ved(prod, "schema.sql")))
    ud = []
    for s in sorted(a.keys() | b.keys()):
        if s not in a or s not in b:
            ud.append(f"  {s}: {'er ny i prod' if s in b else 'er fjernet i prod'}")
        elif hel_md5(a[s]) != hel_md5(b[s]):
            ud += [f"  {s}: er ændret i prod", *("    " + x for x in difflib.unified_diff(a[s].tekst.splitlines(), b[s].tekst.splitlines(), f"før ({gammelt[0][:9]})", "prod nu", lineterm="", n=1))]
    return ["  Blokken kalder disse funktioner, som er ændret siden; se efter, om den stadig virker med dem:", *ud] if ud else ["  Ingen af de funktioner, blokken kun kalder, er ændret i schema.sql siden."]


def mangler_i(raekker, navne):
    """Hvad mangler der, og hvad er der for meget af i tilstandens linjer, når blokken bruger navne = (erstattet, kaldt, tabeller)?"""
    har = {a: {n.split("(")[0] for b, n, _ in raekker if b == a} for a in ("erstattet", "kaldt", "tabel")}
    return [f"{art}: mangler {', '.join(sorted(skal - har[art])) or 'intet'}; for meget {', '.join(sorted(har[art] - skal)) or 'intet'}"
            for art, skal in zip(("erstattet", "kaldt", "tabel"), navne) if skal != har[art]]


def afvigelser():
    """Linjerne i kendte-afvigelser.txt: slags|objekt|i basen|i schema.sql|begrundelse. En uden begrundelse er ikke godkendt."""
    ud = []
    for nr, linje in enumerate(laes(AFVIGELSER).splitlines(), 1):
        if linje and not linje.startswith("#"):
            x = linje.split("|")
            if len(x) != 5 or x[0] not in ("foer", "katalog") or not all(re.fullmatch(r"-|[0-9a-f]{16,32}", s) for s in x[2:4]) or len(x[4].strip().removeprefix("prod:").strip()) < 15:
                fejl(f"{AFVIGELSER} linje {nr}: formen er slags|objekt|sum i basen|sum i schema.sql|begrundelse, og begrundelsen skal være skrevet")
            ud.append(x)
    return ud


def main():
    valg = sys.argv[1:]
    tjek, navn = valg == ["--tjek"], None
    if len(valg) == 2 and valg[0] in ("--udgangspunkt", "--tjek-base") and not valg[1].startswith("-"):
        navn = valg[1]
    elif valg and not tjek:
        sys.exit("Brug: synk.py [--tjek | --udgangspunkt <navn på en ny lokal base> | --tjek-base <base>]")
    prod = tildeling("PROD_SQL")
    if not re.fullmatch(r"[0-9a-f]{40}", prod):
        fejl("PROD_SQL skal være hele commit-id'et")
    fra_prod = lambda fil: ved(prod, fil) or fejl(f"{fil} findes ikke ved {prod}")  # noqa: E731
    migrationer, kernen = fra_prod("db-migrations.sql"), (f"-- BEGIN {NAVN}", f"-- END {NAVN}", "db-migrations.sql")
    prods, uden = faelles.funktioner(fra_prod("schema.sql")), faelles.funktioner(uden_nye(laes("schema.sql")))
    if glemt := sorted({(uden.get(k) or prods[k]).navn for k in uden.keys() | prods.keys() if k not in uden or k not in prods or uden[k].erstat != prods[k].erstat}):
        fejl(f"funktioner i schema.sql er hverken prods eller i blokken: {', '.join(glemt)}")
    tjek_tidligere(migrationer)
    kerne_blok = udtraek(laes("db-migrations.sql"), *kernen)
    if rettet := [s for s, ens in ((f"blokken {NAVN}", kerne_blok == udtraek(migrationer, *kernen)), *((s, laes(s) == fra_prod(s)) for s in (FOER, FORTRYD))) if not ens]:
        fejl(f"{NAVN} er i prod og må ikke rettes: {', '.join(rettet)}")

    blok, i_blok = tjek_nye(prods)
    navne = bruger(blok, prods, i_blok, uden_nye(laes("schema.sql")))
    foer = laes(NYE_FOER)
    if valg[:1] == ["--udgangspunkt"]:
        kun_lokalt()
        for x in kaldte_aendret(foer, prod, navne[1]):   # listen bliver ny om lidt; dette er sidste gang, forskellen kan ses
            print(x)
        byg_base(navn, prod)
        raekker = tilstandstekst(prod, tilstand_af(navn, navne))
        subprocess.run(["dropdb", navn], check=True)
    else:
        a, b = "    -- SYNK tilstand\n", "    -- SYNK SLUT tilstand"
        raekker = foer[foer.index(a) + len(a):foer.index(b)] if foer.count(a) == 1 and b in foer else fejl(f"{NYE_FOER} har ingen tilstand; kør python3 {MAPPE}/synk.py --udgangspunkt <navn på en ny base>")
    if valg[:1] == ["--tjek-base"]:
        kun_lokalt()
        if tilstandstekst(prod, tilstand_af(navn, navne)) != raekker:
            fejl(f"tilstanden i {NYE_FOER} er ikke den, {navn} har; er den en ren base af PROD_SQL, så kør python3 {MAPPE}/synk.py --udgangspunkt <navn på en ny base>")
        return print(f"SYNK OK: tilstanden i før-kontrollen er den, {navn} har")
    ny_foer, ny_fort = nye_filer(i_blok, prods, tilstandskontrol(laes(FOER)), raekker)
    tjek_tilstand(ny_foer, prod, navne, prods)

    ny_koer = laes(KOER)
    samlet = lambda filer: sha("".join(laes(f"{MAPPE}/{f}") for f in filer))  # noqa: E731
    enhed = lambda n: sha(udtraek(laes("db-verify.sql"), f"-- BEGIN-VERIFY {n}", f"-- END-VERIFY {n}", "db-verify.sql"))  # noqa: E731
    for navn, vaerdi in {"SHA_KERNE_BLOK": sha(kerne_blok), "SHA_KERNE_ENHED": enhed(NAVN), "SHA_KERNE_FOER": sha(laes(FOER)), "SHA_KERNE_FORTRYD": sha(laes(FORTRYD)), "SHA_KERNE_HJAELP": samlet(HJAELP),
                         "SHA_NYE_BLOK": sha(blok), "SHA_NYE_ENHED": enhed(NYE), "SHA_NYE_FOER": sha(ny_foer), "SHA_NYE_FORTRYD": sha(ny_fort), "SHA_NYE_HJAELP": samlet(NYE_HJAELP),
                         "ANTAL_NYE": len(i_blok)}.items():
        ny_koer, antal = re.subn(rf"^{navn}=\S*", f"{navn}={vaerdi}", ny_koer, flags=re.M)
        if antal != 1:
            fejl(f"{navn} skal stå præcis én gang i koer-blok.zsh")

    uens = []
    for sti, nyt in ((NYE_FOER, ny_foer), (NYE_FORTRYD, ny_fort), (KOER, ny_koer)):
        if laes(sti) != nyt:
            uens.append(sti)
            if not tjek:
                (ROD / sti).write_text(nyt, encoding="utf-8")
    print(f"SYNK: udgangspunkt {prod[:9]}")
    if tjek and uens:
        fejl("ikke ens med blokken og prods SQL: " + ", ".join(uens) + f". Kør python3 {MAPPE}/synk.py")
    print("SYNK OK: alt er ens med blokken og prods SQL" if tjek or not uens else "SYNK: skrev " + ", ".join(uens))


if __name__ == "__main__":
    main()

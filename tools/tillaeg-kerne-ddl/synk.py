#!/usr/bin/env python3
"""Hold før-kontrollen, tilbagerulningen og kørescriptet for blokkene tillaeg-kerne og tillaeg-nye-personer ens med blokkene og med prods SQL (#883).

    python3 tools/tillaeg-kerne-ddl/synk.py                        skriv alt nedenfor om
    python3 tools/tillaeg-kerne-ddl/synk.py --tjek                 skriv intet; exit 1, hvis noget ikke er ens byte for byte
    python3 tools/tillaeg-kerne-ddl/synk.py --bekraeft <funktion>  »jeg har set, at blokkens udgave af netop den funktion har prods nye regler med«
    python3 tools/tillaeg-kerne-ddl/synk.py --udgangspunkt <base>  byg en ny lokal base af PROD_SQL, og læs den tilstand af den, de to før-kontroller kræver
    python3 tools/tillaeg-kerne-ddl/synk.py --tjek-base <base>     er tilstanden i før-kontrollen den, som denne base af PROD_SQL har? (opgraderingsprøven)
    python3 tools/tillaeg-kerne-ddl/synk.py --tjek-base-nye <base> det samme for tillaeg-nye-personer; basen skal have kernen

Er blokken i db-migrations.sql rettet, eller er udgangspunktet skiftet i tools/tillaeg-kerne-ddl/udgangspunkt.sh, er det den første kommando, der skal køres. Den
læser blokken og prods schema.sql og db-rls.sql (PROD_SQL) og skriver:
  tools/tillaeg-kerne-ddl/foer-tillaeg-kerne.sql   de tidligere blokke, summer og egenskaber på de kroppe, blokken erstatter, de nye navne, reglerne, de godkendte
                                                   afvigelser og (kun med --udgangspunkt) tilstanden af de funktioner og tabeller, blokken bruger
  docs/runbooks/2026-12-28-…-fortryd.sql           summerne, prods gamle kroppe og regler og listen over nye funktioner
  tools/tillaeg-kerne-ddl/koer-blok.zsh            SHA-256 på filerne, der køres i prod (SHA_KERNE_* og SHA_NYE_*)
  tools/tillaeg-kerne-ddl/foer-tillaeg-nye-personer.sql og docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql   det samme for den næste blok
Blokken selv, verify-enhederne og kendte-afvigelser.txt skrives i hånden og røres ikke. Den stopper, når
  - en funktion, blokken erstatter, er en anden i PROD_SQL end den, blokken er bygget på (byggegrundlag.txt): så kan en anden bloks regel være faldet ud i
    fletningen, selv om schema.sql og blokken er enige. Forskellen skrives, også de linjer, prod har fjernet, og blokken stadig har; funktionerne bekræftes én ad gangen
  - en tidligere blok mangler i TIDLIGERE, eller en sum i db-verify.sql ikke er fulgt med
  - tilstanden er læst af et andet PROD_SQL, eller blokken bruger noget, den ikke dækker. De funktioner, blokken kun kalder, og som er ændret siden, nævnes
Blokken tillaeg-nye-personer lægges på EFTER kernen og erstatter nogle af dens funktioner. Kernen sammenlignes derfor med schema.sql uden den sektion, og det samme
skema er den nye bloks »før«: dens tilbagerulning giver kernens kroppe tilbage. tjek_nye skriver intet, men stopper, når den nye blok ikke er ens med sektionen i
schema.sql, har andet end funktioner, ikke er bygget på kernens nuværende udgaver (byggegrundlag-nye-personer.txt), eller dens summer ikke står i db-verify.sql.
At summerne er dem, databasen har, viser tests/sql/test-tillaeg-kerne-upgrade.sh på en base af PROD_SQL. Kræver python3 og git, og til de tre sidste former psql og
en LOKAL PostgreSQL; de tre første forbinder aldrig til en database.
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
#: Fjernes først og i denne rækkefølge (planens opgave 9 og 10); de gamle kroppe kalder dem ikke.
FOERST = ("private.tillaeg_kort_fortrudt(uuid,integer)", "private.bogtekst_personaer(bigint)", "private.tillaeg_andres_personaer(bigint,uuid[])", "private.tillaeg_kortkobling(uuid[])")
#: Har blokkens egen tabel som type og fjernes derfor for sig, lige før tabellen.
MED_TABELLEN = "private.tillaeg_bevis(uuid,text)"
#: Som HJAELP i koer-blok.zsh, i samme rækkefølge.
HJAELP = ("efter-tillaeg-kerne.sql", "gaest-tillaeg-kerne.sql", "kopi-visning.sql", "kopi-fortryd.sql", "katalog.sql", "kendte-afvigelser.txt")
#: Én linje pr. erstattet funktion: signatur|md5 af hele prods definition, da blokkens udgave blev skrevet|det PROD_SQL, den stod i.
GRUNDLAG = f"{MAPPE}/byggegrundlag.txt"
AFVIGELSER = f"{MAPPE}/kendte-afvigelser.txt"
#: Blokken, der lægges på efter kernen, og de udgaver, dens erstatninger bygger på: signatur|md5 af hele definitionen (hel_md5).
NYE = "tillaeg-nye-personer"
NYE_GRUNDLAG = f"{MAPPE}/byggegrundlag-nye-personer.txt"
NYE_FOER, NYE_FORTRYD = f"{MAPPE}/foer-tillaeg-nye-personer.sql", "docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql"
#: Den nye bloks kontroller. Kun efterkontrollen er dens egen; resten deler den med kernen.
NYE_HJAELP = ("efter-tillaeg-nye-personer.sql", *HJAELP[1:])
#: En funktion, som kun findes, når kernen er lagt på.
KERNENS_SPOR = "public.red_tillaeg_laas(uuid,text,jsonb,jsonb,text,jsonb)"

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


def ved(commit, fil):
    """Filen, som den står ved et commit; None, hvis den ikke kan hentes frem."""
    git = subprocess.run(["git", "-C", str(ROD), "show", f"{commit}:{fil}"], capture_output=True)
    return None if git.returncode else git.stdout.decode()


# --- er blokken bygget på prods nuværende kroppe? ------------------------------------------------------------------------------
def hel_md5(f):
    """Summen af hele definitionen: også hovedet (indstillinger, volatilitet) kan være ændret af en anden blok."""
    return faelles.hashlib.md5(f.erstat.encode()).hexdigest()


def laes_grundlag():
    ud = {}
    for linje in laes(GRUNDLAG).splitlines():
        if linje and not linje.startswith("#"):
            felter = linje.split("|")
            if len(felter) != 3 or not re.fullmatch(r"[0-9a-f]{32}", felter[1]) or not re.fullmatch(r"[0-9a-f]{40}", felter[2]) or felter[0] in ud:
                fejl(f"{GRUNDLAG}: linjen »{linje}« kan ikke læses")
            ud[felter[0]] = (felter[1], felter[2])
    return ud


def forskel(f, ny, kendt):
    """Hvad er der sket med prods udgave af funktionen, siden blokkens blev skrevet? Hvilke af prods nye linjer mangler i blokken, og hvilke fjernede har den endnu?"""
    if kendt is None:
        return [f"  {f.signatur}: står ikke i {GRUNDLAG}, så ingen har sagt god for, at blokkens udgave bygger på prods"]
    gammel = next((g for g in faelles.funktioner(ved(kendt[1], "schema.sql") or "").values() if g.navn == f.navn and g.signatur == f.signatur and hel_md5(g) == kendt[0]), None)
    if gammel is None:
        return [f"  {f.signatur}: prods udgave er en anden end den, blokken bygger på, og den gamle kan ikke hentes frem ({kendt[1][:9]}); kør git fetch, eller sammenlign i hånden"]
    diff = [x for x in difflib.unified_diff(gammel.tekst.splitlines(), f.tekst.splitlines(), f"blokken er bygget på ({kendt[1][:9]})", "prod nu", lineterm="", n=1)]
    i_blok = {x.strip() for x in ny.tekst.splitlines()}
    savnes = [x[1:].strip() for x in diff if x.startswith("+") and not x.startswith("+++") and x[1:].strip() and x[1:].strip() not in i_blok]
    i_prod = {x.strip() for x in f.tekst.splitlines()}   # en linje, der kun er flyttet, er ikke fjernet
    fjernet = [x[1:].strip() for x in diff if x.startswith("-") and not x.startswith("---") and x[1:].strip() in i_blok - i_prod - {""}]
    return [f"  {f.signatur}: prods udgave er ændret, siden blokkens blev skrevet", *("    " + x for x in diff),
            f"    {len(savnes)} af prods nye linjer står IKKE i blokkens udgave" + (":" if savnes else "; se efter, at de også står det rigtige sted"), *("      " + x for x in savnes),
            *([f"    {len(fjernet)} af de linjer, prod har FJERNET, står stadig i blokkens udgave:", *("      " + x for x in fjernet)] if fjernet else [])]


def tjek_grundlag(erstattet, i_blok):
    grundlag, ud = laes_grundlag(), []
    for f, ny in sorted(((f, i_blok[k]) for k, f in erstattet.items()), key=lambda x: x[0].signatur):
        if grundlag.get(f.signatur, ("",))[0] != hel_md5(f):
            ud += forskel(f, ny, grundlag.get(f.signatur))
    if ud:
        fejl("blokken erstatter funktioner, som en anden ændring har rørt i prod. Kom den andens regel med i fletningen?\n" + "\n".join(ud) + "\n  Ret blokken og schema.sql, "
             f"hvis noget mangler. Bekræft så hver funktion for sig: python3 {MAPPE}/synk.py --bekraeft '<funktion med argumenter>'")
    signaturer = {f.signatur for f in erstattet.values()}
    return "".join(x for x in laes(GRUNDLAG).splitlines(keepends=True) if x.startswith("#") or x.split("|")[0] in signaturer)


def bekraeft(navn, erstattet, i_blok, prod):
    """Kun én funktion pr. kald, og kun en, der venter på det: en bekræftelse for flere på én gang er ikke en gennemgang."""
    fundne = [(f, i_blok[k]) for k, f in erstattet.items() if navn in (f.signatur, f.navn)]
    if len(fundne) != 1:
        fejl(f"»{navn}« er ikke præcis én af de funktioner, blokken erstatter; skriv den med argumenter, som synk.py viser den")
    f, ny = fundne[0]
    grundlag = laes_grundlag()
    if grundlag.get(f.signatur, ("",))[0] == hel_md5(f):
        fejl(f"{f.signatur} er uændret i prod; der er intet at bekræfte")
    print("\n".join(forskel(f, ny, grundlag.get(f.signatur))))
    hoved = [x for x in laes(GRUNDLAG).splitlines() if x.startswith("#")]
    grundlag[f.signatur] = (hel_md5(f), prod)
    (ROD / GRUNDLAG).write_text("\n".join([*hoved, *("|".join((s, *v)) for s, v in sorted(grundlag.items()))]) + "\n", encoding="utf-8")
    print(f"SYNK: bekræftet, at blokkens udgave af {f.signatur} har prods nuværende regler med. Kør nu python3 {MAPPE}/synk.py")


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


def verify_summer(erstattet, i_blok, senere):
    """Linjerne i db-verify.sql uden for blokkenes egne enheder, der nævner en sum for en erstattet funktion: hver sum skal være prods eller blokkens nuværende.

    senere er {signatur: sum} for den blok, der lægges på efter kernen; erstatter den også funktionen, må dens sum stå der."""
    ud, egen = [], False
    linjer = laes("db-verify.sql").splitlines()
    for nr, linje in enumerate(linjer, 1):
        egen = (egen or linje in (f"-- BEGIN-VERIFY {NAVN}", f"-- BEGIN-VERIFY {NYE}")) and linje not in (f"-- END-VERIFY {NAVN}", f"-- END-VERIFY {NYE}")
        for k, f in erstattet.items():
            if egen or f"('{f.signatur}'" not in linje:
                continue
            tekst = linje if re.search(r"'[0-9a-f]{32}'", linje) else linje + (linjer[nr] if nr < len(linjer) else "")
            summer = re.findall(r"'([0-9a-f]{32})'", tekst)
            forkerte = [s for s in summer if s not in (f.md5, i_blok[k].md5, senere.get(f.signatur))]
            if forkerte or (summer and i_blok[k].md5 not in summer):
                ud.append(f"  linje {nr}: {f.signatur} har {', '.join(summer)}; prods er {f.md5} (før blokken), blokkens {i_blok[k].md5} (efter)")
    return ud


# --- blokken, der lægges på efter kernen ------------------------------------------------------------------------------------------
def uden_nye(skema):
    """schema.sql, som den er, når kun kernen er lagt på."""
    return skema.replace(udtraek(skema, f"-- BEGIN {NYE}", f"-- END {NYE}", "schema.sql"), "")


def tjek_nye(kernens):
    """Stopper, hvis blokken ikke er, som den skal være; ellers (blokkens tekst, dens funktioner). kernens er schema.sql's funktioner uden sektionen."""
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
    erstattet = {f.signatur: kernens[k] for k, f in i_blok.items() if k in kernens}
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


def tjek_tilstand_nye(foer, prod, navne, kernens):
    """Som tjek_tilstand, uden database: samme PROD_SQL, alt det, blokken bruger, og for hver funktion den krop, kernen giver den. Resten ser --tjek-base-nye."""
    raekker, ud = raekker_af(foer), []
    if f"    -- læst af en base af PROD_SQL {prod} med blokken {NAVN}\n" not in foer:
        ud.append("den er læst af et andet PROD_SQL")
    ud += mangler_i(raekker, navne)
    # Prod har sine funktioner fra db-migrations.sql, og nogle få ældre har andre linjeskift dér end i schema.sql. Den sidste udgave i hver af de to filer er god.
    migrationer, kroppe = laes("db-migrations.sql"), {}
    for f in (*kernens.values(), *faelles.funktioner(migrationer.replace(udtraek(migrationer, f"-- BEGIN {NYE}", f"-- END {NYE}", "db-migrations.sql"), "")).values()):
        kroppe.setdefault(f.navn, set()).add(f.md5[:8])
    if gamle := sorted(n for a, n, s in raekker if a != "tabel" and s[:8] not in kroppe.get(n.split("(")[0], ())):
        ud.append(f"kroppen er en anden nu: {', '.join(gamle)}")
    if ud:
        fejl(f"tilstanden i {NYE_FOER} passer ikke til blokken: {'; '.join(ud)}. Læs den igen (lokal PostgreSQL): python3 {MAPPE}/synk.py --udgangspunkt <navn på en ny base>")


def nye_filer(blok, i_blok, kernens, prod, kontrol, raekker):
    """(før-kontrollen, tilbagerulningen) for tillaeg-nye-personer. kontrol er kernens kontrol af tilstanden; raekker er den nye bloks tilstand, som tekst."""
    skema, rls = laes("schema.sql"), laes("db-rls.sql")
    foer_sql, efter_sql = uden_nye(skema) + rls, skema + rls
    sorteret = sorted(i_blok.items(), key=lambda x: x[1].signatur)
    gamle = {k: kernens[k] for k in i_blok if k in kernens}
    hoved = lambda f, sql: (sprog(f), volatilitet(f), f.definer, indstillinger(f), kalder(f, sql))  # noqa: E731
    if skifter := [f.signatur for k, f in sorteret if k in gamle and hoved(f, efter_sql) != hoved(gamle[k], foer_sql)]:
        fejl(f"{NYE} skifter mere end kroppen på {', '.join(skifter)}; driftkontrollen i {NYE_FORTRYD} kender kun én udgave af resten")
    ret = lambda f, sql: ", ".join((q(sprog(f)), q(volatilitet(f)), "true" if f.definer else "false", q(indstillinger(f)), q(kalder(f, sql))))  # noqa: E731
    linjer = lambda rk: ",\n".join(f"    ({x})" for x in rk) + "\n"  # noqa: E731
    forgaengere = [*(x.split("|") for x in tildeling("FORGAENGERE").splitlines()), [NAVN, KERNENS_SPOR]]
    foer, fort = laes(NYE_FOER), laes(NYE_FORTRYD)
    kontrol = imellem(kontrol, "    -- SYNK tilstand", "    -- SYNK SLUT tilstand", raekker, FOER).replace("TK_FOER_", "TN_FOER_")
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


def tilstandstekst(prod, raekker, med=""):
    return f"    -- læst af en base af PROD_SQL {prod}{med}\n" + ",\n".join(f"    ({q(a)}, {q(n)}, {q(s)})" for a, n, s in raekker) + "\n"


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


def tjek_tilstand(foer, prod, navne):
    """Uden database: er tilstanden læst af det PROD_SQL, der gælder nu, og dækker den alt, blokken bruger?"""
    tekst = foer[foer.index("    -- SYNK tilstand\n"):foer.index("    -- SYNK SLUT tilstand")]
    ud = ([] if f"-- læst af en base af PROD_SQL {prod}\n" in tekst else ["den er læst af et andet PROD_SQL"]) + mangler_i(raekker_af(foer), navne)
    if ud:
        fejl(f"tilstanden i {FOER} passer ikke til blokken: {'; '.join(ud)}. Læs den igen (lokal PostgreSQL): python3 {MAPPE}/synk.py --udgangspunkt <navn på en ny base>"
             + "".join("\n" + x for x in kaldte_aendret(foer, prod, navne[1])))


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
    if len(valg) == 2 and valg[0] in ("--bekraeft", "--udgangspunkt", "--tjek-base", "--tjek-base-nye") and not valg[1].startswith("-"):
        navn = valg[1]
    elif valg and not tjek:
        sys.exit("Brug: synk.py [--tjek | --bekraeft <én funktion> | --udgangspunkt <navn på en ny lokal base> | --tjek-base <base> | --tjek-base-nye <base>]")
    prod = tildeling("PROD_SQL")
    if not re.fullmatch(r"[0-9a-f]{40}", prod):
        fejl("PROD_SQL skal være hele commit-id'et")
    filer = {}
    for fil in ("schema.sql", "db-rls.sql", "db-migrations.sql"):
        filer[fil] = ved(prod, fil) or fejl(f"{fil} findes ikke ved {prod}")
    gammelt = filer["schema.sql"]
    blok = udtraek(laes("db-migrations.sql"), f"-- BEGIN {NAVN}", f"-- END {NAVN}", "db-migrations.sql")
    enhed = udtraek(laes("db-verify.sql"), f"-- BEGIN-VERIFY {NAVN}", f"-- END-VERIFY {NAVN}", "db-verify.sql")

    i_blok, foer, skema = faelles.funktioner(blok), faelles.funktioner(gammelt), faelles.funktioner(uden_nye(laes("schema.sql")))
    nye = [f for k, f in i_blok.items() if k not in foer]
    erstattet = [foer[k] for k in i_blok if k in foer]
    if ens := [f.signatur for k, f in i_blok.items() if k in foer and foer[k].tekst == f.tekst]:
        fejl(f"blokken erstatter funktioner, der er ens med prods: {', '.join(ens)}; tag dem ud af blokken")
    brugt = {k: foer[k] for k in i_blok if k in foer}
    if valg[:1] == ["--bekraeft"]:
        return bekraeft(navn, brugt, i_blok, prod)
    ny_grund = tjek_grundlag(brugt, i_blok)
    tjek_tidligere(filer["db-migrations.sql"])
    if glemt := [f.navn for k, f in skema.items() if k not in i_blok and (k not in foer or foer[k].erstat != f.erstat)]:
        fejl(f"funktioner i schema.sql er hverken prods eller i blokken: {', '.join(glemt)}")
    navne = [f.navn for f in skema.values()]
    if flere := sorted({f.navn for f in i_blok.values() if navne.count(f.navn) != 1}):
        fejl(f"funktioner findes i mere end én form: {', '.join(flere)}")
    nye_blok, nye_i_blok = tjek_nye(skema)
    senere = {f.signatur: f.md5 for f in nye_i_blok.values()}
    nye_sig = {f.signatur for f in nye}
    if mangler := [s for s in (*FOERST, MED_TABELLEN) if s not in nye_sig]:
        fejl(f"tilbagerulningen nævner funktioner, blokken ikke tilføjer: {', '.join(mangler)}")

    forgaengere = [linje.split("|") for linje in tildeling("FORGAENGERE").splitlines()]
    liste = lambda rk: ",\n".join(f"    ({', '.join(x)})" for x in rk) + "\n"  # noqa: E731
    efter_sig = lambda fs: sorted(fs, key=lambda f: f.signatur)  # noqa: E731
    faste = regler(gammelt)
    begge = gammelt + filer["db-rls.sql"]

    navne = bruger(blok, foer, i_blok, gammelt)
    nye_navne = bruger(nye_blok, skema, nye_i_blok, uden_nye(laes("schema.sql")))
    nye_foer, med_kernen = laes(NYE_FOER), f" med blokken {NAVN}"
    tidsmaal = "".join(f"""      SELECT count(*), count(*) FILTER (WHERE NOT ({re.fullmatch(r"CHECK [(](.*)[)]", ny)[1]})) INTO v_n, v_nej FROM {t};
      v_tid := v_tid || format(E'ANTAL {t.split(".")[1]}_raekker %s\\nMAAL {t.split(".")[1]}_tjek %s ms\\n', v_n, round(1000 * extract(epoch FROM clock_timestamp() - v_t)::numeric, 1));
      IF v_nej > 0 THEN RAISE EXCEPTION 'TK_FOER_RAEKKER: {t} %', v_nej USING ERRCODE = '55000'; END IF;
      v_t := clock_timestamp();
""" for t, _, ny in (faste[n] for n in sorted(faste)))
    ny_foer = laes(FOER)
    if valg[:1] == ["--udgangspunkt"]:
        kun_lokalt()
        for x in kaldte_aendret(ny_foer, prod, navne[1]):   # listen bliver ny om lidt; dette er sidste gang, forskellen kan ses
            print(x)
        byg_base(navn, prod)
        ny_foer = imellem(ny_foer, "    -- SYNK tilstand", "    -- SYNK SLUT tilstand", tilstandstekst(prod, tilstand_af(navn, navne)), FOER)
        r = subprocess.run(["psql", "-X", "-q", "-1", "-v", "ON_ERROR_STOP=1", "-d", navn, "-f", "-"], input=blok, capture_output=True, text=True)
        if r.returncode:
            fejl(f"blokken {NAVN} kunne ikke lægges på {navn}: {r.stderr.strip()[-400:]}")
        nye_raekker = tilstandstekst(prod, tilstand_af(navn, nye_navne), med_kernen)
        subprocess.run(["dropdb", navn], check=True)
    else:
        a, b = "    -- SYNK tilstand\n", "    -- SYNK SLUT tilstand"
        nye_raekker = nye_foer[nye_foer.index(a) + len(a):nye_foer.index(b)] if nye_foer.count(a) == 1 and b in nye_foer else fejl(f"{NYE_FOER} har ingen tilstand; kør python3 {MAPPE}/synk.py --udgangspunkt <navn på en ny base>")
    tjek_tilstand(ny_foer, prod, navne)
    if valg[:1] == ["--tjek-base-nye"]:
        kun_lokalt()
        if tilstandstekst(prod, tilstand_af(navn, nye_navne), med_kernen) != nye_raekker:
            fejl(f"tilstanden i {NYE_FOER} er ikke den, {navn} har; er den en ren base af PROD_SQL med kernen, så kør python3 {MAPPE}/synk.py --udgangspunkt <navn på en ny base>")
        return print(f"SYNK OK: tilstanden i før-kontrollen af {NYE} er den, {navn} har")
    if valg[:1] == ["--tjek-base"]:
        kun_lokalt()
        if imellem(ny_foer, "    -- SYNK tilstand", "    -- SYNK SLUT tilstand", tilstandstekst(prod, tilstand_af(navn, navne)), FOER) != ny_foer:
            fejl(f"tilstanden i {FOER} er ikke den, {navn} har; er den en ren base af PROD_SQL, så kør python3 {MAPPE}/synk.py --udgangspunkt <navn på en ny base>")
        return print(f"SYNK OK: tilstanden i før-kontrollen er den, {navn} har")
    kendte = [x for x in afvigelser() if x[0] == "foer"]
    for maerke, nyt in (
            ("forgængere", liste((str(n), q(b), q(s)) for n, (b, s) in enumerate(forgaengere, 1))),
            ("nye navne", ",\n".join(f"    '{n}'" for n in sorted(f.navn for f in nye)) + "\n"),
            ("summer", liste((q(f.signatur), q(f.md5), q(sprog(f)), q(volatilitet(f)), "true" if f.definer else "false", q(indstillinger(f)), q(kalder(f, begge))) for f in efter_sig(erstattet))),
            ("regler", liste((q(t), q(n), f"$def${g}$def$") for n, (t, g, _) in faste.items())),
            ("godkendte afvigelser", liste((q(x[1]), q(x[2])) for x in kendte) if kendte else "    (NULL::text, NULL::text)\n")):
        ny_foer = imellem(ny_foer, f"    -- SYNK {maerke}", f"    -- SYNK SLUT {maerke}", nyt, FOER)
    ny_foer = imellem(ny_foer, "      -- SYNK tidsmål", "      -- SYNK SLUT tidsmål", tidsmaal, FOER)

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

    nye_foer, nye_fort = nye_filer(nye_blok, nye_i_blok, skema, prod, tilstandskontrol(ny_foer), nye_raekker)
    tjek_tilstand_nye(nye_foer, prod, nye_navne, skema)

    ny_koer = laes(KOER)
    samlet = lambda filer: sha("".join(laes(f"{MAPPE}/{f}") for f in filer))  # noqa: E731
    nye_enhed = udtraek(laes("db-verify.sql"), f"-- BEGIN-VERIFY {NYE}", f"-- END-VERIFY {NYE}", "db-verify.sql")
    for navn, vaerdi in {"SHA_KERNE_BLOK": sha(blok), "SHA_KERNE_ENHED": sha(enhed), "SHA_KERNE_FOER": sha(ny_foer), "SHA_KERNE_FORTRYD": sha(ny_fort), "SHA_KERNE_HJAELP": samlet(HJAELP),
                         "SHA_NYE_BLOK": sha(nye_blok), "SHA_NYE_ENHED": sha(nye_enhed), "SHA_NYE_FOER": sha(nye_foer), "SHA_NYE_FORTRYD": sha(nye_fort), "SHA_NYE_HJAELP": samlet(NYE_HJAELP),
                         "ANTAL_NYE": len(nye_i_blok)}.items():
        ny_koer, antal = re.subn(rf"^{navn}=\S*", f"{navn}={vaerdi}", ny_koer, flags=re.M)
        if antal != 1:
            fejl(f"{navn} skal stå præcis én gang i koer-blok.zsh")

    uens = []
    for sti, nyt in ((GRUNDLAG, ny_grund), (FOER, ny_foer), (FORTRYD, ny_fort), (NYE_FOER, nye_foer), (NYE_FORTRYD, nye_fort), (KOER, ny_koer)):
        if laes(sti) != nyt:
            uens.append(sti)
            if not tjek:
                (ROD / sti).write_text(nyt, encoding="utf-8")
    print(f"SYNK: {len(nye)} nye og {len(erstattet)} erstattede funktioner, udgangspunkt {prod[:9]}")
    if tjek and uens:
        fejl("ikke ens med blokken og prods SQL: " + ", ".join(uens) + f". Kør python3 {MAPPE}/synk.py")
    if summer := verify_summer(brugt, i_blok, senere):
        fejl("summer i db-verify.sql, der skal rettes i hånden:\n" + "\n".join(summer) + f"\n  Kør derefter python3 {MAPPE}/synk.py igen")
    print("SYNK OK: alt er ens med blokken og prods SQL" if tjek or not uens else "SYNK: skrev " + ", ".join(uens))


if __name__ == "__main__":
    main()

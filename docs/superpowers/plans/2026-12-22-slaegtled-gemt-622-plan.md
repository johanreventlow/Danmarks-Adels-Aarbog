# Plan: gemte slægtled og bognumre (#622 trin 3)

Design: `docs/superpowers/specs/2026-12-22-slaegtled-gemt-622-design.md`. Gren `feat/622-slaegtled`, oven på trin 2 (#831). Én PR.
Alle testdata er opdigtede. Hver opgave slutter med sin egen commit.

## Opgave 1: tests først

`tests/sql/test-koordinat-gemt.sh <præfiks>` bygger en frisk base (bootstrap + `schema.sql` + `db-rls.sql`) med fixtures fra trin 2 og
`placement-150.sql`, og bruger **rigtige commits** (de udskudte triggere kører ikke ved ROLLBACK). Den dropper kun baser, den selv har oprettet.

1. `gemt = beregnet`, ufiltreret, og svaret som gæst, medlem og redaktør mod en kopi af den gamle funktion. Data har skjulte, levende, private og
   staged personer og en samme_som-kæde.
2. For hver af de 16 tabeller: en skrivning, der ændrer svaret, set i samme transaktion (mærket står, svaret er rigtigt) og efter commit (intet
   mærke, tabellen er rigtig). Desuden `TRUNCATE` på én tabel uden fremmednøgler til den.
3. En ren biografirettelse gennem `red_upsert_narrativ` sætter intet mærke; et ændret `privat` gør.
4. Tom tabel, manglende tilstand og forkert version giver det rigtige svar.
5. Fejl i genopbygningen og `query_canceled` under `SET CONSTRAINTS … IMMEDIATE`: rettelsen er gemt, mærket står, svaret er rigtigt, næste
   rettelse bygger om. Testen kræver, at advarslen faktisk kom.
6. REPEATABLE READ: rettelsen er gemt, mærket står, svaret er rigtigt.
7. Personsletning, mens en anden session holder genopbygningens lås, og omvendt: ingen 40P01, ingen række tilbage for personen.
8. Presprøve i ca. 20 sekunder med tre skrivere og to læsere: intet svar uden mærke afviger. Modprøve med omvendt rækkefølge i en kopi af
   genopbygningen skal give mindst én afvigelse; ellers er prøven for svag og fejler.

Rød, før opgave 2 er lavet.

## Opgave 2: skemaet

I `schema.sql`:

- `private.person_kilde_koordinat_beregn()` med dagens krop uden rolle og synlighed.
- Tabellerne `private.person_kilde_koordinat`, `private.koordinat_foraeldet`, `private.koordinat_tilstand`: RLS til, ingen adgang for klienter,
  importtrigger og TRUNCATE-vagt.
- `private.koordinat_version()`, `private.koordinat_genopbyg()`, `private.koordinat_maerk()`, `private.koordinat_ved_commit()`.
- Triggere på de 16 tabeller, og den udskudte trigger på mærketabellen.
- `public.public_person_source_coordinates()` læser som beskrevet i designets punkt 5. `_samlet()` er uændret.
- `creation_import_tabelklasse()`, `creation_import_projektion()`, `person_purge_undtagelser()` og `red_slet_person_helt()` (lås og sletning lige
  før personen slettes).

Første bygning ligger i `db-migrations.sql` og sidst i `schema.sql`.

## Opgave 3: blok til prod

`-- BEGIN slaegtled-gemt-622` sidst i `db-migrations.sql` med de endelige kroppe af alt i opgave 2, første bygning og en kontrol af gemt = beregnet i
samme transaktion. Kan køres to gange.

## Opgave 4: vagter

- `db-verify.sql`: ny enhed `slaegtled-gemt-622`: triggere og deres hændelser på de 16 tabeller, den udskudte trigger, ACL, RLS, `STABLE`, ufiltreret
  gemt = beregnet når der ingen mærker er, og md5 af `beregn`, `membership_current_set`, `lineage_of_entry`, `reimport_canonical_json_sha256`,
  `reimport_canonical_json_text`, `record_key_uden_bognoegle` og `source_trykt_side` mod versionen.
- `verify_redaktoer_ser_levende`: gate-teksten følger den nye krop, og begge grene kræves.
- Facit i `test-creation-import.sql` (gruppe `katalog` og `finalize`) og personsletningens inventarvagt får de nye tabeller. Mutanter: en fjernet
  trigger, en ændret beregning uden ny version og en åbnet adgang skal hver gøre verify rød.

## Opgave 5: opgradering fra prods udgave

`tests/sql/test-slaegtled-gemt-622-upgrade.sh <præfiks> <base-commit>`: base med prods regler (main plus trin 2) → blokken → samme svar for gæst, medlem
og redaktør, katalogparitet med frisk skema, fuld verify, anden kørsel uden forskel. Trin i CI; trin 2's opgraderingstest pensioneres i
`tests/ikke-i-ci.txt`, når trin 2 er i prod.

## Opgave 6: måling

CPU-tid (`log_statement_stats`) skiftevis før og efter, i prods størrelse og med ti gange så mange personer: hele listen for gæst og redaktør,
opslag på 8 personer og genopbygning. Tallene skrives i designet og PR'en.

## Opgave 7: til prod

`tools/slaegtled-622-ddl/` efter samme mønster som `tools/adgangsregel-622-ddl/`: backup, generalprøve på lokal kopi, før, kørsel, efter og fortryd.
Kørslen sammenligner gæstens svar før og efter i transaktionen og ruller tilbage ved forskel. Runbook og linje i `docs/decisions.md`. **Rækkefølge i
prod: trin 2 først, så trin 3, så merge.**

## Opgave 8: review og PR

Uafhængigt Opus-review af hele grenen, rettelser, grøn CI, draft-PR med `[MERGE IKKE – prod-DDL først]` og »mobil:«-linje (ikke relevant: samme svar).

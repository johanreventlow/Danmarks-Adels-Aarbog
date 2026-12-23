# Plan: gemte slægtled og bognumre (#622 trin 3)

Design: `docs/superpowers/specs/2026-12-22-slaegtled-gemt-622-design.md`. Gren `feat/622-slaegtled`, oven på trin 2 (#831). Én PR.
Rettet efter planreview. Alle testdata er opdigtede. Hver opgave slutter med sin egen commit.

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
7. Personsletning mod en samtidig rettelse, hvis commit venter i en udskudt kontrol på sletningen, i begge rækkefølger: ingen 40P01, ingen række
   tilbage for personen.
8. Styret forløb med to sessioner i stedet for tilfældigt pres: en skriver gemmer mellem genopbygningens sletning af mærker og dens beregning, og
   mens den er i gang. Mærket skal stå bagefter, og svaret være rigtigt. Modprøve: en kopi af genopbygningen med omvendt rækkefølge skal fejle.
9. Under en import står hverken mærket eller koordinatrækkerne på skrivelisten.
10. Rollback til savepoint efter en rettelse: mærket følger med tilbage, og svaret er rigtigt.
11. Skrivning med `session_replication_role=replica` sætter også mærket (`ENABLE ALWAYS`). Planen godtog først, at den gik uden om; måletestene for
    6d-1, 6d-2a og 6e-2 viste, at læserne så fik gamle tal uden varsel.

Rød, før opgave 2 er lavet.

## Opgave 2: skemaet

I `schema.sql`:

- `private.person_kilde_koordinat_beregn()` med dagens krop uden rolle og synlighed.
- Tabellerne `private.person_kilde_koordinat`, `private.koordinat_foraeldet`, `private.koordinat_tilstand`: RLS til, ingen adgang for klienter,
  importtrigger og TRUNCATE-vagt.
- `private.koordinat_version()`, `private.koordinat_genopbyg()`, `private.koordinat_maerk()`, `private.koordinat_ved_commit()`.
- Triggere på de 16 tabeller, og den udskudte trigger på mærketabellen.
- Mærket og genopbygningen skrives uden om importens skriveliste: funktionen tømmer `app.creation_import_batch` med `set_config(…, true)` og
  sætter den tilbage. Ellers står mærkets indsættelse på listen, men ikke dets sletning ved commit. Ikke som `SET` på funktionen: det kræver
  superbruger for en egen indstilling, og det er ejeren i prod ikke. Prøves med en ejer uden superbruger.
- Versionen er md5 over `prosrc` for beregningen og dens seks hjælpefunktioner, regnet ud ved bygning. Ingen skal huske at hæve et tal.
  Læsningen sammenligner ikke kroppene; det gør `db-verify`.
- `public.public_person_source_coordinates()` læser som beskrevet i designets punkt 5. `_samlet()` er uændret.
- `creation_import_tabelklasse()`, `creation_import_projektion()`, `person_purge_undtagelser()` og `red_slet_person_helt()`: genopbygningens lås
  tages lige efter de delte advisory-låse og **før** alle rækkelåse, og personens rækker slettes lige før personen. Tages låsen sent, kan en
  rettelse, der holder den under sit commit og venter på sletningen, give deadlock.
- Spejl af RLS og REVOKE i `db-rls.sql`.

Første bygning ligger i `db-migrations.sql` og sidst i `schema.sql`.

## Opgave 3: blok til prod

`-- BEGIN slaegtled-gemt-622` sidst i `db-migrations.sql` med de endelige kroppe af alt i opgave 2, første bygning og en kontrol af gemt = beregnet i
samme transaktion. Bygningen ligger efter triggerne og skal svare `bygget`, ellers afbrydes blokken.

Kan køres to gange, også i én transaktion med tidligere skrivninger: RLS og den udskudte trigger sættes kun, når de mangler. Ellers fejler
`ALTER TABLE` på ventende triggere, og læserne spærres unødigt.

## Opgave 4: vagter

- `db-verify.sql`: ny enhed `slaegtled-gemt-622`: triggere og deres hændelser på de 16 tabeller, den udskudte trigger, ACL, RLS, `STABLE`, ufiltreret
  gemt = beregnet (enheden bygger først, hvis der står et mærke; den springer aldrig over), og md5 af `beregn`, `membership_current_set`, `lineage_of_entry`, `reimport_canonical_json_sha256`,
  `reimport_canonical_json_text`, `record_key_uden_bognoegle` og `source_trykt_side` mod versionen.
- De fem faste md5-værdier i `db-verify.sql` for projektion, undtagelser (to steder), tabelklasse og `red_slet_person_helt`.
- Låserækkefølgen i `purge_verify_lock_order` får det nye trin.
- `verify_redaktoer_ser_levende`: gate-teksten følger den nye krop, og begge grene kræves.
- Importsammenligningen (`tests/sql/import-kontrol/`) undtager de tre afledte tabeller udtrykkeligt, og dens tre tests køres. Den er også kontrollen
  ved den rigtige import.
- Nye testfiler står i `ci.yml` eller `tests/ikke-i-ci.txt`.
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
Blokken låser 16 tabeller for skrivning, ikke for læsning, så skabelonens låsekontrol og grænsen på 1000 ms
ændres bevidst, og den køres uden samtidig redaktion. Før kørslen kontrolleres hjælpefunktionernes md5 i prod.
Kørslen sammenligner gæstens svar før og efter i transaktionen og ruller tilbage ved forskel. Runbook og linje i `docs/decisions.md`. **Rækkefølge i
prod: trin 2 først, så trin 3, så merge.**

## Opgave 8: review og PR

Før PR'en køres importtests (alle grupper), importsammenligningen, to-sessioners-testene og begge personsletningstests til ende på en rolig maskine.
En fejl i en tidsafhængig test køres også på koden uden ændringen, før den kaldes belastning.

Uafhængigt Opus-review af hele grenen, rettelser, grøn CI, draft-PR med `[MERGE IKKE – prod-DDL først]` og »mobil:«-linje (ikke relevant: samme svar).

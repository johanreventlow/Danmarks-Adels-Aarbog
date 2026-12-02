# Runbook: prod-ceremoni for 7b L0 (import-enhed og skriveliste) — blok `creation-import-l0`

Grundlag: spec `docs/superpowers/specs/2026-12-01-7b-samlet-importvej-design.md` §6.1-6.2, plan
`docs/superpowers/plans/2026-12-02-7b-l0-fundament.md` (afsnittet »Designvalg«), beslutning `docs/decisions.md`
2026-12-02 (pkt. 8: skrivelistens kolonner er undtagelser med begrundelse i personsletningens katalog).
DDL: blokken `-- BEGIN creation-import-l0` … `-- END creation-import-l0` sidst i `db-migrations.sql`. Verify-enhed:
`-- BEGIN-VERIFY creation-import-l0` … `-- END-VERIFY creation-import-l0` i `db-verify.sql`. Opgraderingstest:
`tests/sql/test-creation-import-upgrade.sh <præfiks> 65c97c27` (65c97c27 = prods SQL efter §70, #389).

**Hvad blokken gør (og ikke gør):** opretter tre tabeller (`private.creation_import`, `…_batch`, `…_write`), hjælpere og
tre nye `red_*` (`red_create_import`, `red_begin_import_batch`, `red_finalize_import_batch`, kun `authenticated`), en
fangsttrigger `trg_creation_import` på hver katalogtabel (omkring 104) og den endelige definition af
`private.person_purge_undtagelser()`. Ingen eksisterende signatur ændres; ingen data skrives; ingen anon-grants.
`red_begin_reimport` og `red_finalize_reimport` er urørt. Uden en importkobling (`app.creation_import_batch`) gør
triggeren ingenting (WHEN-betingelsen afviser rækken), så dagens skrivninger i prod er uændrede.

**Hvorfor låsene er hele risikoen.** Blokken kører i ÉN transaktion (`psql -1`), og låse holdes til `COMMIT`.
`CREATE TRIGGER` tager `SHARE ROW EXCLUSIVE` på tabellen: det blokerer skrivere, ikke læsere. En enkelt `ALTER TABLE` eller
`DROP TRIGGER` på en eksisterende tabel (`ACCESS EXCLUSIVE`) ville derimod spærre **læserne** på det levende site på den
tabel under hele triggerloopet. Blokken er skrevet, så den ikke gør det (loopet opretter kun manglende triggere og dropper
aldrig), og det **måles** i generalprøven (trin 5). Blokken sætter `lock_timeout = '2s'` og `statement_timeout = '30s'`
(nulstilles sidst). `statement_timeout` gælder hele `DO`-loopet som ÉN sætning: de ~104 `CREATE TRIGGER` skal altså nå
igennem på under 30 s i prod. Prod er 25-40 gange langsommere end lokalt, og prods egen `statement_timeout` er 2 min.

**Aldrig i denne runbook:** hemmeligheder, forbindelses-URL'er, adgangskoder. `$DSN` kommer fra projektejerens
`~/.Renviron` (som ved §70). Dumps (med levende persondata) ligger uden for repo'et (`~/.private/creation-import-l0/`,
chmod 600).

## Forudsætninger

- PR 1 (`feat/7b-l0-fundament`) er grøn i CI (alle jobs) og har gennemgået Codex-, Opus- og Fable-runderne.
- **Merge sker EFTER prod-DDL** (memory »merge før prod-DDL lægger siden ned«: Vercel deployer main ~3 min efter merge, og
  alt i main kommer med). Prod-ceremonien tager desuden alt i main med: trin 2 tjekker `origin/main`.
- Hvert prod-skridt kræver projektejerens **ja**. Prod-skrivning (prøve i prod, DDL) køres fra **projektejerens shell**
  med `psql-prod.zsh` og flaget `--jeg-mener-det`; sessionens shell skriver aldrig til prod. Læsninger går gennem den
  read-only `supabase`-MCP.

## Rækkefølge

### 1. Varsling af øvrige sessioner (før generalprøven)

Frysning gælder kun vinduet fra generalprøvens start til DDL'en er kørt og verificeret (ikke længere).

1. `ListAgents`: find sessioner, der arbejder i DB-filerne eller kører mod prod.
2. `SendMessage` til hver: »7b L0: prod-ceremoni for blokken creation-import-l0 begynder. Ingen DB-ændringer (schema.sql,
   db-migrations.sql, db-rls.sql, db-verify.sql) og ingen prod-skrivninger, før jeg melder, at vinduet er lukket.«
3. Meld vinduet lukket, når trin 9 er færdigt (eller ceremonien er afbrudt).

### 2. `origin/main` tjekkes for nye DB-ændringer (nu, og igen lige før trin 6)

```zsh
git fetch origin
git diff 65c97c27 origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
git log --oneline 65c97c27..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```
Diffen må kun vise PR 1's egne ændringer, når grenen er flettet med main. Er der kommet en anden DB-blok, skal
`creation-import-l0` stadig stå **sidst** i `db-migrations.sql`, opgraderingstesten køres igen fra prods faktiske commit, og
**generalprøven gentages** (memory »parallel DB-ændring ugyldiggør generalprøve«). Tjek også i prod (MCP, læsning), at
intet nyt ændringssæt eller migration er kommet siden §70.

### 3. Dump med `age`-kopi og hash

Fra projektejerens shell (MCP kan ikke tage et dump):
```zsh
mkdir -p ~/.private/creation-import-l0 && chmod 700 ~/.private/creation-import-l0
D=~/.private/creation-import-l0/daa-prod-$(date -u +%Y%m%dT%H%M%SZ)-foer-creation-import-l0.dump
pg_dump -Fc --no-owner "$DSN" -f "$D" && chmod 600 "$D"
shasum -a 256 "$D"                           # noter sha256 i §71
age -r "$AGE_MODTAGER" -o "$D.age" "$D"   # krypteret kopi; modtagerens offentlige nøgle som i tidligere ceremonier (§70-formen)
shasum -a 256 "$D.age"
```
Noter størrelse og begge hashes i den nye §. Dumpet rummer levende persondata: aldrig ind i repo'et, aldrig i en rapport.

### 4. Generalprøve på en restore af samme dump

Lokal engangsbase (præfiks `l0t_` i sessionen; ved projektejerens egen kørsel et frit navn). Restore af **dumpet fra
trin 3**, ikke en CI-base:
```zsh
createdb l0_generalproeve
pg_restore --no-owner -d l0_generalproeve "$D"
psql -X -d l0_generalproeve -c 'ANALYZE'     # restore har ingen planner-statistik (memory); uden den er tiderne misvisende
```
Blok og verify-enhed udtrækkes fra den merge-klare gren (kun blokken, aldrig hele `db-migrations.sql` eller `db-rls.sql`):
```zsh
awk '$0=="-- BEGIN creation-import-l0"{p=1} p{print} $0=="-- END creation-import-l0"{p=0}' db-migrations.sql > l0-blok.sql
shasum -a 256 l0-blok.sql      # SKAL være sha256 i »Blokkens hash« nedenfor; afviger den, er blokken ændret siden prøven
awk '$0=="-- BEGIN-VERIFY creation-import-l0"{p=1} p{print} $0=="-- END-VERIFY creation-import-l0"{p=0}' db-verify.sql > l0-verify.sql
```
Kør i denne rækkefølge, hver med `ON_ERROR_STOP`:
1. Verify-enheden **før** blokken: SKAL være rød med `VERIFY_FAILED: creation-import-l0: …` (ellers er basen ikke prods).
2. Blokken én gang: `psql -X -1 -v ON_ERROR_STOP=1 -d l0_generalproeve -f l0-blok.sql`.
3. Verify-enheden: præcis én `NOTICE:  OK: creation-import-l0 — …`.
4. Blokken en anden gang (idempotens), derefter verify-enheden igen.
5. SQL-testgrupperne på restoren (de ruller selv tilbage):
   `psql -X -v ON_ERROR_STOP=1 -v gruppe=<g> -d l0_generalproeve -f tests/sql/test-creation-import.sql` for
   `enhed`, `katalog`, `fangst`, `finalize` (og `syntetisk`, hvis basen har de v2-skriverprofiler, den indlæser; ellers
   noteres det, og gruppen er kørt i CI).
6. `psql -X -v ON_ERROR_STOP=1 -v gruppe=inventar -d l0_generalproeve -f tests/sql/test-person-purge.sql` (katalogvagten
   for undtagelserne).
7. Fuld `db-verify.sql` (`tests/sql/run-db-verify-disposable.sql`-formen) grøn.

### 5. Måling af køretid og låse (på en frisk restore, trin 4 er ikke genbrugt)

Gendan en ny restore (`createdb l0_laas && pg_restore --no-owner -d l0_laas "$D" && psql -d l0_laas -c ANALYZE`), så blokken
ikke allerede er kørt. En kopi uden læsere viser ellers ikke, at læserne ville blive blokeret, så målingen læser selve
**låsene**, ikke kun tiden.

**5a. Generalprøvens KOPI af blokken** (ikke repoets blok) får `pg_sleep` lige før den implicitte `COMMIT`, så låsene står:
```zsh
{ cat l0-blok.sql; echo "SELECT pg_sleep(45);"; } > l0-blok-laas.sql
PGAPPNAME=l0_laasmaaling psql -X -1 -v ON_ERROR_STOP=1 -d l0_laas -c '\timing on' -f l0-blok-laas.sql &
```
(`pg_sleep(45)` er længere end blokkens køretid; justér, hvis blokken tager længere. `\timing` giver blokkens samlede
køretid: tiden fra start til søvnen begynder = køretid.)

**5b. Fra en ANDEN forbindelse**, mens søvnen kører, læses `pg_locks` for blokkens backend:
```sql
-- backend: den med application_name 'l0_laasmaaling' og aktuel forespørgsel pg_sleep
WITH b AS (SELECT pid FROM pg_stat_activity
            WHERE application_name = 'l0_laasmaaling' AND query ILIKE '%pg_sleep%' AND state = 'active')
SELECT l.mode, count(*) AS antal,
       count(*) FILTER (WHERE c.relname LIKE 'creation\_import%' AND n.nspname = 'private') AS paa_nye_tabeller
  FROM pg_locks l
  JOIN b ON b.pid = l.pid
  JOIN pg_class c ON c.oid = l.relation
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE l.locktype = 'relation' AND l.granted
 GROUP BY l.mode ORDER BY l.mode;
-- Bestå-kriteriet: ingen AccessExclusiveLock på en EKSISTERENDE relation (tabel, view, indeks, sekvens).
-- De tre nye tabeller (og deres indeks) må godt have AccessExclusiveLock: de oprettes i samme transaktion og ses af ingen.
SELECT n.nspname||'.'||c.relname AS relation, l.mode
  FROM pg_locks l
  JOIN pg_stat_activity a ON a.pid = l.pid AND a.application_name = 'l0_laasmaaling' AND a.query ILIKE '%pg_sleep%'
  JOIN pg_class c ON c.oid = l.relation
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE l.locktype = 'relation' AND l.granted AND l.mode = 'AccessExclusiveLock'
   AND NOT (n.nspname = 'private' AND c.relname LIKE 'creation\_import%')
   AND c.relname NOT LIKE 'pg\_%';
```
**Består kun hvis** den sidste forespørgsel returnerer **0 rækker** (de relationer, der tæller, er de, der fandtes før blokken;
en lås på blokkens egne nye tabeller eller på `pg_catalog`-relationer, som en backend altid rører, er ikke et fund).
`ShareRowExclusiveLock` på de ca. 104 katalogtabeller er **forventet**; antallet noteres. Låsene holdes til `COMMIT`, så
deres varighed er blokkens køretid.

**5c. Køretid.** Notér blokkens samlede lokale køretid og `DO`-loopets (`\timing` pr. sætning, eller kør loopet alene i en
transaktion). Skaler med faktor 25-40 for prod:
- hele loopet (én sætning, `statement_timeout = '30s'`) skal ligge under 30 s i prod, dvs. lokalt under ca. 0,75 s; ligger
  det over, så stop og spørg (loopet skal evt. opdeles eller timeouten hæves ved en ny beslutning);
- samlet køretid × 40 skal ligge klart under prods `statement_timeout` på 2 min, og ventetiden på låse på skrivebelastede
  tabeller vurderes mod `lock_timeout = '2s'` (hver `CREATE TRIGGER` venter højst 2 s; én travl tabel kan altså vælte hele
  blokken, som så rulles tilbage uden skade; prøv igen senere, jf. §70).
Resultatet (antal lås-typer, 0 `AccessExclusiveLock` på eksisterende tabeller, lokal køretid, skaleret køretid) noteres i §71.

**5d. Fejlfinding:** er forespørgslen ovenfor tom, fordi backend'en ikke findes, er søvnen enten sluttet eller `application_name`
ikke sat; start om. Rul aldrig 5a mod prod.

### 5e. Blokkens hash (noteres, og er bindende for prod-kørslen)

```zsh
awk '$0=="-- BEGIN creation-import-l0"{p=1} p{print} $0=="-- END creation-import-l0"{p=0}' db-migrations.sql | shasum -a 256
```
**Blokkens hash: `81569c3120ba4c42037fee8dba8bf66a4c8ad8262f7f9ed99ba48f55164c4bd4`** målt ved commit af denne runbook. Hver
rettelse efter Codex-/Fable-runderne ændrer hashen: mål den igen på den **merge-klare gren**, og skriv den endelige her og i
§71, før prod. Afviger hashen fra den, der blev prøvet i trin 4-5, er blokken ændret siden prøven; gentag generalprøven.

### 6. Prod: forhåndstjek, prøve og DDL (kun på projektejerens ja, fra projektejerens shell)

0. `origin/main` tjekkes igen (trin 2). Mål blokkens hash (trin 5e) og sammenhold den med det prøvede.
1. **Forhåndstjek (MCP læsning):** verify-enheden alene mod prod: SKAL være rød med `VERIFY_FAILED: creation-import-l0: …`.
   Ingen af de nye objekter findes (`to_regclass('private.creation_import')` er NULL, og de tre `red_*` findes ikke). Mål ACL og
   md5 af `private.person_purge_undtagelser()` read-only, så de kan sammenlignes efter: den eneste eksisterende funktion, blokken
   ændrer (`CREATE OR REPLACE`; ACL uændret).
2. **Prøve i prod:** `BEGIN;` + blok + verify-enhed + `ROLLBACK;` i én forbindelse. Enheden skal give sin OK-linje inde i
   transaktionen. Kør enheden alene bagefter: den skal være rød igen; md5/ACL uændret.
3. **DDL:** blokken alene i ÉN transaktion, med flaget:
   ```zsh
   psql-prod.zsh --jeg-mener-det -1 -X -v ON_ERROR_STOP=1 -v VERBOSITY=terse -f l0-blok.sql
   ```
   (scriptet kræver blokkens sha256 og præcis ét af `--proeve`/`--jeg-mener-det`, som ved §70). Blokken sætter og nulstiller
   `lock_timeout`/`statement_timeout` selv. Fejler låsen, er alt rullet tilbage; prøv igen senere. Notér køretiden.
4. `NOTIFY pgrst, 'reload schema'` (tre nye RPC'er skal ses af PostgREST).

### 7. Efterkontrol (verify-enheden)

Verify-enheden alene (uden rollback): præcis én `NOTICE:  OK: creation-import-l0 — …`. Tjek desuden read-only:
- de tre `red_*` kan kun kaldes af `authenticated` (ikke PUBLIC, anon eller service_role);
- `trg_creation_import` findes på alle katalogtabeller;
- ingen række i `creation_import`, `…_batch` eller `…_write` (ingen data);
- en stikprøve som anon: 0 levende lækket, og et almindeligt læsekald er uændret i hastighed (fx `public_person_facts` for 50
  afdøde, 3 gentagelser, som i §70).

### 8. `get_advisors` (security og performance)

Ingen nye fundtyper ud over det tilsigtede. De nye `private`-tabeller har RLS slået til og ingen politikker; ingen klient
kan røre dem. Nye `red_*` kaldbare af `authenticated` følger de kendte kategorier.

### 9. Ny § i `docs/database-current-state.md` (§71)

Kørselstidspunkt, hvem/hvordan (projektejerens shell, flag), dump-sha256 og `age`-sha256, blokkens sha256, forhåndstjekkets
røde enhed, prøven, DDL-køretiden, lås-målingens resultat (trin 5b-5c), efterkontrollens OK-linje, `get_advisors`-udfald og
opdateret objektantal/`red_*`-liste. Derudover en post i `docs/changelog.md`. Meld vinduet lukket til de øvrige sessioner
(trin 1.3).

### 10. Merge

Først nu (DDL'en er i prod og verificeret): »ja merge« → merge PR 1. Vercel deployer main ~3 min efter; ingen
klientkode i PR 1 bruger de nye RPC'er endnu (værktøjet kommer i PR 2).

## Fortryd

Blokken har ingen data. Fortryd er kun relevant, hvis en trigger- eller katalogfejl opdages efter DDL:
- Triggerne: `DROP TRIGGER trg_creation_import ON <tabel>` tager `ACCESS EXCLUSIVE` pr. tabel og skal derfor tages i et roligt
  vindue, tabel for tabel (hver i sin egen transaktion med `lock_timeout = '2s'`), aldrig som ét sammenhængende loop.
- Funktioner og tabeller: `DROP FUNCTION` for de tre `red_*` og private hjælpere, derefter `DROP TABLE private.creation_import_write,
  private.creation_import_batch, private.creation_import`. `person_purge_undtagelser()` genskabes fra prods kropp, som målt
  i trin 6.1 (CREATE OR REPLACE).
- Fortryd skal øves lokalt på restoren og godkendes af projektejeren, før den bruges. Intet i klienterne afhænger af de nye
  objekter, så fortryd kræver ingen web-tilbagerulning.

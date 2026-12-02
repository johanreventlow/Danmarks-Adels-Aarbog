# Runbook: prod-ceremoni for 7b L0 (import-enhed og skriveliste) — blok `creation-import-l0`

Grundlag: spec `docs/superpowers/specs/2026-12-01-7b-samlet-importvej-design.md` §6.1-6.2, plan
`docs/superpowers/plans/2026-12-02-7b-l0-fundament.md` (afsnittet »Designvalg«), beslutning `docs/decisions.md`
2026-12-02 (pkt. 8: skrivelistens kolonner er undtagelser med begrundelse i personsletningens katalog).
DDL: blokken `-- BEGIN creation-import-l0` … `-- END creation-import-l0` sidst i `db-migrations.sql`. Verify-enhed:
`-- BEGIN-VERIFY creation-import-l0` … `-- END-VERIFY creation-import-l0` i `db-verify.sql`. Opgraderingstest:
`tests/sql/test-creation-import-upgrade.sh <præfiks> 5219475e` (5219475e = sidste DB-commit i main efter #572, dvs. prods
SQL efter §72, sidekort #424; dens fire SQL-filer er identiske med `origin/main`s 2/12, og blokkene `datograenser-564` og
`sidekort-424` har de sha256, §71 og §72 noterer som kørt i prod).

**Hvad blokken gør (og ikke gør):** opretter tre tabeller (`private.creation_import`, `…_batch`, `…_write`), hjælpere og
tre nye `red_*` (`red_create_import`, `red_begin_import_batch`, `red_finalize_import_batch`, kun `authenticated`), to
triggere på hver katalogtabel (omkring 104): fangsten `trg_creation_import` (AFTER INSERT OR UPDATE OR DELETE, pr. række) og
TRUNCATE-afvisningen `trg_creation_import_truncate` (BEFORE TRUNCATE, pr. sætning; afviser TRUNCATE under en batch med
`IMPORT_TRUNCATE_FORBUDT`, fordi TRUNCATE ikke affyrer rækketriggere og ellers ville slippe uden om skrivelisten), den
udskudte vagt
`trg_creation_import_batch_finaliseret` (constraint-trigger, `DEFERRABLE INITIALLY DEFERRED`) på den nye
`private.creation_import_batch` og den endelige definition af `private.person_purge_undtagelser()`. Koblingen batch → import
er bundet til den transaktion, der begyndte batchen (`begin_xid`), og vagten afviser en commit med en koblet batch, der
ikke er finaliseret med `red_finalize_import_batch` (markøren `import_finaliseret`; Ruling 17). Fangsten værner mod en glemt
eller fremmed batch, ikke mod en kalder, der med vilje tømmer eller skifter `app.creation_import_batch` midt i
transaktionen; beviset mod uloggede skrivninger er den uafhængige før/efter-sammenligning (PR 2, Task 8). TRUNCATE under en
batch afvises (se ovenfor). Ingen eksisterende signatur ændres; ingen data skrives; ingen anon-grants.
`red_begin_reimport` og `red_finalize_reimport` er urørt. Uden en importkobling (`app.creation_import_batch`) gør
triggerne ingenting (WHEN-betingelsen afviser rækken hhv. sætningen), så dagens skrivninger og TRUNCATE i prod er uændrede.

**`db-rls.sql` køres ikke i prod-ceremonien.** Blokken har selv sine `REVOKE`/`GRANT` (tabellerne, de private hjælpere og
de tre `red_*`). `db-rls.sql`s L0-del (`DO $creation_import_acl$`, omkring l. 1395) er en betinget kopi af samme rettigheder
til frisk-/CI-stien og gør intet nyt i prod; hele `db-rls.sql` i en deploy ville desuden tage låse på læserne (memory »hele
db-rls i deploy låser læsere«).

**Hvorfor låsene er hele risikoen.** Blokken kører i ÉN transaktion (`psql -1`), og låse holdes til `COMMIT`.
`CREATE TRIGGER` tager `SHARE ROW EXCLUSIVE` på tabellen: det blokerer skrivere, ikke læsere. En enkelt `ALTER TABLE` eller
`DROP TRIGGER` på en eksisterende tabel (`ACCESS EXCLUSIVE`) ville derimod spærre **læserne** på det levende site på den
tabel under hele triggerloopet. Blokken er skrevet, så den ikke gør det (loopet opretter kun manglende triggere og dropper
aldrig), og det **måles** i generalprøven (trin 5). Blokken sætter `lock_timeout = '2s'` og `statement_timeout = '30s'`
(nulstilles sidst). `statement_timeout` gælder hele `DO`-loopet som ÉN sætning: de ~208 `CREATE TRIGGER` (to pr. tabel,
samme låsetype, så stadig én `ShareRowExclusiveLock` pr. tabel) skal altså nå igennem på under 30 s i prod. Prod er 25-40 gange langsommere end lokalt, og prods egen `statement_timeout` er 2 min.

**Aldrig i denne runbook:** hemmeligheder, forbindelses-URL'er, adgangskoder. `$DSN` kommer fra projektejerens
`~/.Renviron` (som ved §70). Dumps (med levende persondata) ligger uden for repo'et (`~/.private/creation-import-l0/`,
chmod 600).

## Forudsætninger

- PR 1 (`feat/7b-l0-fundament`) er grøn i CI (alle jobs) og har gennemgået Codex-, Opus- og Fable-runderne.
- **Merge sker EFTER prod-DDL** (memory »merge før prod-DDL lægger siden ned«: Vercel deployer main ~3 min efter merge, og
  alt i main kommer med). Prod-ceremonien tager desuden alt i main med: trin 2 tjekker `origin/main`.
- **Ingen redigering i Redaktionen under prøven og DDL'en** (trin 6.2-6.3). Begge holder `ShareRowExclusiveLock` på ca. 104
  tabeller til `COMMIT`/`ROLLBACK`; en redaktørskrivning imens venter eller ender i en deadlock (40P01). Projektejeren er
  eneste redaktør og holder Redaktionen lukket i vinduet.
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
git diff 5219475e origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
git log --oneline 5219475e..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```
**Diffen og loggen SKAL være TOMME.** PR 1 når først main efter DDL'en (trin 10), så alt, der står i `origin/main` siden
5219475e (prods SQL efter §72), er en fremmed DB-ændring: **stop**, vurdér den, og gentag opgraderingstesten fra prods
faktiske commit og **generalprøven** (memory »parallel DB-ændring ugyldiggør generalprøve«); `creation-import-l0` skal stadig stå
**sidst** i `db-migrations.sql`. (Grenens egne ændringer ses med `git diff origin/main -- …`, ikke her.) Tjek også i prod
(MCP, læsning), at intet nyt ændringssæt eller migration er kommet siden §72.

### 3. Dump med `age`-kopi og hash

Fra projektejerens shell (MCP kan ikke tage et dump):
```zsh
mkdir -p ~/.private/creation-import-l0 && chmod 700 ~/.private/creation-import-l0
D=~/.private/creation-import-l0/daa-prod-$(date -u +%Y%m%dT%H%M%SZ)-foer-creation-import-l0.dump
pg_dump -Fc --no-owner "$DSN" -f "$D" && chmod 600 "$D"
shasum -a 256 "$D"                           # noter sha256 i §76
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
5. SQL-testgrupperne på restoren. De ruller selv tilbage, undtagen at `finalize` slutter med to rigtige transaktioner, som
   den udskudte vagt skal afvise ved COMMIT (forventede psql-linjer `ERROR: IMPORT_BATCH_IKKE_FINALISERET`); afviser vagten
   ikke, er gruppen rød, dens fixtur står i restoren, og restoren skal kasseres:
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

**5b. Fra en ANDEN forbindelse til SAMME base (`l0_laas`)**, mens søvnen kører, tæller én forespørgsel selv bevis og fund. Først
det forventede antal triggertabeller `N`, målt på generalprøvens base fra trin 4 (blokken er kørt og committet dér; en
observatør ser ikke den ukommittede bloks triggere, så tallet kan ikke læses på `l0_laas`):
```zsh
N=$(psql -X -Atc "SELECT count(*) FROM pg_trigger WHERE tgname = 'trg_creation_import' AND NOT tgisinternal" -d l0_generalproeve)
psql -X -v n=$N -d l0_laas -f laas.sql     # observatøren SKAL forbinde til l0_laas, ellers matcher pg_class-joinet intet
```
`laas.sql`:
```sql
-- Observatør: SKAL være forbundet til samme base som blokken (l0_laas). :n = antal tabeller med trg_creation_import.
WITH b AS (SELECT pid FROM pg_stat_activity
            WHERE application_name = 'l0_laasmaaling' AND datname = current_database()
              AND state = 'active' AND query ILIKE '%pg_sleep%' AND pid <> pg_backend_pid()),
     l AS (SELECT lk.mode, n.nspname, c.relname
             FROM pg_locks lk
             JOIN b ON b.pid = lk.pid
             JOIN pg_class c ON c.oid = lk.relation
             JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE lk.locktype = 'relation' AND lk.granted
              AND lk.database = (SELECT oid FROM pg_database WHERE datname = current_database()))
SELECT (SELECT count(*) FROM b)                                              AS backends,
       count(*) FILTER (WHERE mode = 'ShareRowExclusiveLock')                AS share_row_exclusive,
       count(*) FILTER (WHERE mode = 'AccessExclusiveLock'
                          AND NOT (nspname = 'private' AND relname LIKE 'creation\_import%')
                          AND relname NOT LIKE 'pg\_%')                      AS access_exclusive_paa_eksisterende,
       :n::int                                                               AS forventet_min_sre,
       ((SELECT count(*) FROM b) = 1
        AND count(*) FILTER (WHERE mode = 'ShareRowExclusiveLock') >= :n::int
        AND count(*) FILTER (WHERE mode = 'AccessExclusiveLock'
                               AND NOT (nspname = 'private' AND relname LIKE 'creation\_import%')
                               AND relname NOT LIKE 'pg\_%') = 0)           AS bestaaet
  FROM l;
```
**Består kun hvis `bestaaet` er `t`**, dvs. alle tre krav i SAMME kørsel:
1. `backends = 1`: præcis ét aktivt backend med `application_name = 'l0_laasmaaling'` i `l0_laas` kører `pg_sleep`
   (0 betyder, at søvnen er slut, `PGAPPNAME` ikke virkede, eller observatøren står på en anden base: start om);
2. `share_row_exclusive >= N` (lokalt målt: N = 104, og 104 `ShareRowExclusiveLock` set; de to triggere pr. tabel giver
   samme låsetype på samme tabel og dermed én række i `pg_locks`; den udskudte vagts `CREATE CONSTRAINT TRIGGER` kan give én
   `ShareRowExclusiveLock` mere, på den nye `private.creation_import_batch`), så målingen beviseligt har set triggerloopets
   låse og ikke et tomt resultat;
3. `access_exclusive_paa_eksisterende = 0`: ingen `AccessExclusiveLock` på en relation, der fandtes før blokken (de tre nye
   tabeller og deres indeks, som kun blokken selv ser, og `pg_*`-relationer er undtaget).
`l.database` er bundet til observatørens base, så en lås i en anden base aldrig tælles med. `ShareRowExclusiveLock` på de
`N` tabeller er **forventet**; N og det målte antal noteres. Låsene holdes til `COMMIT`, så deres varighed er blokkens køretid.
Lokalt øvet (prod-formet base fra 65c97c27): rigtig base `1 | 104 | 0 | t`; observatør på en anden base `0 | 0 | 0 | f`; efter
commit `0 | 0 | 0 | f`; N sat for højt `f`; og en `ALTER TABLE public.source` i stedet for blokken giver
`access_exclusive_paa_eksisterende = 1`, `f`. **Genmålt 2/12 efter slutreviewet** (blokken med TRUNCATE-triggeren, sha i 5e)
på en prod-formet base fra 5219475e: N = 104 (og 104 `trg_creation_import_truncate`); rigtig base `1 | 104 | 0 | t`;
observatør på en anden base `0 | 0 | 0 | f`; efter commit `0 | 0 | 0 | f`. `DO`-loopet tog 16,9 ms lokalt (× 40 ≈ 0,7 s).

**5c. Køretid.** Notér blokkens samlede lokale køretid og `DO`-loopets (`\timing` pr. sætning, eller kør loopet alene i en
transaktion). Skaler med faktor 25-40 for prod:
- hele loopet (én sætning, `statement_timeout = '30s'`) skal ligge under 30 s i prod, dvs. lokalt under ca. 0,75 s; ligger
  det over, så stop og spørg (loopet skal evt. opdeles eller timeouten hæves ved en ny beslutning);
- samlet køretid × 40 skal ligge klart under prods `statement_timeout` på 2 min, og ventetiden på låse på skrivebelastede
  tabeller vurderes mod `lock_timeout = '2s'` (hver `CREATE TRIGGER` venter højst 2 s; én travl tabel kan altså vælte hele
  blokken, som så rulles tilbage uden skade; prøv igen senere, jf. §70).
Resultatet (antal lås-typer, 0 `AccessExclusiveLock` på eksisterende tabeller, lokal køretid, skaleret køretid) noteres i §76.

**5d. Fejlfinding:** er `backends` ikke 1, er søvnen sluttet, `application_name` ikke sat eller observatøren forbundet til en
anden base; start om (en tom eller »0 rækker«-agtig måling er aldrig en bestået måling). Kør aldrig 5a mod prod.

### 5e. Blokkens hash (noteres, og er bindende for prod-kørslen)

```zsh
awk '$0=="-- BEGIN creation-import-l0"{p=1} p{print} $0=="-- END creation-import-l0"{p=0}' db-migrations.sql | shasum -a 256
```
**Blokkens hash: `bd4f93dddaa94e170e0a5471ebd3b9b780cb771f37d233f9d843e855776284c0`** (1.111 linjer) målt 2/12 efter
slutreviewets rettelser (TRUNCATE-afvisningen `trg_creation_import_truncate`; indholds-sha'en låser også IntervalStyle og
bytea_output) og efter merge af `origin/main` (blokken står efter `datograenser-564` og `sidekort-424`). Forrige hash
`0657d1ba…eafb` (efter Codex-rettelserne, Ruling 17) gælder ikke længere. Hver
rettelse efter Codex-/Fable-runderne ændrer hashen: mål den igen på den **merge-klare gren**, og skriv den endelige her og i
§76, før prod. Afviger hashen fra den, der blev prøvet i trin 4-5, er blokken ændret siden prøven; gentag generalprøven.

### 6. Prod: forhåndstjek, prøve og DDL (kun på projektejerens ja, fra projektejerens shell)

0. `origin/main` tjekkes igen (trin 2). Mål blokkens hash (trin 5e) og sammenhold den med det prøvede.
1. **Forhåndstjek (MCP læsning):** verify-enheden alene mod prod: SKAL være rød med `VERIFY_FAILED: creation-import-l0: …`.
   Ingen af de nye objekter findes (`to_regclass('private.creation_import')` er NULL, og de tre `red_*` findes ikke). Mål ACL og
   md5 af `private.person_purge_undtagelser()` read-only, så de kan sammenlignes efter: den eneste eksisterende funktion, blokken
   ændrer (`CREATE OR REPLACE`; ACL uændret). Læs også `private.reimport_batch`'s kolonnesæt read-only
   (`string_agg(attname||':'||format_type(atttypid,atttypmod), ',' ORDER BY attname)` over `pg_attribute`, `attnum > 0`, ikke
   droppede): det SKAL være præcis verify-enhedens `v_reimport_batch` (13 kolonner). Enheden stopper i prod før blokken ved de
   manglende tabeller, så uden denne læsning ville kolonnetjekket først køre i prøven, under låsene.
   **Prod-scriptet (kontrakt, som §70):** `psql-prod.zsh` tager ikke vilkårlige psql-argumenter og bruges derfor ikke her. I
   stedet skrives et **engangsscript i jobbets tmp (ikke i repo'et)**, som projektejeren kører fra sin shell (forbindelse
   fra `~/.Renviron`, aldrig i scriptet). Scriptet skal:
   - selv udtrække blok og verify-enhed fra den merge-klare gren med awk-kommandoerne i trin 4 (ikke tage dem som argumenter);
   - have blokkens sha256 (trin 5e) **hårdkodet** og **afbryde før enhver forbindelse til prod**, hvis den udtrukne bloks hash
     afviger;
   - kræve **præcis ét** af `--proeve` eller `--jeg-mener-det` (ellers eller begge: afbryd);
   - køre i ÉN session med `ON_ERROR_STOP` og blokken i én transaktion: `--proeve` = `BEGIN;` + blok + verify-enhed +
     `ROLLBACK;`; `--jeg-mener-det` = `BEGIN;` + blok + verify-enhed + `COMMIT;` (svarende til `psql -1`);
   - sætte timeouts med `SET`/`SET LOCAL` **inde i sessionen** (blokken gør det selv), **ikke** med `PGOPTIONS` (pooleren
     ignorerer den; memory »PGOPTIONS ignoreres af pooleren«);
   - efter `COMMIT` (kun `--jeg-mener-det`) sende `NOTIFY pgrst, 'reload schema'` (tre nye RPC'er skal ses af PostgREST) og
     udskrive køretiden.
   Prøven og den rigtige kørsel er altså samme script og samme form, kun flaget skiller dem.
2. **Prøve i prod** (`--proeve`): blok + verify-enhed + `ROLLBACK`. Enheden skal give sin OK-linje inde i transaktionen. Kør
   enheden alene bagefter: den skal være rød igen; md5/ACL uændret. **Prøven har samme låseprofil som den rigtige kørsel**:
   `ShareRowExclusiveLock` på de ca. 104 tabeller, så skrivere venter, mens den står (til `ROLLBACK`). Kør den derfor i et roligt
   vindue, ikke »bare lige for at se«.
3. **DDL** (`--jeg-mener-det`): samme script, blokken alene i ÉN transaktion. Notér køretiden.
   - **Fejl og tilbagerulning:** fejler en lås (`lock_timeout` 2 s, SQLSTATE 55P03), rammer loopet `statement_timeout`
     30 s (SQLSTATE 57014), **eller** afbryder PostgreSQL transaktionen som offer for en deadlock (SQLSTATE 40P01, fx mod en
     samtidig skriver på en af katalogtabellerne), rulles hele transaktionen tilbage, og intet er ændret (verify-enheden er rød
     som før). Det samme gælder prøven i trin 6.2. **Ingen blind genkørsel:** vurdér først mod målingen i 5c (hvilken tabel ventede, hvor langt kom loopet, er prod langsommere end
     skaleret?), og kør først igen, når årsagen er afklaret, i et roligt vindue og efter projektejerens nye ja.

### 7. Efterkontrol (verify-enheden)

Verify-enheden alene (uden rollback): præcis én `NOTICE:  OK: creation-import-l0 — …`. Tjek desuden read-only:
- de tre `red_*` kan kun kaldes af `authenticated` (ikke PUBLIC, anon eller service_role);
- `trg_creation_import` og `trg_creation_import_truncate` findes præcis én gang på hver katalogtabel (verify-enhedens punkt 2);
- `trg_creation_import_batch_finaliseret` findes på `private.creation_import_batch` som `DEFERRABLE INITIALLY DEFERRED`, og
  `begin_xid` er `xid8 NOT NULL` og `import_finaliseret` `boolean NOT NULL` (verify-enhedens punkt 5);
- ingen række i `creation_import`, `…_batch` eller `…_write` (ingen data);
- en stikprøve som anon: 0 levende lækket, og et almindeligt læsekald er uændret i hastighed (fx `public_person_facts` for 50
  afdøde, 3 gentagelser, som i §70).

**7b. Skrive-overhead (på generalprøvens restore, ikke i prod).** Triggerne rammer skrivninger, ikke læsninger, så
læsekaldet ovenfor siger intet om deres pris. Mål derfor en repræsentativ masse-skrivning før og efter blokken på en
restore af dumpet fra trin 3 (en ny `l0_skriv`, så »før« er uden blokken; prod skrives der aldrig til):
```zsh
createdb l0_skriv && pg_restore --no-owner -d l0_skriv "$D" && psql -X -d l0_skriv -c 'ANALYZE'
# skriv.sql: opdaterer HVER række i public.fact (katalogtabel med mange rækker) ubetinget, rullet tilbage. faktatype
# sættes til sig selv: ingen trigger omskriver den, og fact har ingen BEFORE UPDATE-trigger på den kolonne (de to
# BEFORE-vagter, trg_polymorf_fact og trg_estate_kobling_vagt, er kun UPDATE OF subjekt_type, subjekt_id). Hver række
# skrives som ny tupelversion og passerer alle AFTER UPDATE-rækketriggere (trg_log_fact og efter blokken
# trg_creation_import med sin WHEN-betingelse).
#   \timing on
#   SELECT count(*) AS fact_raekker FROM public.fact;
#   BEGIN; UPDATE public.fact SET faktatype = faktatype; ROLLBACK;
psql -X -v ON_ERROR_STOP=1 -d l0_skriv -f skriv.sql     # 3 gange: før
psql -X -1 -v ON_ERROR_STOP=1 -d l0_skriv -f l0-blok.sql
psql -X -v ON_ERROR_STOP=1 -d l0_skriv -f skriv.sql     # 3 gange: efter
```
**Gyldig kun hvis** `UPDATE n` i hver kørsel har n > 0 og n = `fact_raekker` (ellers har sætningen ikke skrevet hele
tabellen, og målingen beviser intet). Uden `app.creation_import_batch` lægger WHEN-betingelsen ingen AFTER-hændelse i kø,
så forskellen skal ligge inden for måleusikkerheden mellem gentagelserne. Er »efter« tydeligt langsommere (mere end ca.
10 % over »før«s spredning), så stop og spørg før trin 6. n og medianerne for `UPDATE`-sætningen noteres i §76. (Ikke
`regen_person_visning`: den skriver kun, når cachen afviger, dvs. næsten ingen rækker på en frisk restore.)
Røgtestet lokalt 2/12 på personsletningens fixturskabelon (med blokken): `fact_raekker` 21, `UPDATE 21`, ROLLBACK.

### 8. `get_advisors` (security og performance)

Ingen nye fundtyper ud over det tilsigtede. De nye `private`-tabeller har RLS slået til og ingen politikker; ingen klient
kan røre dem. Nye `red_*` kaldbare af `authenticated` følger de kendte kategorier.

### 9. Ny § i `docs/database-current-state.md` (§76; §71-§75 er taget af #564, #424, #530 og #409)

Kørselstidspunkt, hvem/hvordan (projektejerens shell, flag), dump-sha256 og `age`-sha256, blokkens sha256, forhåndstjekkets
røde enhed, prøven, DDL-køretiden, lås-målingens resultat (trin 5b-5c), efterkontrollens OK-linje, `get_advisors`-udfald og
opdateret objektantal/`red_*`-liste. Derudover en post i `docs/changelog.md`. Meld vinduet lukket til de øvrige sessioner
(trin 1.3).

### 10. Merge

Først nu (DDL'en er i prod og verificeret): »ja merge« → merge PR 1. Vercel deployer main ~3 min efter; ingen
klientkode i PR 1 bruger de nye RPC'er endnu (værktøjet kommer i PR 2).

## Fortryd

Blokken har ingen data. Fortryd er kun relevant, hvis en trigger- eller katalogfejl opdages efter DDL:
- Triggerne: `DROP TRIGGER trg_creation_import ON <tabel>` og `DROP TRIGGER trg_creation_import_truncate ON <tabel>` tager
  `ACCESS EXCLUSIVE` pr. tabel og skal derfor tages i et roligt vindue, tabel for tabel (begge en tabels triggere i samme
  transaktion med `lock_timeout = '2s'`), aldrig som ét sammenhængende loop.
- Funktioner og tabeller: `DROP TABLE private.creation_import_write, private.creation_import_batch, private.creation_import`
  (fjerner også den udskudte vagt på `creation_import_batch`), derefter `DROP FUNCTION` for de tre `red_*` og de private
  hjælpere, også triggerfunktionerne `private.creation_import_batch_finaliseret()` og
  `private.creation_import_truncate_afvis()` (først når alle `trg_creation_import_truncate` er væk). `person_purge_undtagelser()` genskabes fra prods kropp, som målt
  i trin 6.1 (CREATE OR REPLACE).
  **ADVARSEL om låse:** tabellerne har fremmednøgler til eksisterende tabeller (`public.source` og `private.reimport_batch`).
  `DROP TABLE` fjerner dem og tager derfor `ACCESS EXCLUSIVE` på de **eksisterende** tabeller, også `public.source`, som sitet
  læser. Det spærrer læserne, så længe det står (til `COMMIT`). Fortrydelsen skal derfor have sin **egen låsemåling** (som trin
  5, på en restore) eller et **roligt vindue**, med `lock_timeout = '2s'`, og må ikke køres blindt.
- Fortryd skal øves lokalt på restoren og godkendes af projektejeren, før den bruges. Intet i klienterne afhænger af de nye
  objekter, så fortryd kræver ingen web-tilbagerulning.

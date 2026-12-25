# Prod-runbook for 7b L1b: blokkene `import-rygrad-l1b` (PR 2, #725) og `import-fortryd-l1b` (PR 3, #732)

Efter denne runbook kan databasen i prod modtage en ny slægt gennem importvejen (rygraden: personer, fakta, ægtefæller,
familier) og aktivere, skjule og fortryde den igen. Læserne mærker intet, før en import faktisk køres: prod har 0 importer,
og ingen klient kalder de nye funktioner endnu. Men flere eksisterende prodfunktioner ændrer adfærd straks (afsnit 6), og
de ældre DDL-fortryd-filer for steder-navneform, import-evidens og kort-perioder nægter nu (afsnit 7.3). Fejler noget efter DDL'en, og er der ingen importer, lægger en forberedt DDL-fortryd begge blokke tilbage (afsnit 7.2).

Plan: `.superpowers/sdd/2026-12-07-7b-l1b-rygrad/task-19-brief.md`. Afgørelser: `docs/superpowers/plans/7b-l1b/pr3-afgoerelser.md`
§7, §9, §15. Slutreview med måleliste: `.superpowers/sdd/2026-12-07-7b-l1b-rygrad/slutreview-fable.md`.
Skabelon: [steder-navneform-detalje](2026-12-12-steder-navneform-detalje.md).

**Aldrig i denne runbook:** hemmeligheder, forbindelses-URL'er eller persondata. Forbindelsen kommer fra projektejerens
`~/.Renviron` (som ved #609 og steder fase 4). Dumps og udskrifter ligger under `~/.private/7b-l1b/` (0700/0600).

## 0. Filer og hashes

Alt køres fra et rent checkout af det godkendte commit på `feat/7b-l1b-fortryd` (PR 3 indeholder PR 2's blok). Prod-scriptet
og generalprøven udtrækker selv blokkene med awk mellem `-- BEGIN <blok>` og `-- END <blok>`, kræver præcis ét par og
stopper **før enhver forbindelse**, hvis en SHA-256 afviger.

| Fil | Rolle | SHA-256 |
|---|---|---|
| blok `import-rygrad-l1b` (udtræk af `db-migrations.sql`, 5.190 linjer) | PR 2's DDL | `7cec394a3ec238fb0e5990472b6564113cae8330671595bbba32228d0100e1f3` |
| blok `import-fortryd-l1b` (udtræk, 4.769 linjer) | PR 3's DDL | `569834e81ce6d7c8a63fee70c0998318f97417ac768af79da0d0aaa8a15ef5bd` |
| [`2026-12-20-7b-l1b-import-foer.sql`](2026-12-20-7b-l1b-import-foer.sql) | før-måling og stopvagter (læsende) | `afca48660726db4bd1e3221a28aa65534a5774d627a753fc9dd783ee75204f35` |
| [`2026-12-20-7b-l1b-laase-rapport.sql`](2026-12-20-7b-l1b-laase-rapport.sql) | låse holdt til COMMIT (læsende) | `6090a21789bf2769fc7c7f1b25e52f03449456d48a32dbcddafd75bfdf5cf467` |
| syv verify-enheder i rækkefølge (se afsnit 5) | efterkontrol | `0b8dd780bd02ea678dee985770ea9f47f02c1da554d0ca832807312104935a50` |
| [`2026-12-20-7b-l1b-maaling.sql`](2026-12-20-7b-l1b-maaling.sql) | generalprøvens måling (kun kopi) | `13386cc61aedf578e03d48715475882ff237099c33b6a470495781cdd61640f9` |
| [`2026-12-20-7b-l1b-import-ddl-fortryd.sql`](2026-12-20-7b-l1b-import-ddl-fortryd.sql) | forberedt DDL-fortryd af begge blokke (afsnit 7.2) | `1bc6625937a3e9827d47a4ae296521f1e13ff6342d8c453debf4e8a0bae1bd9d` |
| [`2026-12-20-7b-l1b-katalog.sql`](2026-12-20-7b-l1b-katalog.sql) | katalogsnapshot til fortrydelsens paritetsprøve (kun kopi, læsende) | `6df0f8bf7075ec73fe11ddb0d0f477912b69198f50961abfb406931e4895c689` |
| [`tools/7b-l1b-ddl/gen-ddl-fortryd.py`](../../tools/7b-l1b-ddl/gen-ddl-fortryd.py) | genererer fortryd-filen fra to lokale baser | (bundet af commit) |
| [`tools/7b-l1b-ddl/koer-blok.zsh`](../../tools/7b-l1b-ddl/koer-blok.zsh) | prod-scriptet | (bundet af commit) |
| [`2026-12-20-7b-l1b-generalproeve.zsh`](2026-12-20-7b-l1b-generalproeve.zsh) | generalprøven (kun lokalt) | (bundet af commit) |

Ændres en blok eller en af filerne, ændres hashen. Så skal værdierne i `koer-blok.zsh`, generalprøven og denne tabel
opdateres i samme commit, og generalprøven gentages.

## 1. Udgangspunkt og forudsætninger

- **Prods SQL er `65725957`** (efter §97, byejendom-ejerforhold). Main har ingen ændringer i `schema.sql`,
  `db-migrations.sql`, `db-rls.sql` eller `db-verify.sql` siden (tjekket 20/12). CI's to opgraderingstest
  (`test-import-rygrad-upgrade.sh` og `test-import-fortryd-upgrade.sh`, `ci.yml` linje 948 og 951) bygger fra samme commit.
- **CI på PR 3 er grøn** (alle jobs), og de lokale PG-jobs er kørt. Prod-DDL kører aldrig før grøn CI.
- **Projektejerens ja til to foreløbige afgørelser**, før prod (pr3-afgoerelser §15 og slutreview fund 2a): kortredaktørens
  14-dagesregel i `private.kortred_7b_aaben(text,jsonb)`, og at den skrives i `docs/decisions.md`. B55/B55a/B55b, B62 og B63's
  udvidelse af personsletningens gate står også som »foreløbige, projektejeren ser dem igennem«.
- **Varsling** (decisions 2/12, pkt. 3: ingen parallelle DB-spor i 7b's ceremonivinduer): meld de øvrige sessioner, at
  vinduet er åbent fra generalprøven, til efterkontrollen i afsnit 5 er færdig. Meld det lukket bagefter.
- **Lige før generalprøven og igen lige før prod:** `git fetch` og
  `git log --oneline 65725957..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql` skal være tom, og
  `docs/database-current-state.md` i `origin/main` må ikke have et afsnit efter §97. Ellers: flet main ind, flyt
  opgraderingstestens base, beregn før-md5'erne igen (afsnit 2) og gentag generalprøven.
- **Merge sker først efter prod:** PR 2 (#725), derefter PR 3 (#732), når begge blokke er i prod og efterkontrollen er grøn.
  Vercel deployer main ca. 3 minutter efter en merge.

## 2. Før-måling (læsende, i prod)

Kør den, når projektejeren vil se tallene, og igen lige før DDL:

```sh
zsh tools/7b-l1b-ddl/koer-blok.zsh --foer
```

Scriptet kører før-filen i en `READ ONLY`-transaktion (og stopper, hvis den ikke er det: pooleren ignorerer `PGOPTIONS`).
Udskriften gemmes i `~/.private/7b-l1b/foer-<tid>.txt`.

| Måling | Fortsæt når |
|---|---|
| `L1B_TILSTAND` | `foer`: ingen af blokkenes 64 nye funktioner findes. Blandet tilstand stopper (`L1B_FOER_TILSTAND`). |
| `L1B_MD5_OK` | Alle 25 prodfunktioner, blokkene erstatter, har præcis 65725957's krop (`md5(prosrc)`), `search_path`, rettighedssæt (uden ejeren, som hedder `postgres` i prod) og SECURITY DEFINER. Rettighederne og SECURITY DEFINER er ens i alle tre tilstande, så en ekstra rettighed i prod (fx til `service_role`) stopper allerede den første kørsel. En afvigelse stopper med `L1B_FOER_MD5` og navnet: nogen har ændret funktionen i prod, og blokken ville overskrive ændringen lydløst. **Stop og afklar, kør ikke igen.** |
| `L1B_VIEW_EJER` | Notér ejeren af `private.reimport_1939_authorization`, og om det er forbindelsens rolle. DDL-fortrydelsen (afsnit 7.2) kræver det; står der `NEJ`, kan den ikke bruges uden en ny afgørelse. Ingen stop her. |
| `L1B_OPERATIONER` | 1 CHECK med 20 operationer (efter L1a). |
| `L1B_AABNE_BATCHES` | 0 (`reimport_batch` med status `open`). |
| `L1B_IMPORTER` | `ingen`. Er der rækker i `private.creation_import`, stopper filen (`L1B_FOER_IMPORT_FINDES`): `publiceret_at` efterfyldes ikke (fund 5), og projektejeren skal vælge. Prod havde 0 den 20/12. |
| `L1B_ANDRE_SESSIONER` | Notér tallet. Kun sessioner i samme database tælles (`datname = current_database()`); skjulte sessioner (`<insufficient privilege>`) stopper dog uanset database. Kører en anden session en import-, fortryd- eller sletteskrivning, stopper filen (`L1B_FOER_AKTIV_SESSION`). Vagten læser forespørgslens tekst, så en anden samtidig forespørgsel, der blot nævner navnene (fx en MCP- eller dashboardforespørgsel), udløser også stoppet: vent, til den er færdig, og kør igen. Scriptets egne målinger (`application_name` `7b-l1b-ddl`/`7b-l1b-generalproeve`) tælles ikke med. |
| `L1B_FOER_SESSIONER_USYNLIGE` | Stopper, hvis forbindelsens rolle ikke må se andre rollers sessioner (hverken superbruger eller medlem af `pg_read_all_stats`), eller hvis en session vises som `<insufficient privilege>`. Så ville sessionsvagten være blind. **Projektejeren vælger:** give rollen `pg_read_all_stats` (en DDL-beslutning) eller selv bekræfte pausen (afsnit 4.2) og få vagten ændret i en ny, hash-godkendt før-fil. Scriptet vælger ikke. |
| `L1B_ANON_OK` | 0 levende eller private personer synlige for anon. Notér `anon_synlige_personer`: det skal være det samme efter DDL. |
| Rækkeantal | Notér `change_event`, `change_set`, `reimport_event`, `narrative_publication_event` og `creation_import*` (20/12: 21.533, –, 5.932, 4.707, 0). |
| `L1B_GRAENSER` | Notér `statement_timeout` og `lock_timeout` for forbindelsens rolle (linjen står i terminalen) og rolleindstillingerne for `authenticated`, `anon` og `authenticator` (fund 6; prods rolle har 2 min). |

**De forventede før-md5'er er målt lokalt** på en base bygget som opgraderingstesten (bootstrap + `65725957`'s
`schema.sql`, `db-migrations.sql` og `db-rls.sql`) og samme base med blokkene lagt på (tilstandene `mellem` og `efter`).
Fire af dem står også i L1a's driftvagt (`db-migrations.sql`, blokken `import-evidens-l1a`) og stemmer. **Den første læsende
kørsel mod prod er den egentlige prøve af, at prod står på 65725957.**

## 3. Generalprøve på en frisk restore

Projektejeren har intet dump efter §97, så generalprøven starter med et nyt. Alt herunder sker i projektejerens eget shell;
dumpet rummer levende persondata og forlader aldrig `~/.private` (aldrig repo, aldrig en rapport, aldrig en model).

1. **Tjek forbindelsen** (viser intet hemmeligt): `grep -c '^SUPABASE_PORT=5432' ~/.Renviron` skal give `1`. Dump kræver
   Supabases *session pooler* på port 5432; transaktionspooleren (6543) kan ikke tage et `pg_dump`. Lokalt skal
   `pg_dump --version` og `pg_restore --version` være 17.x (prod er PostgreSQL 17; Homebrew 17.10 er prøvet).
2. **Dump af prod** (læsende):
   ```sh
   zsh tools/7b-l1b-ddl/koer-blok.zsh --backup
   # pg_dump 17.x · server hovedversion 17 · port 5432
   # BACKUP_OK: ~/.private/7b-l1b/daa-prod-<tid>-foer-7b-l1b.dump  <størrelse> B  sha256 <…>
   ```
   Scriptet stopper, hvis `pg_dump` er ældre end serveren, hvis porten ikke er 5432, eller hvis `pg_restore -l` ikke kan læse
   dumpet. Notér sti og SHA-256 (prodloggen). Samme dump er backuppen i afsnit 4 trin 3, hvis intet er ændret i prod imellem
   (`--foer` før og efter skal give de samme tal); ellers tages et nyt.
3. **Supabase-roller lokalt**, før restoren (som i `clause-evidence-prod-apply.md` afsnit 3.1). Mangler de, fejler dumpets
   `GRANT`-sætninger, og anon-prøven og verify-enhedernes rettighedskontroller bliver meningsløse. Opret de manglende som tomme
   `NOLOGIN`-roller (én gang pr. lokal klynge; findes de, sker intet):
   ```sh
   psql -X -d postgres -v ON_ERROR_STOP=1 -c "DO \$r\$ DECLARE r text; BEGIN
     FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role','authenticator','dashboard_user','supabase_admin',
       'supabase_auth_admin','supabase_storage_admin','supabase_realtime_admin','pgbouncer'] LOOP
       IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('CREATE ROLE %I NOLOGIN', r); END IF;
     END LOOP; END \$r\$"
   psql -X -d postgres -c "ALTER ROLE service_role BYPASSRLS"
   ```
4. **Restore til en ny lokal base**:
   ```sh
   createdb l1b_gp
   pg_restore --no-owner -d l1b_gp ~/.private/7b-l1b/daa-prod-<tid>-foer-7b-l1b.dump 2> ~/.private/7b-l1b/restore-fejl.txt
   grep -c 'error' ~/.private/7b-l1b/restore-fejl.txt
   ```
   - `--no-owner`: objekterne ejes af den lokale bruger, som generalprøven kører som, ligesom `postgres` ejer dem i prod.
   - **Ikke `--no-acl`.** Rettighederne skal med: før-filens gæsteprøve (`SET ROLE anon`) skal se præcis det, anon ser i prod,
     og verify-enhederne kontrollerer EXECUTE-rettigheder og RLS. Uden ACL'erne ville anon intet måtte, prøven ville fejle med
     `permission denied` i stedet for at måle lækage, og verify-enhederne ville være røde af den forkerte grund.
   - **Tilladte restore-fejl** er kun fejl i Supabases egne skemaer og udvidelser (`auth`, `storage`, `realtime`, `vault`/
     `supabase_vault`, `pgsodium`, `graphql`, `extensions`-udvidelser, der ikke findes lokalt). En fejl, der nævner `public.`
     eller `private.`, betyder, at restoren ikke er trofast: stop og afklar. Generalprøvens før-måling er den egentlige kontrol
     (`L1B_MD5_OK`, 20 operationer, `L1B_ANON_OK`).
5. **Generalprøven**, fra en mappe **uden for** checkoutet:
   ```sh
   zsh <checkout>/docs/runbooks/2026-12-20-7b-l1b-generalproeve.zsh l1b_gp ~/.private/7b-l1b/gp
   ```
   Den laver selv `ANALYZE`. Den laver også kopien `l1b_gp_ddlfortryd` til DDL-fortrydens prøve (trin 7b nedenfor) og lader
   den stå. Begge baser rummer prod-data: slet dem med `dropdb`, når tallene er noteret (mål og bekræft først).

Prøvet lokalt 20/12 med en syntetisk base (fra `65725957`), dumpet med `pg_dump -Fc` og restoret med `--no-owner` uden
`--no-acl`: 0 restore-fejl, og generalprøven var grøn. Med et rigtigt Supabase-dump kan kun projektejerens kørsel vise,
hvilke Supabase-skemaer der giver restore-fejl.

Scriptet nægter alt andet end en lokal unix-socket og stopper, hvis prods projekt-id står i miljøet. Det committer begge
blokke i `<base>` (brug en ny kopi til hver prøve) og gør præcis det, prod-scriptet gør, plus målinger:

1. `ANALYZE` (en restore har ingen planner-statistik).
2. Før-målingen læsende: tilstand `foer`.
3. PR 2's blok: `psql -X -1 -v ON_ERROR_STOP=1 -v forvent=foer -f <før> -c '\timing on' -f <blok> -f <låserapport>`.
   Tid, største enkeltsætning og de relationer, transaktionen holder til COMMIT.
4. Verify-enheden `import-rygrad-l1b`.
5. PR 3's blok på samme måde med `-v forvent=mellem`.
6. Før-målingen igen: tilstand `efter`, 34 operationer.
7. De syv verify-enheder (afsnit 5).
7b. **DDL-fortryd på en ny kopi** `<base>_ddlfortryd` (`createdb -T`): fortryd-filen i én transaktion med før-filen
   (`forvent=efter`) og låserapporten, som prod-scriptets `fortryd-ddl --jeg-mener-det`. Derefter skal før-målingen give
   tilstand `foer` med 65725957's md5'er, katalogsnapshottet (`2026-12-20-7b-l1b-katalog.sql`) være **identisk** med
   snapshottet fra trin 2 (før blokkene), og en anden kørsel skal afvises.
8. Målingen af overgangene på en opdigtet import (testfixturerne, negative id'er, rulles tilbage) og vinduesopslagets
   `EXPLAIN (ANALYZE)` (`tests/sql/import-kontrol/vindue-explain.sql`, 1,2 mio. syntetiske hændelser, rulles tilbage; tager
   ca. 3 minutter).

Resuméet (`<udmappe>/00-resume.txt`) har kun tider, tilstande, tællinger og OK-linjer.

**Lokalt resultat 20/12** (syntetisk base fra `65725957`, ingen prod-data, `t19p_gp`): `GENERALPROEVE_OK`.

| Måling | Lokalt | Grænse |
|---|---|---|
| PR 2: før-måling + blok + rapport | 86-122 ms; blokkens sætninger i alt ca. 20-37 ms, største 6 ms | — |
| PR 2: ACCESS EXCLUSIVE til COMMIT | 7 private tabeller: `creation_import`, `_disposition`, `_godkendelse`, `_udskudt`, `reimport_authorization`, `reimport_1939_authorization`, `reimport_event` | ingen public-tabel |
| PR 2: andre låse til COMMIT | SHARE ROW EXCLUSIVE på **`public.person`, `public.family`**, `private.interpretation` og fire `creation_import*`; SHARE på tre `creation_import*`; ingen advisory-lås | spærrer skrivere (ikke læsere) på person og family i ca. 100 ms |
| PR 3: før-måling + blok + rapport | 89-90 ms; sætninger ca. 20 ms, største 6 ms | — |
| PR 3: ACCESS EXCLUSIVE til COMMIT | 7 private tabeller: `creation_import`, `_batch`, `_fortrydelse`, `_fortrydelse_raekke`, `_slettetilladelse`, `_udskudt`, `reimport_event` | ingen public-tabel |
| PR 3: andre låse til COMMIT | SHARE ROW EXCLUSIVE på `private.reimport_batch` og fire `creation_import*`; SHARE på tre `creation_import*`; ingen advisory-lås | ingen public-tabel |
| Verify-enhederne | 7 af 7 OK | — |
| Aktivér / skjul / fortryd (change_set ACCESS EXCLUSIVE) | 52 / 39 / 353 ms (5 personer, 1.238 skrivelisterækker, 60 rækkekopier) | — |
| Preview | 117 ms | — |
| `import_vindue_vurder`, 1,2 mio. hændelser efter importen (værste tilfælde) | 92,7 s (lineært, ca. 77 µs pr. hændelse); i genkørslerne 20/12 107 s, 161 s (load ca. 14) og 469 s (load ca. 35), samme plan: tiden følger maskinens last og ligger tæt på eller over grænsen | 2 min |
| Samme, 100 sæt efter importen | 131 ms | — |
| DDL-fortryd på en ny kopi (trin 7b) | 109 ms i alt med før-målingen, sætningerne 30 ms, største 4 ms; ACCESS EXCLUSIVE på 16 tabeller fra én `LOCK TABLE`, også **`public.person`/`public.family`**: læsere i kø 58 ms fra LOCK til slutkontrollen (+ låserapport og COMMIT); katalog identisk med før blokkene (3.724 objekter); anden kørsel afvist | — |

**På prod-kopien:** skriv tallene ind i prodloggen og sammenhold dem med grænserne:
- Blokkenes ACCESS EXCLUSIVE ligger kun på private tabeller, som læserne ikke rører. Gæsternes kald står derfor ikke i kø
  bag DDL'en. PR 2 spærrer dog **skrivninger** på `person` og `family` (SHARE ROW EXCLUSIVE, fordi nye tabeller får fremmednøgler til dem) i
  blokkens ca. 100 ms; en redaktørskrivning venter så lidt, og en åben redaktørtransaktion på dem kan omvendt give `55P03`
  (afsnit 4). Låserapporten i deploy-udskriften navngiver alle relationer pr. låsetype (undtagen ren læsning) og alle
  andre låse. Er en blok over 1 sekund på kopien, så forelæg tallet, før prod.
- Vinduesopslaget er lineært i antallet af hændelser efter importens start (kendt rest fra B60). Med prods 21.533
  hændelser i alt svarer det til højst ca. 1,7 s, selv hvis alle lå efter importen. Det kører under change_set-låsen i
  fortrydelsen; ved ca. 1,5 mio. hændelser efter en import ville det ramme prods 2 minutter.
- `get_advisors` kan ikke køres på en lokal kopi; det sker i prod (afsnit 5). Verify-enhederne dækker det, en kopi kan
  vise: SECURITY DEFINER, fast `search_path`, EXECUTE kun til de rigtige roller, RLS og ingen klientgrants på de nye tabeller.

**Valgfri samtidighedsprøve** (som i skabelonen): kør PR 2's deploykommando på en ny kopi, mens en anden session har en åben
transaktion med `LOCK TABLE private.creation_import IN ACCESS SHARE MODE`. Forvent `55P03` efter ca. 2 sekunder
(`lock_timeout`), ingen ændringer, og at kommandoen lykkes efter den andens COMMIT. Prøvet lokalt 20/12: afvist efter 3 s,
ingen af blokkens funktioner fandtes bagefter.

## 4. Prod i projektejerens eget shell

1. Projektejeren giver ja til det commit og de hashes, generalprøven brugte, herunder DDL-fortrydens (afsnit 7.2; valg (b) 20/12, generalprøvens trin 7b skal være grønt).
   Har prod-kataloget eller main flyttet sig siden (afsnit 1), gentages generalprøven.
2. **Pause:** ingen redigering i Redaktionen, ingen import, ingen personsletning og ingen fortryd fra før-målingen til
   efterkontrollen. Overgangene og personsletningen tager låse i modsat rækkefølge (slutreview fund 9), og
   før-målingen stopper, hvis en sådan skrivning kører.
3. **Frisk backup:**
   ```sh
   zsh tools/7b-l1b-ddl/koer-blok.zsh --backup      # BACKUP_OK: <fil> <størrelse> sha256 <…>
   ```
   Notér stien og SHA-256 til prodloggen.
4. **Før-måling** (afsnit 2) og tørløb af PR 2's blok (ingen forbindelse; viser commit, hashes og kommandoen):
   ```sh
   zsh tools/7b-l1b-ddl/koer-blok.zsh --foer
   zsh tools/7b-l1b-ddl/koer-blok.zsh rygrad        # TOERLOEB_OK
   ```
5. **PR 2's blok:**
   ```sh
   zsh tools/7b-l1b-ddl/koer-blok.zsh rygrad --jeg-mener-det
   ```
   Kører før-filen med `forvent=foer`, blokken (med `\timing`) og låserapporten i ÉN transaktion
   (`psql -X -1 -v ON_ERROR_STOP=1`). Blokken sætter selv `SET LOCAL lock_timeout = '2s'` og `statement_timeout = '30s'`
   som første sætninger og nulstiller dem lige før END; `SET LOCAL` virker kun, fordi alt er én transaktion. Efter COMMIT
   sender scriptet `NOTIFY pgrst, 'reload schema'` (blokkene gør det ikke selv) og kører verify-enheden
   `import-rygrad-l1b`. Forvent `DEPLOY_OK: rygrad`.
6. **PR 3's blok** (tørløb først):
   ```sh
   zsh tools/7b-l1b-ddl/koer-blok.zsh fortryd
   zsh tools/7b-l1b-ddl/koer-blok.zsh fortryd --jeg-mener-det
   ```
   Samme form med `forvent=mellem`: køres den før PR 2's blok, eller er PR 2's krop ændret, stopper før-filen. Efter
   COMMIT: `NOTIFY pgrst` og hele efterkontrollen. Forvent `DEPLOY_OK: begge blokke er i prod`.

**Fejl under en blok:**
- `55P03` (`lock_timeout`), `57014` (`statement_timeout`) eller `40P01` (deadlock): transaktionen er rullet tilbage, intet
  er ændret. Find låseholderen, vent, og kør samme kommando igen. Forespørgslen er generisk: den viser alle andre
  sessioners låse på relationer i `public`/`private` (undtagen ren læsning, `AccessShareLock`, som kun spærrer for blokkenes
  ACCESS EXCLUSIVE på private tabeller og derfor også vises for dem) og alle advisory-låse. Blokkene venter på mere end de
  tabeller, de opretter: PR 2 tager SHARE ROW EXCLUSIVE på `public.person`, `public.family` og `private.interpretation`
  (afsnit 3), så en åben redaktørtransaktion på en person kan give `55P03`.
  ```sql
  SELECT a.pid, a.usename, a.application_name, a.state, l.locktype, l.mode,
         coalesce(l.relation::regclass::text, format('advisory %s/%s', l.classid, l.objid)) AS hvad,
         round(extract(epoch FROM clock_timestamp() - a.xact_start)) AS sek_i_transaktion
    FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid
   WHERE l.granted AND a.pid <> pg_backend_pid()
     AND (l.locktype = 'advisory'
          OR (l.locktype = 'relation'
              AND l.relation IN (SELECT c.oid FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                                  WHERE n.nspname IN ('public', 'private'))
              AND (l.mode <> 'AccessShareLock'
                   OR l.relation IN (SELECT c.oid FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                                      WHERE n.nspname = 'private'))))
   ORDER BY a.xact_start, a.pid;
  ```
  Under ventetiden viser `SELECT pid, pg_blocking_pids(pid) FROM pg_stat_activity WHERE application_name = '7b-l1b-ddl'`
  præcis hvem deploy-sessionen venter på (scriptet sætter `PGAPPNAME=7b-l1b-ddl`).
- En af før-filens stopkoder (`L1B_FOER_*`): intet er ændret. **Kør ikke igen**, før årsagen er afklaret.
- **Mistet forbindelse** (scriptet siger `UDFALD UKENDT — kør --foer for at se tilstanden`; det genkender `FATAL`, »connection
  to server was lost«, »server closed the connection« og psql's exit 2): ryger forbindelsen under selve COMMIT, kan blokken
  være committet eller ej. Kør `zsh tools/7b-l1b-ddl/koer-blok.zsh --foer`. `L1B_TILSTAND` siger, hvor prod står (`foer`,
  `mellem` eller `efter`); en blok er enten helt med eller slet ikke. Står tilstanden til den nye, så send
  `NOTIFY pgrst, 'reload schema'` og kør efterkontrollen; ellers kør samme kommando igen. En forkert genkørsel er ufarlig:
  `forvent`-vagten stopper den.

**Mellemtilstanden** (PR 2's blok er committet, PR 3's endnu ikke, fx efter `55P03`): prod er konsistent. Importens
rygrad-writere findes, men kan kun bruges med en importautorisation, som kun `service_role` kan udstede, og ingen
import findes. Verify-enhederne i den tilstand (prøvet lokalt): `import-rygrad-l1b`, `creation-import-l0`, steder- og
kortredaktør-enhederne er grønne; `import-evidens-l1a` og `import-fortryd-l1b` er **røde, som forventet** (L1a-enheden i
grenen pinner PR 3's endelige kroppe, og PR 3's funktioner mangler). Kør PR 3's blok, når låsen er fri. Merge ingen af
PR'erne i mellemtilstanden.

## 5. Efterkontrol

```sh
zsh tools/7b-l1b-ddl/koer-blok.zsh --efter          # EFTER_OK
```

Kører før-filen læsende (skal give tilstand `efter`, 34 operationer, `L1B_ANON_OK` og samme `anon_synlige_personer` som
før) og hver af de syv verify-enheder i sin egen `READ ONLY`-transaktion. **Kun før-filen og blokkenes to enheder afgør
resultatet.** De fem naboenheder er information: blokkene er allerede committet, når de køres, og en af dem kan være rød i
prod af en ældre grund. En rød naboenhed giver `EFTER_OK (men en naboenhed er rød …)` og skal afklares før merge.
I generalprøven er alle syv afgørende.

| Enhed | Hvorfor |
|---|---|
| `import-rygrad-l1b`, `import-fortryd-l1b` | blokkenes egne: kroppe, SECURITY DEFINER, `search_path`, EXECUTE, tabeller, triggere |
| `import-evidens-l1a` | pinner de endelige kroppe af `validate_reimport_authorization_payload`, `red_finalize_reimport` og `red_reimport_batch_result`, som PR 3 ændrer |
| `creation-import-l0` | katalogvagten: de nye tabeller er klassificeret og har importtriggeren og TRUNCATE-vagten |
| `kortredaktoer-602`, `steder-kontekst`, `steder-navneform` | naboblokke til `kortred_7b_aaben` og personsletningens funktioner |

Kun enheder, ikke hele `db-verify.sql`: hele filen stopper på kendte prod-afvigelser, der ikke kommer fra repoet
(skabelonens begrundelse). `byejendom-ejerforhold`-enheden skriver (rulles tilbage) og er ikke med, fordi efterkontrollen
er læsende. Alle syv er grønne efter begge blokke på den lokale base fra 65725957.

Derefter:
1. **Supabase `get_advisors`** for `security` og `performance`. Forvent kun de kendte kategorier for nye `red_*`, der kan
   kaldes af `authenticated` (`authenticated_security_definer_function_executable`), og intet anon-fund. De nye tabeller
   har RLS uden politikker og ingen klientgrants.
2. Kontrollér i Supabase-loggen, at PostgREST har genindlæst skemaet (ellers send `NOTIFY pgrst, 'reload schema'` igen).
3. **Ny § i `docs/database-current-state.md` (§98)** og en post i `docs/changelog.md`: tidspunkt, commit, blokkenes og
   filernes hashes, backupens sti og SHA-256, før-målingens tal, tiderne for begge blokke og låserapporten,
   efterkontrollens OK-linjer, `get_advisors`-udfald, og at blokken `import-evidens-l1a` i repoet nu afviger fra den, der
   blev kørt i prod (driftvagten og ACL-listen fik L1b-linjer; ingen genkørsel nødvendig, slutreview »Prod-blokke urørte«).
4. Meld vinduet lukket til de øvrige sessioner.
5. Merge PR 2 (#725), derefter PR 3 (#732).

## 6. Hvad blokkene ændrer for brugerne med det samme

Ingen import findes, så de nye writere og overgangene står stille. Men disse prodfunktioner får ny krop og ny adfærd ved
COMMIT:

- `red_publicer_udgave` og `red_publicer_personer` springer en imports personer over, til importen er aktiveret (B57).
  Uden importer er resultatet bit-identisk (testet).
- `red_slet_person_helt` og dens preview: tager `daa-fortryd-slet` delt (B52b). »Slet helt« venter på en igangværende
  fortrydelse og afvises med `55P03` efter 5 sekunder; redaktøren prøver igen. Gaten accepterer et id uden personrække, når
  det har spor i fortrydelsens kopier eller historikken (B63), og må slette importens egne promotions (B55a/B55b).
- `red_fortryd_change_set` tager samme_som-advisory'en før change_set-låsen (B52a) og afviser at fortryde en imports egne
  change_sets.
- `private.kortred_7b_aaben(text,jsonb)`: kortredaktørens lås på en imports steder slipper 14 dage efter aktivering
  (foreløbig afgørelse, kræver projektejerens ja). Gælder kun importer, der aktiveres efter DDL'en.
- `reject_evidence_mutation` og `reject_narrative_publication_event_mutation` får en DELETE-gren, der kun åbner for en
  importfortrydelses egen slettetilladelse i samme transaktion.
- `person_purge_*`-katalogerne, `creation_import_tabelklasse`/`_projektion` og `red_begin_import_batch` (L0) kender de nye
  tabeller og kørselsnummeret.

## 7. Tilbagerulning og DDL-fortryd

### 7.1 Inden COMMIT

Alt er én transaktion pr. blok. Enhver fejl (stopvagt, lås, timeout, deadlock, mistet forbindelse før COMMIT) ruller hele
blokken tilbage. Blokkene ændrer ingen eksisterende rækker. De tilføjer kolonner (NULL eller standardværdi), og PR 2 og PR 3
skifter hver `reimport_event`'s operations-CHECK, som gennemløber tabellens rækker (5.932 den 20/12) under ACCESS EXCLUSIVE
(slutreview fund 12; tabellen er privat, læserne rører den ikke).

### 7.2 Efter COMMIT: den forberedte DDL-fortryd

**Projektejerens valg (review-fund 6) er (b), 20/12:** der er en forberedt DDL-fortryd,
[`2026-12-20-7b-l1b-import-ddl-fortryd.sql`](2026-12-20-7b-l1b-import-ddl-fortryd.sql), hash-bundet i prod-scriptet og prøvet
i generalprøven (afsnit 3, trin 7b). Den bringer prod tilbage til `65725957`'s katalog for alt, de to blokke rører, i én
transaktion:

```sh
zsh tools/7b-l1b-ddl/koer-blok.zsh fortryd-ddl                    # TOERLOEB_OK, ingen forbindelse
zsh tools/7b-l1b-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    # DEPLOY_OK: fortryd-ddl … tilstand foer
```

- **Kun fra tilstand efter.** Er kun PR 2 lagt på (mellemtilstand), stopper den med `L1B_DDL_FORTRYD_TILSTAND`. Der er ingen
  forberedt fortryd for mellemtilstanden: læg PR 3 på og kør så `fortryd-ddl`, eller ret fremad.
- **Rækkefølge:** transaktionskontrol (`L1B_DDL_FORTRYD_TRANSAKTION`, hvis filen køres uden `psql -1`) → `SET LOCAL search_path
  = pg_catalog, public` og tidsgrænser → fortryd/slet-låsen `daa-fortryd-slet` **eksklusivt** (fortrydelser, sletninger og importer
  tager den delt først, samme rækkefølge som B52b) → **én** `LOCK TABLE … IN ACCESS EXCLUSIVE MODE` af alle 16 berørte tabeller
  (`public.family`, `public.person`, `private.interpretation`, `reimport_batch`, `reimport_event`, `reimport_authorization`,
  viewet `reimport_1939_authorization`, `creation_import`, `_batch`, `_write` og de seks nye) → vagterne → ændringerne →
  slutkontrol. Vagterne kører altså under låsene: en skrivning, der committer, mens fortrydelsen venter, ses af datavagten.
- **Hvad den gør:** lægger de 25 erstattede funktioners kroppe fra `65725957` tilbage (`CREATE OR REPLACE`, som også sætter
  SECURITY DEFINER og `search_path`) og derefter `65725957`'s rettighedssæt, hvor det afviger. Den sætter `reimport_event`'s
  operations-CHECK tilbage til 20 operationer, genskaber viewet `private.reimport_1939_authorization` med samme ejer og
  rettigheder og fjerner `reimport_authorization.import_metadata`/`manifest_text_sha256`. Den dropper de seks nye tabeller
  (`creation_import_disposition`, `_fortrydelse_raekke`, `_fortrydelse`, `_godkendelse`, `_slettetilladelse`, `_udskudt`),
  kolonnerne `creation_import.koersel`/`publiceret_at` og `creation_import_batch.koersel` og de 64 nye funktioner. Intet med
  `CASCADE`.
- **Fail-closed (intet ændret):** før-filen kører først med `forvent=efter` (begge blokke, kroppe, rettigheder, ingen aktiv
  sletning/fortrydelse, anon-prøven). Fortryd-filen stopper derefter med:
  - `L1B_DDL_FORTRYD_TRANSAKTION`: ikke i én transaktion;
  - `L1B_DDL_FORTRYD_TILSTAND`: blokkene er ikke begge i basen (anden kørsel, mellemtilstand);
  - `L1B_DDL_FORTRYD_DRIFT`: en af de 89 funktioner afviger fra blokkenes i krop, `search_path`, rettighedssæt, SECURITY DEFINER,
    kommentar eller ejer (skal være forbindelsens rolle), eller viewet, CHECK'en eller **afhængighederne** af det, der droppes,
    afviger (143 objekter: et indeks, en constraint, et view eller en trigger, der er kommet til efter DDL'en, ville ellers
    forsvinde lydløst med `DROP COLUMN`). Nogen har ændret noget efter DDL'en: stop og afklar;
  - `L1B_DDL_FORTRYD_DATA`: rækker i `creation_import`, `creation_import_batch`, `creation_import_write` eller en ny tabel,
    udfyldte nye kolonner i `reimport_authorization` eller en `reimport_event` med en ny operation. En import har skrevet, og
    fortrydelsen ville slette data;
  - `L1B_DDL_FORTRYD_ACL`/`_SLUT`: viewets ejer/rettigheder eller slutkontrollen (de 25 som `65725957` i krop, `search_path`,
    rettigheder, SECURITY DEFINER og kommentar; ingen af blokkenes objekter tilbage).
  Bagefter skal før-målingen give tilstand `foer` med `65725957`'s værdier; ellers stopper scriptet.
- **Låse og læsere:** fra `LOCK TABLE` til COMMIT står **gæsternes læsninger af `public.person` og `public.family` i kø**
  (ACCESS EXCLUSIVE; fremmednøglerne fra de droppede tabeller kræver det, det kan ikke undgås). Slutkontrollen melder
  `tabellerne låst N ms indtil nu`; derefter kommer kun låserapporten og COMMIT. Lokalt ca. 60 ms (generalprøvens trin 7b
  skriver tallet). `lock_timeout` er 2 s for den samlede `LOCK TABLE`; venter den længere, ruller alt tilbage (55P03), og man
  prøver igen.
- **Når importer er kørt,** nægter den (datavagten). Så er vejen fremad-rettelse: en ny navngiven blok gennem samme ceremoni.
  Restore af backuppen sletter alt, der er skrevet i prod efter backuppen, og er kun sidste udvej.
- **Bevis lokalt (20/12, efter Opus-review):** begge blokke → fortryd → katalogsnapshot og `pg_dump --schema-only` af
  public/private er identiske med basen fra `65725957` (0 afvigelser). Fortrydelsen nægtede, og kataloget var uændret:
  - kapløb: en række indsat i `creation_import_slettetilladelse` og committet, mens fortrydelsen ventede på låsen →
    `L1B_DDL_FORTRYD_DATA`, rækken bevaret;
  - ekstra rettighed (`service_role` på `red_fortryd_change_set`, `authenticated` på `kortred_7b_aaben`) eller anon EXECUTE på
    `red_publicer_udgave` efter DDL'en, SECURITY INVOKER på `person_purge_tilladt`, en kommentar på `red_publicer_udgave`, et
    indeks på `creation_import(koersel)` og et view på en ny tabel → `L1B_DDL_FORTRYD_DRIFT`;
  - samme ekstra rettigheder **før** blokkene → før-filen stopper med `L1B_FOER_MD5`;
  - ændret krop i en ny og en erstattet funktion → `DRIFT`; rækker i `creation_import`/`_slettetilladelse` → `DATA`;
  - uden `psql -1` → `TRANSAKTION`; mellemtilstand og anden kørsel → `TILSTAND`;
  - en rolle med `private` først i søgestien: fortrydelsen virker uændret.
  Rettighedstrinnet alene lagde en fjernet `authenticated`-EXECUTE tilbage. Blokkene kunne lægges på igen bagefter.
- **Fortryd-filen er genereret** af `tools/7b-l1b-ddl/gen-ddl-fortryd.py` fra to lokale, syntetiske baser (bygget fra
  `65725957`, og samme base med begge blokke). Ændres en blok, skal filen genereres igen, og dens SHA-256 opdateres i
  `koer-blok.zsh`, generalprøven og tabellen i afsnit 0. Generatoren asserter, at blokkenes øvrige DDL (tabeller, kolonner,
  constraints, indeks, triggere, politikker) er præcis det, filen fjerner, og afleder låselisten og afhængighedslisten af baserne.

### 7.3 Ældre DDL-fortryd-filer, der rammer de samme funktioner

Prøvet 20/12: hver fil kørt i én transaktion mod en lokal base med begge L1b-blokke.

| Fil | Rører | Efter L1b-DDL |
|---|---|---|
| `2026-12-10-steder-navneform-ddl-fortryd.sql` | `kortred_7b_aaben`, `red_fortryd_change_set`, `red_slet_person_helt`, `person_purge_*`, `creation_import_tabelklasse` | **Nægter** (`STEDER_NAVNEFORM_FORTRYD_DRIFT`, md5-driftvagt). Korrekt adfærd (slutreview fund 2c). |
| `2026-12-12-steder-navneform-detalje-ddl-fortryd.sql` | `red_fortryd_change_set`, `person_purge_undtagelser` | **Forældet, nægter nu** (`STEDER_NAVNEFORM_DETALJE_FORTRYD_FORAELDET`). Filen havde ingen md5-driftvagt og lagde 7e712234's kroppe oven på L1b's (prøvet før rettelsen). Den nye vagt øverst stopper, når PR 2's `kraev_egen_person`, PR 3's `import_fortryd_beregn` eller kolonnen `creation_import.koersel` findes. Første linje er nu `\set ON_ERROR_STOP on`, så vagten også stopper en kørsel uden `-1`/`ON_ERROR_STOP` (prøvet: `psql -f` alene stopper, `red_fortryd_change_set` uændret). Efter L1b's DDL-fortryd virker filen igen. `test-steder-navneform-detalje-upgrade.sh` er grøn (kørt på 14e80e01's træ med den nye fil). |
| `2026-12-04-import-evidens-l1a-fortryd.sql` | `validate_reimport_*`, `red_finalize_reimport`, `red_reimport_batch_result` | Nægter (`IMPORT_EVIDENS_FORTRYD_DRIFT`). |
| `2026-12-02-kort-spor3-perioder-fortryd.sql` | `person_purge_undtagelser`, `creation_import_projektion` | Nægter (`KORT_PERIODER_FORTRYD_DRIFT`). |
| `2026-12-07-kortredaktoer-602-ddl-fortryd.sql` | dropper `kortred_7b_aaben(text,bigint)` og kortredaktørens RPC'er | Kører, men rører ingen af L1b's 89 funktioner (L1b ændrer jsonb-varianten, som ikke kalder bigint-varianten). |
| `2026-12-08-steder-kontekst-ddl-fortryd.sql`, `2026-12-03-kort-spor2-ddl-fortryd.sql` | egne funktioner | Kører, rører ingen af L1b's objekter. |

## 8. Blokken `import-l1b-rester`: udrulning, tilbagerulning og kendte rester

Blokken er **i prod siden 2026-12-22** (`docs/database-current-state.md` §108); trin 1-7 nedenfor er kørt og skal ikke køres igen. Det, der gælder nu, er 8.4 (ja før importstart), 8.5 (tilbagerulning), 8.6 og 8.7 (importstart).
Den ændrer 21 funktioner, tilføjer tre private funktioner og fire indeks og rører ingen data. Læsere mærker intet. I Redaktionen kan et »Gem«
stå i cirka 10 sekunder eller fejle på sin tidsgrænse, mens blokken kører, fordi `change_event` er låst for skrivning, mens indekset bygges (8,9-9,2 s på generalprøvens kopi, 5,9 s i prod 22/12).

### 8.1 Hvad der skal være på plads

- CI på PR #787 er grøn, og du står i et rent checkout af netop det godkendte commit.
- Ingen andre ændrer databasen imens (heller ikke en anden session), og importkæden står stille.
- Prods SQL er main `8da9bdbb` (§106, blokken `person-navn-i-log`). Denne kommando skal svare med ingenting; skriver den noget, så stop. (Ved udrulningen 22/12 viste den #831, §107.
  Det blev bevidst accepteret, fordi generalprøven kørte på en kopi, der allerede havde §107's funktioner.)

  ```sh
  git fetch origin main && git log --oneline 8da9bdbbace2cba9d2b745d4d4bca4aed9594e56..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
  ```

Alt køres med ét script, både i generalprøven og i prod: `tools/7b-l1b-rester-ddl/koer-blok.zsh`. Målet skal skrives hver gang (`prod` eller `lokal:<database>`); der er
ingen standardværdi, så et glemt ord rammer aldrig en server. Scriptet viser kun tal, OK-linjer og koder. **Send aldrig filerne i `~/.private/7b-l1b-rester/` til nogen eller
ind i en chat**; de kan rumme oplysninger om nulevende.

Blokkens udtræk (præcis ét par `-- BEGIN import-l1b-rester` / `-- END import-l1b-rester` i `db-migrations.sql`, 2.648 linjer) har SHA-256
  `dca10dcb529e273078b7d5ac83f0de1c3c0aa086abff7662ec58c8f9d5ee72ea`.
Scriptet kontrollerer den og de tre andre filers sum, før det opretter en forbindelse.
Før-kontrollen og DDL-fortryd nævner i deres kommentarer `af705c35` (§105). Det er stadig rigtigt: §106 tilføjede kun en ny funktion, og §107 ændrede tre synlighedsfunktioner; blokken rører ingen af dem, og teksterne er bevidst uændrede, så generalprøven gælder.

### 8.2 Udrulning, trin for trin

Kør ét trin ad gangen, og gå kun videre, når linjen i højre kolonne står der. Står der `STOP`, så gå til 8.3.

| Trin | Kommando | Skal slutte med |
|---|---|---|
| 1. Tørløb uden forbindelse | `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh` | `OK toerloeb`; `checkout` er PR'ens seneste commit |
| 2. Backup af prod (læser kun) | `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh prod --backup` | `OK backup: <fil>`. Notér også `OK backup_sha256` |
| 3. Generalprøve på en ny lokal kopi (rører ikke prod) | `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh lokal:ny --generalproeve <fil>` | `OK generalproeve`. Sidste linje er kommandoen, der sletter kopien |
| 4. Slet kopien, når generalprøven er læst | `dropdb l1br_gp_<tid>` (scriptet skriver navnet) | ingen fejl |
| 5. Før-kontrol i prod (læser kun) | `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh prod --foer` | `OK foer` og `OK backup_passer`. Står der `BEMÆRK L1BR_NYE_DATA`, så gentag trin 2; trin 3 behøver ikke gentages |
| 6. Blokken i prod | `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh prod --jeg-mener-det` | `OK udrulning` |
| 7. Efterkontrol i prod (ændrer intet) | `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh prod --efter` | `OK efter` |
| 8. Aflevér | Vis linjerne fra trin 2, 3, 6 og 7 | Current-state (§108) og changelog skrives, og først derefter merges PR'en |

- **Trin 3** indlæser backuppen i en ny database på din maskine og kører før-kontrol, blok, verify, tilbagerulning, blok og verify. Den stopper selv, hvis blokken tager over 10
  sekunder på kopien, eller hvis andre tabeller end de ventede bliver låst. Kræver en lokal PostgreSQL med rollerne `anon`, `authenticated`, `service_role` og `postgres` og 2 GB fri disk.
- **Trin 6: gem ikke i Redaktionen imens**, hverken på web eller mobil, og luk åbne redigeringer først. Blokken tog 8,9 og 9,2 s på kopien, og så længe er `change_event` låst for skrivning: et »Gem«
  kan stå i cirka 10 sekunder eller fejle på sin tidsgrænse. Fejler det, er det ikke gemt; gem igen, når trin 7 er grønt.
  Trinnet kører før-kontrollen, blokken og verify-enheden i én transaktion. Fejler en af dem, er intet ændret. Verify fanger det, før-kontrollen ikke ser: en ændret EXECUTE-rettighed
  (bl.a. på `private.write_relation_persona`) og et forkert indeks med det forventede navn. Ingen af dem ser en ændret funktionsejer.
- **Trin 7** laver en midlertidig tabel for at sammenligne indeksudtrykket og kan derfor ikke køre skrivebeskyttet; transaktionen rulles altid tilbage.
- `koer-blok.zsh` for selve L1b (`tools/7b-l1b-ddl/`) må ikke bruges til denne blok (se 8.6).

### 8.3 Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `L1BR_RULLET_TILBAGE` med `FEJL SQLSTATE 55P03` | Nogen gemte eller fortrød noget lige da, så blokken fik ikke sin lås inden for 2 sekunder. **Intet er ændret** | Vent et minut, og kør samme trin igen. Sker det tre gange, så stop og spørg |
| `L1BR_UDFALD_UKENDT` | Forbindelsen røg, eller du afbrød. Vi ved ikke, om ændringen nåede frem | Kør **ikke** trin 6 igen endnu. Kør trin 5: `OK foer` = den nåede ikke frem, kør trin 6 igen. `L1B_RESTER_FOER_FINDES` = den nåede frem, kør trin 7. Er trin 7 rød, så stop og spørg |
| `L1B_RESTER_FOER_FINDES` | Blokken ligger der allerede | Kør trin 7 |
| `L1B_RESTER_FOER_KROP` | En funktion i prod er ikke den, blokken forventer. Intet er ændret | Stop, og vis linjerne |
| `L1B_RESTER_FOER_GATE` | Importkæden har registreret en kandidatkørsel uden blokken. Intet er ændret | Stop, og vis linjerne |
| `L1BR_RULLET_TILBAGE` med en anden `FEJL` (også `VERIFY_FAILED`) | Intet er ændret | Stop, og vis linjerne |
| `L1BR_OK_MANGLER` | Ændringen er lagt på, men kontrollen svarede ikke | Kør trin 7 |
| `L1BR_SHA`, `L1BR_UDTRAEK`, `L1BR_CHECKOUT` | Filerne er ikke de godkendte. Intet er kørt | Stop. Du står nok på en forkert gren |
| `L1BR_FORBINDELSE`, `L1BR_IKKE_LOKAL` | Ingen eller forkert forbindelse. Intet er kørt | Tjek netværket, åbn et nyt Terminal-vindue, og prøv igen |
| `L1BR_BACKUP`, `L1BR_GP_…`, `L1BR_BLOK_LANGSOM`, `L1BR_LAASE` | Backup eller generalprøve er ikke i orden. Prod er ikke rørt | Udrul ikke. Vis linjerne, og slet kopien |

### 8.4 Før den første import i prod: et udtrykkeligt ja

**Når importen har registreret sin første kandidatkørsel i prod, kan blokken ikke længere rulles tilbage.** Tilbagerulningen (8.5) afviser da med `L1B_RESTER_FORTRYD_DATA`. Selve
importen kan stadig fortrydes; det er kun databaseændringen, der er låst fast. Registreringen sker tidligt i kæden, før nogen personer er oprettet, så det er **importstarten**, der er grænsen.

Kommandoerne til selve importen står i 8.7.

1. Projektejeren skal **udtrykkeligt sige ja til netop dette**, før importen startes i prod første gang. Et ja til blokken (trin 6) er ikke et ja til importen.
2. Kæden lader det være fra: `GATE_REGISTRERING_UNDERSTOETTET` og `TILLAEG_UNDERSTOETTET` i `run_import_chain.py` (PR #786) står på `False` og sættes først til `True` efter `OK efter`
   (trin 7) og ja'et i punkt 1. Det sker kun lokalt hos den, der kører importen, og committes ikke (kommandoerne står i 8.7).
   På en lokal kopi åbner kædens flag `--lokal-kopi` dem uden at røre konstanterne. Kopiens kædemappe bruges aldrig i prod: den rigtige import starter i en ny mappe, og kæden afviser den gamle med
   `KAEDE_FROSSEN_AFVIGER`.
3. **`ANALYZE` før dækningen.** Databasen gemmer tal om, hvor store tabellerne er. Er de forkerte lige efter en stor indlæsning, kan dækningskontrollen (`red_import_daekning`,
   som `red_import_skrevet` også kører) gå i stå og ramme prods grænse på 2 minutter. `ANALYZE` retter tallene og ændrer ingen data. Det skal ske her i kæden:

   | Hvornår | Hvem gør det |
   |---|---|
   | Lige efter en kopi er gendannet, før kæden startes på den | Dig: `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh lokal:<kopiens navn> analyze --jeg-mener-det`. Også før målinger |
   | Når ægtefællerne og fakta er skrevet (S6 og S7), lige før trinnet `daekning` | Kæden selv, hver gang den når trinnet med `--apply` (`rygrad_analyse.sql`, de 14 tabeller bag dækningen). Stopper den med `KAEDE_ANALYSE_FEJL`, er intet målt |
   | Sidste trin, `skrevet`, regner dækningen igen efter familier og medlemskaber (S8). Kæden kører ikke `ANALYZE` en gang til | Normalt ingen: tallene fra trinnet `daekning` er gode nok. Stopper trinnet på tidsgrænsen, så dig: samme kommando som øverst (i prod med målet `prod`), og start kæden igen |
   | Før dækningen kaldes uden om kæden eller i en tør kørsel | Dig: samme kommando |

   Målt på den opdigtede testimport (`tests/sql/import-kontrol/udvaelg-opsaet.sql`, 23/12, prods tidsgrænse på 120 sekunder; tid for den største af testens importer):

   | Databasens tal om tabellerne | Uden `ANALYZE` | Efter `ANALYZE` |
   |---|---|---|
   | Aldrig målt | 0,7 s | 0,3-0,5 s |
   | Tømt med `VACUUM`, før importen blev lagt ind | 1,3 s | 0,5 s |
   | Målt til nul rækker, mens en indlæsning blev rullet tilbage eller endnu ikke var færdig | afbrudt efter 120 s | 0,2 s |

   Den sidste linje er den farlige, og den afhænger ikke af importens størrelse: også testens lille import med 46 linjer blev afbrudt (0,03 s efter `ANALYZE`). Bliver dækningen afbrudt af
   tidsgrænsen, er intet ændret: kør `ANALYZE`, og prøv igen.

Hvorfor den låses: uden blokken bliver en kandidatkørsel fra importen (`generator_version LIKE 'import-gate-%'`) kildens nyeste, så stikprøvevagten i `red_afgoer_source_persona` og
undtagelsesarkets rækker er åbne igen. Kørslerne skulle fjernes først, men **hvordan det gøres på prod, er ikke afklaret:** tabellen er append-only, og en almindelig `DELETE` afvises med
`EVIDENCE_APPEND_ONLY`. I testen fjernes rækken kun med triggerne slået fra (`session_replication_role=replica`); om prods rolle må det, er ikke undersøgt. Bliver en funktion i blokken
forkert efter importstart, er vejen derfor en ny, fremadrettet rettelse af netop den funktion.

**Kunne en del rulles tilbage? (vurdering 22/12, ikke bygget).** Et delvist fortryd, der beholder `private.gaeldende_kandidatkoersel` og de ti funktioner, der bruger den, og ruller resten tilbage, er teknisk
realistisk. Ingen af de ti bruger resten af blokken, og med dem i basen er en registreret kandidatkørsel ufarlig, så den første af de fire datavagter kunne udgå. Prisen er en tredje godkendt tilstand af databasen
(hverken basen eller blokken) med sin egen fil, verify-enhed, før-kontrol og opgraderingstest, og de tre andre datavagter skal blive: de standser stadig, mens en import er åben med rækker, de gamle
funktioner ville behandle forkert. `2026-12-20-7b-l1b-import-ddl-fortryd.sql` ville fortsat nægte, fordi `person_purge_preview_fra_plan` ikke er basens. Gevinsten er lille: det, der rulles tilbage, er især vagter,
som gør importen sikrere, og indeks, der kan fjernes enkeltvis. Anbefaling: byg det ikke på forhånd; ret fremad.

### 8.5 Tilbagerulning

Kun før den første kandidatkørsel (8.4), og kun efter projektejerens ja. Filen er [`2026-12-20-7b-l1b-rester-ddl-fortryd.sql`](2026-12-20-7b-l1b-rester-ddl-fortryd.sql).

1. Stop kæden, og sæt `GATE_REGISTRERING_UNDERSTOETTET` og `TILLAEG_UNDERSTOETTET` til `False`. De forbliver `False`, til blokken er i basen igen. Uden blokken binder `identity_rule` også igen uden krav
   om dødsgrundlag, og et uafklaret årstal er igen dødsbevis, så kør heller ikke identitets- eller personopretningstrinnet.
2. `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh prod fortryd-ddl --jeg-mener-det`. Den skal slutte med `OK fortryd-ddl`. Den kører i én transaktion og efterlader præcis basens funktioner.
3. `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh prod --foer` lige bagefter. Den skal skrive `OK foer`. Siger den `L1B_RESTER_FOER_GATE`, blev en kandidatkørsel registreret efter tilbagerulningen: stop, og vis linjerne straks.
   Trin 6 nægter i den tilstand, fordi før-kontrollen ser kandidatkørslen; blokken skal lægges på igen uden før-kontrol, og det aftales særskilt. Afgørelser truffet i mellemtiden er truffet uden
   stikprøvevagten og skal gennemgås i hånden.

| Kode | Hvad betyder den |
|---|---|
| `L1B_RESTER_FORTRYD_TILSTAND` | Blokken er ikke (uændret) i basen. Intet er ændret |
| `L1B_RESTER_FORTRYD_DATA` | Der findes en kandidatkørsel (8.4), eller en åben import (`forberedt` eller `delvist skrevet`) har rækker, de gamle funktioner ville behandle forkert: en ubundet persona med identitet `klynge` (medlem) eller `kort_samme`, en ubundet ægtefælle med `ny_person`, hvis vielser ikke alle har »ja«, eller en ubundet persona, hvis eneste årstal er uafklarede. Bind dem, eller fortryd importen først. `aegteskab`-rækkerne selv spærrer ikke |
| `55P03` | En registrering var i gang. Filen holder låsen på de to tabeller til commit, så intet kan komme imellem. Prøv igen |

- **Rækkefølge:** er blokken `import-maaling` i basen, rulles den tilbage før denne ([runbook](2026-12-23-7b-maaling-ddl.md) afsnit 4). Skal også selve L1b rulles tilbage, køres denne fil dernæst, før L1b's. `2026-12-20-7b-l1b-import-ddl-fortryd.sql` pinner de gamle `begin_import_kerne`, `import_fortryd_saet`, `import_fortryd_personer`,
  `import_vindue_vurder`, `red_apply_reimport_import_godkendelse`, `check_import_regel`, `red_apply_reimport_identity_rule`, `red_apply_reimport_spouse_create`, `person_from_persona_grundlag`, `persona_aar_og_faktum`
  og `person_purge_preview_fra_plan` og stopper ellers med `L1B_DDL_FORTRYD_DRIFT` (fail-closed, korrekt).
- En vielse, der er uafgjort i en åben kørsel, kan først afgøres, når blokken er i basen igen.

### 8.6 Hvad blokken ændrer for kæden, og kendte rester

- **Vagter i blokken (dom #786, fund 3 og 7; Codex-review af #787):** `private.check_import_regel` afviser med `IMPORT_REGEL_MAALPERSON_IKKE_AFDOED`, når personen, der bindes
  til, ikke er registreret som afdød (levende eller uafklaret), og med `IMPORT_REGEL_DOEDSGRUNDLAG`, når personaens egne oplysninger ikke opfylder dødsreglen, og kørslens godkendelse intet dødskort har på det aktuelle grundlag. En persona
  uden år kræver altså altid et kort. `private.write_relation_persona` afviser under en importbatch en hovedpersona, importen ikke selv har skrevet (`IMPORT_PERSONA_FREMMED`).
- **Ægtefælle uden egen hovedpost: »ja« til alle vielser før binding.** `spouse_create` og `identity_rule` afviser med `IMPORT_VIELSE_IKKE_FAMILIE`, til hver af hendes gældende
  vielser har `{"valg":"familie"}` i kørslen, fra hovedgodkendelsen eller tillægget. Kæden skal derfor sende rækken også for ægtefæller, hovedgodkendelsen selv har afgjort (ny person, klynge
  og kort), og må ikke sende `spouse_create` eller `identity_rule` for en ægtefælle, hvis vielse er disponeret eller uafgjort. En post i ventekøen erstatter ikke rækken.
- **Vielser, hvis ægtefælle først afgøres i led B (`aegteskab` i tillægget):** hovedgodkendelsen udelader rækken, og dækningen har et hul for hver, til tillægget har afgjort den.
  »Ja« sendes som `{"valg":"familie"}` sammen med (eller efter) ægtefællens identitetsrække og **før** `spouse_create`/`identity_rule` binder hende; »nej« som
  `{"valg":"disposition","grund":"ikke_oprettet"}` alene. Send tillægget før familietrinnet: er vielsen hovedpostens eneste, og er børnenes familie allerede skrevet uden vielse for netop den hovedpost,
  afvises »ja« (`IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET`). Et skrevet svar kan ikke ændres i kørslen; det kræver fortrydelse og en ny kørsel.
- **`--foer` og `--efter` melder md5-afvigelse, mens rester-blokken ligger i prod:** `L1B_MD5_OK` i før-filen pinner 65725957's krop for 25 funktioner, og blokken
  erstatter seks af dem (`import_fortryd_saet`, `import_vindue_vurder`, `red_apply_reimport_import_godkendelse`, `check_import_regel`, `red_apply_reimport_identity_rule`
  og `person_purge_preview_fra_plan`; `write_relation_persona` og `red_apply_reimport_spouse_create` er ikke blandt de 25). Afvigelsen for netop de seks er forventet og er ikke en fejl; verify-enheden `import-l1b-rester` pinner de nye kroppe.
  Allerede efter blokken `redaktion-etape1` (§101) afviger også `red_publicer_udgave` og `person_purge_undtagelser`, og `koer-blok.zsh` må ikke køres mere
  (`docs/database-current-state.md` §101).
- **Uafklarede årstal er ikke dødsbevis:** `person_from_persona`, `spouse_create` og `identity_rule` kræver mindst ét årstal eller dødsfaktum fra en `proposed`/`accepted` fortolkning; et årstal, der kun står i
  `unresolved` fortolkninger, kan kun blokere. Grundlaget får da feltet `aarstal_uafklaret`, som indgår i sha'en, så et dødskort skal gives på ny, når et årstal bliver uafklaret eller afklaret. Kædens spejl
  (`build_import_manifest.doedsgrundlag`, PR #786) skal have samme regel, ellers stopper kæden på de personaer.

Fra pr3-afgoerelser §7, §9, §15 og slutreviewet; ingen er blokerende:
- **Låse:** overgangene (aktivér, skjul, fortryd, vinduesluk) tager `change_set` ACCESS EXCLUSIVE uden egen `lock_timeout`
  (§15 g, fund 4). Lokalt 39-353 ms for en lille import. Hver gem-knap i Redaktionen står stille imens.
- **Låseinversion** personsletning ↔ importovergang (N3, fund 9): den ene får `40P01`/`55P03` og prøver igen. Må ikke køre
  samtidig; rettes før redaktør nummer to (sammen med #397 R37B-6).
- Runneren tager sine låse før P1 (I3); importer startes kun gennem runneren. `person_from_persona` låser sin egen kildepost
  (P6) efter change_set (P7) (I4); ingen redaktørvej når posten.
- Ét bogmærke, én note eller ét forslag på en importperson spærrer fortrydelsen (B53, §15 f, fund 7).
- `note`/`suggestion` uden fremmednøgle kan blive forældreløse under en fortrydelse (fund 10).
- B62: anon kan se en ny slægts navn og tomme familierækker før aktivering.
- Vinduesopslaget er lineært i antal hændelser efter importen (afsnit 3).
- **Previewets kanoniske hash i prod (ICU-kollation) mod lokalt (libc)** (slutreview måleliste 6) kan ikke måles nu: prod har
  ingen import at beregne den for. Funktionerne låser `TimeZone`, `extra_float_digits`, `IntervalStyle` og `bytea_output`
  og sorterer med `COLLATE "C"`, så lighed forventes. Mål det ved den første rigtige import (preview på prod-kopien og i
  prod for samme import, samme sha), før fortrydelsen bruges.
- (a)-(j) i §15: forældreløs børneklausul pr. fortrudt kørsel, `INDHOLD_AENDRET` lukker ikke vinduet, `fjernet` har ingen
  writer, `red_genaabn_import` uden revisionsspor, `RAEKKE_VAEK`-grunden, afledte tabeller kontrolleres ikke efter fortryd,
  TOTAL uden filter, `=fortolkning_afloest` skelner kun én genåbning.
- Fund 6 (tidsgrænser) og fund 8 (`ON COMMIT DROP`) er rettet i blokkene.
- Generalprøvens måling bruger testfixturerne. De har negative id'er og faste opdigtede nøgler; på en prod-kopi er de
  ikke prøvet. Fejler målingen der, er det en testrest, ikke en DDL-fejl: resuméet siger `FEJLEDE`, og blokkene er stadig
  lagt på og verificeret.

### 8.7 Importstart: kommandoerne i rækkefølge

Hele importen køres med ét script, både på en kopi og i prod: `tools/7b-importstart/importstart.py`. Det skriver selv ingen data; det kalder kæden, holder rækkefølgen, sammenligner antal med
kopiprøven (`forventet.json`) og spørger om et ja før hver skrivning. **Kun projektejeren kører det mod prod.** Et ja skrives i et terminalvindue. Scriptet tager det ikke fra et rør eller en variabel,
og det, der er tastet, før spørgsmålet står der, tæller ikke: et dobbelt tryk godkender ikke det næste. Det beskytter mod fejl, ikke mod en, der bevidst går uden om scriptet.
Send aldrig filer fra `~/.private/7b-importstart/` til nogen eller ind i en chat. Linjerne på skærmen er kun koder og antal og må gerne vises.

**To dele med hver sit ja.** Projektejeren giver ja til hver del for sig:

- **Del 1, »skrevet, men skjult« (trin 1-14).** Alt skrives, men læserne kan ikke se personerne, familiernes medlemmer eller biografierne. Kun de tre slægters navne kan ses (B62).
- **Del 2, »udgivelse« (trin 15-18).** Først når projektejeren har set de nye personer i Redaktionen og sagt ja igen.

**Før du begynder**

1. PR'en er merget, og projektejeren har sagt udtrykkeligt ja til importstarten, del 1 (8.4, punkt 1).
2. Du står i et rent checkout af det commit på `main`, der er godkendt, og `npm ci` er kørt.
3. Åbn de to vagter i din egen arbejdsmappe. Ændringen er kun lokal og **må aldrig committes**; på `main` bliver begge ved `False`:

   ```sh
   sed -i '' -E 's/^(TILLAEG_UNDERSTOETTET|GATE_REGISTRERING_UNDERSTOETTET) = False$/\1 = True/' .claude/skills/daa-extract/scripts/run_import_chain.py
   git diff -U0
   ```

   `git diff` skal vise netop to linjer med `-` og to med `+`: `TILLAEG_UNDERSTOETTET` og `GATE_REGISTRERING_UNDERSTOETTET`, fra `False` til `True`. Trin 4 kontrollerer det samme og stopper, hvis arbejdsmappen er ændret i andet. Den åbne vagt må aldrig committes, og trin 4 opdager det ikke: `git status --short` skal vise ` M` (mellemrum først) ud for filen, aldrig `M `, og `git diff origin/main` skal vise de samme to linjer og intet andet.
   Står en af vagterne på `False`, stopper hvert skrivende trin med `IMPSTART_VAGT_LUKKET`; kun `skjul` og `fortryd` er altid åbne. Lad ændringen stå til og med trin 17, for `udgiv` kræver den også. Luk derefter vagterne igen:

   ```sh
   git restore .claude/skills/daa-extract/scripts/run_import_chain.py
   git status --short
   ```

   Den sidste skal ikke vise noget.
4. Er koden en anden end den, kopiprøven brugte, stopper scriptet med `IMPSTART_KODE`; så skal kopiprøven køres igen først. Det gælder kun den kode, importen bruger; dokumentation, hjemmeside og andre bøgers værktøj må gerne være ændret.
5. Ingen andre ændrer databasen, og ingen gemmer i Redaktionen, mens trin 3-14 kører. Det er vigtigt: kontrollen af, om en person findes i forvejen, kan være op til 2 minutter gammel, når der skrives, så en person, der oprettes imens, kan blive dobbelt. Mellem de to dele må der gerne arbejdes i Redaktionen, men ikke på de nye personer. Sæt strøm til computeren, og lad låget stå åbent.

**Del 1: skrevet, men skjult.** Kør ét trin ad gangen, og gå kun videre, når linjen i højre kolonne står der.

Skriv først denne linje én gang i det vindue, du bruger; `imp` er derefter kommandoen i tabellen:

```sh
imp() { caffeinate -i /usr/bin/python3 tools/7b-importstart/importstart.py "$@"; }
```

| Trin | Kommando | Skal slutte med | Importen har derefter |
|---|---|---|---|
| 1. Kilder, svar og cache | `klargoer`, se kommandoen under tabellen | `OK klargoer` | rører ikke databasen |
| 2. Er blokkene uændrede? | `zsh tools/7b-l1b-rester-ddl/koer-blok.zsh prod --efter` og `zsh tools/7b-maaling-ddl/koer-blok.zsh prod --efter` | `OK efter` begge gange | |
| 3. Backup | `zsh tools/7b-maaling-ddl/koer-blok.zsh prod --backup` | `OK backup` | |
| 4. Før-kontrol, læser kun | `imp prod --foer` | `OK checkout`, begge `VAGTER` `True` og `OK før-kontrol` | |
| 5. Opret importen | `imp prod opret --jeg-mener-det` | `OK opret er færdigt` | 14 profiler, 0 rækker |
| 6. Bogens poster | `imp prod kilder --jeg-mener-det` | `OK kilder er færdigt` | 3 slægter, 104 poster, 101 personaer (8 gange ja) |
| 7. Maskinlæsningen, fra cachen | `imp prod laesning --jeg-mener-det` | `OK laesning er færdigt` | 1.409 fortolkninger (2 gange ja) |
| 8. Placeringer | `imp prod placering --jeg-mener-det` | `OK placering er færdigt` | 44 overskrifter, 93 placeringer (2 gange ja) |
| 9. Kandidater og svar. **Herefter kan databaseændringen ikke rulles tilbage** | `imp prod kandidater --jeg-mener-det` | `OK kandidater er færdigt`, `stilles igen 0` | intet nyt; 1 kandidatkørsel (1 gang ja) |
| 10. Personerne | `imp prod personer --jeg-mener-det` | `OK personer er færdigt` | **99 personer**, 92 biografier, 157 oplysninger (6 gange ja) |
| 11. Ægtefællerne | `imp prod aegtefaeller --jeg-mener-det` | `OK aegtefaeller er færdigt` | **137 personer** (38 ægtefæller), 195 oplysninger (5 gange ja) |
| 12. Familier og medlemskaber | `imp prod familier --jeg-mener-det` | `OK familier er færdigt` | **47 familier**, 138 familieled, 99 slægts- og 92 linjemedlemskaber (2 gange ja) |
| 13. Status, læser kun | `imp prod --status` | `STATUS import skrevet`, `kandidatkørsler 2`, `importens levende 0`, `synlige 0`, `medlemskaber i andre slægter 0`, `afvigelser 0` | 118 sæt i ændringsloggen |
| 14. Blokkene igen | som trin 2 | `OK efter` begge gange | |

```sh
R=~/TypeScript/danmarksadelsaarbog; K=$R/.superpowers/sdd/arkiv-7b-l1b/agent-a4c6657425907faf9-work_2018_saerudgave/task-12d
imp prod klargoer --rendition $K/rendition-kald/rendition.txt --slaegt-tekster $K/slaegt_tekster_7b.json --s3 ~/daa-7b-l1a-kopibevis3 \
  --ark $R/work/7b-ark-v3 --svar $R/work/7b-svar-v3-forslag/svar-godkendt.json --svar $R/work/7b-svar-v3-forslag/variant-a-ingen-af-dem.json
```

**Imellem delene: gennemsyn.** Projektejeren ser de nye personer i Redaktionen; de er mærket som ikke udgivet. **Ret intet på dem:** en rettelse lukker for fortrydelsen for altid. Skriv det, der skal
rettes, ned, og ret det efter udgivelsen. Koordinatoren leverer en liste med postnumre; den ligger ikke i git.

**Del 2: udgivelse.** Kræver projektejerens andet ja.

| Trin | Kommando | Skal slutte med | Læserne ser derefter |
|---|---|---|---|
| 15. Ny backup | `zsh tools/7b-maaling-ddl/koer-blok.zsh prod --backup` | `OK backup` | |
| 16. Status, læser kun | `imp prod --status` | `STATUS import skrevet`, `afvigelser 0` | |
| 17. Udgiv | `imp prod udgiv --jeg-mener-det` | `OK udgiv: importens status er publiceret; 137 personer, 92 biografier, 3 slægter` | de nye personer, familier og biografier |
| 18. Se efter som gæst | åbn hjemmesiden uden at være logget ind, og søg efter en person fra hver af de tre slægter | personerne kan findes | |

`udgiv` prøver først det hele og ruller det tilbage, spørger så om ja og kontrollerer bagefter, at netop importens personer, biografier og slægter er synlige, og at ingen er nulevende.
Er noget galt, tager `imp prod skjul --jeg-mener-det` udgivelsen tilbage, så status bliver `skjult igen`; derefter kan der udgives igen eller fortrydes.

**Sådan spørger scriptet.** Før hver skrivning står en linje `NÆSTE <kædetrin>: <hvad> <antal>`, og scriptet spørger. Antallene er allerede sammenlignet med kopiprøven; passer de ikke, bliver der ikke spurgt. Skriv `ja`
for at fortsætte. Alt andet standser uden at skrive. Efter hvert trin vises basens antal før og efter. Der sammenlignes kun det, importen selv skriver, så det gør ikke noget, at prod har fået
flere personer siden kopien.

**Tid** (øvet på kopier med prods grænse på 2 minutter pr. kald): del 1 tager omkring 25 minutter på en rolig maskine og op til godt 1½ time med 40 ms svartid og stærk belastning, plus den tid, du bruger på at svare.
De lange trin er `kilder`, `personer`, `aegtefaeller` og `familier` med op til 16-21 minutter hver. Længste enkelte lås på ændringsloggen er 9 sekunder på en rolig maskine og op til 2½ minut i den langsomme øvelse, under trin 10-12:
så længe venter den, der prøver at gemme i Redaktionen, og efter 2 minutter bliver det afvist. Derfor må ingen gemme der, mens del 1 kører. Gæster kan læse hele tiden. `udgiv` og `skjul` tager under et minut, og `fortryd` tager 1-3 minutter.

Længste enkelte databasekald pr. trin mod grænsen på 120 sekunder. På kopien kører databasen på samme maskine som scriptet, så den sidste kolonne viser især, hvad en overbelastet maskine gør:

| Trin | Rolig maskine | Værste i alle øvelser (40 ms svartid eller stærkt belastet maskine) |
|---|---|---|
| `kilder` | 5 s | 39 s |
| `laesning` | 2 s | 88 s |
| `placering` | 3 s | 36 s |
| `kandidater` | 8 s | over 120 s én gang, da maskinen var belastet 30 gange over sin kapacitet: trinnet stoppede (`KAEDE_GATE_EKSPORT_FEJL`, `57014`), intet var skrevet, og samme kommando lykkedes bagefter |
| `personer` | 5 s | 61 s |
| `aegtefaeller` | 22 s | 103 s |
| `familier` | 2 s | 95 s |
| `udgiv` | 2 s | 11 s |
| `skjul` | 2 s | 8 s |
| `fortryd` | 9 s | 70 s; over 120 s én gang, før den fik sin egen grænse |

`skjul` og `fortryd` har deres egen grænse på 15 minutter, så en travl server ikke spærrer vejen tilbage; så længe kan den, der gemmer i Redaktionen, i værste fald vente. Prøvet med basens grænse sat ned til 5 sekunder: begge blev færdige,
selv om deres længste kald tog 7 og 58 sekunder.

Et ja bliver til en tilladelse, der gælder i 10 minutter. Den bruges med det samme: i øvelserne gik der højst 8 sekunder.

**Stop-regler.** Gå aldrig videre efter et `STOP`, som ikke står her, og prøv ikke at rette noget i den private mappe. »Stop, og vis linjerne« betyder: kør intet mere, og send skærmens linjer til koordinatoren. De
rummer kun koder og antal. `STOP` fra `koer-blok.zsh` (trin 2, 3, 14 og 15) står i [målingens runbook](2026-12-23-7b-maaling-ddl.md) og i 8.3.

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| **Du kan selv komme videre** | | |
| `IMPSTART_AFBRUDT`, mistet forbindelse, lukket vindue, computeren sov | Kun hele kædetrin bliver skrevet; et halvt rulles tilbage af databasen | Kør `--status`, og derefter samme trin igen. Det, der er skrevet, skrives ikke to gange. Det gælder også `udgiv`, `skjul` og `fortryd`: er det allerede sket, kontrolleres kun, hvad læserne kan se, og linjen siger `er allerede sket` |
| `BEMÆRK svaret er noteret` | Der gik mere end 2 minutter, før du svarede. Kontrollerne køres igen, og så skrives der uden et nyt spørgsmål | Intet; vent |
| `IMPSTART_NEJ`, `IMPSTART_INGEN_TERMINAL` | Der blev ikke svaret ja ved en terminal | Intet er skrevet. Kør trinnet igen i et almindeligt terminalvindue, når du vil |
| `IMPSTART_FLAG_MANGLER` | Kommandoen mangler `--jeg-mener-det` | Intet er kørt. Kør kommandoen, som den står i tabellen |
| `IMPSTART_TESTFLAG` | En indstilling til øvelser er sat i vinduet | Intet er kørt. Åbn et nyt terminalvindue |
| `IMPSTART_KOERER_ALLEREDE` | Et andet vindue kører importen | Find det andet vindue, og vent på det |
| `IMPSTART_VAGT_LUKKET` | En af de to vagter står på `False` | »Før du begynder«, punkt 3 |
| `IMPSTART_IKKE_KLARGJORT` | Trin 1 er ikke kørt | Kør `klargoer` |
| `IMPSTART_RAEKKEFOELGE` | Et trin er sprunget over, eller importen er begyndt, før `klargoer` blev kørt igen | Kør det trin, linjen nævner. Nævner den ikke et, så stop, og vis linjerne |
| `IMPSTART_FOER` | Før-kontrollen fandt noget. Linjerne `STOP …` lige over siger hvad: backup, checkout, R-forbindelsen, rettigheder eller en anden import | Mangler backuppen, så tag en ny (trin 3 eller 15). Er arbejdsmappen ændret, så ret den til (punkt 2 og 3). Ellers stop, og vis linjerne |
| `IMPSTART_FORBINDELSE` | Forbindelsen til prod mangler eller er ikke den rigtige | Intet er kørt. Ret `~/.Renviron` selv; vis aldrig indholdet til nogen |
| `IMPSTART_PRIVAT_MAPPE` | Der kan ikke skrives i `~/.private/7b-importstart`, fx fordi disken er fuld | Skaf plads, og kør trinnet igen. Mangler mappen eller retten til at skrive i den, bruger `skjul` og `fortryd` en midlertidig mappe og fortsætter; er disken helt fuld, stopper de også. Flyt den midlertidige mappe (stien står i linjen `BEMÆRK`) til `~/.private` bagefter, for computeren sletter den efter få dage |
| `IMPSTART_DELTRIN` | Et delprogram fejlede. Koden og logfilens navn står i linjen | Kør `--status`, og derefter samme trin én gang til. Fejler det igen, så stop, og vis linjerne. For `skjul`: se nedenfor |
| `IMPSTART_KAEDEN_STOPPET` | Kæden afviste. Koden står i linjen (oversigt: `docs/superpowers/plans/7b-l1b/task20-delplan.md` §8) | Kør `--status`, og derefter samme trin én gang til; det er altid ufarligt, for det, der er skrevet, skrives ikke igen. En travl server er den almindelige årsag (`KAEDE_GATE_EKSPORT_FEJL`, `KAEDE_UDVAELG_FEJL`, `KAEDE_ANALYSE_FEJL`, `KAEDE_DAEKNING_FEJL`, `KAEDE_SKREVET_FEJL`). Sker det igen, så stop, og vis linjerne |
| `IMPSTART_UVENTET` | En fejl, scriptet ikke kender. Kun fejlens art og sted vises | Som `IMPSTART_DELTRIN` |
| **Stop, og vis linjerne** | | |
| `IMPSTART_KODE`, `IMPSTART_KILDER` | Koden, bogens tekst eller svarene er ikke dem, kopiprøven kørte med | Er du på det godkendte commit? Ellers skal kopiprøven gentages |
| `IMPSTART_FORKERT_BASE` | Den private mappe hører til en anden database | Intet er ændret. Slet ikke mappen |
| `IMPSTART_REDAKTOER` | Der er ikke præcis én redaktør i basen | Intet er skrevet i trinnet. En ny redaktør skal aftales først |
| `IMPSTART_OPRET`, `IMPSTART_PROFILER`, `IMPSTART_PROFIL_DRIFT` | Importen eller dens profiler kunne ikke oprettes som ventet | Intet af bogen er skrevet |
| `IMPSTART_STATUS` | Importens status passer ikke til trinnet, eller den blev ændret undervejs | Kør `--status`, og vis linjerne |
| `IMPSTART_AABEN_SKRIVNING` | Et kædetrin er begyndt, men ikke afsluttet | Kør `--status` efter nogle minutter; er det der stadig, så vis linjerne |
| `IMPSTART_ANTAL_AFVIGER`, `IMPSTART_UKENDT_TRIN`, `IMPSTART_IKKE_SKREVET` | Importen vil skrive eller har skrevet noget andet end i kopiprøven | Importen kan fortrydes |
| `IMPSTART_IMPORTEN_BRYDER_REGEL` | En af importens personer er nulevende, synlig for tidligt eller lagt i en forkert slægt, eller en biografi eller slægt er aktiv før udgivelsen | Er importen udgivet, så kør `skjul`. Vis linjerne. Importen kan fortrydes |
| `IMPSTART_SYNLIGHED` | Noget af importen er synligt, og noget er ikke | Kør `skjul`, og vis linjerne |
| `IMPSTART_KORT_AABNE` | Prod har fået en person eller en oplysning, som gør et svar forældet | Projektejeren svarer på kortet, og kopiprøven gentages med det nye svar |
| `KAEDE_FORSLAG_IKKE_GODKENDT`, `KAEDE_SVARKILDE_BRUDT`, `KAEDE_SVARKILDE_MANGLER` | Svarene er et forslag, ingen har godkendt, eller de er ændret, siden de blev læst ind | Intet er skrevet med dem |
| `IMPSTART_S3_INPUT`, `IMPSTART_MODELKALD` | Cachen svarer ikke til teksterne. Der er ikke sendt noget til en model | Kopiprøven skal gentages |
| `IMPSTART_FORTRYD_STATUS` | Importen kan ikke fortrydes fra den status, den har. Linjen siger hvorfor | Er den udgivet, så kør `skjul` først |
| `IMPSTART_FORTRYD_AFVIGELSE` | Nogen har ændret eller brugt importens rækker, eller de 14 dage er gået | Intet er fortrudt. Er importen udgivet, kan den stadig skjules |

**Når skjul bliver afvist.** `skjul` kræver kun den rigtige base, en udgivet import, flaget og et ja. Antal, der ikke passer, bliver til linjer med `BEMÆRK` og standser ikke. To ting kan databasen selv afvise:
en biografi, som en redaktør har udgivet på ny (`IMPORT_SKJUL_NARRATIV_AENDRET`), og en person, der er sat til nulevende eller privat, mens biografien er udgivet (`NARRATIVE_PUBLICATION_EVENT_STATE_DRIFT`).
Intet er da skjult. Gør sådan:

1. Er en af personerne nulevende, så slå straks »Levende« til på personen i Redaktionen. Så kan gæster hverken se personen eller biografien, uanset om `skjul` er kørt.
2. Scriptet har skrevet personernes adresser (`/person/<nummer>`) i filen, som linjen nævner. Åbn hver af dem i Redaktionen, og tryk »Træk publicering tilbage« ved biografien fra importens bog.
3. Kør `imp prod skjul --jeg-mener-det` igen. Den skal slutte med `OK skjul`.

Er en person ændret på den måde, kan importen skjules, men ikke længere fortrydes.

**Fortrydelse: hvornår kan den bruges?**

| Hvornår | Kan databaseændringen (blokken) rulles tilbage? | Kan importen fortrydes? |
|---|---|---|
| Efter trin 5 (kun `opret`) | Ikke med det samme: blokken `import-maaling` skal rulles tilbage først, og den afviser, så længe en import er oprettet (`IMPORT_MAALING_FORTRYD_DATA`). Kør trin 6, fortryd importen, og rul så begge blokke tilbage (prøvet på en kopi). Trin 6 efterlader de tre slægters navne | Der er intet at fortryde: importen har kun sin egen række og 14 profiler, og databasen afviser `fortryd` (`IMPSTART_FORTRYD_STATUS`). Lad den stå, eller fortsæt senere |
| Fra trin 6 til og med trin 8 | Ja (8.5), når importen er fortrudt | Ja |
| Fra trin 9 | **Nej, aldrig mere.** Fejl i blokken rettes fremad | Ja |
| Når nogen har ændret eller brugt en af importens personer (rettelse, bogmærke, note, forslag) | Nej | **Nej**, ikke før det, der peger på personen, er væk; en redaktionel ændring lukker for fortrydelsen for altid |
| Importen er udgivet (trin 17) | Nej | Ja, i 14 dage fra første udgivelse, og kun efter `skjul`. Fristen kører videre, mens den er skjult |

Lav derfor ingen redaktionelle opgaver på de nye personer, før importen er godkendt. Det gælder også forældreforbindelser, som importen ikke selv kan sætte (prøvet på kopien: spærringen bliver, selv om forbindelserne fortrydes igen). Kommandoerne er, i denne rækkefølge:

1. `imp prod skjul --jeg-mener-det`, kun hvis importen er udgivet.
2. `imp prod --status`, som skal vise `afvigelser 0`.
3. `imp prod fortryd --jeg-mener-det`.

**Det, der bliver tilbage efter en fortrydelse** (målt på kopien): alle personer, familier, oplysninger, tekster og medlemskaber fra importen er væk, og basens antal er som før. Tilbage er
- de tre slægters navne og syv tomme linjer med deres opdeling. De tomme slægter kan ses af gæster (B62),
- bogens kildeposter, klausuler, personaer og maskinlæsninger i de private tabeller (104 poster, 142 personaer, 1.656 fortolkninger). De kan bruges igen,
- profilerne, kandidatkørslerne, importens egen række (`fortrudt`), skrivelisten og en kopi af de 2.375 slettede rækker,
- ændringsloggen: importens 118 sæt og ét for fortrydelsen.

En ny kørsel kræver, at importen genåbnes (`red_genaabn_import`), en ny privat mappe og en ny kopiprøve. Det kan scriptet ikke, og det er en ny aftale.

**Hvad øvelsen ikke har vist:** kopien køres som superbruger over en lokal forbindelse. Prods rolle, TLS-forbindelsen og prods tidsgrænser bruges første gang i trin 4, som kun læser. Trin 4 tæller, om
rollen mangler rettigheder, og prøver begge forbindelser: `psql`, som bruges til opslag, og R, som skriver importen fra trin 6. For R vises også, at den lange tidsgrænse på 15 minutter til `skjul` og `fortryd` slår igennem. Fortrydelsens kontrolsum (`FORTRYD preview`) bør sammenlignes med en frisk kopi af prod, før fortrydelsen bruges i prod (8.6).

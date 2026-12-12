# Redaktørens rettelse af navneformens detalje — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redaktøren kan rette og fjerne en navneforms detalje som fri, bindende stedtekst, der kan fortrydes.

**Architecture:** Ny kolonne `place_navneform.detalje_redaktion` markerer redaktørens valg; triggeren fritager markerede
rækker fra ordlydsreglen. Ny writer `red_ret_navneform_detalje`. `red_sammenlaeg_sted`, `red_flyt_fakta_sted` og
`red_fortryd_change_set` respekterer markøren. Leveres som én navngivet blok `steder-navneform-detalje` sidst i
`db-migrations.sql` med prod-ceremoni.

**Tech Stack:** PostgreSQL 17 (plpgsql), psql-tests, bash-opgraderingstest, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-12-steder-navneform-detalje-design.md` (læs hele; planen gentager ikke
begrundelser).

## Global Constraints

- `schema.sql` er source of truth; blokken i `db-migrations.sql` rummer schema.sql's afsnit **ordret** (som blokken
  `steder-navneform`), idempotent, i én `psql -1`-transaktion.
- Kolonne: `detalje_redaktion boolean NOT NULL DEFAULT false`; ingen kolonne-grant til anon/authenticated; ikke i
  `skip_cols`; ikke i `creation_import_projektion()`; tabelklassen `slettes` uændret.
- Writer: `public.red_ret_navneform_detalje(p_navneform_id bigint, p_detalje text) RETURNS jsonb`, kun EXECUTE til
  `authenticated`; på de tre lister (`db-rls.sql`, `db-verify.sql` c1/red_*-vagten, `db-migrations.sql`' ACL-blok).
- Retur (også no-op): `{id, place_id, detalje, detalje_redaktion, antal_fakta}`.
- Fejlkoder ordret: `Kun redaktion`, `PLACE_ISOLATION` (0A000), `PLACE_NAVNEFORM_UKENDT` (P0002), `PLACE_7B_LAAST`
  (55000), `PLACE_DETALJE_INGEN` (22023), `PLACE_DETALJE_FOR_LANG` (22023, `char_length > 200`), `PLACE_DETALJE_TOM`
  (23514), `PLACE_DETALJE_KONFLIKT` (23505).
- Låserækkefølge som `red_ret_sted`: rolle → `private.steder_isolation_vagt` → `daa-fortryd-slet` delt →
  `private.steder_struktur_laas()` → rækkelås.
- Eksempeldata i tests og docs er opdigtede (offentligt repo). Ingen Claude-attribution i commits.
- Codex' sandbox kan ikke køre psql: Codex skriver kode og tests; controlleren kører DB-testene lokalt
  (testklynge: socket `/private/tmp/claude-501/s/643652472193/scratchpad`, port 5501, bruger `postgres`).
- Prods DB-SQL = commit `7e712234` (ingen DB-fil ændret siden #693).

## Review Focus

1. Fortryd af et **fase 4-sæt** på en række, redaktøren har rettet → afvist uden force (test i Task 4).
2. Redaktøren retter detaljen **tilbage til bogens tekst** → stadig markeret og bindende; sammenlægning udfylder ikke
   (test i Task 3).
3. **Fuld genkørsel** af `db-migrations.sql` med en markeret fri detalje i basen → grøn (test i Task 5).
4. Kald med **kun mellemrum** → fjernelse; kun tabulator/blød bindestreg → `PLACE_DETALJE_TOM` (test i Task 2).
5. Anon og et almindeligt medlem ser **ingen ny kolonne** og ingen række for skjulte fakta efter en rettelse (Task 2).

---

### Task 1: Kolonne, regel, læsefunktion og verify

**Files:**
- Modify: `schema.sql` navneformblokken (~3812-3895: tabel, `validate_place_navneform_detalje`, trigger, datablok),
  `red_sted_navneformer` (~3970), GDPR-kolonneregistret (~26082)
- Modify: `db-verify.sql` blokken steder-navneform (~15500-15775)
- Modify: `db-migrations.sql` fase 3-blokkens datablok (`place_navneform_detalje_data`, inden for 57855-58021)
- Create: `tests/sql/test-steder-navneform-detalje.sql` (mønster: `test-steder-navneform.sql`, fixtures
  `fixtures/kalder-matrix.sql`, slutter med `OK test-steder-navneform-detalje`, alt i `BEGIN … ROLLBACK`)

**Interfaces:**
- Produces: kolonnen; triggeren `trg_place_navneform_detalje BEFORE INSERT OR UPDATE OF navneform, detalje,
  detalje_redaktion`; `red_sted_navneformer` med feltet `detalje_redaktion` i hvert element.

- [ ] **Step 1: Tests (skal fejle):**
  - `detalje_redaktion` findes, `boolean`, `NOT NULL`, default `false`; ingen kolonne-grant til anon/authenticated.
  - Umarkeret række med detalje uden for ordlyden → `PLACE_DETALJE_UDENFOR_ORDLYD`.
  - Markeret række (`detalje_redaktion = true`) med »nordre kor« på formen »koret i Testrup Kirke« → godtaget.
  - Markeret række med detalje `E'\t'` → `PLACE_DETALJE_TOM`.
  - `UPDATE … SET detalje_redaktion = false` på en markeret fri detalje → `PLACE_DETALJE_UDENFOR_ORDLYD`.
  - Markeret række med `detalje = NULL` → godtaget.
  - `red_sted_navneformer` returnerer `detalje_redaktion` (false/true).
  - Verify-enheden `steder-navneform` er grøn med en markeret fri detalje i basen.
- [ ] **Step 2:** Kør testen på frisk base (bootstrap + `schema.sql` + `db-rls.sql`, som CI's PostgreSQL-job) → FAIL.
- [ ] **Step 3: Implementér:**
  - `CREATE TABLE` får kolonnen, og der står `ALTER TABLE … ADD COLUMN IF NOT EXISTS` lige efter (idempotent).
  - Triggerfunktionen tjekker kun ordlyden, når `NOT NEW.detalje_redaktion`. Kommentaren skrives om efter specens afsnit »Læk«.
  - Datablokken og verify-assertet undtager markerede rækker fra ordlydstjekket, men ikke fra tomhedstjekket.
  - Verify: triggerkolonnelisten `detalje,detalje_redaktion,navneform`, kolonnens type, default og NOT NULL, og grant-listen er uændret.
  - GDPR-registrets linje får `detalje_redaktion`.
  - Fase 3-blokkens datablok i `db-migrations.sql` undtager markerede rækker, kun når kolonnen findes (dynamisk SQL efter katalogopslag, så blokken også kører på en base uden kolonnen). Tomhedstjekket gælder i begge grene.
- [ ] **Step 4:** Kør testen + `test-steder-navneform.sql` → `OK` begge. Tilføj CI-trinnet »Steder · redaktørens
  detalje (#602)« lige efter navneform-trinnet (ci.yml ~1060).
- [ ] **Step 5: Commit** `feat(db): markør for redaktørens detalje på navneformen (#602)`.

### Task 2: Writeren `red_ret_navneform_detalje`

**Files:**
- Modify: `schema.sql` (ny funktion lige efter `red_sted_navneformer`-afsnittet), `db-rls.sql`, `db-verify.sql`
  (c1/red_*-listen), `db-migrations.sql`' ACL-blok
- Test: `tests/sql/test-steder-navneform-detalje.sql`

**Interfaces:**
- Consumes: Task 1's kolonne.
- Produces: `public.red_ret_navneform_detalje(bigint, text) RETURNS jsonb` (se Global Constraints).

- [ ] **Step 1: Tests (skal fejle).** Der bruges en form med bogdetalje »koret« (»koret i Testrup Kirke«), koblet til to fakta: ét synligt og ét for en levende person.
  - Ret til »nordre kor«: retur `detalje = 'nordre kor'`, `detalje_redaktion = true`, `antal_fakta = 2`. Der er ét nyt `change_set` (domæne `steder`) med én `change_event` på `place_navneform`.
  - Fjern (`NULL`) og fjern med `'   '`: detalje `NULL`, markør `true`.
  - Gentaget fjernelse → `PLACE_DETALJE_INGEN`. En form uden detalje → `PLACE_DETALJE_INGEN`.
  - Samme tekst igen (`'nordre kor'`): intet nyt `change_set`, samme returfelter.
  - 201 tegn → `PLACE_DETALJE_FOR_LANG`, og 200 tegn godtages. `E'\t'` → `PLACE_DETALJE_TOM`.
  - Ukendt id → `PLACE_NAVNEFORM_UKENDT`.
  - Medlem og gæst → afvist (`Kun redaktion` hhv. ingen EXECUTE).
  - 7b-åben form → `PLACE_7B_LAAST`, også ved et kald, der ellers ville være no-op. Mønstret findes i `test-steder-navneform.sql`.
  - Efter rettelsen ser anon via `fact_steddetalje` »nordre kor« ved det synlige faktum og ingen række ved det levende. Medlemmet ser det samme. Kolonnen `detalje_redaktion` kan ikke læses af nogen af dem.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: Implementér** i specens rækkefølge (afsnit »Writer«). Ændringssættets beskrivelse nævner formens og stedets id. Opdater de tre lister.
- [ ] **Step 4:** Testene grønne + `db-verify.sql` grøn på en base med alle tre filer.
- [ ] **Step 5: Commit** `feat(db): red_ret_navneform_detalje retter og fjerner en navneforms detalje (#602)`.

### Task 3: Sammenlægning og flytning respekterer markøren

**Files:**
- Modify: `schema.sql` `red_sammenlaeg_sted` (~4268-4345) og `red_flyt_fakta_sted` (~4440-4490)
- Test: `tests/sql/test-steder-navneform-detalje.sql`

**Interfaces:**
- Consumes: Task 1-2. Produces: uændrede signaturer.

- [ ] **Step 1: Tests (skal fejle), efter specens overgangstabel:**
  - Kildeform F og målform G har samme tekst. F er markeret med »nordre kor«, G er umarkeret med »koret«: sammenlægning → `PLACE_DETALJE_KONFLIKT`, og hinten nævner formen.
  - F er markeret med »koret«, G er umarkeret med »koret«: går igennem, og G er markeret bagefter.
  - F er markeret med `NULL`, G er umarkeret med `NULL`: går igennem, G er markeret, og målformens 7b-vagt rammer, når G er 7b-åben (ren markørændring).
  - G er markeret med `NULL`, F er umarkeret med »koret«: `PLACE_DETALJE_KONFLIKT`. G udfyldes aldrig.
  - Kildens navn som form på målet: G er markeret, og `p_detalje` er forskellig → `PLACE_DETALJE_KONFLIKT`. Er `p_detalje` `NULL` eller lig G's detalje, går det igennem uden ændring af G.
  - `red_flyt_fakta_sted` til en markeret målform: `p_detalje` forskellig → `PLACE_DETALJE_KONFLIKT`, `NULL` eller lig går igennem. Flytning væk fra en markeret form efterlader formens række uændret.
  - Redaktøren retter tilbage til bogens tekst (»nordre kor« → »koret«): rækken er stadig markeret, og en efterfølgende sammenlægning med en umarkeret tom form udfylder ikke.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér den faste regel (specens afsnit). De eksisterende konflikt- og 7b-regler for umarkerede rækker er uændrede. **Step 4:** Grønne, plus `test-steder-navneform.sql` og `test-steder-fase4.sh` er uændret grønne.
- [ ] **Step 5: Commit** `feat(db): sammenlægning og flytning ændrer aldrig en markeret detalje (#602)`.

### Task 4: Fortryd

**Files:**
- Modify: `schema.sql` `red_fortryd_change_set` (~12563-12900)
- Test: `tests/sql/test-steder-navneform-detalje.sql`

**Interfaces:**
- Consumes: Task 1-3. Produces: uændret signatur `red_fortryd_change_set(bigint, boolean)`.

- [ ] **Step 1: Tests (skal fejle):**
  - Fortryd af en rettelse genskaber (»koret«, `false`).
  - Gamle snapshots uden nøglen findes for INSERT, UPDATE og DELETE af `place_navneform`. De laves ved at slette nøglen `detalje_redaktion` fra `change_event.foer`/`efter` i testen. Når rækken siden er markeret, også efter en rettelse tilbage til samme tekst og for en markeret `NULL`, afvises fortryd uden force som divergens. Med `p_force => true` genskabes bogens tilstand med markør `false`.
  - Fortryd af en sammenlægning, der markerede G, efter en senere rettelse af G frem og tilbage til samme tekst → afvist uden force. Det gælder også, når rettelsen skete i et sæt, der var åbnet før sammenlægningen. »Nyere« afgøres af `change_event.seq` på rækken, og fortrudte sæt tæller ikke med.
  - `p_force => NULL` på en divergens → afvist (som `false`).
  - Fase 4-kørslens fortryd (`test-steder-fase4.sh`) er uændret grøn.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér specens afsnit »Fortryd og gamle snapshots« og reglen under overgangstabellen. Force kræver `p_force IS TRUE` alle steder, hvor der i dag står `NOT p_force` eller `p_force OR`. **Step 4:** Grønne + fuld `db-verify.sql`.
- [ ] **Step 5: Commit** `feat(db): fortryd respekterer redaktørens markerede detalje (#602)`.

### Task 5: Blokken, opgraderingstest, DDL-fortryd og CI

**Files:**
- Modify: `db-migrations.sql` (ny blok `-- BEGIN steder-navneform-detalje` … `-- END steder-navneform-detalje` sidst,
  med schema.sql's ændrede afsnit ordret og writerens ACL)
- Create: `tests/sql/test-steder-navneform-detalje-upgrade.sh` (mønster: `test-steder-kontekst-upgrade.sh`, base
  `7e712234`)
- Modify: `tests/sql/test-steder-navneform-upgrade.sh` (fastlås trin 1-2 og 5 til `SELF=7e712234` som
  `test-steder-kontekst-upgrade.sh`; nutidens katalog/verify kun i trin 3-4)
- Create: `docs/runbooks/2026-12-12-steder-navneform-detalje-ddl-fortryd.sql`
- Modify: `.github/workflows/ci.yml` (nyt opgraderingstrin efter navneform-trinnet ~816)

**Interfaces:**
- Consumes: Task 1-4's schema.sql-afsnit.

- [ ] **Step 1:** Skriv opgraderingstesten:
  - Trin 0: blokvagt.
  - Trin 1: frisk reference.
  - Trin 2: på base `7e712234` er enheden `steder-navneform` rød med den nye kolonne-/triggerkontrol. Derefter blokken alene med `-1`, så kataloget svarer til den friske reference og enheden er grøn, og blokken to gange er uændret.
  - Trin 3: hele `db-migrations.sql` to gange med en markeret fri detalje og en markeret `NULL` i basen (indsat efter første kørsel) giver grønt, og kataloget svarer til den friske reference.
  - Trin 4: fuld verify.
  - Trin 5: DDL-fortryd. Før blokken afvises den rent. Efter blokken afvises den, hvis en række er markeret, eller et `change_event`-snapshot har nøglen `detalje_redaktion`. Uden begge giver den basens katalog og funktionskroppe, og blokken igen giver den friske reference.
- [ ] **Step 2:** Kør → FAIL (blokken findes ikke). **Step 3:** Skriv blokken, runbooken og fastlåsningen af fase 3-testen. **Step 4:** Begge opgraderingstests grønne lokalt, og hele PostgreSQL-CI-jobbet køres lokalt
  (memory: kør hele CI-jobbet). **Step 5: Commit** `feat(db): blokken steder-navneform-detalje med opgraderingstest og
  DDL-fortryd (#602)`.

### Task 6: Dokumentation og 7b-besked

**Files:**
- Modify: `docs/decisions.md` (tilføjelse til linjen 2026-12-10 med garantiens nye ordlyd, jf. specens »Læk«)
- Create: `docs/runbooks/2026-12-12-steder-navneform-detalje.md` (prod: målinger før DDL, generalprøve, prod via
  projektejerens shell, `get_advisors`)
- Modify: `docs/runbooks/2026-12-11-steder-fase4.md` (øverst: værktøjerne er pensioneret til nye kørsler efter
  blokken; kvitteringen fra 12/12 fortrydes stadig via `red_fortryd_change_set`)

- [ ] **Step 1:** Skriv decisions-tilføjelsen og runbooken. Runbookens målinger før DDL er:
  - antal `change_event` på `place_navneform` pr. op;
  - at ingen snapshot bryder den nye regel;
  - antal levende 7b-efterbilleder for `place_navneform`, som skal være 0, ellers stop;
  - antal markerede rækker, som skal være 0.
- [ ] **Step 2:** Controlleren sender besked til 7b-sessionen (»DAA - import Walstorp og Muggele«) med S9-acceptkravet
  ordret fra specen.
- [ ] **Step 3: Commit** `docs(steder): decisions og prod-runbook for redaktørens detalje (#602)`.

## Efter planen

- Codex diff-review af hele grenen og Opus-afvejning. Derefter draft-PR `[MERGE IKKE – prod-DDL først]` med
  »mobil: ikke relevant, fordi kun database; redigering i web følger i opgave 13's web-PR«.
- Grøn CI → generalprøve → projektejerens ja → prod → merge → opgave 13's web-PR (fire handlinger + »Ret«/»Fjern« i
  navneformlisten).

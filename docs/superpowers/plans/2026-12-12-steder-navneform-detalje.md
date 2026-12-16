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
- Prods DB-SQL = commit `7e712234`: DB-filerne er byte-ens med `7dec19d4`, som prodloggen knytter fase 3-kørslen
  til (PR #693; `git diff --stat 7dec19d4 7e712234 -- schema.sql db-rls.sql db-verify.sql db-migrations.sql` er tom).
- Task 1-4 verificeres på frisk base (bootstrap + `schema.sql` + `db-rls.sql`) med de nævnte SQL-tests og fuld verify via
  `tests/sql/run-db-verify-disposable.sql`; fuld migrationsparitet og opgraderingstests er først en gate i Task 5.
  Grenen pushes først efter Task 5, så CI ser aldrig en mellemtilstand.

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
- Modify: `db-migrations.sql` fase 3-blokkens datablok (`place_navneform_detalje_data`, ~57954)
- Modify: `tests/sql/test-steder-navneform.sql` (to eksakte forventninger: kolonnelisten i fysisk rækkefølge ~102 og
  `red_sted_navneformer`'s JSON ~541 får `detalje_redaktion`)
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
  - Verify-enheden `steder-navneform` er grøn med en markeret fri detalje i basen og rød (præcis VERIFY_FAILED-tekst,
    rullet tilbage) med en markeret række, hvis detalje er tom (`E'\t'`, indsat med triggeren slået fra i testen).
- [ ] **Step 2:** Kør testen på frisk base (bootstrap + `schema.sql` + `db-rls.sql`, som CI's PostgreSQL-job) → FAIL.
- [ ] **Step 3: Implementér:**
  - `CREATE TABLE` får kolonnen **sidst** (samme fysiske rækkefølge som `ADD COLUMN` på en opgraderet base), og der står `ALTER TABLE … ADD COLUMN IF NOT EXISTS` lige efter (idempotent). Opdatér de to forventninger i `test-steder-navneform.sql`.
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
  (red_*-vagtens `v_authenticated`-liste ~3204; enheden `c1` udelader `red_*`), `db-migrations.sql`' tidlige ACL-liste
  (~18953, med `to_regprocedure`, fordi funktionen kan mangle dér)
- Test: `tests/sql/test-steder-navneform-detalje.sql`

**Interfaces:**
- Consumes: Task 1's kolonne.
- Produces: `public.red_ret_navneform_detalje(bigint, text) RETURNS jsonb` (se Global Constraints).

- [ ] **Step 1: Tests (skal fejle).** Der bruges en form med bogdetalje »koret« (»koret i Testrup Kirke«), koblet til to fakta: ét synligt og ét for en levende person.
  - Ret til »nordre kor«: retur `detalje = 'nordre kor'`, `detalje_redaktion = true`, `antal_fakta = 2`. Der er ét nyt `change_set` (domæne `steder`) med én `change_event` på `place_navneform`.
  - Fjern (`NULL`) og fjern med `'   '`, på hver sin fixture-form: detalje `NULL`, markør `true`.
  - Gentaget fjernelse → `PLACE_DETALJE_INGEN`. En form uden detalje → `PLACE_DETALJE_INGEN`.
  - No-op på en **umarkeret** bogdetalje (samme tekst »koret«): intet nyt `change_set`, markøren stadig `false`, samme
    returfelter. Samme tekst igen efter en rettelse (`'nordre kor'`): intet nyt `change_set`.
  - 201 tegn → `PLACE_DETALJE_FOR_LANG`, og 200 tegn godtages. `E'\t'` og `E'­'` (blød bindestreg) →
    `PLACE_DETALJE_TOM`.
  - `REPEATABLE READ` uden forhåndslås → `PLACE_ISOLATION` (0A000), også før opslag af et ukendt id (mønster
    ~2434 i `test-steder-navneform.sql`).
  - Kald med et allerede åbent ændringssæt: hændelsen lander i det sæt. `app.change_set_id` nulstilles mellem
    uafhængige kald i testen.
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
  Hver forventning skal **fejle med fase 3-writerne og bestå efter ændringen**: fase 3 udfylder eller accepterer, hvor de nye regler afviser eller lader stå. En forskellig detalje, der ikke er `NULL`, giver allerede konflikt i dag, så målene er en ukoblet, markeret `NULL`, hvor den gamle udfyldning ville ske.
  - Kildeform F og målform G har samme tekst. F er umarkeret med »koret«, G er ukoblet og markeret med `NULL`: sammenlægning → `PLACE_DETALJE_KONFLIKT`, og begge rækker står urørte.
  - F er markeret med »koret«, G er umarkeret med »koret«: går igennem, og G er markeret bagefter.
  - F er markeret og ukoblet med `NULL`, G er umarkeret med `NULL`, og `opslag` er ens: går igennem, og G er markeret. Er G 7b-åben, afviser målformens 7b-vagt (ren markørændring).
  - F er markeret med »nordre kor«, G er umarkeret og uden detalje: `PLACE_DETALJE_KONFLIKT` med en `PG_EXCEPTION_HINT`, der siger, at den markerede side skal fortrydes eller formerne ikke lægges sammen.
  - Kildens navn som form på målet, hvor G er ukoblet og markeret med `NULL`: `p_detalje = 'koret'` → `PLACE_DETALJE_KONFLIKT`. `p_detalje = NULL` går igennem uden ændring af G.
  - `red_flyt_fakta_sted` til en ukoblet målform, der er markeret med `NULL`: `p_detalje = 'koret'` → `PLACE_DETALJE_KONFLIKT`, og `NULL` går igennem uden ændring. Flytning væk fra en markeret form efterlader formens række uændret.
  - Redaktøren retter tilbage til bogens tekst (»nordre kor« → »koret«, markeret). En sammenlægning med en umarkeret form med samme tekst og »koret« går igennem, og markøren følger. En sammenlægning med en umarkeret form uden detalje og koblinger afvises med `PLACE_DETALJE_KONFLIKT`, og begge rækker står urørte.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér den faste regel (specens afsnit). De eksisterende konflikt- og 7b-regler for umarkerede rækker er uændrede. **Step 4:** Grønne, plus `test-steder-navneform.sql` og `test-steder-fase4.sh` er uændret grønne.
- [ ] **Step 5: Commit** `feat(db): sammenlægning og flytning ændrer aldrig en markeret detalje (#602)`.

### Task 4: Fortryd

**Files:**
- Modify: `schema.sql` `red_fortryd_change_set` (~12563-12900): tre force-steder — identitetens forscan ~12647
  (`(p_force IS TRUE) OR CASE ce.op`, så `WHERE` vælger de samme rækker som før, også ved `NULL`) og de to
  divergensgrene ~12776/~12786 (`IF p_force IS NOT TRUE`)
- Modify: `db-verify.sql` ~1922 og `tests/sql/test-1939-v50-c3-identity-invariants.sql` ~204 (kræver i dag literalen
  `p_force OR CASE ce.op`; opdatér til den nye tekst med låserækkefølgen intakt)
- Test: `tests/sql/test-steder-navneform-detalje.sql`

**Interfaces:**
- Consumes: Task 1-3. Produces: uændret signatur `red_fortryd_change_set(bigint, boolean)`.

- [ ] **Step 1: Tests (skal fejle):**
  - Fortryd af en rettelse genskaber (»koret«, `false`) i én skrivning. Fortryd af en ny fjernelse genskaber den frie tekst med `true`.
  - **Gamle snapshots uden nøglen.** Testbasens ejer fjerner nøglen `detalje_redaktion` fra `foer`/`efter`, kun for de valgte hændelser. En manglende side forbliver SQL-`NULL`. Derefter kaldes RPC'en som redaktør. Rækken er siden markeret, også efter en rettelse tilbage til samme tekst, og for en markeret `NULL`:
    - INSERT-inversen afvises uden force. Med force slettes rækken.
    - UPDATE-inversen afvises uden force. Med force genskabes bogens detalje og `false` i samme skrivning.
    - DELETE-inversen genskaber en fraværende række uden force, med markør `false`.
  - Fortryd af en sammenlægning, der markerede G, efter en senere rettelse af G frem og tilbage til samme tekst → afvist uden force. Der er en afgørende variant, hvor rettelsen sker i et genoptaget sæt, der blev åbnet før sammenlægningen, så den senere hændelse har lavere lokal `seq` end sammenlægningens: også afvist. »Nyere« afgøres af `change_event.id` for samme `(tabel, row_pk)`, og `seq DESC` bruges stadig til inverserne inden for sættet. Er det senere sæt faktisk fortrudt, ignoreres det, og fortryd går igennem.
  - `p_force => NULL` på en almindelig rækkedivergens og på kaskadesletning af en nyere `fact_stedform` → afvist som ved `false`. Identitetens forscan vælger de samme rækker ved `NULL` som ved `false`.
  - `test-steder-fase4.sh` er uændret grøn. Beviset for en **gammel** kvittering ligger i Task 5.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér specens afsnit »Fortryd og gamle snapshots« og reglen under overgangstabellen. Force kræver `p_force IS TRUE` alle steder, hvor der i dag står `NOT p_force` eller `p_force OR`. **Step 4:** Grønne + fuld `db-verify.sql`.
- [ ] **Step 5: Commit** `feat(db): fortryd respekterer redaktørens markerede detalje (#602)`.

### Task 5: Blokken, opgraderingstest, DDL-fortryd og CI

**Files:**
- Modify: `db-migrations.sql` (ny blok `-- BEGIN steder-navneform-detalje` … `-- END steder-navneform-detalje` sidst,
  med schema.sql's ændrede afsnit ordret og writerens ACL)
- Create: `tests/sql/test-steder-navneform-detalje-upgrade.sh` (mønster: `test-steder-kontekst-upgrade.sh`, base
  `7e712234`)
- Modify: `tests/sql/test-steder-navneform-upgrade.sh`. Førbasen er stadig `a2ce435c`. Hele enkeltbloksporet fastlåses til `SELF=7e712234` med historiske DB-filer fra `git show`:
  - deploy-udsnittet, referencen, verify-enheden, SQL-testene og DDL-fortryd i trin 1, 2 og 5. Trin 2e kører den historiske `test-steder-navneform.sql`, som udtrækkes sammen med `tests/sql/fixtures/` fra `SELF` med bevaret relativ placering, fordi testen bruger `\ir fixtures/kalder-matrix.sql`;
  - trin 4 kører `SELF`'s fulde verify;
  - trin 3 sammenligner med en separat nutidig reference efter begge blokke.
  Konteksttestens krav om byte-lighed mellem historisk og nutidig verify-enhed kopieres ikke. Aktiveres 7b-trin 6, bruger det fase 3-enheden, kombineret uden detaljeblokken.
- Create: `docs/runbooks/2026-12-12-steder-navneform-detalje-ddl-fortryd.sql`
- Create: `docs/runbooks/2026-12-12-steder-navneform-detalje-foer.sql`, før-DDL-målingerne fra Task 6, Step 1, som én fil. Den kører på fase 3, og 7b-nulvagten stopper med en fejl, hvis tallet ikke er 0. Den samme fil bruges af opgraderingstesten og prod-runbooken.
- Modify: `.github/workflows/ci.yml` (nyt opgraderingstrin efter navneform-trinnet ~816)

**Interfaces:**
- Consumes: Task 1-4's schema.sql-afsnit.

- [ ] **Step 1:** Skriv opgraderingstesten:
  - Trin 0: blokvagt.
  - Trin 1: frisk reference.
  - Trin 2: Base `7e712234`. Først bindes fase 3-kataloget: det svarer til en reference bygget fra `7e712234`'s filer.
    - Der seedes en bogdetalje og en **syntetisk fase 3-kvittering**: en sammenlægning med fase 3-writeren, hvis sæt gemmes.
    - Enheden `steder-navneform` er rød med den nye kolonne-/triggerkontrol.
    - Blokken køres alene med `-1`: kataloget svarer til den friske reference, enheden er grøn, og bogdetaljen er uændret med markør `false`.
    - Blokken to gange giver uændret katalog.
    - Kvitteringen fortrydes efter blokken på to kopier af samme fase 3-tilstand. Testen kontrollerer først, at kvitteringen har et efterbillede for den form, der rettes. På kopi 1 går fortryd igennem uden en senere rettelse. På kopi 2 rettes detaljen frem og tilbage til samme tekst, så rækken kun afviger ved markøren, og så afvises fortryd uden force.
    - 7b-nulvagten (Task 5's `docs/runbooks/2026-12-12-steder-navneform-detalje-foer.sql`) er grøn på basen. På en kopi med ét syntetisk `place_navneform`-efterhash for en eksisterende række stopper den, før kolonnen tilføjes.
  - Trin 3: Hele `db-migrations.sql` køres to gange. En markeret fri detalje og en markeret `NULL` indsættes efter første kørsel. Begge kørsler er grønne, de to rækkers tekst og markør er ordret uændrede, og kataloget svarer til den friske reference.
  - Trin 4: Fuld nutidig verify (`run-db-verify-disposable.sql`).
  - Trin 5: DDL-fortryd.
    - Før blokken afvises den rent.
    - Efter blokken prøves to afvisninger hver for sig: en markeret række uden ny historik, og en snapshotnøgle, hvor ingen række er markeret. Begge kræver uændret data, historik og katalog.
    - Uden begge giver den basens katalog og funktionskroppe, inklusive fase 3's GDPR-registerfunktion. Låsene tages før datavagterne. Kører blokken igen, svarer kataloget til den friske reference.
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

- [ ] **Step 1:** Skriv decisions-tilføjelsen og runbooken. Runbooken henviser til `…-foer.sql` fra Task 5, som skal indeholde følgende og kunne køre på fase 3, hvor kolonnen mangler:
  - antal `change_event` på `place_navneform` pr. op;
  - for begge snapshotsider (`foer` og `efter`): antal med en detalje, der er tom eller står uden for formens ordlyd (`private.stedform_norm`), som skal være 0;
  - **nulvagt for 7b-hash:** antal gemte `place_navneform`-efterhashes (sidste hash pr. batch og nøgle, schema.sql ~29100/~29300) med en eksisterende række, som skal være 0, ellers stop, fordi den nye kolonne ændrer hashen, også når den er `false`. Nulvagten prøves i opgraderingstesten med én syntetisk påvirket række;
  - åbent 7b-vindue (`private.kortred_7b_aaben`-grundlaget, ~30151) som separat oplysning;
  - antal markerede rækker kun efter DDL, så den ikke fejler på fase 3.
- [ ] **Step 2:** Controlleren sender besked til 7b-sessionen (»DAA - import Walstorp og Muggele«) med S9-acceptkravet
  ordret fra specen.
- [ ] **Step 3: Commit** `docs(steder): decisions og prod-runbook for redaktørens detalje (#602)`.

## Efter planen

- Codex diff-review af hele grenen og Opus-afvejning. Derefter draft-PR `[MERGE IKKE – prod-DDL først]` med
  »mobil: ikke relevant, fordi kun database; redigering i web følger i opgave 13's web-PR«.
- Grøn CI → generalprøve → projektejerens ja → prod → merge → opgave 13's web-PR (fire handlinger + »Ret«/»Fjern« i
  navneformlisten).

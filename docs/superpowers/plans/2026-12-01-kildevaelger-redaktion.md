# Kildevælger i Redaktion (#389) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** En redaktør kan binde en rettelse eller ny oplysning til bog + trykt side og sige, om det er bogens ord eller egen vurdering; databasen omregner siden, og læseren regner kun bogens ord som udgavens tekst.

**Architecture:** To private hjælpere i databasen (omvendt sidekort og citation-bygger) bruges af fire `red_*`-writers med tre nye, valgfrie parametre. Valget gemmes i `citation.kvalitet` (`primær`/`sekundær`), og `public_person_facts` returnerer det. Den delte kerne (`@daa/core`) anvender reglen i udgavevisningen og stamtræets »forældre ukendt«; web's Redaktion får én `KildeFelt`-komponent fire steder.

**Tech Stack:** PostgreSQL 17 (plpgsql, Supabase), TypeScript/React (Vite, vitest, Playwright), `@daa/core`, React Native (kun type + indlæser).

**Spec:** `docs/superpowers/specs/2026-12-01-kildevaelger-redaktion-design.md` (godkendt 1/12-2026). Læs den før hver opgave.

## Global Constraints

- `schema.sql` er source of truth; `db-migrations.sql` er idempotent og køres to gange i CI (`ci.yml:267-268`); prod tager kun den navngivne blok (`-- BEGIN kildevaelger-389` … `-- END kildevaelger-389`, sidst i filen).
- Prod-DDL deployes af projektejeren **før** web-merge. Ingen data ændres. PR-titel forrest: `[MERGE IKKE – prod-DDL først]`.
- Nye parametre sidst, i denne rækkefølge: `p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL, p_bogens_ord boolean DEFAULT NULL`.
- `citation.kvalitet`: bogens ord → `'primær'`; min vurdering → `'sekundær'`; bundet ikke-`DAA-udgave` → `'sekundær'`; ubundet → NULL (som i dag).
- Læserregel (i databasen, `public_person_facts.udgavens_ord`): `a.uforanderlig OR c.kvalitet IS DISTINCT FROM 'sekundær'`; en citation er udgavens egen, når den peger på udgaven og `udgavens_ord` er sand. En importeret påstand tæller altid.
- Sideform efter normalisering: `^[1-9][0-9]{0,8}(-[1-9][0-9]{0,8})?$`; mellemrum fjernes, `–` → `-`, foranstillede nuller fjernes, `N-N` → `N`, omvendt interval afvises.
- Fejl: `ERRCODE '22023'`, besked = kode + `: ` + dansk tekst med kilde og side. Koder: `KILDE_SIDE_UGYLDIG`, `KILDE_SIDE_UDEN_FOR_SIDEKORT`, `KILDE_SIDE_FLERTYDIG`, `KILDE_UKENDT`, `KILDE_SIDE_UDEN_KILDE`, `KILDE_BOGENS_ORD_MANGLER`, `KILDE_KUN_FAKTA`.
- Hjælperne: `REVOKE ALL … FROM PUBLIC, anon, authenticated, service_role`; ingen klient-EXECUTE.
- Ny/ændret `red_*`-signatur: fire ACL-steder — `db-rls.sql`, `db-verify.sql`, `db-migrations.sql`'s ACL-blok og vagten `$public_red_revoke$` (`db-migrations.sql:~18807`).
- Eksempeldata i tests og docs er opdigtede (repoet er offentligt); brug negative id'er i SQL-fixtures som i `tests/sql/test-redaktion-oplysning.sql`.
- UI-tekster (ordret): »Bogen siger dette (rettet læsning)«, »Min vurdering, med henvisning til bogen«, »Note (offentlig — ingen interne bemærkninger)«, »Den gemte side (PDF {n}) kunne ikke omregnes. Skriv den trykte side.«, »Siden er ikke kontrolleret i prøvetilstand«, visning »(vurdering)«.
- Commits: Conventional Commits, dansk beskrivelse, ingen Claude-attribution, én commit pr. opgave. Mobil (`mobile/`) får kun type/indlæser i denne leverance; skærm i #551.
- Aldrig læs `work_presens*/` eller `~/.private`.

## Review Focus

1. **Ret af en importeret påstand, hvor siden ikke kan omregnes** (PDF-side uden for sidekortet eller ikke-numerisk ældre side): bogen forudfyldes, siden står tom med advarslen, og gem uden side giver citation med `side` NULL — aldrig den gamle PDF-side som trykt side. Test i Task 9.
2. **DAA-udgave valgt uden valg af »bogens ord / min vurdering«**: knappen Gem er spærret i web, og databasen afviser (`KILDE_BOGENS_ORD_MANGLER`), hvis en anden klient sender det. Test i Task 2 og Task 8.
3. **Kald fra gammel web efter DDL** (kun `p_kilde_fritekst`, positionelle 9-argument-kald): præcis samme citation som i dag (`source_id` NULL, `'(kilde mangler)'` eller fritekst, `kvalitet` NULL). Test i Task 2 og Task 5.
4. **»Min vurdering« på en importeret 1939-påstand, der vælges som konklusion**: 1939-visningen viser stadig importens tekst som udgavens, ikke redaktørens, og der kommer intet »✓ også i DAA 1939« ud fra vurderingen. Test i Task 6.
5. **Formular med databasefejl**: formularen lukker ikke, fejlen står ved kildefeltet, og det indtastede bevares. Test i Task 9.

---

### Task 1: Omvendt sidekort og citation-bygger (database)

**Files:**
- Modify: `schema.sql` (efter `public.source_trykt_side`, ~3450)
- Create: `tests/sql/test-kildevaelger.sql`
- Modify: `.github/workflows/ci.yml` (føj `psql -v ON_ERROR_STOP=1 -f tests/sql/test-kildevaelger.sql` til begge lister ved `test-ocr-paastand.sql`, ~275 og ~329)

**Interfaces:**
- Produces: `private.source_pdf_side(p_source_id bigint, p_trykt text) RETURNS text` (STABLE, SECURITY INVOKER, `SET search_path=public,pg_catalog`); NULL ind → NULL ud.
- Produces: `private.red_kildecitation(p_source_id bigint, p_side_trykt text, p_bogens_ord boolean, p_kilde_fritekst text, OUT source_id bigint, OUT side text, OUT citat_tekst text, OUT kvalitet text)` (STABLE).

- [ ] **Step 1: Skriv de fejlende tests** i `tests/sql/test-kildevaelger.sql` (én `BEGIN … ROLLBACK` pr. afsnit, `\set ON_ERROR_STOP on`, slut med `\echo OK test-kildevaelger`). Fixture: `source(-38901,'DAA-udgave','Test 1939','DAA T1939',1939)` med sidekort `[{"pdf_fra":490,"pdf_til":545,"trykt_fra":1},{"pdf_fra":547,"pdf_til":548,"trykt_fra":57},{"pdf_fra":550,"pdf_til":555,"trykt_fra":59},{"pdf_fra":571,"pdf_til":598,"trykt_fra":65}]`; `source(-38902,'DAA-udgave',…)` uden sidekort; `source(-38903,'genealogi-database',…)`; `source(-38904,'DAA-udgave',…)` med flertydigt sidekort `[{"pdf_fra":10,"pdf_til":19,"trykt_fra":1},{"pdf_fra":30,"pdf_til":39,"trykt_fra":1}]`. Assertions:
  - `source_pdf_side(-38901,'55')='544'`, `'90'`→`'596'`, `' 5 5 '`→`'544'`, `'055'`→`'544'`, `'55–56'`→`'544-545'`, `'55-55'`→`'544'`, `'56-58'`→`'545-548'` (hen over PDF-hul 546)
  - `source_pdf_side(-38902,'0012')='12'`, `'12-14'`→`'12-14'`
  - fejlkoder: `'93'` på -38901 → `KILDE_SIDE_UDEN_FOR_SIDEKORT`; `'5'` på -38904 → `KILDE_SIDE_FLERTYDIG`; `'0'`, `'xii'`, `'56-55'`, `''` → `KILDE_SIDE_UGYLDIG` (på både -38901 og -38902)
  - ombytning: for t i `1..92` på -38901: `public.source_trykt_side(-38901, private.source_pdf_side(-38901, t::text)) = t::text`
  - `red_kildecitation(NULL,NULL,NULL,NULL)` = `(NULL,NULL,'(kilde mangler)',NULL)`; `(NULL,NULL,NULL,'DAA 1939 s. 3')` = `(NULL,NULL,'DAA 1939 s. 3',NULL)`
  - `red_kildecitation(-38901,'55',true,NULL)` = `(-38901,'544',NULL,'primær')`; `(-38901,'55',false,'nr. 5')` = `(-38901,'544','nr. 5','sekundær')`; `(-38903,'7',NULL,NULL)` = `(-38903,'7',NULL,'sekundær')`; `(-38901,NULL,true,NULL)` = `(-38901,NULL,NULL,'primær')`
  - fejlkoder: `(-38901,'55',NULL,…)` → `KILDE_BOGENS_ORD_MANGLER`; `(NULL,'55',…)` og `(NULL,NULL,true,…)` → `KILDE_SIDE_UDEN_KILDE`; `(-99999,…)` → `KILDE_UKENDT`
  - ACL: `has_function_privilege('anon'|'authenticated'|'service_role', 'private.source_pdf_side(bigint,text)', 'EXECUTE')` er falsk; samme for `red_kildecitation`.

- [ ] **Step 2: Kør og se dem fejle.** Frisk base: `createdb t && psql -d t -f tests/sql/evidence-promotion-bootstrap.sql && psql -d t -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions' && psql -d t -f schema.sql && psql -d t -f db-rls.sql`; `psql -X -v ON_ERROR_STOP=1 -d t -f tests/sql/test-kildevaelger.sql` → FAIL (`function private.source_pdf_side … does not exist`).

- [ ] **Step 3: Implementér de to funktioner i `schema.sql`.** `source_pdf_side`: normalisér, validér form, slå `sidekort` op; uden sidekort returnér normaliseret; med sidekort omregn hver ende via segmenter med `trykt_fra <= t <= trykt_fra + (pdf_til - pdf_fra)`, 0 træf → `KILDE_SIDE_UDEN_FOR_SIDEKORT`, >1 → `KILDE_SIDE_FLERTYDIG`; returnér `a` eller `a-b`. `red_kildecitation` efter reglerne i Global Constraints og specens afsnit »Ny hjælper `private.red_kildecitation`«. REVOKE som i Global Constraints.

- [ ] **Step 4: Kør igen** → `OK test-kildevaelger`. Kør også `tests/sql/run-db-verify-disposable.sql` på basen → rc 0.

- [ ] **Step 5: Commit** `feat(db): omvendt sidekort og citation-bygger til kildevælgeren (#389)` (stage `schema.sql`, `tests/sql/test-kildevaelger.sql`, `.github/workflows/ci.yml`).

### Task 2: Fire writers tager kilde, trykt side og bogens ord

**Files:**
- Modify: `schema.sql` — `red_upsert_fakta` (~7767), `red_tilfoej_oplysning` (~7820), `red_opret_fakta` (~7853), `red_edit_oplysning` (~7916); kommentaren »PoC: kilde er fritekst« (~7762)
- Modify: `db-rls.sql`, `db-verify.sql` (GRANT/forventede signaturer for de fire)
- Modify: `tests/sql/test-kildevaelger.sql`

**Interfaces:**
- Consumes: `private.red_kildecitation` (Task 1).
- Produces: de fire funktioner med nye parametre sidst: `…, p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL, p_bogens_ord boolean DEFAULT NULL`; returværdier uændrede.

- [ ] **Step 1: Skriv fejlende tests** (afsnit »writers« i `test-kildevaelger.sql`; redaktør-uid og `SET LOCAL ROLE authenticated` som `test-redaktion-oplysning.sql:10-21`; nulstil `app.change_set_id` før hvert kald). For hver af de fire writers:
  - bundet: `red_tilfoej_oplysning(v_fact,'X',p_source_id=>-38901,p_side_trykt=>'55',p_bogens_ord=>false,p_kilde_fritekst=>'nr. 5')` → citation `(source_id,side,citat_tekst,kvalitet)=(-38901,'544','nr. 5','sekundær')`
  - kun fritekst (gammel web): `red_upsert_fakta('person',-41001,'navn','X',NULL,NULL,NULL,NULL,'DAA 1939 s. 3')` (positionelt, 9 argumenter) → `(NULL,NULL,'DAA 1939 s. 3',NULL)`; uden kilde → `'(kilde mangler)'`
  - afvist: DAA-udgave uden `p_bogens_ord` → `KILDE_BOGENS_ORD_MANGLER`, og `SELECT count(*) FROM change_set` er uændret efter fejlen (fang i `BEGIN … EXCEPTION`)
  - `red_edit_oplysning` på en relationspåstand med `p_source_id` → `KILDE_KUN_FAKTA`; uden kilde virker den som i dag
  - `red_set_media_rettigheder(…, p_kilde_fritekst=>'x')` virker uændret
  - præcis én overload: `SELECT count(*) FROM pg_proc WHERE proname='red_upsert_fakta' AND pronamespace='public'::regnamespace` = 1 (samme for de tre andre)
  - »Fortryd«: `red_fortryd_change_set` på et bundet `red_tilfoej_oplysning` fjerner påstand og citation (mønster fra eksisterende fortryd-tests).

- [ ] **Step 2: Kør** → FAIL (`function … does not exist` / forkert antal argumenter).

- [ ] **Step 3: Implementér.** Erstat definitionen i `schema.sql` (frisk build; DROP af gamle signaturer hører til Task 5's blok). Kald `private.red_kildecitation(...)` efter rolletjekket (i `red_edit_oplysning`: efter `forældrefamilie`-tjekket; afvis `p_source_id` for `v_old.target_type='relation'` med `KILDE_KUN_FAKTA`, før `begin_change_set`); citationens INSERT bruger de fire OUT-værdier. Opdatér GRANT-linjerne i `db-rls.sql` og signaturlisterne i `db-verify.sql` (red_*-vagten og c1-listen, hvis de nævner argumenttyper).

- [ ] **Step 4: Kør** `test-kildevaelger.sql`, `test-redaktion-oplysning.sql`, `test-paastand-rettelse.sql` og `run-db-verify-disposable.sql` på en frisk base → alle grønne.

- [ ] **Step 5: Commit** `feat(db): redaktionens writers binder kilde, trykt side og bogens ord (#389)`.

### Task 3: OCR tager aldrig en redaktionel påstand for importens

**Files:**
- Modify: `schema.sql` — OCR-arket (`selected_assertions`/`cited_assertions`/`field_candidates`, ~242-300), `red_ret_ocr_felt` (~2089), `red_ret_ocr_paastand` (~11921-11927)
- Modify: `tests/sql/test-kildevaelger.sql` (afsnit »ocr«)

**Interfaces:**
- Consumes: writers fra Task 2 (til at lave en bundet redaktørrettelse i fixturen).

- [ ] **Step 1: Skriv fejlende test.** Fixture: person med stabilt eksternt anker til -38901 (mønster fra `tests/sql/test-ocr-paastand.sql`), importeret `navn`-påstand (`uforanderlig`, citation `-38901`, `kvalitet 'primær'`, valgt); redaktøren laver `red_edit_oplysning(<import>,'Rettet',p_source_id=>-38901,p_side_trykt=>'3',p_bogens_ord=>true)`, så rettelsen er valgt og bundet. Forvent: `red_ret_ocr_felt(...)` → `OCR_ASSERTION_AMBIGUOUS`; `red_ret_ocr_paastand(<rettelsen>,…)` → afvist som i dag for redaktionelle (`:11908`), og `red_ret_ocr_paastand(<import>,…)` rejser **ikke** `PAASTAND_BRUG_KVALITETSARK`; OCR-arket for personen tilbyder ikke rettelsens id som rettelsesmål. Kontrol uden redaktørrettelse: alle tre opfører sig som i dag.

- [ ] **Step 2: Kør** → FAIL (arket/felt-rettelsen finder rettelsen).

- [ ] **Step 3: Implementér:** `a.uforanderlig` som betingelse dér, hvor de tre steder vælger »importens påstand« (felt-rettelsens `c`-CTE, `red_ret_ocr_paastand`'s `a2`-delvalg, arkets kandidat-CTE — tilføj `a.uforanderlig` til `selected_assertions`' kolonner og filtrér ved kandidatvalget, så visningen af valgt værdi er uændret).

- [ ] **Step 4: Kør** `test-kildevaelger.sql`, `test-ocr-paastand.sql`, `test-paastand-rettelse.sql`, `test-review37-y1-udsnit.sql` → grønne; `test-person-facts.sql` i writer_1939-opsætningen (se Task 4) → grøn.

- [ ] **Step 5: Commit** `fix(db): OCR-rettelsen rammer kun importerede påstande (#389)`.

### Task 4: `public_person_facts` returnerer `udgavens_ord`

**Files:**
- Modify: `schema.sql` (`public.public_person_facts`, ~23617; tilføj `udgavens_ord boolean` sidst i RETURNS TABLE)
- Modify: `tests/sql/fixtures/public_person_facts_reference.sql` (samme kolonne)
- Modify: `tests/sql/test-kildevaelger.sql` (afsnit »læser«)

**Interfaces:**
- Produces: `public_person_facts(p_person_ids bigint[])` med ny sidste kolonne `udgavens_ord boolean` (= `a.uforanderlig OR c.kvalitet IS DISTINCT FROM 'sekundær'`); grants og input-loft (`PUBLIC_PERSON_FACTS_FOR_MANGE_ID`) uændrede.

- [ ] **Step 1: Test:** som anon (`SET LOCAL ROLE anon`, ingen uid) på en afdød, offentlig fixture-person med en importeret `'primær'`, en importeret `'sekundær'` (som et fremtidigt script kunne lave), en redaktionel NULL og en redaktionel »min vurdering« (`'sekundær'`) → `udgavens_ord` er sand, sand, sand hhv. falsk; 21 id'er via REST-simulering (`set_config('request.method','POST',true)`) → `PUBLIC_PERSON_FACTS_FOR_MANGE_ID`; grants: anon og authenticated har EXECUTE.
- [ ] **Step 2: Kør** → FAIL.
- [ ] **Step 3: Implementér** (`DROP FUNCTION public.public_person_facts(bigint[])` + `CREATE` + samme `REVOKE/GRANT`; i `schema.sql` er det en ren redefinition). Opdatér referencefixturen, så den eksisterende rækkeligheds-test fortsat sammenligner alle kolonner.
- [ ] **Step 4: Kør** `test-kildevaelger.sql` → grøn, og `test-person-facts.sql` (bruger referencefixturen; kører i CI-jobbet »DAA 1939 v50 writer« på basen `writer_1939`, `ci.yml:~683` — genskab jobbets opsætning lokalt) → grøn.
- [ ] **Step 5: Commit** `feat(db): læserens faktaopslag siger, om en citation er bogens ord (#389)`.

### Task 5: Prod-blok og opgraderingstest

**Files:**
- Modify: `db-migrations.sql` — ny blok `-- BEGIN kildevaelger-389` … `-- END kildevaelger-389` sidst; ACL-blokken; vagten `$public_red_revoke$` (kender gamle **og** nye signaturer)
- Create: `tests/sql/test-kildevaelger-upgrade.sh` (mønster: `tests/sql/test-publiceringsgate-opslag-upgrade.sh`)
- Modify: `.github/workflows/ci.yml` (nyt trin ved »Opgradering fra prods skema (publiceringsgatens opslag …)«, ~757)

**Interfaces:**
- Consumes: alt fra Task 1-4 (blokken indeholder de endelige kroppe).
- Produces: blokken, som projektejeren deployer alene i én transaktion (`psql -1`).

- [ ] **Step 1: Skriv opgraderingstesten** (args: `<db> <prod-commit>`; prod-commit = den commit, `docs/database-current-state.md` angiver som prods SQL ved udførelsen — tjek `origin/main` for parallelle DB-ændringer først). Den skal: bygge frisk reference (bootstrap + schema + rls) og prod-formet base (`git show <commit>:…`, db-migrations to gange); køre blokken med `psql -1`; kontrollere kataloget = frisk (`tests/sql/inspect-catalog-parity.sql` + `check-catalog-parity.sh`); **præcis én overload** pr. navn for de fire writers og `public_person_facts` efter blokken og efter en ny kørsel af hele `db-migrations.sql` (to gange); gamle navngivne og positionelle 9-argument-kald virker; `run-db-verify-disposable.sql` grøn; blokken to gange ændrer intet; blokkens sætninger kun de forventede (sætningsvagt som i #550).
- [ ] **Step 2: Kør** → FAIL (blokken findes ikke).
- [ ] **Step 3: Skriv blokken** med `SET LOCAL lock_timeout='2s'; SET LOCAL statement_timeout='30s';` først og `TO DEFAULT` sidst; DROP af de gamle signaturer (9-arg for de tre, 4-arg for `red_edit_oplysning`, gammel `public_person_facts`) og CREATE af de endelige; hjælpere; OCR-ændringerne; ACL. Opdatér `$public_red_revoke$`.
- [ ] **Step 4: Kør** testen lokalt (egen klynge: `initdb -U postgres --locale-provider=icu --icu-locale=en-US-u-ka-shifted`, port ≠ 5432, `PGHOST`/`PGPORT` sat i samme kommando) → `KILDEVAELGER_UPGRADE_OK`; kør også hele CI's PostgreSQL-trin med schema + migrations ×2 lokalt.
- [ ] **Step 5: Commit** `feat(db): prod-blok kildevaelger-389 med opgraderingstest (#389)`.

### Task 6: Kerne — udgavens egne ord og stamtræets kilde

**Files:**
- Modify: `packages/core/src/personFacts.ts` (`PublicPersonFactRow.udgavens_ord?: boolean | null`)
- Modify: `packages/core/src/editionFacts.ts` (`erEgen` ~151, `udgaveForRaekker` ~136-142)
- Modify: `packages/core/src/generations.ts` (`buildParentsUnknown`, citations-typen)
- Modify: `web/src/data/model.ts` (~235), `mobile/src/data/load.ts` (~643)
- Test: `packages/core/src/__tests__/editionFacts.test.ts`, `packages/core/src/__tests__/generations.test.ts`

**Interfaces:**
- Produces: `export function erUdgavensOrd(r: { udgavens_ord?: boolean | null }): boolean` (falsk kun når `udgavens_ord === false`; manglende felt = sand, så gammel DB-form virker) i `editionFacts.ts`.
- Produces: `buildParentsUnknown`'s citations-element `{ assertion_id; citat_tekst: string | null; source_id?: number | string | null; side_trykt?: string | null; source?: { udgave: string | null; titel: string | null } | null }`; kildeteksten er `` `${udgave ?? titel}, s. ${side_trykt}` `` (uden side: kun udgave/titel), når `source_id` er sat, ellers `citat_tekst`.

- [ ] **Step 1: Fejlende tests:** (a) påstand med `source_id`=1939-udgaven og `udgavens_ord:false` er ikke 1939's egen → vises under »Andre udsagn«, og 2018-20-visningen får intet »✓ også i DAA 1939« fra den; med `true` og uden feltet er den egen (som i dag); (b) redaktøroprettet person uden ekstern nøgle med én `udgavens_ord:false`-række bundet til 1939 placeres ikke i 1939; med `true` gør den; (c) `buildParentsUnknown` med bundet citation `{source_id:3, side_trykt:'55', source:{udgave:'DAA 1939',titel:'…'}, citat_tekst:null}` giver kilde `'DAA 1939, s. 55'`; ubundet giver `citat_tekst` som i dag.
- [ ] **Step 2: Kør** `npm run test -w @daa/core` → FAIL.
- [ ] **Step 3: Implementér** reglen i `erEgen` (kun rækker, hvor `erUdgavensOrd`) og i `udgaveForRaekker`; udvid `buildParentsUnknown`. I `model.ts` og `load.ts`: citation-opslaget henter `assertion_id,citat_tekst,source_id,side_trykt,source:source_id(udgave,titel)`.
- [ ] **Step 4: Kør** core, web (`VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=dummy npx vitest run --root web`) og `npm test -w mobile` + `npm --workspace mobile exec -- tsc --noEmit` → grønne.
- [ ] **Step 5: Commit** `feat(core): kun bogens ord er udgavens tekst; stamtræet viser bundet kilde (#389)`.

### Task 7: Web-data — læs kvalitet og kilde, send de nye argumenter

**Files:**
- Modify: `web/src/data/redaktionRead.ts` (citation-select ~168 + `RawCit`/`Kilde`-typen ~59-110: `kvalitet`, `source(titel,udgave)`; `fetchForaeldreUkendtMarkering` ~198: `source_id`, `side_trykt`, `kvalitet`)
- Modify: `web/src/data/redaktionWrite.ts` (`redigerOplysning`, `tilfoejOplysning`, `opretFakta`, `fakta`, `markerForaeldreUkendt`)
- Modify: `web/src/Redaktion.tsx` (`kildeAf`, ~121)
- Test: eksisterende testfiler for `redaktionWrite`/`redaktionRead`/`kildeAf` (`grep -l kildeAf web/src`)

**Interfaces:**
- Produces: ændringsfelterne `kildeSourceId?: number`, `kildeSideTrykt?: string`, `kildeBogensOrd?: boolean` → `p_source_id`, `p_side_trykt`, `p_bogens_ord` (kun når sat; `kildeFritekst` som i dag).
- Produces: `Kilde` får `kvalitet?: string` og `sourceUdgave?: string`; `kildeAf(o)` returnerer `` `${udgave ?? titel}, s. ${sideTrykt}` `` + `' · ' + citatTekst` (hvis note) + `' (vurdering)'` (hvis `kvalitet==='sekundær'`, påstanden ikke er `uforanderlig` og kilden er en DAA-udgave — samme regel som `udgavens_ord`).

- [ ] **Step 1: Tests:** `redaktionWrite` sender de tre argumenter for hver af de fem arter og udelader dem, når de ikke er sat; `kildeAf` giver `'DAA 1939, s. 55 · nr. 5'`, `'DAA 1939, s. 55 (vurdering)'`, og for fritekst-kilde som i dag.
- [ ] **Step 2: Kør** → FAIL. **Step 3: Implementér.** **Step 4: Kør** web-suiten → grøn.
- [ ] **Step 5: Commit** `feat(web): Redaktions data kender kilde, trykt side og bogens ord (#389)`.

### Task 8: `KildeFelt`-komponenten

**Files:**
- Create: `web/src/components/KildeFelt.tsx`
- Test: `web/src/components/__tests__/KildeFelt.test.tsx`

**Interfaces:**
- Consumes: `SourceRow` og `fetchSources` (`web/src/data/redaktionRead.ts:705-713`).
- Produces: `export type KildeValg = { sourceId: number | null; sideTrykt: string; bogensOrd: boolean | null; note: string }`; `export const TOM_KILDE: KildeValg`; `export function kildeValgKlar(v: KildeValg, sources: SourceRow[]): boolean` (falsk når en `DAA-udgave` er valgt og `bogensOrd === null`); `export function KildeFelt(props: { sources: SourceRow[]; vaerdi: KildeValg; onChange: (v: KildeValg) => void; fejl?: string | null; advarsel?: string | null; dryRun?: boolean })`.

- [ ] **Step 1: Tests:** ingen bog valgt ved start; side og radioknapper deaktiverede uden bog; radioknapperne vises kun for `DAA-udgave`; `kildeValgKlar` falsk for DAA-udgave uden valg, sand for TNG uden valg og uden bog; skift af bog nulstiller `bogensOrd`; `fejl`/`advarsel` vises ved feltet (`role="alert"` hhv. tekst); `dryRun` viser »Siden er ikke kontrolleret i prøvetilstand«; notefeltets label er den ordrette tekst fra Global Constraints; bogvalget vises ved `udgave ?? titel`, nyeste først.
- [ ] **Step 2: Kør** → FAIL. **Step 3: Implementér** i Redaktions eksisterende stil (`T`-tokens). **Step 4: Kør** → PASS.
- [ ] **Step 5: Commit** `feat(web): KildeFelt — bog, trykt side, bogens ord og note (#389)`.

### Task 9: Redaktion bruger `KildeFelt` fire steder

**Files:**
- Modify: `web/src/Redaktion.tsx` — tilføj oplysning (~1963), ny oplysning (~1978), ret oplysning (~2039-2051), »forældre ukendt« (~2644-2673)
- Test: `web/src/__tests__/Redaktion*.test.tsx` (ny fil `Redaktion.kildefelt.test.tsx`)

**Interfaces:**
- Consumes: Task 7's ændringsfelter og `kildeAf`; Task 8's `KildeFelt`, `KildeValg`, `TOM_KILDE`, `kildeValgKlar`.

- [ ] **Step 1: Tests:**
  - Gem er spærret, mens `kildeValgKlar` er falsk.
  - De tre oplysningsformularer venter på `run()`. Ved en fejl, der starter med `KILDE_`, bliver formularen stående. Fejlteksten (delen efter `: `) står ved feltet, og indtastningen bevares. Ved succes lukker formularen.
  - »Ret« på en påstand med citation `{sourceId:-38901, sideTrykt:'55'}` forudfylder bog og side, men ikke `bogensOrd`.
  - »Ret« med `{sourceId, side:'544', sideTrykt: undefined}` forudfylder bogen og lader siden stå tom. Advarslen »Den gemte side (PDF 544) kunne ikke omregnes. Skriv den trykte side.« vises.
  - Gem uden ny side sender `p_source_id` og ingen `p_side_trykt`.
  - Notefeltet forudfyldes kun fra en fritekst-kilde.
  - Ved genmarkering af »forældre ukendt« forudfyldes bog og side fra markeringen.
  - I prøvetilstand vises prøvetilstand-teksten.
- [ ] **Step 2: Kør** → FAIL. **Step 3: Implementér.** **Step 4: Kør** hele web-suiten, `npm run build -w web`, lint og e2e lokalt (`PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` fra `web/`) → grønne.
- [ ] **Step 5: Commit** `feat(web): Redaktion binder rettelser til bog og side (#389)`.

### Task 10: Dokumentation og PR

**Files:**
- Modify: `docs/decisions.md` (ny dateret beslutning: reglen »bogens ord / min vurdering« i `citation.kvalitet`, læst sammen med `uforanderlig` som `udgavens_ord`, så importerede påstande altid er bogens, `erEgen`, noten er offentlig, OCR kun importerede)
- Modify: `docs/database-current-state.md` (deploy-trin for blokken `kildevaelger-389`, uden §-nummer før prod-deploy)

- [ ] **Step 1:** Skriv decisions-linjen og deploy-trinnet (blok alene, `psql -1`, måling af `public_person_facts` som anon før/efter som i #546, `get_advisors` efter).
- [ ] **Step 2:** Kør hele CI's node-job og PostgreSQL-trinene lokalt (se `CLAUDE.md` og `.github/workflows/ci.yml`) → grønne.
- [ ] **Step 3: Commit** `docs: kildevælgerens regel og deploy-trin (#389)`.
- [ ] **Step 4:** Push og opret draft-PR `[MERGE IKKE – prod-DDL først] feat: kildevælger i Redaktion (#389)` efter `docs/pull_request_template.md`. Brug »mobil: følger i issue #551«, og angiv e2e-resultatet. Brug intet lukkeord i titlen.

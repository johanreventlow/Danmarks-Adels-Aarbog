# Kortvisning spor 3: ejerperioder som afledt felt — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** På ethvert ejerforhold er `relation.start_min/start_max/end_min/end_max/period_type` altid databasens læsning af `periode_raw` — beregnet af en trigger, ikke logget (skip_cols) — og de 503 læsbare tekster i prod får felterne ved deploy.

**Architecture:** En ren læser `private.laes_periode(text)` (grammatik A–J) kaldes af en BEFORE-trigger på `relation`. De fem felter bliver `skip_cols` i `version_pk_registry` (samme mekanisme som `person.visning_*`), så fortryd hverken logger eller sammenligner dem. `red_ret_ejerforhold`'s periodevalidering bruger læseren. Én fælles testliste prøver både databasens læser og `@daa/core`'s `anker()`.

**Tech Stack:** PostgreSQL 17 / Supabase (plpgsql), psql-tests, bash-opgraderingstest, vitest (`@daa/core`), GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-02-kort-spor3-perioder-design.md` (godkendt af PE 2026-12-02) · overordnet design `docs/superpowers/specs/2026-12-02-kortvisning-design.md`.

## Global Constraints

- **Ejerforhold** = `objekt_type = 'estate' AND rolle IN ('ejer','medejer','panthaver','forpagter','lejer')` — ét prædikat i læser-trigger, verify-enhed og engangsberegning (uanset subjekt).
- Læser: `private.laes_periode(p_tekst text) RETURNS TABLE(start_min date, start_max date, end_min date, end_max date, period_type text, status text)`, `IMMUTABLE`, `SET search_path = pg_catalog`, REVOKE ALL fra PUBLIC, anon, authenticated, service_role. `status` ∈ `tom` | `laest` | `ulaest` | `omvendt`; kun `laest` giver felter, ellers fem NULL.
- Grammatik, felter pr. klasse, normaliseringsregler og månedslisten: **præcis** spec'ens tabel og afsnit »Normalisering før klassifikation« (klasse A–J, X). Y₀ = `make_date(Y,1,1)`, Y₁ = `make_date(Y,12,31)`; år 3-4 cifre; 2-cifret slutår efter 4-cifret start får startens århundrede; `omvendt` når start-år > slut-år (B, G, H).
- Trigger: `trg_relation_periode` BEFORE INSERT OR UPDATE ON `public.relation` FOR EACH ROW → `private.relation_periode_laes()` (SECURITY INVOKER, `SET search_path = pg_catalog, public, private`, REVOKE ALL fra PUBLIC, anon, authenticated, service_role). Ejerforhold: de fem felter := læsningen, altid. UPDATE fra ejerforhold til ikke-ejerforhold: de fem felter := NULL. Ellers urørt.
- `version_pk_registry`: `relation` → `skip_cols = ARRAY['start_min','start_max','end_min','end_max','period_type']`.
- CHECK `relation_period_type_chk`: `period_type IS NULL OR period_type IN ('closed','open_start','open_end','ongoing','floruit','until_event')`.
- `red_ret_ejerforhold`: signatur, låse, fejlkoder og øvrig adfærd uændret; periodevalideringen: `omvendt` → `EJERFORHOLD_PERIODE` »perioden »%« slutter før den starter«; tekst uden `\d{3,4}` → `EJERFORHOLD_PERIODE` »… indeholder intet årstal« **medmindre** status = `laest` (klasse J); `ulaest` accepteres.
- Migrationsblok `-- BEGIN kort-spor3-perioder` … `-- END kort-spor3-perioder` **sidst** i `db-migrations.sql` med endelige kroppe; samme definitioner i `schema.sql`. Verify-enhed `-- BEGIN-VERIFY kort-spor3-perioder` … `-- END-VERIFY kort-spor3-perioder` sidst i `db-verify.sql`. Blokken: `SET LOCAL lock_timeout = '2s'`, `SET LOCAL statement_timeout = '30s'`, nulstilles `TO DEFAULT` sidst (som `datograenser-564`).
- Engangsberegning sidst i blokken: `UPDATE public.relation SET periode_raw = periode_raw WHERE <ejerforhold>` uden ændringssæt (triggeren beregner; skip_cols → intet logges).
- Ingen nye tabeller, kolonner, grants eller `red_*`-funktioner; anon-fladen uændret; ingen ændring i web/mobil ud over `@daa/core`'s eksport `periodeAnker`.
- Fælles testliste: `tests/fixtures/ejerperioder.json`. Kun opdigtede årstal og generiske tekster — ingen personnavne, ingen tekst fra levende ejere (repoet er offentligt).
- Prods SQL ved planens start = `335146aa` (origin/main efter #576; seneste DDL-blok `datograenser-564` i prod §71). Bekræft mod `docs/database-current-state.md` før Task 3; lander #572 (blok `sidekort-424`) først, flyttes denne blok sidst, og base-commit opdateres.
- Ingen agent rører prod, `~/.private` (heller ikke `ls`), `work_presens*/`, `.env*` eller `tmp/`. Drop aldrig en database, du ikke selv har oprettet i opgaven.

## Review Focus

1. **Fortryd af en ældre tekstrettelse** (sæt fra før blokken) efter deploy → lykkes uden `force`; felterne følger den genskabte tekst (Task 3).
2. **Sammenlægning/flytning af gods** (`red_sammenlaeg_estate`, `red_flyt_estate_relation`), der opdaterer `objekt_id` på et ejerforhold → triggeren beregner igen; ingen vagt-fejl (Task 2).
3. **Redaktør skriver »1745-1712«, »-†« eller »1745‑†« (U+2011)** i ejerforholdets periode → afvist / accepteret / accepteret og læst (Task 2).
4. **Engangsberegningen rammer et ejerforhold på et gods, som `trg_estate_relation_vagt` afviser** (sammenlagt gods) → blokken fejler i deploy. Mål i prod før generalprøven (controller), og dæk med en test, der viser, at vagten ikke udløses af en ren genberegning på gyldige data (Task 2).
5. **Kopi af ejerforhold** (`red_kopier_ejerforhold`) fra en kilde med forkerte felter → kopien får læsningen, ikke kildens felter (Task 2).

---

### Task 1: Læseren og den fælles testliste

**Files:** Create `tests/fixtures/ejerperioder.json`, `tests/sql/test-kort-perioder-laeser.sql`. Modify `schema.sql` (ny funktion `private.laes_periode` efter `red_ret_ejerforhold` ~`:7552`), `db-migrations.sql` (ny blok sidst, foreløbig kun funktionen), `.github/workflows/ci.yml` (step efter »Datolæsning af 1939 (#409)« ~`:958`).

**Interfaces:**
- Produces: `private.laes_periode(text)` som i Global Constraints.
- Fixture-format: JSON-array af `{"tekst": string|null, "klasse": "A".."J"|"X"|"tom", "db": {"start_min": "YYYY-MM-DD"|null, "start_max", "end_min", "end_max", "period_type": string|null, "status": string}, "kerne": {"s": number|null, "e": number|null}|null, "note"?: string}`. `kerne` udfyldes i Task 2 (indtil da `null`).

- [ ] **Step 1:** Skriv fixturen med mindst: én linje pr. klasse A–J; hver normaliseringsregel (en-dash, em-dash, U+2011, U+2212, ydre parentes, »(5. marts)«-parentes, »3. okt. 1685-†«-præfiks, `til 1780`, mellemrum efter `-`); »1712-38« → 1738; `omvendt` for B (»1745-1712«), G og H; »1795-05« → `omvendt`; `tom` for NULL og `"  "`; X-eksempler: to perioder (»1690-1712 og 1744-†«), »ca. 1475-1496«, »før 1378«, »1447/1448«, »s.å.«, »1745- (udledt af noget)«, en månedsforkortelse uden for listen (»1745 (5. foo)«).
- [ ] **Step 2: Failing test** `tests/sql/test-kort-perioder-laeser.sql`: `\set fixtur \`cat tests/fixtures/ejerperioder.json\``; for hver linje sammenlign `private.laes_periode(tekst)` med `db` (alle seks); for hver `laest`-linje: felterne opfylder `relation_periode_orden`-udtrykket; funktionen er `IMMUTABLE` og har ingen EXECUTE for anon/authenticated. Afvigelser listes (tekst, forventet, fik) og giver `RAISE EXCEPTION`; ellers `\echo 'OK test-kort-perioder-laeser'`.
- [ ] **Step 3:** Kør på frisk lokal base (bootstrap + `schema.sql` + `db-rls.sql`, som CI's PG-job) → FAIL (funktion mangler).
- [ ] **Step 4:** Implementér `private.laes_periode` i `schema.sql` og blokken (klassifikation på den normaliserede tekst; regexp med `~*` for månederne).
- [ ] **Step 5:** PASS lokalt; tilføj CI-step `Kortets ejerperioder · læseren (spor 3)` med `grep -qx 'OK test-kort-perioder-laeser'`.
- [ ] **Step 6:** Commit `feat(db): private.laes_periode — ejerperioder læst til årstal (kort spor 3)`.

### Task 2: `@daa/core` på samme testliste

**Files:** Modify `packages/core/src/ejerraekke.ts` (eksportér `export const periodeAnker = anker;` — ingen adfærdsændring), `tests/fixtures/ejerperioder.json` (udfyld `kerne` på alle linjer). Create `packages/core/src/__tests__/ejerperioder-faelles.test.ts`.

**Interfaces:**
- Consumes: fixturen (Task 1).
- Produces: `periodeAnker(raw: string): { s: number | null; e: number | null } | null`.

- [ ] **Step 1: Failing test** `ejerperioder-faelles.test.ts`: læs fixturen med `readFileSync(fileURLToPath(new URL('../../../../tests/fixtures/ejerperioder.json', import.meta.url)))`; for hver linje med `tekst !== null`: `expect(periodeAnker(tekst)).toEqual(kerne)`; og for hver `laest`-linje med år i både `db` og `kerne`: kernens `e` = databasens slutår, når databasen har et (`end_max`'s år), og kernens `s` = databasens startår, når både kernen og databasen har et — afvigelser kun på linjer med `note`.
- [ ] **Step 2:** `npm run test -w @daa/core -- ejerperioder-faelles` → FAIL.
- [ ] **Step 3:** Eksportér; udfyld `kerne` med `anker()`'s **nuværende** output (karakteriseringstest — `anker()` ændres ikke); skriv `note` på hver linje, hvor betydningen bevidst afviger (fx »-1353-«: kernen kun-slut, databasen floruit; X: kernen ydre spænd, databasen NULL).
- [ ] **Step 4:** `npm run test -w @daa/core` → PASS (hele pakken); SQL-testen fra Task 1 stadig grøn.
- [ ] **Step 5:** Commit `test(core): periodeAnker på kortets fælles testliste for ejerperioder (kort spor 3)`.

### Task 3: Triggeren, skip_cols, valideringen og engangsberegningen

**Files:** Modify `schema.sql` (`version_pk_registry`-rækken for `relation` ~`:10834`; `private.relation_periode_laes()` + trigger efter `private.laes_periode`; CHECK `relation_period_type_chk` ved relationens øvrige CHECK'er; `red_ret_ejerforhold`'s validering ~`:7517-7530`), `db-migrations.sql` (blokken: tilføj alt i rækkefølgen funktion → triggerfunktion → trigger → registry-UPDATE → CHECK (`DROP CONSTRAINT IF EXISTS … ADD CONSTRAINT`) → `red_ret_ejerforhold` → engangsberegning), `db-verify.sql` (ny enhed sidst), `docs/decisions.md` (linje 2026-12-02: ejerperiodernes felter er en afledt projektion af `periode_raw` — begrundelse spec §D), `.github/workflows/ci.yml`. Create `tests/sql/test-kort-perioder.sql`.

**Interfaces:**
- Consumes: `private.laes_periode` (Task 1).
- Produces: triggeren, registry-rækken, CHECK'en og verify-enheden `kort-spor3-perioder` (Task 4 bruger dens fejltekst).

- [ ] **Step 1: Failing test** `tests/sql/test-kort-perioder.sql` (fixtur som `tests/sql/test-godser-fase2.sql`; redaktør som `tests/sql/fixtures/kalder-matrix.sql`):
  - INSERT direkte (som postgres) af et ejerforhold med `periode_raw = '1700-†'` og forkerte eksplicitte felter → felterne = læsningen (`until_event`, start 1700).
  - `red_relation` og `red_tilfoej_relation` til et gods med rolle `ejer` og periode → felterne sat; samme writers med rolle uden for de fem / til en organisation → felterne NULL.
  - `red_ret_ejerforhold`: »1745-1712« → `EJERFORHOLD_PERIODE` (slutter før); »-†« → accepteret, `until_event`; »1745‑†« (U+2011) → accepteret, start 1745; »1690-1712 og 1744-†« → accepteret, fem NULL; »ingen tal« → `EJERFORHOLD_PERIODE` (intet årstal); rolle ejer → medejer beholder læsningen.
  - `red_kopier_ejerforhold` fra en kilde, hvis felter er sat forkert (deaktivér triggeren i en undertransaktion for at fremstille kilden) → kopien har læsningen.
  - `red_flyt_estate_relation` og `red_sammenlaeg_estate` på et ejerforhold → felterne uændret = læsningen; ingen vagt-fejl.
  - UPDATE (som postgres) af rollen fra `ejer` til en rolle uden for de fem, som relationens vagter tillader på
    person → gods → fem NULL.
  - `version_pk_registry` for `relation` har de fem skip_cols; en ren genberegning (`SET periode_raw = periode_raw`) under et aktivt ændringssæt logger ingen `change_event`.
  - `red_ret_ejerforhold` + `red_fortryd_change_set` (uden force) → tekst og felter tilbage som før rettelsen.
  - CHECK afviser `period_type = 'foo'`.
  - Slut: `\echo 'OK test-kort-perioder'`.
- [ ] **Step 2:** Kør på frisk base → FAIL.
- [ ] **Step 3:** Implementér i `schema.sql` og blokken. Verify-enheden: funktionerne findes med søgesti og REVOKE som i Global Constraints; triggeren findes og er `O` (enabled); registry-rækken har præcis de fem skip_cols; CHECK'en findes; `red_ret_ejerforhold`'s krop kalder `laes_periode`; **for alle ejerforhold er de fem felter `IS NOT DISTINCT FROM` læsningen** — ved afvigelse `FEJL: kort-spor3-perioder — <n> ejerforhold har felter, der ikke er læsningen af periode_raw (fx relation <id>)`.
- [ ] **Step 4:** PASS lokalt for `test-kort-perioder.sql`, `test-kort-perioder-laeser.sql`, `tests/sql/test-godser-fase2.sql`, `tests/sql/test-godser-fase1.sql`, `tests/sql/test-godser-samtidighed.sql`, fuld db-verify (`tests/sql/run-db-verify-disposable.sql`) og migrationsstien (bootstrap + `db-migrations.sql` to gange + `db-rls.sql`; blokken står sidst og er idempotent). Tilføj CI-step `Kortets ejerperioder · trigger og writers (spor 3)` med `grep -qx 'OK test-kort-perioder'`.
- [ ] **Step 5:** Commit `feat(db): ejerperiodernes årstal som afledt felt — trigger, skip_cols og validering (kort spor 3)`.

### Task 4: Opgradering og fortryd fra prods skema

**Files:** Create `tests/sql/test-kort-perioder-upgrade.sh` (efter `tests/sql/test-datograenser-upgrade.sh`). Modify `.github/workflows/ci.yml` (erstat datogrænse-upgrade- og -fortryd-steppene med `bash tests/sql/test-kort-perioder-upgrade.sh ci_kortper_upgrade 335146aa`), `tests/ikke-i-ci.txt` (pensionér `test-datograenser-upgrade.sh` og `test-datograenser-fortryd.sh` med begrundelse: blokken står ikke længere sidst).

- [ ] **Step 1:** Scriptet (samme struktur, `q`/`a`/`fail`-hjælpere og sætningsvagt som `test-datograenser-upgrade.sh`):
  1. Frisk reference: hele kataloget.
  2. Prod-formet base fra `335146aa` (migrationer to gange). Fixtur: en person, to godser, tre ejerforhold med perioder (»1700-1720«, »1730-†«, en X-tekst) via de rigtige writers; derefter **før blokken** et `red_ret_ejerforhold`-sæt (»1730-†« → »1730-1740«) og et `red_nulstil_erhvervelsesmaade`-sæt over alle tre. Verify-enheden er ikke til stede/grøn som forventet på basen.
  3. Deploy-transaktion (`psql -1` på blokken alene): katalog = frisk; verify-enheden grøn; felterne = læsningen på alle tre; blokken to gange ændrer intet.
  4. **Fortryd uden force:** først `red_nulstil_erhvervelsesmaade`-sættet, så `red_ret_ejerforhold`-sættet → begge lykkes; teksten er »1730-†« igen, og felterne er `until_event` med start 1730; verify-enheden grøn.
  5. Mutation (i transaktion, rullet tilbage): deaktivér triggeren og sæt `start_min` forkert på ét ejerforhold → verify-enheden rød med den præcise `FEJL: kort-spor3-perioder`-tekst.
  6. Hele den aktuelle `db-migrations.sql` to gange (+ `db-rls.sql`) oven på: kataloget = frisk, verify grøn.
  7. Fuld db-verify på en anden, ens opgraderet base.
  Ved succes droppes kun de baser, scriptet selv oprettede.
- [ ] **Step 2:** Kør lokalt → PASS; kør de pensionerede scripts mod HEAD og bekræft, at de nu er røde af den forventede grund (blokken står ikke sidst); notér det i `ikke-i-ci.txt`.
- [ ] **Step 3:** Commit `test(db): opgradering og fortryd fra prods skema for kortets ejerperioder (kort spor 3)`.

### Efter planen (controller, ikke subagenter)

1. Hele grenen: Opus-review → én rettelsesrunde → genreview.
2. Mål i prod (read-only): antal ejerforhold pr. klasse (= spec'ens 503/32), ejerforhold på sammenlagte godser (forventet 0, Review Focus 4), `origin/main` for parallelle ændringer af `red_ret_ejerforhold`/`version_pk_registry`.
3. Generalprøve på en prod-kopi (PE's shell eller en eksisterende lokal kopi; ingen agent rører `~/.private`): blokken i én transaktion, verify-enheden, fortryd af ét ældre fase 2-sæt uden force, tid < 30 s, rul tilbage.
4. Draft-PR »[MERGE IKKE – prod-DDL først]« med »mobil: ikke relevant — ingen klientændring«.
5. Blokken i prod (via `supabase-write` med rollback-prøve af den ordrette blok, efter PE's ja) → verify-enheden → `get_advisors` → merge efter PE's ja.
6. Docs: `docs/database-current-state.md` (ny §), changelog, memory; varsl 7b-sessionen (felterne er afledte; promotion er dækket af triggeren).

# Kortredaktør del A (#602): placér steder og godser — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** En redaktør kan under Redaktion → Steder se, hvilke steder og godser der mangler på kortet, og sætte, flytte
eller fjerne deres punkt (præcis/omtrentlig) med klik, træk eller indsat koordinat — fortrydeligt og med proveniens.

**Architecture:** DDL-blok `kortredaktoer-602` med én læsefunktion (`red_kortredaktoer_liste`) og to writere
(`red_placer_sted`, `red_placer_gods`), der skriver gennem spor 2's kerne, plus en udskudt slettevagt på `place`.
`@daa/core` får en ren koordinat-parser. Web får siden `StedPlacering` (arbejdsliste + redigeringskort + historik) bag
menuposten »Steder«.

**Tech Stack:** PostgreSQL 17 / Supabase (plpgsql), psql- og bash-tests, vitest (`@daa/core`, web), React, MapLibre.

**Spec:** `docs/superpowers/specs/2026-12-07-kortredaktoer-602-design.md` (godkendt af PE 7/12, rettet efter Opus-review
samme dag). Spec'en går forud for planen ved konflikt.

## Global Constraints

- **Migrationsblok** `-- BEGIN kortredaktoer-602` … `-- END kortredaktoer-602` **sidst** i `db-migrations.sql` med
  endelige kroppe; samme definitioner i `schema.sql` (source of truth). `SET LOCAL lock_timeout = '2s'`,
  `SET LOCAL statement_timeout = '30s'`, nulstilles `TO DEFAULT` sidst (som `kort-spor2-koordinater`). Verify-enhed
  `-- BEGIN-VERIFY kortredaktoer-602` … `-- END-VERIFY kortredaktoer-602` sidst i `db-verify.sql`.
- **Prods SQL-base:** controlleren bekræfter før Task 1 mod `docs/database-current-state.md` (seneste: §89
  `import-evidens-l1a`) og `git log origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql`. Kandidat:
  `31dd18fd`. Er en nyere DB-blok (fx 7b PR 3, #643) merget eller i prod, flyttes denne blok sidst og basen opdateres.
- **Ingen ny tabel, kolonne eller anon-grant.** Alle tre nye `red_*` får `REVOKE ALL … FROM PUBLIC,anon,authenticated,
  service_role` + `GRANT EXECUTE … TO authenticated` og står på **de tre lister** (db-rls.sql's red_*-liste ~linje 806,
  db-verify.sql's liste ~linje 3199, db-migrations.sql's ACL-blok ~linje 18952). Private hjælpere: kun REVOKE.
- **Låserækkefølge i begge writere** (spec, som `red_saet_estate` schema.sql ~7189): `current_rolle() <> 'redaktion'`
  → `RAISE 'Kun redaktion'`; `pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))`; rækken
  `FOR NO KEY UPDATE`; validering og no-op på låste værdier; `begin_change_set('kortredaktoer', <tekst>, <type>, <id>)`;
  kernen.
- **Fejlkoder** (tekst begynder med koden): `KORTRED_UGYLDIG` 22023 (lat/lon/sikkerhed/land-region); `KORTRED_STED_UKENDT`
  og `KORTRED_GODS_UKENDT` P0002; `KORTRED_HAR_GODSSTED` 55000; `ESTATE_ER_SAMMENLAGT` 23514; `KORTRED_IKKE_GODS` 22023;
  `KORTRED_7B_AABEN` 55000; `PLACE_I_BRUG` 23503.
- **Tolerance for »punktet flyttes«:** `abs(Δlat) > 1e-6 OR abs(Δlon) > 1e-6` (eller stedet havde intet punkt).
- **Eksempeldata opdigtede** (repoet er offentligt): generiske navne som »Testgård«, »Testsogn«.
- Web: aldrig `|| null` på tal; »fjern« sender eksplicit `null`. CSP berøres ikke (samme grundkort som `GeoMap`).
- Commits: Conventional Commits, dansk, ingen attribution. Agenter rører ikke prod, `~/.private`, `.env*` eller `tmp/`.

## Review Focus

1. **Koordinat 0 og vestlige længder** (lon −0,5 ved Storbritannien, lat 0): skal gemmes, ikke blive NULL — test i
   Task 1 (SQL) og Task 4 (`buildRpcCall` med `lat: 0`).
2. **Kun sikkerheden ændres på et Wikidata-punkt med 8 decimaler,** mens UI'et viser 6: kilde forbliver `wikidata`,
   lat/lon uændrede — test i Task 1.
3. **Dobbeltklik på Gem for et gods:** andet kald afvises med `KORTRED_HAR_GODSSTED`, kun ét nyt sted — test i Task 1;
   knappen er spærret mens kaldet kører — test i Task 5.
4. **Fortryd af et godssæt, efter at nogen har nævnt det nye sted** (`[[place:N|…]]` i en story, eller et barn-sted
   med `parent_id`): afvises med `PLACE_I_BRUG`, intet slettes; uden henvisning lykkes fortrydelsen — test i Task 2.
5. **Forældet liste efter gem/fortryd** (stedet slettet af en fortrydelse): listen hentes igen; et kald på et slettet
   sted viser `KORTRED_STED_UKENDT` som læsbar tekst — test i Task 5.

---

### Task 1: Læsefunktion og writere

**Files:**
- Modify: `schema.sql` (efter `red_saet_estate`-familien ~7225, eller lige efter spor 2's kerne ~7055), `db-migrations.sql`
  (ny blok sidst), `db-rls.sql`, `db-verify.sql` (red_*-listen), `.github/workflows/ci.yml` (nyt step efter
  »Kortets koordinater · henvisningsinventaret (spor 2)« ~linje 1019).
- Create: `tests/sql/test-kortredaktoer.sql` (stil og hjælpere som `tests/sql/test-kort-spor2-kerne.sql`:
  `\ir fixtures/kalder-matrix.sql`, `k2_afvist`-mønster, alt i `BEGIN … ROLLBACK`, slutter med `\echo OK test-kortredaktoer`).

**Interfaces:**
- Consumes: `private.saet_stedkoordinat(bigint,double precision,double precision,text,text,text,text)`,
  `private.opret_godssted(bigint[],text,bigint,text,bigint)`, `begin_change_set`, `red_fortryd_change_set`.
- Produces:
  - `public.red_kortredaktoer_liste() RETURNS jsonb` = `{"steder":[…],"godser":[…]}`.
    - `steder`: alle steder undtagen type `land`/`region`; felter `id, navn, type, parent_id, lat, lon, koord_kilde,
      koord_sikkerhed, wikidata_qid, fakta` (antal `fact.sted_id`), `godser` (antal estate med `sted_id` eller
      `godssted_id` = stedet), `laast_7b` (bool).
    - `godser`: godser **uden** godssted, ikke sammenlagt (`relation` rolle `sammenlagt_i` som subjekt), `slags` ≠
      `ikke_gods`; felter `id, navn, slags, sted_id, ejerforhold` (antal relationer med `objekt_type='estate'` og rolle i
      `ejer, medejer, panthaver, forpagter, lejer`), `laast_7b`.
    - Kun redaktion (ellers `RAISE 'Kun redaktion'`); `STABLE`, `SECURITY DEFINER`, `search_path=public`.
  - `public.red_placer_sted(p_place_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text,
    p_fjern_qid boolean DEFAULT false) RETURNS void`.
  - `public.red_placer_gods(p_estate_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text)
    RETURNS bigint` (det nye godssteds id).
  - `private.kortred_7b_aaben(p_tabel text, p_id bigint) RETURNS boolean`: findes en `private.creation_import_write` med
    `tabel = p_tabel` og `(pk->>'id')::bigint = p_id`, hvis `private.creation_import` har `status <> 'fortrudt'` og
    `vindue_lukket_at IS NULL`. Bygmesteren tjekker definitionen mod
    `docs/superpowers/specs/2026-12-01-7b-samlet-importvej-design.md`; afviger spec'ens »vinduet er åbent«, gælder den.

- [ ] **Step 1: Skriv testen** `tests/sql/test-kortredaktoer.sql`. Fixtur: Testsogn (type `sogn`, punkt, kilde
  `wikidata`), Testgård-sted (type `gods`, uden punkt, `parent_id` = Testsogn, QID `Q999001`), et land, et gods A uden
  godssted (`sted_id` = Testsogn), et gods B sammenlagt i A, et gods C med `slags='ikke_gods'`. Asserts:
  - `liste`: anon og authenticated-uden-redaktion afvises; som redaktør er landet ikke med, A er med, B og C ikke;
    Testsogns `godser` = 1.
  - `sted_saet`: `red_placer_sted(Testgård, 55.1, 10.2, 'omtrentlig')` → punkt, kilde `redaktoer`, sikkerhed
    `omtrentlig`, QID uændret, ét change_set med operation `kortredaktoer` og subjekt (`place`, id).
  - `sted_nul`: lat 0, lon −0.5 gemmes som 0 og −0.5.
  - `sted_kun_sikkerhed`: Testsogn med lat `55.12345678`, lon `10.87654321`; kald med `55.123457, 10.876543,
    'omtrentlig'` → kilde stadig `wikidata`, lat/lon stadig de 8-decimale værdier, sikkerhed `omtrentlig`.
  - `sted_noop`: samme kald igen → intet nyt change_set.
  - `sted_fjern`: `(id, NULL, NULL, NULL)` → lat/lon/sikkerhed NULL, kilde `redaktoer`, QID bevaret.
  - `sted_fjern_qid`: `p_fjern_qid => true` → QID NULL; med QID allerede NULL og intet andet ændret → no-op.
  - Afvisninger (`k2_afvist`): kun lat; lat 91; lon −181; `'NaN'::float8`; `'Infinity'`; sikkerhed `'ca.'`; sikkerhed
    givet ved fjern; landet → `KORTRED_UGYLDIG`; ukendt id → `KORTRED_STED_UKENDT`.
  - `gods_saet`: `red_placer_gods(A, 55.2, 10.3, 'sikker')` returnerer nyt id; stedet hedder som A, type `gods`,
    `parent_id` = Testsogn, kilde `redaktoer`; `A.godssted_id` = det nye id; ét change_set, subjekt (`estate`, A).
  - `gods_dobbelt`: andet kald på A → `KORTRED_HAR_GODSSTED`; antal steder uændret.
  - `gods_afvist`: B → `ESTATE_ER_SAMMENLAGT`; C → `KORTRED_IKKE_GODS`; ukendt → `KORTRED_GODS_UKENDT`; NULL-punkt →
    `KORTRED_UGYLDIG`.
  - `fortryd`: `red_fortryd_change_set` på gods-sættet uden force → stedet væk, `A.godssted_id` NULL; på sted-sættet →
    førtilstand.
  - `7b`: indsæt (som ejer) en syntetisk `creation_import` + `creation_import_write` for Testgård med åbent vindue →
    `red_placer_sted` afviser `KORTRED_7B_AABEN`, og listen viser `laast_7b = true`; med `vindue_lukket_at` sat → tilladt.
    Kan fixturen ikke bygges uden 7b-writerne, brug den mindste lovlige række efter kolonnernes CHECK'er (se
    `schema.sql` ~27525 og ~27905).
- [ ] **Step 2: Kør** `psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-kortredaktoer.sql` på en frisk lokal base (bootstrap +
  `schema.sql` + `db-rls.sql`) — forventet FEJL (funktionerne findes ikke).
- [ ] **Step 3: Implementér** de fire funktioner i `schema.sql` og blokken; tilføj på de tre lister; CI-step
  `Kortredaktør · writere og læsefunktion (#602)` med `grep -qx 'OK test-kortredaktoer'`.
- [ ] **Step 4: Kør** testen igen — `OK test-kortredaktoer`. Kør også `db-migrations.sql` to gange + `db-verify.sql` på en
  base bygget fra den (red_*-vagterne, `c1`, `creation-import-l0`) — grøn.
- [ ] **Step 5: Commit** `feat(db): kortredaktørens writere og arbejdsliste (#602)`.

### Task 2: Slettevagt på place

**Files:**
- Modify: `schema.sql` (efter `private.place_henvisninger` ~27300), blokken i `db-migrations.sql`, `ci.yml` (step).
- Create: `tests/sql/test-kortredaktoer-slettevagt.sql`.

**Interfaces:**
- Consumes: `private.place_henvisninger(bigint) RETURNS TABLE(kilde text, antal bigint)`.
- Produces: `private.place_slet_i_brug() RETURNS trigger` og constraint-triggeren
  `trg_place_slet_i_brug AFTER DELETE ON public.place DEFERRABLE INITIALLY DEFERRED FOR EACH ROW`. Ved commit: findes
  stedet ikke igen (`NOT EXISTS place id = OLD.id`) og giver `place_henvisninger(OLD.id)` rækker → `RAISE 'PLACE_I_BRUG:
  sted % er stadig i brug (%)'` med kilderne, ERRCODE 23503. Udskudt, så henvisninger, der slettes i samme transaktion
  (barn-steder, fakta), ikke tæller.

- [ ] **Step 1: Skriv testen** (brug `SET CONSTRAINTS trg_place_slet_i_brug IMMEDIATE` i testen for at se fejlen inden
  `ROLLBACK`). Asserts:
  - `fri`: et nyt sted uden henvisninger slettes uden fejl.
  - `maerke`: et nyt godssted via `red_placer_gods`; en story med `[[place:<id>|Testgård]]`; fortryd af gods-sættet
    (også med force) → `PLACE_I_BRUG`, stedet findes stadig.
  - `barn`: et sted med `parent_id` = det nye sted → `PLACE_I_BRUG`; slettes barnet i samme transaktion → ingen fejl.
  - `polymorf`: en `relation` med `objekt_type='Place'` (stort P) → `PLACE_I_BRUG`.
  - `genindsat`: slet og genindsæt samme id i samme transaktion → ingen fejl.
  - `masse`: 200 nye steder (med børn og fakta, der slettes med) slettes i én transaktion → ingen fejl; testen udskriver
    tiden for commit (`clock_timestamp()` før/efter `SET CONSTRAINTS … IMMEDIATE`) som `NOTICE`, så den kan sammenlignes
    med et 7b-fortryd. Vagten kører `place_henvisninger` én gang pr. slettet sted.
- [ ] **Step 2: Kør** — FEJL. **Step 3: Implementér.** **Step 4: Kør** — `OK test-kortredaktoer-slettevagt`; kør også de
  tre `test-kort-spor2-*.sql` og `tests/sql/test-kort-spor2-datablok.sh` (spor 2's fortryd-runbook sletter steder) —
  grønne.
- [ ] **Step 5: Commit** `feat(db): steder i brug kan ikke slettes af en fortrydelse (#602)`.

### Task 3: Verify-enhed, opgradering og DDL-fortryd

**Files:**
- Modify: `db-verify.sql` (enhed sidst), `.github/workflows/ci.yml` (nyt upgrade-step erstatter
  `test-import-evidens-upgrade.sh`-steppet ~linje 801; pensionér det i `tests/ikke-i-ci.txt` med begrundelsen »blokken
  står ikke længere sidst«), `docs/decisions.md` (linjer 2026-12-07, se Step 4).
- Create: `tests/sql/test-kortredaktoer-upgrade.sh` (efter `tests/sql/test-import-evidens-upgrade.sh`),
  `docs/runbooks/2026-12-07-kortredaktoer-602-ddl-fortryd.sql`.

**Interfaces:** Consumes Task 1-2.

- [ ] **Step 1: Verify-enheden** (datavilkårlig): de tre `red_*` findes som `SECURITY DEFINER` med EXECUTE kun til
  `authenticated`; `kortred_7b_aaben` og `place_slet_i_brug` uden klient-EXECUTE; triggeren findes (via `pg_trigger`,
  ikke `information_schema`), er deferrable og initially deferred. FEJL-tekster `VERIFY_FAILED: kortredaktoer-602 — …`.
- [ ] **Step 2: Upgrade-scriptet** `test-kortredaktoer-upgrade.sh <præfiks> <base>`:
  1. deploy-området skæres som prod-runneren og skal stå sidst;
  2. frisk reference (bootstrap + schema + rls) → enheden grøn;
  3. prod-formet base fra `<base>` → enheden rød med »mangler«; blokken i én transaktion → katalog = frisk, enhed grøn;
     blokken to gange uden ændring;
  4. hele `db-migrations.sql` to gange + `db-rls.sql` oven på → katalog = frisk;
  5. fuld `db-verify` på en anden ens opgraderet base;
  6. DDL-fortryd på en tredje base: før blokken fejler rent (`KORTRED_FORTRYD_IKKE_DEPLOYET`); efter → kataloget = basens;
     sæt skrevet med writerne kan stadig fortrydes uden force.
  Ved succes droppes kun scriptets egne baser.
- [ ] **Step 3: Kør** `bash tests/sql/test-kortredaktoer-upgrade.sh ci_kortred_upgrade <base>` — `OK
  test-kortredaktoer-upgrade`. Kør hele R- og python-jobbet lokalt, hvis de rører DB-filerne (memory »kør hele
  CI-jobbet lokalt«), og tjek exit-koder.
- [ ] **Step 4: decisions** (`docs/decisions.md`): (a) operation `kortredaktoer` og proveniensreglen med tolerance 1e-6;
  (b) `p_fjern_qid` er eneste vej til at fjerne et forkert Wikidata-ID; (c) slettevagten gælder alle sletninger af steder;
  (d) `red_kortredaktoer_liste` kun til authenticated (ingen anon); (e) linjen »Kendt rest: `red_sammenlaeg_estate` tager
  ikke `godssted_id` med (#602)« ændres til »… løses i #602 del B«.
- [ ] **Step 5: Commit** `test(db): opgradering, verify og fortryd for kortredaktøren (#602)`.

### Task 4: Kerne og datalag (web)

**Files:**
- Create: `packages/core/src/koordinat.ts` (+ eksport i `packages/core/src/index.ts`),
  `packages/core/src/__tests__/koordinat.test.ts`, `web/src/data/kortredaktoer.ts`,
  `web/src/data/__tests__/kortredaktoer.test.ts`.
- Modify: `web/src/data/redaktionWrite.ts` (Change-arter ~118, `buildRpcCall` efter `saetEstate` ~521,
  `KRAEVER_GYLDIGT_KALD` ~860, `IKKE_DEGRADERBAR` ~902 med etiketten `'Kortplacering'`), `web/src/data/historik.ts`,
  `web/src/components/HistorikPanel.tsx` (prop-typen), `packages/core/src/__tests__/paritet.test.ts`.

**Interfaces:**
- Produces:
  - `parseKoordinat(tekst: string): { lat: number; lon: number } | { fejl: string }` — to tal adskilt af `, `
    (komma+mellemrum), `;` eller blanktegn; decimaltegn `.` eller `,`; lat først; intervaller [-90,90]/[-180,180].
  - `formatKoordinat(lat: number, lon: number): string` → `"55.123457, 10.876543"` (6 decimaler, punktum).
  - `muligvisByttet(lat: number, lon: number): boolean` — sand uden for lat 30–72 / lon −30–60.
  - `type KortStatus = 'eget' | 'laant' | 'mangler'` og `kortStatus(stedId: string, steder: Map<string, RawPlace>):
    { status: KortStatus; laantFra: string | null }` i `web/src/data/kortredaktoer.ts`, bygget på
    `effektivKoordinat(placeId: string, steder: Map<string, RawPlace>)` (`packages/core/src/effektivKoordinat.ts`;
    eksportér den fra `packages/core/src/index.ts`, hvis web ikke kan importere den i dag).
  - `hentKortredaktoerListe(): Promise<{ steder: KortSted[]; godser: KortGods[] }>` (rpc `red_kortredaktoer_liste`).
  - `laanendeBoern(stedId: string, liste): number` — steder uden eget punkt med `parent_id` = stedet + godser i listen
    med `sted_id` = stedet.
  - Change-arter `{ art: 'placerSted'; placeId: string; lat: number | null; lon: number | null; sikkerhed:
    'sikker' | 'omtrentlig' | null; fjernQid: boolean }` og `{ art: 'placerGods'; estateId: string; lat: number; lon:
    number; sikkerhed: 'sikker' | 'omtrentlig' }` → rpc-argumenter med nøglerne `p_place_id, p_lat, p_lon, p_sikkerhed,
    p_fjern_qid` / `p_estate_id, p_lat, p_lon, p_sikkerhed`.
  - `fetchHistorik(id, subjektType: 'person' | 'estate' | 'place', godsIds?: string[])` — for `place` også
    `hist_for_subjekter('estate', godsIds)`, flettet efter tid.

- [ ] **Step 1: Skriv tests.**
  - koordinat: `"54.265224, 10.391033"` og `"54,265224 10,391033"` og `"54,2, 10,3"` og `"54.2;10.3"` giver tallene;
    `"54,2,10,3"` → fejl (tvetydig); `"91, 10"` → fejl; `"abc"` → fejl; `formatKoordinat(0, -0.5)` = `"0.000000,
    -0.500000"`; `muligvisByttet(10.3, 55.1)` sand, `muligvisByttet(55.1, 10.3)` falsk.
  - kortStatus: eget punkt → `eget`; intet punkt, forælder med punkt → `laant` med forælderens navn; forælder uden punkt
    → `mangler`.
  - buildRpcCall: `placerSted` med `lat: 0, lon: -0.5` giver `p_lat: 0, p_lon: -0.5`; fjern giver `p_lat: null`;
    `planCall` for en ikke-redaktør kaster (ingen `red_suggest`).
  - paritet: `red_kortredaktoer_liste`, `red_placer_sted`, `red_placer_gods` står i `RPCER` som `web(…)` med grunden
    »kortredaktøren på mobil følger i issue #<mobil-issue>« (controlleren opretter issuet og giver nummeret).
- [ ] **Step 2: Kør** `npm run test -w @daa/core` og `npm run test -w web` (med `VITE_SUPABASE_URL=https://e2e.invalid
  VITE_SUPABASE_ANON_KEY=dummy`) — FEJL. **Step 3: Implementér.** **Step 4: Kør** — grøn; `npx tsc --noEmit -p web`.
- [ ] **Step 5: Commit** `feat(web): datalag og koordinat-parser til kortredaktøren (#602)`.

### Task 5: Siden Steder

**Files:**
- Create: `web/src/components/kortredaktoer/StedPlacering.tsx`, `web/src/components/kortredaktoer/PlaceringsKort.tsx`,
  `web/src/components/kortredaktoer/__tests__/StedPlacering.test.tsx`.
- Modify: `web/src/Redaktion.tsx` (ENTITIES ~91: `{ key: 'steder', label: 'Steder', icon: '⌖', gruppe: 'Indhold' }`
  lige efter `estate`; montering ved specialsiderne ~1150), `web/src/components/lazyMaps.tsx` (lazy
  `PlaceringsKort`).

**Interfaces:**
- Consumes: alt fra Task 4; `kortValg(mode, nøgle, origin)` fra `web/src/components/kortValg.ts` (samme grundkort som
  `GeoMap`); `HistorikPanel` med `subjektType="place"`; `submitChange` fra `redaktionWrite.ts`.
- Produces: `PlaceringsKort({ center, nål, naboer, onNål }: { center: [number, number] | null; nål: { lat: number; lon:
  number } | null; naboer: { lat: number; lon: number }[]; onNål: (p: { lat: number; lon: number }) => void })` — klik
  sætter nålen, nålen kan trækkes (`maplibregl.Marker({ draggable: true })`), naboer tegnes svagt.

Indhold (fra spec'en; ordlyd fast):
- Kortet centrerer på rækkens punkt, ellers forælderens (`parent_id`; for godser `sted_id`), ellers Danmark
  (`[10, 55.5]`, zoom 5). Radioknapperne præcis/omtrentlig forudfyldes med `koord_sikkerhed` (standard præcis).
  Koordinatfeltet viser nålens `formatKoordinat` og flytter nålen ved gyldigt input.
- Filtre: *Mangler på kortet* (standard), *Lånt punkt*, *Omtrentlige*, *Alle*; navnesøgning; sortering efter brug.
  Rækker med `laast_7b` vises med »Låst: ny import kan stadig fortrydes« og uden Gem.
- Lånt række: »vises ved <laantFra>«. Advarsel før gem, når fakta + godser > 1: »Punktet tilhører stedet X, som også
  bruges af n fakta og m godser«; når `laanendeBoern` > 0: »k steder vises ved dette punkt«.
- QID: link `https://www.wikidata.org/wiki/<QID>` + »ID'et bevares« + afkrydsning »Wikidata-ID'et er forkert — fjern
  det«.
- `muligvisByttet` → »Byttet om på bredde og længde?« før gem.
- Gem/Fjern punkt spærret, mens et kald kører. Efter gem: listen hentes igen, den valgte række bliver stående (for et gods:
  det nye sted, id fra `red_placer_gods`), historikpanelet opdateres. Fejltekster fra serveren vises læsbart (koden
  fjernes foran).

- [ ] **Step 1: Skriv komponenttests** (mock `maplibre-gl` som `GeoMap.test.tsx`; mock datalaget):
  - standardfilteret viser kun `mangler`-rækker; *Lånt punkt* viser »vises ved Testsogn«;
  - indsat `"55,1 10,2"` + Gem sender `placerSted` med `lat 55.1, lon 10.2, sikkerhed 'sikker'`;
  - gods-række + Gem sender `placerGods`, og den valgte række bliver det returnerede sted;
  - dobbeltklik på Gem sender ét kald;
  - delt sted (fakta 3, godser 1) viser advarslen før gem;
  - fejl `KORTRED_STED_UKENDT: …` vises som tekst uden koden, og listen hentes igen;
  - `laast_7b` → ingen Gem-knap.
- [ ] **Step 2: Kør** `npm run test -w web` — FEJL. **Step 3: Implementér.** **Step 4: Kør** — grøn; `npx tsc --noEmit -p
  web`; `npm run build -w web`.
- [ ] **Step 5: e2e lokalt** (CLAUDE.md-kommandoen med `PLAYWRIGHT_PORT=5293`) — notér resultatet til PR'en.
- [ ] **Step 6: Commit** `feat(web): Redaktion → Steder: placér steder og godser på kortet (#602)`.

## Handoff til controlleren (ikke agent-tasks)

1. **Før Task 1:** bekræft prods SQL-base; opret mobil-issuet (»Kortredaktør på mobil (#602)«) og giv nummeret til Task 4;
   **fortæl 7b-sessionen** om slettevagten (den gælder alle sletninger af steder, også importens fortrydelse: et sted,
   der stadig har henvisninger ved commit, afvises med `PLACE_I_BRUG`; vagten koster ét `place_henvisninger`-kald pr.
   slettet sted) og bed om, at 7b's fortryd-tests køres med vagten, før blokken går i prod.
2. **Før prod-DDL:** mål på stand-in, hvor lang tid commit tager, når et realistisk antal steder slettes i én
   transaktion (fx et 7b-fortryd i stand-in, hvis L1b findes; ellers `masse`-testens 200 steder på en prod-kopi). Over
   ~10 s: drøft med PE, om vagten skal afgrænses (fx kun til sæt med operation `kortredaktoer`).
3. **Rækkefølge i prod:** generalprøve af blokken (stand-in) → DDL med PE's ja (`BEGIN` + blok + verify-enhed + `COMMIT`)
   → `NOTIFY pgrst, 'reload schema'` → `get_advisors` → PR merges **efter** DDL (Vercel deployer main; uden DDL fejler
   siden med 404 på RPC'en). Tjek `origin/main` for nye DB-blokke før push og før prod-DDL.
4. **Efter prod:** `docs/database-current-state.md` § (blok-sha, verify-sha), `docs/changelog.md`; PE placerer de 11
   steder fra issue #659 (Ruhleben + 10 valgkort) som første rigtige brug.
5. **PR:** titel med `[MERGE IKKE – prod-DDL først]`, »mobil: følger i issue #…«, Opus-slutkontrol (high) før prod.

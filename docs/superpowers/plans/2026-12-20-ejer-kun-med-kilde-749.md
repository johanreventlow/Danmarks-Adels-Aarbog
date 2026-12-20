# Ejerforhold kun med kilde (#749) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ejere kan kun tilføjes med kilde (godsets »Tilføj ejer«); personsiden henviser dertil i web og mobil, og mobil får »Tilføj ejer« + ejerliste.

**Architecture:** Små delte regler i `@daa/core` (roller, gem-tjek, fejltekst). Hver app spærrer kildeløse godsrelationer i `buildRpcCall` og bygger selv sine literal RPC-argumenter. Ny redaktørlæsning af et godses ejerforhold i begge apps; web- og mobil-UI bruger den.

**Tech Stack:** TypeScript, React (web, vitest), React Native/Expo (mobil, jest), Supabase JS.

**Spec:** `docs/superpowers/specs/2026-12-20-ejer-kun-med-kilde-749-design.md`

## Global Constraints

- Ingen DB-ændring, ingen ny RPC, ingen nye anon-grants.
- `red_tilfoej_ejerforhold` kommer **ikke** på `RPCER` i `packages/core/src/__tests__/paritet.test.ts`.
- Argumentnøgler for `red_tilfoej_ejerforhold`: `p_person_id, p_estate_id, p_rolle, p_periode_raw, p_source_id, p_side_trykt, p_citat` (literal i hver apps `redaktionWrite.ts`).
- Ejerroller (kode → etiket): ejer → Ejer, medejer → Medejer, panthaver → Panthaver, forpagter → Forpagter, lejer → Lejer.
- Godser med `slags === 'ikke_gods'` vises ikke i godsvælgere og får ingen »Tilføj ejer«.
- Ejerlisten er kun for redaktionen; mobil må aldrig lægge den i `lokalKopi`.
- Testdata opdigtet (ingen rigtige navne/datoer). Kommentarer og UI-tekst på dansk.
- Commits: Conventional Commits, dansk beskrivelse, ingen Claude-attribution, ingen session-linje.

## Review Focus

1. Personsiden i web: valg af gods må **ikke** sende nogen ændring (hverken LIVE eller dry-run) — kun navigere.
2. Forvalget overlever navigationen (`[path]`-effekten rydder det ikke) og gælder kun det valgte gods.
3. Mobil efter LIVE »Tilføj ejer«: personskærmens GODSER og godslistens ejertal opdateres (`loadRedaktionModel(true)`).
4. Ejerforhold uden citation (gamle import-links) vises med udgave »—«, ikke som fejl eller tom liste.
5. Legacy-arterne `relation`/`gods`/`hverv` med `objektType: 'estate'` afvises i begge apps; hverv (`organisation`) virker uændret.

---

### Task 1: Delte ejerforholdsregler i `@daa/core`

**Files:**
- Create: `packages/core/src/ejerforhold.ts`
- Modify: `packages/core/src/index.ts` (eksport)
- Modify: `web/src/components/GodsRedigering.tsx:147-150` (brug kernens rolleliste), `web/src/data/redaktionWrite.ts:1236-1237` (brug `godsFejlTekst`)
- Test: `packages/core/src/__tests__/ejerforhold.test.ts`

**Interfaces:**
- Produces:
  - `EJERFORHOLD_ROLLER: readonly { kode: string; label: string }[]` — bygget af den eksisterende `GODS_ROLLER` (`packages/core/src/estates.ts:60`) plus etiketter; ingen anden rolleliste
  - `ejerforholdKanGemmes(f: { personId: string | null; rolle: string; sourceId: string | number | null; citat: string }): boolean` — sand når personId er sat, `rolle !== ''`, `sourceId` hverken `null` eller `''`, og `citat.trim()` ikke er tom (web sender `''` for tomme felter)
  - `godsFejlTekst(message: string): string | null` — samme regex og formatering som webs nuværende (stort forbogstav, punktum hvis ikke `.`/`)` i forvejen); `null` ved intet match

- [ ] **Step 1: Skriv fejlende test** — `ejerforhold.test.ts`: rollelisten har koderne `['ejer','medejer','panthaver','forpagter','lejer']`; `ejerforholdKanGemmes` falsk ved tom/whitespace citat, manglende person, `sourceId: null`, `sourceId: ''`, `rolle: ''`, sand ved komplet; `godsFejlTekst('EJERFORHOLD_CITAT_TOMT: bogens ordlyd mangler')` → `'Bogens ordlyd mangler.'`; `godsFejlTekst('KILDE_FINDES_IKKE: kilden findes ikke (x)')` → `'Kilden findes ikke (x)'`; `godsFejlTekst('noget andet')` → `null`.
- [ ] **Step 2: Kør** `npm run test -w @daa/core -- ejerforhold` → FAIL (modul findes ikke).
- [ ] **Step 3: Implementér** `ejerforhold.ts` og eksportér fra `index.ts`. Web: `GodsRedigering` bruger `EJERFORHOLD_ROLLER` og `ejerforholdKanGemmes`; webs `oversaetFejl` kalder `godsFejlTekst` på det sted, hvor regexen står i dag (samme rækkefølge i kæden).
- [ ] **Step 4: Kør** `npm run test -w @daa/core`, `npm run typecheck -w @daa/core` og `npx --workspace web vitest run src/components/__tests__/GodsRedigering.test.tsx src/data/__tests__/redaktionWrite.gods.test.ts --silent=true` → PASS. `npx --workspace web tsc --noEmit -p tsconfig.test.json` → 0 fejl.
- [ ] **Step 5: Commit** `feat(core): delte ejerforholdsregler for web og mobil (#749)`

### Task 2: Skrivelaget spærrer kildeløse godsrelationer; mobil får `tilfoejEjerforhold`

**Files:**
- Modify: `web/src/data/redaktionWrite.ts` (`buildRpcCall` grenene `relation|gods|hverv` ~701 og `tilfoejRelation` ~718; `KRAEVER_GYLDIGT_KALD` ~1010)
- Modify: `mobile/src/data/redaktionWrite.ts` (`Change.art` ~62-64, `buildRpcCall` ~298 og ~310, ny gren `tilfoejEjerforhold`, `oversaetFejl` ~603)
- Test: `web/src/data/__tests__/redaktionWrite.gods.test.ts`, `mobile/src/data/__tests__/redaktionWrite.test.ts` (vend testen ved `tilfoejRelation` estate/ejer ~260-265)

**Interfaces:**
- Consumes: `godsFejlTekst` (Task 1)
- Produces: mobil `Change` med `art: 'tilfoejEjerforhold'`, `subjektType: 'estate'`, `subjektId: <godsId>`, `payload: { personId, rolle, periodeRaw, sourceId, sideTrykt, citat }` — samme form som web.

- [ ] **Step 1: Skriv fejlende tests** (begge apps): `buildRpcCall({art:'tilfoejRelation', subjektType:'person', subjektId:'7', payload:{objektType:'estate', objektId:'3', rolle:'ejer', periodeRaw:null}})` → `null`; samme for art `gods` og `relation` med `objektType:'estate'` → `null`; `tilfoejRelation` med `objektType:'organisation'` → `{ fn:'red_tilfoej_relation', ... }` uændret. Web: `planCall({art:'tilfoejRelation', …objektType:'estate'}, 'redaktion')` og `planCall({art:'gods', …objektType:'estate'}, 'redaktion')` kaster (ikke forslag); `planCall({art:'tilfoejRelation', …objektType:'organisation'}, 'medlem')` giver stadig `red_suggest`. Mobil: `buildRpcCall` for `tilfoejEjerforhold` giver præcis webs args for samme input (inkl. trim, `''`→`null` for periode/side, `null` ved tom citat/rolle eller ugyldigt id); `oversaetFejl('EJERFORHOLD_CITAT_TOMT: bogens ordlyd mangler')` → `'Bogens ordlyd mangler.'`.
- [ ] **Step 2: Kør** web `npx --workspace web vitest run src/data/__tests__/redaktionWrite.gods.test.ts --silent=true` og mobil `npm test -w mobile -- redaktionWrite` → FAIL.
- [ ] **Step 3: Implementér.** Spærring: i begge `buildRpcCall`, returnér `null` når `payload.objektType === 'estate'` i grenene `relation|gods|hverv` og `tilfoejRelation`. Web: tilføj `'tilfoejRelation'`, `'relation'`, `'gods'` og `'hverv'` til `KRAEVER_GYLDIGT_KALD` (ellers falder de gamle arter med estate igennem til `red_suggest`); et medlems gyldige kald (organisation) bliver stadig et forslag. Mobil: literal gren for `tilfoejEjerforhold` (kopi af webs ~678-691), og `oversaetFejl` kalder `godsFejlTekst` før de generiske fald.
- [ ] **Step 4: Kør** de to test-kommandoer + `npm run test -w @daa/core -- paritet` + `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` → PASS / 0 fejl.
- [ ] **Step 5: Commit** `fix(redaktion): kildeløse godsrelationer afvises i skrivelaget; mobil får tilfoejEjerforhold (#749)`

### Task 3: Redaktørlæsning af et godses ejerforhold (begge apps)

**Files:**
- Modify: `web/src/data/redaktionRead.ts`, `mobile/src/data/redaktionRead.ts`
- Test: `web/src/data/__tests__/redaktionRead.test.ts`, `mobile/src/data/__tests__/redaktionRead.test.ts`

**Interfaces:**
- Produces (samme i begge apps):
  - `type GodsEjerforhold = { relationId: string; personId: string; rolle: string; periode: string | null; udgave: string | null }`
  - `mapGodsEjerforhold(rels: RawRel[], assertions: RawAssertion[], citations: RawCitation[], sources: RawSource[]): GodsEjerforhold[]` (ren funktion; testes uden netværk)
  - `fetchGodsEjerforhold(estateId: string): Promise<GodsEjerforhold[]>` — kaster ved fejl (en fejlet hentning må ikke ligne »ingen ejere«)

- [ ] **Step 1: Skriv fejlende test** for `mapGodsEjerforhold`: kun `subjekt_type='person'`, `objekt_type='estate'` og rolle i `GODS_ROLLER` tages med (en `hører_under`-række og en `medlem`-række udelades); forpagter og lejer kommer med; udgave hentes via assertion (`target_type='relation'`, `target_id=relation.id`) → citation → source; flere kilder → distinkte `source.udgave ?? source.titel`, sorteret efter `source.aar`, sammenføjet med `', '`; relation uden assertion/citation → `udgave: null`; sortering på første årstal i perioden (`/\d{3,4}/`, som `sorterHoererUnder` i web `redaktionRead.ts:782-791`), perioder uden årstal sidst, tie-break relationId. Mobil: `fetchGodsEjerforhold` kaster `'Ingen forbindelse til basen.'` uden klient (som `fetchSletPreview`).
- [ ] **Step 2: Kør** web `npx --workspace web vitest run src/data/__tests__/redaktionRead.test.ts --silent=true`, mobil `npm test -w mobile -- redaktionRead.test` → FAIL.
- [ ] **Step 3: Implementér** `mapGodsEjerforhold` og `fetchGodsEjerforhold`: fire separate `.from(...)`-kald (`relation` filtreret på `objekt_type=estate`, `objekt_id`, `subjekt_type=person`, `rolle in (...)`; `assertion` `target_type=relation` + `target_id in (...)`; `citation` `assertion_id in (...)`; `source` `id in (...)`), ingen indlejring. Mobil: læsningen bruges kun fra redaktionsskærme og føres ikke ind i `lokalKopi`.
- [ ] **Step 4: Kør** testene + `npm run test -w @daa/core -- paritet` + `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` + web `tsc` → PASS / 0 fejl (relation/assertion/citation/source er allerede `B`).
- [ ] **Step 5: Commit** `feat(redaktion): læs et godses ejerforhold med udgave (#749)`

### Task 4: Web-UI — personsiden henviser til godset; ejerliste; entydige feltnavne

**Files:**
- Modify: `web/src/Redaktion.tsx` (»Godser & besiddelser« ~2601, `koblingsAendring` ~2628, `renderPicker` ~2639, GodsRedigering-indlejring ~3118, ny state for forvalg)
- Modify: `web/src/components/GodsRedigering.tsx` (prop `forvalgtPersonId?: string`, ejerliste, `aria-label`)
- Test: `web/src/components/__tests__/GodsRedigering.test.tsx` (mock `fetchGodsEjerforhold` via `vi.mock('../../data/redaktionRead', async (io) => ({ ...(await io()), fetchGodsEjerforhold: vi.fn().mockResolvedValue([]) }))`), `web/src/__tests__/Redaktion.majorat.test.tsx` (tilføj `fetchGodsEjerforhold: vi.fn().mockResolvedValue([])` i dens `redaktionRead`-mock), ny `web/src/__tests__/Redaktion.tilfoejGods.test.tsx`

**Interfaces:**
- Consumes: `fetchGodsEjerforhold`, `GodsEjerforhold` (Task 3); `EJERFORHOLD_ROLLER` (Task 1)
- Produces: `GodsRedigering` props `forvalgtPersonId?: string`, `onOpenPerson?: (personId: string) => void`, `revision?: number`

- [ ] **Step 1: Skriv fejlende tests.**
  - `Redaktion.tilfoejGods.test.tsx`: som redaktør på en persons side → »+ Tilføj gods (med kilde)« → vælg et gods → ingen skrivning sendes (mock af `run`/rpc kaldes ikke), godssiden vises, og »Tilføj ejer« har personen valgt (»Valgt: <navn>«). Godsvælgeren viser ikke et gods med `slags: 'ikke_gods'`. Som medlem (ikke redaktør) vises knappen ikke.
  - `GodsRedigering.test.tsx`: `forvalgtPersonId` giver valgt person ved mount; ejerlisten viser #id, navn, år, rolle »Forpagter«, periode og udgave, og »—« når udgave er `null`; en fejlet hentning viser »Kunne ikke hente ejerne« (ikke en tom liste); ny `revision` genhenter listen; felterne har entydige navne på et gods med `slags: 'gård'` (så »Hører under« vises): `getByRole('textbox', { name: 'Bogens ordlyd for ejerforholdet' })` / `{ name: 'Bogens ordlyd for hører under' }`, `getByRole('combobox', { name: 'Kilde for ejerforholdet' })` / `{ name: 'Kilde for hører under' }`, tilsvarende `textbox` for Periode.
- [ ] **Step 2: Kør** `npx --workspace web vitest run src/__tests__/Redaktion.tilfoejGods.test.tsx src/components/__tests__/GodsRedigering.test.tsx --silent=true` → FAIL.
- [ ] **Step 3: Implementér.** `koblingsAendring` mister `gods`; i `renderPicker` for `gods`: filtrér `ikke_gods`, og `onPick` sætter `setForvalg({ estateId: id, personId: recordId })`, kalder `setPicker(null); setPickQuery('')` og `openRecord('estate', id)` — ingen `run`. Forvalget gives som `forvalgtPersonId` kun når `forvalg.estateId === curRecord.id`; ryd det ikke i `[path]`-effekten, men efter en LIVE »Tilføj ejer« (via `onAendret`) og når redaktøren åbner en anden post fra personsiden. Knaptekst »+ Tilføj gods (med kilde)« og titel »Vælg gods — kilden udfyldes på godsets side«; `subHeader` (`Redaktion.tsx:2490`) får en valgfri parameter, så tilføj-linket kun vises når `role === 'redaktion'`. `TilfoejEjerForm` starter med `personId`/`soeg` fra forvalget og ruller i syne med `ref.current?.scrollIntoView?.({ block: 'center' })` (jsdom har ingen `scrollIntoView`). Ejerlisten i `GodsRedigering` over »Tilføj ejer«, genhentes på prop `revision={godsRevision}` (dækker også fortryd via `refreshGodser`); fejl → »Kunne ikke hente ejerne«; rækker er `<a href={redaktionPath('person', id)}>` med `onNavigate` → `onOpenPerson`, som `linkRow`. `aria-label` på Kilde/Bogens ordlyd/Periode i begge formularer med suffikset »for ejerforholdet« / »for hører under«; `<label for>` bevares.
- [ ] **Step 4: Kør** de to testfiler + `npx --workspace web vitest run src/components/__tests__/GodsRedigering.test.tsx src/__tests__ --silent=true` + web `tsc` + `npm run lint -w web -- --max-warnings 10` + `npm run build -w web` → PASS / 0 fejl. Derefter e2e lokalt: `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx --workspace web playwright test` — resultatet skrives i rapporten (og senere i PR'en).
- [ ] **Step 5: Commit** `feat(web): personsiden henviser til godset for ejere med kilde; ejerliste på godssiden (#749)`

### Task 5: Mobil-UI — personsiden navigerer; godsets skærm får Ejere og »Tilføj ejer«

> Ændret under udførelse (20/12): ingen auto-åbning på mobil; godsets skærm viser en fremhævet knap »+ Tilføj <navn> som ejer« (InteractionManager er en stub i RN 0.85.3, så auto-åbning kunne ikke gøres sikker).

**Files:**
- Modify: `mobile/src/app/redaktion/person/[id].tsx` (~668 »+ Tilføj gods«, ~698-711 `RelTilfoejSheet`-brug)
- Modify: `mobile/src/components/redaktion/EntitetPicker.tsx` (udelad `ikke_gods` for estate)
- Modify: `mobile/src/app/redaktion/entitet/materiale.tsx` (tynd: læser `forvalgtPersonId?: string` fra `useLocalSearchParams` og viser `<EjereSektion>` for `type=gods`)
- Create: `mobile/src/components/redaktion/TilfoejEjerSheet.tsx`, `mobile/src/components/redaktion/EjereSektion.tsx` (liste + egen `pending`/`SkrivePreviewSheet`, som `MaterialeSektion`)
- Create: `mobile/src/components/redaktion/godsRute.ts` med ren hjælper `godsRuteMedForvalg(personId: string, v: { objektId: string; navn: string })` → `{ pathname: '/redaktion/entitet/materiale', params: { type: 'gods', id: v.objektId, navn: v.navn, forvalgtPersonId: personId } }`
- Test: `mobile/src/components/redaktion/__tests__/TilfoejEjerSheet.test.tsx`, `mobile/src/components/redaktion/__tests__/EjereSektion.test.tsx`, `mobile/src/components/redaktion/__tests__/godsRute.test.ts` (inkl. kildetekst-test i stil med `components/__tests__/soegevaelgerTastatur.test.tsx:104`: `[id].tsx` bruger `godsRuteMedForvalg` og sender ikke længere `tilfoejRelation` for estate)

**Interfaces:**
- Consumes: `EJERFORHOLD_ROLLER`, `ejerforholdKanGemmes` (Task 1); mobil `Change` `tilfoejEjerforhold` (Task 2); `fetchGodsEjerforhold` (Task 3)
- Produces: route `/redaktion/entitet/materiale` med params `type=gods`, `id`, `navn`, valgfri `forvalgtPersonId`

- [ ] **Step 1: Skriv fejlende tests.** `TilfoejEjerSheet`: »Gem« deaktiveret til person, kilde og bogens ordlyd er udfyldt; forvalgt person vises valgt; gem kalder `onGem` med `{ personId, rolle, periodeRaw, sourceId, sideTrykt, citat }`. `EjereSektion` (store mocket via `useStore`-selector som `SletBekraeftSheet.test.tsx`): viser rækker fra mocket `fetchGodsEjerforhold` (udgave »—« ved `null`) og »+ Tilføj ejer«; ved `slags: 'ikke_gods'` vises »+ Tilføj ejer« ikke; fejl → »Kunne ikke hente ejerne«; med `forvalgtPersonId` åbner arket automatisk med personen valgt; efter LIVE (`onApplied` uden dryRun) kaldes `loadRedaktionModel(true)` og listen genhentes. `godsRute`: `godsRuteMedForvalg('7', { objektId: '3', navn: 'Testgård' })` giver præcis objektet ovenfor.
- [ ] **Step 2: Kør** `npm test -w mobile -- TilfoejEjerSheet EjereSektion godsRute` → FAIL.
- [ ] **Step 3: Implementér.** Personsiden (`id` = personens id, `[id].tsx:91`): `EntitetPicker.onValg` for estate → `router.push(godsRuteMedForvalg(id!, v))`; `RelTilfoejSheet` kun for organisation. `materiale.tsx` forbliver tynd. `EjereSektion`: slags fra `aux.godsListe` efter id; liste + »+ Tilføj ejer«; arket sætter `pending` med `{ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: godsId, payload }`, som vises i `<SkrivePreviewSheet change={pending} …/>`; efter LIVE `loadRedaktionModel(true).catch(() => {})` + genhent. Person vælges med `PersonPicker` (renderet som søskende til arket, ikke indlejret — iOS-modaler), kilde fra `aux.kildeListe`, roller fra `EJERFORHOLD_ROLLER`, gem-tjek `ejerforholdKanGemmes`.
- [ ] **Step 4: Kør** hele `npm test -w mobile` + `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` → PASS / 0 fejl.
- [ ] **Step 5: Commit** `feat(mobil): Tilføj ejer med kilde på godsets skærm; personsiden henviser dertil (#749)`

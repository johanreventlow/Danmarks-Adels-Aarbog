# Livsrejse-kortet: fuldskærm på mobil og startzoom på landsdelsniveau — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Minikort starter højst på zoom 8 (web + mobil); mobilens Livsrejse-minikort åbner et fuldskærmslag med zoom/træk og samme punkt-tryk som i dag.

**Architecture:** Én konstant (`MINI_MAX_ZOOM`) sænkes; et nyt valgfrit tilpasningsloft (`tilpasMaxZoom`) gives til mobilens `geoMapHtml`/`GeoMap` og web's `GeoMap`, så fuldskærmskortene åbner på 8, mens øvrige explorer-kort beholder 15. En ny mobilkomponent `LivsrejseKort` lægger en trykflade over minikortet og åbner en RN `Modal` med explorer-kortet.

**Tech Stack:** TypeScript, React Native/Expo SDK 56 (`react-native-webview`, `react-native-safe-area-context`, jest + RN Testing Library), React/Vite (vitest + Testing Library), MapLibre GL i WebView/browser.

**Spec:** `docs/superpowers/specs/2026-12-20-livsrejse-fuldskaerm-og-startzoom-design.md`

## Global Constraints

- Landsdelsniveau = zoom **8** (`MINI_MAX_ZOOM`); explorer-kort uden `tilpasMaxZoom` beholder **15**.
- `SKYGGE_MIN_ZOOM` (10), `KLYNGE_MAX_ZOOM` (11) og kortfanen (`daaKortHtml.ts`) røres ikke.
- Mobilens minikort får **ingen** `onPointPress`; fuldskærmslaget lukker **ikke** ved tryk på kortet — kun ✕ og `onRequestClose`.
- Web's `MapLightbox` forbliver ren betragter: ingen `onVaelgPerson`/`onVaelgGods`.
- Tekster: mærke `⤢ Forstør`, trykfladens `accessibilityLabel` `Forstør kortet`, bjælkens titel `Livsrejse`, luk-knap `✕` med `accessibilityLabel` `Luk kortet`.
- Testdata er opdigtede: brug `LIVSREJSE_KANTTILFAELDE` (`packages/core/src/__tests__/livsrejseKortFixtures.ts`); skriv aldrig virkelige personers navne, år eller id'er i kode, tests eller kommentarer.
- Ingen database-, RLS-, CSP- eller anon-ændring.
- Worktree: `.claude/worktrees/mobil-kort-fuld-skaerm`, gren `feat/mobil-kort-fuld-skaerm`. Én kommando pr. Bash-kald, ingen `cd`/heredocs; `git add` og `git commit` som to kald. Ingen Claude-attribution i commits.
- Mobilkode: læs Expo SDK 56-dokumentationen (`mobile/AGENTS.md`) før nye API'er tages i brug.

## Review Focus

1. Tryk på minikortet på **Android**: trykfladen skal ligge over WebView'et (absolut, efter WebView'et i træet), ellers sluger WebView'et trykket — Task 3 tester, at tryk på trykfladen åbner laget, og at minikortets `GeoMap` ikke får `onPointPress`.
2. Tryk på et punkt i fuldskærm må **ikke** lukke laget (iOS bobler WebView-tryk op) — Task 3 tester, at laget forbliver åbent efter `onPointPress` med personens eget punkt.
3. Fremmed punkt (syntetisk) skal lukke laget **før** navigationen — Task 3 tester rækkefølgen.
4. Sikker zone: bjælken under statuslinje/Dynamic Island og kortets bund fri af home-indikatoren — Task 3 tester, at `insets.top`/`insets.bottom` bruges (mock `useSafeAreaInsets`); telefontest i Task 5.
5. Explorer-kort uden loft (godsliste, oversigt) må ikke ændre sig — Task 2 og Task 4 tester, at `fitBounds` stadig får 15 uden `tilpasMaxZoom`.

---

### Task 1: Landsdelsniveau for alle minikort (konstanten)

**Files:**
- Modify: `packages/map-style/src/index.ts:7-9` (værdi 10.5 → 8; kommentar: landsdel, PE 20/12, ikke byniveau)
- Modify: `web/src/components/GeoMap.tsx:314` (kommentar »byniveau« → landsdel)
- Modify: `mobile/src/components/__tests__/geoMapHtml.test.ts:232` (importér `MINI_MAX_ZOOM` fra `@daa/map-style` i stedet for `10.5`)
- Modify: `web/src/components/__tests__/GeoMap.test.tsx:~396` (tilføj `maxZoom: MINI_MAX_ZOOM` / `maxZoom: 15` i de eksisterende `objectContaining` for mini/stor)
- Test: `mobile/src/components/__tests__/geoMapLivsrejse.test.ts` (findes, rød)

**Interfaces:**
- Produces: `MINI_MAX_ZOOM === 8` (eksporteret fra `@daa/map-style`).

- [ ] **Step 1: Bekræft de røde tests**
  Run: `npm test --prefix mobile -- src/components/__tests__/geoMapLivsrejse.test.ts`
  Expected: 8 failed (`maxZoom: 10.5`), 1 todo.
- [ ] **Step 2: Skærp web-testen** — mini: `expect.objectContaining({ padding: 36, maxZoom: MINI_MAX_ZOOM })`, stor: `expect.objectContaining({ padding: 60, maxZoom: 15 })`, plus ny test `minikortet starter højst på landsdelsniveau`: `expect(MINI_MAX_ZOOM).toBe(8)` og `fitBounds` for `LIVSREJSE_KANTTILFAELDE.etSted.points` i mini får `maxZoom: 8` (importér fixturen relativt fra `../../../../packages/core/src/__tests__/livsrejseKortFixtures`); ret mobilens hårdkodede `10.5` til konstanten.
  Run: `VITE_SUPABASE_URL=http://localhost:54321 VITE_SUPABASE_ANON_KEY=dummy npm run test -w web -- src/components/__tests__/GeoMap.test.tsx`
  Expected: kun den nye landsdelstest FAIL (8 ≠ 10.5).
  (Alle web-testkommandoer i planen kræver de to dummy-variabler foran; `.env*` er spærret i worktrees.)
- [ ] **Step 3: Sæt `MINI_MAX_ZOOM = 8`** og ret de to kommentarer.
- [ ] **Step 4: Kør**
  `npm test --prefix mobile -- src/components/__tests__/geoMapLivsrejse.test.ts src/components/__tests__/geoMapHtml.test.ts` → 8 passed + 1 todo, geoMapHtml grøn.
  Web-kommandoen fra Step 2 → grøn.
- [ ] **Step 5: Commit** — `feat(kort): minikort starter højst på landsdelsniveau (zoom 8)`

### Task 2: Tilpasningsloft og tal-valg i mobilens kort-HTML

**Files:**
- Modify: `mobile/src/components/geoMapHtml.ts` (`geoMapHtml`-signatur, `fitBounds`-linjen ~188, `kortStedEgenskaber`-kaldet :116, klyngelaget :163; ret kommentarerne :156 og `GeoMap.tsx:28-29`)
- Modify: `mobile/src/components/GeoMap.tsx` (props + `useMemo`-deps)
- Test: `mobile/src/components/__tests__/geoMapHtml.test.ts` (brug `koer`-harnessen), `mobile/src/components/__tests__/geoMapLivsrejse.test.ts`

**Interfaces:**
- Consumes: `MINI_MAX_ZOOM` (Task 1).
- Produces:
  - `geoMapHtml(points: GeoPoint[], mode: 'mini' | 'explorer', noegle?: string, opts?: { tilpasMaxZoom?: number; visTal?: boolean }): string` — `fitBounds.maxZoom = opts.tilpasMaxZoom ?? (mini ? MINI_MAX_ZOOM : 15)`; tal = `interactive && (opts.visTal ?? true)` (som web's `mode !== 'mini' && visTal`); med tal = false skjules **både** stedernes tal og klyngesummen (`kort-klynger`'s `text-field` bliver `''`), som web's fuldskærm.
  - `GeoMap` props: `tilpasMaxZoom?: number`, `visTal?: boolean` (sendes uændret til `geoMapHtml`; begge i `useMemo`-deps).

- [ ] **Step 1: Skriv tests** i `geoMapHtml.test.ts` (via `koer`, udvid den med et `opts`-argument):
  - `explorer uden opts: fitBounds maxZoom 15` (uændret adfærd).
  - `explorer med { tilpasMaxZoom: 8 }: fitBounds maxZoom 8`.
  - `explorer med { visTal: false }: kort-steder-features har visTal false`; `explorer uden opts: visTal true`.
  - `mini med { visTal: true }: visTal stadig false`.
  - `explorer med { visTal: false }: klyngelaget har tom tekst` (layout `text-field` på `kort-klynger` er `''`); uden opts: `['to-string', ['get', 'sum']]`.
  I `geoMapLivsrejse.test.ts`: erstat `it.todo` med en løkke over `LIVSREJSE_KANTTILFAELDE`: `geoMapHtml(points, 'explorer', 'k', { tilpasMaxZoom: MINI_MAX_ZOOM, visTal: false })` indeholder `maxZoom: 8,`.
- [ ] **Step 2: Kør** — de røde er `tilpasMaxZoom: 8`, `visTal: false` (steder og klynger) og de 8 explorer-tilfælde; »uden opts« og »mini med visTal true« er grønne allerede.
- [ ] **Step 3: Implementér** signaturen ovenfor i `geoMapHtml.ts` og props i `GeoMap.tsx`.
- [ ] **Step 4: Kør** `npm test --prefix mobile -- src/components/__tests__/geoMapHtml.test.ts src/components/__tests__/geoMapLivsrejse.test.ts` → grøn (16 Livsrejse-tests).
- [ ] **Step 5: Commit** — `feat(mobil): kortet får valgfrit tilpasningsloft og tal-valg`

### Task 3: `LivsrejseKort` — trykflade og fuldskærmslag, sat ind på personsiden

**Files:**
- Create: `mobile/src/components/LivsrejseKort.tsx`
- Modify: `mobile/src/app/person/[id].tsx:311-328` (erstat `<GeoMap … mode="mini" onPointPress=…>` med `<LivsrejseKort …>`; flyt den eksisterende handlers to grene ind i de to props)
- Test: `mobile/src/components/__tests__/LivsrejseKort.test.tsx`

**Interfaces:**
- Consumes: `GeoMap` med `tilpasMaxZoom`/`visTal` (Task 2), `MINI_MAX_ZOOM` (Task 1).
- Produces: `export function LivsrejseKort(props: { points: GeoPoint[]; personId: string; onVisSted: (punkt: GeoPoint) => void; onAabnPerson: (personId: string) => void })` (returtype udeladt; `JSX` er ikke globalt med @types/react 19)
  - Minikort: `<GeoMap points mode="mini" />` (ingen `onPointPress`) + en absolut `Pressable` (`StyleSheet.absoluteFill`, `accessibilityRole="button"`, `accessibilityLabel="Forstør kortet"`) lagt **efter** kortet, med mærket `⤢ Forstør` øverst til højre (stil som web's `ExpandableMiniMap`, appens tokens).
  - Lag: `<Modal visible={aaben} animationType="fade" onRequestClose={luk}>`; topbjælke med `paddingTop: insets.top`, titel `Livsrejse`, knap `✕` (`accessibilityLabel="Luk kortet"`); `<GeoMap points mode="explorer" tilpasMaxZoom={MINI_MAX_ZOOM} visTal={false} onPointPress={…} />` i en flex-1-container med `paddingBottom: insets.bottom`. Ingen `Pressable` omkring kortet.
  - `onPointPress(p)`: er `p.personId` sat og ≠ `personId` → gem id'et i tilstand (`ventendePerson`) og `luk()`; en `useEffect` på `[aaben, ventendePerson]` kalder `onAabnPerson(id)` og nulstiller, **først når `aaben` er false** (navigationen sker efter at laget er lukket, ikke i samme tryk). Ellers `onVisSted(p)` (laget forbliver åbent).
- Personsiden: `onVisSted` = den nuværende `livsrejseBegivenheder`/`Alert.alert`-gren; `onAabnPerson` = `router.push(`/person/${id}`)`.

- [ ] **Step 1: Skriv tests** (mock `react-native-webview`, `expo-router` som i `BesiddelserSkaerm.test.tsx`; mock `../GeoMap` som en `jest.fn` der gemmer props; mock `useSafeAreaInsets` → `{ top: 47, bottom: 34, left: 0, right: 0 }`). Brug `LIVSREJSE_KANTTILFAELDE.etSted.points` og `personId="k-person"` (fixturernes id); det fremmede punkt = et af fixturens punkter med `personId: 'k-anden'`. GeoMap-mocken gemmer props i en variabel med `mock`-præfiks (babel-hoist).
  - `minikortet har ingen onPointPress, og laget er lukket fra start` (én GeoMap-render med `mode: 'mini'`, `onPointPress` undefined; `Luk kortet` findes ikke).
  - `tryk på Forstør kortet åbner laget med explorer, tilpasMaxZoom 8 og visTal false`.
  - `✕ lukker laget` og `onRequestClose lukker laget` (repoets mønster: `fireEvent(screen.UNSAFE_getAllByType(Modal).find((m) => m.props.visible)!, 'requestClose')`, jf. `KortPiller.test.tsx:64`).
  - `eget punkt: onVisSted kaldes, laget forbliver åbent`.
  - `fremmed punkt: laget lukkes før onAabnPerson` (`onAabnPerson`-mocken noterer, om en synlig Modal findes i kaldsøjeblikket; forventet: kaldt én gang med `'k-anden'`, og ingen synlig Modal da) — grøn med effekt-udskydelsen ovenfor.
  - `bjælken bruger insets.top og kortet insets.bottom` (style-assertions på testID `livsrejse-bjaelke` / `livsrejse-kortflade`).
- [ ] **Step 2: Kør** `npm test --prefix mobile -- src/components/__tests__/LivsrejseKort.test.tsx` → FAIL (modulet findes ikke).
- [ ] **Step 3: Implementér `LivsrejseKort`** og sæt den ind på personsiden.
- [ ] **Step 4: Kør** testen → grøn; kør også `npm test --prefix mobile` (hele suiten), `npx --prefix mobile tsc --noEmit -p mobile/tsconfig.json` og `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` → grøn / 0 fejl.
- [ ] **Step 5: Commit** — `feat(mobil): Livsrejse-kortet åbner i fuld skærm ved tryk`

### Task 4: Web's fuldskærmskort åbner på landsdelsniveau

**Files:**
- Modify: `web/src/components/GeoMap.tsx` (ny prop; `fitBounds` ~315; effektens deps ~321)
- Modify: `web/src/components/MapLightbox.tsx:73` (send `tilpasMaxZoom={MINI_MAX_ZOOM}`)
- Test: `web/src/components/__tests__/GeoMap.test.tsx`, `web/src/components/__tests__/MapLightbox.test.tsx`

**Interfaces:**
- Consumes: `MINI_MAX_ZOOM` (Task 1).
- Produces: `GeoMap` prop `tilpasMaxZoom?: number` — `fitBounds.maxZoom = tilpasMaxZoom ?? (mode === 'mini' ? MINI_MAX_ZOOM : 15)`; dokumentationskommentar: loft for automatisk tilpasning, ikke for brugerens zoom.

- [ ] **Step 1: Skriv tests**
  - GeoMap: `explorer med tilpasMaxZoom 8: fitBounds får maxZoom 8`; `explorer uden: 15` (findes fra Task 1).
  - MapLightbox: `det forstørrede kort åbner på landsdelsniveau` — `geoMap.mock.lastCall?.[0]` `toMatchObject({ mode: 'explorer', tilpasMaxZoom: MINI_MAX_ZOOM })`; eksisterende test for ingen klikhandling skal stadig være grøn.
- [ ] **Step 2: Kør** `VITE_SUPABASE_URL=http://localhost:54321 VITE_SUPABASE_ANON_KEY=dummy npm run test -w web -- src/components/__tests__/GeoMap.test.tsx src/components/__tests__/MapLightbox.test.tsx` → kun de to nye FAIL.
- [ ] **Step 3: Implementér** prop og `MapLightbox`-kald. Den nye prop skal med i effektens deps uden ny `exhaustive-deps`-advarsel (web-lint står allerede på loftet, 10 advarsler).
- [ ] **Step 4: Kør** samme kommando → grøn; derefter `npm run lint -w web -- --max-warnings 10` → højst 10 advarsler, 0 fejl.
- [ ] **Step 5: Commit** — `feat(web): det forstørrede kort åbner på landsdelsniveau`

### Task 5: Slutkontrol, changelog, telefon og PR

**Files:**
- Modify: `docs/changelog.md` (post 2026-12-20: hvad brugeren ser på web og mobil; »mobil: følger med her«)

- [ ] **Step 1: Hele den lokale port** (som CI's node-job, `.github/workflows/ci.yml`), ét kald pr. kommando, alle exit 0:
  `npm run test -w @daa/core` · `npm run typecheck -w @daa/core` · `npm run test -w @daa/map-style` · `npm run typecheck -w @daa/map-style` ·
  `VITE_SUPABASE_URL=http://localhost:54321 VITE_SUPABASE_ANON_KEY=dummy npm run test -w web` · `npm run lint -w web -- --max-warnings 10` ·
  `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` · `VITE_SUPABASE_URL=http://localhost:54321 VITE_SUPABASE_ANON_KEY=dummy npm run build -w web` ·
  `npm test --prefix mobile` · `npx --prefix mobile tsc --noEmit -p mobile/tsconfig.json` · `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json`.
- [ ] **Step 2: Web e2e lokalt** (kører ikke i CI): `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npm run e2e -w web` → resultat noteres til PR'en (kendt: feed.spec kan fejle på main; `steder-detalje.spec.ts` bruger »Forstør kortet« og skal være grøn).
- [ ] **Step 3: Changelog** og commit — `docs(changelog): Livsrejse-kortet i fuld skærm og startzoom på landsdel`.
- [ ] **Step 4: Opus-slutgennemgang** af hele grenens diff (`git diff origin/main...HEAD`) før push; ret fund i egne commits.
- [ ] **Step 5: Vis projektejeren resultaterne** (tests, e2e, review) — **først derefter** iPhone Release-build: projektejeren kopierer `mobile/.env` fra hovedmappen ind i worktree'en (`.env*` er spærret fra Bash), `zsh ~/.private/daa/telefon-build.sh <worktree>` (læs aldrig `~/.private`). Telefontjek: de otte virkelige personer fra 20/12 (listen i sessionen, ikke i repoet) — ét sted viser landsdelen; knib/træk; tryk på punkt viser begivenheder uden at lukke laget; ✕ og Android-tilbage (hvis muligt) lukker; bjælken fri af Dynamic Island; forklaringen fri af home-indikatoren.
- [ ] **Step 6: Push og draft-PR** efter `docs/pull_request_template.md`, med »mobil: følger med her«, e2e-resultat og »Ingen databaseændring; web går i prod ved merge«.

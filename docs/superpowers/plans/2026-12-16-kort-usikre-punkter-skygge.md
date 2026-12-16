# Kort: blød skygge under usikre punkter — implementeringsplan (#627)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Usikre kortpunkter får en blød bordeaux skygge i meter i alle tre kort (web, mobil stort, mobil lille).

**Architecture:** Radius regnes i `@daa/core` (`effektivKoordinat` → `GeoPoint.skyggeM` → `KortStedSamlet.skyggeM` →
`kortSkygger()` med `r22`). Lagspecifikationen `skyggeLag()` ligger i `@daa/map-style`. Hvert kort får en ikke-klynget
GeoJSON-kilde `kort-skygger` og et `circle`-lag under seglene.

**Tech Stack:** TypeScript, MapLibre GL, vitest (core, map-style, web), jest (mobil).

**Spec:** `docs/superpowers/specs/2026-12-16-kort-usikre-punkter-skygge-design.md`

## Global Constraints

- Radius (meter) efter type: bydel 1000 · by 2000 · kirke 2000 · sogn 3000 · gods 3000 · herred 8000 · amt 8000 · alt andet og `null` 2000.
- Skygge kun på: lånt punkt (radius efter långiverens type); gods via sogn (`sted.skyggeM ?? radius(sted.type)`);
  eget omtrentligt punkt **uden** `wikidata_qid` (radius efter egen type). Aldrig på eget punkt med `wikidata_qid`, eget sikkert punkt eller grå steder.
- `r22 = skyggeM / (0.018661 · cos(lat · π/180))`.
- Lag `kort-skygger`, kilde `kort-skygger` (GeoJSON, `cluster: false`); `type: 'circle'`, `minzoom: 8`,
  `circle-radius: ['interpolate', ['exponential', 2], ['zoom'], 0, 0, 22, ['get', 'r22']]`, `circle-blur: 0.7`,
  `circle-opacity: ['interpolate', ['linear'], ['zoom'], 12, 0.12, 15, 0]`, `circle-color` = bordeaux, ingen stroke. Aldrig i klik-/tryklister.
- Forklaringstekst med skygge, ordret: `Hult punkt = omtrentlig placering · skygge = stedet ligger et sted her omkring`.
  Vises når mindst ét **vist** (ikke gråt) sted har `skyggeM`, uanset zoom; ellers den gamle tekst `Hult punkt = omtrentlig placering`.
- `GeoPoint.skyggeM`, `KortStedSamlet.skyggeM` og mobilens `KortSted.skyggeM` er valgfri (`skyggeM?: number | null`;
  manglende = ingen skygge), så eksisterende testliteraler ikke skal røres; `EffektivKoordinat.skyggeM` er påkrævet.
- Typetjek som i CI (`.github/workflows/ci.yml`) efter hver kodetask: `npm run typecheck -w @daa/core`,
  `npm run typecheck -w @daa/map-style`, `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`,
  `npm --workspace mobile exec -- tsc --noEmit` og `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json`.
  Kør dem, der berører taskens pakker og forbrugere (core-ændringer → alle); alle i Task 7.
- Testdata opdigtede (repoet er offentligt). Ingen databaseændring. Ingen Claude-attribution i commits.
- Kommandoform: én enkel kommando pr. Bash-kald, `git add` og `git commit` som to kald.

## Review Focus

1. Sted med både eget sikkert punkt og et gods, der låner samme koordinat → skal have skygge (største radius), ikke ingen. Test i Task 1.
2. Grå steder (uden for perioden) må aldrig give skygge eller skygge-forklaring, heller ikke på mobilens store kort, hvor grå og viste rejser i samme besked. Test i Task 4 og 6.
3. Gods hvis godssted selv låner fra sit sogn → arver godsstedets `skyggeM` (sognets radius), ikke `null`. Test i Task 1.
4. Skift af lag/periode, så ingen viste steder har skygge → kilden tømmes, og forklaringen falder tilbage til den gamle tekst. Test i Task 4 og 6.
5. Sted på høj bredde → `r22` vokser med 1/cos(lat); ved |lat| ≥ 89.9 (cos → 0, r22 → Infinity) udelades skyggen. Test i Task 1.

---

### Task 1: Kerne — `skyggeM` og `kortSkygger`

**Files:**
- Modify: `packages/core/src/types.ts` (RawPlace, GeoPoint), `packages/core/src/effektivKoordinat.ts`,
  `packages/core/src/buildGeo.ts` (`mkPoint` ~linje 68-90, gods ~92-110), `packages/core/src/kortSteder.ts` (`flet`, `byggSted`, `KortStedSamlet`)
- Create: `packages/core/src/skygge.ts`, `packages/core/src/__tests__/skygge.test.ts`
- Modify: `packages/core/src/index.ts` (`export * from './skygge'`)

**Interfaces:**
- Produces: `RawPlace.wikidata_qid?: string | null`; `EffektivKoordinat.skyggeM: number | null`;
  `GeoPoint.skyggeM?: number | null`; `KortStedSamlet.skyggeM?: number | null` (byggSted sætter altid værdi eller `null`);
  `skyggeRadiusM(type: string | null | undefined): number`;
  `kortSkygger(steder: readonly { lat: number; lon: number; skyggeM?: number | null }[]): { lat: number; lon: number; r22: number }[]`.

- [ ] **Step 1: Skriv fejlende tests i `skygge.test.ts`** (opdigtede steder, fx »Testby«, »Prøvesogn«):
  - `effektivKoordinat`: lånt fra by → `skyggeM 2000`; lånt fra sogn → 3000; lånt fra herred → 8000; lånt fra amt → 8000; lånt fra ukendt type → 2000.
  - eget omtrentligt uden QID, type kirke → 2000; type gods → 3000; type null → 2000.
  - eget omtrentligt **med** `wikidata_qid: 'Q1'` → `skyggeM null` (og `omtrentlig true`); eget sikkert → `null`.
  - `buildGeo`: gods med kun `sted_id` til sogn med eget sikkert punkt → `skyggeM 3000`; til sogn, der selv låner fra by → 2000;
    gods med godssted, der låner fra sogn → 3000; gods med godssted eget sikkert → `null`.
  - `samlKortSteder`: sogn-sted med eget sikkert fødselspunkt + gods på samme koordinat via sognet → stedets `skyggeM 3000`;
    to flettede punkter med 2000 og 3000 → 3000; sted uden usikre punkter → `null`.
  - `kortSkygger`: `[{lat:0,lon:0,skyggeM:1000}]` → `r22 ≈ 1000/0.018661` (toBeCloseTo, 2 decimaler);
    lat 60 → dobbelt så stor `r22` som ved lat 0; elementer med `skyggeM` null/undefined udelades; lat 90 og -89.95 udelades
    (|lat| ≥ 89.9, ellers Infinity); output bevarer lat/lon.
- [ ] **Step 2:** `npm run test -w @daa/core -- skygge` → FAIL.
- [ ] **Step 3: Implementér.** `skyggeRadiusM` slår op i tabellen fra Global Constraints. `effektivKoordinat`: eget punkt →
  `skyggeM = koord_sikkerhed==='omtrentlig' && !wikidata_qid ? skyggeRadiusM(type) : null`; lånt → `skyggeRadiusM(foraelder.type)`.
  `buildGeo`: `mkPoint` tilføjer `'skyggeM'` til `Omit` og kopierer `pl.skyggeM`; gods-via-sogn sætter `skyggeM: sted.skyggeM ?? skyggeRadiusM(sted.type)`.
  `flet`: `første.skyggeM = max(første.skyggeM, p.skyggeM)` (null-sikker). `byggSted`: største `skyggeM` blandt `punkter`, ellers `null`.
- [ ] **Step 4:** `npm run test -w @daa/core` → alt grønt (`buildGeo.test.ts`, `kortSteder.test.ts` uændret; felterne er valgfri).
  Ændrer en eksisterende `toEqual` på et helt GeoPoint/EffektivKoordinat sig, opdatér den med `skyggeM` og nævn det i rapporten.
- [ ] **Step 5:** Alle fire typetjek fra Global Constraints (core rammer alle forbrugere) → 0 fejl.
- [ ] **Step 6: Commit** `feat(core): skyggeradius for usikre kortpunkter (#627)`.

### Task 2: Apps henter `wikidata_qid`

**Files:**
- Modify: `web/src/data/model.ts:189`, `mobile/src/data/load.ts:564`, `packages/core/src/__tests__/paritet.test.ts:169` (`STED`)

- [ ] **Step 1:** Ret `STED` i paritetstesten til `"from('place').select('id,navn,lat,lon,parent_id,type,koord_sikkerhed,wikidata_qid')"`.
- [ ] **Step 2:** `npm run test -w @daa/core -- paritet` → FAIL (apps har gammel select).
- [ ] **Step 3:** Samme select-streng i begge apps.
- [ ] **Step 4:** `npm run test -w @daa/core -- paritet` → PASS.
- [ ] **Step 5: Commit** `feat(kort): web og mobil henter stedets wikidata_qid (#627)`.

### Task 3: Kortstil — `skyggeLag`

**Files:**
- Create: `packages/map-style/src/skygge.ts`, `packages/map-style/src/__tests__/skygge.test.ts`
- Modify: `packages/map-style/src/index.ts` (re-eksport)

**Interfaces:**
- Produces: `SKYGGE_ID = 'kort-skygger'` (lag- og kilde-id); `skyggeLag(farve: string): CircleLayerSpecification`
  (type fra `@maplibre/maplibre-gl-style-spec`, som `stil.ts` allerede bruger; ellers bliver `type` til `string`, og
  `map.addLayer` fejler i web-buildet). Felter: `id`, `type: 'circle'`, `source: SKYGGE_ID`, `minzoom: 8`, `paint` som
  Global Constraints. Ren JSON (ingen funktioner).

- [ ] **Step 1: Test:** `skyggeLag('#7a1f2b')` har `id`/`source` `'kort-skygger'`, `type 'circle'`, `minzoom 8`,
  `paint['circle-color'] === '#7a1f2b'`, `paint['circle-radius']` lig udtrykket fra Global Constraints, opacity-udtrykket ordret,
  ingen `circle-stroke-width`; `JSON.parse(JSON.stringify(lag))` deep-equals `lag`.
- [ ] **Step 2:** `npm run test -w @daa/map-style -- skygge` → FAIL.
- [ ] **Step 3:** Implementér; filen importerer intet tungt.
- [ ] **Step 4:** Test → PASS; `npm run typecheck -w @daa/map-style` → 0 fejl.
- [ ] **Step 5: Commit** `feat(map-style): skyggelag for usikre punkter (#627)`.

### Task 4: Webkortet

**Files:**
- Modify: `web/src/components/GeoMap.tsx` (`tilfoejLag` ~56, `setData` ~259, `visForklaring`/`KORT_FORKLARING` ~27 og ~281)
- Test: `web/src/components/__tests__/GeoMap.test.tsx`

**Interfaces:**
- Consumes: `kortSkygger`, `KortStedSamlet.skyggeM` (Task 1); `skyggeLag`, `SKYGGE_ID` (Task 3).

- [ ] **Step 1: Tests** (filens mock registrerer `addLayer`-rækkefølge, `addSource`-specs og `setData` pr. kilde;
  forklaringen har `data-testid="kort-forklaring"`). Fixtures får eksplicit `skyggeM` (fx `skyggeM: 2000` på `LAANT`),
  fordi GeoMap tager færdige GeoPoints:
  - kilden `kort-skygger` tilføjes med `cluster: false`, og laget `kort-skygger` tilføjes før `kort-graa` (første `addLayer`), i både `explorer` og `mini`.
  - `setData` på `kort-skygger` får én feature pr. vist sted med `skyggeM`, med `properties.r22`; grå steder med `skyggeM` giver ingen feature.
  - forklaringen viser skygge-teksten, når et vist sted har skygge; den gamle tekst, når kun grå steder er usikre med skygge eller ingen har skygge.
- [ ] **Step 2:** `npm run test -w daa-folgesvend-web -- GeoMap` → FAIL.
- [ ] **Step 3:** Implementér: `map.addSource(SKYGGE_ID, { type:'geojson', data: TOM, cluster:false })` og `map.addLayer(skyggeLag(T.bordeaux))`
  øverst i `tilfoejLag`; i `anvend` (~257) hentes kilden `kort-skygger` inden for den eksisterende vagt (som `sted`/`graa`),
  og ved siden af linje 259 får den `setData` med `kortSkygger(samling.steder)` som Point-features (`properties: { r22 }`).
  Ny konstant `KORT_FORKLARING_SKYGGE` (ordret tekst); teksten vælges ud fra `samling.steder.some((s) => s.skyggeM != null)`.
  Laget kommer ikke i `KLIKLAG`.
- [ ] **Step 4:** `npm run test -w daa-folgesvend-web` → grønt; `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` → 0 fejl.
- [ ] **Step 5: Commit** `feat(web): blød skygge under usikre punkter på kortet (#627)`.

### Task 5: Mobilens lille kort (`geoMapHtml`)

**Files:**
- Modify: `mobile/src/components/geoMapHtml.ts`
- Test: `mobile/src/components/__tests__/geoMapHtml.test.ts`

**Interfaces:**
- Consumes: `kortSkygger` (Task 1), `skyggeLag`, `SKYGGE_ID` (Task 3).
- Produces: `export const KORT_FORKLARING_SKYGGE` (ordret tekst) — bruges af Task 6.

- [ ] **Step 1: Tests:** HTML indeholder `kort-skygger` som kilde og lag, og laget tilføjes før `kort-steder` (indeks i strengen);
  en indlejret `SKYGGER`-konstant har én feature for et lånt punkt og ingen for et sikkert; explorer med skygge viser
  skygge-teksten, uden skygge den gamle; mini viser ingen forklaring. Testens `punkt()`-fixture får eksplicit `skyggeM`, hvor der skal være skygge.
- [ ] **Step 2:** `npm test -w mobile -- geoMapHtml` → FAIL.
- [ ] **Step 3:** Implementér: `kortSkygger(samlKortSteder(points, {}).steder)` → indlejret med `indlejr`; kilde + `map.addLayer(<indlejret skyggeLag(Colors.bordeaux)>)` først i `map.on('load')`.
- [ ] **Step 4:** `npm test -w mobile -- geoMapHtml` → PASS; begge mobil-typetjek → 0 fejl.
- [ ] **Step 5: Commit** `feat(mobil): skygge under usikre punkter i minikortet (#627)`.

### Task 6: Mobilens store kort

**Files:**
- Modify: `mobile/src/data/kort.ts` (`KortSted`, `kortSteder` ~62-75), `mobile/src/components/kort/daaKortProtokol.ts` (`TilKort` 'steder'),
  `mobile/src/components/kort/DaaKort.tsx` (~51-59), `mobile/src/components/kort/daaKortHtml.ts` (lag ~236-246, besked ~136, forklaring ~21/83)
- Test: `mobile/src/data/__tests__/kort.test.ts`, `mobile/src/components/__tests__/DaaKort.test.tsx`, `daaKortHtml.test.ts`, `daaKortProtokol.test.ts`

**Interfaces:**
- Consumes: Task 1, 3, 5 (`KORT_FORKLARING_SKYGGE`).
- Produces: `KortSted.skyggeM?: number | null` (`kortSteder` sætter altid værdi eller `null`); `TilKort` 'steder' får `skygger: { lat: number; lon: number; r22: number }[]` og `skyggeForklaring: boolean`.

- [ ] **Step 1: Tests:**
  - `kortSteder`: vist sted arver `s.skyggeM`; gråt sted får `skyggeM: null`, selv om samlingen har en værdi.
  - `DaaKort`: den sendte `steder`-besked har `skygger` kun for ikke-dæmpede steder med skygge og `skyggeForklaring true`;
    uden sådanne steder `skygger: []` og `skyggeForklaring false`.
  - `daaKortHtml`: strengen tilføjer kilde/lag `kort-skygger` før `noejagtighed`; beskedhåndteringen kalder `setData` på `kort-skygger`
    og skifter `#forklaring`-teksten mellem de to konstanter efter `skyggeForklaring`.
  - `daaKortProtokol`: `kodTilKort` med de nye felter er gyldig JSON (roundtrip).
  - Eksisterende eksakte sammenligninger opdateres med de nye felter: `DaaKort.test.tsx:62-68` og `:88-91` (`toEqual` på hele
    `steder`-beskeden) og `daaKortProtokol.test.ts:32-33` (eksakt JSON-streng).
  - `daaKortHtml.test.ts`: mockens `getSource` (~56) sender ukendte id'er til `placeringKilde`; tilføj en
    `skyggeKilde = { setData: jest.fn() }`-gren for `'kort-skygger'` og returnér den fra `koerHtml`, så placeringstestene
    ikke forurenes. `forklaring`-mocken er et almindeligt objekt, så `textContent` kan assertes direkte.
- [ ] **Step 2:** `npm test -w mobile -- kort.test DaaKort daaKortHtml daaKortProtokol` → FAIL.
- [ ] **Step 3:** Implementér som spec'ens afsnit »De tre kort« og »Forklaring«. Teksten skiftes med `textContent` (ingen HTML fra data).
- [ ] **Step 4:** `npm test -w mobile` → grønt; begge mobil-typetjek → 0 fejl.
- [ ] **Step 5: Commit** `feat(mobil): skygge under usikre punkter på det store kort (#627)`.

### Task 7: Slutkontrol og øjemål

- [ ] **Step 1:** Fulde suiter: `npm run test -w @daa/core`, `npm run test -w @daa/map-style`, `npm run test -w daa-folgesvend-web`, `npm test -w mobile`, `npm run build -w daa-folgesvend-web`, plus alle typetjek fra Global Constraints.
- [ ] **Step 2:** e2e lokalt (CLAUDE.md): `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` i `web/`; resultat i PR'en.
- [ ] **Step 3:** Øjemål (projektejeren) på web-preview og telefon: zoom 7 (ingen skygge), 9, 12, 14-15 (toner ud); web-minikortet; nabosteder; skygger under klynger.
- [ ] **Step 4:** Draft-PR med »mobil: følger med her«, `Refs #627` (ikke lukkeord til #652).

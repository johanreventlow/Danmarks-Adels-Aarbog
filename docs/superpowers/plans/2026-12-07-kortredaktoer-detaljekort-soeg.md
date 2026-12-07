# Kortredaktør: detaljekort, stedsøgning og stor kortflade — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Kortredaktøren (Redaktion → Steder) får et detaljeret standardkort, et søgefelt (Nominatim) og et kort der fylder højre rude.

**Architecture:** Ny ren stilfunktion i `@daa/map-style` ved siden af kobberstik-stilen; `kortValg` vælger stil. Ny datafunktion `soegSted` (fetch mod Nominatim, klientside-spærre 1 kald/s). Ny `StedSoeg`-komponent; `PlaceringsKort` får `stil`/`fokus` og fylder sin forælder; `StedDetalje`/`StedPlacering` omlægges til bjælke + kort + sammenklappelig historik.

**Tech Stack:** TypeScript, React 18, maplibre-gl, `@protomaps/basemaps` (allerede afhængighed), vitest + Testing Library (jsdom).

**Spec:** `docs/superpowers/specs/2026-12-07-kortredaktoer-detaljekort-soeg-design.md`

## Global Constraints

- Ingen ny npm-afhængighed. Ingen DB-ændring. Ingen ændring af læserkortene (GeoMap bruger fortsat kobberstik; `kortValg`s standard er `'daa'`).
- Ingen ny ekstern kilde ud over `https://nominatim.openstreetmap.org` (CSP `connect-src`). Skrift: DAA's egne glyffer (`KORT_SKRIFTER`), ingen sprite (`icon-image` fjernes).
- Nominatim: `format=jsonv2`, `countrycodes=dk,de,se`, `limit=8`, `accept-language=da`; søg kun på Enter/knap (aldrig mens man skriver); højst ét kald pr. 1000 ms.
- Søgeresultat flytter kun kortet (`flyTo`, zoom 16) og viser en ring; det sætter ALDRIG nålen.
- Søgefeltet forudfyldes med rækkens `navn` (rækken har intet pålideligt sognenavn — `sub` er en typebetegnelse; afvigelse fra spec, bevidst).
- Dansk UI-tekst; eksisterende kodestil (inline styles, `T`-tema). Tests må ikke bruge virkelige persondata.
- Kør fra worktree-roden: `npm run test -w @daa/map-style`, `npm run test -w web` (workspace-sti; navnet er `daa-folgesvend-web`), og `npx tsc -p web/tsconfig.test.json --noEmit` (fanger testfiler; `tsc -p web` gør ikke).

## Review Focus

1. Tom/blank søgetekst → intet kald, ingen fejl. (Task 2 + 4)
2. Nominatim svarer ikke-200 / netværksfejl / tomt array → læsbar dansk besked, intet crash. (Task 2 + 4)
3. To søgninger inden for 1 s → det andet kald venter, sendes ikke parallelt. (Task 2)
4. Ny række valgt efter søgning → ring og resultatliste nulstilles, feltet forudfyldes med den nye rækkes navn (følger af `key` på StedDetalje). (Task 4)
5. Kortcontainerens størrelse ændres (historik åbnes/lukkes, vindue) → `map.resize()` kaldes. (Task 4)

---

### Task 1: Standardkortstil og stilvalg

**Files:**
- Create: `packages/map-style/src/standard.ts`
- Modify: `packages/map-style/src/index.ts` (eksportér `standardKortStil`)
- Modify: `web/src/components/kortValg.ts`
- Test: `packages/map-style/src/__tests__/standard.test.ts`, `web/src/components/__tests__/kortValg.test.ts`

**Interfaces:**
- Produces: `standardKortStil({ kilde, glyphs }: KortStilValg): StyleSpecification`; `kortValg(mode, noegle, origin, stil?: 'daa' | 'standard')` (default `'daa'`).

- [ ] **Step 1: Failing tests** — `standard.test.ts`: (a) med kilde: `validateStyleMin(stil)` = `[]`; (b) lagene `buildings`, `pois`, `roads_minor` (eller tilsvarende minor-vej-id fra `layers()`), `places_subplace` findes; (c) ingen symbol-lag har `icon-image`; (d) alle `text-font`-værdier (JSON.stringify af alle symbol-lags layout) indeholder kun navne fra `KORT_SKRIFTER`; (e) uden kilde: kun baggrundslag, `sources` = `{}`. `kortValg.test.ts`: `kortValg('explorer','k','https://a','standard').style.layers` indeholder `buildings`; default (`'daa'`) gør ikke.
- [ ] **Step 2:** `npm run test -w @daa/map-style` → FAIL (modul mangler).
- [ ] **Step 3: Implementér** `standardKortStil` i `standard.ts`: `layers('protomaps', namedFlavor('light'), { lang: 'da' })`, alle symbol-lag: fjern `icon-image`, ensret `text-font` til `KORT_SKRIFTER` (genbrug/eksportér `ensretSkrift` fra `stil.ts` frem for at kopiere den; kursiv/normal valgfrit). Ingen kilde → samme papirflade som `daaKortStil`. `kortValg` vælger funktion efter `stil`.
- [ ] **Step 4:** begge testkommandoer → PASS.
- [ ] **Step 5: Commit** `feat(kort): standardkortstil med fuld detalje til kortredaktøren (#602)`

### Task 2: Stedsøgning mod Nominatim

**Files:**
- Create: `web/src/data/stedsoeg.ts`
- Test: `web/src/data/__tests__/stedsoeg.test.ts`

**Interfaces:**
- Produces:
  - `export type StedHit = { navn: string; type: string; omraade: string; lat: number; lon: number }`
  - `export async function soegSted(q: string, opts?: { naer?: [number, number] /* [lon,lat] */; fetchFn?: typeof fetch; nu?: () => number; vent?: (ms: number) => Promise<void> }): Promise<StedHit[]>`
  - `export function typeEtiket(category: string, type: string): string`
  - `export class StedsoegFejl extends Error {}` (besked på dansk, klar til visning)

- [ ] **Step 1: Failing tests** (fetch mockes via `fetchFn`; tid via `nu`/`vent`):
  - URL: host `nominatim.openstreetmap.org`, sti `/search`, params `format=jsonv2`, `countrycodes=dk,de,se`, `limit=8`, `accept-language=da`, `q` = trimmet tekst.
  - Med `naer: [11, 55]`: `viewbox=10,56,12,54` (±1°: venstre,top,højre,bund) og INGEN `bounded`.
  - Blank `q` (`'  '`) → `[]` og `fetchFn` ikke kaldt.
  - Svar `[{ name:'Testgård', display_name:'Testgård, Testsogn, Testkommune, Danmark', category:'historic', type:'manor', lat:'55.5', lon:'11.25' }]` → `[{ navn:'Testgård', type:'herregård', omraade:'Testsogn, Testkommune, Danmark', lat:55.5, lon:11.25 }]` (omraade = display_name uden første led; tomt `name` → første led af display_name).
  - `typeEtiket`: `historic/manor`→`herregård`, `building/manor`→`herregård`, `amenity/place_of_worship`→`kirke`, `building/church`→`kirke`, `place/village`→`landsby`, `place/hamlet`→`landsby`, `place/town`→`by`, `place/city`→`by`, `place/farm`→`gård`, `place/isolated_dwelling`→`gård`, ukendt → `type` rå.
  - HTTP 503 → kaster `StedsoegFejl` med besked `'Søgningen svarer ikke lige nu. Prøv igen om lidt.'`; netværksfejl (fetch kaster) → samme.
  - Spærre: to kald hvor `nu()` returnerer 1000 og 1300 → `vent` kaldt med `700` før andet fetch.
- [ ] **Step 2:** kør testen → FAIL.
- [ ] **Step 3: Implementér** i `stedsoeg.ts`; modul-lokal `sidsteKald`-tid; `fetchFn` default `fetch`, `nu` default `Date.now`, `vent` default `setTimeout`-promise. Ingen ekstra headers (browseren sender Referer; `Referrer-Policy` er `strict-origin-when-cross-origin`).
- [ ] **Step 4:** testen → PASS.
- [ ] **Step 5: Commit** `feat(web): stedsøgning mod OpenStreetMap til kortredaktøren (#602)`

### Task 3: CSP og beslutning

**Files:**
- Modify: `web/vercel.json` (CSP `connect-src` += `https://nominatim.openstreetmap.org`)
- Modify: `docs/decisions.md` (ny `## BESLUTTET:`-post nederst i samme form som nabo-posterne, dateret 2026-12-07: kortredaktøren søger steder via Nominatim; kun søgeteksten sendes, kun redaktør-fladen, ingen anon-grant/DB; Nominatims regler (≤1 kald/s, ingen autocomplete, OSM-kildeangivelse) overholdes klientside; Photon fravalgt (privat fair use); redaktørens kort bruger Protomaps-standardstil, læserkort uændret)
- Test: `web/src/__tests__/vercelHeaders.test.ts`

- [ ] **Step 1: Failing test** `it('tillader Nominatim til kortredaktørens stedsøgning')`: `connect-src` indeholder `https://nominatim.openstreetmap.org`; `img-src` gør ikke.
- [ ] **Step 2:** FAIL. **Step 3:** ret `vercel.json`, skriv decisions-posten. **Step 4:** PASS.
- [ ] **Step 5: Commit** `feat(web): CSP tillader Nominatim; beslutning om stedsøgning (#602)`

### Task 4: Søgefelt, fokusring og kort der fylder ruden

**Files:**
- Create: `web/src/components/kortredaktoer/StedSoeg.tsx`
- Modify: `web/src/components/kortredaktoer/PlaceringsKort.tsx`, `StedDetalje.tsx`, `StedPlacering.tsx`
- Test: `web/src/components/kortredaktoer/__tests__/StedSoeg.test.tsx` (ny), `PlaceringsKort.test.tsx`, `StedPlacering.test.tsx`

**Interfaces:**
- Consumes: `soegSted`, `StedHit`, `StedsoegFejl` (Task 2); `kortValg(..., 'standard')` (Task 1).
- Produces:
  - `StedSoeg({ startTekst, naer, onVaelg, soeg? }: { startTekst: string; naer: [number, number] | null; onVaelg: (h: StedHit) => void; soeg?: typeof soegSted })`
  - `PlaceringsKort` props: fjern `height`; tilføj `fokus?: { lat: number; lon: number } | null`. Kortets div: `height: '100%'`, `minHeight: 400`.

- [ ] **Step 1: Failing tests**
  - `StedSoeg.test.tsx`: feltet har `aria-label="Søg sted på kortet"` og værdien `startTekst`; Enter kalder `soeg('Testgård', { naer })` én gang; resultatrækker viser `navn · type · omraade`; klik på række kalder `onVaelg(hit)`; tomt svar viser `Intet fundet.`; `StedsoegFejl` viser dens besked i `role="alert"`; under søgning er knappen `Søg` deaktiveret; teksten »Søgning: © OpenStreetMap« vises sammen med resultater.
  - `PlaceringsKort.test.tsx`: `kortValg`-stilen er standard (fake Map-konstruktøren modtager en stil hvis `layers` indeholder et lag med id `buildings`); når `fokus` sættes → `flyTo` kaldt med `{ center: [lon, lat], zoom: 16 }`, og nålen (`onNål`) kaldes IKKE; en `ResizeObserver`-callback kalder `map.resize()` (fake ResizeObserver i testen; tilføj `flyTo`/`resize` til FakeMap).
  - `StedPlacering.test.tsx`: historikken ligger i en lukket `<details>` med `<summary>Historik</summary>`; når en række vælges, er søgefeltets værdi rækkens navn.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: Implementér**
  - `PlaceringsKort`: `kortValg('explorer', key, origin, 'standard')`; `fokus`-effekt: `map.flyTo({ center: [lon, lat], zoom: 16 })` + ring som geojson-cirkellag `fokus` (circle-radius 14, ingen fyld, stroke `T.bordeaux`, opacity 0.7) — tilføjes i `load` som `naboer`; `ResizeObserver` på containeren → `map.resize()`, afbrydes i cleanup.
  - `StedDetalje`: rod = flex-kolonne `height: 100%`; øverst kompakt bjælke (navn/status-linje, `StedSoeg`, koordinat, præcis/omtrentlig, Gem/Fjern, advarsler/fejl/besked) i flex-wrap; derunder kortet `flex: 1, minHeight: 400`. `StedSoeg.onVaelg` sætter lokal `fokus`-state → `PlaceringsKort.fokus`. Erstat `MapFallback height={360}` med en fallback der fylder (fx `height={400}`).
  - `StedPlacering`: højre rude = flex-kolonne `height: 100%`, `overflowY: auto`; `StedDetalje` i `flex: 1, minHeight: 0`-boks; historik i `<details>` (lukket) med `<summary>` »Historik« i samme typografi som nu.
- [ ] **Step 4:** `npm run test -w web` → PASS (hele web-suiten); `npx tsc -p web/tsconfig.test.json --noEmit` → 0 fejl.
- [ ] **Step 5: Commit** `feat(web): kortredaktørens kort fylder ruden og får søgefelt (#602)`

### Afslutning (controller)

- Hele web- og map-style-suiten + tsc; e2e lokalt (CLAUDE.md-kommandoen), resultat i PR.
- Manuel røgtest i dev med rigtig Protomaps-nøgle hvis tilgængelig; ellers Vercel-preview (CSP gælder kun dér).
- PR (draft) med »mobil:«-linje: »ikke relevant, fordi mobilen ikke har en kortredaktør endnu; følger i #664«.

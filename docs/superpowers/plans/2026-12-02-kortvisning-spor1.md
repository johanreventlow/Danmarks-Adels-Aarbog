# Kortvisning spor 1: grundkort og delt DAA-stil — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Kortene i web og mobil skifter fra `demotiles.maplibre.org` til Protomaps' hostede vektorfliser i DAA's kobberstiksstil (»fuldt 1700-tal«), bygget af én delt stilpakke.

**Architecture:** Ny DOM/RN-fri workspace-pakke `@daa/map-style` bygger en MapLibre-stil fra `@protomaps/basemaps` + DAA-farver + efterbehandling (fjern moderne lag, vandlinjer, kyst, skovmønster, byflade, skrifter). Web (`GeoMap.tsx`) og mobil (WebView-HTML) bruger samme stil. Kortskrift (EB Garamond, glyph-PBF) ligger statisk på web-domænet under `/kortfiler/glyphs-v1/`. Uden nøgle får kortet en papirflade uden eksterne kald (dev, e2e, tests).

**Tech Stack:** TypeScript, MapLibre GL JS 5.24, `@protomaps/basemaps` 5.7.x, `@maplibre/maplibre-gl-style-spec` ^24.8.1 (typer + `validateStyleMin` i tests), vitest, React (web), Expo/react-native-webview (mobil), Vercel.

**Spec:** `docs/superpowers/specs/2026-12-02-kortvisning-design.md` (spor 1). **Facit for farver og lag:** `docs/superpowers/plans/2026-12-02-kortvisning-prototype.mjs` (runde 6-prototypen PE godkendte; funktionen `byg()` og objektet i `byg({...})`-kaldet). Prototypen validerer rent med `validateStyleMin` (plan-review 2026-12-02).

**Plan-review 2026-12-02 (Opus):** B1-B3 + I1-I6 + minor er indarbejdet nedenfor.

## Global Constraints

- Stilen er »B · kobberstik, fuldt 1700-tal« som i prototypen; afvigelser kun dem, planen nævner.
- Flisekilde: `https://api.protomaps.com/tiles/v4.json?key=<nøgle>`; nøgle fra `VITE_PROTOMAPS_KEY` (web) / `EXPO_PUBLIC_PROTOMAPS_KEY` (mobil). Ingen nøgle i git.
- Fontstack-navne (= glyph-mappenavne, uden mellemrum): `eb_garamond_regular`, `eb_garamond_italic`, `eb_garamond_semibold`.
- Glyph-URL-skabelon: `<origin>/kortfiler/glyphs-v1/{fontstack}/{range}.pbf`. Versionsmappe `glyphs-v1`: nyt byg = ny mappe (`glyphs-v2`), så den lange cache aldrig bliver forældet.
- Kildeangivelse »© OpenStreetMap · Protomaps« synlig på **alle** kort, også minikortet (OSM-licens) — og ikke dækket af andre elementer.
- Ingen ny ekstern kilde ud over `https://api.protomaps.com` (CSP `connect-src`). Skrift serveres fra eget domæne.
- Pynt (kartouche, kompasrose, målestok) kun på »Slægtens kort« og i lysboksen (spec). Minikort og godsoversigten uden pynt. *Afvigelse fra spec, registreret:* spec'ens `variant: 'fuld' | 'mini'` udgår — stilen er ens; pynten er HTML i web og styres af GeoMap-prop'en `pynt`.
- `@daa/map-style` må ikke importere DOM, React, React Native eller `maplibre-gl` (runtime); kun typer fra style-spec (og `validateStyleMin` i tests).
- Al tekst på kortet (også klyngetal) bruger `KORT_SKRIFTER` — ingen standardskrift-forespørgsler (»Open Sans …«).
- `maplibre-gl` og stilpakken forbliver bag lazy-grænsen i `web/src/components/lazyMaps.tsx`.
- Kirketegn, lagvælger, periodevælger og nye punkttegn er IKKE en del af spor 1 (spor 4). Punkterne tegnes som i dag (bordeaux cirkler/klynger).
- Commits: Conventional Commits, dansk beskrivelse, ingen Claude-attribution. Én commit pr. task.
- PR (draft) skal have »mobil:«-linje: »følger med her (stil + skrift + punktfejl); lagvælger/periode følger i spor 4-issue«.

## Review Focus

1. **Manglende nøgle** (lokal dev, e2e, preview uden env): papirflade + punkter, ingen kald til `api.protomaps.com`, ingen fejl. → Task 1 (`kilde=null`), Task 3 (`kortValg` uden nøgle).
2. **Ugyldig stil** (fx et filter i forkert syntaks): MapLibre afbryder indlæsningen → blankt kort, ingen punkter. → Task 1 (`validateStyleMin(stil)` er tom), Task 3/4 (punktlagene får skrift).
3. **Forkert skrift lydløst:** et fontnavn, der ikke findes som glyph-mappe, giver en systemskrift med advarsel. Basemaps gemmer `text-font` inde i `format`-udtryk. → Task 1 (gennemløb af alle udtryk), Task 2 (mapper med `0-255.pbf` og `8192-8447.pbf`).
4. **Skovmønstret** indlæses dobbelt, for sent eller efter unmount → fejl i konsollen eller ingen skov. → Task 3 (registrering + vagt), Task 1 (eneste `fill-pattern`).
5. **Kildeangivelsen dækket eller væk** (minikort havde `attributionControl: false`; »⤢ Forstør« ligger nederst til højre). → Task 3 (`kortValg('mini')` + badge flyttet), Task 4 (mobil-HTML).

---

### Task 1: Pakken `@daa/map-style`

**Files:**
- Create: `packages/map-style/package.json`, `tsconfig.json`, `vitest.config.ts` (mønster fra `packages/theme`)
- Create: `packages/map-style/src/index.ts`, `src/stil.ts`, `src/farver.ts`, `src/kilde.ts`, `src/moenster.ts`
- Test: `packages/map-style/src/__tests__/stil.test.ts`, `src/__tests__/kilde.test.ts`
- Modify: `.github/workflows/ci.yml` (node-jobbet: `map-style · vitest` + `map-style · typecheck` efter theme-trinene), `package-lock.json` (via `npm install` fra roden)

**Interfaces:**
- Produces:
  - `protomapsKilde(noegle: string | undefined | null): VectorSourceSpecification | null` — `null` ved manglende/blank nøgle; ellers `{ type: 'vector', url: 'https://api.protomaps.com/tiles/v4.json?key=' + encodeURIComponent(noegle.trim()), attribution: '<a href="https://protomaps.com">Protomaps</a> © <a href="https://openstreetmap.org/copyright">OpenStreetMap</a>' }`.
  - `daaKortStil(valg: { kilde: VectorSourceSpecification | null; glyphs: string }): StyleSpecification` — kilde-id `'protomaps'`; med `kilde=null`: kun ét `background`-lag i jordfarven, `sources: {}`.
  - `KORT_SKRIFTER = { normal: ['eb_garamond_regular'], kursiv: ['eb_garamond_italic'], halvfed: ['eb_garamond_semibold'] } as const`
  - `TRAE_MOENSTER = { navn: 'traer', svg: string, pixelRatio: 2 } as const` — SVG med `viewBox="0 0 16 16"` og `width="32" height="32"` (rastreres til 32 px → 16 px på kortet ved pixelRatio 2), tegning som prototypens `tegn('traer')`.
  - `KORT_FARVER` (flavor-overrides) og `PAPIR` (jordfarven, `#f8f3e6`).
- Consumes: `@daa/theme` (`color`) for `ink`, `bordeaux`, `gold`; resten som konstanter fra prototypen.

- [ ] **Step 1: Pakkeskelet + afhængigheder.** dependencies: `@protomaps/basemaps` `^5.7.2`, `@daa/theme` `*`. devDependencies: `@maplibre/maplibre-gl-style-spec` `^24.8.1`, `vitest`, `typescript`. `npm install` fra roden; tjek at der kun er én kopi af style-spec i `node_modules` (`npm ls @maplibre/maplibre-gl-style-spec`).

- [ ] **Step 2: Fejlende tests.** Hjælper i testen: `lag(id)` finder et lag og indsnævrer typen (fx `as FillLayerSpecification`), så `filter`/`paint` typechecker. `alleSkrifter(stil)` samler **alle** strenge, der optræder som `text-font`-værdi — også inde i `format`-sektioner (`['format', …, { 'text-font': [...] }]`) og `literal`-udtryk — ved rekursivt gennemløb af symbol-lagenes `layout`.

```ts
const stil = daaKortStil({ kilde: protomapsKilde('k'), glyphs: 'https://x/kortfiler/glyphs-v1/{fontstack}/{range}.pbf' });
const ids = stil.layers.map((l) => l.id);

it('er en gyldig MapLibre-stil', () => expect(validateStyleMin(stil)).toEqual([]));
it('fjerner moderne støj', () => {
  for (const id of ['pois', 'buildings', 'roads_shields', 'address_label', 'roads_oneway', 'boundaries', 'places_subplace', 'roads_other'])
    expect(ids).not.toContain(id);
  expect(ids.some((i) => i.startsWith('roads_tunnels_'))).toBe(false);
});
it('administrative zoner tegnes ikke', () =>
  expect(JSON.stringify(lag('landuse_park').filter)).not.toMatch(/military|nature_reserve|national_park|protected_area|naval_base|airfield/));
it('havet er baggrund; vandlinjer ligger under landfladen', () => {
  expect(JSON.stringify(lag('water').filter)).toContain('ocean');
  const vl = ids.filter((i) => i.startsWith('vandlinje_'));
  expect(vl).toHaveLength(6);
  vl.forEach((i) => expect(ids.indexOf(i)).toBeLessThan(ids.indexOf('earth')));
});
it('søomrids kun om søer', () => expect(JSON.stringify(lag('kyst_soe').filter)).toMatch(/lake.*reservoir.*pond/));
it('skov som mønster fra zoom 7; byflade fra zoom 10', () => {
  expect(lag('skov_traer').minzoom).toBe(7);
  expect(lag('skov_traer').paint?.['fill-pattern']).toBe(TRAE_MOENSTER.navn);
  expect(lag('byflade').minzoom).toBe(10);
});
it('eneste fill-pattern er træmønstret', () => { /* alle lag med paint['fill-pattern'] → Set == {TRAE_MOENSTER.navn} */ });
it('al tekst bruger DAA-skrifterne, også inde i format-udtryk', () => {
  const tilladte = new Set(Object.values(KORT_SKRIFTER).flat());
  for (const f of alleSkrifter(stil)) expect(tilladte.has(f)).toBe(true);
  expect(alleSkrifter(stil).size).toBeGreaterThan(0);
});
it('ingen sprite og ingen ikoner', () => {
  expect(stil.sprite).toBeUndefined();
  for (const l of stil.layers) if (l.type === 'symbol') expect(l.layout?.['icon-image']).toBeUndefined();
});
it('glyphs-URL sendes uændret igennem', () => expect(stil.glyphs).toBe('https://x/kortfiler/glyphs-v1/{fontstack}/{range}.pbf'));
it('uden kilde: kun papirflade, ingen sources, stadig gyldig', () => {
  const tom = daaKortStil({ kilde: null, glyphs: 'g' });
  expect(tom.sources).toEqual({});
  expect(tom.layers.map((l) => l.type)).toEqual(['background']);
  expect(validateStyleMin(tom)).toEqual([]);
});
```
  `kilde.test.ts`: `protomapsKilde(undefined)`, `null`, `''`, `'  '` → `null`; `protomapsKilde('a b')` → url slutter på `key=a%20b`; attribution indeholder `OpenStreetMap` og `Protomaps`.

- [ ] **Step 3: Kør og se dem fejle** — `npm run test -w @daa/map-style` → FAIL (moduler mangler).

- [ ] **Step 4: Implementér** ved at porte prototypens `byg()` og farveobjektet til `stil.ts`/`farver.ts`. Afvigelser fra prototypen:
  - Flavor får `regular: 'eb_garamond_regular'`, `italic: 'eb_garamond_italic'`, `bold: 'eb_garamond_semibold'` (basemaps' flavor-felter for skrift), så også `format`-sektionerne bruger DAA-skrifterne. Den efterfølgende overskrivning af `text-font` (normal/kursiv som i prototypen) beholdes. Basemaps' »Noto Sans Devanagari …« må ikke overleve (testen fanger det).
  - Kilde: `sources.protomaps = kilde`; prototypens `tiles`/`maxzoom` udgår (TileJSON-URL'en bærer dem).
  - `lang: 'da'`. Ingen færge-ændring: prototypens fjern-liste fjerner allerede `roads_other`, og intet tilbageværende vejlag vælger `kind=ferry` (plan-review B2). Bland aldrig udtryks-syntaks (`['get', …]`) ind i basemaps' ældre filtre (`['all', ['!has', …], …]`) — brug samme syntaks som filtret, du udvider.
- [ ] **Step 5: Kør** — `npm run test -w @daa/map-style && npm run typecheck -w @daa/map-style` → PASS.
- [ ] **Step 6: CI-trin** i node-jobbet (`map-style · vitest`, `map-style · typecheck`, samme form som theme).
- [ ] **Step 7: Commit** — `feat(kort): delt DAA-kortstil i @daa/map-style` (pakke, lockfile, ci.yml).

### Task 2: Kortskrift (glyphs) og Vercel-ruterne

**Files:**
- Create: `web/public/kortfiler/glyphs-v1/eb_garamond_regular/*.pbf`, `…/eb_garamond_italic/*.pbf`, `…/eb_garamond_semibold/*.pbf`
- Create: `docs/kort-glyphs.md` (præcis kommando, kilde-TTF'er med version/URL, licens OFL; hvordan man bygger `glyphs-v2`)
- Modify: `web/vercel.json` (rewrite-mønstret udelukker `kortfiler/`; header-blok for `/kortfiler/(.*)`: `Access-Control-Allow-Origin: *`, `Cache-Control: public, max-age=31536000, immutable`)
- Test: `web/src/__tests__/vercelHeaders.test.ts`, ny `web/src/__tests__/kortGlyphs.test.ts`

**Interfaces:**
- Consumes: `KORT_SKRIFTER` (Task 1) — mappenavnene er præcis de tre fontstack-navne.
- Produces: `/kortfiler/glyphs-v1/{fontstack}/{range}.pbf` (relativ til web-origin).

- [ ] **Step 1: Forudsætning.** Tjek at et glyph-værktøj kan køre lokalt (`build_pbf_glyphs` via `cargo install build_pbf_glyphs`, eller `maplibre/font-maker`). Kan intet køre: status BLOCKED med hvad der mangler — gæt ikke PBF-formatet.
- [ ] **Step 2: Fejlende tests**
  - `kortGlyphs.test.ts`: for hvert navn i `KORT_SKRIFTER` findes `web/public/kortfiler/glyphs-v1/<navn>/0-255.pbf` og `8192-8447.pbf`, begge > 0 bytes.
  - `vercelHeaders.test.ts`: rewrite-reglens `source` (fortolket som regex på stien, som testen allerede gør for andre regler, eller tilsvarende) rammer ikke `/kortfiler/glyphs-v1/eb_garamond_regular/0-255.pbf`, men rammer stadig `/person/42`; header-blokken for `/kortfiler/(.*)` har `Access-Control-Allow-Origin: *`. (Vercel serverer eksisterende statiske filer før rewrites; udelukkelsen gør, at en **manglende** range giver 404 i stedet for `index.html`.)
- [ ] **Step 3: Kør** — `npm run test -w web -- vercelHeaders kortGlyphs` → FAIL.
- [ ] **Step 4: Byg glyphs** af EB Garamond **statiske** TTF'er (ikke variabel font) Regular/Italic/SemiBold (Google Fonts, OFL). Omdøb outputmapperne til de tre fontstack-navne (værktøjet navngiver efter fontens navnetabel, fx »EB Garamond SemiBold Regular«). Behold kun ikke-tomme ranges. Notér alt i `docs/kort-glyphs.md`.
- [ ] **Step 5: Ret `web/vercel.json`** (rewrite + header-blok).
- [ ] **Step 6: Kør** — samme kommando → PASS.
- [ ] **Step 7: Commit** — `feat(kort): EB Garamond som kortskrift under /kortfiler`.

### Task 3: Web — GeoMap på DAA-stilen, pynt og CSP

**Files:**
- Modify: `web/src/components/GeoMap.tsx`, `OverviewMapView.tsx`, `MapLightbox.tsx`, `web/src/test/setup.ts` (maplibre-mock), `web/src/vite-env.d.ts`, `web/.env.local.example`, `web/vercel.json` (CSP), `web/package.json` (dependency `@daa/map-style`)
- Create: `web/src/components/KortPynt.tsx`, `web/src/components/kortPynt.css` (kartouche, kompas, `.maplibregl-ctrl-scale`-overstyring; importeres af GeoMap, så den ligger i lazy-chunken), `web/src/components/kortValg.ts`, `web/src/components/traeMoenster.ts`
- Test: `web/src/components/__tests__/kortValg.test.ts`, `__tests__/KortPynt.test.tsx` (`// @vitest-environment jsdom`), `__tests__/traeMoenster.test.ts`, `web/src/__tests__/vercelHeaders.test.ts`, eksisterende `MapLightbox.test.tsx`/`EstatesView.test.tsx`/`PersonSide.test.tsx` skal forblive grønne

**Interfaces:**
- Consumes: `daaKortStil`, `protomapsKilde`, `TRAE_MOENSTER`, `KORT_SKRIFTER` (Task 1); glyph-skabelonen (Task 2).
- Produces:
  - `kortValg(mode: 'mini' | 'explorer', noegle: string | undefined, origin: string): { style: StyleSpecification; interactive: boolean; attributionControl: { compact: true } }` — glyphs = `origin + '/kortfiler/glyphs-v1/{fontstack}/{range}.pbf'`.
  - `registrerTraeMoenster(map: Pick<maplibregl.Map, 'on' | 'off' | 'hasImage' | 'addImage'>): () => void` — lytter på `styleimagemissing` for `TRAE_MOENSTER.navn`; højst én indlæsning ad gangen; `hasImage`-vagt før `addImage`; returnerer en oprydning, der fjerner lytteren og annullerer en igangværende indlæsning (ingen `addImage` efter oprydning).
  - `GeoMap`-prop `pynt?: { kartouche?: string }` — kun når sat: `ScaleControl` (`bottom-right`) + `<KortPynt>`. Ingen pynt uden prop.
  - `KortPynt({ kartouche }: { kartouche?: string })` — kompasrose altid (`data-testid="kompasrose"`), kartouche kun med titel.

- [ ] **Step 1: Udvid maplibre-mocken** i `web/src/test/setup.ts`: `FakeScaleControl`, `addImage()`, `hasImage()` (returnerer `false`), og eksportér `ScaleControl` sammen med `Map`/`NavigationControl`.
- [ ] **Step 2: Fejlende tests**
  - `kortValg('mini', undefined, 'https://a')` → `interactive: false`, `attributionControl: { compact: true }`, `style.sources` er `{}`.
  - `kortValg('explorer', 'k', 'https://a')` → `style.sources.protomaps.url` indeholder `api.protomaps.com`; `style.glyphs === 'https://a/kortfiler/glyphs-v1/{fontstack}/{range}.pbf'`.
  - `registrerTraeMoenster` med en fake-map (lyttere i et `Map`, `hasImage` styret af testen, `Image` stubbet så `onload` kaldes manuelt): (a) to `styleimagemissing`-hændelser for `traer` før `onload` → `addImage` kaldes præcis én gang; (b) hændelse for et andet navn → intet; (c) `hasImage` sand → intet; (d) oprydning før `onload` → `addImage` kaldes aldrig, og lytteren er fjernet.
  - `KortPynt` med `kartouche="Slægtens Kort"` viser »Danmarks Adels Aarbog«, »Slægtens Kort«, »over Steder og Herregaarde« og kompasrosen; uden prop: ingen kartouche, men kompasrosen.
  - `MapLightbox.test.tsx` (eksisterende) forbliver grøn med lysboksens `pynt={{}}`.
  - `vercelHeaders.test.ts`: `connect-src` indeholder `https://api.protomaps.com`; hverken `img-src` eller `connect-src` indeholder `demotiles.maplibre.org`.
- [ ] **Step 3: Kør** — `npm run test -w web -- kortValg KortPynt traeMoenster vercelHeaders MapLightbox` → de nye FAIL.
- [ ] **Step 4: Implementér**
  - `GeoMap.tsx`: `DEMO_STYLE` væk; `new maplibregl.Map({ container, ...kortValg(mode, import.meta.env.VITE_PROTOMAPS_KEY, location.origin), center, zoom })`; `registrerTraeMoenster(map)` og dens oprydning i effektens cleanup. Klyngetallets lag (`cluster-count`) får `'text-font': [...KORT_SKRIFTER.normal]`. Layout: en ydre wrapper med `position: relative` bærer **højden, rammen og hjørneradius** (det, containeren bærer i dag); kort-containeren får `position: absolute; inset: 0`; `<KortPynt>` er søskende i wrapperen. Punkterne ellers uændrede.
  - `OverviewMapView.tsx`: `pynt={{ kartouche: 'Slægtens Kort' }}`. `MapLightbox.tsx`: lysboksens GeoMap får `pynt={{}}`; `ExpandableMiniMap`'s »⤢ Forstør«-badge flyttes til **øverst til højre** (`alignItems: 'flex-start'`), så kildeangivelsen nederst til højre er synlig. `EstatesView` uændret (ingen pynt).
  - CSS i `kortPynt.css` efter prototypens `.kartouche`, `.k-indre`, `.k-titel`, `.k-lille`, `.kompas`, `.maplibregl-ctrl-scale`; kompassets SVG = prototypens `KOMPAS`; farver fra `T`/tokens.
  - `vite-env.d.ts`: `readonly VITE_PROTOMAPS_KEY?: string`; `.env.local.example`: `VITE_PROTOMAPS_KEY=` med kommentar (offentlig nøgle, beskyttet af domænelisten).
  - `vercel.json` CSP: tilføj `https://api.protomaps.com` til `connect-src`; fjern `https://demotiles.maplibre.org` fra `img-src` og `connect-src`.
- [ ] **Step 5: Hele web-suiten** — `npm run test -w web && npm run build -w web && npm run lint -w web -- --max-warnings 10 && npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` → PASS. Tjek at `maplibre-gl` og `@protomaps/basemaps` kun ligger i lazy-chunken (initial-chunken i `web/dist/assets` nævner dem ikke).
- [ ] **Step 6: e2e lokalt uden nøgle** (fra `web/`) — `VITE_PROTOMAPS_KEY= PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` → samme resultat som på main (kendt: `feed.spec` kan fejle på main); notér resultatet i rapporten.
- [ ] **Step 7: Commit** — `feat(kort): web-kortene på DAA-stilen med Protomaps`.

### Task 4: Mobil — samme stil i WebView'et (+ punktfejl)

**Files:**
- Create: `mobile/src/components/geoMapHtml.ts` (ren funktion, ingen RN-import)
- Modify: `mobile/src/components/GeoMap.tsx` (bruger `geoMapHtml`; WebView `source={{ html, baseUrl: KORT_ORIGIN }}`), `mobile/package.json` (dependency `@daa/map-style`), `mobile/jest.config.js` (`@protomaps/.*` i `transformIgnorePatterns`-undtagelsen), `mobile/.env.example` (`EXPO_PUBLIC_PROTOMAPS_KEY=`)
- Test: `mobile/src/components/__tests__/geoMapHtml.test.ts`

**Interfaces:**
- Consumes: `daaKortStil`, `protomapsKilde`, `TRAE_MOENSTER`, `KORT_SKRIFTER` (Task 1).
- Produces: `KORT_ORIGIN = 'https://danmarks-adels-aarbog.vercel.app'`; `geoMapHtml(points: GeoPoint[], mode: 'mini' | 'explorer', noegle?: string): string`. Glyphs = `KORT_ORIGIN + '/kortfiler/glyphs-v1/{fontstack}/{range}.pbf'`. `baseUrl` giver WebView'et en rigtig origin (nøglens domæneliste) og gør skriften same-origin.

- [ ] **Step 1: Fejlende tests** (`geoMapHtml.test.ts`)
  - HTML indeholder ikke `demotiles.maplibre.org`.
  - **Eksisterende fejl:** HTML matcher ikke `/Colors\./` (i dag står `Colors.bordeaux`/`Colors.surfaceGround` som rå tekst i den indlejrede JS → `ReferenceError` i `load`, ingen punkter; plan-review B3).
  - Med nøgle `'k'`: indeholder `api.protomaps.com/tiles/v4.json?key=k` og glyph-URL'en.
  - `mode='mini'`: indeholder `attributionControl:{compact:true}` (eller tilsvarende serialisering) og ikke `attributionControl: false`.
  - Klyngetallets lag har `text-font` med `eb_garamond_regular`.
  - Punkt med `navn: '</script><script>x'` → HTML indeholder ikke `</script><script>x` (escaping som i dag, nu også for stil-JSON'en).
  - Indeholder `styleimagemissing` og `traer` (mønster-loader med samme vagt som web: `hasImage` + én indlæsning).
- [ ] **Step 2: Kør** — `npm test -w mobile -- geoMapHtml` → FAIL.
- [ ] **Step 3: Implementér** — flyt `buildHtml` til `geoMapHtml.ts`; stil-JSON bages ind med samme escaping som `POINTS`; `style: STYLE`; farver interpoleres med `${…}`; nøgle fra `process.env.EXPO_PUBLIC_PROTOMAPS_KEY` (læses i `GeoMap.tsx`, sendes ind). Ingen pynt på mobil.
- [ ] **Step 4: Kør** — `npm test -w mobile && npm --workspace mobile exec -- tsc --noEmit && npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` → PASS.
- [ ] **Step 5: Commit** — `fix(kort): mobilkortet på DAA-stilen og punkterne tegnes igen`.

### Task 5: Beslutning og dokumentation

**Files:**
- Modify: `docs/decisions.md` (ny dateret post), `docs/changelog.md`, `CLAUDE.md` (robot-afsnittet: én linje om `VITE_PROTOMAPS_KEY` og hostet tjeneste indtil lancering)

- [ ] **Step 1: `docs/decisions.md`** — post »Kortets grundkort: Protomaps hostet API i POC'en« (2026-12-02): vilkår (gratis kun ikke-kommercielt), selvhost (PMTiles/R2) før lancering = #397 C12, nøglen er offentlig og beskyttes af domænelisten (projektspecifikke preview-domæner, **ikke** `*.vercel.app`, som ville lade enhver Vercel-side bruge kvoten), ingen ny anon-grant, kildeangivelse OSM, glyph-versionering (`glyphs-vN`).
- [ ] **Step 2: `docs/changelog.md`** — dateret linje (inkl. mobil-punktfejlen).
- [ ] **Step 3: Commit** — `docs(kort): beslutning om hostet Protomaps + changelog`.

**Efter SDD (projektejerens trin, ikke agentens):** oprette Protomaps-nøgle med tilladte origins (prod, projektets preview-domæner, `localhost`); `VITE_PROTOMAPS_KEY` i Vercel (Production + Preview); `EXPO_PUBLIC_PROTOMAPS_KEY` i `mobile/.env`; preview-prøve med konsollen åben (»Slægtens kort«, personside, godsside: ingen CSP-fejl, fliser 200, glyphs 200 fra `/kortfiler/glyphs-v1/…`, EB Garamond, skov ved zoom ≥ 7, kildeangivelse synlig på minikortet); mobil på simulator/telefon (kort + punkter). Resultat i PR'en.

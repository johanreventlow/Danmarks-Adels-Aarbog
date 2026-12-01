# Kortvisning spor 1: grundkort og delt DAA-stil — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Kortene i web og mobil skifter fra `demotiles.maplibre.org` til Protomaps' hostede vektorfliser i DAA's kobberstiksstil (»fuldt 1700-tal«), bygget af én delt stilpakke.

**Architecture:** Ny DOM/RN-fri workspace-pakke `@daa/map-style` bygger en MapLibre-stil fra `@protomaps/basemaps` + DAA-farver + efterbehandling (fjern moderne lag, vandlinjer, kyst, skovmønster, byflade, skrifter). Web (`GeoMap.tsx`) og mobil (WebView-HTML) bruger samme stil. Kortskrift (EB Garamond, glyph-PBF) ligger statisk på web-domænet under `/kortfiler/`. Uden nøgle får kortet en papirflade uden eksterne kald (dev, e2e, tests).

**Tech Stack:** TypeScript, MapLibre GL JS 5.24, `@protomaps/basemaps` 5.x, `@maplibre/maplibre-gl-style-spec` (kun typer), vitest, React (web), Expo/react-native-webview (mobil), Vercel.

**Spec:** `docs/superpowers/specs/2026-12-02-kortvisning-design.md` (spor 1). **Facit for farver og lag:** `docs/superpowers/plans/2026-12-02-kortvisning-prototype.mjs` (runde 6-prototypen PE godkendte; funktionen `byg()` og objektet i `byg({...})`-kaldet).

## Global Constraints

- Stilen er »B · kobberstik, fuldt 1700-tal« som i prototypen; afvigelser kun dem, planen nævner.
- Flisekilde: `https://api.protomaps.com/tiles/v4.json?key=<nøgle>`; nøgle fra `VITE_PROTOMAPS_KEY` (web) / `EXPO_PUBLIC_PROTOMAPS_KEY` (mobil). Ingen nøgle i git.
- Kildeangivelse »© OpenStreetMap · Protomaps« synlig på **alle** kort, også minikortet (OSM-licens).
- Ingen ny ekstern kilde ud over `https://api.protomaps.com` (CSP `connect-src`). Skrift serveres fra eget domæne.
- Kartouche, kompasrose og målestok kun på store kort (explorer); minikort uden pynt.
- `@daa/map-style` må ikke importere DOM, React, React Native eller `maplibre-gl` (runtime); kun typer fra `@maplibre/maplibre-gl-style-spec`.
- `maplibre-gl` og stilpakken forbliver bag lazy-grænsen i `web/src/components/lazyMaps.tsx`.
- Kirketegn, lagvælger, periodevælger og nye punkttegn er IKKE en del af spor 1 (spor 4). Punkterne tegnes som i dag.
- Commits: Conventional Commits, dansk beskrivelse, ingen Claude-attribution. Én commit pr. task.
- PR (draft) skal have »mobil:«-linje: »følger med her (stil + skrift); lagvælger/periode følger i spor 4-issue«.

## Review Focus

1. **Manglende nøgle** (lokal dev, e2e, preview uden env): kortet viser papirflade og punkter, laver ingen kald til `api.protomaps.com` og kaster ikke. → test i Task 1 (`kilde=null`) og Task 3 (`kortValg` uden nøgle).
2. **Glyph-stier omskrives til `index.html`** af Vercel-rewriten, så alle bynavne forsvinder lydløst i prod. → test i Task 2 (rewrite-mønstret udelukker `kortfiler/`).
3. **Fontnavn i stilen findes ikke som glyph-mappe** → ingen tekst. → test i Task 1 (alle `text-font` ∈ `KORT_SKRIFTER`) og Task 2 (hver mappe har `0-255.pbf` og `8192-8447.pbf` for †).
4. **Skovmønstret mangler** (`styleimagemissing`) → skov forsvinder, konsol fyldes. → test i Task 1 (eneste `fill-pattern` er `TRAE_MOENSTER.navn`) og Task 3 (GeoMap registrerer billedet).
5. **Minikort uden kildeangivelse** (i dag `attributionControl: false`). → test i Task 3 (`kortValg('mini', …)`) og Task 4 (mobil-HTML).

---

### Task 1: Pakken `@daa/map-style`

**Files:**
- Create: `packages/map-style/package.json`, `tsconfig.json`, `vitest.config.ts` (kopiér mønstret fra `packages/theme`)
- Create: `packages/map-style/src/index.ts`, `src/stil.ts`, `src/farver.ts`, `src/kilde.ts`, `src/moenster.ts`
- Test: `packages/map-style/src/__tests__/stil.test.ts`, `src/__tests__/kilde.test.ts`
- Modify: `.github/workflows/ci.yml` (node-jobbet: `map-style · vitest` + `map-style · typecheck` efter theme-trinene), `package-lock.json` (via `npm install`)

**Interfaces:**
- Produces:
  - `protomapsKilde(noegle: string | undefined | null): VectorSourceSpecification | null` — `null` ved tom/manglende nøgle; ellers `{ type: 'vector', url: 'https://api.protomaps.com/tiles/v4.json?key=' + encodeURIComponent(noegle), attribution: '<a href="https://protomaps.com">Protomaps</a> © <a href="https://openstreetmap.org/copyright">OpenStreetMap</a>' }`.
  - `daaKortStil(valg: { kilde: VectorSourceSpecification | null; glyphs: string }): StyleSpecification` — kilde-id `'protomaps'`; med `kilde=null`: kun ét `background`-lag i jordfarven og ingen `sources`-poster.
  - `KORT_SKRIFTER: { normal: ['EB Garamond Regular']; kursiv: ['EB Garamond Italic']; halvfed: ['EB Garamond SemiBold'] }`
  - `TRAE_MOENSTER: { navn: 'traer'; svg: string; bredde: 16; hoejde: 16; pixelRatio: 2 }` — SVG af prototypens træmønster (to træer pr. 16 px-felt, se `tegn('traer')`).
  - `KORT_FARVER` (flavor-overrides) — eksporteret til test og mobil.
- Consumes: `@daa/theme`'s `color` til de farver, der findes som tokens (blæk `ink`, `bordeaux`, `gold`); resten som konstanter fra prototypen.

- [ ] **Step 1: Opret pakkeskelettet og installér afhængigheder**
  `@protomaps/basemaps` (^5.7) som dependency; `@maplibre/maplibre-gl-style-spec` (samme major som maplibre-gl 5.24 trækker), `vitest`, `typescript` som devDependencies. Kør `npm install` fra roden.

- [ ] **Step 2: Skriv de fejlende tests** (`stil.test.ts`, `kilde.test.ts`)

```ts
const stil = daaKortStil({ kilde: protomapsKilde('k'), glyphs: 'https://x/kortfiler/glyphs/{fontstack}/{range}.pbf' });
const ids = stil.layers.map((l) => l.id);

it('fjerner moderne støj', () => {
  for (const id of ['pois', 'buildings', 'roads_shields', 'address_label', 'roads_oneway', 'boundaries', 'places_subplace'])
    expect(ids).not.toContain(id);
  expect(ids.some((i) => i.startsWith('roads_tunnels_'))).toBe(false);
});
it('administrative zoner tegnes ikke', () => {
  const park = stil.layers.find((l) => l.id === 'landuse_park')!;
  expect(JSON.stringify(park.filter)).not.toMatch(/military|nature_reserve|national_park|protected_area/);
});
it('havet er baggrund; vandlinjer ligger under landfladen', () => {
  const water = stil.layers.find((l) => l.id === 'water')!;
  expect(JSON.stringify(water.filter)).toContain('ocean');
  const earth = ids.indexOf('earth');
  const vl = ids.filter((i) => i.startsWith('vandlinje_'));
  expect(vl).toHaveLength(6);
  vl.forEach((i) => expect(ids.indexOf(i)).toBeLessThan(earth));
});
it('søomrids kun om søer', () => {
  const soe = stil.layers.find((l) => l.id === 'kyst_soe')!;
  expect(JSON.stringify(soe.filter)).toMatch(/lake.*reservoir.*pond/);
});
it('skov som mønster fra zoom 7; byflade fra zoom 10', () => {
  const skov = stil.layers.find((l) => l.id === 'skov_traer')!;
  expect(skov.minzoom).toBe(7);
  expect((skov as FillLayerSpecification).paint?.['fill-pattern']).toBe(TRAE_MOENSTER.navn);
  expect(stil.layers.find((l) => l.id === 'byflade')!.minzoom).toBe(10);
});
it('eneste fill-pattern er træmønstret', () => {
  const p = stil.layers.flatMap((l) => ('paint' in l && l.paint && 'fill-pattern' in l.paint ? [l.paint['fill-pattern']] : []));
  expect(new Set(p)).toEqual(new Set([TRAE_MOENSTER.navn]));
});
it('al tekst bruger DAA-skrifterne', () => {
  const tilladte = new Set(Object.values(KORT_SKRIFTER).map((f) => f[0]));
  for (const l of stil.layers) if (l.type === 'symbol') expect(tilladte.has((l.layout!['text-font'] as string[])[0])).toBe(true);
});
it('ingen ikoner fra Protomaps-sprites', () => {
  expect(stil.sprite).toBeUndefined();
  for (const l of stil.layers) if (l.type === 'symbol') expect(l.layout?.['icon-image']).toBeUndefined();
});
it('færgeruter vises ikke', () => { /* intet lag tegner roads med kind 'ferry' — se Step 3 */ });
it('glyphs-URL sendes uændret igennem', () => expect(stil.glyphs).toBe('https://x/kortfiler/glyphs/{fontstack}/{range}.pbf'));
it('uden kilde: kun papirflade, ingen sources', () => {
  const tom = daaKortStil({ kilde: null, glyphs: 'g' });
  expect(Object.keys(tom.sources)).toEqual([]);
  expect(tom.layers.map((l) => l.type)).toEqual(['background']);
});
```
  `kilde.test.ts`: `protomapsKilde(undefined)`, `''`, `'  '` → `null`; `protomapsKilde('a b')` → url slutter på `key=a%20b`; attribution indeholder `OpenStreetMap` og `Protomaps`.

- [ ] **Step 3: Kør og se dem fejle** — `npm run test -w @daa/map-style` → FAIL (moduler mangler).

- [ ] **Step 4: Implementér** ved at porte prototypens `byg()` og farveobjektet (filen nævnt øverst) til `stil.ts`/`farver.ts`. Afvigelser fra prototypen:
  - Skrifter: `SERIF` → `KORT_SKRIFTER.normal`, `SERIF_I` → `.kursiv`; prototypens »fed« bruges ikke (bynavne er kursiv i »fuldt 1700-tal«), men `halvfed` eksporteres til spor 4.
  - Kilde: `sources.protomaps = kilde` i stedet for `tiles: ['__TILES__']`, `maxzoom 14`.
  - Færger: filtrér rute-lag, så `roads`-features med `kind === 'ferry'` ikke tegnes (tilføj `['!=', ['get','kind'], 'ferry']` til de vej-lag, der ellers ville tegne dem; find dem ved at undersøge `layers()`-output).
  - `lang: 'da'`.
  - Test-stubben »færgeruter« udfyldes med den konkrete assertion, når lagene er fundet.

- [ ] **Step 5: Kør testene** — `npm run test -w @daa/map-style && npm run typecheck -w @daa/map-style` → PASS.

- [ ] **Step 6: Tilføj CI-trinene** i node-jobbet (`map-style · vitest`, `map-style · typecheck`, samme form som theme).

- [ ] **Step 7: Commit** — `feat(kort): delt DAA-kortstil i @daa/map-style` (pakke, lockfile, ci.yml).

### Task 2: Kortskrift (glyphs) og Vercel-ruterne

**Files:**
- Create: `web/public/kortfiler/glyphs/EB Garamond Regular/*.pbf`, `…/EB Garamond Italic/*.pbf`, `…/EB Garamond SemiBold/*.pbf`
- Create: `tools/kort/byg-glyphs.md` (præcis kommando, kilde-TTF'er med version/URL, licens OFL)
- Modify: `web/vercel.json` (rewrite-mønstret udelukker `kortfiler/`; ny header-blok for `/kortfiler/(.*)`: `Access-Control-Allow-Origin: *` og `Cache-Control: public, max-age=31536000, immutable`)
- Test: `web/src/__tests__/vercelHeaders.test.ts`, ny `web/src/__tests__/kortGlyphs.test.ts`

**Interfaces:**
- Consumes: `KORT_SKRIFTER` (Task 1) — mappenavnene skal være præcis de tre fontstack-navne.
- Produces: URL-skabelonen `/kortfiler/glyphs/{fontstack}/{range}.pbf` (relativ til web-origin).

- [ ] **Step 1: Fejlende tests**
  - `kortGlyphs.test.ts`: for hvert navn i `KORT_SKRIFTER` findes `web/public/kortfiler/glyphs/<navn>/0-255.pbf` og `8192-8447.pbf` (†, tankestreg) og er > 0 bytes.
  - `vercelHeaders.test.ts`: rewrite-reglens `source` matcher ikke `/kortfiler/glyphs/EB Garamond Regular/0-255.pbf` (test med `new RegExp('^' + source + '$')` på stien) men matcher stadig `/person/42`; header-blokken for `/kortfiler/(.*)` har `Access-Control-Allow-Origin: *`.
- [ ] **Step 2: Kør** — `npm run test -w web -- vercelHeaders kortGlyphs` → FAIL.
- [ ] **Step 3: Byg glyphs** af EB Garamond (Google Fonts, OFL) Regular/Italic/SemiBold med `build_pbf_glyphs` (`cargo install build_pbf_glyphs`) eller `maplibre/font-maker`; behold kun ikke-tomme range-filer. Notér kommando og kilde i `tools/kort/byg-glyphs.md`.
- [ ] **Step 4: Ret `web/vercel.json`** (rewrite + header-blok).
- [ ] **Step 5: Kør** — samme kommando → PASS.
- [ ] **Step 6: Commit** — `feat(kort): EB Garamond som kortskrift under /kortfiler`.

### Task 3: Web — GeoMap på DAA-stilen, pynt og CSP

**Files:**
- Modify: `web/src/components/GeoMap.tsx`, `web/src/components/OverviewMapView.tsx`, `web/src/vite-env.d.ts`, `web/.env.local.example`, `web/vercel.json` (CSP), `web/package.json` (dependency `@daa/map-style`)
- Create: `web/src/components/KortPynt.tsx` (kartouche + kompasrose, ren præsentation, `pointer-events: none`)
- Create: `web/src/components/kortValg.ts`
- Test: `web/src/components/__tests__/kortValg.test.ts`, `__tests__/KortPynt.test.tsx`, `web/src/__tests__/vercelHeaders.test.ts`

**Interfaces:**
- Consumes: `daaKortStil`, `protomapsKilde`, `TRAE_MOENSTER` (Task 1); glyph-skabelonen (Task 2).
- Produces:
  - `kortValg(mode: 'mini' | 'explorer', noegle: string | undefined, origin: string): { style: StyleSpecification; interactive: boolean; attributionControl: { compact: true } }` — glyphs = `origin + '/kortfiler/glyphs/{fontstack}/{range}.pbf'`.
  - `GeoMap`-prop `kartouche?: string` (titel; vises kun i explorer). Explorer får altid kompasrose + `ScaleControl`.
  - `KortPynt({ kartouche }: { kartouche?: string })`.

- [ ] **Step 1: Fejlende tests**
  - `kortValg('mini', undefined, 'https://a')` → `interactive: false`, `attributionControl: { compact: true }`, `Object.keys(style.sources)` er `[]`.
  - `kortValg('explorer', 'k', 'https://a')` → `style.sources.protomaps.url` indeholder `api.protomaps.com`; `style.glyphs === 'https://a/kortfiler/glyphs/{fontstack}/{range}.pbf'`.
  - `KortPynt` med `kartouche="Slægtens Kort"` viser teksterne »Danmarks Adels Aarbog«, »Slægtens Kort«, »over Steder og Herregaarde«; uden prop: ingen kartouche, men kompasrosen (`data-testid="kompasrose"`).
  - `vercelHeaders.test.ts`: `connect-src` indeholder `https://api.protomaps.com`; hverken `img-src` eller `connect-src` indeholder `demotiles.maplibre.org`.
- [ ] **Step 2: Kør** — `npm run test -w web -- kortValg KortPynt vercelHeaders` → FAIL.
- [ ] **Step 3: Implementér**
  - `GeoMap.tsx`: `DEMO_STYLE` væk; `new maplibregl.Map({ container, ...kortValg(mode, import.meta.env.VITE_PROTOMAPS_KEY, location.origin), center, zoom })`. Registrér `TRAE_MOENSTER` via `map.on('styleimagemissing', …)` (SVG → `Image` → `map.addImage(navn, img, { pixelRatio })`). Explorer: `ScaleControl` (`bottom-right`) og `<KortPynt kartouche={kartouche} />` som søskende til kort-containeren i en `position: relative`-wrapper. Punkterne uændrede.
  - `OverviewMapView.tsx`: `kartouche="Slægtens Kort"`.
  - Stil for kartouche/kompas/målestok som prototypens CSS (`.kartouche`, `.k-indre`, `.k-titel`, `.k-lille`, `.kompas`, `.maplibregl-ctrl-scale`; kompassets SVG = prototypens `KOMPAS`), farver fra `T`.
  - `vite-env.d.ts`: `readonly VITE_PROTOMAPS_KEY?: string`; `.env.local.example`: `VITE_PROTOMAPS_KEY=` med kommentar.
  - `vercel.json` CSP: tilføj `https://api.protomaps.com` til `connect-src`; fjern `https://demotiles.maplibre.org` fra `img-src` og `connect-src`.
- [ ] **Step 4: Kør hele web-suiten** — `npm run test -w web && npm run build -w web && npm run lint -w web -- --max-warnings 10 && npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` → PASS. Tjek at `maplibre-gl`/`@protomaps` kun ligger i lazy-chunken (`dist/assets`: initial-chunken nævner dem ikke).
- [ ] **Step 5: Kør e2e lokalt** (uden nøgle) — `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` (fra `web/`) → samme resultat som på main (memory: `feed.spec` kan fejle på main).
- [ ] **Step 6: Commit** — `feat(kort): web-kortene på DAA-stilen med Protomaps`.

### Task 4: Mobil — samme stil i WebView'et

**Files:**
- Modify: `mobile/src/components/GeoMap.tsx`, `mobile/package.json` (dependency `@daa/map-style`), `mobile/jest.config.js` (`@protomaps/.*` i `transformIgnorePatterns`-undtagelsen), `mobile/.env.example`
- Test: `mobile/src/components/__tests__/GeoMap.html.test.ts`

**Interfaces:**
- Consumes: `daaKortStil`, `protomapsKilde`, `TRAE_MOENSTER` (Task 1).
- Produces: eksporteret `buildHtml(points: GeoPoint[], mode: 'mini' | 'explorer', noegle?: string): string` (i dag intern — eksportér til test). Glyphs = `'https://danmarks-adels-aarbog.vercel.app/kortfiler/glyphs/{fontstack}/{range}.pbf'` (konstant i filen).

- [ ] **Step 1: Fejlende tests**
  - HTML indeholder ikke `demotiles.maplibre.org`.
  - Med nøgle `'k'`: indeholder `api.protomaps.com/tiles/v4.json?key=k` og glyph-URL'en ovenfor.
  - `mode='mini'`: `attributionControl` er `{compact:true}` (ikke `false`).
  - Punkt med `navn: '</script><script>x'` → HTML indeholder ikke `</script><script>x` (escaping som i dag, nu også for stil-JSON'en).
  - Indeholder registreringen af `traer` (`styleimagemissing` + navnet).
- [ ] **Step 2: Kør** — `npm test -w mobile -- GeoMap.html` → FAIL.
- [ ] **Step 3: Implementér** — stil-JSON bages ind med samme escaping som `POINTS`; `style: STYLE` i stedet for URL; mønster-loader i den indlejrede JS; nøgle fra `process.env.EXPO_PUBLIC_PROTOMAPS_KEY`. Pynt ikke på mobil (spec: mobil får stilen i spor 1).
- [ ] **Step 4: Kør** — `npm test -w mobile && npm --workspace mobile exec -- tsc --noEmit && npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` → PASS.
- [ ] **Step 5: Commit** — `feat(kort): mobilkortet på DAA-stilen`.

### Task 5: Beslutning, dokumentation og preview-prøve

**Files:**
- Modify: `docs/decisions.md` (ny dateret post), `docs/changelog.md`, `CLAUDE.md` (Faldgruber/robot-afsnittet: én linje om `VITE_PROTOMAPS_KEY` og hostet tjeneste indtil lancering)

- [ ] **Step 1: `docs/decisions.md`** — post »Kortets grundkort: Protomaps hostet API i POC'en« med: vilkår (gratis kun ikke-kommercielt), selvhost (PMTiles/R2) før lancering = #397 C12, nøglen er offentlig og beskyttes af domænelisten, ingen ny anon-grant, kildeangivelse OSM.
- [ ] **Step 2: `docs/changelog.md`** — dateret linje.
- [ ] **Step 3: Projektejerens trin (kan ikke udføres af agenten):** oprette Protomaps-nøgle; tilladte origins: prod + preview-mønster (afprøv om `*.vercel.app` accepteres) + `localhost`; sætte `VITE_PROTOMAPS_KEY` i Vercel (Production + Preview) og `EXPO_PUBLIC_PROTOMAPS_KEY` i `mobile/.env`.
- [ ] **Step 4: Preview-prøve** (efter push af grenen) — åbn »Slægtens kort«, en personside og en godsside med konsollen åben: ingen CSP-overtrædelser, fliser fra `api.protomaps.com` svarer 200, glyphs fra `/kortfiler/…` svarer 200 (ikke `index.html`), stednavne i EB Garamond, skov som træer ved zoom ≥ 7, kildeangivelse synlig på minikortet. Notér resultatet i PR'en.
- [ ] **Step 5: Commit** — `docs(kort): beslutning om hostet Protomaps + changelog`.

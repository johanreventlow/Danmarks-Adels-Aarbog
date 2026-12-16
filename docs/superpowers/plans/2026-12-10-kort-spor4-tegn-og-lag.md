# Kort spor 4, del 1: tegn og lag — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Slægtens kort på web viser segl-tegn pr. begivenhedsslags, ét tegn pr. sted med antal personer + godser, en lagvælger med begivenhedstal og en boks ved klik — og tæller ikke samme begivenhed to gange.

**Architecture:** Al tælle- og samlelogik ligger som rene funktioner i `@daa/core` (`kortSteder.ts`), så web og senere mobil tæller ens. Seglene er SVG-billeder fra en ny, basemaps-fri indgang `@daa/map-style/tegn`, registreret i MapLibre med `addImage` og tegnet med symbollag. `GeoMap` samler selv punkterne via kernen; `OverviewMapView` kalder samme funktion for chipsenes tal.

**Tech Stack:** TypeScript, React 19, MapLibre GL JS, Vitest (+ jsdom, maplibre mocket globalt i `web/src/test/setup.ts`), npm workspaces.

**Spec:** `docs/superpowers/specs/2026-12-10-kort-spor4-tegn-og-lag-design.md` (læs den først; planen henviser til dens mål 1-6).

## Global Constraints

- Ingen DB-ændring, ingen ny RPC, ingen nye anon-grants, ingen nye eksterne kilder (CSP uændret; `img-src data: blob:` er allerede tilladt).
- Invariant 8: synlighedsporten er `buildGeo` alene — kernefunktionerne må kun tælle id'er, der står på de `GeoPoint`s, `buildGeo` har dannet.
- Invariant 7: usikkerhed vises — et sted er kun fyldt, når *alle* dets viste punkter er sikre (`omtrentlig === false`).
- Filtre er komponenttilstand, aldrig i URL'en.
- Navne fra databasen gengives som React-tekst eller `setText`, aldrig som HTML.
- `@daa/map-style/tegn` må ikke importere `@protomaps/basemaps` (direkte eller indirekte): chipsene ligger i startbundtet.
- Opdigtede navne, steder og år i alle tests (repoet er offentligt).
- Commits: Conventional Commits med dansk beskrivelse, ét commit pr. task, `git add <filer>` (aldrig `git add .`), ingen Claude-attribution. Arbejd på grenen `feat/kort-spor4-tegn-lag` (oprettes fra `docs/kort-spor4-tegn-lag`).
- Mobilen ændres ikke i denne plan; `mobil · tsc` og `mobil · jest` skal stadig være grønne (GeoPoint er delt).

## Review Focus

1. Samme person med fødsel *og* dåb på samme sted (to udgaver) → ét punkt, tæller 1 i stedets tal og 1 i »Fødsel«-chippen. (Task 2)
2. Vielse, hvor kun én partner er synlig → stedets tal er 1, ikke 2, og den usynlige partners id findes ingen steder i output. (Task 1 + Task 2)
3. Gråt sted, hvor et punkt er omtrentligt → varianten `graa-hul`, ikke `graa`. (Task 2 + Task 4)
4. Alle lag slået fra → kortet viser beskeden om ingen steder, ikke et tomt kort uden forklaring; overskriften siger »0 steder«. (Task 6)
5. Stednavn eller personnavn med `<b>` → vises som bogstaveligt tekst i boks og hover. (Task 5)

---

### Task 1: Vielsens partnere på kortpunktet + linjefilter for vielser

**Files:**
- Modify: `packages/core/src/types.ts:285-303` (GeoPoint)
- Modify: `packages/core/src/buildGeo.ts:150-170` (vielse-grenen)
- Modify: `packages/core/src/geoSelectors.ts:59-70` (`filterByLineage`)
- Test: `packages/core/src/__tests__/buildGeo.test.ts`, `packages/core/src/__tests__/geoSelectors.test.ts`

**Interfaces:**
- Produces: `GeoPoint.partnere?: string[]` — kun på `kind === 'vielse'`: de synlige, kanoniske partner-id'er (sorteret). Valgfrit felt, så eksisterende GeoPoint-literaler i web/mobil-tests ikke skal ændres.
- Produces: `filterByLineage` beholder en vielse, når `partnere` findes og mindst én partner har linjen; uden `partnere` gælder `includeNonPerson` som i dag. Godser uændret.

- [ ] **Step 1: Skriv fejlende tests**
  - `buildGeo.test.ts`: `it('vielsespunktet bærer de synlige partnere, sorteret')` — union med p1 `'p2'`, p2 `'p1'` begge synlige → `partnere` `['p1','p2']`; `it('en usynlig partner står ikke på vielsespunktet')` — kun p1 synlig → `partnere` `['p1']`; fødselspunkt har `partnere` `undefined`.
  - `geoSelectors.test.ts`: `it('linjefiltret beholder en vielse, når én partner har linjen')` (partnere `['a','b']`, linjeByPerson `{ a: ['II'] }`, code `'II'` → beholdt); `it('linjefiltret dropper en vielse uden partnere i linjen')` (linjeByPerson `{ a: ['I'] }`, code `'II'`, `includeNonPerson: true` → droppet); godspunkt med `includeNonPerson: true` beholdes stadig.
- [ ] **Step 2:** `npm run test -w @daa/core` → de nye tests FEJLER.
- [ ] **Step 3: Implementér** — tilføj feltet i `types.ts` med kommentar; sæt `partnere: [...visible].sort()` i vielse-grenens `mkPoint`-kald; ret `filterByLineage` (vielse med `partnere`: `partnere.some(id => linjeByPerson[id]?.includes(code))`).
- [ ] **Step 4:** `npm run test -w @daa/core && npm run typecheck -w @daa/core` → PASS.
- [ ] **Step 5: Commit** — `feat(core): vielsens synlige partnere på kortpunktet og i linjefiltret (#652)`

### Task 2: Samling pr. sted i kernen

**Files:**
- Create: `packages/core/src/kortSteder.ts`
- Modify: `packages/core/src/index.ts` (eksportér modulet)
- Test: `packages/core/src/__tests__/kortSteder.test.ts`

**Interfaces:**
- Consumes: `GeoPoint.partnere` (Task 1), `periodeStatus` (`geoSelectors.ts`).
- Produces (alle eksporteret fra `@daa/core`):

```ts
export type KortLag = 'foedsel' | 'vielse' | 'doed' | 'begravelse' | 'gods';
export const KORT_LAG: readonly KortLag[]; // ['foedsel','vielse','doed','begravelse','gods']
export function lagFor(kind: GeoKind): KortLag; // fødsel,dåb→foedsel; død→doed; begravelse,bisættelse→begravelse; estate→gods
export function stedsnoegle(p: { lat: number; lon: number }): string; // som mobile/src/data/kort.ts:21-24
export type KortStedSamlet = {
  noegle: string; lat: number; lon: number;
  navn: string; ogsaa: string[];          // mål 3 »Navn«
  lag: KortLag[];                          // lag med mindst ét vist punkt, i KORT_LAG-orden
  antal: number;                           // distinkte personId ∪ partnere + distinkte estateId
  omtrentlig: 'alle' | 'nogle' | 'ingen';  // over de viste punkter
  punkter: GeoPoint[];                     // viste, flettede punkter (til boks og hover)
};
export type KortSamling = { steder: KortStedSamlet[]; graa: KortStedSamlet[]; lagtal: Record<KortLag, number> };
export function fletDubletter(points: GeoPoint[]): GeoPoint[];
export function samlKortSteder(
  points: GeoPoint[],
  opts?: { lag?: readonly KortLag[]; periode?: Periode | null; visUdenAar?: boolean },
): KortSamling; // lag default KORT_LAG, periode default null, visUdenAar default true
```

Regler (spec mål 2-4):
- Rækkefølge: filtrér på `lag` → `fletDubletter` → del efter periode → gruppér pr. `stedsnoegle`.
- Dubletnøgle: `lagFor(kind)` + deltager + `stedsnoegle`. Deltager: `'g:'+estateId` | `'p:'+personId` | vielse `'u:'+partnere.join(',')` (tom/manglende `partnere` → `'u:'+unionId`). Fletning: første punkt beholdes, `aar` = begges spænd (concat), `aarUfuldstaendig` og `omtrentlig` = OR, `year` = første ikke-null.
- Uden periode: alle punkter er viste; `graa` er tom.
- Med periode: `periodeStatus === 'inde'` → vist; `'uden-aar'` → grå-kandidat (kun når `visUdenAar`); `'ude'` → væk. Et sted med ≥1 vist punkt havner i `steder` med kun de viste punkter; et sted uden viste punkter, men med grå-kandidater, havner i `graa` med dem.
- `lagtal`: antal flettede punkter pr. lag blandt de viste (uden periode: alle; med periode: kun `'inde'`). Lag uden for `opts.lag` har 0.
- `navn`/`ogsaa`: præcis ét distinkt `estateId` blandt stedets punkter → dets `navn`; ellers det hyppigste `navn` blandt ikke-gods-punkter (lige: først set); `ogsaa` = øvrige distinkte navne (gods- og stednavne), beregnet over punkterne *før* fletning, så navnene fra en droppet dublet bevares.
- Sortering af `steder`/`graa`: efter `noegle` (stabilt output til tests).

- [ ] **Step 1: Skriv fejlende tests** i `kortSteder.test.ts` (fabrik `punkt(over: Partial<GeoPoint>)` med opdigtede værdier):
  - `lagFor`: alle 7 `GeoKind` → forventet lag.
  - `'fødsel og dåb for samme person på samme sted er ét punkt'` → `samlKortSteder([fødsel p1, dåb p1 samme koordinat]).lagtal.foedsel === 1`, `steder[0].antal === 1`, `steder[0].punkter.length === 1`.
  - `'samme person og lag på to koordinater bevares'` → 2 steder.
  - `'vielse fra to familierækker med samme par er én'` (unionId `f1`/`f2`, partnere `['a','b']` begge) → `lagtal.vielse === 1`, `antal === 2`.
  - `'vielse med én synlig partner tæller 1'` (partnere `['a']`) → `antal === 1`.
  - `'fletning: aar forenes, omtrentlig og aarUfuldstaendig OR, year første ikke-null'`.
  - `'tal = personer + godser, ikke begivenheder'`: p1 fødsel+død+begravelse samme sted + gods g1 samme sted → `antal === 2`, `lag` = `['foedsel','doed','begravelse','gods']`.
  - `'slået-fra lag tæller ikke, og en person tæller kun via synlige lag'`: p1 død, p2 fødsel samme sted, `lag: ['foedsel']` → `antal === 1`, `lagtal.doed === 0`.
  - `'periode: blandet sted viser kun punkter i vinduet'`: p1 fødsel aar 1720, p2 død uden aar, periode 1700-1750 → `steder[0].punkter` kun p1, `antal 1`, `graa` tom.
  - `'periode: sted uden punkter i vinduet er gråt'`: kun uden-aar-punkt → `graa.length 1`, `steder` tom; med `visUdenAar: false` → begge tomme.
  - `'periode: punkt uden for vinduet forsvinder helt'` (aar 1800, periode 1700-1750) → `steder` og `graa` tomme, `lagtal.foedsel 0`.
  - `'lagtal uden vindue tæller også punkter uden år'`.
  - `'omtrentlig: én usikker gør stedet nogle; alle usikre giver alle'`.
  - `'gråt sted med et usikkert punkt har omtrentlig ≠ ingen'` (Review Focus 3).
  - `'navn: ét gods giver godsets navn, ellers hyppigste stednavn, resten i ogsaa'`; navne fra en droppet dublet står i `ogsaa`.
  - `stedsnoegle({lat: -0.000001, lon: 10})` → `'0.00000,10.00000'`.
- [ ] **Step 2:** `npm run test -w @daa/core` → FEJLER (modul findes ikke).
- [ ] **Step 3: Implementér** `kortSteder.ts` efter reglerne ovenfor; eksportér fra `index.ts`.
- [ ] **Step 4:** `npm run test -w @daa/core && npm run typecheck -w @daa/core` → PASS.
- [ ] **Step 5: Commit** — `feat(core): saml kortpunkter pr. sted med personer, lag og dubletfletning (#652)`

### Task 3: Seglene i kortpakken (egen indgang)

**Files:**
- Create: `packages/map-style/src/tegn.ts`
- Modify: `packages/map-style/package.json` (`"exports": { ".": "./src/index.ts", "./tegn": "./src/tegn.ts" }`, `"sideEffects": false`)
- Test: `packages/map-style/src/__tests__/tegn.test.ts`

**Interfaces:**
- Produces (fra `@daa/map-style/tegn`; ingen import af `@daa/core`):

```ts
export type SeglLag = 'foedsel' | 'vielse' | 'doed' | 'begravelse' | 'gods'; // samme strenge som core's KortLag
export type SeglArt = SeglLag | 'samlet';
export type SeglVariant = 'fuld' | 'hul' | 'graa' | 'graa-hul';
export const SEGL_ARTER: readonly SeglArt[];
export const SEGL_VARIANTER: readonly SeglVariant[];
export const SEGL_PX: number;        // seglets side i CSS-px (fx 26); samlet = SEGL_PX * 1.25
export const MINITEGN_PX: number;    // små tegn over det samlede segl (fx 12)
export function seglId(art: SeglArt, variant: SeglVariant): string;  // `segl-${art}-${variant}`
export function minitegnId(lag: SeglLag): string;                    // `minitegn-${lag}`
export function seglSvg(art: SeglArt, variant: SeglVariant): string; // komplet <svg …> med width/height
export function minitegnSvg(lag: SeglLag): string;
export function svgDataUrl(svg: string): string;                     // 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent
```

Udseende (spec mål 1, valg »B · Segl«): `fuld` = bordeaux fyld (`color.bordeaux` fra `@daa/theme`), hvidt tegn, papirkant; `hul` = papirfyld (`PAPIR`), bordeaux kant og bordeaux tegn; `graa` = `color.inkMuted`-fyld, opacity 0.6; `graa-hul` = papirfyld, `inkMuted`-kant og -tegn, opacity 0.6. Tegn: ✱ foedsel, ⚭ vielse, † doed, † over en lav gravhøj (bue) for begravelse; gods = prik med guldvimpel (`color.gold`/`color.goldInk`). `samlet` = større segl med guldkant (`color.gold`) og intet tegn (tallet lægges på som tekstlag). Tegnene tegnes som SVG-stier/`<text>` med en generisk serif-fallback — kortets glyphs bruges ikke.

- [ ] **Step 1: Skriv fejlende tests:** `seglId('doed','hul') === 'segl-doed-hul'`; for alle `SEGL_ARTER` × `SEGL_VARIANTER`: `seglSvg` starter med `<svg`, indeholder `width=` og `height=`, og `hul`/`graa-hul` indeholder ikke bordeaux som fyldfarve på seglets cirkel; `svgDataUrl` starter med `data:image/svg+xml`; `it('indgangen trækker ikke grundkortbiblioteket med')` — læs `tegn.ts`'s kildetekst (fs) og afvis enhver import ud over `@daa/theme` og `./farver`; og læs `farver.ts`'s importer (kun `@daa/theme`).
- [ ] **Step 2:** `npm run test -w @daa/map-style` → FEJLER.
- [ ] **Step 3: Implementér** `tegn.ts` + `package.json`-ændringen.
- [ ] **Step 4:** `npm run test -w @daa/map-style && npm run typecheck -w @daa/map-style` → PASS; `npm run build -w web` → stadig grøn (exports-feltet).
- [ ] **Step 5: Commit** — `feat(map-style): segl-tegn som SVG i egen indgang uden grundkortet (#652)`

### Task 4: GeoMap tegner steder med segl, tal og klynger

**Files:**
- Modify: `web/src/components/GeoMap.tsx`
- Create: `web/src/components/kortSeglBilleder.ts` (registrering af billeder)
- Modify: `web/src/components/kortPopupTekst.ts` (+ `kortStedPopupTekst`)
- Modify callers: `web/src/components/OverviewMapView.tsx` (kun props-tilpasning her; lagvælger i Task 6), `web/src/components/EstatesView.tsx:74`, `web/src/components/MapLightbox.tsx:51,70`
- Test: `web/src/components/__tests__/GeoMap.test.tsx`, `web/src/components/__tests__/kortPopupTekst.test.ts`, `web/src/components/__tests__/MapLightbox.test.tsx`

**Interfaces:**
- Consumes: `samlKortSteder`, `KortLag`, `KortStedSamlet`, `stedsnoegle` (Task 2); `seglId`, `minitegnId`, `seglSvg`, `minitegnSvg`, `svgDataUrl`, `SEGL_ARTER`, `SEGL_VARIANTER`, `SEGL_PX` (Task 3).
- Produces: ny `GeoMap`-signatur (`daempede` og `onPointPress` fjernes):

```ts
GeoMap(props: {
  points: GeoPoint[];                 // linjefiltrerede punkter (GeoMap filtrerer lag/periode via samlKortSteder)
  lag?: readonly KortLag[];           // default KORT_LAG
  periode?: Periode | null;
  visUdenAar?: boolean;               // default true
  visTal?: boolean;                   // default true; tvunget false i mode 'mini'
  mode?: 'mini' | 'explorer';
  onStedPress?: (sted: KortStedSamlet) => void;   // Task 5 bruger den til boksen
  height?: number | string;
  pynt?: { kartouche?: string };
})
```
- Produces: `registrerSeglBilleder(map: maplibregl.Map): Promise<void>` i `kortSeglBilleder.ts` — indlæser alle `SEGL_ARTER × SEGL_VARIANTER` + 5 minitegn via `Image` + `svgDataUrl` og kalder `map.addImage(id, img, { pixelRatio: 2 })` (springer over, hvis `map.hasImage(id)`).
- Produces: `kortStedPopupTekst(sted: KortStedSamlet, periode?: Periode | null): string` — ét punkt → `kortPopupTekst(sted.punkter[0], periode)`; ellers `${navn} · ${antal} ${antal === 1 ? 'person/gods' : 'personer/godser'}` + `' · omtrentlig placering'` når `omtrentlig !== 'ingen'`.

Kilder og lag (ids er kontrakten for tests):
- Kilde `kort-steder` (geojson, `cluster: true`, `clusterRadius: 50`, `clusterMaxZoom: 14`, `clusterProperties: { sum: ['+', ['get', 'antal']] }`); feature-egenskaber pr. sted: `noegle`, `antal`, `art` (`'samlet'` når `lag.length > 1`, ellers `lag[0]`), `variant` (`'hul'` når `omtrentlig !== 'ingen'`, ellers `'fuld'`), `visTal` (bool), og `l_foedsel … l_gods` (bool). Kun `noegle` identificerer stedet — `GeoMap` slår punkterne op i et `Map<noegle, KortStedSamlet>` (ingen JSON i features).
- Kilde `kort-graa` (geojson, `cluster: false`), variant `'graa'`/`'graa-hul'`.
- Lag: `kort-klynger` (symbol, `icon-image: seglId('samlet','fuld')`, `text-field: ['get','sum']`), `kort-steder` (symbol, `icon-image: ['concat','segl-',['get','art'],'-',['get','variant']]`, tal når `visTal && (art==='samlet' || antal>1)`), `kort-minitegn-<lag>` × 5 (filter `['all',['==',['get','art'],'samlet'],['get','l_<lag>']]`, fast `icon-offset` pr. lag over seglet), `kort-graa` (symbol). Alle symbollag: `icon-allow-overlap`, `text-allow-overlap`, `icon-ignore-placement: true`. Klyngelag kun i `explorer`.
- Kliklag: `['kort-klynger','kort-steder','kort-graa']`; klynge → zoom (som i dag); sted → `onStedPress(stedMap.get(noegle))`. Hover bruger `kortStedPopupTekst` med `setText`.
- `fitBounds` over stederne (+ grå, hvis ingen almindelige), som i dag.
- Lagene tilføjes først, når `registrerSeglBilleder` er færdig (inden for `load`).
- Forklaringen under kortet vises, når et vist sted har `omtrentlig !== 'ingen'`.

Callers: `EstatesView` → `onStedPress={(s) => …}` åbner godset, når stedet har præcis ét `estateId` (boks for flere kommer i Task 5); `MapLightbox` → `visTal={false}`, ingen `onStedPress`; `OverviewMapView` → send `points={linjePunkter}`, `periode`, `visUdenAar` (fjern `daempede`), midlertidigt `onStedPress` der åbner første person/gods (erstattes i Task 5).

- [ ] **Step 1: Ret/skriv fejlende tests** i `GeoMap.test.tsx` (behold monter-mønstret; spionér også på `addImage`/`hasImage`):
  - `'kilder: kort-steder klynges med sum, kort-graa klynges ikke'` (spec-objekter fra `addSource`).
  - `'stedlag bruger seglbilledet efter art og variant'` — `icon-image`-udtrykket; to sikre punkter med forskellige lag på samme koordinat → `setData` med én feature `art: 'samlet'`, `antal: 2`.
  - `'et sted med et usikkert punkt får variant hul'` (erstatter den gamle cirkel-test).
  - `'gråt usikkert sted får graa-hul'` med periode 1700-1750 og et punkt uden år, `omtrentlig: true`.
  - `'symbollagene kolliderer ikke'` — alle `kort-*`-symbollag har de tre overlap-flag.
  - `'minikortet viser ikke tal og har ingen klynger'` — `mode='mini'`: alle features `visTal: false`, intet `kort-klynger`-lag.
  - `'klik på et sted kalder onStedPress med stedet'` — udløs click på `kort-steder` med feature `{ properties: { noegle } }` → `onStedPress` kaldt med objekt hvis `antal`/`punkter` passer.
  - `'hover bruger kortStedPopupTekst via setText'`.
  - `kortPopupTekst.test.ts`: `kortStedPopupTekst` for ét punkt = `kortPopupTekst`; for 3 personer = `'Vesterby · 3 personer/godser'`; usikkert → `· omtrentlig placering`.
  - `MapLightbox.test.tsx`: tal slået fra.
- [ ] **Step 2:** `npm run test -w web -- GeoMap kortPopupTekst MapLightbox` → FEJLER.
- [ ] **Step 3: Implementér** `kortSeglBilleder.ts`, `GeoMap.tsx`, `kortStedPopupTekst` og caller-tilpasningerne.
- [ ] **Step 4:** `npm run test -w web && npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json && npm run lint -w web -- --max-warnings 10` → PASS.
- [ ] **Step 5: Commit** — `feat(web): kortet tegner ét segl pr. sted med tal og klynger med sum (#652)`

### Task 5: Boksen ved klik på et sted

**Files:**
- Create: `web/src/components/KortStedBoks.tsx`
- Modify: `web/src/components/GeoMap.tsx` (åben boks-tilstand + placering)
- Modify: `web/src/components/OverviewMapView.tsx`, `web/src/components/EstatesView.tsx` (props)
- Test: `web/src/components/__tests__/KortStedBoks.test.tsx`, `web/src/components/__tests__/GeoMap.test.tsx`

**Interfaces:**
- Consumes: `KortStedSamlet`, `lagFor` (Task 2); `seglSvg`, `svgDataUrl` (Task 3); `GeoMap`'s `onStedPress` (Task 4).
- Produces:

```ts
KortStedBoks(props: {
  sted: KortStedSamlet;
  personNavn?: (personId: string) => string | null;  // null/udeladt → »Ukendt person«
  onVaelgPerson?: (personId: string) => void;
  onVaelgGods?: (estateId: string) => void;
  onLuk: () => void;
})
```
- `GeoMap` får props `personNavn?`, `onVaelgPerson?`, `onVaelgGods?`, og den offentlige `onStedPress` fra Task 4 **fjernes** (alle kaldere skiftes i denne task). GeoMap åbner selv boksen, når `onVaelgPerson` eller `onVaelgGods` er givet; et sted med præcis én deltager (én person eller ét gods) kalder i stedet callbacken direkte. Uden callbacks: intet klik (minikort, lightbox).

Boksens indhold (spec mål 6): overskrift `sted.navn`, under den `også: …` når `ogsaa` ikke er tom; én række pr. distinkt person (fra `personId` og `partnere`), med små segl for vedkommendes lag på stedet (`lagFor`), navnet og år = laveste `fra` og højeste `til` på tværs af vedkommendes punkters `aar` (`1702`, `1702–1760` eller intet, når ingen år); derefter én række pr. gods med gods-seglet og godsets `navn`. Rækker er `<button>`; personer sorteret efter første år (uden år sidst), så navn. Luk: ×-knap, Escape og `movestart` på kortet. Placering: absolut i kortets container ved `map.project(lngLat)`, holdt inden for containeren. Alt navn som React-tekst.

- [ ] **Step 1: Skriv fejlende tests** (`KortStedBoks.test.tsx`): rækker for 2 personer + 1 gods i den rigtige orden; år `'1702–1760'`; klik på en person kalder `onVaelgPerson('p1')`; vielse viser begge partnere; `personNavn` → null giver `'Ukendt person'`; `'navne vises som tekst'` — navn `'<b>Hans</b>'` findes som tekst og der er intet `b`-element (Review Focus 5); `også: Vesterby Kirke` vises. I `GeoMap.test.tsx`: klik på sted med 2 personer åbner boksen (`role="dialog"` med stedets navn); klik på sted med én person kalder `onVaelgPerson` direkte; Escape lukker.
- [ ] **Step 2:** `npm run test -w web -- KortStedBoks GeoMap` → FEJLER.
- [ ] **Step 3: Implementér** `KortStedBoks.tsx` og koblingen i `GeoMap`; `OverviewMapView` giver `personNavn={(id) => model.byId[id]?.name ?? null}`, `onVaelgPerson={onPickPerson}`, `onVaelgGods={onPickEstate}`; `EstatesView` giver `onVaelgGods`.
- [ ] **Step 4:** `npm run test -w web && npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` → PASS.
- [ ] **Step 5: Commit** — `feat(web): boks med personer og godser ved klik på et samlet sted (#652)`

### Task 6: Lagvælger og tællinger på Slægtens kort

**Files:**
- Create: `web/src/components/LagVaelger.tsx`
- Modify: `web/src/components/OverviewMapView.tsx`
- Test: `web/src/components/__tests__/LagVaelger.test.tsx`, `web/src/components/__tests__/OverviewMapView.test.tsx`

**Interfaces:**
- Consumes: `KORT_LAG`, `KortLag`, `samlKortSteder` (Task 2); `seglSvg`, `svgDataUrl` (Task 3, via `@daa/map-style/tegn` — ikke rodindgangen); `GeoMap`-props `lag` (Task 4).
- Produces: `LagVaelger(props: { valgte: readonly KortLag[]; lagtal: Record<KortLag, number>; onValgte: (lag: KortLag[]) => void })` — én `<button aria-pressed>` pr. lag i `KORT_LAG`-orden med `<img alt="" aria-hidden>` (seglet `fuld`), navnet (`Fødsel`, `Vielse`, `Død`, `Begravelse`, `Godser`) og tallet; samme chip-stil som linjechipsene (`minHeight: 44`).

`OverviewMapView`: tilstand `lag` (default alle); `samling = useMemo(() => samlKortSteder(linjePunkter, { lag, periode, visUdenAar }))`; `LagVaelger` ved `PeriodeVaelger`; `GeoMap` får `lag`; overskriften tæller `samling.steder.length + samling.graa.length` steder (`'1 sted'`/`'N steder'`); tom-beskeden vises, når begge lister er tomme (også når alle lag er slået fra). `udenAar`-tallet til `PeriodeVaelger` beregnes som i dag.

- [ ] **Step 1: Skriv fejlende tests:** `LagVaelger` viser `'Fødsel'` med tal `34` og `aria-pressed="true"`; klik slår laget fra (`onValgte` uden `'foedsel'`); chippens `img` har `src` der starter med `data:image/svg+xml`. `OverviewMapView`: tre punkter på samme koordinat (fødsel p1, død p1, vielse p1+p2) → overskrift `'1 sted kortlagt'` og chips `Fødsel 1`, `Død 1`, `Vielse 1`; slå `Død` fra → `Død`-chip `aria-pressed="false"`, overskriften stadig `1 sted`; slå alle fra → `'Ingen steder kortlagt'` (Review Focus 4); linje valgt → vielse uden partner i linjen tælles ikke.
- [ ] **Step 2:** `npm run test -w web -- LagVaelger OverviewMapView` → FEJLER.
- [ ] **Step 3: Implementér.**
- [ ] **Step 4:** `npm run test -w web && npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json && npm run lint -w web -- --max-warnings 10` → PASS.
- [ ] **Step 5: Commit** — `feat(web): lagvælger med begivenhedstal på Slægtens kort (#652)`

### Task 7: Hele node-jobbet, e2e, bundt og PR

**Files:** ingen nye kodefiler; evt. rettelser fra verifikationen i de berørte tasks' filer.

- [ ] **Step 1:** Kør CI's node-job lokalt (samme kommandoer som `.github/workflows/ci.yml`): `npm run test -w @daa/core`, `npm run typecheck -w @daa/core`, `npm run test -w @daa/map-style`, `npm run typecheck -w @daa/map-style`, `npm run test -w web`, `npm run build -w web`, `npm run lint -w web -- --max-warnings 10`, `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`, `npm --workspace mobile exec -- tsc --noEmit`, `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json`, `npm test -w mobile` → alle exit 0.
- [ ] **Step 2: Bundt-tjek:** efter `npm run build -w web`: find startbundtet (`web/dist/assets/index-*.js`) og bekræft, at `@protomaps/basemaps`' kode ikke er i det (søg efter en streng, der kun findes i basemaps, fx `"protomaps"`-layer-id'er fra `daaKortStil`), mens `segl-` findes. Skriv resultatet i PR'en.
- [ ] **Step 3: e2e lokalt:** `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` fra `web/` → notér resultatet (kendt: `feed.spec` kan fejle på main).
- [ ] **Step 4: Opret mobil-issuet** (`gh issue create`): tegn, lag, boks og kernens tal på mobilens kort (`mobile/src/components/kort/daaKortHtml.ts`, `grupperKortSteder` → `samlKortSteder`), med henvisning til spec'en. Opdatér #652's tjekliste (lagvælger, tegn, samling, dubletfejl, minikort afkrydset med PR-henvisning; stedside, slægtsfilter og #627 står åbne).
- [ ] **Step 5: Push + draft-PR** efter `docs/pull_request_template.md`: titel `[MERGE IKKE – afventer preview] feat(kort): tegn og lag på Slægtens kort (#652)` (ingen lukkeord), »mobil: følger i issue #<nyt>«, bevis fra Step 1-3. Preview tjekkes på `daa-kort-preview.vercel.app` (projektejeren sætter aliaset) — CSP og Protomaps-fliser ses kun dér.

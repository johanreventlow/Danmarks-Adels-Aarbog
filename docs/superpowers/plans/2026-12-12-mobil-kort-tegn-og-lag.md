# Mobil: tegn og lag på slægtens kort — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Mål:** Mobilens kort skal vise samme segl, lag og tal som webben (#688).

**Arkitektur:**
- **Tal:** `samlKortSteder` fra `@daa/core` erstatter mobilens `grupperKortSteder`. Én ny kernefunktion
  `kortStedEgenskaber` giver de flade feature-felter, og både web og mobil bruger den.
- **Kortet:** WebView-HTML'en registrerer seglene fra `@daa/map-style/tegn` via `styleimagemissing` og tegner samme
  lag som web.
- **Lagvalget:** en »Lag«-pille med et ark erstatter pillerne »Besiddelser« og »Personer«.

**Tech Stack:**
- React Native/Expo 56 med `react-native-webview` og `react-native-svg`.
- MapLibre GL JS 5.24 (fra CDN i WebView'et).
- Jest i mobilen, Vitest i core og web.

**Spec:** `docs/superpowers/specs/2026-12-12-mobil-kort-tegn-og-lag-design.md`. Webbens design, som stadig gælder:
`docs/superpowers/specs/2026-12-10-kort-spor4-tegn-og-lag-design.md`.

## Global Constraints

- **Lag- og kilde-id'er som på web:** `kort-steder`, `kort-graa`, `kort-klynger`, `kort-minitegn-<lag>`.
- **Billed-id'er:** `seglId(art, variant)` og `minitegnId(lag)` fra `@daa/map-style/tegn`, registreret med
  `addImage(id, img, { pixelRatio: 2 })`.
- **Klynger:** `clusterProperties: { sum: ['+', ['get', 'antal']] }`, og klyngeteksten er `['to-string', ['get', 'sum']]`.
- **Hule segl:** et segl er hult, når `omtrentlig !== 'ingen'`. Grå steder har varianterne `graa` og `graa-hul`.
- **Tal på seglene:** ingen tal i minikortet og ingen tal i fokus-tilstand (projektejeren 12/12, A og A).
- **Lagenes navne i UI:** Fødsel, Vielse, Død, Begravelse, Godser (som webbens `LagVaelger`).
- **Tekster:** pillen hedder `Lag`, og når lag er slået fra, `Lag · N af 5`. Forklaringen er
  `Hult segl = omtrentlig placering`. Den tomme besked er som på web: `Ingen steder med de valgte lag`, og
  periode-varianten fra `web/src/components/OverviewMapView.tsx`. Kopiér teksten derfra ordret.
- **Kommandoform** (worktree-vagten): én kommando pr. Bash-kald, ingen `cd`, `&&`, heredocs eller `git -C`.
  `git add` og `git commit` er to kald.
- **Commits:** Conventional Commits på dansk, med `(#688)` til sidst. Ingen attribution og ingen Claude-Session-linje.
- **Eksempeldata** i tests skal være opdigtede.
- **Mobil-tests:** `npm test -w mobile -- <sti>`, og typetjek med `npx tsc --noEmit -p mobile`.
- **Core- og web-tests:** `npm run test -w @daa/core`, og
  `env VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npm run test -w web`.

## Review Focus

1. **Et lag slukkes, mens arket ved tryk står åbent.** Arket skal lukke eller opdatere sig, når stedet forsvinder.
   `useValgtSted` nulstiller allerede, når nøglen mangler i `steder`, og det skal stadig virke med grå steder med.
   Test i Task 3.
2. **Linjefilter og lag sammen giver et tomt kort.** Den tomme besked skal stå, og søgningen må ikke vise godser, når
   Godser er slukket. Test i Task 3.
3. **Fokus på en person, der kun har en vielse.** Kortet viser seglet uden tal, og listerækken siger »2 personer«.
   Test i Task 1 (`visTal: false`) og Task 3.
4. **Seglbilleder, der ikke kan indlæses.** Kortet må ikke hænge. Lagene findes stadig, og `klar` sendes som i dag.
   Test i Task 2: `klar` sendes uafhængigt af billederne.
5. **Et minikort med kun ét punkt eller nul punkter.** Det må ikke fejle. Det skal vise ét segl uden tal eller være
   tomt som i dag. Test i Task 4.

---

### Task 1: Kerne og mobilens datalag

**Filer:**
- Ændr `packages/core/src/kortSteder.ts`: tilføj `kortStedEgenskaber`.
- Ændr `packages/core/src/index.ts`: eksport, hvis den ikke allerede kommer med.
- Ændr `web/src/components/GeoMap.tsx`: `stedFeature` bruger `kortStedEgenskaber`. Ingen adfærdsændring.
- Ændr `mobile/src/data/kortFiltre.ts`, `mobile/src/data/kort.ts`, `mobile/src/data/useKortData.ts` og
  `mobile/src/data/kortSoegning.ts`.
- Tests: `packages/core/src/__tests__/kortSteder.test.ts`, `mobile/src/data/__tests__/kort.test.ts`,
  `mobile/src/data/__tests__/useKortData.test.tsx` og `mobile/src/data/__tests__/kortSoegning.test.ts`.

**Interfaces:**
- Produces (core):
  ```ts
  export type KortStedEgenskaber = { noegle: string; navn: string; antal: number; art: SeglArtNavn;
    variant: 'fuld' | 'hul' | 'graa' | 'graa-hul'; graa: boolean; visTal: boolean } & Record<`l_${KortLag}`, boolean>;
  export function kortStedEgenskaber(s: KortStedSamlet, graa: boolean, visTal: boolean): KortStedEgenskaber;
  ```
  `SeglArtNavn = KortLag | 'samlet'` defineres i core. Core må ikke importere fra map-style.
  `art = s.lag.length > 1 ? 'samlet' : s.lag[0]`. Variant og `l_*` som webbens `stedFeature` i dag.
- Produces (mobil, `kort.ts`):
  ```ts
  export type KortSted = { noegle: string; lat: number; lon: number; navn: string; slags: 'gods' | 'sted';
    antal: number; personer: number; godser: number; daempet: boolean; omtrentlig: 'alle' | 'nogle' | 'ingen';
    egenskaber: KortStedEgenskaber };
  export function kortSteder(samling: KortSamling, visTal: boolean): KortSted[]; // steder (daempet:false) + graa (daempet:true)
  ```
  - `personer` er antallet af forskellige `personId`/`partnere`, og `godser` antallet af forskellige `estateId`, talt
    over `s.punkter`. Så gælder `personer + godser === antal`; test det.
  - `slags = s.lag.includes('gods') ? 'gods' : 'sted'`.
- Produces (mobil, `kortFiltre.ts`):
  `KortFiltre = { linje: string | null; lag: KortLag[]; periode: Periode | null; visUdenAar: boolean }`.
  - Standard er `lag: [...KORT_LAG]`.
  - `filtreAktive` tæller `lag.length < 5` som 1.
  - `besiddelser` og `personer` fjernes overalt.
- Produces (mobil, `useKortData`):
  - Returnerer `{ status, steder: KortSted[], lagtal: Record<KortLag, number>, indhold, spaend, antalUdenAar(valg), genhent, fokus }`.
  - `steder` kommer fra `kortSteder(samlKortSteder(punkterFoerPeriode, { lag, periode, visUdenAar }), visTal)`, med
    `visTal = fokusPerson === null`.
  - `indhold(noegle)` bruger rå punkter (`punkterVedNoegle` over punkter, der er filtreret med lag, linje, periode og
    visUdenAar). Overskriften erstattes af `sted.navn`, når stedet findes.
  - `antalUdenAar(valg) = samlKortSteder(punkterFoerPeriode, { lag, periode: valg }).udenAar`.

- [ ] **Step 1: Fejlende core-test.**
  - Testen hedder `kortStedEgenskaber giver webbens feature-felter`.
  - Et sted med lag `['foedsel','vielse']` og `omtrentlig: 'nogle'` giver `art: 'samlet'`, `variant: 'hul'`,
    `l_foedsel: true`, `l_gods: false`.
  - Med `graa = true` og `omtrentlig: 'ingen'` giver det `variant: 'graa'`.
  - `visTal` går uændret igennem.
- [ ] **Step 2:** Kør `npm run test -w @daa/core`. Forventet: FAIL (funktionen findes ikke).
- [ ] **Step 3:** Implementér `kortStedEgenskaber` og lad webbens `stedFeature` bruge den.
- [ ] **Step 4:** Core og web er grønne (kommandoer under Global Constraints).
- [ ] **Step 5: Fejlende mobiltests.**
  - I `kort.test.ts`:
    - samme person i to udgaver på samme sted giver `antal 1`;
    - en vielse giver `personer 2`, `godser 0`, `antal 2`;
    - et gods og en fødsel giver `slags 'gods'`, `personer 1`, `godser 1`;
    - grå steder giver `daempet: true`.
  - I `useKortData.test.tsx`:
    - `lag: ['gods']` fjerner personsteder fra `steder` og fra `indhold`;
    - `lagtal` ændrer sig ikke, når `lag` ændres;
    - `antalUdenAar(valg)` tæller én udateret person på to grå steder som 1;
    - med `fokusPerson` er `steder[0].egenskaber.visTal === false`;
    - arkets `overskrift === sted.navn`;
    - arkets »også«-navne indeholder begge udgavers stednavn.
  - I `kortSoegning.test.ts`: uden `'gods'` i `lag` returneres ingen godser.
- [ ] **Step 6:** Kør `npm test -w mobile -- src/data`. Forventet: FAIL.
- [ ] **Step 7: Implementér og fjern det gamle.**
  - Implementér `kortSteder`, de nye `KortFiltre` og `useKortData`, og ret `kortSoegning`.
  - Fjern `grupperKortSteder` og de dele af `opsummer`, som kun den brugte. `stedetsIndholdFraPunkter` beholdes.
  - Kør `npx tsc --noEmit -p mobile`. Fejl i `KortSkaerm.tsx`, `KortPiller.tsx` og `DaaKort.tsx` er forventede og
    løses i Task 2-3. Ret kun dem, der er nødvendige for at kompilere, med mindst mulig ændring, og nævn dem i
    rapporten.
- [ ] **Step 8:** Kør `npm test -w mobile -- src/data` og core-testene. Forventet: PASS.
- [ ] **Step 9: Commit.**
  - Først `git add` med de ændrede filer.
  - Derefter `git commit -m "feat(kort): mobilens tal fra kernen og lag i filtrene (#688)"`.

### Task 2: Segl i mobilens store kort (WebView)

**Filer:**
- Ændr `mobile/src/components/geoMapHtml.ts`: tilføj `seglRegistreringJs()` ved siden af `traeRegistreringJs()`.
- Ændr `mobile/src/components/kort/daaKortHtml.ts`, `mobile/src/components/kort/daaKortProtokol.ts` og
  `mobile/src/components/kort/DaaKort.tsx`.
- Tests: `mobile/src/components/__tests__/daaKortHtml.test.ts` og protokol-testen, hvis den findes.

**Interfaces:**
- Consumes: `KortSted.egenskaber` (Task 1).
- Produces:
  - `TilKort` `{ t: 'steder'; v: number; steder: (KortStedEgenskaber & { lat: number; lon: number })[] }`.
  - `seglRegistreringJs(): string`. Den indlejrer `{ [id]: svg }` for alle `SEGL_ARTER × SEGL_VARIANTER` og alle
    minitegn. `styleimagemissing` loader en data-URL og kalder `addImage(id, img, { pixelRatio: 2 })`, med samme
    værn som `traeRegistreringJs`.
  - `forklaring` (bool) i `TilKort` `steder`. Den er sand, når et synligt sted har `variant` hul eller graa-hul.
    HTML'en viser så `#forklaring` med `Hult segl = omtrentlig placering`. Teksten er en konstant, aldrig data.

- [ ] **Step 1: Fejlende tests i `daaKortHtml.test.ts`.**
  - HTML'en indeholder `addSource('kort-steder'` med `clusterProperties`, `addSource('kort-graa'` med
    `cluster: false`, og lagene `kort-steder`, `kort-graa`, `kort-klynger` og `kort-minitegn-foedsel`.
  - Den indeholder `styleimagemissing`, `pixelRatio: 2` og `segl-samlet-graa-hul`.
  - `send({ t: 'klar' })` står i `load`, uden for enhver billed-callback.
  - `tryk` spørger `kort-minitegn-` lagene.
  - Den gamle `'steder-daempede'` findes ikke længere.
  - `seglRegistreringJs()` går gennem `indlejr` (ingen `</script>` i output).
- [ ] **Step 2:** Kør `npm test -w mobile -- src/components/__tests__/daaKortHtml.test.ts`. Forventet: FAIL.
- [ ] **Step 3: Implementér lagene som webbens `tilfoejLag` (`web/src/components/GeoMap.tsx`).**
  - Symbol-lag med `icon-image` = `['concat','segl-',['get','art'],'-',['get','variant']]`.
  - Tallet i seglet styres af `visTal`, og klyngetallet af `visTal` på de sendte steder: alle steder har samme værdi,
    så send den også som et top-felt i beskeden, og sæt `text-field` med `setLayoutProperty`.
  - Minitegn-lag pr. lag med webbens `MINITEGN_OFFSET`, kopieret fra web.
  - Valgt sted: `icon-size` = `['case', valgt, 1.25, 1]` via `setLayoutProperty` i `valgt`-beskeden. Navnelaget får
    `text-offset` `[0,-2.6]` for `art == 'samlet'`, ellers `[0,-1.6]`.
  - `tryk()` bruger `kort-steder`, `kort-klynger`, minitegn og `kort-graa`. Grå taber ved lige afstand.
  - Egen placering er uændret.
- [ ] **Step 4:** `DaaKort.tsx` sender `steder.map(s => ({ ...s.egenskaber, lat: s.lat, lon: s.lon }))`, `visTal` og
  `forklaring`. Kør testene. Forventet: PASS. Kør også `npx tsc --noEmit -p mobile`.
- [ ] **Step 5: Commit.** `feat(kort): segl, grå steder og små tegn på mobilens kort (#688)`.

### Task 3: »Lag«-pillen, arket og skærmen

**Filer:**
- Opret `mobile/src/components/kort/LagArk.tsx`.
- Ændr `mobile/src/components/kort/KortPiller.tsx`, `mobile/src/components/KortSkaerm.tsx` og
  `mobile/src/components/kort/StedIndholdVisning.tsx`.
- Tests: `mobile/src/components/__tests__/KortPiller.test.tsx`, ny `mobile/src/components/__tests__/LagArk.test.tsx`,
  `mobile/src/navigation/__tests__/kortskaerm.test.tsx` og `mobile/src/components/__tests__/StedIndholdVisning.test.tsx`.

**Interfaces:**
- Consumes: `KortFiltre.lag`, `lagtal` og `KortSted.personer`/`godser` fra Task 1.
- Produces: `LagArk({ synlig, valgte: KortLag[], lagtal, onValgte(l: KortLag[]), onLuk })`.
  - Arket har fem rækker i rækkefølgen `KORT_LAG`, hver med `SvgXml` af `seglSvg(lag,'fuld')`, navnet, tallet og en
    kontakt.
  - Nederst står en linje med `seglSvg('foedsel','hul')` og teksten `Hult segl = omtrentlig placering`.
  - Arket bygges som `LinjeArk` eller `PeriodeArk`, med samme ark-komponent som de bruger.

- [ ] **Step 1: Fejlende tests.**
  - `KortPiller`:
    - viser pillen `Lag`, og ikke `Besiddelser` eller `Personer`;
    - med `lag: ['foedsel','doed','gods']` står der `Lag · 3 af 5`;
    - tryk åbner `LagArk`.
  - `LagArk`:
    - en kontakt slår et lag fra og kalder `onValgte` uden det lag;
    - alle lag kan slås fra;
    - tallene står præcist (`getByText('7')` i rækken);
    - forklaringslinjen findes.
  - `kortskaerm`:
    - med alle lag slukket står den tomme besked ordret som på web;
    - i fokus-tilstand står listerækken som `2 personer` for en vielse.
  - `StedRaekke`:
    - `personer 3`, `godser 1` giver `3 personer · 1 gods`;
    - `personer 0`, `godser 2` giver `2 godser`.
- [ ] **Step 2:** Kør `npm test -w mobile -- src/components src/navigation`. Forventet: FAIL.
- [ ] **Step 3: Implementér.**
  - `LagArk` og `KortPiller` (fjern `FilterPille`-låsen og pillerne for besiddelser og personer).
  - `StedRaekke` får `sted` og læser `personer`/`godser`. Prop'en `antalPersoner` fjernes, og alle tre kaldsteder
    rettes.
  - I `KortSkaerm`:
    - `skjulteSteder` bruger `kortSteder(samlKortSteder(personensPunkter(...)), false).length`;
    - `DANMARK_HJOERNER` følger typen (bygges som `{ lat, lon }`, der passer til `visUdsnit`'s parametertype; ændr
      parametertypen til `{ lat: number; lon: number }[]`, hvis den kun bruger dem);
    - den tomme besked (tekst og regel) kopieres fra webbens `OverviewMapView`.
- [ ] **Step 4:** Kør `npm test -w mobile` (hele suiten) og `npx tsc --noEmit -p mobile`. Forventet: PASS.
- [ ] **Step 5: Commit.** `feat(kort): »Lag«-pille med ark og tal, og listernes tal som seglet (#688)`.

### Task 4: Minikortet får segl uden tal

**Filer:**
- Ændr `mobile/src/components/geoMapHtml.ts` (`geoMapHtml`) og `mobile/src/components/GeoMap.tsx`.
- Test: testfilen for `geoMapHtml` (find den med grep, eller opret
  `mobile/src/components/__tests__/geoMapHtml.test.ts`).

**Interfaces:**
- Consumes: `samlKortSteder` og `kortStedEgenskaber` (Task 1), og `seglRegistreringJs` (Task 2).
- Produces: `geoMapHtml(points, mode, noegle)` har samme signatur som i dag.
  - Indeni bygges `samlKortSteder(points, {})`, og stederne indlejres som features med `kortStedEgenskaber(s, false,
    mode === 'explorer')` plus `punkt` (JSON af stedets første originale punkt, `s.punkter[0]`) til `onPointPress`.
  - Klynger kun i `explorer`, med sum. Forklaringen som i dag (kun `explorer`).

- [ ] **Step 1: Fejlende tests.**
  - `mini` indeholder `segl-` og `styleimagemissing`, men ikke `cluster: true`, og `visTal` er `false` i alle
    features.
  - `explorer` har `clusterProperties`.
  - Tryk sender `JSON.stringify` af et `GeoPoint`.
  - Nul punkter giver en gyldig HTML uden `fitBounds`.
  - To punkter fra to udgaver på samme sted giver én feature.
- [ ] **Step 2:** Kør testen. Forventet: FAIL.
- [ ] **Step 3:** Implementér. Træmønstrene (`traeRegistreringJs`) og seglene kan begge lytte på
  `styleimagemissing`, fordi hver ignorerer ukendte id'er.
- [ ] **Step 4:** Kør `npm test -w mobile` og `npx tsc --noEmit -p mobile`. Forventet: PASS.
- [ ] **Step 5: Commit.** `feat(kort): segl uden tal på mobilens minikort (#688)`.

### Task 5: Slutkontrol og dokumentation

- [ ] **Step 1: Kør hele gaten.**
  - core, map-style, web og mobile (`npm test -w mobile`);
  - `npx tsc --noEmit -p mobile`;
  - `npm run lint -w web`;
  - `npm run build -w web` (fordi web's `GeoMap.tsx` blev rørt i Task 1).
- [ ] **Step 2: Changelog.** Tilføj en post øverst i `docs/changelog.md` i samme form som posten
  »2026-12-10 — Tegn og lag på Slægtens kort«. Commit: `docs(changelog): tegn og lag på mobilens kort (#688)`.

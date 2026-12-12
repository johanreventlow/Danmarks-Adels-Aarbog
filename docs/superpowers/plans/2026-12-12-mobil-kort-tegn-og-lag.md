# Mobil: tegn og lag på slægtens kort — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Mål:** Mobilens kort skal vise samme segl, lag og tal som webben (#688).

**Arkitektur:**
- **Tal:** `samlKortSteder` fra `@daa/core` erstatter mobilens `grupperKortSteder`. En ny kernefunktion
  `kortStedEgenskaber` giver de flade feature-felter, og både web og mobil bruger den.
- **Kort:** WebView-HTML'en registrerer seglene fra `@daa/map-style/tegn` via `styleimagemissing` og tegner samme lag
  som web.
- **Lag:** en »Lag«-pille med et ark erstatter pillerne »Besiddelser« og »Personer«.

**Tech Stack:** React Native/Expo 56 (`react-native-webview`, `react-native-svg`), MapLibre GL JS 5.24 fra CDN i
WebView'et, Jest (mobil) og Vitest (core og web).

**Spec:** `docs/superpowers/specs/2026-12-12-mobil-kort-tegn-og-lag-design.md`. Webbens design, som stadig gælder, er
`docs/superpowers/specs/2026-12-10-kort-spor4-tegn-og-lag-design.md`.

## Global Constraints

- **Lag- og kilde-id'er som på web:**
  - kilder: `kort-steder` (med klynger) og `kort-graa` (uden klynger);
  - lag: `kort-steder`, `kort-graa`, `kort-klynger` og `kort-minitegn-<lag>`;
  - navnelag: `kort-stednavn` og `kort-stednavn-graa`.
- **Billed-id'er:** `seglId(art, variant)` og `minitegnId(lag)` fra `@daa/map-style/tegn`, registreret med
  `addImage(id, img, { pixelRatio: 2 })`. Klyngernes ikon er `seglId('samlet', 'fuld')`.
- **Klynger:** `clusterProperties: { sum: ['+', ['get', 'antal']] }`. Klyngetekst: `['to-string', ['get', 'sum']]`.
- **Tallenes farve og placering** kopieres fra webbens `web/src/components/kortTalStil.ts` (`talStil`, `talOffset`)
  med mobilens `Colors`: hvid på fyldt samlet, `inkMuted` på grå, ellers som web.
- **Hule segl:** et segl er hult, når `omtrentlig !== 'ingen'`. Grå steder har varianterne `graa` og `graa-hul`.
- **Ingen tal** i minikortet og i fokus-tilstand (projektejeren 12/12, A og A).
- **Lagenes navne i UI:** Fødsel, Vielse, Død, Begravelse, Godser (som webbens `LagVaelger`).
- **Tekster:**
  - pillen: `Lag`, og når lag er slået fra, `Lag · N af 5`;
  - forklaring (både kort og lagark): `KORT_FORKLARING` fra `mobile/src/components/geoMapHtml.ts`
    (»Hult punkt = omtrentlig placering«, samme tekst som web);
  - tom besked, ordret fra web (`OverviewMapView.tsx:98-100`): `Ingen steder med de valgte lag.` når lag er slået fra
    og kortet ikke også er tomt med alle lag; ellers
    `Ingen steder kortlagt{ i den valgte periode| endnu}{ for denne linje}.`
- **Kommandoform** (worktree-vagten): én kommando pr. Bash-kald, ingen `cd`, `&&`, heredocs eller `git -C`.
  `git add` og `git commit` er to kald.
- **Commits:** Conventional Commits på dansk, slut med `(#688)`. Ingen attribution og ingen Claude-Session-linje.
- **Eksempeldata** i tests er opdigtede. Vielses-fixtures sætter `partnere: [a, b]`, som `buildGeo` gør.
- **Kommandoer:**
  - mobil-tests: `npm test -w mobile -- <sti>`, og hele suiten: `npm test -w mobile`;
  - typetjek: `npx tsc --noEmit -p mobile`;
  - core: `npm run test -w @daa/core`;
  - web: `env VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npm run test -w web`.
- **Hver commit efterlader mobilen grøn:** hele `npm test -w mobile` og `tsc` passerer.

## Review Focus

1. **Et lag slukkes, mens arket ved tryk står åbent:** stedet forsvinder, og arket lukker. Det står i Task 3.
2. **Linje og lag giver tilsammen et tomt kort:** beskeden vises, og søgningen viser ingen godser, når Godser er
   slukket. Det står i Task 3.
3. **Fokus på en person med kun en vielse:** seglet har intet tal, og rækken viser »2 personer«. Det står i Task 1 og
   Task 3.
4. **Seglbilleder kan ikke indlæses:** kortet hænger ikke, og `klar` sendes uafhængigt af billederne. Det står i
   Task 2.
5. **Minikort med 0 eller 1 punkt:** ingen fejl. Det står i Task 4.

---

### Task 1: Kernen, mobilens datalag og skærmens kaldsteder

**Filer:**
- **Ændres:**
  - `packages/core/src/kortSteder.ts` (ny `kortStedEgenskaber`; `index.ts` eksporterer allerede modulet);
  - `web/src/components/GeoMap.tsx` (`stedFeature` bruger `kortStedEgenskaber`; ingen adfærdsændring);
  - `mobile/src/data/kortFiltre.ts`, `mobile/src/data/kort.ts` og `mobile/src/data/useKortData.ts`;
  - `mobile/src/components/KortSkaerm.tsx` (kun kaldstederne nedenfor);
  - `mobile/src/components/kort/KortPiller.tsx` (midlertidig bro, se Step 7).
- **Tests:**
  - `packages/core/src/__tests__/kortSteder.test.ts`;
  - `mobile/src/data/__tests__/kort.test.ts`, `kortFiltre.test.ts` og `useKortData.test.tsx`;
  - `mobile/src/components/__tests__/KortPiller.test.tsx` og `mobile/src/navigation/__tests__/kortskaerm.test.tsx`
    (kun tilpasning til de nye felter).

**Interfaces, som opgaven producerer:**

*Core:*
```ts
export type SeglArtNavn = KortLag | 'samlet';
export type KortStedEgenskaber = { noegle: string; navn: string; antal: number; art: SeglArtNavn;
  variant: 'fuld' | 'hul' | 'graa' | 'graa-hul'; graa: boolean; visTal: boolean } & Record<`l_${KortLag}`, boolean>;
export function kortStedEgenskaber(s: KortStedSamlet, graa: boolean, visTal: boolean): KortStedEgenskaber;
```
- Core importerer ikke fra map-style.
- `art = s.lag.length > 1 ? 'samlet' : s.lag[0]`. `variant` og `l_*` beregnes som i webbens `stedFeature` i dag.

*Mobil, `kortFiltre.ts`:*
- `KortFiltre = { linje: string | null; lag: KortLag[]; periode: Periode | null; visUdenAar: boolean }`. Standard er
  `lag: [...KORT_LAG]`.
- `filtreAktive` tæller `lag.length < KORT_LAG.length` som 1.
- `filtrerKortPunkter`: estate- og person-tjekket erstattes af `f.lag.includes(lagFor(punkt.kind))`.
- `besiddelser` og `personer` fjernes overalt.

*Mobil, `kort.ts`:*
```ts
export type KortSted = { noegle: string; lat: number; lon: number; navn: string; slags: 'gods' | 'sted';
  antal: number; personer: number; godser: number; daempet: boolean; omtrentlig: 'alle' | 'nogle' | 'ingen';
  egenskaber: KortStedEgenskaber };
export function kortSteder(samling: KortSamling, visTal: boolean): KortSted[]; // steder (daempet:false) + graa (daempet:true)
```
- `personer` tæller forskellige `personId` og `partnere` over `s.punkter`; `godser` tæller forskellige `estateId`.
  Test, at `personer + godser === antal`.
- `slags = s.lag.includes('gods') ? 'gods' : 'sted'`.
- `grupperKortSteder` og dens hjælpere fjernes. `stedetsIndholdFraPunkter` beholdes og får en valgfri parameter
  `navn?: string`. Når den er sat, er den overskriften, og `ogsaa` = alle stedets navne (gods og sted) undtagen den.

*Mobil, `useKortData`, returnerer:*
`{ status, steder: KortSted[], lagtal: Record<KortLag, number>, tomMedAlleLag: boolean, indhold, spaend, antalUdenAar(valg), genhent, fokus }`.
- `punkterFoerPeriode` filtreres kun på linje (ikke lag), ellers bliver `lagtal` forkert.
- `samling = samlKortSteder(punkterFoerPeriode, { lag, periode, visUdenAar })`, og
  `steder = kortSteder(samling, fokusPerson === null)`.
- `tomMedAlleLag` er sand, når `steder` er tom, lag er slået fra, og `samlKortSteder(punkterFoerPeriode,
  { periode, visUdenAar })` også er tom (som på web).
- `indhold(noegle)` bruger rå punkter (`punkterVedNoegle` over punkter filtreret på lag, periode og visUdenAar) og
  sender `sted.navn` med som `navn`.
- `antalUdenAar(valg) = samlKortSteder(punkterFoerPeriode, { lag, periode: valg }).udenAar`.

*`KortSkaerm`, kaldstederne i endelig form:*
- søgningens godsliste: `filtre.lag.includes('gods') ? linjensGodser : []`;
- `skjulteSteder`: `samlKortSteder(personensPunkter(...), {})`, med `steder` og `graa` tilsammen større end 0;
- `visUdsnit` tager `{ lat: number; lon: number }[]`, og `DANMARK_HJOERNER` bliver almindelige `{ lat, lon }`.

**Trin:**

- [ ] **Step 1: Fejlende core-test `kortStedEgenskaber giver webbens feature-felter`.**
  - lag `['foedsel','vielse']` og `omtrentlig: 'nogle'` giver `art: 'samlet'`, `variant: 'hul'`, `l_foedsel: true` og
    `l_gods: false`;
  - `graa = true` med `omtrentlig: 'ingen'` giver `variant: 'graa'`;
  - `visTal` går uændret igennem.
- [ ] **Step 2:** Kør core-testene. Forventet: FAIL.
- [ ] **Step 3:** Implementér, og lad webbens `stedFeature` bruge funktionen.
- [ ] **Step 4:** Core og web er grønne.
- [ ] **Step 5: Fejlende mobiltests.**
  - `kort.test.ts`:
    - samme person fra to udgaver på samme sted giver `antal 1`;
    - en vielse giver `personer 2, godser 0, antal 2`;
    - et gods plus en fødsel giver `slags 'gods'`, `personer 1` og `godser 1`;
    - grå steder giver `daempet: true`;
    - `stedetsIndholdFraPunkter` med `navn`: to stednavne, hvor `navn` er det mindst brugte, giver overskrift = `navn`,
      og det andet navn står i `ogsaa`, uden dublet.
  - `kortFiltre.test.ts`: `lag: ['gods']` beholder kun estate-punkter, og `lag: ['vielse']` beholder kun vielser.
    Ret de eksisterende tests med `besiddelser`/`personer` til `lag`.
  - `useKortData.test.tsx`:
    - `lag: ['gods']` fjerner personsteder fra `steder` og `indhold`;
    - `lagtal` er uændret, når `lag` ændres;
    - `antalUdenAar(valg)` tæller én udateret person på to grå steder som 1;
    - med `fokusPerson` er `steder[0].egenskaber.visTal === false`;
    - `tomMedAlleLag` er sand, når perioden alene tømmer kortet, og falsk, når lagene gør det.
- [ ] **Step 6:** Kør `npm test -w mobile -- src/data`. Forventet: FAIL.
- [ ] **Step 7: Implementér.**
  - `KortSkaerm` får kaldstederne ovenfor.
  - `KortPiller` får en **midlertidig bro**, som Task 3 erstatter: pillen »Besiddelser« slår `'gods'` til og fra,
    »Personer« slår de fire begivenhedslag til og fra (valgt = mindst ét af dem tændt), og låsen er uændret.
  - Tilpas `KortPiller.test.tsx` og `kortskaerm.test.tsx` til de nye filterfelter, uden ny adfærd.
- [ ] **Step 8:** Kør `npm test -w mobile` (hele suiten), `npx tsc --noEmit -p mobile` og core-testene. Forventet: PASS.
- [ ] **Step 9: Commit:** `feat(kort): mobilens tal fra kernen og lag i filtrene (#688)`.

### Task 2: Segl i mobilens store kort (WebView)

**Filer:**
- **Ændres:**
  - `mobile/src/components/geoMapHtml.ts` (ny `seglRegistreringJs()`);
  - `mobile/src/components/kort/daaKortHtml.ts`, `mobile/src/components/kort/daaKortProtokol.ts` og
    `mobile/src/components/kort/DaaKort.tsx`.
- **Tests:**
  - `mobile/src/components/__tests__/daaKortHtml.test.ts`;
  - `mobile/src/components/__tests__/daaKortProtokol.test.ts` (linje 32);
  - `mobile/src/components/__tests__/DaaKort.test.tsx` (linje 56, 73 og 115, som tjekker `steder`-beskeden).

**Interfaces:**
- **Bruger:** `KortSted.egenskaber` (Task 1).
- **`TilKort`:**
  `{ t: 'steder'; v: number; visTal: boolean; forklaring: boolean; steder: (KortStedEgenskaber & { lat: number; lon: number })[] }`.
  - `DaaKort` beregner `visTal = steder[0]?.egenskaber.visTal ?? true`.
  - `forklaring` er sand, når et sted har variant `hul` eller `graa-hul`.
- **`seglRegistreringJs(): string`:**
  - indlejrer `{ [id]: svg }` for alle `SEGL_ARTER × SEGL_VARIANTER` og alle `minitegnId(lag)` via `indlejr`;
  - lytter på `styleimagemissing`, indlæser en data-URL og kalder `addImage(id, img, { pixelRatio: 2 })`;
  - bruger **egne navne**, så de ikke kolliderer med `traeRegistreringJs`' `const TRAER`/`indlaeses` i samme scope:
    `SEGL` og `seglIndlaeses` (eller hele kroppen i `{ … }`);
  - ignorerer ukendte id'er.

**Trin:**

- [ ] **Step 1: Test-stubbe og fejlende tests.**
  - Stubben i `daaKortHtml.test.ts` skal:
    - gemme **en liste** af handlers pr. hændelse og kalde dem alle;
    - have `hasImage`, `addImage`, `setLayoutProperty` og `getLayer`;
    - give `new Function` et `Image`-stub.
  - Tests:
    - `addSource('kort-steder'` har `clusterProperties`, og `addSource('kort-graa'` har `cluster: false`;
    - lagene `kort-steder`, `kort-graa`, `kort-klynger`, `kort-minitegn-foedsel` og `kort-stednavn` findes;
    - `styleimagemissing` med id `segl-samlet-graa-hul` kalder `addImage` med `{ pixelRatio: 2 }`;
    - `klar` sendes i `load`, også når `Image` aldrig kalder `onload`;
    - tryk på et minitegn sender `stedTryk` med stedets `noegle`;
    - et synligt sted vinder over et nærmere gråt (svarer til den eksisterende test ved linje 317);
    - `'steder-daempede'` findes ikke;
    - en `steder`-besked med `forklaring: true` viser `#forklaring` med `KORT_FORKLARING`, og `false` skjuler den;
    - `visTal: false` sætter klyngernes `text-field` til `''` via `setLayoutProperty`.
  - Ret `daaKortProtokol.test.ts` og `DaaKort.test.tsx` til den nye form af beskeden.
- [ ] **Step 2:** Kør de tre testfiler. Forventet: FAIL.
- [ ] **Step 3: Implementér lagene som webbens `tilfoejLag` (`web/src/components/GeoMap.tsx`).**
  - `icon-image` = `['concat','segl-',['get','art'],'-',['get','variant']]`.
  - Tallet i seglet: som webbens udtryk med `visTal`. Farve og forskydning fra `talStil`/`talOffset`.
  - Klyngetal: `text-field` sættes med `setLayoutProperty` ud fra `visTal` i hver `steder`-besked.
  - Minitegn-lag pr. lag med webbens `MINITEGN_OFFSET`.
  - Valgt sted: `icon-size` = `['case', valgt, 1.25, 1]` via `setLayoutProperty` i `valgt`-beskeden. Navnelaget har
    `text-offset` `[0,-2.6]` for `art == 'samlet'`, ellers `[0,-1.6]`.
  - `tryk()` bruger kilde-id'erne `kort-steder` og `kort-graa` (`isSourceLoaded`, `getSource`) og lagene
    `kort-steder`, `kort-klynger`, minitegn og `kort-graa`. Grå taber altid: primær sorteringsnøgle som i dag, nu på
    lag-id `kort-graa`.
  - Egen placering er uændret.
- [ ] **Step 4:** `DaaKort.tsx` sender beskeden. Kør `npm test -w mobile` og `npx tsc --noEmit -p mobile`.
  Forventet: PASS.
- [ ] **Step 5: Commit:** `feat(kort): segl, grå steder og små tegn på mobilens kort (#688)`.

### Task 3: »Lag«-pillen, arket og skærmen

**Filer:**
- **Opret:** `mobile/src/components/kort/LagArk.tsx`.
- **Ændres:**
  - `mobile/src/components/kort/KortPiller.tsx` (broen fra Task 1 fjernes);
  - `mobile/src/components/KortSkaerm.tsx`;
  - `mobile/src/components/kort/StedIndholdVisning.tsx`;
  - `mobile/src/components/kort/KortSoegeresultater.tsx`.
- **Tests:**
  - `mobile/src/components/__tests__/KortPiller.test.tsx`;
  - ny `mobile/src/components/__tests__/LagArk.test.tsx`;
  - `mobile/src/navigation/__tests__/kortskaerm.test.tsx`;
  - `mobile/src/components/__tests__/StedIndholdVisning.test.tsx`.

**Interfaces:**
- **Bruger:** `KortFiltre.lag`, `lagtal`, `tomMedAlleLag` og `KortSted.personer`/`godser` fra Task 1.
- **`LagArk({ synlig, valgte: KortLag[], lagtal, onValgte(l: KortLag[]), onLuk })`:**
  - bygget på RN `Modal` med samme mønster og styles som `LinjeArk.tsx`;
  - fem rækker i rækkefølgen `KORT_LAG`, hver med `SvgXml` af `seglSvg(lag,'fuld')`, navn, tal og kontakt;
  - nederst `SvgXml` af `seglSvg('foedsel','hul')` plus `KORT_FORKLARING`;
  - alle lag kan slukkes.
  - Hvis `SvgXml` ikke renderer i Jest, brug en test-lokal `jest.mock('react-native-svg', …)` for `SvgXml`.
- **`KortPiller`** får prop'en `lagtal: Record<KortLag, number>`. `KortSkaerm` sender den, og testens `visPiller`
  sender den også.
- **`StedRaekke({ sted, afstand?, onTryk })`:**
  - prop'en `antalPersoner` udgår;
  - detaljerne er `${slagsTekst(sted.slags)} · ` efterfulgt af tallene, fx `3 personer · 1 gods`, med nuller
    udeladt (`1 person`, `2 godser`);
  - accessibilityLabel følger samme tekst;
  - kaldsteder: `KortSkaerm.tsx` (2), `StedIndholdVisning.tsx` (1) og `KortSoegeresultater.tsx` (1).
- **Tom besked:** reglen og teksterne under Global Constraints vises i `listeHjaelp`, når
  `status === 'klar' && steder.length === 0`. Fokuslistens tomme tekst bruger samme regel.
- Arkets hoved (`StedIndholdHoved`) beholder `antalPersoner` fra arkets egne punkter. Det er en kendt forskel fra
  seglet med periode (specen: arket beholder sit indhold).

**Trin:**

- [ ] **Step 1: Fejlende tests.**
  - `KortPiller`:
    - pillen `Lag` findes, `Besiddelser` og `Personer` gør ikke;
    - `lag: ['foedsel','doed','gods']` giver `Lag · 3 af 5`;
    - tryk på pillen åbner `LagArk`.
  - `LagArk`:
    - en kontakt kalder `onValgte` uden laget;
    - det sidste lag kan slukkes;
    - tallene står præcist i rækken;
    - forklaringen findes.
  - `kortskaerm`:
    - alle lag slukket giver `Ingen steder med de valgte lag.`;
    - periode uden steder med lag slukket giver `Ingen steder kortlagt i den valgte periode.`;
    - linje plus lag, der giver tomt kort, viser beskeden;
    - med Godser slukket giver søgning efter et gods intet godsresultat;
    - slukkes laget for det åbne steds eneste punkt, lukker arket (`useValgtSted` nulstiller), også når stedet var gråt;
    - i fokus-tilstand står listerækken for en vielse som `2 personer`.
  - `StedRaekke`:
    - `personer 3, godser 1` giver `… · 3 personer · 1 gods`;
    - `personer 0, godser 2` giver `… · 2 godser`.
- [ ] **Step 2:** Kør `npm test -w mobile -- src/components src/navigation`. Forventet: FAIL.
- [ ] **Step 3:** Implementér `LagArk`, `KortPiller` (fjern broen, `FilterPille`-låsen og de to gamle piller),
  `StedRaekke` med dens fire kaldsteder, og den tomme besked i `KortSkaerm`.
- [ ] **Step 4:** Kør `npm test -w mobile` og `npx tsc --noEmit -p mobile`. Forventet: PASS.
- [ ] **Step 5: Commit:** `feat(kort): »Lag«-pille med ark og tal, og listernes tal som seglet (#688)`.

### Task 4: Minikortet får segl uden tal

**Filer:**
- **Ændres:** `mobile/src/components/geoMapHtml.ts` (`geoMapHtml`) og `mobile/src/components/GeoMap.tsx`.
- **Tests:** `mobile/src/components/__tests__/geoMapHtml.test.ts`. Testene ved linje 135-145 (cirkel-paint og
  omtrentlig), 147-152 (én feature pr. punkt) og 159-170 (`geo-points` og cirkel-lag) erstattes bevidst.

**Interfaces:**
- **Bruger:** `samlKortSteder` og `kortStedEgenskaber` (Task 1) og `seglRegistreringJs` (Task 2).
- **`geoMapHtml(points, mode, noegle)`** beholder sin signatur.
  - Indeni beregnes `samlKortSteder(points, {})`. Features = `kortStedEgenskaber(s, false, mode === 'explorer')` plus
    `pointJson`.
  - `pointJson` er JSON af stedets **første originale punkt i input**: det første `p` i `points` med
    `stedsnoegle(p) === s.noegle`, ikke `s.punkter[0]`, som er en flettet kopi.
  - Klynger kun i `explorer`, med sum. Forklaringen som i dag, kun i `explorer`.

**Trin:**

- [ ] **Step 1: Stub og fejlende tests.**
  - Stubben i `geoMapHtml.test.ts` gemmer en liste af handlers pr. hændelse og kalder dem alle, så træmønstrene og
    seglene begge kan lytte på `styleimagemissing`.
  - Tests:
    - `mini` indeholder `segl-` og `styleimagemissing`, men ikke `cluster: true`, og alle features har `visTal: false`;
    - `explorer` har `clusterProperties`;
    - tryk sender et originalt `GeoPoint` (med den oprindelige `placeId`);
    - 0 punkter giver gyldig HTML uden `fitBounds`;
    - 1 punkt giver én feature;
    - to punkter fra to udgaver på samme sted giver én feature;
    - træmønstertesten passerer stadig.
- [ ] **Step 2:** Kør testen. Forventet: FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** Kør `npm test -w mobile` og `npx tsc --noEmit -p mobile`. Forventet: PASS.
- [ ] **Step 5: Commit:** `feat(kort): segl uden tal på mobilens minikort (#688)`.

### Task 5: Slutkontrol og changelog

- [ ] **Step 1: Kør hele gaten.**
  - Tests: core, map-style, web og `npm test -w mobile`.
  - `npx tsc --noEmit -p mobile`.
  - `npm run lint -w web`.
  - `npm run build -w web` (web's `GeoMap.tsx` blev rørt i Task 1).
- [ ] **Step 2: Changelog.** Ny post øverst i `docs/changelog.md`, i samme form som »2026-12-10 — Tegn og lag på
  Slægtens kort«. Commit: `docs(changelog): tegn og lag på mobilens kort (#688)`.

# Mobilkortet PR 1 — fuld skærm, ark og steder — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fanen Kort bliver et kort i fuld skærm med et ark nedefra, der viser steder i nærheden og alt, der hører til
et valgt sted, med »Min placering« og »Vis vej«.

**Architecture:** Rene selektorer i `mobile/src/data/kort.ts` bag hooken `useKortData()`. Kortet er komponenten
`DaaKort` (WebView + MapLibre) med en fast besked-protokol; ark, placering og »Vis vej« kender ikke WebView'en.
`KortSkaerm` samler det. Ingen databasekald, ingen ændringer i `packages/`.

**Tech Stack:** Expo SDK 56, React Native 0.85, expo-router, Zustand, react-native-webview 13.16, MapLibre GL JS 5.24
(CDN i WebView), reanimated 4.3 + gesture-handler 2.31, ny: `expo-location` (+ evt. `@gorhom/bottom-sheet` 5.x), jest.

**Spec:** `docs/superpowers/specs/2026-12-05-mobil-kort-design.md` (læs hele; denne plan dækker »Rækkefølge« punkt 1).

## Global Constraints

- Gren `feat/mobil-kort-ark` fra `origin/main`; første commit = cherry-pick af `606e8742` (fanernes baggrund,
  `fix/mobil-faner-baggrund`).
- Kun tokens fra `mobile/src/theme/tokens.ts`; ingen tekst under 11 px; trykmål ≥ 44 pt.
- Kortet viser præcis de personer, brugeren må se i appen (alt afledes af `geo`/`model`/`aux`; ingen gemte kopier).
- Ingen nye databasekald; ingen ændringer i `packages/`, web eller databasen. Nye pakker: kun `expo-location` (+ evt.
  bottom-sheet).
- Minikortene (`GeoMap` i `person/[id].tsx`, `besiddelse/[id].tsx`, `BesiddelserSkaerm.tsx`) er uændrede.
- Tekster ordret fra spec'en, bl.a.: »Ingen steder fra Aarbogen inden for 50 km«, »Vis Danmark«, »Vis steder nær mig«,
  »Steder i udsnittet«, »Zoom ind for at se flere«, »Omtrentlig placering — ved [laantFra]«, »Omtrentlig placering«,
  »Placeringen er omtrentlig. Vis vej alligevel?«, »Kunne ikke finde din placering«, »Kunne ikke hente steder«,
  »Prøv igen«, »Henter steder…«, »Kortet kræver internet«, »N ejere i Aarbogen« (`ejerTekst`).
- Tilladelsestekst: »Bruges til at vise steder fra Aarbogen nær dig. Din placering gemmes ikke og sendes ikke til Aarbogen.«
- Testdata opdigtede (ingen virkelige levende personer); repoet er offentligt.
- Verifikation pr. task: `npm run test -w mobile -- --silent` og `npx --prefix mobile tsc --noEmit -p mobile/tsconfig.json`.
  Lokalt: står `mobile/.expo/types/router.d.ts` forældet, flyttes den til side (ikke slettes).
- PR: draft `[MERGE IKKE – afventer telefontest]`, skabelonen + »mobil:«-linje; Opus-slutkontrol før merge.

## Review Focus

- Redaktør logger ud med et valgt sted, der rummer en levende person → personen forsvinder af arket og kortet (Task 2).
- WebView'ens proces dør (iOS i baggrunden) → kortet kommer igen med samme steder, valg og udsnit (Task 4).
- Kortsted med blandet sikkerhed (sikker by + omtrentlig kirke) → tegnet er udfyldt, arket siger usikkerheden pr. sted (Task 1).
- Bruger i udlandet → »Ingen steder fra Aarbogen inden for 50 km« + »Vis Danmark« (Task 1, Task 8).
- Kun omtrentlig placering (iOS »Præcis« fra) → ingen retning, afstand rundet »ca. 5 km« (Task 1, Task 6).

---

### Task 1: Rene kortselektorer

**Files:**
- Create: `mobile/src/data/kort.ts`
- Test: `mobile/src/data/__tests__/kort.test.ts`

**Interfaces:**
- Consumes: `GeoPoint` (`packages/core/src/types.ts`), `Model`, `Aux` (`aux.ownersByEstate: Record<string, OwnerRef[]>`),
  `distanceKm` (`@daa/core`), `byggEjerraekke` (`@daa/core`), `ejerRelationer`/`ejerTekst` (`mobile/src/data/besiddelser.ts`).
- Produces:
  ```ts
  export type KortSted = { noegle: string; lat: number; lon: number; navn: string; slags: 'gods' | 'sted';
    antal: number; omtrentlig: 'alle' | 'nogle' | 'ingen' };
  export type Kompas = 'N' | 'NØ' | 'Ø' | 'SØ' | 'S' | 'SV' | 'V' | 'NV';
  export function stedsnoegle(p: { lat: number; lon: number }): string;            // 5 decimaler, `${lat},${lon}`
  export function grupperKortSteder(points: GeoPoint[], model: Model): KortSted[];
  export function kompas(fra: LatLon, til: LatLon): Kompas;
  export function afstandTekst(km: number, noejagtighedM: number | null): string;  // »2,4 km«, »350 m«, »ca. 5 km«
  export type NaerSted = { sted: KortSted; km: number; retning: Kompas | null };
  export function iNaerheden(steder: KortSted[], her: LatLon & { noejagtighedM: number | null },
    opts?: { radiusKm?: number; max?: number }): NaerSted[];                       // 50 km, 20
  export function stederIUdsnit(steder: KortSted[], bbox: [number, number, number, number], max?: number):
    { steder: KortSted[]; flere: boolean };                                         // flest personer først, 20
  export type StedGruppe = { art: 'gods'; estateId: string; navn: string; omtrentligTekst: string | null;
      ejere: Ejerraekke; ejerTekst: string } | { art: 'sted'; placeId: string; navn: string; omtrentligTekst: string | null };
  export type BegivenhedLinje = { personId: string; navn: string; begivenheder: { kind: GeoKind; aar: number | null;
    partnere?: { id: string; navn: string }[] }[] };
  export type StedIndhold = { overskrift: string; ogsaa: string[]; slags: 'gods' | 'sted'; antalPersoner: number;
    grupper: StedGruppe[]; begivenheder: BegivenhedLinje[]; omtrentlig: 'alle' | 'nogle' | 'ingen' };
  export function stedetsIndhold(noegle: string, points: GeoPoint[], model: Model, aux: Aux): StedIndhold | null;
  ```

- [ ] **Step 1: Fejlende tests** (opdigtede punkter; én `describe` pr. funktion). Påstande, der skal stå:
  - `grupperKortSteder`: to punkter med samme koordinat (efter 5 decimaler) → ét `KortSted`; et gods (`kind:'estate'`)
    + et sogns fødsel på samme koordinat → `slags:'gods'`, `navn` = godsets; to steder uden gods → navnet med flest
    punkter; stedtypen `'gods'` uden `kind:'estate'` → `slags:'sted'`; `omtrentlig` = `'alle'` kun når alle punkter er
    omtrentlige, `'nogle'` ved blanding; `antal` tæller distinkte synlige personer + godser.
  - Vielse med én partner udenfor `model.byId` → partneren tælles ikke og nævnes ikke.
  - `kompas({lat:55,lon:10},{lat:56,lon:10})` → `'N'`; `({lat:55,lon:10},{lat:54.9,lon:9.9})` → `'SV'`.
  - `afstandTekst(2.43, 20)` → `'2,4 km'`; `afstandTekst(0.35, 20)` → `'350 m'`; `afstandTekst(4.7, 3000)` → `'ca. 5 km'`.
  - `iNaerheden`: sted 60 km væk udelades; 25 steder inden for 50 km → 20, nærmest først; `noejagtighedM > 1000` →
    `retning: null`.
  - `stederIUdsnit`: 25 steder i udsnittet → 20 og `flere: true`, sorteret efter `antal` faldende.
  - `stedetsIndhold`: gods → `grupper[0].art === 'gods'`, `ejerTekst` `'4 ejere i Aarbogen'`; begivenheder grupperet
    pr. person (én linje med født + død); en dåb uden år står uden år og sorteres efter personens fødselsår; et lånt
    punkt → `omtrentligTekst: 'Omtrentlig placering — ved Sogn X'`; omtrentlig uden lån → `'Omtrentlig placering'`;
    to stednavne → `ogsaa` rummer det andet; ukendt nøgle → `null`.
- [ ] **Step 2:** `npm run test -w mobile -- kort.test` → FAIL.
- [ ] **Step 3: Implementér** i `mobile/src/data/kort.ts`. Kompas: kurs (bearing) i grader → 8 sektorer à 45°,
  centreret på N. Afstand: `< 1 km` → meter afrundet til 10; ellers én decimal med komma; ved
  `noejagtighedM > 1000` → `ca. ${Math.round(km)} km`. Ejere: `byggEjerraekke(ejerRelationer(aux.ownersByEstate[id] ?? []), model)`.
- [ ] **Step 4:** PASS + fuld verifikation.
- [ ] **Step 5: Commit** `feat(mobil): rene kortselektorer — steder, nærhed og stedets indhold`.

### Task 2: `useKortData()` og identitetsskift

**Files:**
- Create: `mobile/src/data/useKortData.ts`
- Test: `mobile/src/data/__tests__/useKortData.test.tsx`

**Interfaces:**
- Consumes: Task 1; `useStore` (`geo`, `model`, `aux`, `geoLoading`, `geoLoaded`, `geoFejl` fra Task 3).
- Produces:
  ```ts
  export type KortStatus = 'henter' | 'klar' | 'fejl' | 'offline';
  export function useKortData(): { status: KortStatus; steder: KortSted[];
    indhold: (noegle: string) => StedIndhold | null; genhent: () => void };
  export function useValgtSted(steder: KortSted[]): [string | null, (n: string | null) => void];
  ```
  `useValgtSted` rydder valget, når nøglen ikke længere findes i `steder` (dækker både filter og identitetsskift).
  `status === 'offline'` når `source !== 'live'`.

- [ ] **Step 1: Fejlende tests:** (a) store med et sted, der rummer en levende person; vælg det; skift store til
  `geo: EMPTY_GEO` (som `saetAuth` gør ved logud) → valget er `null`, `steder` tom; (b) `source: 'seed'` → `'offline'`;
  (c) `geoFejl: true` → `'fejl'`.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér med `useMemo` over store-felterne. **Step 4:** PASS + fuld verifikation.
- [ ] **Step 5: Commit** `feat(mobil): kortdata bag useKortData, valg ryddes ved identitetsskift`.

### Task 3: Geo-fejl kan prøves igen

**Files:**
- Modify: `mobile/src/store/useStore.ts:171-177,445-466`
- Test: `mobile/src/store/__tests__/useStore.load.test.ts`

**Interfaces:**
- Produces: `geoFejl: boolean` i `State`; `genhentGeo: () => Promise<void>` (nulstiller `geoLoaded`/`geoFejl` og kalder
  `loadGeo`). `loadGeo`'s catch sætter `geoFejl: true` (stadig `geoLoaded: true`); succes sætter `geoFejl: false`.
  `saetAuth`/`load` nulstiller `geoFejl`.

- [ ] **Step 1: Fejlende test:** `stashedLoadGeo` kaster → `geoFejl === true`; derefter lykkes → `genhentGeo()` giver
  `geo` med punkter og `geoFejl === false`; en forældet generation rører ikke `geoFejl`.
- [ ] **Step 2–4:** FAIL → implementér → PASS + fuld verifikation.
- [ ] **Step 5: Commit** `feat(mobil): kortets hentning kan prøves igen efter fejl`.

### Task 4: `DaaKort` og protokollen

**Files:**
- Create: `mobile/src/components/kort/daaKortProtokol.ts`, `mobile/src/components/kort/daaKortHtml.ts`,
  `mobile/src/components/kort/DaaKort.tsx`
- Test: `mobile/src/components/__tests__/daaKortProtokol.test.ts`, `mobile/src/components/__tests__/daaKortHtml.test.ts`

**Interfaces:**
- Consumes: `KortSted` (Task 1); `daaKortStil`, `protomapsKilde`, `KORT_SKRIFTER` (`@daa/map-style`); `KORT_ORIGIN`,
  `skalAabnesEksternt` fra `geoMapHtml.ts` (genbrug, ikke kopi). Træmønstrets registrering trækkes ud af
  `geoMapHtml.ts` til en eksporteret `traeRegistreringJs(): string`, som begge HTML-byggere bruger — så følger
  træ-PR'en (`2026-12-05-kort-traer-zoom.md`) med uanset hvilken PR, der merges først.
- Produces:
  ```ts
  // daaKortProtokol.ts
  export type TilKort =
    | { t: 'steder'; v: number; steder: KortSted[] } | { t: 'valgt'; noegle: string | null }
    | { t: 'placering'; her: { lat: number; lon: number; noejagtighedM: number | null } | null }
    | { t: 'padding'; bund: number } | { t: 'flyvTil'; lat: number; lon: number; zoom?: number }
    | { t: 'visUdsnit'; bbox: [number, number, number, number] } | { t: 'gendan'; center: [number, number]; zoom: number };
  export type FraKort =
    | { t: 'klar' } | { t: 'stedTryk'; noegle: string } | { t: 'klyngeTryk'; noegler: string[] }
    | { t: 'udsnit'; bbox: [number, number, number, number]; center: [number, number]; zoom: number };
  export function laesFraKort(data: string): FraKort | null;   // validerer; ukendt/ugyldigt → null
  export function kodTilKort(b: TilKort): string;
  export const DANMARK_BBOX: [number, number, number, number] = [8.0, 54.5, 15.2, 57.8];
  export const KLYNGE_LOFT_ZOOM = 15;
  // daaKortHtml.ts
  export function daaKortHtml(noegle?: string): string;          // ingen data bagt ind
  // DaaKort.tsx
  export type DaaKortRef = { flyvTil(lat: number, lon: number, zoom?: number): void; visUdsnit(steder: KortSted[]): void };
  export const DaaKort: React.ForwardRefExoticComponent<{ steder: KortSted[]; valgt: string | null;
    minPlacering: { lat: number; lon: number; noejagtighedM: number | null } | null; bundPadding: number;
    onStedTryk(noegle: string): void; onKlyngeTryk(noegler: string[]): void;
    onUdsnitAendret(bbox: [number, number, number, number], zoom: number): void } & React.RefAttributes<DaaKortRef>>;
  ```

- [ ] **Step 1: Fejlende tests:**
  - `laesFraKort` accepterer de fire typer og afviser ugyldig JSON, ukendt `t`, `stedTryk` uden streng-`noegle`.
  - `daaKortHtml('k')`: indeholder ikke `fitBounds` over punkter; starter i `DANMARK_BBOX`; sender `{"t":"klar"}`
    efter `load`; bruger `traeRegistreringJs()`; indeholder lagene for gods (bordeaux), sted (blæk `Colors.ink`), hult (`omtrentlig === 'alle'`), valgt
    (radius 1,3×, navn som symbol), antal ved siden af tegnet; `clusterMaxZoom` 14 og klyngetryk, der over
    `KLYNGE_LOFT_ZOOM` sender `klyngeTryk` via `getClusterLeaves`; `udsnit` neddroslet (≥ 250 ms); `flyTo`/`easeTo`
    med `duration` ≤ 800; SRI-script som `geoMapHtml.ts`. `geoMapHtml`-testene er uændret grønne.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: Implementér.**
  - HTML: ét GeoJSON-source `steder` (klynger som i dag), opdateres med `setData` ved `steder`-besked; beskeder med
    lavere `v` end den sidste ignoreres. Trykmål: `queryRenderedFeatures` i et 22 px-felt om fingeren.
  - `DaaKort.tsx`: holder beskeder tilbage til `klar`; sender derefter fuld tilstand (steder, valgt, placering, padding,
    `gendan` hvis appen kender centrum/zoom). Husker sidste `udsnit` i en ref. `onContentProcessDidTerminate` (iOS) og
    `onRenderProcessGone` (Android) → `reload()` og fuld gensendelse efter næste `klar`. `bundPadding` sendes kun, når
    værdien har ligget fast i 150 ms.
- [ ] **Step 4:** PASS + fuld verifikation.
- [ ] **Step 5: Commit** `feat(mobil): DaaKort — kortet bag en fast besked-protokol`.

### Task 5: Arket i tre højder

**Files:**
- Create: `mobile/src/components/kort/KortArk.tsx`
- Test: `mobile/src/components/__tests__/KortArk.test.tsx`

**Interfaces:**
- Produces:
  ```ts
  export type ArkHoejde = 'lille' | 'halv' | 'hel';
  export function KortArk(props: { hoejde: ArkHoejde; onHoejde(h: ArkHoejde): void;
    onFastHoejdePx(px: number): void; onTilbage(): boolean; children: React.ReactNode }): JSX.Element;
  ```
  `lille` = 150 pt over fanebjælken, `halv` = 50 % af skærmen, `hel` = skærm minus statuslinje. Aldrig lukket.

- [ ] **Step 1: Fejlende tests:** tryk på håndtaget går `lille → halv → hel → lille`; håndtaget har
  `accessibilityActions` `increment`/`decrement` og `accessibilityValue` med højdens navn; Androids tilbage
  (`BackHandler`) kalder `onTilbage` først og folder til `lille`, hvis den returnerer `false` og højden ikke er `lille`.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3:** Prøv `@gorhom/bottom-sheet` 5.x (`npx expo install @gorhom/bottom-sheet`); virker det ikke med
  reanimated 4.3 i jest og på enhed, byg arket på `Gesture.Pan` + `useSharedValue`/`withSpring`. Træk kun på håndtag og
  arkets flade (kortet panorerer ikke under arket). Udseende: `Colors.surfaceRaised`, `Radius` og håndtag som `SlaegtArk`.
- [ ] **Step 4:** PASS + fuld verifikation.
- [ ] **Step 5: Commit** `feat(mobil): kortets ark i tre højder, også uden gestus`.

### Task 6: Min placering

**Files:**
- Modify: `mobile/package.json` (via `npx expo install expo-location`), `mobile/app.json` (plugin)
- Create: `mobile/src/hooks/useMinPlacering.ts`
- Test: `mobile/src/hooks/__tests__/useMinPlacering.test.ts`

**Interfaces:**
- Produces:
  ```ts
  export type Placering =
    | { tilstand: 'ukendt' } | { tilstand: 'spoerger' } | { tilstand: 'afvist' } | { tilstand: 'slaaetFra' }
    | { tilstand: 'ingenPosition' } | { tilstand: 'klar'; lat: number; lon: number; noejagtighedM: number | null; omtrentlig: boolean };
  export function useMinPlacering(): { placering: Placering; find(): Promise<void>; harTilladelse: boolean };
  ```
  `find()` beder om »mens appen er i brug«-tilladelse, kun når den kaldes. `omtrentlig` = iOS `accuracy: 'reduced'`,
  Android `coarse`, eller `noejagtighedM > 1000`. Tidsgrænse 10 s → `ingenPosition`. `harTilladelse` læses uden at
  spørge (til start-zoom).

- [ ] **Step 1: Fejlende tests** (mock `expo-location`): afvist → `'afvist'`; tjenester fra → `'slaaetFra'`; ingen svar
  inden 10 s (fake timers) → `'ingenPosition'`; reduceret nøjagtighed → `omtrentlig: true`; hooken spørger ikke ved mount.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3:** Implementér; `app.json` plugin:
  `["expo-location", { "locationWhenInUsePermission": "<tilladelsesteksten fra Global Constraints>" }]`.
  Kør `npx expo prebuild -p ios --no-install` i en midlertidig kopi eller tjek den genererede `Info.plist`/manifest
  for, at kun »when in use« og ingen baggrundstilladelse kommer med; notér resultatet i PR'en.
- [ ] **Step 4:** PASS + fuld verifikation.
- [ ] **Step 5: Commit** `feat(mobil): min placering med alle tilstande, kun når brugeren beder om den`.

### Task 7: Vis vej

**Files:**
- Create: `mobile/src/data/visVej.ts`, `mobile/src/components/kort/VisVejKnap.tsx`
- Test: `mobile/src/data/__tests__/visVej.test.ts`

**Interfaces:**
- Produces:
  ```ts
  export type VisVejValg = { etiket: 'Apple Maps' | 'Google Maps' | 'Kortapp'; url: string };
  export function visVejValg(sted: { lat: number; lon: number; navn: string }, platform: 'ios' | 'android'): VisVejValg[];
  export function VisVejKnap(props: { sted: KortSted }): JSX.Element;
  ```
- [ ] **Step 1: Fejlende tests:** iOS → to valg med `https://maps.apple.com/?daddr=55.12345,10.5` og
  `https://www.google.com/maps/dir/?api=1&destination=55.12345,10.5`; Android → ét valg
  `geo:55.12345,10.5?q=55.12345,10.5(Pederstrup)` med navnet URL-kodet; koordinater med punktum uanset locale.
- [ ] **Step 2–4:** FAIL → implementér (knappen: `ActionSheetIOS` på iOS; på Android åbnes `geo:` direkte; ved
  `omtrentlig !== 'ingen'` først `Alert` med »Placeringen er omtrentlig. Vis vej alligevel?«) → PASS.
- [ ] **Step 5: Commit** `feat(mobil): vis vej til et sted i Apple Maps eller Google Maps`.

### Task 8: Kortskærmen samlet

**Files:**
- Modify: `mobile/src/components/KortSkaerm.tsx` (omskrives), `mobile/src/app/(tabs)/kort-her.tsx`,
  `mobile/src/app/(tabs)/(slaegter)/slaegt/[slug]/besiddelser.tsx`
- Create: `mobile/src/components/kort/StedIndholdVisning.tsx`, `mobile/src/components/kort/KortKnapper.tsx`
- Test: `mobile/src/navigation/__tests__/kortskaerm.test.tsx`

**Interfaces:**
- Consumes: Task 1–7. `KortSkaerm({ fane?: boolean })` beholder sin signatur; `fane={false}` (slægtens kort) viser ikke
  »I nærheden« som udgangspunkt, men »Steder i udsnittet«.

- [ ] **Step 1: Fejlende tests** (mock `DaaKort` til en test-dobbelt, der eksponerer sine props):
  - Uden valg og uden placering: arket viser »Vis steder nær mig« og »Steder i udsnittet«.
  - Placering 200 km fra alle opdigtede steder → »Ingen steder fra Aarbogen inden for 50 km« + »Vis Danmark«.
  - `onStedTryk(n)` → arket på `halv` med stedets overskrift, »N ejere i Aarbogen« og begivenheder; × → udgangspunkt.
  - `onKlyngeTryk([a,b])` → arket viser en liste med de to steder.
  - Redaktør logger ud (store → `EMPTY_GEO`) med et valgt sted med en levende person → personens navn findes ikke længere.
  - `status 'henter'` → »Henter steder…« og kortet er monteret; `'fejl'` → »Kunne ikke hente steder« + »Prøv igen«
    kalder `genhent`; `'offline'` → »Kortet kræver internet«.
  - Topbjælke: knapperne »Åbn menu«, »Bogmærker« og »Min placering« findes (accessibilityLabel).
  - Start: `harTilladelse` + placering i Danmark → `flyvTil(lat, lon, 11)`; ellers `visUdsnit` over `DANMARK_BBOX`.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: Implementér.** Kortet fylder skærmen (under statuslinjen); `KortKnapper` svæver (☰ via `AabnMenu`,
  bogmærke → `/min-side/bogmaerker` med antal som i `TabTopBar`, »Min placering« → `find()` + `flyvTil`). Arkets
  indhold efter tilstand (spec'ens »Arkets tilstande« 1–2 og »Stedets indhold«; lister virtualiseret med `FlatList`).
  `bundPadding` = `onFastHoejdePx`. `onTilbage`: valgt sted ryddes først (returnerer `true`). Hel højde for et valgt
  sted viser »Andre steder inden for 10 km« (`iNaerheden(steder, sted, { radiusKm: 10 })` uden stedet selv). Tryk på person → `/person/<id>`; »Åbn godset« → `/besiddelse/<id>`.
- [ ] **Step 4:** PASS + fuld verifikation.
- [ ] **Step 5: Commit** `feat(mobil): kortet i fuld skærm med ark, nærhed og steder`.

### Task 9: PR og telefontest

- [ ] Push `feat/mobil-kort-ark`; draft-PR `[MERGE IKKE – afventer telefontest] feat(mobil): kortet i fuld skærm med ark (kort PR 1)`
  efter skabelonen, med »mobil:«-linje, kendte rester og resultatet af tilladelsestjekket (Task 6).
- [ ] Opus-slutkontrol af hele grenen; ret fund; derefter telefonbyg (`zsh ~/.private/daa/telefon-build.sh`).
- [ ] Projektejerens telefontest: fuld skærm, ark (træk og tryk), tryk på sted/klynge, »I nærheden«, »Min placering«
  (sig ja/nej til tilladelsen), »Vis vej«, start-zoom, baggrundsfarven.

# Web-kort: filtre på kortet og fuld skærm — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Slægtens kort på web får linje-, periode- og lagvælgerne som sammenfoldede knapper inde i kortet og en knap til fuld skærm, hvor filtrene følger med.

**Architecture:** `GeoMap` får en plads til filtre (`filtre`), en styring af »én ting åben« mod stedboksen (`filtreAabne`/`onLukFiltre`), en tomtekst inde på kortet (`tomTekst`) og MapLibres `FullscreenControl` (`fuldSkaerm`). En ny kontrolleret komponent `KortFiltre` tegner de tre knapper og folder de eksisterende `LagVaelger`/`PeriodeVaelger`/linjeknapper ud. `OverviewMapView` ejer tilstanden og giver `KortFiltre` til `GeoMap`.

**Tech Stack:** React 19 + TypeScript, Vite, MapLibre GL 5.24, vitest + Testing Library (jsdom).

**Spec:** `docs/superpowers/specs/2026-12-17-kort-filtre-paa-kortet-og-fuld-skaerm-design.md`

## Global Constraints

- Gren: `feat/kort-filtre-fuld-skaerm` fra `origin/main`, **efter** merge af PR #720 (det midlertidige zoomtal er da væk).
- Kun `web/`. Ingen database, ingen nye eksterne kilder (CSP i `web/vercel.json` uændret).
- Knaptekster ordret: »Hele slægten«, »Linje X« (reserve), »Periode«, »1700–1750« (`${fra}–${til}`, tankestreg), »Lag«, »Lag · 4 af 5« (`Lag · ${valgte} af ${KORT_LAG.length}`).
- Periode-✕ sætter `periode = null` **og** `visUdenAar = true`. Linje-✕ sætter `linje = null`.
- Udfoldningen ligger i kortets ramme (ingen portal). Filterpladsen i `GeoMap` strækker sig til rammens bund (`top:12; bottom:12`, `display:flex; flexDirection:column`), og `KortFiltre` er en flex-kolonne (`maxHeight:'100%'; minHeight:0`), hvor udfoldningen har `maxWidth: 320`, `minHeight: 0`, `overflowY: 'auto'`. (En procenthøjde på udfoldningen alene virker ikke: dens containing block ville kun være knaprækken.)
- Knaprækken holder `paddingRight: 52` fri til zoomknapperne og bryder over flere linjer (`flexWrap: 'wrap'`).
- Kartouche: med filtre `top: 64px`; skjult når rammen er smallere end 560 px (CSS container query på rammen).
- Fuld skærm: `new maplibregl.FullscreenControl({ container: rammen })` øverst til højre; MapLibres CSS-udgave på iPhone beholdes. I fuld skærm: ingen `borderRadius` og ingen kant på rammen.
- Testkommando web: `VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npm run test -w daa-folgesvend-web -- <fil>`; typetjek: `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`.
- Testdata opdigtede (repoet er offentligt). Ingen Claude-attribution i commits. Én kommando pr. Bash-kald; `git add` og `git commit` hver for sig.

## Review Focus

1. Tryk på et segl eller en klynge, mens en vælger er åben → kun vælgeren lukker; ingen boks, ingen navigation til person/gods, ingen klyngezoom (Task 1).
2. Filtre, der giver 0 steder → kortet bliver stående med »Ingen steder …« inde på kortet, og knapperne står stadig (Task 1 + 4).
3. Skift af slægt med en linje valgt → filtrene nulstilles, knappen viser aldrig en linje fra en anden slægt (Task 4: `key={slug}` tjekkes i task-review og som øjemål på preview — en test kræver hele `Folgesvend`; ukendt linje giver reserveteksten »Linje X«, testet i Task 3).
4. Ingen punkter med årstal → periodeknappen vises ikke (Task 3).
5. Kortet skifter størrelse (fuld skærm, vindue) med stedboksen åben → boksen lukker (Task 2).

---

### Task 1: GeoMap — filterplads, »én ting åben«, tomtekst, kartouche

**Files:**
- Modify: `web/src/components/GeoMap.tsx` (props ved linje ~113-131; klikhåndtering ~181-213; ramme og overlays ~300-335)
- Modify: `web/src/components/KortPynt.tsx` (ny prop `underFiltre?: boolean` → klassen `kartouche-under-filtre` på `.kartouche`, linje ~9)
- Modify: `web/src/components/kortPynt.css`
- Test: `web/src/components/__tests__/GeoMap.test.tsx`

**Interfaces:**
- Produces (nye valgfri props på `GeoMap`):
  - `filtre?: ReactNode` — tegnes i rammen i en `<div data-testid="kort-filtre">` (`position:absolute; left:12; top:12; bottom:12; right:0; zIndex:3; paddingRight:52; display:'flex'; flexDirection:'column'; pointerEvents:'none'`, med `pointerEvents:'auto'` på børnene), under stedboksen (zIndex 4).
  - `filtreAabne?: boolean` og `onLukFiltre?: () => void` — mens `filtreAabne` er sand, kalder ethvert kortklik (segl, klynge, tomt kort) `onLukFiltre()` og gør intet andet. Når `filtreAabne` skifter til sand, lukkes stedboksen. Det rigtige kort kalder `onLukFiltre` to gange ved klik på et segl (laghandler + generel handler); det er harmløst og skal ikke fanges. Fokus flyttes bevidst ikke ved kortklik (kun ved Escape, Task 3).
  - `tomTekst?: string` — vises som tekst inde på kortet (`data-testid="kort-tom"`, centreret, papirbaggrund), når sat.
  - Rammen får `className="kort-ramme"`; `KortPynt` får `underFiltre={filtre != null}`.
  - (Ingen `onBoksAabnet`: stedboksen åbner kun ved klik, og klik med åbne filtre åbner intet, så »én ting åben« er opfyldt af `filtreAabne` alene.)

- [ ] **Step 1: Udvid testhjælperen og skriv de fejlende tests** i `GeoMap.test.tsx`. `monter`'s `opts` (linje ~33-75) får `ekstra?: Partial<ComponentProps<typeof GeoMap>>`, som spredes ind i props både ved første gengivelse og ved `traek`/genggengivelse. Brug den `onVaelgPerson`, som `monter` selv returnerer.
  - `'filtre tegnes inde i rammen'`: `monter([SIKKER], { ekstra: { filtre: <button>Hele slægten</button> } })` → `within(screen.getByTestId('kort-filtre')).getByRole('button', { name: 'Hele slægten' })` findes.
  - `'klik på et segl med åbne filtre lukker kun filtrene'`: `onLukFiltre = vi.fn()`; `ekstra: { filtreAabne: true, onLukFiltre }`; udløs laghandlerens klik på et sted med én person → `onLukFiltre` kaldt, returneret `onVaelgPerson` ikke kaldt, ingen boks.
  - `'klik på tomt kort med åbne filtre lukker filtrene'`: samme for den generelle klikhandler.
  - `'boksen lukker, når filtrene åbner'`: åbn boks (sted med to personer); gengiv igen med `ekstra: { filtreAabne: true }` → boksen er væk.
  - `'tomt kort: ingen fejl og tomTekst vises inde på kortet'`: `monter([], { ekstra: { tomTekst: 'Ingen steder med de valgte lag.' } })` → `screen.getByTestId('kort-tom').textContent` er teksten, og der kastes intet (udsnittet tilpasses allerede ikke uden steder, `GeoMap.tsx:~282`).
  - `'kartouchen rykker ned under filtrene'`: med `pynt: { kartouche: 'Slægtens Kort' }` og `filtre` → elementet med klassen `kartouche` har også `kartouche-under-filtre`; uden `filtre` har det ikke.
- [ ] **Step 2: Kør** `…npm run test -w daa-folgesvend-web -- GeoMap` → de nye tests fejler.
- [ ] **Step 3: Implementér** i `GeoMap.tsx` og `KortPynt.tsx`. Klikhåndteringen er registreret én gang; læs `filtreAabne`/`onLukFiltre` gennem den eksisterende `callbacksRef` (opdateres i den eksisterende effect). I `map.on('click', KLIKLAG, …)` og den generelle `map.on('click', …)`: hvis filtrene er åbne → `onLukFiltre()` og `return` først. En effect på `filtreAabne` kalder `setAaben(null)`.
- [ ] **Step 4: CSS** i `kortPynt.css`: `.kort-ramme { container-type: inline-size; }`, `.kartouche.kartouche-under-filtre { top: 64px; }`, `@container (max-width: 559px) { .kartouche.kartouche-under-filtre { display: none; } }`.
- [ ] **Step 5: Kør** GeoMap-testene og typetjek → grønne, 0 fejl.
- [ ] **Step 6: Commit**
```bash
git add web/src/components/GeoMap.tsx web/src/components/KortPynt.tsx web/src/components/kortPynt.css web/src/components/__tests__/GeoMap.test.tsx
git commit -m "feat(web): kortet får plads til filtre, én ting åben ad gangen og tomtekst"
```

### Task 2: GeoMap — fuld skærm

**Files:**
- Modify: `web/src/components/GeoMap.tsx`
- Modify: `web/src/test/setup.ts` (maplibre-mock ~linje 48-65)
- Modify: `web/src/components/MapLightbox.tsx:73`
- Test: `web/src/components/__tests__/GeoMap.test.tsx`, `web/src/components/__tests__/MapLightbox.test.tsx`

**Interfaces:**
- Consumes: Task 1's `className="kort-ramme"` og `monter`'s `ekstra`.
- Produces: `GeoMap`-prop `fuldSkaerm?: boolean` (kun virksom i `mode="explorer"`).

- [ ] **Step 1: Mock** i `setup.ts`: `class FakeFullscreenControl { constructor(public options?: { container?: HTMLElement }) { FakeFullscreenControl.sidste = this; } static sidste: FakeFullscreenControl | null = null; on() { return this; } }` og eksportér den i mockens `default`. (Bevar eksisterende tests grønne.)
- [ ] **Step 2: Skriv fejlende tests:**
  - `'fuldSkaerm tilføjer FullscreenControl med rammen som container'`: monter med `ekstra: { fuldSkaerm: true }` (Task 1's hjælper) → `FakeFullscreenControl.sidste?.options?.container` er elementet med klassen `kort-ramme`; kortets `addControl` kaldt med den og `'top-right'`.
  - `'uden fuldSkaerm og i minikortet ingen FullscreenControl'`.
  - `'boksen lukker, når kortet skifter størrelse'`: åbn boks; `udloesKort('resize')` (`monter` fanger alle `map.on`) → boksen er væk.
  - I MapLightbox-testen: `geoMap`-mocken kaldt med `fuldSkaerm: true`.
- [ ] **Step 3: Kør** → fejler.
- [ ] **Step 4: Implementér:** efter `NavigationControl` i `mode === 'explorer' && fuldSkaerm`: `map.addControl(new maplibregl.FullscreenControl({ container: rammeRef.current! }), 'top-right')`. Lyt på kontrollens `fullscreenstart`/`fullscreenend` og sæt en `fuld`-tilstand, der fjerner `borderRadius` og `border` på rammen. `map.on('resize', () => setAaben(null))`.
- [ ] **Step 5:** `MapLightbox.tsx:73` får `fuldSkaerm`.
- [ ] **Step 6: Kør** GeoMap- og MapLightbox-testene + typetjek → grønne.
- [ ] **Step 7: Commit**
```bash
git add web/src/components/GeoMap.tsx web/src/test/setup.ts web/src/components/MapLightbox.tsx web/src/components/__tests__/GeoMap.test.tsx web/src/components/__tests__/MapLightbox.test.tsx
git commit -m "feat(web): knap til fuld skærm på det store kort og i lysboksen"
```

### Task 3: KortFiltre — tre knapper, der folder ud

**Files:**
- Create: `web/src/components/KortFiltre.tsx`
- Modify: `web/src/components/PeriodeVaelger.tsx:29-30` (udtræk `export function harAarstal(spaend: AarSpaend[]): boolean` = »mindst én fra/til ≠ null«, brugt både her og i `KortFiltre`)
- Test: `web/src/components/__tests__/KortFiltre.test.tsx`

**Interfaces:**
- Consumes: `LagVaelger` (`valgte`, `lagtal`, `onValgte`), `PeriodeVaelger` (`spaend`, `periode`, `onPeriode`, `udenAar`, `visUdenAar`, `onVisUdenAar`) og `harAarstal`, `kortChipStil`.
- Produces (ingen eksplicit returtype; React 19 har ikke det globale `JSX`):
```ts
export type FilterNavn = 'linje' | 'periode' | 'lag';
export function KortFiltre(props: {
  aaben: FilterNavn | null; onAaben: (navn: FilterNavn | null) => void;
  linjer: { linje: string; navn: string | null }[]; linje: string | null; onLinje: (linje: string | null) => void;
  spaend: AarSpaend[]; periode: Periode | null; onPeriode: (p: Periode | null) => void;
  udenAar: number; visUdenAar: boolean; onVisUdenAar: (vis: boolean) => void;
  lag: readonly KortLag[]; lagtal: Record<KortLag, number>; onLag: (lag: KortLag[]) => void;
})
```
- Knapperne er `<button type="button" aria-expanded aria-controls>`; udfoldningen er `<div role="dialog" aria-label="Linje|Periode|Lag">` lige under knappen, i rammen.

- [ ] **Step 1: Skriv fejlende tests** (opdigtede linjer »Nordlinjen«/»Sydlinjen«, år 1700/1750):
  - `'knapperne viser aktuelt valg'`: `linje: null` → knap »Hele slægten«; `linje: 'I'` → »Nordlinjen« + knap »Fjern linjefilter«; ukendt linje `'IX'` → »Linje IX«; `periode: {fra:1700,til:1750}` → »1700–1750«; `periode: null` → »Periode«; alle lag → »Lag«; 4 lag → »Lag · 4 af 5«.
  - `'et tryk åbner kun den ene vælger'`: klik »Lag« → `onAaben('lag')`; med `aaben: 'lag'` findes `getByRole('dialog', { name: 'Lag' })` og ikke de andre; klik »Lag« igen → `onAaben(null)`.
  - `'linjevalg lukker'`: `aaben: 'linje'`, klik »Sydlinjen« → `onLinje('II')` og `onAaben(null)`.
  - `'periode-✕ fjerner perioden og slår uden årstal til'`: klik »Fjern periodefilter« → `onPeriode(null)` og `onVisUdenAar(true)`.
  - `'Escape lukker og giver fokus tilbage til knappen'`: `aaben: 'periode'`, `keyDown(Escape)` på dialogen → `onAaben(null)`; efter rerender med `aaben: null` har knappen »Periode« fokus.
  - `'periodeknappen vises ikke uden årstal'`: `spaend: []` og `spaend: [{ fra: null, til: null, omtrentlig: false, relationId: null }]` → ingen knap »Periode« (samme regel som `PeriodeVaelger` via `harAarstal`).
- [ ] **Step 2: Kør** `…-- KortFiltre` → fejler (filen findes ikke).
- [ ] **Step 3: Implementér** `KortFiltre.tsx`. Styles fra Global Constraints (udfoldningens største bredde/højde og rulning). Ingen portal.
- [ ] **Step 4: Kør** testen + typetjek → grønne.
- [ ] **Step 5: Commit**
```bash
git add web/src/components/KortFiltre.tsx web/src/components/PeriodeVaelger.tsx web/src/components/__tests__/KortFiltre.test.tsx
git commit -m "feat(web): KortFiltre — linje, periode og lag som knapper, der folder ud"
```

### Task 4: OverviewMapView — filtrene ind på kortet

**Files:**
- Modify: `web/src/components/OverviewMapView.tsx`
- Modify: `web/src/Folgesvend.tsx:810` (`key={slug}` på `OverviewMapView`)
- Test: `web/src/components/__tests__/OverviewMapView.test.tsx`

**Interfaces:**
- Consumes: Task 1 (`filtre`, `filtreAabne`, `onLukFiltre`, `tomTekst`), Task 2 (`fuldSkaerm`), Task 3 (`KortFiltre`, `FilterNavn`).

- [ ] **Step 1: Ret testens GeoMap-mock**, så den tegner `props.filtre` og `props.tomTekst` (fx `(props) => { geoMap(props); return <div>{props.filtre}{props.tomTekst}</div>; }`). **Alle 7 eksisterende tests** i filen bruger vælgerne direkte og bliver røde: åbn den relevante vælger først (»Periode« → combobox »Til«/»Fra«; »Hele slægten« → »Nordlinjen«; lag-knappen findes med `name: /^Lag/`, fordi den hedder »Lag · 4 af 5«, når et lag er slået fra), og find tomteksterne (linje ~84 og ~138) gennem mockens output.
- [ ] **Step 2: Skriv fejlende tests:**
  - `'vælgerne står inde i kortet og ikke over det'`: knappen »Hele slægten« findes inden i GeoMap-mockens output; `LagVaelger`-gruppen (`role="group" name="Lag"`) findes først efter klik på »Lag«.
  - `'tomt filterresultat beholder kortet og filtrene'`: vælg en periode uden punkter → `geoMap` kaldt med `points` og `tomTekst` = »Ingen steder kortlagt i den valgte periode.«, og knappen »1700–1750« (eller valgt periode) findes stadig.
  - `'GeoMap får fuldSkaerm'`: `geoMap.mock.lastCall[0].fuldSkaerm === true`.
  - `'filtrene åbne/lukket følger GeoMap'`: klik »Lag« → `geoMap.mock.lastCall[0].filtreAabne === true`; kald `lastCall[0].onLukFiltre()` → `filtreAabne === false`.
- [ ] **Step 3: Kør** `…-- OverviewMapView` → fejler.
- [ ] **Step 4: Implementér:** fjern vælgerrækken over kortet; behold overskrift og tællertekst over kortet. Ny tilstand `aaben: FilterNavn | null`. Giv `GeoMap` `filtre={<KortFiltre …/>}`, `filtreAabne={aaben !== null}`, `onLukFiltre={() => setAaben(null)}`, `fuldSkaerm`, og `tomTekst` (de to eksisterende tomtekster, uændret ordlyd) når `antal === 0`. `GeoMap` vises altid, når data er indlæst (`MapFallback` under indlæsning som i dag). I `Folgesvend.tsx:810`: `key={slug}`.
- [ ] **Step 5: Kør** OverviewMapView-, GeoMap- og KortFiltre-testene, hele web-suiten (`…npm run test -w daa-folgesvend-web -- --silent --reporter=dot`) og typetjek → grønne.
- [ ] **Step 6: Kør e2e lokalt** (`PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` fra `web/`). Ingen e2e-test rører kortets vælgere (målt), så det er en kørsel, ikke en rettelse. `feed.spec` fejler allerede på main; sammenlign med main før en fejl tilskrives grenen. Resultatet skrives i PR'en.
- [ ] **Step 7: Commit**
```bash
git add web/src/components/OverviewMapView.tsx web/src/Folgesvend.tsx web/src/components/__tests__/OverviewMapView.test.tsx
git commit -m "feat(web): slægtens kort har filtrene inde på kortet"
```

### Afslutning (controller)

- Draft-PR `[MERGE IKKE – afventer øjemål] feat(web): filtre på kortet og fuld skærm (#652)` med »mobil: allerede sådan (KortPiller + ark); fuld skærm ikke relevant; forskel: mobilens periode-ark har »Vælg««, e2e-resultat og øjemålsliste fra spec'ens Verifikation.
- Opus-slutreview af hele grenen før projektejerens øjemål.
- Øjemål ud over spec'ens liste: skift af slægt nulstiller filtrene; Escape i lysboksens fulde skærm forlader kun fuld skærm og lukker ikke lysboksen.

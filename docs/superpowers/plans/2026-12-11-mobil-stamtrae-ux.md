# Mobil stamtræ — roligere skærm: implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fokus bliver hjemmet. Spor og Slægtled bliver ture i fuld skærm, »Er vi i familie?« bliver et ark, og
Slægtens stamtræ får sin egen udgave. Ingen funktion forsvinder.

**Architecture:** Fem faser med hver sin PR, i spec'ens rækkefølge. `TraeSkaerm.tsx` (784 linjer) splittes
undervejs i `mobile/src/components/stamtrae/`:
- Spor flyttes i fase 2, Slægtled i fase 3 og arket i fase 4.
- Ren logik lægges i `mobile/src/data/` med enhedstest, så skærmene kun tegner.

Turene er ruter i en stak pr. stamtræ, `(tabs)/dit-stamtrae/` og `slaegt/[slug]/stamtrae/`. De har samme træ i
storen som Fokus (`aktiverTrae`).

**Tech Stack:** Expo v56 / expo-router. Læs <https://docs.expo.dev/versions/v56.0.0/> før kode (`mobile/AGENTS.md`).
Desuden React Native, zustand (`useStore`), jest + `expo-router/testing-library` og `@daa/core`.

**Spec:** `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md`. Læs den før hver fase. Ved uenighed
vinder spec'en, og afvigelsen meldes til controlleren.

## Udførelse (projektejeren 11/12: kodningen sker med Codex)

- **Implementer:** Codex (`gpt-6.2-sol`) kører én fase pr. kørsel i sin egen worktree. Effort:
  - fase 1 `medium`
  - fase 2 `high` (navigationsstak og ruter)
  - fase 3 `medium`
  - fase 4 `medium`
  - fase 5 `high` (loader og klassifikation)
- **Grene:**
  - Fase 1 bygges på `feat/mobil-stamtrae-1-fokus`, der starter fra `docs/mobil-stamtrae-ux`. PR 1 fører dermed
    spec og plan med ind.
  - Fase 2-5 starter fra `origin/main`, efter den forrige PR er merget: `feat/mobil-stamtrae-2-spor`, `-3-slaegtled`,
    `-4-ark` og `-5-slaegt`.
- **Commits:** Codex er eneste skriver i sin worktree og må committe atomart pr. task med beskeden fra planen.
  Beskeder: Conventional Commits, dansk, ingen attributions- eller sessionslinjer. Codex pusher aldrig.
- **Kun controlleren** (Claude-sessionen):
  - læser diffen,
  - kører fasens kontrol,
  - bygger til telefonen (`~/.private/daa/telefon-build.sh`; Codex må ikke læse eller køre noget under `~/.private`),
  - pusher og opretter PR.

  Det gælder de afsluttende tasks 1.6, 2.5, 3.3, 4.3 og 5.4.
- **Codex rører ikke:** `.env*`, `work_presens*/` og prod. Ingen netværkskald ud over npm og Expo-docs.

## Global Constraints

- **Kun `mobile/`:**
  - Ingen ændringer i `web/`, `schema.sql`, `db-*.sql` eller RLS, og ingen prod-DDL.
  - `packages/core` røres ikke. Alt nødvendigt er allerede eksporteret, blandt andet `buildBidirectionalColumns`,
    `columnGen`, `linjernesStamfaedre` og `slaegtensStamfader` (via storen).
- **Fasens kontrol** (ikke Codex' egen vurdering):

  ```bash
  cd mobile && npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest
  cd .. && npm run test -w @daa/core -- paritet
  ```
- **Trykflader** er mindst 44 × 44 pt (`NavigationSize.pressTarget` fra `@/theme/tokens`).
- **Tekststørrelse:** Ingen tekst under `MinimumTypeSize` (11 px). Providerne flyttes i fase 2 til stakkenes
  `_layout.tsx`, så turene arver dem.
- **Betegnelser:**
  - Visningerne hedder »Spor« og »Slægtled«. »Følg linjen« og »Kolonner« står ikke i UI efter deres fase.
  - Tilbage-knapper bærer destinationens navn: »‹ Dit stamtræ« og »‹ Slægtens stamtræ«.
- **Ingen pynt, der ligner betjening.** ◂ ▸ ▾ og ▲ står kun ved noget, der kan trykkes på.
- **Hjem-knappen:**
  - Teksten kommer fra `hjemEtiket` (task 1.4). Den er »★ Til dig« / »★ Til din forfar« (efter `meRolle`) i Dit
    stamtræ og »Til stamfaderen« i Slægtens.
  - Den er slået fra med `accessibilityState={{ disabled: true }}`, når fokus allerede er målet.
- **Usikkerhed må ikke skjules:** konfidens, »formodet«, »Kun i …« og bogens forbehold vises, hvor de vises i dag.
- **Eksempeldata i test** er opdigtede (»Alma Prøvesen«-stilen i `slaegtsnavigation.test.tsx`), aldrig virkelige
  personer.
- **PR'er** oprettes af controlleren:
  - Altid `--draft`, med titlen `[MÅ MERGES] feat(mobil): …`.
  - Brødteksten følger `docs/pull_request_template.md` med linjen
    `mobil: følger med i denne PR (ændringen er kun i mobilappen)`. Web markeres »ikke relevant, fordi …«.

## Review Focus

1. **Fokus, dig og Fra er tre forskellige personer.** Et skift af Fra flytter ikke træet. Hjem går til dig, ikke
   til Fra. Test: 1.1 og 1.4.
2. **Tilbage fra en profil, der er åbnet i en tur, lander i turen. »Vis i stamtræ« lander i Fokus.**
   Test: 2.4.
3. **Faneskift midt i en tur:** Dit/Spor → Slægterne → et slægtstræ → tilbage til Dit. Spor bevæger Dit stamtræs
   træ, ikke slægtens. Test: 2.3.
4. **Person uden forældre i data:**
   - Spor starter ved personen selv, og ▲ er slået fra.
   - Slægtled viser »Mulige forældre ›« (når der er kandidater) i stedet for »‹ Forældre til …«.
   - Er personen født i slægten, men uden kendte forældre, og gift, er den **ikke** indgiftet.

   Test: 2.2, 3.1 og 5.1.
5. **Indgiftede set fra deres børn:** I Slægtens stamtræ må en indgiftet mors forældre heller ikke vises som
   barnets bedsteforældre, og hendes søskende må ikke kunne nås. Test: 5.2.
6. **Arkets svar** for Til = dig selv, et ukendt id og en person uden blodsforbindelse: »samme person«, »før
   valg« og »Ingen blodsforbindelse i Aarbogen«, aldrig et tomt ark. Test: 4.1.

---

## Fase 1 — Ryd Fokus (PR 1, Codex `medium`)

Rækkefølge: 1.1 → 1.2 → 1.3 → 1.4 → 1.5. Den midlertidige Fra-linje (1.2) skal findes, før »fra ▾« forsvinder
fra topbjælken (1.3).

### Task 1.1: Fra flytter ikke træet (grundregel 4)

**Files:**
- Modify: `mobile/src/store/useStore.ts:544-549` (`setDitStart`)
- Test: `mobile/src/store/__tests__/useStore.fokus.test.ts`
- Modify: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx:583` (»Start fra bevarer Senest set …«)

**Interfaces:**
- Produces: `setDitStart(id)` sætter kun `ditStartId` og kalder ikke længere `setFocus`.

- [ ] **Step 1:** Skriv testen `'setDitStart ændrer ikke Dit stamtræs fokus'`:
  - Byg en lille model med personerne 101 og 303.
  - `setState({ model, focusId: '101', meId: '101', aktivtTrae: 'dit' })`, derefter `setDitStart('303')`.
  - Forvent `ditStartId === '303'` og `selectDitFokus(...) === '101'`.
- [ ] **Step 2:** `cd mobile && npx jest useStore.fokus`. Forventet: FAIL.
- [ ] **Step 3:** Fjern `if (start) get().setFocus(start, 'dit');`.
- [ ] **Step 4:** I navigationstesten bliver `expect(selectDitFokus(...)).toBe('303')` til `.toBe('101')`. Kør begge
  filer: PASS.
- [ ] **Step 5:** Commit `fix(mobil): Fra i sammenligningen flytter ikke længere stamtræets fokus`.

### Task 1.2: Fast sammenligningsknap med midlertidig Fra-linje

**Files:**
- Create: `mobile/src/data/gaaTilForslag.ts`
- Test: `mobile/src/data/__tests__/gaaTilForslag.test.ts`
- Modify: `mobile/src/components/DitSlaegtsvej.tsx` (`DitSlaegtsfelt`)
- Modify: `mobile/src/components/TraeSkaerm.tsx:78-95` (forslag) og `:139` (placering)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces:**
- Produces:
  ```ts
  export type GaaTilForslag = { id: string; etiket: string; undertekst?: string; gruppe?: string };
  export function gaaTilForslag(model: Model, a: {
    meId: string | null; meRolle: MeRolle; trae: TraeNoegle; rootId: string | null; senestSet: readonly string[];
  }): GaaTilForslag[];
  ```
  Logikken flyttes uændret fra `useMemo`-blokken i `TraeSkaerm.tsx:78-95`. `TraeSkaerm` kalder funktionen.
- Produces: `DitSlaegtsfelt({ navn, onPick, fraNavn, onVaelgFra })`. `onPick` modtager som i dag `id | null`.
  - Feltet ligger i bunden af træskærmen over fanebjælken som et absolut placeret element.
  - Træets `ScrollView` får `paddingBottom`, så det sidste kort kan rulles fri af feltet.
  - Feltet og Fra-linjen renderes **uden for** grenen, der skifter mellem træ og svar (`TraeSkaerm.tsx:149`), så
    de også står, mens svaret vises. Over Kolonner og Spor vises de ikke.
  - `TraeSkaerm` har to adskilte picker-tilstande: `fraAaben` (»Start fra«) her og `gaaTilAaben` (»Gå til person«)
    i 1.3. `PersonPicker` tager `visible`, `title`, `onClose`, `onPick` og `forslag`.
- Under feltet står knappen `` `fra ${fraNavn} ▾` `` med `accessibilityLabel` `` `Fra: ${fraNavn}. Skift` ``.
  - Den åbner `PersonPicker` med `title="Start fra"` og forslagene fra `gaaTilForslag`.
  - Et valg kalder `setDitStart`.
  - *Midlertidig:* den fjernes i 4.2.

- [ ] **Step 1: Test** `gaaTilForslag`:
  - Med `meId` og `meRolle: 'forfar'` er første forslag `{ id: meId, etiket: '★ Min forfar' }`.
  - Hver linje giver `▲ Stamfader` med `gruppe` = linjens navn, og `▼ Yngste`, når den er en anden person.
  - `senestSet` giver gruppen `'Senest set'` i samme rækkefølge.
  - Uden linjer giver den `'▲ Slægtens stamfader'`.
- [ ] **Step 2: Navigationstest** `'Fra kan skiftes, før Til er valgt, uden at flytte træet'`:
  - `vis('/dit-stamtrae')` med `stitrae` og `meId: '101'`.
  - Tryk `'Fra: Alma Prøvesen. Skift'` og vælg Carl Papirsen.
  - Forvent `ditStartId === '303'` og fokus `'101'`.
  - Vælg derefter Til manuelt i feltet (`'Er vi i familie med …?'` → Bertel Eksempelsen): `'JA · 2 LED'`, og
    `'Fra: Carl Papirsen. Skift'` står stadig.
- [ ] **Step 2b: Navigationstest** `'et til-link nulstiller Fra til dig'`: med `ditStartId: '303'` giver
  `vis('/dit-stamtrae?til=202')` `'JA · 3 LED'` og `'Fra: Alma Prøvesen. Skift'`.
- [ ] **Step 3:** FAIL → implementér → `npx jest`: PASS.
- [ ] **Step 4:** Commit `feat(mobil): Er vi i familie som fast knap nederst med Fra-vælger`.

### Task 1.3: »Gå til person« i topbjælken

**Files:**
- Modify: `mobile/src/components/TraeSkaerm.tsx:124-131` (`header`) og `:140-147` (`PersonPicker`)
- Modify: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx` (alle knapnavne `fra …`)

**Interfaces:**
- Consumes: `gaaTilForslag` (1.2).
- Produces: Dit stamtræs undertitel.
  - Teksten er `{fokusnavn} ▾`, med `accessibilityLabel` `` `Gå til person. Viser ${fokusnavn}` ``.
  - Den åbner `PersonPicker` med `title="Gå til person"`. Et valg kalder `setFocus(id, trae)` og aldrig `setDitStart`.
  - Slægtens stamtræ beholder »Viser … Skift ▾« til fase 5. Den bruger allerede `setFocus`.

- [ ] **Step 1:** Ret navigationstestene:
  - `'fra Bertel Eksempelsen'` → `'Gå til person. Viser Bertel Eksempelsen'`.
  - »Start fra bevarer …« skifter Fra via `'Fra: … Skift'` fra 1.2.
- [ ] **Step 2: Ny test** `'Gå til person flytter fokus, men ikke sammenligningens Fra'`:
  - `vis('/dit-stamtrae?til=202')` med `senestSet: ['303']`.
  - Tryk `'Gå til person. Viser Alma Prøvesen'`, derefter `'Senest set, Carl Papirsen, ca. 1780–1845'`.
  - Forvent fokus `'303'`, `ditStartId` `null` og stadig `'JA · 3 LED'`.
- [ ] **Step 3:** FAIL → implementér → `npx jest`: PASS.
- [ ] **Step 4:** Commit `feat(mobil): Gå til person i stamtræets topbjælke`.

### Task 1.4: Turknapper og hjem-knap i stedet for segmentvalg og linjeknapper

**Files:**
- Create: `mobile/src/data/hjem.ts`
- Test: `mobile/src/data/__tests__/hjem.test.ts`
- Modify: `mobile/src/store/useStore.ts` (ny handling `gaaHjem`)
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`kontroller`, `VariantA`, `Segment`, `LinjeChip`)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces:**
- Produces:
  ```ts
  export function hjemEtiket(trae: TraeNoegle, meRolle: MeRolle): '★ Til dig' | '★ Til din forfar' | 'Til stamfaderen';
  export function traeSlot(s: State, trae: TraeNoegle): TraeTilstand; // aktivt træ → felterne på State, ellers s.traeer[trae]
  export function hjemMaal(s: State, trae: TraeNoegle): string | null;
  // 'dit' → meId (kanonisk). 'slaegt' → slaegtensStamfader(model) ?? rootId (fase 5 forfiner med slottets fokus og linje).
  ```
  `gaaHjem(trae: TraeNoegle): void` i storen kalder `setFocus(hjemMaal(get(), trae), trae)`. Ved `null` sker
  intet. `TraeTilstand` eksporteres fra `useStore.ts`.
- Produces: knapper med `accessibilityRole="button"`, `'Spor'`, `'Slægtled'` og `hjemEtiket(...)`. Fase 2-3
  genbruger navnene. `'‹ Fokus'` over B/C er midlertidig.

- [ ] **Step 1: Test** `hjemEtiket` (alle tre tekster) og `hjemMaal`:
  - `'dit'` uden `meId` giver `null`.
  - `'slaegt'` giver stamfaderen.
- [ ] **Step 2: Navigationstest:**
  - Med en fixture, der har `lineage` med to linjer, har `/dit-stamtrae` hverken `'Kolonner'`, `'Hele slægten'`
    eller linjernes navne.
  - Knapperne `'Spor'` og `'Slægtled'` findes.
  - `'Slægtled'` viser `'‹ Fokus'`, og et tryk på den viser Fokus igen (`'Denne generation'`).
  - Med fokus `'303'` og `meId` `'101'` findes `'★ Til dig'`, og et tryk sætter fokus `'101'`.
  - Med fokus `'101'` findes knappen ikke.
- [ ] **Step 3:** FAIL → implementér:
  - Kickeren `'Denne generation ◂ ▸'` (`TraeSkaerm.tsx:236`) bliver `'Denne generation'` i denne task.
  - Dit stamtræ: segmentet og linjerækken fjernes fra `kontroller`.
  - Slægtens stamtræ: segmentet fjernes, linjerækken bliver til fase 5.
  - Turrækken `[Spor] [Slægtled] [hjem?]` står i `VariantA` lige under søskenderækken (`flexDirection: 'row'`,
    `gap: Space[2]`).
  - Hjem vises kun, når `trae === 'dit'` og fokus ≠ `hjemMaal`.
  - Offline med en gemt identitet, der ikke findes i eksempeldata (`harGemtMe` og intet `model.byId[meId]`): Hjem
    står slået fra med teksten `'★ Du findes ikke i eksemplet'` (spec, »Tilstande«). Test med den eksisterende
    offline-fixture (`slaegtsnavigation.test.tsx:550`).
- [ ] **Step 4:** Opdatér eksisterende test:
  - Test, der trykker `'Kolonner'`, trykker `'Slægtled'`.
  - Test, der bruger segmentet `'Fokus'` som tegn på, at træet vises, bruger i stedet knappen `'Spor'` med
    `getByRole('button', { name: 'Spor' })`. Det gælder offline, Ryd valget, ny identitet og »Vis i stamtræ«
    (`slaegtsnavigation.test.tsx:427-444, 550-556, 642-648, 731-754`).

  `npx jest`: PASS.
- [ ] **Step 5:** Commit `feat(mobil): turknapper i Fokus afløser segmentvalg og linjeknapper`.

### Task 1.5: Fokus åbner ved personen, og rækkerne får knapper

**Files:**
- Create: `mobile/src/data/fokusRul.ts`
- Test: `mobile/src/data/__tests__/fokusRul.test.ts`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`VariantA`, `SiblingCard`)

**Interfaces:**
- Produces:
  ```ts
  export function fokusRulY(m: {
    foraeldreY: number | null; generationY: number; fokusBund: number; viewportH: number; feltH: number;
  }): number;
  // top = (foraeldreY ?? generationY) - 8; synlig = viewportH - feltH
  // fokusBund - top <= synlig ? top : fokusBund - synlig + 8 (fokuskortet vinder over forældrene); aldrig < 0
  export function naboSoeskende(ids: readonly string[], fokusId: string): { forrige: string | null; naeste: string | null };
  ```
  `VariantA` måler forælderrækken, søskenderækken, fokuskortets bund og viewporten med `onLayout` og gemmer målene i
  state. Rulningen kører, når `focusId` er skiftet **og** de nye mål er kommet (ikke i en effekt, der kun afhænger
  af `focusId`), og ruller `yderRef` til `fokusRulY(...)` uden animation i stedet for `y: 0`. `feltH` er det faste
  felts målte højde fra 1.2.

- [ ] **Step 1: Test** `fokusRulY` (alle med `viewportH: 700, feltH: 100`):
  - `{ foraeldreY: 120, generationY: 300, fokusBund: 500 }` → 112.
  - `{ foraeldreY: null, generationY: 40, fokusBund: 300 }` → 32.
  - `{ foraeldreY: 4, generationY: 9, fokusBund: 200 }` → 0.
  - `{ foraeldreY: 100, generationY: 400, fokusBund: 800 }` → 208 (forældrene ruller delvist ud).

  Test `naboSoeskende` for første, midterste, sidste og enebarn (begge `null`).
- [ ] **Step 2:** FAIL → implementér → PASS.
- [ ] **Step 3:** Byg ændringerne ind i `VariantA`:
  - `'Forrige søskende'`/`'Næste søskende'` (‹ ›, 44 pt) kalder `setFocus` med `naboSoeskende`. De er skjult ved
    `null`.
  - »Børn & grene ▾« bliver »Børn og grene« (kickeren »Denne generation« er allerede rettet i 1.4). Hver børnerække har `'Forrige barn'`/`'Næste barn'`, der ruller
    rækken ét kort (`scrollTo` med målt kortbredde). De vises kun, når rækken er bredere end skærmen.
  - `grandPill` og »Åbn profil« på fokuskortet får `minHeight: NavigationSize.pressTarget`.
  - Den tomme tilstand bliver »Vælg en person med »Gå til person«.«.
- [ ] **Step 4: Navigationstest:**
  - Tilføj en søster til `morTrae`-fixturen. Med fokus `'101'` sætter `'Næste søskende'` fokus til søsteren.
  - `'Børn & grene ▾'` findes ikke.

  `npx jest`: PASS.
- [ ] **Step 5:** Commit `feat(mobil): Fokus åbner ved personen og har knapper til søskende og børn`.

### Task 1.6: Fase 1 færdig (controller)

- [ ] **Step 1:** Læs Codex' commits (`git log -p origin/main..`). Kør fasens kontrol: alt grønt.
- [ ] **Step 2:** Byg til telefonen (Release). Projektejeren kontrollerer:
  - Han kan finde sig selv og forældrene uden at rulle.
  - »Gå til person« viser alle de gamle »fra«-forslag.
  - Fra kan skiftes uden at træet flytter.
- [ ] **Step 3:** Push og opret draft-PR. Merge først efter projektejerens ja.

---

## Fase 2 — Spor som underskærm (PR 2, Codex `high`)

### Task 2.1: Stak til begge stamtræer

**Files:**
- Move: `mobile/src/app/(tabs)/dit-stamtrae.tsx` → `mobile/src/app/(tabs)/dit-stamtrae/index.tsx`
- Create: `mobile/src/app/(tabs)/dit-stamtrae/_layout.tsx`:
  - `Stack` med `headerShown: false` og samme `contentStyle` som `(slaegter)/_layout.tsx`.
  - `unstable_settings = { initialRouteName: 'index' }`.
  - `MinimumTypeSize.Provider` flyttes hertil fra `index.tsx`.
- Move: `.../slaegt/[slug]/stamtrae.tsx` → `.../slaegt/[slug]/stamtrae/index.tsx`
- Create: `.../slaegt/[slug]/stamtrae/_layout.tsx` (samme `Stack`, samme provider)
- Modify: `mobile/src/app/(tabs)/_layout.tsx:59-70`, hvis fanens rutenavn skal pege på mappen

**Interfaces:**
- Produces: URL'erne `/dit-stamtrae`, `/dit-stamtrae/spor`, `/dit-stamtrae/slaegtled`,
  `/slaegt/[slug]/stamtrae`, `/slaegt/[slug]/stamtrae/spor` og `/slaegt/[slug]/stamtrae/slaegtled`.
- Alle navigationskald bruger absolutte hrefs: `'/dit-stamtrae/spor'` og
  `{ pathname: '/slaegt/[slug]/stamtrae/spor', params: { slug } }`. SDK 56 fjerner `index` fra de aktive segmenter,
  så relative hrefs som `'./spor'` kan ramme forkert.
- Et tryk på den aktive fane »Dit stamtræ« popper fanens stak til `index` (SDK 56's native-stack gør `popToTop`
  ved aktivt fanetryk). Slægterne-fanens `preventDefault` + ark er uændret. Test begge fanetryk i 2.3.

- [ ] **Step 1:** Flyt og opret. `npx jest`: PASS uden testændringer, fordi URL'erne er uændrede.
- [ ] **Step 2:** Commit `refactor(mobil): stamtræerne får hver sin navigationsstak`.

### Task 2.2: Spors naboer og én vej til dig (ren logik)

**Files:**
- Modify: `mobile/src/data/selectors.ts`
- Test: `mobile/src/data/__tests__/sporNaboer.test.ts`

**Interfaces:**
- Produces:
  ```ts
  export function sporNaboer(model: Model, snapPath: readonly string[], snapDepth: number):
    { op: ModelPerson | null; ned: ModelPerson | null };          // snapPath[snapDepth ∓ 1], null ved enderne
  export function vejTilMig(model: Model, snapPath: string[], snapDepth: number, meId: string | null):
    { way: NonNullable<ReturnType<typeof wayToMe>>; rute: SporRute } | null;
  // null hvis meId mangler eller wayToMe/sporRute ikke finder en vej; ellers begge
  ```

- [ ] **Step 1: Test:**
  - `['404','303','101']` på dybde 1 → op 404, ned 101.
  - Dybde 0 → op `null`.
  - Sidste dybde → ned `null`.
  - En forældreløs person uden børn: `buildSnapPath` → `[id]`, og begge er `null`.
  - En forældreløs person med børn: `buildSnapPath` → `[id, ...sporHale(model, id)]`, `op` er `null`, og `ned` er
    det første barn i halen.
  - `vejTilMig` med `meId: null` → `null`.
  - `vejTilMig` med `meId` i en uforbundet gren → `null`.
- [ ] **Step 2:** FAIL → implementér → PASS. Commit `feat(mobil): Spors naboer og én vej til dig`.

### Task 2.3: Spor-skærmen

**Files:**
- Create: `mobile/src/components/stamtrae/SporSkaerm.tsx` (indholdet fra `VariantC`, `TraeSkaerm.tsx:430-670`)
- Create: `mobile/src/components/stamtrae/useTur.ts`
- Create: `mobile/src/app/(tabs)/dit-stamtrae/spor.tsx` → `<SporSkaerm trae="dit" />`
- Create: `.../slaegt/[slug]/stamtrae/spor.tsx` → `<SporSkaerm trae="slaegt" />`
- Modify: `mobile/src/store/useStore.ts` (`setFocus`-option)
- Modify: `mobile/src/components/TraeSkaerm.tsx`:
  - `'Spor'` gør `router.push('./spor')` relativt til stakken. Absolut sti pr. træ er også i orden.
  - `VariantC`, »‹ Fokus« over C og `ARROW`/snap-konstanter flyttes ud.
- Test: navigationstest og `useStore.fokus.test.ts`

**Interfaces:**
- Produces: `setFocus(id, trae?, opts?: { noter?: boolean })`. Standard er `noter: true`. Med `false` kaldes
  `noterSet` ikke.
- Produces: `synkSpor(trae: TraeNoegle): void`. Hvis slottets `snapPath[snapDepth] !== focusId`, eller stien er
  tom, bygges `snapPath`/`snapDepth` fra fokus med `buildSnapPath`. Der noteres ikke. Det afløser det, som
  `setVariant('C')` gjorde (`useStore.ts:582-593`). Kaldes ved **ny indgang** til Spor, ikke ved retur fra en
  profil. En test, der kun sætter `focusId`, skal derfor stadig få `['404','303','101']`.
- Produces: `afslutTur(trae: TraeNoegle): void`. Den kalder `noterSet(traeSlot(get(), trae).focusId, trae)` én gang
  og læser fokus fra turens eget slot, ikke fra en closure. `gaaHjem` får varianten `gaaHjem(trae, { fraTur: true })`,
  der først kalder `afslutTur(trae)` og derefter `setFocus(maal, trae, { noter: false })`.
- Produces: `useTur(trae: TraeNoegle): { model: Model | null; klar: boolean }` i `useTur.ts`:
  - **Aktivering:** `useFocusEffect` kalder `aktiverTrae(trae)` ved fokus, som `TraeSkaerm.tsx:34`.
  - **Turens afslutning (grundregel 5)** sker ét sted, `afslutTur(trae)`:
    - ved fjernelse af skærmen via navigationens `beforeRemove`-hændelse (tilbage-knap, kantstryg, aktivt fanetryk og
      tømning af stakken),
    - ved faneskift via fane-navigatorens `blur` (`navigation.getParent()`), men kun når turen stadig er øverst
      i sin stak,
    - og i Hjem-knappen (`gaaHjem(trae, { fraTur: true })`).

    Blur ved at åbne en profil afslutter **ikke** turen og noterer ikke. Profilen noterer selv som i dag
    (`person/[id].tsx:80`). Verificér hændelsesnavnene mod Expo v56-docs.
  - **Uden grundlag:** Skærmen pakkes i `LoadGate` som `TraeSkaerm` og afgør intet, før `status` er afgjort, og
    identiteten er hydreret. Først derefter er `klar` falsk, når modellen mangler, eller når `trae === 'dit'` og
    der ingen identitet eller offline-valg er (samme betingelse som `foersteGang`, `TraeSkaerm.tsx:71`). Skærmen
    gør så `router.replace` til stakkens `index`.
- Turen noterer ikke ved stryg og knaptryk:
  - Søskendeknapper og korttryk bruger `moveSnapSib(±1)` uden `{ aktivt: true }`.
  - »Hendes slægt ›« bruger `setFocus(id, trae, { noter: false })`.

Skærmens indhold, oppefra:
- **Topbjælke:** `TopBar` med `'‹ Dit stamtræ'`/`'‹ Slægtens stamtræ'` (`router.back()`), titlen »Spor« og linjens
  navn (`sporLinje`) som undertitel på op til 2 linjer.
- **Mor-rækken** står i layoutet over snap-området, ikke absolut, og kun når `andenForaelder` findes:
  - Navnet er et link til profilen.
  - Ved `harSlaegt` står knappen `'Hendes slægt ›'` (eller `'Hans slægt ›'`/`'Forælderens slægt ›'` efter køn).
  - Ellers står teksten `'slægt ikke i stamtavlen'` uden knap.
- **Snap-området** er uændret. Under fokusrækken står `'Forrige søskende'`/`'Næste søskende'` og teksten
  `` `${i+1} af ${n} søskende` `` (`accessibilityLiveRegion="polite"`). Fokuskortet har `'Åbn profil'` (44 pt).
  `CARD_H`, `STEPY` og fokusrammen tilpasses, så navn, år, titel og knappen kan være i kortet. Kontrollér det på
  telefonen med stor tekst og lange navne.
- **Vejviseren og den røde rute** kommer begge fra `vejTilMig` og vises kun, når den ikke er `null`. Pillen »Vælg
  dig selv i en profil« og begge hjælpetekster i bunden fjernes.
- **Bundens knaprække:**
  - `` `▲ ${op.name}` `` → `moveSnapGen(-1)`. Ved `null`: `'▲ Sporet stopper her'`, slået fra.
  - `hjemEtiket(trae, meRolle)` → `gaaHjem(trae)`. Slået fra ved fokus === `hjemMaal`.
  - `` `▼ ${ned.name}` `` → `moveSnapGen(1)`. Ved `null`: slået fra på samme måde.

- [ ] **Step 1: Test.** De eksisterende Spor-test flyttes til den nye rute:
  - **Indgang:** Med `morTrae` (kun `focusId` sat, tom `snapPath`) giver `'Spor'` pathname `'/dit-stamtrae/spor'` og
    `snapPath` `['404','303','101']`.
  - **Forældet sti:** `snapPath` fra en anden person og fokus `'101'` → ved indgang bygges stien om til `'101'`.
  - **Op:** `'▲ Carl Papirsen'` sætter fokus `'303'`.
  - **Mor:**
    - `'Hendes slægt ›'` sætter fokus `'606'` og `snapPath` `['707','606','101']`.
    - En mor uden slægt viser teksten `'slægt ikke i stamtavlen'`, og et tryk på navnet giver `/person/606`.
  - **Hjem:**
    - `'★ Til dig'` fra fokus `'404'` sætter fokus `'101'`.
    - Med `meRolle: 'forfar'` hedder knappen `'★ Til din forfar'`, og `'★ Din forfar er her'` vises ved ankomst.
  - **Senest set:**
    - Efter `'▲ Carl Papirsen'`, `'Næste søskende'` og et stryg er `senestSet` uændret.
    - `'‹ Dit stamtræ'` lander på `/dit-stamtrae` med fokus `'303'` og `senestSet[0] === '303'`, noteret én gang.
    - `'Åbn profil'` og tilbage ændrer ikke `snapDepth`. `senestSet` ændres kun af profilbesøget.
    - `'★ Til dig'` fra `'404'` noterer `'404'` og ikke `'101'`.
    - Aktivt tryk på fanen »Dit stamtræ« lander i Fokus og noterer én gang.
  - **Faneskift:** Dit/Spor → `/slaegt/reventlow/stamtrae` → tilbage til Dit-fanen. `aktivtTrae === 'dit'`, og
    `'▲ …'` flytter Dit stamtræs fokus.
  - **Uden identitet:** Et direkte link til `/dit-stamtrae/spor` lander på `/dit-stamtrae` (første gang).
  - **Tekststørrelse:** Små tekster er mindst 11 px (den eksisterende test, med de nye tekster).
- [ ] **Step 2:** FAIL → implementér → `npx jest`: PASS.
- [ ] **Step 3:** Commit `feat(mobil): Spor som egen skærm med synlige knapper og mor som egen række`.

### Task 2.4: Grundregel 6 i test

**Files:**
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`
- Modify kun ved fejl: `mobile/src/app/person/[id].tsx:425-431`

- [ ] **Step 1: Test:**
  - Fra `/dit-stamtrae/spor` åbner `'Åbn profil'` `/person/<id>`. `router.back()` lander på `/dit-stamtrae/spor`
    med samme `snapDepth`.
  - Fra samme profil går `'Vis i stamtræ'` til pathname `'/dit-stamtrae'`, og `'Denne generation'` vises.
  - `vis('/dit-stamtrae')` viser Fokus. Ingen tur genåbnes, fordi turene ikke gemmes.
  - Det samme for `/dit-stamtrae/slaegtled` (efter fase 3), og for Slægtens stamtræ.
  - Efter »Vis i stamtræ« fører næste Tilbage **ikke** til turen. Kontrollér det ved at læse navigatorens
    tilstand eller ved, at `'‹ Dit stamtræ'` ikke findes.
- [ ] **Step 2:** Implementér én returvej `tilFokus(router, trae, params?)` i
  `mobile/src/navigation/stamtraeNav.ts`. Den bruges af profilens »Vis i stamtræ« og »Slægtskab«
  (`person/[id].tsx:425-438`).
  - Profilen ligger i rodstakken, så `dismissTo('/dit-stamtrae')` lukker kun profilen og tømmer ikke fanens
    barnestak.
  - `tilFokus` skal derfor både lukke profilen og tømme turstakken til `index`, før Fokus vises. Mekanismen vælges
    efter Expo v56-docs for `dismissTo`/`dismissAll`/`popToTop` og verificeres af testen ovenfor.
  - Profilens almindelige Tilbage til turen bevares.
- [ ] **Step 3:** Commit `test(mobil): ture lander i Fokus fra profiler og ved koldstart`.

### Task 2.5: Fase 2 færdig (controller)

- [ ] Samme kontrol som 1.6. På telefonen afprøves:
  - stryg og knapper i Spor,
  - tilbagestryg fra kanten (ingen konflikt med søskendestryg),
  - mor-rækken, hjem og profil → tilbage,
  - faneskift midt i en tur.

  Opret draft-PR.

---

## Fase 3 — Slægtled afløser Kolonner (PR 3, Codex `medium`)

### Task 3.1: Slægtledsmodel (ren logik)

**Files:**
- Create: `mobile/src/data/slaegtled.ts`
- Test: `mobile/src/data/__tests__/slaegtled.test.ts`

**Interfaces:**
- Consumes:
  - `buildBidirectionalColumns`, `columnGen` og typerne `TreeColumn`, `UnconnectedChildGroup`, `GenCoords`,
    `ParentsUnknownMap` fra `@daa/core`.
  - `boernIBogensOrden`, `childrenOf` og `parentsOf` fra `selectors.ts`.

  Kandidat- og uforbundne-logikken genbruges, ikke genskrives: `buildBidirectionalColumns(model, valgt, [], [],
  childrenOf, parentsOf, genCoords, parentsUnknown)` giver ring 1 i begge retninger. Den ene er forældrene eller
  en kandidatkolonne (`candidate`), den anden børnene med `unconnectedChildren`.
- Produces:
  ```ts
  export type Slaegtled = {
    valgt: string;
    liste: { person: ModelPerson; antalBoern: number }[]; // forælderens børn i bogens orden; uden forælder: [valgt]
    overskrift: string;            // foraelder ? `Børn af ${navn}` : 'Slægtled'; + ` · ${n}. slægtled` når columnGen giver ét tal
    foraelder: ModelPerson | null; // primær forælder (model.byId[valgt].parentId)
    kandidater: TreeColumn | null; // anerringens kolonne når candidate === true
    uforbundne: UnconnectedChildGroup[]; // efterkommerringens unconnectedChildren
  };
  export function byggSlaegtled(model: Model, valgt: string, genCoords: GenCoords, parentsUnknown: ParentsUnknownMap): Slaegtled;
  export type SlaegtledTrin = { id: string; ophav: string | null }; // ophav = forælderen, hvis børneflok listen viser
  export function stiOp(sti: readonly SlaegtledTrin[], model: Model): SlaegtledTrin[];
  // tilføj { id: primær forælder til sidste, ophav: dennes parentId ?? null }
  export function stiBoern(sti: readonly SlaegtledTrin[], foraelder: string, foersteBarn: string): SlaegtledTrin[];
  // tilføj { id: foersteBarn, ophav: foraelder } — ophav er den person, man trykkede »N børn« hos, ikke barnets parentId
  export function stiVaelg(sti: readonly SlaegtledTrin[], id: string): SlaegtledTrin[];
  // søskende: erstat sidste trins id (samme ophav); står man på startpunktet (længde 1), tilføjes et nyt trin,
  // så startpunktet bevares, indtil »Centrér«
  export function stiTil(sti: readonly SlaegtledTrin[], indeks: number): SlaegtledTrin[];
  ```
  `byggSlaegtled` tager trinnet i stedet for et id: `byggSlaegtled(model, trin: SlaegtledTrin, genCoords,
  parentsUnknown)`. Listen er `boernIBogensOrden(model, trin.ophav)`, eller `[trin.id]` ved `ophav === null`, og
  overskriften er `Børn af ${ophav.name}`. `foraelder` (til »‹ Forældre til …«) er stadig `parentId` for den valgte.

- [ ] **Step 1: Test.** Fixtures til kandidater og uforbundne bygges efter de eksisterende i
  `packages/core/src/__tests__/tree.test.ts`. Kandidater kræver matchende kilde og linje i `genCoords` og
  personer i det foregående lokale slægtled. Uforbundne kræver et mandligt anker og en markeret person uden kendt
  forælder i næste slægtled.
  - **Børneflok:** Et barn med to søskende giver tre personer i bogens rækkefølge, `foraelder` = faderen og
    `overskrift` `'Børn af Carl Papirsen'`.
  - **Medforældre:** `stiBoern` hos moderen Frida for Almas flok giver overskriften `'Børn af Frida Moderen'` og
    hendes børn, også en halvsøskende fra et andet ægteskab, ikke Carls.
  - **Kandidater:** En person uden forældre, med komplet kandidatfixture, giver `foraelder` `null` og
    `kandidater.candidate === true`.
  - **Uforbundne:** En mandlig person **med** dokumenterede børn og markerede uforbundne giver både børn og
    `uforbundne.length > 0`.
  - **Slægtledstal:** Med `genCoords` med `lokal: 7` slutter overskriften på `' · 7. slægtled'`.
  - **Stien:** `stiVaelg` på `[start]` giver to trin, og startpunktet bevares. `stiTil(sti, 0)` giver `[start]`.
- [ ] **Step 2:** FAIL → implementér → PASS. Commit `feat(mobil): slægtledsmodel med startpunkt og sti`.

### Task 3.2: Slægtled-skærmen og fjernelse af Kolonner

**Files:**
- Create: `mobile/src/components/stamtrae/SlaegtledSkaerm.tsx`
- Create: `mobile/src/app/(tabs)/dit-stamtrae/slaegtled.tsx` og `.../slaegt/[slug]/stamtrae/slaegtled.tsx`
- Modify: `mobile/src/components/TraeSkaerm.tsx`:
  - `'Slægtled'` pusher ruten.
  - Slet `VariantB`, `B_STRIDE`, B-styles, »‹ Fokus« og `variant`-grenen.
  - `TraeSkaerm` tegner herefter kun Fokus.
- Modify: `mobile/src/store/useStore.ts`. Slet:
  - felterne `variant`, `anchorId`, `up` og `down`,
  - handlingerne `setVariant`, `selectAncestor` og `selectDescendant`,
  - deres brug i `tomtTrae`, `traeMedStart`, `startTraeer`, `aktiverTrae`, `setFocus`, `pickLinje` og `clearLinje`,
  - typen `TreeVariant`, hvis den ikke bruges andre steder.

  Andre filer med ordet »variant« (`vaaben.tsx`, `mediaDedup.ts`) betyder noget andet og røres ikke.
- Test: navigationstest og `useStore.fokus.test.ts` (fjern test af de slettede handlinger)

**Interfaces:**
- Consumes: `byggSlaegtled` og `sti*` (3.1), `useTur` (2.3), `setFocus(…, { noter: false })`, `gaaHjem`,
  `hjemEtiket` og storens `genCoordsByPerson`/`parentsUnknownByPerson`.
- Produces: `SlaegtledSkaerm({ trae })`. `sti: SlaegtledTrin[]` er lokal state med startværdien
  `[{ id: focusId, ophav: model.byId[focusId].parentId ?? null }]`. Hvert skift kalder
  `setFocus(sti.at(-1)!.id, trae, { noter: false })`. Turen afsluttes som Spor (`useTur`, `afslutTur`).

Skærmens indhold, oppefra:
- **Topbjælke:** `'‹ Dit stamtræ'`/`'‹ Slægtens stamtræ'`, titlen »Slægtled« og hjem-knappen til højre.
- **Stien:** en vandret række knapper `` `Start: ${navn}` ``, `navn` … → `stiTil`.
- **Op:**
  - Er der en forælder: `` `‹ Forældre til ${valgt.name}` `` → `stiOp`.
  - Ellers, med `kandidater`: `'Mulige forældre ›'`, der folder kandidatafsnittet ud.
- **Listen:** Hver række er navn og år, og et tryk giver `stiVaelg`. Ved børn står `` `${antalBoern} børn ›` ``
  → `stiBoern(personen, første barn i bogens orden)`. Den valgte uden børn har `'Uforbundne i næste led ›'`, når
  `uforbundne` ikke er tom, og knappen ruller til afsnittet.
- **Den valgte** har `'Åbn profil'` og `'⌖ Centrér'`, der giver `sti = [valgt]`.
- **Afsnittene** for kandidater (kuld og kilde) og uforbundne (note, kilde pr. person) gengives som i `VariantB` i
  dag, inklusive teksterne »muligt slægtled« og »Uforbundne — placeret efter slægtled, ikke forældreskab«.
  - Uforbundne vises også, når der er dokumenterede børn.
  - Et tryk på en kandidat eller en uforbunden starter en ny sti `[{ id, ophav: null }]` med personen som start.
    Det påstår ingen familiekant.

- [ ] **Step 1: Test:**
  - `'Slægtled'` → `/dit-stamtrae/slaegtled`. Listen viser fokus og søskende med fokus valgt.
  - `'‹ Forældre til Alma Prøvesen'` sætter fokus `'303'`. Stien viser `'Start: Alma Prøvesen'` og
    `'Carl Papirsen'`.
  - `'Næste søskende'`-valg på startlisten bevarer `'Start: Alma Prøvesen'`.
  - Et tryk på `'Start: Alma Prøvesen'` sætter fokus `'101'`.
  - `'⌖ Centrér'` på Carl giver en sti med `'Start: Carl Papirsen'` alene.
  - En person uden forældre, men med `parentsUnknownByPerson`-markering, viser `'Mulige forældre ›'`.
  - `'‹ Dit stamtræ'` lander i Fokus på den valgte.
  - Ingen tekst `'Kolonner'` findes nogen steder.
- [ ] **Step 2:** FAIL → implementér → slet Kolonner → `npx tsc --noEmit` + `npx jest`: PASS.
- [ ] **Step 3:** Commit `feat(mobil): Slægtled afløser Kolonner med synligt startpunkt og sti`.

### Task 3.3: Fase 3 færdig (controller)

- [ ] Samme kontrol som 1.6. På telefonen afprøves op og ned, stien, Centrér, profil og lange navne med stor
  tekst. Opret draft-PR.

---

## Fase 4 — »Er vi i familie?« som ark (PR 4, Codex `medium`)

### Task 4.1: Arkets svartilstande (ren logik)

**Files:**
- Create: `mobile/src/data/sammenlignSvar.ts`
- Modify: `mobile/src/data/ditStamtrae.ts:14`. `useDitSlaegtsvej` beholder sin returform `{ til, svar, trin } | null`
  frem til 4.2 og bygges som en adapter over `sammenlignSvar`. 4.2 skifter forbrugerne til `SammenlignSvar`.
- Test: `mobile/src/data/__tests__/sammenlignSvar.test.ts`

**Interfaces:**
- Produces:
  ```ts
  export type SammenlignSvar =
    | { art: 'foer-valg' }
    | { art: 'samme'; tekst: 'Det er dig selv' | 'Det er din forfar' | 'Det er startpersonen' }
    | { art: 'blod'; til: ModelPerson; svar: string; trin: VejTrin[] }
    | { art: 'aegteskab'; til: ModelPerson; svar: string }
    | { art: 'ingen'; til: ModelPerson; svar: 'Ingen blodsforbindelse i Aarbogen' };
  export function sammenlignSvar(model: Model, fraId: string | null, tilId: string | null,
    startEtiket: 'Dig' | 'Din forfar' | 'Startperson'): SammenlignSvar;
  ```

- [ ] **Step 1: Test** én pr. art:
  - `tilId` `null` → `'foer-valg'`.
  - Et ukendt id → `'foer-valg'`.
  - `fraId === tilId` med `'Dig'` → `{ art: 'samme', tekst: 'Det er dig selv' }`.
  - `stitrae` 101 → 202 → `'blod'` med 4 persontrin (101 → 303 → 404 → 202), altså 3 led, hvor kanten
    101–303 er mærket `formodet`.
  - Ægtefæller → `'aegteskab'`.
  - En uforbundet person → `'ingen'`.
- [ ] **Step 2:** FAIL → implementér → PASS. Commit `refactor(mobil): sammenligningens svar som ren funktion`.

### Task 4.2: Arket

**Files:**
- Create: `mobile/src/components/stamtrae/SammenlignArk.tsx`
- Modify: `mobile/src/components/TraeSkaerm.tsx`. Svaret erstatter ikke længere træet, og grenen `vej ? <DitSlaegtsvej …>` fjernes.
- Modify: `mobile/src/components/DitSlaegtsvej.tsx`:
  - Den midlertidige Fra-linje fra 1.2 fjernes.
  - Feltet åbner arket i stedet for `PersonPicker`.
  - `DitSlaegtsvej` genbruges i arket til trinnene.
- Modify: `mobile/src/app/(tabs)/dit-stamtrae/index.tsx` (`?til=` åbner arket)
- Test: navigationstest. Alle test, der i dag læser svaret i stedet for træet, opdateres.

**Interfaces:**
- Produces: `SammenlignArk({ aaben, onLuk, onAabnProfil }: { aaben: boolean; onLuk: () => void; onAabnProfil: (id: string) => void })`.
  - Det er et RN `Modal` med `presentationStyle="pageSheet"`, `animationType="slide"` og `onRequestClose={onLuk}`.
  - Nedstryg skal virke. React Native 0.85 har `allowSwipeDismissal` slået fra som standard, så det sættes, og
    mekanismen verificeres i RN 0.85-docs.
  - Der er én rulleflade, og `DitSlaegtsvej` får ikke sin egen `ScrollView` inde i arket.
- **Ejer:** Dit-ruten (`dit-stamtrae/index.tsx`) ejer `arkAaben` og `arkSkjultForProfil`. Der er én lukkehandling.
  - **Luk:** Lukning sætter VoiceOver-fokus tilbage på den knap, der åbnede arket
    (`AccessibilityInfo.setAccessibilityFocus`).
  - **Profil fra et vejtrin:** `onAabnProfil` skjuler arket (`arkSkjultForProfil = true`) og pusher profilen. Ved
    almindelig retur til ruten genåbnes arket. »Vis i stamtræ« fra profilen (via `tilFokus`) rydder begge
    tilstande.

Arkets indhold:
- **Overskrift:** »Er vi i familie?« (`accessibilityRole="header"`, får VoiceOver-fokus ved åbning) og `'Luk'`.
- **Fra og Til:** hver med en `'Skift'`-knap. `accessibilityLabel` er `` `Skift Fra, nu ${navn}` `` og
  `` `Skift Til, nu ${navn}` ``. Knapperne åbner `PersonPicker`.
- **Svaret:** svarkortet efter `SammenlignSvar` og `DitSlaegtsvej` for `'blod'`, i en `ScrollView` med plads over
  knapperne.
- **Knapper:**
  - `` `Vis ${til.name} i træet` `` → `setFocus(til.id, 'dit')` + luk.
  - Luk sker med `'Luk'` eller nedstryg. Begge bevarer træets rulleposition, fordi træet ikke unmountes.
- **`?til=`** forbruges, når modellen er klar, og id'et er kanoniseret:
  - `setDitStart(null)`, `setDitTil(id)` og `arkAaben = true`.
  - Derefter ryddes parameteren straks (`router.setParams({ til: undefined })`).
  - Det samme link åbner derfor arket igen efter Luk (testene `slaegtsnavigation.test.tsx:686` og `:762` består;
    URL-assertions, der forventer `til` i adressen, opdateres).
  - Genåbning med knappen bevarer det valgte Fra.

- [ ] **Step 1: Test:**
  - `vis('/dit-stamtrae?til=202')` viser `'JA · 3 LED'`, og `'Denne generation'` findes under arket.
  - `'Luk'` lukker arket med fokus uændret.
  - `'Vis Bertel Eksempelsen i træet'` sætter fokus `'202'`.
  - `'Skift Fra, nu Alma Prøvesen'` → Carl Papirsen giver `'JA · 2 LED'` med fokus uændret.
  - Et ukendt `til` viser arket i før-valg.
  - Profilens »Slægtskab« uden identitet går til `/slaegtskab`.
  - Et tryk på et vejtrin åbner profilen uden arket over sig. Tilbage viser arket igen. »Vis i stamtræ« fra den
    profil lander i Fokus uden ark.
  - Luk og nedstryg (`onRequestClose`) giver samme tilstand. Testen går gennem alle fem svararter med en lang sti.
- [ ] **Step 2:** FAIL → implementér → `npx jest`: PASS.
- [ ] **Step 3:** Commit `feat(mobil): Er vi i familie som ark oven på træet`.

### Task 4.3: Fase 4 færdig (controller)

- [ ] Samme kontrol som 1.6. På telefonen afprøves link fra en profil, en lang sti med stor tekst, VoiceOver i
  arket og lukning med stryg. Opret draft-PR.

---

## Fase 5 — Slægtens udgave (PR 5, Codex `high`)

### Task 5.1: Familieroller i modellen og reglen for indgiftede

**Files:**
- Modify: `mobile/src/data/load.ts:470-492` (roller pr. person fra de rå `family_member`-rækker)
- Modify: `mobile/src/store/useStore.ts` (nyt felt `familieRoller`, sat ved load som `parentsUnknownByPerson`)
- Create: `mobile/src/data/indgiftet.ts`
- Test: `mobile/src/data/__tests__/indgiftet.test.ts`, `mobile/src/data/__tests__/load.test.ts`

**Interfaces:**
- Produces:
  ```ts
  export type FamilieRoller = Record<string, { barn: boolean; partner: boolean }>; // kanonisk person-id
  export function erIndgiftet(a: {
    roller: FamilieRoller; linjeHoveder: ReadonlySet<string>;
    parentsUnknown: ParentsUnknownMap; genCoords: GenCoords;
  }, id: string): boolean;
  ```
  Reglen er spec'ens »Hvem er indgiftet«. Svaret er `true`, når alt dette gælder:
  - `roller[id]?.partner`,
  - `!roller[id]?.barn`,
  - `!linjeHoveder.has(id)`,
  - `!parentsUnknown[id]` (de markerede uforbundne hører til slægten),
  - ingen `genCoords[id]` med `lokal != null`. Kun et egentligt slægtledstal tæller, for `buildGenCoords` gemmer
    også rækker uden tal (`packages/core/src/generations.ts:58-89`).

  **Rollernes udfyldning:**
  - `load.ts` udfylder `FamilieRoller` fra alle medlemsrækker, før kanterne afledes. `PR` er partner, og `CR` er
    barn. Det gælder også familier uden synlig forælder.
  - Rollerne OR-foldes på kanonisk id efter `collapseSameAs`.
  - **Slægtsbinding:** Appens model indeholder i dag kun én slægts familier, så opslaget er slægtens. Når flere
    slægter indlæses, skal rollerne nøgles pr. slægt (noteres som kendt begrænsning i koden).
  - **Init, reset og seed:** Feltet initialiseres til `{}`, nulstilles ved ny load og er `{}` i seed/offline.
    Stoppet gælder så ingen, hvilket er sikkert, for intet skjules ved en fejl.

  **Kendt rest:** En dokumenteret uforbunden, hvis tilhørsbevis ligger uden for `parentsUnknown`, kan blive
  klassificeret som indgiftet. Tællingen i step 3 skal fange det.

- [ ] **Step 1: Test** `erIndgiftet`:
  - Kun partner → `true`.
  - Partner + barn → `false`.
  - Kun barn → `false`.
  - Et linjehoved med kun partner → `false`.
  - Kun partner med en `parentsUnknown`-markering → `false`.
  - Kun partner med et `genCoords`-slægtled (`lokal: 3`) → `false`.
  - Kun partner med en `genCoords`-række uden tal (`lokal: null`) → `true`.
  - Kun partner, men barn under et alias (samme_som) → `false` efter foldning.
  - Ukendt id → `false`.

  I `load.test.ts` får et barn i en familie uden forælder i data `barn: true`.
- [ ] **Step 2:** FAIL → implementér → PASS. Commit `feat(mobil): familieroller og regel for indgiftede`.
- [ ] **Step 3 (controller, før 5.2):**
  - Tæl i en læse-forespørgsel mod prod (`supabase` MCP, read_only) hvor mange personer reglen gør til
    indgiftede, og hvor mange af dem der bærer slægtens navn.
  - Navnet bruges kun som kontrol. En indgiftet med slægtens navn eller et barn uden det kommer på en liste til
    projektejerens gennemsyn.
  - Ingen navne fra levende personer sendes til en model.

  Ser tallene forkerte ud, stoppes fasen, og spørgsmålet går til projektejeren.

### Task 5.2: Stop ved indgiftede i Slægtens stamtræ

**Files:**
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`VariantA`), `stamtrae/SporSkaerm.tsx`, `stamtrae/SlaegtledSkaerm.tsx`
- Test: navigationstest

**Interfaces:**
- Consumes: `erIndgiftet` (5.1).
- Produces: `slaegtsModel(model: Model, stop: (id: string) => boolean): Model` i `mobile/src/data/indgiftet.ts`.
  - Den returnerer en kopi, hvor indgiftede har hverken forældrekanter (`parentsByChild`, `parentId`) eller
    tilknyttede forældre. Deres forældre og søskende kan derfor ikke nås fra **nogen** indgang, heller ikke som
    bedsteforældre til hendes barn, via Spors mor-række og snap-sti eller via Slægtleds liste.
  - Den memoiseres pr. model og roller.
  - Alle tegnede visninger i `trae === 'slaegt'` (Fokus, Spor, Slægtled, »Gå til person«-resultatets visning)
    bruger den beskårne model.
  - Sammenligning og profiler bruger den fulde model.
- Produces desuden, når `trae === 'slaegt'` og fokus er indgiftet:
  - **Fokus** skjuler bedsteforældre, forældre og søskende og viser `'Indgiftet i slægten'` + `'Åbn profil'`.
    Ægteskaber og børn vises.
  - **Spor:** sporet bliver `[fokus, …sporHale(model, fokus)]` på dybde 0, og ▲ er slået fra med teksten
    `'▲ Sporet stopper her'`.
  - **Slægtled** viser hverken `'‹ Forældre til …'` eller `'Mulige forældre ›'`.
  - **»Hendes slægt: [navn] ›«** vises kun, når en anden tilgængelig slægt har personen. Hjælperen
    `andenSlaegt(id): Slaegt | null` slår op i medlemskab for de slægter, der står i `data/slaegter.ts`. Appen
    indlæser i dag kun én slægts personer, så den returnerer `null` for alle. Det testes, og skift-testen med to
    slægter udskydes til den PR, der indlæser slægt nummer to (spec: »Vises kun, når data kan afgøre det«).

  Dit stamtræ er uændret.

- [ ] **Step 1: Test** med en fixture, hvor Frida kun er partner:
  - `vis('/slaegt/reventlow/stamtrae?fokus=606')` viser `'Indgiftet i slægten'` og ingen `'Far ▲'`.
  - Med fokus på hendes barn `'101'` i slægtens træ står `'Morfar: Gorm Morfarsen'` ikke, og i Spor har hun ingen
    `'Hendes slægt ›'`.
  - Samme person i `/dit-stamtrae` viser forældrene, når de findes i data.
  - »Gå til person« til hende i slægtens træ giver samme stop.
- [ ] **Step 2:** FAIL → implementér → PASS. Commit `feat(mobil): stop ved indgiftede i slægtens stamtræ`.

### Task 5.3: Til stamfaderen, linjer på slægtens side og vejviseren

**Files:**
- Modify: `mobile/src/data/hjem.ts` (`hjemMaal` for `'slaegt'`)
- Test: `mobile/src/data/__tests__/hjem.test.ts`
- Modify: `mobile/src/app/(tabs)/(slaegter)/slaegt/[slug]/index.tsx` (nyt afsnit »Linjer«)
- Modify: `mobile/src/app/(tabs)/(slaegter)/slaegt/[slug]/stamtrae/index.tsx` (parameteren `linje`)
- Modify: `mobile/src/components/TraeSkaerm.tsx` (slægtens topbjælke)

**Interfaces:**
- **`hjemMaal(s, 'slaegt')`** læser fokus og `activeLinje` fra slottet (`traeSlot(s, 'slaegt')`).
  - Én fælles funktion `fokusLinje(model, fokus, activeLinje): string | null` bruges af både Spors titel og Hjem.
    Den giver `activeLinje`, hvis fokus hører til den (`kanoniskeLinjerPrPerson(model.lineage)[fokus]`), og ellers
    den første linje i listen.
  - Hovedet slås op i linjens egen post i `model.lineage.list` (`headId`, kanoniseret), ikke i
    `linjernesStamfaedre`, som deduplikerer på person-id.
  - Uden linje: `slaegtensStamfader(model) ?? rootId`.
- **Slægtens side:** Hver linje (`synligeLinjer(model.lineage.list)`, bogens orden) står som et link til
  `{ pathname: '/slaegt/[slug]/stamtrae', params: { slug, fokus: headId, linje } }`. Stamtræruten kalder
  `aktiverTrae('slaegt')` og derefter `pickLinje(linje, headId)` (som skriver til det aktive slot). Det sker én gang
  pr. `loadEpoch`, samme mønster som `fokus` (`TraeSkaerm.tsx:33-45`).
- **Topbjælken i Slægtens stamtræ:** `TopBar` med ‹ tilbage, titlen »Slægtens stamtræ« og
  `{fokusnavn} ▾` (»Gå til person«, som i 1.3). Rækken »Viser … Skift ▾«, linjeknapperne, `LinjeChip`, `pickLinje`
  i UI og `clearLinje` fjernes, når de ikke længere bruges.
- **Hjem-knappen** vises nu også i Slægtens stamtræ: i Fokus' turrække, i Spors bund og i Slægtleds topbjælke.
- **Spor i Slægtens stamtræ:** vejviser og rød rute via `vejTilMig` (vises kun, når der er en vej). ★ DIG-mærket
  bevares.

- [ ] **Step 1: Test** `hjemMaal(…, 'slaegt')`:
  - En person i linje II → linje II's stamfader.
  - En person i to linjer med `activeLinje` = den anden → den andens stamfader.
  - To linjer med samme hoved → hovedet for begge, uden at en linje forsvinder.
  - En person uden linje → `slaegtensStamfader`.
- [ ] **Step 2: Navigationstest:**
  - Slægtens side har et link med linjens navn fra fixturen, og et tryk åbner stamtræet med fokus på linjens
    stamfader.
  - I Spor findes `'Til stamfaderen'`, og den er slået fra ved stamfaderen.
  - Uden `meId` er der ingen vejviser.
  - `'Hele slægten'` og `'Skift ▾'` findes ikke.
- [ ] **Step 3:** FAIL → implementér → `npx jest`: PASS. Commit
  `feat(mobil): slægtens stamtræ med linjer på slægtens side og vej hjem til stamfaderen`.

### Task 5.4: Fase 5 færdig (controller)

- [ ] Samme kontrol som 1.6. På telefonen afprøves:
  - slægtens side → linje → Spor → Til stamfaderen,
  - en indgiftet,
  - Slægterne-fanen fra en tur (arket åbner, og turen bliver liggende).

  Opret draft-PR.
- [ ] Efter merge af sidste fase: changelog-post i `docs/changelog.md`, og spec-status sættes til »gennemført«
  (egen docs-PR).

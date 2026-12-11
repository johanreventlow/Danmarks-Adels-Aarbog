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
5. **Arkets svar** for Til = dig selv, et ukendt id og en person uden blodsforbindelse: »samme person«, »før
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
- Produces: `DitSlaegtsfelt({ navn, onPick, fraNavn, onVaelgFra })`.
  - Feltet ligger i bunden af træskærmen over fanebjælken som et absolut placeret element.
  - Træets `ScrollView` får `paddingBottom`, så det sidste kort kan rulles fri af feltet.
  - Feltet vises kun i Fokus (`variant === 'A'`), ikke over Kolonner og Spor.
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
  - Med `?til=202` derefter: `'JA · 2 LED'`.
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
  export function hjemMaal(s: Pick<State, 'model' | 'meId' | 'rootId' | 'activeLinje'>, trae: TraeNoegle): string | null;
  // 'dit' → meId (kanonisk). 'slaegt' → slaegtensStamfader(model) ?? rootId (fase 5 forfiner til linjens stamfader).
  ```
  `gaaHjem(trae: TraeNoegle): void` i storen kalder `setFocus(hjemMaal(get(), trae), trae)`. Ved `null` sker
  intet.
- Produces: knapper med `accessibilityRole="button"`, `'Spor'`, `'Slægtled'` og `hjemEtiket(...)`. Fase 2-3
  genbruger navnene. `'‹ Fokus'` over B/C er midlertidig.

- [ ] **Step 1: Test** `hjemEtiket` (alle tre tekster) og `hjemMaal`:
  - `'dit'` uden `meId` giver `null`.
  - `'slaegt'` giver stamfaderen.
- [ ] **Step 2: Navigationstest:**
  - `/dit-stamtrae` har hverken `'Kolonner'` eller `'Hele slægten'`.
  - Knapperne `'Spor'` og `'Slægtled'` findes.
  - `'Slægtled'` viser `'‹ Fokus'`, og et tryk på den viser Fokus igen (`'Denne generation'`).
  - Med fokus `'303'` og `meId` `'101'` findes `'★ Til dig'`, og et tryk sætter fokus `'101'`.
  - Med fokus `'101'` findes knappen ikke.
- [ ] **Step 3:** FAIL → implementér:
  - Dit stamtræ: segmentet og linjerækken fjernes fra `kontroller`.
  - Slægtens stamtræ: segmentet fjernes, linjerækken bliver til fase 5.
  - Turrækken `[Spor] [Slægtled] [hjem?]` står i `VariantA` lige under søskenderækken (`flexDirection: 'row'`,
    `gap: Space[2]`).
  - Hjem vises kun, når `trae === 'dit'` og fokus ≠ `hjemMaal`.
- [ ] **Step 4:** Test, der trykker `'Kolonner'`, skal trykke `'Slægtled'`. `npx jest`: PASS.
- [ ] **Step 5:** Commit `feat(mobil): turknapper i Fokus afløser segmentvalg og linjeknapper`.

### Task 1.5: Fokus åbner ved personen, og rækkerne får knapper

**Files:**
- Create: `mobile/src/data/fokusRul.ts`
- Test: `mobile/src/data/__tests__/fokusRul.test.ts`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`VariantA`, `SiblingCard`)

**Interfaces:**
- Produces:
  ```ts
  export function fokusRulY(maal: { foraeldreY: number | null; generationY: number }): number;
  // = Math.max(0, (foraeldreY ?? generationY) - 8)
  export function naboSoeskende(ids: readonly string[], fokusId: string): { forrige: string | null; naeste: string | null };
  ```
  `VariantA` måler y for forælderrækken og søskenderækken med `onLayout`. Effekten på `focusId` ruller
  `yderRef` til `fokusRulY(...)` (uden animation) i stedet for `y: 0`.

- [ ] **Step 1: Test** `fokusRulY`:
  - `{ foraeldreY: 120, generationY: 300 }` → 112.
  - `{ foraeldreY: null, generationY: 40 }` → 32.
  - `{ foraeldreY: 4, generationY: 9 }` → 0.

  Test `naboSoeskende` for første, midterste, sidste og enebarn (begge `null`).
- [ ] **Step 2:** FAIL → implementér → PASS.
- [ ] **Step 3:** Byg ændringerne ind i `VariantA`:
  - Kickeren hedder »Denne generation« uden ◂ ▸.
  - `'Forrige søskende'`/`'Næste søskende'` (‹ ›, 44 pt) kalder `setFocus` med `naboSoeskende`. De er skjult ved
    `null`.
  - »Børn & grene ▾« bliver »Børn og grene«. Hver børnerække har `'Forrige barn'`/`'Næste barn'`, der ruller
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
- Et tryk på den aktive fane »Dit stamtræ« popper til `index`. Verificér det mod Expo v56-docs for tabs med en
  indlejret `Stack`. Slægterne-fanens `preventDefault` + ark er uændret.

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
  - `buildSnapPath` for en person uden forældre → `[id]` og begge `null`.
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
  `noterSet` ikke. `setFocus` genopbygger allerede `snapPath`/`snapDepth` (`useStore.ts:567`), så Spor behøver
  intet ekstra ved indgang.
- Produces: `useTur(trae: TraeNoegle): { model: Model | null; klar: boolean }` i `useTur.ts`:
  - **Aktivering:** `useFocusEffect` kalder `aktiverTrae(trae)` ved fokus, som `TraeSkaerm.tsx:34`. Oprydningen
    kalder `noterSet(focusId, trae)` (grundregel 5).
  - **Uden grundlag:** `klar` er falsk, når modellen mangler, eller når `trae === 'dit'` og der ingen identitet
    eller offline-valg er (samme betingelse som `foersteGang`, `TraeSkaerm.tsx:71`). Skærmen returnerer så
    `<Redirect href="/dit-stamtrae" />` (eller slægtens `index`).
  - **Indpakning:** `LoadGate` omslutter som i `TraeSkaerm`.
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
- **Vejviseren og den røde rute** kommer begge fra `vejTilMig` og vises kun, når den ikke er `null`. Pillen »Vælg
  dig selv i en profil« og begge hjælpetekster i bunden fjernes.
- **Bundens knaprække:**
  - `` `▲ ${op.name}` `` → `moveSnapGen(-1)`. Ved `null`: `'▲ Sporet stopper her'`, slået fra.
  - `hjemEtiket(trae, meRolle)` → `gaaHjem(trae)`. Slået fra ved fokus === `hjemMaal`.
  - `` `▼ ${ned.name}` `` → `moveSnapGen(1)`. Ved `null`: slået fra på samme måde.

- [ ] **Step 1: Test.** De eksisterende Spor-test flyttes til den nye rute:
  - **Indgang:** Med `morTrae` giver `'Spor'` pathname `'/dit-stamtrae/spor'` og `snapPath` `['404','303','101']`.
  - **Op:** `'▲ Carl Papirsen'` sætter fokus `'303'`.
  - **Mor:**
    - `'Hendes slægt ›'` sætter fokus `'606'` og `snapPath` `['707','606','101']`.
    - En mor uden slægt viser teksten `'slægt ikke i stamtavlen'`, og et tryk på navnet giver `/person/606`.
  - **Hjem:**
    - `'★ Til dig'` fra fokus `'404'` sætter fokus `'101'`.
    - Med `meRolle: 'forfar'` hedder knappen `'★ Til din forfar'`, og `'★ Din forfar er her'` vises ved ankomst.
  - **Senest set:**
    - Efter `'▲ Carl Papirsen'` er `senestSet` uændret.
    - `'‹ Dit stamtræ'` lander på `/dit-stamtrae` med fokus `'303'` og `senestSet[0] === '303'`.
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
- [ ] **Step 2:** Ret det, der fejler. Profilens `dismissTo('/dit-stamtrae')` skal tømme fanens stak til `index`.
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
  export function stiFrem(sti: readonly string[], id: string): string[];   // op eller ned: tilføj
  export function stiVaelg(sti: readonly string[], id: string): string[];  // søskende: erstat sidste
  export function stiTil(sti: readonly string[], indeks: number): string[]; // klik i stien: klip efter indeks
  ```
  *Claudes valg:* Vælger man en søskende, mens stien kun er `[start]`, bliver søskenden det nye startpunkt.

- [ ] **Step 1: Test:**
  - Et barn med to søskende giver tre personer i bogens rækkefølge, `foraelder` = faderen og `overskrift`
    `'Børn af Carl Papirsen'`.
  - En person uden forældre, men med en markering i `parentsUnknown`, giver `foraelder` `null` og `kandidater`
    med `candidate === true`.
  - En barnløs person med markerede uforbundne giver `uforbundne.length > 0`.
  - Med `genCoords` med `lokal: 7` slutter overskriften på `' · 7. slægtled'`.
  - Stien: `stiFrem(['A'],'B')` → `['A','B']`, `stiVaelg(['A','B'],'C')` → `['A','C']` og
    `stiTil(['A','B','C'],0)` → `['A']`.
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
- Produces: `SlaegtledSkaerm({ trae })`. `sti` er lokal state med startværdien `[focusId]`. Hvert skift kalder
  `setFocus(sti.at(-1)!, trae, { noter: false })`.

Skærmens indhold, oppefra:
- **Topbjælke:** `'‹ Dit stamtræ'`/`'‹ Slægtens stamtræ'`, titlen »Slægtled« og hjem-knappen til højre.
- **Stien:** en vandret række knapper `` `Start: ${navn}` ``, `navn` … → `stiTil`.
- **Op:**
  - Er der en forælder: `` `‹ Forældre til ${valgt.name}` `` → `stiFrem(forælder)`.
  - Ellers, med `kandidater`: `'Mulige forældre ›'`, der folder kandidatafsnittet ud.
- **Listen:** Hver række er navn og år, og et tryk giver `stiVaelg`. Ved børn står `` `${antalBoern} børn ›` ``
  → `stiFrem(første barn i bogens orden)`. Den valgte uden børn har `'Uforbundne i næste led ›'`, når
  `uforbundne` ikke er tom.
- **Den valgte** har `'Åbn profil'` og `'⌖ Centrér'`, der giver `sti = [valgt]`.
- **Afsnittene** for kandidater (kuld og kilde) og uforbundne (note, kilde pr. person) gengives som i `VariantB` i
  dag, inklusive teksterne »muligt slægtled« og »Uforbundne — placeret efter slægtled, ikke forældreskab«.

- [ ] **Step 1: Test:**
  - `'Slægtled'` → `/dit-stamtrae/slaegtled`. Listen viser fokus og søskende med fokus valgt.
  - `'‹ Forældre til Alma Prøvesen'` sætter fokus `'303'`. Stien viser `'Start: Alma Prøvesen'` og
    `'Carl Papirsen'`.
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
- Modify: `mobile/src/data/ditStamtrae.ts:14` (`useDitSlaegtsvej` bliver en tynd hook over `sammenlignSvar`)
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
  - `stitrae` 101 → 202 → `'blod'` med 3 trin.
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
- Produces: `SammenlignArk({ aaben, onLuk }: { aaben: boolean; onLuk: () => void })`. Det er et RN `Modal` med
  `animationType="slide"` og `onRequestClose={onLuk}`, samme mønster som `PersonPicker`.

Arkets indhold:
- **Overskrift:** »Er vi i familie?« (`accessibilityRole="header"`, får VoiceOver-fokus ved åbning) og `'Luk'`.
- **Fra og Til:** hver med en `'Skift'`-knap. `accessibilityLabel` er `` `Skift Fra, nu ${navn}` `` og
  `` `Skift Til, nu ${navn}` ``. Knapperne åbner `PersonPicker`.
- **Svaret:** svarkortet efter `SammenlignSvar` og `DitSlaegtsvej` for `'blod'`, i en `ScrollView` med plads over
  knapperne.
- **Knapper:**
  - `` `Vis ${til.name} i træet` `` → `setFocus(til.id, 'dit')` + luk.
  - Luk sker med `'Luk'` eller nedstryg. Begge bevarer træets rulleposition, fordi træet ikke unmountes.
- **`?til=`:**
  - Et link sætter `setDitStart(null)` og `setDitTil(id)` og åbner arket.
  - Ved lukning ryddes parameteren, og det samme link åbner arket igen. Testene `slaegtsnavigation.test.tsx:686`
    og `:762` består stadig.

- [ ] **Step 1: Test:**
  - `vis('/dit-stamtrae?til=202')` viser `'JA · 3 LED'`, og `'Denne generation'` findes under arket.
  - `'Luk'` lukker arket med fokus uændret.
  - `'Vis Bertel Eksempelsen i træet'` sætter fokus `'202'`.
  - `'Skift Fra, nu Alma Prøvesen'` → Carl Papirsen giver `'JA · 2 LED'` med fokus uændret.
  - Et ukendt `til` viser arket i før-valg.
  - Profilens »Slægtskab« uden identitet går til `/slaegtskab`.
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
  - `!parentsUnknown[id]` (de uforbundne hører til slægten),
  - `!(genCoords[id]?.length)` (har personen et slægtled, er den født i slægten).

  `load.ts` udfylder `FamilieRoller` fra alle medlemsrækker, før kanterne afledes: `PR` er partner, og `CR` er
  barn. Det gælder også familier uden synlig forælder.

- [ ] **Step 1: Test** `erIndgiftet`:
  - Kun partner → `true`.
  - Partner + barn → `false`.
  - Kun barn → `false`.
  - Et linjehoved med kun partner → `false`.
  - Kun partner med en `parentsUnknown`-markering → `false`.
  - Kun partner med et `genCoords`-slægtled → `false`.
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
- Produces: når `trae === 'slaegt'` og fokus er indgiftet:
  - **Fokus** skjuler bedsteforældre, forældre og søskende og viser `'Indgiftet i slægten'` + `'Åbn profil'`.
    Ægteskaber og børn vises.
  - **Spor:** sporet bliver `[fokus, …sporHale(model, fokus)]` på dybde 0, og ▲ er slået fra med teksten
    `'▲ Sporet stopper her'`.
  - **Slægtled** viser hverken `'‹ Forældre til …'` eller `'Mulige forældre ›'`.
  - **»Hendes slægt: [navn] ›«** vises kun, når en anden tilgængelig slægt i `data/slaegter.ts` har personen. Det
    er ingen i dag, så der er ingen kode ud over en hjælper, der returnerer `null`.

  Dit stamtræ er uændret.

- [ ] **Step 1: Test** med en fixture, hvor Frida kun er partner:
  - `vis('/slaegt/reventlow/stamtrae?fokus=606')` viser `'Indgiftet i slægten'` og ingen `'Far ▲'`.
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
- **`hjemMaal(s, 'slaegt')`:** linjen er `s.activeLinje`, hvis fokus hører til den
  (`kanoniskeLinjerPrPerson(model.lineage)[fokus]`), og ellers den første linje i listen. Resultatet er linjens
  stamfader (`linjernesStamfaedre(model)`). Uden linje er det `slaegtensStamfader(model) ?? rootId`.
- **Slægtens side:** Hver linje (`synligeLinjer(model.lineage.list)`, bogens orden) står som et link til
  `{ pathname: '/slaegt/[slug]/stamtrae', params: { slug, fokus: headId, linje } }`. Stamtræruten kalder
  `pickLinje(linje, headId)` én gang pr. `loadEpoch`, samme mønster som `fokus` (`TraeSkaerm.tsx:33-45`).
- **Topbjælken i Slægtens stamtræ:** `TopBar` med ‹ tilbage, titlen »Slægtens stamtræ« og
  `{fokusnavn} ▾` (»Gå til person«, som i 1.3). Rækken »Viser … Skift ▾«, linjeknapperne, `LinjeChip`, `pickLinje`
  i UI og `clearLinje` fjernes, når de ikke længere bruges.
- **Hjem-knappen** vises nu også i Slægtens stamtræ: i Fokus' turrække, i Spors bund og i Slægtleds topbjælke.
- **Spor i Slægtens stamtræ:** vejviser og rød rute via `vejTilMig` (vises kun, når der er en vej). ★ DIG-mærket
  bevares.

- [ ] **Step 1: Test** `hjemMaal(…, 'slaegt')`:
  - En person i linje II → linje II's stamfader.
  - En person i to linjer med `activeLinje` = den anden → den andens stamfader.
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

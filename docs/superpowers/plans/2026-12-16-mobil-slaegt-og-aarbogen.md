# Mobil stamtræ trin A: Familie | Slægt og Aarbogen — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Dit stamtræ får en svævende skifter Familie | Slægt og knappen »I familie?«; Slægtens stamtræ viser kun
Aarbogen.

**Architecture:** Visningerne (`VariantA` = Familie, `VariantB` = Aarbogen, `VariantC` = Slægt) bevares med deres
interne id'er (`familie`, `slaegtled`, `generationer`). Bundlinjen afløses af en ny komponent `Skifter` (kun Dit
stamtræ). Slægtens træ-plads starter i `slaegtled`, og `TraeSkaerm` tegner altid `VariantB` for `trae === 'slaegt'`.
Tre ikoner tegnes i én fælles stil med en `baggrund`-egenskab.

**Tech Stack:** Expo 56 / React Native 0.85, react-native-svg, react-native-reanimated 4.3, zustand, jest-expo +
@testing-library/react-native.

**Spec:** `docs/superpowers/specs/2026-12-16-mobil-slaegt-og-aarbogen-design.md` (godkendt 16/12). Læs den før hver
task; ikonmålene står i dens tabel »Ikonerne«.

**Udgangspunkt:** prøven fra 16/12 (markeret `PRØVE`) er gemt som
`/Users/johanreventlow/.claude/jobs/428bc946/tmp/spike-trin-a.patch` (diff mod `c9c39d67`-tidens filer
`TraeSkaerm.tsx`, `stamtrae/Bundlinje.tsx`, `stamtrae/ikoner.tsx`). **Før Task 1** sætter den overordnede session
prøven til side, så arbejdsmappen er ren (`git status --short` tom); implementeren læser patchen som reference og
genskaber kun det, planen beder om. Hver commit skal bygge (`tsc` ren). Efter sidste task må
`grep -rn "PRØVE\|Proeve\|Bundlinje" mobile/src` intet finde.

## Global Constraints

- Kun `mobile/` og docs. Ingen ændring i `packages/`, `web/` eller databasen.
- Synlige tekster præcis: »Familie«, »Slægt«, »I familie?«, »Aarbogen«, »Børn«.
- VoiceOver-etiketter præcis: »Familie – familien omkring personen«, »Slægt – op og ned gennem slægten«, »Find
  familieforbindelse« (knappen, med `expanded`).
- »I familie?« i `Colors.bordeaux` på `Colors.surfaceRaised`; skifterens ikke-valgte side i `Colors.inkMuted`, valgt
  side `Colors.onBordeaux` på `Colors.bordeaux`.
- Alle trykflader mindst `NavigationSize.pressTarget` (44 pt) høje.
- Ikoner: viewBox `0 0 24 24`, ingen gennemsigtighed (ingen `opacity`/`fillOpacity`), farver fra `bland(farve, baggrund, t)`.
- Kommandoform (worktree-vagten): én enkel kommando pr. Bash-kald, kør fra worktree-roden
  `/Users/johanreventlow/TypeScript/danmarksadelsaarbog/.claude/worktrees/stamtrae-fase1`; ingen `cd`, `&&`-kæder med
  `cd`, heredocs eller `git -C`. `git add` og `git commit` som to kald.
- Test-kommandoer: `npx jest --rootDir mobile <sti>` og `npx tsc --noEmit -p mobile/tsconfig.json` (tests:
  `npx tsc --noEmit -p mobile/tsconfig.test.json`, hvis filen findes; ellers dækker den første).
- Commits: Conventional Commits, dansk, `(#714)` i emnet, ingen Claude-attribution, ingen push.

## Review Focus

1. **Gammel tilstand med Dit stamtræ i `slaegtled`** (fx `useStore.setState({ visning: 'slaegtled' })`): Dit stamtræ
   skal vise Familie, ikke Aarbogen. Test i Task 3.
2. **Link med `?fokus=` til Slægtens stamtræ:** åbner Aarbogen med den person i midten. Test i Task 3.
3. **Stor tekst / smal skærm:** »I familie?« falder tilbage til kun ikon, i stedet for at klippe navnet eller skubbe
   skifteren. Test i Task 2.
4. **Slægt-båndet over gitteret:** hjælpetekst før vejbeskrivelse, og båndet ligger før `generationer-gitter` i træet.
   Test i Task 3.
5. **Tomme tilstande uden bundlinje:** Slægtens stamtræ uden personer viser »Ingen personer tilgængelige« uden skifter
   og uden knap; Dit stamtræ uden fokus viser søgefeltet. Test i Task 3.

---

### Task 1: Ikonerne Familie, Slægt og I familie?

**Files:**
- Modify: `mobile/src/components/stamtrae/ikoner.tsx`
- Modify (minimalt, filen slettes i Task 3): `mobile/src/components/stamtrae/Bundlinje.tsx`
- Test: `mobile/src/components/stamtrae/__tests__/ikoner.test.tsx`

**Interfaces:**
- Produces: `export type StamtraeIkonProps = { color: string; size: number; baggrund: string }` og
  `FamilieIkon`, `SlaegtIkon`, `IFamilieIkon`, alle `(props: StamtraeIkonProps) => JSX.Element`.
  Det gamle stregtegnede `FamilieIkon` erstattes. `GenerationerIkon`, `SlaegtledIkon` og `SlaegtskabIkon` bliver
  stående, til Task 3 fjerner dem sammen med bundlinjen.

- [ ] **Step 1: Skriv de fejlende tests** (i den eksisterende test »ikonerne tegnes med den givne farve« fjernes kun
  `FamilieIkon` fra listen; `GenerationerIkon`, `SlaegtledIkon` og `SlaegtskabIkon` bliver der til Task 3. Skjoldtesten
  bliver):

```tsx
const BG = '#fbf8f1';
test.each(['FamilieIkon', 'SlaegtIkon', 'IFamilieIkon'] as const)('%s tegnes fast i farven og blandinger mod baggrunden', (navn) => {
  const Ikon = jest.requireActual<typeof import('../ikoner')>('../ikoner')[navn];
  const ikon = render(<Ikon color={FARVE} size={24} baggrund={BG} />);
  expect(ikon.UNSAFE_getByType(Svg).props).toMatchObject({ width: 24, height: 24, viewBox: '0 0 24 24' });
  const former = [...ikon.UNSAFE_queryAllByType(Path), ...ikon.UNSAFE_queryAllByType(Circle)];
  const farver = former.flatMap(({ props }) => [props.stroke, props.fill]).filter((f) => f && f !== 'none');
  expect(farver).toContain(FARVE);       // forreste figur i fuld farve
  expect(farver).toContain(BG);          // luftkanten
  for (const { props } of former) { expect(props.opacity).toBeUndefined(); expect(props.fillOpacity).toBeUndefined(); }
});
test('Slægt har 13 figurer i rækkerne 6-4-2-1', () => {
  const { SlaegtIkon } = jest.requireActual<typeof import('../ikoner')>('../ikoner');
  const hoveder = render(<SlaegtIkon color={FARVE} size={24} baggrund={BG} />).UNSAFE_queryAllByType(Circle)
    .filter(({ props }) => props.fill !== BG);
  expect(hoveder).toHaveLength(13);
});
test('I familie? har to figurer og et spørgsmålstegn', () => {
  const { IFamilieIkon } = jest.requireActual<typeof import('../ikoner')>('../ikoner');
  const ikon = render(<IFamilieIkon color={FARVE} size={24} baggrund={BG} />);
  expect(ikon.UNSAFE_queryAllByType(Path).some(({ props }) => props.d?.startsWith('M10 9.6a2 2'))).toBe(true);
});
```

- [ ] **Step 2: Kør testen og se den fejle**
  Run: `npx jest --rootDir mobile mobile/src/components/stamtrae/__tests__/ikoner.test.tsx`
  Expected: FAIL (`SlaegtIkon`/`IFamilieIkon` findes ikke; `FamilieIkon` mangler `BG`).

- [ ] **Step 3: Implementér** `FamilieIkon` (variant G), `SlaegtIkon` (variant F) og `IFamilieIkon` (variant 2 med
  skaleringen fra 2b: figurer `Figur(4.6, 11.9, s 1.2)` og `Figur(19.4, 11.9, s 1.2)`; spørgsmålstegnet i en `G` med
  `transform="translate(12 2.6) scale(1.05) translate(-12 -7.6)"`). Brug prøvens `bland` og `Figur` (luftkant: samme
  former i baggrundsfarve, `strokeWidth` 1.8, tegnet før figuren) og målene i specens tabel. Prikken under
  spørgsmålstegnet er en `Circle` med `fill={color}`; den tæller ikke som hoved i Slægt-testen, fordi den kun findes i
  `IFamilieIkon`. I `Bundlinje.tsx` rettes kun Familie-posten, så den giver det nye ikon
  `baggrund={valgt ? Colors.bordeaux : Colors.surfaceRaised}` — det mindste, der holder `tsc` ren.

- [ ] **Step 4: Kør testen og tsc**
  Run: `npx jest --rootDir mobile mobile/src/components/stamtrae` → Expected: PASS (også `Bundlinje.test.tsx`).
  Run: `npx tsc --noEmit -p mobile/tsconfig.json` → Expected: ingen fejl.

- [ ] **Step 5: Commit**

```bash
git add mobile/src/components/stamtrae/ikoner.tsx mobile/src/components/stamtrae/Bundlinje.tsx mobile/src/components/stamtrae/__tests__/ikoner.test.tsx
git commit -m "feat(mobil): ikonerne Familie, Slægt og I familie? i fælles figurstil (#714)"
```

### Task 2: Skifteren Familie | Slægt med »I familie?«

**Files:**
- Create: `mobile/src/components/stamtrae/Skifter.tsx`
- Create: `mobile/src/components/stamtrae/__tests__/Skifter.test.tsx`

**Interfaces:**
- Consumes: `FamilieIkon`, `SlaegtIkon`, `IFamilieIkon` fra Task 1.
- Produces:
  ```ts
  export function Skifter(props: {
    visning: 'familie' | 'generationer';
    onVisning: (v: 'familie' | 'generationer') => void;
    slaegtskab: { aaben: boolean; onPress: () => void };
    slaegtskabRef?: Ref<View>;
    onLayout?: (e: LayoutChangeEvent) => void;
  }): JSX.Element
  ```

- [ ] **Step 1: Skriv de fejlende tests** i `Skifter.test.tsx`:
  - `'skifteren er to faner, og den valgte er markeret'`: render med `visning="familie"`;
    `getByRole('tablist')`; `getByRole('tab', { name: 'Familie – familien omkring personen', selected: true })`;
    `getByRole('tab', { name: 'Slægt – op og ned gennem slægten', selected: false })`; `getByText('Familie')`,
    `getByText('Slægt')`; `queryByRole('button', { name: /Slægtled/ })` er `null`.
  - `'et tryk på Slægt vælger generationer'`: `fireEvent.press(getByRole('tab', { name: /^Slægt/ }))` →
    `onVisning` kaldt med `'generationer'`.
  - `'I familie? er en knap med navn og udvidet-tilstand'`: `getByRole('button', { name: 'Find familieforbindelse',
    expanded: false })`; `getByText('I familie?')`; press → `slaegtskab.onPress` kaldt; rerender med `aaben: true` →
    `expanded: true`, og knappens `accessibilityState.selected` er `undefined`.
  - `'I familie? viser kun ikonet, når navnet ikke kan være der'`: affyr layout-hændelser (`fireEvent(el, 'layout',
    { nativeEvent: { layout: { width, height: 50, x: 0, y: 0 } } })`) på `testID="skifter-raekke"` (bredde 320),
    `testID="skifter-faner"` (bredde 220) og den usynlige målekopi `testID="ifamilie-maal"` (bredde 130) → `queryByText
    ('I familie?')` er `null` (den synlige; målekopien er skjult for tilgængelighed og findes kun med
    `includeHiddenElements`), og knappens etiket er stadig »Find familieforbindelse«. Med rækkebredde 400 →
    `getByText('I familie?')`.

- [ ] **Step 2: Kør testen og se den fejle**
  Run: `npx jest --rootDir mobile mobile/src/components/stamtrae/__tests__/Skifter.test.tsx`
  Expected: FAIL (`Cannot find module '../Skifter'`).

- [ ] **Step 3: Implementér `Skifter`** ud fra prøvens svævende layout (`styles.svaev`, `skifter`, `side`,
  `iFamilieKnap`) uden prøvens bordeaux-sammenligningsrække:
  - Fanerne: `accessibilityRole="tablist"` på pillen, `tab` + `accessibilityState={{ selected }}` + hint `"1 af 2"` /
    `"2 af 2"` på siderne; ikonet får `baggrund` = sidens baggrund.
  - **Glidende knop:** en `Animated.View` (reanimated) med `position: 'absolute'`, bordeaux, `borderRadius:
    Radius.round`, bag fanernes indhold; dens `left`/`width` følger den valgte fanes målte `onLayout`-ramme via
    `withTiming(..., { duration: 220 })` (reanimated 4's standard `reduceMotion: ReduceMotion.System` giver brat skift
    ved reduceret bevægelse). Før målingen findes, tegnes den valgte fanes baggrund direkte (som prøven), så første
    billede aldrig mangler markering.
  - **Navn-fallback:** navnet vises, når `raekkeBredde − fanerBredde − Space[3] − 2·Space[4] ≥ maalBredde`, hvor
    `maalBredde` er bredden af en usynlig kopi af knappen med ikon + navn (`position: 'absolute'`, `opacity: 0`,
    `pointerEvents="none"`, `accessibilityElementsHidden`, `importantForAccessibility="no-hide-descendants"`). Så længe
    en af de tre bredder mangler, vises navnet.

- [ ] **Step 4: Kør testen og se den bestå**
  Run: `npx jest --rootDir mobile mobile/src/components/stamtrae/__tests__/Skifter.test.tsx`
  Expected: PASS. `npx tsc --noEmit -p mobile/tsconfig.json` → ingen fejl (`Skifter` bruges endnu ikke).

- [ ] **Step 5: Commit**

```bash
git add mobile/src/components/stamtrae/Skifter.tsx mobile/src/components/stamtrae/__tests__/Skifter.test.tsx
git commit -m "feat(mobil): svævende skifter Familie | Slægt og knappen »I familie?« (#714)"
```

### Task 3: Dit stamtræ med skifteren, Slægtens stamtræ som Aarbogen

**Files:**
- Modify: `mobile/src/components/TraeSkaerm.tsx` (skærmkroppen ca. l. 160-245, `VariantA` l. 248-420, `VariantC`s bånd,
  `Visningsoverskrift`, styles)
- Modify: `mobile/src/store/useStore.ts:162-191` (`tomtTrae`, `startTraeer`, init l. 351)
- Modify: `mobile/src/app/(tabs)/(slaegter)/slaegt/[slug]/index.tsx:38`
- Modify: `mobile/src/components/stamtrae/ikoner.tsx` (fjern `GenerationerIkon`, `SlaegtledIkon`, `SlaegtskabIkon`)
- Delete (`git rm`, eget kald): `mobile/src/components/stamtrae/Bundlinje.tsx`,
  `mobile/src/components/stamtrae/__tests__/Bundlinje.test.tsx`
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`, `mobile/src/store/__tests__/useStore.fokus.test.ts`,
  `mobile/src/components/stamtrae/__tests__/ikoner.test.tsx` (fjern de tre gamle ikoner fra listen)

**Interfaces:**
- Consumes: `Skifter` fra Task 2.
- Produces: `tomtTrae(visning?: Visning): TraeTilstand` (standard `'familie'`). Slægtens plads starter i
  `'slaegtled'` både i `startTraeer` og i den tomme starttilstand.

- [ ] **Step 1: Ret og skriv de fejlende tests.**
  - `useStore.fokus.test.ts` »pladsskift bevarer …«: første `aktiverTrae('slaegt')` forventer `visning: 'slaegtled'`.
  - `slaegtsnavigation.test.tsx`: konstanterne bliver `FAMILIE = 'Familie – familien omkring personen'`,
    `SLAEGT = 'Slægt – op og ned gennem slægten'` (omdøb `GENERATIONER`), `SLAEGTLED` fjernes. Fanerne findes med
    `getByRole('tab', …)` i stedet for `button`. Tests, der trykker `SLAEGTLED` i Dit stamtræ, flyttes til
    `/slaegt/reventlow/stamtrae` uden tryk (Aarbogen er eneste visning); tests, der trykker `FAMILIE`/`GENERATIONER` i
    Slægtens stamtræ, flyttes til `/dit-stamtrae`. Ingen test må forsvinde uden at dens påstand står et andet sted.
  - Nye tests:
    - `'Slægtens stamtræ viser kun Aarbogen'`: `vis('/slaegt/reventlow/stamtrae')` → titlen `Aarbogen`
      (`getByRole('header', { name: 'Aarbogen' })` eller topbjælkens titeltekst); ingen `tablist`; ingen knap »Find
      familieforbindelse«; Aarbogens kolonner er synlige (brug et eksisterende Slægtled-kendetegn, fx slægtledstallet).
    - `'link med ?fokus= til Slægtens stamtræ åbner Aarbogen ved personen'`: `vis('/slaegt/reventlow/stamtrae?fokus=<id>')`
      → personen er valgt i Aarbogen; ingen `tablist`.
    - `'Dit stamtræ i en gammel Slægtled-tilstand viser Familie'`: `useStore.setState({ visning: 'slaegtled' })` før
      `vis('/dit-stamtrae')` → Familie-fanen er tegnet, og Aarbogens kendetegn er ikke.
    - `'Slægt-båndet står over gitteret med hjælpeteksten først'`: i Slægt er `generationer-baand` før
      `generationer-gitter` i træet, og båndets første tekst er »↕ generationer · ↔ søskende · ↔ over dig: far / mor«.
    - `'Familie har ingen visningsoverskrift, og børnerækken hedder Børn'`: `queryByRole('header', { name: /Familie/ })`
      er `null`; `getByText('Børn')`; `queryByText('Børn og grene')` er `null` (erstatter l. 753-755 og 2246).
    - Slægtssidens kort: `['Aarbogen', '/slaegt/reventlow/stamtrae']` i stedet for `'Stamtræ'` (l. 188, 396, 408).
    - Tomme tilstande (l. 2219-2241): Dit stamtræ itererer over `[FAMILIE, SLAEGT]`; Slægtens stamtræ uden personer
      viser »Ingen personer tilgængelige« uden faner og uden knap.

- [ ] **Step 2: Kør og se dem fejle**
  Run: `npx jest --rootDir mobile mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx mobile/src/store/__tests__/useStore.fokus.test.ts`
  Expected: FAIL på de nye/rettede tests.

- [ ] **Step 3: Implementér.**
  - Store: `tomtTrae(visning = 'familie')`; `slaegt: { ...traeMedStart(model, stamfader, rootId), visning: 'slaegtled' }`
    i `startTraeer`; `traeer: { dit: tomtTrae(), slaegt: tomtTrae('slaegtled') }`.
  - `TraeSkaerm`: `const vist = trae === 'slaegt' ? 'slaegtled' : visning === 'generationer' ? 'generationer' :
    'familie'` styrer, hvilken variant tegnes. `Skifter` tegnes kun for `trae === 'dit'` (med `visning={vist}`); for
    Slægtens træ tegnes ingen bundkontrol, og bundhøjden er `0` (`const bundH = trae === 'dit' ? bundlinjeH : 0`, brugt
    i alle tre varianters bundpadding). Fjern prøvens `shadowOpacity`-hack: `bundKontroller` får ingen baggrund eller
    skygge (skifteren har sin egen); behold prøvens `backgroundColor: Colors.surfaceGround` på Slægt-beholderen.
  - Topbjælken i Slægtens træ: `title="Aarbogen"`; søgefelt og linjechips uændrede.
  - `VariantA`: fjern `<Visningsoverskrift>Familier</Visningsoverskrift>` og funktionen `Visningsoverskrift`;
    `CenterKicker text="Børn"`.
  - `VariantC`: behold prøvens flyttede bånd (over `generationer-gitter`, hjælpetekst før vej), og ret dens kommentar
    til den endelige form (ingen `PRØVE`).
  - Slægtssiden l. 38: `{ etiket: 'Stamtavle', titel: 'Aarbogen', tekst: 'Slægten som i bogen', href: … }`.

- [ ] **Step 4: Kør hele mobil-suiten og tsc**
  Run: `npx jest --rootDir mobile` → Expected: alle grønne.
  Run: `npx tsc --noEmit -p mobile/tsconfig.json` → Expected: ingen fejl.
  Run: `grep -rn "PRØVE\|Proeve\|Bundlinje" mobile/src` → Expected: intet.

- [ ] **Step 5: Commit**

```bash
git rm mobile/src/components/stamtrae/Bundlinje.tsx mobile/src/components/stamtrae/__tests__/Bundlinje.test.tsx
git add mobile/src/components/TraeSkaerm.tsx mobile/src/store/useStore.ts "mobile/src/app/(tabs)/(slaegter)/slaegt/[slug]/index.tsx" mobile/src/components/stamtrae/ikoner.tsx mobile/src/components/stamtrae/__tests__/ikoner.test.tsx mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx mobile/src/store/__tests__/useStore.fokus.test.ts
git commit -m "feat(mobil): Dit stamtræ med Familie | Slægt, Slægtens stamtræ som Aarbogen (#714)"
```

### Task 4: Spec revision 8

**Files:**
- Modify: `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md`

- [ ] **Step 1:** Tilføj »Revision 8 (16/12)« øverst i revisionslisten med henvisning til
  `2026-12-16-mobil-slaegt-og-aarbogen-design.md`, og ret de afsnit, der nu er forkerte: bundlinjen (→ skifteren),
  »Åbn profil«/fokuskort er uændret, tabellen »To udgaver af samme træ« (Dit: Familie + Slægt; Slægtens: Aarbogen),
  ikonerne, »Børn og grene« → »Børn«, overskriften »Familier« fjernet, Slægt-båndet over gitteret.
- [ ] **Step 2: Commit** (`[skip ci]`, ren docs):

```bash
git add docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md
git commit -m "docs(spec): stamtræets UX-spec rev. 8 – Familie | Slægt og Aarbogen (#714) [skip ci]"
```

## Efter sidste task

Telefontest (projektejeren): Release-build fra `mobile/` (`npx expo run:ios --device --configuration Release`), begge
træer, standardtekst og største tekst, VoiceOver på skifteren og »I familie?«.

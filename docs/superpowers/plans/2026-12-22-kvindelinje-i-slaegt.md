# Mandslinje og kvindelinje i Slægt – implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Læseren kan i Dit stamtræ → Slægt vælge mellem Mandslinje (far først) og Kvindelinje (mor først).

**Architecture:** Et felt `sporLinje` indgår i navigationens tilstand (`NavTilstand`, `TraeTilstand`). De rene regler (standardforælder, sideorden, »ned«) får det som obligatorisk parameter, så swipe, vejviser og rød streg følger samme regel. Storen ejer valget og gemmer det på enheden; en lille vælger over gitteret skifter det.

**Tech Stack:** TypeScript, React Native/Expo 58, zustand, AsyncStorage, jest + @testing-library/react-native.

**Spec:** `docs/superpowers/specs/2026-12-22-kvindelinje-i-slaegt-design.md`

## Global Constraints

- Kun `mobile/` og `docs/`. Ingen ændringer i `packages/`, `web/` eller databasen.
- Mandslinje opfører sig som i dag. Eksisterende forventninger om sti, side og vej må ikke ændres; kun argumenter og tilstandsfelter tilføjes i testene. Undtaget er hjælpeteksten og notens placering (Task 3 og 4).
- Mandslinjens forbrug af vejviserens budget (4000) må ikke stige.
- Etiketter: »Mandslinje«, »Kvindelinje«. VoiceOver: »Mandslinje – far først«, »Kvindelinje – mor først«.
- Vælger og bånd må tilsammen koste gitteret højst 20 pt mere end båndet i dag. Trykflade mindst 44 pt.
- `Mono` tegner aldrig under 11 pt, uanset `size`.
- Opdigtede navne og datoer i tests. Danske kommentarer og commits; ingen Claude-attribution.
- Læs https://docs.expo.dev/versions/v58.0.0/ før brug af et Expo-API, der ikke allerede bruges i filen.
- Kommandoer køres fra worktree-roden, én ad gangen. Test: `npm run test -w mobile -- <sti>`. Typetjek: `npx tsc --noEmit -p mobile/tsconfig.json` og `npx tsc --noEmit -p mobile/tsconfig.test.json`.
- Mangler `node_modules`, køres `npm ci` fra roden først.

## Review Focus

1. Skift af linje, mens gitteret stadig ruller lodret eller vandret: fokuspersonen skal blive den samme (Task 4).
2. Hurtigt skift frem og tilbage: samme sti som før første skift, uden læserens gamle swipes (Task 2).
3. Fokusperson uden registrerede forældre: vælgeren virker, og sporet begynder ved personen (Task 1 og 2).
4. AsyncStorage fejler ved læsning eller skrivning: Mandslinje ved læsefejl, og valget gælder stadig i sessionen ved skrivefejl (Task 2).
5. Stor tekst på telefonen: vejbeskrivelsen må ikke ligge oven i vælgeren (Task 4).

## Filer

| Fil | Ansvar |
|---|---|
| `mobile/src/data/sporLinje.ts` (ny) | Typen og tolkning af den gemte værdi |
| `mobile/src/data/foraeldreSider.ts` | Sideorden og standardforælder pr. linje |
| `mobile/src/data/selectors.ts` | Opstigning, »ned«, hale og cache pr. linje |
| `mobile/src/data/navigation.ts`, `vejviser.ts` | Læser linjen fra tilstanden |
| `mobile/src/store/useStore.ts` | Ejer, skifter og gemmer valget |
| `mobile/src/components/ForaelderRaekke.tsx` | Træk afbrydes ved skift; noten ved MOR |
| `mobile/src/components/stamtrae/SporLinjeVaelger.tsx` (ny) | Vælgeren |
| `mobile/src/components/TraeSkaerm.tsx`, `generationerGeometri.ts` | Placering, bånd og mål |

---

### Task 1: Reglerne kender linjen

**Files:**
- Create: `mobile/src/data/sporLinje.ts`
- Modify: `mobile/src/data/{foraeldreSider,selectors,navigation,vejviser}.ts`, `mobile/src/store/useStore.ts` (felt og kald), `mobile/src/components/{ForaelderRaekke,TraeSkaerm}.tsx` (kald og `useMemo`-afhængigheder)
- Test: `mobile/src/data/__tests__/sporLinje.test.ts` (ny); tilpas `foraeldreSider`, `navigation`, `selectors`, `sporBogensOrden`, `sporNed`, `vejviser`, `ForaelderRaekke`, `useStore.*` og `slaegtsnavigation`

**Interfaces – Produces:**

```ts
// sporLinje.ts
export type SporLinje = 'mand' | 'kvinde';
export function parseSporLinje(v: string | null): SporLinje; // kun 'kvinde' giver 'kvinde'; alt andet 'mand'
// foraeldreSider.ts
export function foraeldreSider(model: Model, barn: string, vistForaelder: string | null, sporLinje: SporLinje, tael?: Tael): ForaelderSide[];
export function standardForaelder(model: Model, barn: string, sporLinje: SporLinje): string | null;
// selectors.ts
export function buildSnapPath(model: Model, fid: string, fallbackRootId: string | null, sporLinje: SporLinje, valg?: ForaeldreValg): { path: string[]; depth: number };
export function opstigning(model: Model, fid: string, sporLinje: SporLinje, valg?: ForaeldreValg, tael?: Tael): string[];
export function nedBarn(model: Model, parentId: string, sporLinje: SporLinje, tael?: Tael): string | null;
export function sporHale(model: Model, fra: string | undefined, sporLinje: SporLinje, tael?: Tael): string[];
// navigation.ts
export type NavTilstand = { snapPath: string[]; snapDepth: number; foraeldreValg: ForaeldreValg; sporLinje: SporLinje };
```

`TraeTilstand` får `sporLinje: SporLinje`; `tomtTrae` sætter `'mand'`.

- [ ] **Step 1: Skriv de fejlende tests** i `sporLinje.test.ts`. Opdigtet træ: Olav → Karl; Gro → Else → Ida; Ida er barn af Karl og Else; Ida har sønnen Per (barn: Tor, som har barnet Ulf) og datteren Maja (barn: Liv). Gro har ingen forældre.

```ts
test('standardforælder og opstigning', () => {
  expect(standardForaelder(m, 'ida', 'mand')).toBe('karl');
  expect(standardForaelder(m, 'ida', 'kvinde')).toBe('else');
  expect(opstigning(m, 'ida', 'mand')).toEqual(['olav', 'karl', 'ida']);
  expect(opstigning(m, 'ida', 'kvinde')).toEqual(['gro', 'else', 'ida']); // stopper ved Gro
});
test('uden mor bruges parentId; uden forældre begynder sporet ved personen', () => {
  expect(standardForaelder(m, 'karl', 'kvinde')).toBe('olav');
  expect(standardForaelder(m, 'gro', 'kvinde')).toBeNull();
  expect(buildSnapPath(m, 'gro', null, 'kvinde').depth).toBe(0);
});
test('sideordenen vender', () => {
  expect(foraeldreSider(m, 'ida', null, 'mand').map((s) => s.rolle)).toEqual(['far', 'mor']);
  expect(foraeldreSider(m, 'ida', null, 'kvinde').map((s) => s.rolle)).toEqual(['mor', 'far']);
});
test('ned: datter med børn før søn med længere kæde', () => {
  expect(nedBarn(m, 'ida', 'mand')).toBe('per');
  expect(nedBarn(m, 'ida', 'kvinde')).toBe('maja');
});
test('halecachen blander ikke linjerne', () => {
  const tael = { n: 0, max: 1e6 };
  expect(sporHale(m, 'ida', 'mand', tael)[0]).toBe('per');
  expect(sporHale(m, 'ida', 'kvinde', tael)[0]).toBe('maja');
});
test('en restvej fra den anden linje afvises', () => {
  const s = buildSnapPath(m, 'ida', null, 'mand');
  const t: NavTilstand = { snapPath: s.path, snapDepth: s.depth, foraeldreValg: {}, sporLinje: 'mand' };
  expect(restFra(findVej(m, t, 'ulf')!, { ...t, sporLinje: 'kvinde' })).toBeNull();
});
test.each(['mand', 'kvinde'] as const)('hver vej kan udføres i %slinjen', (sporLinje) => {
  for (const fra of m.persons) for (const til of m.persons) {
    const s = buildSnapPath(m, fra.id, null, sporLinje);
    let t: NavTilstand = { snapPath: s.path, snapDepth: s.depth, foraeldreValg: {}, sporLinje };
    const vej = findVej(m, t, til.id);
    if (!vej) continue;
    for (const { handling } of vej.trin) t = anvendHandling(m, t, handling)!;
    expect(t.snapPath[t.snapDepth]).toBe(til.id);
  }
});
```

Tilføj også, så testen ovenfor ikke kan bestå uden veje: for fra ∈ {ida, per, tor, ulf, maja, liv} og til ∈ {olav, karl, gro, else} er `findVej` ikke `null` i begge linjer.

Lås mandslinjens budget: aflæs **før** ændringen `tael.n` for én fast vej i `vejviser.test.ts` (kald `findVej` med `opts.tael`), og skriv tallet som forventning for `'mand'`.

Tilføj også: `parseSporLinje` for `'kvinde'`, `null` og `'x'`; efter skift fra Else til Karl i kvindelinjen følger opstigningen over Karl hans mor, når træet får en; to mødre → `standardForaelder` er første side; en forælder med `koen: null` står sidst i begge linjer; og `standardForaelder(m, b, 'kvinde') === foraeldreSider(m, b, null, 'kvinde')[0].id` for alle børn med mor.

- [ ] **Step 2: Kør testen.** Forventet: FAIL (modul `../sporLinje` findes ikke).
- [ ] **Step 3: Implementér.**
  - `foraeldreSider.ts`: rolleorden pr. linje: mand `far 0, mor 1, forælder 2`; kvinde `mor 0, far 1, forælder 2`. Resten af sorteringen er uændret.
  - `standardForaelder`: mand → `model.byId[barn]?.parentId ?? null`. Kvinde → første side med `rolle === 'mor' && gyldig` fra `foraeldreSider` **uden** tæller; ellers `parentId`.
  - Undgå cyklus: `foraeldreSider.ts` må ikke længere importere fra `selectors.ts`. Flyt mobilens `parentsOf` til en ny fil `mobile/src/data/foraeldre.ts` og importér og re-eksportér den i `selectors.ts` (som selv bruger den). Den nye fil importerer kun typer.
  - `opstigning`: et gyldigt valg vinder; ellers `standardForaelder`. Debitering uændret (1 pr. led).
  - `nedBarn`: den foretrukne pulje er `koen === 'mand'` hhv. `'kvinde'`.
  - `soegeCache.hale` nøgles på `${sporLinje}|${fra}`.
  - `navigation.ts` og `vejviser.ts`: send `t.sporLinje` i alle kald; i `ruteTekst`, `skiftTekst` og `vejRute` fra den `t`, funktionen allerede har. `sammeTilstand` og `noegle` medtager feltet.
  - `useStore.ts`: alle `buildSnapPath`-kald og `NavTilstand`-objekter bruger det pågældende træs `sporLinje`. Tilføj feltet i de eksplicitte feltlister i `overgangsTraeer` (`slot`) og `aktiverTrae`. `traeMedStart(model, focusId, rootId, sporLinje)` sætter feltet; `kanoniser` sender `t.sporLinje`; `startTraeer` sender indtil Task 2 `'mand'`.
  - `ForaelderRaekke` og `VariantC` læser `sporLinje` fra storen og har den i afhængighederne for `sider` og `way/rute`.
- [ ] **Step 4: Tilpas eksisterende tests** med `'mand'` og `sporLinje: 'mand'`. Ingen forventede værdier ændres.
- [ ] **Step 5: Kør** hele `mobile`-suiten og begge typetjek. Forventet: grønt.
- [ ] **Step 6: Commit** – `feat(mobil): lad sporets regler kende mands- og kvindelinje`

---

### Task 2: Storen ejer, skifter og husker valget

**Files:**
- Modify: `mobile/src/store/useStore.ts`
- Test: `mobile/src/store/__tests__/useStore.sporLinje.test.ts` (ny; genbrug opsætningen fra `useStore.generationerValg.test.ts`), `useStore.lokalKopi.test.ts`

**Interfaces:**
- Consumes: `SporLinje`, `parseSporLinje`, `buildSnapPath`.
- Produces: `setSporLinje: (l: SporLinje) => void`; State-feltet `sporLinjeAfgjort: boolean` (start `false`); nøglen `daa_spor_linje`.

- [ ] **Step 1: Skriv de fejlende tests** (holm-træet: Olav → Karl; Karl + Else → Ida → Per):

```ts
test('skift beholder fokus, tømmer swipes og bygger sporet om', () => {
  start({ ida: 'karl' });
  s().setSporLinje('kvinde');
  expect(s()).toMatchObject({ focusId: 'ida', sporLinje: 'kvinde', foraeldreValg: {} });
  expect(s().snapPath.slice(0, 2)).toEqual(['else', 'ida']);
});
test('tryk på den valgte linje rører ikke swipes', () => {
  start({ ida: 'else' });
  const sti = s().snapPath;
  s().setSporLinje('mand');
  expect(s().snapPath).toBe(sti);
  expect(s().foraeldreValg).toEqual({ ida: 'else' });
});
test('frem og tilbage giver den rene mandslinje', () => {
  start({ ida: 'else' });
  s().setSporLinje('kvinde'); s().setSporLinje('mand');
  expect(s().snapPath.slice(0, 3)).toEqual(['olav', 'karl', 'ida']);
});
test('gemmes straks uanset datakilde', async () => {
  for (const source of ['live', 'cache', 'seed'] as const) {
    await AsyncStorage.clear(); useStore.setState({ sporLinje: 'mand', source });
    s().setSporLinje('kvinde');
    expect(await AsyncStorage.getItem('daa_spor_linje')).toBe('kvinde');
  }
});
```

Tilføj med samme hjælpere:
  - `load()` med gemt `kvinde` giver `sporLinje: 'kvinde'`, og stien fra det gemte fokus går gennem mor.
  - Gemt `x`, manglende værdi og afvist `AsyncStorage.getItem` giver `'mand'`; `load()` lykkes.
  - Valg truffet, mens `load()` venter på nettet, vinder over den gemte værdi.
  - Afvist `AsyncStorage.setItem`: valget gælder stadig, og der kommer ingen ubehandlet afvisning.
  - Ny `load()` (»Prøv igen«, login/logout) efter et valg beholder valget, selv om lageret siger noget andet.
  - `aktiverTrae('slaegt')` og tilbage: `dit` er stadig `kvinde`, `slaegt` er `mand`.
  - `gaaTil('per')` i kvindelinjen: swipes tømmes, linjen består.
  - I `useStore.lokalKopi.test.ts`: valg i kopifasen → frisk model, hvor fokus mangler → stadig `kvinde`. Tilsvarende når fokus er kanoniseret til en anden person.

- [ ] **Step 2: Kør.** Forventet: FAIL (`setSporLinje is not a function`).
- [ ] **Step 3: Implementér.**
  - `FokusLager` får `sporLinje: SporLinje`; `laesFokusLager` læser nøglen, og fejlgrenen giver `'mand'`. En fejl på linjens nøgle må ikke koste fokus og »Senest set«: læs den med sin egen `catch`.
  - `startTraeer`: `const l = s.sporLinjeAfgjort ? traeSlot(s, 'dit').sporLinje : lager.sporLinje`; `dit` bygges med `l`, `slaegt` med `'mand'`; returnér også `sporLinjeAfgjort: true`.
  - `setSporLinje(l)`: samme værdi i `dit`-pladsen → returnér. Ellers byg `dit`-pladsens sti fra `focusId` med tomme valg, sæt `sporLinjeAfgjort: true`, og skriv nøglen med `.catch(() => undefined)`. Virker, uanset om `dit` er det aktive træ, og uden model (sæt da kun linje og tomme valg).
- [ ] **Step 4: Kør** begge storetests, hele suiten og begge typetjek. Forventet: grønt.
- [ ] **Step 5: Commit** – `feat(mobil): husk valget af mands- eller kvindelinje`

---

### Task 3: Forælderrækken – træk ved skift og noten ved MOR

**Files:**
- Modify: `mobile/src/components/ForaelderRaekke.tsx`, `mobile/src/components/TraeSkaerm.tsx`
- Test: `mobile/src/components/__tests__/ForaelderRaekke.test.tsx`, `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces – Produces:** `ForaelderRaekke` får prop `note: string | null`; testID `foraelder-note`.

- [ ] **Step 1: Skriv de fejlende tests** i `ForaelderRaekke.test.tsx` (`Ramme` får `note`):

```ts
test('et sent slut-event efter linjeskift vælger ingen forælder', async () => {
  start(byg()); await render(<Ramme />);
  begynd();
  act(() => useStore.getState().setSporLinje('kvinde'));
  momentum(B); // side 1 var mor, er nu far
  expect(vaelg).not.toHaveBeenCalled();
  expect(vist()).toBe('else');
  expect(useStore.getState().foraeldreValg).toEqual({});
});
test('kvindelinje: mor er side 1, far side 2, og swipe til far virker', async () => {
  start(byg()); useStore.getState().setSporLinje('kvinde'); await render(<Ramme />);
  expect(screen.getByRole('button', { name: 'Mor, Else Brun, 1 af 2' })).toBeOnTheScreen();
  begynd(); momentum(B);
  expect(vist()).toBe('karl');
});
test('noten står på etikettens linje', async () => {
  start(byg()); await render(<Ramme note="Hendes forældre er ikke registreret" />);
  const etiketTop = StyleSheet.flatten(screen.getByTestId('foraelder-etiketlinje').props.style).top;
  expect(etiketTop).toBe(-14);
  expect(within(screen.getByTestId('foraelder-etiketlinje')).getByTestId('foraelder-note')).toBeOnTheScreen();
});
```

  I `slaegtsnavigation.test.tsx` ændres testen »noten over rækken«: når barnet er i fokus, findes noten præcis én gang, inden i `foraelder-etiketlinje`. Tilføj: når mor selv er i fokus (dybde 0), står noten over kortet med den hidtidige `marginBottom`.

- [ ] **Step 2: Kør.** Forventet: FAIL.
- [ ] **Step 3: Implementér.**
  - Nulstillingen ved nyt barn (`traekAabent`, `ventFokus`, `slipSkift`) sker også, når `sporLinje` skifter.
  - Etiketten lægges i en `View` med testID `foraelder-etiketlinje`, `position: 'absolute'`, `top: -ETIKET_OVER_KORT`, `flexDirection: 'row'`, `pointerEvents="none"`. Uden note står den som i dag (`left: bredde / 2 - CARD_W / 2 + 14`). Med note: `left: 8, right: 8, justifyContent: 'center'`, og teksten er »MOR« efterfulgt af » · « og noten. Prikken er en egen tekst, skjult for skærmlæsere og kun med, når der er en note; noteteksten er uændret.
  - Den eksisterende `Animated.View` med testID `foraelder-etiket` beholder falmningen og er fortsat skjult for skærmlæsere. Dens `top` flytter til linjen; ret den eksisterende stilforventning tilsvarende. Noten er en søskende uden falmning, `Colors.inkMuted`, `numberOfLines={1}`, `adjustsFontSizeToFit`, `flexShrink: 1` (etiketten har `flexShrink: 0`), og kan læses af skærmlæsere.
  - `VariantC`: `note` går til `ForaelderRaekke`, når `snapDepth === 1`; ellers vises den over rækken som i dag.
- [ ] **Step 4: Kør** de to testfiler og begge typetjek. Forventet: grønt.
- [ ] **Step 5: Commit** – `feat(mobil): vis noten om manglende forældre ved MOR og afbryd stryg ved linjeskift`

---

### Task 4: Vælgeren over gitteret

**Files:**
- Create: `mobile/src/components/stamtrae/SporLinjeVaelger.tsx`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`VariantC`), `mobile/src/components/generationerGeometri.ts`
- Test: `mobile/src/components/stamtrae/__tests__/SporLinjeVaelger.test.tsx` (ny), `mobile/src/components/__tests__/generationerGeometri.test.ts`, `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces – Produces:**

```ts
export function SporLinjeVaelger(props: { valgt: SporLinje; onVaelg: (l: SporLinje) => void }): JSX.Element; // testID 'spor-linje'
// generationerGeometri.ts
export const VAELGER_H = 30;   // det, vælgeren optager i layoutet
export const BAAND_MIN_H = 22; // vejbeskrivelsens bånd, også uden tekst
```

- [ ] **Step 1: Skriv de fejlende tests.**

```ts
// generationerGeometri.test.ts
test('MOR og noten er i billedet, når gitteret er 394 pt', () => {
  const foraelderTop = fokusMidte(394) - CARD_H / 2 - STEPY;
  expect(foraelderTop - ETIKET_OVER_KORT).toBeGreaterThanOrEqual(0);
});
test('vælger og bånd koster højst 20 pt mere end det gamle bånd (38 pt)', () => {
  expect(VAELGER_H + BAAND_MIN_H - 38).toBeLessThanOrEqual(20);
});
// SporLinjeVaelger.test.tsx
test('to faner med navn, valgt tilstand og 44 pt trykflade', async () => {
  const onVaelg = jest.fn();
  await render(<SporLinjeVaelger valgt="mand" onVaelg={onVaelg} />);
  const mand = screen.getByRole('tab', { name: 'Mandslinje – far først', selected: true });
  const kvinde = screen.getByRole('tab', { name: 'Kvindelinje – mor først', selected: false });
  for (const f of [mand, kvinde]) expect(StyleSheet.flatten(f.props.style).minHeight).toBeGreaterThanOrEqual(44);
  fireEvent.press(kvinde);
  expect(onVaelg).toHaveBeenCalledWith('kvinde');
});
```

  Tilføj i `SporLinjeVaelger.test.tsx`: med `useWindowDimensions().fontScale` mocket til 1.6 har beholderen `marginBottom: 0` og `flexWrap: 'wrap'`; mocket til 1 er `marginBottom` `-14`. Mock begge eksplicit (jest-standarden er 2).

  I `slaegtsnavigation.test.tsx`:
  - `spor-linje` findes i Slægt i Dit stamtræ, men ikke i Familie og ikke i Slægtens stamtræ.
  - Rækkefølgen er `spor-linje`, `generationer-baand`, `generationer-gitter`, og vælgeren ligger ikke inde i båndet.
  - Tryk på Kvindelinje (holm, Ida i fokus) viser »Mor, Else Brun, 1 af 2«, og fokus er stadig `ida`.
  - Efter trykket giver et sent `momentumScrollEnd` på den lodrette flade og på fokusrækken intet fokusskift. De virker igen efter et nyt `scrollBeginDrag`, og også uden træk, når der er gået 500 ms.
  - De fire forventninger til hjælpeteksten erstattes: den findes ikke, og vejbeskrivelsen er båndets eneste tekst.

- [ ] **Step 2: Kør.** Forventet: FAIL. Undtagelse: MOR-testen i geometrien består allerede; den er et værn mod senere ændringer. 20-pt-testen måler kun konstanterne; den faktiske højde ses i telefonprøven.
- [ ] **Step 3: Implementér.**
  - Vælgeren: `accessibilityRole="tablist"`, to `Pressable` med rolle `tab` og `minHeight: NavigationSize.pressTarget`. Den synlige pille er 28 pt høj og ligger øverst i trykfladen (2 pt fra toppen); den valgte side har `Colors.surfaceSunken` og `Colors.ink`, den anden `Colors.inkMuted`. Ingen bordeaux, så Familie | Slægt forbliver den tydeligste kontrol. Ingen glidende animation.
  - Beholderen har `minHeight: NavigationSize.pressTarget` (44), aldrig fast `height`, med `marginBottom: VAELGER_H - 44` og `zIndex: 1`, så trykfladen rækker ned over båndet, der ikke tager imod tryk. Ved `fontScale > 1.2` er `marginBottom` 0, pillen vokser med teksten, og fanerne må brydes på to linjer. Etiketterne har ingen `numberOfLines`.
  - `VariantC`: vælgeren er første barn, over båndet, med `valgt={sporLinje}` og `onVaelg={setSporLinje}`. Fjern hjælpeteksten og den ubrugte stil `snapHint`. Båndets `minHeight` er `BAAND_MIN_H`.
  - Sene rulle-events: en ref sættes, når `sporLinje` skifter, og ryddes i `onScrollBeginDrag` på den lodrette flade og fokusrækken og senest efter 500 ms (timer, ryddes ved unmount), så skærmlæserens rul uden træk virker. Mens den er sat, gør `onVEnd` og `onHEnd` intet.
- [ ] **Step 4: Kør** hele `mobile`-suiten og begge typetjek. Forventet: grønt.
- [ ] **Step 5: Commit** – `feat(mobil): vælg mellem mandslinje og kvindelinje i Slægt`

---

### Task 5: Dokumentation og samlet kontrol

**Files:**
- Modify: `docs/decisions.md` (ny post 2026-12-22), `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md` (henvisning ved »Far/Mor over fokus«, punkt 1 og 6)

- [ ] **Step 1: Skriv beslutningen:** valget findes kun i Slægt i Dit stamtræ på mobil; kvindelinjen stopper ved mor uden kendte forældre; mangler mor, bruges far; »ned« foretrækker døtre med børn; vælgeren afløser hjælpeteksten. Begrundelse og de to fravalgte løsninger står i spec'en og henvises til.
- [ ] **Step 2: Kør** `python3 tools/ci-lokalt/ci_lokalt.py --typecheck` og hele `mobile`-suiten. Forventet: grønt.
- [ ] **Step 3: Commit** – `docs(decisions): mandslinje og kvindelinje i Slægt`
- [ ] **Step 4: Telefonprøve (projektejeren, efter `/phone-build`):** swipe mor → far og tilbage i begge linjer; »MOR« og noten er synlige; vælgeren rammes let; genstart husker valget; største tekst på en smal telefon (320–375 pt); VoiceOver bliver på vælgeren efter et skift.

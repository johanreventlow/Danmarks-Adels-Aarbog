# Stamtræets fokus · implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stamtræet viser altid, hvem der er i fokus (»Viser: X · Skift ▾«), fokus flytter kun ved aktive valg, starten er forklarlig, et tryk betyder det samme overalt, og Kolonner kan få en ny midte.

**Architecture:** Rene regler (startkæde, »Senest set«-liste, slægtens stamfader) i `packages/core/src/stamtraeFokus.ts`, brugt af begge apps. Mobil: storen ejer fokus, de to lokale nøgler og registreringen; UI'et i `tree.tsx` + et udvidet `PersonPicker`. Web: stamtræets fokus skilles fra personsidens person i `Folgesvend.tsx` (`traeFokusId`), lagring i en lille lagerfil som `migLager.ts`; UI i en ny `StartFra`-komponent.

**Tech Stack:** TypeScript; Expo/RN (jest, AsyncStorage, expo-haptics); Vite/React (vitest, Playwright).

**Spec:** `docs/superpowers/specs/2026-11-29-stamtrae-fokus-design.md`

## Global Constraints

- Lokale nøgler (begge platforme): `daa_trae_fokus` (ét id) og `daa_senest_set` (JSON-liste af id'er, højst 5, nyeste først, ingen gentagelser). Kanoniske id'er. Intet sendes til databasen.
- Startkæde: seneste stamtræ-fokus → mig → slægtens stamfader; et id, der ikke findes i den aktuelle model, springes over. Web: `?fokus=` i URL'en vinder.
- Rækkefølge i »Skift«: søgefelt · ▲ Slægtens stamfader · ▲ Linjens stamfader (kun med valgt linje; kun mobil) · ★ Mig (kun når sat) · Senest set.
- Tekster: `Viser: <navn>`, `Skift ▾`, `▲ Slægtens stamfader`, `▲ Linjens stamfader`, `★ Mig`, `Senest set`, `⌖ Gør til midte`, `Åbn profil ›` (uændret).
- Tryk-regel: første tryk = fokus; tryk på kortet i fokus = profil. Spor uændret.
- Bygges oven på PR #526 (Spor), der også ændrer `mobile/src/app/(tabs)/tree.tsx` og `web/src/components/TreeView.tsx`/`FokusTrae.tsx`: rebase på main, når #526 er merget, før Task 3 og 5.
- Ingen nye databasekald (paritetstesten); ingen nye URL-parametre; »mobil:«-linje; web-e2e lokalt før merge; PR `--draft`.
- »Senest set« registreres ved aktive valg og åbnede profiler, **ikke** ved stryg i Spor (`moveSnapGen`/`moveSnapSib`) *(planens afgørelse: ellers fyldes de 5 pladser af ét enkelt stryg ned gennem sporet)*. Seneste stamtræ-fokus gemmes ved enhver fokusændring i træet, også stryg.

## Review Focus

1. Gemt fokus eller mig er en person, der ikke længere kan vises (levende efter log-ud): starten springer videre, og »Senest set« viser personen ikke (test i Task 1 og Task 2).
2. Stryg gennem Spor fylder ikke »Senest set« (test i Task 2).
3. Web: åbn en personside, klik så Stamtræ i sidehovedet → træet står på den forrige stamtræ-person, ikke personsidens (test i Task 4).
4. Web: luk detaljepanelet (Esc / Luk) → træets midte bliver stående (eksisterende test skal forblive grøn; Task 4).
5. Ødelagt lager (ugyldig JSON, kastende localStorage i privat vindue): appen starter normalt med kæden uden gemte værdier (test i Task 1 og Task 4).

---

### Task 1: Fælles regler i core

**Files:**
- Create: `packages/core/src/stamtraeFokus.ts`; Modify: `packages/core/src/index.ts` (eksport)
- Test: `packages/core/src/__tests__/stamtraeFokus.test.ts`

**Interfaces:**
- Produces:
  - `SENEST_SET_MAKS = 5`
  - `vaelgStartFokus(kandidater: readonly (string | null | undefined)[], findes: (id: string) => boolean): string | null` — første kandidat, der findes.
  - `noterSenestSet(liste: readonly string[], id: string, maks = SENEST_SET_MAKS): string[]` — id forrest, dubletter fjernet, afkortet.
  - `parseSenestSet(raa: string | null): string[]` — tolerant: ugyldig JSON/ikke-liste/ikke-strenge → `[]`; afkortet til maks.
  - `slaegtensStamfader(model: Model): string | null` — første person i `model.persons` uden forældre (`model.indexes.parentsByChild[id]` tom/ukendt); ellers første person; tom model → null.

- [ ] **Step 1: Tests** — `vaelgStartFokus(['x', 'b', 'c'], (i) => i !== 'x') === 'b'`; alle ukendte → `null`; `null`/`undefined` springes over. `noterSenestSet(['a','b','c','d','e'], 'c')` → `['c','a','b','d','e']`; `noterSenestSet(['a','b','c','d','e'], 'f')` → `['f','a','b','c','d']`. `parseSenestSet('{')`, `parseSenestSet('"a"')`, `parseSenestSet('[1,"a"]')` → `[]`, `[]`, `['a']`; `parseSenestSet(null)` → `[]`. `slaegtensStamfader` på en lille buildModel-fixtur (opdigtede personer): roden; tom model → `null`.
- [ ] **Step 2:** `npm run test -w @daa/core -- stamtraeFokus` → FAIL (modul findes ikke).
- [ ] **Step 3:** Implementér i `packages/core/src/stamtraeFokus.ts`; eksportér fra `index.ts`.
- [ ] **Step 4:** `npm run test -w @daa/core` → grønt.
- [ ] **Step 5: Commit** `feat(core): regler for stamtræets startfokus og »Senest set«`

### Task 2: Mobil-storen

**Files:**
- Modify: `mobile/src/store/useStore.ts`
- Test: `mobile/src/store/__tests__/useStore.test.ts` (eller ny `useStore.fokus.test.ts`, mønster fra `useStore.load.test.ts`)

**Interfaces:**
- Consumes: Task 1.
- Produces: state `senestSet: string[]`; action `noterSet(id: string): void` (kanoniserer, `noterSenestSet`, gemmer `daa_senest_set`); `setFocus`, `selectAncestor`, `selectDescendant` kalder `noterSet`; `moveSnapGen`/`moveSnapSib` gør ikke. Enhver ændring af `focusId` gemmer `daa_trae_fokus` (via `useStore.subscribe` i modulet). `load()` læser begge nøgler og `daa_me_id` og vælger fokus med `vaelgStartFokus([gemt, mig, res.rootId], (id) => !!model.byId[id])` (gemte id'er kanoniseres med `res.canonicalIdById` først); `res.focusId` (gættet »flest børn«) bruges ikke længere til fokus. Seed-fallbacken er uændret.

- [ ] **Step 1: Tests** — (a) gemt `daa_trae_fokus` der findes → fokus efter `load()`; (b) gemt id ukendt i modellen, `daa_me_id` sat og kendt → fokus = mig; (c) intet gemt → `rootId`; (d) `setFocus('x')` → `senestSet[0] === 'x'` og AsyncStorage `daa_senest_set` indeholder `"x"`; (e) `moveSnapGen(1)` og `moveSnapSib(1)` ændrer ikke `senestSet`, men `daa_trae_fokus` = ny fokus; (f) ugyldig JSON i `daa_senest_set` → `senestSet` = `[]` uden fejl.
- [ ] **Step 2:** `cd mobile && npx jest src/store` → FAIL.
- [ ] **Step 3:** Implementér som beskrevet i Interfaces; AsyncStorage-kald i try/catch som `setMe`.
- [ ] **Step 4:** `cd mobile && npx jest src && npx tsc --noEmit` → grønt.
- [ ] **Step 5: Commit** `feat(mobil): stamtræets fokus starter forklarligt og husker »Senest set«`

### Task 3: Mobil-UI

**Files:**
- Modify: `mobile/src/app/(tabs)/tree.tsx` (TreeScreen-hovedet, VariantA, VariantB), `mobile/src/components/PersonPicker.tsx`, `mobile/src/app/person/[id].tsx`
- Test: `mobile/src/components/__tests__/PersonPicker.test.tsx` (ny eller eksisterende)

**Interfaces:**
- Consumes: Task 2 (`senestSet`, `noterSet`, `setFocus`, `meId` via `selectMeId`, `rootId`, `activeLinje`).
- Produces: `PersonPicker` får valgfri prop `forslag?: { id: string; etiket: string }[]`, vist over søgeresultaterne, mens søgefeltet er tomt; `autoFocus` på søgefeltet slås fra, når der er forslag (ellers dækker tastaturet dem).

- [ ] **Step 1: Test (PersonPicker)** — med `forslag=[{ id: '1', etiket: '▲ Slægtens stamfader' }]` og tom søgning vises etiketten, og tryk kalder `onPick('1')`; efter indtastet søgetekst vises forslagene ikke.
- [ ] **Step 2:** `cd mobile && npx jest src/components/__tests__/PersonPicker` → FAIL.
- [ ] **Step 3: Implementér:**
  - PersonPicker-prop som ovenfor.
  - TreeScreen: linje under visningsvælgeren: `Viser: <navn på focusId>` + `Skift ▾` → PersonPicker (titel `Start fra`) med forslag i rækkefølgen fra Global Constraints (linjens stamfader = `headId` for `activeLinje` i `linjeList`; Senest set filtreret til id'er i modellen, etiket = navn). Valg → `setFocus(id)` og luk.
  - Person-skærmen: `noterSet(person.id)` ved visning (effekt på `person.id`).
  - VariantA: tryk på søskendekortet i fokus åbner profilen (`router.push(`/person/${id}`)`); øvrige kort uændret.
  - VariantB: tryk på det valgte kort (`p.id === focusId`) åbner profilen; tryk på ankerkortet, når det ikke er i fokus → `setFocus(anchorId)`; `onLongPress` på ethvert kort → `setFocus(id)` + `Haptics.impactAsync(Medium)`; knap `⌖ Gør til midte` på det valgte kort, når det ikke er ankeret → `setFocus(id)`.
- [ ] **Step 4:** `cd mobile && npx jest src && npx tsc --noEmit` → grønt. Byg på telefonen; tjek Review Focus 1–2 manuelt og langt tryk i Kolonner.
- [ ] **Step 5: Commit** `feat(mobil): »Start fra« i stamtræet, én tryk-regel og ny midte i Kolonner`

### Task 4: Web — stamtræets fokus skilles fra personsiden

**Files:**
- Create: `web/src/data/traeFokusLager.ts`
- Modify: `web/src/Folgesvend.tsx` (focus-state, `goToMode`, path-sync, `visPerson`, `navigateTree`, `driftFocus`, `startFokus` fjernes)
- Test: `web/src/__tests__/Folgesvend.test.tsx`, `web/src/data/__tests__/traeFokusLager.test.ts`

**Interfaces:**
- Consumes: Task 1.
- Produces: `laesTraeFokus(): string | null`, `gemTraeFokus(id: string | null): void`, `laesSenestSet(): string[]`, `gemSenestSet(liste: string[]): void` (try/catch som `migLager.ts`; nøgler fra Global Constraints). I `Folgesvend.tsx`: state `traeFokusId`, sat hver gang træets fokus sættes (`navigateTree`, `driftFocus`, path-syncens tree-gren) og gemt med `gemTraeFokus`; `senestSet` noteres i `navigateTree`, `driftFocus` og `visPerson`.

- [ ] **Step 1: Tests** — (a) `/slaegt/reventlow/person/2`, derefter navigation til `/slaegt/reventlow/stamtrae` (uden fokus) efter et tidligere stamtræ-fokus på `1` → træet viser `1` (Review Focus 3); (b) kold start på `/stamtrae` uden noget gemt, mig sat → mig; uden mig → `slaegtensStamfader`; (c) `?fokus=3` vinder over gemt fokus; (d) lager-test: kastende `localStorage` → `laesTraeFokus() === null`, `laesSenestSet()` → `[]`.
- [ ] **Step 2:** `cd web && VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx vitest run src/__tests__/Folgesvend.test.tsx src/data/__tests__/traeFokusLager.test.ts` → FAIL.
- [ ] **Step 3: Implementér:** person-grenen af path-syncen sætter kun `focusId` (ikke `traeFokusId`); tree-grenen uden `fokus` sætter `focusId` til `vaelgStartFokus([traeFokusId, laesTraeFokus(), meCanon, slaegtensStamfader(model)], …)`; `goToMode('tree')` bruger `traeFokusId` i stedet for `focusId`; `startFokus` fjernes.
- [ ] **Step 4:** fuld `vitest run` + `npx tsc --noEmit` → grønt (eksisterende tests for luk-detalje og alias-kanonisering uændret grønne).
- [ ] **Step 5: Commit** `feat(web): stamtræets fokus flytter ikke med personsiden og starter forklarligt`

### Task 5: Web-UI

**Files:**
- Create: `web/src/components/StartFra.tsx`
- Modify: `web/src/components/TreeView.tsx` (StartFra øverst; Kolonner: klik på valgt → profil, `⌖ Gør til midte`), `web/src/Folgesvend.tsx` (`treePick`: klik på personen i fokus → `visPerson` i stedet for `closeDetail`; props til StartFra)
- Test: `web/src/components/__tests__/StartFra.test.tsx`, `web/src/components/__tests__/TreeView.test.tsx`

**Interfaces:**
- Consumes: Task 4 (`senestSet`, `traeFokusId`), Task 1.
- Produces: `StartFra({ model, focusId, meId, senestSet, onVaelg }: { model: Model; focusId: string | null; meId: string | null; senestSet: string[]; onVaelg: (id: string) => void })` — viser `Viser: <navn>` + knap `Skift ▾`; åbner et panel med søgefelt (navne i modellen, `compareDanish`, højst 20 træffere) og forslag (Slægtens stamfader, Mig, Senest set filtreret til modellen); `onVaelg` = `navigateTree`. Escape lukker panelet.

- [ ] **Step 1: Tests** — StartFra: viser fokus-navnet; åbner panel; »★ Mig« kun når `meId` sat; søgning »Ad« finder kun matchende; valg kalder `onVaelg`. TreeView (Kolonner): klik på det valgte kort kalder profil-handleren; `⌖ Gør til midte` sætter ny midte (kolonnerne bygges om personen; `up`/`down` tomme) og kalder `onPick`.
- [ ] **Step 2:** vitest på de to filer → FAIL.
- [ ] **Step 3:** Implementér; TreeView får ny prop `onOpen: (id: string) => void` (= `visPerson`) til klik på kortet i fokus.
- [ ] **Step 4:** fuld `vitest run`, `tsc --noEmit`, e2e: `cd web && PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` → grønt.
- [ ] **Step 5: Commit** `feat(web): »Start fra« i stamtræet, én klikregel og »Gør til midte« i Kolonner`

### Task 6: Afslutning

- [ ] **Step 1:** Byg mobilen på telefonen; projektejeren tjekker.
- [ ] **Step 2:** Push; `gh pr create --draft` efter skabelonen (»mobil: følger med her«; bevis: tests, e2e, telefon). Markering `[MERGE IKKE – afventer telefontest]`, indtil projektejeren har testet.

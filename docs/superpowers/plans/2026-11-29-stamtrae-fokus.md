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
- »Senest set« registreres ved aktive valg (tryk, »Skift«, »Vis i stamtræ«, »Gør til midte«, linjechip/»Hele slægten«, tryk på et nabokort i Spor) og ved **validerede** personvisninger (personen findes i modellen), **ikke** ved stryg i Spor *(projektejeren 29/11: ellers fyldes de 5 pladser af ét stryg ned gennem sporet)*. Seneste stamtræ-fokus gemmes ved enhver fokusændring i træet, også stryg — men kun når modellen er de rigtige data (mobil `source === 'live'`), aldrig fra seed/eksempeldata.
- Alle gemte id'er kanoniseres (`canonicalIdById`) før opslag og før lagring; dubletter efter kanonisering fjernes.

## Review Focus

1. Gemt fokus eller mig er en person, der ikke længere kan vises (levende efter log-ud / modelskift): starten springer videre, og »Senest set« viser personen ikke (Task 1, 2, 4).
2. Mobil offline: live → seed → live overskriver ikke det gemte live-fokus; log-ud/brugerskift under lagerlæsningen lægger ikke en forældet fokus oven på den nye (Task 2).
3. Web: vis `/person/2`, gå så til stamtræet uden `fokus` (slægtsnavigationens Stamtræ) → træet står på den forrige stamtræ-person (Task 4).
4. Web: »Skift« til personen, man allerede er nået til ved drill i Kolonner → midten flytter (Task 5).
5. Web historik: luk-detalje (replace uden query), kortvalg (push), drift (replace), `history.state.prevFocusId` ved alias-replace og back/forward virker som i dag; eksisterende tests grønne (Task 4).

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
  - `parseSenestSet(raa: string | null): string[]` — tolerant: ugyldig JSON eller ikke-liste → `[]`; ikke-strenge i listen filtreres fra; afkortet til maks.
  - `synligeSenestSet(liste: readonly string[], model: Model): string[]` — kanoniserer (`model.canonicalIdById`), fjerner dubletter efter kanonisering og id'er uden for `model.byId`; bruges af begge apps til visning.
  - `slaegtensStamfader(model: Model): string | null` — første person i `model.persons` uden forældre (`model.indexes.parentsByChild[id]` tom/ukendt); ellers første person; tom model → null.

- [ ] **Step 1: Tests** — `vaelgStartFokus(['x', 'b', 'c'], (i) => i !== 'x') === 'b'`; alle ukendte → `null`; `null`/`undefined` springes over. `noterSenestSet(['a','b','c','d','e'], 'c')` → `['c','a','b','d','e']`; `noterSenestSet(['a','b','c','d','e'], 'f')` → `['f','a','b','c','d']`. `parseSenestSet('{')`, `parseSenestSet('"a"')`, `parseSenestSet('[1,"a"]')` → `[]`, `[]`, `['a']`; `parseSenestSet(null)` → `[]`. `slaegtensStamfader` på en lille buildModel-fixtur (opdigtede personer): roden; tom model → `null`. `synligeSenestSet(['alias', 'kanon', 'skjult'], model)` med `canonicalIdById = { alias: 'kanon' }` og `skjult` uden for modellen → `['kanon']`; samme liste mod en model, hvor `kanon` også mangler (modelskift, fx efter log-ud) → `[]`.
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
- Produces: state `senestSet: string[]`; action `noterSet(id: string): void` (kanoniserer, ignorerer id'er uden for modellen, `noterSenestSet`, gemmer `daa_senest_set`); `setFocus`, `selectAncestor`, `selectDescendant`, `pickLinje`, `clearLinje` kalder `noterSet`; `moveSnapGen` gør ikke; `moveSnapSib(delta, opts?: { aktivt?: boolean })` noterer kun med `aktivt: true` (korttryk i Spor, Task 3), ikke ved stryg. Ændring af `focusId` gemmer `daa_trae_fokus` via `useStore.subscribe`, **kun når `source === 'live'`**.
- `load()`: læs `daa_trae_fokus`, `daa_senest_set` og `daa_me_id` **før** `++loadGeneration`-svaret bruges, eller tjek `gen !== loadGeneration` igen efter hver ny `await`. Vælg `start = vaelgStartFokus([kanon(gemt), kanon(mig), res.rootId], (id) => !!model.byId[id])`, og byg `focusId`, `anchorId` **og** `snapPath`/`snapDepth` (`buildSnapPath(model, start, res.rootId)`) fra `start`. `res.focusId` (gættet) bruges ikke. Seed-grenen bruger samme startkæde mod seed-modellen (`vaelgStartFokus([kanon(gemt), kanon(mig), SEED.rootId], …)`, falder i praksis til `SEED.rootId`) og gemmer intet.

- [ ] **Step 1: Tests** — (a) gemt `daa_trae_fokus` der findes → `focusId`, `anchorId` og `snapPath[snapDepth]` er alle den person efter `load()`; (b) gemt id ukendt i modellen, `daa_me_id` sat og kendt → mig; (c) intet gemt → `rootId`; (d) gemt alias-id → kanonisk fokus; (e) `setFocus('x')` → `senestSet[0] === 'x'`, og `daa_senest_set` indeholder `"x"` (await lagringen); (f) `moveSnapGen(+1)`, `moveSnapGen(-1)`, `moveSnapSib(+1)`, `moveSnapSib(-1)` hver med en reel ændring af `focusId` → `senestSet` uændret, `daa_trae_fokus` = ny fokus; `moveSnapSib(1, { aktivt: true })` → noteret; (g) ugyldig JSON i `daa_senest_set` → `[]`; (h) live → fejl-load (seed) → `daa_trae_fokus` uændret; (i) log-ud (`loadGeneration++`) mens lagerlæsningen afventer → den gamle indlæsning sætter intet fokus.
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
  - Person-skærmen: `noterSet(person.id)` ved visning (effekt på `person.id`, kun når personen findes).
  - VariantC: `tapCard` kalder `moveSnapSib(i - selIndex, { aktivt: true })`.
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
- Produces: `laesTraeFokus(): string | null`, `gemTraeFokus(id: string | null): void`, `laesSenestSet(): string[]`, `gemSenestSet(liste: string[]): void` (try/catch som `migLager.ts`; nøgler fra Global Constraints). I `Folgesvend.tsx`: state `traeFokusId` (initialiseret fra `laesTraeFokus()`), sat hver gang path-syncens **tree-gren** fastlægger træets fokus (dækker `navigateTree`, `driftFocus`, back/forward og direkte links) og gemt med `gemTraeFokus`; state `senestSet`, noteret i path-syncens tree-gren ved et URL-`fokus` og i person-grenen, når personen findes (dækker alle veje til en personside, også direkte links og fokuskortets profillink).
- Hjælper i `Folgesvend.tsx`: `traeStart(model): string | null = vaelgStartFokus([traeFokusId, canon(laesTraeFokus()), meCanon, slaegtensStamfader(model)], (id) => !!model.byId[id])` — bruges **begge** steder, hvor `startFokus` kaldes i dag (tree-grenen uden `fokus` og grenen for et ukendt/skjult id).

- [ ] **Step 1: Tests** — (a) start på `/slaegt/reventlow/stamtrae?fokus=1`, navigér til `/person/2` og verificér, at personsiden viser person 2, navigér så til `/slaegt/reventlow/stamtrae` (adressen bag slægtsnavigationens Stamtræ-link, uden `fokus`) → træet viser `1` (Review Focus 3). Personsidens eksisterende »Vis i stamtræet« (`PersonSide.tsx`, `stamtraePath(slug, focusId)`) er den eksplicitte vej og ændres ikke; (b) kold start på `/slaegt/reventlow/stamtrae` uden noget gemt, mig sat → mig; uden mig → `slaegtensStamfader`; (c) `?fokus=3` vinder over gemt fokus; (d) `?fokus=<ukendt>` → `traeStart` (ikke det gamle gæt) og replace til `/slaegt/reventlow/stamtrae`; (e) gemt alias-id → kanonisk fokus; (f) `/person/2` noteres i `daa_senest_set`; (g) lager-test: kastende `localStorage` → `laesTraeFokus() === null`, `laesSenestSet()` → `[]`.
- [ ] **Step 2:** `cd web && VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx vitest run src/__tests__/Folgesvend.test.tsx src/data/__tests__/traeFokusLager.test.ts` → FAIL.
- [ ] **Step 3: Implementér:** person-grenen af path-syncen sætter kun `focusId` (ikke `traeFokusId`); tree-grenen uden `fokus` sætter `focusId` til `traeStart(model)`; grenen for ukendt id ligeså; `goToMode('tree')` bruger `traeFokusId` i stedet for `focusId`; `startFokus` fjernes. Historik og `prevFocusId` røres ikke (push/replace som i dag).
- [ ] **Step 4:** fuld `vitest run` + `npx tsc --noEmit` → grønt (eksisterende tests for luk-detalje og alias-kanonisering uændret grønne).
- [ ] **Step 5: Commit** `feat(web): stamtræets fokus flytter ikke med personsiden og starter forklarligt`

### Task 5: Web-UI

**Files:**
- Create: `web/src/components/StartFra.tsx`
- Modify: `web/src/components/TreeView.tsx` (StartFra øverst; Kolonner: klik på kortet for den globale `focusId` → profil, og navnelinkets `href` på det kort er `personPath(id)`, så klik og cmd-klik fører samme sted; øvrige kort beholder `personHref`; `⌖ Gør til midte`; nulstilling via `nulstilToken`), `web/src/components/FokusTrae.tsx` (fokuskortet får et kortdækkende `Link` til `personPath(focusId)` — et absolut placeret link over kortfladen — mens bogmærkeknappen ligger uden for linket med højere `z-index`, så den kan betjenes uden at åbne profilen; »Åbn personsiden«/pilen bevares som synlig markering), `web/src/Folgesvend.tsx` (`treePick`: klik på personen i fokus → `visPerson` i stedet for `closeDetail`; props til StartFra)
- Test: `web/src/components/__tests__/StartFra.test.tsx`, `web/src/components/__tests__/TreeView.test.tsx`

**Interfaces:**
- Consumes: Task 4 (`senestSet`, `traeFokusId`), Task 1.
- Produces: `StartFra({ model, focusId, meId, senestSet, onVaelg, onSoeg }: { model: Model; focusId: string | null; meId: string | null; senestSet: string[]; onVaelg: (id: string) => void; onSoeg: () => void })` — viser `Viser: <navn>` + knap `Skift ▾`; panelet viser knappen `Søg efter en person…` (= `onSoeg`: fokuserer stamtræets eksisterende søgefelt via `setSearchFocusToken`, så søgningen er den samme som i dag) og forslagene (Slægtens stamfader, Mig, Senest set filtreret til modellen). `onVaelg` = `navigateTree`. Escape lukker kun panelet (stopper hændelsen, så detaljepanelet ikke også lukker).
- TreeView: ny prop `nulstilToken: number`; når den ændres, sættes `anchorId = focusId` og `up`/`down` tømmes, også når `focusId` er uændret. **Regel: ethvert aktivt valg nulstiller Kolonner** — Folgesvend øger tokenet i `navigateTree` (dækker »Skift«-forslag, søgning via `pickPerson`, kortvalg i Fokus); Kolonners drill går via `driftFocus` og nulstiller ikke. »⌖ Gør til midte« kalder `onPick(id)` (→ `navigateTree`).

- [ ] **Step 1: Tests** — StartFra: viser fokus-navnet; åbner panel; »★ Mig« kun når `meId` sat; »Søg…« kalder `onSoeg`; valg kalder `onVaelg`; Escape lukker panelet, ikke detaljen. TreeView (Kolonner): klik på kortet for `focusId` kalder `onOpen`; `⌖ Gør til midte` → ankerkolonnen viser personen (assert på det renderede anker, ikke kun `onPick`-mocken); efter drill A→B og `nulstilToken+1` med uændret `focusId = B` → ankeret er B. FokusTrae: fokuskortet har et link til `personPath(focusId)`; klik på bogmærkeknappen kalder `onToggleBookmark` og navigerer ikke. Kolonner: navnelinket på kortet i fokus har `href = personPath(id)`. Efter drill A→B: valg af B via søgningen (`pickPerson`) gør B til midte.
- [ ] **Step 2:** vitest på de to filer → FAIL.
- [ ] **Step 3:** Implementér; TreeView får ny prop `onOpen: (id: string) => void` (= `visPerson`) til klik på kortet i fokus.
- [ ] **Step 4:** fuld `vitest run`, `tsc --noEmit`, e2e: `cd web && PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` → grønt.
- [ ] **Step 5: Commit** `feat(web): »Start fra« i stamtræet, én klikregel og »Gør til midte« i Kolonner`

### Task 6: Afslutning

- [ ] **Step 1:** Byg mobilen på telefonen; projektejeren tjekker.
- [ ] **Step 2:** Push; `gh pr create --draft` efter skabelonen (»mobil: følger med her«; bevis: tests, e2e, telefon). Markering `[MERGE IKKE – afventer telefontest]`, indtil projektejeren har testet.

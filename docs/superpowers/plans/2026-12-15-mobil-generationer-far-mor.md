# Generationer: Far/Mor over fokus (#715) – implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** I mobilens Generationer skifter et vandret stryg på rækken over fokus mellem fokuspersonens forældre, hele
kolonnen over fokus følger den valgte forælder, og vejviser og rød streg går gennem begge forældre.

**Architecture:** Navigationen bliver rene funktioner over en `NavTilstand` (`snapPath`, `snapDepth`,
`foraeldreValg`) i `mobile/src/data/`. Storen kalder de samme funktioner, og vejviseren finder sin vej ved at
simulere dem, så pille, streg og stryg aldrig divergerer. `VariantC` får en side-bladrende forælderrække, ny
fokusplacering og falme-animation; resten af gitteret er uændret.

**Tech Stack:** TypeScript, React Native 0.8x/Expo 56 (`ScrollView`, `Animated`, `AccessibilityInfo`), zustand,
jest + React Native Testing Library, `@daa/core`.

**Spec:** `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md`, afsnittet »Far/Mor over fokus *(rev. 6,
#715)*« og trin 2b. Forudsætter PR #716 (grenen bygger på den).

## Global Constraints

- Kun mobil (`mobile/`) og én eksport i `packages/core`. Ingen databaseændring. Web har ingen Generationer.
- Prikker: inaktiv `#ece4d6` med kant `#cabfa9`, aktiv `#655d4f` (tokens `surface-sunken`, `ink-muted-on-inverse`,
  `ink-muted`). Ikke bordeaux.
- Forælderkort: 45 % i ro, 75 % ved bekræftet vandret træk (0,15 s), tilbage til 45 % ca. 1 s efter slip (0,3 s);
  bliver på 75 %, mens vejviserens første handling er et skift på denne række; »Reducer bevægelse« uden overgang.
  Prikkerne dæmpes aldrig.
- Fokusplacering: `fokusmidte = max(0.50 · h, min(0.60 · h, h − 190))`, `h` = målt gitterhøjde.
- Pille-tekster (ordret): »◂ Vælg mor · Ida Lindeborg« / »▸ Vælg far · …« / »Vælg forælder«; ved flere sider med
  samme rolle tilføjes », 3 af 3«; skift højere oppe: »▲ 2 op · vælg mor · 3 op · 1 ned«. Et skift tæller ikke som
  »til siden«.
- Hjælpetekst (ordret): »↕ generationer · ↔ søskende · ↔ over dig: far / mor«.
- Note over en forælder uden forældre: »Hendes forældre er ikke registreret« (kvinde), »Hans forældre er ikke
  registreret« (mand), »Forældrene er ikke registreret« (ukendt).
- Uenighedstekst: `UDGAVERNE_ER_UENIGE` fra `@daa/core` (»Udgaverne er uenige«).
- Eksempeldata i tests er opdigtede (repoet er offentligt).
- Fravalgt: bjælken »Hendes slægt ›« og teksten »sporet følger faderens linje · moderen står øverst« fjernes i
  begge træer.
- Hvert trin: `cd mobile && npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest` grønt;
  core-ændringer også `npm run test -w @daa/core` og paritetstesten.
- Commits: Conventional Commits, dansk, ingen Claude-attribution.

## Review Focus

1. **Brugeren stryger lodret startende på forælderkortet** → kun lodret rul, intet sideskift, ingen fremhævning.
   Pin: Task 8, test »lodret rul på forælderrækken skifter ikke side«; telefontest.
2. **Sent scroll-event efter et lodret snap eller sideskift** (gammel række) → ignoreres. Pin: Task 8, test »sent
   sideskift-event for et andet barn ignoreres«.
3. **Far → Mor → Far** → samme person i rammen, søgefeltet og ved tryk. Pin: Task 8, test »Far → Mor → Far giver
   samme fokus og kort«.
4. **Valg efter søskendeskift og visningsskift** (A under mor → halvsøster B → Familie → Generationer) → B står
   stadig under mor. Pin: Task 4, test »visningsskift med uændret fokus genoptager stien«.
5. **Tæt anetab** → vejviseren holder sig inden for arbejdsgrænsen og skjuler pillen frem for at hænge. Pin: Task 5,
   test »tæt anetab: inden for budget eller null«.

---

### Task 1: Halvsøskende-reglen som eksport i core

**Files:**
- Modify: `packages/core/src/fokusTrae.ts:66-80` (den indre `andenForaelder` og `halv`-beregningen)
- Modify: `packages/core/src/index.ts` (eksport)
- Test: `packages/core/src/__tests__/fokusTrae.test.ts` (eller den eksisterende testfil for `byggFokusRaekker`)

**Interfaces:**
- Produces: `erHalvSoeskende(model: Model, a: string, b: string, foraelder: string): boolean` — sand, når begge
  børns anden forælder under `foraelder` er kendt og forskellig; flertydig anden forælder (udgaverne uenige) → falsk.
  `byggFokusRaekker` bruger den uændret i adfærd.

- [ ] **Step 1: Write the failing test** — `erHalvSoeskende` er sand for to børn af samme far med hver sin mor,
  falsk for helsøskende, og falsk i fixturen med to mødre (`udgaveUenig.test.ts:136`-modellen).
- [ ] **Step 2: Run** `npm run test -w @daa/core -- fokusTrae` → FAIL (`erHalvSoeskende` findes ikke).
- [ ] **Step 3: Implement** ved at løfte `andenForaelder` ud af `byggFokusRaekker` til modulniveau og eksportere
  `erHalvSoeskende`; `byggFokusRaekker` kalder den.
- [ ] **Step 4: Run** `npm run test -w @daa/core` (inkl. `paritet.test.ts`) → PASS, eksisterende `halv`-tests uændrede.
- [ ] **Step 5: Commit** `refactor(core): halvsøskende-reglen som egen eksport (#715)`

### Task 2: Forældresider (`foraeldreSider`)

**Files:**
- Create: `mobile/src/data/foraeldreSider.ts`
- Test: `mobile/src/data/__tests__/foraeldreSider.test.ts`

**Interfaces:**
- Produces:
  ```ts
  export type ForaelderRolle = 'far' | 'mor' | 'forælder';
  export type ForaelderSide = { id: string; rolle: ForaelderRolle; gyldig: boolean; uenig: boolean; udgave: string | null };
  export function foraeldreSider(model: Model, barn: string, vistForaelder: string | null): ForaelderSide[];
  export function sideIndeks(sider: ForaelderSide[], foraelder: string): number; // -1 hvis fraværende
  ```
- `gyldig` = forælderen er i `parentsOf(model, barn)`. Er `vistForaelder` ikke gyldig (visningskant), står den med i
  listen med `gyldig: false` på sin plads i ordenen.
- `uenig` = kanten `${barn}|${forælder}` findes i `model.indexes.udgaveUenigByEdge`; `udgave` = udgavens navn ud fra
  kantens `sourceIds` og `model.udgaver`, ellers `null`. Køn bestemmer kun `rolle`.
- **Sideorden (total):** far (`koen === 'mand'`) før mor (`'kvinde'`) før ukendt; inden for samme rolle: forælderen
  fra den første fødselsfamilie (ikke `uenig`) før udgavernes; dernæst udgavernes rækkefølge i `model.udgaver`;
  dernæst id (strengsammenligning).

- [ ] **Step 1: Write the failing tests** (opdigtede personer, `byg`-hjælperen fra `sporNed.test.ts`):
  - to forældre → `[far, mor]`, begge `gyldig`, ingen `uenig`;
  - kun én kendt forælder → én side;
  - ingen forældre → `[]`;
  - to mødre fra hver sin udgave (fixture som `udgaveUenig.test.ts:136`) → `[far, mor(første familie), mor(uenig, udgave = »DAA 1939«)]`;
  - blandet køn ved uenighed: den uenige forælder har ukendt køn → `rolle: 'forælder'`, `uenig: true`;
  - visningskant: `vistForaelder` = B ∉ `parentsOf` → B står med `gyldig: false`;
  - samme rolle, samme familiestatus → ordnet efter id.
- [ ] **Step 2: Run** `cd mobile && npx jest foraeldreSider` → FAIL.
- [ ] **Step 3: Implement** `foraeldreSider` og `sideIndeks`. I `__DEV__` logges én gang pr. model antallet af børn
  med en visningskant (diagnose til telefontesten, jf. specen).
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(mobil): forældresider med fast orden og udgaveuenighed (#715)`

### Task 3: Stien som ren navigation (`NavTilstand`)

**Files:**
- Create: `mobile/src/data/navigation.ts`
- Modify: `mobile/src/data/selectors.ts` (`buildSnapPath` får valg; `nedBarn`/`sporHale` uændrede)
- Test: `mobile/src/data/__tests__/navigation.test.ts`

**Interfaces:**
- Consumes: `foraeldreSider`, `sideIndeks` (Task 2).
- Produces:
  ```ts
  export type ForaeldreValg = Record<string, string>; // barn → valgt forælder
  export type NavTilstand = { snapPath: string[]; snapDepth: number; foraeldreValg: ForaeldreValg };
  export type Handling =
    | { type: 'up' } | { type: 'down' } | { type: 'left' } | { type: 'right' }
    | { type: 'skift'; barn: string; foraelder: string; retning: 'left' | 'right' };
  export function buildSnapPath(model: Model, fid: string, fallbackRootId: string | null, valg?: ForaeldreValg): { path: string[]; depth: number };
  export function anvendHandling(model: Model, t: NavTilstand, h: Handling): NavTilstand | null; // null = kan ikke udføres
  export function naboSide(model: Model, t: NavTilstand, retning: 'left' | 'right'): Handling | null; // skift ét sideskridt
  ```
- `buildSnapPath` flyttes til `navigation.ts` og re-eksporteres fra `selectors.ts` (eksisterende imports virker).
  Opstigning: ved hvert barn bruges `valg[barn]`, hvis det er en gyldig forælder, ellers `parentId`.
- `anvendHandling`:
  - `up`/`down`: som `moveSnapGen(±1)` (inden for stien).
  - `left`/`right`: som `moveSnapSib(∓1/±1)` (søskende = `boernIBogensOrden(snapPath[d-1])`, hale = `sporHale`).
  - `skift`: kun når `barn === snapPath[snapDepth]` og `foraelder` er den nabo-side i retningen; stien over barnet
    bygges op ad `foraelder` og derefter ad `foraeldreValg`/`parentId`; barnet og halen bevares;
    `foraeldreValg[barn] = foraelder`. Retning: `'left'` = stryg mod venstre = side med højere indeks.
  - Efter hver handling gælder `snapPath[snapDepth] === fokus`.

- [ ] **Step 1: Write the failing tests:**
  - `buildSnapPath` uden valg = dagens resultat (eksisterende `sporNed`-forventninger gentages);
  - med `{ barn: mor }` går stien op ad moren og hendes far;
  - `skift` bevarer barnet og halen og udskifter alt over; stier af forskellig og samme længde;
  - Far → Mor → Far giver den oprindelige sti;
  - `skift` afvises (`null`) for et andet barn end fokus og for en ikke-nabo-side;
  - Far → Ida → Else kræver to `skift`-handlinger (`naboSide` giver Ida først);
  - visningskant: fra B kan man skifte til eneste gyldige forælder; B er ikke en nabo-side bagefter;
  - `left`/`right`/`up`/`down` giver samme sti som storens nuværende `moveSnapSib`/`moveSnapGen`.
- [ ] **Step 2: Run** `npx jest navigation sporNed selectors` → nye FAIL, gamle PASS.
- [ ] **Step 3: Implement** `navigation.ts`.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(mobil): navigation som rene handlinger med forældrevalg (#715)`

### Task 4: Storen bruger navigationen og husker valg

**Files:**
- Modify: `mobile/src/store/useStore.ts` (`TraeTilstand` l.144, `tomtTrae`, `traeMedStart`, `aktiverTrae` l.657,
  `setFocus` l.679, `setVisning` l.694, `moveSnapGen` l.735, `moveSnapSib` l.743, ny `vaelgForaelder`)
- Modify: kaldere af `setFocus` for eksplicitte indgange: `mobile/src/components/TraeSkaerm.tsx:62` (link),
  `useStore.ts:577` (identitet), `:641` (Vis i Dit stamtræ), `:675` (`gaaTil`, dækker søgning, `gaaHjem`,
  `pickLinje`, `clearLinje`), `mobile/src/app/person/[id].tsx:438` (»Vis i stamtræ«)
- Test: `mobile/src/store/__tests__/useStore.generationerValg.test.ts`

**Interfaces:**
- Consumes: `NavTilstand`, `anvendHandling`, `buildSnapPath`, `ForaeldreValg` (Task 3).
- Produces:
  - `TraeTilstand.foraeldreValg: ForaeldreValg` (også i `aktiverTrae`'s feltliste og `tomtTrae`).
  - `vaelgForaelder(barn: string, foraelder: string): void` — anvender `{ type: 'skift', … }` på det aktive træ;
    ændrer ikke `focusId`, søgefelt eller `senestSet`.
  - `udfoerHandling(h: Handling): boolean` — samme overgang som brugergrænsefladen (bruges af vejvisertesten).
  - `setFocus(id, trae?, opts?: { noter?: boolean; nulstilValg?: boolean })`; `nulstilValg: true` tømmer det træs
    `foraeldreValg` før stien bygges. Stien bygges altid med træets valg.
  - `setVisning('generationer')`: er `snapPath[snapDepth] === focusId`, beholdes stien; ellers `buildSnapPath`
    med valgene.
  - `moveSnapGen`/`moveSnapSib` kalder `anvendHandling` (uændret adfærd).

- [ ] **Step 1: Write the failing tests:**
  - `vaelgForaelder` bevarer `focusId` og `senestSet` og skifter kolonnen;
  - accepttest: A under mor → `moveSnapSib` til halvsøster B → `setVisning('familie')` → `setVisning('generationer')` → B står under mor;
  - fokus ændret i Familie → Generationer bygger stien med valget;
  - `aktiverTrae('slaegt')` og tilbage bevarer hvert træs valg;
  - `gaaTil`, link-indgang, »Vis i stamtræ« (også for samme person og når Dit stamtræ er inaktivt) tømmer valgene;
  - `load()` (ny graf) starter med tomme valg.
- [ ] **Step 2: Run** `npx jest useStore` → nye FAIL.
- [ ] **Step 3: Implement**; sæt `nulstilValg: true` ved de fem eksplicitte indgange.
- [ ] **Step 4: Run** hele `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): storen husker forældrevalg pr. træ (#715)`

### Task 5: Vejviseren gennem begge forældre

**Files:**
- Create: `mobile/src/data/vejviser.ts`
- Modify: `mobile/src/data/selectors.ts` (`planToMe`, `wayToMe`, `routeToMe`, `sporRute`, `ancestorsOf` fjernes eller
  bliver tynde lag oven på `vejviser.ts`; `ruteTekst` flyttes hertil)
- Test: `mobile/src/data/__tests__/vejviser.test.ts`; eksisterende `selectors.test.ts`/`sporNed.test.ts` opdateres
  til de nye signaturer uden ændrede forventninger, hvor vejen ikke går gennem en mor.

**Interfaces:**
- Consumes: `NavTilstand`, `Handling`, `anvendHandling`, `naboSide` (Task 3); `foraeldreSider` (Task 2).
- Produces:
  ```ts
  export type Vej = {
    personer: string[];          // fokus … fælles ane … dig (slægtsvejen)
    handlinger: Handling[];      // simuleret fra den aktuelle tilstand
    omstridte: number;
  };
  export function findVej(model: Model, t: NavTilstand, meId: string, opts?: { forrige?: string[]; budget?: number }): Vej | null;
  export const VEJ_BUDGET = 4000; // besøgte tilstande
  ```
- **Algoritme** (bestemmes ikke af signaturen):
  1. Kandidat-slægtsveje: opstigninger fra fokus og fra dig ad `parentsOf` (dybde ≤ 40, ingen gentagen person);
     for hver fælles ane A (fokus eller dig kan være A) dannes `personer` = fokus→A + A→dig. Ingen vej ned og op
     igen.
  2. Hver kandidat simuleres fra `t` med `anvendHandling`: op ad `personer` (`up`, eller først `skift` via
     `naboSide` ét sideskridt ad gangen, indtil den viste forælder er den næste person, så `up`); ved barnet lige
     under A, hvis den viste forælder er A og næste person nedad er en søskende i rækken: `left`/`right` i stedet
     for op+ned; ellers ned ad `personer` (`down`, og `left`/`right` hvor halen lander på et andet barn).
     Kan et trin ikke udføres, eller gentages en tilstand, forkastes kandidaten.
  3. Rangering: færrest `handlinger`; dernæst færrest omstridte kanter (`konfByEdge` = omstridt); dernæst længst
     fælles præfiks med `t.snapPath`; dernæst leksikografisk `personer.join('|')`.
  4. Hysterese: er `opts.forrige` (sidste vejs `personer`) stadig udførlig fra `t`, vælges den, medmindre en anden
     har strengt færre handlinger.
  5. Budget: hver simuleret handling og hver udvidet opstigning tæller én; ved `budget` stoppes. Er ingen kandidat
     fuldt simuleret → `null`, medmindre `forrige` er udførlig.
  6. Opstigningerne fra dig gemmes i et `WeakMap` med nøglen `model.indexes.parentsByChild` (uændret, når
     `withBios` udskifter `model`, `useStore.ts:59-65`) og `meId`.

- [ ] **Step 1: Write the failing tests** (følg-rådet-hjælper: `foelg(model, t, me)` kalder `findVej`, anvender
  `handlinger[0]`, gentager; fejler ved gentaget tilstand eller > 60 skridt):
  - dagens scenarier (ane, efterkommer, fætter »op · til siden · ned«, halesag) giver samme handlinger som før;
  - mor → mormor: første handling `skift` til mor, så `up`;
  - kusine via mor; skift højere oppe (`up, up, skift, up`); to skift på vejen; dig = den skjulte mor; dig i den
    bevarede hale; halvsøskende;
  - anetab med to lige veje → stabil vej; anetab hvor fars vej er 20 handlinger og mors 3 → mors;
  - omstridt mor taber til uomstridt ved lige antal handlinger;
  - forældre uden fælles ane med et fælles barn → `null`;
  - visningskant til et mål, der også nås gyldigt → første handling er det gyldige `skift`, ikke `up`;
  - Far → Ida → Else → to `skift`;
  - budget udtømt før navigation → `null`; under navigation med `forrige` udførlig → `forrige` beholdes;
  - tæt anetab (syntetisk, 12 generationer, fuldt sammenvævet) → resultat eller `null` inden for `VEJ_BUDGET`, og
    `foelg` når målet, når der er et resultat.
- [ ] **Step 2: Run** `npx jest vejviser` → FAIL.
- [ ] **Step 3: Implement** `findVej`.
- [ ] **Step 4: Run** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): vejviser gennem begge forældre, simuleret og rangeret (#715)`

### Task 6: Pille og rød streg fra samme vej

**Files:**
- Modify: `mobile/src/data/vejviser.ts` (tilføj `ruteTekst`, `vejTilMig`, `vejRute`)
- Modify: `mobile/src/components/TraeSkaerm.tsx:657-682, 765-800, 846-879` (brug `vejTilMig`/`vejRute`; ny
  skift-markør)
- Test: `mobile/src/data/__tests__/vejviser.test.ts`, `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces:**
- Consumes: `findVej`, `Vej` (Task 5), `foraeldreSider` (Task 2).
- Produces:
  ```ts
  export function ruteTekst(model: Model, t: NavTilstand, handlinger: Handling[]): string;
  export function vejTilMig(model: Model, t: NavTilstand, meId: string, forrige?: string[]):
    | { status: 'fremme' } | { status: 'ingen' }
    | { status: 'vej'; pil: '▲' | '▼' | '◂' | '▸'; tekst: string; vej: Vej };
  export type VejRute = SporRute & { skift: { d: number; retning: 'left' | 'right' } | null };
  export function vejRute(model: Model, t: NavTilstand, vej: Vej): VejRute;
  ```
- `ruteTekst`: første handling `skift` → »Vælg mor · Ida Lindeborg« (rolle fra `foraeldreSider`; », N af M«, når
  flere sider har samme rolle). Ellers løb som i PR #716 med `skift` som eget ord »vælg mor/far/forælder«
  (»▲ 2 op · vælg mor · 3 op · 1 ned«). `pil` for `skift` = `retning` (`'left'` → »◂«).
- `vejRute`: lodrette, synlige, gyldige kanter langs den viste sti frem til første kant, der ikke vises; `skift`
  markerer rækken `d` (forælderrækken over barnet, hvor skiftet sker) og retningen. Nedstigningsdelen som dagens
  `sporRute` (lodret, `skraa`, `fortsaetter`), men ud fra `vej.personer` fra A. Stiplede kanter som i dag.
- `VariantC`: én `useMemo` beregner `vejTilMig` og `vejRute` sammen; `forrige` holdes i en `useRef` med sidste
  `vej.personer`. Skift-markøren: stregen går op fra fokuskortet i mellemrummet og drejer mod `retning` med teksten
  »MOR ›«/»FAR ›«/»FORÆLDER ›« ved rækkens kant (Mor-3); den fravalgte forælder får ingen rød kant.

- [ ] **Step 1: Write the failing tests:** `ruteTekst` for de ordrette tekster i Global Constraints; `vejRute` ved
  skift lige over fokus (ingen `lodret` over fokus, `skift.d = snapDepth-1`), ved skift højere oppe (lodret til
  skiftet), uden skift (som dagens `sporRute`); navigationstest: pillen viser »◂ Vælg mor · …«, og ingen rød kant
  over fokus.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement**, og fjern de gamle `wayToMe`/`sporRute`-kald i `VariantC`.
- [ ] **Step 4: Run** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): pille og rød streg fra samme vej, også gennem mor (#715)`

### Task 7: Fokusplacering, hjælpetekst og den fjernede bjælke

**Files:**
- Create: `mobile/src/components/generationerGeometri.ts`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`vPad` l.695, `snapFrame`/`wayBadge` l.1016-1022, hint l.881-888,
  bjælken l.715-747, `styles.snapAnden`)
- Test: `mobile/src/components/__tests__/generationerGeometri.test.ts`, `slaegtsnavigation.test.tsx`

**Interfaces:**
- Produces:
  ```ts
  export function fokusMidte(h: number): number; // max(0.5h, min(0.6h, h - 190))
  export function lodretLuft(h: number): { top: number; bund: number }; // top = fokusMidte − STEPY/2, bund = h − fokusMidte − STEPY/2
  ```
- Gitteret måles uden hjælpeteksten: hjælpeteksten står i et eget bånd (24 pt) under rullefladen, ikke absolut oven
  på den; `onLayout` sidder på rullefladens beholder med `testID="generationer-gitter"`. Fokusramme og pille
  forankres i `fokusMidte` (samme `FRAME_NUDGE` som i dag).
- Bjælken »Hendes slægt ›« og den anden hint-linje slettes; `styles.snapAnden` fjernes.

- [ ] **Step 1: Write the failing tests:** `fokusMidte(360) = 180`, `fokusMidte(414) = 224`, `fokusMidte(492) = 295,2`,
  `fokusMidte(820) = 492`; `lodretLuft` summer med `STEPY` til `h`; navigationstest: hjælpeteksten er ordret den nye,
  »sporet følger faderens linje« og »Hendes slægt ›« findes ikke. `sporLayout` i testfilen fyrer `layout` på
  `testID="generationer-gitter"`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): fokus lavere efter regel og ny hjælpetekst i Generationer (#715)`

### Task 8: Forælderrækken som sider

**Files:**
- Create: `mobile/src/components/ForaelderRaekke.tsx`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (rækken `d === snapDepth - 1` rendres af `ForaelderRaekke`;
  rækkenøgle `${d}:${snapPath[d-1] ?? 'rod'}`; eksplicit synk af lodret og vandret offset efter skift; »halv« i
  fokusrækken; note over en forælder uden forældre)
- Test: `mobile/src/components/__tests__/ForaelderRaekke.test.tsx`, `slaegtsnavigation.test.tsx`

**Interfaces:**
- Consumes: `foraeldreSider`, `sideIndeks` (Task 2); store `vaelgForaelder`, `snapPath`, `snapDepth` (Task 4);
  `erHalvSoeskende` (Task 1); `vejTilMig` (Task 6, til »bliv på 75 %«).
- Produces: `<ForaelderRaekke model barn={fokus} vist={snapPath[snapDepth-1]} bredde={size.w} vaelgerSkift={boolean} onVaelg={(foraelder) => void} />`.
- Sider: vandret `ScrollView` med `pagingEnabled`, sidebredde = `bredde`, én side pr. `ForaelderSide`; hver side
  viser forælderen centreret (kort 150 × 104) og dens søskende (børn af forælderens egen forælder) ved siden af,
  dæmpet 45 %. Ingen sider (≤ 1): en almindelig række uden stryg og uden prikker.
- Forælderkortet: etiket FAR/MOR/FORÆLDER, navn, årstal, prikker nederst i kortet (én pr. side, aktiv = vist).
  Tryk → `router.push('/person/<id>')`. `accessibilityActions` »Vis mor«/»Vis far«/»Vis forælder« for de
  nabo-sider, der findes; `accessibilityLabel` = rolle, navn, »N af M«, og »Udgaverne er uenige« (+ udgave) ved
  `uenig`. Efter skift: `AccessibilityInfo.setAccessibilityFocus` på det nye kort.
- Sidevalg: afgøres ved `onMomentumScrollEnd` og ved `onScrollEndDrag` uden hastighed; afvises, hvis
  `barn !== snapPath[snapDepth]` i storen på kaldstidspunktet, hvis siden er den viste, eller hvis rullet var
  programmatisk (ref-flag sat omkring `scrollTo`). Ét sidevalg pr. træk.
- Efter et skift: `vRef.scrollTo({ y: snapDepth * STEPY })` og forældrerækkens `scrollTo({ x: indeks * bredde })`
  uden animation, også når rækkernes antal er uændret; fokusrækkens `scrollTo({ x: selIndex * HSTEP })`.
- »Halv« i fokusrækken: mærket »HALV« på søskendekort, hvor `erHalvSoeskende(model, fokus, søskende, vist)`.
- Note: står stiens øverste person ikke som `parentId` for personen under (nået via skift) og har ingen
  `parentsOf`, vises noten (Global Constraints) over rækken i top-luften, uden snaptrin.

- [ ] **Step 1: Write the failing tests:**
  - to sider → to prikker, aktiv = vist; én forælder → ingen prikker, `scrollEnabled` falsk;
  - `onMomentumScrollEnd` med `x = bredde` → `vaelgForaelder(barn, mor)`;
  - lodret rul på forælderrækken skifter ikke side (event med `x = 0` → intet kald);
  - sent sideskift-event for et andet barn ignoreres;
  - programmatisk `scrollTo` udløser intet valg;
  - Far → Mor → Far giver samme fokus og kort (søgefeltets navn, rammens kort, tryk åbner samme profil);
  - `accessibilityActions` »Vis mor« kalder samme `vaelgForaelder`; label »Mor, Ida Lindeborg, 2 af 2«;
  - tre sider ved uenighed: label indeholder »Udgaverne er uenige«; ingen falsk »HALV«;
  - mor uden forældre: noten »Hendes forældre er ikke registreret« vises over hende.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): forælderrækken bladrer mellem far og mor (#715)`

### Task 9: Forælderen falmer

**Files:**
- Modify: `mobile/src/components/ForaelderRaekke.tsx`
- Test: `mobile/src/components/__tests__/ForaelderRaekke.test.tsx`

**Interfaces:**
- Consumes: `vaelgerSkift` (Task 8).
- Produces: forælderkortets opacitet: `Animated.Value` med 0.45 i ro; `onScrollBeginDrag` → 0.75 over 150 ms;
  `onScrollEndDrag`/`onMomentumScrollEnd` → timer 1000 ms → 0.45 over 300 ms; ny berøring nulstiller timeren;
  `vaelgerSkift === true` holder 0.75. `AccessibilityInfo.isReduceMotionEnabled()` → værdier sættes uden
  animation. Prikkerne ligger uden for den animerede `View`.

- [ ] **Step 1: Write the failing tests** (jest fake timers): i ro 0.45; efter `scrollBeginDrag` 0.75; 999 ms efter
  slip stadig 0.75, efter 1000 + 300 ms 0.45; ny `scrollBeginDrag` ved 500 ms nulstiller; `vaelgerSkift` holder
  0.75; prikkernes opacitet er 1 hele vejen.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): forælderkortet træder frem under stryget og falmer igen (#715)`

### Task 10: Hele mobil-jobbet, spec-status og PR

**Files:**
- Modify: `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md` (trin 2b: »Bygget, PR #…«)
- Modify: `docs/changelog.md` (dateret post)

- [ ] **Step 1: Run** fra `mobile/`: `npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest`; fra
  roden `npm run test -w @daa/core`. Forventet: alt grønt; skriv tallene i PR'en.
- [ ] **Step 2:** Byg Release på telefon og gå telefontesten i trin 2b igennem (inkl. dev-loggens antal
  visningskanter); skriv resultat pr. punkt i PR'en.
- [ ] **Step 3: Commit** `docs: Far/Mor over fokus bygget (#715)`
- [ ] **Step 4:** Push og `gh pr create --draft` med skabelonen; titel `[MERGE IKKE – afventer #716 og telefontest] feat(mobil): Far/Mor over fokus i Generationer (#715)`; »mobil:« = følger med her; web = ikke relevant (ingen Generationer).

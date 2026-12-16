# Generationer: Far/Mor over fokus (#715) – implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** I mobilens Generationer skifter et vandret stryg på rækken over fokus mellem fokuspersonens forældre, hele
kolonnen over fokus følger den valgte forælder, og vejviser og rød streg går gennem begge forældre.

**Architecture:** Navigationen bliver rene funktioner over en `NavTilstand` (`snapPath`, `snapDepth`,
`foraeldreValg`) i `mobile/src/data/navigation.ts`. Storen kalder de samme funktioner, og vejviseren finder sin vej
ved at simulere dem, så pille, streg og stryg ikke divergerer. `VariantC` får en side-bladrende forælderrække
(`ForaelderRaekke`), ny fokusplacering og falme-animation; resten af gitteret er uændret.

**Tech Stack:** TypeScript, React Native/Expo 56 (`ScrollView`, `Animated`, `AccessibilityInfo`), zustand, jest +
React Native Testing Library, `@daa/core`.

**Spec:** `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md`, afsnittet »Far/Mor over fokus *(rev. 6,
#715)*« og trin 2b. Forudsætter PR #716 (grenen bygger på den). Plan-review runde 1 (Codex 15/12) er indarbejdet.

## Global Constraints

- Kun mobil (`mobile/`) og én eksport i `packages/core`. Ingen databaseændring. Web har ingen Generationer.
- Prikker: inaktiv `#ece4d6` med kant `#cabfa9`, aktiv `#655d4f` (tokens `surface-sunken`, `ink-muted-on-inverse`,
  `ink-muted`). Ikke bordeaux. Prikkerne dæmpes aldrig.
- Forælderkort: 45 % i ro, 75 % ved bekræftet vandret træk (150 ms), tilbage til 45 % 1000 ms efter slip (300 ms);
  bliver på 75 % med glorie på målprikken, mens vejviserens første handling er et skift på denne række;
  »Reducer bevægelse« uden overgang.
- Fokusplacering: `fokusmidte = max(0.50 · h, min(0.60 · h, h − 190))`, `h` = målt gitterhøjde, målt til
  **kortets midte**.
- Pille-tekster (ordret): »▸ Vælg mor · Ida Lindeborg« / »◂ Vælg far · …« / »Vælg forælder«; **pilen peger mod den
  side, forælderen står på** (projektejeren 15/12), som ved søskende. Ved flere sider med samme rolle tilføjes
  », 3 af 3«. Skift højere oppe: »▲ 2 op · vælg mor · 3 op · 1 ned«. Et skift tæller ikke som »til siden«.
- Hjælpetekst (ordret): »↕ generationer · ↔ søskende · ↔ over dig: far / mor«.
- Note (ordret): »Hendes forældre er ikke registreret« / »Forældrene er ikke registreret« (ukendt køn).
- Uenighedstekst: `UDGAVERNE_ER_UENIGE` fra `@daa/core`.
- Fjernes i begge træer: bjælken »Hendes slægt ›« og teksten »sporet følger faderens linje · moderen står øverst«.
- Eksempeldata i tests er opdigtede (repoet er offentligt).
- Verifikation pr. task, fra `mobile/`: `npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest`;
  core-ændringer også fra roden `npm run test -w @daa/core`. Hver task efterlader alt grønt.
- Commits: Conventional Commits, dansk, ingen Claude-attribution.

## Review Focus

1. **Lodret træk startet på forælderkortet** → kun lodret rul, intet sideskift, ingen fremhævning. Pin: Task 8
   (træk uden bekræftet vandret retning committer intet) og telefontesten.
2. **Sent event fra et tidligere træk for samme barn** (efter Far → Mor) → ignoreres. Pin: Task 8, test »sent
   slut-event fra forrige træk ignoreres«.
3. **Far → Mor → Far** → samme person i rammen, søgefeltet og ved tryk; alle tre `scrollTo`-mål rigtige. Pin: Task 8.
4. **Valg efter søskendeskift og visningsskift** (A under mor → halvsøster B → Familie → Generationer) → B står
   stadig under mor. Pin: Task 4.
5. **Tæt anetab** → vejviseren holder sig inden for budget og skjuler pillen frem for at hænge. Pin: Task 5.

---

### Task 1: Halvsøskende-reglen som eksport i core

**Files:**
- Modify: `packages/core/src/fokusTrae.ts:50,67-100` (den indre `andenForaelder` og `halv`-beregningen)
- Modify: `packages/core/src/index.ts`
- Modify: `packages/core/src/buildModel.ts:64,84-90,140` og `packages/core/src/types.ts` (`ModelIndexes`)
- Test: den eksisterende testfil for `byggFokusRaekker` i `packages/core/src/__tests__/`

**Interfaces:**
- Produces: `ModelIndexes.foersteFamilieByChild: Record<string, string>` — barnets første fødselsfamilies
  unionsnøgle (`firstUnionKey`, i dag kun lokal i `buildModel`); bruges af Task 2's sideorden.
- Produces: `erHalvSoeskende(model: Model, a: string, b: string, foraelder: string): boolean` på kanoniske id'er
  (samme `canon` som `fokusTrae.ts:50`): sand, når begge børns anden forælder under `foraelder` er kendt og
  forskellig; flertydig anden forælder → falsk. `byggFokusRaekker` kalder den; adfærden er uændret.

- [ ] **Step 1: Failing test:** `foersteFamilieByChild` = første unions nøgle for et barn med to familier; `erHalvSoeskende` sand for to børn af samme far med hver sin mor; falsk for helsøskende; falsk i
  fixturen fra `udgaveUenig.test.ts:136` (to mulige mødre).
- [ ] **Step 2:** `npm run test -w @daa/core -- fokusTrae` → FAIL (eksporten findes ikke).
- [ ] **Step 3:** Løft `andenForaelder` til modulniveau og eksportér `erHalvSoeskende`.
- [ ] **Step 4:** `npm run test -w @daa/core` → PASS inkl. `paritet.test.ts` og de eksisterende `halv`-tests.
- [ ] **Step 5: Commit** `refactor(core): halvsøskende-regel og første fødselsfamilie som eksport (#715)`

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
- `gyldig` = i `parentsOf(model, barn)`. En vist, ugyldig forælder (visningskant) står med `gyldig: false`.
- `uenig` = `model.indexes.udgaveUenigByEdge[`${barn}|${forælder}`]` findes. `udgave` = navnet på den første af
  kantens `sourceIds`, der findes i `model.udgaver` (i `model.udgaver`'s rækkefølge), ellers `null`.
- `rolle` alene ud fra `koen` (`mand` → far, `kvinde` → mor, ellers forælder).
- **Sideorden (total, som specen l.402-403):** far før mor før forælder; inden for samme rolle: forælderen i barnets
  første fødselsfamilie (`model.indexes.childrenByUnion[forælder][foersteFamilieByChild[barn]]` indeholder barnet)
  før de øvrige; dernæst `udgave`s indeks i `model.udgaver` (ukendt udgave sidst); dernæst id. En visningskant
  sorteres efter samme regel (den har sin egen familie, ikke den første). `parentsByChild`'s indsættelsesorden bruges
  **ikke**: den følger `parentChild`-rækkefølgen, ikke familien.

- [ ] **Step 1: Failing tests** — fixtures som eksplicitte `Db` (begge forældre i **samme** union; ikke
  `byg`-hjælperen fra `sporNed.test.ts`, der laver én union pr. forælder):
  - far + mor → `[far, mor]`, gyldige, ikke uenige; én forælder → én side; ingen → `[]`;
  - de to uenige mødre fra `udgaveUenig.test.ts:136` (begge `uenig`) → moren fra den første fødselsfamilie først,
    `udgave` udfyldt; ombyttes rækkerne **efter** den første unions første række, er sideordenen uændret; vendes
    alle rækker (så den anden union bliver første familie), står den nye første families mor først;
  - to mødre uden for den første familie → ordnet efter `model.udgaver`, ukendt udgave sidst;
  - uenig forælder med ukendt køn → `rolle: 'forælder'`, `uenig: true`;
  - visningskant B → med `gyldig: false` efter de gyldige af samme rolle.
- [ ] **Step 2:** `npx jest foraeldreSider` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** `npx jest foraeldreSider` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): forældresider med fast orden og udgaveuenighed (#715)`

### Task 3: Navigation som rene overgange

**Files:**
- Create: `mobile/src/data/navigation.ts`
- Modify: `mobile/src/data/selectors.ts` (`buildSnapPath` flyttes; `selectors.ts` re-eksporterer den;
  `nedBarn`/`sporHale`/`boernIBogensOrden`/`parentsOf` importeres af `navigation.ts` fra `selectors.ts`, og
  `selectors.ts` importerer **ikke** fra `navigation.ts` ud over re-eksporten)
- Test: `mobile/src/data/__tests__/navigation.test.ts`

**Interfaces:**
- Consumes: `foraeldreSider`, `sideIndeks` (Task 2).
- Produces:
  ```ts
  export type ForaeldreValg = Record<string, string>; // barn → valgt forælder
  export type NavTilstand = { snapPath: string[]; snapDepth: number; foraeldreValg: ForaeldreValg };
  export type Handling =
    | { type: 'up' } | { type: 'down' } | { type: 'left' } | { type: 'right' }
    | { type: 'skift'; barn: string; foraelder: string };
  export function buildSnapPath(model: Model, fid: string, fallbackRootId: string | null, valg?: ForaeldreValg): { path: string[]; depth: number };
  export type Tael = { n: number; max: number }; // arbejdstæller til vejviseren (Task 5); udeladt = ubegrænset
  export function anvendHandling(model: Model, t: NavTilstand, h: Handling, tael?: Tael): NavTilstand | null;
  export function naboSkift(model: Model, t: NavTilstand, mod: 'venstre' | 'hoejre', tael?: Tael): Handling | null;
  export function skiftTil(model: Model, t: NavTilstand, foraelder: string, tael?: Tael): Handling[] | null; // sideskridt i rækkefølge
  ```
- `buildSnapPath`: opstigning ad `valg[barn]`, når det er en gyldig forælder, ellers `parentId`. Uden `valg` =
  dagens resultat.
- `anvendHandling`: `up`/`down` = ét trin inden for stien (som `moveSnapGen(±1)`); `left`/`right` = ét
  søskendetrin med ny `sporHale` (som `moveSnapSib(±1)`); `skift` kun når `barn === snapPath[snapDepth]` og
  `foraelder` er nabosiden (indeks ±1 i `foraeldreSider(model, barn, snapPath[snapDepth-1])`) og gyldig: stien over
  barnet bygges op ad `foraelder` og derefter ad valg/`parentId`, barnet og halen bevares,
  `foraeldreValg[barn] = foraelder`. Ellers `null`. Invariant: `snapPath[snapDepth]` er fokus.
- `skiftTil`: listen af `skift`-handlinger, ét sideskridt ad gangen, fra den viste side til `foraelder`; `null` hvis
  `foraelder` ikke er gyldig.

- [ ] **Step 1: Failing tests:** `buildSnapPath` uden valg = `sporNed`-forventningerne; med `{ barn: mor }` op ad
  moren; `skift` bevarer barn og hale, stier af samme og forskellig længde; Far → Mor → Far = oprindelig sti;
  `skift` afvist for et andet barn og for en ikke-naboside; `skiftTil(Else)` fra Far = `[skift Ida, skift Else]`;
  visningskant B → `skiftTil(eneste gyldige)` er ét skridt, og B er ikke en side bagefter; `up/down/left/right`
  giver samme sti som dagens `moveSnapGen`/`moveSnapSib`.
- [ ] **Step 2:** `npx jest navigation` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** `npx jest` → PASS (alle eksisterende tests uændrede).
- [ ] **Step 5: Commit** `feat(mobil): navigation som rene overgange med forældrevalg (#715)`

### Task 4: Storen bruger overgangene og husker valg

**Files:**
- Modify: `mobile/src/store/useStore.ts` (`TraeTilstand` l.144, `tomtTrae`, `traeMedStart`, `startTraeer`,
  `aktiverTrae` l.657, `setFocus` l.679, `setVisning` l.694, `moveSnapGen` l.735, `moveSnapSib` l.743)
- Modify: eksplicitte indgange (sæt `nulstilValg: true`): `TraeSkaerm.tsx:62` (link `?fokus=`), `useStore.ts:577`
  (valg af identitet), `useStore.ts:641` (sammenligningsarkets »vis i Dit stamtræ«), `useStore.ts:675` (`gaaTil`:
  søgning, `gaaHjem`, `pickLinje`, `clearLinje`), `mobile/src/app/person/[id].tsx:434-441` (profilens »Vis i
  stamtræ«)
- Test: `mobile/src/store/__tests__/useStore.generationerValg.test.ts`

**Interfaces:**
- Consumes: Task 3.
- Produces:
  - `TraeTilstand.foraeldreValg: ForaeldreValg` (i `tomtTrae`, `aktiverTrae`'s feltliste og begge
    indlæsningsveje, live `useStore.ts:423` og seed `:492`, som starter tomt).
  - `moveSnapGen(delta)` og `moveSnapSib(delta, opts?)` beholder signatur, clamp og atomisk opdatering; de anvender
    `anvendHandling` |delta| gange på en lokal kopi og sætter resultatet én gang.
  - `vaelgForaelder(barn: string, foraelder: string): void` — kun når `barn` er storens aktuelle fokus og
    `foraelder` er en naboside: anvender én `skift`-handling; ellers intet (et sent kald for et andet barn eller et
    spring over en side gør intet; flersidede veje bruger `skiftTil` i vejviserens simulering);
    ændrer ikke `focusId`, søgefelt eller `senestSet`.
  - `udfoerHandling(h: Handling): boolean` — samme overgang som UI'et (vejvisertestene bruger den).
  - `setFocus(id, trae?, opts?: { noter?: boolean; nulstilValg?: boolean })`: `nulstilValg` tømmer målrætets valg
    før stien bygges; stien bygges altid med træets valg.
  - `setVisning('generationer')`: er `snapPath[snapDepth] === focusId`, beholdes stien; ellers `buildSnapPath` med
    valgene.
- **Kendt rest (skrevet i specen, PE orienteret):** linkvagten (`TraeSkaerm.tsx:50-63`) anvender samme
  `?fokus=`-id kun én gang pr. `loadEpoch`, fordi den ikke kan skelne et nyt link fra profil → tilbage; et gentaget
  link til samme person på samme skærm nulstiller derfor ikke valgene. Kommentar ved vagten.
- **Diagnose:** efter hver `load()` logger storen i `__DEV__` én linje med antallet af børn, der har en
  visningskant (barn i `childrenByUnion` under en forælder uden for `parentsOf`). Tallet kan ikke tælles i
  databasen: `family_member_en_foedselsfamilie` tillader én `barn`-række pr. person, så ekstra kanter opstår først i
  klientens `collapseSameAs`.

- [ ] **Step 1: Failing tests:** `vaelgForaelder` bevarer `focusId`/`senestSet` og skifter kolonnen; A under mor →
  `moveSnapSib` til halvsøster B → `setVisning('familie')` → `setVisning('generationer')` → B under mor; fokus
  ændret i Familie → stien bygges med valget; `aktiverTrae` frem og tilbage bevarer hvert træs valg; `gaaTil`,
  identitetsvalg og profilens »Vis i stamtræ« (via router og knap, samme person, Dit stamtræ inaktivt) tømmer
  valgene; profil → tilbage bevarer dem; `load()` live og seed starter tomt; diagnoselinjen logges med det rigtige
  tal for en fixture med én visningskant; `vaelgForaelder` for et andet barn og for en ikke-naboside gør intet; `moveSnapGen` virker også
  uden model (som i dag, `useStore.ts:277-282`); `moveSnapGen(2)` og korttryk tre
  pladser væk (`moveSnapSib(3, { aktivt: true })`) virker som før.
- [ ] **Step 2:** `npx jest useStore` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): storen husker forældrevalg pr. træ (#715)`

### Task 5: Vejviser-søgningen (ny, ved siden af den gamle)

**Files:**
- Create: `mobile/src/data/vejviser.ts`
- Test: `mobile/src/data/__tests__/vejviser.test.ts`
- **Ingen** ændring af `selectors.ts`' eksporter (`wayToMe`, `routeToMe`, `sporRute`, `ruteTekst`) eller
  `TraeSkaerm.tsx` i denne task.

**Interfaces:**
- Consumes: Task 2-3.
- Produces:
  ```ts
  export type VejTrin = { handling: Handling; efter: NavTilstand };   // forventet tilstand efter handlingen
  export type Vej = { personer: string[]; trin: VejTrin[]; omstridte: number };
  export type Restvej = { start: NavTilstand; trin: VejTrin[]; personer: string[] }; // den del, der endnu ikke er udført
  export function findVej(model: Model, t: NavTilstand, meId: string, opts?: { rest?: Restvej; budget?: number }): Vej | null;
  export function restFra(vej: Vej | Restvej, t: NavTilstand): Restvej | null;
  // t strukturelt lig vejens start eller et trins `efter` → resten fra dér med `start = t` og de slægtspersoner,
  // der endnu ikke er passeret (til `vejRute`); ellers null. Idempotent: restFra(restFra(v, t)!, t) giver samme rest.
  export const VEJ_BUDGET = 4000;
  ```
- **Algoritme:**
  1. **Slægtsveje:** opstigninger ad `parentsOf` fra fokus og fra dig (dybde ≤ 40, ingen gentagen person), gemt pr.
     ane. Par dannes løbende pr. fælles ane A (fokus eller dig kan være A); `personer` = fokus→A + A→dig, forkastet
     hvis en person gentages i den samlede følge. Ingen vej ned og op igen.
  2. **Simulering** fra `t` med `anvendHandling`; hvert trin gemmer `efter`. Opad: er den viste forælder den næste
     person → `up`; ellers `skiftTil` den, så `up`. **Genvej:** står fokus som barn under A, og er næste person
     nedad en søskende i samme række (efter eventuelle `skift` til A), bruges `left`/`right` i stedet for op+ned.
     Nedad: `down`; lander stien på et andet barn end det næste i `personer`, så `left`/`right` til det.
     **Hvert lodret trin og hvert søskendetrin valideres mod den faktisk passerede kant:** forældre-barn-parret i
     `efter` skal være gyldigt (`parentsOf`); ellers forkastes kandidaten. Gentaget `NavTilstand` → forkast.
     Sluttilstanden skal have `meId` i fokus.
  3. **Rangering:** færrest trin; dernæst færrest kanter med `konfByEdge[`${barn}|${forælder}`] === 'omstridt'`;
     dernæst længst **sammenhængende** synligt stykke fra fokus (kanter i rutens retning, der står i `t.snapPath`,
     talt indtil første kant, der ikke gør); dernæst
     leksikografisk `personer.join('|')`.
  4. **Hysterese:** er `opts.rest` givet, og `restFra(rest, t)` ikke `null`, vælges resten, medmindre en kandidat har
     strengt færre trin. `findVej` returnerer da en `Vej` bygget af resten (`personer` = restens personer).
  5. **Budget (generel regel):** én tæller `tael: { n: number; max: number }` føres som valgfri sidste parameter
     gennem **alle** funktioner, søgningen kalder: `anvendHandling`, `naboSkift`, `skiftTil`, `foraeldreSider`,
     `sporHale`, `nedBarn`, `efterkommerDybde` og `boernIBogensOrden` (core). Hver besøgt person og hvert dannet par
     koster 1; et koldt `boernIBogensOrden` debiterer gruppens størrelse, **før** det sorterer. En funktion, der
     ville overskride `max`, kaster en intern `BudgetUdtoemt`, som `findVej` fanger; delresultater gemmes ikke. Uden
     tæller er adfærden uændret.
     `sporHale`-resultater gemmes pr. `(forælder, barn)` i et `WeakMap` på `model.indexes`, så gentagne haler er
     gratis. Ingen fuldt simuleret
     kandidat → `opts.rest` hvis udførlig, ellers `null`.
  6. **Cache:** opstigninger fra dig i et `WeakMap` med nøglen `model.indexes.parentsByChild` (uændret, når
     `withBios` udskifter `model`, `useStore.ts:59-65`) og `meId`; kun fuldstændige opstigninger gemmes.

- [ ] **Step 1: Failing tests** (følg-rådet-hjælper på rene funktioner: anvend `trin[0].handling`, beregn igen med
  `rest`, stop ved `meId`; fejl ved gentaget tilstand eller ved flere skridt end første vejs `trin.length`):
  - dagens scenarier (ane, efterkommer, fætter = `up, right, down`, halesag) giver samme handlinger som `planToMe`;
  - mor → mormor (`skift`, `up`); kusine via mor; skift højere oppe (`up, up, skift, up`); to skift; dig = den
    skjulte mor; dig i den bevarede hale; skjult fælles ane (`skift` så `left`/`right`); `A === fokus`; `A === meId`;
  - landingskant ugyldig: halen under A går gennem X, hvis gyldige forælder er B → ingen `down` til X som råd;
  - anetab: to lige veje → stabil; fars vej 20 trin, mors 3 → mors; omstridt taber ved lige antal;
  - forældre uden fælles ane med et fælles barn → `null`; visningskant til et mål, der også nås gyldigt → første
    trin er det gyldige `skift`;
  - to lige lange, lige sikre veje, hvor kun den ene følger den viste startkant → den;
  - hysterese: lige lang ny vej → resten beholdes; strengt kortere → skift;
  - budget: lavt budget før navigation → `null`; lavt budget efter en mellemlanding med `rest` → resten; lavt og
    derefter normalt budget med samme cache → normalt resultat; tæt syntetisk anetab (12 generationer) → resultat
    eller `null`, og tællerens slutværdi ≤ budget med **kold** cache (også med en hale-tung fixture, hvor ét
    søskendetrin udløser en dyb `sporHale`, og en stor børnegruppe på tværs af udgaver);
  - kæden `restFra` → `findVej(budget: 0)` → `vejRute` efter en mellemlanding giver samme restvej og en streg;
- [ ] **Step 2:** `npx jest vejviser` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): vejviser-søgning gennem begge forældre (#715)`

### Task 6: Pille og rød streg fra den nye vej

**Files:**
- Modify: `mobile/src/data/vejviser.ts` (tilføj `ruteTekst`, `vejTilMig`, `vejRute`)
- Modify: `mobile/src/components/TraeSkaerm.tsx:28,639,657-682,765-800,846-879`
- Modify: `mobile/src/data/selectors.ts` — fjern `wayToMe`, `routeToMe`, `planToMe`, `ancestorsOf`, `sporRute`,
  `ruteTekst`, `WayStep`, `SporRute`, når intet bruger dem
- Modify tests: `selectors.test.ts`, `sporNed.test.ts` (faldlinje), `sporBogensOrden.test.ts:16,52-53`,
  `slaegtsnavigation.test.tsx` — samme forventninger udtrykt med de nye funktioner
- Test: `vejviser.test.ts`, `slaegtsnavigation.test.tsx`

**Interfaces:**
- Consumes: `findVej`, `Vej`, `Restvej`, `restFra` (Task 5); `foraeldreSider` (Task 2); store `udfoerHandling`
  (Task 4).
- Produces:
  ```ts
  export function ruteTekst(model: Model, t: NavTilstand, trin: VejTrin[]): string;
  export type VejVisning =
    | { status: 'fremme' } | { status: 'ingen' }
    | { status: 'vej'; pil: '▲' | '▼' | '◂' | '▸'; tekst: string; vej: Vej; maalForaelder: string | null };
  export function vejTilMig(model: Model, t: NavTilstand, meId: string, rest?: Restvej): VejVisning;
  export type VejRute = {
    lodret: number[]; skraa: { gap: number; fra: number; til: number } | null; fortsaetter: { d: number; idx: number } | null;
    skift: { d: number; maalForaelder: string; rolle: ForaelderRolle; side: 'venstre' | 'hoejre' } | null;
  };
  export function vejRute(model: Model, t: NavTilstand, vej: Vej): VejRute;
  ```
- `ruteTekst`: første trin `skift` → »Vælg mor · Ida Lindeborg« (rolle fra `foraeldreSider`; », N af M« ved flere
  sider med samme rolle; N = målsidens position). Ellers løb som i PR #716 med `skift` som ordet »vælg
  mor/far/forælder«. `pil` = retningen til målet: `skift` → »▸« når målsiden har højere indeks, ellers »◂«;
  `left`/`right`/`up`/`down` som i dag.
- `vejRute`: `lodret` = synlige, gyldige kanter langs vejen fra fokus frem til første kant, der ikke vises; ved skift
  `skift.d` = forælderrækkens dybde (barnets dybde − 1), `side` = den side, målforælderen står på; nedstigningen
  som dagens `sporRute` ud fra `vej.personer`; stiplede kanter som i dag; ingen rød kant til den fravalgte forælder.
- `VariantC`: én `useMemo` beregner `vejTilMig` og `vejRute`; `rest` holdes i en `useRef` (`restFra` af sidste vej
  mod den aktuelle tilstand) og nulstilles ved nyt `meId`, ny `model.indexes`, træskift eller når `restFra` giver
  `null`. Skift-markøren: stregen går op fra fokuskortet i mellemrummet og drejer mod `side` med »MOR ›«/»FAR ›«/
  »FORÆLDER ›« ved rækkens kant (Mor-3). Status `ingen` skjuler både pille og streg.

- [ ] **Step 1: Failing tests:** `ruteTekst` med de ordrette tekster i Global Constraints (inkl. »▸ Vælg mor · Else
  Brun, 3 af 3«); `vejRute` ved skift lige over fokus (intet `lodret` over fokus, `skift.side` = målets side), ved
  skift højere oppe (lodret til skiftet), uden skift (= dagens `sporRute`-forventninger); navigationstest, der
  følger pillens første handling via `useStore.getState().udfoerHandling`, gengengiver og når `meId` uden gentaget
  tilstand (mor → mormor og kusine via mor); de tre tilstande (ingen identitet, ingen vej = ingen pille og streg,
  fremme).
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Implementér; flyt de eksisterende tests til de nye funktioner; fjern de gamle eksporter.
- [ ] **Step 4:** `npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): pille og rød streg fra samme vej, også gennem mor (#715)`

### Task 7: Fokusplacering efter regel

**Files:**
- Create: `mobile/src/components/generationerGeometri.ts`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`vPad` l.695, `snapContainer` l.748, `snapFrame`/`wayBadge`
  l.1016-1022, hint-placering l.881)
- Modify tests: alle layoutopslag i `slaegtsnavigation.test.tsx` (`sporLayout` l.514 og opslaget l.932-935) bruger
  `testID="generationer-gitter"`
- Test: `mobile/src/components/__tests__/generationerGeometri.test.ts`

**Interfaces:**
- Produces:
  ```ts
  export function fokusMidte(h: number): number; // max(0.5h, min(0.6h, h - 190))
  export function lodretLuft(h: number): { top: number; bund: number };
  // top = fokusMidte(h) − CARD_H/2 (kortet er topjusteret i rækken), bund = h − top − STEPY
  ```
- Lodrette offsets forbliver `d * STEPY` (`snapToOffsets`); `pagingEnabled` bruges ikke på den lodrette flade.
  Fokusramme og pille forankres i `fokusMidte` (kortets midte; `FRAME_NUDGE` udgår). Hjælpeteksten står i et eget
  bånd under rullefladen (højde efter tekstens målte højde, mindst 24 pt), ikke absolut oven på den; `onLayout` og
  `testID="generationer-gitter"` sidder på rullefladens beholder.
- Hint-teksterne og bjælken ændres **ikke** her (Task 8).

- [ ] **Step 1: Failing tests:** `fokusMidte(360) = 180`, `(414) = 224`, `(492) = 295.2`, `(820) = 492`;
  `lodretLuft(h).top + STEPY + lodretLuft(h).bund === h`; kortmidten ved første og sidste snap = `fokusMidte(h)`;
  navigationstest: rammens top = `fokusMidte(480) − rammehøjde/2`.
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): fokus lavere efter regel i Generationer (#715)`

### Task 8: Forælderrækken som sider

**Files:**
- Create: `mobile/src/components/ForaelderRaekke.tsx`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (rækken `d === snapDepth - 1` med den **stabile** nøgle
  `foraeldre:${trae}:${barn}`, så komponenten, dens træk-id, offset, falme-timer og a11y-fokus overlever et skift;
  øvrige rækker `${d}:${snapPath[d-1] ?? 'rod'}`; synk af offsets; »HALV« i fokusrækken; note; fjern bjælken l.715-747,
  `styles.snapAnden` og den anden hint-linje l.884-888; ny hjælpetekst)
- Modify tests: `slaegtsnavigation.test.tsx:806-829,1193-1197` (bruger bjælken) omskrives til forælderkortets
  tryk (profil → tilbage bevares som test)
- Test: `mobile/src/components/__tests__/ForaelderRaekke.test.tsx`, `slaegtsnavigation.test.tsx`

**Interfaces:**
- Consumes: Task 1, 2, 4 (`vaelgForaelder`), 6 (`vejTilMig` → `maalForaelder`).
- Produces: `<ForaelderRaekke model barn vist bredde traeNoegle stiVersion maalForaelder onTraekStatus onVaelg />`
  - `vist` = `snapPath[snapDepth - 1]` (stiens faktiske forælder).
  - `stiVersion: number` — tæller i `VariantC`, øget ved hver ændring af `snapPath`/`snapDepth`.
  - `onTraekStatus(s: 'vandret' | 'slip')` — til Task 9. **`'vandret'` = pagerens `onScrollBeginDrag`**: i
    indlejrede ScrollViews udløses den kun, når den native gestus har tildelt trækket den vandrette flade; et lodret
    træk startet på kortet går til den lodrette flade og giver ingen `onScrollBeginDrag` her. `'slip'` = pagerens
    `onScrollEndDrag` (fingeren slipper, på begge platforme); nedtællingen starter dér, uanset om der kommer et
    momentum-event. Et nyt `onScrollBeginDrag` sender `'vandret'` igen og rydder nedtællingen.
  - `onVaelg(foraelder: string)` → `vaelgForaelder(barn, foraelder)`.
- **Sider:** vandret `ScrollView` med `pagingEnabled`, sidebredde = `bredde`, én side pr. `ForaelderSide`. Den
  viste side viser rækken fra stien (børn af `snapPath[snapDepth-2]`, forælderen centreret); en skjult side viser
  forælderen centreret og dens søskende = `boernIBogensOrden(model, s.path[s.depth - 1])` med
  `s = buildSnapPath(model, foraelder, null, foraeldreValg)` (stien har en efterkommerhale, så `.at(-2)` er forkert;
  tom, hvis `s.depth === 0`). Synlig 1 pt kant mellem siderne. Søskende 45 %.
  ≤ 1 side: almindelig række, `scrollEnabled={false}`, ingen prikker.
- **Kort:** etiket FAR/MOR/FORÆLDER, navn, årstal, `UDGAVERNE_ER_UENIGE` (+ udgave) synligt ved `uenig`, prikker
  nederst (én pr. side, aktiv = vist, glorie på `maalForaelder`). Tryk → `/person/<id>`.
- **Tilgængelighed:** `accessibilityActions` med unikke navne pr. naboside (`vis-<id>`) og label »Vis mor« eller,
  ved flere sider med samme rolle, »Vis mor, Else Brun, 3 af 3«; label på kortet: rolle, navn, »N af M«, forbehold.
  Efter et skift flyttes skærmlæserens fokus via målkortets eksisterende ref (som `fokuserKort`,
  `TraeSkaerm.tsx:908-910`) lige efter offsetsynken, kun hvis `stiVersion` stadig er den, skiftet gav; mangler
  ref'en endnu, ventes på kortets `onLayout`. Skjulte sider er skjult for skærmlæseren
  (`accessibilityElementsHidden`, `importantForAccessibility="no-hide-descendants"`).
- **Træk-kontrakt (generel regel: tilstand, ikke eventhistorik).** Native slut-events kan ikke knyttes sikkert til
  et bestemt træk (sene events, iOS' `onMomentumScrollEnd` efter `scrollTo`, Android der annullerer ved ny
  berøring). Derfor afgøres et sideskift **kun ud fra eventets offset og storens aktuelle tilstand**:
  1. Et slut-event (`onScrollEndDrag` med iOS' `targetContentOffset`, ellers `onMomentumScrollEnd`) giver
     `side = Math.round(x / bredde)`.
  2. Der committes kun, når (a) et brugertræk er åbent (sat ved `onScrollBeginDrag`, lukket ved første commit eller
     ved næste `onScrollBeginDrag`), (b) storens `aktivtTrae` og fokus stadig er `traeNoegle`/`barn`, og (c) `side`
     er nabosiden til den side, storen **nu** viser. Commit = `vaelgForaelder(barn, sider[side].id)`.
  3. Et event, der lander på den viste side, er en no-op; et sent event efter en commit lander på den nu viste side
     og er derfor også en no-op; et programmatisk `scrollTo` lander altid på den viste side.
  4. Afbrydelse: ender et træk mellem sider eller på en ikke-naboside, kaldes `scrollTo` til den viste side.
  5. Samme regel gælder de eksisterende lodrette og vandrette slut-handlere (`TraeSkaerm.tsx:699-712`): de læser
     `snapPath`/`snapDepth` fra `useStore.getState()` på kaldstidspunktet, ikke fra render-lukningen.
- **Synk efter skift og layout:** lodret `scrollTo({ y: snapDepth * STEPY })`, forældrerækkens `scrollTo({ x:
  indeks * bredde })` og fokusrækkens `scrollTo({ x: selIndex * HSTEP })`, alle uden animation, ved hver ny
  `stiVersion`, også når antal rækker og højde er uændret.
- **HALV:** søskendekort i fokusrækken, hvor `erHalvSoeskende(model, fokus, søskende, vist)`.
- **Note:** er stiens øverste person `koen !== 'mand'` og uden `parentsOf`, vises noten over rækken i top-luften
  (»Hendes …«/»Forældrene …«), uden snaptrin.
- **Hjælpetekst:** den ordrette nye; den anden linje og bjælken slettes.

- [ ] **Step 1: Failing tests:**
  - forælderrækken bevarer sin instans over Far → Mor (samme `ref`/mount-tæller);
  - to sider → to prikker, aktiv = vist; én forælder → ingen prikker, `scrollEnabled` falsk;
  - træk (`scrollBeginDrag` → `momentumScrollEnd` med `x = bredde`) → `onVaelg(mor)` én gang;
  - `momentumScrollEnd` uden forudgående `scrollBeginDrag` → intet; hurtigt træk til `x = 2·bredde` → kun nabosiden;
  - dobbelt slut-event for samme træk → ét kald; sent slut-event fra forrige træk efter Far → Mor (samme barn),
    også leveret **efter** næste `scrollBeginDrag` → intet; `momentumScrollEnd` fra et programmatisk `scrollTo` →
    intet; træk, der ender mellem sider → `scrollTo` tilbage til den viste side;
  - skjult side: en forælder med både søskende og en efterkommerhale viser søskendene, ikke sit eget barn;
  - skjulte sider er skjult for skærmlæseren; efter skift får det nye kort fokus via sin ref;
  - Far → Mor → Far: samme fokus, søgefeltets navn, rammens kort og profil ved tryk; de tre `scrollTo`-mål
    assertes;
  - `accessibilityActions`: »Vis mor« kalder `vaelgForaelder`; tre sider → »Vis mor, Else Brun, 3 af 3«; kortet
    viser og læser »Udgaverne er uenige«; ingen falsk »HALV«, og et positivt »HALV« for en reel halvbror;
  - mor uden forældre (også som eneste forælder) → noten; ukendt køn → »Forældrene er ikke registreret«;
  - bjælken og »sporet følger faderens linje« findes ikke; den nye hjælpetekst findes; profil → tilbage via
    forælderkortet bevarer visning og fokus.
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): forælderrækken bladrer mellem far og mor (#715)`

### Task 9: Forælderen falmer

**Files:**
- Modify: `mobile/src/components/ForaelderRaekke.tsx`
- Test: `mobile/src/components/__tests__/ForaelderRaekke.test.tsx`

**Interfaces:**
- Consumes: `onTraekStatus`, `maalForaelder` (Task 8).
- Produces: forælderkortets opacitet som `Animated.Value` (start 0.45). `'vandret'` → stop igangværende animation,
  ryd timer, `Animated.timing(→0.75, 150 ms)`. `'slip'` (én gang pr. træk) → timer 1000 ms → `Animated.timing(→0.45,
  300 ms)`. `maalForaelder` sat → hold 0.75, ingen timer. Unmount rydder timer og animation.
  `AccessibilityInfo.isReduceMotionEnabled()` sand → `setValue` uden `timing`. Prikkerne ligger uden for den
  animerede `View`.

- [ ] **Step 1: Failing tests** (jest fake timers; `jest.spyOn(Animated, 'timing')`, kald i `act`): i ro 0.45;
  `vandret` → `timing` med `{ toValue: 0.75, duration: 150 }`; 999 ms efter `slip` ingen ny `timing`, ved 1000 ms
  `{ toValue: 0.45, duration: 300 }`; nyt `vandret` ved 500 ms rydder timeren; dobbelt `slip` → én timer;
  `maalForaelder` → ingen nedtoning; reduceret bevægelse → ingen `timing`; lodret træk (ingen `vandret`) → ingen
  `timing`; prikkernes `View` har ingen opacitet under 1.
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** `npx jest` → PASS.
- [ ] **Step 5: Commit** `feat(mobil): forælderkortet træder frem under stryget og falmer igen (#715)`

### Task 10: Hele mobil-jobbet, telefontest og PR

**Files:**
- Modify: `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md` (trin 2b: »Bygget, PR #<nr>«)
- Modify: `docs/changelog.md`

- [ ] **Step 1:** Fra `mobile/`: `npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest`; fra
  roden: `npm run test -w @daa/core`. Forventet: grønt; noter tallene.
- [ ] **Step 2:** Push grenen og opret `gh pr create --draft` efter skabelonen; titel `[MERGE IKKE – afventer #716
  og telefontest] feat(mobil): Far/Mor over fokus i Generationer (#715)`; »mobil:« følger med her; web ikke
  relevant (ingen Generationer).
- [ ] **Step 3:** Dev-build mod live-data: læs dev-loggens antal visningskanter (Task 4) én gang pr. indlæst graf,
  på iOS og Android; skriv tallet i PR'en.
- [ ] **Step 4:** Release-build på iPhone og Android; telefontesten i trin 2b punkt for punkt med resultat i PR'en.
- [ ] **Step 5:** Ret spec-status og changelog med PR-nummeret; commit `docs: Far/Mor over fokus bygget (#715)`;
  push.

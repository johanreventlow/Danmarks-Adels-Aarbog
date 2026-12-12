# Mobil stamtræ fase 3 — Slægtled: implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Slægtled beholder kolonnerne og får nu hele navne, årbogens tælling (»4. (15.) slægtled«), linjens navn
i et bånd over kolonnerne, ingen overskrift »Slægtled« og 44 pt-knapper.

**Architecture:** Kolonnerne bygges uændret af `buildBidirectionalColumns`. En ny ren funktion i `@daa/core`,
`slaegtledVisning`, lægger det viste ovenpå: båndets linje og pr. kolonne slægtskab, tal og en eventuel afvigende
linje. Den udleder linjen gennem stamtavleskemaet (`model.linjeRaekkerBy` → `model.lineage.list`). `VariantB` i
`mobile/src/components/TraeSkaerm.tsx` tegner resultatet. `columnLabel` og web ændres ikke.

**Tech Stack:** TypeScript, vitest (`packages/core`), Expo v56 / React Native, jest + `expo-router/testing-library`
(`mobile`). Læs <https://docs.expo.dev/versions/v56.0.0/> før mobilkode (`mobile/AGENTS.md`).

**Spec:** `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md`, revision 3, afsnittet »Slægtled«. Det
er bindende. Ved uenighed vinder spec'en, og afvigelsen meldes til controlleren. Overordnet plan:
`docs/superpowers/plans/2026-12-11-mobil-stamtrae-ux.md`, »Fase 3«.

**Udførelse:** Codex (`gpt-6.2-sol`, Task 1 `high`, resten `medium`) i en lokal klon på grenen
`feat/mobil-stamtrae-3-slaegtled` fra `origin/main`. Codex må committe atomart pr. task med beskeden fra planen og
pusher aldrig. Controlleren læser hver diff, kører kontrollen, bygger til telefonen og opretter PR'en.

## Global Constraints

- **Ingen ændringer i** `web/`, `schema.sql`, `db-*.sql`, RLS eller eksisterende funktioner i `packages/`. Det
  eneste i `packages/core` er en ny fil og dens eksport. Ingen prod-DDL.
- **`columnLabel`, `columnGen` og `buildBidirectionalColumns` ændres ikke.** Deres eksisterende test står
  uændrede (`packages/core/src/__tests__/tree.test.ts`).
- **Kontrol efter hver task:**

  ```bash
  npm run test -w @daa/core
  cd mobile && npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest
  cd .. && npm run test -w @daa/core -- paritet
  ```
- **Rør ikke rulningen:** `VariantB`'s vandrette `ScrollView`, auto-scroll-effekten (`B_STRIDE`, `scrollTo`),
  kolonnebredden 166 og de lodrette `ScrollView`s pr. kolonne beholdes som de er.
- **Tekststørrelse:** Ingen tekst under `MinimumTypeSize` (11). Brug `Mono`/`Serif`/`Kicker` fra
  `@/components/Typography`, ikke en rå `fontSize`.
- **Trykflader:** mindst `NavigationSize.pressTarget` (44) fra `@/theme/tokens`.
- **Eksempeldata i test er opdigtede** (»Alma Prøvesen«-stilen), aldrig virkelige personer. Linjenavne og -koder
  må gerne være bogens (»Den grevelige linje af 1673«, V, IV, III).
- **Rigtige kanoniske linjenøgler i test:** `lineageContextKey(...)`-formen (`slaegt:N:lineage:M:scheme:canonical`)
  og skemaer/mappings som i `packages/core/src/__tests__/linjeRaekker.test.ts`. Ingen forenklede koder i
  `lineage.list[].linje` (det skjulte fejlen i fase 2).
- **Commits:** Conventional Commits på dansk, ingen attributions- eller sessionslinjer.

## Review Focus

1. **Linjestamfar som anker** (koordinater i både III og V, `headId` i V): båndet viser V, og ankerkolonnen viser
   V's tal, ikke intet. Test i Task 1.
2. **1939's IV ≡ 2018-20's V:** en person med koordinater fra begge udgaver får én kanonisk linje, og tallet kommer
   fra 2018-20 (nyeste `aar`), med `lokal` og `gennem` fra samme række. Test i Task 1.
3. **Mor uden koordinat i forældrekolonnen:** kolonnen viser stadig faderens tal (personer uden koordinat springes
   over). Test i Task 1.
4. **Model uden linjedata** (offline-seed: `genCoordsByPerson: {}`, `lineage` med rå kode, `linjeRaekkerBy: {}`,
   `udgaver: []`; og en model helt uden linjefelter): intet bånd,
   ingen tal, slægtskabsbetegnelserne vises, intet nedbrud. Test i Task 1 og Task 3.
5. **Langt navn ved største tekst:** navnet ombrydes uden »…« og uden afskårne bogstaver. Jest i Task 2 og
   telefontest i Task 5.

---

### Task 1: `slaegtledVisning` i `@daa/core`

**Files:**
- Create: `packages/core/src/slaegtledVisning.ts`
- Modify: `packages/core/src/index.ts` (tilføj `export * from './slaegtledVisning';`)
- Test: `packages/core/src/__tests__/slaegtledVisning.test.ts`

**Interfaces:**
- Consumes: `TreeColumn`, `GenCoords`, `columnLabel` (`tree.ts`); `GenCoord` (`generations.ts`); `Model` med
  `lineage?`, `linjeRaekkerBy?`, `udgaver?` (`types.ts`); `lineageIdAfNoegle` (`adelsnavn.ts`).
- Produces:

  ```ts
  export type SlaegtledTal = { lokal: number; gennem: number | null; linje: string }; // linje = kanonisk nøgle
  export type KolonneVisning = {
    slaegtskab: string | null;      // fx 'Forældre'; null for anker og kandidat, og ud over 4. led når tal findes
    tal: SlaegtledTal | null;
    afvigendeLinjenavn: string | null; // kun når tal.linje ≠ båndets linje
  };
  export type SlaegtledVisning = {
    baand: { linje: string; navn: string } | null;
    kolonner: Record<string, KolonneVisning>; // nøgle = TreeColumn.key
  };
  export function slaegtledVisning(
    model: Model, cols: TreeColumn[], genCoords: GenCoords | undefined, anchorId: string,
  ): SlaegtledVisning;
  export function slaegtledTalTekst(t: Pick<SlaegtledTal, 'lokal' | 'gennem'>): string; // '4. (15.) slægtled' | '4. slægtled'
  ```

Reglerne er spec'ens afsnit »Hvilken koordinat der gælder«, »Linjebåndet« og »Kolonneoverskriften«. Dette er de
beslutninger, koden skal følge:

- **Navnekollisioner:** `slaegtledTekst` (`slaegtskab.ts`) og `kanoniskLinje` (`lineage.ts`) findes allerede i
  core. Brug derfor `slaegtledTalTekst` og en ueksporteret hjælper `linjeForKoordinat`.
- `linjeForKoordinat(model, personId, c: GenCoord): string | null` (intern, ikke eksporteret):
  1. Find `LinjeRaekke` i `model.linjeRaekkerBy[personId]` med `sourceId === c.sourceId`,
     `entry.code === c.linje` og `lineageId != null`.
  2. Find præcis én post i `model.lineage.list`, hvor `lineageIdAfNoegle(post.linje) === lineageId`.
  3. Returnér `post.linje`, ellers `null`.

  Den bruger ikke `c.lineageId`.
- **Koordinater, der tæller:**
  - `c.sourceId` findes i `model.udgaver`,
  - `linjeForKoordinat` er ikke `null`.

  Til tallene filtreres først på `c.lokal != null`, og alle følgende regler om tal arbejder kun på de rækker.
  Til båndets linjer tæller også rækker uden `lokal`.
- **Én koordinat pr. person og linje:**
  - Udgaven med højest `aar` vinder. `aar: null` regnes som ældst.
  - Har to forskellige udgaver samme højeste `aar`, har personen ingen koordinat i linjen, uanset `lokal`. Det
    følger spec'ens ordlyd.
  - Har den vindende udgave flere rækker i linjen med forskelligt `lokal`, har personen ingen koordinat. Er de
    enige om `lokal`, men uenige om `gennem`, bliver `gennem` `null`.
- **En persons koordinat i sammenhæng:** Har personen en koordinat i båndets linje, bruges den. Ellers bruges den
  eneste, når personen har præcis én. Ellers har personen ingen koordinat i sammenhængen.
- **Båndet:** Ankerets linjer er de linjer, dets koordinater kobles til.
  - Er der én, er det den.
  - Er der flere, er det den ene, hvor `post.headId === anchorId`.
  - Ellers er der intet bånd.

  `navn` er `post.navn`. Er `post.navn` `null`, er der intet bånd.
- **Almindelig kolonne:**
  - Personer med en koordinat i sammenhængen sammenlignes.
  - Har de alle samme linje og samme `lokal`, er det tallet. `gennem` kommer kun med, hvis alle er enige.
  - Ellers afgør `col.selectedId`, når den person har en koordinat i sammenhængen.
  - Ellers er der intet tal.
- **Ankerkolonnen:** ankerets koordinat i sammenhængen.
- **Kandidatkolonnen** (`col.candidate`):
  - Den markerede person er den valgte i ane-kolonnen med `depth - 1`, eller ankeret ved `depth === 1`.
  - Den markeredes koordinater er dem med `lokal > 1`, som i `unknownParentRing`.
  - For hver kandidat tæller dens `GenCoord`-rækker, der har samme `sourceId` og samme `GenCoord.lineageId` (det
    rå lineage-række-id, ikke den kanoniske linje) som en af den markeredes koordinater og
    `lokal === markeret.lokal - 1`. Rækken skal desuden opfylde »Koordinater, der tæller«, ellers springes den
    over. To rækker med `lineageId: null` (fx koden »1939«) tæller derfor aldrig.
  - Tallet kommer fra de matchende rækker selv, ikke fra nyeste udgave.
  - Er alle enige om linje og `lokal`, er det tallet. Ellers er der intet tal.
  - `slaegtskab` er altid `null`.
- **`slaegtskab`:** `columnLabel({ kind, depth, slaegtled: null, linje: null })` for ane- og efterkommerkolonner.
  - Ved `depth > 4` er den `null`, når kolonnen har et tal.
  - For ankeret og kandidatkolonnen er den `null`.
  - En kolonne med kun `unconnectedChildren` (`people` er tom) beholder betegnelsen og har intet tal.
- **`afvigendeLinjenavn`:** Navnet på `tal.linje` fra `model.lineage.list`, når der er både et bånd og et tal, og
  `tal.linje !== baand.linje`. Ellers `null`. Uden bånd er den altid `null`.

- [ ] **Step 1: Skriv de fejlende test** i `slaegtledVisning.test.ts`.

  **Fixture:**
  - Kilder: `DAA 1939` (aar 1939) og `DAA 2018-20` (aar 2018), begge med `slags: 'DAA-udgave'`. Alle DAA-kilder i
    testene har `slags: 'DAA-udgave'`.
  - Skemaer og mappings som i `linjeRaekker.test.ts`: 2018-20 `V` og 1939 `IV` → lineage 100; 2018-20 `III` →
    lineage 101.
  - `model.lineage.list` med to poster:
    - `linje: lineageContextKey(<kanonisk 100>)`, `navn: 'Den grevelige linje af 1673'`, `headId: '1'`,
    - samme for 101 med `navn: 'Den mecklenburgske linje'` og `headId: '0'`.
  - Én liste rå `extIds` (`RawExtId` med `slaegtled_lokal` og `slaegtled_gennem`) fodrer det hele, som i
    `mobile/src/data/load.ts`:
    - `genCoords = buildGenCoords(extIds, lineageRows, {})`, hvor `lineageRows` har ét id pr. (kilde, kode), så
      `GenCoord.lineageId` er sat,
    - `linjeRaekkerBy = byggLinjeRaekker(extIds, sources, {}, schemeRows)`,
    - `udgaver = byggUdgaveModel(sources, extIds).udgaver`.
  - Kolonner bygges med `buildBidirectionalColumns`.

  **Personer** (opdigtede):
  - `'0'` Conrads far: kun III `lokal 11` i 2018-20.
  - `'1'` Conrad Prøvesen, søn af `'0'`: III `lokal 12` og V `lokal 1, gennem 12` i 2018-20.
  - `'2'` hans søn: V `lokal 2, gennem 13` i 2018-20 og 1939-`IV lokal 1, gennem 12`.
  - `'3'` sønnens kone: ingen koordinat.
  - `'4'` sønnesøn: V `lokal 3, gennem 14`.

  **Test (navn → forventning):**
  - `'linjestamfar som anker: bånd og ankertal i hans linje'`: anker `'1'` → `baand.navn === 'Den grevelige linje
    af 1673'`, og ankerkolonnens `tal` er `{ lokal: 1, gennem: 12, linje: <V-nøgle> }`.
  - `'1939 IV og 2018-20 V er samme linje; nyeste udgave vinder'`: anker `'2'` → `tal` `{ lokal: 2, gennem: 13 }`.
    Aldrig `lokal 1` fra 1939 og aldrig blandet `2 (12.)`.
  - `'forælder uden koordinat springes over'`: anker `'4'` med forældrene `'2'` og `'3'` → forældrekolonnen har
    `tal.lokal === 2`, og `slaegtskab === 'Forældre'`.
  - `'to udgaver med samme aar giver intet tal'`: en tredje DAA-kilde med `aar: 2018`, eget stamtavleskema og `V`
    mappet `canonical` til 100, og `V lokal 5` for `'4'` → ankeret `'4'` har `tal === null`.
  - `'ukendt aar regnes som ældst'`: en DAA-kilde med `aar: null`, eget skema (`V` → 100) og `V lokal 9` for `'4'`
    → ankeret `'4'` har stadig `tal.lokal === 3`.
  - `'kun gennem uenigt giver lokal alene'`: `'5'`, bror til `'4'`, har `V lokal 3, gennem 15`. Anker `'2'` →
    børnekolonnen (`'4'`, `'5'`) har `tal.lokal === 3`, `tal.gennem === null` og `slaegtledTalTekst(tal) ===
    '3. slægtled'`.
  - `'blandet kolonne: valget afgør'`: i en variant af fixturen har `'5'` kun III `lokal 13`. Børnekolonnen uden
    valg har `tal === null` og `afvigendeLinjenavn === null`. Med `down = ['5']` er tallet III 13, og
    `afvigendeLinjenavn === 'Den mecklenburgske linje'`.
  - `'kilde uden for udgaver tæller ikke'`: en kilde med `slags` ≠ `'DAA-udgave'`, eget skema og mapping (`V` →
    100) og `V lokal 7` for `'4'` ignoreres → `tal.lokal === 3`.
  - `'flere linjer uden headId giver intet bånd'`: en ny person `'6'` med III `lokal 13` og V `lokal 2` i 2018-20,
    som ikke er `headId` nogen af stederne, som anker →
    `baand === null`, og alle `afvigendeLinjenavn === null`.
  - `'kolonne i anden linje viser sit navn'`: anker `'2'` (bånd V) og `up = ['1', '0']`.
    - Forældrekolonnen med `'1'` (sammenhængen giver V, `lokal 1`) → `afvigendeLinjenavn === null`.
    - Bedsteforældrekolonnen med `'0'` (kun III, `lokal 11`) → `afvigendeLinjenavn === 'Den mecklenburgske
      linje'`.
  - `'kandidatkolonne uden slægtskabsbetegnelse'`: anker med `parentsUnknown`-markering og kandidater i
    `lokal − 1` → `slaegtskab === null`, og tallet kommer fra de matchende rækker.
  - `'ud over fjerde led udelades betegnelsen, når tal findes'`: en særskilt kæde af seks opdigtede generationer i
    V (`lokal` 1-6). Ankeret er den yngste, og `up` går fem led op. Kolonnen med `depth 5` og et tal →
    `slaegtskab === null`. Samme kæde uden koordinater → `'2× Tipoldeforældre'`.
  - `'model uden linjedata'`: `lineage`, `linjeRaekkerBy` og `genCoords` mangler → `baand === null`, alle `tal`
    er `null`, og `slaegtskab` er sat som `columnLabel` uden slægtled.
  - `'offline-seedets form'`: `lineage` med den rå kode `'I'` i `list`, `linjeRaekkerBy: {}` og `udgaver: []` (som
    `mobile/src/data/seed.ts`) → `baand === null` og alle `tal` er `null`.
  - `'slaegtledTalTekst'`: `{ lokal: 4, gennem: 15 }` → `'4. (15.) slægtled'`; `{ lokal: 14, gennem: 25 }` →
    `'14. (25.) slægtled'`.

- [ ] **Step 2:** `npm run test -w @daa/core -- slaegtledVisning` → FAIL (modulet findes ikke).
- [ ] **Step 3:** Implementér `slaegtledVisning.ts` efter reglerne ovenfor og eksportér fra `index.ts`.
- [ ] **Step 4:** `npm run test -w @daa/core` → hele core-suiten er grøn, også `tree.test.ts` uændret.
- [ ] **Step 5:** Commit: `feat(core): slægtled-visning med årbogens tælling og linjebånd for mobilens kolonner`

### Task 2: Hele navne i Slægtled

**Files:**
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`VariantB`: de tre `Serif` for navne, i dag
  `numberOfLines={2}`, style `lineHeight` 17/16)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces:** ingen nye.

- [ ] **Step 1: Fejlende test** `'Slægtled viser hele navnet i alle tre korttyper'`.
  - Model med et opdigtet navn på over 60 tegn i en almindelig kolonne, i en kandidatkolonne (`parentsUnknown`) og
    blandt de uforbundne.
  - I Slægtled er `getByText(<navnet>)` til stede for hver korttype, og elementets `numberOfLines` er `undefined`.
- [ ] **Step 2:** `cd mobile && npx jest slaegtsnavigation -t 'hele navnet'` → FAIL.
- [ ] **Step 3:** Fjern `numberOfLines` og det faste `lineHeight` på de tre navne. `Serif`'s egen linjehøjde
  skalerer med Dynamic Type.
- [ ] **Step 4:** Kør kontrollen fra Global Constraints → grøn.
- [ ] **Step 5:** Commit: `fix(mobil): Slægtled skærer ikke længere lange navne af`

### Task 3: Overskrift i felter og linjebånd

**Files:**
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`VariantB`: kolonneetiketten, nyt bånd over den vandrette
  `ScrollView`)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces:**
- Consumes: `slaegtledVisning`, `slaegtledTalTekst`, `KolonneVisning` (Task 1). `VariantB` henter `model` (har
  `lineage`, `linjeRaekkerBy`, `udgaver`), `genCoordsByPerson` (store) og `anchorId`.

- [ ] **Step 1: Fejlende test** på ruten `/dit-stamtrae` (Slægtens træ viser linjenavnene også i `LinjeChip`),
  med samme slags fixture som Task 1 (model med `lineage`, `linjeRaekkerBy`, `udgaver` og `genCoordsByPerson` i
  store):
  - `'Slægtled viser linjens navn én gang i et bånd'`: `within(getByTestId('slaegtled-baand'))` finder `'Den
    grevelige linje af 1673'`. Ingen vandret `ScrollView` indeholder `testID` `slaegtled-baand`, og navnet står
    ikke i nogen kolonne.
  - `'kolonneoverskriften har slægtskab og årbogens tælling'`: `getByText('Forældre')` og `getByText('2. (13.)
    slægtled')`. `queryByText(/-linjen/)` er `null`.
  - `'kolonne i anden linje viser sit eget navn'`: `getByText('Den mecklenburgske linje')`.
  - `'intet bånd uden linjedata'`: offline-model (`genCoordsByPerson: {}`) → ingen af linjenavnene. Kolonnen
    viser `'Forældre'`.
  - `'kandidatkolonnen uden Forældre'`: i kandidatkolonnen er der ingen `'Forældre'`, og forbeholdet står.
- [ ] **Step 2:** `npx jest slaegtsnavigation -t 'bånd|kolonneoverskriften|anden linje|linjedata|kandidat'` →
  FAIL.
- [ ] **Step 3:** Implementér i `VariantB`:
  - `const vis = useMemo(() => anchorId ? slaegtledVisning(model, cols, genCoordsByPerson, anchorId) : null,
    [...])`. `anchorId` er `string | null` i storen, som når `cols` bygges i dag.
  - Båndet får `testID="slaegtled-baand"`.
  - **Båndet**, når `vis.baand` findes, over den vandrette `ScrollView` (fast, ruller ikke): `Kicker` »Linje« og
    `Serif italic` med `vis.baand.navn` (størrelse som tavlen: 18).
  - **Etiketten** pr. kolonne, med samme kantlinje som i dag, i stedet for `col.label`:
    - `Mono` i guld med `slaegtskab` (versaler som i dag),
    - `Mono` med `slaegtledTalTekst(tal)` (versaler som i dag),
    - `Serif italic` med `afvigendeLinjenavn` (ikke versaler).

    Hver linje er sit eget felt, og tomme felter udelades. Ankerkolonnens »Fokus«-fallback vises fortsat ikke.
  - `col.candidateNote`, kuld, kilde og uforbundne-afsnittet beholdes.
- [ ] **Step 4:** Kør kontrollen → grøn.
- [ ] **Step 5:** Commit: `feat(mobil): Slægtled med årbogens tælling og linjens navn i et bånd`

### Task 4: Ingen overskrift, ny oplæsning og 44 pt

**Files:**
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`VariantB`: `<Visningsoverskrift>Slægtled</Visningsoverskrift>`;
  `styles.bOpenBtn`, `styles.bMidteBtn`)
- Modify: `mobile/src/components/stamtrae/Bundlinje.tsx:10` (label)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx` (inkl. eksisterende test ~l. 588 og
  konstanten `SLAEGTLED` ~l. 479), og andre test med den gamle label (`grep -rn 'ét slægtled ad gangen'
  mobile/src`)

- [ ] **Step 1: Ret og tilføj test:**
  - Den eksisterende `'Familier og Slægtled har en overskrift i det rullende indhold'` bliver til
    `'Familier har en overskrift; Generationer og Slægtled har ingen'`. Slægtled har ingen
    `header`-rolle med navnet `'Slægtled'`.
  - `SLAEGTLED = 'Slægtled – slægtleddene side om side'`.
  - Ny test `'Åbn profil og Centrér er mindst 44 pt'`: de to knappers flade `style` har `minHeight >= 44`.
- [ ] **Step 2:** `npx jest slaegtsnavigation` → FAIL.
- [ ] **Step 3:**
  - Fjern `Visningsoverskrift` i `VariantB`.
  - Sæt label til `'Slægtled – slægtleddene side om side'`.
  - `bOpenBtn` og `bMidteBtn` får `minHeight: NavigationSize.pressTarget` og `justifyContent: 'center'`.
    `bMidteBtn` får desuden `minWidth: NavigationSize.pressTarget`.
- [ ] **Step 4:** Kør kontrollen → grøn.
- [ ] **Step 5:** Commit: `fix(mobil): Slægtled uden overskrift, ny oplæsning og 44 pt-knapper`

### Task 5: Kontrol, telefon og PR (controller)

- [ ] Læs hele diffen (`git diff origin/main...`). Kun den nye core-fil, dens eksport og test er rørt i
  `packages/`.
- [ ] Kør kontrollen fra Global Constraints og `npm run test -w @daa/core` (hele suiten).
- [ ] Byg til telefonen: `zsh ~/.private/daa/telefon-build.sh <worktree>`.
- [ ] Telefontest med release-build ved standardtekst og største iOS-tekst, med VoiceOver. Resultat pr. punkt
  skrives i PR'en:
  1. Lange navne uden »…« i alle tre korttyper, ingen afskårne bogstaver.
  2. Båndet står fast under vandret rulning.
  3. Overskriftens linjer står hver for sig og afskæres ikke.
  4. »Åbn profil« og »⌖ Centrér« er lette at ramme (44 pt).
  5. Valg til begge sider, »⌖ Centrér« og profil → tilbage virker som før.
  6. Rulningen føles som før.
  7. VoiceOver læser »Slægtled – slægtleddene side om side«.
  8. Båndet viser linjens navn uden romertal foran (fx »Den grevelige linje af 1673«, ikke »V. Den …«).
     `buildLineage` falder tilbage til skemaets label, hvis linjen mangler navn. Meld det, hvis det sker.
- [ ] Draft-PR `[MÅ MERGES] feat(mobil): Slægtled med hele navne, årbogens tælling og linjebånd (fase 3/5)` efter
  `docs/pull_request_template.md`. Linjerne:
  - `mobil: følger med i denne PR`,
  - web: »ikke relevant, fordi kun en tilføjende core-funktion, som web ikke kalder«.

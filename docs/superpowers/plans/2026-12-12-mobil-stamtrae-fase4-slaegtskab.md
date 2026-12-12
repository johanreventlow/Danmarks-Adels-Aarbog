# Mobil stamtræ fase 4 — Slægtskab som ark: implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Slægtskab i Dit stamtræ bliver et ark over træet (Fra, Til, svaret, vejen som links, »Vis [Til] i træet«,
én lukkevej) i stedet for en sammenligning på samme skærm. Træet står uændret under arket.

**Architecture:** Beregningen findes allerede i `mobile/src/data/ditStamtrae.ts` og trækkes ud som en ren funktion
`sammenlignSvar`. Storen får tre små tilstande: det gemte linkmål, det midlertidigt lukkede ark (vejtrin → profil →
tilbage) og en centrerings-tæller til »Vis [Til] i træet«. En ny komponent `SammenlignArk` (RN `Modal`, `pageSheet`)
tegner arket. `TraeSkaerm` tegner altid træet og lægger arket ovenpå. Intet i `packages/` eller `web/`.

**Tech Stack:** Expo v56 / React Native 0.85.3, jest + `expo-router/testing-library`. Læs
<https://docs.expo.dev/versions/v56.0.0/> og `mobile/AGENTS.md` før kode.

**Spec:** `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md`, revision 4, afsnittet »Slægtskab«. Bindende;
ved uenighed vinder spec'en, og afvigelsen meldes. Overordnet plan: `docs/superpowers/plans/2026-12-11-mobil-stamtrae-ux.md`
»Fase 4« (denne plan afløser dens task 4.1-4.3, herunder dens »profilen over arket«, som spec rev. 4 har fravalgt).

**Udførelse:** Codex (`gpt-6.2-sol`, `medium`; Task 2 og 4 `high`) i klonen på `feat/mobil-stamtrae-4-slaegtskab`. Én
Codex-kørsel pr. task. Codex committer ikke (sandboxen kan ikke skrive i `.git`); controlleren læser diffen, kører
kontrollen og committer pr. task.

## Global Constraints

- **Kun `mobile/`.** Intet i `web/`, `packages/`, `schema.sql`, `db-*.sql`. Ingen nye databasekald.
- **Rør ikke træets visninger** (`VariantA`, `VariantB`, `VariantC`) ud over at de altid tegnes under arket og
  `VariantA`'s `key` (Task 4).
- **Kontrol efter hver task:**

  ```bash
  cd mobile && npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest && cd ..
  npm run test -w @daa/core -- paritet
  ```
- **Tekst og trykflader:** `Mono`/`Serif`/`Body`/`Kicker` fra `@/components/Typography`, intet under
  `MinimumTypeSize`; trykflader mindst `NavigationSize.pressTarget` (44).
- **Opdigtede personnavne i test** (»Alma Prøvesen«-stil).
- **Uden identitet** bevares profilens forskersammenligning (`/slaegtskab?a=<id>`) uændret.
- Commits: Conventional Commits på dansk, ingen attributions- eller sessionslinjer.

## Review Focus

1. **Vejtrin → profil → Tilbage** genåbner arket med samme Fra/Til; profilens »Vis i stamtræ« gør det ikke; profilens
   egen »Slægtskab« starter et nyt forløb. Test i Task 4.
2. **`?til=` med en person, der mangler i eksempeldata**, rammer rigtigt, når live-data kommer. Test i Task 2.
3. **»Vis [Til] i træet«, når Til allerede er fokus**, centrerer alligevel og noterer personen én gang. Test i Task 2 og 4.
4. **Luk bevarer træet**: samme visning og fokus før og efter, og træet afmonteres ikke. Test i Task 4.
5. **Største tekst og lang vej**: »Luk« synlig, hele vejen kan rulles. Telefontest i Task 5.

---

### Task 1: `sammenlignSvar` (ren funktion)

**Files:**
- Modify: `mobile/src/data/ditStamtrae.ts`
- Test: `mobile/src/data/__tests__/ditStamtrae.test.ts` (ny; model-fixture som `mobile/src/data/__tests__/slaegtskabsLinje.test.ts`: `buildModel` på en lille opdigtet `Db`)

**Interfaces — Produces:**

```ts
export type StartEtiket = 'Dig' | 'Din forfar' | 'Startperson';
export type SammenlignSvar =
  | { art: 'foer-valg' }
  | { art: 'samme'; til: ModelPerson; svar: string }
  | { art: 'blod'; til: ModelPerson; svar: string; trin: VejTrin[] }
  | { art: 'aegteskab'; til: ModelPerson; svar: string }
  | { art: 'ingen'; til: ModelPerson; svar: 'Ingen blodsforbindelse i Aarbogen' };
// ModelPerson, Model og VejTrin fra '@daa/core'.
export function sammenlignSvar(model: Model | null, fraId: string | null, tilId: string | null,
  startEtiket: StartEtiket): SammenlignSvar;
export function selvSvar(startEtiket: StartEtiket): string;
// 'Det er dig selv' | 'Det er din forfar' | 'Det er startpersonen'
```

Reglerne er dem, `useDitSlaegtsvej` og `TraeSkaerm` (`selvSvar`) har i dag, i rækkefølgen før valg → samme → blod →
ægteskab → ingen. Til kanoniseres via `model.canonicalIdById`. `foer-valg`, når model, Fra eller Til mangler. Blod: første
vej (`rel.lines[0]`) via `vejTrin`. Ægteskab: `slaegtskabsKontekst` art `min-aegtefaelle` eller `gift`;
`slaegtskabsLinje(kontekst, fraId, tilId, false)` kan give `null`, og kun ellers bruges `linjeTekst(...)`; ved `null` er
svaret `ingen`. `useDitSlaegtsvej` beholder sin nuværende returform (`{ til, svar, trin } | null`) og bygges oven på
`sammenlignSvar`, så `TraeSkaerm` er urørt i denne task. Task 4 fjerner de gamle kaldere.

- [ ] **Step 1: Fejlende test**, én pr. art: `'før valg uden Til'`, `'samme person bruger selvteksten'` (for alle tre
  startetiketter), `'blod giver svar og trin med forbehold på leddet'` (et formodet led → `trin[i].usikkertLed`),
  `'ægteskab: egen ægtefælle'`, `'ægteskab: Til gift med en blodslægtning'`, `'ingen blodsforbindelse'`,
  `'Til kanoniseres via samme_som'`.
- [ ] **Step 2:** `cd mobile && npx jest ditStamtrae` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** Kør kontrollen → grøn.
- [ ] **Step 5:** Commit: `refactor(mobil): slægtskabets svar som ren funktion sammenlignSvar`

### Task 2: Store — linkmål, midlertidigt lukket ark og »Vis Til«

**Files:**
- Modify: `mobile/src/store/useStore.ts`
- Modify: `mobile/src/app/(tabs)/dit-stamtrae.tsx` (linkmålet)
- Test: `mobile/src/store/__tests__/useStore.fokus.test.ts` (eller ny `useStore.slaegtskab.test.ts`)

**Interfaces — Produces** (nye felter og handlinger i `State`):

```ts
ditTilLink: string | null;            // linkets rå mål, bevares selv når Til ikke findes i modellen
ditSammenlignPause: { trinId: string; scrollY: number; fase: 'lukker' | 'profil' } | null;
ditCentrerTaeller: number;            // øges af visTilITraeet
aabnDitSammenlignFraLink: (til: string) => void; // atomisk: ditTilLink=til, ditTilId=kanonisk til (eller null),
                                                 // ditStartId=null, pause=null, ditSammenlignAaben=true,
                                                 // markerDitVistUdefra (midlertidigt, se nedenfor)
pauseDitSammenlign: (trinId: string, scrollY: number) => void; // ditSammenlignAaben=false, pause={…, fase:'lukker'}
markerDitSammenlignProfil: () => void;          // pause.fase → 'profil' (sættes, når profilen er åbnet)
genoptagDitSammenlign: () => void;              // kun når pause.fase==='profil': pause bevares til fokus er sat, aaben=true
rydDitSammenlignPause: () => void;              // pause → null, arket forbliver lukket
visTilITraeet: (id: string) => void;
```

- `setDitTil(id)` fra brugeren (nyt Til eller `null` = »Ryd valget«) nulstiller `ditTilLink`.
- `dit-stamtrae.tsx` erstatter sine fire kald (`setDitStart(null)`, `setDitTil(til)`, `setDitSammenlignAaben(true)`,
  `markerDitVistUdefra()`) med `aabnDitSammenlignFraLink(til)`. Fokus-ventningen og parameterrydningen bevares uændret.
  I Task 2 markerer linkhandlingen stadig `ditVistUdefra` (obligatorisk), så den nuværende sammenligning uden identitet
  virker (`slaegtsnavigation.test.tsx` ~l. 953). Task 4 fjerner markeringen fra linkhandlingen, når arket tegnes over
  introduktionen.
- Ved begge indlæsninger (de steder, hvor `ditStartId: gyldigtDitStart(...)` sættes, `useStore.ts` ~l. 418 og ~l. 482)
  gen-valideres Til mod den nye models `canonicalIdById`: findes `ditTilLink` (kanoniseret), sættes `ditTilId` til det;
  ellers valideres `ditTilId` (ukendt → `null`).
- Offlineforklaringen ved Til gælder, når `source === 'seed'`, `ditTilLink` er sat, og `ditTilId` er `null`. Selector:
  `selectDitTilManglerOffline(s): boolean`.
- Når identiteten fjernes (samme sted som `ditTilId: null` nulstilles i dag, ~l. 559), nulstilles også `ditTilLink` og
  `ditSammenlignPause`. Test, at en efterfølgende `load()` ikke genopretter Til.
- `visTilITraeet(id)`: lukker arket (`ditSammenlignAaben=false`, pause → null), `markerDitVistUdefra()`, skifter til
  Familie og sætter fokus på `id` i `'dit'`, og øger `ditCentrerTaeller`. Historik (`senestSet` deduplikerer og lægger
  den senest noterede øverst):
  - Fra Generationer eller Slægtled: `setVisning('familie', 'dit')` noterer det udgående fokus. Er Til samme kanoniske
    person, kaldes `setFocus(id, 'dit', { noter: false })` (visningsskiftet var eneste notering). Ellers
    `setFocus(id, 'dit')`, som noterer Til øverst.
  - Fra Familie: `noterUdgaaendeFokus` springer Familie over (`useStore.ts` ~l. 299), så `visTilITraeet` kalder selv
    `noterSet(udgaaende, 'dit')`, hvis det udgående fokus er et andet gyldigt id end Til, og derefter `setFocus(id, 'dit')`.
    Er det samme person, `setFocus(id, 'dit')` alene.
  - Test kaldene og rækkefølgen (spionér på `noterSet`), ikke kun slutlisten, fordi listen deduplikerer.
- Profilens »Vis i stamtræ« og »Slægtskab« (`mobile/src/app/person/[id].tsx`) kalder `rydDitSammenlignPause()`; »Vis i
  stamtræ« beholder sit eksisterende `markerDitVistUdefra()`.

- [ ] **Step 1: Fejlende test:**
  - `'linkmål overlever eksempeldata og rammer i live-modellen'`: `aabnDitSammenlignFraLink('X')` med seed-modellen uden
    X → `ditTilId === null`, `ditTilLink === 'X'`, `selectDitTilManglerOffline === true`; `load()` med en live-model,
    hvor X er alias (samme_som) for Y → `ditTilId === 'Y'`.
  - `'linkhandlingen nulstiller Fra og rydder pausen'`.
  - `'nyt Til og Ryd nulstiller linkmålet'`.
  - `'pause og genoptag beholder Fra og Til'` (genoptag virker kun i fase `'profil'`); `'ryd pause lukker uden at
    genåbne'`; `'fjernet identitet rydder pausen'`.
  - `'visTilITraeet centrerer også ved samme fokus og noterer én gang'`: fokus = Til i Generationer →
    `visning === 'familie'`, `ditCentrerTaeller` øget, og `senestSet` indeholder personen én gang, øverst.
  - `'visTilITraeet med andet fokus noterer begge, Til øverst'` (fra både Familie og Generationer).
- [ ] **Step 2:** `npx jest useStore` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** Kør kontrollen → grøn.
- [ ] **Step 5:** Commit: `feat(mobil): store til slægtskabsarket – linkmål, midlertidig lukning og Vis Til`

### Task 3: `SammenlignArk` og søgevælgeren inde i arket

**Files:**
- Create: `mobile/src/components/stamtrae/SammenlignArk.tsx`
- Modify: `mobile/src/components/PersonPicker.tsx` (ny prop `inline?: boolean`: samme indhold uden egen `Modal`)
- Modify: `mobile/src/components/DitSlaegtsvej.tsx` (`DitSlaegtsvej` får valgfri `onTrin?(id)`; uden den bevares
  `router.push` som i dag, så `TraeSkaerm` er grøn indtil Task 4. Desuden valgfri `fokusTrinId` til VoiceOver-fokus.
  `DitSlaegtsfelt` røres ikke; Task 4 fjerner den, når den ikke længere bruges)
- Test: `mobile/src/components/stamtrae/__tests__/SammenlignArk.test.tsx`

**Interfaces — Produces:**

```ts
export function SammenlignArk(props: {
  visible: boolean;
  fraId: string | null; tilId: string | null; startEtiket: StartEtiket;
  offlineTilMangler: boolean;              // vis offlineforklaring ved Til
  fokusTrinId?: string | null;             // VoiceOver-fokus ved genoptagelse
  startScrollY?: number;                   // arkets rulleoffset ved genoptagelse
  fraForslag: GaaTilForslag[];             // (`@/data/gaaTilForslag`) flyttes fra TraeSkaerm, med »★ Mig« / »★ Min forfar«
  onVaelgFra: (id: string) => void;
  onVaelgTil: (id: string | null) => void; // null = Ryd valget
  onTrin: (id: string, scrollY: number) => void;
  onVisTil: (id: string) => void;
  onLuk: () => void;                       // Luk-knap, nedstrygning og Android-tilbage
  onLukket?: () => void;                   // iOS onDismiss; Android: næste frame efter visible=false
  onGenoptaget?: () => void;               // rulning og trinfokus er sat ved genoptagelse
});                                        // returtypen infereres
```

- `Modal` med `presentationStyle="pageSheet"`, `animationType="slide"`, `allowSwipeDismissal`, `onRequestClose={onLuk}`,
  `onDismiss={onLukket}` (iOS). Android: en effekt kalder `onLukket` i `requestAnimationFrame`, når `visible` er gået fra
  true til false. Kaldet er engangs pr. lukning og annulleres, hvis arket genåbnes eller afmonteres inden.
- Modalens indhold afmonteres ved luk. Ved genoptagelse er rækkefølgen fast: indholdet er målt (`onContentSizeChange`
  / `onLayout`) → `scrollTo({ y: startScrollY, animated: false })` → `setAccessibilityFocus` på `fokusTrinId` → kald
  `onGenoptaget?.()`, som rydder pausen. Ikke ved `onShow`, og titlen fokuseres ikke i det tilfælde.
- Indhold i en `ScrollView` (`keyboardShouldPersistTaps="handled"`): titel »Slægtskab« (`accessibilityRole="header"`),
  indledning »Er vi i familie?«, Fra-række og Til-række, hver med navn og »Skift« (`accessibilityLabel` »Fra: [navn].
  Skift« / »Til: [navn]. Skift«, uden navn »Fra: vælg person« / »Til: vælg person«), »Ryd valget« ved Til, svaret
  (`sammenlignSvar`; `foer-valg` → »Vælg Fra og Til for at se slægtskabet.«, `accessibilityLiveRegion="polite"`), vejen
  (`DitSlaegtsvej` med `onTrin`), »Vis [Til-navn] i træet« kun ved gyldigt Til, og »Luk«. »Luk« står uden for
  `ScrollView` (altid synlig).
- »Skift« viser `PersonPicker inline` i stedet for arkets indhold, med forslag (Fra: `fraForslag`), en afgrænset liste,
  der tilpasser sig tastaturet, og »Annullér«, der vender tilbage med fokus på det felt, der blev skiftet. »Luk« er fast
  synlig også under søgningen.
- VoiceOver: ved `onShow` → `AccessibilityInfo.setAccessibilityFocus` på titlen; er `fokusTrinId` sat, på det trin.
  Oplæsningen af et ændret svar har én ejer: arket. Android: `accessibilityLiveRegion="polite"` på arkets svarboks.
  iOS: `AccessibilityInfo.announceForAccessibility`, når `art` eller svartekst ændres (ikke ved første visning).
  `DitSlaegtsvej` får prop `liveRegion?: boolean` (standard `true` som i dag); arket sender `false`, så svaret ikke
  læses op to gange. Test skift af svar efter et personvalg (én `announceForAccessibility`).

- [ ] **Step 1: Fejlende test:**
  - `'arket viser titel, indledning, Fra og Til med Skift'`.
  - `'før valg uden Til'`; `'svar og vejtrin ved blodsforbindelse'`.
  - `'Skift viser søgevælgeren inde i arket og Annullér vender tilbage'` (ingen ekstra `Modal`).
  - `'vejtrin kalder onTrin, ikke router'`.
  - `'Vis Til findes kun ved gyldigt Til'` (også ved gyldigt Til og tomt Fra, hvor svaret er før valg);
    `'Ryd valget kalder onVaelgTil(null)'`; `'Fra-søgningen viser ★ Mig'`; `'Luk er synlig under søgning'`.
  - `'Luk og onRequestClose kalder onLuk'`; `'offlineforklaring ved manglende Til'`.
  - `'fokus går til titlen ved visning'` (mock `AccessibilityInfo.setAccessibilityFocus`).
- [ ] **Step 2:** `npx jest SammenlignArk` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** Kør kontrollen → grøn (eksisterende `PersonPicker`-test uændret grønne).
- [ ] **Step 5:** Commit: `feat(mobil): Slægtskab som ark med Fra, Til, svar og vej`

### Task 4: Arket i Dit stamtræ (Codex `high`)

**Files:**
- Modify: `mobile/src/components/TraeSkaerm.tsx`
- Modify: `mobile/src/app/(tabs)/dit-stamtrae.tsx` (genoptag ved fokus)
- Modify: `mobile/src/components/stamtrae/Bundlinje.tsx` (obligatorisk: den aktive visning bevarer `selected` og sin
  markering, mens arket er åbent; Slægtskab har `expanded` = arket åbent og ikke længere `selected`; en `slaegtskabRef`
  til VoiceOver-fokus)
- Test: `mobile/src/components/stamtrae/__tests__/Bundlinje.test.tsx` (omskrives efter det)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

- Fjern sammenligningen på samme skærm (`ScrollView` med `DitSlaegtsfelt`/`DitSlaegtsvej`, Fra-pickeren »Start fra«).
  Træet (tom tilstand eller `VariantA/B/C`) tegnes altid; `SammenlignArk` lægges ovenpå med `visible={ditSammenlignAaben}`.
- Bundlinjens `visning` og valgte markering ændres ikke af arket. Slægtskab-knappen åbner arket (`aaben` = arket er
  åbent). At trykke på en visningsknap, mens arket er åbent, er ikke muligt (arket dækker).
- `onLuk` → `setDitSammenlignAaben(false)`; efter `onLukket` (uden pause) går VoiceOver-fokus til bundlinjens
  Slægtskab-knap, og findes den ikke, til træets overskrift (`TopBar`/`TabTopBar`-titlen).
- `onTrin(id, scrollY)` → `pauseDitSammenlign(id, scrollY)`. Ved `onLukket` med `pause.fase === 'lukker'` →
  `router.push('/person/' + id)` og `markerDitSammenlignProfil()`. Ingen navigation før `onLukket`. Profilen noterer selv
  besøget, som i dag.
- `dit-stamtrae.tsx`: genoptagelse sker ved første fokus-hændelse efter et blur, der skete, mens `pause.fase === 'profil'`
  (brug navigationens `blur`/`focus`-lyttere eller en ref sat i `useFocusEffect`-oprydningen, ikke en ny kørsel af
  effekten). Ændrede afhængigheder, mens skærmen har fokus, genoptager ikke. Reglen dækker retur fra vejprofilen også via
  flere profiler; profilens »Vis i stamtræ« og »Slægtskab« rydder pausen (Task 2), og det gør `forladTrae` også (skift
  til en anden fane). Genoptagelse giver arket `fokusTrinId = pause.trinId` og `startScrollY = pause.scrollY`; pausen
  ryddes via `onGenoptaget`.
- Fallback-fokus efter Luk: `TopBar.tsx` og `TabTopBar` får en `titelRef` (eller `accessibilityRole="header"` på titlen med
  en ref, der sendes op), som `TraeSkaerm` bruger, når bundlinjens Slægtskab-knap ikke findes.
- `onVisTil(id)` → `visTilITraeet(id)`. `VariantA`'s `key` bliver `${fokusperson.id}:${ditCentrerTaeller}` i Dit stamtræ,
  så samme id centreres igen på begge akser. Et ventende `soeskendeSkift.current` ryddes samtidig.
- Arket tegnes også over introduktionen (`foersteGang`), så et `?til=`-link uden identitet viser arket med tomt Fra. Fra er
  `ditStartId ?? meId`, valideret mod modellen (findes personen ikke, er Fra tomt). Efter Luk viser Dit stamtræ
  introduktionen. Fjern `markerDitVistUdefra` fra `aabnDitSammenlignFraLink` (Task 2 lod den stå midlertidigt); den sættes
  derefter kun af »Vis i stamtræ« og »Vis Til«.
- `fraForslag` flyttes fra `TraeSkaerm` til arket; »Start fra«-pickeren og `DitSlaegtsfelt` fjernes.

- [ ] **Step 1: Ret og tilføj test** (erstat fase 1-testene for luk via bundlinjen og søgning under sammenligningen):
  - `'Slægtskab åbner arket over træet, og Luk viser samme visning og fokus'`: træet afmonteres ikke (samme
    komponentinstans før og efter, fx via en `useEffect`-oprydning, der ikke kaldes), og den vandrette og lodrette
    rulleposition i Slægtled er den samme efter Luk.
  - `'ingen navigation før arket er lukket'`; `'ændret fokus-afhængighed genåbner ikke arket'`.
  - `'Vis Til ved samme fokus ruller igen på begge akser'`.
  - `'offline med gemt identitet, der mangler i modellen: Fra er tomt'`.
  - `'vejtrin åbner profilen, og Tilbage genåbner arket med samme Fra og Til'`.
  - `'profilens Vis i stamtræ fra en vejprofil genåbner ikke arket'`.
  - `'profilens Slægtskab fra en vejprofil starter et nyt forløb'` (ny Til, Fra = identiteten).
  - `'Vis Til lukker arket, vælger Familie og fokuserer Til'`.
  - `'?til= uden identitet: tomt Fra, og Luk viser introduktionen'`.
  - Den eksisterende `?til=`-test (samme link åbner igen efter Luk) og parametertesten består, med arkets »Luk«.
  - Migrér fase 1-forventningerne i `slaegtsnavigation.test.tsx` (~l. 878, 940, 953, 965, 1138, 1185, 1203, 1240, 1272,
    1343, 1367, 1406): skift af visning eller søgning bag den åbne sammenligning bliver til: luk arket, skift/søg i træet,
    genåbn og kontrollér Fra og Til. Test, der trykker på et vejtrin, simulerer lukkeafslutningen (`fireEvent(modal,
    'dismiss')` / kald `onDismiss`) før de handler på vejprofilen.
- [ ] **Step 2:** `npx jest slaegtsnavigation` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** Kør kontrollen → grøn.
- [ ] **Step 5:** Commit: `feat(mobil): Dit stamtræ åbner Slægtskab som ark over træet`

### Task 5: Kontrol, telefon og PR (controller)

- [ ] Læs hele diffen (`git diff hoved/main...`); kun `mobile/` og docs er rørt.
- [ ] Kør kontrollen; Opus-slutkontrol af grenen.
- [ ] Byg til telefonen: `zsh ~/.private/daa/telefon-build.sh <worktree>`.
- [ ] Telefontest på iPhone (standard og største tekst, VoiceOver), resultat pr. punkt i PR'en:
  1. Slægtskab åbner arket; stryg ned og »Luk« viser træet præcis som før.
  2. Fra/Til »Skift« med tastaturet oppe; »Ryd valget«.
  3. Svar for samme person, blod (lang vej), ægteskab, ingen.
  4. Vejtrin → profil → Tilbage genåbner arket; »Vis i stamtræ« fra vejprofilen gør ikke.
  5. »Vis [Til] i træet« viser Familie ved Til, også når Til var fokus.
  6. Profilens »Slægtskab« og et `?til=`-link åbner arket.
  7. Største tekst: »Luk« synlig, hele vejen kan rulles.
  8. VoiceOver: titlen får fokus ved åbning, Slægtskab-knappen efter luk.
  Android: vejtrin og retur i emulatoren, ellers kendt rest.
- [ ] Draft-PR `[MÅ MERGES] feat(mobil): Slægtskab som ark (fase 4/5)` efter `docs/pull_request_template.md`, med
  `mobil: følger med i denne PR` og spec rev. 4 + denne plan som docs-commits.

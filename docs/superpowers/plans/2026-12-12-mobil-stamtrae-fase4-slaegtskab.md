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

**Udførelse:** Codex (`gpt-6.2-sol`, `medium`; Task 4 `high`) i klonen på `feat/mobil-stamtrae-4-slaegtskab`. Én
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
- Test: `mobile/src/data/__tests__/ditStamtrae.test.ts` (ny; fixture-mønster som `mobile/src/data/__tests__/sammenlign.test.ts`)

**Interfaces — Produces:**

```ts
export type StartEtiket = 'Dig' | 'Din forfar' | 'Startperson';
export type SammenlignSvar =
  | { art: 'foer-valg' }
  | { art: 'samme'; til: Person; svar: string }
  | { art: 'blod'; til: Person; svar: string; trin: VejTrin[] }
  | { art: 'aegteskab'; til: Person; svar: string }
  | { art: 'ingen'; til: Person; svar: 'Ingen blodsforbindelse i Aarbogen' };
export function sammenlignSvar(model: Model | null, fraId: string | null, tilId: string | null,
  startEtiket: StartEtiket): SammenlignSvar;
export function selvSvar(startEtiket: StartEtiket): string;
// 'Det er dig selv' | 'Det er din forfar' | 'Det er startpersonen'
```

Reglerne er dem, `useDitSlaegtsvej` og `TraeSkaerm` (`selvSvar`) har i dag, i rækkefølgen før valg → samme → blod →
ægteskab → ingen. Til kanoniseres via `model.canonicalIdById`. `foer-valg`, når model, Fra eller Til mangler. Blod: første
vej (`rel.lines[0]`) via `vejTrin`. Ægteskab: `slaegtskabsKontekst` art `min-aegtefaelle` eller `gift`, tekst via
`linjeTekst(slaegtskabsLinje(...))`. `useDitSlaegtsvej` bliver en tynd `useMemo` om `sammenlignSvar` (eller fjernes, hvis
Task 3/4 ikke bruger den).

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
ditTilLink: string | null;            // linkets mål, bevares selv når setDitTil gav null
ditSammenlignPause: { trinId: string } | null; // arket er lukket midlertidigt for et vejtrin
ditCentrerTaeller: number;            // øges af visTilITraeet
setDitTilLink: (id: string | null) => void;
pauseDitSammenlign: (trinId: string) => void;   // ditSammenlignAaben=false, pause={trinId}
genoptagDitSammenlign: () => void;              // pause → null, ditSammenlignAaben=true
afslutDitSammenlignPause: () => void;           // pause → null, arket forbliver lukket
visTilITraeet: (id: string) => void;
```

- `setDitTil(id)` fra brugeren (nyt Til eller `null` = »Ryd valget«) nulstiller `ditTilLink`.
- `dit-stamtrae.tsx` kalder ved `?til=` `setDitTilLink(til)` før `setDitTil(til)`, og `afslutDitSammenlignPause()` (et
  nyt link erstatter et midlertidigt lukket ark).
- Ved modelskift (de steder, hvor `ditStartId: gyldigtDitStart(...)` sættes i dag) gen-valideres Til: findes
  `ditTilLink` i den nye model, sættes `ditTilId` til det; ellers valideres `ditTilId` mod modellen (ukendt → `null`).
- `visTilITraeet(id)`: lukker arket (`ditSammenlignAaben=false`, pause → null), skifter til Familie og sætter fokus på
  `id` i `'dit'` med samme handlinger som profilens »Vis i stamtræ«, og øger `ditCentrerTaeller`. Historik: det udgående
  fokus og Til noteres hver højst én gang, Til øverst; er de samme person, én gang.
- Profilens »Vis i stamtræ« (`mobile/src/app/person/[id].tsx`) kalder desuden `afslutDitSammenlignPause()`.

- [ ] **Step 1: Fejlende test:**
  - `'linkmål overlever eksempeldata og rammer i live-modellen'`: `setDitTilLink('X'); setDitTil('X')` med en model uden
    X → `ditTilId === null`, `ditTilLink === 'X'`; indlæs en model med X → `ditTilId === 'X'`.
  - `'nyt Til og Ryd nulstiller linkmålet'`.
  - `'pause og genoptag beholder Fra og Til'`; `'afslut pause lukker uden at genåbne'`.
  - `'visTilITraeet centrerer også ved samme fokus og noterer én gang'`: fokus = Til i Generationer →
    `visning === 'familie'`, `ditCentrerTaeller` øget, og `senestSet` indeholder personen én gang, øverst.
  - `'visTilITraeet med andet fokus noterer begge, Til øverst'`.
- [ ] **Step 2:** `npx jest useStore` → FAIL.
- [ ] **Step 3:** Implementér.
- [ ] **Step 4:** Kør kontrollen → grøn.
- [ ] **Step 5:** Commit: `feat(mobil): store til slægtskabsarket – linkmål, midlertidig lukning og Vis Til`

### Task 3: `SammenlignArk` og søgevælgeren inde i arket

**Files:**
- Create: `mobile/src/components/stamtrae/SammenlignArk.tsx`
- Modify: `mobile/src/components/PersonPicker.tsx` (ny prop `inline?: boolean`: samme indhold uden egen `Modal`)
- Modify: `mobile/src/components/DitSlaegtsvej.tsx` (`DitSlaegtsvej` får `onTrin(id)` i stedet for `router.push`, og
  `trinRef`/`fokusTrinId` til VoiceOver-fokus; `DitSlaegtsfelt` erstattes af arkets egne felter og fjernes, hvis den ikke
  længere bruges)
- Test: `mobile/src/components/stamtrae/__tests__/SammenlignArk.test.tsx`

**Interfaces — Produces:**

```ts
export function SammenlignArk(props: {
  visible: boolean;
  fraId: string | null; tilId: string | null; startEtiket: StartEtiket;
  offlineTilMangler: boolean;              // vis offlineforklaring ved Til
  fokusTrinId?: string | null;             // VoiceOver-fokus ved genoptagelse
  onVaelgFra: (id: string) => void;
  onVaelgTil: (id: string | null) => void; // null = Ryd valget
  onTrin: (id: string) => void;
  onVisTil: (id: string) => void;
  onLuk: () => void;                       // Luk-knap, nedstrygning og Android-tilbage
  onLukket?: () => void;                   // iOS onDismiss; Android: næste frame efter visible=false
}): JSX.Element;
```

- `Modal` med `presentationStyle="pageSheet"`, `animationType="slide"`, `allowSwipeDismissal`, `onRequestClose={onLuk}`,
  `onDismiss={onLukket}` (iOS). Android: `onLukket` kaldes via `requestAnimationFrame`, når `visible` går fra true til
  false.
- Indhold i en `ScrollView` (`keyboardShouldPersistTaps="handled"`): titel »Slægtskab« (`accessibilityRole="header"`),
  indledning »Er vi i familie?«, Fra-række og Til-række, hver med navn og »Skift« (`accessibilityLabel` »Fra: [navn].
  Skift« / »Til: [navn]. Skift«, uden navn »Fra: vælg person« / »Til: vælg person«), »Ryd valget« ved Til, svaret
  (`sammenlignSvar`; `foer-valg` → »Vælg Fra og Til for at se slægtskabet.«, `accessibilityLiveRegion="polite"`), vejen
  (`DitSlaegtsvej` med `onTrin`), »Vis [Til-navn] i træet« kun ved gyldigt Til, og »Luk«. »Luk« står uden for
  `ScrollView` (altid synlig).
- »Skift« viser `PersonPicker inline` i stedet for arkets indhold; »Annullér« vender tilbage med fokus på feltet.
- VoiceOver: ved `onShow` → `AccessibilityInfo.setAccessibilityFocus` på titlen; er `fokusTrinId` sat, på det trin.

- [ ] **Step 1: Fejlende test:**
  - `'arket viser titel, indledning, Fra og Til med Skift'`.
  - `'før valg uden Til'`; `'svar og vejtrin ved blodsforbindelse'`.
  - `'Skift viser søgevælgeren inde i arket og Annullér vender tilbage'` (ingen ekstra `Modal`).
  - `'vejtrin kalder onTrin, ikke router'`.
  - `'Vis Til findes kun ved gyldigt Til'`; `'Ryd valget kalder onVaelgTil(null)'`.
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
- Modify: `mobile/src/components/stamtrae/Bundlinje.tsx` (kun hvis nødvendigt for fokus-ref på Slægtskab)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

- Fjern sammenligningen på samme skærm (`ScrollView` med `DitSlaegtsfelt`/`DitSlaegtsvej`, Fra-pickeren »Start fra«).
  Træet (tom tilstand eller `VariantA/B/C`) tegnes altid; `SammenlignArk` lægges ovenpå med `visible={ditSammenlignAaben}`.
- Bundlinjens `visning` og valgte markering ændres ikke af arket. Slægtskab-knappen åbner arket (`aaben` = arket er
  åbent). At trykke på en visningsknap, mens arket er åbent, er ikke muligt (arket dækker).
- `onLuk` → `setDitSammenlignAaben(false)`; efter `onLukket` går VoiceOver-fokus til bundlinjens Slægtskab-knap.
- `onTrin(id)` → `pauseDitSammenlign(id)`; ved `onLukket` med pause → `router.push('/person/' + id)` (noteres som
  profilbesøg som i dag).
- `dit-stamtrae.tsx`: når skærmen får fokus igen (`useFocusEffect`) og `ditSammenlignPause` findes → `genoptagDitSammenlign()`
  og `fokusTrinId = pause.trinId`.
- `onVisTil(id)` → `visTilITraeet(id)`. `VariantA`'s `key` bliver `${fokusperson.id}:${ditCentrerTaeller}` i Dit stamtræ,
  så samme id centreres igen.
- `?til=` uden identitet: arket åbner med tomt Fra; efter Luk viser Dit stamtræ introduktionen (`foersteGang` som i dag).

- [ ] **Step 1: Ret og tilføj test** (erstat fase 1-testene for luk via bundlinjen og søgning under sammenligningen):
  - `'Slægtskab åbner arket over træet, og Luk viser samme visning og fokus'` (træet er stadig monteret mens arket er åbent:
    fokusnavnet findes under arket).
  - `'vejtrin åbner profilen, og Tilbage genåbner arket med samme Fra og Til'`.
  - `'profilens Vis i stamtræ fra en vejprofil genåbner ikke arket'`.
  - `'profilens Slægtskab fra en vejprofil starter et nyt forløb'` (ny Til, Fra = identiteten).
  - `'Vis Til lukker arket, vælger Familie og fokuserer Til'`.
  - `'?til= uden identitet: tomt Fra, og Luk viser introduktionen'`.
  - Den eksisterende `?til=`-test (samme link åbner igen efter Luk) består uændret i indhold.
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

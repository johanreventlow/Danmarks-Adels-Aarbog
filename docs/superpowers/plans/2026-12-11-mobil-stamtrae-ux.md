# Mobil stamtræ — fast bundlinje og tre visninger: implementeringsplan (revision 3)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stamtræet får en fast bundlinje med tre visninger (Familie, Generationer, Slægtled) og Slægtskab, et
søgefelt med hjem som første forslag og et roligere Familie-billede. Ingen funktion forsvinder.

**Architecture:** Én skærm pr. træ (`TraeSkaerm`, `trae: 'dit' | 'slaegt'`). Bundlinjen skifter visning *på samme
skærm*. Valget ligger i storen som `visning` pr. træ og afløser `variant`. Der er ingen nye ruter (revision 1's
stakke og `useTur` udgår). Profilen ligger i rodstakken over fanen, så træet forbliver monteret under den.
- Ren logik ligger i `mobile/src/data/` med enhedstest, så skærmene kun tegner.
- Nye komponenter ligger i `mobile/src/components/stamtrae/`. *(rev. 3)* `VariantC` (Generationer) og `VariantB`
  (Slægtled) bliver i `TraeSkaerm.tsx` og får kun små rettelser; arket flyttes ud i fase 4.

**Tech Stack:** Expo v56 / expo-router. Læs <https://docs.expo.dev/versions/v56.0.0/> før kode (`mobile/AGENTS.md`).
Desuden React Native, `react-native-svg`, zustand (`useStore`), jest + `expo-router/testing-library` og `@daa/core`.

**Spec:** `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md`, revision 3. Læs den før hver fase. Ved
uenighed vinder spec'en, og afvigelsen meldes til controlleren.

## Udførelse (projektejeren 11/12: kodningen sker med Codex)

- **Implementer:** Codex (`gpt-6.2-sol`) kører én fase pr. kørsel. Effort:
  - fase 1-ombygningen `high` (store, navigationshændelser og mange test),
  - fase 2 `medium`,
  - fase 3 `medium`,
  - fase 4 `medium`,
  - fase 5 `high` (loader og klassifikation).
- **Grene:**
  - Fase 1 fortsætter på `feat/mobil-stamtrae-1-fokus` oven på de fem commits fra revision 1 (`7dff20eb`..`f723e93d`).
    Codex arbejder i en lokal klon (worktrees tillader ikke Codex' commits). Controlleren henter commits ind i
    worktreen med fast-forward.
  - Fase 2-5 starter fra `origin/main`, efter den forrige PR er merget: `feat/mobil-stamtrae-2-generationer`,
    `-3-slaegtled`, `-4-ark` og `-5-slaegt`.
- **Commits:** Codex er eneste skriver i sin klon og må committe atomart pr. task med beskeden fra planen.
  Conventional Commits, dansk, ingen attributions- eller sessionslinjer. Codex pusher aldrig.
- **Kun controlleren** (Claude-sessionen) læser diffen, kører fasens kontrol, bygger til telefonen
  (`~/.private/daa/telefon-build.sh`; Codex må ikke læse eller køre noget under `~/.private`), pusher og opretter PR.
- **Codex rører ikke:** `.env*`, `work_presens*/` og prod. Ingen netværkskald ud over npm og Expo-docs.
- **Fase 2-5 planlægges i detaljer**, før fasen starter, ud fra koden efter den forrige fases merge. Afsnittene her
  fastlægger indhold, grænseflader og test.

## Global Constraints

- **Kun `mobile/`:** Ingen ændringer i `web/`, `schema.sql`, `db-*.sql`, RLS eller `packages/`. Ingen prod-DDL.
  *(rev. 3)* Undtagelse: fase 3 Task 3.1 tilføjer en ren funktion i `packages/core` (projektejerens valg af B
  12/12). Eksisterende core-funktioner og web ændres ikke.
- **Fasens kontrol** (ikke Codex' egen vurdering):

  ```bash
  cd mobile && npx tsc --noEmit && npx tsc --noEmit -p tsconfig.test.json && npx jest
  cd .. && npm run test -w @daa/core -- paritet
  ```
- **Trykflader** er mindst 44 × 44 pt (`NavigationSize.pressTarget` fra `@/theme/tokens`) og overlapper ikke
  hinanden, bundlinjen eller fanebjælken.
- **Tekststørrelse:** Ingen tekst under `MinimumTypeSize` (11 px).
- **Betegnelser:** »Familie«, »Generationer«, »Slægtled« og »Slægtskab«. »Fokus«, »Spor«, »Stamlinje«,
  »Kolonner« og »Følg linjen« står ikke i UI efter fase 1 (Generationer og Slægtled bevarer deres gamle indhold til
  fase 2-3, men ikke de gamle ord i knapper og overskrifter).
- **Ingen pynt, der ligner betjening.** ‹ › ▲ ▼ og ▾ står kun ved noget, der kan trykkes på.
- **Usikkerhed må ikke skjules:** konfidens, »formodet«, »Kun i …« og bogens forbehold vises og læses op, hvor de
  vises i dag, og ved kanten de hører til.
- **Eksempeldata i test** er opdigtede (»Alma Prøvesen«-stilen i `slaegtsnavigation.test.tsx`), aldrig virkelige
  personer.
- **PR'er** oprettes af controlleren som `--draft` med titlen `[MÅ MERGES] feat(mobil): …`. Brødteksten følger
  `docs/pull_request_template.md` med linjen `mobil: følger med i denne PR (ændringen er kun i mobilappen)`.

## Review Focus

1. **Profil åbnet fra Generationer eller Slægtled, og så tilbage.** Visning og fokus er de samme, og »Senest set«
   har kun fået profilbesøget. Rodstakkens `blur` må ikke tælle som afgang. Test: 1.9.
2. **Fanetryk:** Første tryk på Dit stamtræ fra en anden fane genoptager visningen. Kun tryk på den *aktive* fane
   nulstiller til Familie. Slægterne-fanen åbner stadig arket. Test: 1.9.
3. **Fokus, dig og Fra er tre forskellige personer.** Et skift af Fra flytter ikke træet. Hjem går til dig, ikke
   til Fra. Et `?til=` sætter Fra til dig, en manuel genåbning bevarer Fra. Test: 1.8 og 1.9.
4. **Ingen identitet / offline:** »Vis i stamtræ« uden identitet viser træet, ikke introduktionen. Et
   identitetsvalg i eksempeltræet overlever ikke tilbagevenden til live. Test: 1.9.
5. **Træ uden personer eller fokus:** Alle tre visninger viser »Søg efter en person« eller »Ingen personer
   tilgængelige«, aldrig en tom skærm eller et nedbrud. Test: 1.10.

---

## Fase 1 — Bundlinje, søgefelt og Familie (PR 1, ombygning, Codex `high`)

Allerede bygget og beholdt fra revision 1:
- `setDitStart` flytter ikke fokus (`7dff20eb`).
- `gaaTilForslag` (`mobile/src/data/gaaTilForslag.ts`), `hjemEtiket`/`hjemMaal`/`traeSlot` (`data/hjem.ts`) og
  `gaaHjem` i storen.
- `fokusRulY` og `naboSoeskende` (`data/fokusRul.ts`) og Familie, der åbner rullet ind (`f723e93d`).

Det, der ombygges eller fjernes: den faste »Er vi i familie med …?«-knap og Fra-linjen nederst
(`DitSlaegtsfelt`-placeringen fra `af921dc8`), undertitlen »Gå til person ▾« (`53ad1ca6`), turknapperne
`Spor`/`Slægtled`/hjem i `VariantA` og `‹ Fokus` (`cc3d9abb`) samt knapperne ved siden af rækkerne (`f723e93d`).

Rækkefølge: 1.6 → 1.7 → 1.8 → 1.9 → 1.10 → 1.11.

### Task 1.6: `visning` afløser `variant`, og »Senest set« følger handlinger (store)

**Files:**
- Modify: `mobile/src/store/useStore.ts` (`TraeTilstand`, `tomtTrae`, `startTraeer`, `aktiverTrae`, `setVariant`,
  `setFocus`, `selectAncestor`, `selectDescendant`, `moveSnapSib`, `gaaHjem`)
- Modify: `mobile/src/components/TraeSkaerm.tsx` (læser `visning` i stedet for `variant`; `VariantB`'s `nyMidte`)
- Test: `mobile/src/store/__tests__/useStore.fokus.test.ts`

**Interfaces:**
- Produces:
  ```ts
  export type Visning = 'familie' | 'generationer' | 'slaegtled';
  // TraeTilstand: `visning: Visning` afløser `variant: TreeVariant`. TreeVariant slettes.
  setVisning: (v: Visning, trae?: TraeNoegle) => void;
  setFocus: (id: string, trae?: TraeNoegle, opts?: { noter?: boolean }) => void; // kun opts er nyt; noter standard true
  gaaTil: (id: string, trae?: TraeNoegle) => void;   // »Gå til person«-valg og hjem
  ditSammenlignAaben: boolean;                        // ikke på disken
  setDitSammenlignAaben: (aaben: boolean) => void;
  ```
- `trae` udeladt = det aktive træ. Skriver til det andet træs slot (`traeer[trae]`), når `trae` ikke er aktivt.
- `setVisning(v, trae)`:
  - Samme visning: intet.
  - Forlader man `generationer` eller `slaegtled`, noteres slottets fokus én gang (`noterSet(focusId, trae)`).
  - Initialiseringen fra `setVariant` bevares: `generationer` bygger `snapPath`/`snapDepth` fra fokus, `slaegtled`
    sætter `anchorId` til fokus (eller `rootId`) og nulstiller `up`/`down`.
- `gaaTil(id, trae)`: Er visningen `generationer`/`slaegtled`, noteres det udgående fokus, og derefter
  `setFocus(id, trae, { noter: false })`. I `familie`: `setFocus(id, trae)` (noterer målet, som i dag).
  `gaaHjem(trae)` bliver `gaaTil(hjemMaal(get(), trae), trae)` og gør intet ved `null`.
- Bevægelser inden for Generationer og Slægtled noterer ikke længere: `selectAncestor`, `selectDescendant`,
  `moveSnapSib` (også med `{ aktivt: true }`) og alle direkte `setFocus`-kald i `VariantB`/`VariantC`: `nyMidte`,
  kandidater, uforbundne, fallback-kort og »Hendes slægt« (`TraeSkaerm.tsx:431,450-453,484,719-722`) bruger
  `{ noter: false }`.
- Slægtens bevarede linjehop (`pickLinje`/`clearLinje`, til fase 5) følger `gaaTil`'s regel: i Generationer/Slægtled
  noteres det udgående fokus, i Familie målet.
- Et tomt eller ugyldigt udgående fokus noteres aldrig (guard før `noterSet`).
- Koldstart og `startTraeer`: `visning: 'familie'` i begge træer. `aktiverTrae` gemmer/henter `visning` pr. træ.

- [ ] **Step 1: Test** i `useStore.fokus.test.ts` med store-testens egen fixture `svar()` (personerne `'1'`-`'4'`):
  - `'visning gemmes pr. træ'`: `setVisning('generationer', 'dit')`, `aktiverTrae('slaegt')` → `visning ===
    'familie'`; `aktiverTrae('dit')` → `'generationer'`.
  - `'Generationer bygger sporet fra fokus'`: fokus `'3'` → `setVisning('generationer')` giver `snapPath`
    `['1','2','3']`.
  - `'Senest set noteres ved afgang fra Generationer, ikke ved bevægelser'`: fokus `'3'`, `senestSet` `[]`,
    `setVisning('generationer')`, `moveSnapGen(-1)` → fokus `'2'`; `moveSnapGen(1)` og `moveSnapSib(1, { aktivt:
    true })` → fokus `'4'`; `senestSet` stadig `[]`. `setVisning('familie')` → `senestSet` præcis `['4']`.
  - `'gaaTil i Slægtled noterer det udgående fokus'`: i `slaegtled` med fokus `'2'` giver `gaaTil('3')`
    `senestSet` præcis `['2']` og fokus `'3'`.
  - `'gaaTil i Familie noterer målet'`: `senestSet` præcis `['3']`.
  - `'setVisning på det inaktive træ rører ikke det aktive'`: begge slots kontrolleres.
  - Opdatér historikforventningerne i de eksisterende test af pladsskifte og korttryk (`useStore.fokus.test.ts`
    ca. l. 168-194 og 249-254), så bevægelser i B/C ikke noterer.
- [ ] **Step 2:** `cd mobile && npx jest useStore.fokus`. Forventet: FAIL.
- [ ] **Step 3:** Implementér. Erstat alle `variant`-læsninger i `TraeSkaerm.tsx` med `visning` (`'A'` → `'familie'`,
  `'B'` → `'slaegtled'`, `'C'` → `'generationer'`). Indholdet (`VariantA/B/C`) er uændret i denne task.
- [ ] **Step 4:** `npx tsc --noEmit && npx jest`: PASS (eksisterende test, der kalder `setVariant`, skrives om til
  `setVisning`).
- [ ] **Step 5:** Commit `refactor(mobil): stamtræets visning afløser variant, og Senest set følger handlinger`.

### Task 1.7: Ikoner

**Files:**
- Create: `mobile/src/components/TraeIcon.tsx` (R3)
- Modify: `mobile/src/components/SkjoldIcon.tsx` (H1-hjertet)
- Create: `mobile/src/components/stamtrae/ikoner.tsx`
- Modify: `mobile/src/app/(tabs)/_layout.tsx` (fanen Dit stamtræ bruger `TraeIcon`)
- Test: `mobile/src/components/stamtrae/__tests__/ikoner.test.tsx`

**Interfaces:**
- Produces: `TraeIcon`, `FamilieIkon`, `GenerationerIkon`, `SlaegtledIkon`, `SlaegtskabIkon`, alle med samme
  signatur som `BorgIcon`: `({ color, size }: { color: ColorValue; size: number })`.
- Geometri, stregbredde, `opacity` og `strokeDasharray={[1.4, 1.9]}` står ordret i spec'ens tabel (afsnittet
  »Bundlinjen«) og »Faneikoner«. Stregformer: `fill="none"`. Udfyldte former: `fill={color}`, ingen streg.
- Hjertet føjes til `SkjoldIcon` med `fill={color}`, så det følger fanens farve.

- [ ] **Step 1: Test** `'ikonerne tegnes med den givne farve'`: render hvert ikon med `color="#123456"` og
  `size={24}`, og forvent, at mindst ét element har `stroke` eller `fill` `"#123456"`, og at intet element har en
  anden farve. For `SkjoldIcon`: hjertets sti findes med `fill="#123456"`.
- [ ] **Step 2:** FAIL → implementér → PASS.
- [ ] **Step 3:** Commit `feat(mobil): træikon R3, skjold med hjerte og bundlinjens ikoner`.

### Task 1.8: Bundlinje og søgefelt i begge træer

**Files:**
- Create: `mobile/src/components/stamtrae/Bundlinje.tsx`
- Create: `mobile/src/components/stamtrae/Soegefelt.tsx`
- Modify: `mobile/src/components/PersonPicker.tsx` (deaktiverede forslag)
- Modify: `mobile/src/data/gaaTilForslag.ts` og `__tests__/gaaTilForslag.test.ts`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`header`, `kontroller`, `VariantA`'s turrække, `‹ Fokus`,
  placeringen af `DitSlaegtsfelt`)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`

**Interfaces:**
- Produces:
  ```ts
  export function Bundlinje(p: {
    visning: Visning; onVisning: (v: Visning) => void;
    slaegtskab?: { aaben: boolean; onPress: () => void }; // kun Dit stamtræ
    onLayout?: (e: LayoutChangeEvent) => void;          // højden bruges til træets paddingBottom
  }): React.JSX.Element;
  export function Soegefelt(p: { navn: string | null; onPress: () => void }): React.JSX.Element;
  ```
- **Bundlinje:** fast nederst over fanebjælken (som `DitSlaegtsfelt` i dag). Visningsknapperne står til venstre,
  Slægtskab til højre adskilt med afstand.
  - Ikke-valgt: gråt ikon (`Colors.inkMuted`). Valgt: bordeaux pille med ikon og navn, `accessibilityState={{
    selected: true }}`. Navnet må afkortes (`numberOfLines={1}`), ikonet aldrig.
  - `accessibilityLabel`: `'Familie – familien omkring personen'`, `'Generationer – op og ned gennem
    generationerne'`, `'Slægtled – ét slægtled ad gangen'` og `'Slægtskab – er vi i familie?'`. Slægtskab har
    `accessibilityState={{ expanded: aaben }}` og ikonet i bordeaux streg.
- **Søgefelt:** under topbjælken i fuld bredde: lup, fokusnavnet (`numberOfLines={1}`) og »Søg«.
  `accessibilityLabel` er `` `Gå til person. Viser ${navn}` `` og uden fokus `'Søg efter en person'`. Det afløser
  undertitlen »Gå til person ▾« i Dit stamtræ og rækken »Viser … Skift ▾« i Slægtens stamtræ. Slægtens linjeknapper
  bliver stående under feltet til fase 5.
- **PersonPicker:** forslagstypen får `deaktiveret?: boolean`. Et deaktiveret forslag tegnes nedtonet, har
  `accessibilityState={{ disabled: true }}` og kalder ikke `onPick`.
- **`gaaTilForslag`** får et eksplicit hjemforslag i argumentet, `hjem: GaaTilForslag | null`, som kaldstedet
  bygger med `hjemMaal(s, trae)` og `hjemEtiket`. `meId`/`meRolle` udgår af argumentet. Hjem står først; det gamle
  »★ Mig«/»★ Min forfar« udgår; `'▲ Slægtens stamfader'` springes over, når id'et er hjemmålet.
  - Dit stamtræ med identitet: `{ id, etiket: '★ Til dig' | '★ Til din forfar', undertekst: navn, deaktiveret:
    fokus === id }`. Deaktiveret på grund af fokus: `undertekst` er `'Du står allerede her'`, og det læses op.
  - Offline uden personen i eksemplet: `{ etiket: '★ Til dig – du findes ikke i eksemplet', deaktiveret: true }`.
  - Uden identitet: `hjem: null`.
  - Slægtens træ: `'Til stamfaderen'` mod `hjemMaal(s, 'slaegt')`, deaktiveret ved fokus. Intet »★ Mig«.
  - **Fra-vælgeren** genbruger listen med et hjemforslag, der aldrig er deaktiveret (`'★ Mig'`/`'★ Min forfar'`).
  - »Gå til person« hedder sådan i begge træer (også titlen i Slægtens træ).
- **Valg i »Gå til person«** kalder `gaaTil(id, trae)` (1.6). Visningen bevares.
- **Bundlinjens visningsknapper** kalder `setVisning(v, trae)`. `VariantA`'s turrække (`Spor`, `Slægtled`, hjem) og
  `‹ Fokus` fjernes.
- **Den eksisterende sammenligning bevares uændret gennem 1.8** (feltet og Fra-linjen står over bundlinjen). Den
  flyttes samlet med sin nye adfærd og sine test i 1.9.

- [ ] **Step 1: Test** `gaaTilForslag` (den eksisterende test med personerne `'1'`/`'2'`/`'3'`):
  - Med et hjemforslag for `'1'` er første forslag hele objektet, inklusive `undertekst`.
  - `hjem: null` → intet forslag starter med `'★'`.
  - Et deaktiveret hjemforslag bevares som deaktiveret.
  - `'▲ Slægtens stamfader'` mangler, når rodens id er hjemmålet.
  - Linjegrupperne og »Senest set« som før.
  - Test også hjælperen, der bygger hjemforslaget ved kaldstedet (`hjemForslag(s, trae, fokus)` i `data/hjem.ts`):
    `'★ Til din forfar'`, `'Du står allerede her'`, offline-teksten og `'Til stamfaderen'`.
- [ ] **Step 2: Navigationstest:**
  - `'bundlinjen skifter visning på samme skærm'`: `vis('/dit-stamtrae')` med `morTrae`; knappen
    `'Familie – familien omkring personen'` har `selected: true`; tryk `'Generationer – op og ned gennem
    generationerne'` → pathname stadig `'/dit-stamtrae'`, Generationer-knappen `selected`, `'Denne generation'`
    findes ikke.
  - `'hjem står øverst i Gå til person og bevarer visningen'`: i Generationer med fokus `'404'`, tryk
    `'Gå til person. Viser …'` og så `'★ Til dig'` → fokus `'101'`, visning stadig `'generationer'`.
  - `'slægtens træ har bundlinjen uden Slægtskab'`: `/slaegt/reventlow/stamtrae` har de tre visningsknapper og
    ingen `'Slægtskab – er vi i familie?'`; `'Skift ▾'` findes ikke.
  - Ingen tekst `'Spor'`, `'Kolonner'`, `'Fokus'`, `'følg linjen'`, `'‹ Fokus'` eller `'Gå til person ▾'` i nogen
    af de tre visninger, også Slægtled uden slægtledstal (ankerkolonnens fallback `col.label` »Fokus« oversættes i
    mobilens gengivelse, `TraeSkaerm.tsx:414-418`, og `VariantC`'s handlingsetiket og oplæsning, `:715-729`, rettes).
  - Hver visning har sin overskrift (`'Familie'`, `'Generationer'`, `'Slægtled'`) med `accessibilityRole="header"`
    øverst i indholdet; den ruller med.
- [ ] **Step 3:** Opdatér eksisterende test, der bruger knapperne `'Spor'`, `'Slægtled'`, `'‹ Fokus'`,
  `'★ Til dig'` i træet eller `'Gå til person ▾'`, til bundlinjens og søgefeltets navne.
- [ ] **Step 4:** FAIL → implementér → `npx jest`: PASS.
- [ ] **Step 5:** Commit `feat(mobil): fast bundlinje med visninger og søgefelt med hjem i begge stamtræer`.

### Task 1.9: Slægtskab, indgange og afgang fra træet

**Files:**
- Modify: `mobile/src/components/TraeSkaerm.tsx` (sammenligningen, `foersteGang`, afgangen)
- Modify: `mobile/src/components/DitSlaegtsvej.tsx` (`DitSlaegtsfelt` og Fra-linjen flyttes ind i sammenligningen)
- Modify: `mobile/src/app/(tabs)/dit-stamtrae.tsx` (`?til=`)
- Modify: `mobile/src/app/(tabs)/_layout.tsx` (`tabPress` på Dit stamtræ)
- Modify: `mobile/src/app/person/[id].tsx:425-438` (»Vis i stamtræ«)
- Modify: `mobile/src/store/useStore.ts` (`setMe` offline, `load`, `ditVistUdefra`)
- Test: `mobile/src/navigation/__tests__/slaegtsnavigation.test.tsx`, `useStore.fokus.test.ts`

**Interfaces:**
- **Sammenligningen (indtil arket i fase 4):** Felt, visningsbetingelse og berørte test flyttes samlet her. Når
  `ditSammenlignAaben` er sand, viser Dit stamtræ i stedet for træet: Fra-linjen (`` `Fra: ${navn}. Skift` ``,
  uden Fra `'Fra: vælg person'`), Til-feltet og svaret (`DitSlaegtsvej`) eller »før valg«. Bundlinjen står fortsat.
  - Til-navnet slås op fra `ditTilId`, ikke fra `vej` (som er `null` ved tomt Fra). `DitSlaegtsfelt`'s `fraNavn`
    bliver `string | null`.
  - »Ryd valget« bliver i sammenligningen og viser før valg.
  - Slægtskab-knappen skifter `ditSammenlignAaben`. Lukning bevarer `ditTilId` og `ditStartId`.
  - Et tryk på den valgte visningsknap lukker og bevarer visningen. En anden visningsknap lukker og skifter.
  - Den præcise rulleposition kræves ikke før fase 4. Familie ruller ind ved fokus som ved start.
- **`?til=`** forbruges i `dit-stamtrae.tsx`, når Dit stamtræ er fokuseret og `status === 'ready'`:
  `setDitStart(null)`, `setDitTil(id)` (ukendt id → `null`, før valg), `setDitSammenlignAaben(true)`,
  `ditVistUdefra = true`. Derefter fjernes nøglen med rutens `navigation.replaceParams` (øvrige parametre bevares).
  **Ikke** `router.setParams({ til: undefined })`: Expo Router 56 serialiserer det som `?til=undefined`
  (`BaseRouter.js:22`, `getRouteInfoFromState.js:134`). Den gamle `anvendt`-ref udgår.
- **»Vis i stamtræ«** (`person/[id].tsx`): først `setVisning('familie', 'dit')` (noterer det hidtidige fokus, hvis
  man stod i Generationer/Slægtled), så `setFocus(id, 'dit')`, `setDitSammenlignAaben(false)`,
  `markerDitVistUdefra()` og `router.dismissTo('/dit-stamtrae')`.
- **Fanetryk** (`_layout.tsx`, `listeners={({ navigation }) => ({ tabPress })}` på `dit-stamtrae`; hændelsen udsendes
  før navigationen og også ved aktivt tryk, `BottomTabBar.js:258-271`): kun når fanen allerede er fokuseret
  (`navigation.isFocused()`): `setVisning('familie', 'dit')` og `setDitSammenlignAaben(false)`. Ellers intet.
  Slægterne-fanen er uændret.
- **Uden identitet:** `ditVistUdefra: boolean` (ikke på disken) sættes af »Vis i stamtræ« og `?til=` og ryddes ved
  afgang fra Dit stamtræ. `foersteGang` er falsk, når den er sand. Uden identitet og med `?til=` åbner
  sammenligningen med tomt, valgbart Fra.
- **Afgang fra træet (grundregel 5):** Når brugeren forlader et træ, mens visningen er `generationer`/`slaegtled`,
  noteres det afgående træs fokus én gang, i det træs eget slot. Afgang er:
  - at fane-navigatorens valgte rute skifter væk fra træets fane (følg både den gamle og den nye valgte rute; en
    `state`-callback i `Tabs.Screen.listeners` udføres for den *nye* rute, `useNavigationBuilder.js:519-562`),
  - eller at Slægtens træ faktisk fjernes fra sin indlejrede stak (‹ tilbage, `beforeRemove`).

  At åbne en profil, søgearket eller slægtsarket er *ikke* afgang, selv om rodstakken sender `blur` videre til
  fanen (`useFocusEvents.js:44-57`). Mekanismen vælges efter Expo v56-docs; testene afgør.
- **Offline identitet:** `setMe` uden `source === 'live'` ændrer kun identiteten i hukommelsen. Når `load` lykkes
  live, læses gemt id og rolle som ét par fra AsyncStorage (`ME_KEY`, `ME_ROLLE_KEY`). Parret bruges til live-
  startfokus (`startTraeer`), og identitet og model publiceres i samme guardede `set`, også ved tomt lager (så et
  midlertidigt offline-`meId` ryddes). Et gyldigt gemt træfokus går fortsat forud for identiteten i startkæden.

- [ ] **Step 1: Navigationstest:**
  - `'Slægtskab åbner og lukker sammenligningen og bevarer Fra og Til'`: `vis('/dit-stamtrae')` med `stitrae`,
    `meId: '101'`. Tryk Slægtskab, vælg Til Bertel → `'JA · 3 LED'`. Skift Fra til Carl → `'JA · 2 LED'`. Tryk
    Slægtskab (luk) → `'Denne generation'` findes. Tryk igen → `'JA · 2 LED'` og `'Fra: Carl Papirsen. Skift'`.
  - `'en anden visningsknap lukker sammenligningen og skifter'`.
  - `'et til-link åbner sammenligningen, nulstiller Fra og kan bruges igen'`: med `ditStartId: '303'` giver
    `vis('/dit-stamtrae?til=202')` `'JA · 3 LED'` og `'Fra: Alma Prøvesen. Skift'`. Fuld runde via profilens
    Slægtskab-knap → svar → luk → samme profil og knap igen viser svaret. `getPathnameWithParams()` indeholder ikke
    `til` efter nogen af åbningerne, og en almindelig profilretur genåbner ikke en lukket sammenligning.
  - `'et ukendt til åbner før valg'` og `'gyldigt Til med tomt Fra'` (uden identitet: `'Fra: vælg person'` og Til-navnet
    står).
  - `'manuel genåbning bevarer Fra og Til'`: fokus `'404'`, dig `'101'`, Fra `'303'`, Til `'202'` → luk og åbn →
    samme Fra og Til, fokus `'404'`.
  - `'profil og tilbage bevarer visning, fokus og Senest set'`: i Generationer og i Slægtled med fokus `'303'`
    (send layout til Generationer før korttryk) åbn profilen for en *anden* person og gå tilbage → samme visning,
    fokus `'303'`, og `senestSet` har kun profilbesøget som ny post.
  - `'faneskift fra Generationer noterer fokus én gang'`: med de rigtige faneknapper, Dit/Generationer → Kort →
    `noterSet` er kaldt præcis én gang med `('303', 'dit')` (spy, fordi listen deduplikerer); tilbage → visning
    stadig `'generationer'`.
  - `'tilbage fra Slægtens træ i Slægtled noterer i slægtens slot'`: Slægtens træ, Slægtled, ‹ tilbage → én
    notering i `slaegt`, ingen i `dit`.
  - `'tryk på den aktive fane nulstiller til Familie'` og `'første tryk fra en anden fane genoptager visningen'`.
  - `'Vis i stamtræ åbner Familie'`: fra Generationer, åbn profil → `'Vis i stamtræ'` → `'Denne generation'`, fokus
    = profilens person, sammenligningen lukket.
  - `'Vis i stamtræ uden identitet viser træet, ikke introduktionen'`; bagefter Kort-fanen og tilbage → introduktionen.
  - `'et valg i eksempeltræet overlever ikke tilbagevenden til live'` (i `useStore.fokus.test.ts` med den rigtige
    `load()` og syntetiske svar, ikke `vis()`, der erstatter `load`/`hydrateMe`): gem `'2'`/`'forfar'`, fald til
    seed, vælg `'s3'`/`'mig'` → hjem går til `'s3'`; live-genforsøg lykkes → `meId === '2'`, `meRolle ===
    'forfar'`, lageret uændret. Samme med tomt lager → `meId === null` efter live.
- [ ] **Step 2:** FAIL → implementér → `npx jest`: PASS. Opdatér test, der forventer `til` i adressen efter brug.
- [ ] **Step 3:** Commit `feat(mobil): Slægtskab i bundlinjen, indgange uden identitet og Senest set ved afgang`.

### Task 1.10: Familie: pile som overlag, overskrift, forbehold og tom tilstand

**Files:**
- Create: `mobile/src/components/stamtrae/RaekkePil.tsx`
- Modify: `mobile/src/components/TraeSkaerm.tsx` (`VariantA`, `BoerneRaekke`, tom tilstand)
- Modify: `mobile/src/data/fokusRul.ts` og test (`feltH` er nu bundlinjens højde)
- Test: navigationstest

**Interfaces:**
- Produces: `RaekkePil({ retning, label, onPress }: { retning: 'forrige' | 'naeste'; label: string; onPress: () =>
  void })`. Rund, halvgennemsigtig cirkel ca. 32 pt over rækkens kant (`position: 'absolute'`), trykflade mindst 44
  pt (`hitSlop`).
- **Søskendepile** (»Denne generation«): vises, når `naboSoeskende` giver en nabo i retningen, også når begge kort er
  synlige. Tryk → `setFocus(nabo, trae)`, og rækken ruller til den. Labels: `` `Forrige søskende: ${navn}` `` /
  `` `Næste søskende: ${navn}` ``. Positionen `` `${i+1} af ${n} søskende` `` står med
  `accessibilityLiveRegion="polite"`.
- **Børnepile:** vises, når der er en kortposition uden for udsnittet i retningen (målt med `onScroll`,
  `onContentSizeChange` og `onLayout`). Tryk ruller én kortbredde. Labels `'Forrige børn'` / `'Flere børn'`.
- Begge skjult ved nul eller én person. Forsvinder en pil efter tryk, flyttes VoiceOver-fokus til det kort, handlingen
  landede på (`AccessibilityInfo.setAccessibilityFocus`).
- **Forbehold ved børn:** Et barn med `formodet` eller anden konfidens i børnerækken viser markøren på kortet og
  har den i `accessibilityLabel` (modellens barnekonfidens, samme kilde som forældrekortene).
- **Tom tilstand** (alle tre visninger, i `TraeSkaerm` før visningen vælges): Ved klar model uden gyldigt fokus står
  »Søg efter en person« som knap, der åbner »Gå til person«. Uden søgbare personer: »Ingen personer tilgængelige«.

- [ ] **Step 1: Test:**
  - `'Næste søskende flytter fokus, og pilen findes ikke ved enden'`: `morTrae` uændret (halvsøsteren Hilda
    `'808'`); fokus `'101'` → `'Næste søskende: …'` sætter fokus `'808'`; derefter ingen `'Næste søskende: …'`, og
    positionen står.
  - `'enebarn har ingen søskendepile'`.
  - `'formodet barn ses og læses op'`: `morTrae` med fokus `'303'` → Hildas børnekort viser konfidensmarkøren og har
    den i sin label.
  - `'børnepilen ruller én kortposition'`: ny fixture med flere børn i samme ægteskab; send bredde-, indholds- og
    scrollhændelser → `'Flere børn'` ruller én kortbredde, forsvinder ved enden, og VoiceOver-fokus sættes på kortet
    (`AccessibilityInfo.setAccessibilityFocus` mocket).
  - `'tom tilstand i alle visninger'`: model med personer og fokus `null` sat direkte i fixturen → `'Søg efter en
    person'` i Familie,
    Generationer og Slægtled; tryk åbner »Gå til person«. Tom model → `'Ingen personer tilgængelige'`.
- [ ] **Step 2:** FAIL → implementér (fjern de gamle sideknapper fra `f723e93d`) → `npx jest`: PASS.
- [ ] **Step 3:** Commit `feat(mobil): rækkepile som overlag, forbehold ved børn og tom tilstand`.

### Task 1.11: Fase 1 færdig (controller)

- [ ] **Step 1:** Læs Codex' commits (`git log -p f723e93d..`). Kør fasens kontrol: alt grønt.
- [ ] **Step 2:** Byg til telefonen (Release). Projektejeren kontrollerer:
  - finder sig selv og forældrene uden at rulle,
  - skifter mellem de tre visninger i bundlinjen og kommer hjem via søgefeltet,
  - Slægtskab åbner og lukker, og Fra kan kun skiftes dér,
  - profil → tilbage fra Generationer lander i Generationer,
  - ikonerne og pilene ser rigtige ud; største tekststørrelse og VoiceOver på 393 × 852.
- [ ] **Step 3:** Push og draft-PR efter projektejerens ja. Merge først efter projektejerens ja.

---

## Fase 2 — Generationer (PR 2, Codex `medium`) *(rev. 3: bygget, PR #705)*

Udført som små tilføjelser oven på `VariantC`, ikke som ny komponent (spec rev. 3, »Generationer«). Gren
`feat/mobil-stamtrae-2-generationer`, netto kun `mobile/`:
- Ingen overskrift »Generationer« og ingen linje- eller navnebjælke over Mor.
- Kun årstal på kortene (`kunAarstal` i `mobile/src/data/selectors.ts`).
- Stiplet streg ved formodet/omstridt, også på den røde rute.
- Vejviser-pillen siger »generationer«.

**Fravalgt efter telefontest 12/12** (lokal gren `feat/mobil-stamtrae-2-forsoeg1` i Codex-klonen, ikke pushet):
- `GenerationerVisning.tsx`, `sporNaboer`, ▲/▼ og nabokort som knapper,
- egen snap-styring,
- `entydigtSlaegtled` med »7. led«,
- slægtled i topbjælken med en core-afbildning `Lineage.kildeKode` (rullet tilbage i `8d6f0bff`).

**Lærdom til de næste faser:**
- Grønne test og review fanger ikke, hvordan rulning føles. Rør ikke `VariantC`'s eller `VariantB`'s native
  rulning og snap.
- Slægtledsdata, se fase 3.

## Fase 3 — Slægtled (PR 3, Codex `medium`; Task 3.1 `high`) *(rev. 3)*

Kolonnerne (`VariantB`) beholdes. Indholdet er spec'ens afsnit »Slægtled« (rev. 3), som er bindende.
**Detaljeplan:** `docs/superpowers/plans/2026-12-12-mobil-stamtrae-fase3-slaegtled.md`. Gren
`feat/mobil-stamtrae-3-slaegtled` fra `origin/main` (#705 er merget). Detaljeplanen skrives ud fra koden på
`origin/main`.

- **Task 3.1 (core, kun tilføjelse — `packages/core/src/`):** Ny ren funktion, fx `slaegtledKolonner(model, cols,
  genCoords, linjeRaekkerBy, udgaver, anchorId)`. Den giver pr. kolonne:
  - den valgte koordinat (`lokal` og `gennem` fra samme udgave, nyeste efter `udgaver[].aar`),
  - kolonnens kanoniske linje og linjenavn (gennem stamtavleskemaet, som `linjeRaekker.ts`),
  - ankerets linje til båndet (én linje, eller `headId`-reglen; ellers `null`) og ankerkolonnens tal i båndets
    linje (linjestamfar i to linjer),
  - spec'ens regler for, hvad der tæller (kun `model.udgaver`, kun koordinater med kanonisk linje via
    `lineageIdAfNoegle`) og for uafgjorte valg (ukendt eller ens `aar`, flere rækker i én udgave),
  - for kandidatkolonnen: tal og linje kun fra de koordinater, kandidaterne blev fundet på, og kun ved samme
    udsagn,
  - slægtskabsbetegnelsen som `columnLabel({ kind, depth, slaegtled: null, linje: null })`.

  `columnLabel`, `buildBidirectionalColumns` og web ændres ikke.

  Test med rigtige kanoniske nøgler for alle tilfælde under spec'ens »Færdig«: omnummereret linje (1939 IV ≡
  2018-20 V), uenige tal, tvetydigt anker, linjestamfar i to linjer, blandet kolonne, kandidat og manglende data.
  De eksisterende `columnLabel`-test står uændrede.
- **Task 3.2 (navne, mobil):** `numberOfLines` fjernes i alle tre korttyper i `VariantB`. Navnenes `lineHeight`
  må ikke skære tekst ved største tekst. Test: et opdigtet navn på over 60 tegn uden linjegrænse i hver korttype.
- **Task 3.3 (overskrift og bånd, mobil):**
  - Overskriften er separate `Mono`-felter: slægtskab (eksisterende betegnelse, hvor den findes; aldrig i
    kandidatkolonnen), slægtled (»N. (M.) slægtled«) og eventuelt linjenavn i kursiv.
  - Et fast bånd over den vandrette `ScrollView` viser ankerets linjenavn.
  - Ingen »-linjen«.
  - Test: tal og navne fra Task 3.1 vises; bånd og kolonnens afvigende linje; intet bånd uden ankerlinje;
    kandidatkolonnen uden »Forældre«.
- **Task 3.4 (overskrift, oplæsning, 44 pt, mobil):**
  - `Visningsoverskrift` »Slægtled« fjernes. Den eksisterende test i `slaegtsnavigation.test.tsx`, der kræver
    den, rettes.
  - Bundlinjens oplæsning bliver »Slægtled – slægtleddene side om side«.
  - »Åbn profil« og »⌖ Centrér« får mindst 44 pt (`NavigationSize.pressTarget`).
- **Task 3.5 (controller):**
  - kontrol, både mobilens og core's (`npm run test -w @daa/core`),
  - telefontest efter spec'ens punktliste med resultat pr. punkt i PR'en,
  - draft-PR med »mobil:« og en web-linje (»ikke relevant, fordi kun en tilføjende core-funktion«).

**Fravalgt** (revision 2): `SlaegtledVisning.tsx`, `byggSlaegtled`, vejen `SlaegtledTrin` og forældre- og
børnevalgene. Desuden at `VariantB`, `anchorId`, `up`, `down`, `selectAncestor` og `selectDescendant` slettes.
Fravalgt på tavlerne: form A alene (»V-linjen«), linjens navn i hver kolonne og »Linje V«.

## Fase 4 — Slægtskab som ark (PR 4, Codex `medium`)

- **Task 4.1:** `sammenlignSvar(model, fraId, tilId, startEtiket): SammenlignSvar` med arterne `foer-valg`, `samme`,
  `blod`, `aegteskab` og `ingen` (som revision 1's task 4.1). Én test pr. art.
- **Task 4.2:** `SammenlignArk` (RN `Modal`, `pageSheet`, nedstryg slået til og verificeret mod RN 0.85-docs). Titel
  »Slægtskab«, indledning »Er vi i familie?«, Fra og Til med `'Skift'`, svaret med vejtrin som links, »Vis [Til] i
  træet« og én lukkevej. `ditSammenlignAaben` styrer arket; træet bliver monteret under det, så luk bevarer
  rulleposition. Sammenligningen på samme skærm fra fase 1 fjernes. VoiceOver-fokus går til titlen ved åbning og
  tilbage til den faktiske åbner ved luk (Slægtskab-knappen, eller profilen, hvis den findes).
  - Et tryk på et vejtrin viser profilen *over* arket eller skjuler arket først (iOS-`Modal` er en separat view
    controller, `RCTModalHostViewComponentView.mm:150-175`), og retur gendanner arket med dets valg. Telefontestes.
  - Test særskilt, at »Vis [Til] i træet« lukker arket, sætter Til som fokus og vælger Familie.
- **Task 4.3 (controller):** kontrol, telefon (lang vej, stor tekst, VoiceOver, nedstryg), draft-PR.

## Fase 5 — Slægtens udgave (PR 5, Codex `high`)

Før fasen planlægges: projektejeren afgør, hvordan adoptivbørn, plejebørn og stedbørn tæller (spec, »Hvem er
indgiftet«).

- **Task 5.1:** Medlemskab pr. slægt og kanonisk person i loaderen (`barn`/`partner`), lavet før eller robust over for
  sammenfoldningen i `load.ts`. `erIndgiftet` med forrang for barn, linjestamfader og uforbunden. Ét opslag styrer
  søgevalg, direkte links og alle visninger. Controlleren tæller resultatet mod prod (read-only, uden levende
  personers navne til en model) før 5.2.
- **Task 5.2:** Stop ved indgiftede i Slægtens stamtræ (beskåret model for tegningen, fuld model for Slægtskab og
  profiler) og »Hendes slægt: [navn] ›« kun med et tilgængeligt træ.
- **Task 5.3:** Linjevalg på slægtens side med kanonisk linjenøgle, stamfader og Generationer. `fokusLinje(model,
  fokus, indgaaendeLinje)` styrer hjemmålet. *(rev. 3)* Generationer viser ikke længere linjens navn. Linjeknapperne i træet fjernes.
- **Task 5.4 (controller):** kontrol, telefon, draft-PR. Efter sidste merge: changelog-post og spec-status
  »gennemført« (egen docs-PR).

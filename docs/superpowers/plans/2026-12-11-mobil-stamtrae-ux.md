# Mobil stamtræ — fast bundlinje og tre visninger: implementeringsplan (revision 2)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stamtræet får en fast bundlinje med tre visninger (Familie, Generationer, Slægtled) og Slægtskab, et
søgefelt med hjem som første forslag og et roligere Familie-billede. Ingen funktion forsvinder.

**Architecture:** Én skærm pr. træ (`TraeSkaerm`, `trae: 'dit' | 'slaegt'`). Bundlinjen skifter visning *på samme
skærm*. Valget ligger i storen som `visning` pr. træ og afløser `variant`. Der er ingen nye ruter (revision 1's
stakke og `useTur` udgår). Profilen ligger i rodstakken over fanen, så træet forbliver monteret under den.
- Ren logik ligger i `mobile/src/data/` med enhedstest, så skærmene kun tegner.
- Nye komponenter ligger i `mobile/src/components/stamtrae/`. `TraeSkaerm.tsx` tømmes gradvist: Generationer i fase
  2, Slægtled i fase 3, arket i fase 4.

**Tech Stack:** Expo v56 / expo-router. Læs <https://docs.expo.dev/versions/v56.0.0/> før kode (`mobile/AGENTS.md`).
Desuden React Native, `react-native-svg`, zustand (`useStore`), jest + `expo-router/testing-library` og `@daa/core`.

**Spec:** `docs/superpowers/specs/2026-12-11-mobil-stamtrae-ux-design.md`, revision 2. Læs den før hver fase. Ved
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
  setFocus: (id: string | null, trae?: TraeNoegle, opts?: { noter?: boolean }) => void; // noter standard true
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
  `moveSnapSib` (også med `{ aktivt: true }`) og `VariantB`'s `nyMidte` (`setFocus(id, undefined, { noter: false })`).
- Koldstart og `startTraeer`: `visning: 'familie'` i begge træer. `aktiverTrae` gemmer/henter `visning` pr. træ.

- [ ] **Step 1: Test** i `useStore.fokus.test.ts`:
  - `'visning gemmes pr. træ'`: `setVisning('generationer', 'dit')`, `aktiverTrae('slaegt')` → `visning ===
    'familie'`; `aktiverTrae('dit')` → `'generationer'`.
  - `'Generationer bygger sporet fra fokus'`: med `morTrae`-model og fokus `'101'` giver `setVisning('generationer')`
    `snapPath` `['404','303','101']`.
  - `'Senest set noteres ved afgang fra Generationer, ikke ved bevægelser'`: fokus `'101'`, `senestSet` `[]`,
    `setVisning('generationer')`, `moveSnapGen(-1)`, `moveSnapSib(1, { aktivt: true })` → `senestSet` uændret;
    `setVisning('familie')` → `senestSet[0]` er det fokus, man stod på, og kun én ny post.
  - `'gaaTil i Slægtled noterer det udgående fokus'`: i `slaegtled` med fokus `'303'` giver `gaaTil('101')`
    `senestSet[0] === '303'` og fokus `'101'`, og `'101'` er ikke noteret.
  - `'gaaTil i Familie noterer målet'`: `senestSet[0] === '101'`.
  - `'setVisning på det inaktive træ rører ikke det aktive'`.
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
  }): JSX.Element;
  export function Soegefelt(p: { navn: string | null; onPress: () => void }): JSX.Element;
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
- **`gaaTilForslag`** får `fokusId: string | null` og `offlineUdenMig: boolean` i argumentet. Første forslag er hjem:
  - `trae === 'dit'` med identitet: `{ id: hjemMaal, etiket: hjemEtiket('dit', meRolle), undertekst: navn,
    deaktiveret: fokusId === hjemMaal }`. Offline uden personen i eksemplet: etiketten
    `'★ Til dig – du findes ikke i eksemplet'` og `deaktiveret: true`. Uden identitet: intet hjem-forslag.
  - `trae === 'slaegt'`: `'Til stamfaderen'` mod `hjemMaal(s, 'slaegt')`, deaktiveret ved fokus. Intet »★ Mig« i
    slægtens træ.
  - Det gamle »★ Mig«/»★ Min forfar« udgår. `'▲ Slægtens stamfader'` springes over, når id'et er hjemmålet.
- **Valg i »Gå til person«** kalder `gaaTil(id, trae)` (1.6). Visningen bevares.
- **Bundlinjens visningsknapper** kalder `setVisning(v, trae)`. `VariantA`'s turrække (`Spor`, `Slægtled`, hjem) og
  `‹ Fokus` fjernes.

- [ ] **Step 1: Test** `gaaTilForslag`:
  - Med `meId: '101'`, fokus `'303'`: første forslag er `{ id: '101', etiket: '★ Til dig', deaktiveret: false }`.
  - `meRolle: 'forfar'` → `'★ Til din forfar'`. Fokus `'101'` → `deaktiveret: true`.
  - `offlineUdenMig: true` → `'★ Til dig – du findes ikke i eksemplet'`, deaktiveret.
  - `trae: 'slaegt'` → første etiket `'Til stamfaderen'`, og ingen etiket starter med `'★'`.
  - Linjegrupperne og »Senest set« som før.
- [ ] **Step 2: Navigationstest:**
  - `'bundlinjen skifter visning på samme skærm'`: `vis('/dit-stamtrae')` med `morTrae`; knappen
    `'Familie – familien omkring personen'` har `selected: true`; tryk `'Generationer – op og ned gennem
    generationerne'` → pathname stadig `'/dit-stamtrae'`, Generationer-knappen `selected`, `'Denne generation'`
    findes ikke.
  - `'hjem står øverst i Gå til person og bevarer visningen'`: i Generationer med fokus `'404'`, tryk
    `'Gå til person. Viser …'` og så `'★ Til dig'` → fokus `'101'`, visning stadig `'generationer'`.
  - `'slægtens træ har bundlinjen uden Slægtskab'`: `/slaegt/reventlow/stamtrae` har de tre visningsknapper og
    ingen `'Slægtskab – er vi i familie?'`; `'Skift ▾'` findes ikke.
  - Ingen tekst `'Spor'`, `'Kolonner'`, `'‹ Fokus'` eller `'Gå til person ▾'` på skærmen.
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
- **Sammenligningen (indtil arket i fase 4):** Når `ditSammenlignAaben` er sand, viser Dit stamtræ i stedet for
  træet: Fra-linjen (`` `Fra: ${navn}. Skift` ``, uden Fra `'Fra: vælg person'`), Til-feltet og svaret
  (`DitSlaegtsvej`) eller »før valg«. Bundlinjen står fortsat.
  - Slægtskab-knappen skifter `ditSammenlignAaben`. Lukning bevarer `ditTilId` og `ditStartId`.
  - Et tryk på den valgte visningsknap lukker og bevarer visningen. En anden visningsknap lukker og skifter.
  - Den præcise rulleposition kræves ikke før fase 4. Familie ruller ind ved fokus som ved start.
- **`?til=`** forbruges i `dit-stamtrae.tsx`, når `status === 'ready'`: `setDitStart(null)`, `setDitTil(id)` (ukendt
  id → `null`, før valg), `setDitSammenlignAaben(true)`, og derefter `router.setParams({ til: undefined })`. Den
  gamle `anvendt`-ref udgår.
- **»Vis i stamtræ«** (`person/[id].tsx`): `setFocus(id, 'dit')`, `setVisning('familie', 'dit')`,
  `setDitSammenlignAaben(false)`, `markerDitVistUdefra()` og så `router.dismissTo('/dit-stamtrae')`.
- **Fanetryk** (`_layout.tsx`, `listeners.tabPress` på `dit-stamtrae`): kun når fanen allerede er fokuseret
  (`navigation.isFocused()`): `setVisning('familie', 'dit')` og `setDitSammenlignAaben(false)`. Ellers intet.
  Slægterne-fanen er uændret.
- **Uden identitet:** `ditVistUdefra: boolean` (ikke på disken) sættes af »Vis i stamtræ« og `?til=` og ryddes ved
  afgang fra Dit stamtræ. `foersteGang` er falsk, når den er sand. Uden identitet og med `?til=` åbner
  sammenligningen med tomt, valgbart Fra.
- **Afgang fra træet (grundregel 5):** Når brugeren forlader et træ, mens visningen er `generationer`/`slaegtled`,
  noteres fokus én gang. Afgang er et faneskift eller at træskærmen fjernes fra sin stak (fx ‹ tilbage fra Slægtens
  stamtræ). At åbne en profil, søgearket eller slægtsarket er *ikke* afgang, selv om rodstakken sender `blur` til
  fanen. Mekanismen vælges efter Expo v56-docs (fx fane-navigatorens `state`-hændelse og `beforeRemove`); testene
  afgør.
- **Offline identitet:** `setMe` uden `source === 'live'` ændrer kun identiteten i hukommelsen. Når `load` lykkes
  live, læses identitet og rolle igen fra AsyncStorage (`ME_KEY`, `ME_ROLLE_KEY`), så et valg i eksemplet ikke
  følger med.

- [ ] **Step 1: Navigationstest:**
  - `'Slægtskab åbner og lukker sammenligningen og bevarer Fra og Til'`: `vis('/dit-stamtrae')` med `stitrae`,
    `meId: '101'`. Tryk Slægtskab, vælg Til Bertel → `'JA · 3 LED'`. Skift Fra til Carl → `'JA · 2 LED'`. Tryk
    Slægtskab (luk) → `'Denne generation'` findes. Tryk igen → `'JA · 2 LED'` og `'Fra: Carl Papirsen. Skift'`.
  - `'en anden visningsknap lukker sammenligningen og skifter'`.
  - `'et til-link åbner sammenligningen, nulstiller Fra og kan bruges igen'`: med `ditStartId: '303'` giver
    `vis('/dit-stamtrae?til=202')` `'JA · 3 LED'` og `'Fra: Alma Prøvesen. Skift'`; luk; samme link igen viser svaret.
  - `'et ukendt til åbner før valg'`.
  - `'profil og tilbage bevarer visning, fokus og Senest set'`: i Generationer med fokus `'303'` åbn profilen for en
    person i træet og gå tilbage → visning `'generationer'`, fokus `'303'`, og `senestSet` har kun profilbesøget som
    ny post.
  - `'faneskift fra Generationer noterer fokus én gang'`: Dit/Generationer → fanen Kort → `senestSet[0]` er fokus;
    tilbage til Dit stamtræ → visning stadig `'generationer'`.
  - `'tryk på den aktive fane nulstiller til Familie'` og `'første tryk fra en anden fane genoptager visningen'`.
  - `'Vis i stamtræ åbner Familie'`: fra Generationer, åbn profil → `'Vis i stamtræ'` → `'Denne generation'`, fokus
    = profilens person, sammenligningen lukket.
  - `'Vis i stamtræ uden identitet viser træet, ikke introduktionen'`; bagefter Kort-fanen og tilbage → introduktionen.
  - `'et valg i eksempeltræet overlever ikke tilbagevenden til live'`: gemt identitet `'101'`, offline, vælg
    `'303'` som mig → hjem går til `'303'`; `Prøv igen` lykkes live → `meId === '101'`.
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
- **Overskrift:** »Familie« som `accessibilityRole="header"` øverst i Familie-indholdet. Den ruller med.
- **Forbehold ved børn:** Et barn med `formodet` eller anden konfidens i børnerækken viser markøren på kortet og
  har den i `accessibilityLabel` (modellens barnekonfidens, samme kilde som forældrekortene).
- **Tom tilstand** (alle tre visninger, i `TraeSkaerm` før visningen vælges): Ved klar model uden gyldigt fokus står
  »Søg efter en person« som knap, der åbner »Gå til person«. Uden søgbare personer: »Ingen personer tilgængelige«.

- [ ] **Step 1: Test:**
  - `'Næste søskende flytter fokus, og pilen findes ikke ved enden'`: `morTrae` + en søster; fokus `'101'` →
    `'Næste søskende: …'` sætter fokus til søsteren; derefter findes ingen `'Næste søskende: …'`, og
    `'2 af 2 søskende'` står.
  - `'enebarn har ingen søskendepile'`.
  - `'formodet barn læses op'`: et barn med konfidens `formodet` har `'formodet'` i sin label.
  - `'tom tilstand i alle visninger'`: model med personer men fokus `null` → `'Søg efter en person'` i Familie,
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

## Fase 2 — Generationer (PR 2, Codex `medium`)

Afløser `VariantC` på stedet med `components/stamtrae/GenerationerVisning.tsx`.

- **Task 2.1 (ren logik, `data/selectors.ts`):**
  - `sporNaboer(model, snapPath, snapDepth): { op: ModelPerson | null; ned: ModelPerson | null }` =
    `snapPath[snapDepth ∓ 1]`, også i efterkommerhalen; `null` ved enderne.
  - `vejTilMig(model, snapPath, snapDepth, meId): { way; rute } | null` — én kontrol, som både vejviser og rød rute
    bruger. `null` uden `meId` eller uden farbar vej.
  - `entydigtSlaegtled(genCoords, id): number | null` — tal kun, når bogen har ét entydigt `lokal`.
  - Test: `['404','303','101']` på dybde 1/0/2; forældreløs uden og med børn; `vejTilMig` med `meId: null` og i en
    uforbundet gren → `null`; to forskellige `lokal` → `null`.
- **Task 2.2 (visningen):**
  - Øverst: overskriften »Generationer«, linjens navn og vejviseren (fra `vejTilMig`).
  - Fokuskortet: »Åbn profil« (44 pt), mærket `` `${n}. led` `` kun ved `entydigtSlaegtled`, og konfidens og »Kun i
    …« ved kanten.
  - Op og ned: nabokortene kan trykkes (`'Gå op til [navn]'` / `'Gå ned til [navn]'`), og ▲/▼ som `RaekkePil`-stil
    i sporets kanter. Pil, kort og stryg flytter samme indeks (`moveSnapGen(±1)`) og genopbygger ikke stien. Ved
    enderne skjules pilen, og fokuskortets label slutter med `'Starten af sporet'` / `'Slutningen af sporet'`.
  - Søskende med `RaekkePil` (`moveSnapSib`). Mor som egen trykflade ved faderens kort med profil og »Hendes slægt ›«.
    Mangler en forælder eller dennes slægt, forklares det ved forældrekortet.
  - Snap-afstande følger målte korthøjder. Stryg mellem søskende kolliderer ikke med kantstryg.
  - Test: indgang bygger `['404','303','101']`; `'Gå op til Carl Papirsen'` → fokus `'303'`; ved enden ingen
    `'Gå op til …'` og `'Starten af sporet'` i fokuskortets label; `'Hendes slægt ›'` → fokus `'606'`; ingen vejviser
    uden `meId`; profil → tilbage bevarer `snapDepth`.
- **Task 2.3 (controller):** kontrol, telefon (stryg, kantstryg, stor tekst, VoiceOver), draft-PR.

## Fase 3 — Slægtled (PR 3, Codex `medium`)

Afløser `VariantB` på stedet med `components/stamtrae/SlaegtledVisning.tsx`.

- **Task 3.1 (ren logik, `data/slaegtled.ts`):** `byggSlaegtled(model, trin, genCoords, parentsUnknown)` og vejen
  `SlaegtledTrin = { id; ophav: string | null }` med `stiOp`, `stiBoern`, `stiVaelg`, `stiTil` (som revision 1's
  task 3.1). Desuden:
  - `foraeldre: { person; rolle: 'Far' | 'Mor' | 'Forælder' }[]` — alle kendte forældre, ét valg hver.
  - `kandidater: { overskrift: 'Mulige forældre' | 'Andre i forrige slægtled'; kolonne: TreeColumn } | null` — kun
    med bogens markering og synlige kandidater (`buildBidirectionalColumns`).
  - Test: børneflok i bogens orden; medforælder giver hendes flok; to forældre giver to valg; ingen markering →
    `kandidater: null`; markering → den rigtige overskrift; vejen indeholder aldrig en kandidat som forælder.
- **Task 3.2 (visningen):** Overskriften »Slægtled« og bogens slægtledstal; vejen øverst (`` `Start: ${navn}` ``,
  led kan trykkes); `'‹ Far: [navn]'` / `'‹ Mor: [navn]'`; `` `${n} børn ›` ``; »⌖ Centrér«; afsnittene for
  kandidater og uforbundne med kilde og forbehold. Lokal `sti` starter forfra ved hver indgang til Slægtled og ved
  `gaaTil`/hjem/Centrér. Slet `VariantB`, `anchorId`, `up`, `down`, `selectAncestor`, `selectDescendant`.
- **Task 3.3 (controller):** kontrol, telefon, draft-PR.

## Fase 4 — Slægtskab som ark (PR 4, Codex `medium`)

- **Task 4.1:** `sammenlignSvar(model, fraId, tilId, startEtiket): SammenlignSvar` med arterne `foer-valg`, `samme`,
  `blod`, `aegteskab` og `ingen` (som revision 1's task 4.1). Én test pr. art.
- **Task 4.2:** `SammenlignArk` (RN `Modal`, `pageSheet`, nedstryg slået til og verificeret mod RN 0.85-docs). Titel
  »Slægtskab«, indledning »Er vi i familie?«, Fra og Til med `'Skift'`, svaret med vejtrin som links, »Vis [Til] i
  træet« og én lukkevej. `ditSammenlignAaben` styrer arket; træet bliver monteret under det, så luk bevarer
  rulleposition. Sammenligningen på samme skærm fra fase 1 fjernes. VoiceOver-fokus går til titlen ved åbning og
  tilbage til Slægtskab-knappen ved luk.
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
  fokus, indgaaendeLinje)` styrer både linjenavn og hjemmålet. Linjeknapperne i træet fjernes.
- **Task 5.4 (controller):** kontrol, telefon, draft-PR. Efter sidste merge: changelog-post og spec-status
  »gennemført« (egen docs-PR).

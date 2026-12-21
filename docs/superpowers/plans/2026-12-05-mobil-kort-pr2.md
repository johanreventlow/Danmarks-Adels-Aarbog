# Kortet: søgning og piller (kort PR 2) — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** I kortfanens ark kan man søge efter en person, et sted eller et gods og filtrere punkterne med pillerne
`Linje ▾` · `Besiddelser` · `Personer`.

**Architecture:** Rene selektorer i `mobile/src/data/kortFiltre.ts` og `mobile/src/data/kortSoegning.ts` (filtrering,
vielsesreglen, personens steder, søgeresultater) genbruger `soeg`/`matchNavn`/`kanoniskeLinjer` fra `@daa/core`.
`useKortData()` får filtre og en valgfri fokusperson og leverer de filtrerede steder; `KortSkaerm` holder filtre og
søgning som skærmtilstand (ikke adresse). Ingen ændring af `packages/`, web eller databasen.

**Tech Stack:** Expo SDK 56, React Native 0.85, expo-router, Zustand, jest + @testing-library/react-native.

**Spec:** `docs/superpowers/specs/2026-12-05-mobil-kort-design.md` — afsnittene »Skærmen«, »Arkets tilstande« punkt 3
(Søgning), »Piller«, »Betjening uden gestus« (tilbage-rækkefølgen), »Slægtens kort«. PR 1 er merget (#641).

## Global Constraints

- Gren `feat/mobil-kort-soeg` fra `origin/main`; draft-PR `[MERGE IKKE – afventer telefontest] feat(mobil): søgning og piller på kortet (kort PR 2)` med »mobil:«-linje.
- Kun `mobile/`. Ingen nye afhængigheder. Kun tokens fra `mobile/src/theme/tokens.ts`; ingen tekst under 11 px;
  trykmål ≥ 44 pt; skærmlæser-labels; ingen store sorte flader.
- Tekster ordret fra designet: »Søg person, sted, gods«, »Aarbogen har ingen kortlagte steder for [navn]«,
  »[gods] er ikke placeret på kortet endnu«, »Intet i Aarbogen hedder sådan«, »× Ryd søgning«, »[navn] · N steder«.
- Pillerækkefølge `Linje ▾` · `Besiddelser` · `Personer`; vandret scroll; Besiddelser og Personer er til som standard,
  og den sidste aktive kan ikke slås fra (knappen er da `disabled` med forklarende `accessibilityHint`).
- Filtre og søgning er skærmtilstand, aldrig adresse; nulstilles ved identitetsskift (som valget i PR 1).
- Levende personer: søgning og personens steder bygger altid på den aktuelle `model` (kun synlige personer i
  `model.byId`/`model.persons`); ingen kopi af navne i komponent-state ud over søgeteksten.
- Verifikation før hver commit (fra repo-roden): `npm run test -w mobile -- --silent`,
  `npx --prefix mobile tsc --noEmit -p mobile/tsconfig.json` **og** `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json`.

## Review Focus

- **Vielse og linje:** et vielsespunkt vises under en linje, hvis mindst én *synlig* partner hører til linjen (kanonisk),
  også når den anden partner er skjult eller fra en anden linje → test i Task 1.
- **Valgt sted forsvinder ved filtrering:** slår man Personer fra, mens et rent personsted er valgt, ryddes valget, og
  arket går til udgangspunktet → test i Task 3 (`useValgtSted` gør det allerede, når nøglen forsvinder; testen sikrer det).
- **Logud midt i en søgning efter en levende person:** fokuspersonen findes ikke længere i `model.byId` → fokus og
  resultater ryddes, ingen navne bliver stående → test i Task 5.
- **Person med kun et ejet gods** (ingen fødsel/død på kortet): personens steder rummer godset via
  `aux.ownersByEstate` → test i Task 2.
- **Android-tilbage:** rydder først søgning, så valgt sted, så folder arket, så normal tilbage → test i Task 5.

---

### Task 1: Filtrering af kortpunkter

**Files:**
- Create: `mobile/src/data/kortFiltre.ts`
- Test: `mobile/src/data/__tests__/kortFiltre.test.ts`

**Interfaces:**
- Produces:
  - `export type KortFiltre = { linje: string | null; besiddelser: boolean; personer: boolean }`
  - `export const STANDARD_KORTFILTRE: KortFiltre` (`{ linje: null, besiddelser: true, personer: true }`)
  - `export function filtrerKortPunkter(points: GeoPoint[], model: Model, f: KortFiltre): GeoPoint[]`
  - `export function filtreAktive(f: KortFiltre): number` (antal afvigelser fra standard, til skærmlæser/badge)

- [ ] **Step 1: Fejlende tests** (opdigtede personer, linjer `A`/`B`):
  - `besiddelser: false` fjerner `kind === 'estate'`; `personer: false` fjerner alle andre.
  - `linje: 'A'` beholder personpunkter for personer med kanonisk linje A (`kanoniskeLinjer(model.lineage, id)`),
    fjerner B-personers punkter; godser vises kun med en synlig ejer fra linjen (ændret 5/12, valg A + C).
  - Vielse mellem A-person og B-person vises under både A og B; vielse hvor A-partneren ikke findes i `model.byId`
    (skjult) og den anden er B vises **ikke** under A.
  - Udgavenøgle som filter (`lineage.kanonisk`) filtrerer som sin kanoniske linje.
  - `filtreAktive(STANDARD_KORTFILTRE) === 0`; `{ linje: 'A', personer: false }` → 2.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: Implementér** med `kanoniskLinje`/`kanoniskeLinjer` fra `@daa/core` (samme kanoniske regel som
  `soeg`); vielsens partnere via `model.indexes.unionById[unionId]` (`p1`/`p2`), kun dem i `model.byId`.
- [ ] **Step 4:** PASS + verifikation.
- [ ] **Step 5: Commit** `feat(mobil): kortpunkter kan filtreres på linje, besiddelser og personer`.

### Task 2: Søgning og personens steder

**Files:**
- Create: `mobile/src/data/kortSoegning.ts`
- Test: `mobile/src/data/__tests__/kortSoegning.test.ts`

**Interfaces:**
- Consumes: `KortSted`, `grupperKortSteder`, `stedsnoegle` (`kort.ts`); `soeg`, `matchNavn`, `STANDARD_FILTRE`,
  `type PersonRaekke`, `type GodsRaekke`, `type SoegGods` (`@daa/core`); `besiddelserVist` (`mobile/src/data/besiddelser.ts`).
- Produces:
  - `export type KortSoegeresultat = { personer: PersonRaekke[]; godser: (GodsRaekke & { sted: KortSted | null })[]; steder: KortSted[] }`
  - `export function kortSoeg(q: string, model: Model, geo: Geo, godser: readonly SoegGods[], steder: KortSted[], linje: string | null): KortSoegeresultat` (geo fra storen — `model.geo` er tom i appen)
    — højst 8 af hver; tom/blank `q` → alle tre tomme; personer og godser via `soeg(model, godser, { ...STANDARD_FILTRE, q, linje })`;
    steder via `matchNavn(sted.navn, q)` blandt de **ikke-gods** steder (godser findes allerede i `godser`); `sted` på
    et gods = kortstedet, der rummer godsets punkt (`geo.byEstate[id]` → `stedsnoegle`), ellers `null`.
  - `export function personensPunkter(personId: string, geo: Geo, aux: Aux): GeoPoint[]` — `geo.byPerson[personId]`
    plus punkterne for godser, personen ejer (`aux.ownersByEstate`, kanonisk estate-id → `geo.byEstate`), uden dubletter.
- [ ] **Step 1: Fejlende tests:** blank → tomt; »conrad« finder personen; et stednavn (ikke gods) findes under
  `steder`; et gods med punkt har `sted`, et uden punkt har `sted: null`; linje-filteret begrænser personer;
  `personensPunkter` for en person med kun et ejet gods → godsets punkt; person med fødsel og ejet gods → begge, ingen
  dubletter; person uden noget → `[]`.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér. **Step 4:** PASS + verifikation.
- [ ] **Step 5: Commit** `feat(mobil): kortets søgning — personer, steder, godser og personens steder`.

### Task 3: `useKortData()` med filtre og fokusperson

**Files:**
- Modify: `mobile/src/data/useKortData.ts`
- Test: `mobile/src/data/__tests__/useKortData.test.tsx`

**Interfaces:**
- Consumes: Task 1–2.
- Produces: `useKortData(opts?: { filtre?: KortFiltre; fokusPerson?: string | null })` → som i dag (`status`,
  `steder`, `indhold`, `genhent`) **plus** `fokus: { personId: string; navn: string } | null` (null, hvis personen
  ikke findes i `model.byId`). Med `fokusPerson`: punkterne er `personensPunkter(...)` (derefter filtrene); uden:
  `geo.points` filtreret. `indhold(noegle)` bygger på de samme filtrerede punkter. Kaldet uden argumenter opfører sig
  præcis som i dag.
- [ ] **Step 1: Fejlende tests:** `personer: false` → kun godssteder; fokusperson → kun personens steder;
  fokusperson, der forsvinder ved logud (store → `EMPTY_GEO`, model uden personen) → `fokus === null` og `steder`
  uden personens steder; et valgt rent personsted forsvinder fra `steder`, når `personer: false` (Review Focus).
- [ ] **Step 2:** FAIL. **Step 3:** Implementér (memo pr. `points`/`model`/`aux`/`filtre`/`fokusPerson`; behold
  indekset fra PR 1). **Step 4:** PASS + verifikation.
- [ ] **Step 5: Commit** `feat(mobil): kortdata kan filtreres og samles om én person`.

### Task 4: Pillerne og linjevalget

**Files:**
- Create: `mobile/src/components/kort/KortPiller.tsx`, `mobile/src/components/kort/LinjeArk.tsx`
- Test: `mobile/src/components/__tests__/KortPiller.test.tsx`

**Interfaces:**
- Produces: `KortPiller({ filtre, linjer, onFiltre }: { filtre: KortFiltre; linjer: LinjeEntry[]; onFiltre(f: KortFiltre): void })`
  — vandret `ScrollView` (`showsHorizontalScrollIndicator={false}`); `Linje ▾` viser den valgte linjes navn med et
  lille × (eget trykmål ≥ 44 pt, label »Fjern linjefilter«), når en er valgt: × → `linje: null` uden at åbne arket,
  tryk på navnet → arket (PE 5/12); `Besiddelser`/`Personer` er toggle-knapper med `accessibilityState={{ selected }}`.
  `LinjeArk({ synlig, linjer, valgt, onVaelg, onLuk })` — `Modal` i stil med `mobile/src/components/SlaegtArk.tsx`:
  »Alle linjer« øverst, derefter `synligeLinjer(model.lineage.list)` (fra `@daa/core`) med navn.
- [ ] **Step 1: Fejlende tests:** tre piller i rækkefølge; tryk på Besiddelser → `onFiltre({ ...f, besiddelser: false })`;
  når Besiddelser er fra, er Personer `disabled`; `Linje ▾` åbner arket, valg af linje → `onFiltre({ ...f, linje })`,
  »Alle linjer« → `linje: null`; pillen viser linjens navn; × på pillen → `onFiltre({ ...f, linje: null })` og arket åbnes ikke.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér. **Step 4:** PASS + verifikation.
- [ ] **Step 5: Commit** `feat(mobil): kortets piller — linje, besiddelser og personer`.

### Task 5: Søgefeltet og arkets søgetilstand

**Files:**
- Create: `mobile/src/components/kort/KortSoegefelt.tsx`, `mobile/src/components/kort/KortSoegeresultater.tsx`
- Modify: `mobile/src/components/KortSkaerm.tsx`
- Test: `mobile/src/navigation/__tests__/kortskaerm.test.tsx` (udvides)

**Interfaces:**
- Consumes: Task 1–4; `KortArk`'s `hoved`-prop (søgefelt + piller ligger i trækzonen, over listerne).
- Behaviour (spec »Arkets tilstande« 3):
  - Søgefelt (`TextInput`, label »Søg person, sted, gods«) og piller står øverst i arkets hoved i alle tilstande
    uden valgt sted. Fokus → arket `hel`; tekst → `kortSoeg` (forsinket med `useDeferredValue`) vises som tre
    grupper (Personer · Steder · Godser).
  - **Person valgt** → `fokusPerson` sættes, feltet viser navnet med »× Ryd søgning«, kortet `visUdsnit` over
    personens steder, arket `halv` med overskriften »[navn] · N steder« og listen (tryk → stedet vælges som i PR 1).
    Ingen steder: »Aarbogen har ingen kortlagte steder for [navn]« + knappen »Åbn personen« (`/person/<id>`).
  - **Sted valgt** → som tryk på kortet (flyv + vælg). **Gods med sted** → samme; **gods uden** →
    »[gods] er ikke placeret på kortet endnu« + »Åbn godset« (`/besiddelse/<id>`).
  - Ingen resultater: »Intet i Aarbogen hedder sådan«.
  - Filtrene gælder også i fokus-tilstanden.
  - Tilbage (`onTilbage` + Android): søgning/fokus ryddes først, så valgt sted, så arket foldes.
  - Identitetsskift nulstiller søgning, fokus og filtre.
  - `fane={false}` (slægtens kort) har samme søgning og piller.
- [ ] **Step 1: Fejlende tests:** søgning »con« viser personrækken; valg → overskrift »Conrad … · N steder« og
  `visUdsnit` kaldt med hans steder; person uden steder → teksten + »Åbn personen«; gods uden punkt → teksten;
  ingen resultater → »Intet i Aarbogen hedder sådan«; tilbage rydder søgning før valgt sted; logud med fokus på en
  levende person → navnet findes ikke længere på skærmen; `Personer` fra med valgt personsted → arket i udgangspunkt.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér. **Step 4:** PASS + verifikation (alle tre kommandoer).
- [ ] **Step 5: Commit** `feat(mobil): søg på kortet efter personer, steder og godser`.

### Task 6: PR, slutkontrol og telefontest

- [ ] Push, draft-PR efter `docs/pull_request_template.md` med »mobil:«-linje og kendte rester (Slægt ▾ venter #622;
  periodefilter PR 3).
- [ ] Opus-slutkontrol af hele grenen (fokus: Review Focus ovenfor, levende personer i søgning, tilbage-rækkefølgen);
  ret fund.
- [ ] Telefonbyg (`zsh ~/.private/daa/telefon-build.sh`); projektejeren prøver: søg »Conrad Reventlow«, et sted, et gods
  med og uden punkt, piller (inkl. linje), tilbage-knappen og tastaturet over arket.

# Mobil: start fra lokal kopi af gæstedata — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Mobilappen viser ved start straks sidste gæstekopi (kun offentlige, afdøde data) og lægger den friske hentning stille ind bagefter.

**Architecture:** En sessionsløs Supabase-klient laver gæsteindlæsninger, som alene må blive til en kopifil i cache-mappen (`expo-file-system`). Ren logik (byg/valider/forældet-tjek) bor i `mobile/src/data/lokalKopi/`, fil-I/O i én lille lagermodul, og `useStore.load()` får tre faser: kopi vist → frisk overgang → skriv/kassér kopi.

**Tech Stack:** Expo SDK 56 (React Native), TypeScript, Zustand, supabase-js, jest (jest-expo), `@daa/feed`.

**Spec:** `docs/superpowers/specs/2026-12-19-mobil-lokal-kopi-design.md` (godkendt af projektejeren 19/12). Læs den før hver opgave.

## Global Constraints

- Kopien skrives **kun** af en indlæsning på den sessionsløse klient; skriveren læser **aldrig** store-staten (`model`, `aux`, `geo`).
- Fail-closed: én rå personrække med `levende !== false` (også `null`) eller `privat === true` → ingen skrivning, eksisterende kopi slettes.
- `KOPI_FORMAT_VERSION = 1`; udløb `30` dage; redaktørens sessionsløse kopi højst hver `24` timer.
- Fil i `Paths.cache`, atomisk skrivning (midlertidig fil → flyt). Ikke AsyncStorage.
- Ingen DB-ændring, ingen nye RPC'er/grants. Web røres ikke. Redaktionsmodellen (`redaktionModel`) gemmes aldrig.
- Testdata er **opdigtede** (repoet er offentligt): ingen rigtige navne/datoer fra slægten.
- Expo har ændret sig: læs `https://docs.expo.dev/versions/v56.0.0/sdk/filesystem/` før kode til `expo-file-system` (`mobile/AGENTS.md`).
- Tekster til brugeren på dansk. Commits: Conventional Commits, dansk beskrivelse, ingen Claude-attribution.
- Verifikation pr. opgave: `npm test -w mobile -- <testfil>`; før hver commit også `npm --workspace mobile exec -- tsc --noEmit` og `… -p tsconfig.test.json` (som CI).

## Review Focus

1. **Redaktør starter appen offline** (gemt session, intet net): kopien vises, banneret siger, at nyt ikke kunne hentes; intet eksempeltræ, ingen levende. → test i Task 5.
2. **Log ind/ud mens kopien vises**: ingen dobbelt indlæsning, der efterlader gæstens udsnit som redaktørens model; redaktøren får levende efter rolleopslaget. → test i Task 5.
3. **En person forsvinder mellem to starter** (skjult/rettet til levende): personen er væk fra skærmen efter overgangen og fra filen før næste start, også når biografierne kun kommer delvist. → test i Task 3 og 6.
4. **Kopifilen er ødelagt eller fra en ældre app-version**: appen starter som i dag uden kopi, ingen fejlskærm. → test i Task 2 og 4.
5. **Læseren scroller forsiden under overgangen**: kortene under fingeren står fast, intet »slut«-mærke blinker, ingen tom forside. → test i Task 8.

---

### Task 1: Sessionsløs klient og rå personflag fra indlæsningen

**Files:**
- Modify: `mobile/src/lib/supabase.ts`
- Modify: `mobile/src/data/load.ts` (`LoadResult` ~l. 61; `Klient` l. 265; `loadFromSupabase` l. 315-320 og personhentningen ~l. 367)
- Test: `mobile/src/data/__tests__/load.test.ts`

**Interfaces:**
- Produces: `sessionsloesKlient(): Klient | null` (memoiseret; `auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false, storageKey: 'daa-gaest' }`, så supabase-js ikke advarer om to GoTrue-klienter på samme nøgle).
- Produces: `export type Klient = NonNullable<typeof supabase>` (flyttes/eksporteres fra `load.ts`).
- Produces: `export type RaaPersonFlag = { id: string; levende: boolean | null; privat: boolean | null }` og feltet `LoadResult.raaPersonFlag: RaaPersonFlag[]` — én pr. hentet personrække, værdierne **uden** `Boolean(...)`-tvang.
- Produces: `loadFromSupabase(opts?: { includePrivat?: boolean; collapse?: boolean; klient?: Klient })`; standard er den delte `supabase`.

- [ ] **Step 1: Skriv fejlende tests** i `load.test.ts`: (a) `'klient-parameteren bruges til alle kald'` — kald `loadFromSupabase({ klient: falskKlient })` med en mock-klient og assert, at den delte klient ikke kaldes; (b) `'raaPersonFlag bevarer null'` — personrække `{ levende: null, privat: null }` giver `{ levende: null, privat: null }` i `raaPersonFlag`, mens `db.persons[i].levende === false` som i dag.
- [ ] **Step 2: Kør** `npm test -w mobile -- src/data/__tests__/load.test.ts` → FAIL.
- [ ] **Step 3: Implementér.** Kun `load.ts:319-320` læser modul-klienten i dag; erstat med `const sb = opts?.klient ?? supabase`. Alle hjælpere tager allerede `sb`.
- [ ] **Step 4: Kør** testen → PASS; `npm --workspace mobile exec -- tsc --noEmit` og `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` → 0 fejl.
- [ ] **Step 5: Commit** `feat(mobil): sessionsløs klient og rå personflag i indlæsningen`.

### Task 2: Kopiens format — byg, fail-closed og validering

**Files:**
- Create: `mobile/src/data/lokalKopi/format.ts`
- Test: `mobile/src/data/lokalKopi/__tests__/format.test.ts`

**Interfaces:**
- Consumes: `LoadResult`, `RaaPersonFlag` (Task 1); `Geo` fra `@daa/core`.
- Produces:
  ```ts
  export const KOPI_FORMAT_VERSION = 1;
  export const KOPI_MAKS_ALDER_MS = 30 * 24 * 60 * 60 * 1000;
  export const REDAKTOER_KOPI_INTERVAL_MS = 24 * 60 * 60 * 1000;
  export type KopiData = Pick<LoadResult, 'db' | 'aux' | 'udgaveLag' | 'canonicalIdById' | 'mergedFrom' | 'rootId'
    | 'focusId' | 'relAId' | 'relBId' | 'genCoordsByPerson' | 'parentsUnknownByPerson' | 'livsdatoBy'
    | 'haendelserBy' | 'storieBy' | 'feedPins'> & { bioBy: Record<string, string>; geo: Geo | null };
  export type LokalKopi = { version: number; skrevet: number; antalPersoner: number; data: KopiData };
  export function byggKopi(res: LoadResult, bioBy: Record<string, string>, geo: Geo | null, nu: number): LokalKopi | null;
  export function gyldigKopi(raa: unknown, nu: number): LokalKopi | null;
  ```

- [ ] **Step 1: Skriv fejlende tests:**
  - `'nægter ved levende, null-levende eller privat i de rå rækker'`: tre fixtures med hhv. `levende: true`, `levende: null`, `privat: true` → `byggKopi(...) === null`.
  - `'pins til personer uden for kopien udelades'`: `feedPins` med `kortNoegle` for en person-id, der ikke er i `db.persons` → ikke i `data.feedPins`; pin til en person i kopien bevares. (Brug samme nøgle-parsing som `@daa/feed`'s pins: læs `packages/feed/src/pins.ts`.)
  - `'serialiseret kopi rummer hverken id eller navn på den udelukkede'`: `JSON.stringify(kopi)` indeholder ikke en levende fixture-persons id eller navn (også ikke via `p2_name`) — tjek, at `byggKopi` ikke medtager `raaPersonFlag`.
  - `gyldigKopi`: `null` ved forkert `version`, ved `skrevet` ældre end `KOPI_MAKS_ALDER_MS`, ved manglende `data.db.persons`, ved ikke-objekt; ellers samme objekt.
- [ ] **Step 2: Kør** `npm test -w mobile -- src/data/lokalKopi` → FAIL.
- [ ] **Step 3: Implementér** `format.ts`. `antalPersoner = data.db.persons.length`. Closures (`loadGeo`, `loadBios`) og `raaPersonFlag` kommer ikke med.
- [ ] **Step 4: Kør** → PASS; tsc → 0 fejl.
- [ ] **Step 5: Commit** `feat(mobil): lokal kopis format med fail-closed-tjek`.

### Task 3: Er kopien forældet i forhold til den friske hentning?

**Files:**
- Create: `mobile/src/data/lokalKopi/foraeldet.ts`
- Test: `mobile/src/data/lokalKopi/__tests__/foraeldet.test.ts`

Specens »beskæring« gennemføres som **sletning af hele kopien**, når noget i den ikke længere er offentligt. Specen tillader sletning (»Kan den ikke gennemføres … slettes kopien«), og det er den enkleste sikre form: tilbagekaldelser er sjældne, og prisen er én langsom start.

**Interfaces:**
- Consumes: `LokalKopi` (Task 2), `LoadResult` (Task 1).
- Produces:
  ```ts
  export type FriskUdsnit = {
    canonicalIdById: Record<string, string>;
    personIds: ReadonlySet<string>;        // kanoniske id'er i den friske db.persons
    ikkeOffentlige: ReadonlySet<string>;   // kanoniske id'er med levende !== false eller privat === true (rå flag)
    unionIds: ReadonlySet<string>;
    haendelseIds: ReadonlySet<string>;     // HaendelseItem.id på tværs af haendelserBy
    storyIds: ReadonlySet<string>;         // StoryItem.id på tværs af storieBy
    bioBy: Record<string, string> | null;  // kun når de friske biografier er komplet; ellers null
  };
  export function friskUdsnit(res: LoadResult, bios: { bioBy: Record<string, string>; komplet: boolean } | null): FriskUdsnit;
  export function kopiErForaeldet(kopi: LokalKopi, frisk: FriskUdsnit): boolean;
  ```
- Regel i `kopiErForaeldet` (sand, hvis én gælder): en kopiperson (kanoniseret via `frisk.canonicalIdById`) mangler i `personIds` eller står i `ikkeOffentlige`; et kopi-ægteskab mangler i `unionIds`; en kopi-hændelse/-historie mangler; `frisk.bioBy !== null` og en person med ikke-tom bio i kopien har tom/manglende frisk bio. Redaktørens friske bio-*tekst* sammenlignes aldrig (kan være kladde).

- [ ] **Step 1: Skriv fejlende tests** — én pr. regel ovenfor (true), plus `'samme data → ikke forældet'`, `'sammenlagt alias i frisk canonicalIdById → ikke forældet'`, `'redaktørens frisk har personen som levende → forældet'`, `'delvise bios (bioBy null) udløser ikke bio-reglen'`.
- [ ] **Step 2: Kør** → FAIL. **Step 3: Implementér.** **Step 4: Kør** → PASS; tsc.
- [ ] **Step 5: Commit** `feat(mobil): afgør om den lokale kopi er forældet`.

### Task 4: Lager — læs, skriv atomisk, slet

**Files:**
- Create: `mobile/src/data/lokalKopi/lager.ts`
- Test: `mobile/src/data/lokalKopi/__tests__/lager.test.ts` (mock `expo-file-system` med en lille in-memory `File`/`Paths`-attrap)

**Interfaces:**
- Consumes: `LokalKopi`, `gyldigKopi` (Task 2).
- Produces:
  ```ts
  export const KOPI_FILNAVN = 'daa-laeserkopi-v1.json';
  export function laesKopi(nu: number): Promise<LokalKopi | null>;   // aldrig kast; ugyldig/ødelagt → slet filen, null
  export function skrivKopi(kopi: LokalKopi): Promise<void>;         // tmp-fil → move over KOPI_FILNAVN; fejl logges, kastes ikke
  export function sletKopi(): Promise<void>;
  ```
  `__DEV__`: log filstørrelse (bytes) og læse+parse-tid i ms ved `laesKopi` (bruges i Task 10).

- [ ] **Step 1: Skriv fejlende tests:** skriv→læs giver samme kopi; ødelagt JSON → `null` og filen er slettet; for gammel → `null`; en afbrudt skrivning (mock kaster ved `move`) efterlader den gamle fil intakt.
- [ ] **Step 2: Kør** → FAIL. **Step 3: Implementér** med v56-API'et (`new File(Paths.cache, …)`; tjek navnene i docs). **Step 4: Kør** → PASS; tsc.
- [ ] **Step 5: Commit** `feat(mobil): gem den lokale kopi som fil i cache-mappen`.

### Task 5: Start — klientvalg, kopien vises, fejlvej venter på kopien

**Files:**
- Modify: `mobile/src/store/useStore.ts` (`load` l. 381-519, `tomLaesermodel` l. 110, `DataSource` l. 140, `State`)
- Test: `mobile/src/store/__tests__/useStore.lokalKopi.test.ts` (mock `../../data/load`, `../../lib/supabase`, `../../data/lokalKopi/lager`)

**Interfaces:**
- Consumes: Task 1-4.
- Produces (State): `DataSource = 'live' | 'cache' | 'seed' | null`; `friskFejl: boolean` (frisk hentning fejlede, kopien vises); `kopiSkrevet: number | null` (bannerets dato); `ditVenter: boolean`; `fornyetEpoch: number` (tælles op ved overgang og ved fuld bio-udskiftning, Task 6).
- Produces: hjælper `export const harRigtigeData = (s: Pick<State, 'source'>) => s.source === 'live' || s.source === 'cache';`

Forløb i `load()`:
1. `await supabase.auth.getSession()` (lokal læsning) → session? delt klient : `sessionsloesKlient()`. Ved sessionsløs: sæt `modelIdentitet: null` sammen med modellen, så `saetAuth`'s `grundlag`-genvej (l. 128) ikke overtager en senere rigtig identitet uden ny indlæsning.
2. Start frisk hentning og `laesKopi(Date.now())` parallelt.
3. Lander kopien før den friske, og er generationen uændret: byg modellen som i live-grenen (`buildModel(data.db)` + `udgaveLag`, `canonicalIdById`, `mergedFrom`, `parentsUnknownByPerson`), stempl `data.bioBy` ind, sæt `status: 'ready'`, `source: 'cache'`, `biosStatus: 'komplet'`, `geo: data.geo ?? EMPTY_GEO`, `geoLoaded: data.geo !== null`, `kopiSkrevet: kopi.skrevet`, `loadEpoch + 1`. Træerne via `startTraeer`; mangler gemt fokus **eller** »mig« i kopien → `ditVenter: true`.
4. Fejlvej (l. 476): **vent på kopilæsningen**; findes kopien (vist eller nu), bliv på den med `friskFejl: true`; ellers seed som i dag.

- [ ] **Step 1: Skriv fejlende tests:** `'kopi vises før frisk; source cache, biosStatus komplet'`; `'ingen gemt session → sessionsløs klient og modelIdentitet null'`; `'gemt session → delt klient'`; `'frisk fejler med kopi → bliver på kopien, friskFejl true, ikke seed'`; `'frisk fejler hurtigt, kopi læses langsomt → kopi, ikke seed'`; `'frisk fejler uden kopi → seed som i dag'`; `'gemt fokus mangler i kopien → ditVenter true'`; `'log ind mens kopien vises → ny indlæsning på delt klient'` (Review Focus 2); `'gemt session uden net → kopi + friskFejl'` (Review Focus 1).
- [ ] **Step 2: Kør** `npm test -w mobile -- src/store/__tests__/useStore.lokalKopi.test.ts` → FAIL.
- [ ] **Step 3: Implementér.** **Step 4: Kør** testen og hele `src/store/__tests__` → PASS (de eksisterende load-tests skal stadig bestå); tsc.
- [ ] **Step 5: Commit** `feat(mobil): appen starter fra den lokale kopi`.

### Task 6: Den stille overgang til friske data

**Files:**
- Modify: `mobile/src/store/useStore.ts` (live-grenen l. 397-475, `withBios` l. 63, fokus-abonnementet l. 963, `setMe` l. 597, `setFocus` l. 710, `noterSet` l. 751-755, `genhentVaaben` l. 523)
- Modify: `mobile/src/hooks/useGeoOnMount.ts`
- Test: samme fil som Task 5

**Interfaces:**
- Consumes: Task 5's State-felter.
- Produces: `withAlleBios(model: Model, bioBy: Record<string, string>): Model` (personer uden post → `bio: ''`); modulflag `friskIGang` + `geoBestilt`.

Regler (kun når `source === 'cache'`, da den friske lander):
- `source: 'live'`, `friskFejl: false`, **`loadEpoch` uændret**, `fornyetEpoch + 1`, `ditVenter: false`.
- Biografier: stempl kopiens `bioBy` på den friske model for personer, der findes; `biosStatus` bliver `'komplet'`. Friske bios: `komplet` → `withAlleBios` + `fornyetEpoch + 1`; `delvis` → `withBios` (de hentede). Fristen og fejlvejen sætter **ikke** `'fejl'`, når kopiens bios er stemplet.
- Træer: fokus/anker, der ikke findes i den friske model → `startTraeer`-tilbagefald; var `ditVenter` sat → start ved gemt fokus/»mig« nu. Fokus-abonnementet (l. 963) skriver ikke, når `prev.source === 'cache'` eller `st.source === 'cache'`; `setFocus`/`noterSet`/`setMe` skriver ikke til AsyncStorage, mens `source === 'cache'`.
- »Mig« valgt i kopifasen: l. 414 behandler `'cache'` som `'live'`; ved overgangen gemmes det (AsyncStorage), hvis det blev valgt i kopifasen.
- Geo: blev geo vist fra kopien eller bestilt (`loadGeo` kaldt) i kopifasen, kaldes den nye closure straks og erstatter kopiens geo. `useGeoOnMount` genudløses også på `fornyetEpoch`.
- Vagter: `friskIGang` erstatter `status === 'loading'`-vagten for den friske hentning; `load()` under kopifasen starter ikke en ny. Ny action `genhentFrisk(): Promise<void>` (til bannerets »Prøv igen«): starter kun en frisk hentning, genanvender ikke kopien. `genhentVaaben` springer over, mens `source === 'cache'`.

- [ ] **Step 1: Skriv fejlende tests:** `'overgang: loadEpoch uændret, fornyetEpoch +1'`; `'kopiens bios består til friske; komplet erstatter alle (tom for manglende)'`; `'delvis friske bios rører kun de hentede'`; `'fristen sætter ikke fejl oven på kopiens bios'`; `'fokus på forsvundet person → stamfader, FOKUS_KEY ikke skrevet'`; `'ditVenter → fokus ved gemt »mig« efter overgang'`; `'»mig« valgt i kopifasen overlever og gemmes'`; `'geo bestilt i kopifasen hentes efter overgang'`; `'genhentFrisk under kopifasen nulstiller ikke træer'`; `'load() under kopifasen starter ikke en ny frisk hentning'`.
- [ ] **Step 2: Kør** → FAIL. **Step 3: Implementér.** **Step 4: Kør** hele `src/store/__tests__` → PASS; tsc.
- [ ] **Step 5: Commit** `feat(mobil): stille overgang fra lokal kopi til friske data`.

### Task 7: Skriv og kassér kopien

**Files:**
- Create: `mobile/src/data/lokalKopi/skriver.ts`
- Modify: `mobile/src/store/useStore.ts` (kald efter vellykket frisk hentning og bios)
- Test: `mobile/src/data/lokalKopi/__tests__/skriver.test.ts`

**Interfaces:**
- Consumes: Task 1-4.
- Produces:
  ```ts
  // Gæsteindlæsningens eget håndtag: kaldes med den sessionsløse indlæsnings resultat og DENS bio-/geo-kald,
  // uafhængigt af storens generationer.
  export function gemGaesteKopi(res: LoadResult, bios: Promise<{ bioBy: Record<string, string>; komplet: boolean }>, nu: () => number): Promise<void>;
  export function kontrollerKopi(res: LoadResult, bios: { bioBy: Record<string, string>; komplet: boolean } | null, nu: number): Promise<void>; // læs → kopiErForaeldet → sletKopi
  export function lavRedaktoerKopi(nu: () => number): Promise<void>; // ≤ REDAKTOER_KOPI_INTERVAL_MS siden kopi.skrevet → intet; ellers sessionsløs loadFromSupabase + loadBios + loadGeo → byggKopi → skrivKopi
  ```
- `gemGaesteKopi`: venter på bios; `komplet` → `loadGeo()` (fejl → `geo: null`) → `byggKopi` → `skrivKopi` (eller `sletKopi` hvis `byggKopi` giver `null`); `delvis`/fejl → kun `kontrollerKopi`.
- Store: efter hver vellykket frisk hentning: gæst → `gemGaesteKopi`; redaktør → `kontrollerKopi` med de friske data (bios når de er afgjort) og derefter `lavRedaktoerKopi` (ingen kopi eller slettet → må køre straks). Alt fire-and-forget, fejl kun logget.

- [ ] **Step 1: Skriv fejlende tests:** `'komplet → skrives; delvis → skrives ikke, men kontrolleres'`; `'forældet kopi slettes også ved delvise bios'` (Review Focus 3); `'byggKopi null → eksisterende kopi slettes'`; `'redaktørkopi: under 24 t → ingen hentning; over → sessionsløs hentning'`; `'redaktørkopi bruger aldrig den delte klient'` (assert `klient`-argumentet).
- [ ] **Step 2: Kør** → FAIL. **Step 3: Implementér** og kobl ind i storen. **Step 4: Kør** `npm test -w mobile -- src/data/lokalKopi src/store` → PASS; tsc.
- [ ] **Step 5: Commit** `feat(mobil): skriv og kassér den lokale kopi`.

### Task 8: Skærmene — forside, Dit stamtræ, banner og kilde-tjek

**Files:**
- Modify: `mobile/src/data/aarbog.ts` (`bygAarbogFeed` returnerer også `ids: ReadonlySet<string>`; hooken returnerer `fornyetEpoch`)
- Modify: `mobile/src/lib/feedUddeling.ts` (ny `beholdGyldige`)
- Modify: `mobile/src/app/(tabs)/index.tsx` (effekten l. 141-174)
- Modify: `mobile/src/components/LoadGate.tsx` (banner), `mobile/src/components/TraeSkaerm.tsx:86` + Dit stamtræs venteposition, `mobile/src/data/hjem.ts:26`, `mobile/src/data/useKortData.ts:55,83,97`
- Test: `mobile/src/lib/__tests__/feedUddeling.test.ts`, `mobile/src/data/__tests__/hjem.test.ts`, evt. komponenttest for LoadGate

**Interfaces:**
- Consumes: `fornyetEpoch`, `friskFejl`, `kopiSkrevet`, `ditVenter`, `harRigtigeData`, `genhentFrisk` (Task 5-6).
- Produces: `beholdGyldige(shown: readonly FeedCard[], gyldige: ReadonlySet<string>): readonly FeedCard[]` (samme reference, når intet fjernes).

- Forsiden: når `fornyetEpoch` skifter, filtreres `shownRef.current` med `beholdGyldige(shown, feed.ids)` før `genoptag`. Øvrige genopbygninger uændrede.
- Banner (`LoadGate`, når `source === 'cache' && friskFejl`): »Viser data fra {d. måned} · kunne ikke hente nyt« + »Prøv igen« → `genhentFrisk()`. Seed-banneret uændret.
- Dit stamtræ med `ditVenter`: »Henter dit træ …« i stedet for træet.
- `TraeSkaerm.tsx:86`, `hjem.ts:26`, `useKortData.ts` bruger `harRigtigeData` i stedet for `source === 'live'`/`!== 'live'`.

- [ ] **Step 1: Skriv fejlende tests:** `beholdGyldige` fjerner kort uden id i sættet og returnerer samme reference ved intet fjernet; `'forsiden under overgang: viste kort bevares, done blinker ikke'` (Review Focus 5 — test på `feedUddeling`-funktionerne med en fornyet strøm); `hjem`: kopi tæller som rigtige data.
- [ ] **Step 2: Kør** → FAIL. **Step 3: Implementér.** **Step 4: Kør** hele mobil-suiten `npm test -w mobile` → PASS; tsc.
- [ ] **Step 5: Commit** `feat(mobil): forside, Dit stamtræ og banner følger den lokale kopi`.

### Task 9: Beslutning og dokumentation

**Files:**
- Modify: `docs/decisions.md` (ny post øverst: »BESLUTTET: mobilappen gemmer en lokal kopi af gæstedata (2026-12-19)« — hvad gemmes, sessionsløs-reglen, fail-closed, 30 dage, ≤1/døgn for redaktører, at det er persondata om afdøde på enheden, og at #622 punkt 1 stadig er skaleringsløsningen)
- Modify: `docs/changelog.md` (dateret linje)

- [ ] **Step 1:** Skriv posterne (kort, dansk, samme stil som nabo-posterne).
- [ ] **Step 2: Commit** `docs: lokal kopi af gæstedata på mobilen (beslutning + changelog)`.
- [ ] **Step 3:** Note på #622 (`gh issue comment 622`) skrives af hovedsessionen ved PR, ikke af implementeren.

### Task 10: Måling og telefontest

**Files:** ingen kode, medmindre målingen kræver komprimering (så ny opgave efter aftale).

- [ ] **Step 1:** `npm test -w mobile` og begge mobil-tsc-kørsler → grønt; noter antal tests.
- [ ] **Step 2:** Projektejeren bygger Release på telefonen (`zsh ~/.private/daa/telefon-build.sh <worktree>`), åbner appen to gange som redaktør og to gange som gæst.
- [ ] **Step 3:** Notér fra dev-loggen: kopiens størrelse, læse+parse-tid, tid til første forsidekort før/efter. Over ~1,5 s læsetid → foreslå komprimering eller mindre indhold som opfølgning.
- [ ] **Step 4:** Notér resultatet i PR-beskrivelsen (»mobil:«-linjen: denne PR *er* mobil; web ikke relevant, fordi …).

## Selvgennemgang

- Spec-dækning: bærende regel (T1, T2, T7), indhold/opbevaring (T2, T4), beskæring (T3, T7 — som sletning), start (T5), overgang (T6), identitet (T5), source-tjek (T5, T8), Dit stamtræ (T5, T6, T8), kortet (T6, T7), fejl (T5, T8), test (alle), beslutning (T9), måling (T10).
- Afvigelse fra specen, bevidst: beskæring = sletning af hele kopien (se Task 3).

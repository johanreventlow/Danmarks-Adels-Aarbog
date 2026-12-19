# Mobil: start fra lokal kopi af gæstedata — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Mobilappen viser ved start straks sidste gæstekopi (kun offentlige, afdøde data) og lægger den friske hentning stille ind bagefter.

**Architecture:** En sessionsløs Supabase-klient laver gæsteindlæsninger; kun deres resultat (strukturelt mærket `sessionsloes`) kan blive til en kopifil i cache-mappen. Ren logik (kortreferencer, byg/valider, forældet-tjek) bor i `mobile/src/data/lokalKopi/`, fil-I/O i ét lagermodul, og `useStore.load()` får tre faser: kopi vist → stille overgang → skriv/kassér kopi.

**Tech Stack:** Expo SDK 56 (React Native), TypeScript, Zustand, supabase-js, jest (jest-expo), `@daa/feed`.

**Spec:** `docs/superpowers/specs/2026-12-19-mobil-lokal-kopi-design.md` (godkendt af projektejeren 19/12). Læs den før hver opgave. Plan-review (Opus, 19/12) er indarbejdet.

## Global Constraints

- Kopien kan **kun** bygges af et `LoadResult` med `sessionsloes === true` (sat i `loadFromSupabase`, når klienten er den sessionsløse). Skriveren læser **aldrig** store-staten (`model`, `aux`, `geo`).
- Fail-closed: én rå personrække med `levende !== false` (også `null`) eller `privat === true` → ingen skrivning, eksisterende kopi slettes.
- `KOPI_FORMAT_VERSION = 1`; udløb `30` dage; redaktørens sessionsløse hentning højst ét **forsøg** pr. `24` timer (uanset udfald).
- **Fuldstændig kopi** (bios `komplet` og ingen degraderet delhentning) erstattes kun af en fuldstændig. En **ufuldstændig** kopi (delvise bios: manglende står tomme; degraderede samlinger tomme) må skrives, når der ingen kopi er, eller den eksisterende også er ufuldstændig. *Afvigelse fra specens »først ved komplet« (hovedsessionens valg 19/12, meddelt PE): ellers får gæster måske aldrig en kopi, hvis biografierne ofte kommer delvist.*
- Specens »beskæring« gennemføres som **sletning af hele kopien** (specen tillader det; enkleste sikre form).
- Fil i `Paths.cache`, atomisk skrivning (tmp-fil → `move` med `overwrite: true`), skrivning/sletning serialiseret i én promise-kæde. Ikke AsyncStorage.
- Ingen DB-ændring, ingen nye RPC'er/grants. Web røres ikke. Redaktionsmodellen (`redaktionModel`) gemmes aldrig.
- Testdata er **opdigtede** (repoet er offentligt).
- Expo har ændret sig: læs `https://docs.expo.dev/versions/v56.0.0/sdk/filesystem/` før kode til `expo-file-system` (`mobile/AGENTS.md`).
- Tekster til brugeren på dansk. Commits: Conventional Commits, dansk beskrivelse, ingen Claude-attribution.
- Verifikation pr. opgave: `npm test -w mobile -- <sti>`; før hver commit `npm --workspace mobile exec -- tsc --noEmit` **og** `npm --workspace mobile exec -- tsc --noEmit -p tsconfig.test.json` (som CI). Fra Task 6a: hele `npm test -w mobile` grøn før commit.

## Review Focus

1. **Redaktør åbner appen offline med udløbet token**: kopien vises straks (ikke efter supabase-js' ~30 s fornyelsesforsøg), banneret siger, at nyt ikke kunne hentes. → Task 6a/6b.
2. **Log ind/ud, mens kopien vises og den friske hentning kører**: den nye indlæsning blokeres ikke af den gamle; redaktøren får levende efter rolleopslaget. → Task 6a.
3. **En person/familie forsvinder mellem to starter**: væk fra skærmen efter overgangen og fra filen før næste start, også når bios kun kommer delvist — men en enkelt mislykket hændelses-/historiehentning sletter ikke kopien. → Task 4, 8.
4. **Kopifilen er ødelagt, fra en ældre version, eller en tidligere skrivning blev afbrudt**: appen starter som i dag, og næste skrivning lykkes (overskriver). → Task 3, 5.
5. **Læseren scroller forsiden under overgangen**: kortene under fingeren står fast (også `slaegt`- og `naevnt`-kort), intet »slut«-mærke blinker. → Task 9.

---

### Task 1: Indlæsningen — klient, sessionsløs-mærke, rå flag, degradering, delte løfter

**Files:**
- Modify: `mobile/src/lib/supabase.ts`
- Modify: `mobile/src/data/load.ts` (`LoadResult` l. 61; `Klient` l. 265; `loadFromSupabase` l. 315-320; personhentning ~l. 367; `loadBios` l. 521; `loadGeo` l. 556; hændelser/historier/livsdatoer/pins-hentningerne, der i dag returnerer tomt ved fejl, fx `haendelser.ts:73-75`, `feedPins.ts:16-18`)
- Test: `mobile/src/data/__tests__/loadRobusthed.test.ts` (har allerede en kædet klient-mock), `load.test.ts`

**Interfaces:**
- Produces: `sessionsloesKlient(): Klient | null` i `supabase.ts` — memoiseret; `null` når `supabaseEnabled` er falsk; `auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false, storageKey: 'daa-gaest' }`.
- Produces: `export type Klient = NonNullable<typeof supabase>` (eksporteret fra `load.ts`).
- Produces: `loadFromSupabase(opts?: { includePrivat?: boolean; collapse?: boolean; klient?: Klient })`; `const sb = opts?.klient ?? supabase`, og vagten l. 319 tester `sb`, ikke `supabase`.
- Produces på `LoadResult`:
  - `sessionsloes: boolean` — `sb === sessionsloesKlient()`.
  - `raaPersonFlag: { id: string; levende: boolean | null; privat: boolean | null }[]` — én pr. hentet personrække, uden `Boolean(...)`-tvang.
  - `degraderet: { haendelser: boolean; historier: boolean; livsdatoer: boolean; pins: boolean }` — sand, når den hentning faldt tilbage til tomt pga. fejl.
  - `loadBios` og `loadGeo` memoiseres: gentagne kald returnerer samme promise (store og skriver deler én hentning).

- [ ] **Step 1: Fejlende tests:** `'klient-parameteren bruges til alle kald; den delte klient kaldes ikke'`; `'sessionsloes er sand kun med den sessionsløse klient'`; `'raaPersonFlag bevarer null'`; `'en fejlet hændelseshentning giver degraderet.haendelser true og tom samling'`; `'loadBios kaldt to gange → ét RPC-forløb'`.
- [ ] **Step 2: Kør** `npm test -w mobile -- src/data/__tests__/loadRobusthed.test.ts src/data/__tests__/load.test.ts` → FAIL.
- [ ] **Step 3: Implementér.** **Step 4: Kør** → PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): sessionsløs klient og kopi-mærker i indlæsningen`.

### Task 2: Kortreferencer — hvad et kort eller en pin peger på

**Files:**
- Create: `mobile/src/data/lokalKopi/kortReferencer.ts`
- Test: `mobile/src/data/lokalKopi/__tests__/kortReferencer.test.ts`

Kort-id'er og `feed_pin.kortNoegle` er samme id-rum (`packages/feed/src/order.ts:208-211`). Læs id-formaterne i `packages/feed/src/` (`arkiv:`, `story:`, `gods:`, `forbundet:<union>`, `slaegt:a:b`, `embede:pid:…` m.fl.).

**Interfaces:**
- Produces:
  ```ts
  export type Ref = { slags: 'person' | 'union' | 'gods' | 'vaaben' | 'haendelse' | 'historie'; id: string };
  export type Grundlag = { har: (ref: Ref) => boolean }; // fx bygget af en kopi eller et friskt resultat
  export function kortReferencer(card: FeedCard): Ref[] | null;  // udtømmende switch på kind; null = ukendt
  export function noegleReferencer(kortNoegle: string): Ref[] | null; // pr. præfiks; ukendt præfiks → null
  ```
- Fail-closed: `null` behandles af alle kaldere som »ugyldig« (kortet/pinnen droppes). `samle` → `[]`.

- [ ] **Step 1: Fejlende tests:** én pr. `FeedCard['kind']` og pr. nøglepræfiks (opdigtede id'er); ukendt præfiks → `null`; `slaegt:a:b` → to personer.
- [ ] **Step 2-4:** FAIL → implementér → PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): kortreferencer til lokal kopi`.

### Task 3: Kopiens format — byg, fail-closed og validering

**Files:**
- Create: `mobile/src/data/lokalKopi/format.ts`
- Test: `mobile/src/data/lokalKopi/__tests__/format.test.ts`

**Interfaces:**
- Consumes: Task 1 (`LoadResult` med `sessionsloes`, `raaPersonFlag`, `degraderet`), Task 2 (`noegleReferencer`).
- Produces:
  ```ts
  export const KOPI_FORMAT_VERSION = 1;
  export const KOPI_MAKS_ALDER_MS = 30 * 24 * 60 * 60 * 1000;
  export const REDAKTOER_FORSOEG_INTERVAL_MS = 24 * 60 * 60 * 1000;
  export type KopiData = Pick<LoadResult, 'db' | 'aux' | 'udgaveLag' | 'canonicalIdById' | 'mergedFrom' | 'rootId'
    | 'focusId' | 'relAId' | 'relBId' | 'genCoordsByPerson' | 'parentsUnknownByPerson' | 'livsdatoBy'
    | 'haendelserBy' | 'storieBy' | 'feedPins'> & { bioBy: Record<string, string>; geo: Geo | null };
  export type LokalKopi = { version: number; skrevet: number; antalPersoner: number; fuldstaendig: boolean; data: KopiData };
  export function byggKopi(res: LoadResult, bios: { bioBy: Record<string, string>; komplet: boolean }, geo: Geo | null, nu: number): LokalKopi | null;
  export function gyldigKopi(raa: unknown, nu: number): LokalKopi | null;
  export function maaErstatte(eksisterende: LokalKopi | null, ny: LokalKopi): boolean; // fuldstændig erstattes kun af fuldstændig
  ```
- `byggKopi` → `null`, hvis `!res.sessionsloes` eller fail-closed-tjekket slår ud. `fuldstaendig = bios.komplet && !Object.values(res.degraderet).some(Boolean)`. Pins beholdes kun, når `noegleReferencer` giver ikke-`null`, og alle personreferencer findes i `db.persons`. `raaPersonFlag`, `degraderet` og closures kommer ikke med.

- [ ] **Step 1: Fejlende tests:** `'nægter uden sessionsloes'`; `'nægter ved levende, null-levende eller privat'`; `'pins til ukendte præfikser eller personer uden for kopien udelades'`; `'serialiseret kopi rummer hverken id eller navn (også p2_name) på en udelukket person'`; `'delvise bios → fuldstaendig false'`; `'degraderet hændelser → fuldstaendig false'`; `maaErstatte`-matrix (4 tilfælde + null); `gyldigKopi` → `null` ved forkert version, for gammel, manglende `data.db.persons`, ikke-objekt.
- [ ] **Step 2-4:** FAIL → implementér → PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): lokal kopis format med fail-closed-tjek`.

### Task 4: Er kopien forældet?

**Files:**
- Create: `mobile/src/data/lokalKopi/foraeldet.ts`
- Test: `mobile/src/data/lokalKopi/__tests__/foraeldet.test.ts`

**Interfaces:**
- Consumes: Task 1, Task 3.
- Produces:
  ```ts
  export type FriskUdsnit = {
    canonicalIdById: Record<string, string>;
    personIds: ReadonlySet<string>; ikkeOffentlige: ReadonlySet<string>; unionIds: ReadonlySet<string>;
    haendelseIds: ReadonlySet<string> | null; storyIds: ReadonlySet<string> | null; // null = degraderet → reglen springes over
  };
  export function friskUdsnit(res: LoadResult): FriskUdsnit;
  export function kopiStrukturForaeldet(kopi: LokalKopi, frisk: FriskUdsnit): boolean;
  export function kopiBiosForaeldet(kopi: LokalKopi, friskeBios: { bioBy: Record<string, string>; komplet: boolean }): boolean; // kun ved komplet
  ```
- `kopiStrukturForaeldet` (kaldes straks, når den friske hentning lander, uden at vente på bios): sand, hvis en kopiperson (kanoniseret via `frisk.canonicalIdById`) mangler eller er i `ikkeOffentlige`; et kopi-ægteskab mangler; en kopi-hændelse/-historie mangler (kun når mængden ikke er `null`).
- `kopiBiosForaeldet`: falsk ved `!komplet`; ellers sand, hvis en person med ikke-tom kopi-bio har tom/manglende frisk bio. Teksten sammenlignes aldrig (redaktørens kan være kladde).

- [ ] **Step 1: Fejlende tests:** én pr. regel; `'samme data → ikke forældet'`; `'sammenlagt alias → ikke forældet'`; `'frisk har personen som levende → forældet'`; `'degraderede hændelser sletter ikke'` (Review Focus 3); `'delvise bios → kopiBiosForaeldet false'`.
- [ ] **Step 2-4:** FAIL → implementér → PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): afgør om den lokale kopi er forældet`.

### Task 5: Lager og testopsætning

**Files:**
- Create: `mobile/src/data/lokalKopi/lager.ts`
- Create: `mobile/__mocks__/expo-file-system.js` (in-memory `File`/`Paths`; `move` kaster, når målet findes og `overwrite` ikke er sat)
- Modify: `mobile/jest.config.js` (`moduleNameMapper` for `^expo-file-system$`, så alle eksisterende tests kan importere storen)
- Test: `mobile/src/data/lokalKopi/__tests__/lager.test.ts`

**Interfaces:**
- Consumes: Task 3.
- Produces:
  ```ts
  export const KOPI_FILNAVN = 'daa-laeserkopi.json';
  export function laesKopi(nu: number): Promise<LokalKopi | null>;  // kaster aldrig; ugyldig/ødelagt → slet, null
  export function skrivKopi(kopi: LokalKopi): Promise<void>;        // tmp → move({ overwrite: true }); fejl logges
  export function sletKopi(): Promise<void>;
  export function laesRedaktoerForsoeg(): Promise<number | null>;   // AsyncStorage 'daa_kopi_redaktoer_forsoeg'
  export function noterRedaktoerForsoeg(nu: number): Promise<void>;
  ```
  Skriv/slet serialiseres i én modul-promise-kæde. `__DEV__`: log bytes og læse+parse-ms i `laesKopi` (Task 12).

- [ ] **Step 1: Fejlende tests:** skriv→læs ens; **anden skrivning erstatter første**; ødelagt JSON → `null` og fil slettet; for gammel → `null`; afbrudt `move` → gammel fil intakt; `skrivKopi` og `sletKopi` kaldt samtidig → deterministisk slutresultat (slet sidst = ingen fil).
- [ ] **Step 2-4:** FAIL → implementér (v56-API) → PASS; hele `npm test -w mobile` grøn (mocken må ikke bryde eksisterende tests); begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): gem den lokale kopi som fil i cache-mappen`.

### Task 6a: Start — klientvalg uden ventetid og generationsbundet vagt

**Files:**
- Modify: `mobile/src/store/useStore.ts` (`load` l. 381-397, `saetAuth` l. 121-134)
- Modify (eksisterende mocks/fixtures, så de stadig består): `mobile/src/store/__tests__/useStore*.test.ts` — mock af `../../lib/supabase` skal eksportere `sessionsloesKlient`; mock af `../../data/lokalKopi/lager` returnerer `null`/no-op. (Mock af `skriver` tilføjes i Task 8, når modulet findes.)
- Test: `mobile/src/store/__tests__/useStore.lokalKopi.test.ts` (ny)

**Interfaces:**
- Produces (modul): `let friskGen: number | null` — generationen for den igangværende friske hentning; vagten er `friskGen === loadGeneration`, ikke en boolean.
- Produces (State): `DataSource = 'live' | 'cache' | 'seed' | null`; `export const harRigtigeData = (s: Pick<State, 'source'>) => s.source === 'live' || s.source === 'cache';`

Forløb i starten af `load()` — **synkront** før første `await`: bump `loadGeneration`, sæt `friskGen`, start `laesKopi(Date.now())` (uafhængigt af klientvalget). Klientvalg:
- `modelIdentitet` er en streng → delt klient; `null` → sessionsløs.
- `undefined` (app-start): læs den gemte session direkte fra AsyncStorage (supabase-js' `storageKey` for den delte klient; ingen netværk, ingen tokenfornyelse) → findes → delt klient, ellers sessionsløs. **Ikke** `supabase.auth.getSession()` (kan forsøge fornyelse over nettet i op til ~30 s).
- `supabase === null` → seed-vejen som i dag.
- Sessionsløs indlæsning sætter `modelIdentitet: null`, når modellen lander, så `saetAuth`'s `grundlag`-genvej (l. 128) ikke overtager en senere rigtig identitet uden ny indlæsning.

- [ ] **Step 1: Fejlende tests:** `'ingen gemt session → sessionsløs klient og modelIdentitet null'`; `'gemt session → delt klient, uden at vente på getSession'`; `'kendt identitet → klient vælges synkront'`; `'identitetsskift mens frisk hentning kører → ny load() blokeres ikke'` (Review Focus 2); `'saetAuth efter sessionsløs start → ny indlæsning på delt klient'`.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér; tilpas eksisterende mocks (ingen eksisterende assertion må ændres i betydning). **Step 4:** hele `npm test -w mobile` → PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): vælg klient ved start uden at vente på nettet`.

### Task 6b: Kopien vises, og fejlvejen venter på den

**Files:**
- Modify: `mobile/src/store/useStore.ts` (`load` l. 397-519, `tomLaesermodel` l. 110, `State`)
- Test: `useStore.lokalKopi.test.ts`

**Interfaces:**
- Consumes: Task 3, 5, 6a.
- Produces (State): `friskFejl: boolean`; `kopiSkrevet: number | null`; `ditVenter: boolean`; `fornyetEpoch: number` (tælles op i Task 7a).

- Lander kopien før den friske (samme generation): byg modellen som i live-grenen (`buildModel(data.db)` + `udgaveLag`, `canonicalIdById`, `mergedFrom`, `parentsUnknownByPerson`), stempl `data.bioBy`, sæt `status: 'ready'`, `source: 'cache'`, `biosStatus: 'komplet'`, `geo: data.geo ?? EMPTY_GEO`, `geoLoaded: data.geo !== null`, `kopiSkrevet`, `loadEpoch + 1`. Træer via `startTraeer`.
- `ditVenter: true` kun når **første** startkandidat (`[gemt fokus, »mig«]`, den første ikke-null) mangler i kopien.
- Fejlvej (l. 476): vent på kopilæsningen; kopi → bliv/skift til den med `friskFejl: true`; ellers seed som i dag.
- Mellem Task 6b og Task 9 viser `TraeSkaerm.tsx:86`/`hjem.ts:26` offline-tekster under `'cache'`; det er accepteret indtil Task 9.

- [ ] **Step 1: Fejlende tests:** `'kopi vises før frisk; source cache, biosStatus komplet'`; `'frisk fejler med kopi → kopi, friskFejl true, ikke seed'`; `'frisk fejler hurtigt, kopi læses langsomt → kopi, ikke seed'`; `'frisk fejler uden kopi → seed'`; `'gemt fokus findes i kopien, »mig« gør ikke → ditVenter false'`; `'gemt fokus mangler → ditVenter true'`; `'gemt session, intet net → kopi + friskFejl'` (Review Focus 1).
- [ ] **Step 2-4:** FAIL → implementér → hele `npm test -w mobile` PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): appen starter fra den lokale kopi`.

### Task 7a: Overgangen — model, biografier, vagter

**Files:**
- Modify: `mobile/src/store/useStore.ts` (live-grenen l. 397-475, `withBios` l. 63)
- Test: `useStore.lokalKopi.test.ts`

**Interfaces:**
- Produces: `withAlleBios(model: Model, bioBy: Record<string, string>): Model` (personer uden post → `bio: ''`); action `genhentFrisk(): Promise<void>`.

Når den friske lander, mens `source === 'cache'` — **ét atomisk `set`**:
- `source: 'live'`, `friskFejl: false`, **`loadEpoch` uændret**, `fornyetEpoch + 1`, `ditVenter: false`; kopiens `bioBy` stemplet på den friske model for personer, der findes; `biosStatus: 'komplet'`.
- Friske bios: `komplet` → `withAlleBios` + `fornyetEpoch + 1`; `delvis` → `withBios`. Fristen (`BIOS_FRIST_MS`) og fejlvejen sætter ikke `'fejl'`, når kopiens bios er stemplet.
- `genhentFrisk`: starter kun en frisk hentning (ny `friskGen`), genanvender ikke kopien; no-op, hvis en frisk hentning for samme generation kører.

- [ ] **Step 1: Fejlende tests:** `'overgang: loadEpoch uændret, fornyetEpoch +1, ét set'`; `'kopiens bios består til friske; komplet erstatter alle (tom for manglende)'`; `'delvis rører kun de hentede'`; `'fristen sætter ikke fejl oven på kopiens bios'`; `'genhentFrisk nulstiller ikke træer'`; `'load() under kopifasen starter ikke en ny frisk hentning'`.
- [ ] **Step 2-4:** FAIL → implementér → hele suiten PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): stille overgang fra lokal kopi til friske data`.

### Task 7b: Overgangen — fokus, »mig« og kort

**Files:**
- Modify: `mobile/src/store/useStore.ts` (`load` start, l. 409-416, `startTraeer`, fokus-abonnementet l. 963)
- Modify: `mobile/src/hooks/useGeoOnMount.ts`
- Test: `useStore.lokalKopi.test.ts`

- Fokus/anker, der ikke findes i den friske model → `startTraeer`-tilbagefald; var `ditVenter` sat → start ved gemt fokus/»mig« nu. Fokus-abonnementet (l. 963) skriver ikke, når `prev.source === 'cache'` eller `st.source === 'cache'` (det er den reelle vagt; `setFocus`/`noterSet`/`setMe` gater allerede på `'live'`).
- »Mig«: fang `meGeneration` i **starten** af `load()` (ikke efter hentningen, l. 409); l. 414 behandler `'cache'` som `'live'`; et »mig« valgt i kopifasen gemmes til AsyncStorage ved overgangen.
- Geo: ved overgangen `geo: EMPTY_GEO`, `geoLoaded: false`; var geo vist eller bestilt i kopifasen, kaldes den nye (memoiserede) closure straks. `useGeoOnMount` genudløses også på `fornyetEpoch`.

- [ ] **Step 1: Fejlende tests:** `'fokus på forsvundet person → stamfader, FOKUS_KEY ikke skrevet'`; `'ditVenter → fokus ved gemt »mig« efter overgang'`; `'»mig« valgt i kopifasen overlever og gemmes'`; `'kopi-geo nulstilles ved overgang; bestilt geo hentes'`.
- [ ] **Step 2-4:** FAIL → implementér → hele suiten PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): fokus, »mig« og kort ved overgangen fra lokal kopi`.

### Task 8: Skriv og kassér kopien

**Files:**
- Create: `mobile/src/data/lokalKopi/skriver.ts`
- Modify: `mobile/src/store/useStore.ts` (kaldene; **før** `if (gen !== loadGeneration) return` l. 397)
- Test: `mobile/src/data/lokalKopi/__tests__/skriver.test.ts`, `useStore.lokalKopi.test.ts`

**Interfaces:**
- Consumes: Task 1-5.
- Produces:
  ```ts
  export function haandterFriskResultat(res: LoadResult, nu: () => number): Promise<void>;
  // 1) kopiStrukturForaeldet → sletKopi (straks, uden at vente på bios)
  // 2) await res.loadBios() (samme memoiserede promise som storen): kopiBiosForaeldet → sletKopi
  // 3) res.sessionsloes → geo via res.loadGeo() (fejl → null) → byggKopi → maaErstatte(eksisterende, ny) → skrivKopi;
  //    byggKopi null → sletKopi
  export function lavRedaktoerKopi(nu: () => number): Promise<void>;
  // laesRedaktoerForsoeg: < REDAKTOER_FORSOEG_INTERVAL_MS siden → intet. Ellers noterRedaktoerForsoeg(nu) FØRST,
  // så loadFromSupabase({ klient: sessionsloesKlient() }) → haandterFriskResultat.
  ```
- Store: efter hver vellykket frisk hentning (også en, hvis generation er forældet — resultatet er stadig data fra databasen): `void haandterFriskResultat(res, Date.now)`; er hentningen ikke sessionsløs (logget ind) → derefter `void lavRedaktoerKopi(Date.now)`. Fejl logges kun.

- [ ] **Step 1: Fejlende tests:** `'sessionsløs + komplet → skrives fuldstændig'`; `'sessionsløs + delvis, ingen kopi → skrives ufuldstændig'`; `'delvis erstatter ikke fuldstændig'`; `'delt klient kan aldrig skrive'` (store-niveau: indlæsning med `sessionsloes: false` → `skrivKopi` aldrig kaldt); `'forældet struktur slettes uden at vente på bios'`; `'byggKopi null → slet'`; `'redaktør: forsøg under 24 t → ingen hentning; over → én sessionsløs hentning, forsøget noteret før'`; `'redaktør uden kopi: anden start samme døgn → ingen ny hentning'`; `'skriveren kaldes, selv om generationen er skiftet'`.
- [ ] **Step 2-4:** FAIL → implementér → hele suiten PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): skriv og kassér den lokale kopi`.

### Task 9: Skærmene — forside, Dit stamtræ, banner og kilde-tjek

**Files:**
- Modify: `mobile/src/data/aarbog.ts` (hooken returnerer `fornyetEpoch`)
- Modify: `mobile/src/lib/feedUddeling.ts` (ny `beholdGyldige`)
- Modify: `mobile/src/app/(tabs)/index.tsx` (effekten l. 141-174)
- Modify: `mobile/src/components/LoadGate.tsx`, `mobile/src/components/TraeSkaerm.tsx:86` + Dit stamtræs venteposition, `mobile/src/data/hjem.ts:26`, `mobile/src/data/useKortData.ts:55,83,97`
- Test: `mobile/src/lib/__tests__/feedUddeling.test.ts`, `mobile/src/data/__tests__/hjem.test.ts`

**Interfaces:**
- Consumes: Task 2 (`kortReferencer`), Task 6a/6b/7a (State-felterne, `harRigtigeData`, `genhentFrisk`).
- Produces: `beholdGyldige(shown: readonly FeedCard[], grundlag: Grundlag, bioTom?: (personId: string) => boolean): readonly FeedCard[]` — et kort beholdes, når `kortReferencer` er ikke-`null` og alle referencer findes i `grundlag` (personer kanoniseret via den friske `canonicalIdById`); `portrait`/`citat`/`dagensperson` droppes desuden, når `bioTom(personId)`. Samme reference, når intet fjernes. *Ikke* »samme kort-id i den friske opbygning« (naevnt-loftet og `slaegt:${meId}:${focusId}` ville fjerne gyldige kort).

- Forsiden: når `fornyetEpoch` skifter, `shownRef.current = beholdGyldige(…)` før `genoptag`; grundlaget bygges af storens nye model/aux/haendelserBy/storieBy.
- Banner (`LoadGate`, `source === 'cache' && friskFejl`): »Viser data fra {d. måned} · kunne ikke hente nyt« + »Prøv igen« → `genhentFrisk()`.
- Dit stamtræ: `ditVenter && !friskFejl` → »Henter dit træ …«; `ditVenter && friskFejl` → »Dit træ kan ikke vises uden forbindelse« + »Prøv igen«.
- `TraeSkaerm.tsx:86`, `hjem.ts:26`, `useKortData.ts` bruger `harRigtigeData`.

- [ ] **Step 1: Fejlende tests:** `beholdGyldige`: fjerner kort med forsvundet person/union/historie/hændelse, ukendt kind, tom bio på citat; beholder `slaegt`-kort når fokus flytter, og `naevnt`-kort; samme reference ved intet fjernet. Forløb med `genoptag`: viste kort bevares, `done` falsk under overgang (Review Focus 5). `hjem`: `'cache'` tæller som rigtige data.
- [ ] **Step 2-4:** FAIL → implementér → hele suiten PASS; begge tsc.
- [ ] **Step 5: Commit** `feat(mobil): forside, Dit stamtræ og banner følger den lokale kopi`.

### Task 10: Beslutning og dokumentation

**Files:** `docs/decisions.md` (ny post øverst: »BESLUTTET: mobilappen gemmer en lokal kopi af gæstedata (2026-12-19)« — hvad gemmes, sessionsløs-reglen, fail-closed, 30 dage, ufuldstændig kopi, ≤1 forsøg/døgn for redaktører, persondata om afdøde på enheden, #622 punkt 1 er stadig skaleringsløsningen), `docs/changelog.md` (dateret linje).

- [ ] **Step 1:** Skriv posterne (kort, dansk, nabo-posternes stil). **Step 2: Commit** `docs: lokal kopi af gæstedata på mobilen (beslutning + changelog)`.
- [ ] **Step 3:** Note på #622 skrives af hovedsessionen ved PR.

### Task 11: Helhedsreview

- [ ] Hovedsessionen: Opus-review af hele grenen (`git diff origin/main...`) med fokus på Review Focus og lækager; fund rettes som egne commits.

### Task 12: Måling og telefontest

- [ ] **Step 1:** `npm test -w mobile` og begge mobil-tsc → grønt; noter antal tests.
- [ ] **Step 2:** Projektejeren bygger Release (`zsh ~/.private/daa/telefon-build.sh <worktree>`), åbner appen to gange som redaktør og to-tre gange som gæst.
- [ ] **Step 3:** Notér fra dev-loggen: kopiens størrelse, læse+parse-tid, tid til første forsidekort før/efter, og **hvor tit gæstens biografier kommer komplet** (fuldstændig vs. ufuldstændig kopi). Over ~1,5 s læsetid → foreslå komprimering/mindre indhold som opfølgning.
- [ ] **Step 4:** Resultatet i PR-beskrivelsen (»mobil:«-linjen: PR'en *er* mobil; web ikke relevant).

## Selvgennemgang

- Spec-dækning: bærende regel (T1, T3, T8), indhold/opbevaring (T3, T5), beskæring (T4, T8 — som sletning), start (T6a, T6b), overgang (T7a, T7b), identitet (T6a), source-tjek (T6a, T9), Dit stamtræ (T6b, T7b, T9), kortet (T7b, T8), fejl (T6b, T9), pins (T2, T3), test (alle), beslutning (T10), måling (T12).
- Bevidste afvigelser fra specen: beskæring = sletning (T4); ufuldstændig kopi må skrives, når ingen fuldstændig findes (Global Constraints); klientvalg ved start læser den gemte session fra AsyncStorage i stedet for `getSession()` (plan-review B1).

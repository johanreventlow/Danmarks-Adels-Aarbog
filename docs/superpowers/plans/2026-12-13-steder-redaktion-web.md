# Steder i Redaktion (web) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redaktion → Steder får omdøb, opret, læg sammen, flyt fakta og Ret/Fjern af navneformens detalje gennem de eksisterende writere i prod.

**Architecture:** Fem nye `Change`-varianter i dispatcheren (`redaktionWrite.ts`) med struktureret fejl; nye læsninger og ren logik i `kortredaktoer.ts` og `stedRedaktion.ts`; `StedPlacering` ejer stadig alle skrivninger og får fælles spærre, genindlæsningsrevision og kvittering; dialoger og afsnit som små komponenter i `web/src/components/kortredaktoer/`.

**Tech Stack:** React 18 + TypeScript (Vite), vitest + Testing Library, Supabase JS. Ingen databaseændring.

**Spec:** `docs/superpowers/specs/2026-12-13-steder-redaktion-web-design.md` (godkendt af projektejeren 13/12). Læs den før hver opgave; den er autoriteten, planen er argumentet.

## Global Constraints

- Ingen ændring af `schema.sql`, `db-*.sql` eller `mobile/`. Kun `web/src/…` og `packages/core/src/__tests__/paritet.test.ts`.
- Writer-signaturer (fra `schema.sql`, prod): `red_opret_sted(p_navn text, p_type text, p_parent_id bigint)` → `{id, ny}`; `red_ret_sted(p_id bigint, p_navn text, p_type text, p_parent_id bigint)` → `{id, gammel_navneform_id}`; `red_sammenlaeg_sted(p_fra bigint, p_til bigint, p_detalje text, p_opslag boolean)` → `{flyttet_fakta, flyttet_godser, flyttet_boern, …, koordinat: {afstand_km}|null, opslag_aendret?}`; `red_flyt_fakta_sted(p_fact_ids bigint[], p_til bigint, p_navneform text, p_detalje text)` → `{flyttet, navneform_id, slettet_relativt: bigint[]}`; `red_ret_navneform_detalje(p_navneform_id bigint, p_detalje text)` → `{id, place_id, detalje, detalje_redaktion, antal_fakta}`; læser `red_sted_navneformer(p_place_id bigint)` → `[{id, navneform, detalje, oprindelse, opslag, antal_fakta, detalje_redaktion}]`.
- `PLACE_*`-koden står i fejlens **besked** (`KODE: forklaring`); `error.code` er SQLSTATE.
- De fem nye arter kan aldrig blive forslag: på `KRAEVER_GYLDIGT_KALD` og i `IKKE_DEGRADERBAR` med etiketten `'Stedredigering'`.
- Writeren flytter højst 200 fakta pr. kald; `red_sted_brug` viser højst 500.
- Relativ ordlyd = præcis SQL'ens `private.er_relativ_ordlyd`: `(^|[\s(,])(s\.\s?st\.|smst\.|s\.\s?m\.|s\.\s?[åÅ]\.)($|[\s),;])`, uden hensyn til store/små bogstaver.
- Normaliseret navneform = SQL'ens `private.stedform_norm`: små bogstaver, uden U+00AD, `-` + linjeskift fjernet, al blanktegn til ét mellemrum, trimmet.
- Faste tekster (ordret fra spec): »Stedets navn er offentligt.«; »Detalje (vises ved begivenheden i Livsrejse og på kortet)«; »Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.«; »Flyt begivenheder med forskellig præcisering hver for sig.«; »Importen må genkende det gamle navn som dette sted«; »Afklares med ›Flyt valgte til…‹«; »Låst: ny import kan stadig fortrydes«; »rettet af redaktionen«; »importgenkendelse fra«.
- Ingen virkelige personer eller levende-data i tests eller eksempler; opdigtede navne (fx »Testby«, »Testrup Kirke«).
- Kommentarer og testnavne på dansk som resten af `web/src`.
- Commits: Conventional Commits med dansk beskrivelse, uden Claude-attribution og uden Claude-Session-linje.

## Review Focus

- Sammenlægning i forkert retning efter **Byt om**: RPC-argumenterne `p_fra`/`p_til` og forhåndsvisningen skal komme fra samme par (test i Task 6).
- Kvitteringens Fortryd må aldrig ramme et andet ændringssæt end det netop skrevne; ved tvivl (0 eller flere nye sæt) vises kun henvisningen til Historik (test i Task 3).
- »Ret navn…« må ikke i stilhed ændre type eller forælder: uændrede felter sendes med nuværende rå værdi, også `null`-type (test i Task 5).
- Afkrydsningen i »Brugt af« må ikke overleve en genindlæsning eller et fortryd (test i Task 7).
- Fortryd fra Historik og en stedskrivning må ikke kunne køre samtidig (test i Task 3).

---

### Task 1: Dispatcher — fem nye arter og struktureret fejl

**Files:**
- Modify: `web/src/data/redaktionWrite.ts` (Change-typen ~l. 104–139 og feltblokken ~l. 168; `buildRpcCall` ved `placerSted` ~l. 554; `KRAEVER_GYLDIGT_KALD` ~l. 906; `IKKE_DEGRADERBAR` ~l. 936; fejlkastet ~l. 972; `oversaetFejl` ~l. 1042)
- Test: `web/src/data/__tests__/redaktionWrite.steder.test.ts` (ny)

**Interfaces:**
- Produces:
  - `Change`-arter `'opretSted' | 'retSted' | 'sammenlaegSted' | 'flytFaktaSted' | 'retNavneformDetalje'`, alle med `payload`:
    - `opretSted`: `payload: { navn: string; type: string | null; parentId: string | null }`
    - `retSted`: `placeId`, `payload: { navn: string | null; type: string | null; parentId: string | null }`
    - `sammenlaegSted`: `payload: { fraId: string; tilId: string; detalje: string | null; opslag: boolean }`
    - `flytFaktaSted`: `payload: { factIds: string[]; tilId: string; navneform: string | null; detalje: string | null }`
    - `retNavneformDetalje`: `payload: { navneformId: string; detalje: string | null }`
  - Kastet fejl fra `submitChange` bærer `{ code, details, hint }` (alle `string | undefined`) ud over `message`.
  - `export type StrukturFejl = { kode: string | null; besked: string; details: string | null; hint: string | null }` og `export function strukturFejl(e: unknown): StrukturFejl` — `kode` = præfikset `[A-Z][A-Z0-9_]+` før `: ` i beskeden, `besked` = beskeden uden præfiks.

- [ ] **Step 1: Skriv de fejlende tests** i `redaktionWrite.steder.test.ts` (mock af `../../supabase` som i `redaktionWrite.kort.test.ts`):
  - `buildRpcCall`/dry-run for hver art giver præcis: `red_opret_sted {p_navn:'Testby', p_type:'by', p_parent_id:7}`; `red_ret_sted {p_id:3, p_navn:'Testby', p_type:null, p_parent_id:null}` (eksplicitte `null`); `red_sammenlaeg_sted {p_fra:3, p_til:4, p_detalje:'koret', p_opslag:true}`; `red_flyt_fakta_sted {p_fact_ids:[11,12], p_til:4, p_navneform:null, p_detalje:null}`; `red_ret_navneform_detalje {p_navneform_id:9, p_detalje:null}` (Fjern sender eksplicit `null`).
  - Navn trimmes (`'  Testby '` → `'Testby'`); tomt navn ved `opretSted` → `planCall` kaster »Ufuldstændig ændring«.
  - `sammenlaegSted` med `fraId === tilId` og `flytFaktaSted` med 0 eller 201 fakta kaster »Ufuldstændig ændring«.
  - Rolle `'medlem'`: alle fem kaster `'Stedredigering kræver redaktør-rettigheder — kan ikke sendes som forslag.'` (eller planCalls »Ufuldstændig«-fejl for ugyldige).
  - En rpc-fejl `{message:'PLACE_DUBLET: sted findes', code:'23505', details:'place_id=42', hint:null}` giver en kastet fejl med `details === 'place_id=42'`, og `strukturFejl` giver `{kode:'PLACE_DUBLET', besked:'sted findes', details:'place_id=42', hint:null}`.
  - `oversaetFejl('PLACE_DETALJE_FOR_LANG: …')` === `'En detalje må højst have 200 tegn.'`; `oversaetFejl('PLACE_DUBLET: …')` === `'Der findes allerede et sted med samme navn, type og forælder. Læg dem sammen i stedet.'`; en ukendt `PLACE_FOO: forklaring her` giver `'Forklaring her.'` (forklaringen uden kode).

- [ ] **Step 2: Kør** `npm run test -w daa-folgesvend-web -- src/data/__tests__/redaktionWrite.steder.test.ts` — Forventet: FAIL (arterne findes ikke).

- [ ] **Step 3: Implementér** arterne i `buildRpcCall` (id'er med `parsePostgresBigintId`; ugyldig → `null`), listerne, `details`/`hint` på den kastede fejl (`Object.assign(new Error(error.message), { code: error.code, details: error.details, hint: error.hint })`), `strukturFejl`, og `PLACE_*`-sætningerne i `oversaetFejl` efter specens tabel (de 11 navngivne; øvrige `PLACE_*` → forklaringen uden kode, som `ESTATE_`-reglen). Tilføj en `describeCall`-gren kun hvis den eksisterende generiske visning ikke viser args.

- [ ] **Step 4: Kør** testfilen og `npm run test -w daa-folgesvend-web -- src/data/__tests__/redaktionWrite` og `npm run test -w @daa/core -- paritet` — Forventet: PASS (paritetens argumentnøgletest (b) godkender de nye `p_*`-nøgler mod `schema.sql`).

- [ ] **Step 5: Commit** — `git add web/src/data/redaktionWrite.ts web/src/data/__tests__/redaktionWrite.steder.test.ts` og `git commit -m "feat(steder): dispatcher-arter til stedredigering og struktureret fejl (#602)"`

### Task 2: Læsninger og ren logik

**Files:**
- Modify: `web/src/data/kortredaktoer.ts`, `web/src/components/kortredaktoer/stedNavneTjek.ts`, `packages/core/src/__tests__/paritet.test.ts` (`TABELLER` og RPC-listen ~l. 48)
- Create: `web/src/components/kortredaktoer/stedRedaktion.ts`
- Test: `web/src/data/__tests__/kortredaktoer.test.ts` (udvid), `web/src/components/kortredaktoer/__tests__/stedRedaktion.test.ts` (ny), `web/src/components/kortredaktoer/__tests__/stedNavneTjek.test.ts` (udvid)

**Interfaces:**
- Produces (i `kortredaktoer.ts`):
  - `export type RegisterSted = { id: string; navn: string | null; type: string | null; parent_id: string | null; lat: number | null; lon: number | null; wikidata_qid: string | null }`
  - `export async function hentStedRegister(): Promise<RegisterSted[]>` — `getAll(() => supabase.from('place').select('id,navn,type,parent_id,lat,lon,wikidata_qid').order('id'))`, id'er som streng.
  - `export type Navneform = { id: string; navneform: string; detalje: string | null; oprindelse: string; opslag: boolean; antal_fakta: number; detalje_redaktion: boolean }` og `export async function hentNavneformer(placeId: string): Promise<Navneform[]>` (rpc `red_sted_navneformer`).
  - `export async function hentStedTyper(): Promise<{ code: string; label: string }[]>` — `from('vocab').select('code,label').eq('scheme','place_type').order('label')`.
  - `export async function hentFaktaDetaljer(factIds: string[]): Promise<Map<string, string>>` — `from('fact_steddetalje').select('fact_id,detalje').in('fact_id', ids)`; fakta uden række har ingen detalje.
- Produces (i `stedNavneTjek.ts`): `export function erRelativOrdlyd(tekst: string | null): boolean` (Global Constraints-regex) og `export function stedformNorm(tekst: string): string`.
- Produces (i `stedRedaktion.ts`):
  - `export function foreslaaDetalje(kildeNavn: string | null, maalNavn: string | null): string` — specens regel; `''` når den ikke kan laves sikkert.
  - `export function forventetDetaljeVedFlyt(navneform: string | null, feltDetalje: string | null, maalFormer: Navneform[]): string | null` — målets form med samme `stedformNorm` vinder med sin detalje, ellers feltet; `null` uden navneform.
  - `export function faellesDetalje(factIds: string[], detaljer: Map<string, string>): { ens: boolean; detalje: string | null }`.
  - `export function sammenlaegSpaerring(fra: RegisterSted, til: RegisterSted): string | null` — de tre tekster fra spec (punkt, Wikidata-ID, forskellige ID'er), ellers `null`.
  - `export function afstandKm(a: RegisterSted, b: RegisterSted): number | null` (haversine; `null` hvis et punkt mangler).
  - `export function stedEtiket(s: RegisterSted, register: Map<string, RegisterSted>): string` — »navn · type · forælder · #id«, navnløst »Uden navn · #id«.

- [ ] **Step 1: Skriv de fejlende tests:**
  - `foreslaaDetalje('koret i Slesvig Domkirke','Slesvig Domkirke') === 'koret'`; `foreslaaDetalje('Det Reventlowske gravsted på Selent Kirkegård','Selent Kirkegård') === 'Det Reventlowske gravsted'`; `foreslaaDetalje('Testrup Kirke','Slesvig Domkirke') === ''`; `foreslaaDetalje(null,'X') === ''`; `foreslaaDetalje('Kapellet ved Testrup Kirke, Testby','Testrup Kirke, Testby') === 'Kapellet'`.
  - `erRelativOrdlyd` sand for `'Testrup Kirke s.st.'`, `'smst.'`, `'(s. m.)'`, `'s.å.'`; falsk for `'Sankt Testrup'`, `null`.
  - `stedformNorm('Test-\nby  Kirke') === 'testby kirke'`.
  - `forventetDetaljeVedFlyt('Testrup Kirkes kor', null, [{…navneform:'testrup kirkes kor', detalje:'kor'…}]) === 'kor'`; uden match → feltets værdi; navneform `null` → `null`.
  - `faellesDetalje(['1','2'], new Map([['1','kor']]))` → `{ens:false}`; begge uden → `{ens:true, detalje:null}`.
  - `sammenlaegSpaerring`: fra med punkt, til uden → teksten »Placér ›…‹ først; ellers går punktet tabt.«; fra med QID `Q1`, til uden → teksten med »har Wikidata-ID Q1«; `Q1` mod `Q2` → »De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt.«; ellers `null`.
  - `hentStedRegister` kalder `from('place').select('id,navn,type,parent_id,lat,lon,wikidata_qid')` med `.order('id')` via `getAll`; `hentNavneformer('5')` kalder rpc `red_sted_navneformer` med `{p_place_id: 5}`.
- [ ] **Step 2: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer/__tests__/stedRedaktion.test.ts src/components/kortredaktoer/__tests__/stedNavneTjek.test.ts src/data/__tests__/kortredaktoer.test.ts` — Forventet: FAIL.
- [ ] **Step 3: Implementér** funktionerne og registrér i paritetstesten: `vocab: web(IKKE_KORTREDAKTOER)` i `TABELLER`, `red_sted_navneformer: web(IKKE_KORTREDAKTOER)` i RPC-listen.
- [ ] **Step 4: Kør** samme filer plus `npm run test -w @daa/core -- paritet` — Forventet: PASS.
- [ ] **Step 5: Commit** — `git add` de ændrede/nye filer; `git commit -m "feat(steder): læsninger og logik til stedredigering (#602)"`

### Task 3: StedPlacering — fælles spærre, revision, kvittering og knaprække

**Files:**
- Modify: `web/src/components/kortredaktoer/StedPlacering.tsx`, `web/src/components/kortredaktoer/StedBrug.tsx` (ny prop `revision: number` i effektens afhængigheder), `web/src/components/kortredaktoer/StedDetalje.tsx` (prop `handlinger?: React.ReactNode` under overskriften; prop `brug?: React.ReactNode` erstatter den interne `<StedBrug>`; knappen »Fjern Wikidata-ID«)
- Create: `web/src/components/kortredaktoer/Kvittering.tsx`
- Test: `web/src/components/kortredaktoer/__tests__/StedPlacering.test.tsx` (udvid), `__tests__/StedBrug.test.tsx` (udvid)

**Interfaces:**
- Consumes: Task 1 `strukturFejl`, arterne; Task 2 `hentStedRegister`, `hentNavneformer`.
- Produces (internt i `StedPlacering`, videregivet som props til Task 4–7):
  - `korSted(change: Change): Promise<{ ok: true; result: unknown } | { ok: false; fejl: StrukturFejl } | { ok: 'dryRun' }>` — samme `travlRef` som fortryd; genindlæser liste, register og revision ved succes.
  - `revision: number` — tælles op efter hver vellykket skrivning og hvert vellykket fortryd.
  - `register: Map<string, RegisterSted>`, `typer: {code,label}[]`.
  - `vaelgSted(id: string): void` — nulstiller filter til `'alle'`, søgning og »Kun mistænkelige navne«, og vælger `sted:<id>`.
  - `visKvittering(k: { tekst: string; maalId: string; foerIds: Set<string> | null }): void` — `Kvittering` henter `fetchHistorik(maalId,'place')`; præcis ét nyt `post.id` (ikke i `foerIds`) med `canReverse` → knap **Fortryd** bundet til den post; ellers teksten »Fortryd i ›[mål]‹s Historik«.
  - `hentHistorikIds(placeId: string): Promise<Set<string>>` — kaldes før en sammenlægning/flytning.

- [ ] **Step 1: Skriv de fejlende tests** (mock data-adaptere og `submitChange` som i den eksisterende `StedPlacering.test.tsx`):
  - Mens et fortryd fra `HistorikPanel` venter (uopfyldt promise), afviser et klik på »Gem« at kalde `submitChange` (fælles spærre).
  - Efter et vellykket fortryd kaldes `hentStedBrug` igen for samme sted-id (revision).
  - `Kvittering` med ét nyt id efter skrivning viser knappen »Fortryd« og kalder `fortryd(post,false)` ved klik; med 0 eller 2 nye id'er vises »Fortryd i ›Testby‹s Historik« og ingen knap.
  - Knaprækken »Ret navn…« og »Læg sammen…« vises for en stedrække; for en række med `laast` er de slået fra med titlen »Låst: ny import kan stadig fortrydes«; for en række med type `relativ_henvisning` er »Ret navn…« slået fra med »Afklares med ›Flyt valgte til…‹«.
  - »Fjern Wikidata-ID« for et sted med QID og uden punkt kalder `submitChange` med `{art:'placerSted', lat:null, lon:null, sikkerhed:null, fjernQid:true}`.
  - Knappen »+ Nyt sted« står over filtrene.
- [ ] **Step 2: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer` — Forventet: FAIL.
- [ ] **Step 3: Implementér.** `fortrydOgGenindlaes` tager `travlRef` som `kor` og tæller `revision` op ved `'ok'`. `kor` (placering) bevares og bygges oven på `korSted`. Knapperne åbner dialogerne fra Task 5–7; indtil de findes, sætter de en `aabenDialog`-state (`'opret' | 'retNavn' | 'sammenlaeg' | 'flyt' | null`).
- [ ] **Step 4: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer` — Forventet: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat(steder): fælles spærre, genindlæsning og kvittering i stedredigeringen (#602)"` (stage kun de filer, opgaven har ændret).

### Task 4: Afsnittet Navneformer med Ret og Fjern

**Files:**
- Create: `web/src/components/kortredaktoer/Navneformer.tsx`
- Modify: `web/src/components/kortredaktoer/StedPlacering.tsx` (monter under knaprækken via `StedDetalje`'s `brug`-område eller eget område over »Brugt af«)
- Test: `web/src/components/kortredaktoer/__tests__/Navneformer.test.tsx`

**Interfaces:**
- Consumes: `hentNavneformer`, `Navneform` (Task 2); `korSted`, `revision` (Task 3).
- Produces: `export function Navneformer(props: { placeId: string; revision: number; laast: boolean; travl: boolean; korSted: (c: Change) => Promise<…> })`.

- [ ] **Step 1: Skriv de fejlende tests:**
  - En form `{navneform:'Testrup Kirkes kor', detalje:'kor', antal_fakta:2, detalje_redaktion:true, opslag:false}` viser »Testrup Kirkes kor«, »kor«, »gælder 2 begivenheder«, »rettet af redaktionen« og »importgenkendelse fra«.
  - En form uden detalje viser »—« og ingen Ret/Fjern.
  - Ret: feltet forudfyldes med »kor«; teksten »Gælder alle 2 begivenheder med denne navneform. Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.« vises; Gem er slået fra ved `'  kor '` (uændret trimmet) og ved tomt felt; »Koret« → `korSted({art:'retNavneformDetalje', payload:{navneformId:'9', detalje:'Koret'}, …})`.
  - Fjern: bekræftelsen »Detaljen fjernes fra 2 begivenheder. Den kan ikke tilføjes igen her, men fjernelsen kan fortrydes i Historik.«; bekræft → `payload.detalje === null`.
  - En `fejl` med `hint` viser hint-teksten under sætningen; uden hint vises `besked` og `details`.
  - Ingen former → »Ingen navneformer«; ny `revision` henter igen.
- [ ] **Step 2: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer/__tests__/Navneformer.test.tsx` — Forventet: FAIL.
- [ ] **Step 3: Implementér** `Navneformer` og en lille fælles `FejlVisning({ fejl: StrukturFejl })` i samme fil eksporteret til Task 5–7 (sætning via `oversaetFejl`, derunder `hint`, ellers `besked`+`details`).
- [ ] **Step 4: Kør** testen — Forventet: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat(steder): ret og fjern navneformens detalje (#602)"`

### Task 5: Dialogramme, stedvælger, Nyt sted og Ret navn

**Files:**
- Create: `web/src/components/kortredaktoer/Dialog.tsx`, `StedVaelger.tsx`, `NytStedDialog.tsx`, `RetNavnDialog.tsx`
- Modify: `web/src/components/kortredaktoer/StedPlacering.tsx`
- Test: `web/src/components/kortredaktoer/__tests__/StedVaelger.test.tsx`, `NytStedDialog.test.tsx`, `RetNavnDialog.test.tsx`

**Interfaces:**
- Consumes: `useModalFokus` (`web/src/components/useModalFokus.ts`, brugt som i `OpretPersonDialog.tsx`), `register`, `typer`, `korSted`, `vaelgSted`, `FejlVisning`.
- Produces:
  - `export function Dialog(props: { titel: string; onLuk: () => void; bred?: boolean; children: React.ReactNode })` — ikke et `<form>`; Escape lukker.
  - `export function StedVaelger(props: { register: Map<string, RegisterSted>; udelad?: Set<string>; udeladTyper?: Set<string>; valgt: string | null; onVaelg: (id: string | null) => void; label: string })` — søgning uden hensyn til store/små bogstaver og accenter (`normalize('NFD')`), hits som `stedEtiket`, højst 20 hits.
  - `NytStedDialog`, `RetNavnDialog` (props: `sted: RegisterSted`, `register`, `typer`, `korSted`, `onFaerdig(id)`, `onLuk`, og for Ret navn `onSammenlaegMed(id)`).

- [ ] **Step 1: Skriv de fejlende tests:**
  - `StedVaelger`: »testrup« finder »Testrup Kirke«; »øster« finder »Øster Testby«; udeladte id'er og typer vises ikke; hit-tekst »Testrup Kirke · kirke · Testby · #4«.
  - `NytStedDialog`: typelisten mangler `relativ_henvisning`; teksten »Stedets navn er offentligt.«; gem → `{art:'opretSted', payload:{navn:'Testby', type:'by', parentId:null}}`; svar `{id:42, ny:false}` → teksten »Stedet fandtes allerede« og `onFaerdig('42')`; type `region` → »Gemt (#42). Lande og regioner står ikke i arbejdslisten.«
  - `RetNavnDialog`: forudfyldt med nuværende navn/type/forælder; sted med `type: null` sender `type: null` uændret; Gem slået fra når intet er ændret (navn sammenlignet trimmet); ryddet forælder sender `parentId: null`; typelisten tilbyder ikke `land`/`region` men viser en nuværende `region`; teksten om den gamle navneform og »Stedets navn er offentligt.«; fejl `PLACE_DUBLET` med `details:'place_id=42'` viser knappen »Læg sammen med det i stedet«, der kalder `onSammenlaegMed('42')`; uden id i details ingen knap.
  - Enter i et tekstfelt sender ikke (`korSted` ikke kaldt).
- [ ] **Step 2: Kør** testene — Forventet: FAIL.
- [ ] **Step 3: Implementér** og koble dialogerne til knapperne i `StedPlacering`.
- [ ] **Step 4: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer` — Forventet: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat(steder): opret sted og ret navn (#602)"`

### Task 6: Læg sammen-dialogen

**Files:**
- Create: `web/src/components/kortredaktoer/SammenlaegDialog.tsx`
- Modify: `web/src/components/kortredaktoer/StedPlacering.tsx`, `StedBrug.tsx` (prop `afkrydsning?: false` er standard; genbruges uden afkrydsning)
- Test: `web/src/components/kortredaktoer/__tests__/SammenlaegDialog.test.tsx`

**Interfaces:**
- Consumes: `foreslaaDetalje`, `sammenlaegSpaerring`, `afstandKm`, `stedEtiket`, `erRelativOrdlyd`, `hentNavneformer`, `StedVaelger`, `Dialog`, `korSted`, `hentHistorikIds`, `visKvittering`, `vaelgSted`, `laastIds: Set<string>` (fra arbejdslisten).
- Produces: `export function SammenlaegDialog(props: { fraId: string; startMaalId?: string | null; … })`.

- [ ] **Step 1: Skriv de fejlende tests:**
  - Valgt »koret i Testrup Kirke« (#3) og mål »Testrup Kirke« (#4): detaljefeltet er »koret«; retningslinjen nævner »(#3) forsvinder« og »(#4)«; Læg sammen → `{art:'sammenlaegSted', payload:{fraId:'3', tilId:'4', detalje:'koret', opslag:true}}`.
  - **Byt om** → retningslinjen vender, forslaget genberegnes (her `''`), og et efterfølgende Læg sammen sender `fraId:'4', tilId:'3'`.
  - Fra med punkt, mål uden → spærreteksten og Læg sammen slået fra; samme for QID; forskellige QID'er.
  - Begge med punkt → afstand vises (»… km«) og »Målets punkt beholdes«.
  - Mål med `land`/`region`/`relativ_henvisning` og det valgte sted selv kan ikke vælges.
  - Valgt sted låst eller mål låst (`laastIds`) → Læg sammen slået fra, også efter Byt om.
  - Valgt sted med navn »Testrup Kirke s.st.« → dialogen viser »Afklares med ›Flyt valgte til…‹« og ingen Læg sammen.
  - Navnløst valgt sted → detaljefeltet slået fra og `detalje: null`.
  - Målet har en navneform med samme `stedformNorm` som kildens navn og detalje »kor« → teksten »Målet har allerede navneformen med detaljen ›kor‹« mærket »forventet«.
  - Enter i detaljefeltet kalder ikke `korSted`.
  - Efter succes: `visKvittering` får en tekst bygget af målets navneformer efter skrivning (`hentNavneformer(tilId)`), »Flyttet: 3 fakta, 1 godser, 0 underordnede steder«, og ved `opslag_aendret: true` »Importgenkendelse slået fra på eksisterende navneform«; `vaelgSted('4')` kaldes; `hentHistorikIds('4')` blev kaldt før skrivningen.
  - Læsefejl af navneformer efter skrivning → kvitteringen siger, at skrivningen er gennemført, men resultatet ikke kunne vises.
- [ ] **Step 2: Kør** testen — Forventet: FAIL.
- [ ] **Step 3: Implementér.** Fra/til-par i én state `{fra, til}`; forhåndsvisning og RPC-argumenter læser begge fra det samme par.
- [ ] **Step 4: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer` — Forventet: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat(steder): læg to steder sammen med forudfyldt detalje (#602)"`

### Task 7: Brugt af med afkrydsning og Flyt valgte til

**Files:**
- Create: `web/src/components/kortredaktoer/FlytDialog.tsx`
- Modify: `web/src/components/kortredaktoer/StedBrug.tsx` (afkrydsning pr. faktum, »Vælg alle viste (højst 200)«, markering af en fejlramt række), `StedPlacering.tsx`
- Test: `web/src/components/kortredaktoer/__tests__/FlytDialog.test.tsx`, `__tests__/StedBrug.test.tsx` (udvid)

**Interfaces:**
- Consumes: `hentFaktaDetaljer`, `faellesDetalje`, `forventetDetaljeVedFlyt`, `erRelativOrdlyd`, `hentNavneformer`, `StedVaelger`, `Dialog`, `korSted`, `hentHistorikIds`, `visKvittering`, `vaelgSted`, `revision`.
- Produces: `StedBrug`-props `valgte?: Set<string>`, `onValgte?: (s: Set<string>) => void`, `markeret?: string | null`; `export function FlytDialog(props: { fraSted: RegisterSted; factIds: string[]; … })`.

- [ ] **Step 1: Skriv de fejlende tests:**
  - `StedBrug` med 250 viste fakta: »Vælg alle viste (højst 200)« vælger præcis 200 og viser teksten derom; afkrydsning findes ved fakta, ikke ved godser og børn; ny `revision` nulstiller valget; `markeret='11'` fremhæver rækken.
  - `FlytDialog`: detaljer `{11:'kor'}` for valgte `['11','12']` → Flyt slået fra med »Flyt begivenheder med forskellig præcisering hver for sig.«
  - Navneformfeltet forudfyldes med kildens navn; tomt når navnet er relativ ordlyd eller stedet er navnløst; detaljefeltet er slået fra uden navneform; begge felter har advarslen »Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.« (navneformfeltet med den længere tekst fra spec).
  - Før/efter-linjen: begge valgte har »kor«, målet har formen med samme norm og detalje »kor« → »I dag: ›kor‹ → efter flytning: ›kor‹« mærket »forventet«; tomt navneformfelt → »Præciseringen forsvinder fra 2 begivenheder.«
  - Flyt → `{art:'flytFaktaSted', payload:{factIds:['11','12'], tilId:'4', navneform:'Testrup Kirke', detalje:null}}`; mål kan ikke være kildestedet, `land`, `region` eller `relativ_henvisning`.
  - Efter succes: `hentFaktaDetaljer(['11','12'])` igen; kvitteringen »2 begivenheder har nu præciseringen ›kor‹, 0 har ingen« med knappen »Vis ›Testrup Kirke‹«; svar med `slettet_relativt: [3]` → `vaelgSted('4')` straks.
  - Fejl `PLACE_7B_LAAST: … fact 11 …` med `details` der nævner `11` → `markeret === '11'` i `StedBrug`.
- [ ] **Step 2: Kør** testene — Forventet: FAIL.
- [ ] **Step 3: Implementér.** Faktum-id i en fejl findes som første tal i `details`, der også er i udvalget; ellers ingen markering.
- [ ] **Step 4: Kør** `npm run test -w daa-folgesvend-web` (hele web-suiten) og `npm run test -w @daa/core` — Forventet: PASS; `npx tsc -b web` uden fejl.
- [ ] **Step 5: Commit** — `git commit -m "feat(steder): flyt valgte begivenheder til et andet sted (#602)"`

### Task 8: Slutkontrol, e2e og PR

**Files:** ingen nye (kun rettelser fundet her).

- [ ] **Step 1:** Kør `npm run lint -w daa-folgesvend-web` og `npm run build -w daa-folgesvend-web` — Forventet: ingen fejl.
- [ ] **Step 2:** Kør e2e lokalt efter CLAUDE.md: `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` fra `web/` — Forventet: samme resultat som på `main` (kendte fejl i `feed.spec` noteres, ingen nye).
- [ ] **Step 3:** Draft-PR med `docs/pull_request_template.md`, titel `[MÅ MERGES] feat(steder): stedredigering i Redaktion → Steder (#602 opgave 13)`, linjen »mobil: læsning følger med (Livsrejse og kort viser detaljen); redigering i #664«, e2e-resultatet og »Ingen DDL; web går i prod ca. 3 min efter merge«. (Udføres af hovedsessionen, ikke en underagent.)

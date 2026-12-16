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
- Relativ ordlyd = præcis SQL'ens `private.er_relativ_ordlyd`: `(^|[[:space:](,])(s\.\s?st\.|smst\.|s\.\s?m\.|s\.\s?[åÅ]\.)($|[[:space:]),;])`, uden hensyn til store/små bogstaver; i JavaScript skrives både `[[:space:]]` og `\s` som `[ \t\n\r\f\v]`.
- Normaliseret navneform = SQL'ens `private.stedform_norm`: små bogstaver, uden U+00AD, `-` + linjeskift fjernet, al blanktegn til ét mellemrum, trimmet.
- Faste tekster (ordret fra spec): »Stedets navn er offentligt.«; »Detalje (vises ved begivenheden i Livsrejse og på kortet)«; »Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.«; »Flyt begivenheder med forskellig præcisering hver for sig.«; »Importen må genkende det gamle navn som dette sted«; »Afklares med ›Flyt valgte til…‹«; »Låst: ny import kan stadig fortrydes«; »rettet af redaktionen«; »importgenkendelse fra«.
- Ingen virkelige personer eller levende-data i tests eller eksempler; opdigtede navne (fx »Testby«, »Testrup Kirke«).
- Kommentarer og testnavne på dansk som resten af `web/src`.
- Commits: Conventional Commits med dansk beskrivelse, uden Claude-attribution og uden Claude-Session-linje.
- Alle `Change`-objekter har de obligatoriske felter `subjektType: 'place'` og `subjektId` (stedets id; ved `opretSted`
  `''`, ved `flytFaktaSted` målets id, ved `sammenlaegSted` `fraId`, ved `retNavneformDetalje` stedets id). Kaldseksemplerne
  nedenfor udelader dem for kortheds skyld; testene skal have dem med.
- Nye DOM-tests starter med `// @vitest-environment jsdom` (vitest kører som standard `node`).
- Fuld web-suite i en frisk kopi kræver `web/.env.local` med `VITE_SUPABASE_URL=http://localhost:54321` og
  `VITE_SUPABASE_ANON_KEY=dummy-anon-key-for-ci` (som i CI).
- Efter hver opgave, der ændrer en grænseflade: `npx tsc -b web` fra roden uden fejl (vitest typechecker ikke).
- 7b-låsefejl fra writerne har formen `PLACE_7B_LAAST: <tabel> <jsonb-nøgle> er skrevet af …`, fx
  `PLACE_7B_LAAST: fact {"id": 11} er …` eller `… fact_stedform {"fact_id": 11} er …`, uden DETAIL. Et faktum-id
  udledes kun af tabellerne `fact` (`id`) og `fact_stedform` (`fact_id`); `place`/`place_navneform` er aldrig et faktum.
  Sammenlægningen skriver også den rene form `PLACE_7B_LAAST: fact_stedform 11 er …` (tal uden jsonb); den skal også
  genkendes.
- **Fortryd-bindingens grænse (kendt rest):** writerne returnerer ikke ændringssættets id. Kvitteringen binder sig til
  det eneste nye sæt med `operation = 'steder'` på målet, oprettet efter det nyeste sæt i før-opslaget, mens skærmen er
  spærret. Med én redaktør og spærren er det netop denne skrivning; ellers vises henvisningen til Historik.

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
  - Svarafkodere (rene, i `redaktionWrite.ts`, så dialogerne ikke arbejder på `unknown`): `export function laesOpretStedSvar(r: unknown): { id: string; ny: boolean }`, `export function laesSammenlaegSvar(r: unknown): { flyttetFakta: number; flyttetGodser: number; flyttetBoern: number; afstandKm: number | null; opslagAendret: boolean }`, `export function laesFlytSvar(r: unknown): { flyttet: number; navneformId: string | null; slettetRelativt: string[] }`. Manglende `opslag_aendret` = `false`; `slettet_relativt` er altid et array. Testes i samme testfil.

- [ ] **Step 1: Skriv de fejlende tests** i `redaktionWrite.steder.test.ts` (mock af `../../supabase` som i `redaktionWrite.kort.test.ts`):
  - `buildRpcCall`/dry-run for hver art giver præcis: `red_opret_sted {p_navn:'Testby', p_type:'by', p_parent_id:7}`; `red_ret_sted {p_id:3, p_navn:'Testby', p_type:null, p_parent_id:null}` (eksplicitte `null`); `red_sammenlaeg_sted {p_fra:3, p_til:4, p_detalje:'koret', p_opslag:true}`; `red_flyt_fakta_sted {p_fact_ids:[11,12], p_til:4, p_navneform:null, p_detalje:null}`; `red_ret_navneform_detalje {p_navneform_id:9, p_detalje:null}` (Fjern sender eksplicit `null`).
  - Navn trimmes (`'  Testby '` → `'Testby'`); tomt navn ved `opretSted` → `planCall` kaster »Ufuldstændig ændring«.
  - `sammenlaegSted` med `fraId === tilId` og `flytFaktaSted` med 0 eller 201 fakta kaster »Ufuldstændig ændring«.
  - Rolle `'medlem'`: alle fem kaster `'Stedredigering kræver redaktør-rettigheder — kan ikke sendes som forslag.'` (eller planCalls »Ufuldstændig«-fejl for ugyldige).
  - En rpc-fejl `{message:'PLACE_DUBLET: sted findes', code:'23505', details:'place_id=42', hint:null}` giver en kastet fejl med `details === 'place_id=42'`, og `strukturFejl` giver `{kode:'PLACE_DUBLET', besked:'sted findes', details:'place_id=42', hint:null}`.
  - **Dry-run og live for hver af de fem arter** gennem `submitChange`: dry-run → `supabase.rpc` kaldes 0 gange og
    `res.call` er det forventede kald; live → præcis ét `rpc`-kald med de forventede argumenter og `res.result` lig det
    mockede svar (fx `{id:42, ny:true}`).
  - `oversaetFejl('PLACE_DETALJE_FOR_LANG: …')` === `'En detalje må højst have 200 tegn.'`; `oversaetFejl('PLACE_DUBLET: …')` === `'Der findes allerede et sted med samme navn, type og forælder. Læg dem sammen i stedet.'`; en ukendt `PLACE_FOO: forklaring her` giver `'Forklaring her.'` (forklaringen uden kode).

- [ ] **Step 2: Kør** `npm run test -w daa-folgesvend-web -- src/data/__tests__/redaktionWrite.steder.test.ts` — Forventet: FAIL (arterne findes ikke).

- [ ] **Step 3: Implementér** arterne i `buildRpcCall` (id'er med `parsePostgresBigintId`; ugyldig → `null`), listerne, `details`/`hint` på den kastede fejl (`Object.assign(new Error(error.message), { code: error.code, details: error.details, hint: error.hint })`), `strukturFejl`, og `PLACE_*`-sætningerne i `oversaetFejl`: de 11 fra specens tabel ordret, og en handlingsanvisende dansk sætning for
  hver af de 16 øvrige koder, specen opregner (fx `PLACE_NAVN_TOMT` → »Stedet skal have et navn.«, `PLACE_PARENT_CYKEL` →
  »Forælderen ligger under stedet selv. Vælg en anden forælder.«, `PLACE_FOR_MANGE_FAKTA` → »Højst 200 begivenheder kan
  flyttes ad gangen.«, `PLACE_DETALJE_UDEN_FORM` → »En detalje kræver en navneform.«; test mindst disse fire); en ukendt
  `PLACE_*` → forklaringen uden kode. Tilføj en `describeCall`-gren kun hvis den eksisterende generiske visning ikke viser args.

- [ ] **Step 4: Kør** testfilen og `npm run test -w daa-folgesvend-web -- src/data/__tests__/redaktionWrite` og `npm run test -w @daa/core -- paritet` — Forventet: PASS (paritetens argumentnøgletest (b) godkender de nye `p_*`-nøgler mod `schema.sql`); `npx tsc -b web` uden fejl.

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
  - `export function forventetDetaljeVedFlyt(navneform: string | null, feltDetalje: string | null, maalFormer: Navneform[]): string | null` — bedste bud: uden navneform `null`; målets form med samme `stedformNorm` og en detalje → dens detalje; ellers (ingen match, eller match uden detalje) feltets detalje.
  - `export function forventetDetaljeVedSammenlaeg(kildeNavn: string | null, feltDetalje: string | null, kildeFormer: Navneform[], maalFormer: Navneform[]): string | null` — bedste bud: første form (mål, så kilde) med samme `stedformNorm` som `kildeNavn` og en detalje → dens detalje; ellers feltets detalje; navnløs kilde → `null`.
  - `export function laastFaktumId(fejl: StrukturFejl): string | null` — kun for `PLACE_7B_LAAST` med tabellen `fact` (`{"id": N}`) eller `fact_stedform` (`{"fact_id": N}` eller blot `N`) i beskeden; ellers `null`.
  - `export function faellesDetalje(factIds: string[], detaljer: Map<string, string>): { ens: boolean; detalje: string | null }`.
  - `export function sammenlaegSpaerring(fra: RegisterSted, til: RegisterSted): string | null` — de tre tekster fra spec (punkt, Wikidata-ID, forskellige ID'er), ellers `null`.
  - `export function afstandKm(a: RegisterSted, b: RegisterSted): number | null` (haversine; `null` hvis et punkt mangler).
  - `export function stedEtiket(s: RegisterSted, register: Map<string, RegisterSted>): string` — »navn · type · forælder · #id«, navnløst »Uden navn · #id«.

- [ ] **Step 1: Skriv de fejlende tests:**
  - `foreslaaDetalje('koret i Slesvig Domkirke','Slesvig Domkirke') === 'koret'`; `foreslaaDetalje('Det Reventlowske gravsted på Selent Kirkegård','Selent Kirkegård') === 'Det Reventlowske gravsted'`; `foreslaaDetalje('Testrup Kirke','Slesvig Domkirke') === ''`; `foreslaaDetalje(null,'X') === ''`; `foreslaaDetalje('Kapellet ved Testrup Kirke, Testby','Testrup Kirke, Testby') === 'Kapellet'`.
  - `erRelativOrdlyd` sand for `'Testrup Kirke s.st.'`, `'smst.'`, `'(s. m.)'`, `'s.å.'`; falsk for `'Sankt Testrup'`, `null`.
  - `stedformNorm('Test-\nby  Kirke') === 'testby kirke'`.
  - `forventetDetaljeVedFlyt('Testrup Kirkes kor', null, [{…navneform:'testrup kirkes kor', detalje:'kor'…}]) === 'kor'`; uden match → feltets værdi; navneform `null` → `null`.
  - `faellesDetalje(['1','2'], new Map([['1','kor']]))` → `{ens:false, detalje:null}`; begge uden → `{ens:true, detalje:null}`; begge »kor« → `{ens:true, detalje:'kor'}`.
  - `forventetDetaljeVedFlyt('Testrup Kirkes kor', 'koret', [{…navneform:'testrup kirkes kor', detalje:null…}]) === 'koret'` (match uden detalje → feltet).
  - `forventetDetaljeVedSammenlaeg('Testrup Kirkes kor', null, [{…navneform:'Testrup Kirkes kor', detalje:'kor'…}], []) === 'kor'` (kildens egen form).
  - `foreslaaDetalje('Krypten i Testrup Kirke under koret','Testrup Kirke') === ''` (målets navn i midten → to adskilte stykker → tomt).
  - `erRelativOrdlyd` følger desuden SQL-grænsetilfældene i `tests/sql/test-steder-navneform.sql` (samme strenge og forventninger); en streng med U+00A0 som eneste skilletegn før markøren er **ikke** relativ.
  - `laastFaktumId` på `'PLACE_7B_LAAST: fact {"id": 11} er …'` og `'PLACE_7B_LAAST: fact_stedform {"fact_id": 11} er …'` → `'11'`; `'PLACE_7B_LAAST: fact_stedform 11 er …'` → `'11'`; `'PLACE_7B_LAAST: place {"id": 11} er …'` og `'PLACE_7B_LAAST: place_navneform {"id": 11} er …'` → `null`.
  - `hentStedRegister` med en mocket første side på 1000 rækker og en anden side på 3 rækker returnerer 1003.
  - `sammenlaegSpaerring`: fra med punkt, til uden → teksten »Placér ›…‹ først; ellers går punktet tabt.«; fra med QID `Q1`, til uden → teksten med »har Wikidata-ID Q1«; `Q1` mod `Q2` → »De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt.«; ellers `null`.
  - `hentStedRegister` kalder `from('place').select('id,navn,type,parent_id,lat,lon,wikidata_qid')` med `.order('id')` via `getAll`; `hentNavneformer('5')` kalder rpc `red_sted_navneformer` med `{p_place_id: 5}`.
- [ ] **Step 2: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer/__tests__/stedRedaktion.test.ts src/components/kortredaktoer/__tests__/stedNavneTjek.test.ts src/data/__tests__/kortredaktoer.test.ts` — Forventet: FAIL.
- [ ] **Step 3: Implementér** funktionerne og registrér i paritetstesten: `vocab: web(IKKE_KORTREDAKTOER)` i `TABELLER`, `red_sted_navneformer: web(IKKE_KORTREDAKTOER)` i RPC-listen.
- [ ] **Step 4: Kør** samme filer plus `npm run test -w @daa/core -- paritet` — Forventet: PASS.
- [ ] **Step 5: Commit** — `git add` de ændrede/nye filer; `git commit -m "feat(steder): læsninger og logik til stedredigering (#602)"`

### Task 3: StedPlacering — fælles spærre, revision, kvittering og knaprække

**Files:**
- Modify: `web/src/components/kortredaktoer/StedPlacering.tsx`, `web/src/data/historik.ts` (`HistPost` får de valgfrie felter `operation?: string | null` og `createdAt?: string`, sat af `mapHistRow`; eksisterende brug uændret), `web/src/components/kortredaktoer/StedBrug.tsx` (ny **valgfri** prop `revision?: number`, standard 0, i effektens afhængigheder), `web/src/components/kortredaktoer/StedDetalje.tsx` (prop `handlinger?: React.ReactNode` under overskriften; prop `brug?: React.ReactNode` erstatter den interne `<StedBrug>`; knappen »Fjern Wikidata-ID«)
- Modify også: `web/src/components/HistorikPanel.tsx` (valgfri prop `dryRun?: boolean`), `web/src/components/kortredaktoer/stedRedaktion.ts` (`vaelgFortrydPost`)
- Create: `web/src/components/kortredaktoer/Kvittering.tsx`
- Test: `web/src/components/kortredaktoer/__tests__/StedPlacering.test.tsx` (udvid), `__tests__/StedBrug.test.tsx` (udvid), `__tests__/stedRedaktion.test.ts` (udvid), `web/src/components/__tests__/HistorikPanel.test.tsx` (udvid eller opret)

**Interfaces:**
- Consumes: Task 1 `strukturFejl`, arterne; Task 2 `hentStedRegister`, `hentNavneformer`.
- Produces (internt i `StedPlacering`, videregivet som props til Task 4–7):
  - `korSted(change: Change): Promise<{ ok: true; result: unknown } | { ok: false; fejl: StrukturFejl } | { ok: 'dryRun' }>` — samme `travlRef` som fortryd; genindlæser liste, register og revision ved succes.
  - `revision: number` — tælles op efter hver vellykket skrivning og hvert vellykket fortryd.
  - `register: Map<string, RegisterSted>`, `typer: {code,label}[]`.
  - `vaelgSted(id: string): void` — nulstiller filter til `'alle'`, søgning og »Kun mistænkelige navne«, og vælger `sted:<id>`.
  - `korMedKvittering(change: Change, k: { maalId: string; maalNavn: string; visMaal: boolean; efterLaes: (result: unknown) => Promise<string[]> }): Promise<{ ok: true; result: unknown } | { ok: false; fejl: StrukturFejl } | { ok: 'dryRun' }>` — alt under **samme** `travlRef`: før-opslag `fetchHistorik(maalId,'place')`, skrivning, efter-opslag, `efterLaes(result)` (dialogens resultatlæsning, der giver kvitteringslinjerne; kaster den, bliver linjen »Skrivningen er gennemført, men resultatet kunne ikke vises.«), og til sidst publicering af kvitteringen. `fortrydPost` = den eneste post i efter-opslaget, der ikke var i før-opslaget, har `operation === 'steder'`, `canReverse`, og `createdAt` senere end det nyeste `createdAt` i før-opslaget; ellers `null`. Siden genindlæses ved succes.
  - Kvitteringen (state i `StedPlacering`, vises over ruden): linjerne, knappen **Fortryd** (bundet til `fortrydPost`) eller teksten »Fortryd i ›[maalNavn]‹s Historik«, og ved `visMaal` knappen »Vis ›[maalNavn]‹« (kalder `vaelgSted(maalId)`).
  - `fortrydSted(post: HistPost, force: boolean): Promise<FortrydUdfald>` — fælles fortryd-vej for Historik og Kvittering: tager `travlRef`, kalder sidens `fortryd`-prop. Ved `'ok'` i **live**: genindlæs liste og register, tæl `revision` op, og fjern kvitteringens Fortryd-knap, hvis den var bundet til samme `post.id` (uanset om fortrydet kom fra Historik eller Kvittering). Ved `'ok'` i **dry-run** (`dryRun`-prop sand): ingen genindlæsning, ingen revision, og kvitteringens knap bevares. `Kvittering` håndterer `'konflikt'` som `HistorikPanel`: »Fortryd alligevel« (samme post, `force=true`) og »Annullér«.
  - `dryRunVisning: string` — sidste dry-run-tekst (`describeCall`), som gives til den åbne dialog (Task 5's `Dialog`-prop `dryRunTekst`).

- [ ] **Step 1: Skriv de fejlende tests** (mock data-adaptere og `submitChange` som i den eksisterende `StedPlacering.test.tsx`):
  - Mens et fortryd fra `HistorikPanel` venter (uopfyldt promise), afviser et klik på »Gem« at kalde `submitChange` (fælles spærre).
  - Efter et vellykket fortryd kaldes `hentStedBrug` igen for samme sted-id (revision).
  - Udvælgelsesreglen som ren funktion (testes her): `export function vaelgFortrydPost(foer: HistPost[], efter: HistPost[]): HistPost | null` i `stedRedaktion.ts`, med `HistPost`-fixtures bygget af rå rækker gennem den rigtige `mapHistRow`: før `[{id:7, operation:'kortredaktoer', created_at:'2026-01-01T10:00:00Z'}]`, efter `[{id:9, operation:'steder', created_at:'2026-01-01T10:05:00Z'}, {id:7…}]` → post 9; nyt `steder` + nyt `kortredaktoer` → kun `steder`-posten; to nye `steder` → `null`; nyt `steder` med `created_at` før id 7's → `null`; post uden `canReverse` → `null`.
  - Kvitteringens UI-forløb (Fortryd-klik, spærre under `efterLaes`, knap fjernet efter live-Fortryd fra Historik, konflikt) testes i Task 6, hvor en rigtig dialog opretter kvitteringen; Task 3 eksporterer `korMedKvittering` og `Kvittering` til det.
  - `Kvittering`: svar `'konflikt'` → »Fortryd alligevel« (andet kald med `force:true` på samme post) og »Annullér« (intet kald); `fortrydPost: null` → »Fortryd i ›Testby‹s Historik« og ingen knap.
  - Fælles spærre i begge retninger: mens en skrivning venter, gør et Fortryd (Historik eller Kvittering) intet; mens et fortryd venter, gør en skrivning intet.
  - Fortryd i dry-run (`'ok'` med `dryRun: true`) genindlæser ikke og tæller ikke `revision` op.
  - `HistorikPanel` får den valgfrie prop `dryRun?: boolean`; er den sand, genindlæser panelet ikke efter `'ok'` (testes med det rigtige panel i `HistorikPanel.test.tsx`); `StedPlacering` giver sin `dryRun` videre.
  - Knaprækken »Ret navn…« og »Læg sammen…« vises for en stedrække; for en række med `laast` er de slået fra med titlen »Låst: ny import kan stadig fortrydes«; for en række med type `relativ_henvisning` er »Ret navn…« slået fra med »Afklares med ›Flyt valgte til…‹«.
  - »Fjern Wikidata-ID« for et sted med QID og **uden eget punkt** (også et, der låner forælderens punkt) kalder `submitChange` med `{art:'placerSted', lat:null, lon:null, sikkerhed:null, fjernQid:true}`; for et sted **med eget punkt** sendes de gemte `lat`, `lon` og `sikkerhed` uændret med `fjernQid:true` (`null` ville slette punktet).
  - Knappen »+ Nyt sted« står over filtrene.
- [ ] **Step 2: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer` — Forventet: FAIL.
- [ ] **Step 3: Implementér.** `fortrydOgGenindlaes` erstattes af `fortrydSted` og gives til `HistorikPanel`; testens `HistorikPanel`-stub udvides, så den kan kalde `onFortryd`; mock `hentStedRegister` og `hentStedTyper` i de eksisterende `StedPlacering`-tests. `kor` (placering) bevares og bygges oven på `korSted`. Knapperne åbner dialogerne fra Task 5–7; indtil de findes, sætter de en `aabenDialog`-state (`'opret' | 'retNavn' | 'sammenlaeg' | 'flyt' | null`).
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
  - En `fejl` med `hint` viser hint-teksten under sætningen; uden hint vises `besked` og `details`; ved `PLACE_HAR_HENVISNINGER` vises **både** hint og `details` (listen).
  - Afsnittet (`<details>`) er åbent, når stedet har navneformer, og lukket ved »Ingen navneformer«.
  - Ingen former → »Ingen navneformer«; ny `revision` henter igen.
- [ ] **Step 2: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer/__tests__/Navneformer.test.tsx` — Forventet: FAIL.
- [ ] **Step 3: Implementér** `Navneformer` og en lille fælles `FejlVisning({ fejl: StrukturFejl })` i samme fil eksporteret til Task 5–7 (sætning via `oversaetFejl`, derunder `hint`, ellers `besked`+`details`; ved `PLACE_HAR_HENVISNINGER` både `hint` og `details`).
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
  - `export function Dialog(props: { titel: string; onLuk: () => void; bred?: boolean; dryRunTekst?: string; children: React.ReactNode })` — ikke et `<form>`; Escape lukker; `dryRunTekst` vises i dialogen (»Dry-run · dette ville blive sendt« + teksten).
  - `export function StedVaelger(props: { register: Map<string, RegisterSted>; udelad?: Set<string>; udeladTyper?: Set<string>; valgt: string | null; onVaelg: (id: string | null) => void; label: string })` — søgning uden hensyn til store/små bogstaver og accenter (`normalize('NFD')`), hits som `stedEtiket`, højst 20 hits.
  - `NytStedDialog(props: { register; typer; korSted; dryRunTekst?: string; onFaerdig: (id: string, besked: string) => void; onLuk })` — ingen `sted`-prop.
  - `RetNavnDialog(props: { sted: RegisterSted; register; typer; korSted; dryRunTekst?: string; onFaerdig: (id: string) => void; onLuk; onSammenlaegMed: (maalId: string) => void })`.
  - Alle fire dialoger (også Task 6 og 7) tager `dryRunTekst?: string` og giver den til `Dialog`; `StedPlacering` sender `dryRunVisning` ind.
  - Forældervælgeren i begge udelukker stedet selv (ved Ret navn) og `relativ_henvisning`.
  - `aabenDialog` i `StedPlacering` bliver `{ art: 'opret' } | { art: 'retNavn' } | { art: 'sammenlaeg'; maalId: string | null } | { art: 'flyt' } | null`; `onSammenlaegMed(id)` sætter `{art:'sammenlaeg', maalId:id}` (Task 6 bruger det som forvalgt mål).
  - Beskeden fra `onFaerdig` (»Stedet fandtes allerede«, land/region-teksten) vises i siden efter lukning.

- [ ] **Step 1: Skriv de fejlende tests:**
  - `StedVaelger`: »testrup« finder »Testrup Kirke«; »øster« finder »Øster Testby«; udeladte id'er og typer vises ikke; hit-tekst »Testrup Kirke · kirke · Testby · #4«.
  - `NytStedDialog`: typelisten mangler `relativ_henvisning`; teksten »Stedets navn er offentligt.«; gem → `{art:'opretSted', payload:{navn:'Testby', type:'by', parentId:null}}`; svar `{id:42, ny:false}` → `onFaerdig('42', 'Stedet fandtes allerede.')`, og i `StedPlacering`-testen står beskeden synligt efter lukning; type `region` → »Gemt (#42). Lande og regioner står ikke i arbejdslisten.«
  - `RetNavnDialog`: et navnløst sted giver tomt navnefelt, og Gem er slået fra, indtil der står et navn (writeren afviser `p_navn` NULL); forudfyldt med nuværende navn/type/forælder; sted med `type: null` sender `type: null` uændret; Gem slået fra når intet er ændret (navn sammenlignet trimmet); ryddet forælder sender `parentId: null`; typelisten tilbyder ikke `land`/`region` men viser en nuværende `region`; teksten om den gamle navneform og »Stedets navn er offentligt.«; fejl `PLACE_DUBLET` med `details:'place_id=42'` viser knappen »Læg sammen med det i stedet«, der kalder `onSammenlaegMed('42')`; uden id i details ingen knap.
  - Enter i et tekstfelt sender ikke (`korSted` ikke kaldt).
  - I dry-run viser den åbne `RetNavnDialog` teksten »Dry-run · dette ville blive sendt« og kaldet `red_ret_sted`.
- [ ] **Step 2: Kør** testene — Forventet: FAIL.
- [ ] **Step 3: Implementér** og koble dialogerne til knapperne i `StedPlacering`.
- [ ] **Step 4: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer` — Forventet: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat(steder): opret sted og ret navn (#602)"`

### Task 6: Læg sammen-dialogen

**Files:**
- Create: `web/src/components/kortredaktoer/SammenlaegDialog.tsx`
- Modify: `web/src/components/kortredaktoer/StedPlacering.tsx`, `StedBrug.tsx` (ny valgfri prop `markeret?: string | null`; afkrydsning kommer i Task 7)
- Test: `web/src/components/kortredaktoer/__tests__/SammenlaegDialog.test.tsx`

**Interfaces:**
- Consumes: `foreslaaDetalje`, `forventetDetaljeVedSammenlaeg`, `sammenlaegSpaerring`, `afstandKm`, `stedEtiket`, `erRelativOrdlyd`, `laastFaktumId`, `stedformNorm`, `hentNavneformer`, `StedVaelger`, `Dialog`, `FejlVisning`, `korMedKvittering`, `vaelgSted`, `laastIds: Set<string>` (fra arbejdslisten).
- Produces: `export function SammenlaegDialog(props: { fraId: string; startMaalId?: string | null; … })`.

- [ ] **Step 1: Skriv de fejlende tests:**
  - Valgt »koret i Testrup Kirke« (#3) og mål »Testrup Kirke« (#4): detaljefeltet er »koret«; retningslinjen nævner »(#3) forsvinder« og »(#4)«; Læg sammen → `{art:'sammenlaegSted', payload:{fraId:'3', tilId:'4', detalje:'koret', opslag:true}}`.
  - **Byt om** → retningslinjen vender, forslaget genberegnes (her `''`), og et efterfølgende Læg sammen sender `fraId:'4', tilId:'3'`.
  - Fra med punkt, mål uden → spærreteksten og Læg sammen slået fra; samme for QID; forskellige QID'er.
  - Begge med punkt → afstand vises (»… km«) og »Målets punkt beholdes«.
  - Begge steder vises som »navn · type · forælder · #id · punkt ja/nej · Wikidata-ID«, og begge steders »Brugt af« står side om side (to `StedBrug` uden afkrydsning).
  - Afkrydsningen »Importen må genkende det gamle navn som dette sted« er sat som standard; fjernes den, sendes `opslag:false`; teksten »Har redaktionen tidligere slået det fra, slås det ikke til igen her.« vises.
  - Valgt »Testrup Kirke« (#4), mål »Kapellet ved Testrup Kirke« (#5): forslaget er tomt; efter Byt om er kilden »Kapellet ved Testrup Kirke«, og forslaget er »Kapellet«.
  - Forvalgt mål (`maalId` fra »Læg sammen med det i stedet«) er valgt, når dialogen åbner.
  - `PLACE_7B_LAAST: fact {"id": 11} er …` (uden details) markerer faktum 11 i kildens »Brugt af«; `PLACE_7B_LAAST: place {"id": 11} er …` markerer intet.
  - Mål med `land`/`region`/`relativ_henvisning` og det valgte sted selv kan ikke vælges.
  - Valgt sted låst eller mål låst (`laastIds`) → Læg sammen slået fra, også efter Byt om.
  - Valgt sted med navn »Testrup Kirke s.st.« → dialogen viser »Afklares med ›Flyt valgte til…‹« og ingen Læg sammen.
  - Navnløst valgt sted → detaljefeltet slået fra og `detalje: null`.
  - Målet har en navneform med samme `stedformNorm` som kildens navn og detalje »kor« → teksten »Målet har allerede navneformen med detaljen ›kor‹« (udledes **kun** af et match i målets læste former); kilden har formen med »kor«, målet ingen match → teksten vises ikke, men forventningen (via `forventetDetaljeVedSammenlaeg` med begge steders former) er »kor«, mærket »forventet«.
  - Forventning »kor«, men målets navneformer efter skrivning viser »Kor« → kvitteringen viser det faktiske resultat **og** »Resultatet afviger fra det forventede.«
  - Enter i detaljefeltet kalder ikke `korMedKvittering`.
  - Kvitteringens forløb med den rigtige `StedPlacering` og mocket `hist_for_subjekt` (fixtures som i Task 3): efter sammenlægning viser kvitteringen Fortryd; klik kalder `fortryd`-prop med post `id === '9'` og `force === false`; svar `'konflikt'` → »Fortryd alligevel« (andet kald `force:true`) og »Annullér«; et Historik-Fortryd startet, mens `efterLaes` venter, kalder ikke `fortryd`; efter et vellykket live-Fortryd af post 9 fra Historik forsvinder kvitteringens knap; i dry-run står knappen stadig efter Fortryd.
  - Forventning, `fraId` og `tilId` gemmes ved klik; `efterLaes` læser målets navneformer for det **afsendte** `tilId`.
  - Efter succes (skrivning via `korMedKvittering(change, {maalId:'4', maalNavn:'Testrup Kirke', visMaal:false, efterLaes})`): kvitteringen viser linjer fra `efterLaes`, bygget af målets navneformer efter skrivning (`hentNavneformer('4')`), »Flyttet: 3 fakta, 1 godser, 0 underordnede steder«, og ved `opslag_aendret: true` »Importgenkendelse slået fra på eksisterende navneform«; `vaelgSted('4')` kaldes.
  - Læsefejl af navneformer efter skrivning → kvitteringen siger, at skrivningen er gennemført, men resultatet ikke kunne vises.
- [ ] **Step 2: Kør** testen — Forventet: FAIL.
- [ ] **Step 3: Implementér.** Fra/til-par i én state `{fra, til}`; forhåndsvisning og RPC-argumenter læser begge fra det samme par. Ved `PLACE_7B_LAAST` gives `laastFaktumId(fejl)` til kildens `StedBrug` som `markeret`.
- [ ] **Step 4: Kør** `npm run test -w daa-folgesvend-web -- src/components/kortredaktoer` — Forventet: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat(steder): læg to steder sammen med forudfyldt detalje (#602)"`

### Task 7: Brugt af med afkrydsning og Flyt valgte til

**Files:**
- Create: `web/src/components/kortredaktoer/FlytDialog.tsx`
- Modify: `web/src/components/kortredaktoer/StedBrug.tsx` (afkrydsning pr. faktum, »Vælg alle viste (højst 200)«, markering af en fejlramt række), `StedPlacering.tsx`
- Test: `web/src/components/kortredaktoer/__tests__/FlytDialog.test.tsx`, `__tests__/StedBrug.test.tsx` (udvid)

**Interfaces:**
- Consumes: `hentFaktaDetaljer`, `faellesDetalje`, `forventetDetaljeVedFlyt`, `erRelativOrdlyd`, `laastFaktumId`, `hentNavneformer`, `StedVaelger`, `Dialog`, `FejlVisning`, `korMedKvittering` (med `visMaal: true`), `vaelgSted`, `revision`, `laastIds`. Forventningen bruger målets former (flytningen kobler de valgte fakta til en form på målet; kildens former følger ikke med).
- Produces: `StedBrug`-props `valgte?: Set<string>`, `onValgte?: (s: Set<string>) => void` (afkrydsning vises kun, når `onValgte` er givet); `export function FlytDialog(props: { fraSted: RegisterSted; factIds: string[]; … })`.

- [ ] **Step 1: Skriv de fejlende tests:**
  - `StedBrug` med 250 viste fakta: »Vælg alle viste (højst 200)« vælger præcis 200 og viser teksten derom; manuel afkrydsning af nr. 201 afvises med samme tekst; en afkortet liste viser »kun de viste kan vælges«; afkrydsning findes ved fakta, ikke ved godser og børn; ny `revision` nulstiller valget; `markeret='11'` fremhæver rækken.
  - `FlytDialog`: detaljer `{11:'kor'}` for valgte `['11','12']` → Flyt slået fra med »Flyt begivenheder med forskellig præcisering hver for sig.«
  - Navneformfeltet forudfyldes med kildens navn; tomt når navnet er relativ ordlyd eller stedet er navnløst; detaljefeltet er slået fra uden navneform; begge felter har advarslen »Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.« (navneformfeltet med den længere tekst fra spec).
  - Før/efter-linjen: begge valgte har »kor«, målet har formen med samme norm og detalje »kor« → »I dag: ›kor‹ → efter flytning: ›kor‹« mærket »forventet«; tomt navneformfelt → »Præciseringen forsvinder fra 2 begivenheder.«
  - Flyt → `{art:'flytFaktaSted', payload:{factIds:['11','12'], tilId:'4', navneform:'Testrup Kirke', detalje:null}}`; mål kan ikke være kildestedet, `land`, `region` eller `relativ_henvisning`.
  - Ryddes et udfyldt navneformfelt (og dermed detaljefeltet), sendes `navneform:null, detalje:null` eksplicit.
  - Kilde eller mål låst (`laastIds`) → Flyt slået fra med »Låst: ny import kan stadig fortrydes«.
  - Teksterne »Navneformen bruges af importen til at genkende stedet; …« og »2 begivenheder flyttes. Bogens ordlyd bevares, og flytningen kan fortrydes i ›Testrup Kirke‹s Historik.« vises.
  - Enter i dialogens felter kalder ikke `korMedKvittering`.
  - Forventning »kor«, faktisk efter-opslag `{11:'Kor'}` → kvitteringen viser det faktiske resultat og »Resultatet afviger fra det forventede.«; fejl i efter-opslaget → »Skrivningen er gennemført, men resultatet kunne ikke vises.«
  - Efter en almindelig flytning (intet slettet) nulstilles filtre og søgning, kildestedet forbliver valgt, og afkrydsningen nulstilles.
  - Efter succes: `hentFaktaDetaljer(['11','12'])` igen; kvitteringen »2 begivenheder har nu præciseringen ›kor‹, 0 har ingen« med knappen »Vis ›Testrup Kirke‹«; svar med `slettet_relativt: [3]` → `vaelgSted('4')` straks.
  - Fejl `PLACE_7B_LAAST: fact {"id": 11} er …` og `PLACE_7B_LAAST: fact_stedform {"fact_id": 11} er …` (begge med `details:null`) → `markeret === '11'`, og udvalget bevares, så rækken kan fravælges; `PLACE_7B_LAAST: place {"id": 11} er …` → ingen markering.
- [ ] **Step 2: Kør** testene — Forventet: FAIL.
- [ ] **Step 3: Implementér** med `laastFaktumId` (Task 2) til markeringen og `korMedKvittering(change, {maalId: tilId, maalNavn, visMaal: true, efterLaes})` til skrivningen, hvor `efterLaes` kalder `hentFaktaDetaljer` for de afsendte id'er. Forventning og valgte id'er gemmes ved klik, før skrivningen.
- [ ] **Step 4: Kør** `npm run test -w daa-folgesvend-web` (hele web-suiten) og `npm run test -w @daa/core` — Forventet: PASS; `npx tsc -b web` uden fejl.
- [ ] **Step 5: Commit** — `git commit -m "feat(steder): flyt valgte begivenheder til et andet sted (#602)"`

### Task 8: Slutkontrol, e2e og PR

**Files:** ingen nye (kun rettelser fundet her).

- [ ] **Step 1:** Kør `npm run lint -w daa-folgesvend-web` og `npm run build -w daa-folgesvend-web` — Forventet: ingen fejl.
- [ ] **Step 2:** Kør e2e lokalt efter CLAUDE.md: `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` fra `web/` — Forventet: samme resultat som en baseline-kørsel med samme kommando på `origin/main` i en ren checkout (kør baseline først); kun fejl, der også findes i baseline, må stå som kendte.
- [ ] **Step 3:** Draft-PR med `docs/pull_request_template.md`, titel `[MÅ MERGES] feat(steder): stedredigering i Redaktion → Steder (#602 opgave 13)`, linjen »mobil: læsning følger med (Livsrejse og kort viser detaljen); redigering i #664«, e2e-resultatet og »Ingen DDL; web går i prod ca. 3 min efter merge«. (Udføres af hovedsessionen, ikke en underagent.)
